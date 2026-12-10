// #387 — who writes the account doc decides how the student's app follows
// it. Before, the app read the whole doc every 5 s (~3.4 KB a time).
//
//   - The student's own app writes most of it (the calibration and the
//     oefening counter after each graded answer, the badges, the streak):
//     the state is that write, at once, without a read.
//   - What the teacher writes on it (the API key permission, the class, a
//     badge) is rare: read every five minutes with `If-None-Match`, so an
//     idle hour is twelve "not modified" answers without a body.
//   - A poll that read the doc before one of the app's own writes landed
//     does not put the older doc back; after an own write the poll asks
//     with the ETag that write left, so the doc as written is a "not
//     modified", not the whole doc again.
//   - A first sign-in whose profile create fails keeps trying (#7), on its
//     own timer: the poll says nothing while the doc is missing.

import 'dart:async';

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/services/account/account.dart';
import 'package:ai_tutor_python/services/account/account_service.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/student_state/student_calibration.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';

const String _uid = 'student-1';

const AccountIdentity _student = AccountIdentity(
  oid: _uid,
  displayName: 'Sam Student',
  email: 'sam@example.com',
  firstName: 'Sam',
  lastName: 'Student',
  isTeacher: false,
);

class _ControlledAuth extends AuthService {
  @override
  AccountIdentity? build() => null;
  void set(AccountIdentity? v) => state = v;
}

/// The accounts container, with the reads of a poll tick (`If-None-Match`)
/// held when [hold] is set — the answer is the doc as it was when the read
/// went out — and the next [failCreates] upserts failing.
class _Accounts implements CosmosContainer, CosmosConditionalReader {
  _Accounts(this.store);

  final InMemoryCosmos store;
  CosmosContainer get _inner => store.container;
  Completer<void>? hold;
  int failCreates = 0;

  @override
  Future<CosmosPointRead> readUnlessMatch(
    String id, {
    required Object partitionKey,
    required String etag,
  }) async {
    final answer = await (_inner as CosmosConditionalReader).readUnlessMatch(
      id,
      partitionKey: partitionKey,
      etag: etag,
    );
    final held = hold;
    if (held != null) await held.future;
    return answer;
  }

  @override
  Future<Map<String, dynamic>?> read(
    String id, {
    required Object partitionKey,
  }) => _inner.read(id, partitionKey: partitionKey);

  @override
  Future<Map<String, dynamic>> upsert(
    Map<String, Object?> doc, {
    required Object partitionKey,
  }) async {
    if (failCreates > 0) {
      failCreates--;
      throw CosmosException(503, 'unavailable');
    }
    return _inner.upsert(doc, partitionKey: partitionKey);
  }

