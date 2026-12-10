// Reads/writes the `progress` Cosmos container. Composite doc id
// `${uid}_${goalId}` with partition key = uid.
//
// Under the LO-belief redesign, the `progress` doc is a derived cache: its
// `progress: 0.0..1.0` value is recomputed from per-LO beliefs whenever any
// constituent belief changes. Source of truth for student state lives in
// `lo_beliefs` and `accounts/{uid}.calibration`.
//
// Also owns the `progress_history` time-series writes: every successful
// `upsert` that actually changes the persisted `progress` value emits one
// sample doc to `progress_history`. History writes are best-effort — a
// failure there logs and continues so the user-visible progress update
// still succeeds.
//
// The signed-in student's own progress is not polled (#387). Only the
// student's own actions write it — an oefening, a reset, an import — and
// all of them through this service; while the student does nothing, it
// cannot change. So [ProgressService.watchAll] reads it once and hands out
// one copy, which every write of this app patches: the shell's XP, the
// Leerpad and the session bar move the moment the write lands. The
// teacher's views of a student, on another machine, do poll — gated by the
// change stamp of the student's partition ([livePollingStream]).

import 'dart:async';

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_doc_id.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'progress.dart';
import 'progress_sample.dart';

class ProgressService {
  ProgressService({
    CosmosContainer? container,
    CosmosContainer? historyContainer,
    required this._getUid,
  }) : _containerOverride = container,
       _historyContainerOverride = historyContainer;

  final CosmosContainer? _containerOverride;
  final CosmosContainer? _historyContainerOverride;
  final String? Function() _getUid;

  CosmosContainer get _container =>
      _containerOverride ?? CosmosPaths.progress();

  CosmosContainer get _historyContainer =>
      _historyContainerOverride ?? CosmosPaths.progressHistory();

  String get _uid {
    final uid = _getUid();
    if (uid == null) throw StateError('No authenticated user.');
    return uid;
  }

  Future<List<Progress>> getAll() {
    final uid = _uid;
    return safeCosmos(() => _fetchAll(uid));
  }

  // ---- the signed-in student's own progress (#387) -------------------------

  /// The uid [_mine] belongs to.
  String? _mineUid;

  /// The student's progress docs as this app knows them: read once, then
  /// patched by each write; `null` until the read is back.
  List<Progress>? _mine;

  /// Every change of [_mine], for the streams [watchAll] handed out.
  final StreamController<({String uid, List<Progress> progress})> _mineChanges =
      StreamController.broadcast(sync: true);

  /// How many streams of [watchAll] are listened to. When the last one goes
  /// — the sign-out — [_mine] is dropped, and the next sign-in reads again.
  int _watchers = 0;

  /// The read of [_mine] in flight.
  Future<void>? _loading;

  /// A read that failed is tried again after this long, while anyone
  /// watches. Not a poll: it stops at the first read that works.
  static const Duration retryAfter = kCosmosPollInterval;
  Timer? _retry;

  /// This app's writes to the student's own progress, counted so a read that
  /// one of them overtook is read again.
  int _writes = 0;

  /// The signed-in student's progress docs (#387): what is stored when the
  /// first listener comes, then again after every write of this app —
  /// [upsert], [delete], [deleteForGoal], [deleteAllForCurrentUser] — at
  /// once, without a read. No timer: nothing else writes a student's
  /// progress while the student is not working. One copy for every stream:
  /// the shell's XP, the Leerpad and the session bar read the same.
  ///
  /// A read that fails is an error on the stream (which
  /// [safeCosmosStream] logs), and is tried again after [retryAfter].
  Stream<List<Progress>> watchAll() {
    final uid = _uid;
    late final StreamController<List<Progress>> out;
    StreamSubscription<({String uid, List<Progress> progress})>? sub;
    out = StreamController<List<Progress>>(
      onListen: () {
        // Another student than the copy is of (a sign-in without a
        // sign-out in between): start over.
        if (_mineUid != uid) _forgetMine(uid);
        _watchers++;
        sub = _mineChanges.stream
            .where((change) => change.uid == uid)
            .listen(
              (change) => out.add(change.progress),
              onError: out.addError,
            );
        final mine = _mine;
        if (mine != null) {
          out.add(mine);
        } else {
          _loadMine(uid);
        }
      },
      onCancel: () {
        _watchers--;
        if (_watchers <= 0) _forgetMine(null);
        return sub?.cancel();
      },
    );
    return safeCosmosStream(out.stream);
  }

