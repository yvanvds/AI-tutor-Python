import 'dart:async';

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/badges/earned_badges.dart';
import 'package:ai_tutor_python/services/student_state/student_calibration.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account.dart';

/// The signed-in user's account doc, and the writes to accounts.
///
/// Who writes the doc decides how this app follows it (#387). The student's
/// own app writes most of it — the calibration and the oefening counter
/// after each graded answer, the badges, the streak, the target goal — and
/// sets [state] from each of those writes at once, without a read. What the
/// teacher writes on it — the API key permission (`mayUseGlobalKey`), the
/// class, a badge — is rare, and is read every
/// [kCosmosAuthoredPollInterval] with `If-None-Match`: a tick that finds the
/// doc as it was brings back no body.
class AccountService extends Notifier<Account?> {
  AccountService({CosmosContainer? container}) : _containerOverride = container;

  final CosmosContainer? _containerOverride;

  StreamSubscription<({Account? account, int ownWrites})>? _accountSub;

  /// The profile create of a first sign-in that failed is tried again after
  /// this long (#7), until it works: not a poll of the doc.
  static const Duration ensureProfileRetry = kCosmosPollInterval;
  Timer? _ensureProfileTimer;

  bool _disposed = false;

  /// This app's writes to the signed-in user's doc that landed, counted so
  /// a poll that read the doc before one of them does not put the older doc
  /// back over it (#387).
  int _ownWrites = 0;

  /// The `_etag` the last of those writes left on the doc, when Cosmos said:
  /// the poll asks with it, so a doc nobody else wrote since is a "not
  /// modified" and not the whole doc again (#387).
  String? _ownEtag;

  /// Whose doc [state] is: set with every sign-in and sign-out, so a write
  /// can tell its own doc without asking [ref] — which an instance made
  /// outside a provider, as the tests make the teacher's app, does not
  /// have.
  String? _signedInUid;

  CosmosContainer get _container =>
      _containerOverride ?? CosmosPaths.accounts();

  @override
  Account? build() {
    ref.listen<AccountIdentity?>(
      authServiceProvider,
      (_, identity) => _onAuthChanged(identity),
      fireImmediately: true,
    );
    ref.onDispose(() {
      _disposed = true;
      _accountSub?.cancel();
      _ensureProfileTimer?.cancel();
    });
    return null;
  }

  String? get currentUid => ref.read(authServiceProvider)?.oid;

  // --- AUTH-DRIVEN LIFECYCLE ----------------------------------------------

  void _onAuthChanged(AccountIdentity? identity) {
    _signedInUid = identity?.oid;
    _accountSub?.cancel();
    _accountSub = null;
    _ensureProfileTimer?.cancel();
    _ensureProfileTimer = null;

    if (identity == null) {
      state = null;
      return;
    }

    unawaited(_ensureProfileGuarded(identity));

    _accountSub = _watchAccount(identity.oid).listen((read) {
      // Read before one of this app's own writes landed: [state] has the
      // newer doc already.
      if (read.ownWrites != _ownWrites) return;
      final account = read.account;
      state = account;
      // First sign-in with Cosmos unreachable (#7): the profile create
      // failed, so the account doc never appears and `main.dart` would sit
      // on its spinner forever. Retry the create when the first read comes
      // back empty; a retry that fails again schedules the next.
      if (account == null && _ensureProfileFailed) {
        unawaited(_ensureProfileGuarded(identity));
      }
    });
  }

  bool _ensureProfileFailed = false;
  bool _ensureProfileInFlight = false;

