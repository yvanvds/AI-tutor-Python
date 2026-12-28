import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/blocked_pastes.dart';
import 'package:ai_tutor_python/core/chat_request_type.dart';
import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/core/token_usage.dart';
import 'package:ai_tutor_python/features/session/viewed_content_state.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/services/account/account_service.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/badges/badge_service.dart';
import 'package:ai_tutor_python/services/chat/chat_notice.dart';
import 'package:ai_tutor_python/services/chat/chat_service.dart';
import 'package:ai_tutor_python/services/clipboard/in_app_clipboard.dart';
import 'package:ai_tutor_python/services/clipboard/paste_policy.dart';
import 'package:ai_tutor_python/services/code/code_service.dart';
import 'package:ai_tutor_python/services/config/app_locale.dart';
import 'package:ai_tutor_python/services/config/global_config.dart';
import 'package:ai_tutor_python/services/config/global_config_service.dart';
import 'package:ai_tutor_python/services/config/model_preference.dart';
import 'package:ai_tutor_python/services/content/lesson_html_to_text.dart';
import 'package:ai_tutor_python/services/debug/debug_session_recorder.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/goal/learning_objective.dart';
import 'package:ai_tutor_python/services/instructions/instructions_service.dart';
import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:ai_tutor_python/services/progress/progress.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:ai_tutor_python/services/progression/level_up_controller.dart';
import 'package:ai_tutor_python/services/question_bank/bank_question.dart';
import 'package:ai_tutor_python/services/question_bank/question_bank_service.dart';
import 'package:ai_tutor_python/services/sound/sound_service.dart';
import 'package:ai_tutor_python/services/splash/splash_service.dart';
import 'package:ai_tutor_python/services/status_report/report_service.dart';
import 'package:ai_tutor_python/services/student_state/lo_beliefs_service.dart';
import 'package:ai_tutor_python/services/student_state/student_calibration.dart';
import 'package:ai_tutor_python/services/student_state/turn_content.dart';
import 'package:ai_tutor_python/services/student_state/turn_content_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_history_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_record.dart';
import 'package:ai_tutor_python/services/traject/student_traject.dart';
import 'package:ai_tutor_python/services/supervision/no_progress.dart';
import 'package:ai_tutor_python/services/supervision/provenance_gap.dart';
import 'package:ai_tutor_python/services/supervision/supervision_source.dart';
import 'package:ai_tutor_python/services/translation/localized_text.dart';
import 'package:ai_tutor_python/services/tutor/active_mcq.dart';
import 'package:ai_tutor_python/services/tutor/bank_choice.dart';
import 'package:ai_tutor_python/services/tutor/belief_math.dart';
import 'package:ai_tutor_python/services/tutor/conductor.dart';
import 'package:ai_tutor_python/services/tutor/exercise_difficulty.dart';
import 'package:ai_tutor_python/services/tutor/instruction_generator.dart';
import 'package:ai_tutor_python/services/tutor/lo_display.dart';
import 'package:ai_tutor_python/services/tutor/policy_constants.dart';
import 'package:collection/collection.dart';
import 'package:ai_tutor_python/services/tutor/openai_connector.dart';
import 'package:ai_tutor_python/services/tutor/openai_wiring.dart';
import 'package:ai_tutor_python/services/tutor/question_formatter.dart';
import 'package:ai_tutor_python/services/tutor/recent_questions.dart';
import 'package:ai_tutor_python/services/tutor/responses/ai_response_parser.dart';
import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/complete_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/error_summary.dart';
import 'package:ai_tutor_python/services/tutor/responses/explain_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/grader_payload.dart';
import 'package:ai_tutor_python/services/tutor/responses/graded_answer_builder.dart';
import 'package:ai_tutor_python/services/tutor/responses/mcq_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/multiple_choice.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:ai_tutor_python/services/tutor/responses/response_handlers.dart';
import 'package:ai_tutor_python/services/tutor/responses/socratic_question.dart';
import 'package:ai_tutor_python/services/tutor/responses/write_code.dart';
import 'package:ai_tutor_python/services/tutor/shown_question.dart';
import 'package:ai_tutor_python/core/cosmos_doc_id.dart';
import 'package:ai_tutor_python/core/update_bootstrap.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum TutorState { idle, working, hasFollowUp }

/// How the session the student is in began (#228): what the content of an
/// oefening records as its `sessionStart`.
enum SessionStart {
  /// The app started, or the chat came up for the first time.
  startup,

  /// "Continue" on a goal in the learning path.
  continueLearningPath,

  /// A subgoal picked back up from its tile in the learning path, to
  /// finish or to review it (#280) — before May, "Work on this" on a
  /// subgoal.
  workOnGoal,

  /// The restart button in the chat header.
  restart,
}

/// Tracks a presented follow-up while we wait for the student's answer.
/// CONDUCTOR_POLICY §6 / §6.4: depth 1 by default, depth 2 when the active
/// subgoal has `allowChains: true`.
class _FollowUpInFlight {
  _FollowUpInFlight({
    required this.originalPlan,
    required this.depth,
    required this.question,
    required this.askedAt,
    this.chainStartTurnId,
    this.chainStartQuestion,
  });

  /// The plan the grader was originally answering (carries `targetLOs`,
  /// `difficulty`). Reused so the follow-up grading lands signals on the
  /// same LO unless the grader emits its own `loSignals`.
  final QuestionPlan originalPlan;

  /// 1 for the direct follow-up to the original probe; 2 when chained
  /// (only allowed when `subgoal.allowChains` is true).
  final int depth;

  final FollowUp question;

  /// When the follow-up was asked (#220): the `askedAt` of its grade's
  /// turn record.
  final DateTime askedAt;

  /// The turn record of the question that started the chain, and that
  /// question as the bank knows it (#374): what a grader who calls the
  /// question flawed on a follow-up flags — for the teacher, and in the
  /// bank.
  final String? chainStartTurnId;
  final BankQuestion? chainStartQuestion;
}

class _RequestInput {
  /// Every call but question generation and the status report carries the
  /// current exercise's own exchange, not the session's (#184).
  const _RequestInput(
    this.input, [
    this.history = PreviousInputs.exercise,
    this.streamable = true,
  ]) : writtenFiles = const [];

  /// A `submit_code` call, with the files the runs left behind that it
  /// hands the grader (#357) — for the content of the oefening too (#359).
  const _RequestInput.submitCode(this.input, this.writtenFiles)
    : history = PreviousInputs.exercise,
      streamable = true;

  final String input;
  final PreviousInputs history;
  final bool streamable;
  final List<QuestionFile> writtenFiles;
}

class TutorService extends Notifier<TutorState> {
  TutorService({
    this._connectorOverride,
    this._conductorOverride,
    this._instructionGeneratorOverride,
    Random? random,
  }) : _random = random ?? Random();

  final OpenaiConnector? _connectorOverride;
  final Conductor? _conductorOverride;
  final InstructionGenerator? _instructionGeneratorOverride;

  /// The question bank's mix is a roll of the dice (#186); a test pins it.
  final Random _random;

  late final OpenaiConnector _connector;
  late final Conductor _conductor;
  late final ChatService _chat;
  late final DebugSessionRecorder _debug;

  bool _initialized = false;
  String _currentExerciseType = '';
  String? _currentExerciseGoalId;
  String? _nextMessage;
  String? _nextCode;
  String? _statusReportGoalIdOverride;

  /// In-flight question plan. Set when a question request fires; consumed
  /// when the grader's feedback comes back so the conductor can integrate
  /// signals against the right LO/difficulty.
  QuestionPlan? _inFlightPlan;

  /// The question bank entry of the question in flight (#185): set when a
  /// generated question comes in, handed to the turn record and the bank
  /// when its answer is graded, and dropped with [_inFlightPlan].
  BankQuestion? _inFlightQuestion;

  /// Whether [_inFlightQuestion] came out of the bank (#186) instead of a
  /// generation call. A multiple-choice one is then graded from its answer
  /// key. Set and cleared with it, through [_setInFlightQuestion].
  bool _inFlightFromBank = false;

  /// The answer key of the last question put in front of the student, when
  /// that was a multiple-choice one with a key (#197): the text of an
  /// option, set when the question comes in — generated or from the bank.
  /// Never shown: it is not in [ActiveMcq], and not on the exercise's
  /// history the question opens. Only the grading call of a pick carries
  /// it ([_keyForPick]).
  String? _mcqKey;

  /// When the last question was put in front of the student (#220) —
  /// generated or from the bank: the `askedAt` of the turn record that
  /// grades its answer.
  DateTime? _questionAskedAt;

  /// The question the student has in front of them, as it came in —
  /// generated or from the bank — for the content of the oefening that
  /// grades its answer (#228). Cleared when the next question is planned.
  ChatResponse? _questionShown;

  /// What the student handed in for the grading in flight (#228): set when
  /// a grading call goes out, or a pick is graded by the answer key.
  TurnContentAnswer? _answerInFlight;

  /// Hints asked since the question went up or the last graded answer
  /// (#228).
  int _hintsAsked = 0;

  /// How the session began (#228); see [startSession].
  SessionStart _sessionStart = SessionStart.startup;
  SessionStart? _pendingSessionStart;

  /// The session start in progress, while one is (#284): from the moment
  /// [initializeSession] hands over to the conductor until the session has
  /// its subgoal and its first plan. [requestExercise] waits for it.
  Future<void>? _sessionStarting;

  /// Per subgoal, the bank ids on this student's turn records — the
  /// questions they answered there — read once when the bank is first
  /// considered for that subgoal (#186).
  final Map<String, Set<String>> _answeredQuestionIds = {};

  /// The bank ids of every question put in front of this student since
  /// sign-in, answered or not, generated or from the bank (#186): with
  /// [_answeredQuestionIds], what the bank must not serve them again.
  final Set<String> _seenQuestionIds = <String>{};

  /// The model the last call named, from its usage report (#183) — what a
  /// question the bank stores was generated by.
  String? _lastCallModel;

  /// Subgoal ids for which `emptyObjectivesBlock` has already fired this
  /// session. Idempotency guard — same teacher-authoring gap shouldn't
  /// flood `turn_history` on every requestExercise tick.
  final Set<String> _emptyObjectivesAuditFiredFor = <String>{};

  /// Set when the grader emitted a `followUp` and the §6.3 conditions
  /// allowed presenting it. Cleared once the follow-up answer has been
  /// graded (or its conditions fail and we fall back to a regular probe),
  /// and when a new question is put in front of the student before that
  /// (#340, [_firePlan]): the follow-up lapses then, ungraded.
  _FollowUpInFlight? _followUpInFlight;

  /// Set when an MCQ-driven grading advanced the subgoal and the next one has
  /// authored content. The mode flip to uitleg is deferred until the student
  /// clicks "Volgende" so the MCQ feedback panel survives long enough to be
  /// read. Consumed in [advanceFromMcq].
  bool _pendingExplainAfterMcqAdvance = false;

  /// Mid-flight curriculum-watch state (CONDUCTOR_POLICY §7.4). Subscribes
  /// to the active root's children so a teacher edit during a session can
  /// be reacted to (deleted subgoal → redirect, added LO → cache flip-back).
  StreamSubscription<List<Goal>>? _curriculumSub;
  String? _curriculumWatchedRootId;
  Map<String, Set<String>> _lastSubgoalLoIds = const {};

  /// The questions asked this session, for the `recent_questions` block of
  /// the next question request (#184). Kept across a restart or a goal
  /// switch — the same student is still at the keyboard — and dropped on
  /// sign-out.
  final RecentQuestions _recentQuestions = RecentQuestions();

  /// What the calls since the last graded turn cost (#183), handed to the
  /// next turn record. Dropped on sign-out with the rest of the student's
  /// session.
  final UsageLedger _usage = UsageLedger();

  /// The kind of call the turn in flight makes — and its automatic re-send
  /// with it — for the split on the turn record.
  UsageCallKind _callKind = UsageCallKind.question;

  static const int _maxRetriesPerRequest = 1;
  int _retriesLeft = 0;

  InstructionGenerator get _instructionGenerator =>
      _instructionGeneratorOverride ?? InstructionGenerator();

  /// Now, on the clock a graded turn is stamped with ([turnClockProvider]).
  DateTime _turnClockNow() => ref.read(turnClockProvider)().toUtc();

  @override
  TutorState build() {
    _chat = ref.read(chatServiceProvider);
    _debug = ref.read(debugServiceProvider);
    _connector =
        _connectorOverride ??
        OpenaiConnector(
          onRecordRawOutput: _debug.recordRawOutput,
          onRecordStreamFailure: _debug.recordStreamFailure,
          getConfig: () => ref.read(globalConfigServiceProvider),
          getModelOverride: () => ref.read(modelPreferenceProvider),
          getApiKey: () => ref.read(resolveTutorApiKeyProvider)(),
          client: ref.read(openaiClientProvider),
        );
    _conductor = _conductorOverride ?? Conductor(deps: _buildConductorDeps());

    ref.listen<AccountIdentity?>(authServiceProvider, (prev, next) {
      if (next == null) {
        _initialized = false;
        _recentQuestions.clear();
        _usage.clear();
        // The next student's oefeningen and pastes are their own (#334).
        ref.read(blockedPasteLedgerProvider).clear();
        InAppClipboard.instance.clear();
        _answeredQuestionIds.clear();
        _seenQuestionIds.clear();
        _stopCurriculumWatch();
        ref.read(levelUpControllerProvider.notifier).reset();
        return;
      }
      if (!_initialized) unawaited(Future.microtask(initializeSession));
    }, fireImmediately: true);

    // Track active root + child so we can re-subscribe to the right
    // children stream when the student moves between goals (and tear
    // down the watch when nothing is selected).
    ref.listen<GoalSelectionState>(goalSelectionProvider, (prev, next) {
      final newRootId = next.activeRootGoal?.id;
      if (newRootId != _curriculumWatchedRootId) {
        _startCurriculumWatch(newRootId);
      }
    }, fireImmediately: true);

    // Feed the derived XP to the level-up controller so a mastered concept
    // or a counted oefening can be checked against a real threshold
    // crossing (#116, #217), and the crossing told apart by which part of
    // the XP made it.
    ref.listen<AsyncValue<XpState>>(xpStateProvider, (_, next) {
      final xp = next.maybeWhen(data: (s) => s, orElse: () => null);
      if (xp == null) return;
      ref
          .read(levelUpControllerProvider.notifier)
          .observeXp(oefeningCount: xp.oefeningCount, masteryXp: xp.masteryXp);
    }, fireImmediately: true);

    ref.onDispose(_stopCurriculumWatch);

    return TutorState.idle;
  }

