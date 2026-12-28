// LO-belief conductor (the conductor — there is no v1/v2 distinction).
//
// Source-of-truth for the algorithm is `docs/CONDUCTOR_POLICY.md` §1–§7,
// plus §8.2 event emission. Numeric constants come from
// `policy_constants.dart`. Belief arithmetic is delegated to
// `belief_math.dart`.
//
// Follow-up chaining (§6) lives at the TutorService boundary: the grader
// may emit a `followUp`, TutorService decides whether to present it under
// the §6.3 conditions, and on the next graded answer flags the call as
// `isFollowUp: true` so this conductor caps strength at `weak`, treats
// difficulty as `medium`, and skips calibration. A right follow-up on an
// own question that was `partial` counts that question as right (#326).

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/chat_request_type.dart';
import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/services/chat/chat_notice.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/learning_objective.dart';
import 'package:ai_tutor_python/services/grading/milestone.dart';
import 'package:ai_tutor_python/services/progress/progress.dart';
import 'package:ai_tutor_python/services/student_state/lo_belief.dart';
import 'package:ai_tutor_python/services/student_state/student_calibration.dart';
import 'package:ai_tutor_python/services/student_state/turn_record.dart';
import 'package:ai_tutor_python/services/tutor/belief_math.dart';
import 'package:ai_tutor_python/services/tutor/lo_display.dart';
import 'package:ai_tutor_python/services/tutor/policy_constants.dart';
import 'package:collection/collection.dart';

/// Where a warm-up review question's target LO lives (#102, CONDUCTOR_POLICY
/// §1.5): an older subgoal of the active root, never the active subgoal.
/// The host needs the whole [subgoal] — its title for the chat notice, its
/// teaching tips for the prompt, its id for grading and the turn record.
class WarmUpReview {
  final Goal subgoal;
  const WarmUpReview({required this.subgoal});
}

/// Which rule of the recheck slot (CONDUCTOR_POLICY §2.6) picked the LO.
/// Every rule names an LO before the active subgoal — an earlier subgoal of
/// the active root, or since #275 a subgoal of an earlier root — that
/// ordinary practice will no longer ask about: one the student has not
/// demonstrated yet, not at a level the doc recorded, or (#275) only on a
/// thin stamp from before formula 1.1. They differ in why one direct
/// question is worth asking now. The enum order is the order in which an
/// LO's rule is found, and the priority among due candidates after the two
/// keys before it: a milestone whose deadline has not passed first, then an
/// LO missed in an earlier session (§2.6, #275).
enum RecheckRule {
  /// #275: a core LO of a milestone (`Milestone.coreLoKeys`) without a
  /// stamp, under the bar and not stuck, at any mean — the near goal's
  /// window falls away for it, since with forgetting per answer (#278) its
  /// mean moves again. No direct probe for `recheckAfter` (or never one),
  /// and good recent work, as for a near goal.
  open,

  /// #187: just under the mastery bar (decayed μ in
  /// [`recheckMeanFloor`, `masteryMeanThreshold`)), no direct probe for
  /// `recheckAfter`, and the student's recent work at their level is good
  /// — the student may well have moved past where the last answer left
  /// them, and only a direct question can show it.
  nearGoal,

  /// #188: the belief is high (decayed μ and evidence meet the bar,
  /// `meetsMasteryMeanAndEvidence`) but no direct right answer backs it —
  /// no positive at calibration (`lastPositiveAtCalibratedAt`), or no
  /// recorded level (`highestPositiveDifficulty`, an old client's doc,
  /// #165) — and no direct probe for `recheckAfter`, or never one. Such a
  /// belief grows from positives the grader saw in later work (§2.4), which
  /// move neither ratchet, so the stamp and the level the grade reads can
  /// only come from asking. After [nearGoal]: the gated near goals are
  /// few, and a backlog of old docs must not hold them up.
  unconfirmed,

  /// #275: stuck (§4.4: at least `stuckOwnQuestionsMin` own questions and
  /// μ under `stuckMeanCeiling`), without a stamp — stuck is "not now", not
  /// "never". No direct probe for `recheckAfter`, and good recent work. The
  /// first question comes a notch below the calibration
  /// ([NotchDropRule.stuckReturn]); the ones after it in the session at it.
  stuck,

  /// #275: a thin stamp (`belief_math.isThinStamp`): a stamp from before
  /// formula 1.1 on fewer than two right own questions. One check question
  /// a week after its last direct probe (`LoBelief.thinCheckedAt` then
  /// says it had it), with good recent work; the stamp stays whatever the
  /// answer.
  thin;

  /// Whether the LO's stamp is still to earn — every rule but [thin]. Such
  /// a return goes on in the same session after a right answer, and comes
  /// back at the next session after one that is not (#275).
  bool get earnsStamp => this != thin;
}

/// A recheck question (CONDUCTOR_POLICY §2.6, #187, #188): a direct probe
/// of an LO of an *earlier* subgoal of the active root, asked in the middle
/// of practice so the student can still earn that LO's mastery stamp (and
/// the level the ratchet records). Like a
/// [WarmUpReview] the host needs the whole [subgoal] — title for the chat
/// notice, teaching tips for the prompt, id for grading and the record.
class Recheck {
  final Goal subgoal;
  final RecheckRule rule;

  /// The root goal [subgoal] belongs to when that is not the active root
  /// (#275): the question is prompted under that goal, and the grader gets
  /// [subgoal] in its scope. `null` for a subgoal of the active root.
  final Goal? root;

  /// The next question on the same LO in the same session, after a right
  /// answer on the one before (#275): past the slot's spacing, at the
  /// calibration, never notch-dropped. [rule] is the one that brought the
  /// LO back.
  final bool chained;

  const Recheck({
    required this.subgoal,
    required this.rule,
    this.root,
    this.chained = false,
  });
}

/// Selected target for the next question, computed by [Conductor.planNext].
/// Returned to TutorService so it can pass `targetLOs` to the question
/// generator (CONDUCTOR_POLICY §1, §2).
class QuestionPlan {
  final ChatRequestType type;
  final QuestionDifficulty difficulty;
  final List<LearningObjective> targetLOs;
  final TurnSelectionReason reason;
  final bool blockedEmptyObjectives;

  /// Set when [Conductor] is in degraded mode (CONDUCTOR_POLICY §7.3) and
  /// declines to plan anything. The conductor already surfaced its own
  /// "feedback is broken" system message at the moment of degradation, so
  /// callers should NOT also surface a "no more goals" celebration.
  final bool blockedDegraded;

  /// Set when nothing is open any more after the subgoal the student chose
  /// (#400, CONDUCTOR_POLICY §1.7), while an earlier one is: the student
  /// chooses in the Leerpad where to go on, the app never goes back by
  /// itself.
  final bool blockedChooseNext;

  /// Set when this is the session's warm-up review question (§1.5): the
  /// single LO in [targetLOs] belongs to [WarmUpReview.subgoal], not to the
  /// active subgoal. `null` for every ordinary probe.
  final WarmUpReview? warmUp;

  /// Set when this is a recheck question (§2.6, #187): the single LO in
  /// [targetLOs] belongs to [Recheck.subgoal], an earlier subgoal. `null`
  /// for every other plan; never set together with [warmUp].
  final Recheck? recheck;

  /// A question on a subgoal the student picked back up from the Leerpad
  /// (#280, §1.6; `GoalSelectionState.isSelfChosen`): the active subgoal,
  /// in its own order — the open LOs first, then the weakest. Its answer
  /// stays out of the calibration window (§5), never advances or reopens
  /// the subgoal, and the turn record says the student chose it. Never
  /// set together with [warmUp] or [recheck].
  final bool selfChosen;

  const QuestionPlan({
    required this.type,
    required this.difficulty,
    required this.targetLOs,
    required this.reason,
    this.blockedEmptyObjectives = false,
    this.blockedDegraded = false,
    this.blockedChooseNext = false,
    this.warmUp,
    this.recheck,
    this.selfChosen = false,
  });

  bool get isWarmUp => warmUp != null;

  bool get isRecheck => recheck != null;

  /// The other subgoal a warm-up review or a recheck is about; `null` for
  /// a probe of the active subgoal. Both are handled the same way from
  /// here on (§1.5, §2.6): prompted and graded in that subgoal's context,
  /// its target signal a direct probe of that LO, no follow-up, no
  /// calibration, no cache or advancement for either subgoal.
  Goal? get offSubgoal => warmUp?.subgoal ?? recheck?.subgoal;

  /// The root of [offSubgoal] when that is not the active root: a recheck
  /// of an earlier root (#275). `null` otherwise.
  Goal? get offRoot => recheck?.root;

  bool get isOffSubgoal => offSubgoal != null;

  /// The subgoal the target LO belongs to, if this plan targets one.
  String? targetSubgoalIdOr(String? activeSubgoalId) =>
      offSubgoal?.id ?? activeSubgoalId;

  static const QuestionPlan noResult = QuestionPlan(
    type: ChatRequestType.noResult,
    difficulty: QuestionDifficulty.medium,
    targetLOs: [],
    reason: TurnSelectionReason(
      candidateLOs: [],
      chosenReason: 'no result',
      notchDropFired: false,
    ),
  );

  static const QuestionPlan degraded = QuestionPlan(
    type: ChatRequestType.noResult,
    difficulty: QuestionDifficulty.medium,
    targetLOs: [],
    reason: TurnSelectionReason(
      candidateLOs: [],
      chosenReason: 'degraded mode',
      notchDropFired: false,
    ),
    blockedDegraded: true,
  );

  static const QuestionPlan chooseNext = QuestionPlan(
    type: ChatRequestType.noResult,
    difficulty: QuestionDifficulty.medium,
    targetLOs: [],
    reason: TurnSelectionReason(
      candidateLOs: [],
      chosenReason: 'nothing open after the chosen subgoal',
      notchDropFired: false,
    ),
    blockedChooseNext: true,
  );

  factory QuestionPlan.emptyObjectives() {
    return const QuestionPlan(
      type: ChatRequestType.noResult,
      difficulty: QuestionDifficulty.medium,
      targetLOs: [],
      reason: TurnSelectionReason(
        candidateLOs: [],
        chosenReason: 'empty objectives',
        notchDropFired: false,
      ),
      blockedEmptyObjectives: true,
    );
  }
}

/// Result of integrating a graded answer (`updateProgress`).
class TurnOutcome {
  final AnswerQuality overallQuality;
  final bool subgoalAdvanced;
  final bool degraded;
  final List<TurnLoSignal> loSignals;
  final List<TurnAppliedSignal> appliedSignals;
  final List<TurnLoStatus> loStatusAfter;
  final double subgoalProgressAfter;
  final QuestionDifficulty calibrationBefore;
  final QuestionDifficulty calibrationAfter;
  final bool hadFallback;

  /// CONDUCTOR_POLICY §8.2 events fired during this turn. Empty for an
  /// ordinary graded turn; one or more entries when stuck-LO advance,
  /// single-LO deadlock, repeated demotions, sustained-LLM-failure or
  /// cascade-halt conditions tripped.
  final List<TurnSignalEvent> signalEvents;

  /// Transfer credits applied to previously mastered LOs in other subgoals
  /// (#101, CONDUCTOR_POLICY §3.7). Post-modulation deltas, like
  /// [appliedSignals]; refs the conductor declined are not listed.
  final List<TurnTransferCredit> transferCredits;

  /// Once-mastered LOs of earlier subgoals that this turn's incidental
  /// negatives put (or kept) in line for the warm-up review (#167, §2.4).
  /// Those negatives are in [loSignals] but never in [appliedSignals].
  final List<TurnReviewFlag> reviewFlags;

  /// Every grader signal of this turn that did not count as evidence, with
  /// why (#228): the scope check's ([GradedAnswer.droppedSignals]) first,
  /// then the conductor's own. For the turn's content doc; nothing decides
  /// on it.
  final List<DroppedSignal> droppedSignals;

  const TurnOutcome({
    required this.overallQuality,
    required this.subgoalAdvanced,
    required this.degraded,
    required this.loSignals,
    required this.appliedSignals,
    required this.loStatusAfter,
    required this.subgoalProgressAfter,
    required this.calibrationBefore,
    required this.calibrationAfter,
    required this.hadFallback,
    this.signalEvents = const [],
    this.transferCredits = const [],
    this.reviewFlags = const [],
    this.droppedSignals = const [],
  });
}

/// Single (LO, signal, strength) tuple as parsed from the grader. Validation
/// happens before this enters the conductor.
class GradedSignal {
  final String subgoalId;
  final String loId;
  final LoSignalKind kind;
  final LoSignalStrength strength;
  const GradedSignal({
    required this.subgoalId,
    required this.loId,
    required this.kind,
    required this.strength,
  });
}

/// Why a grader signal did not count as evidence (#228). The scope check
/// (`GradedAnswerBuilder`) decides the first three, the conductor the rest
/// (CONDUCTOR_POLICY §2.4, §3.5). [label] is what the debug log has always
/// called it (`conductor.signal_dropped`); the content doc stores [name].
enum SignalDropReason {
  /// Its subgoal is not in the grading scope (the active root's subgoals).
  outOfScope('out of scope'),

  /// The asked LO itself, its subgoal outside the scope (#225): the app's
  /// error, not the grader's.
  targetOutOfScope('target out of scope'),

  /// Its subgoal is in the scope but has no such LO.
  unknownLo('unknown LO'),

  /// A subgoal after the active one: a forward reference (§2.4).
  laterSubgoal('forward reference'),

  /// Its subgoal is not under the active root, though the scope check let
  /// it through.
  outsideActiveRoot('outside the active root'),

  /// A negative on an earlier subgoal's LO: a prompt for the warm-up
  /// review, never a debit (#167).
  incidentalNegative('incidental negative'),

  /// A neutral on an earlier subgoal's LO: not written at all (#204).
  incidentalNeutral('incidental neutral'),

  /// A signal of a multiple-choice pick of the answer key, which the grader
  /// said is wrong (#374, [QuestionFault.keyPicked]): the student chose
  /// what the question meant.
  keyPicked('disputed key picked'),

  /// A negative on a question the grader said is itself wrong, contradicts
  /// itself or leaves out what the answer depends on (#374,
  /// [QuestionFault.questionFlawed]).
  questionFlawed('flawed question');

  const SignalDropReason(this.label);

  final String label;
}

/// What was wrong with the question itself, as the grading said (#374,
/// CONDUCTOR_POLICY §3.8). The student is not held to it: the signals it
/// covers are dropped ([covers]), and an answer that was not right is no
/// attempt (§2.3) and stays out of the calibration window (§5).
enum QuestionFault {
  /// A multiple-choice pick of the answer key, which the grader of the pick
  /// said is wrong (`keyDisputed`, #198): the question had no right option,
  /// or one its author got wrong too. No signal of the pick counts.
  keyPicked(SignalDropReason.keyPicked),

  /// The grader of an open answer said the question itself is wrong,
  /// contradicts itself or leaves out what the answer depends on (META
  /// `questionFlawed`). Its negatives do not count; a positive does, as
  /// what the answer showed all the same.
  questionFlawed(SignalDropReason.questionFlawed);

  const QuestionFault(this.dropReason);

  /// What a signal this fault drops is recorded with (#228).
  final SignalDropReason dropReason;

  /// Whether [signal] does not count because of this fault.
  bool covers(GradedSignal signal) => switch (this) {
    QuestionFault.keyPicked => true,
    QuestionFault.questionFlawed => signal.kind == LoSignalKind.negative,
  };
}

/// A grader signal that did not count, and why (#228).
class DroppedSignal {
  const DroppedSignal(this.signal, this.reason);

  final GradedSignal signal;
  final SignalDropReason reason;
}

/// One LO the grader saw correctly used in service of the task (#101),
/// scope-validated like [GradedSignal]. Whether it earns transfer credit
/// is decided in [Conductor.integrateAnswer] (CONDUCTOR_POLICY §3.7).
class GradedTransfer {
  final String subgoalId;
  final String loId;
  const GradedTransfer({required this.subgoalId, required this.loId});
}

/// Input the conductor consumes when integrating a graded answer.
class GradedAnswer {
  final AnswerQuality overallQuality;
  final List<GradedSignal> signals;

  /// Previously mastered LOs the grader saw *correctly used in service of
  /// the task* (#101). Only LOs outside the active subgoal can qualify —
  /// LOs inside it already receive ordinary incidental signals (§2.4).
  final List<GradedTransfer> transferLOs;

  /// True when the grader response was unparseable / every signal failed
  /// validation and a fallback signal was synthesised. Counted toward the
  /// degraded-mode rule (CONDUCTOR_POLICY §7.3).
  final bool hadFallback;

  /// True when this grading call corresponds to a chained follow-up answer
  /// (CONDUCTOR_POLICY §6 / LLM_CONTRACT "Grading follow-up answers").
  /// The conductor:
  ///   - caps every signal's strength to `weak` before applying,
  ///   - treats the difficulty multiplier as `medium` regardless of the
  ///     original probe's difficulty,
  ///   - skips the calibration window update (§6.2 / §6.5),
  ///   - skips the strike counter of the first notch-drop rule (a
  ///     follow-up's effective difficulty is medium, not the calibrated
  ///     value) — but is an attempt on the question's LO for the second
  ///     (§2.3, #227).
  final bool isFollowUp;