  Future<void> _ensureProfileGuarded(AccountIdentity identity) async {
    if (_ensureProfileInFlight) return;
    _ensureProfileInFlight = true;
    try {
      await _ensureProfile(identity);
      _ensureProfileFailed = false;
    } catch (e) {
      debugPrint('AccountService: ensureProfile failed, will retry: $e');
      _ensureProfileFailed = true;
      // The doc's own poll is five minutes apart and says nothing while the
      // doc is still missing (#387): the retry keeps its own time.
      _ensureProfileTimer?.cancel();
      _ensureProfileTimer = Timer(ensureProfileRetry, () {
        _ensureProfileTimer = null;
        if (_disposed || currentUid != identity.oid) return;
        unawaited(_ensureProfileGuarded(identity));
      });
    } finally {
      _ensureProfileInFlight = false;
    }
  }

  Future<void> _ensureProfile(AccountIdentity identity) async {
    final existing = await getAccount(identity.oid);
    if (existing != null) return;
    await upsertAccount(
      uid: identity.oid,
      firstName: identity.firstName,
      lastName: identity.lastName,
      email: identity.email,
    );
  }

  // --- READS --------------------------------------------------------------

  Future<Account?> getAccount(String uid) async {
    final doc = await safeCosmos(() => _container.read(uid, partitionKey: uid));
    if (doc == null) return null;
    return Account.fromMap(doc);
  }

  Future<Account?> getMyAccount() async {
    final uid = currentUid;
    if (uid == null) return null;
    return getAccount(uid);
  }

  /// The account doc of [uid]: read now, then every
  /// [kCosmosAuthoredPollInterval] with `If-None-Match` (#387) — what the
  /// teacher writes on it is rare, and what this app writes it knows
  /// already.
  Stream<Account?> watchAccount(String uid) =>
      _watchAccount(uid).map((read) => read.account);

  /// [watchAccount], each doc with the count of this app's own writes when
  /// it was read. Once the poll has a doc, and one of those writes landed
  /// since, it asks with the `_etag` that write left: the doc as this app
  /// wrote it — the doc as it read it for the write, with its changes — is
  /// newer than the one the poll read, so "not modified" means nobody else
  /// wrote it since.
  Stream<({Account? account, int ownWrites})> _watchAccount(String uid) {
    var atRead = _ownWrites;
    // This app's own writes the poll's ETag already covers.
    var covered = _ownWrites;
    return authoredPollingRead<({Account? account, int ownWrites})>(
      (etag) {
        atRead = _ownWrites;
        final own = _ownEtag;
        final ask =
            etag != null &&
                uid == _signedInUid &&
                covered != atRead &&
                own != null
            ? own
            : etag;
        return _container.readIfNoneMatch(
          uid,
          partitionKey: uid,
          ifNoneMatch: ask,
        );
      },
      (doc) {
        covered = atRead;
        return (
          account: doc == null ? null : Account.fromMap(doc),
          ownWrites: atRead,
        );
      },
      topic: 'account/$uid',
    );
  }

  Stream<Account?> watchMyAccount() {
    final uid = currentUid;
    if (uid == null) return Stream<Account?>.value(null);
    return watchAccount(uid);
  }

  /// Whether [uid] may use the school's key: what the teacher sets, so on
  /// the cadence of [watchAccount] (#387).
  Stream<bool> watchMayUseGlobalKey(String uid) =>
      watchAccount(uid).map((account) => account?.mayUseGlobalKey ?? false);

  Stream<bool> watchMyMayUseGlobalKey() {
    final uid = currentUid;
    if (uid == null) return Stream<bool>.value(false);
    return watchMayUseGlobalKey(uid);
  }

  /// Every account, for the teacher's pages: fetched again only when the
  /// stamp across every partition moved (#387).
  Stream<List<Account>> streamAllAccounts() => livePollingStream(
    _fetchAllAccounts,
    changeStamp: () => CosmosChangeStamp.readAcross(_container),
  );

  Future<List<Account>> getAllAccounts() => safeCosmos(_fetchAllAccounts);

  // --- WRITES -------------------------------------------------------------