  // ---- Mid-flight curriculum watch (CONDUCTOR_POLICY §7.4) ---------------

  void _startCurriculumWatch(String? rootId) {
    _stopCurriculumWatch();
    _curriculumWatchedRootId = rootId;
    if (rootId == null) return;
    _curriculumSub = ref
        .read(goalsServiceProvider)
        .streamChildren(rootId)
        .listen(
          _onCurriculumTick,
          // `safeCosmosStream` absorbs poll errors upstream; this is the
          // belt for anything that still gets through (#7) so the watch
          // subscription is never torn down by an unhandled stream error.
          onError: (Object e) =>
              debugPrint('TutorService: curriculum watch error: $e'),
        );
  }

  // ---- Error surfacing (#7) ------------------------------------------------

  /// One student-facing line for an exception that escaped a tutor flow,
  /// as a [ChatNotice] the chat widget localizes (#23). Cosmos transient
  /// failures already went through the client's retries by the time they
  /// get here, so "try again" is honest advice.
  static ChatNotice describeFailure(Object e) {
    if (e is CosmosException && e.isTransient) {
      return const ChatNotice(ChatNoticeKind.databaseUnavailable);
    }
    return OpenaiConnector.describeTransportError(e);
  }

  static ChatNotice _tutorFailed(ChatNotice cause) =>
      ChatNotice(ChatNoticeKind.tutorFailed, cause: cause);

  /// Runs [body]; on failure posts a system message and resets whatever
  /// in-flight turn state would otherwise leak into the next request.
  /// `unawaited` entry points (curriculum ticks, MCQ advance, session
  /// start) had no catch at all before #7, so a Cosmos blip there was an
  /// uncaught async error and a silently stuck session.
  Future<void> _guarded(String what, Future<void> Function() body) async {
    try {
      await body();
    } catch (e, stack) {
      debugPrint('TutorService: $what failed: $e\n$stack');
      _debug.recordEvent('tutor.error', {'where': what, 'error': '$e'});
      _chat.failStream();
      _chat.addSystemNotice(_tutorFailed(describeFailure(e)));
      _inFlightPlan = null;
      _setInFlightQuestion(null);
      _followUpInFlight = null;
      if (state == TutorState.working) state = TutorState.idle;
    }
  }

  void _stopCurriculumWatch() {
    _curriculumSub?.cancel();
    _curriculumSub = null;
    _curriculumWatchedRootId = null;
    _lastSubgoalLoIds = const {};
  }

  void _onCurriculumTick(List<Goal> children) {
    // Snapshot the LO ids per subgoal for the diff. Skip the first tick —
    // we only care about *changes* mid-session.
    final next = <String, Set<String>>{
      for (final c in children) c.id: c.objectives.map((o) => o.id).toSet(),
    };
    final prev = _lastSubgoalLoIds;
    _lastSubgoalLoIds = next;
    if (prev.isEmpty) return;

    final activeChild = ref.read(goalSelectionProvider).activeChildGoal;
    if (activeChild == null) return;

    // Subgoal-deleted redirect.
    if (prev.containsKey(activeChild.id) && !next.containsKey(activeChild.id)) {
      unawaited(
        _guarded(
          'subgoal-deleted redirect',
          () => _handleActiveSubgoalDeleted(deletedId: activeChild.id),
        ),
      );
      return;
    }

    // LO added to the active subgoal: flip the cached `progress` back from
    // 1.0 if it was mastered. The conductor's `planNext` will see the new
    // LO as unmastered automatically; the cache lag would otherwise leave
    // the leerpad chip incorrectly green for the rest of the polling
    // interval.
    final prevLos = prev[activeChild.id] ?? const <String>{};
    final nextLos = next[activeChild.id] ?? const <String>{};
    final added = nextLos.difference(prevLos);
    if (added.isNotEmpty) {
      unawaited(
        _guarded(
          'LO-added cache recompute',
          _recomputeActiveSubgoalCacheAfterLoAdded,
        ),
      );
    }
  }

  Future<void> _handleActiveSubgoalDeleted({required String deletedId}) async {
    _chat.addSystemNotice(
      const ChatNotice(ChatNoticeKind.subgoalDeletedRedirect),
    );
    await ref
        .read(turnHistoryServiceProvider)
        .appendAudit(
          subgoalId: deletedId,
          event: TurnSignalEvent.of(
            TurnSignalEventKind.subgoalDeletedRedirect,
            details: {'subgoalId': deletedId},
          ),
        );
    _inFlightPlan = null;
    _setInFlightQuestion(null);
    _followUpInFlight = null;
    // A subgoal the student picked back up (#280) that is gone: back to
    // the goal in progress, as "Verder" would.
    final selection = ref.read(goalSelectionProvider);
    if (selection.isSelfChosen && selection.preferredChild?.id == deletedId) {
      ref.read(goalSelectionProvider.notifier)
        ..setPreferredRoot(null)
        ..setPreferredChild(null);
    }
    await _conductor.setTarget();
    await requestExercise();
  }

  Future<void> _recomputeActiveSubgoalCacheAfterLoAdded() async {
    final selection = ref.read(goalSelectionProvider);
    final activeChild = selection.activeChildGoal;
    if (activeChild == null) return;
    // A subgoal the student picked back up (#280) is not reopened by
    // practising it: it keeps its finished mark, as every finished subgoal
    // the student is not on does when an LO is added to it.
    if (selection.isSelfChosen) return;
    final beliefs = await ref
        .read(loBeliefsServiceProvider)
        .getAllForSubgoal(activeChild.id);
    final byId = {for (final b in beliefs) b.loId: b};
    final nonOptional = activeChild.objectives
        .where((lo) => !lo.optional)
        .toList();
    if (nonOptional.isEmpty) return;
    int mastered = 0;
    final now = DateTime.now().toUtc();
    for (final lo in nonOptional) {
      final b = byId[lo.id];
      if (b == null) continue;
      final snap = applyDecay(
        alpha: b.alpha,
        beta: b.beta,
        lastUpdatedAt: b.lastUpdatedAt,
        now: now,
      );
      if (isMastered(snap, b)) mastered += 1;
    }
    final cached = mastered / nonOptional.length;
    // No `advancedAt` (#161): a subgoal that just grew an LO is open again,
    // and the next-subgoal walk must be able to land on it.
    await ref
        .read(progressServiceProvider)
        .upsert(
          Progress(goalID: activeChild.id, progress: cached),
          recordHistory: false,
        );
  }

  /// Translates the conductor's "a concept goal just mastered" signal into an
  /// *armed* level-up moment. The overlay only follows once [xpStateProvider]
  /// reports a level above the one in force when the concept was mastered
  /// (#116) — the XP write the conductor just made reaches that provider as
  /// soon as it lands (#387: the student's progress is patched by the write,
  /// not polled), which is what the listener in [build] feeds in.
  /// Throttle and crossing check both live on [LevelUpController].
  ///
  /// The overlay names the concept in the app language (#211): it gets the
  /// goal's id with its Dutch title.
  void _onConceptMastered(Goal concept) {
    ref
        .read(levelUpControllerProvider.notifier)
        .armConceptMastered(
          conceptName: concept.title,
          goalId: concept.id,
          xpAwarded: kXpPerSubgoal,
        );
  }

  /// The root goals of the traject the student follows, in its order
  /// (#355, [studentRootGoalsProvider]): read fresh at every call, and
  /// never failing on the traject — only on the goals themselves.
  Future<List<Goal>> _trajectRootGoals() =>
      ref.read(studentRootGoalsProvider)();

  ConductorDeps _buildConductorDeps() {
    return ConductorDeps(
      getGoalSelection: () => ref.read(goalSelectionProvider),
      setSelectedRoot: (g) =>
          ref.read(goalSelectionProvider.notifier).setSelectedRoot(g),
      setSelectedChild: (g) =>
          ref.read(goalSelectionProvider.notifier).setSelectedChild(g),
      clearPreferred: () {
        ref.read(goalSelectionProvider.notifier).setPreferredRoot(null);
        ref.read(goalSelectionProvider.notifier).setPreferredChild(null);
      },
      // The root goals of the student's traject, in its order (#355): the
      // next-subgoal walk and the recheck of earlier roots stay inside it.
      getRootGoals: _trajectRootGoals,
      getChildren: (id) => ref.read(goalsServiceProvider).getChildrenOnce(id),
      upsertProgress: (p, {quality, recordHistory = true}) => ref
          .read(progressServiceProvider)
          .upsert(p, quality: quality, recordHistory: recordHistory),
      getProgressAll: () => ref.read(progressServiceProvider).getAll(),
      getProgressByGoalId: (id) =>
          ref.read(progressServiceProvider).getByGoalId(id),
      setLoDisplay: (d) =>
          ref.read(subgoalLoDisplayProvider.notifier).state = d,
      addSystemNotice: _chat.addSystemNotice,
      recordDebugEvent: _debug.recordEvent,
      playCorrectAnswer: () =>
          unawaited(ref.read(soundServiceProvider).correctAnswer()),
      playGoalReached: () =>
          unawaited(ref.read(soundServiceProvider).playGoalReached()),
      showGoalReached: (subgoal) => ref
          .read(splashServiceProvider)
          .showGoalReached(
            goalId: subgoal.id,
            goalTitle: subgoal.title,
            description: subgoal.description ?? '',
          ),
      pushConceptMastered: _onConceptMastered,
      getCalibration: () =>
          ref.read(accountServiceProvider)?.calibration ??
          StudentCalibration.fresh(),
      setCalibration: (cal, {countOefening = false}) => ref
          .read(accountServiceProvider.notifier)
          .setCalibration(cal, countOefening: countOefening),
      getLoBelief: ({required subgoalId, required loId}) => ref
          .read(loBeliefsServiceProvider)
          .getOne(subgoalId: subgoalId, loId: loId),
      getLoBeliefsForSubgoal: (id) =>
          ref.read(loBeliefsServiceProvider).getAllForSubgoal(id),
      getAllLoBeliefs: () =>
          ref.read(loBeliefsServiceProvider).getAllForCurrentUser(),
      upsertLoBelief: (b) => ref.read(loBeliefsServiceProvider).upsert(b),
      appendTurnHistory: (record) =>
          ref.read(turnHistoryServiceProvider).append(record),
      // The recheck slot's core LOs and order (#275): the milestones of the
      // student's traject only (#356).
      getMilestones: () => ref.read(studentMilestonesProvider)(),
      // How long each LO has waited, across sessions (#399).
      getAskedLoIds: (id) =>
          ref.read(turnHistoryServiceProvider).listAskedLoIds(id),
      // Where the walk starts for a student who chose a subgoal (#400).
      getChosenSubgoalId: () => ref.read(chosenSubgoalProvider)(),
    );
  }

  // ---- Public API -----------------------------------------------------------

  /// Starts a fresh session the way [how] says — "Continue" in the learning
  /// path, "Work on this" on a subgoal — so the content of the oefeningen
  /// in it says how it began (#228). The preferences it acts on are set by
  /// the caller first.
  Future<void> startSession(SessionStart how) {
    _pendingSessionStart = how;
    return initializeSession(force: true);
  }

  Future<void> initializeSession({bool force = false}) async {
    if (_initialized && !force) return;
    _initialized = true;
    // A forced start without a reason given is the chat header's restart;
    // the first, unforced one is the app coming up.
    _sessionStart =
        _pendingSessionStart ??
        (force ? SessionStart.restart : SessionStart.startup);
    _pendingSessionStart = null;
    _currentExerciseType = '';
    _currentExerciseGoalId = null;
    _inFlightPlan = null;
    _setInFlightQuestion(null);
    _clearShownQuestion();
    _followUpInFlight = null;
    // A quiz on screen goes with the exercise it was (#286): left up, the
    // session's first exercise, a code one, came in behind it, and a pick
    // on it was graded against that exercise's plan.
    ref.read(activeMcqProvider.notifier).state = null;
    _pendingExplainAfterMcqAdvance = false;
    _chat.clear();

    if (force) {
      final user = ref.read(authServiceProvider);
      _debug.resetSession(
        uid: user?.oid,
        email: user?.email,
        modelName: ref.read(globalConfigServiceProvider)?.model,
      );
    }

    // An exercise asked for from here on waits for this start (#284).
    final starting = Completer<void>();
    _sessionStarting = starting.future;
    // A practice view already on screen asks for the first exercise of
    // this session now (#286), and its ask waits for the start: the
    // restart in the chat header changes neither the section nor the mode,
    // so no new practice view mounts to ask for it.
    ref.read(sessionStartsProvider.notifier).state++;
    try {
      await _initializeSessionBody();
    } catch (e, stack) {
      // Session start reads goals, progress and beliefs from Cosmos. If
      // that fails the student used to get an empty chat and nothing else
      // (#7). Drop the initialised flag so the next ChatWidget mount (any
      // mode switch) retries from scratch.
      debugPrint('TutorService: initializeSession failed: $e\n$stack');
      _debug.recordEvent('tutor.error', {
        'where': 'initializeSession',
        'error': '$e',
      });
      _initialized = false;
      _chat.addSystemNotice(
        ChatNotice(
          ChatNoticeKind.sessionStartFailed,
          cause: describeFailure(e),
        ),
      );
    } finally {
      // A restart pressed meanwhile is a start of its own, still going.
      if (identical(_sessionStarting, starting.future)) _sessionStarting = null;
      starting.complete();
    }
  }