  /// Depth of the follow-up at the time the answer was received: 1 for the
  /// direct follow-up, 2 for the chained one. Persisted on the turn record
  /// for debug visibility.
  final int chainDepth;

  /// Where this answer was produced (#100). Resolved by the host from the
  /// supervision registry before the answer reaches the conductor; every
  /// signal on the answer is weighted by it (CONDUCTOR_POLICY §3.2). Applies
  /// to follow-up signals too — provenance is about where the student was,
  /// not what kind of probe it was.
  final EvidenceProvenance provenance;

  /// True when the verdict came from a bank question's answer key instead
  /// of a grading call (#186, CONDUCTOR_POLICY §2.7): a multiple-choice
  /// pick graded on the student's machine. Its signal is integrated like
  /// any direct probe's — level, ratchets, calibration and all — but it is
  /// not a grading call, so it stays out of the degraded-mode window (§7.3),
  /// which watches the grader.
  final bool fromAnswerKey;

  /// The grader's signals on the LO the question asked about that the scope
  /// check dropped because their subgoal is not in the grading scope (#225).
  /// The app picked that LO, so the grader filing a signal on it is never
  /// the error: the scope is. Not in [signals]; the conductor logs each and
  /// records a `targetSignalLost` event (CONDUCTOR_POLICY §8.2).
  final List<GradedSignal> lostTargetSignals;

  /// Every signal the scope check dropped, with why (#228): out of scope,
  /// the asked LO out of scope (also in [lostTargetSignals]), or an LO its
  /// subgoal does not have. Not in [signals]. The conductor adds its own
  /// drops and hands them all on in [TurnOutcome.droppedSignals].
  final List<DroppedSignal> droppedSignals;

  /// What the grading said was wrong with the question itself (#374,
  /// CONDUCTOR_POLICY §3.8); `null` for an ordinary answer. The signals it
  /// [QuestionFault.covers] stay in [signals] — they are the grader's, and
  /// on the turn record — but the conductor drops them.
  final QuestionFault? questionFault;

  const GradedAnswer({
    required this.overallQuality,
    required this.signals,
    this.hadFallback = false,
    this.isFollowUp = false,
    this.chainDepth = 0,
    this.provenance = EvidenceProvenance.home,
    this.transferLOs = const [],
    this.fromAnswerKey = false,
    this.lostTargetSignals = const [],
    this.droppedSignals = const [],
    this.questionFault,
  });

  /// An answer that was not right to a question with a fault (#374): it is
  /// no attempt on its LO (§2.3), stays out of the calibration window (§5),
  /// raises no number in the session bar and keeps a recheck's LO in play
  /// for this session. A right one counts there as usual.
  bool get notRightOnFaultyQuestion =>
      questionFault != null && overallQuality != AnswerQuality.correct;
}

class ConductorDeps {
  const ConductorDeps({
    required this.getGoalSelection,
    required this.setSelectedRoot,
    required this.setSelectedChild,
    required this.clearPreferred,
    required this.getRootGoals,
    required this.getChildren,
    required this.upsertProgress,
    required this.getProgressAll,
    required this.getProgressByGoalId,
    required this.setLoDisplay,
    required this.addSystemNotice,
    required this.recordDebugEvent,
    required this.playCorrectAnswer,
    required this.playGoalReached,
    required this.showGoalReached,
    required this.pushConceptMastered,
    required this.getCalibration,
    required this.setCalibration,
    required this.getLoBelief,
    required this.getLoBeliefsForSubgoal,
    required this.getAllLoBeliefs,
    required this.upsertLoBelief,
    required this.appendTurnHistory,
    this.getMilestones = _noMilestones,
    this.getAskedLoIds = _nothingAsked,
    this.getChosenSubgoalId = _noneChosen,
  });

  final GoalSelectionState Function() getGoalSelection;
  final void Function(Goal?) setSelectedRoot;
  final void Function(Goal?) setSelectedChild;
  final void Function() clearPreferred;
  final Future<List<Goal>> Function() getRootGoals;
  final Future<List<Goal>> Function(String parentId) getChildren;
  final Future<void> Function(
    Progress p, {
    AnswerQuality? quality,
    bool recordHistory,
  })
  upsertProgress;
  final Future<List<Progress>> Function() getProgressAll;
  final Future<Progress?> Function(String goalId) getProgressByGoalId;

  /// Publishes the segments of the student's subgoal bar (#230, #325,
  /// §4.5): one per non-optional LO of the active subgoal, counting down the
  /// right answers it still needs. `null` when there is no active subgoal.
  final void Function(SubgoalLoDisplay?) setLoDisplay;

  /// Post a system pill in chat. Takes a [ChatNotice], not text — the
  /// conductor has no locale; the chat widget localizes (#23).
  final void Function(ChatNotice) addSystemNotice;
  final void Function(String name, [Map<String, Object?>?]) recordDebugEvent;
  final void Function() playCorrectAnswer;
  final void Function() playGoalReached;

  /// Invoked when [subgoal] is reached. Takes the goal, not its text — the
  /// splash shows its title and description in the app language (#211).
  final void Function(Goal subgoal) showGoalReached;

  /// Invoked when a subgoal with `kind == 'concept'` masters. The host
  /// (tutor_service) decides whether to show the level-up overlay and what
  /// numbers to put on it — the conductor only signals the event. Takes the
  /// goal, not its title, for the same reason as [showGoalReached].
  final void Function(Goal concept) pushConceptMastered;

  /// Calibration accessors. The current-account calibration substructure is
  /// embedded on `accounts/{uid}` (STUDENT_MODEL).
  final StudentCalibration Function() getCalibration;

  /// Writes the calibration after a graded answer. With [countOefening] the
  /// same account write counts one oefening (#217): the first graded answer
  /// to a question, never a follow-up.
  final Future<void> Function(StudentCalibration, {bool countOefening})
  setCalibration;

  final Future<LoBelief?> Function({
    required String subgoalId,
    required String loId,
  })
  getLoBelief;
  final Future<List<LoBelief>> Function(String subgoalId)
  getLoBeliefsForSubgoal;

  /// Every belief doc of the student, across subgoals — read once per
  /// session for the warm-up review selection (§1.5, #102, #194) and once
  /// per open recheck slot (§2.6, #187).
  final Future<List<LoBelief>> Function() getAllLoBeliefs;
  final Future<void> Function(LoBelief belief) upsertLoBelief;

  final Future<void> Function(PersistedTurnRecord record) appendTurnHistory;

  /// The grading milestones (#99), for the recheck slot (§2.6, #275): an
  /// open core LO (`Milestone.coreLoKeys`) is a candidate, and the LOs of a
  /// milestone whose deadline has not passed go first. Read once per open
  /// slot; a failed read reads none.
  final Future<List<Milestone>> Function() getMilestones;

  static Future<List<Milestone>> _noMilestones() async => const [];

  /// The LO of every question the student answered on a subgoal, oldest
  /// first, follow-ups left out — from `turn_history`, so that how long an
  /// LO has waited (§2.1, #399) carries over to the next session. Read once
  /// per session and subgoal; after a failed read the count starts at the
  /// session.
  final Future<List<String>> Function(String subgoalId) getAskedLoIds;

  static Future<List<String>> _nothingAsked(String subgoalId) async => const [];

  /// The subgoal the student chose to work on, in a class whose students
  /// choose themselves (#400, §1.7): where the walk to the next subgoal
  /// starts. `null` — none chosen, or a class without the setting — is the
  /// ordinary walk. Read at every walk.
  final Future<String?> Function() getChosenSubgoalId;

  static Future<String?> _noneChosen() async => null;
}

class Conductor {
  Conductor({required this._deps});

  final ConductorDeps _deps;

  // Per-subgoal in-flight state. Reset on every advance.
  String? _lastTargetLoId;

  /// The LO of every question answered on the active subgoal, oldest first:
  /// what an LO's wait is counted from ([_waited], §2.1, #399). Read from
  /// `turn_history` at the first ordinary plan on the subgoal
  /// ([_askedOn]), and extended by each answer after that. An answer, not a
  /// fired question, counts: that is what the history has, so a restart
  /// reads the same count — and an LO whose question was never answered is
  /// still waiting.
  ({String subgoalId, List<String> loIds})? _asked;

  // Sustained-failure counter (CONDUCTOR_POLICY §7.3). Per-session, not
  // persisted: a fresh `setTarget()` clears it.
  final List<bool> _recentFallbacks = [];
  bool _degraded = false;

  // Rolling cap on consecutive subgoal auto-skips during cascade-advance
  // (CONDUCTOR_POLICY §4.5). Also resets on `setTarget()`.
  int _cascadeDepth = 0;

  /// The last walk started at the subgoal the student chose (#400, §1.7)
  /// and found nothing open from there on, while something before it is.
  bool _chooseNext = false;

  // Holds the id of the just-mastered subgoal for the post-mastery status
  // report. TutorService picks this up and fires a status query.
  String? _pendingStatusReportGoalId;

  // Session-scoped event-emission state (CONDUCTOR_POLICY §8.2). All reset
  // on `setTarget()`.

  /// Consecutive-demotions counter. Increments on demotion, resets on
  /// promotion, otherwise unchanged. Crossing
  /// `repeatedDemotionsThreshold` fires `repeatedDemotions` once.
  int _consecutiveDemotions = 0;

  /// True after `repeatedDemotions` has fired in this session — prevents
  /// re-firing every subsequent demotion.
  bool _repeatedDemotionsFired = false;

  /// True after `sustainedLlmFailure` has fired (the turn the conductor
  /// flips into degraded mode).
  bool _sustainedLlmFailureFired = false;

  /// Subgoal id we last fired `singleLoDeadlock` for in this session.
  /// Idempotency guard so the event fires once per (session, subgoal).
  String? _singleLoDeadlockSubgoalId;

  /// Direct questions in a row (no follow-up, no warm-up review, no
  /// recheck) whose grade on the asked LO was lost (#229). The one that
  /// makes `targetSignalLostStrongRun` carries a strong `targetSignalLost`;
  /// a direct question whose grade arrived ends the run.
  int _lostTargetRun = 0;

  /// Attempts this session on each LO of the active subgoal since its last
  /// `correct`, keyed by [_attemptKey] (§2.3 second notch-drop rule, #227).
  /// An attempt is a graded answer to a question on the LO or to a
  /// follow-up on it; a warm-up review or a recheck is none. At
  /// `notchDropAfterAttempts` the next question on the LO is asked a notch
  /// lower, until a `correct` on it removes the entry.
  final Map<String, int> _attemptsWithoutCorrect = {};

  /// What each segment of the student's subgoal bar showed so far this
  /// session (#230, #325, §4.5), keyed by [_attemptKey], with the levels it
  /// was counted at: the next reading says why its number went up
  /// ([nextLoDisplayReading]). A new session reads the beliefs afresh.
  final Map<String, LoDisplayReading> _loDisplay = {};

  /// The bar as last published, to move its marker when a question is
  /// fired ([notePlannedQuestion]) without reading the beliefs again.
  SubgoalLoDisplay? _lastLoDisplay;

  /// The LO of the question on screen, for the marker on its segment
  /// (#325): set when a question on the active subgoal is fired, cleared by
  /// a warm-up review or a recheck (a question about another subgoal) and
  /// at [setTarget]. A follow-up keeps it.
  ({String subgoalId, String loId})? _questionLo;

  /// Pending audit event — populated when `_advanceWithCascadeCap` halts.
  /// Consumed by the next call to `integrateAnswer` so the cascade-halt
  /// rides on the same persisted turn that caused the advance.
  TurnSignalEvent? _pendingCascadeHaltEvent;

  /// True once this session's warm-up review (§1.5, #102) is settled: the
  /// review question was *fired* (`notePlannedQuestion`), or the check
  /// found nothing due (#194). A *found* review leaves it false, because
  /// the host calls `planNext` once at session start only to check for
  /// blocks and discards that plan: planning stays repeatable until the
  /// question is fired. A check that finds nothing closes the window for
  /// the rest of the session, so a review flag set mid-session (§2.4) waits
  /// for the next session instead of interrupting practice, and the belief
  /// read the check needs happens once per session, not per question.
  bool _warmUpSettled = false;

  /// Ordinary questions fired since the last question on another subgoal
  /// (a recheck or a warm-up review) — the recheck slot's spacing (§2.6,
  /// #187). The slot is open at `recheckSpacing`. Starts open on
  /// `setTarget`; a fired off-subgoal question and a slot check that found
  /// nothing due both set it back to 0.
  int _questionsSinceOffSubgoal = PolicyConstants.recheckSpacing;

  /// The recheck to ask next (#275, §2.6): set by a right answer on an LO a
  /// recheck brought back for its stamp ([RecheckRule.earnsStamp]) that is
  /// still not mastered; the next plan asks it again, in this session and
  /// past the slot's spacing. Spent when a recheck is fired.
  ({Recheck recheck, LearningObjective lo, ChatRequestType lastType})?
  _returnChain;

  /// `subgoalId/loId` of the LOs a warm-up review or a recheck brought back
  /// in this session and the student did not answer right (#275). Such an
  /// LO's doc says `returnWrongAt`, which makes it due at the *next*
  /// session; this keeps it from coming back in this one.
  final Set<String> _missedThisSession = {};

  /// The own question of the follow-up chain under way, while its answer
  /// was `partial` and it has not counted as right (#326, §4.1 condition 4,
  /// §6.2): a right follow-up on it, at either depth of a chain (§6.4),
  /// counts it as answered right ([countsAsRightOwnQuestion]) and spends
  /// this. Any answer that is no follow-up starts a new chain. A follow-up
  /// only ever comes right after its own question (§6.5), whatever happens
  /// to the session in between, so this is not reset with it.
  ({String subgoalId, String loId})? _partialOwnQuestion;

  /// The own question of the follow-up chain under way, once it counted as
  /// right (§4.1 condition 4): answered right (#279), or finished right in
  /// a follow-up (#326). A follow-up on it that is not right raises its
  /// segment with a reason that says this right answer keeps counting
  /// (#361, §4.5). Only the display reads it. Any answer that is no
  /// follow-up starts a new chain, as for [_partialOwnQuestion]. Since #372
  /// the TutorService presents no follow-up after a right answer (§6.3),
  /// so in the app no follow-up comes once this is set.
  ({String subgoalId, String loId})? _rightOwnQuestion;

  /// Called on session entry / when the active subgoal changes externally.
  /// Picks the next subgoal if needed and resets per-subgoal state.
  ///
  /// A subgoal the student picked back up (#280, §1.6) is the active one
  /// without a walk: the selection keeps the goal in progress, the one
  /// "Verder" returns to — read now when the app had none yet, without the
  /// "new goal" pill. The chat says what the oefeningen are about now, and
  /// how to go back.
  Future<void> setTarget() async {
    final selection = _deps.getGoalSelection();
    if (selection.preferredChild == null) {
      await _setTargetGoal();
      _dropStalePreferredRoot();
    } else if (selection.isSelfChosen) {
      if (selection.selectedChild == null) {
        await _setTargetGoal(announce: false);
      }
      final chosen = selection.preferredChild!;
      _deps.addSystemNotice(
        ChatNotice(
          ChatNoticeKind.selfChosenSubgoal,
          args: [chosen.title],
          goalId: chosen.id,
        ),
      );
    }
    final goal = _activeChildGoal;
    _lastTargetLoId = null;
    _asked = null;
    _recentFallbacks.clear();
    _degraded = false;
    _cascadeDepth = 0;
    _consecutiveDemotions = 0;
    _repeatedDemotionsFired = false;
    _sustainedLlmFailureFired = false;
    _singleLoDeadlockSubgoalId = null;
    _lostTargetRun = 0;
    _attemptsWithoutCorrect.clear();
    _pendingCascadeHaltEvent = null;
    _warmUpSettled = false;
    _questionsSinceOffSubgoal = PolicyConstants.recheckSpacing;
    _returnChain = null;
    _missedThisSession.clear();
    _deps.recordDebugEvent('conductor.subgoal_set', {'subgoalId': goal?.id});
    // #230: the session's bar starts from the beliefs as they are, without
    // a marker until a question is fired (#325).
    _loDisplay.clear();
    _questionLo = null;
    await _publishActiveLoDisplay();
  }