  Future<Progress?> getByGoalId(String goalID) {
    final uid = _uid;
    return safeCosmos(() => _fetchOne(uid, goalID));
  }

  /// The signed-in student's progress doc of [goalID], from [watchAll]'s
  /// copy: no read of its own, no timer (#387).
  Stream<Progress?> streamByGoalId(String goalID) =>
      watchAll().map((all) => all.where((p) => p.goalID == goalID).firstOrNull);

  void _forgetMine(String? uid) {
    _mineUid = uid;
    _mine = null;
    _loading = null;
    _retry?.cancel();
    _retry = null;
  }

  void _setMine(String uid, List<Progress> progress) {
    _mine = List.unmodifiable(progress);
    _mineChanges.add((uid: uid, progress: _mine!));
  }

  /// Reads the student's progress into [_mine], unless a read is under way.
  void _loadMine(String uid) {
    if (_loading != null) return;
    _retry?.cancel();
    _retry = null;
    late final Future<void> loading;
    bool current() => _mineUid == uid && identical(_loading, loading);
    loading = () async {
      try {
        while (true) {
          final writes = _writes;
          final progress = await safeCosmos(() => _fetchAll(uid));
          if (!current()) return;
          // A write of this app landed while the read was out: it may or
          // may not be in it, and [_mine] could not be patched yet.
          if (writes != _writes) continue;
          _setMine(uid, progress);
          return;
        }
      } catch (error, stack) {
        if (!current()) return;
        _mineChanges.addError(error, stack);
        _retry = Timer(retryAfter, () {
          _retry = null;
          if (_mineUid == uid && _watchers > 0) _loadMine(uid);
        });
      } finally {
        if (identical(_loading, loading)) _loading = null;
      }
    }();
    _loading = loading;
  }

  /// [write], then [change] applied to [_mine] (#387). A write that fails
  /// may have landed in part: the copy is read again.
  Future<void> _writeMine(
    String uid,
    Future<void> Function() write,
    List<Progress> Function(List<Progress> mine) change,
  ) async {
    try {
      await write();
    } catch (_) {
      // A read under way reads again ([_writes]); else one starts.
      _writes++;
      if (_mineUid == uid && _watchers > 0) _loadMine(uid);
      rethrow;
    }
    _writes++;
    final mine = _mine;
    if (mine != null && _mineUid == uid) _setMine(uid, change(mine));
  }

  /// [mine] with [doc] in the place of the doc of its goal, or added.
  static List<Progress> _withDoc(List<Progress> mine, Progress doc) {
    final out = <Progress>[];
    var replaced = false;
    for (final p in mine) {
      if (p.goalID == doc.goalID) {
        out.add(doc);
        replaced = true;
      } else {
        out.add(p);
      }
    }
    if (!replaced) out.add(doc);
    return out;
  }

  /// Upserts the `progress` doc. When [recordHistory] is true (the default)
  /// and the persisted `progress` value actually changed, also writes a
  /// `progress_history` sample tagged with [quality]. Pass
  /// `recordHistory: false` for derived writes such as the root-goal
  /// recompute, where sampling would just duplicate the child trajectories.
  Future<void> upsert(
    Progress p, {
    AnswerQuality? quality,
    bool recordHistory = true,
  }) async {
    final uid = _uid;

    Progress? previous;
    if (recordHistory) {
      try {
        previous = await safeCosmos(() => _fetchOne(uid, p.goalID));
      } catch (e) {
        debugPrint('ProgressService: pre-read for history failed: $e');
      }
    }

    final doc = p.toMap(uid: uid);
    await _writeMine(
      uid,
      () => safeCosmos(() => _container.upsert(doc, partitionKey: uid)),
      (mine) => _withDoc(mine, Progress.fromCosmos(doc)),
    );

    if (!recordHistory) return;
    if (previous != null && previous.progress == p.progress) return;

    await _writeHistorySample(uid: uid, progress: p, quality: quality);
  }