  Future<void> _initializeSessionBody() async {
    await _conductor.setTarget();
    _emptyObjectivesAuditFiredFor.clear();

    final plan = await _conductor.planNext();
    if (plan.blockedEmptyObjectives) {
      await _surfaceEmptyObjectivesBlock();
      return;
    }
    if (plan.blockedDegraded) {
      // The conductor already surfaced its own degraded-mode message at the
      // moment of degradation. Stay quiet on follow-up planNext calls.
      return;
    }
    if (plan.type == ChatRequestType.noResult) _surfaceNothingLeft(plan);
  }

  /// Says why there is no exercise: the traject is done, or nothing is open
  /// after the subgoal the student chose (#400) — then it asks them to
  /// choose in the Leerpad, once: a session start and the practice view's
  /// ask for its first exercise both come here.
  void _surfaceNothingLeft(QuestionPlan plan) {
    if (!plan.blockedChooseNext) {
      _chat.addSystemNotice(const ChatNotice(ChatNoticeKind.noGoalsLeft));
      return;
    }
    const notice = ChatNotice(ChatNoticeKind.chooseNextSubgoal);
    final last = _chat.controller.messages.lastOrNull;
    final shown = ChatNotice.fromJson(last?.metadata?[ChatNotice.metadataKey]);
    if (shown != notice) _chat.addSystemNotice(notice);
  }

  /// Surface the empty-objectives system message and, on the first
  /// occurrence in this session for the active subgoal, append a
  /// `emptyObjectivesBlock` audit record (CONDUCTOR_POLICY §7.1 / §8.2).
  Future<void> _surfaceEmptyObjectivesBlock() async {
    _chat.addSystemNotice(const ChatNotice(ChatNoticeKind.emptyObjectives));
    final subgoalId = ref.read(goalSelectionProvider).activeChildGoal?.id;
    if (subgoalId == null) return;
    if (_emptyObjectivesAuditFiredFor.add(subgoalId)) {
      await ref
          .read(turnHistoryServiceProvider)
          .appendAudit(
            subgoalId: subgoalId,
            event: TurnSignalEvent.of(
              TurnSignalEventKind.emptyObjectivesBlock,
              details: {'subgoalId': subgoalId},
            ),
          );
    }
  }

  Future<void> queryTutor({
    required ChatRequestType type,
    QuestionPlan? plan,
    String? code,
    String? prompt,
  }) async {
    if (state != TutorState.idle) return;
    state = TutorState.working;
    _retriesLeft = _maxRetriesPerRequest;
    // A grade's dispatch asks for the next exercise inside this turn; the
    // grade's kind is back in place after it, for a re-send of the grade.
    final enclosingKind = _callKind;
    _callKind = UsageCallKind.of(type);
    _lastCallModel = null;

    var turnOpened = false;
    try {
      final selection = ref.read(goalSelectionProvider);
      // A warm-up review (#102) or a recheck (#187) is about an older
      // subgoal: the question, its grading and any hint on it are prompted
      // in that subgoal's context. Grading and hint calls carry no `plan`;
      // the in-flight one is the warm-up or recheck then. A content
      // question (#132) is about the page on screen, which is an older
      // subgoal's when the student paged back.
      final page = type == ChatRequestType.contentQuestion
          ? await _pageSubgoal(selection)
          : null;
      final offPlan = plan ?? _inFlightPlan;
      final subgoalOverride = type == ChatRequestType.contentQuestion
          ? page?.subgoal
          : offPlan?.offSubgoal;
      // A recheck of an earlier root (#275) is prompted under that goal,
      // as a page of an earlier goal is (#272).
      final goalOverride = type == ChatRequestType.contentQuestion
          ? page?.goal
          : offPlan?.offRoot;
      final instructions = await _instructionGenerator.generateInstructions(
        type,
        goalSelection: selection,
        cachedInstructions: ref.read(instructionsServiceProvider),
        fetchInstructions: () =>
            ref.read(instructionsServiceProvider.notifier).getAll(),
        fetchRootGoals: _trajectRootGoals,
        // The language the student picked in Options (#117). Read per turn,
        // so switching language changes the very next question.
        languageCode: ref.read(appLocaleProvider).languageCode,
        targetLOs: plan?.targetLOs ?? const [],
        goalScopeLOs: await _buildGoalScopeLOs(
          selection,
          offSubgoal: offPlan?.offSubgoal,
        ),
        subgoalOverride: subgoalOverride,
        goalOverride: goalOverride,
        // A question asked next to an open quiz, or while it waits behind
        // the theory, must not give its answer away (#271).
        quizOpen: ref.read(activeMcqProvider) != null,
        // Nor a question asked during a code exercise, or while it waits
        // behind the theory, hand over its solution (#273).
        codeExerciseOpen: _codeExerciseOpen,
        // Nor a question about the page give away the answer to a question
        // that waits for it in the chat (#324).
        chatQuestionOpen: _chatAnswerAwaited,
      );

      final request = await _buildRequestInput(
        type: type,
        plan: plan,
        code: code,
        prompt: prompt,
      );
      if (request == null) {
        state = TutorState.idle;
        return;
      }
      _noteStudentInput(
        type,
        code: code,
        prompt: prompt,
        writtenFiles: request.writtenFiles,
      );

      _debug.beginTurn(
        requestType: type.name,
        currentExerciseTypeAtStart: _currentExerciseType,
        tutorStateAtStart: state.name,
        selectedRootGoalId: selection.selectedRoot?.id,
        selectedChildGoalId: selection.selectedChild?.id,
        preferredRootGoalId: selection.preferredRoot?.id,
        preferredChildGoalId: selection.preferredChild?.id,
        streamable: request.streamable,
        previousInputsMode: request.history.name,
      );
      turnOpened = true;
      _debug.recordRequestPayload(
        userInput: request.input,
        instructions: instructions,
        instructionsDocId: type.name,
      );

      if (plan != null) _firePlan(plan);

      if (request.streamable) {
        await _runStream(
          () => _connector.sendRequestStream(
            input: request.input,
            instructions: instructions,
            inputs: request.history,
          ),
        );
      } else {
        final result = await _connector.sendRequest(
          input: request.input,
          instructions: instructions,
          inputs: request.history,
        );
        await _processNonStreamingResult(result);
      }
    } catch (e, stack) {
      // Anything past the connector: instruction fetch, response dispatch,
      // belief/progress writes while integrating a grade. The turn is
      // lost either way, so clear the in-flight plan — leaving it set made
      // the *next* student message grade against a stale question (#7).
      debugPrint('TutorService: queryTutor(${type.name}) failed: $e\n$stack');
      _debug.recordEvent('tutor.error', {'where': 'queryTutor', 'error': '$e'});
      _chat.failStream();
      _chat.addSystemNotice(_tutorFailed(describeFailure(e)));
      _inFlightPlan = null;
      _setInFlightQuestion(null);
      _followUpInFlight = null;
    } finally {
      _callKind = enclosingKind;
      if (turnOpened) _debug.endTurn();
      if (state == TutorState.working) state = TutorState.idle;
    }
  }

  /// [plan]'s question is being put in front of the student — generated or
  /// from the bank: the conductor's per-LO tracking and slots move on, and
  /// the plan is the one the answer will be graded against.
  void _firePlan(QuestionPlan plan) {
    _debug.recordEvent('conductor.planned', {
      'targetLO': plan.targetLOs.isEmpty ? null : plan.targetLOs.first.id,
      'questionType': plan.type.name,
      'difficulty': plan.difficulty.name,
      'chosenReason': plan.reason.chosenReason,
      'notchDropFired': plan.reason.notchDropFired,
      if (plan.reason.notchDropRules.isNotEmpty)
        'notchDropRules': plan.reason.notchDropRules
            .map((r) => r.name)
            .toList(),
      'candidateLOs': plan.reason.candidateLOs
          .map((c) => {'loId': c.loId, 'mean': c.mean, 'evidence': c.evidence})
          .toList(),
    });
    _conductor.notePlannedQuestion(plan);
    // A follow-up still open lapses (#340): the question coming now is the
    // one in front of the student, and what they answer is the answer to
    // it — with its own plan, level, ID and moment, and a place in the bank.
    // "Volgende" under a quiz asked for it; the follow-up used to stay
    // open, and the answer to this question was recorded as the
    // follow-up's. (Code sent from the editor next to a follow-up answers
    // it since #349, as the chat does: [submitCode].)
    final lapsed = _followUpInFlight;
    if (lapsed != null) {
      _followUpInFlight = null;
      _debug.recordEvent('tutor.follow_up_lapsed', {'depth': lapsed.depth});
    }
    _inFlightPlan = plan;
    // Its moment is set when it comes in; until then it is not known (#220).
    _questionAskedAt = null;
    // So are its text and options; the hints and answer of the one before
    // are not its own (#228).
    _questionShown = null;
    _answerInFlight = null;
    _hintsAsked = 0;
    // A new question replaces the one in flight, also when it never
    // arrives — and the ID of the one before leaves the exercise header
    // (#216), its level the top bar (#256).
    _setInFlightQuestion(null);
    _clearShownQuestion();
  }

  /// The question on screen is gone: its ID leaves the exercise header
  /// (#216) and its level the top bar, which shows the calibration until
  /// the next one comes in (#256).
  void _clearShownQuestion() {
    ref.read(shownQuestionIdProvider.notifier).state = null;
    ref.read(shownQuestionDifficultyProvider.notifier).state = null;
    // Its data files leave the screen, and the next run gets a new folder
    // (#357).
    ref.read(exerciseWorkspaceProvider.notifier).state =
        ExerciseWorkspace.next();
  }

  /// What the runs of the exercise in front of the student left in its
  /// folder (#357), for the grader. Never throws: without them the code is
  /// graded as before.
  Future<List<QuestionFile>> _filesLeftBehind() async {
    try {
      return await ref
          .read(runFoldersProvider)
          .filesLeftBehind(ref.read(exerciseWorkspaceProvider));
    } catch (e) {
      debugPrint('Run folder: no files for the grader: $e');
      return const [];
    }
  }

  /// Notes what the student hands in with a grading call, or that they
  /// asked for a hint (#228) — for the content of the oefening. With code
  /// handed in, the [writtenFiles] that went to the grader with it (#359).
  void _noteStudentInput(
    ChatRequestType type, {
    String? code,
    String? prompt,
    List<QuestionFile> writtenFiles = const [],
  }) {
    switch (type) {
      case ChatRequestType.submitCode:
        _answerInFlight = TurnContentAnswer(
          code: code,
          writtenFiles: writtenFiles,
        );
      case ChatRequestType.mcqAnswer:
        // Only ever the pick on the quiz: text typed in the chat while it
        // is open is a question, never its answer (#271).
        _answerInFlight = TurnContentAnswer(picked: prompt);
      case ChatRequestType.explainAnswer || ChatRequestType.socraticFeedback:
        _answerInFlight = TurnContentAnswer(text: prompt);
      case ChatRequestType.followUpAnswer:
        // Typed in the chat, or handed in from the editor (#349).
        _answerInFlight = TurnContentAnswer(text: prompt, code: code);
      case ChatRequestType.requestHint:
        _hintsAsked += 1;
      default:
        break;
    }
  }

  void _setInFlightQuestion(BankQuestion? question, {bool fromBank = false}) {
    _inFlightQuestion = question;
    _inFlightFromBank = question != null && fromBank;
  }

  Future<List<({String subgoalId, LearningObjective lo})>> _buildGoalScopeLOs(
    GoalSelectionState selection, {
    Goal? offSubgoal,
  }) async {
    // Returns subgoalId × LearningObjective entries for every subgoal in
    // the active root, used by the grader's `goal_scope_los` payload (per
    // LLM_CONTRACT). Wrapped in a record list to keep the public surface
    // import-free. [offSubgoal] is the subgoal of a warm-up review or a
    // recheck; when it lies under another root (#275) it joins the scope,
    // so the grader can file the signal on the asked LO.
    final root = selection.activeRootGoal;
    if (root == null) return const [];
    final subs = await _scopeSubgoals(root, offSubgoal: offSubgoal);
    final out = <({String subgoalId, LearningObjective lo})>[];
    for (final sub in subs) {
      for (final o in sub.objectives) {
        out.add((subgoalId: sub.id, lo: o));
      }
    }
    return out;
  }

  /// The grading scope's subgoals (LLM_CONTRACT part 3): the active
  /// [root]'s, plus [offSubgoal] when a recheck asks about a subgoal of an
  /// earlier root (#275) — that one subgoal, not its root: its other LOs
  /// stay out of the conductor's reach (`outsideActiveRoot`).
  Future<List<Goal>> _scopeSubgoals(Goal root, {Goal? offSubgoal}) async {
    final subs = await ref.read(goalsServiceProvider).getChildrenOnce(root.id);
    if (offSubgoal == null || subs.any((g) => g.id == offSubgoal.id)) {
      return subs;
    }
    return [...subs, offSubgoal];
  }

