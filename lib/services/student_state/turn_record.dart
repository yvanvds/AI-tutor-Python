// Persisted turn record per CONDUCTOR_POLICY 8.1.
//
// One append-only doc per graded turn. Same schema is mirrored in-memory by
// `DebugSessionRecorder` (CONDUCTOR_POLICY 8.3) so debug-dialog inspection and
// the persisted audit trail stay aligned.

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/blocked_pastes.dart';
import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/core/token_usage.dart';

class CandidateLoStat {
  final String loId;
  final double mean;
  final double evidence;
  const CandidateLoStat({
    required this.loId,
    required this.mean,
    required this.evidence,
  });

  Map<String, dynamic> toJson() => {
    'loId': loId,
    'mean': mean,
    'evidence': evidence,
  };
}

class TurnLoSignal {
  final String subgoalId;
  final String loId;
  final String signal; // positive | negative | neutral
  final String strength; // strong | moderate | weak
  const TurnLoSignal({
    required this.subgoalId,
    required this.loId,
    required this.signal,
    required this.strength,
  });

  Map<String, dynamic> toJson() => {
    'subgoalId': subgoalId,
    'loId': loId,
    'signal': signal,
    'strength': strength,
  };
}

/// One post-modulation belief update this turn. Carries the subgoal since
/// #108: an incidental signal on an earlier subgoal's LO (CONDUCTOR_POLICY
/// §2.4) lands on that subgoal's doc, not the active one's, and the audit
/// trail has to say which. Docs written before the field existed have no
/// `subgoalId` on their entries; nothing reads them back.
///
/// [alphaDelta] and [betaDelta] are the evidence the signal added — weight
/// × difficulty × provenance — since formula 1.1 (#278). Before, they were
/// the change in `(α, β)`, which at the cap included its shrink; since every
/// write forgets first, that change no longer says which way the signal
/// went.
class TurnAppliedSignal {
  final String subgoalId;
  final String loId;
  final double alphaDelta;
  final double betaDelta;
  const TurnAppliedSignal({
    required this.subgoalId,
    required this.loId,
    required this.alphaDelta,
    required this.betaDelta,
  });

  Map<String, dynamic> toJson() => {
    'subgoalId': subgoalId,
    'loId': loId,
    'alphaDelta': alphaDelta,
    'betaDelta': betaDelta,
  };