  /// Writes [samples] into `progress_history` for the signed-in user. Each
  /// gets a fresh doc id, so the caller is responsible for having cleared
  /// whatever it is replacing — the progress import in the Options panel
  /// (#32) wipes first.
  Future<void> importHistory(List<ProgressSample> samples) async {
    final uid = _uid;
    if (samples.isEmpty) return;
    await safeCosmos(() async {
      for (final sample in samples) {
        await _historyContainer.create(
          sample.toMap(uid: uid),
          partitionKey: uid,
        );
      }
    });
  }

  Future<void> delete(String goalID) async {
    final uid = _uid;
    await _writeMine(
      uid,
      () => safeCosmos(
        () => _container.delete(
          CosmosDocId.progress(uid, goalID),
          partitionKey: uid,
        ),
      ),
      (mine) => [
        for (final p in mine)
          if (p.goalID != goalID) p,
      ],
    );
  }

  Future<void> deleteAllForCurrentUser() async {
    final uid = _uid;
    await _writeMine(uid, () => _deleteAll(uid), (_) => const []);
  }

  Future<void> _deleteAll(String uid) async {
    await safeCosmos(() async {
      final progressDocs = await _container.query(
        'SELECT c.id FROM c WHERE c.uid = @uid',
        parameters: {'@uid': uid},
        partitionKey: uid,
      );
      for (final doc in progressDocs) {
        final id = doc['id'] as String?;
        if (id == null) continue;
        await _container.delete(id, partitionKey: uid);
      }
      final historyDocs = await _historyContainer.query(
        'SELECT c.id FROM c WHERE c.uid = @uid',
        parameters: {'@uid': uid},
        partitionKey: uid,
      );
      for (final doc in historyDocs) {
        final id = doc['id'] as String?;
        if (id == null) continue;
        await _historyContainer.delete(id, partitionKey: uid);
      }
    });
  }

  /// Removes the current user's `progress` doc and every `progress_history`
  /// sample for a single goal (issue #25, granular reset). Missing docs are
  /// not an error.
  Future<void> deleteForGoal(String goalID) async {
    final uid = _uid;
    await _writeMine(
      uid,
      () => _deleteForGoal(uid, goalID),
      (mine) => [
        for (final p in mine)
          if (p.goalID != goalID) p,
      ],
    );
  }

  Future<void> _deleteForGoal(String uid, String goalID) async {
    await safeCosmos(() async {
      final existing = await _container.read(
        CosmosDocId.progress(uid, goalID),
        partitionKey: uid,
      );
      if (existing != null) {
        await _container.delete(
          CosmosDocId.progress(uid, goalID),
          partitionKey: uid,
        );
      }
      final historyDocs = await _historyContainer.query(
        'SELECT c.id FROM c WHERE c.uid = @uid AND c.goalId = @goalId',
        parameters: {'@uid': uid, '@goalId': goalID},
        partitionKey: uid,
      );
      for (final doc in historyDocs) {
        final id = doc['id'] as String?;
        if (id == null) continue;
        await _historyContainer.delete(id, partitionKey: uid);
      }
    });
  }

  // ---- teacher-scoped reads -----------------------------------------------

  Future<Map<String, List<Progress>>> getAllProgress() {
    return safeCosmos(_fetchAllCrossPartition);
  }

  /// Every student's progress, for the Students page: fetched again only
  /// when the stamp across every partition moved (#387).
  Stream<Map<String, List<Progress>>> watchAllProgress() => livePollingStream(
    _fetchAllCrossPartition,
    changeStamp: () => CosmosChangeStamp.readAcross(_container),
  );

  Future<List<Progress>> getProgressForUser(String uid) {
    return safeCosmos(() => _fetchAll(uid));
  }