  Future<_RequestInput?> _buildRequestInput({
    required ChatRequestType type,
    QuestionPlan? plan,
    String? code,
    String? prompt,
  }) async {
    final selection = ref.read(goalSelectionProvider);
    final scope = await _buildGradingScope(selection);
    // The subgoal the in-flight target LOs belong to: the active one, or
    // the older one a warm-up review (#102) or a recheck (#187) is about.
    final targetSubgoalId = _inFlightPlan?.targetSubgoalIdOr(
      selection.activeChildGoal?.id,
    );
    switch (type) {
      case ChatRequestType.socraticQuestion:
      case ChatRequestType.mcQuestion:
      case ChatRequestType.explainCodeQuestion:
      case ChatRequestType.completeCodeQuestion:
      case ChatRequestType.writeCodeQuestion:
        if (plan == null) return null;
        return _buildQuestionRequest(type, plan);

      case ChatRequestType.submitCode:
        if (code == null) return null;
        final writtenFiles = await _filesLeftBehind();
        return _RequestInput.submitCode(
          QuestionFormatter.submitCode(
            code,
            writtenFiles: writtenFiles,
            targetLOs: _inFlightPlan?.targetLOs ?? const [],
            targetSubgoalId: targetSubgoalId,
            goalScopeLOs: scope,
          ),
          writtenFiles,
        );

      case ChatRequestType.mcqAnswer:
        if (prompt == null) return null;
        return _RequestInput(
          QuestionFormatter.mcqAnswer(
            prompt,
            correctOption: _keyForPick(prompt),
            targetLOs: _inFlightPlan?.targetLOs ?? const [],
            targetSubgoalId: targetSubgoalId,
            goalScopeLOs: scope,
          ),
        );

      case ChatRequestType.requestHint:
        if (code == null) return null;
        final quiz = _openQuizFields();
        return _RequestInput(
          QuestionFormatter.requestHint(
            // With a quiz open the editor is not the exercise: what it holds
            // is left from the one before.
            quiz == null ? code : '',
            openQuiz: quiz,
          ),
        );

      case ChatRequestType.studentQuestion:
        if (prompt == null) return null;
        return _RequestInput(
          QuestionFormatter.studentQuestion(
            prompt,
            code,
            openQuiz: _openQuizFields(),
          ),
        );

      case ChatRequestType.contentQuestion:
        if (prompt == null) return null;
        final page = _pageOnScreen();
        if (page == null) return null;
        return _RequestInput(
          QuestionFormatter.contentQuestion(
            prompt,
            contentTitle: page.title,
            contentText: lessonHtmlToText(page.body),
          ),
        );

      case ChatRequestType.explainAnswer:
        if (prompt == null) return null;
        return _RequestInput(
          QuestionFormatter.explainAnswer(
            prompt,
            targetLOs: _inFlightPlan?.targetLOs ?? const [],
            targetSubgoalId: targetSubgoalId,
            goalScopeLOs: scope,
          ),
        );

      case ChatRequestType.socraticFeedback:
        if (prompt == null) return null;
        return _RequestInput(
          QuestionFormatter.socraticFeedback(
            prompt,
            targetLOs: _inFlightPlan?.targetLOs ?? const [],
            targetSubgoalId: targetSubgoalId,
            goalScopeLOs: scope,
          ),
        );

      case ChatRequestType.followUpAnswer:
        if (prompt == null && code == null) return null;
        final fu = _followUpInFlight;
        if (fu == null) return null;
        return _RequestInput(
          QuestionFormatter.followUpAnswer(
            followUpQuestion: fu.question.question,
            studentAnswer: prompt,
            code: code,
            rationale: fu.question.rationale,
            chainDepth: fu.depth,
            targetLOs: fu.originalPlan.targetLOs,
            targetSubgoalId: fu.originalPlan.targetSubgoalIdOr(
              selection.activeChildGoal?.id,
            ),
            goalScopeLOs: scope,
          ),
        );

      case ChatRequestType.status:
        return _RequestInput(
          QuestionFormatter.status(),
          PreviousInputs.includeAll,
          false,
        );

      case ChatRequestType.noResult:
        return null;
    }
  }

  Future<List<({String subgoalId, LearningObjective lo})>> _buildGradingScope(
    GoalSelectionState selection,
  ) async {
    return _buildGoalScopeLOs(selection, offSubgoal: _inFlightPlan?.offSubgoal);
  }

  /// A question request goes out without history — it opens a new
  /// exercise — and names the questions asked recently instead, so the
  /// model can avoid repeating one (#184).
  _RequestInput _buildQuestionRequest(ChatRequestType type, QuestionPlan plan) {
    final recent = _recentQuestions.lines;
    final input = switch (type) {
      ChatRequestType.socraticQuestion => QuestionFormatter.socraticQuestion(
        plan.difficulty,
        targetLOs: plan.targetLOs,
        recentQuestions: recent,
      ),
      ChatRequestType.mcQuestion => QuestionFormatter.mcQuestion(
        plan.difficulty,
        targetLOs: plan.targetLOs,
        recentQuestions: recent,
      ),
      ChatRequestType.explainCodeQuestion =>
        QuestionFormatter.explainCodeQuestion(
          plan.difficulty,
          targetLOs: plan.targetLOs,
          recentQuestions: recent,
        ),
      ChatRequestType.completeCodeQuestion =>
        QuestionFormatter.completeCodeQuestion(
          plan.difficulty,
          targetLOs: plan.targetLOs,
          recentQuestions: recent,
        ),
      ChatRequestType.writeCodeQuestion => QuestionFormatter.writeCodeQuestion(
        plan.difficulty,
        targetLOs: plan.targetLOs,
        recentQuestions: recent,
      ),
      _ => '',
    };
    return _RequestInput(input, PreviousInputs.newSession);
  }

  Future<void> _runStream(Stream<StreamChunk> Function() open) async {
    _chat.startStream();
    final accumulated = StringBuffer();
    ChatResponse? completed;
    StreamFailed? failed;

    await for (final chunk in open()) {
      switch (chunk) {
        case StreamTextDelta(:final text):
          accumulated.write(text);
          _chat.updateStream(accumulated.toString());
        case StreamCompleted(:final response, :final usage):
          completed = response;
          _noteUsage(usage);
        case StreamFailed(:final usage):
          failed = chunk;
          _noteUsage(usage);
      }
    }

    if (failed != null) {
      _chat.failStream();
      _chat.addSystemNotice(_tutorFailed(failed.notice));
      if (_worthRetrying(failed.notice)) await _maybeRetryStream();
      return;
    }

    final response =
        completed ?? AIResponseParser.parse(accumulated.toString());
    _recordResponse(response);
    _chat.completeStream(_finalTextFor(response, accumulated));
    _registerSessionTurn();

    final dispatched = await dispatchResponse(response, _streamingContext());
    if (!dispatched) {
      _chat.addSystemNotice(const ChatNotice(ChatNoticeKind.unknownResponse));
      await _maybeRetryStream();
    }
  }

  /// Streak counter (issue #10): a successful tutor turn — a reply, or a
  /// question or grade the bank answered (#186) — marks the day as
  /// "active". Fire-and-forget so a streak write never blocks dispatch.
  void _registerSessionTurn() {
    unawaited(
      ref
          .read(accountServiceProvider.notifier)
          .registerSessionTurn()
          .catchError((Object e, StackTrace _) {
            debugPrint('TutorService: streak update failed: $e');
          }),
    );
  }

  String _finalTextFor(ChatResponse response, StringBuffer accumulated) {
    if (response is ErrorResponse) return '';
    if (response is MultipleChoice) return '';
    return accumulated.toString();
  }

  TutorContext _streamingContext() {
    var firstSuppressed = false;
    return _buildTutorContext(
      addTutorMessageOverride: (message) {
        if (!firstSuppressed) {
          firstSuppressed = true;
          return;
        }
        _chat.addTutorMessage(message);
      },
      maybeRetryOverride: _maybeRetryStream,
      statusGoalIdOverride: null,
    );
  }

  TutorContext _nonStreamingContext() {
    return _buildTutorContext(
      addTutorMessageOverride: null,
      maybeRetryOverride: _maybeRetry,
      statusGoalIdOverride: _statusReportGoalIdOverride,
    );
  }

  TutorContext _buildTutorContext({
    required void Function(String)? addTutorMessageOverride,
    required Future<void> Function() maybeRetryOverride,
    required String? statusGoalIdOverride,
  }) {
    final report = ref.read(reportServiceProvider);
    return TutorContext(
      conductor: _conductor,
      startNewCode: (code) =>
          ref.read(codeServiceProvider(SessionMode.practice)).setText(code),
      addTutorMessage: addTutorMessageOverride ?? _chat.addTutorMessage,
      addSystemNotice: _chat.addSystemNotice,
      // The editor comment a write-code exercise starts with. Read lazily so
      // it follows the language in effect when the exercise arrives.
      writeCodeTemplate: () =>
          ref.read(appLocalizationsProvider).session_writeCode_template,
      setExerciseType: _trackedSetExerciseType,
      setFollowUp: _trackedSetFollowUp,
      requestExercise: requestExercise,
      maybeRetry: maybeRetryOverride,
      playQuestion: () =>
          unawaited(ref.read(soundServiceProvider).askQuestion()),
      setActiveMcq: _setActiveMcq,
      applyMcqFeedback: _applyMcqFeedback,
      updateReportForGoal: report.updateForGoal,
      updateReportForCurrentGoal: report.updateForCurrentChildGoal,
      recordParsedResponse: _debug.recordParsedResponse,
      integrateGradedAnswer: _integrateGradedAnswer,
      getCurrentExerciseType: () => _currentExerciseType,
      statusReportGoalIdOverride: statusGoalIdOverride,
    );
  }