  /// One entry of a stored `appliedSignals` list, or `null` when it is not
  /// one. An entry from before #108 has no `subgoalId`: it was always the
  /// record's own subgoal, which the caller passes as [recordSubgoalId].
  static TurnAppliedSignal? tryFromJson(
    Object? raw, {
    required String recordSubgoalId,
  }) {
    if (raw is! Map) return null;
    final loId = raw['loId'];
    if (loId is! String || loId.isEmpty) return null;
    final subgoalId = raw['subgoalId'];
    return TurnAppliedSignal(
      subgoalId: subgoalId is String && subgoalId.isNotEmpty
          ? subgoalId
          : recordSubgoalId,
      loId: loId,
      alphaDelta: (raw['alphaDelta'] as num?)?.toDouble() ?? 0.0,
      betaDelta: (raw['betaDelta'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// One LO an incidental cross-subgoal negative put — or kept — in line for
/// the warm-up review this turn (#167, CONDUCTOR_POLICY §2.4). Such a
/// negative is not applied to the belief: it appears in `loSignals` but not
/// in `appliedSignals`, and this is the audit trail's record of what the
/// app did with it instead (`regressedAt` on the LO's doc, §1.5). Carries
/// the subgoal because the LO is never one of the active subgoal's.
class TurnReviewFlag {
  final String subgoalId;
  final String loId;
  const TurnReviewFlag({required this.subgoalId, required this.loId});

  Map<String, dynamic> toJson() => {'subgoalId': subgoalId, 'loId': loId};
}

/// One transfer credit applied this turn (#101, CONDUCTOR_POLICY §3.7): a
/// previously mastered LO in *another* subgoal that the working solution
/// correctly used. Carries the subgoal because, unlike `appliedSignals`,
/// the LO is not one of the active subgoal's. [alphaDelta] is the credit
/// (since #278; before, the change in α after the cap).
class TurnTransferCredit {
  final String subgoalId;
  final String loId;
  final double alphaDelta;
  const TurnTransferCredit({
    required this.subgoalId,
    required this.loId,
    required this.alphaDelta,
  });

  Map<String, dynamic> toJson() => {
    'subgoalId': subgoalId,
    'loId': loId,
    'alphaDelta': alphaDelta,
  };

  /// One entry of a stored `transferCredits` list, or `null` when it is not
  /// one. Read back for the "Oude bekende" badge (#220).
  static TurnTransferCredit? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final subgoalId = raw['subgoalId'];
    final loId = raw['loId'];
    if (subgoalId is! String || loId is! String || loId.isEmpty) return null;
    return TurnTransferCredit(
      subgoalId: subgoalId,
      loId: loId,
      alphaDelta: (raw['alphaDelta'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class TurnLoStatus {
  final String loId;
  final double mean;
  final double evidence;
  final bool mastered;
  final bool stuck;
  const TurnLoStatus({
    required this.loId,
    required this.mean,
    required this.evidence,
    required this.mastered,
    required this.stuck,
  });

  Map<String, dynamic> toJson() => {
    'loId': loId,
    'mean': mean,
    'evidence': evidence,
    'mastered': mastered,
    'stuck': stuck,
  };

  /// One entry of a stored `loStatusAfter` list, or `null` when it is not
  /// one. Read back for the badges that follow mastery (#220).
  static TurnLoStatus? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final loId = raw['loId'];
    if (loId is! String || loId.isEmpty) return null;
    return TurnLoStatus(
      loId: loId,
      mean: (raw['mean'] as num?)?.toDouble() ?? 0.0,
      evidence: (raw['evidence'] as num?)?.toDouble() ?? 0.0,
      mastered: raw['mastered'] == true,
      stuck: raw['stuck'] == true,
    );
  }
}

/// One observability event captured on a `turn_history` doc per
/// CONDUCTOR_POLICY §8.2. Strong-severity events drive the
/// "needs attention" badge on the teacher dashboard until acknowledged;
/// audit-severity events are visible in the detail drawer without a badge.
///
/// Doc-side schema amendment: §8.1 lists the `TurnRecord` fields, but does
/// not enumerate the strong/audit split. Adding it here so the conductor can
/// emit and the dashboard can query without inventing parallel containers.
enum TurnSignalEventKind {
  // Strong (badge-driving):
  stuckLoAdvance,
  singleLoDeadlock,
  repeatedDemotions,
  sustainedLlmFailure,
  // Long work on the active subgoal without progress and with mostly wrong
  // answers (#229, `NoProgress`):
  noProgress,
  // Audit-only:
  cascadeHalt,
  emptyObjectivesBlock,
  subgoalDeletedRedirect,
  // The grader's signal on the LO the question asked about fell outside the
  // grading scope (#225): the app's error, not the grader's. Audit, strong
  // on the third direct question in a row (#229) — the conductor emits that
  // one as strong explicitly.
  targetSignalLost,
  // Audit by default, strong when well-evidenced — the event carries its
  // own severity (#107, `ProvenanceGap`):
  provenanceGap,
  // The grader said the question itself is wrong, contradicts itself or
  // leaves out what the answer depends on (#374): the turn's negatives did
  // not count. On a follow-up, the question that started the chain is the
  // one to look at. Audit-only.
  questionFlawed,
}

enum TurnSignalEventSeverity { strong, audit }

class TurnSignalEvent {
  final TurnSignalEventKind kind;
  final TurnSignalEventSeverity severity;
  final Map<String, Object?> details;

  const TurnSignalEvent({
    required this.kind,
    required this.severity,
    this.details = const {},
  });

  /// Default severity for each kind. Kept here so emission sites only need to
  /// pass the kind; severity follows from the policy classification.
  static TurnSignalEventSeverity severityFor(TurnSignalEventKind k) {
    switch (k) {
      case TurnSignalEventKind.stuckLoAdvance:
      case TurnSignalEventKind.singleLoDeadlock:
      case TurnSignalEventKind.repeatedDemotions:
      case TurnSignalEventKind.sustainedLlmFailure:
      case TurnSignalEventKind.noProgress:
        return TurnSignalEventSeverity.strong;
      case TurnSignalEventKind.cascadeHalt:
      case TurnSignalEventKind.emptyObjectivesBlock:
      case TurnSignalEventKind.subgoalDeletedRedirect:
      // The default; a run of three is emitted as strong explicitly.
      case TurnSignalEventKind.targetSignalLost:
      // The default; a well-evidenced gap is emitted as strong explicitly.
      case TurnSignalEventKind.provenanceGap:
      case TurnSignalEventKind.questionFlawed:
        return TurnSignalEventSeverity.audit;
    }
  }

  factory TurnSignalEvent.of(
    TurnSignalEventKind k, {
    Map<String, Object?> details = const {},
  }) {
    return TurnSignalEvent(kind: k, severity: severityFor(k), details: details);
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'severity': severity.name,
    if (details.isNotEmpty) 'details': details,
  };

  static TurnSignalEvent? tryFromJson(Map<String, dynamic> map) {
    final kindRaw = map['kind'];
    if (kindRaw is! String) return null;
    TurnSignalEventKind? kind;
    for (final k in TurnSignalEventKind.values) {
      if (k.name == kindRaw) {
        kind = k;
        break;
      }
    }
    if (kind == null) return null;
    final sevRaw = map['severity'];
    var sev = severityFor(kind);
    for (final s in TurnSignalEventSeverity.values) {
      if (s.name == sevRaw) {
        sev = s;
        break;
      }
    }
    final detailsRaw = map['details'];
    final details = detailsRaw is Map
        ? Map<String, Object?>.from(detailsRaw.cast<String, Object?>())
        : const <String, Object?>{};
    return TurnSignalEvent(kind: kind, severity: sev, details: details);
  }
}

/// A rule that asks the next question on an LO one notch below the student's
/// calibration (CONDUCTOR_POLICY §2.3). Both drop the same one notch; the
/// turn record names which fired (`selectionReason.notchDropRules`).
enum NotchDropRule {
  /// Two strong negatives at calibration with no positive in between, on an
  /// LO never answered positively at calibration (`LoBelief`'s
  /// `recentNegativesAtCalibrated` and `lastPositiveAtCalibratedAt`).
  strongNegatives,

  /// #227: `PolicyConstants.notchDropAfterAttempts` attempts on the LO in
  /// this session — the question or a follow-up on it — without a single
  /// `correct`.
  attemptsWithoutCorrect,

  /// #275: a stuck LO (§4.4) that a recheck brings back (§2.6) comes back
  /// one notch below the calibration first; the questions after it in the
  /// same session are at calibration.
  stuckReturn,
}

class TurnSelectionReason {
  final List<CandidateLoStat> candidateLOs;
  final String chosenReason;
  final bool notchDropFired;

  /// Which §2.3 rules dropped the notch (#227) — one or both when
  /// [notchDropFired], empty otherwise. Omitted from the doc when empty, so
  /// a doc without it reads as before: [notchDropFired] alone.
  final List<NotchDropRule> notchDropRules;

  const TurnSelectionReason({
    required this.candidateLOs,
    required this.chosenReason,
    required this.notchDropFired,
    this.notchDropRules = const [],
  });

  Map<String, dynamic> toJson() => {
    'candidateLOs': candidateLOs.map((c) => c.toJson()).toList(),
    'chosenReason': chosenReason,
    'notchDropFired': notchDropFired,
    if (notchDropRules.isNotEmpty)
      'notchDropRules': notchDropRules.map((r) => r.name).toList(),
  };
}

/// Persisted shape for one graded turn (CONDUCTOR_POLICY 8.1).
class PersistedTurnRecord {
  final String id;
  final DateTime turnAt;
  final String subgoalId;

  // What was asked
  final List<String> targetLOIds;
  final String questionType;
  final QuestionDifficulty? difficulty;
  final bool isFollowUp;
  final int chainDepth;

  /// True when the turn was the session's warm-up review question (#102,
  /// CONDUCTOR_POLICY §1.5): `subgoalId` and `targetLOIds` then name an
  /// older subgoal and its LO, not the active one. Omitted from the doc
  /// when false.
  final bool isWarmUp;

  /// True when the turn was a recheck question (#187, CONDUCTOR_POLICY
  /// §2.6): like a warm-up, `subgoalId` and `targetLOIds` name an earlier
  /// subgoal and its LO. Omitted from the doc when false.
  final bool isRecheck;

  /// Why a recheck brought its LO back (#275): the name of the conductor's
  /// `RecheckRule` — `open` (a core LO without a stamp), `nearGoal`,
  /// `unconfirmed`, `stuck` or `thin` (a thin stamp from before formula
  /// 1.1) — so the evaluation can tell them apart. `null`, and omitted, on
  /// every other turn and on rechecks written before the field.
  final String? recheckRule;

  /// True when the student picked the turn's subgoal back up from the
  /// Leerpad (#280, CONDUCTOR_POLICY §1.6), to finish or to review it,
  /// follow-ups on its questions included: `subgoalId` is that subgoal,
  /// read by the conductor as the active one, and the answer stayed out of
  /// the calibration window. The evaluation can tell these oefeningen
  /// apart, and the teacher can see who uses the button. Omitted when
  /// false.
  final bool selfChosen;

  /// The subgoal the student was practising when the turn was about
  /// another one (a warm-up or a recheck); `null` — and omitted — on every
  /// other turn, where it equals `subgoalId`. A replay of `turn_history`
  /// needs it to tell the target's direct signal from the incidental ones
  /// the way the conductor did.
  final String? activeSubgoalId;

  // Why these were picked
  final TurnSelectionReason? selectionReason;

  // What happened
  final AnswerQuality overallQuality;
  final List<TurnLoSignal> loSignals;
  final bool hadFallback;
  final List<TurnAppliedSignal> appliedSignals;

  /// Where the answer was produced (#100): the supervision registry's
  /// verdict for this student at `turnAt`. `appliedSignals` already carry
  /// the resulting weight; this records *why*, so a teacher (or the
  /// student, per PUNTENFORMULE §2.7) can tell supervised from home
  /// evidence. Missing on docs written before the field existed → `home`.
  final EvidenceProvenance provenance;

  /// Transfer credits applied this turn (#101). Empty on most turns and on
  /// every non-code turn; omitted from the doc when empty.
  final List<TurnTransferCredit> transferCredits;

  /// LOs of earlier subgoals flagged for the warm-up review by this turn's
  /// incidental negatives (#167). Empty on most turns; omitted from the doc
  /// when empty.
  final List<TurnReviewFlag> reviewFlags;

  /// The build that wrote this doc (#165): the client's `kAppVersion`. A
  /// student whose laptop has fallen behind — and whose `toMap`s therefore
  /// no longer write every field the current schema has — is visible from
  /// the audit trail instead of having to be inferred from the shape of
  /// their belief docs. Omitted when unknown; missing on docs written
  /// before the field existed.
  final String? clientVersion;

  /// What the LLM calls behind this record cost, in tokens (#183): the
  /// question, the grading, a hint, a follow-up — every call made since the
  /// previous record, split per kind of call, with the model. `null` — and
  /// omitted — when none reported a usage block, and on every doc written
  /// before the field existed.
  final TurnUsage? usage;

  /// The question bank entry this turn graded an answer to (#185): the
  /// `id` of its doc in `questions`, whose partition is [subgoalId]. Set on
  /// the grade of the question itself — not on a follow-up's, which answers
  /// the grader's own question — and omitted when no question was tracked
  /// (an audit stub, a doc from before the bank). The id is a content hash,
  /// so it is there even when the bank write itself failed; #186 reads it
  /// to tell which bank questions a student already had.
  final String? questionId;

  /// Whether the question came out of the question bank instead of a
  /// generation call (#186, CONDUCTOR_POLICY §2.7). Omitted when false.
  final bool fromBank;

  /// Whether the verdict and the target LO's signal came from the bank's
  /// answer key rather than from the grader (#186): a multiple-choice pick
  /// on a bank question, `positive`/`strong` when it is the key and
  /// `negative`/`moderate` when it is not. False — and omitted — for every
  /// grade the grader made, including a bank question's pick the grader
  /// judged against the key.
  final bool gradedByKey;

  /// Whether the grader of a multiple-choice pick said the answer key itself
  /// is wrong (#198) — what the bank counts as `keyDisputedCount` on the
  /// question, here on the student's own record for the "Bugjager" badge
  /// (#220). Omitted when false, and on every doc written before the field.
  final bool keyDisputed;

  /// Whether the pick was the answer key that the grader said is wrong
  /// (#374): the student chose what the question meant, and no signal of
  /// the pick counted (CONDUCTOR_POLICY §3.8). Set with [keyDisputed] only.
  /// Omitted when false, and on every doc written before the field.
  final bool keyPicked;

  /// Whether the grader said the question itself is wrong, contradicts
  /// itself or leaves out what the answer depends on (#374, META
  /// `questionFlawed`): the turn's negatives did not count, and a
  /// `questionFlawed` event flags it for the teacher. On a follow-up the
  /// flaw may be the question's that started the chain. Omitted when false,
  /// and on every doc written before the field.
  final bool questionFlawed;

  /// When the question this turn graded an answer to was put in front of
  /// the student (#220): the moment a question came in — generated or from
  /// the bank — or, for a follow-up, the moment the follow-up was asked.
  /// `turnAt` minus this is how long the student worked on it. `null` — and
  /// omitted — when unknown, and on every doc written before the field.
  final DateTime? askedAt;

  /// The pastes from outside the app that were blocked since the previous
  /// record (#334) — in the answer, the chat or the Playground, while this
  /// oefening was on — and their characters, as `blockedPastes` and
  /// `blockedPasteChars`; the pasted text is never kept. Written, 0 and 0
  /// included, whenever the block was on. `null` — and omitted — while the
  /// school had it switched off, and on every doc written before the field:
  /// unknown, never 0.
  final BlockedPastes? blockedPastes;

  // Calibration impact
  final QuestionDifficulty calibrationBefore;
  final QuestionDifficulty calibrationAfter;

  // Subgoal status after this turn
  final double subgoalProgressAfter;
  final List<TurnLoStatus> loStatusAfter;
  final bool subgoalAdvanced;

  final DateTime? acknowledgedAt;

  /// Observability events surfacing on the teacher dashboard
  /// (CONDUCTOR_POLICY §8.2). Empty for ordinary turns; one or more entries
  /// when a strong-signal or audit-only condition fired.
  final List<TurnSignalEvent> signalEvents;

  const PersistedTurnRecord({
    required this.id,
    required this.turnAt,
    required this.subgoalId,
    required this.targetLOIds,
    required this.questionType,
    required this.difficulty,
    required this.isFollowUp,
    required this.chainDepth,
    required this.selectionReason,
    required this.overallQuality,
    required this.loSignals,
    required this.hadFallback,
    required this.appliedSignals,
    required this.calibrationBefore,
    required this.calibrationAfter,
    required this.subgoalProgressAfter,
    required this.loStatusAfter,
    required this.subgoalAdvanced,
    this.acknowledgedAt,
    this.signalEvents = const [],
    this.provenance = EvidenceProvenance.home,
    this.transferCredits = const [],
    this.reviewFlags = const [],
    this.isWarmUp = false,
    this.isRecheck = false,
    this.recheckRule,
    this.selfChosen = false,
    this.activeSubgoalId,
    this.clientVersion,
    this.usage,
    this.questionId,
    this.fromBank = false,
    this.gradedByKey = false,
    this.keyDisputed = false,
    this.keyPicked = false,
    this.questionFlawed = false,
    this.askedAt,
    this.blockedPastes,
  });

  bool get hasStrongEvent =>
      signalEvents.any((e) => e.severity == TurnSignalEventSeverity.strong);

  Map<String, dynamic> toMap({required String uid}) => {
    'id': id,
    'type': 'turn_history',
    'uid': uid,
    'turnAt': turnAt.toUtc().toIso8601String(),
    'subgoalId': subgoalId,
    'targetLOIds': targetLOIds,
    'questionType': questionType,
    if (difficulty != null) 'difficulty': difficulty!.name,
    'isFollowUp': isFollowUp,
    'chainDepth': chainDepth,
    if (isWarmUp) 'isWarmUp': true,
    if (isRecheck) 'isRecheck': true,
    if (recheckRule != null) 'recheckRule': recheckRule,
    if (selfChosen) 'selfChosen': true,
    if (activeSubgoalId != null) 'activeSubgoalId': activeSubgoalId,
    if (selectionReason != null) 'selectionReason': selectionReason!.toJson(),
    'overallQuality': overallQuality.name,
    'loSignals': loSignals.map((s) => s.toJson()).toList(),
    'hadFallback': hadFallback,
    'appliedSignals': appliedSignals.map((s) => s.toJson()).toList(),
    'provenance': provenance.name,
    if (clientVersion != null) 'clientVersion': clientVersion,
    if (usage != null) 'usage': usage!.toJson(),
    if (questionId != null) 'questionId': questionId,
    if (fromBank) 'fromBank': true,
    if (gradedByKey) 'gradedByKey': true,
    if (keyDisputed) 'keyDisputed': true,
    if (keyPicked) 'keyPicked': true,
    if (questionFlawed) 'questionFlawed': true,
    if (askedAt != null) 'askedAt': askedAt!.toUtc().toIso8601String(),
    if (blockedPastes case final blocked?) ...{
      'blockedPastes': blocked.count,
      'blockedPasteChars': blocked.chars,
    },
    if (transferCredits.isNotEmpty)
      'transferCredits': transferCredits.map((t) => t.toJson()).toList(),
    if (reviewFlags.isNotEmpty)
      'reviewFlags': reviewFlags.map((r) => r.toJson()).toList(),
    'calibrationBefore': calibrationBefore.name,
    'calibrationAfter': calibrationAfter.name,
    'subgoalProgressAfter': subgoalProgressAfter,
    'loStatusAfter': loStatusAfter.map((s) => s.toJson()).toList(),
    'subgoalAdvanced': subgoalAdvanced,
    if (acknowledgedAt != null)
      'acknowledgedAt': acknowledgedAt!.toUtc().toIso8601String(),
    if (signalEvents.isNotEmpty)
      'signalEvents': signalEvents.map((e) => e.toJson()).toList(),
  };

  /// Best-effort parse of a `turn_history` doc as written by `toMap`.
  /// Designed for the teacher-dashboard query path; defaults are conservative
  /// so a partial / older doc doesn't blow up the list.
  factory PersistedTurnRecord.fromCosmos(Map<String, dynamic> doc) {
    DateTime parseDate(Object? raw) {
      if (raw is String) return DateTime.tryParse(raw) ?? DateTime.utc(1970);
      return DateTime.utc(1970);
    }

    AnswerQuality parseQuality(Object? raw) {
      if (raw is String) {
        for (final q in AnswerQuality.values) {
          if (q.name == raw) return q;
        }
      }
      return AnswerQuality.wrong;
    }

    QuestionDifficulty? parseDifficulty(Object? raw) {
      if (raw is! String) return null;
      for (final d in QuestionDifficulty.values) {
        if (d.name == raw) return d;
      }
      return null;
    }

    QuestionDifficulty parseDifficultyOr(Object? raw) =>
        parseDifficulty(raw) ?? QuestionDifficulty.medium;

    final events = <TurnSignalEvent>[];
    final eventsRaw = doc['signalEvents'];
    if (eventsRaw is List) {
      for (final entry in eventsRaw) {
        if (entry is Map) {
          final ev = TurnSignalEvent.tryFromJson(entry.cast<String, dynamic>());
          if (ev != null) events.add(ev);
        }
      }
    }

    final subgoalId = (doc['subgoalId'] as String?) ?? '';
    final askedAtRaw = doc['askedAt'];
    // Read back for the provenance-gap check (#107), which compares the
    // direct belief deltas of home and supervised oefeningen.
    final applied = <TurnAppliedSignal>[
      if (doc['appliedSignals'] case final List raw)
        for (final entry in raw)
          ?TurnAppliedSignal.tryFromJson(entry, recordSubgoalId: subgoalId),
    ];

    return PersistedTurnRecord(
      id: (doc['id'] as String?) ?? '',
      turnAt: parseDate(doc['turnAt']),
      subgoalId: subgoalId,
      targetLOIds:
          (doc['targetLOIds'] as List?)?.whereType<String>().toList(
            growable: false,
          ) ??
          const [],
      questionType: (doc['questionType'] as String?) ?? '',
      difficulty: parseDifficulty(doc['difficulty']),
      isFollowUp: (doc['isFollowUp'] as bool?) ?? false,
      chainDepth: (doc['chainDepth'] as num?)?.toInt() ?? 0,
      isWarmUp: (doc['isWarmUp'] as bool?) ?? false,
      isRecheck: (doc['isRecheck'] as bool?) ?? false,
      recheckRule: doc['recheckRule'] as String?,
      selfChosen: doc['selfChosen'] == true,
      activeSubgoalId: doc['activeSubgoalId'] as String?,
      selectionReason: null, // not consumed by dashboard reads; keep tiny
      overallQuality: parseQuality(doc['overallQuality']),
      loSignals: const [],
      hadFallback: (doc['hadFallback'] as bool?) ?? false,
      appliedSignals: applied,
      provenance: EvidenceProvenance.parse(doc['provenance']),
      clientVersion: doc['clientVersion'] as String?,
      usage: TurnUsage.tryFromJson(doc['usage']),
      questionId: doc['questionId'] as String?,
      fromBank: (doc['fromBank'] as bool?) ?? false,
      gradedByKey: (doc['gradedByKey'] as bool?) ?? false,
      keyDisputed: doc['keyDisputed'] == true,
      keyPicked: doc['keyPicked'] == true,
      questionFlawed: doc['questionFlawed'] == true,
      askedAt: askedAtRaw is String ? DateTime.tryParse(askedAtRaw) : null,
      blockedPastes: BlockedPastes.tryFromDoc(doc),
      // Read back for the badges (#220): transfer credits ("Oude bekende")
      // and the LO statuses (mastery, stuck).
      transferCredits: [
        if (doc['transferCredits'] case final List raw)
          for (final entry in raw) ?TurnTransferCredit.tryFromJson(entry),
      ],
      calibrationBefore: parseDifficultyOr(doc['calibrationBefore']),
      calibrationAfter: parseDifficultyOr(doc['calibrationAfter']),
      subgoalProgressAfter:
          (doc['subgoalProgressAfter'] as num?)?.toDouble() ?? 0.0,
      loStatusAfter: [
        if (doc['loStatusAfter'] case final List raw)
          for (final entry in raw) ?TurnLoStatus.tryFromJson(entry),
      ],
      subgoalAdvanced: (doc['subgoalAdvanced'] as bool?) ?? false,
      acknowledgedAt: doc['acknowledgedAt'] is String
          ? DateTime.tryParse(doc['acknowledgedAt'] as String)
          : null,
      signalEvents: events,
    );
  }
}
