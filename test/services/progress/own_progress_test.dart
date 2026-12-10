// #387 — the signed-in student's own progress is not polled. Only the
// student's own actions write it (an oefening, a reset, an import), all
// through `ProgressService`; while the student does nothing it cannot
// change. Before, the shell's XP and the Leerpad each polled the whole
// `progress` partition every 5 s (~12 KB a time), and the session bar the
// doc of its subgoal.
//
//   - `watchAll` reads once, for every stream at the same time, and never
//     again on a timer;
//   - every write of the app patches that copy at once, without a read;
//   - a read that a write overtook is read again; a read that fails is
//     tried again until one works, and then no more;
//   - after the last listener (the sign-out) the copy is gone, and the next
//     sign-in reads again.

import 'dart:async';

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/services/progress/progress.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';

const String _uid = 'u1';

Map<String, dynamic> _doc(String goalId, double progress) => {
  'id': '${_uid}_$goalId',
  'uid': _uid,
  'goalId': goalId,
  'progress': progress,
};

Map<String, double> _byGoal(List<Progress> all) => {
  for (final p in all) p.goalID: p.progress,
};

/// A `progress` container whose queries can be held — the answer is what
/// was stored when the query went out — or made to fail.
class _Gate implements CosmosContainer {
  _Gate(this.inner);

  final CosmosContainer inner;
  Completer<void>? hold;
  int failures = 0;
  int queries = 0;

  @override
  Future<List<Map<String, dynamic>>> query(
    String sql, {
    Map<String, Object?> parameters = const {},
    Object? partitionKey,
    bool crossPartition = false,
  }) async {
    queries++;
    if (failures > 0) {
      failures--;
      throw CosmosException(503, 'unavailable');
    }
    final answer = await inner.query(
      sql,
      parameters: parameters,
      partitionKey: partitionKey,
      crossPartition: crossPartition,
    );
    final held = hold;
    if (held != null) await held.future;
    return answer;
  }

  @override
  Future<Map<String, dynamic>> upsert(
    Map<String, Object?> doc, {
    required Object partitionKey,
  }) => inner.upsert(doc, partitionKey: partitionKey);

  @override
  Future<Map<String, dynamic>?> read(
    String id, {
    required Object partitionKey,
  }) => inner.read(id, partitionKey: partitionKey);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late InMemoryCosmos progress;
  late ProgressService service;

  setUp(() {
    progress = InMemoryCosmos([_doc('s1', 0.5)]);
    service = ProgressService(
      container: progress.container,
      historyContainer: InMemoryCosmos().container,
      getUid: () => _uid,
    );
  });

  test('read once for every stream at the same time, and never again on a '
      'timer', () {
    fakeAsync((async) {
      final shell = <Map<String, double>>[];
      final leerpad = <Map<String, double>>[];
      final bar = <double?>[];
      final subs = [
        service.watchAll().listen((all) => shell.add(_byGoal(all))),
        service.watchAll().listen((all) => leerpad.add(_byGoal(all))),
        service.streamByGoalId('s1').listen((p) => bar.add(p?.progress)),
      ];
      async.flushMicrotasks();
      expect(shell, [
        {'s1': 0.5},
      ]);
      expect(leerpad, shell);
      expect(bar, [0.5]);
      expect(progress.reads, 1, reason: 'one read for the three of them');

      // An hour of an idle student.
      async.elapse(const Duration(hours: 1));
      expect(progress.reads, 1, reason: 'nothing is polled');
      expect(debugRunningPolls()[kCosmosPollInterval], isNull);
      expect(shell, hasLength(1));
      for (final s in subs) {
        s.cancel();
      }
      async.flushMicrotasks();
    });
  });