  Future<IntegrateOutcome> _integrateGradedAnswer({
    required AnswerQuality overallQuality,
    required List<LoSignal> loSignals,
    required List<TransferLoRef> transferLOs,
    required FollowUp? followUp,
    bool keyDisputed = false,
    bool questionFlawed = false,
    String feedback = '',
  }) async {
    final plan = _inFlightPlan;
    if (plan == null) return IntegrateOutcome.continuing;
    final selection = ref.read(goalSelectionProvider);
    final activeRoot = selection.activeRootGoal;
    final activeChild = selection.activeChildGoal;
    final scopeSubgoals = activeRoot == null
        ? const <Goal>[]
        : await _scopeSubgoals(activeRoot, offSubgoal: plan.offSubgoal);

    final priorFollowUp = _followUpInFlight;
    final isFollowUpGrading = priorFollowUp != null;
    final chainDepthOnAnswer = priorFollowUp?.depth ?? 0;
    // A follow-up's grade is about the grader's own question, not the bank
    // question the exercise started with (#185).
    final bankQuestion = isFollowUpGrading ? null : _inFlightQuestion;
    final fromBank = bankQuestion != null && _inFlightFromBank;
    // The grader may say the answer key itself is wrong (#198) — heard only
    // from the grading call of a pick that carried the key (#197): a key it
    // was not told is not one it can dispute.
    final disputed =
        keyDisputed &&
        bankQuestion != null &&
        bankQuestion.isMultipleChoice &&
        _keyOfPick() != null;
    // #374: and the student picked that key — what the question meant. The
    // question had no right option, or one its author got wrong too: no
    // signal of the pick counts. A grader of an open answer may say the
    // question itself is wrong, contradicts itself or leaves out what the
    // answer depends on: its negatives do not count (CONDUCTOR_POLICY §3.8).
    final keyPicked =
        disputed && ref.read(activeMcqProvider)?.selected == _keyOfPick();
    final fault = keyPicked
        ? QuestionFault.keyPicked
        : questionFlawed
        ? QuestionFault.questionFlawed
        : null;

    final now = _turnClockNow();
    final provenance = await _resolveProvenance(at: now);
    // A warm-up review (#102) or a recheck (#187) targets an LO of an
    // older subgoal: the fallback signal and the turn record name that
    // subgoal, not the active one.
    final targetSubgoalId = plan.targetSubgoalIdOr(activeChild?.id);
    final targetLO = plan.targetLOs.isEmpty ? null : plan.targetLOs.first;

    // A multiple-choice pick on a bank question is graded by its answer key
    // (#186, CONDUCTOR_POLICY §2.7): the verdict is the key's and the
    // target LO's signal is fixed. When a grading call was made for the
    // feedback text and the grader judged the pick the other way — or said
    // the key is wrong (#198), whatever it made of the pick — the key is in
    // doubt: the grader's grade stands, as for a fresh question, and the
    // bank marks the question (`graderDisagreesWithKey`) so it is not
    // served again. Either way there is no follow-up on a bank question.
    var quality = overallQuality;
    var signals = loSignals;
    var transfers = transferLOs;
    var nextFollowUp = followUp;
    var gradedByKey = false;
    if (fromBank && bankQuestion.isMultipleChoice) {
      nextFollowUp = null;
      final pick = _bankMcqPick();
      if (pick != null &&
          targetLO != null &&
          targetSubgoalId != null &&
          !disputed &&
          _keyAgrees(overallQuality, keyCorrect: pick.correct)) {
        gradedByKey = true;
        quality = pick.correct ? AnswerQuality.correct : AnswerQuality.wrong;
        signals = [
          LoSignal(
            subgoalId: targetSubgoalId,
            loId: targetLO.id,
            kind: pick.correct ? LoSignalKind.positive : LoSignalKind.negative,
            strength: pick.correct
                ? LoSignalStrength.strong
                : LoSignalStrength.moderate,
          ),
        ];
        transfers = const [];
      }
      _debug.recordEvent('tutor.bank_mcq_graded', {
        'questionId': bankQuestion.id,
        'picked': pick?.picked,
        'keyCorrect': pick?.correct,
        'graderQuality': overallQuality.name,
        'keyDisputed': disputed,
        'gradedByKey': gradedByKey,
      });
    }
    if (disputed) {
      _debug.recordEvent('tutor.answer_key_disputed', {
        'questionId': bankQuestion.id,
        'fromBank': fromBank,
        'picked': ref.read(activeMcqProvider)?.selected,
        'graderQuality': overallQuality.name,
      });
    }

    final answer = GradedAnswerBuilder.build(
      overallQuality: quality,
      rawSignals: signals,
      rawTransferLOs: transfers,
      scopeSubgoals: scopeSubgoals,
      intendedTargetLO: targetLO,
      intendedTargetSubgoalId: targetSubgoalId,
      isFollowUp: isFollowUpGrading,
      chainDepth: chainDepthOnAnswer,
      provenance: provenance,
      fromAnswerKey: gradedByKey,
      questionFault: fault,
    );
    // The student hears it right after the feedback (#374): a pick of a
    // wrong key does not count; what was not right in an answer to a
    // flawed question does not count against them.
    if (fault == QuestionFault.keyPicked) {
      _chat.addSystemNotice(const ChatNotice(ChatNoticeKind.disputedKeyPicked));
    } else if (answer.notRightOnFaultyQuestion) {
      _chat.addSystemNotice(const ChatNotice(ChatNoticeKind.questionFlawed));
    }
    // The teacher sees a flawed question (#374): this one, or — on a
    // follow-up — the question that started the chain, whose own signals
    // were already applied.
    final flawedEvent = fault == QuestionFault.questionFlawed
        ? TurnSignalEvent.of(
            TurnSignalEventKind.questionFlawed,
            details: {
              'questionId': ?(isFollowUpGrading
                  ? priorFollowUp.chainStartQuestion?.id
                  : bankQuestion?.id),
              if (isFollowUpGrading) 'followUp': true,
              if (isFollowUpGrading)
                'chainStartId': ?priorFollowUp.chainStartTurnId,
            },
          )
        : null;
    if (fault != null) {
      _debug.recordEvent('tutor.question_fault', {
        'fault': fault.name,
        'questionId': bankQuestion?.id,
        'isFollowUp': isFollowUpGrading,
        'quality': quality.name,
      });
    }
    // The conductor counts this oefening (#217) — a first graded answer,
    // not a follow-up — and its XP reaches the level on the next account
    // poll. Armed before the count is written, so that poll cannot come
    // back first and make the crossing look like no one's.
    if (!answer.isFollowUp) {
      ref.read(levelUpControllerProvider.notifier).armOefening();
    }
    final outcome = await _conductor.integrateAnswer(
      plan: plan,
      answer: answer,
    );

    final record = PersistedTurnRecord(
      id: CosmosDocId.turnHistory(now),
      turnAt: now,
      subgoalId: targetSubgoalId ?? '',
      targetLOIds: plan.targetLOs.map((lo) => lo.id).toList(),
      questionType: plan.type.name,
      difficulty: plan.difficulty,
      isFollowUp: isFollowUpGrading,
      chainDepth: chainDepthOnAnswer,
      isWarmUp: plan.isWarmUp,
      isRecheck: plan.isRecheck,
      // Why the recheck brought its LO back (#275).
      recheckRule: plan.recheck?.rule.name,
      // The student picked this subgoal back up (#280).
      selfChosen: plan.selfChosen,
      // Which subgoal the student was on when the turn was about another
      // one: what a replay needs to read the signals as the conductor did.
      activeSubgoalId: plan.isOffSubgoal ? activeChild?.id : null,
      selectionReason: plan.reason,
      overallQuality: outcome.overallQuality,
      loSignals: outcome.loSignals,
      hadFallback: outcome.hadFallback,
      appliedSignals: outcome.appliedSignals,
      calibrationBefore: outcome.calibrationBefore,
      calibrationAfter: outcome.calibrationAfter,
      subgoalProgressAfter: outcome.subgoalProgressAfter,
      loStatusAfter: outcome.loStatusAfter,
      subgoalAdvanced: outcome.subgoalAdvanced,
      signalEvents: [...outcome.signalEvents, ?flawedEvent],
      provenance: provenance,
      transferCredits: outcome.transferCredits,
      reviewFlags: outcome.reviewFlags,
      // Which build wrote this (#165): the one thing that tells an
      // out-of-date laptop from old seed data.
      clientVersion: ref.read(appVersionProvider),
      // What the calls since the last record cost (#183). The grading call
      // that led here was noted when its reply came in.
      usage: _usage.take(),
      questionId: bankQuestion?.id,
      fromBank: fromBank,
      gradedByKey: gradedByKey,
      // #198 on the student's own record, for the "Bugjager" badge (#220).
      keyDisputed: disputed,
      // #374: what the replay needs to drop what the conductor dropped.
      keyPicked: keyPicked,
      questionFlawed: fault == QuestionFault.questionFlawed,
      // How long the question was on screen (#220): the follow-up's own
      // moment for a follow-up, else the question's.
      askedAt: isFollowUpGrading ? priorFollowUp.askedAt : _questionAskedAt,
      // The pastes from outside the app blocked since the last record
      // (#334), unknown while the school has the block off.
      blockedPastes: _takeBlockedPastes(),
    );
    _debug.recordPersistedTurn(record, followUp: nextFollowUp);
    unawaited(ref.read(turnHistoryServiceProvider).append(record));
    // What was asked, answered and said, next to the record (#228). Off the
    // student's path, like the bank: never waited for, silent on failure.
    _recordTurnContent(
      record: record,
      selection: selection,
      followUp: priorFollowUp,
      bankQuestion: bankQuestion,
      feedback: feedback,
      graderSignals: loSignals,
      dropped: outcome.droppedSignals,
    );
    // The badges (#220) after the feedback the student already has: the
    // grade's text is on screen before it is integrated. Off the student's
    // path, and silent when it fails; never XP, never a grade.
    unawaited(ref.read(badgeServiceProvider.notifier).afterTurn(record));
    // #107: whether the class work on this LO now contradicts the home work
    // before it. #229: whether the student is stuck on the subgoal — long
    // without progress, mostly not right. Teacher-only events; off the
    // student's path, and silent when they fail.
    final checkUid = ref.read(authServiceProvider)?.oid;
    if (checkUid != null) {
      unawaited(
        ref
            .read(provenanceGapServiceProvider)
            .checkAfter(uid: checkUid, turn: record),
      );
      unawaited(
        ref
            .read(noProgressServiceProvider)
            .checkAfter(uid: checkUid, turn: record),
      );
    }
    if (bankQuestion != null) {
      _bankAnswer(
        bankQuestion,
        fromBank: fromBank,
        quality: outcome.overallQuality,
        keyDisputed: disputed,
        questionFlawed: fault == QuestionFault.questionFlawed,
      );
    }
    // A follow-up's grader that calls the question flawed (#374) flags the
    // question that started the chain in the bank too: it is not served
    // again. A fresh one the bank never stored is left alone.
    final chainStart = priorFollowUp?.chainStartQuestion;
    if (fault == QuestionFault.questionFlawed && chainStart != null) {
      unawaited(
        ref
            .read(questionBankServiceProvider)
            .recordQuestionFlawed(
              questionId: chainStart.id,
              subgoalId: chainStart.subgoalId,
            ),
      );
    }

    // The current grading turn is consumed; clear in-flight and decide
    // whether a new follow-up should be presented.
    _inFlightPlan = null;
    _setInFlightQuestion(null);
    _followUpInFlight = null;

    if (outcome.subgoalAdvanced) {
      // Drop back to uitleg so the new subgoal's theory is presented first,
      // before any practice question. Only when there's actually content to
      // show — without it the explain view renders an empty placeholder, so
      // fall through to the normal request-exercise path instead. For an
      // MCQ-driven advance, defer the mode flip until the student clicks
      // "Volgende" so the in-place MCQ feedback isn't unmounted before they
      // see it.
      final nextChild = ref.read(goalSelectionProvider).activeChildGoal;
      final hasContent =
          nextChild != null && (nextChild.contentId?.isNotEmpty ?? false);
      if (hasContent) {
        if (plan.type == ChatRequestType.mcQuestion) {
          _pendingExplainAfterMcqAdvance = true;
        } else {
          ref.read(modeProvider.notifier).state = SessionMode.explain;
        }
        return IntegrateOutcome.advanced;
      }
    }

    // §6.3 condition 5: a warm-up review or a recheck stays one short
    // question — no follow-up dialogue on old material.
    if (nextFollowUp != null &&
        !plan.isOffSubgoal &&
        _shouldPresentFollowUp(
          outcome: outcome,
          targetLO: targetLO,
          previousWasFollowUp: isFollowUpGrading,
          previousDepth: chainDepthOnAnswer,
        )) {
      _presentFollowUp(
        plan: plan,
        question: nextFollowUp,
        depth: chainDepthOnAnswer + 1,
        // The question that started the chain (#374): this one, or the one
        // the follow-up just answered was itself chained to.
        chainStartTurnId: isFollowUpGrading
            ? priorFollowUp.chainStartTurnId
            : record.id,
        chainStartQuestion: isFollowUpGrading
            ? priorFollowUp.chainStartQuestion
            : bankQuestion,
      );
      return IntegrateOutcome.followUpPresented;
    }

    return IntegrateOutcome.continuing;
  }

  /// Puts the content of the oefening [record] graded in `turn_content`
  /// (#228): the question as the student saw it — the follow-up's, for a
  /// follow-up — the answer, the [feedback], the grader's own signals
  /// before the scope check with the ones that did not count and why, and
  /// where the student was ([selection], read before the grade moved
  /// anything). The answer and hint count are spent on it.
  void _recordTurnContent({
    required PersistedTurnRecord record,
    required GoalSelectionState selection,
    required _FollowUpInFlight? followUp,
    required BankQuestion? bankQuestion,
    required String feedback,
    required List<LoSignal> graderSignals,
    required List<DroppedSignal> dropped,
  }) {
    final answer = _answerInFlight;
    final hints = _hintsAsked;
    _answerInFlight = null;
    _hintsAsked = 0;
    try {
      final content = TurnContent(
        id: record.id,
        turnAt: record.turnAt,
        subgoalId: record.subgoalId,
        questionType: record.questionType,
        isFollowUp: record.isFollowUp,
        question: followUp != null
            ? TurnContentQuestion(text: followUp.question.question)
            : _shownQuestionContent(bankQuestion),
        answer: answer,
        feedback: feedback,
        rawSignals: [
          for (final s in graderSignals)
            TurnLoSignal(
              subgoalId: s.subgoalId,
              loId: s.loId,
              signal: s.kind.name,
              strength: s.strength.name,
            ),
        ],
        droppedSignals: [
          for (final d in dropped)
            TurnDroppedSignal(
              subgoalId: d.signal.subgoalId,
              loId: d.signal.loId,
              signal: d.signal.kind.name,
              strength: d.signal.strength.name,
              reason: d.reason.name,
            ),
        ],
        context: TurnContentContext(
          activeRootId: selection.activeRootGoal?.id,
          activeSubgoalId: selection.activeChildGoal?.id,
          selectedRootId: selection.selectedRoot?.id,
          selectedChildId: selection.selectedChild?.id,
          preferredRootId: selection.preferredRoot?.id,
          preferredChildId: selection.preferredChild?.id,
          sessionStart: _sessionStart.name,
        ),
        hintCount: hints,
        clientVersion: record.clientVersion,
      );
      unawaited(
        ref
            .read(turnContentServiceProvider)
            .record(content, keepUntil: _globalConfig()?.turnContentKeepUntil),
      );
    } catch (e) {
      debugPrint('TutorService: turn content not recorded: $e');
    }
  }

  /// The question on screen, as the student saw it (#228): its text, the
  /// code shown with it, the data files of a code question (#359), and for
  /// a multiple-choice question the options in their order on screen and
  /// the key. `null` when no question came in since the app started.
  TurnContentQuestion? _shownQuestionContent(BankQuestion? bankQuestion) {
    final id = bankQuestion?.id;
    return switch (_questionShown) {
      MultipleChoice(:final prompt, :final code, :final options) =>
        TurnContentQuestion(
          text: prompt,
          code: code,
          options: ref.read(activeMcqProvider)?.options ?? options,
          correctOption: _mcqKey,
          questionId: id,
        ),
      CompleteCode(:final prompt, :final code, :final files) ||
      ExplainCode(
        :final prompt,
        :final code,
        :final files,
      ) => TurnContentQuestion(
        text: prompt,
        code: code,
        files: files,
        questionId: id,
      ),
      WriteCode(:final prompt, :final files) => TurnContentQuestion(
        text: prompt,
        files: files,
        questionId: id,
      ),
      SocraticQuestion(:final prompt) => TurnContentQuestion(
        text: prompt,
        questionId: id,
      ),
      _ => null,
    };
  }