  /// One student's progress, for the teacher's drawer: fetched again only
  /// when the stamp of that student's partition moved (#387).
  Stream<List<Progress>> watchProgressForUser(String uid) => livePollingStream(
    () => _fetchAll(uid),
    changeStamp: () => CosmosChangeStamp.read(_container, partitionKey: uid),
  );

  Future<List<ProgressSample>> getHistoryForUser(
    String uid, {
    DateTime? since,
    int? limit,
  }) {
    return safeCosmos(() => _fetchHistory(uid, since: since, limit: limit));
  }

  /// One student's progress history, for the charts in the teacher's
  /// drawer: fetched again only when the stamp of that student's partition
  /// of `progress_history` moved (#387).
  Stream<List<ProgressSample>> watchHistoryForUser(
    String uid, {
    DateTime? since,
    int? limit,
  }) => livePollingStream(
    () => _fetchHistory(uid, since: since, limit: limit),
    changeStamp: () =>
        CosmosChangeStamp.read(_historyContainer, partitionKey: uid),
  );

  Future<List<ProgressSample>> getHistoryByGoalId(
    String goalID, {
    DateTime? since,
    int? limit,
  }) {
    final uid = _uid;
    return safeCosmos(
      () => _fetchHistory(uid, goalID: goalID, since: since, limit: limit),
    );
  }

  Future<List<ProgressSample>> getAllHistory({DateTime? since, int? limit}) {
    final uid = _uid;
    return safeCosmos(() => _fetchHistory(uid, since: since, limit: limit));
  }

  // ---- internals ----------------------------------------------------------

  Future<List<Progress>> _fetchAll(String uid) async {
    final docs = await _container.query(
      'SELECT * FROM c WHERE c.uid = @uid',
      parameters: {'@uid': uid},
      partitionKey: uid,
    );
    return docs.map(Progress.fromCosmos).toList();
  }

  Future<Map<String, List<Progress>>> _fetchAllCrossPartition() async {
    final docs = await _container.query(
      'SELECT * FROM c',
      crossPartition: true,
    );
    final out = <String, List<Progress>>{};
    for (final doc in docs) {
      final uid = doc['uid'] as String?;
      if (uid == null || uid.isEmpty) continue;
      out.putIfAbsent(uid, () => <Progress>[]).add(Progress.fromCosmos(doc));
    }
    return out;
  }

  Future<Progress?> _fetchOne(String uid, String goalID) async {
    final doc = await _container.read(
      CosmosDocId.progress(uid, goalID),
      partitionKey: uid,
    );
    if (doc == null) return null;
    return Progress.fromCosmos(doc);
  }

  Future<List<ProgressSample>> _fetchHistory(
    String uid, {
    String? goalID,
    DateTime? since,
    int? limit,
  }) async {
    final clauses = <String>['c.uid = @uid'];
    final params = <String, Object?>{'@uid': uid};
    if (goalID != null) {
      clauses.add('c.goalId = @goalId');
      params['@goalId'] = goalID;
    }
    if (since != null) {
      clauses.add('c.at >= @since');
      params['@since'] = since.toUtc().toIso8601String();
    }
    final top = limit != null ? 'TOP $limit ' : '';
    final sql =
        'SELECT $top* FROM c WHERE ${clauses.join(' AND ')} ORDER BY c.at ASC';
    final docs = await _historyContainer.query(
      sql,
      parameters: params,
      partitionKey: uid,
    );
    return docs.map(ProgressSample.fromCosmos).toList();
  }

  Future<void> _writeHistorySample({
    required String uid,
    required Progress progress,
    required AnswerQuality? quality,
  }) async {
    final sample = ProgressSample(
      goalID: progress.goalID,
      progress: progress.progress,
      quality: quality,
      at: DateTime.now().toUtc(),
    );
    try {
      await _historyContainer.create(sample.toMap(uid: uid), partitionKey: uid);
    } catch (e) {
      debugPrint('ProgressService: history sample write failed: $e');
    }
  }
}

final progressServiceProvider = Provider<ProgressService>((ref) {
  return ProgressService(getUid: () => ref.read(authServiceProvider)?.oid);
});