  Future<void> upsertAccount({
    required String uid,
    required String firstName,
    required String lastName,
    required String email,
  }) async {
    final existing = await safeCosmos(
      () => _container.read(uid, partitionKey: uid),
    );
    final nowIso = DateTime.now().toUtc().toIso8601String();
    // Everything else already on the doc stays as it is (#217): a rewrite
    // of the profile must never drop the calibration, the streak or — since
    // it only ever goes up — the oefening counter.
    final doc = <String, Object?>{
      ...?existing,
      'id': uid,
      'uid': uid,
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'targetGoal': existing?['targetGoal'] ?? '',
      'mayUseGlobalKey': existing?['mayUseGlobalKey'] ?? false,
      'className': existing?['className'] ?? '',
      'createdAt': existing?['createdAt'] ?? nowIso,
      'updatedAt': nowIso,
    };
    final stored = await safeCosmos(
      () => _container.upsert(doc, partitionKey: uid),
    );
    _wroteOwn(uid, doc, etag: stored['_etag']);
  }

  Future<void> setTargetGoal({required String targetGoal}) async {
    final uid = currentUid;
    if (uid == null) throw StateError('No authenticated user.');
    await _patch(uid, {'targetGoal': targetGoal});
  }

  Future<void> setMayUseGlobalKey({
    required String uid,
    required bool value,
  }) async {
    await _patch(uid, {'mayUseGlobalKey': value});
  }

  /// Assigns a student to a class/group on the Students page (#86).
  /// An empty (or whitespace-only) [className] clears the assignment.
  Future<void> setClassName({
    required String uid,
    required String className,
  }) async {
    await _patch(uid, {'className': className.trim()});
  }

  /// Remembers on the current user's account doc that the student chose
  /// [subgoalId] in the Leerpad (#400): the next walk starts there, also
  /// after a restart and on another computer. Every other write on the doc
  /// — this app's, the teacher's, an older build's — keeps the field, as
  /// they all write the doc as they read it.
  ///
  /// Throws when it could not be stored: a session started on a choice that
  /// is not there would open on another subgoal.
  Future<void> setChosenSubgoal(String subgoalId) async {
    final uid = currentUid;
    if (uid == null) throw StateError('No authenticated user.');
    var stored = false;
    await _patchWith(uid, (doc) {
      stored = true;
      return {'chosenSubgoalId': subgoalId};
    });
    if (!stored) throw StateError('No account doc.');
  }

  /// Forgets the subgoal the student chose (#400): after a reset of all
  /// progress the path starts at its beginning. Nothing is written when
  /// there is none.
  Future<void> clearChosenSubgoal() async {
    final uid = currentUid;
    if (uid == null) return;
    await _patchWith(
      uid,
      (doc) => doc['chosenSubgoalId'] == null
          ? const {}
          : const {'chosenSubgoalId': null},
    );
  }

  /// Persists the calibration substructure on the current user's account
  /// doc. Called by the conductor after every graded answer, and by a
  /// progress reset or archive import.
  ///
  /// [countOefening] also counts one oefening (#217) in the same write: the
  /// conductor sets it on the first graded answer to a question, never on a
  /// follow-up. The count is taken from the doc as it is read for the write,
  /// not from the polled [state], so an answer given before the last poll
  /// came back still adds one to what is stored. Without it the counter is
  /// left as it is — a reset or an import does not touch it.
  Future<void> setCalibration(
    StudentCalibration calibration, {
    bool countOefening = false,
  }) async {
    final uid = currentUid;
    if (uid == null) return;
    await _patchWith(
      uid,
      (doc) => {
        'calibration': calibration.toJson(),
        if (countOefening) 'oefeningCount': oefeningCountOf(doc) + 1,
      },
    );
  }