  test('every write of the app reaches every stream at once, without a '
      'read', () {
    fakeAsync((async) {
      final shell = <Map<String, double>>[];
      final bar = <double?>[];
      final subs = [
        service.watchAll().listen((all) => shell.add(_byGoal(all))),
        service.streamByGoalId('s2').listen((p) => bar.add(p?.progress)),
      ];
      async.flushMicrotasks();
      final reads = progress.reads;

      // The conductor after a graded answer: a new subgoal doc, then the
      // one already there.
      service.upsert(Progress(goalID: 's2', progress: 0.25));
      async.flushMicrotasks();
      expect(shell.last, {'s1': 0.5, 's2': 0.25});
      expect(bar.last, 0.25);
      service.upsert(Progress(goalID: 's1', progress: 1.0));
      async.flushMicrotasks();
      expect(shell.last, {'s1': 1.0, 's2': 0.25});

      // A reset of one subgoal, then of everything (Options).
      service.deleteForGoal('s2');
      async.flushMicrotasks();
      expect(shell.last, {'s1': 1.0});
      expect(bar.last, isNull);
      service.deleteAllForCurrentUser();
      async.flushMicrotasks();
      expect(shell.last, isEmpty);

      // What the streams show is what is stored.
      service.upsert(Progress(goalID: 's3', progress: 0.75));
      async.flushMicrotasks();
      expect(shell.last, {'s3': 0.75});
      expect(
        _byGoal(progress.docs.values.map(Progress.fromCosmos).toList()),
        shell.last,
      );
      // The writes read only what they read themselves (the history's
      // before-value, the ids to delete): never the copy again.
      final ownReads = progress.reads - reads;
      expect(ownReads, lessThanOrEqualTo(5));
      async.elapse(const Duration(minutes: 30));
      expect(progress.reads - reads, ownReads);
      for (final s in subs) {
        s.cancel();
      }
      async.flushMicrotasks();
    });
  });

  test('a write that lands while the first read is out: read again, so the '
      'write is not lost', () {
    fakeAsync((async) {
      final gate = _Gate(progress.container);
      final service = ProgressService(
        container: gate,
        historyContainer: InMemoryCosmos().container,
        getUid: () => _uid,
      );
      final values = <Map<String, double>>[];
      gate.hold = Completer<void>();
      final sub = service.watchAll().listen((all) => values.add(_byGoal(all)));
      async.flushMicrotasks();
      expect(gate.queries, 1);

      // Written while that read is out: the read hands back what was
      // stored before, and the copy it would patch is not there yet.
      service.upsert(
        Progress(goalID: 's2', progress: 0.25),
        recordHistory: false,
      );
      async.flushMicrotasks();
      gate.hold!.complete();
      gate.hold = null;
      async.flushMicrotasks();

      expect(gate.queries, 2, reason: 'read again after the write');
      expect(values, [
        {'s1': 0.5, 's2': 0.25},
      ]);
      sub.cancel();
      async.flushMicrotasks();
    });
  });

  test('a read that fails is an error, tried again after a while until one '
      'works, and then no more', () {
    fakeAsync((async) {
      final gate = _Gate(progress.container)..failures = 2;
      final service = ProgressService(
        container: gate,
        historyContainer: InMemoryCosmos().container,
        getUid: () => _uid,
      );
      final values = <Map<String, double>>[];
      final sub = service.watchAll().listen((all) => values.add(_byGoal(all)));
      async.flushMicrotasks();
      expect(gate.queries, 1);
      expect(values, isEmpty);

      async.elapse(ProgressService.retryAfter);
      expect(gate.queries, 2);
      expect(values, isEmpty);
      async.elapse(ProgressService.retryAfter);
      expect(gate.queries, 3);
      expect(values, [
        {'s1': 0.5},
      ]);

      async.elapse(const Duration(minutes: 30));
      expect(gate.queries, 3, reason: 'no poll once a read worked');
      sub.cancel();
      async.flushMicrotasks();
    });
  });

  test('after the last stream goes (the sign-out) the copy is dropped; the '
      'next sign-in reads what is stored then', () {
    fakeAsync((async) {
      final first = <Map<String, double>>[];
      final sub = service.watchAll().listen((all) => first.add(_byGoal(all)));
      async.flushMicrotasks();
      sub.cancel();
      async.flushMicrotasks();

      // Meanwhile on another laptop.
      progress.upsert(_doc('s1', 1.0));

      final again = <Map<String, double>>[];
      final sub2 = service.watchAll().listen((all) => again.add(_byGoal(all)));
      async.flushMicrotasks();
      expect(first, [
        {'s1': 0.5},
      ]);
      expect(again, [
        {'s1': 1.0},
      ]);
      expect(progress.reads, 2);
      sub2.cancel();
      async.flushMicrotasks();
    });
  });
}
