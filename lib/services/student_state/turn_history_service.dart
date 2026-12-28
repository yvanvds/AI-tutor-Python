// Persists `turn_history` docs (CONDUCTOR_POLICY 8.1). Best-effort writes:
// failures log and continue so a Cosmos blip can't dead-end the student
// flow.

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_doc_id.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/core/token_usage.dart';
import 'package:ai_tutor_python/core/update_bootstrap.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_record.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One turn record's token usage (#183): whose it is, when, and what its
/// calls cost together.
typedef TurnUsageEntry = ({String uid, DateTime at, TokenUsage tokens});

class TurnHistoryService {
  TurnHistoryService({
    CosmosContainer? container,
    required this._getUid,
    this._clientVersion,
  }) : _containerOverride = container;

  /// The build stamped on the docs this service synthesises itself (#165) —
  /// the audit stubs of [appendAudit]. A graded turn's record arrives from
  /// the tutor with its own.
  final String? _clientVersion;

  final CosmosContainer? _containerOverride;
  final String? Function() _getUid;

  CosmosContainer get _container =>
      _containerOverride ?? CosmosPaths.turnHistory();

  String? get _uid => _getUid();

  Future<void> append(PersistedTurnRecord record) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await safeCosmos(
        () => _container.create(record.toMap(uid: uid), partitionKey: uid),
      );
    } catch (e) {
      debugPrint('TurnHistoryService: append failed: $e');
    }
  }

  /// Write a non-graded audit event (CONDUCTOR_POLICY §8.2 audit-trail
  /// signals: empty-objectives blocks, subgoal-deleted redirects).
  /// Synthesises a minimal `PersistedTurnRecord` with the event populated
  /// and otherwise default fields so the dashboard query path is uniform.
  Future<void> appendAudit({
    required String subgoalId,
    required TurnSignalEvent event,
    DateTime? at,
  }) async {
    final uid = _uid;
    if (uid == null) return;
    final ts = (at ?? DateTime.now().toUtc()).toUtc();
    final record = PersistedTurnRecord(
      id: CosmosDocId.turnHistory(ts),
      turnAt: ts,
      subgoalId: subgoalId,
      targetLOIds: const [],
      questionType: '',
      difficulty: null,
      isFollowUp: false,
      chainDepth: 0,
      selectionReason: null,
      overallQuality: AnswerQuality.wrong,
      loSignals: const [],
      hadFallback: false,
      appliedSignals: const [],
      calibrationBefore: QuestionDifficulty.medium,
      calibrationAfter: QuestionDifficulty.medium,
      subgoalProgressAfter: 0.0,
      loStatusAfter: const [],
      subgoalAdvanced: false,
      signalEvents: [event],
      clientVersion: _clientVersion,
    );
    await append(record);
  }

  /// What [refreshCosmosPolls] is told after the teacher acknowledged the
  /// events of [uid] on this machine (#387).
  static String eventsTopic(String uid) => 'turn_history/$uid';

  /// The change stamp of [uid]'s partition: the student's app writes a
  /// record per turn, the teacher's acknowledges them (#387).
  Future<CosmosChangeStamp> _stampOf(String uid) =>
      CosmosChangeStamp.read(_container, partitionKey: uid);

  /// Polling stream of unacknowledged-strong-event counts for one student.
  /// Drives the "needs attention" badge on the accounts page. Counted again
  /// only when the stamp of the student's partition moved (#387).
  Stream<int> watchStrongUnacknowledgedFor(String uid) => livePollingStream(
    () => countStrongUnacknowledgedFor(uid),
    changeStamp: () => _stampOf(uid),
    topic: eventsTopic(uid),
  );

  /// Polling stream of recent event-bearing turns for one student, fetched
  /// again only when the stamp of the student's partition moved (#387).
  Stream<List<PersistedTurnRecord>> watchEventsFor(
    String uid, {
    int take = 50,
  }) => livePollingStream(
    () => listEventsFor(uid, take: take),
    changeStamp: () => _stampOf(uid),
    topic: eventsTopic(uid),
  );

  /// Recent strong-or-audit events for one student, newest-first. Used by
  /// the teacher detail drawer.
  Future<List<PersistedTurnRecord>> listEventsFor(
    String uid, {
    int take = 50,
  }) async {
    return safeCosmos(() async {
      final docs = await _container.query(
        // Cosmos doesn't allow ARRAY_LENGTH on a sub-array directly inside
        // WHERE without unwrapping; the cheapest portable filter is
        // IS_DEFINED + non-empty.
        'SELECT * FROM c WHERE c.uid = @uid '
        'AND IS_DEFINED(c.signalEvents) '
        'AND ARRAY_LENGTH(c.signalEvents) > 0 '
        'ORDER BY c.turnAt DESC',
        parameters: {'@uid': uid},
        partitionKey: uid,
      );
      final out = <PersistedTurnRecord>[];
      for (final doc in docs) {
        out.add(PersistedTurnRecord.fromCosmos(doc));
        if (out.length >= take) break;
      }
      return out;
    });
  }

  /// Graded turns of one student inside `[from, to]`, oldest first, read
  /// teacher-side for the grade proposal's provenance count (#99,
  /// PUNTENFORMULE §3.2). Audit-only records (no question asked) are left
  /// out: they are not evidence.
  Future<List<PersistedTurnRecord>> listTurnsBetween(
    String uid, {
    required DateTime from,
    required DateTime to,
  }) async {
    return safeCosmos(() async {
      final docs = await _container.query(
        'SELECT * FROM c WHERE c.uid = @uid '
        'AND c.turnAt >= @from AND c.turnAt <= @to '
        'ORDER BY c.turnAt ASC',
        parameters: {
          '@uid': uid,
          '@from': from.toUtc().toIso8601String(),
          '@to': to.toUtc().toIso8601String(),
        },
        partitionKey: uid,
      );
      final out = <PersistedTurnRecord>[];
      for (final doc in docs) {
        final record = PersistedTurnRecord.fromCosmos(doc);
        if (record.questionType.isEmpty) continue;
        // The window is re-applied client-side: a fake or a partial index
        // that ignores the range clause must not widen the count.
        if (record.turnAt.isBefore(from) || record.turnAt.isAfter(to)) {
          continue;
        }
        out.add(record);
      }
      out.sort((a, b) => a.turnAt.compareTo(b.turnAt));
      return out;
    });
  }

  /// Every record of [uid] on [subgoalId] from [from] on — graded turns and
  /// audit records alike, oldest first — for the provenance-gap check
  /// (#107): the graded turns are its evidence, the audit records say
  /// whether it already raised a gap. Only the fields the check reads are
  /// fetched; the rest of each record comes back as `fromCosmos` defaults.
  Future<List<PersistedTurnRecord>> listSubgoalSince(
    String uid,
    String subgoalId, {
    required DateTime from,
  }) async {
    return safeCosmos(() async {
      final docs = await _container.query(
        'SELECT c.id, c.uid, c.turnAt, c.subgoalId, c.questionType, '
        'c.targetLOIds, c.appliedSignals, c.provenance, c.signalEvents '
        'FROM c WHERE c.uid = @uid AND c.subgoalId = @sid '
        'AND c.turnAt >= @from',
        parameters: {
          '@uid': uid,
          '@sid': subgoalId,
          '@from': from.toUtc().toIso8601String(),
        },
        partitionKey: uid,
      );
      final out = <PersistedTurnRecord>[];
      for (final doc in docs) {
        // Re-applied client-side, as in [listTurnsBetween].
        if (doc['uid'] != uid || doc['subgoalId'] != subgoalId) continue;
        final record = PersistedTurnRecord.fromCosmos(doc);
        if (record.turnAt.isBefore(from)) continue;
        out.add(record);
      }
      out.sort((a, b) => a.turnAt.compareTo(b.turnAt));
      return out;
    });
  }

  /// Every record of [uid] from [from] on, on every subgoal — graded turns
  /// and audit records alike, oldest first — for the no-progress check
  /// (#229): the graded turns say when the student switched subgoals or
  /// paused and how the answers went — and whether the question had a fault
  /// (#374, `keyPicked`, `questionFlawed`: not read, #385) — the audit
  /// records whether it already raised the alert. Only the fields the check
  /// reads are fetched; the rest of each record comes back as `fromCosmos`
  /// defaults.
  Future<List<PersistedTurnRecord>> listSince(
    String uid, {
    required DateTime from,
  }) async {
    return safeCosmos(() async {
      final docs = await _container.query(
        'SELECT c.id, c.uid, c.turnAt, c.subgoalId, c.questionType, '
        'c.targetLOIds, c.isFollowUp, c.isWarmUp, c.isRecheck, '
        'c.overallQuality, c.calibrationAfter, c.loStatusAfter, '
        'c.subgoalAdvanced, c.signalEvents, c.keyPicked, c.questionFlawed '
        'FROM c WHERE c.uid = @uid AND c.turnAt >= @from',
        parameters: {'@uid': uid, '@from': from.toUtc().toIso8601String()},
        partitionKey: uid,
      );
      final out = <PersistedTurnRecord>[];
      for (final doc in docs) {
        // Re-applied client-side, as in [listTurnsBetween].
        if (doc['uid'] != uid) continue;
        final record = PersistedTurnRecord.fromCosmos(doc);
        if (record.turnAt.isBefore(from)) continue;
        out.add(record);
      }
      out.sort((a, b) => a.turnAt.compareTo(b.turnAt));
      return out;
    });
  }

  /// Every graded turn record of [uid], oldest first: what the badges are
  /// computed from (#220), read once when the app starts — one query on the
  /// student's own partition. Only the fields the badges read are fetched;
  /// the rest of each record comes back as `fromCosmos` defaults. Audit
  /// stubs (no question asked) are left out. Throws, like the other reads.
  Future<List<PersistedTurnRecord>> listForBadges(String uid) async {
    return safeCosmos(() async {
      final docs = await _container.query(
        'SELECT c.id, c.uid, c.turnAt, c.askedAt, c.subgoalId, '
        'c.activeSubgoalId, c.targetLOIds, c.questionType, c.difficulty, '
        'c.isFollowUp, c.isWarmUp, c.isRecheck, c.overallQuality, '
        'c.provenance, c.usage, c.keyDisputed, c.transferCredits, '
        'c.loStatusAfter, c.subgoalAdvanced '
        'FROM c WHERE c.uid = @uid',
        parameters: {'@uid': uid},
        partitionKey: uid,
      );
      final out = <PersistedTurnRecord>[
        for (final doc in docs)
          // Re-applied client-side, as in [listTurnsBetween].
          if (doc['uid'] == uid) PersistedTurnRecord.fromCosmos(doc),
      ]..removeWhere((r) => r.questionType.isEmpty);
      out.sort((a, b) => a.turnAt.compareTo(b.turnAt));
      return out;
    });
  }

  /// The question bank ids of every question the current student answered
  /// on [subgoalId] (#186): what the conductor must not serve them again.
  /// A record's `questionId` names a question of its own `subgoalId` — the
  /// older one for a warm-up review or a recheck, as in the bank. Empty
  /// when nobody is signed in. Throws, like the other reads: the tutor
  /// treats a failure as "unknown" and generates instead.
  Future<Set<String>> listQuestionIdsFor(String subgoalId) async {
    final uid = _uid;
    if (uid == null) return const {};
    return safeCosmos(() async {
      final docs = await _container.query(
        'SELECT c.uid, c.subgoalId, c.questionId FROM c '
        'WHERE c.uid = @uid AND c.subgoalId = @sid '
        'AND IS_DEFINED(c.questionId)',
        parameters: {'@uid': uid, '@sid': subgoalId},
        partitionKey: uid,
      );
      return {
        for (final doc in docs)
          // Re-applied client-side, as in [listTurnsBetween].
          if (doc['uid'] == uid && doc['subgoalId'] == subgoalId)
            if (doc['questionId'] case final String id) id,
      };
    });
  }

  /// The target LO of every question the current student answered on
  /// [subgoalId], oldest first (#399): what the conductor counts an LO's
  /// wait from (CONDUCTOR_POLICY §2.1). Without the follow-ups, which are
  /// no questions of their own, and the audit stubs, which name no LO; a
  /// warm-up review or a recheck of the subgoal is a question like any
  /// other. Empty when nobody is signed in. Throws, like the other reads.
  Future<List<String>> listAskedLoIds(String subgoalId) async {
    final uid = _uid;
    if (uid == null) return const [];
    return safeCosmos(() async {
      final docs = await _container.query(
        'SELECT c.uid, c.subgoalId, c.turnAt, c.targetLOIds, c.isFollowUp '
        'FROM c WHERE c.uid = @uid AND c.subgoalId = @sid',
        parameters: {'@uid': uid, '@sid': subgoalId},
        partitionKey: uid,
      );
      final asked = <({DateTime at, String loId})>[
        for (final doc in docs)
          // Re-applied client-side, as in [listTurnsBetween].
          if (doc['uid'] == uid &&
              doc['subgoalId'] == subgoalId &&
              doc['isFollowUp'] != true)
            if ((DateTime.tryParse('${doc['turnAt']}'), doc['targetLOIds'])
                case (final DateTime at, [final String loId, ...]))
              (at: at, loId: loId),
      ]..sort((a, b) => a.at.compareTo(b.at));
      return [for (final q in asked) q.loId];
    });
  }

  /// The token usage of every student's turn records since [from] (#183),
  /// read teacher-side for the usage card on the Students page. Records
  /// without a usage block — audit stubs, docs written before the field
  /// existed — are left out.
  Future<List<TurnUsageEntry>> listUsageSince(DateTime from) async {
    return safeCosmos(() async {
      final docs = await _container.query(
        'SELECT c.uid, c.turnAt, c.usage FROM c '
        'WHERE c.turnAt >= @from AND IS_DEFINED(c.usage)',
        parameters: {'@from': from.toUtc().toIso8601String()},
        crossPartition: true,
      );
      final out = <TurnUsageEntry>[];
      for (final doc in docs) {
        final uid = doc['uid'];
        final at = DateTime.tryParse('${doc['turnAt']}');
        final usage = doc['usage'];
        // The window is re-applied client-side, as in [listTurnsBetween].
        if (uid is! String || at == null || usage is! Map) continue;
        if (at.isBefore(from)) continue;
        // The record's sum sits at the top of the block.
        out.add((uid: uid, at: at, tokens: TokenUsage.fromJson(usage)));
      }
      return out;
    });
  }

  /// Count of unacknowledged strong events for one student. Drives the
  /// "needs attention" badge on the accounts page.
  Future<int> countStrongUnacknowledgedFor(String uid) async {
    return safeCosmos(() async {
      // Cosmos NoSQL doesn't expose a server-side filter that drills into
      // an array element's `severity` cheaply across SDK versions; we fetch
      // the unacknowledged event-bearing docs and count strong on the
      // client. Bounded by `take` — strong events are rare per student.
      final docs = await _container.query(
        'SELECT c.signalEvents, c.acknowledgedAt FROM c '
        'WHERE c.uid = @uid '
        'AND (NOT IS_DEFINED(c.acknowledgedAt) OR IS_NULL(c.acknowledgedAt)) '
        'AND IS_DEFINED(c.signalEvents) '
        'AND ARRAY_LENGTH(c.signalEvents) > 0',
        parameters: {'@uid': uid},
        partitionKey: uid,
      );
      int n = 0;
      for (final doc in docs) {
        final evs = doc['signalEvents'];
        if (evs is! List) continue;
        for (final e in evs) {
          if (e is Map && e['severity'] == 'strong') {
            n += 1;
            break; // count one per turn — same as listing semantics
          }
        }
      }
      return n;
    });
  }

  /// Mark every currently-unacknowledged event-bearing doc for [uid] as
  /// acknowledged. Per CONDUCTOR_POLICY §8.2 acknowledgment is per-student;
  /// the teacher action clears the whole list.
  Future<void> acknowledgeAllFor(String uid) async {
    await safeCosmos(() async {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final docs = await _container.query(
        'SELECT * FROM c WHERE c.uid = @uid '
        'AND (NOT IS_DEFINED(c.acknowledgedAt) OR IS_NULL(c.acknowledgedAt)) '
        'AND IS_DEFINED(c.signalEvents) '
        'AND ARRAY_LENGTH(c.signalEvents) > 0',
        parameters: {'@uid': uid},
        partitionKey: uid,
      );
      for (final doc in docs) {
        doc['acknowledgedAt'] = nowIso;
        await _container.upsert(doc, partitionKey: uid);
      }
    });
    refreshCosmosPolls(eventsTopic(uid));
  }

  /// Removes the current user's turn records for one subgoal (issue #25,
  /// granular reset).
  Future<void> deleteAllForSubgoal(String subgoalId) async {
    final uid = _uid;
    if (uid == null) return;
    await safeCosmos(() async {
      final docs = await _container.query(
        'SELECT c.id FROM c WHERE c.uid = @uid AND c.subgoalId = @sid',
        parameters: {'@uid': uid, '@sid': subgoalId},
        partitionKey: uid,
      );
      for (final doc in docs) {
        final id = doc['id'] as String?;
        if (id == null) continue;
        await _container.delete(id, partitionKey: uid);
      }
    });
  }

  Future<void> deleteAllForCurrentUser() async {
    final uid = _uid;
    if (uid == null) return;
    await safeCosmos(() async {
      final docs = await _container.query(
        'SELECT c.id FROM c WHERE c.uid = @uid',
        parameters: {'@uid': uid},
        partitionKey: uid,
      );
      for (final doc in docs) {
        final id = doc['id'] as String?;
        if (id == null) continue;
        await _container.delete(id, partitionKey: uid);
      }
    });
  }
}

final turnHistoryServiceProvider = Provider<TurnHistoryService>((ref) {
  return TurnHistoryService(
    getUid: () => ref.read(authServiceProvider)?.oid,
    clientVersion: ref.watch(appVersionProvider),
  );
});