  /// Pick the next question. CONDUCTOR_POLICY §1 (entry) and §2 (per-question).
  /// The same algorithm covers both; the only difference is what's empty.
  Future<QuestionPlan> planNext() async {
    if (_degraded) {
      return QuestionPlan.degraded;
    }
    final selection = _deps.getGoalSelection();
    final subgoal = selection.activeChildGoal;
    if (subgoal == null) {
      return _chooseNext ? QuestionPlan.chooseNext : QuestionPlan.noResult;
    }

    final objectives = subgoal.objectives;
    if (objectives.isEmpty) {
      _deps.recordDebugEvent('conductor.empty_objectives', {
        'subgoalId': subgoal.id,
      });
      return QuestionPlan.emptyObjectives();
    }

    // #280 (§1.6): a subgoal the student picked back up has its own order,
    // and nothing interrupts it — no warm-up review, no recheck, no chained
    // return. They wait until the student is back on the goal in progress:
    // "Verder" starts a new session, which opens both slots again.
    if (selection.isSelfChosen) return _planSelfChosen(subgoal);

    // §1.5: the session opens with one review question on a stale,
    // once-mastered LO from an older subgoal, when there is one.
    if (!_warmUpSettled) {
      final warmUp = await _planWarmUp(selection: selection, active: subgoal);
      if (warmUp != null) return warmUp;
      // Nothing due at the start: no review this session (#194). A flag
      // raised during practice is for the next session's review.
      _warmUpSettled = true;
    }

    // #275: after a right answer on an LO a recheck brought back, the next
    // question is on it again — in this session, past the slot's spacing —
    // until it is mastered or an answer is not right.
    final chained = await _planChainedRecheck();
    if (chained != null) return chained;

    // §2.6 recheck slot (#187): every `recheckSpacing` questions, one
    // direct question on a not-yet-demonstrated LO of an earlier subgoal
    // that ordinary practice will no longer reach.
    if (_questionsSinceOffSubgoal >= PolicyConstants.recheckSpacing) {
      final recheck = await _planRecheck(selection: selection, active: subgoal);
      if (recheck != null) return recheck;
      // Nothing due: look again after another spacing, not on every
      // question. Planning stays repeatable — a found recheck changes
      // nothing until it is fired.
      _questionsSinceOffSubgoal = 0;
    }

    final beliefs = await _deps.getLoBeliefsForSubgoal(subgoal.id);
    final byId = {for (final b in beliefs) b.loId: b};
    final now = DateTime.now().toUtc();

    // Snapshots after applying decay.
    final snapshots = <String, BeliefSnapshot>{};
    final masteredLoIds = <String>{};
    final stuckLoIds = <String>{};
    for (final lo in objectives) {
      final b = byId[lo.id];
      if (b == null) {
        snapshots[lo.id] = const BeliefSnapshot(
          PolicyConstants.prior,
          PolicyConstants.prior,
        );
        continue;
      }
      final snap = applyDecay(
        alpha: b.alpha,
        beta: b.beta,
        lastUpdatedAt: b.lastUpdatedAt,
        now: now,
      );
      snapshots[lo.id] = snap;
      if (isMastered(snap, b)) {
        masteredLoIds.add(lo.id);
      } else if (isStuck(snap, ownQuestions: b.ownQuestions)) {
        stuckLoIds.add(lo.id);
      }
    }

    // Unmastered = one of the four conditions of §4.1 not met (#279: the
    // fourth, the right own questions, only without a stamp).
    final unmastered = objectives
        .where((lo) => !masteredLoIds.contains(lo.id))
        .toList(growable: false);

    final calibration = _deps.getCalibration().difficulty;

    // #230: the bar of the subgoal this question is about.
    _publishLoDisplay(subgoal, byId, calibration: calibration);

    LearningObjective target;
    String chosenReason;

    if (unmastered.isNotEmpty) {
      // #399 (CONDUCTOR_POLICY §2.1): a stuck LO (§4.4) only gets a turn
      // when every unmastered LO is stuck. It no longer holds the subgoal
      // back, the open ones do; the recheck slot (§2.6) brings it back once
      // the subgoal has advanced.
      final open = unmastered
          .where((lo) => !stuckLoIds.contains(lo.id))
          .toList(growable: false);
      final group = open.isNotEmpty ? open : unmastered;
      // Recency guard skips the previously-probed LO if the group has
      // another one.
      var pool = group.where((lo) => lo.id != _lastTargetLoId).toList();
      if (pool.isEmpty) pool = group.toList();
      // Lowest mean, weight as tiebreaker. Every open LO is a candidate:
      // since forgetting per answer (#278) an LO's mean moves on every
      // answer, so there is no saturated LO left to filter out and no
      // highest-mean fallback for one — an old doc at the cap shrinks to
      // below it at its next write.
      int byNeed(LearningObjective a, LearningObjective b) {
        final ma = snapshots[a.id]!.mean;
        final mb = snapshots[b.id]!.mean;
        if (ma != mb) return ma.compareTo(mb);
        // Higher weight wins on near-equal means.
        return b.weight.compareTo(a.weight);
      }

      pool.sort(byNeed);
      target = pool.first;
      // #399: no open LO waits longer than `openLoMaxWait` questions on the
      // subgoal's other LOs.
      final waitedLongest = open.isEmpty
          ? null
          : _waitedLongest(pool, await _askedOn(subgoal.id), byNeed);
      // Curriculum-order short-circuit during cold start: if every
      // snapshot is the prior, "lowest mean" ties on every LO — pick the
      // first in authoring order (CONDUCTOR_POLICY §1.1).
      final allFresh = unmastered.every((lo) {
        final snap = snapshots[lo.id]!;
        return snap.alpha == PolicyConstants.prior &&
            snap.beta == PolicyConstants.prior;
      });
      if (waitedLongest != null) {
        target = waitedLongest;
        chosenReason = 'open LO that waited longest';
      } else if (allFresh) {
        target = unmastered.first;
        chosenReason = 'cold start: first LO in order';
      } else if (open.isEmpty) {
        chosenReason = 'only stuck LOs left: lowest mean';
      } else if (pool.length < group.length) {
        chosenReason = 'lowest mean (recency relaxed)';
      } else {
        chosenReason = 'lowest mean unmastered';
      }
    } else {
      // All mastered: top-up branch. Pick the mastered LO with the lowest
      // mean (CONDUCTOR_POLICY §1.3). Every one of them can still move
      // (#278), so there is no saturated subgoal to decline.
      final sorted = objectives.toList()
        ..sort(
          (a, b) => snapshots[a.id]!.mean.compareTo(snapshots[b.id]!.mean),
        );
      target = sorted.first;
      chosenReason = 'all mastered: lowest mean';
    }

    final type = _pickType(
      target,
      snapshots[target.id]!,
      // #279: an unmastered target gets no multiple choice when a right
      // pick can no longer bring it to its stamp; a top-up of a mastered
      // subgoal (§1.3) has no stamp at stake.
      belief: unmastered.isNotEmpty ? byId[target.id] : null,
      previousType: byId[target.id]?.lastQuestionType,
      calibration: calibration,
    );
    final notchDropRules = await _shouldDropNotch(
      lo: target,
      subgoalId: subgoal.id,
      calibration: calibration,
    );
    final notchDrop = notchDropRules.isNotEmpty;
    final difficulty = notchDrop ? _stepDown(calibration) : calibration;

    final candidateStats = (unmastered.isNotEmpty ? unmastered : objectives)
        .take(3)
        .map(
          (lo) => CandidateLoStat(
            loId: lo.id,
            mean: snapshots[lo.id]!.mean,
            evidence: snapshots[lo.id]!.evidence,
          ),
        )
        .toList(growable: false);

    final reason = TurnSelectionReason(
      candidateLOs: candidateStats,
      chosenReason: chosenReason,
      notchDropFired: notchDrop,
      notchDropRules: notchDropRules,
    );

    return QuestionPlan(
      type: type,
      difficulty: difficulty,
      targetLOs: [target],
      reason: reason,
    );
  }

  /// The LOs asked on [subgoalId] so far ([_asked]), read on first use.
  Future<List<String>> _askedOn(String subgoalId) async {
    final known = _asked;
    if (known != null && known.subgoalId == subgoalId) return known.loIds;
    var loIds = <String>[];
    try {
      loIds = [...await _deps.getAskedLoIds(subgoalId)];
    } catch (e) {
      _deps.recordDebugEvent('conductor.asked_los_unread', {'error': '$e'});
    }
    _asked = (subgoalId: subgoalId, loIds: loIds);
    return loIds;
  }

  /// How many questions on other LOs came since the last one on [loId]; all
  /// of [asked] when it was never asked.
  static int _waited(String loId, List<String> asked) =>
      asked.length - 1 - asked.lastIndexOf(loId);

  /// The LO of [pool] that must be asked now, so that none of them waits
  /// longer than `openLoMaxWait` questions (§2.1, #399): the one that
  /// waited longest, on a tie the first by [byNeed]. `null` when nothing is
  /// pressing.
  ///
  /// One question serves one LO, so several near the limit at once have to
  /// start before it: with the longest wait first, the LO at position `i`
  /// gets its turn after `i` more questions. When that would be past the
  /// limit for any of them, the first goes now. With up to seven open LOs
  /// that keeps every wait within the limit; with more, no order can.
  static LearningObjective? _waitedLongest(
    List<LearningObjective> pool,
    List<String> asked,
    int Function(LearningObjective, LearningObjective) byNeed,
  ) {
    if (asked.isEmpty) return null;
    final waiting = pool.toList()
      ..sort((a, b) {
        final byWait = _waited(b.id, asked).compareTo(_waited(a.id, asked));
        return byWait != 0 ? byWait : byNeed(a, b);
      });
    for (var i = 0; i < waiting.length; i++) {
      if (_waited(waiting[i].id, asked) + i >= PolicyConstants.openLoMaxWait) {
        return waiting.first;
      }
    }
    return null;
  }

  /// The next question on a subgoal the student picked back up from the
  /// Leerpad (#280, CONDUCTOR_POLICY §1.6), to finish it or to review it.
  ///
  /// Finish ("afmaken"): its non-optional LOs without the mastery stamp —
  /// open or stuck — come first. Review ("herhalen"), once each of them
  /// carries the stamp: the stamped LOs. In either group the weakest first
  /// (the lowest decayed mean), on a tie the one asked longest ago
  /// (`lastProbedAt`, never asked first), then authoring order; the LO of
  /// the question before is skipped while the group has another. The type
  /// as for any probe (§2.2), with #279's rule while the LO is not mastered
  /// now, at the calibration and its notch drops (§2.3).
  ///
  /// The order of #399 (a stuck LO last, a limit on the wait) is not used
  /// here: this subgoal advances on nothing, and a stuck LO is what the
  /// student may have come back for.
  Future<QuestionPlan> _planSelfChosen(Goal subgoal) async {
    final objectives = subgoal.objectives;
    final beliefs = await _deps.getLoBeliefsForSubgoal(subgoal.id);
    final byId = {for (final b in beliefs) b.loId: b};
    final now = DateTime.now().toUtc();
    final calibration = _deps.getCalibration().difficulty;

    // #230: the bar of the subgoal this question is about.
    _publishLoDisplay(subgoal, byId, calibration: calibration);

    final snapshots = <String, BeliefSnapshot>{
      for (final lo in objectives)
        lo.id: switch (byId[lo.id]) {
          null => const BeliefSnapshot(
            PolicyConstants.prior,
            PolicyConstants.prior,
          ),
          final b => applyDecay(
            alpha: b.alpha,
            beta: b.beta,
            lastUpdatedAt: b.lastUpdatedAt,
            now: now,
          ),
        },
    };
    bool stamped(LearningObjective lo) => byId[lo.id]?.firstMasteredAt != null;

    final open = objectives
        .where((lo) => !lo.optional && !stamped(lo))
        .toList(growable: false);
    final finishing = open.isNotEmpty;
    final reviewable = objectives.where(stamped).toList(growable: false);
    // A subgoal of optional LOs only, none stamped, has neither: all of
    // them then.
    final group = finishing
        ? open
        : (reviewable.isNotEmpty ? reviewable : objectives);
    final order = {
      for (var i = 0; i < objectives.length; i++) objectives[i].id: i,
    };
    final sorted = group.toList()
      ..sort((a, b) {
        final byMean = snapshots[a.id]!.mean.compareTo(snapshots[b.id]!.mean);
        if (byMean != 0) return byMean;
        final pa = byId[a.id]?.lastDirectProbeAt;
        final pb = byId[b.id]?.lastDirectProbeAt;
        if (pa != pb) {
          if (pa == null) return -1;
          if (pb == null) return 1;
          final byAge = pa.compareTo(pb);
          if (byAge != 0) return byAge;
        }
        return order[a.id]!.compareTo(order[b.id]!);
      });
    final others = sorted.where((lo) => lo.id != _lastTargetLoId).toList();
    final target = others.isEmpty ? sorted.first : others.first;

    final snap = snapshots[target.id]!;
    final belief = byId[target.id];
    final type = _pickType(
      target,
      snap,
      // #279: no pick when one can no longer bring the LO to its stamp —
      // only while it is not mastered now.
      belief: belief == null || isMastered(snap, belief) ? null : belief,
      previousType: belief?.lastQuestionType,
      calibration: calibration,
    );
    final notchDropRules = await _shouldDropNotch(
      lo: target,
      subgoalId: subgoal.id,
      calibration: calibration,
    );
    final notchDrop = notchDropRules.isNotEmpty;

    _deps.recordDebugEvent('conductor.self_chosen_planned', {
      'subgoalId': subgoal.id,
      'loId': target.id,
      'finishing': finishing,
      'mean': snap.mean,
      'candidates': group.length,
    });

    return QuestionPlan(
      type: type,
      difficulty: notchDrop ? _stepDown(calibration) : calibration,
      targetLOs: [target],
      selfChosen: true,
      reason: TurnSelectionReason(
        candidateLOs: sorted
            .take(3)
            .map(
              (lo) => CandidateLoStat(
                loId: lo.id,
                mean: snapshots[lo.id]!.mean,
                evidence: snapshots[lo.id]!.evidence,
              ),
            )
            .toList(growable: false),
        chosenReason: finishing
            ? 'self-chosen: finish, weakest open LO'
            : 'self-chosen: review, weakest LO',
        notchDropFired: notchDrop,
        notchDropRules: notchDropRules,
      ),
    );
  }