  @override
  Future<Map<String, dynamic>> replace(
    String id,
    Map<String, Object?> doc, {
    required Object partitionKey,
    String? ifMatch,
  }) => _inner.replace(id, doc, partitionKey: partitionKey, ifMatch: ifMatch);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _doc() => {
  'id': _uid,
  'uid': _uid,
  'firstName': 'Sam',
  'lastName': 'Student',
  'email': 'sam@example.com',
  'targetGoal': '',
  'mayUseGlobalKey': false,
  'className': '6EWI',
  'oefeningCount': 3,
};

void main() {
  late InMemoryCosmos store;
  late _Accounts accounts;

  setUp(() {
    store = InMemoryCosmos([_doc()]);
    accounts = _Accounts(store);
  });

  /// An app on [accounts], with [who] signed in (none: the teacher's app,
  /// as far as this doc goes).
  ProviderContainer app(FakeAsync async, {AccountIdentity? who}) {
    final c = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWith(_ControlledAuth.new),
        accountServiceProvider.overrideWith(
          () => AccountService(container: accounts),
        ),
      ],
    );
    c.read(accountServiceProvider.notifier);
    if (who != null) {
      (c.read(authServiceProvider.notifier) as _ControlledAuth).set(who);
    }
    async.flushMicrotasks();
    return c;
  }

  test('an idle hour: the doc is read once, then asked every five minutes '
      'with its ETag — twelve "not modified" answers, no body', () {
    fakeAsync((async) {
      final student = app(async, who: _student);
      expect(student.read(accountServiceProvider)?.oefeningCount, 3);
      store
        ..reads = 0
        ..notModified = 0
        ..bytesRead = 0;

      async.elapse(kCosmosPollInterval * 11);
      expect(store.reads, 0, reason: 'nothing on the old 5 s cadence');

      async.elapse(const Duration(hours: 1) - kCosmosPollInterval * 11);
      expect(store.reads, 12);
      expect(store.notModified, 12);
      expect(store.bytesRead, 0);
      student.dispose();
    });
  });

  test("the student's own write is the state at once, without a read: the "
      'oefening counter after a graded answer, the streak', () {
    fakeAsync((async) {
      final student = app(async, who: _student);
      final service = student.read(accountServiceProvider.notifier);
      final states = <Account?>[];
      student.listen(accountServiceProvider, (_, a) => states.add(a));

      service.setCalibration(StudentCalibration.fresh(), countOefening: true);
      async.flushMicrotasks();
      expect(student.read(accountServiceProvider)!.oefeningCount, 4);
      expect(states, hasLength(1));

      service.registerSessionTurn(now: DateTime.utc(2026, 12, 10, 10));
      async.flushMicrotasks();
      expect(student.read(accountServiceProvider)!.streakDays, 1);
      // A second turn the same day writes nothing: the state knows.
      final writes = store.docs[_uid]!['updatedAt'];
      service.registerSessionTurn(now: DateTime.utc(2026, 12, 10, 11));
      async.flushMicrotasks();
      expect(store.docs[_uid]!['updatedAt'], writes);

      // The next tick asks with the ETag of the app's own last write: the
      // doc as written is a "not modified", not the whole doc again.
      store
        ..reads = 0
        ..notModified = 0
        ..bytesRead = 0;
      async.elapse(kCosmosAuthoredPollInterval * 3);
      expect(store.reads, 3);
      expect(store.notModified, 3);
      expect(store.bytesRead, 0);
      expect(states, hasLength(2), reason: 'no poll emitted the doc again');
      student.dispose();
    });
  });

  test('what the teacher writes — the API key, the class — reaches the '
      "student's app at the next five-minute tick, not before", () {
    fakeAsync((async) {
      final student = app(async, who: _student);
      final teacher = app(async);
      expect(student.read(accountServiceProvider)!.mayUseGlobalKey, isFalse);

      async.elapse(const Duration(minutes: 1));
      teacher
          .read(accountServiceProvider.notifier)
          .setMayUseGlobalKey(uid: _uid, value: true);
      teacher
          .read(accountServiceProvider.notifier)
          .setClassName(uid: _uid, className: '6WEWI');
      async.flushMicrotasks();
      expect(store.docs[_uid]!['mayUseGlobalKey'], isTrue);

      async.elapse(const Duration(minutes: 3, seconds: 59));
      final before = student.read(accountServiceProvider)!;
      expect(before.mayUseGlobalKey, isFalse);
      expect(before.className, '6EWI');

      async.elapse(const Duration(seconds: 1));
      final after = student.read(accountServiceProvider)!;
      expect(after.mayUseGlobalKey, isTrue);
      expect(after.className, '6WEWI');
      student.dispose();
      teacher.dispose();
    });
  });

  test('a tick that read the doc before the student\'s own write landed '
      'does not put the older doc back', () {
    fakeAsync((async) {
      final student = app(async, who: _student);
      final teacher = app(async);

      // The teacher moves the student, so the next tick brings a body.
      teacher
          .read(accountServiceProvider.notifier)
          .setClassName(uid: _uid, className: '6WEWI');
      async.flushMicrotasks();

      // The tick's read goes out and is held; the graded answer's write
      // lands meanwhile.
      accounts.hold = Completer<void>();
      async.elapse(kCosmosAuthoredPollInterval);
      student
          .read(accountServiceProvider.notifier)
          .setCalibration(StudentCalibration.fresh(), countOefening: true);
      async.flushMicrotasks();
      expect(student.read(accountServiceProvider)!.oefeningCount, 4);
      expect(
        student.read(accountServiceProvider)!.className,
        '6WEWI',
        reason: 'the write read the doc as the teacher left it',
      );

      accounts.hold!.complete();
      accounts.hold = null;
      async.flushMicrotasks();
      expect(
        student.read(accountServiceProvider)!.oefeningCount,
        4,
        reason: 'the tick read the doc from before the write',
      );

      // The next tick brings the doc as stored.
      async.elapse(kCosmosAuthoredPollInterval);
      expect(student.read(accountServiceProvider)!.oefeningCount, 4);
      student.dispose();
      teacher.dispose();
    });
  });

  test('a first sign-in whose profile create fails tries again on its own '
      'timer until it works (#7), and then stops', () {
    fakeAsync((async) {
      store.docs.clear();
      accounts.failCreates = 2;
      final student = app(async, who: _student);
      expect(student.read(accountServiceProvider), isNull);

      async.elapse(AccountService.ensureProfileRetry);
      expect(student.read(accountServiceProvider), isNull);
      expect(store.docs, isEmpty);

      async.elapse(AccountService.ensureProfileRetry);
      expect(store.docs[_uid], isNotNull);
      expect(
        student.read(accountServiceProvider)?.firstName,
        'Sam',
        reason: 'the create is the state at once',
      );

      final reads = store.reads;
      async.elapse(AccountService.ensureProfileRetry * 10);
      expect(store.reads, reads, reason: 'no retries after it worked');
      student.dispose();
    });
  });
}