  bool _shouldPresentFollowUp({
    required TurnOutcome outcome,
    required LearningObjective? targetLO,
    required bool previousWasFollowUp,
    required int previousDepth,
  }) {
    // §6.3 / §6.4 conditions:
    //   1. grader emitted followUp (caller already checked).
    //   2. depth boundary (default 1, 2 with allowChains).
    //   3. target LO not stuck.
    //   4. subgoal didn't just advance (caller already checked).
    //   7. the answer was not right (#372): a follow-up after a right one
    //      could only cost — its signals are capped at weak (§6.2) — so
    //      none comes, whatever the grader emitted. In every mode, a
    //      follow-up in a chain (§6.4) included.
    if (outcome.overallQuality == AnswerQuality.correct) return false;
    final activeChild = ref.read(goalSelectionProvider).activeChildGoal;
    if (activeChild == null) return false;

    final allowChains = activeChild.allowChains;
    final maxDepth = allowChains
        ? PolicyConstants.followUpDepthWithChains
        : PolicyConstants.followUpDepthDefault;
    final nextDepth = previousDepth + 1;
    if (nextDepth > maxDepth) return false;

    // Depth-1 follow-up: ok unless the previous turn was already a
    // follow-up (which §6.3 condition 2 forbids without chains).
    if (previousWasFollowUp && !allowChains) return false;

    // Target-LO-stuck check.
    if (targetLO != null) {
      final status = outcome.loStatusAfter.firstWhereOrNull(
        (s) => s.loId == targetLO.id,
      );
      if (status != null && status.stuck) return false;
    }
    return true;
  }

  void _presentFollowUp({
    required QuestionPlan plan,
    required FollowUp question,
    required int depth,
    String? chainStartTurnId,
    BankQuestion? chainStartQuestion,
  }) {
    _chat.addTutorMessage(question.question);
    unawaited(ref.read(soundServiceProvider).askQuestion());
    // The follow-up is the question on screen now, and always `medium`
    // (CONDUCTOR_POLICY §6.2) — whatever level the question before it was.
    ref.read(shownQuestionDifficultyProvider.notifier).state =
        ExerciseDifficulty.followUp;
    _followUpInFlight = _FollowUpInFlight(
      originalPlan: plan,
      depth: depth,
      question: question,
      askedAt: _turnClockNow(),
      chainStartTurnId: chainStartTurnId,
      chainStartQuestion: chainStartQuestion,
    );
    _debug.recordEvent('tutor.follow_up_presented', {
      'depth': depth,
      'rationale': question.rationale,
    });
  }

  /// Asks the supervision registry where the answer being graded was
  /// produced (#100). Fail-safe to `home`: a registry that cannot be reached
  /// or has no signed-in student must never hand out the supervised weight.
  Future<EvidenceProvenance> _resolveProvenance({required DateTime at}) async {
    final uid = ref.read(authServiceProvider)?.oid;
    if (uid == null) return EvidenceProvenance.home;
    try {
      final provenance = await ref
          .read(supervisionSourceProvider)
          .provenanceFor(uid: uid, at: at);
      _debug.recordEvent('tutor.provenance_resolved', {
        'provenance': provenance.name,
      });
      return provenance;
    } catch (e) {
      _debug.recordEvent('tutor.provenance_failed', {'error': e.toString()});
      return EvidenceProvenance.home;
    }
  }

  void _trackedSetExerciseType(String type) {
    final from = _currentExerciseType;
    _currentExerciseType = type;
    // A quiz the student has picked on is done once the next question is
    // in. "Volgende" clears it itself, and a next quiz takes its place; but
    // the grade of a follow-up answered in the chat next to it (#271) asks
    // for the next exercise without that click, and a code question must
    // not arrive behind the old quiz — nor "Volgende" then ask for yet
    // another one. A quiz still waiting for its pick is left alone.
    if (type != 'multiple_choice' &&
        ref.read(activeMcqProvider)?.selected != null) {
      ref.read(activeMcqProvider.notifier).state = null;
    }
    _currentExerciseGoalId = ref
        .read(goalSelectionProvider)
        .activeChildGoal
        ?.id;
    _debug.recordEvent('tutor.exercise_type_set', {
      'from': from,
      'to': type,
      'goalId': _currentExerciseGoalId,
    });
  }

  void _setActiveMcq({
    required String prompt,
    required String code,
    required List<String> options,
  }) {
    ref.read(activeMcqProvider.notifier).state = ActiveMcq(
      prompt: prompt,
      code: code,
      options: options,
    );
  }

  void _applyMcqFeedback({
    required String prompt,
    required AnswerQuality quality,
  }) {
    final current = ref.read(activeMcqProvider);
    if (current == null) return;
    ref.read(activeMcqProvider.notifier).state = current.copyWith(
      feedback: prompt,
      feedbackQuality: quality,
    );
  }

  /// Records the student's MCQ pick and asks the tutor to grade it — or,
  /// for a bank question whose feedback on that pick is stored, grades it
  /// on the spot from the answer key (#186).
  ///
  /// Not while the tutor is busy — answering a question typed next to the
  /// quiz, now that the chat stays open with one (#271): the grading call
  /// would not go out, and the pick would hang on screen ungraded. The quiz
  /// takes no pick until the tutor is done.
  Future<void> submitMcqAnswer(String picked) async {
    final current = ref.read(activeMcqProvider);
    if (current == null || current.selected != null) return;
    if (state != TutorState.idle) return;
    ref.read(activeMcqProvider.notifier).state = current.copyWith(
      selected: picked,
    );
    if (await _gradeBankMcqByKey()) return;
    await queryTutor(type: ChatRequestType.mcqAnswer, prompt: picked);
  }

  /// Dismisses the current MCQ render and asks the conductor for the next
  /// exercise. Called when the student clicks "Volgende" after seeing
  /// feedback.
  Future<void> advanceFromMcq() async {
    ref.read(activeMcqProvider.notifier).state = null;
    // Its ID goes with it (#216): the strip above the editor, back in view,
    // must not show it while the next exercise is on its way. So does its
    // level in the top bar (#256).
    _clearShownQuestion();
    if (_pendingExplainAfterMcqAdvance) {
      _pendingExplainAfterMcqAdvance = false;
      ref.read(modeProvider.notifier).state = SessionMode.explain;
      return;
    }
    await _guarded('advanceFromMcq', requestExercise);
  }

  /// Whether there's an exercise rendered (or being prepared) for the
  /// current active subgoal.
  bool hasInFlightExercise() {
    final activeId = ref.read(goalSelectionProvider).activeChildGoal?.id;
    if (activeId == null) return false;
    if (state != TutorState.idle) return true;
    if (_currentExerciseType.isEmpty) return false;
    return _currentExerciseGoalId == activeId;
  }

  void _trackedSetFollowUp({String? message, String? code}) {
    _setFollowUp(message: message, code: code);
    _debug.recordEvent('tutor.follow_up_set', {
      'hasMessage': message != null,
      'hasCode': code != null,
    });
  }

  Future<void> _processNonStreamingResult(ConnectorResult result) async {
    switch (result) {
      case ConnectorOk(:final output, :final usage):
        _noteUsage(usage);
        await _handleResponse(output);
      case ConnectorFailure(:final notice, :final usage):
        _noteUsage(usage);
        _chat.addSystemNotice(_tutorFailed(notice));
        if (_worthRetrying(notice)) await _maybeRetry();
    }
  }

  /// Puts what a call cost on the ledger the next turn record takes (#183),
  /// under the kind of call in flight. A reply the connector refused cost
  /// the same as one it kept, and is counted too.
  void _noteUsage(CallUsage? usage) {
    if (usage == null) return;
    _lastCallModel = usage.model;
    _usage.add(_callKind, usage);
    _debug.recordEvent('tutor.usage', {
      'call': _callKind.name,
      'model': usage.model,
      ...usage.tokens.toJson(),
    });
  }

  /// Whether the automatic retry can help the turn that just failed with
  /// [notice] (#134). A timeout or a dropped socket may well go through the
  /// second time. A key problem (#126) cannot: the same key — or none at
  /// all — would go out again and the same refusal come back, so re-sending
  /// only shows the student the same pill twice and costs a round trip.
  /// The skip is on the debug log, next to where a retry would have been.
  bool _worthRetrying(ChatNotice notice) {
    if (!OpenaiConnector.isKeyFailure(notice)) return true;
    _debug.recordEvent('tutor.retry_skipped', {'notice': notice.kind.name});
    return false;
  }

  // The one automatic re-send of a failed request, streamed and not. Both
  // run inside the turn that failed — `queryTutor` holds `working` until
  // its `finally` — so neither waits for `idle` before re-sending: the
  // non-streamed one used to (#139), and since the turn was still `working`
  // it never re-sent anything, so a status report that failed on a timeout
  // or a dropped socket was simply lost.
  Future<void> _maybeRetry() async {
    _debug.recordEvent('tutor.maybe_retry', {'retriesLeft': _retriesLeft});
    if (_retriesLeft <= 0) return;
    _retriesLeft--;
    if (state != TutorState.working) state = TutorState.working;
    await _processNonStreamingResult(await _connector.resendRequest());
  }

  Future<void> _maybeRetryStream() async {
    _debug.recordEvent('tutor.maybe_retry', {'retriesLeft': _retriesLeft});
    if (_retriesLeft <= 0) return;
    _retriesLeft--;
    if (state != TutorState.working) state = TutorState.working;
    await _runStream(() => _connector.resendRequestStream());
  }

  /// The lesson the student is reading, when a question typed now is about
  /// it (#132): the theory view is the active mode and shows a page, and
  /// that page's doc is in the content cache — where the view itself reads
  /// it from. `null` otherwise, and the message is routed as before.
  ///
  /// In the language the page shows it in (#207): the translation into the
  /// app language when there is one, else the Dutch text — the same
  /// [localizedContentProvider] the view draws, so the tutor is sent the
  /// title and text on the student's screen.
  LocalizedContent? _pageOnScreen() {
    if (!ref.read(askAboutPageProvider)) return null;
    final id = ref.read(viewedContentIdProvider);
    if (id == null) return null;
    return ref.read(localizedContentProvider(id));
  }

  /// The subgoal whose lesson is on screen when that is not the active one
  /// (#132): the student paged back (#115), so `{subgoal}` and
  /// `{teachingTips}` in the prompt should describe the page they are
  /// asking about — as they describe the older subgoal of a warm-up review
  /// (#102). `null` when the page is the active subgoal's own.
  ///
  /// A page of an earlier goal (#272) comes with that goal, so `{goal}`
  /// names the goal the page belongs to; [goal] is `null` for a page of the
  /// active root.
  Future<({Goal subgoal, Goal? goal})?> _pageSubgoal(
    GoalSelectionState selection,
  ) async {
    final id = ref.read(viewedContentIdProvider);
    final root = selection.activeRootGoal;
    if (id == null || root == null) return null;
    if (selection.activeChildGoal?.contentId == id) return null;
    final goals = ref.read(goalsServiceProvider);
    final subs = await goals.getChildrenOnce(root.id);
    final sibling = subs.firstWhereOrNull((g) => g.contentId == id);
    if (sibling != null) return (subgoal: sibling, goal: null);
    final all = await goals.getAllGoalsOnce();
    final earlier = all.firstWhereOrNull(
      (g) => g.parentId != null && g.contentId == id,
    );
    if (earlier == null) return null;
    return (
      subgoal: earlier,
      goal: all.firstWhereOrNull((g) => g.id == earlier.parentId),
    );
  }

  /// Whether the quiz in practice still waits for the student's pick —
  /// on screen there, or behind the theory view (#271).
  bool get _quizAwaitingPick {
    final quiz = ref.read(activeMcqProvider);
    return quiz != null && quiz.selected == null;
  }

  /// Whether the exercise in flight is one the student answers with code
  /// in the editor — a program to write or code to complete — on screen in
  /// practice, or behind the theory view (#273). What they type in the chat
  /// meanwhile is a question, never that answer (`handleStudentMessage`).
  bool get _codeExerciseOpen =>
      _currentExerciseType == 'write_code' ||
      _currentExerciseType == 'complete_code';

  /// The quiz the student has open, as the tutor is told it with a question
  /// or a hint asked next to it (#271): its text and code, its options
  /// under the letters on screen, and the letter picked once there is one.
  /// `null` while no quiz is open.
  Map<String, dynamic>? _openQuizFields() {
    final quiz = ref.read(activeMcqProvider);
    if (quiz == null) return null;
    final picked = quiz.selected == null
        ? -1
        : quiz.options.indexOf(quiz.selected!);
    return QuestionFormatter.openQuizFields(
      question: quiz.prompt,
      code: quiz.code,
      options: quiz.optionsByBadge,
      picked: picked < 0 ? null : ActiveMcq.badgeFor(picked),
    );
  }

  /// What a message typed in practice goes out as: the answer to the
  /// question in flight when the student answers that one in the chat, a
  /// question otherwise. [handleStudentMessage] routes on it when no theory
  /// page is on screen, and [_chatAnswerAwaited] reads it next to one.
  ChatRequestType get _practiceMessageType {
    // A quiz is answered by the option the student picks, never by what
    // they type (#271): next to a quiz that waits for its pick, a message
    // is a question about it, as during any other exercise — with the quiz
    // and the order of its options in the request, and the instruction not
    // to give its answer away. Nothing else moves: the quiz, its plan and
    // the exercise type are as they were. Ahead of the follow-up below: the
    // quiz is the question in front of the student. (A follow-up of an
    // exercise before it lapsed when the quiz was planned, #340.)
    if (_currentExerciseType == 'multiple_choice' && _quizAwaitingPick) {
      return ChatRequestType.studentQuestion;
    }
    // A pending follow-up takes precedence: the next student utterance is
    // the answer to the chained follow-up question, regardless of the
    // exercise type that produced the original probe. After a quiz that is
    // the follow-up its grader asked under the feedback.
    if (_followUpInFlight != null) return ChatRequestType.followUpAnswer;
    return switch (_currentExerciseType) {
      'socratic_question' => ChatRequestType.socraticFeedback,
      'explain_code' => ChatRequestType.explainAnswer,
      // A code exercise — its answer is the code handed in through the
      // editor, and the question is told not to give that away (#273) — or
      // a quiz already answered, whose answer was the pick (#271): a
      // question.
      _ => ChatRequestType.studentQuestion,
    };
  }