  /// Records the badge tiers the rules reach now (#220) — badge id → tier —
  /// on the current user's account doc, merged into what is stored there:
  /// a tier only ever goes up, and every other entry and field stays
  /// (`mergeBadgeTiers`). Returns what the write did — the badges that went
  /// up, and whether the doc had no `badges` yet — so the caller announces
  /// exactly what this write raised, also when another laptop got there
  /// first. Nothing is written when nothing goes up; `null` without a
  /// signed-in user or an account doc.
  ///
  /// [granted]: the medals of the class podium the student holds (#221),
  /// stored in the same write when they are new or better.
  Future<BadgeAward?> awardBadges(
    Map<String, int> tiers, {
    DateTime? now,
    Map<String, EarnedBadge> granted = const {},
  }) async {
    final uid = currentUid;
    if (uid == null) return null;
    BadgeAward? award;
    await _patchWith(uid, (doc) {
      final merged = mergeBadgeTiers(
        doc['badges'],
        tiers,
        now: now ?? DateTime.now().toUtc(),
        granted: granted,
      );
      award = merged;
      return merged.changed ? {'badges': merged.badges} : const {};
    });
    return award;
  }

  /// The teacher gives student [uid] the badge [badgeId] once more (#221):
  /// its `count` goes up by one on the student's account doc, with `earnedAt`
  /// now and `awardedBy: teacher`; every other badge and field stays
  /// (`addTeacherAward`). The student's app announces it at the next tick
  /// of its account poll, within [kCosmosAuthoredPollInterval] (#387).
  /// Returns the new count; `null` when the student has no account doc.
  /// Throws when Cosmos does not answer.
  Future<int?> awardTeacherBadge({
    required String uid,
    required String badgeId,
    DateTime? now,
  }) async {
    int? count;
    await _patchWith(uid, (doc) {
      final next = addTeacherAward(
        doc['badges'],
        badgeId,
        now: now ?? DateTime.now().toUtc(),
      );
      count = next.count;
      return {'badges': next.badges};
    });
    return count;
  }

  /// Records on the current user's account doc that the teacher's badges in
  /// [seen] (badge id → count) were announced (#221), so no other laptop of
  /// the student announces them again. Never lowers what is stored.
  Future<void> markTeacherBadgesSeen(Map<String, int> seen) async {
    final uid = currentUid;
    if (uid == null || seen.isEmpty) return;
    await _patchWith(uid, (doc) {
      final next = withTeacherBadgesSeen(doc['badges'], seen);
      return next == null ? const {} : {'badges': next};
    });
  }

  /// Records that the current user had a successful tutor turn "today".
  /// Implements the streak counter from issue #10 (option c): one int +
  /// one timestamp stored on the account doc, with a 36-hour grace window
  /// so a single missed day doesn't reset the streak.
  ///
  /// - Same UTC day as `streakLastAt`: no-op.
  /// - Within 36 h of `streakLastAt`: increment.
  /// - Otherwise (or no prior): reset to 1.
  Future<void> registerSessionTurn({DateTime? now}) async {
    final uid = currentUid;
    if (uid == null) return;
    final acc = state;
    if (acc == null) return;

    final ts = (now ?? DateTime.now()).toUtc();
    final last = acc.streakLastAt?.toUtc();

    if (last != null &&
        last.year == ts.year &&
        last.month == ts.month &&
        last.day == ts.day) {
      return;
    }

    final next = (last != null && ts.difference(last).inHours <= 36)
        ? acc.streakDays + 1
        : 1;

    await _patch(uid, {
      'streakDays': next,
      'streakLastAt': ts.toIso8601String(),
    });
  }

  Future<void> deleteAccountDoc(String uid) async {
    await safeCosmos(() => _container.delete(uid, partitionKey: uid));
  }

  // --- HELPERS ------------------------------------------------------------

  Future<void> _patch(String uid, Map<String, Object?> changes) =>
      _patchWith(uid, (_) => changes);

  /// The read-modify-writes of this app, one after the other (#220): the
  /// badge write after a graded answer must not read the doc before the
  /// calibration write in front of it has landed and then write the old
  /// `oefeningCount` back. A failed write does not hold up the next.
  Future<void> _writes = Future<void>.value();

  /// How often [_patchWith] reads and writes in all when other apps keep
  /// writing the doc between its read and its replace (#223).
  @visibleForTesting
  static const int maxPatchAttempts = 4;