  /// Warm-up review selection (CONDUCTOR_POLICY §1.5, #102, #112).
  ///
  /// Candidates are the LOs of the active root's *other* subgoals whose
  /// belief doc (a) was ever mastered by direct probing (`everMastered`)
  /// and (b) is due: either not written for `warmUpStaleAfter`, or flagged
  /// `regressedAt` — an incidental cross-subgoal negative (§2.4) suggested
  /// a gap and asked for a direct re-probe (#112, #167). Staleness is what
  /// keeps naturally recurring LOs out: a transfer credit (§3.7) bumps
  /// `lastUpdatedAt`, so an LO that later work keeps using is never stale.
  /// The flag is how a suspected gap gets checked without waiting for
  /// that clock — and, since #167, without the negative touching the
  /// belief at all.
  ///
  /// Regressed candidates come first (oldest flag wins), then stale ones
  /// (most stale wins); ties go to the lowest decayed mean.
  ///
  /// #275: a warm-up that was not answered right brings its LO back at the
  /// next session (`returnWrongAt`), instead of after another 30 days. Such
  /// an LO is flagged like a regressed one, and ranks with them by the age
  /// of its flag.
  ///
  /// The question is the gentlest acceptable type for the LO's kind, at the
  /// student's calibrated difficulty — a direct probe of that LO, so its
  /// answer is graded like any other (§3), ratchets included (§4.3), and
  /// the flag is cleared by that write.
  Future<QuestionPlan?> _planWarmUp({
    required GoalSelectionState selection,
    required Goal active,
  }) async {
    final root = selection.activeRootGoal;
    if (root == null) return null;
    final siblings = await _deps.getChildren(root.id);
    final others = siblings.where((g) => g.id != active.id).toList();
    if (others.isEmpty) return null;

    final beliefs = await _deps.getAllLoBeliefs();
    final byKey = {for (final b in beliefs) '${b.subgoalId}/${b.loId}': b};
    final now = DateTime.now().toUtc();

    final candidates =
        <
          ({
            Goal subgoal,
            LearningObjective lo,
            LoBelief belief,
            double mean,
            bool regressed,
            bool missed,
            DateTime? flaggedAt,
          })
        >[];
    for (final sub in others) {
      for (final lo in sub.objectives) {
        final key = '${sub.id}/${lo.id}';
        final b = byKey[key];
        if (b == null) continue;
        final regressed = b.regressedAt != null;
        // #275: its last warm-up was not answered right, in an earlier
        // session: it is back now.
        final missed =
            b.returnWrongAt != null && !_missedThisSession.contains(key);
        final stale =
            now.difference(b.lastUpdatedAt) >= PolicyConstants.warmUpStaleAfter;
        if (!regressed && !missed && !stale) continue;
        if (!everMasteredBelief(b)) continue;
        final snap = applyDecay(
          alpha: b.alpha,
          beta: b.beta,
          lastUpdatedAt: b.lastUpdatedAt,
          now: now,
        );
        final flags = [
          if (regressed) b.regressedAt!,
          if (missed) b.returnWrongAt!,
        ]..sort();
        candidates.add((
          subgoal: sub,
          lo: lo,
          belief: b,
          mean: snap.mean,
          regressed: regressed,
          missed: missed,
          flaggedAt: flags.isEmpty ? null : flags.first,
        ));
      }
    }
    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      final fa = a.flaggedAt;
      final fb = b.flaggedAt;
      if ((fa == null) != (fb == null)) return fa != null ? -1 : 1;
      final byAge = fa != null
          ? fa.compareTo(fb!)
          : a.belief.lastUpdatedAt.compareTo(b.belief.lastUpdatedAt);
      if (byAge != 0) return byAge;
      return a.mean.compareTo(b.mean);
    });
    final pick = candidates.first;

    final type = _gentlestTypeFor(pick.lo);

    _deps.recordDebugEvent('conductor.warm_up_planned', {
      'subgoalId': pick.subgoal.id,
      'loId': pick.lo.id,
      'staleDays': now.difference(pick.belief.lastUpdatedAt).inDays,
      'regressed': pick.regressed,
      if (pick.regressed)
        'regressedDays': now.difference(pick.belief.regressedAt!).inDays,
      'missed': pick.missed,
      'candidates': candidates.length,
    });

    return QuestionPlan(
      type: type,
      difficulty: _deps.getCalibration().difficulty,
      targetLOs: [pick.lo],
      warmUp: WarmUpReview(subgoal: pick.subgoal),
      reason: TurnSelectionReason(
        candidateLOs: candidates
            .take(3)
            .map(
              (c) => CandidateLoStat(
                loId: c.lo.id,
                mean: c.mean,
                evidence: applyDecay(
                  alpha: c.belief.alpha,
                  beta: c.belief.beta,
                  lastUpdatedAt: c.belief.lastUpdatedAt,
                  now: now,
                ).evidence,
              ),
            )
            .toList(growable: false),
        chosenReason: pick.flaggedAt == null
            ? 'warm-up review: most stale mastered LO'
            : pick.flaggedAt == pick.belief.regressedAt
            ? 'warm-up review: regressed mastered LO'
            : 'warm-up review: again after an answer that was not right',
        notchDropFired: false,
      ),
    );
  }

  /// The recheck slot (CONDUCTOR_POLICY §2.6, #187, #275).
  ///
  /// Ordinary practice only asks about the active subgoal (§2.1), and the
  /// warm-up review (§1.5) only about LOs that were once mastered. An LO
  /// the student left behind *without* the mastery stamp — its subgoal
  /// advanced on the other LOs, or on the stuck rule (§4.4) — is never
  /// asked again, so the stamp can never be earned: decay pulls the mean
  /// toward the prior, never up. Nor can a belief that later work lifted
  /// over the bar from the side (§2.4, #188): that moves no ratchet, so
  /// condition 3 stays open. The slot is that LO's way back: one
  /// direct question, graded like any probe of that LO (§3, ratchets and
  /// stamp included), so a right answer can complete the four conditions
  /// of §4.1 that the grade reads.
  ///
  /// Candidates are the LOs before the active subgoal in curriculum order —
  /// the active root's earlier subgoals and, since #275, every subgoal of
  /// an earlier root — whose belief doc one of the [RecheckRule]s finds due
  /// ([_recheckRuleFor], where each rule lives). A later subgoal would be a
  /// forward reference. Among candidates (#275): an LO of a milestone whose
  /// deadline has not passed first; then one a return in an earlier session
  /// did not get right (`returnWrongAt`); then rule priority (enum order),
  /// the oldest direct probe, and the highest decayed mean — the one
  /// closest to the stamp. Answering resets the LO's direct-probe clock
  /// (`LoBelief.lastProbedAt`), so a candidate comes back no sooner than its
  /// rule allows.
  ///
  /// The question is the gentlest acceptable type for the LO's kind at the
  /// calibrated difficulty — condition 3 of §4.1 wants a positive at
  /// calibration — except for a stuck LO (#275), which comes back a notch
  /// lower first ([NotchDropRule.stuckReturn]).
  Future<QuestionPlan?> _planRecheck({
    required GoalSelectionState selection,
    required Goal active,
  }) async {
    final root = selection.activeRootGoal;
    if (root == null) return null;
    final earlier = <({Goal subgoal, Goal? root})>[
      for (final g in await _deps.getChildren(root.id))
        if (g.id != active.id && g.order < active.order)
          (subgoal: g, root: null),
    ];
    // #275: the open LOs of an earlier root come back too. Roots are in
    // curriculum order, as the next-subgoal walk reads them.
    final roots = await _deps.getRootGoals();
    final rootIndex = roots.indexWhere((r) => r.id == root.id);
    for (final r in roots.take(rootIndex < 0 ? 0 : rootIndex)) {
      for (final g in await _deps.getChildren(r.id)) {
        earlier.add((subgoal: g, root: r));
      }
    }
    if (earlier.isEmpty) return null;

    final recentAccuracy = _deps.getCalibration().levelWeightedAccuracy;
    final beliefs = await _deps.getAllLoBeliefs();
    final byKey = {for (final b in beliefs) '${b.subgoalId}/${b.loId}': b};
    final milestones = await _readMilestones();
    final now = DateTime.now().toUtc();

    final candidates =
        <
          ({
            Goal subgoal,
            Goal? root,
            LearningObjective lo,
            LoBelief belief,
            BeliefSnapshot snap,
            RecheckRule rule,
            bool openMilestone,
            bool missed,
          })
        >[];
    for (final entry in earlier) {
      final subgoal = entry.subgoal;
      final openMilestone = milestones.any(
        (m) => m.subgoalIds.contains(subgoal.id) && isMilestoneOpen(m, now),
      );
      for (final lo in subgoal.objectives) {
        final key = '${subgoal.id}/${lo.id}';
        final b = byKey[key];
        if (b == null) continue;
        final snap = applyDecay(
          alpha: b.alpha,
          beta: b.beta,
          lastUpdatedAt: b.lastUpdatedAt,
          now: now,
        );
        // #275: a return in an earlier session was not answered right.
        final missed =
            b.returnWrongAt != null && !_missedThisSession.contains(key);
        final rule = _recheckRuleFor(
          belief: b,
          snap: snap,
          recentAccuracy: recentAccuracy,
          core: milestones.any((m) => m.isCore(subgoal.id, lo.id)),
          missedLastSession: missed,
          now: now,
        );
        if (rule == null) continue;
        candidates.add((
          subgoal: subgoal,
          root: entry.root,
          lo: lo,
          belief: b,
          snap: snap,
          rule: rule,
          openMilestone: openMilestone,
          missed: missed,
        ));
      }
    }
    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      // #275: the milestone still open first, where a stamp still counts
      // for the report (PUNTENFORMULE §5) — then the rest.
      if (a.openMilestone != b.openMilestone) return a.openMilestone ? -1 : 1;
      // #275: missed in an earlier session — back in this one.
      if (a.missed != b.missed) return a.missed ? -1 : 1;
      if (a.rule != b.rule) return a.rule.index.compareTo(b.rule.index);
      final pa = a.belief.lastDirectProbeAt;
      final pb = b.belief.lastDirectProbeAt;
      if (pa != pb) {
        // Never asked directly sorts first: the longest wait of all.
        if (pa == null) return -1;
        if (pb == null) return 1;
        final byAge = pa.compareTo(pb);
        if (byAge != 0) return byAge;
      }
      return b.snap.mean.compareTo(a.snap.mean);
    });
    final pick = candidates.first;
    final probedAt = pick.belief.lastDirectProbeAt;

    final calibration = _deps.getCalibration().difficulty;
    // #275: a stuck LO comes back a notch lower first — a notch drop
    // (§2.3): out of the calibration window like every recheck, and no
    // `lastPositiveAtCalibratedAt`. At easy it stays easy.
    final difficulty = pick.rule == RecheckRule.stuck
        ? _stepDown(calibration)
        : calibration;
    final notchDrop = difficulty != calibration;

    _deps.recordDebugEvent('conductor.recheck_planned', {
      'subgoalId': pick.subgoal.id,
      'loId': pick.lo.id,
      'rule': pick.rule.name,
      'mean': pick.snap.mean,
      if (probedAt != null) 'probeDays': now.difference(probedAt).inDays,
      'recentAccuracy': recentAccuracy,
      'candidates': candidates.length,
      if (pick.root != null) 'rootId': pick.root!.id,
      'openMilestone': pick.openMilestone,
      'missed': pick.missed,
    });

    return QuestionPlan(
      // #279: the recheck is that LO's way to its stamp, so a pick that
      // can no longer bring it there is not asked. An LO mastered now —
      // an unconfirmed one whose level only is missing — has none at stake.
      type: _gentlestTypeFor(
        pick.lo,
        belief: isMastered(pick.snap, pick.belief) ? null : pick.belief,
        snap: pick.snap,
        calibration: calibration,
      ),
      difficulty: difficulty,
      targetLOs: [pick.lo],
      recheck: Recheck(subgoal: pick.subgoal, rule: pick.rule, root: pick.root),
      reason: TurnSelectionReason(
        candidateLOs: candidates
            .take(3)
            .map(
              (c) => CandidateLoStat(
                loId: c.lo.id,
                mean: c.snap.mean,
                evidence: c.snap.evidence,
              ),
            )
            .toList(growable: false),
        chosenReason: _recheckReasons[pick.rule]!,
        notchDropFired: notchDrop,
        notchDropRules: notchDrop
            ? const [NotchDropRule.stuckReturn]
            : const [],
      ),
    );
  }

  /// The question after a right answer on an LO a recheck brought back
  /// (#275, §2.6): the same LO again, in this session, past the slot's
  /// spacing — so the two right own questions the stamp wants (#279) can
  /// fall in one session. At the calibration, never notch-dropped (a stuck
  /// LO's lower question was the first one), and another type than the one
  /// before when the kind has one. `null` when there is no such question,
  /// or the LO is mastered now.
  Future<QuestionPlan?> _planChainedRecheck() async {
    final chain = _returnChain;
    if (chain == null) return null;
    final sub = chain.recheck.subgoal;
    final b = await _deps.getLoBelief(subgoalId: sub.id, loId: chain.lo.id);
    final now = DateTime.now().toUtc();
    final snap = b == null
        ? null
        : applyDecay(
            alpha: b.alpha,
            beta: b.beta,
            lastUpdatedAt: b.lastUpdatedAt,
            now: now,
          );
    if (b == null || snap == null || isMastered(snap, b)) {
      _returnChain = null;
      return null;
    }
    final calibration = _deps.getCalibration().difficulty;
    final acceptable = _acceptableFor(
      chain.lo,
      belief: b,
      snap: snap,
      calibration: calibration,
    );
    final others = acceptable.where((t) => t != chain.lastType).toList();
    final pool = others.isEmpty ? acceptable : others;
    final def = _coldStartDefault[chain.lo.kind];
    final type = def != null && pool.contains(def)
        ? def
        : _gentlenessOrder.firstWhere(pool.contains, orElse: () => pool.first);

    _deps.recordDebugEvent('conductor.recheck_planned', {
      'subgoalId': sub.id,
      'loId': chain.lo.id,
      'rule': chain.recheck.rule.name,
      'mean': snap.mean,
      'chained': true,
      if (chain.recheck.root != null) 'rootId': chain.recheck.root!.id,
    });

    return QuestionPlan(
      type: type,
      difficulty: calibration,
      targetLOs: [chain.lo],
      recheck: Recheck(
        subgoal: sub,
        rule: chain.recheck.rule,
        root: chain.recheck.root,
        chained: true,
      ),
      reason: TurnSelectionReason(
        candidateLOs: [
          CandidateLoStat(
            loId: chain.lo.id,
            mean: snap.mean,
            evidence: snap.evidence,
          ),
        ],
        chosenReason: 'recheck: again after a right answer',
        notchDropFired: false,
      ),
    );
  }

  /// The milestones, for the recheck slot (#275); none when they cannot be
  /// read — the slot then works as before, without core LOs or order.
  Future<List<Milestone>> _readMilestones() async {
    try {
      return await _deps.getMilestones();
    } catch (e) {
      _deps.recordDebugEvent('conductor.milestones_unread', {'error': '$e'});
      return const [];
    }
  }

  /// Whether [m]'s deadline has not passed at [now] (#275): its report day
  /// (`dueAt`, local midnight at the start of the day) still counts, as the
  /// students work up to it on that day.
  static bool isMilestoneOpen(Milestone m, DateTime now) =>
      now.isBefore(m.dueAt.add(const Duration(days: 1)));

  /// `selectionReason.chosenReason` per recheck rule (§8.1).
  static const Map<RecheckRule, String> _recheckReasons = {
    RecheckRule.open: 'recheck: open core LO not asked for a week',
    RecheckRule.nearGoal: 'recheck: near goal not asked for a week',
    RecheckRule.unconfirmed:
        'recheck: high belief not confirmed by a direct right answer',
    RecheckRule.stuck: 'recheck: stuck LO, a notch lower first',
    RecheckRule.thin: 'recheck: thin stamp from before formula 1.1',
  };

  /// Which rule of the recheck slot finds [belief] due, if any (§2.6).
  /// [snap] is the decayed belief, [recentAccuracy] the student's
  /// `levelWeightedAccuracy` (null while the window is not full), [core]
  /// whether a milestone counts the LO as core, [missedLastSession] whether
  /// a return in an earlier session was not answered right
  /// (`returnWrongAt`, #275).
  ///
  /// Each rule is one branch here plus one [RecheckRule] value, checked in
  /// enum order; everything else about the question — slot, spacing,
  /// ordering, grading, the chat notice — is shared. That is the extension
  /// point for a next rule.
  static RecheckRule? _recheckRuleFor({
    required LoBelief belief,
    required BeliefSnapshot snap,
    required double? recentAccuracy,
    required bool core,
    required bool missedLastSession,
    required DateTime now,
  }) {
    final probedAt = belief.lastDirectProbeAt;
    final weekPassed =
        probedAt != null &&
        now.difference(probedAt) >= PolicyConstants.recheckAfter;
    // The clock of a return: a week without a direct probe — or, after a
    // return that was not answered right, the next session instead (#275:
    // "in plaats van na 7 of 30 dagen").
    final due = weekPassed || missedLastSession;
    // The brake (#187, kept by #275): the student's current work at their
    // level is good.
    final goodRecentWork =
        recentAccuracy != null &&
        recentAccuracy >= PolicyConstants.recheckRecentAccuracy;
    final demonstrated = everMasteredBelief(belief);
    final overTheBar = meetsMasteryMeanAndEvidence(snap);
    final stuck = isStuck(snap, ownQuestions: belief.ownQuestions);

    if (!demonstrated) {
      // #275 open: a core LO of a milestone, without a stamp, under the bar
      // and not stuck, at any mean — with forgetting (#278) it moves again.
      // Never asked directly (a doc from side signals): due at once.
      if (core &&
          !overTheBar &&
          !stuck &&
          (due || probedAt == null) &&
          goodRecentWork) {
        return RecheckRule.open;
      }
      // #187 near goal: just under the bar, left alone for a week, while the
      // student's current work at their level is good — the evaluation
      // tooling's "fossil" (tooling/evaluation/diagnostics.py), which the
      // teacher otherwise has to settle by hand at report time. Since #275
      // for an LO no milestone counts as core: an extension LO, or one of a
      // subgoal no milestone has yet.
      if (probedAt != null &&
          due &&
          snap.mean >= PolicyConstants.recheckMeanFloor &&
          snap.mean < PolicyConstants.masteryMeanThreshold &&
          goodRecentWork) {
        return RecheckRule.nearGoal;
      }
    }

    // #188 unconfirmed: the belief says "known" — conditions 1 and 2 of
    // §4.1 hold on the decayed reading — but no direct right answer backs
    // it: condition 3 never held (no positive at calibration), or the doc
    // cannot say at which level it did (no ratchet level: an old client's
    // doc, #165). Such a belief grows from what the grader saw in later
    // work (§2.4, §3.7) — real evidence, but it moves no ratchet, and
    // nothing else asks an earlier subgoal's LO. No recent-work gate: the
    // belief already says the student has it, the question lets them show
    // it. The same clock as a near goal, so a wrong answer that leaves the
    // belief high comes back at the next session (#275); an LO never asked
    // directly is due now.
    // #279: condition 4 open is the same case — a belief lifted over the
    // bar with fewer than two right own questions behind it, one of them
    // no multiple choice, and no stamp. A stamp that is there stays: a thin
    // one from before 1.1 is the [RecheckRule.thin] check below.
    final unconfirmed =
        belief.lastPositiveAtCalibratedAt == null ||
        belief.highestPositiveDifficulty == null ||
        (belief.firstMasteredAt == null &&
            !meetsOwnQuestionsCondition(
              ownQuestionsRight: belief.ownQuestionsRight,
              ownQuestionsRightNonMcq: belief.ownQuestionsRightNonMcq,
            ));
    if (unconfirmed && overTheBar && (probedAt == null || due)) {
      return RecheckRule.unconfirmed;
    }

    // #275 stuck: "nu niet", not "nooit". Without a stamp, a week after the
    // last direct probe (or the next session after a miss), with good
    // recent work; the question comes a notch lower.
    if (!demonstrated && stuck && due && goodRecentWork) {
      return RecheckRule.stuck;
    }

    // #275 thin: a stamp from before 1.1 on fewer than two right own
    // questions gets one check a week after its last direct probe. Once.
    if (isThinStamp(belief) &&
        belief.thinCheckedAt == null &&
        (probedAt == null || weekPassed) &&
        goodRecentWork) {
      return RecheckRule.thin;
    }
    return null;
  }

  /// The gentlest acceptable type for [lo]'s kind — the §1.1 cold-start
  /// default. Also the type of the one-question probes on another subgoal
  /// (§1.5 warm-up, §2.6 recheck), which have no per-LO rotation to follow.
  /// [belief], [snap] and [calibration] as for [_acceptableFor]: without a
  /// pick when one can no longer bring the LO to its stamp (#279) — then
  /// `socraticQuestion` for `recall`, `explainCode` for `predict`.
  static ChatRequestType _gentlestTypeFor(
    LearningObjective lo, {
    LoBelief? belief,
    BeliefSnapshot? snap,
    QuestionDifficulty? calibration,
  }) {
    final acceptable = _acceptableFor(
      lo,
      belief: belief,
      snap: snap,
      calibration: calibration,
    );
    final def = _coldStartDefault[lo.kind] ?? acceptable.first;
    return acceptable.contains(def) ? def : acceptable.first;
  }

  /// The acceptable types for [lo]'s kind (§2.2), without `mcQuestion` when
  /// a right pick can no longer bring the LO to its stamp
  /// (`belief_math.needsNonMcqQuestion`, #279) and the kind has another
  /// type. [belief] is the doc of an LO that is not mastered now — `null`
  /// for a mastered one, or one without a doc, which keeps every type; its
  /// decayed [snap] and the student's [calibration] go with it.
  static List<ChatRequestType> _acceptableFor(
    LearningObjective lo, {
    LoBelief? belief,
    BeliefSnapshot? snap,
    QuestionDifficulty? calibration,
  }) {
    final acceptable =
        _acceptableTypes[lo.kind] ?? const [ChatRequestType.socraticQuestion];
    if (belief == null || snap == null || calibration == null) {
      return acceptable;
    }
    if (!acceptable.contains(ChatRequestType.mcQuestion) ||
        acceptable.length == 1) {
      return acceptable;
    }
    if (!needsNonMcqQuestion(
      snap: snap,
      belief: belief,
      calibration: calibration,
    )) {
      return acceptable;
    }
    return acceptable
        .where((t) => t != ChatRequestType.mcQuestion)
        .toList(growable: false);
  }

  /// Acceptable types per LO `kind` (CONDUCTOR_POLICY §2.2).
  static const Map<LoKind, List<ChatRequestType>> _acceptableTypes = {
    LoKind.recall: [
      ChatRequestType.mcQuestion,
      ChatRequestType.socraticQuestion,
    ],
    LoKind.apply: [
      ChatRequestType.completeCodeQuestion,
      ChatRequestType.writeCodeQuestion,
    ],
    LoKind.predict: [
      ChatRequestType.mcQuestion,
      ChatRequestType.explainCodeQuestion,
      ChatRequestType.socraticQuestion,
    ],
    LoKind.reason: [
      ChatRequestType.explainCodeQuestion,
      ChatRequestType.socraticQuestion,
    ],
  };

  /// Cold-start defaults per LO kind (CONDUCTOR_POLICY §1.1) and gentleness
  /// ordering used when `belief.mean < 0.5`.
  static const Map<LoKind, ChatRequestType> _coldStartDefault = {
    LoKind.recall: ChatRequestType.mcQuestion,
    LoKind.apply: ChatRequestType.completeCodeQuestion,
    LoKind.predict: ChatRequestType.mcQuestion,
    LoKind.reason: ChatRequestType.explainCodeQuestion,
  };

  static const List<ChatRequestType> _gentlenessOrder = [
    ChatRequestType.mcQuestion,
    ChatRequestType.completeCodeQuestion,
    ChatRequestType.explainCodeQuestion,
    ChatRequestType.writeCodeQuestion,
    ChatRequestType.socraticQuestion,
  ];

  /// The type of the next question on [lo] (§2.2). [belief] is its doc
  /// when it is not mastered now (`null` otherwise), for the rule of #279
  /// ([_acceptableFor]); [calibration] the student's level.
  ///
  /// [previousType] is the type of the last question that had [lo] as its
  /// target: `LoBelief.lastQuestionType` of its doc, mastered or not (#312).
  /// It comes from the doc, not from the question before this one — the
  /// recency guard of §2.1 seldom asks an LO twice in a row, so the
  /// question before is nearly always on another LO. `null` without a doc
  /// or without the field: nothing is excluded then.
  static ChatRequestType _pickType(
    LearningObjective lo,
    BeliefSnapshot snap, {
    LoBelief? belief,
    required String? previousType,
    required QuestionDifficulty calibration,
  }) {
    final acceptable = _acceptableFor(
      lo,
      belief: belief,
      snap: snap,
      calibration: calibration,
    );
    final priorOnly =
        snap.alpha == PolicyConstants.prior &&
        snap.beta == PolicyConstants.prior;
    if (priorOnly) {
      // Cold-start default per kind. Falls back to the first acceptable if
      // the default is somehow not in the acceptable set.
      return _gentlestTypeFor(
        lo,
        belief: belief,
        snap: snap,
        calibration: calibration,
      );
    }
    final candidates = acceptable
        .where((t) => t.name != previousType)
        .toList(growable: false);
    final pool = candidates.isEmpty ? acceptable : candidates;
    if (snap.mean < 0.5) {
      // Gentlest remaining.
      for (final t in _gentlenessOrder) {
        if (pool.contains(t)) return t;
      }
      return pool.first;
    }
    // Otherwise pick the type least-recently used on this LO. Without
    // per-(lo, type) timestamps we approximate as: not the last-used type.
    // The exclusion already handled that, so just take the first in the
    // acceptable set (deterministic).
    return pool.first;
  }

  /// The §2.3 rules that ask the next question on [lo] one notch below
  /// [calibration] — empty when none does. Both rules drop the same one
  /// notch, never two, and at `easy` there is no lower level.
  Future<List<NotchDropRule>> _shouldDropNotch({
    required LearningObjective lo,
    required String subgoalId,
    required QuestionDifficulty calibration,
  }) async {
    if (calibration == QuestionDifficulty.easy) return const [];
    return _notchDropRulesFor(
      belief: await _deps.getLoBelief(subgoalId: subgoalId, loId: lo.id),
      subgoalId: subgoalId,
      loId: lo.id,
      calibration: calibration,
    );
  }

  /// [_shouldDropNotch] on the LO's doc [belief] as the caller has it.
  List<NotchDropRule> _notchDropRulesFor({
    required LoBelief? belief,
    required String subgoalId,
    required String loId,
    required QuestionDifficulty calibration,
  }) {
    if (calibration == QuestionDifficulty.easy) return const [];
    final rules = <NotchDropRule>[];
    // Two strikes at calibrated difficulty on this LO trigger a one-notch
    // drop. The literal rule is implemented via the
    // `recentNegativesAtCalibrated` counter on `LoBelief`: it increments on
    // each strong negative at calibration and resets on any positive (any
    // difficulty). The override releases the next time a positive lands on
    // this LO, hence the `lastPositiveAtCalibratedAt is null` guard — once
    // the student has demonstrated this LO at calibration, we no longer
    // gate it back to easy.
    if (belief != null &&
        belief.lastPositiveAtCalibratedAt == null &&
        belief.recentNegativesAtCalibrated >= 2) {
      rules.add(NotchDropRule.strongNegatives);
    }
    // #227: a run of attempts without a correct answer, whatever signals
    // the grader gave with them — a "partial" often comes with a positive,
    // which resets the strike counter and closes the guard above. No such
    // guard here: the run is this session's, and a correct answer ends it.
    final attempts = _attemptsWithoutCorrect[_attemptKey(subgoalId, loId)];
    if ((attempts ?? 0) >= PolicyConstants.notchDropAfterAttempts) {
      rules.add(NotchDropRule.attemptsWithoutCorrect);
    }
    return rules;
  }

  static String _attemptKey(String subgoalId, String loId) =>
      '$subgoalId/$loId';

  QuestionDifficulty _stepDown(QuestionDifficulty d) {
    switch (d) {
      case QuestionDifficulty.easy:
        return QuestionDifficulty.easy;
      case QuestionDifficulty.medium:
        return QuestionDifficulty.easy;
      case QuestionDifficulty.hard:
        return QuestionDifficulty.medium;
    }
  }

  /// Records that the question described by [plan] is now the in-flight
  /// question. TutorService calls this immediately after deciding to fire
  /// a request so per-LO recency tracking lines up with the actual probe.
  void notePlannedQuestion(QuestionPlan plan) {
    if (plan.isOffSubgoal) {
      // A warm-up or a recheck is not a probe of the active subgoal: leave
      // its per-subgoal recency tracking alone. Either one closes the
      // recheck slot for the next `recheckSpacing` questions (§2.6); a
      // warm-up also spends the session's one warm-up (§1.5).
      if (plan.isWarmUp) _warmUpSettled = true;
      _questionsSinceOffSubgoal = 0;
      // A fired recheck spends the question that was to follow a right
      // answer (#275); its own answer decides whether another follows.
      if (plan.isRecheck) _returnChain = null;
      // #325: no segment of the bar is this question's.
      _moveLoDisplayMarker(null);
      return;
    }
    _questionsSinceOffSubgoal += 1;
    _lastTargetLoId = plan.targetLOs.isEmpty ? null : plan.targetLOs.first.id;
    final subgoalId = _activeChildGoal?.id;
    _moveLoDisplayMarker(
      _lastTargetLoId == null || subgoalId == null
          ? null
          : (subgoalId: subgoalId, loId: _lastTargetLoId!),
    );
  }

  /// Integrate a graded answer (CONDUCTOR_POLICY §3 + §4 + §5).
  ///
  /// [plan] is the plan that produced the question; the conductor needs it
  /// to know which LO was the intended target, what difficulty was set, and
  /// to populate the `selectionReason` on the persisted turn record.
  Future<TurnOutcome> integrateAnswer({
    required QuestionPlan plan,
    required GradedAnswer answer,
  }) async {
    final selection = _deps.getGoalSelection();
    final subgoal = selection.activeChildGoal;
    final targetLo = plan.targetLOs.isEmpty ? null : plan.targetLOs.first;

    // #326: a follow-up continues the chain of the own question before it,
    // which may still count as right; any other answer starts a new chain.
    final partialOwn = answer.isFollowUp ? _partialOwnQuestion : null;
    if (!answer.isFollowUp) {
      _partialOwnQuestion = null;
      _rightOwnQuestion = null;
    }

    final events = <TurnSignalEvent>[];
    // Every signal of this turn that does not count, with why (#228): the
    // scope check's, then the conductor's own below.
    final dropped = <DroppedSignal>[...answer.droppedSignals];

    // Track sustained-failure (degraded mode rule §7.3). Grading calls
    // only: a pick graded from a bank question's answer key (§2.7) says
    // nothing about the grader.
    if (!answer.fromAnswerKey) {
      _recentFallbacks.add(answer.hadFallback);
      while (_recentFallbacks.length > PolicyConstants.degradedWindow) {
        _recentFallbacks.removeAt(0);
      }
    }
    final fallbackCount = _recentFallbacks.where((f) => f).length;
    if (fallbackCount >= PolicyConstants.degradedThreshold) {
      final wasDegraded = _degraded;
      _degraded = true;
      if (!wasDegraded) {
        _deps.addSystemNotice(
          const ChatNotice(ChatNoticeKind.feedbackDegraded),
        );
        _deps.recordDebugEvent('conductor.degraded_mode', {
          'fallbackCount': fallbackCount,
        });
      }
      if (!_sustainedLlmFailureFired) {
        _sustainedLlmFailureFired = true;
        events.add(
          TurnSignalEvent.of(
            TurnSignalEventKind.sustainedLlmFailure,
            details: {
              'fallbackCount': fallbackCount,
              'window': PolicyConstants.degradedWindow,
            },
          ),
        );
      }
    }

    // #225: the grader's signal on the asked LO fell outside the grading
    // scope. The app chose that LO, so the scope was wrong, not the grader:
    // logged like any declined signal, and put on the turn, so that an
    // oefening that counted for nothing on its own LO shows in
    // `turn_history` (§8.2). `fallback` says whether the weak fallback
    // signal on the target stood in for it (every signal dropped) or the
    // target got nothing at all.
    //
    // #229: one is an audit line; the direct question that makes
    // `targetSignalLostStrongRun` in a row is the teacher's business during
    // the lesson — strong, with the length of the run. Oefeningen that
    // count for nothing while mostly right are what `noProgress` misses.
    // Follow-ups, warm-up reviews and rechecks neither lengthen nor end
    // the run.
    final direct = !answer.isFollowUp && !plan.isOffSubgoal;
    if (direct) {
      _lostTargetRun = answer.lostTargetSignals.isEmpty
          ? 0
          : _lostTargetRun + 1;
    }
    if (answer.lostTargetSignals.isNotEmpty) {
      // Already among the scope check's drops: logged here, not added.
      for (final sig in answer.lostTargetSignals) {
        _dropSignal(sig, SignalDropReason.targetOutOfScope);
      }
      final lost = answer.lostTargetSignals.first;
      final rootId = selection.activeRootGoal?.id;
      final strong =
          direct && _lostTargetRun == PolicyConstants.targetSignalLostStrongRun;
      events.add(
        TurnSignalEvent(
          kind: TurnSignalEventKind.targetSignalLost,
          severity: strong
              ? TurnSignalEventSeverity.strong
              : TurnSignalEventSeverity.audit,
          details: {
            'subgoalId': lost.subgoalId,
            'loId': lost.loId,
            'signal': lost.kind.name,
            'strength': lost.strength.name,
            if (rootId != null) 'activeRootId': rootId,
            'fallback': answer.hadFallback,
            if (strong) 'run': _lostTargetRun,
          },
        ),
      );
    }

    if (subgoal == null) {
      // Nothing to update — not even the oefening counter (#217): with no
      // active subgoal there is no calibration write for it to ride on.
      // `tooling/xp/backfill.py` skips these turns the same way.
      return TurnOutcome(
        overallQuality: answer.overallQuality,
        subgoalAdvanced: false,
        degraded: _degraded,
        loSignals: const [],
        appliedSignals: const [],
        loStatusAfter: const [],
        subgoalProgressAfter: 0.0,
        calibrationBefore: _deps.getCalibration().difficulty,
        calibrationAfter: _deps.getCalibration().difficulty,
        hadFallback: answer.hadFallback,
        signalEvents: events,
        droppedSignals: List.unmodifiable(dropped),
      );
    }

    final calibrationBefore = _deps.getCalibration().difficulty;

    if (answer.overallQuality == AnswerQuality.correct) {
      _deps.playCorrectAnswer();
    }

    // §2.3 second notch-drop rule (#227): every graded answer to a question
    // on an LO of the active subgoal — the question itself, at whatever
    // level it was asked, or a follow-up on it — is an attempt on that LO,
    // and only `correct` ends the run. A warm-up review or a recheck is no
    // attempt: one question on older material, where a miss says
    // "forgotten" rather than "too hard", never notch-dropped itself, on an
    // LO of an earlier subgoal that this session's planning does not ask.
    // Nor is an answer that was not right to a question with a fault
    // (#374): the miss was the question's.
    if (targetLo != null &&
        !plan.isOffSubgoal &&
        !answer.notRightOnFaultyQuestion) {
      final key = _attemptKey(subgoal.id, targetLo.id);
      if (answer.overallQuality == AnswerQuality.correct) {
        _attemptsWithoutCorrect.remove(key);
      } else {
        _attemptsWithoutCorrect[key] = (_attemptsWithoutCorrect[key] ?? 0) + 1;
      }
    }

    // #399: one more question on the active subgoal, for how long its other
    // LOs have waited (§2.1) — whatever the answer or its signals. Not a
    // follow-up, and not a question on another subgoal.
    final asked = _asked;
    if (targetLo != null &&
        !answer.isFollowUp &&
        !plan.isOffSubgoal &&
        asked != null &&
        asked.subgoalId == subgoal.id) {
      asked.loIds.add(targetLo.id);
    }

    // ---- Belief updates --------------------------------------------------
    // For follow-up grading: cap strength at `weak` and treat the
    // difficulty multiplier as `medium` regardless of the original probe's
    // difficulty (CONDUCTOR_POLICY §6.2). The notch-drop counter and both
    // ratchets (`lastPositiveAtCalibratedAt`, `highestPositiveDifficulty`)
    // are skipped because a follow-up wasn't a calibrated probe.
    final appliedSignals = <TurnAppliedSignal>[];
    final touchedLoIds = <String>{};
    // A warm-up review (§1.5) or a recheck (§2.6) is a direct probe of an
    // LO in another subgoal: its signal lands on that LO's doc through the
    // same update as an active-subgoal signal — ratchets, stamp and the
    // direct-probe clock included. Any other signal outside the active
    // subgoal is an *incidental cross-subgoal* signal (#108, §2.4): the
    // grader saw the answer reveal something about an LO of an earlier
    // subgoal of the root. A positive is ordinary evidence on
    // that LO's doc, treated as `medium` and with nothing but `(α, β)` and
    // the clock moving (`crossSubgoalSignalDeltas`). A negative is not
    // evidence at all (#167): it is inferred from an answer about something
    // else, by a probe not designed for this LO, and it lands by definition
    // on LOs the tutor no longer probes directly — so a debit here would
    // never be re-tested and would quietly erase demonstrated mastery from
    // everything the belief steers (question choice, stuck detection, the
    // progress bar). It writes nothing to the belief and instead flags a
    // once-mastered LO for next session's warm-up review (§1.5); that
    // direct probe is the measurement that counts, in full. A neutral says
    // even less than a negative and is not written at all (#204): no doc
    // at the prior, no clock — a bumped `lastUpdatedAt` would keep an old
    // LO out of the warm-up review (§1.5) on nothing. Forward references
    // (a later subgoal) are dropped per the LLM contract; scope was
    // otherwise validated upstream.
    final offSubgoal = plan.offSubgoal;
    final targetSubgoalId = offSubgoal?.id ?? subgoal.id;
    final reviewFlags = <TurnReviewFlag>[];
    // LOs outside the active subgoal written, flagged or named neutral this
    // turn, `subgoalId/loId` → why: a transfer nomination on one of them is
    // dropped, so the same answer never counts twice on one LO (§3.7) — nor
    // credits an LO the grader just called inconclusive (#204).
    final writtenElsewhere = <String, String>{};
    if (offSubgoal != null && targetLo != null) {
      writtenElsewhere['${offSubgoal.id}/${targetLo.id}'] = plan.isWarmUp
          ? 'warm-up target'
          : 'recheck target';
    }
    // The root's subgoals, read on the first cross-subgoal signal only.
    List<Goal>? siblings;
    // #279: a positive of a multiple-choice question weighs half, from the
    // key or the grader, on the target and from the side. A follow-up on
    // one is free text (§6.2), weighed as any follow-up.
    final multipleChoice =
        plan.type == ChatRequestType.mcQuestion && !answer.isFollowUp;
    // One own question per question (#278), should the grader name the
    // target twice against the contract (§3.5). A follow-up's first signal
    // on the target is likewise the one that may count it (#326).
    var ownQuestionCounted = false;
    var followUpTargetSeen = false;
    // The target's doc as this turn wrote it, for what a return does next
    // (#275).
    LoBelief? targetWritten;
    // #275: a warm-up review or a recheck brought its LO back. Not the one
    // check of a thin stamp, whose stamp stays whatever the answer.
    final thinCheck = plan.recheck?.rule == RecheckRule.thin;
    final returned = plan.isOffSubgoal && !answer.isFollowUp && !thinCheck;
    final answeredRight = answer.overallQuality == AnswerQuality.correct;
    // #374: the question itself was wrong. What its fault covers — every
    // signal of a pick of a disputed key, the negatives of a flawed
    // question — counts for nothing: no weight, no clock, no own question.
    final fault = answer.questionFault;
    for (final sig in answer.signals) {
      if (fault != null && fault.covers(sig)) {
        _dropSignal(sig, fault.dropReason, dropped);
        continue;
      }
      final String signalSubgoalId;
      final LearningObjective? lo;
      var isCrossSubgoal = false;
      if (sig.subgoalId == subgoal.id) {
        signalSubgoalId = subgoal.id;
        lo = subgoal.objectives.firstWhereOrNull((o) => o.id == sig.loId);
      } else if (offSubgoal != null &&
          sig.subgoalId == offSubgoal.id &&
          targetLo != null &&
          sig.loId == targetLo.id) {
        signalSubgoalId = offSubgoal.id;
        lo = targetLo;
      } else {
        siblings ??= await _rootSubgoals(selection);
        final other = siblings.firstWhereOrNull((g) => g.id == sig.subgoalId);
        if (other == null) {
          _dropSignal(sig, SignalDropReason.outsideActiveRoot, dropped);
          continue;
        }
        if (other.order > subgoal.order) {
          _dropSignal(sig, SignalDropReason.laterSubgoal, dropped);
          continue;
        }
        signalSubgoalId = other.id;
        lo = other.objectives.firstWhereOrNull((o) => o.id == sig.loId);
        isCrossSubgoal = true;
      }
      if (lo == null) {
        _dropSignal(sig, SignalDropReason.unknownLo, dropped);
        continue;
      }
      if (isCrossSubgoal && sig.kind == LoSignalKind.neutral) {
        // #204: no weight, and no measurement either — nobody asked this
        // LO, and the grader saw nothing either way. Nothing is written: no
        // doc at the prior for an LO never probed (§3.5), no `lastUpdatedAt`
        // that would pass for fresh evidence (§1.5 staleness, the proposal's
        // `staleLoCount`). Only logged, like any declined signal.
        _dropSignal(sig, SignalDropReason.incidentalNeutral, dropped);
        writtenElsewhere.putIfAbsent(
          '$signalSubgoalId/${sig.loId}',
          () => 'incidental neutral',
        );
        continue;
      }
      if (isCrossSubgoal && sig.kind == LoSignalKind.negative) {
        // #167: a prompt, not evidence. Nothing on the belief moves — not
        // `(α, β)`, not the clock. A once-mastered LO gets (or keeps) the
        // review flag; an LO never mastered is not review material (§1.5)
        // and nothing is written at all — no doc at the prior for an LO
        // never probed (§3.5 is the positive path).
        final key = '$signalSubgoalId/${sig.loId}';
        final existing = await _deps.getLoBelief(
          subgoalId: signalSubgoalId,
          loId: sig.loId,
        );
        final flaggedAt = nextRegressedAt(
          current: existing?.regressedAt,
          directProbe: false,
          everMastered: existing != null && everMasteredBelief(existing),
          negative: true,
          now: DateTime.now().toUtc(),
        );
        if (flaggedAt != null) {
          if (existing!.regressedAt == null) {
            await _deps.upsertLoBelief(
              existing.copyWith(regressedAt: flaggedAt),
            );
          }
          reviewFlags.add(
            TurnReviewFlag(subgoalId: signalSubgoalId, loId: sig.loId),
          );
        }
        _deps.recordDebugEvent('conductor.incidental_negative', {
          'subgoalId': signalSubgoalId,
          'loId': sig.loId,
          'strength': sig.strength.name,
          'flagged': flaggedAt != null,
          if (flaggedAt != null)
            'alreadyFlagged': existing!.regressedAt != null,
          if (flaggedAt == null) 'reason': 'never mastered',
        });
        // Still "this answer is on record for this LO": a transfer
        // nomination on it is dropped (§3.7).
        writtenElsewhere.putIfAbsent(key, () => 'flagged for review');
        // Not evidence (#228): on the turn's content doc with the drops —
        // its own debug event above, not `signal_dropped`.
        dropped.add(DroppedSignal(sig, SignalDropReason.incidentalNegative));
        continue;
      }
      final isTarget =
          signalSubgoalId == targetSubgoalId && sig.loId == targetLo?.id;
      final existing = await _deps.getLoBelief(
        subgoalId: signalSubgoalId,
        loId: sig.loId,
      );
      final now = DateTime.now().toUtc();
      double alpha = existing?.alpha ?? PolicyConstants.prior;
      double beta = existing?.beta ?? PolicyConstants.prior;
      DateTime baseUpdatedAt = existing?.lastUpdatedAt ?? now;
      // Decay-on-read so subsequent persisted values are post-decay.
      final snap = applyDecay(
        alpha: alpha,
        beta: beta,
        lastUpdatedAt: baseUpdatedAt,
        now: now,
      );
      alpha = snap.alpha;
      beta = snap.beta;

      // §6.2 weak-cap: weaker = larger enum index (strong, moderate, weak).
      // For follow-up signals we keep sig.strength if it's already at-or-
      // weaker-than `weak` (i.e. weak), otherwise we floor it to `weak`.
      final effectiveStrength = answer.isFollowUp
          ? (sig.strength.index >= LoSignalStrength.weak.index
                ? sig.strength
                : LoSignalStrength.weak)
          : sig.strength;
      final effectiveDifficulty = answer.isFollowUp
          ? QuestionDifficulty.medium
          : plan.difficulty;
      final deltas = isCrossSubgoal
          ? crossSubgoalSignalDeltas(
              kind: sig.kind,
              strength: effectiveStrength,
              provenance: answer.provenance,
              multipleChoice: multipleChoice,
            )
          : signalDeltas(
              kind: sig.kind,
              strength: effectiveStrength,
              difficulty: effectiveDifficulty,
              provenance: answer.provenance,
              multipleChoice: multipleChoice,
            );
      final next = applyEvidence(
        alpha: alpha,
        beta: beta,
        alphaDelta: deltas.alphaDelta,
        betaDelta: deltas.betaDelta,
        // #311: an answer that is not wrong never takes mastery away.
        mastered: isMastered(snap, existing),
      );
      final hasPositive = sig.kind == LoSignalKind.positive;
      final hasNegative = sig.kind == LoSignalKind.negative;
      final isStrong = effectiveStrength == LoSignalStrength.strong;
      final atOrAbove = _difficultyAtLeast(plan.difficulty, calibrationBefore);
      final exactlyAtCalibration = plan.difficulty == calibrationBefore;
      // The ratchets and the notch-drop counter move only on a calibrated
      // probe of *this* LO: not on follow-up grading (§6.2) and not on a
      // cross-subgoal incidental (§2.4) — the difficulty was set for the
      // target LO, so a hard loop exercise must not certify `print()` at
      // hard, nor strike it.
      final isCalibratedProbeOfThisLo = !answer.isFollowUp && !isCrossSubgoal;
      // The ratchets also need the question to be *about* this LO (#276,
      // the narrow #257): a signal on another LO of the active subgoal is a
      // direct write — weight, strike counter and probe clock as above — but
      // the difficulty was chosen for the target, so it certifies nothing.
      // Without this, two side mentions in the lesson time stamped an LO
      // nobody asked. That is the LO's *own question* (#278): the count the
      // stuck rule reads (§4.4), once per question.
      final movesRatchets = isCalibratedProbeOfThisLo && isTarget;
      final countsAsOwnQuestion = movesRatchets && !ownQuestionCounted;
      if (countsAsOwnQuestion) ownQuestionCounted = true;
      // #326: the follow-up's first signal on the LO of an own question that
      // was `partial` and has not counted yet. The follow-up runs on its own
      // question's plan, so the type below is that question's.
      final firstOnTargetOfFollowUp =
          answer.isFollowUp && isTarget && !followUpTargetSeen;
      if (firstOnTargetOfFollowUp) followUpTargetSeen = true;
      final followUpOnPartial =
          firstOnTargetOfFollowUp &&
          partialOwn != null &&
          partialOwn.subgoalId == signalSubgoalId &&
          partialOwn.loId == sig.loId;
      // Condition 4 of §4.1: the own question answered right (#279), or
      // finished right in a follow-up (#326) — and whether it was no
      // multiple choice.
      final ownRight = countsAsRightOwnQuestion(
        quality: answer.overallQuality,
        kind: sig.kind,
        ownQuestion: countsAsOwnQuestion,
        followUpOnPartial: followUpOnPartial,
      );
      if (countsAsOwnQuestion &&
          answer.overallQuality == AnswerQuality.partial) {
        _partialOwnQuestion = (subgoalId: signalSubgoalId, loId: sig.loId);
      }
      // #361: for the bar's popup, should a follow-up on it not be right.
      if (ownRight) {
        _rightOwnQuestion = (subgoalId: signalSubgoalId, loId: sig.loId);
      }
      if (followUpOnPartial && ownRight) {
        // Once per own question, in a chain too (§6.4).
        _partialOwnQuestion = null;
        _deps.recordDebugEvent('conductor.follow_up_counted', {
          'subgoalId': signalSubgoalId,
          'loId': sig.loId,
          'chainDepth': answer.chainDepth,
        });
      }
      // A doc with a stamp but without the counts (from before 1.1) keeps
      // them missing — a written stamp, or one an old build gave and did
      // not write (`everMastered`): a count started now would read that
      // stamp as a thin one (#275). The release fills them from
      // `turn_history` (#281). Any other doc counts, from 0 when it had
      // none.
      final keepCountsMissing =
          existing != null &&
          !existing.hasRightCounts &&
          everMasteredBelief(existing);
      final nextOwnRight = keepCountsMissing
          ? null
          : (existing?.ownQuestionsRight ?? 0) + (ownRight ? 1 : 0);
      final nextOwnRightNonMcq = keepCountsMissing
          ? null
          : (existing?.ownQuestionsRightNonMcq ?? 0) +
                (ownRight && plan.type != ChatRequestType.mcQuestion ? 1 : 0);
      final newPositiveAtCalibrated =
          (movesRatchets && hasPositive && atOrAbove) ? now : null;
      // #103 three-level ratchet: absolute, not calibration-relative — the
      // difficulty actually asked (a notch-dropped probe at easy counts as
      // easy).
      final nextHighestPositiveDifficulty = movesRatchets
          ? ratchetHighestPositiveDifficulty(
              current: existing?.highestPositiveDifficulty,
              kind: sig.kind,
              difficulty: plan.difficulty,
            )
          : existing?.highestPositiveDifficulty;

      // §2.3 counter: bump on a strong-negative at calibration, reset on
      // any positive (any difficulty / any strength), unchanged otherwise.
      // Moderate and weak negatives are too noisy to count as a strike —
      // see §2.3 "Two-strikes over one-strike" and the strong-negative
      // requirement on the most-recent answer.
      var nextNegativesAtCalibrated =
          existing?.recentNegativesAtCalibrated ?? 0;
      if (isCalibratedProbeOfThisLo) {
        if (hasPositive) {
          nextNegativesAtCalibrated = 0;
        } else if (hasNegative && exactlyAtCalibration && isStrong) {
          nextNegativesAtCalibrated += 1;
        }
      }

      final nextPositiveAtCalibrated =
          newPositiveAtCalibrated ?? existing?.lastPositiveAtCalibratedAt;
      // #101 one-way mastery stamp. A doc from before the field existed
      // that reads as "mastered at its last write" keeps that verdict
      // durably (dated to that write) even if this turn leaves it below
      // mastery; otherwise the stamp is set the first time all four
      // conditions hold after this write.
      var nextFirstMasteredAt = existing?.firstMasteredAt;
      if (nextFirstMasteredAt == null) {
        final legacyMastered = existing != null && everMasteredBelief(existing);
        // #279: all four conditions, the right own questions after this
        // write included.
        final masteredAfter =
            meetsMasteryMeanAndEvidence(next) &&
            nextPositiveAtCalibrated != null &&
            meetsOwnQuestionsCondition(
              ownQuestionsRight: nextOwnRight,
              ownQuestionsRightNonMcq: nextOwnRightNonMcq,
            );
        if (legacyMastered) {
          nextFirstMasteredAt = existing.lastUpdatedAt;
        } else if (masteredAfter) {
          nextFirstMasteredAt = now;
        }
      }

      // #275: a return not answered right brings the LO back at the next
      // session (`returnWrongAt`); any other own question on it — a right
      // return, or a question on its own subgoal — settles that. The thin
      // check leaves it, and marks the stamp as checked.
      final nextReturnWrongAt = !countsAsOwnQuestion || thinCheck
          ? existing?.returnWrongAt
          : (returned && !answeredRight ? now : null);
      final nextThinCheckedAt = countsAsOwnQuestion && thinCheck
          ? now
          : existing?.thinCheckedAt;

      // #112 warm-up review flag (§1.5). A direct probe of the LO — this
      // turn's target, in-subgoal incidentals, follow-ups — clears it; a
      // cross-subgoal positive (the only cross-subgoal signal that gets
      // this far, #167) leaves it as it was.
      final nextRegressed = nextRegressedAt(
        current: existing?.regressedAt,
        directProbe: !isCrossSubgoal,
        everMastered: nextFirstMasteredAt != null,
        negative: hasNegative,
        now: now,
      );

      final updated = LoBelief(
        subgoalId: signalSubgoalId,
        loId: sig.loId,
        alpha: next.alpha,
        beta: next.beta,
        lastUpdatedAt: now,
        lastQuestionType: isTarget
            ? plan.type.name
            : existing?.lastQuestionType,
        lastPositiveAtCalibratedAt: nextPositiveAtCalibrated,
        highestPositiveDifficulty: nextHighestPositiveDifficulty,
        recentNegativesAtCalibrated: nextNegativesAtCalibrated,
        firstMasteredAt: nextFirstMasteredAt,
        regressedAt: nextRegressed,
        // #187 direct-probe clock (§2.6). A write that is not a probe of
        // this LO keeps the old reading — on a doc from before the field,
        // the pre-write `lastUpdatedAt` — so this write's clock bump does
        // not pass for a probe.
        lastProbedAt: isCalibratedProbeOfThisLo
            ? now
            : existing?.lastDirectProbeAt,
        ownQuestions:
            (existing?.ownQuestions ?? 0) + (countsAsOwnQuestion ? 1 : 0),
        ownQuestionsRight: nextOwnRight,
        ownQuestionsRightNonMcq: nextOwnRightNonMcq,
        returnWrongAt: nextReturnWrongAt,
        thinCheckedAt: nextThinCheckedAt,
      );
      await _deps.upsertLoBelief(updated);
      if (countsAsOwnQuestion) targetWritten = updated;
      // The evidence this signal added, not the change in `(α, β)`: since
      // #278 every write forgets first, so the change of a small positive
      // on an LO with much evidence can be negative, and the direction the
      // provenance-gap check reads (§8.2) would turn over.
      appliedSignals.add(
        TurnAppliedSignal(
          subgoalId: signalSubgoalId,
          loId: sig.loId,
          alphaDelta: deltas.alphaDelta,
          betaDelta: deltas.betaDelta,
        ),
      );
      if (signalSubgoalId == subgoal.id) {
        touchedLoIds.add(sig.loId);
      } else {
        writtenElsewhere.putIfAbsent(
          '$signalSubgoalId/${sig.loId}',
          () => 'signalled this turn',
        );
      }
    }

    // ---- What a return does next (#275, CONDUCTOR_POLICY §2.6) -----------
    // Right, on an LO whose stamp is still to earn: the next question on it
    // comes in this session. Not right: back at the next session — the doc
    // says so (`returnWrongAt`), and this session leaves it alone.
    if (plan.isOffSubgoal && !answer.isFollowUp && targetLo != null) {
      // A miss on a question with a fault (#374) was the question's: the LO
      // stays in play this session.
      if (!answeredRight && !answer.notRightOnFaultyQuestion) {
        _missedThisSession.add('${offSubgoal!.id}/${targetLo.id}');
      }
      final recheck = plan.recheck;
      final written = targetWritten;
      _returnChain =
          recheck != null &&
              recheck.rule.earnsStamp &&
              answeredRight &&
              written != null &&
              !isMastered(BeliefSnapshot(written.alpha, written.beta), written)
          ? (recheck: recheck, lo: targetLo, lastType: plan.type)
          : null;
    }

    // ---- Transfer credit (#101, CONDUCTOR_POLICY §3.7) --------------------
    final transferCredits = await _applyTransferCredit(
      answer: answer,
      activeSubgoalId: subgoal.id,
      // Within the active root (§3.7): a recheck of an earlier root (#275)
      // puts that one subgoal in the grader's scope, not a credit there.
      rootSubgoalIds: answer.transferLOs.isEmpty
          ? const {}
          : {for (final g in siblings ??= await _rootSubgoals(selection)) g.id},
      // The warm-up target and any LO that took a cross-subgoal signal
      // above — or was flagged for review by one — already have this
      // answer on record; a nomination on them would count it twice.
      excluded: writtenElsewhere,
    );

    // ---- Mastery + advancement ------------------------------------------
    // A warm-up or recheck turn that touched no active-subgoal LO changes
    // nothing the active subgoal's cache, history or advancement should
    // react to (§1.5, §2.6): its status is still reported on the turn
    // record, but not persisted. A subgoal the student picked back up
    // (#280, §1.6) neither advances nor reopens: its cache only rises.
    final activeTouched = !plan.isOffSubgoal || touchedLoIds.isNotEmpty;
    final freshBeliefs = await _deps.getLoBeliefsForSubgoal(subgoal.id);
    final freshById = {for (final b in freshBeliefs) b.loId: b};
    final loStatus = <TurnLoStatus>[];
    final masteredCount = <bool>[];
    final stuckCount = <bool>[];
    for (final lo in subgoal.objectives) {
      final b = freshById[lo.id];
      final snap = b == null
          ? const BeliefSnapshot(PolicyConstants.prior, PolicyConstants.prior)
          : applyDecay(
              alpha: b.alpha,
              beta: b.beta,
              lastUpdatedAt: b.lastUpdatedAt,
              now: DateTime.now().toUtc(),
            );
      final mastered = isMastered(snap, b);
      final stuck = isStuck(snap, ownQuestions: b?.ownQuestions ?? 0);
      loStatus.add(
        TurnLoStatus(
          loId: lo.id,
          mean: snap.mean,
          evidence: snap.evidence,
          mastered: mastered,
          stuck: stuck,
        ),
      );
      if (!lo.optional) {
        masteredCount.add(mastered);
        stuckCount.add(stuck);
      }
    }

    // Subgoal mastery: all non-optional LOs are mastered or stuck.
    // §7.7 deadlock: stuck-only single-LO subgoals do not advance.
    final allDoneOrStuck =
        masteredCount.every((m) => m) ||
        List.generate(
          masteredCount.length,
          (i) => masteredCount[i] || stuckCount[i],
        ).every((v) => v);
    final hasAtLeastOneMastered = masteredCount.any((m) => m);
    final subgoalMastered = allDoneOrStuck && hasAtLeastOneMastered;

    // Cache the subgoal progress (fraction of non-optional LOs that are
    // mastered). Stuck LOs do *not* count as progress in the cache — they
    // count for advancement but the chip honestly reflects mastery. That
    // holds on the advancing turn too (#161): a stuck-advance leaves the
    // bar below 1.0, and "finished" travels as the `advancedAt` stamp on
    // the progress doc, which is what the next-subgoal walk reads.
    final nonOptional = subgoal.objectives.where((lo) => !lo.optional).toList();
    final masteredNonOptional = loStatus
        .where(
          (s) =>
              !subgoal.objectives.firstWhere((lo) => lo.id == s.loId).optional,
        )
        .where((s) => s.mastered)
        .length;
    final cached = nonOptional.isEmpty
        ? 1.0
        : masteredNonOptional / nonOptional.length;

    bool advanced = false;
    if (!activeTouched) {
      // Nothing to persist or advance; fall through to the record.
    } else if (plan.selfChosen) {
      await _raiseSubgoalCache(subgoal, cached, quality: answer.overallQuality);
    } else if (subgoalMastered) {
      // §8.2 stuckLoAdvance: subgoal advanced with one or more stuck LOs.
      final stuckLoIds = <String>[];
      for (var i = 0; i < masteredCount.length; i++) {
        if (!masteredCount[i] && stuckCount[i]) {
          // Map back to the LO id by walking non-optional list in order.
          int idx = 0;
          for (final lo in subgoal.objectives) {
            if (lo.optional) continue;
            if (idx == i) {
              stuckLoIds.add(lo.id);
              break;
            }
            idx++;
          }
        }
      }
      if (stuckLoIds.isNotEmpty) {
        events.add(
          TurnSignalEvent.of(
            TurnSignalEventKind.stuckLoAdvance,
            details: {'subgoalId': subgoal.id, 'stuckLoIds': stuckLoIds},
          ),
        );
      }

      _pendingStatusReportGoalId = subgoal.id;
      await _persistSubgoalCache(
        cached,
        quality: answer.overallQuality,
        recordHistory: true,
        advancedAt: DateTime.now().toUtc(),
      );
      await _recomputeRoot();
      _deps.showGoalReached(subgoal);
      _deps.playGoalReached();
      if (subgoal.kind == 'concept') {
        _deps.pushConceptMastered(subgoal);
      }
      _cascadeDepth = 0;
      await _advanceWithCascadeCap();
      advanced = true;

      // Drain any cascade-halt audit event the advance produced.
      final pendingHalt = _pendingCascadeHaltEvent;
      if (pendingHalt != null) {
        events.add(pendingHalt);
        _pendingCascadeHaltEvent = null;
      }
    } else {
      // §7.7 single-LO deadlock detection: only fires when a non-optional
      // single-LO subgoal is stuck and (therefore) blocked from advancing.
      // Emit once per (session, subgoal) — `_singleLoDeadlockSubgoalId`.
      final nonOptionalLos = subgoal.objectives
          .where((lo) => !lo.optional)
          .toList();
      if (nonOptionalLos.length == 1 &&
          stuckCount.isNotEmpty &&
          stuckCount.first &&
          _singleLoDeadlockSubgoalId != subgoal.id) {
        _singleLoDeadlockSubgoalId = subgoal.id;
        events.add(
          TurnSignalEvent.of(
            TurnSignalEventKind.singleLoDeadlock,
            details: {'subgoalId': subgoal.id, 'loId': nonOptionalLos.first.id},
          ),
        );
      }

      await _persistSubgoalCache(
        cached,
        quality: answer.overallQuality,
        recordHistory: true,
      );
      await _recomputeRoot();
    }

    // ---- Calibration update (CONDUCTOR_POLICY §5) ------------------------
    // §6.2 / §6.5: follow-up answers don't enter the calibration window —
    // their difficulty is dialogue (medium-treated), not a calibrated probe.
    // §1.5 / §2.6: neither do warm-up or recheck answers — a slip on older
    // material is forgetting, not miscalibration, and a question off the
    // active subgoal must not promote either. It would also feed the
    // recheck gate its own answers (`levelWeightedAccuracy`). #280 (§1.6):
    // nor an answer on a subgoal the student picked back up — a strong
    // student must not climb on old material, nor one stuck on an LO sink,
    // and find that in the goal in progress. #374: nor an answer that was
    // not right to a question with a fault — the level was not too high,
    // the question was wrong.
    final cal = _deps.getCalibration();
    final updatedCal =
        answer.isFollowUp ||
            plan.isOffSubgoal ||
            plan.selfChosen ||
            answer.notRightOnFaultyQuestion
        ? cal
        : _updateCalibration(
            current: cal,
            answer: CalibrationAnswer(
              quality: answer.overallQuality,
              difficulty: plan.difficulty,
              at: DateTime.now().toUtc(),
            ),
            questionTypeName: plan.type.name,
          );
    final calibrationAfter = updatedCal.difficulty;
    // #230, #325: the bar after this answer, at the level of the next
    // question; after an advance it is the next subgoal's bar, read
    // afresh. A segment's number goes up for what this turn did to its LO:
    // a question on it — or a follow-up on it — not answered right, or a
    // negative on it from a question about another LO. A follow-up has a
    // reason of its own, which says too whether the question it follows
    // counted as right and keeps counting (#361). What a question's fault
    // dropped (#374) did nothing to an LO, and raises nothing.
    if (advanced) {
      await _publishActiveLoDisplay(calibration: calibrationAfter);
    } else {
      final askedLoId = plan.isOffSubgoal || answer.notRightOnFaultyQuestion
          ? null
          : targetLo?.id;
      final rightOwn = _rightOwnQuestion;
      final askedRise = !answer.isFollowUp
          ? LoDisplayRise.notRight
          : rightOwn != null &&
                rightOwn.subgoalId == subgoal.id &&
                rightOwn.loId == askedLoId
          ? LoDisplayRise.followUpAfterRight
          : LoDisplayRise.followUp;
      final turnRises = <String, LoDisplayRise>{
        for (final sig in answer.signals)
          if (sig.subgoalId == subgoal.id &&
              sig.kind == LoSignalKind.negative &&
              !(fault?.covers(sig) ?? false))
            sig.loId: sig.loId == askedLoId
                ? askedRise
                : LoDisplayRise.otherQuestion,
        if (askedLoId != null && !answeredRight) askedLoId: askedRise,
      };
      _publishLoDisplay(
        subgoal,
        freshById,
        calibration: calibrationAfter,
        turnRises: turnRises,
      );
    }
    if (cal.difficulty != calibrationAfter) {
      _deps.addSystemNotice(
        ChatNotice(
          ChatNoticeKind.difficultyChanged,
          args: [cal.difficulty.name, calibrationAfter.name],
        ),
      );
    }
    // XP per oefening (#217): every first graded answer to a question
    // counts once, right or wrong — a warm-up or recheck question too. A
    // follow-up is the same oefening continued and does not count again.
    await _deps.setCalibration(updatedCal, countOefening: !answer.isFollowUp);

    // §8.2 repeatedDemotions: counts consecutive demotions across the
    // session. Promotion resets; "no change" leaves the counter alone.
    if (calibrationAfter.index < calibrationBefore.index) {
      _consecutiveDemotions += 1;
      if (_consecutiveDemotions >= PolicyConstants.repeatedDemotionsThreshold &&
          !_repeatedDemotionsFired) {
        _repeatedDemotionsFired = true;
        events.add(
          TurnSignalEvent.of(
            TurnSignalEventKind.repeatedDemotions,
            details: {
              'count': _consecutiveDemotions,
              'calibrationAfter': calibrationAfter.name,
            },
          ),
        );
      }
    } else if (calibrationAfter.index > calibrationBefore.index) {
      _consecutiveDemotions = 0;
      _repeatedDemotionsFired = false;
    }

    return TurnOutcome(
      overallQuality: answer.overallQuality,
      subgoalAdvanced: advanced,
      degraded: _degraded,
      loSignals: answer.signals
          .map(
            (s) => TurnLoSignal(
              subgoalId: s.subgoalId,
              loId: s.loId,
              signal: s.kind.name,
              strength: s.strength.name,
            ),
          )
          .toList(growable: false),
      appliedSignals: appliedSignals,
      loStatusAfter: loStatus,
      subgoalProgressAfter: cached,
      calibrationBefore: calibrationBefore,
      calibrationAfter: calibrationAfter,
      hadFallback: answer.hadFallback,
      signalEvents: List.unmodifiable(events),
      transferCredits: transferCredits,
      reviewFlags: reviewFlags,
      droppedSignals: List.unmodifiable(dropped),
    );
  }

  /// Transfer credit (#101, CONDUCTOR_POLICY §3.7): a small positive on
  /// previously mastered LOs in *other* subgoals that a working solution
  /// correctly used. The grader nominates; the conductor gates:
  ///
  ///   - only a `correct` answer (a working solution is unambiguous
  ///     evidence; a failed one blames nobody outside its target),
  ///   - never on follow-up grading (dialogue, not a solution) or a
  ///     fallback turn (the primary signals did not validate),
  ///   - never inside the active subgoal (those LOs get §2.4 incidental
  ///     signals at full weight), and never outside the active root
  ///     ([rootSubgoalIds]): a recheck of an earlier root (#275) puts that
  ///     subgoal in the grader's scope for its target only,
  ///   - only an LO with a belief doc that was ever mastered by direct
  ///     probing (`everMastered`) — an LO never probed cannot be brought
  ///     to mastery sideways.
  ///
  /// The credit is `transferCreditDeltas` (a weak positive as medium, times
  /// provenance) on the decayed belief; `lastUpdatedAt` is bumped, which is
  /// the "decay clock reset". Nothing else on the doc moves: neither
  /// ratchet (`lastPositiveAtCalibratedAt`, `highestPositiveDifficulty` —
  /// the difficulty was set for the target LO, not this one), not the
  /// notch-drop counter, not `lastQuestionType`, and not the warm-up
  /// review flag (`regressedAt`, #112, §1.5): since #167 only a direct
  /// probe clears it. The other subgoal's cached progress is not
  /// recomputed: positive-only credit cannot lower it.
  ///
  /// [excluded] maps `subgoalId/loId` of LOs this turn already wrote or
  /// flagged outside the active subgoal (the warm-up target, cross-subgoal
  /// incidental signals) to the reason; a nomination on one is dropped.
  Future<List<TurnTransferCredit>> _applyTransferCredit({
    required GradedAnswer answer,
    required String activeSubgoalId,
    required Set<String> rootSubgoalIds,
    Map<String, String> excluded = const {},
  }) async {
    if (answer.transferLOs.isEmpty) return const [];
    // A pick of an answer key the grader called wrong gives nothing (#374,
    // §3.8): no signal, so no credit sideways either.
    final keyPicked = answer.questionFault == QuestionFault.keyPicked;
    if (answer.isFollowUp ||
        answer.hadFallback ||
        keyPicked ||
        answer.overallQuality != AnswerQuality.correct) {
      _deps.recordDebugEvent('conductor.transfer_skipped', {
        'count': answer.transferLOs.length,
        'isFollowUp': answer.isFollowUp,
        'hadFallback': answer.hadFallback,
        if (keyPicked) 'keyPicked': true,
        'overallQuality': answer.overallQuality.name,
      });
      return const [];
    }
    final credits = <TurnTransferCredit>[];
    for (final ref in answer.transferLOs) {
      if (ref.subgoalId == activeSubgoalId) {
        _deps.recordDebugEvent('conductor.transfer_dropped', {
          'subgoalId': ref.subgoalId,
          'loId': ref.loId,
          'reason': 'active subgoal',
        });
        continue;
      }
      if (!rootSubgoalIds.contains(ref.subgoalId)) {
        _deps.recordDebugEvent('conductor.transfer_dropped', {
          'subgoalId': ref.subgoalId,
          'loId': ref.loId,
          'reason': 'outside the active root',
        });
        continue;
      }
      final excludedReason = excluded['${ref.subgoalId}/${ref.loId}'];
      if (excludedReason != null) {
        _deps.recordDebugEvent('conductor.transfer_dropped', {
          'subgoalId': ref.subgoalId,
          'loId': ref.loId,
          'reason': excludedReason,
        });
        continue;
      }
      final existing = await _deps.getLoBelief(
        subgoalId: ref.subgoalId,
        loId: ref.loId,
      );
      final eligible = existing != null && everMasteredBelief(existing);
      if (!eligible) {
        _deps.recordDebugEvent('conductor.transfer_dropped', {
          'subgoalId': ref.subgoalId,
          'loId': ref.loId,
          'reason': existing == null ? 'never probed' : 'never mastered',
        });
        continue;
      }
      final now = DateTime.now().toUtc();
      final snap = applyDecay(
        alpha: existing.alpha,
        beta: existing.beta,
        lastUpdatedAt: existing.lastUpdatedAt,
        now: now,
      );
      final deltas = transferCreditDeltas(provenance: answer.provenance);
      final next = applyEvidence(
        alpha: snap.alpha,
        beta: snap.beta,
        alphaDelta: deltas.alphaDelta,
        betaDelta: deltas.betaDelta,
        // #311: a credit never takes mastery away either.
        mastered: isMastered(snap, existing),
      );
      // A credit never flags and, since #167, never clears the review
      // flag either: the question an incidental negative raised is
      // answered by the review, not from the side.
      final nextRegressed = nextRegressedAt(
        current: existing.regressedAt,
        directProbe: false,
        everMastered: true,
        negative: false,
        now: now,
      );
      await _deps.upsertLoBelief(
        existing.copyWith(
          alpha: next.alpha,
          beta: next.beta,
          lastUpdatedAt: now,
          // A pre-#101 doc earned its eligibility at its last direct write;
          // stamp that so the verdict survives the decayed values we are
          // about to persist.
          firstMasteredAt: existing.firstMasteredAt ?? existing.lastUpdatedAt,
          regressedAt: nextRegressed,
          clearRegressedAt: nextRegressed == null,
          // Not a probe: the direct-probe clock keeps its pre-write reading
          // (§2.6, #187).
          lastProbedAt: existing.lastDirectProbeAt,
        ),
      );
      // The credit itself, as `appliedSignals` (#278): forgetting would
      // make the change in α of a credit on a well-evidenced LO negative.
      credits.add(
        TurnTransferCredit(
          subgoalId: ref.subgoalId,
          loId: ref.loId,
          alphaDelta: deltas.alphaDelta,
        ),
      );
    }
    return List.unmodifiable(credits);
  }

  /// The subgoals of the active root — the grading scope (LLM contract,
  /// part 3) a cross-subgoal signal (§2.4) is resolved against.
  Future<List<Goal>> _rootSubgoals(GoalSelectionState selection) async {
    final root = selection.activeRootGoal;
    if (root == null) return const [];
    return _deps.getChildren(root.id);
  }

  /// A validated signal the conductor still declines (§3.5 "drop the
  /// signal, log"): the reason goes to the debug recorder, and with
  /// [into] onto the turn's list of drops (#228).
  void _dropSignal(
    GradedSignal sig,
    SignalDropReason reason, [
    List<DroppedSignal>? into,
  ]) {
    _deps.recordDebugEvent('conductor.signal_dropped', {
      'subgoalId': sig.subgoalId,
      'loId': sig.loId,
      'reason': reason.label,
    });
    into?.add(DroppedSignal(sig, reason));
  }

  bool _difficultyAtLeast(QuestionDifficulty asked, QuestionDifficulty calib) {
    return asked.index >= calib.index;
  }

  StudentCalibration _updateCalibration({
    required StudentCalibration current,
    required CalibrationAnswer answer,
    required String questionTypeName,
  }) {
    final withAnswer = current.withAppendedAnswer(answer);
    final withType = withAnswer.withAppendedQuestionType(questionTypeName);
    final atCalibrated = withType.recentAnswers
        .where((a) => a.difficulty == withType.difficulty)
        .toList(growable: false);
    if (atCalibrated.length >= PolicyConstants.promotionMinSamples) {
      final correct = atCalibrated
          .where((a) => a.quality == AnswerQuality.correct)
          .length;
      final ratio = correct / atCalibrated.length;
      if (ratio >= PolicyConstants.promotionCorrectRatio) {
        final next = _stepUp(withType.difficulty);
        if (next != withType.difficulty) {
          return withType.copyWith(difficulty: next);
        }
      }
    }
    if (atCalibrated.length >= PolicyConstants.demotionMinSamples) {
      final bad = atCalibrated
          .where(
            (a) =>
                a.quality == AnswerQuality.wrong ||
                a.quality == AnswerQuality.partial,
          )
          .length;
      final ratio = bad / atCalibrated.length;
      if (ratio >= PolicyConstants.demotionBadRatio) {
        final next = _stepDown(withType.difficulty);
        if (next != withType.difficulty) {
          return withType.copyWith(difficulty: next);
        }
      }
    }
    return withType;
  }

  QuestionDifficulty _stepUp(QuestionDifficulty d) {
    switch (d) {
      case QuestionDifficulty.easy:
        return QuestionDifficulty.medium;
      case QuestionDifficulty.medium:
        return QuestionDifficulty.hard;
      case QuestionDifficulty.hard:
        return QuestionDifficulty.hard;
    }
  }

  // ---- Goal advancement ----------------------------------------------------

  /// Walk forward through subgoals; cap consecutive auto-skips at
  /// `cascadeSkipCap` (CONDUCTOR_POLICY §4.5). When the cascade halts the
  /// student lands on the subgoal that would have been skipped.
  ///
  /// The walk below sets the selection, so a preference — root or child —
  /// would outlive the subgoal it chose and shadow it. Both go as soon as
  /// either is set (#225): "Verder" in the leerpad prefers only a root, and
  /// a root left behind after the last subgoal of that root kept the old
  /// root active over the new root's first subgoal — the grader's scope and
  /// the signal check stayed on the old root, and dropped every signal on
  /// the LO the student was asked about.
  Future<void> _advanceWithCascadeCap() async {
    final selection = _deps.getGoalSelection();
    if (selection.preferredRoot != null || selection.preferredChild != null) {
      _deps.clearPreferred();
    }
    while (true) {
      final advanced = await _setTargetGoal();
      if (!advanced) return;
      final next = _activeChildGoal;
      if (next == null) return;
      // Is the next subgoal already mastered at entry? Then we cascade.
      final beliefs = await _deps.getLoBeliefsForSubgoal(next.id);
      final byId = {for (final b in beliefs) b.loId: b};
      bool allDone = next.objectives.isNotEmpty;
      for (final lo in next.objectives.where((lo) => !lo.optional)) {
        final b = byId[lo.id];
        if (b == null) {
          allDone = false;
          break;
        }
        final snap = applyDecay(
          alpha: b.alpha,
          beta: b.beta,
          lastUpdatedAt: b.lastUpdatedAt,
          now: DateTime.now().toUtc(),
        );
        if (!isMastered(snap, b)) {
          allDone = false;
          break;
        }
      }
      if (!allDone) {
        _lastTargetLoId = null;
        return;
      }
      // Auto-skip a mastered subgoal up to the cascade cap.
      _cascadeDepth += 1;
      if (_cascadeDepth > PolicyConstants.cascadeSkipCap) {
        _deps.recordDebugEvent('conductor.cascade_halt', {
          'subgoalId': next.id,
          'depth': _cascadeDepth,
        });
        // Audit event picked up by the calling `integrateAnswer` so the
        // record persists alongside the turn that triggered the cascade.
        _pendingCascadeHaltEvent = TurnSignalEvent.of(
          TurnSignalEventKind.cascadeHalt,
          details: {'haltedAtSubgoalId': next.id, 'depth': _cascadeDepth},
        );
        _lastTargetLoId = null;
        return;
      }
      // Every non-optional LO is mastered, so 1.0 is the honest fraction;
      // the stamp is what marks it finished for the walk (#161).
      await _persistCacheFor(next.id, 1.0, advancedAt: DateTime.now().toUtc());
      await _recomputeRoot();
    }
  }

  /// "Verder" in the Leerpad prefers the root of the card it stands on, and
  /// the walk need not land there: a subgoal the student chose under another
  /// root (#400), stored on another computer, or nothing at all. The
  /// preference would then shadow the root of the subgoal the walk set, and
  /// every signal on the asked LO be dropped (#225, #234): it goes.
  void _dropStalePreferredRoot() {
    final selection = _deps.getGoalSelection();
    final preferred = selection.preferredRoot;
    if (preferred == null || selection.preferredChild != null) return;
    final walked = selection.selectedRoot;
    if (walked == null ? _chooseNext : walked.id != preferred.id) {
      _deps.clearPreferred();
    }
  }

  /// The next-subgoal walk: the first subgoal not advanced past, of the
  /// first root not finished — or, for a student who chose a subgoal
  /// (#400, §1.7), the first one not advanced past from that one on.
  /// [announce] off keeps the "new goal" pill out of the chat — for the
  /// goal in progress read under a subgoal the student picked back up
  /// (#280).
  Future<bool> _setTargetGoal({bool announce = true}) async {
    _deps.setSelectedRoot(null);
    _deps.setSelectedChild(null);
    _chooseNext = false;

    final roots = await _deps.getRootGoals();
    final progressList = await _deps.getProgressAll();

    Progress? docFor(Goal g) =>
        progressList.firstWhereOrNull((x) => x.goalID == g.id);
    double progressFor(Goal g) => docFor(g)?.progress ?? 0.0;

    final chosenId = await _deps.getChosenSubgoalId();
    if (chosenId != null) {
      final children = await Future.wait([
        for (final root in roots) _deps.getChildren(root.id),
      ]);
      final path = [
        for (var i = 0; i < roots.length; i++)
          for (final child in children[i]) (root: roots[i], child: child),
      ];
      final at = path.indexWhere((step) => step.child.id == chosenId);
      if (at >= 0) {
        // The stamp alone decides, not the root's average: a subgoal the
        // teacher added to a finished root can be chosen too.
        bool isOpen(({Goal root, Goal child}) step) =>
            !(docFor(step.child)?.isAdvanced ?? false);
        final next = path.skip(at).firstWhereOrNull(isOpen);
        if (next != null) {
          _selectTarget(next.root, next.child, announce: announce);
          return true;
        }
        _chooseNext = path.take(at).any(isOpen);
        return false;
      }
      // Deleted, or no longer in the student's traject: the ordinary walk.
      _deps.recordDebugEvent('conductor.chosen_subgoal_gone', {
        'subgoalId': chosenId,
      });
    }

    for (final root in roots) {
      // The root doc is a derived average; with a stuck-advanced child it
      // never reaches 1.0, so the walk descends and finds no open child.
      if (progressFor(root) < 1.0) {
        final subgoals = await _deps.getChildren(root.id);
        // Finished means stamped `advancedAt` (#161), not a full bar: a
        // subgoal advanced with a stuck LO sits below 1.0 for good.
        final targetChild = subgoals.firstWhereOrNull(
          (g) => !(docFor(g)?.isAdvanced ?? false),
        );

        if (targetChild != null) {
          _selectTarget(root, targetChild, announce: announce);
          return true;
        }
      }
    }
    return false;
  }

  void _selectTarget(Goal root, Goal child, {required bool announce}) {
    _deps.setSelectedRoot(root);
    _deps.setSelectedChild(child);
    if (!announce) return;
    // The Dutch title plus the id: the chat pill names the subgoal in the
    // app language (#212).
    _deps.addSystemNotice(
      ChatNotice(
        ChatNoticeKind.newGoalSelected,
        args: [child.title],
        goalId: child.id,
      ),
    );
  }

  /// Returns the id of the most recently mastered subgoal and clears the
  /// slot so the post-mastery status report fires once.
  String? takePendingStatusReportGoalId() {
    final id = _pendingStatusReportGoalId;
    _pendingStatusReportGoalId = null;
    return id;
  }

  /// Whether the conductor is currently in degraded mode (sustained
  /// LLM-contract failures, §7.3). Halts new question generation until the
  /// session resets.
  bool get isDegraded => _degraded;

  /// No-op kept for compatibility with hint dispatch. Hints don't enter
  /// calibration in the new conductor (CONDUCTOR_POLICY §5.2).
  void hintProvided() {
    _deps.recordDebugEvent('conductor.hint_provided');
  }

  // ---- The student's subgoal bar (#230, #325, §4.5) -----------------------

  /// Reads the active subgoal's beliefs and publishes its bar; `null` when
  /// there is no active subgoal. [calibration] defaults to the student's.
  Future<void> _publishActiveLoDisplay({
    QuestionDifficulty? calibration,
  }) async {
    final subgoal = _activeChildGoal;
    if (subgoal == null) {
      _lastLoDisplay = null;
      _deps.setLoDisplay(null);
      return;
    }
    final beliefs = await _deps.getLoBeliefsForSubgoal(subgoal.id);
    _publishLoDisplay(subgoal, {
      for (final b in beliefs) b.loId: b,
    }, calibration: calibration ?? _deps.getCalibration().difficulty);
  }

  /// Publishes [subgoal]'s bar from its beliefs [byId]: a segment per
  /// non-optional LO, counting down the right answers it still needs from
  /// its decayed belief ([rightAnswersToGo]) — at [calibration], the first
  /// a notch lower while a rule of §2.3 asks it so — next to this session's
  /// reading before ([nextLoDisplayReading]). [turnRises] says what this
  /// turn did to an LO that may raise its number.
  void _publishLoDisplay(
    Goal subgoal,
    Map<String, LoBelief> byId, {
    required QuestionDifficulty calibration,
    Map<String, LoDisplayRise> turnRises = const {},
  }) {
    final now = DateTime.now().toUtc();
    final newLoToGo = newLoRightAnswersToGo(calibration);
    final los = <LoDisplayEntry>[];
    for (final lo in subgoal.objectives) {
      if (lo.optional) continue;
      final b = byId[lo.id];
      final snap = b == null
          ? const BeliefSnapshot(PolicyConstants.prior, PolicyConstants.prior)
          : applyDecay(
              alpha: b.alpha,
              beta: b.beta,
              lastUpdatedAt: b.lastUpdatedAt,
              now: now,
            );
      final askedAt =
          _notchDropRulesFor(
            belief: b,
            subgoalId: subgoal.id,
            loId: lo.id,
            calibration: calibration,
          ).isEmpty
          ? calibration
          : _stepDown(calibration);
      final key = _attemptKey(subgoal.id, lo.id);
      final reading = nextLoDisplayReading(
        previous: _loDisplay[key],
        toGo: rightAnswersToGo(
          snap: snap,
          belief: b,
          calibration: calibration,
          askedAt: askedAt,
        ),
        askedAt: askedAt,
        calibration: calibration,
        turnRise: turnRises[lo.id],
      );
      _loDisplay[key] = reading;
      los.add(
        LoDisplayEntry(
          loId: lo.id,
          toGo: reading.toGo,
          newLoToGo: newLoToGo,
          demonstrated: b?.firstMasteredAt != null,
          rose: reading.rose,
        ),
      );
    }
    final question = _questionLo;
    _setLoDisplay(
      SubgoalLoDisplay(
        subgoalId: subgoal.id,
        los: List.unmodifiable(los),
        currentLoId: question?.subgoalId == subgoal.id ? question!.loId : null,
      ),
    );
  }

  /// Moves the bar's marker to [question]'s LO (#325), on the bar as last
  /// published: only when it is that LO's subgoal's.
  void _moveLoDisplayMarker(({String subgoalId, String loId})? question) {
    _questionLo = question;
    final last = _lastLoDisplay;
    if (last == null) return;
    final current = question?.subgoalId == last.subgoalId
        ? question!.loId
        : null;
    if (current != last.currentLoId) _setLoDisplay(last.withCurrent(current));
  }

  void _setLoDisplay(SubgoalLoDisplay display) {
    _lastLoDisplay = display;
    _deps.setLoDisplay(display);
  }

  // ---- Persistence helpers ------------------------------------------------

  Goal? get _activeChildGoal => _deps.getGoalSelection().activeChildGoal;

  /// Writes the active subgoal's cached fraction. [advancedAt] is the
  /// "finished" stamp (#161): passed on the advancing turn only, so an
  /// ordinary write on a subgoal the student came back to clears it.
  Future<void> _persistSubgoalCache(
    double cached, {
    AnswerQuality? quality,
    bool recordHistory = true,
    DateTime? advancedAt,
  }) async {
    final goal = _activeChildGoal;
    if (goal == null) return;
    await _persistCacheFor(
      goal.id,
      cached,
      quality: quality,
      recordHistory: recordHistory,
      advancedAt: advancedAt,
    );
  }

  Future<void> _persistCacheFor(
    String goalId,
    double cached, {
    AnswerQuality? quality,
    bool recordHistory = true,
    DateTime? advancedAt,
  }) async {
    await _deps.upsertProgress(
      Progress(goalID: goalId, progress: cached, advancedAt: advancedAt),
      quality: quality,
      recordHistory: recordHistory,
    );
  }

  /// The cached fraction of a subgoal the student picked back up (#280,
  /// §1.6), written only when it rises: a new stamp shows, a dip does not
  /// set the bar back, and the doc keeps its `advancedAt` — the subgoal
  /// stays finished and the walk stays on the goal in progress.
  Future<void> _raiseSubgoalCache(
    Goal subgoal,
    double cached, {
    AnswerQuality? quality,
  }) async {
    final existing = await _deps.getProgressByGoalId(subgoal.id);
    if (existing != null && cached <= existing.progress) return;
    await _persistCacheFor(
      subgoal.id,
      cached,
      quality: quality,
      advancedAt: existing?.advancedAt,
    );
    await _recomputeRoot();
  }

  Future<void> _recomputeRoot() async {
    final selection = _deps.getGoalSelection();
    if (selection.selectedRoot == null) return;
    final root = selection.preferredRoot ?? selection.selectedRoot;
    if (root == null) return;
    final children = await _deps.getChildren(root.id);
    if (children.isEmpty) return;
    double sum = 0.0;
    for (final g in children) {
      final p = await _deps.getProgressByGoalId(g.id);
      sum += (p?.progress ?? 0.0);
    }
    await _deps.upsertProgress(
      Progress(goalID: root.id, progress: sum / children.length),
      recordHistory: false,
    );
  }
}