  /// Whether a question the student answers by typing in the chat waits
  /// for that answer (#324): an `explain_code` or socratic exercise, or a
  /// follow-up — what they would type in practice goes to a grader. Next
  /// to the theory page that same chat takes a question about the page
  /// instead (#132), so a page question asked then is told not to give
  /// that answer away, and the chat says it did not count as one.
  bool get _chatAnswerAwaited =>
      _practiceMessageType != ChatRequestType.studentQuestion;

  Future<void> handleStudentMessage(String message) async {
    // A question typed while a theory page is on screen is about that page
    // (#132). It goes out with the page and comes back as a plain answer;
    // nothing else moves — the follow-up, plan and exercise type in flight
    // are still there when the student returns to practice and answers.
    if (_pageOnScreen() != null) {
      // With a question waiting for its answer in this same chat, the
      // student may well have meant the message as that answer (#324). It
      // is still a page question — a real question about the page must not
      // be graded — but the chat says, under the reply, that it did not
      // count, with the way back to the question — while it still waits:
      // a turn that failed may have let go of a follow-up.
      final notAnAnswer = state == TutorState.idle && _chatAnswerAwaited;
      await queryTutor(type: ChatRequestType.contentQuestion, prompt: message);
      if (notAnAnswer && _chatAnswerAwaited) {
        _chat.addSystemNotice(
          const ChatNotice(ChatNoticeKind.pageQuestionNotAnAnswer),
        );
      }
      return;
    }
    final type = _practiceMessageType;
    if (type == ChatRequestType.followUpAnswer) {
      await _answerFollowUp(prompt: message);
      return;
    }
    await queryTutor(type: type, prompt: message);
  }

  Future<void> requestHint(String? code) async {
    await queryTutor(type: ChatRequestType.requestHint, code: code);
  }

  /// The code in the editor, sent with "Stuur naar tutor": the answer to
  /// the code exercise in flight — or, while a follow-up is open, to that
  /// follow-up (#349). A follow-up like "how would you change the code so
  /// that…" is answered in the editor as naturally as in the chat, and the
  /// code went out as `submit_code` without a plan: graded, recorded
  /// nowhere, its cost on the next exercise's record, and the next exercise
  /// asked for. It goes out as the chat's answer does now, and the
  /// follow-up's record has the code as its answer.
  Future<void> submitCode(String code) async {
    if (_followUpInFlight != null) {
      await _answerFollowUp(code: code);
      return;
    }
    await queryTutor(type: ChatRequestType.submitCode, code: code);
  }

  /// Grades the answer to the follow-up in flight — typed in the chat
  /// ([prompt]) or handed in from the editor ([code], #349) — as a
  /// `follow_up_answer`. Not while the tutor is busy: the call would not
  /// go out, and the plan must not move under the call that is.
  Future<void> _answerFollowUp({String? prompt, String? code}) async {
    final followUp = _followUpInFlight;
    if (followUp == null || state != TutorState.idle) return;
    // Synthetic plan so the grader landing reuses the original probe's
    // target LO and gets the difficulty field. Conductor will treat the
    // grading as follow-up via the `_followUpInFlight != null` flag.
    _inFlightPlan = followUp.originalPlan;
    await queryTutor(
      type: ChatRequestType.followUpAnswer,
      prompt: prompt,
      code: code,
    );
  }

  /// Public entry (PracticeView mount, "Volgende" after an MCQ). The
  /// conductor's `planNext` reads beliefs from Cosmos; a failure there is
  /// reported in chat instead of escaping the widget callback (#7).
  ///
  /// Asked for while a session is starting, it waits for that start
  /// (#284). "Verder" in the learning path, pressed in Practice, mounts a
  /// practice view that asks one frame after the start began, and the
  /// start's walk to the next subgoal empties the selection before it
  /// reads the goals and the progress docs: on a slow Cosmos a plan made
  /// in between found no subgoal, the chat said there were no goals left,
  /// and nothing asked again. A start that failed has said so in the chat;
  /// nothing is asked then.
  Future<void> requestExercise() => _guarded('requestExercise', () async {
    if (!await _sessionStarted()) return;
    await _requestExerciseBody();
  });

  /// Waits until no session start is in progress — a restart pressed
  /// during one is waited for too (#284). False when it waited and the
  /// session did not start: the start failed, or the student signed out.
  Future<bool> _sessionStarted() async {
    if (_sessionStarting == null) return true;
    _debug.recordEvent('tutor.request_exercise.awaits_session_start');
    for (var s = _sessionStarting; s != null; s = _sessionStarting) {
      await s;
    }
    return _initialized;
  }

  Future<void> _requestExerciseBody() async {
    _debug.recordEvent('tutor.request_exercise.entered');

    final pendingStatusGoalId = _conductor.takePendingStatusReportGoalId();
    if (pendingStatusGoalId != null) {
      await _runStatusReportFor(pendingStatusGoalId);
    }

    final plan = await _conductor.planNext();
    _debug.recordEvent('tutor.request_exercise.next', {
      'type': plan.type.name,
      'difficulty': plan.difficulty.name,
      'targetLO': plan.targetLOs.isEmpty ? null : plan.targetLOs.first.id,
    });

    if (plan.blockedEmptyObjectives) {
      await _surfaceEmptyObjectivesBlock();
      return;
    }
    if (plan.blockedDegraded) {
      // The conductor already surfaced its own degraded-mode message at the
      // moment of degradation. Stay quiet on follow-up requestExercise calls.
      return;
    }
    if (plan.type == ChatRequestType.noResult) {
      _surfaceNothingLeft(plan);
      return;
    }

    final warmUp = plan.warmUp;
    if (warmUp != null) {
      // The ritual is announced (#102): the student sees why the first
      // question is about an older topic.
      _chat.addSystemNotice(
        ChatNotice(
          ChatNoticeKind.warmUpReview,
          args: [warmUp.subgoal.title],
          goalId: warmUp.subgoal.id,
        ),
      );
    }
    final recheck = plan.recheck;
    if (recheck != null) {
      // So is a recheck (#187): one question on an older topic in the
      // middle of practice needs a reason on screen — and the one after a
      // right answer on it (#275), which says why it comes again.
      _chat.addSystemNotice(
        ChatNotice(
          recheck.chained
              ? ChatNoticeKind.recheckAgain
              : ChatNoticeKind.recheck,
          args: [recheck.subgoal.title],
          goalId: recheck.subgoal.id,
        ),
      );
    }
    _chat.addSystemNotice(const ChatNotice(ChatNoticeKind.preparingExercise));

    if (state == TutorState.working) state = TutorState.idle;
    if (await _serveFromBank(plan)) return;
    await queryTutor(type: plan.type, plan: plan);
  }

  Future<void> _runStatusReportFor(String goalID) async {
    if (state == TutorState.working) state = TutorState.idle;
    _statusReportGoalIdOverride = goalID;
    try {
      await queryTutor(type: ChatRequestType.status);
    } finally {
      _statusReportGoalIdOverride = null;
    }
  }

  void moveToFollowUp() {
    if (_nextMessage != null) {
      _chat.addTutorMessage(_nextMessage!);
      _nextMessage = null;
    }
    if (_nextCode != null) {
      ref.read(codeServiceProvider(SessionMode.practice)).setText(_nextCode!);
      _nextCode = null;
    }
    state = TutorState.idle;
  }

  // ---- Private helpers ------------------------------------------------------

  Future<void> _handleResponse(String output) async {
    final parsed = AIResponseParser.parse(output);
    _recordResponse(parsed);
    final dispatched = await dispatchResponse(parsed, _nonStreamingContext());
    if (!dispatched) {
      _chat.addSystemNotice(const ChatNotice(ChatNoticeKind.unknownResponse));
      await _maybeRetry();
    }
  }

  /// Puts [response] on the connector's history and, when it is a
  /// question, on the list the next question request names (#184) — under
  /// the LO of the plan it was asked for, which is still in flight here —
  /// and in flight for the bank: counted when it came [fromBank] (#186), a
  /// generated one kept for its first answer (#215).
  void _recordResponse(ChatResponse response, {BankQuestion? fromBank}) {
    _connector.addResponse(response);
    final isQuestion = _recentQuestions.add(
      response,
      loId: _inFlightPlan?.targetLOs.firstOrNull?.id,
    );
    if (!isQuestion) return;
    _questionAskedAt = _turnClockNow();
    _questionShown = response;
    _mcqKey = response is MultipleChoice ? response.correct : null;
    _setExerciseWorkspace(response);
    if (fromBank != null) {
      _askBankQuestion(fromBank);
    } else {
      _bankQuestion(response);
    }
    _showQuestionId(response);
    // Its level in the top bar (#256): the plan's — a notch-drop shows as
    // the lower level it is.
    final plan = _inFlightPlan;
    ref.read(shownQuestionDifficultyProvider.notifier).state = plan == null
        ? null
        : ExerciseDifficulty.ofPlan(plan);
  }

  /// Gives [response], the question that just came in, a folder of its own
  /// for its runs, with its data files (#357) — which also show next to the
  /// exercise. A file the model sent that did not pass the checks is left
  /// out; that goes in the debug log, the question stays.
  void _setExerciseWorkspace(ChatResponse response) {
    var files = const <QuestionFile>[];
    if (response case WithQuestionFiles(
      files: final given,
      :final droppedFiles,
    )) {
      files = given;
      if (droppedFiles.isNotEmpty) {
        _debug.recordEvent('tutor.question_files_dropped', {
          'type': response.type,
          'dropped': droppedFiles,
        });
      }
    }
    ref.read(exerciseWorkspaceProvider.notifier).state = ExerciseWorkspace.next(
      files: files,
    );
  }

  /// Puts the ID of [response], the question that just came in, in the
  /// header of its exercise (#216): the bank id it has — served from the
  /// bank — or would have, which a generated question has from the start.
  /// None for a kind the bank does not keep: a socratic question could
  /// never be looked up.
  void _showQuestionId(ChatResponse response) {
    final question = _inFlightQuestion;
    final type =
        question?.questionType ?? BankQuestion.questionTypeFor(response);
    final id = BankChoice.servedTypes.contains(type)
        ? question?.id ?? BankQuestion.contentHashOf(response)
        : null;
    ref.read(shownQuestionIdProvider.notifier).state = id;
  }

  // ---- Question bank (#185) -------------------------------------------------
  //
  // A generated question goes into the bank at the first graded answer to
  // it, and only when that answer is correct (#215); a socratic one never,
  // as the bank does not serve those (`BankChoice.servedTypes`). Every
  // graded answer to a bank question is counted there. Nothing is waited
  // for: the bank is best-effort and a failed or slow write — a container
  // not created yet, a Cosmos blip — never reaches the student
  // (`QuestionBankService`).

  /// Remembers [response], a question that just came in for the plan in
  /// flight, as the bank entry it would be — for the turn record of its
  /// answer, which names it whether or not the bank keeps it, and for the
  /// bank, which stores it only when that answer is correct.
  void _bankQuestion(ChatResponse response) {
    _setInFlightQuestion(null);
    final plan = _inFlightPlan;
    final uid = ref.read(authServiceProvider)?.oid;
    if (plan == null || uid == null) return;
    final selection = ref.read(goalSelectionProvider);
    // A warm-up review or a recheck asks about an older subgoal: the
    // question belongs to that one's bank.
    final subgoalId = plan.targetSubgoalIdOr(selection.activeChildGoal?.id);
    if (subgoalId == null) return;
    final question = BankQuestion.fromResponse(
      response,
      subgoalId: subgoalId,
      rootGoalId:
          plan.offSubgoal?.parentId ?? selection.activeRootGoal?.id ?? '',
      targetLOIds: plan.targetLOs.map((lo) => lo.id).toList(),
      difficulty: plan.difficulty,
      language: ref.read(appLocaleProvider).languageCode,
      model: _lastCallModel ?? _configuredModel(),
      createdByUid: uid,
      createdAt: DateTime.now().toUtc(),
    );
    if (question == null) return;
    _setInFlightQuestion(question);
    // The student has seen it: an identical question in the bank is not
    // served to them later (#186).
    _seenQuestionIds.add(question.id);
  }

  /// Remembers [question], just put in front of the student from the bank
  /// (#186), for the grading and the turn record of its answer, and counts
  /// the ask on it.
  void _askBankQuestion(BankQuestion question) {
    _setInFlightQuestion(question, fromBank: true);
    _seenQuestionIds.add(question.id);
    unawaited(ref.read(questionBankServiceProvider).recordAsked(question));
  }

  // ---- Serving from the question bank (#186) --------------------------------
  //
  // CONDUCTOR_POLICY §2.7. Before a planned question is generated, it may be
  // taken from the bank instead (`BankChoice`): no generation call, no wait.
  // A multiple-choice one is graded from its answer key, on the spot when
  // the bank holds the feedback on the pick; the code types are graded by
  // the model like a fresh question, on the exercise's own exchange (#184),
  // which the bank question opens itself. Everything here is best-effort
  // like the bank's writes: a bank that is missing, failing or slow ends in
  // generating the question as before, never in an error or a wait longer
  // than `kQuestionBankReadTimeout`.