  /// Read-modify-write of the account doc: [changes] sees the doc as read
  /// and returns the fields to set; every other field stays as it is. An
  /// empty map writes nothing.
  ///
  /// The write queue above orders the writes of this app, not those of two
  /// apps (#223): the teacher's badge, or the student's other laptop, can
  /// land between this read and this replace. So the replace carries the
  /// `_etag` of the doc as read; such a write makes it fail with a 412
  /// instead of being overwritten, and [changes] runs again on the doc as it
  /// is now — it is a pure function of that doc, so that is safe. After
  /// [maxPatchAttempts] the 412 surfaces like any failed write.
  Future<void> _patchWith(
    String uid,
    Map<String, Object?> Function(Map<String, dynamic> doc) changes,
  ) {
    final run = _writes.then((_) async {
      Map<String, dynamic>? sent;
      for (var attempt = 1; ; attempt++) {
        final doc = await safeCosmos(
          () => _container.read(uid, partitionKey: uid),
        );
        if (doc == null) return;
        // The client replays a replace whose answer got lost; when the first
        // one did land, the replay meets this write's own etag. The doc is
        // then what this write sent: done, not to be applied twice.
        if (sent != null && _sameFields(doc, sent)) {
          _wroteOwn(uid, doc, etag: doc['_etag']);
          return;
        }
        final set = changes(doc);
        if (set.isEmpty) return;
        final etag = doc['_etag'];
        doc.addAll(set);
        doc['updatedAt'] = DateTime.now().toUtc().toIso8601String();
        sent = doc;
        try {
          final stored = await safeCosmos(
            () => _container.replace(
              uid,
              doc,
              partitionKey: uid,
              ifMatch: etag is String ? etag : null,
            ),
          );
          _wroteOwn(uid, doc, etag: stored['_etag']);
          return;
        } on CosmosException catch (e) {
          if (!e.isPreconditionFailed || attempt >= maxPatchAttempts) {
            rethrow;
          }
          debugPrint(
            'AccountService: the account doc changed under write '
            '$attempt; reading it again.',
          );
        }
      }
    });
    _writes = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// After a write of [doc] to [uid]'s account: when that is the signed-in
  /// user, [state] is that doc at once (#387) — the XP after an oefening,
  /// a badge, the streak — not five minutes later. [doc] is the whole doc
  /// as written: the doc as read for the write, with the changes on it;
  /// [etag] the `_etag` Cosmos gave it, if it said.
  void _wroteOwn(String uid, Map<String, Object?> doc, {Object? etag}) {
    if (_disposed || uid != _signedInUid) return;
    _ownWrites++;
    _ownEtag = etag is String ? etag : null;
    state = Account.fromMap(Map<String, dynamic>.of(doc));
  }

  /// Whether [a] and [b] hold the same fields, Cosmos' own (`_etag`, `_ts`…)
  /// aside.
  static bool _sameFields(Map<String, dynamic> a, Map<String, dynamic> b) {
    Map<String, dynamic> own(Map<String, dynamic> d) =>
        Map.of(d)..removeWhere((k, _) => k.startsWith('_'));
    return const DeepCollectionEquality().equals(own(a), own(b));
  }

  Future<List<Account>> _fetchAllAccounts() async {
    final docs = await _container.query(
      'SELECT * FROM c',
      crossPartition: true,
    );
    final accounts = docs.map(Account.fromMap).toList();
    accounts.sort((a, b) {
      final ad = a.createdAt;
      final bd = b.createdAt;
      if (ad == null && bd == null) return 0;
      if (ad == null) return 1;
      if (bd == null) return -1;
      return bd.compareTo(ad);
    });
    return accounts;
  }
}

// Provider declared here so importing account_service.dart is sufficient.
final accountServiceProvider = NotifierProvider<AccountService, Account?>(
  AccountService.new,
);