  /// Puts a bank question in front of the student for [plan] instead of
  /// generating one, when the bank has one to give. Returns whether it did;
  /// on `false` the caller generates as before.
  Future<bool> _serveFromBank(QuestionPlan plan) async {
    if (state != TutorState.idle) return false;
    // Held while the bank is read, as a generation holds it while it is
    // prepared: nothing else starts a turn in between.
    state = TutorState.working;
    try {
      final pick = await _chooseFromBank(plan);
      final question = pick?.question;
      final response = question?.toChatResponse();
      if (question == null || response == null) return false;
      await _presentBankQuestion(
        plan,
        question,
        response,
        eligible: pick!.eligible,
      );
      return true;
    } finally {
      if (state == TutorState.working) state = TutorState.idle;
    }
  }

  /// The bank's pick for [plan], or `null` — the roll gave the plan to
  /// generation, the bank holds too few, or the bank or the student's turn
  /// history could not be read. Never throws.
  Future<BankPick?> _chooseFromBank(QuestionPlan plan) async {
    try {
      final mix = BankMix.fromConfig(_globalConfig());
      if (!BankChoice.rollsForBank(plan, mix, _random)) return null;
      final uid = ref.read(authServiceProvider)?.oid;
      final subgoalId = plan.targetSubgoalIdOr(
        ref.read(goalSelectionProvider).activeChildGoal?.id,
      );
      if (uid == null || subgoalId == null) return null;
      final bank = await ref
          .read(questionBankServiceProvider)
          .listServable(subgoalId);
      if (bank == null || bank.isEmpty) return null;
      final answered = await _answeredQuestionIdsFor(subgoalId);
      if (answered == null) return null;
      return BankChoice.pick(
        plan: plan,
        subgoalId: subgoalId,
        bank: bank,
        alreadyAsked: {...answered, ..._seenQuestionIds},
        uid: uid,
        language: ref.read(appLocaleProvider).languageCode,
        minimum: BankChoice.minimumFor(plan, mix),
      );
    } catch (e) {
      debugPrint('TutorService: question bank not consulted: $e');
      return null;
    }
  }

  /// The bank ids on this student's turn records for [subgoalId]: read the
  /// first time, then kept for the session (what this session adds is in
  /// [_seenQuestionIds]). `null` when the turn history cannot be read in
  /// time — then nothing can be served there that is sure to be new.
  Future<Set<String>?> _answeredQuestionIdsFor(String subgoalId) async {
    final known = _answeredQuestionIds[subgoalId];
    if (known != null) return known;
    try {
      final ids = await ref
          .read(turnHistoryServiceProvider)
          .listQuestionIdsFor(subgoalId)
          .timeout(kQuestionBankReadTimeout);
      return _answeredQuestionIds[subgoalId] = ids;
    } catch (e) {
      debugPrint('TutorService: answered questions not read: $e');
      return null;
    }
  }

  /// Puts [question], taken from the bank for [plan], in front of the
  /// student: through the same handler a generated one goes through, as
  /// the first entry of a new exercise.
  Future<void> _presentBankQuestion(
    QuestionPlan plan,
    BankQuestion question,
    ChatResponse response, {
    required int eligible,
  }) async {
    final selection = ref.read(goalSelectionProvider);
    _debug.beginTurn(
      requestType: plan.type.name,
      currentExerciseTypeAtStart: _currentExerciseType,
      tutorStateAtStart: TutorState.idle.name,
      selectedRootGoalId: selection.selectedRoot?.id,
      selectedChildGoalId: selection.selectedChild?.id,
      preferredRootGoalId: selection.preferredRoot?.id,
      preferredChildGoalId: selection.preferredChild?.id,
      streamable: false,
      previousInputsMode: 'questionBank',
    );
    try {
      _firePlan(plan);
      _debug.recordEvent('tutor.question_from_bank', {
        'questionId': question.id,
        'eligible': eligible,
        'askedCount': question.askedCount,
      });
      // A generation call opens the exercise its reply starts (#184); a
      // bank question has none, so it opens its exercise itself.
      _connector.startNewSession();
      _recordResponse(response, fromBank: question);
      _registerSessionTurn();
      await dispatchResponse(response, _nonStreamingContext());
    } catch (e, stack) {
      debugPrint('TutorService: bank question failed: $e\n$stack');
      _debug.recordEvent('tutor.error', {
        'where': 'bank question',
        'error': '$e',
      });
      _chat.addSystemNotice(_tutorFailed(describeFailure(e)));
      _inFlightPlan = null;
      _setInFlightQuestion(null);
      _followUpInFlight = null;
    } finally {
      _debug.endTurn();
    }
  }

  /// The answer key an `mcqAnswer` call on [answer] carries (#197): the key
  /// of the quiz on screen, and only when [answer] is the student's pick on
  /// it: the key must not reach the model before the student has committed
  /// to one. Text typed in the chat no longer reaches the grader of a quiz
  /// at all (#271); the check stays, so that nothing but a pick ever could.
  String? _keyForPick(String answer) {
    final picked = ref.read(activeMcqProvider)?.selected;
    return picked != null && picked == answer ? _mcqKey : null;
  }

  /// The key the grading call of the student's pick carried (#197), or
  /// `null` when nothing was picked or the question has no key: what a
  /// grader could have disputed (#198).
  String? _keyOfPick() {
    final picked = ref.read(activeMcqProvider)?.selected;
    return picked == null ? null : _keyForPick(picked);
  }

  /// The pick on the bank multiple-choice question in flight and the key's
  /// verdict on it (#186); `null` when the question in flight is not one
  /// from the bank, or nothing was picked (an answer typed in the chat).
  ({BankQuestion question, String picked, bool correct})? _bankMcqPick() {
    final question = _inFlightQuestion;
    if (!_inFlightFromBank || question == null || !question.isMultipleChoice) {
      return null;
    }
    final key = question.correctOption;
    final picked = ref.read(activeMcqProvider)?.selected;
    if (key == null || picked == null) return null;
    return (question: question, picked: picked, correct: picked == key);
  }

  /// Whether a grade of [quality] says what the answer key says: right is
  /// `correct`, anything else — `partial` included — is not.
  static bool _keyAgrees(AnswerQuality quality, {required bool keyCorrect}) =>
      (quality == AnswerQuality.correct) == keyCorrect;

  /// Grades the pick on the bank multiple-choice question in flight from
  /// its answer key when the bank holds the feedback on that pick (#186):
  /// no call at all. The text shown is the one the grader wrote the first
  /// time a student picked that option, in the colour it gave it; it must
  /// have been written for the key's verdict — a text that congratulates on
  /// a pick the key calls wrong is not shown next to a red verdict, and a
  /// text for a wrong pick must not be stale (#305). Returns
  /// whether it graded; on `false` a grading call fetches the text, once,
  /// and the bank keeps it for the next student.
  Future<bool> _gradeBankMcqByKey() async {
    final pick = _bankMcqPick();
    if (pick == null || state != TutorState.idle) return false;
    final stored = pick.question.feedbackFor(pick.picked);
    final text = stored?.text.trim() ?? '';
    final shown = stored?.quality;
    // A text for a wrong pick written before #305 gave only a nudge, not
    // the right option: the grading call writes it again, once.
    if (text.isEmpty ||
        stored!.isStale ||
        shown == null ||
        !_keyAgrees(shown, keyCorrect: pick.correct)) {
      return false;
    }

    state = TutorState.working;
    final selection = ref.read(goalSelectionProvider);
    _debug.beginTurn(
      requestType: ChatRequestType.mcqAnswer.name,
      currentExerciseTypeAtStart: _currentExerciseType,
      tutorStateAtStart: TutorState.idle.name,
      selectedRootGoalId: selection.selectedRoot?.id,
      selectedChildGoalId: selection.selectedChild?.id,
      preferredRootGoalId: selection.preferredRoot?.id,
      preferredChildGoalId: selection.preferredChild?.id,
      streamable: false,
      previousInputsMode: 'answerKey',
    );
    try {
      final plan = _inFlightPlan;
      // The pick and its feedback go on the history where a grading call
      // would have left them (#184), for the status report to read.
      _connector.addExchange(
        input: QuestionFormatter.mcqAnswer(
          pick.picked,
          correctOption: _keyForPick(pick.picked),
          targetLOs: plan?.targetLOs ?? const [],
          targetSubgoalId: plan?.targetSubgoalIdOr(
            selection.activeChildGoal?.id,
          ),
        ),
        response: McqFeedback(
          type: 'mcq_feedback',
          quality: shown,
          prompt: text,
        ),
      );
      _applyMcqFeedback(prompt: text, quality: shown);
      unawaited(ref.read(soundServiceProvider).askQuestion());
      _registerSessionTurn();
      _answerInFlight = TurnContentAnswer(picked: pick.picked);
      await _integrateGradedAnswer(
        overallQuality: pick.correct
            ? AnswerQuality.correct
            : AnswerQuality.wrong,
        loSignals: const [],
        transferLOs: const [],
        followUp: null,
        feedback: text,
      );
    } catch (e, stack) {
      debugPrint('TutorService: grading by the answer key failed: $e\n$stack');
      _debug.recordEvent('tutor.error', {'where': 'answer key', 'error': '$e'});
      _chat.addSystemNotice(_tutorFailed(describeFailure(e)));
      _inFlightPlan = null;
      _setInFlightQuestion(null);
      _followUpInFlight = null;
    } finally {
      _debug.endTurn();
      if (state == TutorState.working) state = TutorState.idle;
    }
    return true;
  }

  /// Counts the graded answer to [question] — served [fromBank], or just
  /// generated, which the bank then keeps only when the answer is correct
  /// (#215: `partial` is not) and only for a type it serves; for a
  /// multiple-choice pick, with the feedback the student got on it, and
  /// whether the grader said its answer key is wrong ([keyDisputed], #198);
  /// and whether the grader of an open answer called the question itself
  /// flawed ([questionFlawed], #374): then the bank no longer serves it,
  /// and a fresh one is not stored.
  void _bankAnswer(
    BankQuestion question, {
    required bool fromBank,
    required AnswerQuality quality,
    bool keyDisputed = false,
    bool questionFlawed = false,
  }) {
    final bank = ref.read(questionBankServiceProvider);
    final correct = quality == AnswerQuality.correct;
    final mcq = question.isMultipleChoice ? ref.read(activeMcqProvider) : null;
    if (fromBank) {
      unawaited(
        bank.recordAnswer(
          questionId: question.id,
          subgoalId: question.subgoalId,
          correct: correct,
          pickedOption: mcq?.selected,
          feedback: mcq?.feedback,
          quality: mcq?.feedbackQuality,
          keyDisputed: keyDisputed,
          questionFlawed: questionFlawed,
        ),
      );
      return;
    }
    if (!BankChoice.servedTypes.contains(question.questionType)) return;
    _debug.recordEvent('tutor.question_banked', {
      'questionId': question.id,
      'firstAnswerCorrect': correct,
      if (questionFlawed) 'questionFlawed': true,
    });
    unawaited(
      bank.recordFirstAnswer(
        question,
        correct: correct,
        pickedOption: mcq?.selected,
        feedback: mcq?.feedback,
        quality: mcq?.feedbackQuality,
        keyDisputed: keyDisputed,
        questionFlawed: questionFlawed,
      ),
    );
  }

  /// The model the next call goes to, as the connector resolves it — for a
  /// call that reported no usage. Only read, never started: the connector
  /// keeps both providers alive in the app, and a tutor without them (a
  /// test's) has nothing better to name than the default.
  String _configuredModel() {
    final override = ref.exists(modelPreferenceProvider)
        ? ref.read(modelPreferenceProvider)
        : null;
    if (override != null && override.isNotEmpty) return override;
    final configured = _globalConfig()?.model;
    if (configured != null && configured.isNotEmpty) return configured;
    return OpenaiConnector.defaultModel;
  }

  /// The school's `config/global`, when the app has it — read, never
  /// started, for the same reason as in [_configuredModel]: the app keeps
  /// the provider alive (the update gate watches it), a test's tutor has
  /// nothing better than the defaults.
  GlobalConfig? _globalConfig() => ref.exists(globalConfigServiceProvider)
      ? ref.read(globalConfigServiceProvider)
      : null;

  /// The pastes from outside the app that `PasteGuard` blocked since the
  /// last record (#334), taken off the ledger for this one. `null` —
  /// unknown, not 0 — while the school has the block switched off: then
  /// nothing was blocked, and nothing is known about pasting.
  BlockedPastes? _takeBlockedPastes() {
    final taken = ref.read(blockedPasteLedgerProvider).take();
    return externalPasteBlocked(_globalConfig()) ? taken : null;
  }

  void _setFollowUp({String? message, String? code}) {
    _nextMessage = message;
    _nextCode = code;
    state = TutorState.hasFollowUp;
  }
}

final tutorServiceProvider = NotifierProvider<TutorService, TutorState>(
  TutorService.new,
);

/// How many sessions have started (#286): one more each time
/// [TutorService.initializeSession] begins one — the app coming up, the
/// restart in the chat header, "Verder" and a subgoal picked back up in the
/// learning path. A practice view on screen asks for the first exercise of
/// the session then, as it does when it comes on screen; a practice view
/// that mounts after it asks on mounting.
final sessionStartsProvider = StateProvider<int>((_) => 0);

/// The clock a graded turn is stamped with (#235): when its question went up
/// (`askedAt`) and when its answer was graded — the record's `turnAt` and id,
/// and the moment the supervision registry is asked about. The wall clock.
///
/// A seam for the end-to-end flows: the time-bound secret badges are counted
/// from these stamps in local time (`badge_facts.dart`), so on the wall clock
/// the same graded answer earns "Night owl" and "Weekend warrior" as well on
/// a weekend night. A flow pins the clock to say when its turns happen.
final turnClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
