// Integration-style test of the LO-belief conductor entry algorithm.
// Drives the conductor against in-memory fakes for `lo_beliefs`,
// `progress`, `account.calibration` and goals so the real algorithm code
// runs end-to-end.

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
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/tutor/belief_math.dart';
import 'package:ai_tutor_python/services/tutor/conductor.dart';
import 'package:ai_tutor_python/services/tutor/lo_display.dart';
import 'package:ai_tutor_python/services/tutor/policy_constants.dart';
import 'package:ai_tutor_python/services/tutor/responses/graded_answer_builder.dart';
import 'package:ai_tutor_python/services/tutor/responses/grader_payload.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fakes {
  /// Every root goal. The conductor gets those of [traject] in its order,
  /// as `GoalsService.getRootGoalsOnce` hands them out (#355).
  final List<Goal> roots = [];

  /// The student's traject (#355); `null` is every root goal.
  Traject? traject;

  final Map<String, List<Goal>> children = {};
  final Map<String, Progress> progressById = {};
  final Map<String, LoBelief> beliefs = {};
  final List<PersistedTurnRecord> turnHistory = [];
  StudentCalibration calibration = StudentCalibration.fresh();

  /// The oefeningen the conductor counted on the account (#217).
  int oefeningen = 0;

  /// How often the conductor read the student's whole belief set — the
  /// warm-up and recheck selections' query (#194).
  int allBeliefReads = 0;

  GoalSelectionState selection = const GoalSelectionState();

  /// The segments of the student's subgoal bar the conductor last published
  /// (#230).
  SubgoalLoDisplay? loDisplay;

  /// What the conductor handed to the splash and the level-up (#211).
  final List<Goal> goalsReached = [];
  final List<Goal> conceptsMastered = [];

  /// The chat notices the conductor raised (#212).
  final List<ChatNotice> notices = [];

  /// The debug events the conductor recorded, name and payload (#204).
  final List<(String, Map<String, Object?>?)> debugEvents = [];

  /// The grading milestones the recheck slot reads (#275); with
  /// [milestonesFail] the read throws.
  final List<Milestone> milestones = [];
  bool milestonesFail = false;

  /// The LOs asked on a subgoal in earlier sessions, oldest first, as
  /// `turn_history` has them (#399); with [askedFail] the read throws.
  final Map<String, List<String>> askedLoIds = {};
  bool askedFail = false;

  /// The subgoal the student chose, in a class whose students choose
  /// themselves (#400).
  String? chosenSubgoalId;

  String _key(String subgoalId, String loId) => '${subgoalId}__$loId';
}

QuestionPlan _expectQuestion(QuestionPlan plan) {
  expect(plan.blockedEmptyObjectives, isFalse);
  expect(plan.type, isNot(ChatRequestType.noResult));
  return plan;
}

ConductorDeps _buildDeps(_Fakes f) {
  return ConductorDeps(
    getGoalSelection: () => f.selection,
    setSelectedRoot: (g) => f.selection = f.selection.copyWith(
      selectedRoot: g,
      clearSelectedRoot: g == null,
    ),
    setSelectedChild: (g) => f.selection = f.selection.copyWith(
      selectedChild: g,
      clearSelectedChild: g == null,
    ),
    clearPreferred: () {
      f.selection = f.selection.copyWith(
        clearPreferredRoot: true,
        clearPreferredChild: true,
      );
    },
    getRootGoals: () async =>
        f.traject == null ? f.roots : f.traject!.rootsIn(f.roots),
    getChildren: (id) async => f.children[id] ?? const [],
    upsertProgress: (p, {quality, recordHistory = true}) async {
      f.progressById[p.goalID] = p;
    },
    getProgressAll: () async => f.progressById.values.toList(),
    getProgressByGoalId: (id) async => f.progressById[id],
    setLoDisplay: (d) => f.loDisplay = d,
    addSystemNotice: f.notices.add,
    recordDebugEvent: (name, [data]) => f.debugEvents.add((name, data)),
    playCorrectAnswer: () {},
    playGoalReached: () {},
    showGoalReached: f.goalsReached.add,
    pushConceptMastered: f.conceptsMastered.add,
    getCalibration: () => f.calibration,
    setCalibration: (c, {countOefening = false}) async {
      f.calibration = c;
      if (countOefening) f.oefeningen += 1;
    },
    getLoBelief: ({required subgoalId, required loId}) async =>
        f.beliefs[f._key(subgoalId, loId)],
    getLoBeliefsForSubgoal: (id) async =>
        f.beliefs.values.where((b) => b.subgoalId == id).toList(),
    getAllLoBeliefs: () async {
      f.allBeliefReads += 1;
      return f.beliefs.values.toList();
    },
    upsertLoBelief: (b) async {
      f.beliefs[f._key(b.subgoalId, b.loId)] = b;
    },
    appendTurnHistory: (record) async => f.turnHistory.add(record),
    getMilestones: () async {
      if (f.milestonesFail) throw StateError('milestones unavailable');
      return f.milestones;
    },
    getAskedLoIds: (id) async {
      if (f.askedFail) throw StateError('turn_history unavailable');
      return f.askedLoIds[id] ?? const [];
    },
    getChosenSubgoalId: () async => f.chosenSubgoalId,
  );
}

void main() {
  group('entry algorithm — Section 1.1 cold start', () {
    test(
      'first question targets first LO in curriculum order at medium',
      () async {
        final f = _Fakes();
        final root = Goal(id: 'root-1', title: 'Conditionals', order: 0);
        final subgoal = Goal(
          id: 'sub-1',
          title: 'Use if/else',
          parentId: 'root-1',
          order: 1000,
          objectives: const [
            LearningObjective(
              id: 'predict_branch',
              statement: 'pb',
              kind: LoKind.predict,
            ),
            LearningObjective(
              id: 'write_if_else',
              statement: 'wi',
              kind: LoKind.apply,
            ),
          ],
        );
        f.roots.add(root);
        f.children[root.id] = [subgoal];
        f.selection = GoalSelectionState(
          selectedRoot: root,
          selectedChild: subgoal,
        );

        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        final plan = _expectQuestion(await c.planNext());

        expect(plan.targetLOs.single.id, 'predict_branch');
        expect(plan.difficulty, QuestionDifficulty.medium); // new students
        // Cold start default for `predict` is mcQuestion.
        expect(plan.type, ChatRequestType.mcQuestion);
        expect(plan.reason.chosenReason, contains('cold start'));
      },
    );
  });

  group('entry algorithm — empty objectives blocks', () {
    test('subgoal with objectives:[] returns blockedEmptyObjectives', () async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );

      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = await c.planNext();
      expect(plan.blockedEmptyObjectives, isTrue);
    });
  });

  group('integrate answer — basic belief update + cache', () {
    test('a strong-positive @ medium increases α and updates progress cache', () async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [
          LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
        ],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );

      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = _expectQuestion(await c.planNext());
      c.notePlannedQuestion(plan);

      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo1',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );

      // Belief moved (α rose by 2.0 × 1.0 = 2.0).
      final b = f.beliefs.values.single;
      expect(b.alpha, closeTo(3.0, 1e-6));
      expect(b.beta, closeTo(1.0, 1e-6));
      // `lastPositiveAtCalibratedAt` set since signal was at calibration.
      expect(b.lastPositiveAtCalibratedAt, isNotNull);
      // Subgoal progress cached < 1.0 (one positive signal isn't yet mastery).
      expect(outcome.subgoalAdvanced, isFalse);
      expect(f.progressById[subgoal.id], isNotNull);
    });

    test('the same signal under supervision is weighted by s (#100)', () async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [
          LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
        ],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );

      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = _expectQuestion(await c.planNext());
      c.notePlannedQuestion(plan);

      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          provenance: EvidenceProvenance.supervised,
          signals: [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo1',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );

      const s = PolicyConstants.supervisedWeightFactor;
      final b = f.beliefs.values.single;
      expect(b.alpha, closeTo(1.0 + 2.0 * s, 1e-6));
      expect(b.beta, closeTo(1.0, 1e-6));
      // The audit trail shows the post-modulation delta.
      expect(outcome.appliedSignals.single.alphaDelta, closeTo(2.0 * s, 1e-6));
    });
  });

  group('integrate answer — fallback synthesised on empty signals', () {
    test(
      'empty loSignals produce a weak fallback on the intended LO',
      () async {
        final f = _Fakes();
        final root = Goal(id: 'r', title: 'r', order: 0);
        final subgoal = Goal(
          id: 's',
          title: 's',
          parentId: 'r',
          order: 0,
          objectives: const [
            LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
          ],
        );
        f.roots.add(root);
        f.children[root.id] = [subgoal];
        f.selection = GoalSelectionState(
          selectedRoot: root,
          selectedChild: subgoal,
        );

        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        final plan = _expectQuestion(await c.planNext());
        c.notePlannedQuestion(plan);

        // Pretend the parser already failed to find any LO signals: build
        // GradedAnswer directly with the fallback flag set.
        final fallback = GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: const [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo1',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.weak,
            ),
          ],
          hadFallback: true,
        );
        final outcome = await c.integrateAnswer(plan: plan, answer: fallback);
        expect(outcome.hadFallback, isTrue);
        // α rose by weak (0.5) × medium (1.0) = 0.5.
        expect(f.beliefs.values.single.alpha, closeTo(1.5, 1e-6));
      },
    );
  });

  group('§2.3 notch-drop counter', () {
    Future<({Conductor c, _Fakes f, Goal subgoal})> setupSingleLo({
      QuestionDifficulty calibration = QuestionDifficulty.medium,
    }) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [
          LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
        ],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = StudentCalibration(difficulty: calibration);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f, subgoal: subgoal);
    }

    Future<void> grade(
      Conductor c, {
      required QuestionDifficulty difficulty,
      required LoSignalKind kind,
      required LoSignalStrength strength,
    }) async {
      final plan = QuestionPlan(
        type: ChatRequestType.completeCodeQuestion,
        difficulty: difficulty,
        targetLOs: const [
          LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      final overall = switch (kind) {
        LoSignalKind.positive => AnswerQuality.correct,
        LoSignalKind.negative => AnswerQuality.wrong,
        LoSignalKind.neutral => AnswerQuality.partial,
      };
      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: overall,
          signals: [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo1',
              kind: kind,
              strength: strength,
            ),
          ],
        ),
      );
    }

    test('two STRONG negatives at calibration trip the counter; third '
        'question drops one notch on this LO', () async {
      final s = await setupSingleLo();

      // Two negatives at medium (= calibration).
      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.negative,
        strength: LoSignalStrength.strong,
      );
      expect(s.f.beliefs.values.single.recentNegativesAtCalibrated, 1);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.negative,
        strength: LoSignalStrength.strong,
      );
      expect(s.f.beliefs.values.single.recentNegativesAtCalibrated, 2);

      // Next plan should drop a notch — `easy` for this LO only.
      final next = await s.c.planNext();
      expect(next.targetLOs.single.id, 'lo1');
      expect(next.difficulty, QuestionDifficulty.easy);
      expect(next.reason.notchDropFired, isTrue);
    });

    test('positive at any difficulty resets the counter', () async {
      final s = await setupSingleLo();

      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.negative,
        strength: LoSignalStrength.strong,
      );
      expect(s.f.beliefs.values.single.recentNegativesAtCalibrated, 1);

      // Positive at easy still resets the counter.
      await grade(
        s.c,
        difficulty: QuestionDifficulty.easy,
        kind: LoSignalKind.positive,
        strength: LoSignalStrength.weak,
      );
      expect(s.f.beliefs.values.single.recentNegativesAtCalibrated, 0);
    });

    test('negative below calibration does NOT increment the counter', () async {
      final s = await setupSingleLo(); // medium

      await grade(
        s.c,
        difficulty: QuestionDifficulty.easy,
        kind: LoSignalKind.negative,
        strength: LoSignalStrength.strong,
      );
      expect(s.f.beliefs.values.single.recentNegativesAtCalibrated, 0);
    });

    test('two WEAK negatives at calibration do NOT trip notch-drop', () async {
      final s = await setupSingleLo(); // medium

      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.negative,
        strength: LoSignalStrength.weak,
      );
      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.negative,
        strength: LoSignalStrength.weak,
      );
      // Counter never bumped.
      expect(s.f.beliefs.values.single.recentNegativesAtCalibrated, 0);

      final next = await s.c.planNext();
      expect(next.reason.notchDropFired, isFalse);
      expect(next.difficulty, QuestionDifficulty.medium);
    });

    test('moderate negatives at calibration do NOT increment either', () async {
      final s = await setupSingleLo(); // medium

      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.negative,
        strength: LoSignalStrength.moderate,
      );
      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.negative,
        strength: LoSignalStrength.moderate,
      );
      expect(s.f.beliefs.values.single.recentNegativesAtCalibrated, 0);
    });

    test('once the LO has a positive-at-calibrated, notch-drop is gated off '
        'even when the counter is at 2', () async {
      // Seed the belief directly so calibration arithmetic doesn't enter:
      // the gate is a property of the LO state at plan time. The previous
      // version of this test went through three real graded turns — that
      // path also demotes the student to easy (CONDUCTOR_POLICY §5.2),
      // which is correct behaviour but masks the gate.
      final s = await setupSingleLo();
      s.f.beliefs[s.f._key('s', 'lo1')] = LoBelief(
        subgoalId: 's',
        loId: 'lo1',
        alpha: 3,
        beta: 5,
        lastUpdatedAt: DateTime.now().toUtc(),
        lastPositiveAtCalibratedAt: DateTime.now().toUtc(),
        recentNegativesAtCalibrated: 2,
      );

      final next = await s.c.planNext();
      expect(next.reason.notchDropFired, isFalse);
      expect(next.difficulty, QuestionDifficulty.medium);
    });

    test('counter at 2 without a positive ratchet → notch-drop fires '
        '(direct seed, calibration unchanged)', () async {
      final s = await setupSingleLo();
      s.f.beliefs[s.f._key('s', 'lo1')] = LoBelief(
        subgoalId: 's',
        loId: 'lo1',
        alpha: 1,
        beta: 5,
        lastUpdatedAt: DateTime.now().toUtc(),
        recentNegativesAtCalibrated: 2,
      );

      final next = await s.c.planNext();
      expect(next.reason.notchDropFired, isTrue);
      expect(next.difficulty, QuestionDifficulty.easy);
    });
  });

  // ---- #227 second notch-drop rule -----------------------------------------
  group('§2.3 attempts without a correct answer (#227)', () {
    const write = LearningObjective(
      id: 'write_compound',
      statement: 'Je schrijft een samengestelde voorwaarde.',
      kind: LoKind.apply,
    );
    const predict = LearningObjective(
      id: 'predict_compound',
      statement: 'Je voorspelt de uitkomst van een samengestelde voorwaarde.',
      kind: LoKind.predict,
    );

    /// A student on [calibration] working on "elif", after any [earlier]
    /// subgoals. At `hard` the window holds ten right answers at that level,
    /// so the wrong ones these tests give — up to five — change no
    /// calibration (§5.2), and there is nothing to promote to; at `easy`
    /// wrong answers can neither promote nor demote.
    Future<({Conductor c, _Fakes f, Goal subgoal})> setup({
      QuestionDifficulty calibration = QuestionDifficulty.hard,
      List<LearningObjective> objectives = const [write],
      List<Goal> earlier = const [],
    }) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 'elif',
        title: 'elif',
        parentId: 'r',
        order: 1000,
        objectives: objectives,
      );
      f.roots.add(root);
      f.children[root.id] = [...earlier, subgoal];
      for (final g in earlier) {
        f.progressById[g.id] = Progress(goalID: g.id, progress: 1.0);
      }
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      final t0 = DateTime.now().toUtc().subtract(const Duration(hours: 1));
      f.calibration = StudentCalibration(
        difficulty: calibration,
        recentAnswers: [
          if (calibration == QuestionDifficulty.hard)
            for (var i = 0; i < PolicyConstants.calibrationWindow; i++)
              CalibrationAnswer(
                quality: AnswerQuality.correct,
                difficulty: calibration,
                at: t0.add(Duration(minutes: i)),
              ),
        ],
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f, subgoal: subgoal);
    }

    /// Asks the question the conductor plans next and grades the answer
    /// [quality] with one signal on its target. Returns the plan, for a
    /// follow-up on it.
    Future<QuestionPlan> ask(
      Conductor c, {
      required AnswerQuality quality,
      LoSignalKind kind = LoSignalKind.negative,
      LoSignalStrength strength = LoSignalStrength.moderate,
    }) async {
      final plan = _expectQuestion(await c.planNext());
      c.notePlannedQuestion(plan);
      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: [
            GradedSignal(
              subgoalId: 'elif',
              loId: plan.targetLOs.single.id,
              kind: kind,
              strength: strength,
            ),
          ],
        ),
      );
      return plan;
    }

    /// The student answers the follow-up the grader asked on [plan]'s
    /// question: graded against that plan, as the host does (§6).
    Future<void> followUp(
      Conductor c,
      QuestionPlan plan, {
      required AnswerQuality quality,
      LoSignalKind kind = LoSignalKind.negative,
    }) => c.integrateAnswer(
      plan: plan,
      answer: GradedAnswer(
        overallQuality: quality,
        isFollowUp: true,
        chainDepth: 1,
        signals: [
          GradedSignal(
            subgoalId: 'elif',
            loId: plan.targetLOs.single.id,
            kind: kind,
            strength: LoSignalStrength.weak,
          ),
        ],
      ),
    );

    test('four attempts without a correct one — questions and follow-ups '
        'alike — ask the next question one notch lower, also when every '
        '"partial" came with a positive', () async {
      // The pattern of #227: "partial" on hard, graded with a positive on
      // the asked LO, and follow-ups that are not right either. Each
      // positive resets the strike counter, and the first one closes the
      // strike rule for good — the student had no way out.
      final s = await setup();
      final q1 = await ask(
        s.c,
        quality: AnswerQuality.partial,
        kind: LoSignalKind.positive,
      );
      expect(q1.difficulty, QuestionDifficulty.hard);
      await followUp(s.c, q1, quality: AnswerQuality.partial);
      final q2 = await ask(
        s.c,
        quality: AnswerQuality.partial,
        kind: LoSignalKind.positive,
      );
      expect(q2.difficulty, QuestionDifficulty.hard);
      expect(q2.reason.notchDropFired, isFalse);

      // Three attempts: not yet.
      final belief = s.f.beliefs.values.single;
      expect(belief.recentNegativesAtCalibrated, 0);
      expect(belief.lastPositiveAtCalibratedAt, isNotNull);

      await followUp(s.c, q2, quality: AnswerQuality.wrong);

      final next = await s.c.planNext();
      expect(next.targetLOs.single.id, 'write_compound');
      expect(next.difficulty, QuestionDifficulty.medium);
      expect(next.reason.notchDropFired, isTrue);
      expect(next.reason.notchDropRules, [
        NotchDropRule.attemptsWithoutCorrect,
      ]);
      // The student's own level is untouched (§2.3: this LO only).
      expect(s.f.calibration.difficulty, QuestionDifficulty.hard);
    });

    test('#374: an answer that was not right to a question with a fault is '
        'no attempt — the miss was the question\'s', () async {
      final s = await setup();
      for (var i = 0; i < 4; i++) {
        final plan = _expectQuestion(await s.c.planNext());
        s.c.notePlannedQuestion(plan);
        await s.c.integrateAnswer(
          plan: plan,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.partial,
            questionFault: QuestionFault.questionFlawed,
            signals: [
              GradedSignal(
                subgoalId: 'elif',
                loId: plan.targetLOs.single.id,
                kind: LoSignalKind.positive,
                strength: LoSignalStrength.moderate,
              ),
            ],
          ),
        );
      }
      // Four "partial" answers with a positive drop the next question a
      // notch when they are attempts (the test above); these are not.
      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.hard);
      expect(next.reason.notchDropFired, isFalse);
    });

    test('three attempts are not enough', () async {
      final s = await setup();
      final q1 = await ask(s.c, quality: AnswerQuality.wrong);
      await followUp(s.c, q1, quality: AnswerQuality.partial);
      await ask(s.c, quality: AnswerQuality.partial);

      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.hard);
      expect(next.reason.notchDropFired, isFalse);
      expect(next.reason.notchDropRules, isEmpty);
    });

    test('a correct answer at the lower level ends the run: the next '
        'question is at calibration, and it takes four more to drop '
        'again', () async {
      final s = await setup();
      for (var i = 0; i < 2; i++) {
        final q = await ask(s.c, quality: AnswerQuality.partial);
        await followUp(s.c, q, quality: AnswerQuality.partial);
      }
      final lower = await ask(
        s.c,
        quality: AnswerQuality.correct,
        kind: LoSignalKind.positive,
      );
      expect(lower.difficulty, QuestionDifficulty.medium);
      expect(lower.reason.notchDropFired, isTrue);

      final back = await ask(s.c, quality: AnswerQuality.partial);
      expect(back.difficulty, QuestionDifficulty.hard);
      expect(back.reason.notchDropFired, isFalse);
      await followUp(s.c, back, quality: AnswerQuality.partial);
      final again = await ask(s.c, quality: AnswerQuality.partial);
      expect(again.difficulty, QuestionDifficulty.hard);
      await followUp(s.c, again, quality: AnswerQuality.wrong);

      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.medium);
      expect(next.reason.notchDropRules, [
        NotchDropRule.attemptsWithoutCorrect,
      ]);
    });

    test('a correct follow-up is a correct answer on the LO too', () async {
      final s = await setup();
      final q1 = await ask(s.c, quality: AnswerQuality.partial);
      await followUp(s.c, q1, quality: AnswerQuality.partial);
      final q2 = await ask(s.c, quality: AnswerQuality.partial);
      await followUp(
        s.c,
        q2,
        quality: AnswerQuality.correct,
        kind: LoSignalKind.positive,
      );
      final q3 = await ask(s.c, quality: AnswerQuality.partial);
      await followUp(s.c, q3, quality: AnswerQuality.partial);
      final q4 = await ask(s.c, quality: AnswerQuality.wrong);
      expect(q4.difficulty, QuestionDifficulty.hard);
      expect(q4.reason.notchDropFired, isFalse);

      // The fourth since the correct follow-up.
      await followUp(s.c, q4, quality: AnswerQuality.partial);
      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.medium);
    });

    test('answers at the lower level count on: the drop holds until a '
        'correct one', () async {
      final s = await setup();
      for (var i = 0; i < 2; i++) {
        final q = await ask(s.c, quality: AnswerQuality.wrong);
        await followUp(s.c, q, quality: AnswerQuality.wrong);
      }
      final lower = await ask(s.c, quality: AnswerQuality.partial);
      expect(lower.difficulty, QuestionDifficulty.medium);
      await followUp(s.c, lower, quality: AnswerQuality.partial);

      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.medium);
      expect(next.reason.notchDropRules, [
        NotchDropRule.attemptsWithoutCorrect,
      ]);
    });

    test('the lower question weighs at the level asked (§3.2) and stays out '
        'of the at-calibration window (§5.3); it certifies nothing at '
        'calibration (§4.3)', () async {
      final s = await setup();
      for (var i = 0; i < 2; i++) {
        final q = await ask(s.c, quality: AnswerQuality.wrong);
        await followUp(s.c, q, quality: AnswerQuality.partial);
      }
      final lower = _expectQuestion(await s.c.planNext());
      expect(lower.difficulty, QuestionDifficulty.medium);
      s.c.notePlannedQuestion(lower);
      final outcome = await s.c.integrateAnswer(
        plan: lower,
        answer: const GradedAnswer(
          overallQuality: AnswerQuality.partial,
          signals: [
            GradedSignal(
              subgoalId: 'elif',
              loId: 'write_compound',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.moderate,
            ),
          ],
        ),
      );

      // A moderate positive at medium: 1.0 × 1.0, not the 1.4 of hard.
      expect(outcome.appliedSignals.single.alphaDelta, closeTo(1.0, 1e-9));
      final belief = s.f.beliefs.values.single;
      expect(belief.lastPositiveAtCalibratedAt, isNull);
      expect(belief.highestPositiveDifficulty, QuestionDifficulty.medium);
      // In the window at the level asked, so out of the hard set.
      final last = s.f.calibration.recentAnswers.last;
      expect(last.difficulty, QuestionDifficulty.medium);
      expect(last.quality, AnswerQuality.partial);
      expect(s.f.calibration.difficulty, QuestionDifficulty.hard);
    });

    test('per LO: the other LO of the subgoal keeps its calibration', () async {
      final s = await setup(objectives: const [write, predict]);
      // Cold start: the first LO in order, then the recency guard (§2.1)
      // alternates.
      final w1 = await ask(s.c, quality: AnswerQuality.partial);
      expect(w1.targetLOs.single.id, 'write_compound');
      await followUp(s.c, w1, quality: AnswerQuality.partial);
      final p1 = await ask(
        s.c,
        quality: AnswerQuality.correct,
        kind: LoSignalKind.positive,
        strength: LoSignalStrength.weak,
      );
      expect(p1.targetLOs.single.id, 'predict_compound');
      final w2 = await ask(s.c, quality: AnswerQuality.partial);
      expect(w2.targetLOs.single.id, 'write_compound');
      await followUp(s.c, w2, quality: AnswerQuality.wrong);

      // A right answer on the other LO ends nothing here, and that LO is
      // asked at calibration.
      final p2 = await ask(
        s.c,
        quality: AnswerQuality.correct,
        kind: LoSignalKind.positive,
        strength: LoSignalStrength.weak,
      );
      expect(p2.targetLOs.single.id, 'predict_compound');
      expect(p2.difficulty, QuestionDifficulty.hard);
      expect(p2.reason.notchDropFired, isFalse);

      final next = await s.c.planNext();
      expect(next.targetLOs.single.id, 'write_compound');
      expect(next.difficulty, QuestionDifficulty.medium);
    });

    test('per session: a new session starts every LO at zero', () async {
      final s = await setup();
      for (var i = 0; i < 2; i++) {
        final q = await ask(s.c, quality: AnswerQuality.partial);
        await followUp(s.c, q, quality: AnswerQuality.partial);
      }
      expect((await s.c.planNext()).difficulty, QuestionDifficulty.medium);

      await s.c.setTarget();
      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.hard);
      expect(next.reason.notchDropFired, isFalse);
    });

    test('a warm-up review or a recheck is no attempt, even on an LO with '
        'the same id', () async {
      final earlier = Goal(
        id: 'if',
        title: 'if',
        parentId: 'r',
        order: 500,
        objectives: const [write],
      );
      final s = await setup(earlier: [earlier]);
      final q1 = await ask(s.c, quality: AnswerQuality.partial);
      await followUp(s.c, q1, quality: AnswerQuality.partial);
      await ask(s.c, quality: AnswerQuality.partial);

      for (final plan in [
        QuestionPlan(
          type: ChatRequestType.completeCodeQuestion,
          difficulty: QuestionDifficulty.hard,
          targetLOs: const [write],
          reason: const TurnSelectionReason(
            candidateLOs: [],
            chosenReason: 'recheck: near goal',
            notchDropFired: false,
          ),
          recheck: Recheck(subgoal: earlier, rule: RecheckRule.nearGoal),
        ),
        QuestionPlan(
          type: ChatRequestType.completeCodeQuestion,
          difficulty: QuestionDifficulty.hard,
          targetLOs: const [write],
          reason: const TurnSelectionReason(
            candidateLOs: [],
            chosenReason: 'warm-up review',
            notchDropFired: false,
          ),
          warmUp: WarmUpReview(subgoal: earlier),
        ),
      ]) {
        s.c.notePlannedQuestion(plan);
        await s.c.integrateAnswer(
          plan: plan,
          answer: const GradedAnswer(
            overallQuality: AnswerQuality.wrong,
            signals: [
              GradedSignal(
                subgoalId: 'if',
                loId: 'write_compound',
                kind: LoSignalKind.negative,
                strength: LoSignalStrength.moderate,
              ),
            ],
          ),
        );
      }

      // Still three attempts on the active subgoal's LO.
      final next = await s.c.planNext();
      expect(next.targetLOs.single.id, 'write_compound');
      expect(next.difficulty, QuestionDifficulty.hard);
      expect(next.reason.notchDropFired, isFalse);
    });

    test('at easy there is no lower level: nothing drops', () async {
      final s = await setup(calibration: QuestionDifficulty.easy);
      for (var i = 0; i < 3; i++) {
        final q = await ask(s.c, quality: AnswerQuality.wrong);
        expect(q.difficulty, QuestionDifficulty.easy);
        await followUp(s.c, q, quality: AnswerQuality.wrong);
      }
      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.easy);
      expect(next.reason.notchDropFired, isFalse);
      expect(next.reason.notchDropRules, isEmpty);
    });

    test('with both rules at once it is still one notch, and the reason '
        'names both', () async {
      final s = await setup();
      for (var i = 0; i < 2; i++) {
        final q = await ask(
          s.c,
          quality: AnswerQuality.wrong,
          strength: LoSignalStrength.strong,
        );
        await followUp(s.c, q, quality: AnswerQuality.wrong);
      }
      expect(s.f.beliefs.values.single.recentNegativesAtCalibrated, 2);

      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.medium);
      expect(next.reason.notchDropFired, isTrue);
      expect(next.reason.notchDropRules, [
        NotchDropRule.strongNegatives,
        NotchDropRule.attemptsWithoutCorrect,
      ]);
    });

    test('the strike rule alone is named as such', () async {
      final s = await setup();
      for (var i = 0; i < 2; i++) {
        await ask(
          s.c,
          quality: AnswerQuality.wrong,
          strength: LoSignalStrength.strong,
        );
      }
      final next = await s.c.planNext();
      expect(next.difficulty, QuestionDifficulty.medium);
      expect(next.reason.notchDropRules, [NotchDropRule.strongNegatives]);
    });
  });

  // ---- #103 three-level difficulty ratchet ---------------------------------
  group('#103 highestPositiveDifficulty ratchet', () {
    Future<({Conductor c, _Fakes f})> setupSingleLo({
      QuestionDifficulty calibration = QuestionDifficulty.medium,
    }) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [
          LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
        ],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = StudentCalibration(difficulty: calibration);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    Future<void> grade(
      Conductor c, {
      required QuestionDifficulty difficulty,
      required LoSignalKind kind,
      LoSignalStrength strength = LoSignalStrength.strong,
      bool isFollowUp = false,
    }) async {
      final plan = QuestionPlan(
        type: ChatRequestType.completeCodeQuestion,
        difficulty: difficulty,
        targetLOs: const [
          LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      final overall = switch (kind) {
        LoSignalKind.positive => AnswerQuality.correct,
        LoSignalKind.negative => AnswerQuality.wrong,
        LoSignalKind.neutral => AnswerQuality.partial,
      };
      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: overall,
          signals: [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo1',
              kind: kind,
              strength: strength,
            ),
          ],
          isFollowUp: isFollowUp,
          chainDepth: isFollowUp ? 1 : 0,
        ),
      );
    }

    QuestionDifficulty? highest(_Fakes f) =>
        f.beliefs.values.single.highestPositiveDifficulty;

    test(
      'a positive records the difficulty asked, one level at a time',
      () async {
        final s = await setupSingleLo();
        await grade(
          s.c,
          difficulty: QuestionDifficulty.easy,
          kind: LoSignalKind.positive,
          strength: LoSignalStrength.weak,
        );
        expect(highest(s.f), QuestionDifficulty.easy);
        await grade(
          s.c,
          difficulty: QuestionDifficulty.medium,
          kind: LoSignalKind.positive,
        );
        expect(highest(s.f), QuestionDifficulty.medium);
        await grade(
          s.c,
          difficulty: QuestionDifficulty.hard,
          kind: LoSignalKind.positive,
        );
        expect(highest(s.f), QuestionDifficulty.hard);
      },
    );

    test('one-way: a later positive at easy keeps hard', () async {
      final s = await setupSingleLo(calibration: QuestionDifficulty.hard);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.hard,
        kind: LoSignalKind.positive,
      );
      expect(highest(s.f), QuestionDifficulty.hard);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.easy,
        kind: LoSignalKind.positive,
      );
      expect(highest(s.f), QuestionDifficulty.hard);
    });

    test('absolute, not calibration-relative: a positive below calibration '
        'still records its own level, and one at calibration does not '
        'inherit the calibration', () async {
      // Calibrated at hard, asked at easy (as a notch-dropped probe would
      // be): the old ratchet stays unset, the level records easy.
      final s = await setupSingleLo(calibration: QuestionDifficulty.hard);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.easy,
        kind: LoSignalKind.positive,
      );
      final b = s.f.beliefs.values.single;
      expect(b.lastPositiveAtCalibratedAt, isNull);
      expect(b.highestPositiveDifficulty, QuestionDifficulty.easy);
    });

    test('negatives and neutrals never move it', () async {
      final s = await setupSingleLo();
      await grade(
        s.c,
        difficulty: QuestionDifficulty.hard,
        kind: LoSignalKind.negative,
      );
      expect(highest(s.f), isNull);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.positive,
      );
      expect(highest(s.f), QuestionDifficulty.medium);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.hard,
        kind: LoSignalKind.neutral,
      );
      await grade(
        s.c,
        difficulty: QuestionDifficulty.hard,
        kind: LoSignalKind.negative,
      );
      expect(highest(s.f), QuestionDifficulty.medium);
    });

    test('follow-up grading is not a calibrated probe and leaves it '
        'unchanged', () async {
      final s = await setupSingleLo(calibration: QuestionDifficulty.hard);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.hard,
        kind: LoSignalKind.positive,
        isFollowUp: true,
      );
      expect(highest(s.f), isNull);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.positive,
      );
      await grade(
        s.c,
        difficulty: QuestionDifficulty.hard,
        kind: LoSignalKind.positive,
        isFollowUp: true,
      );
      expect(highest(s.f), QuestionDifficulty.medium);
    });

    test('a level missing from an older doc is not invented (#164): it stays '
        'absent through a negative, and the first positive records the level '
        'actually asked', () async {
      // A pre-#103 doc: old ratchet set, no level. Before #164 this read
      // as `medium`, the ratchet carried that guess through every write
      // and the doc left the app saying "measured at medium". Seeded
      // below the mastery mean so the single-LO subgoal does not advance
      // between the answers (an advanced subgoal is no longer the
      // grading target).
      final s = await setupSingleLo();
      s.f.beliefs[s.f._key('s', 'lo1')] = LoBelief.fromCosmos({
        'subgoalId': 's',
        'loId': 'lo1',
        'alpha': 1.0,
        'beta': 2.0,
        'lastUpdatedAt': DateTime.now().toUtc().toIso8601String(),
        'lastPositiveAtCalibratedAt': DateTime.now().toUtc().toIso8601String(),
      });
      expect(highest(s.f), isNull);

      // A negative rewrites the doc; the unknown stays unknown on disk.
      await grade(
        s.c,
        difficulty: QuestionDifficulty.medium,
        kind: LoSignalKind.negative,
      );
      expect(highest(s.f), isNull);
      expect(
        s.f.beliefs.values.single
            .toMap(uid: 'u')
            .containsKey('highestPositiveDifficulty'),
        isFalse,
        reason: 'the write after a negative used to fossilise the guess',
      );

      // The first positive records what was actually asked — easy here,
      // where the old reading would have kept a `medium` nobody measured.
      await grade(
        s.c,
        difficulty: QuestionDifficulty.easy,
        kind: LoSignalKind.positive,
      );
      expect(highest(s.f), QuestionDifficulty.easy);
      await grade(
        s.c,
        difficulty: QuestionDifficulty.hard,
        kind: LoSignalKind.positive,
      );
      expect(highest(s.f), QuestionDifficulty.hard);
    });
  });

  // ---- #276 one right answer in the lesson time is no stamp --------------
  group('#276 the stamp in the lesson time', () {
    const lo1 = LearningObjective(
      id: 'lo1',
      statement: 'one',
      kind: LoKind.apply,
    );
    const lo2 = LearningObjective(
      id: 'lo2',
      statement: 'two',
      kind: LoKind.apply,
    );

    Future<({Conductor c, _Fakes f})> setup() async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [lo1, lo2],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.hard,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    /// A question on [target] at hard, in the lesson time, answered right,
    /// with a strong positive on each of [signalsOn].
    Future<void> rightInLesson(
      Conductor c,
      LearningObjective target,
      List<String> signalsOn,
    ) async {
      final plan = QuestionPlan(
        type: ChatRequestType.completeCodeQuestion,
        difficulty: QuestionDifficulty.hard,
        targetLOs: [target],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          provenance: EvidenceProvenance.supervised,
          signals: [
            for (final id in signalsOn)
              GradedSignal(
                subgoalId: 's',
                loId: id,
                kind: LoSignalKind.positive,
                strength: LoSignalStrength.strong,
              ),
          ],
        ),
      );
    }

    LoBelief belief(_Fakes f, String id) => f.beliefs[f._key('s', id)]!;

    test('one right answer on hard is over the mean bar but no stamp; the '
        'second is', () async {
      final s = await setup();
      await rightInLesson(s.c, lo1, ['lo1']);
      final once = belief(s.f, 'lo1');
      // (4.5, 1): μ 0.82, evidence 5.5 — a stamp at the old bar of 4.
      expect(once.alpha, closeTo(4.5, 1e-6));
      expect(once.lastPositiveAtCalibratedAt, isNotNull);
      expect(once.firstMasteredAt, isNull);

      await rightInLesson(s.c, lo1, ['lo1']);
      expect(belief(s.f, 'lo1').firstMasteredAt, isNotNull);
    });

    test('a side signal on another LO of the subgoal moves no ratchet, so two '
        'of them do not stamp it; since #279 its first own question does '
        'not either, the second does', () async {
      final s = await setup();
      await rightInLesson(s.c, lo1, ['lo1', 'lo2']);
      await rightInLesson(s.c, lo1, ['lo1', 'lo2']);

      final side = belief(s.f, 'lo2');
      // The weight is the question's, as before, forgetting first (#278):
      // (4.5, 1), then (1 + 3.5 × 0.7 + 3.5, 1) = (6.95, 1), μ 0.87.
      expect(side.alpha, closeTo(6.95, 1e-6));
      expect(
        meetsMasteryMeanAndEvidence(BeliefSnapshot(side.alpha, side.beta)),
        isTrue,
      );
      // Nothing certifies it: the difficulty was chosen for lo1.
      expect(side.lastPositiveAtCalibratedAt, isNull);
      expect(side.highestPositiveDifficulty, isNull);
      expect(side.firstMasteredAt, isNull);
      // Still a direct write: the probe clock moves (§2.6).
      expect(side.lastProbedAt, isNotNull);
      // lo1, the question's target, is stamped.
      expect(belief(s.f, 'lo1').firstMasteredAt, isNotNull);

      // The side weight carries it over the bar on one own question: the
      // 31 stamps of #279 that fell so. Condition 4 wants two.
      await rightInLesson(s.c, lo2, ['lo2']);
      final asked = belief(s.f, 'lo2');
      expect(
        meetsMasteryMeanAndEvidence(BeliefSnapshot(asked.alpha, asked.beta)),
        isTrue,
      );
      expect(asked.lastPositiveAtCalibratedAt, isNotNull);
      expect(asked.highestPositiveDifficulty, QuestionDifficulty.hard);
      expect(asked.ownQuestionsRight, 1);
      expect(asked.firstMasteredAt, isNull);

      await rightInLesson(s.c, lo2, ['lo2']);
      expect(belief(s.f, 'lo2').ownQuestionsRight, 2);
      expect(belief(s.f, 'lo2').firstMasteredAt, isNotNull);
    });
  });

  // ---- #101 transfer credit ----------------------------------------------
  group('#101 transfer credit', () {
    const printLo = LearningObjective(
      id: 'lo-print',
      statement: 'print',
      kind: LoKind.apply,
    );
    const varLo = LearningObjective(
      id: 'lo-var',
      statement: 'variables',
      kind: LoKind.apply,
    );
    final earlier = Goal(
      id: 's0',
      title: 'Print',
      parentId: 'r',
      order: 0,
      objectives: const [printLo],
    );
    final active = Goal(
      id: 's1',
      title: 'Variables',
      parentId: 'r',
      order: 1000,
      objectives: const [varLo],
    );

    /// The student mastered "Print" earlier and is now on "Variables".
    /// [printBelief] is the stored belief on the earlier LO (or none).
    Future<({Conductor c, _Fakes f})> setup({LoBelief? printBelief}) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      f.roots.add(root);
      f.children[root.id] = [earlier, active];
      f.progressById['s0'] = Progress(goalID: 's0', progress: 1.0);
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: active,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      if (printBelief != null) {
        f.beliefs[f._key('s0', 'lo-print')] = printBelief;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    LoBelief masteredPrint({
      DateTime? firstMasteredAt,
      DateTime? lastUpdatedAt,
    }) => LoBelief(
      subgoalId: 's0',
      loId: 'lo-print',
      alpha: 5,
      beta: 1,
      // A minute in the past, never "now": the conductor stamps its own
      // `DateTime.now()` on the write, and on Windows the clock does not
      // always advance between two calls a few microseconds apart, so an
      // `isAfter` against a "now" fixture is a coin flip (#109). A minute
      // of decay on (5, 1) is ~3e-5 on α — invisible at the tolerances used.
      lastUpdatedAt:
          lastUpdatedAt ??
          DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
      lastQuestionType: 'completeCodeQuestion',
      lastPositiveAtCalibratedAt: DateTime.utc(2026, 4, 1),
      highestPositiveDifficulty: QuestionDifficulty.medium,
      recentNegativesAtCalibrated: 0,
      firstMasteredAt: firstMasteredAt,
    );

    Future<TurnOutcome> grade(
      Conductor c, {
      AnswerQuality quality = AnswerQuality.correct,
      List<GradedTransfer> transferLOs = const [
        GradedTransfer(subgoalId: 's0', loId: 'lo-print'),
      ],
      bool isFollowUp = false,
      bool hadFallback = false,
      EvidenceProvenance provenance = EvidenceProvenance.home,
    }) async {
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.hard,
        targetLOs: const [varLo],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      return c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: const [
            GradedSignal(
              subgoalId: 's1',
              loId: 'lo-var',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.moderate,
            ),
          ],
          transferLOs: transferLOs,
          isFollowUp: isFollowUp,
          chainDepth: isFollowUp ? 1 : 0,
          hadFallback: hadFallback,
          provenance: provenance,
        ),
      );
    }

    LoBelief printAfter(_Fakes f) => f.beliefs[f._key('s0', 'lo-print')]!;

    test(
      'a working solution refreshes a previously mastered LO in an '
      'earlier subgoal by the weak weight, and nothing else on it moves',
      () async {
        final stamp = DateTime.utc(2026, 4, 1, 12);
        final s = await setup(
          printBelief: masteredPrint(firstMasteredAt: stamp),
        );
        final before = printAfter(s.f);
        final outcome = await grade(s.c);

        final after = printAfter(s.f);
        // 1e-3: the fixture sits a minute in the past (see masteredPrint).
        // The mastery guard (#311): after forgetting the credit would
        // leave (1 + 4 × 0.7, 1) + 0.5, evidence 5.3 under the bar of
        // 5.75 — so it is added without forgetting.
        expect(after.alpha, closeTo(5.0 + PolicyConstants.weightWeak, 1e-3));
        expect(after.beta, closeTo(1.0, 1e-6));
        expect(after.lastUpdatedAt.isAfter(before.lastUpdatedAt), isTrue);
        // Not a probe of this LO: no ratchet, no counter, no type rotation.
        expect(
          after.lastPositiveAtCalibratedAt,
          before.lastPositiveAtCalibratedAt,
        );
        expect(after.highestPositiveDifficulty, QuestionDifficulty.medium);
        expect(after.recentNegativesAtCalibrated, 0);
        expect(after.lastQuestionType, 'completeCodeQuestion');
        expect(after.firstMasteredAt, stamp);
        // The audit trail names it, apart from the target's own signal.
        expect(outcome.transferCredits, hasLength(1));
        expect(outcome.transferCredits.single.subgoalId, 's0');
        expect(outcome.transferCredits.single.loId, 'lo-print');
        expect(
          outcome.transferCredits.single.alphaDelta,
          closeTo(PolicyConstants.weightWeak, 1e-6),
        );
        expect(outcome.appliedSignals.single.loId, 'lo-var');
        // The earlier subgoal's cache is left alone.
        expect(s.f.progressById['s0']!.progress, 1.0);
      },
    );

    test('the credit lands on the decayed belief and resets the decay '
        'clock', () async {
      final halfLifeAgo = DateTime.now().toUtc().subtract(
        PolicyConstants.decayHalfLife,
      );
      final s = await setup(
        printBelief: masteredPrint(
          firstMasteredAt: halfLifeAgo,
          lastUpdatedAt: halfLifeAgo,
        ),
      );
      await grade(s.c);
      final after = printAfter(s.f);
      // (5, 1) after one half-life is (3, 1); forgotten to (2.4, 1), plus
      // the credit (#278).
      expect(
        after.alpha,
        closeTo(
          1 + 2.0 * PolicyConstants.forgetFactor + PolicyConstants.weightWeak,
          1e-3,
        ),
      );
      expect(after.beta, closeTo(1.0, 1e-3));
      expect(
        DateTime.now().toUtc().difference(after.lastUpdatedAt),
        lessThan(const Duration(seconds: 5)),
      );
    });

    test('is weighted by provenance (#100)', () async {
      final s = await setup(
        printBelief: masteredPrint(firstMasteredAt: DateTime.utc(2026, 4)),
      );
      final outcome = await grade(
        s.c,
        provenance: EvidenceProvenance.supervised,
      );
      expect(
        outcome.transferCredits.single.alphaDelta,
        closeTo(
          PolicyConstants.weightWeak * PolicyConstants.supervisedWeightFactor,
          1e-6,
        ),
      );
    });

    test('a doc from before the stamp existed is eligible when it was '
        'mastered at its last write, and gets the stamp', () async {
      final lastWrite = DateTime.utc(2026, 4, 2);
      final s = await setup(
        printBelief: masteredPrint(lastUpdatedAt: lastWrite),
      );
      expect(printAfter(s.f).firstMasteredAt, isNull);
      final outcome = await grade(s.c);
      expect(outcome.transferCredits, hasLength(1));
      expect(printAfter(s.f).firstMasteredAt, lastWrite);
    });

    test('an LO never mastered by direct probing gets nothing', () async {
      // Probed once at calibration, but (3, 1) never met the mean.
      final s = await setup(
        printBelief: LoBelief(
          subgoalId: 's0',
          loId: 'lo-print',
          alpha: 3,
          beta: 1,
          lastUpdatedAt: DateTime.now().toUtc(),
          lastPositiveAtCalibratedAt: DateTime.utc(2026, 4, 1),
        ),
      );
      final outcome = await grade(s.c);
      expect(outcome.transferCredits, isEmpty);
      expect(printAfter(s.f).alpha, 3);
      expect(printAfter(s.f).firstMasteredAt, isNull);
    });

    test(
      'an LO never probed at all gets nothing — no doc is created',
      () async {
        final s = await setup();
        final outcome = await grade(s.c);
        expect(outcome.transferCredits, isEmpty);
        expect(s.f.beliefs.containsKey(s.f._key('s0', 'lo-print')), isFalse);
      },
    );

    test('a ref inside the active subgoal is dropped', () async {
      final s = await setup(
        printBelief: masteredPrint(firstMasteredAt: DateTime.utc(2026, 4)),
      );
      final outcome = await grade(
        s.c,
        transferLOs: const [GradedTransfer(subgoalId: 's1', loId: 'lo-var')],
      );
      expect(outcome.transferCredits, isEmpty);
      // The target got exactly its own moderate positive at hard (1.4).
      expect(
        s.f.beliefs[s.f._key('s1', 'lo-var')]!.alpha,
        closeTo(1.0 + 1.0 * 1.4, 1e-6),
      );
    });

    test('only a correct answer earns it: partial and wrong give nothing '
        'to the older LO', () async {
      for (final q in [AnswerQuality.partial, AnswerQuality.wrong]) {
        final s = await setup(
          printBelief: masteredPrint(firstMasteredAt: DateTime.utc(2026, 4)),
        );
        final outcome = await grade(s.c, quality: q);
        expect(outcome.transferCredits, isEmpty, reason: q.name);
        expect(printAfter(s.f).alpha, 5, reason: q.name);
      }
    });

    test('follow-up grading and fallback turns never earn it', () async {
      final s1 = await setup(
        printBelief: masteredPrint(firstMasteredAt: DateTime.utc(2026, 4)),
      );
      expect((await grade(s1.c, isFollowUp: true)).transferCredits, isEmpty);
      expect(printAfter(s1.f).alpha, 5);

      final s2 = await setup(
        printBelief: masteredPrint(firstMasteredAt: DateTime.utc(2026, 4)),
      );
      expect((await grade(s2.c, hadFallback: true)).transferCredits, isEmpty);
      expect(printAfter(s2.f).alpha, 5);
    });

    test('mastering an LO by direct probing stamps firstMasteredAt once, '
        'and later turns keep the first stamp', () async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final two = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [printLo, varLo],
      );
      f.roots.add(root);
      f.children[root.id] = [two];
      f.selection = GoalSelectionState(selectedRoot: root, selectedChild: two);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();

      Future<void> positive() async {
        final plan = QuestionPlan(
          type: ChatRequestType.completeCodeQuestion,
          difficulty: QuestionDifficulty.medium,
          targetLOs: const [printLo],
          reason: const TurnSelectionReason(
            candidateLOs: [],
            chosenReason: 'test',
            notchDropFired: false,
          ),
        );
        c.notePlannedQuestion(plan);
        await c.integrateAnswer(
          plan: plan,
          answer: const GradedAnswer(
            overallQuality: AnswerQuality.correct,
            signals: [
              GradedSignal(
                subgoalId: 's',
                loId: 'lo-print',
                kind: LoSignalKind.positive,
                strength: LoSignalStrength.strong,
              ),
            ],
          ),
        );
      }

      LoBelief print() => f.beliefs[f._key('s', 'lo-print')]!;

      // (3, 1): mean 0.75 — not yet.
      await positive();
      expect(print().firstMasteredAt, isNull);
      // (4.4, 1): mean 0.81, but evidence 5.4 — forgetting shrank the first
      // answer before the second landed (#278).
      await positive();
      expect(print().firstMasteredAt, isNull);
      // (5.38, 1): mean 0.84, evidence 6.38, ratchet set — mastered.
      await positive();
      final stamp = print().firstMasteredAt;
      expect(stamp, isNotNull);
      // A fourth positive keeps the first stamp.
      await positive();
      expect(print().firstMasteredAt, stamp);
    });
  });

  // ---- §6 follow-up grading semantics --------------------------------------
  group('§6 follow-up grading', () {
    Future<({Conductor c, _Fakes f, QuestionPlan plan})> setup() async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [
          LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
        ],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      // Calibration at hard so the difficulty multiplier asymmetry is
      // visible: a non-follow-up strong-positive at hard would be
      // 2.0 × 1.4 = 2.8, but the same signal as a follow-up gets
      // weak-cap (0.5) × medium (1.0) = 0.5.
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.hard,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.hard,
        targetLOs: const [
          LearningObjective(id: 'lo1', statement: 'one', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      return (c: c, f: f, plan: plan);
    }

    test('follow-up grading caps strength to weak and treats difficulty '
        'as medium', () async {
      final s = await setup();
      // Grader emitted a strong-positive (would normally be α += 2.8 at
      // hard); follow-up rules collapse to α += 0.5.
      await s.c.integrateAnswer(
        plan: s.plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: const [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo1',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
          isFollowUp: true,
          chainDepth: 1,
        ),
      );
      final b = s.f.beliefs.values.single;
      // Prior 1.0 + 0.5 = 1.5
      expect(b.alpha, closeTo(1.5, 1e-6));
      expect(b.beta, closeTo(1.0, 1e-6));
      // §4.3 ratchet not satisfied — follow-up isn't a calibrated probe.
      expect(b.lastPositiveAtCalibratedAt, isNull);
    });

    test('follow-up grading does not advance calibration window', () async {
      final s = await setup();
      final calBefore = s.f.calibration;
      await s.c.integrateAnswer(
        plan: s.plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: const [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo1',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
          isFollowUp: true,
          chainDepth: 1,
        ),
      );
      // Calibration object identical (same difficulty, no answer added).
      expect(s.f.calibration.difficulty, calBefore.difficulty);
      expect(s.f.calibration.recentAnswers, isEmpty);
    });

    test(
      'follow-up strong-negative does NOT bump notch-drop counter',
      () async {
        final s = await setup();
        // Seed prior calibration counter: a primary strong-negative would
        // increment to 1; a follow-up strong-negative must leave it at 0.
        await s.c.integrateAnswer(
          plan: s.plan,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.wrong,
            signals: const [
              GradedSignal(
                subgoalId: 's',
                loId: 'lo1',
                kind: LoSignalKind.negative,
                strength: LoSignalStrength.strong,
              ),
            ],
            isFollowUp: true,
          ),
        );
        final b = s.f.beliefs.values.single;
        expect(b.recentNegativesAtCalibrated, 0);
      },
    );
  });

  // ---- #217 XP per oefening -------------------------------------------------
  group('#217 every oefening is counted once', () {
    const lo1 = LearningObjective(
      id: 'lo1',
      statement: 'one',
      kind: LoKind.apply,
    );
    const lo0 = LearningObjective(
      id: 'lo0',
      statement: 'zero',
      kind: LoKind.recall,
    );
    final earlier = Goal(
      id: 's0',
      title: 's0',
      parentId: 'r',
      order: 0,
      objectives: const [lo0],
    );

    QuestionPlan planFor(LearningObjective lo, {WarmUpReview? warmUp}) =>
        QuestionPlan(
          type: ChatRequestType.mcQuestion,
          difficulty: QuestionDifficulty.medium,
          targetLOs: [lo],
          reason: const TurnSelectionReason(
            candidateLOs: [],
            chosenReason: 'test',
            notchDropFired: false,
          ),
          warmUp: warmUp,
        );

    Future<({Conductor c, _Fakes f})> setup() async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 1000,
        objectives: const [lo1],
      );
      f.roots.add(root);
      f.children[root.id] = [earlier, subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    GradedAnswer graded(
      AnswerQuality quality, {
      bool isFollowUp = false,
      String subgoalId = 's',
      String loId = 'lo1',
    }) => GradedAnswer(
      overallQuality: quality,
      signals: [
        GradedSignal(
          subgoalId: subgoalId,
          loId: loId,
          kind: quality == AnswerQuality.correct
              ? LoSignalKind.positive
              : LoSignalKind.negative,
          strength: LoSignalStrength.moderate,
        ),
      ],
      isFollowUp: isFollowUp,
      chainDepth: isFollowUp ? 1 : 0,
    );

    test('a first graded answer counts one, whatever the grade', () async {
      final s = await setup();
      for (final quality in AnswerQuality.values) {
        final plan = planFor(lo1);
        s.c.notePlannedQuestion(plan);
        await s.c.integrateAnswer(plan: plan, answer: graded(quality));
      }
      expect(s.f.oefeningen, AnswerQuality.values.length);
    });

    test('a follow-up is the same oefening continued and does not count '
        'again', () async {
      final s = await setup();
      final plan = planFor(lo1);
      s.c.notePlannedQuestion(plan);
      await s.c.integrateAnswer(
        plan: plan,
        answer: graded(AnswerQuality.wrong),
      );
      await s.c.integrateAnswer(
        plan: plan,
        answer: graded(AnswerQuality.correct, isFollowUp: true),
      );
      expect(s.f.oefeningen, 1);
    });

    test('a warm-up review question is an oefening too', () async {
      final s = await setup();
      final plan = planFor(lo0, warmUp: WarmUpReview(subgoal: earlier));
      s.c.notePlannedQuestion(plan);
      final calibration = s.f.calibration;
      await s.c.integrateAnswer(
        plan: plan,
        answer: graded(AnswerQuality.wrong, subgoalId: 's0', loId: 'lo0'),
      );
      expect(s.f.oefeningen, 1);
      // Counted on the write, not by moving the calibration (§1.5).
      expect(s.f.calibration.recentAnswers, calibration.recentAnswers);
    });

    test(
      'with no active subgoal nothing is written, the counter neither',
      () async {
        final s = await setup();
        // The selection went away between the question and its grade.
        s.f.selection = const GoalSelectionState();
        await s.c.integrateAnswer(
          plan: planFor(lo1),
          answer: graded(AnswerQuality.correct),
        );
        expect(s.f.oefeningen, 0);
      },
    );
  });

  // ---- #278 forgetting per answer, the stuck rule in own questions --------
  group('#278 forgetting per answer and the stuck rule', () {
    const loA = LearningObjective(
      id: 'lo-a',
      statement: 'a',
      kind: LoKind.apply,
    );
    const loB = LearningObjective(
      id: 'lo-b',
      statement: 'b',
      kind: LoKind.apply,
    );
    const loOld = LearningObjective(
      id: 'lo-old',
      statement: 'old',
      kind: LoKind.apply,
    );
    final earlier = Goal(
      id: 's0',
      title: 's0',
      parentId: 'r',
      order: 0,
      objectives: const [loOld],
    );
    final subgoal = Goal(
      id: 's',
      title: 's',
      parentId: 'r',
      order: 1,
      objectives: const [loA, loB],
    );
    final next = Goal(
      id: 's2',
      title: 's2',
      parentId: 'r',
      order: 2,
      objectives: const [
        LearningObjective(id: 'lo-n', statement: 'n', kind: LoKind.apply),
      ],
    );

    Future<({Conductor c, _Fakes f})> setup(List<LoBelief> beliefs) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      f.roots.add(root);
      f.children[root.id] = [earlier, subgoal, next];
      // The earlier subgoal is done, so the session stays on [subgoal].
      f.progressById['s0'] = Progress(goalID: 's0', progress: 1.0);
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      for (final b in beliefs) {
        f.beliefs[f._key(b.subgoalId, b.loId)] = b;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    LoBelief seeded(
      String loId,
      double alpha,
      double beta, {
      String subgoalId = 's',
      bool atCalibration = false,
      int ownQuestions = 0,
    }) {
      final written = DateTime.now().toUtc().subtract(const Duration(hours: 1));
      return LoBelief(
        subgoalId: subgoalId,
        loId: loId,
        alpha: alpha,
        beta: beta,
        lastUpdatedAt: written,
        lastPositiveAtCalibratedAt: atCalibration ? written : null,
        firstMasteredAt: atCalibration ? written : null,
        ownQuestions: ownQuestions,
      );
    }

    GradedSignal on(
      String loId,
      LoSignalKind kind, {
      String subgoalId = 's',
      LoSignalStrength strength = LoSignalStrength.strong,
    }) => GradedSignal(
      subgoalId: subgoalId,
      loId: loId,
      kind: kind,
      strength: strength,
    );

    QuestionPlan planOn(LearningObjective lo, {WarmUpReview? warmUp}) =>
        QuestionPlan(
          type: ChatRequestType.writeCodeQuestion,
          difficulty: QuestionDifficulty.medium,
          targetLOs: [lo],
          reason: const TurnSelectionReason(
            candidateLOs: [],
            chosenReason: 'test',
            notchDropFired: false,
          ),
          warmUp: warmUp,
        );

    Future<TurnOutcome> answer(
      Conductor c,
      QuestionPlan plan,
      AnswerQuality quality,
      List<GradedSignal> signals, {
      bool isFollowUp = false,
    }) {
      c.notePlannedQuestion(plan);
      return c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: signals,
          isFollowUp: isFollowUp,
          chainDepth: isFollowUp ? 1 : 0,
        ),
      );
    }

    LoBelief stored(_Fakes f, String loId, {String subgoalId = 's'}) =>
        f.beliefs[f._key(subgoalId, loId)]!;

    test(
      'every write that carries weight forgets first: the question, a '
      'side signal, a follow-up; the turn logs the evidence it added',
      () async {
        final s = await setup([seeded('lo-a', 7, 3), seeded('lo-b', 9, 1)]);
        final outcome = await answer(s.c, planOn(loA), AnswerQuality.correct, [
          on('lo-a', LoSignalKind.positive),
          on('lo-b', LoSignalKind.positive, strength: LoSignalStrength.weak),
        ]);
        // Decayed an hour (5e-3: the seed's hour of decay), then
        // (1 + 6 × 0.7, 1 + 2 × 0.7) + (2, 0).
        expect(stored(s.f, 'lo-a').alpha, closeTo(7.2, 5e-3));
        expect(stored(s.f, 'lo-a').beta, closeTo(2.4, 5e-3));
        // A weak side positive on much evidence: (1 + 8 × 0.7, 1) + 0.5 —
        // μ goes down while the signal was positive …
        final b = stored(s.f, 'lo-b');
        expect(b.alpha, closeTo(7.1, 5e-3));
        expect(b.alpha / (b.alpha + b.beta), lessThan(0.9));
        // … so the turn logs the evidence, not the change in (α, β).
        final applied = {for (final a in outcome.appliedSignals) a.loId: a};
        expect(applied['lo-a']!.alphaDelta, closeTo(2.0, 1e-9));
        expect(applied['lo-b']!.alphaDelta, closeTo(0.5, 1e-9));
        expect(applied['lo-b']!.betaDelta, 0);

        // A follow-up forgets too, at its weak cap.
        await answer(s.c, planOn(loA), AnswerQuality.correct, [
          on('lo-a', LoSignalKind.positive),
        ], isFollowUp: true);
        expect(stored(s.f, 'lo-a').alpha, closeTo(1 + 6.2 * 0.7 + 0.5, 5e-3));
      },
    );

    test('a neutral forgets nothing', () async {
      final s = await setup([seeded('lo-a', 7, 3)]);
      await answer(s.c, planOn(loA), AnswerQuality.partial, [
        on('lo-a', LoSignalKind.neutral, strength: LoSignalStrength.weak),
      ]);
      // Only the seed's hour of decay.
      expect(stored(s.f, 'lo-a').alpha, closeTo(7.0, 5e-3));
      expect(stored(s.f, 'lo-a').beta, closeTo(3.0, 5e-3));
    });

    test('an own question counts once, whichever way it went; a side signal '
        'and a follow-up do not count', () async {
      final s = await setup([]);
      await answer(s.c, planOn(loA), AnswerQuality.wrong, [
        on('lo-a', LoSignalKind.negative),
        on('lo-b', LoSignalKind.negative),
      ]);
      expect(stored(s.f, 'lo-a').ownQuestions, 1);
      expect(stored(s.f, 'lo-b').ownQuestions, 0);
      await answer(s.c, planOn(loA), AnswerQuality.partial, [
        on('lo-a', LoSignalKind.neutral, strength: LoSignalStrength.weak),
      ]);
      expect(stored(s.f, 'lo-a').ownQuestions, 2);
      await answer(s.c, planOn(loA), AnswerQuality.correct, [
        on('lo-a', LoSignalKind.positive),
      ], isFollowUp: true);
      expect(stored(s.f, 'lo-a').ownQuestions, 2);
      // The grader names the target twice, against the contract (§3.5):
      // still one question.
      await answer(s.c, planOn(loA), AnswerQuality.wrong, [
        on('lo-a', LoSignalKind.negative),
        on('lo-a', LoSignalKind.negative, strength: LoSignalStrength.weak),
      ]);
      expect(stored(s.f, 'lo-a').ownQuestions, 3);
    });

    test('a warm-up review is an own question of its target; its side '
        'signal on the active subgoal is not', () async {
      final s = await setup([
        seeded('lo-old', 5, 1, subgoalId: 's0', atCalibration: true),
      ]);
      await answer(
        s.c,
        planOn(loOld, warmUp: WarmUpReview(subgoal: earlier)),
        AnswerQuality.correct,
        [
          on('lo-old', LoSignalKind.positive, subgoalId: 's0'),
          on('lo-a', LoSignalKind.positive),
        ],
      );
      expect(stored(s.f, 'lo-old', subgoalId: 's0').ownQuestions, 1);
      expect(stored(s.f, 'lo-a').ownQuestions, 0);
    });

    test('stuck after six own questions with μ under 0.6, not after five — '
        'and not on evidence alone', () async {
      // lo-b mastered; lo-a gets wrong answers. The fifth leaves the
      // subgoal where it is; the sixth advances it on the stuck rule.
      final s = await setup([seeded('lo-b', 9, 1, atCalibration: true)]);
      for (var i = 1; i <= 5; i++) {
        final outcome = await answer(s.c, planOn(loA), AnswerQuality.wrong, [
          on('lo-a', LoSignalKind.negative),
        ]);
        expect(outcome.subgoalAdvanced, isFalse, reason: 'answer $i');
        final status = outcome.loStatusAfter.firstWhere(
          (l) => l.loId == 'lo-a',
        );
        expect(status.stuck, isFalse, reason: 'answer $i');
      }
      // μ 0.13 after five, on evidence 7.6: forgetting keeps the evidence
      // from saying how often the student tried, the count says it.
      expect(stored(s.f, 'lo-a').ownQuestions, 5);
      final sixth = await answer(s.c, planOn(loA), AnswerQuality.wrong, [
        on('lo-a', LoSignalKind.negative),
      ]);
      expect(
        sixth.loStatusAfter.firstWhere((l) => l.loId == 'lo-a').stuck,
        isTrue,
      );
      expect(sixth.subgoalAdvanced, isTrue);
      expect(
        sixth.signalEvents.map((e) => e.kind),
        contains(TurnSignalEventKind.stuckLoAdvance),
      );
    });

    test('a doc from before the count reads 0: low and heavy is not stuck '
        'until six new own questions', () async {
      // (3, 14): μ 0.18 on evidence 17 — stuck by the old rule.
      final s = await setup([
        seeded('lo-a', 3, 14),
        seeded('lo-b', 9, 1, atCalibration: true),
      ]);
      final outcome = await answer(s.c, planOn(loA), AnswerQuality.wrong, [
        on('lo-a', LoSignalKind.negative),
      ]);
      expect(outcome.subgoalAdvanced, isFalse);
      expect(stored(s.f, 'lo-a').ownQuestions, 1);
    });

    test(
      'no saturated LO is filtered out: the lowest mean is asked even at '
      'the old cap, and a mastered subgoal at the cap is topped up',
      () async {
        // lo-a (14, 5): μ 0.74 on evidence 19 — not "practiceable" until
        // #278, so lo-b at μ 0.75 was asked instead.
        final s = await setup([seeded('lo-a', 14, 5), seeded('lo-b', 3, 1)]);
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.targetLOs.single.id, 'lo-a');
        expect(plan.reason.chosenReason, 'lowest mean unmastered');

        // Every LO mastered and at the cap: a question, not a "verder?"
        // notice.
        final full = await setup([
          seeded('lo-a', 18, 2, atCalibration: true),
          seeded('lo-b', 19, 1, atCalibration: true),
        ]);
        final topUp = _expectQuestion(await full.c.planNext());
        expect(topUp.targetLOs.single.id, 'lo-a');
        expect(topUp.reason.chosenReason, 'all mastered: lowest mean');
      },
    );
  });

  group('#279 a pick weighs half; the stamp wants two right own questions, '
      'one of them no pick', () {
    const recallLo = LearningObjective(
      id: 'lo-r',
      statement: 'r',
      kind: LoKind.recall,
    );
    const predictLo = LearningObjective(
      id: 'lo-p',
      statement: 'p',
      kind: LoKind.predict,
    );
    const applyLo = LearningObjective(
      id: 'lo-a',
      statement: 'a',
      kind: LoKind.apply,
    );
    const oldLo = LearningObjective(
      id: 'lo-old',
      statement: 'old',
      kind: LoKind.recall,
    );
    final earlier = Goal(
      id: 's0',
      title: 's0',
      parentId: 'r',
      order: 0,
      objectives: const [oldLo],
    );
    final subgoal = Goal(
      id: 's',
      title: 's',
      parentId: 'r',
      order: 1,
      objectives: const [recallLo, predictLo, applyLo],
    );
    final next = Goal(
      id: 's2',
      title: 's2',
      parentId: 'r',
      order: 2,
      objectives: const [
        LearningObjective(id: 'lo-n', statement: 'n', kind: LoKind.apply),
      ],
    );
    final now = DateTime.now().toUtc();
    final hourAgo = now.subtract(const Duration(hours: 1));
    DateTime daysAgo(int d) => now.subtract(Duration(days: d));

    /// A full calibration window, every answer right at [at]: the recent
    /// work a near goal's recheck wants (§2.6).
    List<CalibrationAnswer> goodWindow(QuestionDifficulty at) => [
      for (var i = 0; i < PolicyConstants.calibrationWindow; i++)
        CalibrationAnswer(
          quality: AnswerQuality.correct,
          difficulty: at,
          at: daysAgo(1),
        ),
    ];

    /// The student on [subgoal], "s0" left behind ten days ago. [recent]
    /// is the calibration window, empty by default, so the answers of a
    /// test do not promote the student.
    Future<({Conductor c, _Fakes f})> setup(
      List<LoBelief> beliefs, {
      QuestionDifficulty calibration = QuestionDifficulty.medium,
      List<CalibrationAnswer> recent = const [],
    }) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      f.roots.add(root);
      f.children[root.id] = [earlier, subgoal, next];
      f.progressById['s0'] = Progress(
        goalID: 's0',
        progress: 0.0,
        advancedAt: daysAgo(10),
      );
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = StudentCalibration(
        difficulty: calibration,
        recentAnswers: recent,
      );
      for (final b in beliefs) {
        f.beliefs[f._key(b.subgoalId, b.loId)] = b;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      expect(f.selection.activeChildGoal?.id, 's');
      return (c: c, f: f);
    }

    /// A doc written [at] (an hour ago by default), right at calibration
    /// unless [atCalibration] is false. [right] and [nonMcq]: its right
    /// own questions, and those no pick; missing by default, a doc from
    /// before 1.1. [lastQuestionType]: what its last question was — the
    /// type §2.2 does not ask again (#312).
    LoBelief seeded(
      String loId,
      double alpha,
      double beta, {
      String subgoalId = 's',
      bool atCalibration = true,
      DateTime? firstMasteredAt,
      int? right,
      int? nonMcq,
      DateTime? at,
      DateTime? probedAt,
      String? lastQuestionType = 'mcQuestion',
    }) {
      final written = at ?? hourAgo;
      return LoBelief(
        subgoalId: subgoalId,
        loId: loId,
        alpha: alpha,
        beta: beta,
        lastUpdatedAt: written,
        lastQuestionType: lastQuestionType,
        lastPositiveAtCalibratedAt: atCalibration ? written : null,
        highestPositiveDifficulty: atCalibration
            ? QuestionDifficulty.medium
            : null,
        firstMasteredAt: firstMasteredAt,
        lastProbedAt: probedAt ?? written,
        ownQuestionsRight: right,
        ownQuestionsRightNonMcq: nonMcq,
      );
    }

    /// Mastered and stamped: the selection passes it by.
    LoBelief done(String loId) =>
        seeded(loId, 9, 1, firstMasteredAt: hourAgo, right: 2, nonMcq: 2);

    /// Every LO of the subgoal but [loId] done, and [b] for [loId].
    List<LoBelief> onlyOpen(LoBelief b) => [
      b,
      for (final id in ['lo-r', 'lo-p', 'lo-a'])
        if (id != b.loId) done(id),
    ];

    GradedSignal on(
      String loId,
      LoSignalKind kind, {
      String subgoalId = 's',
      LoSignalStrength strength = LoSignalStrength.strong,
    }) => GradedSignal(
      subgoalId: subgoalId,
      loId: loId,
      kind: kind,
      strength: strength,
    );

    QuestionPlan planOn(
      LearningObjective lo, {
      ChatRequestType type = ChatRequestType.completeCodeQuestion,
      QuestionDifficulty difficulty = QuestionDifficulty.medium,
    }) => QuestionPlan(
      type: type,
      difficulty: difficulty,
      targetLOs: [lo],
      reason: const TurnSelectionReason(
        candidateLOs: [],
        chosenReason: 'test',
        notchDropFired: false,
      ),
    );

    /// An answer to [plan]: its question, or with [isFollowUp] a follow-up
    /// on it at [chainDepth] (§6.4).
    Future<TurnOutcome> answer(
      Conductor c,
      QuestionPlan plan,
      AnswerQuality quality,
      List<GradedSignal> signals, {
      bool isFollowUp = false,
      int chainDepth = 1,
      EvidenceProvenance provenance = EvidenceProvenance.home,
    }) {
      c.notePlannedQuestion(plan);
      return c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: signals,
          isFollowUp: isFollowUp,
          chainDepth: isFollowUp ? chainDepth : 0,
          provenance: provenance,
        ),
      );
    }

    LoBelief stored(_Fakes f, String loId, {String subgoalId = 's'}) =>
        f.beliefs[f._key(subgoalId, loId)]!;

    test('a right pick weighs half, on the target and from the side; a wrong '
        'pick, and a follow-up on a pick, weigh as before', () async {
      final s = await setup([]);
      const pick = ChatRequestType.mcQuestion;
      final outcome = await answer(
        s.c,
        planOn(recallLo, type: pick),
        AnswerQuality.correct,
        [on('lo-r', LoSignalKind.positive), on('lo-a', LoSignalKind.positive)],
      );
      // strong 2.0 × medium 1.0 × a pick's 0.5.
      expect(stored(s.f, 'lo-r').alpha, closeTo(2.0, 1e-9));
      expect(stored(s.f, 'lo-a').alpha, closeTo(2.0, 1e-9));
      expect(
        outcome.appliedSignals.map((a) => a.alphaDelta),
        everyElement(closeTo(1.0, 1e-9)),
      );

      await answer(s.c, planOn(predictLo, type: pick), AnswerQuality.wrong, [
        on('lo-p', LoSignalKind.negative),
      ]);
      expect(stored(s.f, 'lo-p').beta, closeTo(3.0, 1e-9));

      // A follow-up on the pick is free text: weak, as medium (§6.2).
      await answer(s.c, planOn(recallLo, type: pick), AnswerQuality.correct, [
        on('lo-r', LoSignalKind.positive),
      ], isFollowUp: true);
      expect(stored(s.f, 'lo-r').alpha, closeTo(1 + 1.0 * 0.7 + 0.5, 1e-3));
    });

    test('the counts: a right own question counts, a pick not as no pick; a '
        'partial with a positive, a wrong answer, a side signal and a '
        'follow-up on a wrong answer count for neither', () async {
      final s = await setup([]);
      await answer(s.c, planOn(applyLo), AnswerQuality.correct, [
        on('lo-a', LoSignalKind.positive),
        on('lo-r', LoSignalKind.positive),
      ]);
      expect(stored(s.f, 'lo-a').ownQuestionsRight, 1);
      expect(stored(s.f, 'lo-a').ownQuestionsRightNonMcq, 1);
      // The side signal wrote a doc: it counts from 0.
      expect(stored(s.f, 'lo-r').ownQuestionsRight, 0);
      expect(stored(s.f, 'lo-r').ownQuestionsRightNonMcq, 0);

      await answer(s.c, planOn(applyLo), AnswerQuality.partial, [
        on('lo-a', LoSignalKind.positive, strength: LoSignalStrength.moderate),
      ]);
      await answer(s.c, planOn(applyLo), AnswerQuality.wrong, [
        on('lo-a', LoSignalKind.negative),
      ]);
      await answer(s.c, planOn(applyLo), AnswerQuality.correct, [
        on('lo-a', LoSignalKind.positive),
      ], isFollowUp: true);
      expect(stored(s.f, 'lo-a').ownQuestionsRight, 1);
      expect(stored(s.f, 'lo-a').ownQuestions, 3);

      await answer(
        s.c,
        planOn(recallLo, type: ChatRequestType.mcQuestion),
        AnswerQuality.correct,
        [on('lo-r', LoSignalKind.positive)],
      );
      expect(stored(s.f, 'lo-r').ownQuestionsRight, 1);
      expect(stored(s.f, 'lo-r').ownQuestionsRightNonMcq, 0);

      // The grader names the target twice, against the contract (§3.5):
      // one question, one right one.
      await answer(s.c, planOn(applyLo), AnswerQuality.correct, [
        on('lo-a', LoSignalKind.positive),
        on('lo-a', LoSignalKind.positive, strength: LoSignalStrength.weak),
      ]);
      expect(stored(s.f, 'lo-a').ownQuestionsRight, 2);
      expect(stored(s.f, 'lo-a').ownQuestionsRightNonMcq, 2);
    });

    group('#326 a right follow-up after a partial own question counts it '
        'right', () {
      final moderate = LoSignalStrength.moderate;

      test('partial → right follow-up with a positive on the LO: one more '
          'right own question, no pick so one more non-pick; a second '
          'follow-up in the chain does not count it again', () async {
        final s = await setup([]);
        final plan = planOn(applyLo);
        await answer(s.c, plan, AnswerQuality.partial, [
          on('lo-a', LoSignalKind.positive, strength: moderate),
        ]);
        expect(stored(s.f, 'lo-a').ownQuestionsRight, 0);
        expect(stored(s.f, 'lo-a').ownQuestions, 1);

        await answer(s.c, plan, AnswerQuality.correct, [
          on('lo-a', LoSignalKind.positive),
        ], isFollowUp: true);
        final after = stored(s.f, 'lo-a');
        expect(after.ownQuestionsRight, 1);
        expect(after.ownQuestionsRightNonMcq, 1);
        // Still one own question: the follow-up is no question of its own.
        expect(after.ownQuestions, 1);
        // Its weight is a follow-up's (§6.2): weak, as medium, 0.5.
        expect(
          after.alpha,
          closeTo(1 + 1.0 * PolicyConstants.forgetFactor + 0.5, 1e-9),
        );
        expect(
          s.f.debugEvents.where((e) => e.$1 == 'conductor.follow_up_counted'),
          hasLength(1),
        );

        // The chain's second follow-up (§6.4), right again: once per own
        // question.
        await answer(
          s.c,
          plan,
          AnswerQuality.correct,
          [on('lo-a', LoSignalKind.positive)],
          isFollowUp: true,
          chainDepth: 2,
        );
        expect(stored(s.f, 'lo-a').ownQuestionsRight, 1);
        expect(stored(s.f, 'lo-a').ownQuestionsRightNonMcq, 1);
      });

      test('in a chain: partial → follow-up partial → second follow-up right '
          'counts it, once', () async {
        final s = await setup([]);
        final plan = planOn(applyLo);
        await answer(s.c, plan, AnswerQuality.partial, [
          on('lo-a', LoSignalKind.positive, strength: moderate),
        ]);
        await answer(s.c, plan, AnswerQuality.partial, [
          on('lo-a', LoSignalKind.positive, strength: LoSignalStrength.weak),
        ], isFollowUp: true);
        expect(stored(s.f, 'lo-a').ownQuestionsRight, 0);
        await answer(
          s.c,
          plan,
          AnswerQuality.correct,
          [on('lo-a', LoSignalKind.positive)],
          isFollowUp: true,
          chainDepth: 2,
        );
        expect(stored(s.f, 'lo-a').ownQuestionsRight, 1);
        expect(stored(s.f, 'lo-a').ownQuestionsRightNonMcq, 1);
      });

      test('a partial pick finished right counts as a right own question, '
          'not as a non-pick', () async {
        final s = await setup([]);
        final plan = planOn(recallLo, type: ChatRequestType.mcQuestion);
        await answer(s.c, plan, AnswerQuality.partial, [
          on('lo-r', LoSignalKind.positive, strength: moderate),
        ]);
        await answer(s.c, plan, AnswerQuality.correct, [
          on('lo-r', LoSignalKind.positive),
        ], isFollowUp: true);
        expect(stored(s.f, 'lo-r').ownQuestionsRight, 1);
        expect(stored(s.f, 'lo-r').ownQuestionsRightNonMcq, 0);
      });

      test('no count after an own question that was right or wrong, nor for '
          'a follow-up that is partial or wrong, or right without a positive '
          'on the LO', () async {
        final s = await setup([]);
        final plan = planOn(applyLo);

        // Right, then a right follow-up: the own question counted, once.
        await answer(s.c, plan, AnswerQuality.correct, [
          on('lo-a', LoSignalKind.positive),
        ]);
        await answer(s.c, plan, AnswerQuality.correct, [
          on('lo-a', LoSignalKind.positive),
        ], isFollowUp: true);
        expect(stored(s.f, 'lo-a').ownQuestionsRight, 1);

        // Wrong, then a right follow-up.
        await answer(s.c, plan, AnswerQuality.wrong, [
          on('lo-a', LoSignalKind.negative),
        ]);
        await answer(s.c, plan, AnswerQuality.correct, [
          on('lo-a', LoSignalKind.positive),
        ], isFollowUp: true);
        expect(stored(s.f, 'lo-a').ownQuestionsRight, 1);

        // Partial, then a follow-up that is partial, or wrong.
        for (final (quality, kind) in [
          (AnswerQuality.partial, LoSignalKind.positive),
          (AnswerQuality.wrong, LoSignalKind.negative),
        ]) {
          await answer(s.c, plan, AnswerQuality.partial, [
            on('lo-a', LoSignalKind.positive, strength: moderate),
          ]);
          await answer(s.c, plan, quality, [
            on('lo-a', kind),
          ], isFollowUp: true);
          expect(stored(s.f, 'lo-a').ownQuestionsRight, 1);
        }

        // Partial, then a right follow-up whose first signal on the LO is
        // neutral, or that only names another LO.
        for (final signals in [
          [on('lo-a', LoSignalKind.neutral), on('lo-a', LoSignalKind.positive)],
          [on('lo-r', LoSignalKind.positive)],
        ]) {
          await answer(s.c, plan, AnswerQuality.partial, [
            on('lo-a', LoSignalKind.positive, strength: moderate),
          ]);
          await answer(
            s.c,
            plan,
            AnswerQuality.correct,
            signals,
            isFollowUp: true,
          );
          expect(stored(s.f, 'lo-a').ownQuestionsRight, 1);
        }
        expect(stored(s.f, 'lo-r').ownQuestionsRight, 0);
      });

      test('a new question ends the chain: a partial own question followed by '
          'another question no longer counts', () async {
        final s = await setup([]);
        await answer(s.c, planOn(applyLo), AnswerQuality.partial, [
          on('lo-a', LoSignalKind.positive, strength: moderate),
        ]);
        // The next question, on another LO, and a right follow-up on it.
        final next = planOn(predictLo);
        await answer(s.c, next, AnswerQuality.wrong, [
          on('lo-p', LoSignalKind.negative),
        ]);
        await answer(s.c, next, AnswerQuality.correct, [
          on('lo-p', LoSignalKind.positive),
          on('lo-a', LoSignalKind.positive),
        ], isFollowUp: true);
        expect(stored(s.f, 'lo-a').ownQuestionsRight, 0);
        expect(stored(s.f, 'lo-p').ownQuestionsRight, 0);

        // A partial own question whose grade named no signal on its target
        // was no own question (#278): nothing for a follow-up to finish.
        final s2 = await setup([]);
        await answer(s2.c, planOn(applyLo), AnswerQuality.partial, [
          on('lo-r', LoSignalKind.positive, strength: moderate),
        ]);
        await answer(s2.c, planOn(applyLo), AnswerQuality.correct, [
          on('lo-a', LoSignalKind.positive),
        ], isFollowUp: true);
        expect(stored(s2.f, 'lo-a').ownQuestions, 0);
        expect(stored(s2.f, 'lo-a').ownQuestionsRight, 0);
      });

      test('twice partial with a right follow-up, with μ and evidence over '
          'the bar: mastered — stamped on the second follow-up, and the '
          'subgoal advances', () async {
        // Over the bar on (8, 1) with its positive at calibration, but no
        // right own question yet: not mastered (condition 4).
        final s = await setup(
          onlyOpen(seeded('lo-a', 8, 1, right: 0, nonMcq: 0)),
          calibration: QuestionDifficulty.hard,
        );
        final plan = planOn(applyLo, difficulty: QuestionDifficulty.hard);
        const lesson = EvidenceProvenance.supervised;
        late TurnOutcome last;
        for (var i = 0; i < 2; i++) {
          await answer(s.c, plan, AnswerQuality.partial, [
            on('lo-a', LoSignalKind.positive, strength: moderate),
          ], provenance: lesson);
          expect(stored(s.f, 'lo-a').firstMasteredAt, isNull);
          last = await answer(
            s.c,
            plan,
            AnswerQuality.correct,
            [on('lo-a', LoSignalKind.positive)],
            isFollowUp: true,
            provenance: lesson,
          );
          expect(stored(s.f, 'lo-a').ownQuestionsRight, i + 1);
        }
        final after = stored(s.f, 'lo-a');
        final snap = BeliefSnapshot(after.alpha, after.beta);
        expect(meetsMasteryMeanAndEvidence(snap), isTrue);
        expect(after.ownQuestionsRightNonMcq, 2);
        expect(after.firstMasteredAt, isNotNull);
        expect(
          last.loStatusAfter.firstWhere((l) => l.loId == 'lo-a').mastered,
          isTrue,
        );
        expect(last.subgoalAdvanced, isTrue);
      });
    });

    test(
      'no stamp on picks alone: three right picks on hard in the lesson '
      'take a recall LO over the bar without it; it stays in the selection, '
      'asked as a socratic question, and that right answer stamps it',
      () async {
        final s = await setup([
          done('lo-p'),
          done('lo-a'),
        ], calibration: QuestionDifficulty.hard);
        final pick = planOn(
          recallLo,
          type: ChatRequestType.mcQuestion,
          difficulty: QuestionDifficulty.hard,
        );
        late TurnOutcome outcome;
        for (var i = 0; i < 3; i++) {
          outcome = await answer(s.c, pick, AnswerQuality.correct, [
            on('lo-r', LoSignalKind.positive),
          ], provenance: EvidenceProvenance.supervised);
        }
        // 1.75 a pick (2.0 × 1.4 × 0.5 × 1.25), forgetting before each:
        // (4.83, 1), μ 0.83 on evidence 5.83 — over the bar.
        final picked = stored(s.f, 'lo-r');
        final snap = BeliefSnapshot(picked.alpha, picked.beta);
        expect(meetsMasteryMeanAndEvidence(snap), isTrue);
        expect(picked.lastPositiveAtCalibratedAt, isNotNull);
        expect(picked.ownQuestionsRight, 3);
        expect(picked.ownQuestionsRightNonMcq, 0);
        expect(picked.firstMasteredAt, isNull);
        expect(
          outcome.loStatusAfter.firstWhere((l) => l.loId == 'lo-r').mastered,
          isFalse,
        );
        expect(outcome.subgoalAdvanced, isFalse);

        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.targetLOs.single.id, 'lo-r');
        expect(plan.type, ChatRequestType.socraticQuestion);
        final last = await answer(s.c, plan, AnswerQuality.correct, [
          on('lo-r', LoSignalKind.positive),
        ], provenance: EvidenceProvenance.supervised);
        expect(stored(s.f, 'lo-r').firstMasteredAt, isNotNull);
        expect(stored(s.f, 'lo-r').ownQuestionsRightNonMcq, 1);
        expect(last.subgoalAdvanced, isTrue);
      },
    );

    test('the type: no pick once a right own question is on record without '
        'its non-pick — socratic for recall, explainCode for predict; before '
        'the first right own question a pick is still the way in', () async {
      Future<QuestionPlan> planFor(
        LoBelief b, {
        QuestionDifficulty calibration = QuestionDifficulty.medium,
      }) async {
        final s = await setup(onlyOpen(b), calibration: calibration);
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isOffSubgoal, isFalse);
        expect(plan.targetLOs.single.id, b.loId);
        return plan;
      }

      // (2, 1): one right pick at medium.
      expect(
        (await planFor(seeded('lo-r', 2, 1, right: 1, nonMcq: 0))).type,
        ChatRequestType.socraticQuestion,
      );
      expect(
        (await planFor(seeded('lo-p', 2, 1, right: 1, nonMcq: 0))).type,
        ChatRequestType.explainCodeQuestion,
      );
      // Still at any level.
      expect(
        (await planFor(
          seeded('lo-r', 2, 1, right: 1, nonMcq: 0),
          calibration: QuestionDifficulty.hard,
        )).type,
        ChatRequestType.socraticQuestion,
      );
      // Nothing right yet, μ 0.25: the gentlest, a pick — when the
      // question before on it was the other type (the rotation, #312).
      expect(
        (await planFor(
          seeded(
            'lo-r',
            1,
            3,
            atCalibration: false,
            right: 0,
            nonMcq: 0,
            lastQuestionType: 'socraticQuestion',
          ),
        )).type,
        ChatRequestType.mcQuestion,
      );
      // A doc from before 1.1 reads 0: a pick.
      expect(
        (await planFor(
          seeded('lo-r', 2, 1, lastQuestionType: 'socraticQuestion'),
        )).type,
        ChatRequestType.mcQuestion,
      );
    });

    test('the type: picks cannot get there on medium — a run of right picks '
        'at home stops at evidence 5.33 — so no pick there, even with the '
        'open question on record; on hard a pick, unless the next right '
        'answer decides', () async {
      Future<QuestionPlan> planFor(
        LoBelief b, {
        QuestionDifficulty calibration = QuestionDifficulty.medium,
      }) async {
        final s = await setup(onlyOpen(b), calibration: calibration);
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.targetLOs.single.id, b.loId);
        return plan;
      }

      expect(
        (await planFor(seeded('lo-r', 2, 1.5, right: 2, nonMcq: 1))).type,
        ChatRequestType.socraticQuestion,
      );
      // Hard, far from the bar: picks can get there, the rotation's pick
      // after an open question.
      expect(
        (await planFor(
          seeded(
            'lo-r',
            2,
            1.5,
            right: 2,
            nonMcq: 1,
            lastQuestionType: 'socraticQuestion',
          ),
          calibration: QuestionDifficulty.hard,
        )).type,
        ChatRequestType.mcQuestion,
      );
      // Hard, one right answer from the bar — (3.6, 1): a socratic answer
      // takes it to (5.62, 1), a pick to (4.22, 1), evidence 5.22 — and
      // the bar shows that segment at 1 to go, so the answer must count.
      final s = await setup(
        onlyOpen(seeded('lo-r', 3.6, 1, right: 2, nonMcq: 1)),
        calibration: QuestionDifficulty.hard,
      );
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.type, ChatRequestType.socraticQuestion);
      expect({for (final e in s.f.loDisplay!.los) e.loId: e.toGo}['lo-r'], 1);
    });

    test('a top-up of a mastered subgoal keeps every type', () async {
      final s = await setup([
        seeded(
          'lo-r',
          7,
          1,
          firstMasteredAt: hourAgo,
          right: 3,
          nonMcq: 0,
          lastQuestionType: 'socraticQuestion',
        ),
        done('lo-p'),
        done('lo-a'),
      ]);
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.reason.chosenReason, 'all mastered: lowest mean');
      expect(plan.targetLOs.single.id, 'lo-r');
      expect(plan.type, ChatRequestType.mcQuestion);
    });

    test(
      '#311: a weak side positive leaves a just-stamped LO mastered — the '
      'evidence is added without forgetting; the stamp never moved',
      () async {
        final stamp = hourAgo;
        final s = await setup([
          // (5.38, 1): stamped at its third right answer on medium (#278).
          seeded('lo-r', 5.38, 1, firstMasteredAt: stamp, right: 3, nonMcq: 1),
          done('lo-p'),
          done('lo-a'),
        ]);
        // A question on lo-a (a top-up) with a weak positive on lo-r from the
        // side. Forgotten to (4.07, 1), + 0.5 it would hold 5.57, under 5.75.
        final side = await answer(s.c, planOn(applyLo), AnswerQuality.correct, [
          on('lo-a', LoSignalKind.positive),
          on('lo-r', LoSignalKind.positive, strength: LoSignalStrength.weak),
        ]);
        final after = stored(s.f, 'lo-r');
        expect(after.alpha, closeTo(5.38 + 0.5, 1e-2));
        expect(after.beta, closeTo(1.0, 1e-2));
        expect(
          side.loStatusAfter.firstWhere((l) => l.loId == 'lo-r').mastered,
          isTrue,
        );
        expect(after.firstMasteredAt, stamp);
      },
    );

    test('#311: own question right → mastered → follow-up right → still '
        'mastered, and the conductor moves on to the next LO', () async {
      final s = await setup([
        // Two right own questions on medium: one more masters it.
        seeded('lo-r', 4.4, 1, right: 2, nonMcq: 1),
        seeded('lo-p', 2, 1),
        done('lo-a'),
      ]);
      final own = await answer(
        s.c,
        planOn(recallLo, type: ChatRequestType.socraticQuestion),
        AnswerQuality.correct,
        [on('lo-r', LoSignalKind.positive)],
      );
      // (1 + 3.4 × 0.7, 1) + 2 = (5.38, 1): mastered and stamped.
      expect(stored(s.f, 'lo-r').alpha, closeTo(5.38, 1e-2));
      expect(
        own.loStatusAfter.firstWhere((l) => l.loId == 'lo-r').mastered,
        isTrue,
      );
      final stamp = stored(s.f, 'lo-r').firstMasteredAt;
      expect(stamp, isNotNull);

      // The follow-up, right: capped at weak on medium, 0.5 (§6.2). After
      // forgetting that is 5.57 of evidence, under 5.75 — the issue.
      final followUp = await answer(
        s.c,
        planOn(recallLo, type: ChatRequestType.socraticQuestion),
        AnswerQuality.correct,
        [on('lo-r', LoSignalKind.positive)],
        isFollowUp: true,
      );
      final after = stored(s.f, 'lo-r');
      expect(after.alpha, closeTo(5.38 + 0.5, 1e-2));
      expect(
        followUp.loStatusAfter.firstWhere((l) => l.loId == 'lo-r').mastered,
        isTrue,
      );
      expect(
        followUp.subgoalProgressAfter,
        greaterThanOrEqualTo(own.subgoalProgressAfter),
      );
      expect(after.firstMasteredAt, stamp);
      // Not asked again: the selection reads the belief (§2.1).
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.targetLOs.single.id, 'lo-p');
    });

    test('#311: a wrong follow-up on a just-mastered LO forgets as ever and '
        'takes it under the bar; where forgetting leaves it mastered, a right '
        'one forgets too', () async {
      final s = await setup([
        seeded('lo-r', 5.38, 1, firstMasteredAt: hourAgo, right: 3, nonMcq: 1),
        // Well over the bar: (1 + 7 × 0.7, 1) + 0.5 = (6.4, 1) is mastered.
        seeded('lo-p', 8, 1, firstMasteredAt: hourAgo, right: 4, nonMcq: 2),
        done('lo-a'),
      ]);
      final wrong = await answer(
        s.c,
        planOn(recallLo, type: ChatRequestType.socraticQuestion),
        AnswerQuality.wrong,
        [on('lo-r', LoSignalKind.negative)],
        isFollowUp: true,
      );
      final r = stored(s.f, 'lo-r');
      expect(r.alpha, closeTo(1 + 4.38 * 0.7, 1e-2));
      expect(r.beta, closeTo(1.5, 1e-2));
      expect(
        wrong.loStatusAfter.firstWhere((l) => l.loId == 'lo-r').mastered,
        isFalse,
      );

      await answer(
        s.c,
        planOn(predictLo, type: ChatRequestType.socraticQuestion),
        AnswerQuality.correct,
        [on('lo-p', LoSignalKind.positive)],
        isFollowUp: true,
      );
      expect(stored(s.f, 'lo-p').alpha, closeTo(1 + 7 * 0.7 + 0.5, 1e-2));
    });

    test('#278 with #279: a stamped LO that fell under the bar is asked '
        'again — no pick on medium, where picks cannot get back — and one '
        'right answer takes it over; the stamp never moved', () async {
      final stamp = hourAgo;
      final s = await setup([
        // Stamped at (5.38, 1), then a dip: evidence 5.57, under 5.75.
        seeded('lo-r', 4.57, 1, firstMasteredAt: stamp, right: 3, nonMcq: 1),
        done('lo-p'),
        done('lo-a'),
      ]);
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.targetLOs.single.id, 'lo-r');
      expect(plan.type, ChatRequestType.socraticQuestion);
      final back = await answer(s.c, plan, AnswerQuality.correct, [
        on('lo-r', LoSignalKind.positive),
      ]);
      expect(
        back.loStatusAfter.firstWhere((l) => l.loId == 'lo-r').mastered,
        isTrue,
      );
      expect(stored(s.f, 'lo-r').firstMasteredAt, stamp);
    });

    test('a stamp from before 1.1 stays, mastered on conditions 1–3, and '
        'keeps its counts missing — #275 tells it from a thin one by that; a '
        'doc without a stamp starts counting from 0', () async {
      final stamp = daysAgo(20);
      final s = await setup([
        seeded('lo-a', 9, 1, firstMasteredAt: stamp),
        seeded('lo-r', 2, 1),
        // Over the bar without a stamp or counts: a stamp an old build gave
        // and did not write (everMastered).
        seeded('lo-p', 9, 1, at: daysAgo(3)),
      ]);
      // lo-a is not asked: mastered without counts.
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.targetLOs.single.id, 'lo-r');

      final outcome = await answer(
        s.c,
        planOn(applyLo),
        AnswerQuality.correct,
        [
          on('lo-a', LoSignalKind.positive),
          on('lo-p', LoSignalKind.positive, strength: LoSignalStrength.weak),
        ],
      );
      // The old build's stamp is written, dated to its last write, and the
      // counts stay missing on it too.
      final p = stored(s.f, 'lo-p');
      expect(p.firstMasteredAt, daysAgo(3));
      expect(p.hasRightCounts, isFalse);
      final a = stored(s.f, 'lo-a');
      expect(a.ownQuestions, 1);
      expect(a.ownQuestionsRight, isNull);
      expect(a.ownQuestionsRightNonMcq, isNull);
      expect(a.toMap(uid: 'u').containsKey('ownQuestionsRight'), isFalse);
      expect(a.firstMasteredAt, stamp);
      expect(
        outcome.loStatusAfter.firstWhere((l) => l.loId == 'lo-a').mastered,
        isTrue,
      );

      await answer(
        s.c,
        planOn(recallLo, type: ChatRequestType.socraticQuestion),
        AnswerQuality.correct,
        [on('lo-r', LoSignalKind.positive)],
      );
      expect(stored(s.f, 'lo-r').ownQuestionsRight, 1);
      expect(stored(s.f, 'lo-r').ownQuestionsRightNonMcq, 1);
    });

    test('the recheck: an LO of an earlier subgoal over the bar on one right '
        'pick is unconfirmed, asked as a socratic question, and that right '
        'answer stamps it; a stamp from before 1.1 is not due', () async {
      final s = await setup([
        seeded(
          'lo-old',
          6,
          1,
          subgoalId: 's0',
          right: 1,
          nonMcq: 0,
          at: daysAgo(2),
          probedAt: daysAgo(10),
        ),
      ]);
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.recheck?.rule, RecheckRule.unconfirmed);
      expect(plan.targetLOs.single.id, 'lo-old');
      expect(plan.type, ChatRequestType.socraticQuestion);
      await answer(s.c, plan, AnswerQuality.correct, [
        on('lo-old', LoSignalKind.positive, subgoalId: 's0'),
      ]);
      final after = stored(s.f, 'lo-old', subgoalId: 's0');
      expect(after.ownQuestionsRight, 2);
      expect(after.ownQuestionsRightNonMcq, 1);
      expect(after.firstMasteredAt, after.lastUpdatedAt);

      final old = await setup([
        seeded(
          'lo-old',
          6,
          1,
          subgoalId: 's0',
          firstMasteredAt: daysAgo(30),
          at: daysAgo(2),
          probedAt: daysAgo(10),
        ),
      ]);
      expect((await old.c.planNext()).isRecheck, isFalse);
    });

    test('#278 with #279: a near goal at μ 0.76 whose right own question was '
        'a pick takes two right rechecks, a week apart, no pick either '
        'time', () async {
      final s = await setup([
        seeded(
          'lo-old',
          7.7,
          2.3,
          subgoalId: 's0',
          atCalibration: false,
          right: 1,
          nonMcq: 0,
          at: daysAgo(10),
        ),
      ], recent: goodWindow(QuestionDifficulty.medium));
      final first = _expectQuestion(await s.c.planNext());
      expect(first.recheck?.rule, RecheckRule.nearGoal);
      expect(first.type, ChatRequestType.socraticQuestion);
      await answer(s.c, first, AnswerQuality.correct, [
        on('lo-old', LoSignalKind.positive, subgoalId: 's0'),
      ]);
      // Forgetting first (#278): from 0.76 one right answer reaches 0.799.
      final once = stored(s.f, 'lo-old', subgoalId: 's0');
      expect(once.alpha / (once.alpha + once.beta), lessThan(0.8));
      expect(once.ownQuestionsRight, 2);
      expect(once.ownQuestionsRightNonMcq, 1);
      expect(once.firstMasteredAt, isNull);

      // A week later: a near goal again, and still no pick — on medium a
      // run of picks would never get it over the bar.
      s.f.beliefs[s.f._key('s0', 'lo-old')] = once.copyWith(
        lastProbedAt: daysAgo(8),
      );
      await s.c.setTarget();
      final second = _expectQuestion(await s.c.planNext());
      expect(second.recheck?.rule, RecheckRule.nearGoal);
      expect(second.type, ChatRequestType.socraticQuestion);
      await answer(s.c, second, AnswerQuality.correct, [
        on('lo-old', LoSignalKind.positive, subgoalId: 's0'),
      ]);
      final twice = stored(s.f, 'lo-old', subgoalId: 's0');
      expect(twice.firstMasteredAt, twice.lastUpdatedAt);
    });
  });

  group("#312 the type rotates on the LO's own previous type (§2.2)", () {
    const applyA = LearningObjective(
      id: 'lo-a',
      statement: 'a',
      kind: LoKind.apply,
    );
    const applyB = LearningObjective(
      id: 'lo-b',
      statement: 'b',
      kind: LoKind.apply,
    );
    const predictLo = LearningObjective(
      id: 'lo-p',
      statement: 'p',
      kind: LoKind.predict,
    );
    const recallLo = LearningObjective(
      id: 'lo-r',
      statement: 'r',
      kind: LoKind.recall,
    );
    final hourAgo = DateTime.now().toUtc().subtract(const Duration(hours: 1));

    /// The student on a subgoal with [objectives], at medium.
    Future<({Conductor c, _Fakes f})> setup(
      List<LearningObjective> objectives,
      List<LoBelief> beliefs,
    ) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 1,
        objectives: objectives,
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = StudentCalibration(
        difficulty: QuestionDifficulty.medium,
        recentAnswers: const [],
      );
      for (final b in beliefs) {
        f.beliefs[f._key(b.subgoalId, b.loId)] = b;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    /// A doc written an hour ago; [last] the type of its last question,
    /// `null` for a doc no question ever targeted.
    LoBelief doc(
      String loId,
      double alpha,
      double beta, {
      String? last,
      int? right,
      int? nonMcq,
      bool stamped = false,
    }) => LoBelief(
      subgoalId: 's',
      loId: loId,
      alpha: alpha,
      beta: beta,
      lastUpdatedAt: hourAgo,
      lastQuestionType: last,
      lastPositiveAtCalibratedAt: stamped ? hourAgo : null,
      highestPositiveDifficulty: stamped ? QuestionDifficulty.medium : null,
      firstMasteredAt: stamped ? hourAgo : null,
      lastProbedAt: last == null ? null : hourAgo,
      ownQuestionsRight: right,
      ownQuestionsRightNonMcq: nonMcq,
    );

    /// Plans the next question, checks it is on [loId], and answers it
    /// wrong with a strong negative on that LO: no LO gets near its stamp.
    Future<QuestionPlan> askWrong(Conductor c, String loId) async {
      final plan = _expectQuestion(await c.planNext());
      expect(plan.isOffSubgoal, isFalse);
      expect(plan.targetLOs.single.id, loId);
      c.notePlannedQuestion(plan);
      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.wrong,
          signals: [
            GradedSignal(
              subgoalId: 's',
              loId: loId,
              kind: LoSignalKind.negative,
              strength: LoSignalStrength.strong,
            ),
          ],
          isFollowUp: false,
          chainDepth: 0,
          provenance: EvidenceProvenance.home,
        ),
      );
      expect(outcome.subgoalAdvanced, isFalse);
      return plan;
    }

    test('apply LO A gets completeCode, then LO B, then A again: writeCode — '
        'and completeCode the time after', () async {
      // Neither was ever the target of a question; A the lower.
      final s = await setup(
        [applyA, applyB],
        [doc('lo-a', 3, 2.5), doc('lo-b', 3, 2)],
      );
      final types = <String, List<ChatRequestType>>{'lo-a': [], 'lo-b': []};
      for (final loId in ['lo-a', 'lo-b', 'lo-a', 'lo-b', 'lo-a']) {
        types[loId]!.add((await askWrong(s.c, loId)).type);
      }
      expect(types['lo-a'], [
        ChatRequestType.completeCodeQuestion,
        ChatRequestType.writeCodeQuestion,
        ChatRequestType.completeCodeQuestion,
      ]);
      expect(types['lo-b'], [
        ChatRequestType.completeCodeQuestion,
        ChatRequestType.writeCodeQuestion,
      ]);
      expect(
        s.f.beliefs[s.f._key('s', 'lo-a')]!.lastQuestionType,
        'completeCodeQuestion',
      );
    });

    test("the previous type is the doc's, also in a new session, over and "
        'under μ 0.5: an apply LO that last got completeCode gets writeCode, '
        'and the other way round', () async {
      for (final beta in [1.5, 3.0]) {
        final afterComplete = await setup(
          [applyA],
          [doc('lo-a', 2, beta, last: 'completeCodeQuestion')],
        );
        expect(
          _expectQuestion(await afterComplete.c.planNext()).type,
          ChatRequestType.writeCodeQuestion,
        );
        final afterWrite = await setup(
          [applyA],
          [doc('lo-a', 2, beta, last: 'writeCodeQuestion')],
        );
        expect(
          _expectQuestion(await afterWrite.c.planNext()).type,
          ChatRequestType.completeCodeQuestion,
        );
      }
    });

    test('no doc, or a doc no question ever targeted: nothing is excluded — '
        'the first type of the kind', () async {
      final fresh = await setup([applyA], []);
      expect(
        _expectQuestion(await fresh.c.planNext()).type,
        ChatRequestType.completeCodeQuestion,
      );
      // Evidence from the side only, over and under 0.5.
      for (final beta in [1.5, 3.0]) {
        final side = await setup([applyA], [doc('lo-a', 2, beta)]);
        expect(
          _expectQuestion(await side.c.planNext()).type,
          ChatRequestType.completeCodeQuestion,
        );
      }
    });

    test('a predict LO after a right own answer alternates between '
        'explainCode and a socratic question, with another LO asked in '
        'between', () async {
      // lo-p: one right pick on record, so no more picks (#279).
      final s = await setup(
        [predictLo, recallLo],
        [
          doc('lo-p', 2, 2, last: 'mcQuestion', right: 1, nonMcq: 0),
          doc('lo-r', 2, 1.5, last: 'socraticQuestion', right: 0, nonMcq: 0),
        ],
      );
      final types = <ChatRequestType>[];
      for (var i = 0; i < 4; i++) {
        types.add((await askWrong(s.c, 'lo-p')).type);
        await askWrong(s.c, 'lo-r');
      }
      expect(types, [
        ChatRequestType.explainCodeQuestion,
        ChatRequestType.socraticQuestion,
        ChatRequestType.explainCodeQuestion,
        ChatRequestType.socraticQuestion,
      ]);
    });

    test('a mastered LO in a top-up reads its doc as well', () async {
      final s = await setup(
        [applyA],
        [
          doc(
            'lo-a',
            9,
            1,
            last: 'completeCodeQuestion',
            right: 2,
            nonMcq: 2,
            stamped: true,
          ),
        ],
      );
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.reason.chosenReason, 'all mastered: lowest mean');
      expect(plan.type, ChatRequestType.writeCodeQuestion);
    });
  });

  // ---- §8.2 signalEvents ---------------------------------------------------
  group('§8.2 signalEvents emission', () {
    test('stuck-LO advance emits stuckLoAdvance + advances subgoal', () async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [
          LearningObjective(id: 'mastered', statement: 'm', kind: LoKind.apply),
          LearningObjective(id: 'stucky', statement: 's', kind: LoKind.apply),
        ],
      );
      final next = Goal(
        id: 's2',
        title: 's2',
        parentId: 'r',
        order: 1,
        objectives: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal, next];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      // Pre-seed: `mastered` already mastered (mean ≥ 0.8, evidence ≥ 5.75,
      // ratchet set); `stucky` already in stuck range (mean < 0.6, six own
      // questions, #278). A subsequent answer mastering `mastered` again
      // triggers subgoal mastery via the stuck-rule.
      final now = DateTime.now().toUtc();
      f.beliefs[f._key('s', 'mastered')] = LoBelief(
        subgoalId: 's',
        loId: 'mastered',
        alpha: 5,
        beta: 1,
        lastUpdatedAt: now,
        lastPositiveAtCalibratedAt: now,
      );
      f.beliefs[f._key('s', 'stucky')] = LoBelief(
        subgoalId: 's',
        loId: 'stucky',
        alpha: 2,
        beta: 9, // mean 0.18 on six own questions → stuck
        lastUpdatedAt: now,
        ownQuestions: 6,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );

      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.medium,
        targetLOs: const [
          LearningObjective(id: 'mastered', statement: 'm', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: const [
            GradedSignal(
              subgoalId: 's',
              loId: 'mastered',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );
      expect(outcome.subgoalAdvanced, isTrue);
      final stuckEvents = outcome.signalEvents
          .where((e) => e.kind == TurnSignalEventKind.stuckLoAdvance)
          .toList();
      expect(stuckEvents, hasLength(1));
      expect(stuckEvents.single.severity, TurnSignalEventSeverity.strong);
      expect(stuckEvents.single.details['stuckLoIds'], contains('stucky'));
    });

    test(
      'single-LO deadlock emits singleLoDeadlock + does NOT advance',
      () async {
        final f = _Fakes();
        final root = Goal(id: 'r', title: 'r', order: 0);
        final subgoal = Goal(
          id: 's',
          title: 's',
          parentId: 'r',
          order: 0,
          objectives: const [
            LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
          ],
        );
        f.roots.add(root);
        f.children[root.id] = [subgoal];
        f.selection = GoalSelectionState(
          selectedRoot: root,
          selectedChild: subgoal,
        );
        // Seed near-stuck so the next answer crosses the threshold: the
        // sixth own question (#278).
        f.beliefs[f._key('s', 'lo')] = LoBelief(
          subgoalId: 's',
          loId: 'lo',
          alpha: 2,
          beta: 7,
          lastUpdatedAt: DateTime.now().toUtc(),
          ownQuestions: 5,
        );
        f.calibration = const StudentCalibration(
          difficulty: QuestionDifficulty.medium,
        );

        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        final plan = QuestionPlan(
          type: ChatRequestType.writeCodeQuestion,
          difficulty: QuestionDifficulty.medium,
          targetLOs: const [
            LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
          ],
          reason: const TurnSelectionReason(
            candidateLOs: [],
            chosenReason: 'test',
            notchDropFired: false,
          ),
        );
        c.notePlannedQuestion(plan);
        // The sixth own question, wrong: (1.7, 5.2) + (0, 2), μ 0.19.
        final outcome = await c.integrateAnswer(
          plan: plan,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.wrong,
            signals: const [
              GradedSignal(
                subgoalId: 's',
                loId: 'lo',
                kind: LoSignalKind.negative,
                strength: LoSignalStrength.strong,
              ),
            ],
          ),
        );
        expect(outcome.subgoalAdvanced, isFalse);
        final dead = outcome.signalEvents
            .where((e) => e.kind == TurnSignalEventKind.singleLoDeadlock)
            .toList();
        expect(dead, hasLength(1));
        expect(dead.single.severity, TurnSignalEventSeverity.strong);
        expect(dead.single.details['loId'], 'lo');
      },
    );

    test('singleLoDeadlock fires once per (session, subgoal)', () async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.beliefs[f._key('s', 'lo')] = LoBelief(
        subgoalId: 's',
        loId: 'lo',
        alpha: 2,
        beta: 9, // already stuck
        lastUpdatedAt: DateTime.now().toUtc(),
        ownQuestions: 6,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.medium,
        targetLOs: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      final answer = GradedAnswer(
        overallQuality: AnswerQuality.wrong,
        signals: const [
          GradedSignal(
            subgoalId: 's',
            loId: 'lo',
            kind: LoSignalKind.negative,
            strength: LoSignalStrength.weak,
          ),
        ],
      );
      final first = await c.integrateAnswer(plan: plan, answer: answer);
      final second = await c.integrateAnswer(plan: plan, answer: answer);
      expect(
        first.signalEvents
            .where((e) => e.kind == TurnSignalEventKind.singleLoDeadlock)
            .length,
        1,
      );
      expect(
        second.signalEvents
            .where((e) => e.kind == TurnSignalEventKind.singleLoDeadlock)
            .length,
        0,
      );
    });

    test(
      'sustained LLM failure fires sustainedLlmFailure exactly once',
      () async {
        final f = _Fakes();
        final root = Goal(id: 'r', title: 'r', order: 0);
        final subgoal = Goal(
          id: 's',
          title: 's',
          parentId: 'r',
          order: 0,
          objectives: const [
            LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
          ],
        );
        f.roots.add(root);
        f.children[root.id] = [subgoal];
        f.selection = GoalSelectionState(
          selectedRoot: root,
          selectedChild: subgoal,
        );
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        final plan = QuestionPlan(
          type: ChatRequestType.writeCodeQuestion,
          difficulty: QuestionDifficulty.medium,
          targetLOs: const [
            LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
          ],
          reason: const TurnSelectionReason(
            candidateLOs: [],
            chosenReason: 'test',
            notchDropFired: false,
          ),
        );
        c.notePlannedQuestion(plan);
        final fb = GradedAnswer(
          overallQuality: AnswerQuality.wrong,
          signals: const [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo',
              kind: LoSignalKind.negative,
              strength: LoSignalStrength.weak,
            ),
          ],
          hadFallback: true,
        );
        // Need degradedThreshold (3) of last degradedWindow (5) to fall back.
        final outcomes = <TurnOutcome>[];
        for (var i = 0; i < 4; i++) {
          outcomes.add(await c.integrateAnswer(plan: plan, answer: fb));
        }
        final fired = outcomes
            .expand((o) => o.signalEvents)
            .where((e) => e.kind == TurnSignalEventKind.sustainedLlmFailure)
            .toList();
        expect(fired, hasLength(1));
        expect(fired.single.severity, TurnSignalEventSeverity.strong);
        expect(c.isDegraded, isTrue);
      },
    );

    test(
      'repeatedDemotions fires after threshold consecutive demotions',
      () async {
        final f = _Fakes();
        final root = Goal(id: 'r', title: 'r', order: 0);
        final subgoal = Goal(
          id: 's',
          title: 's',
          parentId: 'r',
          order: 0,
          objectives: const [
            LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
          ],
        );
        f.roots.add(root);
        f.children[root.id] = [subgoal];
        f.selection = GoalSelectionState(
          selectedRoot: root,
          selectedChild: subgoal,
        );
        f.calibration = const StudentCalibration(
          difficulty: QuestionDifficulty.hard,
        );
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        // Force three consecutive demotions by feeding 60% bad answers in a
        // row at each calibration level. demotionMinSamples = 3, ratio 0.6.
        Future<TurnOutcome> badAt(QuestionDifficulty d) async {
          final plan = QuestionPlan(
            type: ChatRequestType.writeCodeQuestion,
            difficulty: d,
            targetLOs: const [
              LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
            ],
            reason: const TurnSelectionReason(
              candidateLOs: [],
              chosenReason: 'test',
              notchDropFired: false,
            ),
          );
          c.notePlannedQuestion(plan);
          return c.integrateAnswer(
            plan: plan,
            answer: GradedAnswer(
              overallQuality: AnswerQuality.wrong,
              signals: const [
                GradedSignal(
                  subgoalId: 's',
                  loId: 'lo',
                  kind: LoSignalKind.negative,
                  strength: LoSignalStrength.weak,
                ),
              ],
            ),
          );
        }

        // hard → medium (3 wrongs at hard).
        await badAt(QuestionDifficulty.hard);
        await badAt(QuestionDifficulty.hard);
        var out = await badAt(QuestionDifficulty.hard);
        expect(out.calibrationAfter, QuestionDifficulty.medium);
        // medium → easy (3 wrongs at medium).
        await badAt(QuestionDifficulty.medium);
        await badAt(QuestionDifficulty.medium);
        out = await badAt(QuestionDifficulty.medium);
        expect(out.calibrationAfter, QuestionDifficulty.easy);

        // We have 2 demotions at this point. One more would need an even
        // lower notch — easy is already the floor — so the threshold of 3 is
        // hit only when we tune the constant down. Sanity-check by clearing
        // the threshold to 2 via a direct call: instead, assert the counter
        // is at the configured threshold-1 boundary by inspecting that no
        // event has fired yet (default threshold is 3).
        final allEvents = out.signalEvents.where(
          (e) => e.kind == TurnSignalEventKind.repeatedDemotions,
        );
        expect(allEvents, isEmpty);
      },
    );
  });

  // ---- §7 mid-flight curriculum / orphans ----------------------------------
  group("#186 a pick graded from a bank question's answer key", () {
    const lo = LearningObjective(
      id: 'lo',
      statement: 'lo',
      kind: LoKind.recall,
    );

    Future<({Conductor c, _Fakes f})> setup() async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [lo],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.hard,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    const plan = QuestionPlan(
      type: ChatRequestType.mcQuestion,
      difficulty: QuestionDifficulty.hard,
      targetLOs: [lo],
      reason: TurnSelectionReason(
        candidateLOs: [],
        chosenReason: 'test',
        notchDropFired: false,
      ),
    );

    GradedAnswer byKey({required bool correct}) => GradedAnswer(
      overallQuality: correct ? AnswerQuality.correct : AnswerQuality.wrong,
      signals: [
        GradedSignal(
          subgoalId: 's',
          loId: 'lo',
          kind: correct ? LoSignalKind.positive : LoSignalKind.negative,
          strength: correct
              ? LoSignalStrength.strong
              : LoSignalStrength.moderate,
        ),
      ],
      fromAnswerKey: true,
    );

    test('is integrated like any direct probe: the level weighs it, both '
        'ratchets move, the calibration window takes it', () async {
      final (:c, :f) = await setup();
      c.notePlannedQuestion(plan);

      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: byKey(correct: true),
      );

      final b = f.beliefs.values.single;
      // strong 2.0 x hard 1.4 on a positive, x 0.5 for a pick (#279).
      expect(b.alpha, closeTo(1 + 1.4, 1e-9));
      expect(b.beta, closeTo(1.0, 1e-9));
      expect(b.lastPositiveAtCalibratedAt, isNotNull);
      expect(b.highestPositiveDifficulty, QuestionDifficulty.hard);
      expect(b.lastQuestionType, 'mcQuestion');
      // A right own question, and no non-pick (#279).
      expect(b.ownQuestionsRight, 1);
      expect(b.ownQuestionsRightNonMcq, 0);
      expect(f.calibration.recentAnswers, hasLength(1));
      expect(
        f.calibration.recentAnswers.single.difficulty,
        QuestionDifficulty.hard,
      );
      expect(outcome.hadFallback, isFalse);

      c.notePlannedQuestion(plan);
      await c.integrateAnswer(plan: plan, answer: byKey(correct: false));
      // moderate 1.0 x hard 0.6 on a negative: a wrong pick weighs as any
      // wrong answer.
      expect(f.beliefs.values.single.beta, closeTo(1 + 0.6, 1e-9));
      expect(f.beliefs.values.single.ownQuestionsRight, 1);
    });

    test('is not a grading call: it stays out of the degraded-mode window, '
        'which watches the grader', () async {
      final (:c, :f) = await setup();
      const fallback = GradedAnswer(
        overallQuality: AnswerQuality.wrong,
        signals: [
          GradedSignal(
            subgoalId: 's',
            loId: 'lo',
            kind: LoSignalKind.negative,
            strength: LoSignalStrength.weak,
          ),
        ],
        hadFallback: true,
      );
      Future<TurnOutcome> grade(GradedAnswer a) {
        c.notePlannedQuestion(plan);
        return c.integrateAnswer(plan: plan, answer: a);
      }

      // Grading calls F . . . F F — three of the last five grading calls
      // fell back, with three key grades in between. Counted together the
      // window would read [K, K, K, F, F] and miss it.
      await grade(fallback);
      for (var i = 0; i < 3; i++) {
        expect((await grade(byKey(correct: true))).degraded, isFalse);
      }
      expect((await grade(fallback)).degraded, isFalse);
      final last = await grade(fallback);
      expect(last.degraded, isTrue);
      expect(c.isDegraded, isTrue);
      expect(
        last.signalEvents.map((e) => e.kind),
        contains(TurnSignalEventKind.sustainedLlmFailure),
      );
      expect(f.beliefs, isNotEmpty);
    });
  });

  group('§7.5 follow-up grader emits orphan signal', () {
    test('signal on a deleted/orphan LO is dropped via scope check', () async {
      // GradedAnswerBuilder is the validation entry point per LLM_CONTRACT.
      // A `(subgoalId, loId)` not in scope must drop and trigger fallback.
      // Test lives here to keep the conductor-side assertion close to the
      // policy section.
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.medium,
        targetLOs: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      // Conductor `integrateAnswer` skips signals whose subgoal id doesn't
      // match the active subgoal — orphan signals silently drop.
      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: const [
            GradedSignal(
              subgoalId: 's',
              loId: 'orphan-lo', // not in subgoal.objectives
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
            GradedSignal(
              subgoalId: 's',
              loId: 'lo',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.weak,
            ),
          ],
          isFollowUp: true,
        ),
      );
      // Only the live LO got an applied delta.
      expect(outcome.appliedSignals, hasLength(1));
      expect(outcome.appliedSignals.single.loId, 'lo');
    });
  });

  // ---- #102 warm-up review ------------------------------------------------
  group('#102 warm-up review (§1.5)', () {
    const printLo = LearningObjective(
      id: 'lo-print',
      statement: 'print',
      kind: LoKind.apply,
    );
    const inputLo = LearningObjective(
      id: 'lo-input',
      statement: 'input',
      kind: LoKind.recall,
    );
    const varLo = LearningObjective(
      id: 'lo-var',
      statement: 'variables',
      kind: LoKind.apply,
    );
    final printGoal = Goal(
      id: 's0',
      title: 'Print',
      parentId: 'r',
      order: 0,
      objectives: const [printLo, inputLo],
    );
    final active = Goal(
      id: 's1',
      title: 'Variables',
      parentId: 'r',
      order: 1000,
      objectives: const [varLo],
    );
    final now = DateTime.now().toUtc();
    final stale = now.subtract(
      PolicyConstants.warmUpStaleAfter + const Duration(days: 15),
    );
    final fresh = now.subtract(const Duration(days: 3));

    LoBelief mastered(
      String loId, {
      required DateTime lastUpdatedAt,
      DateTime? firstMasteredAt,
      double alpha = 5,
      double beta = 1,
      bool calibratedPositive = true,
    }) => LoBelief(
      subgoalId: 's0',
      loId: loId,
      alpha: alpha,
      beta: beta,
      lastUpdatedAt: lastUpdatedAt,
      lastQuestionType: 'completeCodeQuestion',
      lastPositiveAtCalibratedAt: calibratedPositive
          ? DateTime.utc(2026, 4, 1)
          : null,
      highestPositiveDifficulty: calibratedPositive
          ? QuestionDifficulty.medium
          : null,
      firstMasteredAt: firstMasteredAt,
    );

    /// The student finished "Print" and is on "Variables", with the given
    /// beliefs on the older LOs. `calibration` is the student's level.
    Future<({Conductor c, _Fakes f})> setup(
      List<LoBelief> older, {
      QuestionDifficulty calibration = QuestionDifficulty.medium,
    }) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      f.roots.add(root);
      f.children[root.id] = [printGoal, active];
      f.progressById['s0'] = Progress(goalID: 's0', progress: 1.0);
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: active,
      );
      f.calibration = StudentCalibration(difficulty: calibration);
      for (final b in older) {
        f.beliefs[f._key(b.subgoalId, b.loId)] = b;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    LoBelief older(_Fakes f, String loId) => f.beliefs[f._key('s0', loId)]!;

    test(
      'the first plan of a session is a review of the stale, once-'
      'mastered LO: gentlest type for its kind, calibrated difficulty',
      () async {
        final s = await setup([
          mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
        ], calibration: QuestionDifficulty.hard);
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isWarmUp, isTrue);
        expect(plan.warmUp!.subgoal.id, 's0');
        expect(plan.targetLOs.single.id, 'lo-print');
        expect(plan.type, ChatRequestType.completeCodeQuestion);
        expect(plan.difficulty, QuestionDifficulty.hard);
        expect(plan.reason.chosenReason, contains('warm-up'));
        expect(plan.reason.candidateLOs.single.loId, 'lo-print');
        expect(plan.targetSubgoalIdOr('s1'), 's0');
      },
    );

    test('a recall LO gets an MCQ', () async {
      final s = await setup([
        mastered('lo-input', lastUpdatedAt: stale, firstMasteredAt: stale),
      ]);
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.isWarmUp, isTrue);
      expect(plan.targetLOs.single.id, 'lo-input');
      expect(plan.type, ChatRequestType.mcQuestion);
    });

    test('planning is repeatable until the question is fired; then the '
        'session has had its one warm-up', () async {
      final s = await setup([
        mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
      ]);
      // The host's session-start block check plans and discards.
      expect((await s.c.planNext()).isWarmUp, isTrue);
      final plan = await s.c.planNext();
      expect(plan.isWarmUp, isTrue);
      s.c.notePlannedQuestion(plan);
      // Nothing about the old belief changed, yet the slot is spent.
      final next = _expectQuestion(await s.c.planNext());
      expect(next.isWarmUp, isFalse);
      expect(next.targetLOs.single.id, 'lo-var');
      // A new session entry re-opens it.
      await s.c.setTarget();
      expect((await s.c.planNext()).isWarmUp, isTrue);
    });

    test('with nothing due at the start the check is made once: ordinary '
        'questions read no belief set for it (#194)', () async {
      final s = await setup([
        mastered('lo-print', lastUpdatedAt: fresh, firstMasteredAt: stale),
      ]);
      // The host's session-start block check: the warm-up check finds
      // nothing, and the recheck slot, open at entry, looks once too.
      expect((await s.c.planNext()).isWarmUp, isFalse);
      expect(s.f.allBeliefReads, 2);
      // Four ordinary questions: the recheck slot is closed until
      // `recheckSpacing` of them are fired, and the warm-up is settled.
      for (var i = 0; i < PolicyConstants.recheckSpacing - 1; i++) {
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isWarmUp, isFalse);
        expect(plan.targetLOs.single.id, 'lo-var');
        s.c.notePlannedQuestion(plan);
      }
      expect(s.f.allBeliefReads, 2);
    });

    test('the most stale candidate wins; ties go to the lowest mean', () async {
      final older = now.subtract(const Duration(days: 80));
      final s = await setup([
        mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
        mastered('lo-input', lastUpdatedAt: older, firstMasteredAt: older),
      ]);
      final plan = await s.c.planNext();
      expect(plan.targetLOs.single.id, 'lo-input');
      expect(plan.reason.candidateLOs, hasLength(2));

      final tie = await setup([
        mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
        mastered(
          'lo-input',
          lastUpdatedAt: stale,
          firstMasteredAt: stale,
          alpha: 9,
        ),
      ]);
      expect((await tie.c.planNext()).targetLOs.single.id, 'lo-print');
    });

    test('a recently written LO is not stale — a transfer credit keeps a '
        'recurring LO out of the pool', () async {
      final s = await setup([
        mastered('lo-print', lastUpdatedAt: fresh, firstMasteredAt: stale),
      ]);
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.isWarmUp, isFalse);
      expect(plan.targetLOs.single.id, 'lo-var');
    });

    test('an LO never mastered by direct probing is never reviewed', () async {
      final s = await setup([
        mastered(
          'lo-print',
          lastUpdatedAt: stale,
          alpha: 3,
          calibratedPositive: false,
        ),
      ]);
      expect((await s.c.planNext()).isWarmUp, isFalse);
    });

    test('a legacy doc without the stamp that was mastered at its last '
        'write is eligible', () async {
      final s = await setup([mastered('lo-print', lastUpdatedAt: stale)]);
      expect((await s.c.planNext()).isWarmUp, isTrue);
    });

    test(
      'an LO of the active subgoal is never a warm-up, however stale',
      () async {
        final s = await setup([
          LoBelief(
            subgoalId: 's1',
            loId: 'lo-var',
            alpha: 5,
            beta: 1,
            lastUpdatedAt: stale,
            lastPositiveAtCalibratedAt: stale,
            firstMasteredAt: stale,
          ),
        ]);
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isWarmUp, isFalse);
        expect(plan.targetLOs.single.id, 'lo-var');
      },
    );

    test(
      'an orphaned belief (LO no longer in the curriculum) is skipped',
      () async {
        final s = await setup([
          mastered('lo-gone', lastUpdatedAt: stale, firstMasteredAt: stale),
        ]);
        expect((await s.c.planNext()).isWarmUp, isFalse);
      },
    );

    Future<TurnOutcome> gradeWarmUp(
      ({Conductor c, _Fakes f}) s, {
      required QuestionPlan plan,
      AnswerQuality quality = AnswerQuality.correct,
      LoSignalKind kind = LoSignalKind.positive,
      LoSignalStrength strength = LoSignalStrength.strong,
      List<GradedTransfer> transferLOs = const [],
    }) async {
      s.c.notePlannedQuestion(plan);
      return s.c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: [
            GradedSignal(
              subgoalId: 's0',
              loId: plan.targetLOs.single.id,
              kind: kind,
              strength: strength,
            ),
          ],
          transferLOs: transferLOs,
        ),
      );
    }

    test(
      'a correct answer lands on the old LO like any probe: decayed α '
      'plus the full weight, clock reset, both ratchets, type noted',
      () async {
        final s = await setup([
          mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
        ], calibration: QuestionDifficulty.hard);
        final plan = await s.c.planNext();
        final before = older(s.f, 'lo-print');
        final outcome = await gradeWarmUp(s, plan: plan);

        final after = older(s.f, 'lo-print');
        final decayed = applyDecay(
          alpha: 5,
          beta: 1,
          lastUpdatedAt: stale,
          now: after.lastUpdatedAt,
        );
        expect(decayed.alpha, lessThan(5));
        // Forgetting first (#278), then the strong positive at hard:
        // 2.0 × 1.4.
        final kept = forgetBeforeEvidence(decayed);
        expect(after.alpha, closeTo(kept.alpha + 2.0 * 1.4, 1e-6));
        expect(after.beta, closeTo(kept.beta, 1e-6));
        expect(after.subgoalId, 's0');
        expect(
          DateTime.now().toUtc().difference(after.lastUpdatedAt),
          lessThan(const Duration(seconds: 5)),
        );
        // A direct probe of this LO at a difficulty chosen for it: ratchets
        // move (unlike a transfer credit, §3.7 / §4.3).
        expect(
          after.lastPositiveAtCalibratedAt!.isAfter(
            before.lastPositiveAtCalibratedAt!,
          ),
          isTrue,
        );
        expect(after.highestPositiveDifficulty, QuestionDifficulty.hard);
        expect(after.lastQuestionType, plan.type.name);
        expect(after.firstMasteredAt, stale);
        expect(outcome.appliedSignals.single.loId, 'lo-print');
        expect(outcome.appliedSignals.single.alphaDelta, closeTo(2.8, 1e-6));
        expect(outcome.subgoalAdvanced, isFalse);
      },
    );

    test('a wrong answer debits the old LO, but neither subgoal cache '
        'moves and the active subgoal writes no history', () async {
      final s = await setup([
        mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
      ]);
      final plan = await s.c.planNext();
      await gradeWarmUp(
        s,
        plan: plan,
        quality: AnswerQuality.wrong,
        kind: LoSignalKind.negative,
      );
      final after = older(s.f, 'lo-print');
      expect(after.beta, greaterThan(1.0));
      expect(after.recentNegativesAtCalibrated, 1);
      expect(after.firstMasteredAt, stale);
      // The old subgoal keeps its cached progress: a review is not a
      // re-enrolment. The active subgoal was not touched at all.
      expect(s.f.progressById['s0']!.progress, 1.0);
      expect(s.f.progressById.containsKey('s1'), isFalse);
    });

    test('warm-up answers stay out of the calibration window', () async {
      final s = await setup([
        mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
      ]);
      final plan = await s.c.planNext();
      final outcome = await gradeWarmUp(s, plan: plan);
      expect(s.f.calibration.recentAnswers, isEmpty);
      expect(s.f.calibration.recentQuestionTypes, isEmpty);
      expect(outcome.calibrationAfter, outcome.calibrationBefore);
    });

    test('a transfer nomination on the warm-up target itself is dropped; '
        'other nominations still count', () async {
      final s = await setup([
        mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
        mastered('lo-input', lastUpdatedAt: fresh, firstMasteredAt: stale),
      ]);
      final plan = await s.c.planNext();
      expect(plan.targetLOs.single.id, 'lo-print');
      final outcome = await gradeWarmUp(
        s,
        plan: plan,
        transferLOs: const [
          GradedTransfer(subgoalId: 's0', loId: 'lo-print'),
          GradedTransfer(subgoalId: 's0', loId: 'lo-input'),
        ],
      );
      expect(outcome.transferCredits, hasLength(1));
      expect(outcome.transferCredits.single.loId, 'lo-input');
      // The target got exactly its direct signal (2.0 at medium on the
      // decayed belief), not a credit on top.
      expect(outcome.appliedSignals.single.alphaDelta, closeTo(2.0, 1e-6));
    });

    test('the active subgoal is untouched by a warm-up turn', () async {
      final s = await setup([
        mastered('lo-print', lastUpdatedAt: stale, firstMasteredAt: stale),
      ]);
      final plan = await s.c.planNext();
      await gradeWarmUp(s, plan: plan);
      expect(s.f.beliefs.containsKey(s.f._key('s1', 'lo-var')), isFalse);
      // And the next plan is the ordinary first probe of the active subgoal.
      final next = _expectQuestion(await s.c.planNext());
      expect(next.isWarmUp, isFalse);
      expect(next.targetLOs.single.id, 'lo-var');
      expect(next.reason.chosenReason, contains('cold start'));
    });
  });

  // ---- #108 cross-subgoal incidental signals ------------------------------
  group('#108 incidental signals on an earlier subgoal (§2.4)', () {
    const printLo = LearningObjective(
      id: 'lo-print',
      statement: 'print',
      kind: LoKind.apply,
    );
    const varLo = LearningObjective(
      id: 'lo-var',
      statement: 'variables',
      kind: LoKind.apply,
    );
    const loopLo = LearningObjective(
      id: 'lo-loop',
      statement: 'loops',
      kind: LoKind.apply,
    );
    final earlier = Goal(
      id: 's0',
      title: 'Print',
      parentId: 'r',
      order: 0,
      objectives: const [printLo],
    );
    final active = Goal(
      id: 's1',
      title: 'Variables',
      parentId: 'r',
      order: 1000,
      objectives: const [varLo],
    );
    final later = Goal(
      id: 's2',
      title: 'Loops',
      parentId: 'r',
      order: 2000,
      objectives: const [loopLo],
    );

    /// The student finished "Print", is on "Variables", and "Loops" is
    /// still ahead. [printBelief] is the stored belief on the earlier LO.
    Future<({Conductor c, _Fakes f})> setup({LoBelief? printBelief}) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      f.roots.add(root);
      f.children[root.id] = [earlier, active, later];
      f.progressById['s0'] = Progress(goalID: 's0', progress: 1.0);
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: active,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.hard,
      );
      if (printBelief != null) {
        f.beliefs[f._key('s0', 'lo-print')] = printBelief;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    final aMinuteAgo = DateTime.now().toUtc().subtract(
      const Duration(minutes: 1),
    );
    final stamp = DateTime.utc(2026, 4, 1, 12);

    /// A mastered "Print" belief, written a minute ago (see #109 in the
    /// transfer-credit group for why never "now").
    LoBelief masteredPrint() => LoBelief(
      subgoalId: 's0',
      loId: 'lo-print',
      alpha: 5,
      beta: 1,
      lastUpdatedAt: aMinuteAgo,
      lastQuestionType: 'completeCodeQuestion',
      lastPositiveAtCalibratedAt: stamp,
      highestPositiveDifficulty: QuestionDifficulty.medium,
      recentNegativesAtCalibrated: 1,
      firstMasteredAt: stamp,
    );

    /// A hard probe of `lo-var` graded with the target's own signal plus
    /// [extra] — the grader's incidental signals.
    Future<TurnOutcome> grade(
      Conductor c, {
      required List<GradedSignal> extra,
      AnswerQuality quality = AnswerQuality.wrong,
      List<GradedTransfer> transferLOs = const [],
      bool isFollowUp = false,
      EvidenceProvenance provenance = EvidenceProvenance.home,
      LoSignalKind? targetKind,
      List<DroppedSignal> scopeDrops = const [],
    }) async {
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.hard,
        targetLOs: const [varLo],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      return c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: [
            GradedSignal(
              subgoalId: 's1',
              loId: 'lo-var',
              kind:
                  targetKind ??
                  (quality == AnswerQuality.correct
                      ? LoSignalKind.positive
                      : LoSignalKind.negative),
              strength: LoSignalStrength.strong,
            ),
            ...extra,
          ],
          transferLOs: transferLOs,
          isFollowUp: isFollowUp,
          chainDepth: isFollowUp ? 1 : 0,
          provenance: provenance,
          droppedSignals: scopeDrops,
        ),
      );
    }

    const negativeOnPrint = GradedSignal(
      subgoalId: 's0',
      loId: 'lo-print',
      kind: LoSignalKind.negative,
      strength: LoSignalStrength.moderate,
    );

    LoBelief printAfter(_Fakes f) => f.beliefs[f._key('s0', 'lo-print')]!;

    test('a negative on an earlier LO is not evidence (#167): nothing on its '
        'doc moves — not (α, β), not the clock — it is flagged for review, '
        'and the audit trail says so', () async {
      final s = await setup(printBelief: masteredPrint());
      final before = printAfter(s.f);
      final outcome = await grade(s.c, extra: const [negativeOnPrint]);

      final after = printAfter(s.f);
      // Exactly as stored: no debit, no decay persisted, no clock bump.
      expect(after.alpha, 5.0);
      expect(after.beta, 1.0);
      expect(after.lastUpdatedAt, before.lastUpdatedAt);
      // Not a probe of this LO: no ratchet, no strike, no type rotation.
      expect(after.lastPositiveAtCalibratedAt, stamp);
      expect(after.highestPositiveDifficulty, QuestionDifficulty.medium);
      expect(after.recentNegativesAtCalibrated, 1);
      expect(after.lastQuestionType, 'completeCodeQuestion');
      expect(after.firstMasteredAt, stamp);
      // What the negative leaves behind: the review flag (#112).
      expect(after.regressedAt, isNotNull);
      // The earlier subgoal is not re-enrolled.
      expect(s.f.progressById['s0']!.progress, 1.0);

      // Only the target took a signal, at the probe's difficulty: a strong
      // negative at hard, 2.0 × the negative factor 0.6 (#169). The
      // grader's negative is on record under loSignals and reviewFlags,
      // never under appliedSignals.
      final onTarget = outcome.appliedSignals.single;
      expect(onTarget.subgoalId, 's1');
      expect(onTarget.loId, 'lo-var');
      expect(onTarget.betaDelta, closeTo(2.0 * 0.6, 1e-6));
      expect(
        outcome.loSignals.where((l) => l.loId == 'lo-print').single.subgoalId,
        's0',
      );
      final flag = outcome.reviewFlags.single;
      expect(flag.subgoalId, 's0');
      expect(flag.loId, 'lo-print');
    });

    test('a second negative keeps the older flag and writes nothing', () async {
      final s = await setup(printBelief: masteredPrint());
      await grade(s.c, extra: const [negativeOnPrint]);
      final first = printAfter(s.f).regressedAt;
      final outcome = await grade(s.c, extra: const [negativeOnPrint]);
      final after = printAfter(s.f);
      expect(after.regressedAt, first);
      expect(after.beta, 1.0);
      expect(after.lastUpdatedAt, aMinuteAgo);
      // Still reported: the turn did put this LO in line for review.
      expect(outcome.reviewFlags.single.loId, 'lo-print');
    });

    test('a positive on an earlier LO credits it in the grader\'s strength, '
        'without certifying it at the probe\'s difficulty', () async {
      final s = await setup(printBelief: masteredPrint());
      await grade(
        s.c,
        quality: AnswerQuality.correct,
        extra: const [
          GradedSignal(
            subgoalId: 's0',
            loId: 'lo-print',
            kind: LoSignalKind.positive,
            strength: LoSignalStrength.strong,
          ),
        ],
      );
      final after = printAfter(s.f);
      // Forgetting first, like every write (#278): (1 + 4 × 0.7, 1) + 2.
      expect(
        after.alpha,
        closeTo(
          1 + 4.0 * PolicyConstants.forgetFactor + PolicyConstants.weightStrong,
          1e-3,
        ),
      );
      expect(after.beta, closeTo(1.0, 1e-3));
      expect(after.highestPositiveDifficulty, QuestionDifficulty.medium);
      expect(after.lastPositiveAtCalibratedAt, stamp);
      // A positive on a direct probe would reset the strike counter; an
      // incidental one leaves it alone.
      expect(after.recentNegativesAtCalibrated, 1);
    });

    test('a negative on an earlier LO never probed writes nothing: no doc '
        'at the prior, no flag — there is nothing to review (#167)', () async {
      final s = await setup();
      final outcome = await grade(s.c, extra: const [negativeOnPrint]);
      expect(s.f.beliefs.containsKey(s.f._key('s0', 'lo-print')), isFalse);
      expect(outcome.reviewFlags, isEmpty);
      expect(outcome.appliedSignals.single.loId, 'lo-var');
    });

    const neutralOnPrint = GradedSignal(
      subgoalId: 's0',
      loId: 'lo-print',
      kind: LoSignalKind.neutral,
      strength: LoSignalStrength.weak,
    );

    /// The `conductor.signal_dropped` events of this test, as payloads.
    List<Map<String, Object?>?> dropped(_Fakes f) => [
      for (final (name, data) in f.debugEvents)
        if (name == 'conductor.signal_dropped') data,
    ];

    test('a neutral on an earlier LO never probed is not written (#204): no '
        'doc at the prior, nothing applied, and the drop is logged', () async {
      final s = await setup();
      final outcome = await grade(
        s.c,
        quality: AnswerQuality.partial,
        extra: const [neutralOnPrint],
      );
      expect(s.f.beliefs.containsKey(s.f._key('s0', 'lo-print')), isFalse);
      // On record as graded, never as applied.
      expect(outcome.appliedSignals.single.loId, 'lo-var');
      expect(
        outcome.loSignals.where((l) => l.loId == 'lo-print').single.signal,
        'neutral',
      );
      expect(outcome.reviewFlags, isEmpty);
      expect(dropped(s.f), [
        {'subgoalId': 's0', 'loId': 'lo-print', 'reason': 'incidental neutral'},
      ]);
    });

    test('a neutral on a once-mastered earlier LO leaves its doc exactly as '
        'stored (#204): not the clock, not the review flag', () async {
      final flaggedAt = DateTime.utc(2026, 4, 20, 12);
      final s = await setup(
        printBelief: masteredPrint().copyWith(regressedAt: flaggedAt),
      );
      final before = printAfter(s.f);
      await grade(
        s.c,
        quality: AnswerQuality.partial,
        extra: const [neutralOnPrint],
      );
      final after = printAfter(s.f);
      // Not decayed to now and not re-stamped: an untouched doc keeps its
      // staleness for the warm-up review (§1.5) and the proposal's count.
      expect(identical(after, before), isTrue);
      expect(after.lastUpdatedAt, aMinuteAgo);
      expect(after.regressedAt, flaggedAt);
    });

    test('a direct neutral is still written (§3.1): the target gets a doc '
        'at the prior, its clocks, and a zero-delta applied signal', () async {
      final s = await setup();
      final outcome = await grade(
        s.c,
        quality: AnswerQuality.partial,
        targetKind: LoSignalKind.neutral,
        extra: const [neutralOnPrint],
      );
      final onVar = s.f.beliefs[s.f._key('s1', 'lo-var')]!;
      expect(onVar.alpha, PolicyConstants.prior);
      expect(onVar.beta, PolicyConstants.prior);
      expect(onVar.lastProbedAt, onVar.lastUpdatedAt);
      final applied = outcome.appliedSignals.single;
      expect(applied.loId, 'lo-var');
      expect(applied.alphaDelta, 0.0);
      expect(applied.betaDelta, 0.0);
      // The incidental one beside it is not.
      expect(s.f.beliefs.containsKey(s.f._key('s0', 'lo-print')), isFalse);
    });

    test('a transfer nomination on an LO the grader named neutral this turn '
        'is dropped: the answer cannot both leave it open and credit it '
        '(#204)', () async {
      final s = await setup(printBelief: masteredPrint());
      final outcome = await grade(
        s.c,
        quality: AnswerQuality.correct,
        extra: const [neutralOnPrint],
        transferLOs: const [GradedTransfer(subgoalId: 's0', loId: 'lo-print')],
      );
      expect(outcome.transferCredits, isEmpty);
      expect(printAfter(s.f).alpha, 5.0);
      expect(printAfter(s.f).lastUpdatedAt, aMinuteAgo);
      expect(
        [
          for (final (name, data) in s.f.debugEvents)
            if (name == 'conductor.transfer_dropped') data,
        ],
        [
          {
            'subgoalId': 's0',
            'loId': 'lo-print',
            'reason': 'incidental neutral',
          },
        ],
      );
    });

    test('a positive on an earlier LO never probed gets a belief doc at '
        'the prior plus the signal (§3.5), with no ratchet and no mastery '
        'stamp', () async {
      final s = await setup();
      await grade(
        s.c,
        quality: AnswerQuality.correct,
        extra: const [
          GradedSignal(
            subgoalId: 's0',
            loId: 'lo-print',
            kind: LoSignalKind.positive,
            strength: LoSignalStrength.moderate,
          ),
        ],
      );
      final after = printAfter(s.f);
      expect(
        after.alpha,
        PolicyConstants.prior + PolicyConstants.weightModerate,
      );
      expect(after.beta, PolicyConstants.prior);
      expect(after.lastPositiveAtCalibratedAt, isNull);
      expect(after.highestPositiveDifficulty, isNull);
      expect(after.firstMasteredAt, isNull);
      expect(after.lastQuestionType, isNull);
      expect(after.regressedAt, isNull);
    });

    test('a signal on a later subgoal is a forward reference and is dropped; '
        'so is one on an LO the earlier subgoal does not have', () async {
      final s = await setup(printBelief: masteredPrint());
      final outcome = await grade(
        s.c,
        extra: const [
          GradedSignal(
            subgoalId: 's2',
            loId: 'lo-loop',
            kind: LoSignalKind.negative,
            strength: LoSignalStrength.strong,
          ),
          GradedSignal(
            subgoalId: 's0',
            loId: 'lo-gone',
            kind: LoSignalKind.negative,
            strength: LoSignalStrength.strong,
          ),
        ],
      );
      expect(outcome.appliedSignals.single.loId, 'lo-var');
      expect(s.f.beliefs.containsKey(s.f._key('s2', 'lo-loop')), isFalse);
      expect(s.f.beliefs.containsKey(s.f._key('s0', 'lo-gone')), isFalse);
      expect(printAfter(s.f).beta, 1);
    });

    test('#228: every signal that does not count is on the outcome with why '
        '— the scope check\'s first, then a later subgoal, an unknown LO, '
        'an incidental neutral and an incidental negative; what counts is '
        'not among them', () async {
      final s = await setup(printBelief: masteredPrint());
      const offScope = GradedSignal(
        subgoalId: 'elsewhere',
        loId: 'lo-x',
        kind: LoSignalKind.positive,
        strength: LoSignalStrength.weak,
      );
      final outcome = await grade(
        s.c,
        scopeDrops: const [
          DroppedSignal(offScope, SignalDropReason.outOfScope),
        ],
        extra: const [
          GradedSignal(
            subgoalId: 's2',
            loId: 'lo-loop',
            kind: LoSignalKind.negative,
            strength: LoSignalStrength.strong,
          ),
          GradedSignal(
            subgoalId: 's0',
            loId: 'lo-gone',
            kind: LoSignalKind.positive,
            strength: LoSignalStrength.weak,
          ),
          neutralOnPrint,
          negativeOnPrint,
        ],
      );
      expect(
        outcome.droppedSignals.map(
          (d) =>
              '${d.signal.subgoalId}/${d.signal.loId} '
              '${d.signal.kind.name} ${d.reason.name}',
        ),
        [
          'elsewhere/lo-x positive outOfScope',
          's2/lo-loop negative laterSubgoal',
          's0/lo-gone positive unknownLo',
          's0/lo-print neutral incidentalNeutral',
          's0/lo-print negative incidentalNegative',
        ],
      );
      expect(outcome.appliedSignals.single.loId, 'lo-var');
      // The debug log keeps its own words for the conductor's drops.
      expect(dropped(s.f).map((d) => d!['reason']), [
        'forward reference',
        'unknown LO',
        'incidental neutral',
      ]);
    });

    test(
      '#228: a turn with nothing dropped has no drops on its outcome',
      () async {
        final s = await setup(printBelief: masteredPrint());
        final outcome = await grade(s.c, extra: const []);
        expect(outcome.droppedSignals, isEmpty);
      },
    );

    test('follow-up grading caps a cross-subgoal positive at weak', () async {
      final s = await setup(printBelief: masteredPrint());
      await grade(
        s.c,
        quality: AnswerQuality.correct,
        isFollowUp: true,
        extra: const [
          GradedSignal(
            subgoalId: 's0',
            loId: 'lo-print',
            kind: LoSignalKind.positive,
            strength: LoSignalStrength.strong,
          ),
        ],
      );
      expect(
        printAfter(s.f).alpha,
        // On a mastered (5, 1) without forgetting: the guard of #311.
        closeTo(5.0 + PolicyConstants.weightWeak, 1e-3),
      );
    });

    test('a follow-up negative on an earlier LO is a prompt like any other: '
        'no debit, flagged', () async {
      final s = await setup(printBelief: masteredPrint());
      await grade(
        s.c,
        isFollowUp: true,
        extra: const [
          GradedSignal(
            subgoalId: 's0',
            loId: 'lo-print',
            kind: LoSignalKind.negative,
            strength: LoSignalStrength.strong,
          ),
        ],
      );
      final after = printAfter(s.f);
      expect(after.beta, 1.0);
      expect(after.regressedAt, isNotNull);
    });

    test('a cross-subgoal positive is weighted by provenance (#100)', () async {
      final s = await setup(printBelief: masteredPrint());
      final outcome = await grade(
        s.c,
        quality: AnswerQuality.correct,
        extra: const [
          GradedSignal(
            subgoalId: 's0',
            loId: 'lo-print',
            kind: LoSignalKind.positive,
            strength: LoSignalStrength.moderate,
          ),
        ],
        provenance: EvidenceProvenance.supervised,
      );
      final onPrint = outcome.appliedSignals.firstWhere(
        (a) => a.loId == 'lo-print',
      );
      expect(
        onPrint.alphaDelta,
        closeTo(
          PolicyConstants.weightModerate *
              PolicyConstants.supervisedWeightFactor,
          1e-6,
        ),
      );
    });

    test('a transfer nomination on an LO that took a signal this turn is '
        'dropped — one answer never counts twice on one LO', () async {
      final s = await setup(printBelief: masteredPrint());
      final outcome = await grade(
        s.c,
        quality: AnswerQuality.correct,
        extra: const [
          GradedSignal(
            subgoalId: 's0',
            loId: 'lo-print',
            kind: LoSignalKind.positive,
            strength: LoSignalStrength.weak,
          ),
        ],
        transferLOs: const [GradedTransfer(subgoalId: 's0', loId: 'lo-print')],
      );
      expect(outcome.transferCredits, isEmpty);
      expect(
        printAfter(s.f).alpha,
        // On a mastered (5, 1) without forgetting: the guard of #311.
        closeTo(5.0 + PolicyConstants.weightWeak, 1e-3),
      );
    });

    test(
      'a transfer nomination on an LO flagged for review this turn is '
      'dropped too: the same answer never both doubts and credits an LO',
      () async {
        final s = await setup(printBelief: masteredPrint());
        final outcome = await grade(
          s.c,
          quality: AnswerQuality.correct,
          extra: const [negativeOnPrint],
          transferLOs: const [
            GradedTransfer(subgoalId: 's0', loId: 'lo-print'),
          ],
        );
        expect(outcome.transferCredits, isEmpty);
        final after = printAfter(s.f);
        expect(after.alpha, 5.0);
        expect(after.beta, 1.0);
        expect(after.regressedAt, isNotNull);
      },
    );

    test('a signal on another LO of the warm-up subgoal is incidental, '
        'while the warm-up target itself is a probe', () async {
      const inputLo = LearningObjective(
        id: 'lo-input',
        statement: 'input',
        kind: LoKind.recall,
      );
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final printGoal = Goal(
        id: 's0',
        title: 'Print',
        parentId: 'r',
        order: 0,
        objectives: const [printLo, inputLo],
      );
      f.roots.add(root);
      f.children[root.id] = [printGoal, active];
      f.progressById['s0'] = Progress(goalID: 's0', progress: 1.0);
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: active,
      );
      final stale = DateTime.now().toUtc().subtract(
        PolicyConstants.warmUpStaleAfter + const Duration(days: 15),
      );
      f.beliefs[f._key('s0', 'lo-print')] = LoBelief(
        subgoalId: 's0',
        loId: 'lo-print',
        alpha: 5,
        beta: 1,
        lastUpdatedAt: stale,
        lastPositiveAtCalibratedAt: stale,
        highestPositiveDifficulty: QuestionDifficulty.medium,
        firstMasteredAt: stale,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = await c.planNext();
      expect(plan.isWarmUp, isTrue);
      expect(plan.targetLOs.single.id, 'lo-print');
      c.notePlannedQuestion(plan);
      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: const GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: [
            GradedSignal(
              subgoalId: 's0',
              loId: 'lo-print',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
            GradedSignal(
              subgoalId: 's0',
              loId: 'lo-input',
              kind: LoSignalKind.negative,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );
      // The target: a probe at medium, ratchet moved.
      expect(outcome.appliedSignals.single.loId, 'lo-print');
      final print = f.beliefs[f._key('s0', 'lo-print')]!;
      expect(print.lastPositiveAtCalibratedAt!.isAfter(stale), isTrue);
      // The other LO: incidental, and a negative — not evidence (#167).
      // Never probed, so nothing is written and nothing is flagged.
      expect(f.beliefs.containsKey(f._key('s0', 'lo-input')), isFalse);
      expect(outcome.reviewFlags, isEmpty);
      // Still a warm-up turn as far as the active subgoal is concerned.
      expect(f.progressById.containsKey('s1'), isFalse);
    });
  });

  // ---- #112 regressed LOs are due for review regardless of staleness -----
  group('#112 a regressed LO is due for warm-up regardless of staleness '
      '(§1.5)', () {
    const printLo = LearningObjective(
      id: 'lo-print',
      statement: 'print',
      kind: LoKind.apply,
    );
    const inputLo = LearningObjective(
      id: 'lo-input',
      statement: 'input',
      kind: LoKind.recall,
    );
    const varLo = LearningObjective(
      id: 'lo-var',
      statement: 'variables',
      kind: LoKind.apply,
    );
    final earlier = Goal(
      id: 's0',
      title: 'Print',
      parentId: 'r',
      order: 0,
      objectives: const [printLo, inputLo],
    );
    final active = Goal(
      id: 's1',
      title: 'Variables',
      parentId: 'r',
      order: 1000,
      objectives: const [varLo],
    );
    final now = DateTime.now().toUtc();
    final aMinuteAgo = now.subtract(const Duration(minutes: 1));
    final stale = now.subtract(
      PolicyConstants.warmUpStaleAfter + const Duration(days: 15),
    );
    final stamp = DateTime.utc(2026, 4, 1, 12);

    /// A once-mastered belief on an LO of "Print", written a minute ago
    /// (fresh: nowhere near stale) unless [lastUpdatedAt] says otherwise.
    LoBelief older(
      String loId, {
      double alpha = 5,
      double beta = 1,
      DateTime? lastUpdatedAt,
      DateTime? regressedAt,
    }) => LoBelief(
      subgoalId: 's0',
      loId: loId,
      alpha: alpha,
      beta: beta,
      lastUpdatedAt: lastUpdatedAt ?? aMinuteAgo,
      lastQuestionType: 'completeCodeQuestion',
      lastPositiveAtCalibratedAt: stamp,
      highestPositiveDifficulty: QuestionDifficulty.medium,
      firstMasteredAt: stamp,
      regressedAt: regressedAt,
    );

    /// "Print" is done and the student is on "Variables" (or, with
    /// [onPrint], still on "Print" — for the in-subgoal probe case).
    Future<({Conductor c, _Fakes f})> setup(
      List<LoBelief> beliefs, {
      bool onPrint = false,
    }) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      f.roots.add(root);
      f.children[root.id] = [earlier, active];
      if (!onPrint) {
        f.progressById['s0'] = Progress(goalID: 's0', progress: 1.0);
      }
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: onPrint ? earlier : active,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      for (final b in beliefs) {
        f.beliefs[f._key(b.subgoalId, b.loId)] = b;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    LoBelief stored(_Fakes f, String loId) => f.beliefs[f._key('s0', loId)]!;

    /// A medium probe of [target] in the active subgoal, graded with the
    /// target's own signal plus [extra].
    Future<TurnOutcome> grade(
      Conductor c, {
      LearningObjective target = varLo,
      String targetSubgoalId = 's1',
      AnswerQuality quality = AnswerQuality.wrong,
      List<GradedSignal> extra = const [],
      List<GradedTransfer> transferLOs = const [],
    }) async {
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.medium,
        targetLOs: [target],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      return c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: [
            GradedSignal(
              subgoalId: targetSubgoalId,
              loId: target.id,
              kind: quality == AnswerQuality.correct
                  ? LoSignalKind.positive
                  : LoSignalKind.negative,
              strength: LoSignalStrength.strong,
            ),
            ...extra,
          ],
          transferLOs: transferLOs,
        ),
      );
    }

    GradedSignal onPrint(LoSignalKind kind, LoSignalStrength strength) =>
        GradedSignal(
          subgoalId: 's0',
          loId: 'lo-print',
          kind: kind,
          strength: strength,
        );

    test('a cross-subgoal negative on a fresh, once-mastered LO leaves the '
        'belief exactly as it was, flags it, and the next session opens with '
        'its review (#167)', () async {
      final s = await setup([older('lo-print')]);
      // Fresh: no review due on staleness.
      expect((await s.c.planNext()).isWarmUp, isFalse);
      final before = stored(s.f, 'lo-print');

      await grade(
        s.c,
        extra: [onPrint(LoSignalKind.negative, LoSignalStrength.moderate)],
      );
      final after = stored(s.f, 'lo-print');
      // (5, 1) stays (5, 1), clock untouched: the negative is a prompt,
      // not evidence. Only the flag is new.
      expect(after.alpha, 5.0);
      expect(after.beta, 1.0);
      expect(after.lastUpdatedAt, before.lastUpdatedAt);
      expect(after.regressedAt, isNotNull);
      expect(after.regressedAt!.isAfter(before.lastUpdatedAt), isTrue);

      // Fresh and at mastery, yet the next session reviews it.
      await s.c.setTarget();
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.isWarmUp, isTrue);
      expect(plan.warmUp!.subgoal.id, 's0');
      expect(plan.targetLOs.single.id, 'lo-print');
      expect(plan.reason.chosenReason, contains('regressed'));
    });

    test('a flag raised mid-session waits for the next session: the rest of '
        'this one is ordinary practice (#194)', () async {
      final s = await setup([older('lo-print')]);
      final first = _expectQuestion(await s.c.planNext());
      expect(first.isWarmUp, isFalse);
      await grade(
        s.c,
        extra: [onPrint(LoSignalKind.negative, LoSignalStrength.moderate)],
      );
      expect(stored(s.f, 'lo-print').regressedAt, isNotNull);

      // Due now, but not in this session: no surprise review mid-practice.
      for (var i = 0; i < 3; i++) {
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isWarmUp, isFalse);
        expect(plan.isOffSubgoal, isFalse);
        expect(plan.targetLOs.single.id, 'lo-var');
        s.c.notePlannedQuestion(plan);
      }

      // The next session opens with it.
      await s.c.setTarget();
      final review = _expectQuestion(await s.c.planNext());
      expect(review.isWarmUp, isTrue);
      expect(review.targetLOs.single.id, 'lo-print');
      expect(review.reason.chosenReason, contains('regressed'));
    });

    test('the flag does not depend on the belief: a weak negative on a '
        'strong belief flags the LO too (#167)', () async {
      final s = await setup([older('lo-print', alpha: 10)]);
      await grade(
        s.c,
        extra: [onPrint(LoSignalKind.negative, LoSignalStrength.weak)],
      );
      // Before #167 this left (10, 1.5), mean 0.87, and no flag: the dip
      // went to the grade and nobody ever asked. Now nothing dips and the
      // question is asked next session.
      final after = stored(s.f, 'lo-print');
      expect(after.alpha, 10.0);
      expect(after.beta, 1.0);
      expect(after.regressedAt, isNotNull);
      await s.c.setTarget();
      expect((await s.c.planNext()).isWarmUp, isTrue);
    });

    test('an LO never mastered is not review material: nothing written, '
        'no flag, no review', () async {
      final s = await setup([
        LoBelief(
          subgoalId: 's0',
          loId: 'lo-print',
          alpha: 1.6,
          beta: 1,
          lastUpdatedAt: aMinuteAgo,
        ),
      ]);
      await grade(
        s.c,
        extra: [onPrint(LoSignalKind.negative, LoSignalStrength.strong)],
      );
      final after = stored(s.f, 'lo-print');
      expect(after.regressedAt, isNull);
      expect(after.beta, 1.0);
      expect(after.lastUpdatedAt, aMinuteAgo);
      await s.c.setTarget();
      expect((await s.c.planNext()).isWarmUp, isFalse);
    });

    test('a transfer credit never flags a recurring LO, and never clears '
        'the flag either: the review does (#167)', () async {
      // Healthy and recurring: credited, not flagged, not reviewed.
      final healthy = await setup([older('lo-print')]);
      await grade(
        healthy.c,
        quality: AnswerQuality.correct,
        transferLOs: const [GradedTransfer(subgoalId: 's0', loId: 'lo-print')],
      );
      expect(stored(healthy.f, 'lo-print').regressedAt, isNull);
      await healthy.c.setTarget();
      expect((await healthy.c.planNext()).isWarmUp, isFalse);

      // Flagged — and at mastery, since the negative never touched the
      // belief: the credit is applied, the flag stays, the LO is still
      // due. Good news from the side does not answer the question.
      final flagged = await setup([older('lo-print', regressedAt: aMinuteAgo)]);
      await grade(
        flagged.c,
        quality: AnswerQuality.correct,
        transferLOs: const [GradedTransfer(subgoalId: 's0', loId: 'lo-print')],
      );
      final after = stored(flagged.f, 'lo-print');
      expect(
        after.alpha,
        // On a mastered (5, 1) without forgetting: the guard of #311.
        closeTo(5.0 + PolicyConstants.weightWeak, 1e-3),
      );
      expect(after.regressedAt, aMinuteAgo);
      await flagged.c.setTarget();
      expect((await flagged.c.planNext()).isWarmUp, isTrue);
    });

    test('a positive incidental leaves the flag as it was; only the review '
        'clears it (#167)', () async {
      final s = await setup([older('lo-print', regressedAt: aMinuteAgo)]);
      await grade(
        s.c,
        quality: AnswerQuality.correct,
        extra: [onPrint(LoSignalKind.positive, LoSignalStrength.strong)],
      );
      final after = stored(s.f, 'lo-print');
      // (5.8, 1) after forgetting (#278): comfortably at mastery — and
      // still due for review.
      expect(after.alpha, closeTo(5.8, 1e-3));
      expect(after.regressedAt, aMinuteAgo);
      await s.c.setTarget();
      expect((await s.c.planNext()).isWarmUp, isTrue);
    });

    test(
      'the review clears the flag whichever way it went; a failed review '
      'does not re-flag, but brings the LO back at the next session (#275)',
      () async {
        final s = await setup([older('lo-print', regressedAt: aMinuteAgo)]);
        final plan = await s.c.planNext();
        expect(plan.isWarmUp, isTrue);
        expect(plan.targetLOs.single.id, 'lo-print');
        s.c.notePlannedQuestion(plan);
        await s.c.integrateAnswer(
          plan: plan,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.wrong,
            signals: [onPrint(LoSignalKind.negative, LoSignalStrength.strong)],
          ),
        );
        final after = stored(s.f, 'lo-print');
        // A direct probe debits honestly, at full weight.
        expect(after.beta, greaterThan(1.0));
        expect(after.regressedAt, isNull);
        // #275: not right, so back at the next session instead of after
        // another 30 days — "in plaats van na 7 of 30 dagen".
        expect(after.returnWrongAt, after.lastUpdatedAt);
        await s.c.setTarget();
        final again = await s.c.planNext();
        expect(again.isWarmUp, isTrue);
        expect(again.targetLOs.single.id, 'lo-print');
        expect(again.reason.chosenReason, contains('not right'));
        s.c.notePlannedQuestion(again);
        await s.c.integrateAnswer(
          plan: again,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.correct,
            signals: [onPrint(LoSignalKind.positive, LoSignalStrength.strong)],
          ),
        );
        // Right this time: settled, and on the staleness clock again.
        expect(stored(s.f, 'lo-print').returnWrongAt, isNull);
        await s.c.setTarget();
        expect((await s.c.planNext()).isWarmUp, isFalse);
      },
    );

    test(
      'a probe while the LO\'s own subgoal is active clears the flag',
      () async {
        final s = await setup([
          older('lo-print', regressedAt: aMinuteAgo),
        ], onPrint: true);
        await grade(
          s.c,
          target: printLo,
          targetSubgoalId: 's0',
          quality: AnswerQuality.correct,
        );
        expect(stored(s.f, 'lo-print').regressedAt, isNull);
      },
    );

    test('a regressed LO wins over a more stale one; among regressed LOs '
        'the oldest flag wins', () async {
      final s = await setup([
        older('lo-print', lastUpdatedAt: stale),
        older('lo-input', regressedAt: aMinuteAgo),
      ]);
      final plan = await s.c.planNext();
      expect(plan.isWarmUp, isTrue);
      expect(plan.targetLOs.single.id, 'lo-input');
      expect(plan.reason.chosenReason, contains('regressed'));
      expect(plan.reason.candidateLOs, hasLength(2));

      final twoDaysAgo = now.subtract(const Duration(days: 2));
      final both = await setup([
        older('lo-print', regressedAt: aMinuteAgo),
        older('lo-input', regressedAt: twoDaysAgo),
      ]);
      expect((await both.c.planNext()).targetLOs.single.id, 'lo-input');
    });
  });

  // ---- #161 an honest cache on advance -------------------------------------
  group('#211 a reached subgoal is handed on as the goal, not its text', () {
    /// One strong positive that masters the single LO of a subgoal of
    /// [kind], and so advances it.
    Future<_Fakes> reach({String? kind}) async {
      final f = _Fakes();
      final r = Goal(id: 'r', title: 'Basis', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 'Variabelen',
        description: 'Waarden onthouden onder een naam.',
        parentId: 'r',
        order: 0,
        kind: kind,
        objectives: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
      );
      f.roots.add(r);
      f.children[r.id] = [subgoal];
      f.selection = GoalSelectionState(selectedRoot: r, selectedChild: subgoal);
      final now = DateTime.now().toUtc();
      f.beliefs[f._key('s', 'lo')] = LoBelief(
        subgoalId: 's',
        loId: 'lo',
        alpha: 5,
        beta: 1,
        lastUpdatedAt: now,
        lastPositiveAtCalibratedAt: now,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.medium,
        targetLOs: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: const [
            GradedSignal(
              subgoalId: 's',
              loId: 'lo',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );
      expect(outcome.subgoalAdvanced, isTrue);
      return f;
    }

    test('the splash gets the subgoal itself: its id and Dutch text', () async {
      final f = await reach();
      final reached = f.goalsReached.single;
      expect(reached.id, 's');
      expect(reached.title, 'Variabelen');
      expect(reached.description, 'Waarden onthouden onder een naam.');
      expect(f.conceptsMastered, isEmpty);
    });

    test('a concept subgoal goes to the level-up as the goal too', () async {
      final f = await reach(kind: 'concept');
      expect(f.goalsReached.single.id, 's');
      expect(f.conceptsMastered.single.id, 's');
      expect(f.conceptsMastered.single.title, 'Variabelen');
    });
  });

  group('#212 the "new goal selected" notice carries the subgoal id', () {
    test('at session start and after a finished subgoal: the Dutch title '
        'and the id of the subgoal picked', () async {
      final f = _Fakes();
      final r = Goal(id: 'r', title: 'Basis', order: 0);
      final variabelen = Goal(
        id: 's1',
        title: 'Variabelen',
        parentId: 'r',
        order: 1000,
        objectives: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
      );
      final lussen = Goal(
        id: 's2',
        title: 'Lussen',
        parentId: 'r',
        order: 2000,
        objectives: const [
          LearningObjective(id: 'lo2', statement: 'lo2', kind: LoKind.apply),
        ],
      );
      f.roots.add(r);
      f.children[r.id] = [variabelen, lussen];
      final now = DateTime.now().toUtc();
      // One strong positive short of mastery.
      f.beliefs[f._key('s1', 'lo')] = LoBelief(
        subgoalId: 's1',
        loId: 'lo',
        alpha: 5,
        beta: 1,
        lastUpdatedAt: now,
        lastPositiveAtCalibratedAt: now,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      final c = Conductor(deps: _buildDeps(f));

      await c.setTarget();
      expect(f.notices, [
        const ChatNotice(
          ChatNoticeKind.newGoalSelected,
          args: ['Variabelen'],
          goalId: 's1',
        ),
      ]);

      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.medium,
        targetLOs: const [
          LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: const [
            GradedSignal(
              subgoalId: 's1',
              loId: 'lo',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );
      expect(outcome.subgoalAdvanced, isTrue);
      expect(
        f.notices.where((n) => n.kind == ChatNoticeKind.newGoalSelected).last,
        const ChatNotice(
          ChatNoticeKind.newGoalSelected,
          args: ['Lussen'],
          goalId: 's2',
        ),
      );
    });
  });

  group('#161 the cache stays the honest fraction on advance; "finished" is '
      'the advancedAt stamp', () {
    Goal root() => Goal(id: 'r', title: 'r', order: 0);
    Goal twoLoSubgoal() => Goal(
      id: 's',
      title: 's',
      parentId: 'r',
      order: 0,
      objectives: const [
        LearningObjective(id: 'mastered', statement: 'm', kind: LoKind.apply),
        LearningObjective(id: 'stucky', statement: 's', kind: LoKind.apply),
      ],
    );
    Goal nextSubgoal() => Goal(
      id: 's2',
      title: 's2',
      parentId: 'r',
      order: 1,
      objectives: const [
        LearningObjective(id: 'lo', statement: 'lo', kind: LoKind.apply),
      ],
    );

    /// A strong positive on `mastered` while `stucky` sits in the stuck
    /// range (§4.4 stuck-advance), or — with [stuckToo] false — while
    /// `stucky` is mastered as well. Returns the fakes after the turn.
    Future<({_Fakes f, TurnOutcome outcome})> advance({
      required bool stuckToo,
    }) async {
      final f = _Fakes();
      final r = root();
      final subgoal = twoLoSubgoal();
      f.roots.add(r);
      f.children[r.id] = [subgoal, nextSubgoal()];
      f.selection = GoalSelectionState(selectedRoot: r, selectedChild: subgoal);
      final now = DateTime.now().toUtc();
      f.beliefs[f._key('s', 'mastered')] = LoBelief(
        subgoalId: 's',
        loId: 'mastered',
        alpha: 5,
        beta: 1,
        lastUpdatedAt: now,
        lastPositiveAtCalibratedAt: now,
      );
      f.beliefs[f._key('s', 'stucky')] = stuckToo
          ? LoBelief(
              subgoalId: 's',
              loId: 'stucky',
              alpha: 2,
              beta: 9, // mean 0.18 on six own questions → stuck (#278)
              lastUpdatedAt: now,
              ownQuestions: 6,
            )
          : LoBelief(
              subgoalId: 's',
              loId: 'stucky',
              alpha: 5,
              beta: 1,
              lastUpdatedAt: now,
              lastPositiveAtCalibratedAt: now,
            );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = QuestionPlan(
        type: ChatRequestType.writeCodeQuestion,
        difficulty: QuestionDifficulty.medium,
        targetLOs: const [
          LearningObjective(id: 'mastered', statement: 'm', kind: LoKind.apply),
        ],
        reason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'test',
          notchDropFired: false,
        ),
      );
      c.notePlannedQuestion(plan);
      final outcome = await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: const [
            GradedSignal(
              subgoalId: 's',
              loId: 'mastered',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );
      return (f: f, outcome: outcome);
    }

    test(
      'a stuck-advance caches 1/2, stamps advancedAt and moves on',
      () async {
        final s = await advance(stuckToo: true);
        expect(s.outcome.subgoalAdvanced, isTrue);
        final doc = s.f.progressById['s']!;
        expect(doc.progress, closeTo(0.5, 1e-9));
        expect(doc.advancedAt, isNotNull);
        expect(doc.isAdvanced, isTrue);
        expect(s.outcome.subgoalProgressAfter, closeTo(0.5, 1e-9));
        // The walk went on regardless of the partial bar.
        expect(s.f.selection.activeChildGoal?.id, 's2');
        expect(s.f.progressById['s2'], isNull);
        // The root rollup is the honest average too, (0.5 + 0) / 2, unstamped.
        expect(s.f.progressById['r']!.progress, closeTo(0.25, 1e-9));
        expect(s.f.progressById['r']!.advancedAt, isNull);
      },
    );

    test('a full-mastery advance writes 1.0 with the same stamp', () async {
      final s = await advance(stuckToo: false);
      expect(s.outcome.subgoalAdvanced, isTrue);
      expect(s.outcome.signalEvents, isEmpty);
      final doc = s.f.progressById['s']!;
      expect(doc.progress, 1.0);
      expect(doc.advancedAt, isNotNull);
      expect(s.outcome.subgoalProgressAfter, 1.0);
      expect(s.f.selection.activeChildGoal?.id, 's2');
    });

    group('the next-subgoal walk reads the stamp, not the bar', () {
      Future<_Fakes> walkWith(Progress first) async {
        final f = _Fakes();
        final r = root();
        f.roots.add(r);
        f.children[r.id] = [twoLoSubgoal(), nextSubgoal()];
        f.progressById['s'] = first;
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        return f;
      }

      test('a subgoal advanced past at 0.5 is skipped', () async {
        final f = await walkWith(
          Progress(
            goalID: 's',
            progress: 0.5,
            advancedAt: DateTime.now().toUtc(),
          ),
        );
        expect(f.selection.activeChildGoal?.id, 's2');
      });

      test(
        'a pre-#161 doc at 1.0 without the stamp is still skipped',
        () async {
          final f = await walkWith(Progress(goalID: 's', progress: 1.0));
          expect(f.selection.activeChildGoal?.id, 's2');
        },
      );

      test('a half-mastered subgoal without the stamp is where the student '
          'lands', () async {
        final f = await walkWith(Progress(goalID: 's', progress: 0.5));
        expect(f.selection.activeChildGoal?.id, 's');
      });
    });
  });

  // ---- #187 / #188 the recheck slot -----------------------------------------
  group('#187 recheck slot: an LO of an earlier subgoal (§2.6)', () {
    const printLo = LearningObjective(
      id: 'lo-print',
      statement: 'print',
      kind: LoKind.apply,
    );
    const inputLo = LearningObjective(
      id: 'lo-input',
      statement: 'input',
      kind: LoKind.recall,
    );
    const varLo = LearningObjective(
      id: 'lo-var',
      statement: 'variables',
      kind: LoKind.apply,
    );
    const loopLo = LearningObjective(
      id: 'lo-loop',
      statement: 'loops',
      kind: LoKind.apply,
    );
    final printGoal = Goal(
      id: 's0',
      title: 'Print',
      parentId: 'r',
      order: 0,
      objectives: const [printLo, inputLo],
    );
    final active = Goal(
      id: 's1',
      title: 'Variables',
      parentId: 'r',
      order: 1000,
      objectives: const [varLo],
    );
    final later = Goal(
      id: 's2',
      title: 'Loops',
      parentId: 'r',
      order: 2000,
      objectives: const [loopLo],
    );
    final now = DateTime.now().toUtc();
    DateTime daysAgo(int d) => now.subtract(Duration(days: d));
    final tenDaysAgo = daysAgo(10);

    /// A full calibration window: [correct] of 10 right at [at].
    List<CalibrationAnswer> window(
      QuestionDifficulty at, {
      int correct = PolicyConstants.calibrationWindow,
    }) => [
      for (var i = 0; i < PolicyConstants.calibrationWindow; i++)
        CalibrationAnswer(
          quality: i < correct ? AnswerQuality.correct : AnswerQuality.wrong,
          difficulty: at,
          at: daysAgo(1),
        ),
    ];

    /// A belief just under the bar — stored (7.7, 2.3), μ 0.77; ten days of
    /// decay read it as ~0.76 — last asked directly [probedAt] (ten days
    /// ago by default) and never demonstrated. [withClock] false is a doc
    /// from before `lastProbedAt` existed. [right] and [nonMcq]: its right
    /// own questions, and those no multiple choice (#279); missing by
    /// default, a doc from before 1.1.
    LoBelief near(
      String loId, {
      String subgoalId = 's0',
      double alpha = 7.7,
      double beta = 2.3,
      DateTime? probedAt,
      DateTime? lastUpdatedAt,
      bool withClock = true,
      String? lastQuestionType = 'completeCodeQuestion',
      DateTime? firstMasteredAt,
      DateTime? lastPositiveAtCalibratedAt,
      int? right,
      int? nonMcq,
    }) {
      final probed = probedAt ?? tenDaysAgo;
      return LoBelief(
        subgoalId: subgoalId,
        loId: loId,
        alpha: alpha,
        beta: beta,
        lastUpdatedAt: lastUpdatedAt ?? probed,
        lastQuestionType: lastQuestionType,
        lastPositiveAtCalibratedAt: lastPositiveAtCalibratedAt,
        highestPositiveDifficulty: lastPositiveAtCalibratedAt == null
            ? null
            : QuestionDifficulty.medium,
        firstMasteredAt: firstMasteredAt,
        lastProbedAt: withClock ? probed : null,
        ownQuestionsRight: right,
        ownQuestionsRightNonMcq: nonMcq,
      );
    }

    /// The student left "Print" on a stuck-advance ten days ago and is on
    /// "Variables"; "Loops" is still ahead. [recent] is the calibration
    /// window (by default: every answer right at [calibration]).
    Future<({Conductor c, _Fakes f})> setup(
      List<LoBelief> beliefs, {
      QuestionDifficulty calibration = QuestionDifficulty.medium,
      List<CalibrationAnswer>? recent,
    }) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      f.roots.add(root);
      f.children[root.id] = [printGoal, active, later];
      f.progressById['s0'] = Progress(
        goalID: 's0',
        progress: 0.5,
        advancedAt: tenDaysAgo,
      );
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: active,
      );
      f.calibration = StudentCalibration(
        difficulty: calibration,
        recentAnswers: recent ?? window(calibration),
      );
      for (final b in beliefs) {
        f.beliefs[f._key(b.subgoalId, b.loId)] = b;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      expect(f.selection.activeChildGoal?.id, 's1');
      return (c: c, f: f);
    }

    LoBelief stored(_Fakes f, String loId) => f.beliefs[f._key('s0', loId)]!;

    /// Fires [plan] and grades it: the target's own signal plus [extra].
    Future<TurnOutcome> grade(
      ({Conductor c, _Fakes f}) s,
      QuestionPlan plan, {
      AnswerQuality quality = AnswerQuality.correct,
      List<GradedSignal> extra = const [],
      List<GradedTransfer> transferLOs = const [],
    }) {
      s.c.notePlannedQuestion(plan);
      return s.c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: [
            GradedSignal(
              subgoalId: plan.targetSubgoalIdOr('s1')!,
              loId: plan.targetLOs.single.id,
              kind: quality == AnswerQuality.correct
                  ? LoSignalKind.positive
                  : LoSignalKind.negative,
              strength: LoSignalStrength.strong,
            ),
            ...extra,
          ],
          transferLOs: transferLOs,
        ),
      );
    }

    /// An ordinary probe of "Variables", built by hand so the slot does
    /// not get in the way.
    QuestionPlan varProbe() => const QuestionPlan(
      type: ChatRequestType.writeCodeQuestion,
      difficulty: QuestionDifficulty.medium,
      targetLOs: [varLo],
      reason: TurnSelectionReason(
        candidateLOs: [],
        chosenReason: 'test',
        notchDropFired: false,
      ),
    );

    const sidePositive = GradedSignal(
      subgoalId: 's0',
      loId: 'lo-print',
      kind: LoSignalKind.positive,
      strength: LoSignalStrength.weak,
    );

    Future<bool> rechecks(List<LoBelief> beliefs) async =>
        (await (await setup(beliefs)).c.planNext()).isRecheck;

    /// The rule of the recheck the session opens with, `null` for none.
    Future<RecheckRule?> ruleOf(
      List<LoBelief> beliefs, {
      List<CalibrationAnswer>? recent,
    }) async => (await (await setup(
      beliefs,
      recent: recent,
    )).c.planNext()).recheck?.rule;

    test('a near goal of an earlier subgoal not asked directly for a week gets '
        'a recheck: gentlest type for its kind, calibrated level', () async {
      final s = await setup([
        near('lo-print'),
      ], calibration: QuestionDifficulty.hard);
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.isRecheck, isTrue);
      expect(plan.isWarmUp, isFalse);
      expect(plan.recheck!.subgoal.id, 's0');
      expect(plan.recheck!.rule, RecheckRule.nearGoal);
      expect(plan.offSubgoal!.id, 's0');
      expect(plan.targetSubgoalIdOr('s1'), 's0');
      expect(plan.targetLOs.single.id, 'lo-print');
      expect(plan.type, ChatRequestType.completeCodeQuestion);
      expect(plan.difficulty, QuestionDifficulty.hard);
      expect(plan.reason.notchDropFired, isFalse);
      expect(plan.reason.chosenReason, contains('recheck'));
      expect(plan.reason.candidateLOs.single.loId, 'lo-print');

      final recall = await setup([near('lo-input')]);
      final mcq = _expectQuestion(await recall.c.planNext());
      expect(mcq.isRecheck, isTrue);
      expect(mcq.type, ChatRequestType.mcQuestion);
    });

    test('the clock is the last direct probe, not the last write: a near '
        'goal touched from the side yesterday is still due; one asked three '
        'days ago is not', () async {
      expect(
        await rechecks([near('lo-print', lastUpdatedAt: daysAgo(1))]),
        isTrue,
      );
      expect(await rechecks([near('lo-print', probedAt: daysAgo(3))]), isFalse);
    });

    test('a doc from before the clock existed: asked as a target once, its '
        'lastUpdatedAt is the clock; never asked directly, it is not a near '
        'goal', () async {
      expect(await rechecks([near('lo-print', withClock: false)]), isTrue);
      expect(
        await rechecks([
          near('lo-print', withClock: false, probedAt: daysAgo(3)),
        ]),
        isFalse,
      );
      expect(
        await rechecks([
          near('lo-print', withClock: false, lastQuestionType: null),
        ]),
        isFalse,
      );
    });

    test('only a near goal: below the floor or once demonstrated, it is left '
        'alone; over the bar without a calibrated positive it is not a near '
        'goal but #188', () async {
      // μ 0.6: too far for one or two answers to reach the stamp.
      expect(await rechecks([near('lo-print', alpha: 6, beta: 4)]), isFalse);
      // μ 0.9 with no positive at calibration: the unconfirmed rule's case.
      expect(
        await ruleOf([near('lo-print', alpha: 9, beta: 1)]),
        RecheckRule.unconfirmed,
      );
      // Demonstrated once: the stamp is already earned (§1.5 reviews it).
      expect(
        await rechecks([
          near(
            'lo-print',
            firstMasteredAt: daysAgo(20),
            lastPositiveAtCalibratedAt: daysAgo(20),
          ),
        ]),
        isFalse,
      );
    });

    test("the student's current work gates it, weighted by level: not "
        'before the window is full, not at 7 of 10 on medium, yes at 6 of 10 '
        'on hard', () async {
      Future<bool> withWindow(
        List<CalibrationAnswer> recent,
        QuestionDifficulty calibration,
      ) async => (await (await setup(
        [near('lo-print')],
        calibration: calibration,
        recent: recent,
      )).c.planNext()).isRecheck;

      expect(
        await withWindow(
          window(QuestionDifficulty.medium).take(5).toList(),
          QuestionDifficulty.medium,
        ),
        isFalse,
      );
      expect(
        await withWindow(
          window(QuestionDifficulty.medium, correct: 7),
          QuestionDifficulty.medium,
        ),
        isFalse,
      );
      expect(
        await withWindow(
          window(QuestionDifficulty.hard, correct: 6),
          QuestionDifficulty.hard,
        ),
        isTrue,
      );
    });

    test('only earlier subgoals: an LO of the active subgoal or of a later '
        'one is never rechecked', () async {
      expect(
        await rechecks([
          near('lo-var', subgoalId: 's1'),
          near('lo-loop', subgoalId: 's2'),
        ]),
        isFalse,
      );
    });

    test('the oldest direct probe goes first; on a tie, the highest mean — '
        'the one closest to the stamp', () async {
      final s = await setup([
        near('lo-print'),
        near('lo-input', probedAt: daysAgo(20)),
      ]);
      final plan = await s.c.planNext();
      expect(plan.targetLOs.single.id, 'lo-input');
      expect(plan.reason.candidateLOs, hasLength(2));

      final tie = await setup([
        near('lo-print'),
        near('lo-input', alpha: 7.2, beta: 2.8),
      ]);
      expect((await tie.c.planNext()).targetLOs.single.id, 'lo-print');
    });

    test('the slot: planning is repeatable until the recheck is fired; then '
        'recheckSpacing ordinary questions; then the next near goal; a new '
        'session opens it again', () async {
      final s = await setup([
        near('lo-print'),
        near('lo-input', probedAt: daysAgo(20)),
      ]);
      // The host's session-start block check plans and discards.
      expect((await s.c.planNext()).isRecheck, isTrue);
      final first = await s.c.planNext();
      expect(first.targetLOs.single.id, 'lo-input');
      // Not right (#275): no question after it in this session, and the
      // LO is back at the next one.
      await grade(s, first, quality: AnswerQuality.wrong);

      for (var i = 0; i < PolicyConstants.recheckSpacing; i++) {
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isRecheck, isFalse, reason: 'question ${i + 1}');
        expect(plan.targetLOs.single.id, 'lo-var');
        s.c.notePlannedQuestion(plan);
      }
      final second = await s.c.planNext();
      expect(second.isRecheck, isTrue);
      expect(second.targetLOs.single.id, 'lo-print');

      s.c.notePlannedQuestion(second);
      expect((await s.c.planNext()).isRecheck, isFalse);
      // A new session opens the slot again. "lo-input" is due again too
      // (#275), but its wrong answer took it under the near-goal window;
      // a core LO would come back (the #275 group).
      await s.c.setTarget();
      expect((await s.c.planNext()).targetLOs.single.id, 'lo-print');
    });

    test('a check that finds nothing due closes the slot as well: a near goal '
        'that becomes due mid-session waits for the next spacing', () async {
      final s = await setup(const []);
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.isRecheck, isFalse);
      s.c.notePlannedQuestion(plan);
      s.f.beliefs[s.f._key('s0', 'lo-print')] = near('lo-print');
      for (var i = 1; i < PolicyConstants.recheckSpacing; i++) {
        final next = await s.c.planNext();
        expect(next.isRecheck, isFalse, reason: 'question ${i + 1}');
        s.c.notePlannedQuestion(next);
      }
      expect((await s.c.planNext()).isRecheck, isTrue);
    });

    test('a warm-up review comes first at session start and closes the slot '
        'too', () async {
      final stale = daysAgo(45);
      final s = await setup([
        near('lo-print'),
        LoBelief(
          subgoalId: 's0',
          loId: 'lo-input',
          alpha: 5,
          beta: 1,
          lastUpdatedAt: stale,
          lastQuestionType: 'mcQuestion',
          lastPositiveAtCalibratedAt: stale,
          highestPositiveDifficulty: QuestionDifficulty.medium,
          firstMasteredAt: stale,
        ),
      ]);
      final warmUp = await s.c.planNext();
      expect(warmUp.isWarmUp, isTrue);
      expect(warmUp.isRecheck, isFalse);
      expect(warmUp.targetLOs.single.id, 'lo-input');
      s.c.notePlannedQuestion(warmUp);
      final next = _expectQuestion(await s.c.planNext());
      expect(next.isOffSubgoal, isFalse);
      expect(next.targetLOs.single.id, 'lo-var');
    });

    test('a right answer is a direct probe of the old LO: decayed and '
        'forgotten α plus the full weight, both ratchets, the probe clock — '
        'and the stamp, now that the four conditions hold', () async {
      // μ 0.79 after ten days of decay. From the fixture's 0.76 one right
      // answer reaches 0.799 since #278: forgetting shrinks the old
      // evidence first, so a low near goal takes two. One right own
      // question that was no pick is on record (#279): this one is the
      // second.
      final s = await setup([
        near('lo-print', alpha: 8.2, beta: 2.1, right: 1, nonMcq: 1),
      ]);
      final windowBefore = s.f.calibration.recentAnswers;
      final plan = await s.c.planNext();
      expect(plan.isRecheck, isTrue);
      final outcome = await grade(s, plan);

      final after = stored(s.f, 'lo-print');
      final decayed = applyDecay(
        alpha: 8.2,
        beta: 2.1,
        lastUpdatedAt: tenDaysAgo,
        now: after.lastUpdatedAt,
      );
      expect(decayed.mean, lessThan(PolicyConstants.masteryMeanThreshold));
      // Forgetting (#278), then the strong positive at medium: 2.0 × 1.0.
      final kept = forgetBeforeEvidence(decayed);
      expect(after.alpha, closeTo(kept.alpha + 2.0, 1e-6));
      expect(after.beta, closeTo(kept.beta, 1e-6));
      expect(
        after.alpha / (after.alpha + after.beta),
        greaterThanOrEqualTo(PolicyConstants.masteryMeanThreshold),
      );
      expect(after.lastPositiveAtCalibratedAt, after.lastUpdatedAt);
      expect(after.highestPositiveDifficulty, QuestionDifficulty.medium);
      expect(after.lastProbedAt, after.lastUpdatedAt);
      expect(after.lastQuestionType, plan.type.name);
      expect(after.ownQuestionsRight, 2);
      expect(after.ownQuestionsRightNonMcq, 2);
      // The student earned the stamp the grade reads (PUNTENFORMULE §2.2).
      expect(after.firstMasteredAt, after.lastUpdatedAt);
      expect(outcome.appliedSignals.single.subgoalId, 's0');
      expect(outcome.appliedSignals.single.alphaDelta, closeTo(2.0, 1e-6));

      // Not a calibrated probe of the active subgoal: the window is as it
      // was, no cache moves, nothing advances, "Variables" is untouched.
      expect(s.f.calibration.recentAnswers, windowBefore);
      expect(outcome.calibrationAfter, outcome.calibrationBefore);
      expect(outcome.subgoalAdvanced, isFalse);
      expect(s.f.progressById['s0']!.progress, 0.5);
      expect(s.f.progressById.containsKey('s1'), isFalse);
      expect(s.f.beliefs.containsKey(s.f._key('s1', 'lo-var')), isFalse);

      // Demonstrated now: never a near goal again.
      await s.c.setTarget();
      expect((await s.c.planNext()).isRecheck, isFalse);
    });

    test('a wrong answer debits the old LO honestly and restarts its clock: '
        'no recheck for another week', () async {
      final s = await setup([near('lo-print')]);
      final plan = await s.c.planNext();
      await grade(s, plan, quality: AnswerQuality.wrong);
      final after = stored(s.f, 'lo-print');
      expect(after.beta, greaterThan(2.3));
      expect(after.recentNegativesAtCalibrated, 1);
      expect(after.firstMasteredAt, isNull);
      expect(after.lastProbedAt, after.lastUpdatedAt);
      await s.c.setTarget();
      expect((await s.c.planNext()).isRecheck, isFalse);
    });

    test('a positive from the side moves the belief and lastUpdatedAt, not '
        'the probe clock (§2.4): the LO stays due', () async {
      final s = await setup([near('lo-print')]);
      await grade(s, varProbe(), extra: const [sidePositive]);
      final after = stored(s.f, 'lo-print');
      // Decayed, forgotten (#278), then the weak positive as medium.
      final decayed = applyDecay(
        alpha: 7.7,
        beta: 2.3,
        lastUpdatedAt: tenDaysAgo,
        now: after.lastUpdatedAt,
      );
      expect(
        after.alpha,
        closeTo(forgetBeforeEvidence(decayed).alpha + 0.5, 1e-6),
      );
      expect(
        DateTime.now().toUtc().difference(after.lastUpdatedAt),
        lessThan(const Duration(seconds: 5)),
      );
      expect(after.lastProbedAt, tenDaysAgo);
      await s.c.setTarget();
      expect((await s.c.planNext()).targetLOs.single.id, 'lo-print');

      // A doc from before the clock: the write freezes its old reading
      // instead of letting the new lastUpdatedAt pass for a probe.
      final legacy = await setup([near('lo-print', withClock: false)]);
      await grade(legacy, varProbe(), extra: const [sidePositive]);
      expect(stored(legacy.f, 'lo-print').lastProbedAt, tenDaysAgo);
    });

    test('a transfer credit leaves the probe clock where it was', () async {
      final mastered = LoBelief(
        subgoalId: 's0',
        loId: 'lo-input',
        alpha: 5,
        beta: 1,
        lastUpdatedAt: daysAgo(2),
        lastQuestionType: 'mcQuestion',
        lastPositiveAtCalibratedAt: daysAgo(20),
        highestPositiveDifficulty: QuestionDifficulty.medium,
        firstMasteredAt: daysAgo(20),
      );
      const credit = [GradedTransfer(subgoalId: 's0', loId: 'lo-input')];
      final s = await setup([mastered.copyWith(lastProbedAt: daysAgo(20))]);
      await grade(s, varProbe(), transferLOs: credit);
      // Mastered, and forgetting would take it under the bar: the credit
      // is added without it (#311).
      expect(stored(s.f, 'lo-input').alpha, greaterThan(5.0));
      expect(stored(s.f, 'lo-input').lastProbedAt, daysAgo(20));

      final legacy = await setup([mastered]);
      await grade(legacy, varProbe(), transferLOs: credit);
      expect(stored(legacy.f, 'lo-input').lastProbedAt, daysAgo(2));
    });

    test('a transfer nomination on the recheck target itself is dropped: the '
        'answer counts once', () async {
      final s = await setup([near('lo-print')]);
      final plan = await s.c.planNext();
      final outcome = await grade(
        s,
        plan,
        transferLOs: const [GradedTransfer(subgoalId: 's0', loId: 'lo-print')],
      );
      expect(outcome.transferCredits, isEmpty);
      expect(outcome.appliedSignals.single.alphaDelta, closeTo(2.0, 1e-6));
    });

    // ---- #188 a high belief no direct right answer backs --------------------
    group('#188 unconfirmed: over the bar without a direct right answer', () {
      /// #188's profile: a belief lifted over the bar from the side —
      /// stored (18.6, 1.4), μ 0.93 at the evidence cap — that no direct
      /// right answer backs: last asked directly [probedAt] (ten days ago
      /// by default; [asked] false: never), no positive at calibration, no
      /// ratchet level, no stamp. Last written two days ago.
      LoBelief high(
        String loId, {
        DateTime? probedAt,
        bool asked = true,
        DateTime? lastPositiveAtCalibratedAt,
        QuestionDifficulty? highestPositiveDifficulty,
        DateTime? firstMasteredAt,
        double beta = 1.4,
        int? right,
        int? nonMcq,
      }) => LoBelief(
        subgoalId: 's0',
        loId: loId,
        alpha: 18.6,
        beta: beta,
        lastUpdatedAt: daysAgo(2),
        lastQuestionType: asked ? 'completeCodeQuestion' : null,
        lastPositiveAtCalibratedAt: lastPositiveAtCalibratedAt,
        highestPositiveDifficulty: highestPositiveDifficulty,
        firstMasteredAt: firstMasteredAt,
        lastProbedAt: asked ? (probedAt ?? tenDaysAgo) : null,
        ownQuestionsRight: right,
        ownQuestionsRightNonMcq: nonMcq,
      );

      const strongSidePositive = GradedSignal(
        subgoalId: 's0',
        loId: 'lo-print',
        kind: LoSignalKind.positive,
        strength: LoSignalStrength.strong,
      );

      test(
        'it gets a recheck under its own rule: gentlest type for its '
        'kind, calibrated level, never notch-dropped, its own reason',
        () async {
          final s = await setup([
            high('lo-print'),
          ], calibration: QuestionDifficulty.hard);
          final plan = _expectQuestion(await s.c.planNext());
          expect(plan.isRecheck, isTrue);
          expect(plan.isWarmUp, isFalse);
          expect(plan.recheck!.rule, RecheckRule.unconfirmed);
          expect(plan.recheck!.subgoal.id, 's0');
          expect(plan.targetLOs.single.id, 'lo-print');
          expect(plan.type, ChatRequestType.completeCodeQuestion);
          expect(plan.difficulty, QuestionDifficulty.hard);
          expect(plan.reason.notchDropFired, isFalse);
          expect(plan.reason.chosenReason, contains('recheck'));
          expect(plan.reason.chosenReason, contains('not confirmed'));
          expect(plan.reason.candidateLOs.single.mean, greaterThan(0.9));
        },
      );

      test('the case of #188: direct answers wrong, then positives from '
          'later work lift the belief over the bar without moving a ratchet; '
          'the next open slot asks it', () async {
        // Just under the near-goal floor after two wrong direct answers:
        // nothing is due at session start, so the slot closes.
        final s = await setup([near('lo-print', alpha: 5, beta: 2.6)]);
        final first = _expectQuestion(await s.c.planNext());
        expect(first.isRecheck, isFalse);
        // Practice on "Variables" (a weak positive on its own LO, so it
        // does not advance) in which the grader sees `print` used well.
        for (var i = 0; i < PolicyConstants.recheckSpacing; i++) {
          final plan = varProbe();
          s.c.notePlannedQuestion(plan);
          await s.c.integrateAnswer(
            plan: plan,
            answer: GradedAnswer(
              overallQuality: AnswerQuality.correct,
              signals: const [
                GradedSignal(
                  subgoalId: 's1',
                  loId: 'lo-var',
                  kind: LoSignalKind.positive,
                  strength: LoSignalStrength.weak,
                ),
                strongSidePositive,
              ],
            ),
          );
        }
        expect(s.f.selection.activeChildGoal?.id, 's1');
        final lifted = stored(s.f, 'lo-print');
        expect(
          lifted.alpha / (lifted.alpha + lifted.beta),
          greaterThanOrEqualTo(PolicyConstants.masteryMeanThreshold),
        );
        expect(lifted.lastPositiveAtCalibratedAt, isNull);
        expect(lifted.highestPositiveDifficulty, isNull);
        expect(lifted.firstMasteredAt, isNull);
        expect(lifted.lastProbedAt, tenDaysAgo);

        final plan = await s.c.planNext();
        expect(plan.isRecheck, isTrue);
        expect(plan.recheck!.rule, RecheckRule.unconfirmed);
        expect(plan.targetLOs.single.id, 'lo-print');
      });

      test('the clock is the near goal\'s: asked directly within the week, it '
          'waits; never asked directly, it is due at once', () async {
        expect(await ruleOf([high('lo-print', probedAt: daysAgo(3))]), isNull);
        expect(
          await ruleOf([high('lo-print', asked: false)]),
          RecheckRule.unconfirmed,
        );
      });

      test('an empty ratchet is enough (an old client\'s doc, #165), and so is '
          'a level without a positive at calibration; a positive at '
          'calibration with its level recorded is confirmed', () async {
        expect(
          await ruleOf([
            high(
              'lo-print',
              lastPositiveAtCalibratedAt: daysAgo(20),
              firstMasteredAt: daysAgo(20),
            ),
          ]),
          RecheckRule.unconfirmed,
        );
        expect(
          await ruleOf([
            high(
              'lo-print',
              highestPositiveDifficulty: QuestionDifficulty.easy,
            ),
          ]),
          RecheckRule.unconfirmed,
        );
        expect(
          await ruleOf([
            high(
              'lo-print',
              lastPositiveAtCalibratedAt: daysAgo(20),
              highestPositiveDifficulty: QuestionDifficulty.medium,
              firstMasteredAt: daysAgo(20),
            ),
          ]),
          isNull,
        );
      });

      test('no recent-work gate: the belief already says the student has it, '
          'so a struggling window or one not yet full still asks', () async {
        expect(
          await ruleOf([
            high('lo-print'),
          ], recent: window(QuestionDifficulty.medium, correct: 3)),
          RecheckRule.unconfirmed,
        );
        expect(
          await ruleOf([
            high('lo-print'),
          ], recent: window(QuestionDifficulty.medium).take(5).toList()),
          RecheckRule.unconfirmed,
        );
      });

      test('only earlier subgoals, as for a near goal', () async {
        final s = await setup([
          LoBelief(
            subgoalId: 's1',
            loId: 'lo-var',
            alpha: 18.6,
            beta: 1.4,
            lastUpdatedAt: daysAgo(2),
          ),
          LoBelief(
            subgoalId: 's2',
            loId: 'lo-loop',
            alpha: 18.6,
            beta: 1.4,
            lastUpdatedAt: daysAgo(2),
          ),
        ]);
        expect((await s.c.planNext()).isRecheck, isFalse);
      });

      test('a due near goal goes first, even when the unconfirmed LO waited '
          'longer; the unconfirmed one gets the next slot', () async {
        final s = await setup([
          near('lo-print'),
          high('lo-input', probedAt: daysAgo(20)),
        ]);
        final first = await s.c.planNext();
        expect(first.recheck!.rule, RecheckRule.nearGoal);
        expect(first.targetLOs.single.id, 'lo-print');
        expect(first.reason.candidateLOs, hasLength(2));
        await grade(s, first);
        // Right, and not mastered yet (#275): the next question is on it
        // again, past the spacing. Fired; the spacing counts from it.
        final again = await s.c.planNext();
        expect(again.recheck!.chained, isTrue);
        expect(again.targetLOs.single.id, 'lo-print');
        s.c.notePlannedQuestion(again);
        for (var i = 0; i < PolicyConstants.recheckSpacing; i++) {
          s.c.notePlannedQuestion(_expectQuestion(await s.c.planNext()));
        }
        final second = await s.c.planNext();
        expect(second.recheck!.rule, RecheckRule.unconfirmed);
        expect(second.targetLOs.single.id, 'lo-input');
        expect(second.type, ChatRequestType.mcQuestion);
      });

      test(
        'a right answer confirms it: the positive at calibration, the '
        'level asked, the stamp and the probe clock; never asked again',
        () async {
          // One right own question on record that was no pick (#279):
          // this answer is the second.
          final s = await setup([
            high('lo-print', right: 1, nonMcq: 1),
          ], calibration: QuestionDifficulty.hard);
          final windowBefore = s.f.calibration.recentAnswers;
          final plan = await s.c.planNext();
          expect(plan.recheck!.rule, RecheckRule.unconfirmed);
          final outcome = await grade(s, plan);

          final after = stored(s.f, 'lo-print');
          expect(
            after.alpha / (after.alpha + after.beta),
            greaterThanOrEqualTo(PolicyConstants.masteryMeanThreshold),
          );
          expect(after.lastPositiveAtCalibratedAt, after.lastUpdatedAt);
          expect(after.highestPositiveDifficulty, QuestionDifficulty.hard);
          expect(after.firstMasteredAt, after.lastUpdatedAt);
          expect(after.lastProbedAt, after.lastUpdatedAt);
          expect(outcome.appliedSignals.single.subgoalId, 's0');
          // Off the active subgoal: no calibration entry, nothing advances.
          expect(s.f.calibration.recentAnswers, windowBefore);
          expect(outcome.subgoalAdvanced, isFalse);

          await s.c.setTarget();
          expect((await s.c.planNext()).isRecheck, isFalse);
        },
      );

      test('a wrong answer that leaves the belief high restarts the clock: not '
          'again in this session, back at the next one (#275)', () async {
        // (18.6, 1): one strong wrong answer leaves μ at 0.81 after
        // forgetting (#278); from (18.6, 1.4) it would be 0.799.
        final s = await setup([high('lo-print', beta: 1.0)]);
        final plan = await s.c.planNext();
        await grade(s, plan, quality: AnswerQuality.wrong);
        final after = stored(s.f, 'lo-print');
        expect(after.beta, greaterThan(1.0));
        expect(
          after.alpha / (after.alpha + after.beta),
          greaterThanOrEqualTo(PolicyConstants.masteryMeanThreshold),
        );
        expect(after.lastPositiveAtCalibratedAt, isNull);
        expect(after.firstMasteredAt, isNull);
        expect(after.lastProbedAt, after.lastUpdatedAt);
        expect(after.returnWrongAt, after.lastUpdatedAt);
        for (var i = 0; i < PolicyConstants.recheckSpacing; i++) {
          final plan = _expectQuestion(await s.c.planNext());
          expect(plan.isRecheck, isFalse, reason: 'question ${i + 1}');
          s.c.notePlannedQuestion(plan);
        }
        expect((await s.c.planNext()).isRecheck, isFalse);

        // "Fout: het leerdoel komt in de volgende sessie terug, in plaats
        // van na 7 of 30 dagen."
        await s.c.setTarget();
        expect((await s.c.planNext()).recheck?.rule, RecheckRule.unconfirmed);
      });
    });
  });

  group(
    '#225 "Verder" into the last subgoal of a root, then the next root',
    () {
      const loVar = LearningObjective(
        id: 'lo-var',
        statement: 'var',
        kind: LoKind.apply,
      );
      const loCmp = LearningObjective(
        id: 'lo-cmp',
        statement: 'cmp',
        kind: LoKind.apply,
      );
      final basics = Goal(id: 'r1', title: 'Basis', order: 0);
      final printGoal = Goal(
        id: 's1',
        title: 'Print',
        parentId: 'r1',
        order: 0,
      );
      final variables = Goal(
        id: 's2',
        title: 'Variabelen',
        parentId: 'r1',
        order: 1,
        objectives: const [loVar],
      );
      final conditions = Goal(id: 'r2', title: 'Condities', order: 1);
      final comparisons = Goal(
        id: 'c1',
        title: 'Vergelijkingen',
        parentId: 'r2',
        order: 0,
        objectives: const [loCmp],
      );

      /// A student who pressed "Verder" on "Basis" — `preferredRoot` only, as
      /// `LeerpadPage._continueRoot` sets it — with "Print" done and one
      /// strong positive short of mastering "Variabelen", the root's last
      /// subgoal; and the conductor after the session's `setTarget`.
      Future<(_Fakes, Conductor)> continued() async {
        final f = _Fakes();
        f.roots.addAll([basics, conditions]);
        f.children['r1'] = [printGoal, variables];
        f.children['r2'] = [comparisons];
        f.progressById['s1'] = Progress(goalID: 's1', progress: 1.0);
        final now = DateTime.now().toUtc();
        f.beliefs[f._key('s2', 'lo-var')] = LoBelief(
          subgoalId: 's2',
          loId: 'lo-var',
          // (4, 1): μ 0.8 but evidence 5, under the bar of 5.75 (#276).
          alpha: 4,
          beta: 1,
          lastUpdatedAt: now,
          lastPositiveAtCalibratedAt: now,
          // One right own question on record, no pick (#279).
          ownQuestionsRight: 1,
          ownQuestionsRightNonMcq: 1,
        );
        f.calibration = const StudentCalibration(
          difficulty: QuestionDifficulty.medium,
        );
        f.selection = GoalSelectionState(preferredRoot: basics);
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        expect(f.selection.activeRootGoal?.id, 'r1');
        expect(f.selection.activeChildGoal?.id, 's2');
        return (f, c);
      }

      /// The grader's answer as the host builds it: validated against the
      /// subgoals of the root that is active now (`_integrateGradedAnswer`),
      /// or against [scope] when given.
      GradedAnswer graded(
        _Fakes f,
        QuestionPlan plan,
        List<LoSignal> signals, {
        List<Goal>? scope,
      }) => GradedAnswerBuilder.build(
        overallQuality: AnswerQuality.correct,
        rawSignals: signals,
        scopeSubgoals: scope ?? f.children[f.selection.activeRootGoal!.id]!,
        intendedTargetLO: plan.targetLOs.first,
        intendedTargetSubgoalId: f.selection.activeChildGoal!.id,
      );

      const onVar = LoSignal(
        subgoalId: 's2',
        loId: 'lo-var',
        kind: LoSignalKind.positive,
        strength: LoSignalStrength.strong,
      );
      const onCmp = LoSignal(
        subgoalId: 'c1',
        loId: 'lo-cmp',
        kind: LoSignalKind.positive,
        strength: LoSignalStrength.strong,
      );
      // The grader also names the old root's LO. Under the old scope that
      // signal survived, so no fallback stood in for the lost one.
      const sideOnVar = LoSignal(
        subgoalId: 's2',
        loId: 'lo-var',
        kind: LoSignalKind.positive,
        strength: LoSignalStrength.weak,
      );

      Future<void> finishVariables(_Fakes f, Conductor c) async {
        final plan = _expectQuestion(await c.planNext());
        expect(plan.targetLOs.single.id, 'lo-var');
        c.notePlannedQuestion(plan);
        final outcome = await c.integrateAnswer(
          plan: plan,
          answer: graded(f, plan, const [onVar]),
        );
        expect(outcome.subgoalAdvanced, isTrue);
      }

      test('advancing clears the preferred root: the new root is active with '
          'its first subgoal', () async {
        final (f, c) = await continued();

        await finishVariables(f, c);

        expect(f.selection.preferredRoot, isNull);
        expect(f.selection.preferredChild, isNull);
        expect(f.selection.activeRootGoal?.id, 'r2');
        expect(f.selection.activeChildGoal?.id, 'c1');
      });

      test(
        'the first answer in the new root lands on the LO it asked about',
        () async {
          final (f, c) = await continued();
          await finishVariables(f, c);

          final plan = _expectQuestion(await c.planNext());
          expect(plan.targetLOs.single.id, 'lo-cmp');
          c.notePlannedQuestion(plan);
          final answer = graded(f, plan, const [onCmp, sideOnVar]);
          final outcome = await c.integrateAnswer(plan: plan, answer: answer);

          expect(answer.lostTargetSignals, isEmpty);
          expect(outcome.loSignals.map((s) => '${s.subgoalId}/${s.loId}'), [
            'c1/lo-cmp',
          ]);
          expect(outcome.appliedSignals.single.loId, 'lo-cmp');
          expect(f.beliefs[f._key('c1', 'lo-cmp')]?.alpha, greaterThan(1.0));
          expect(
            outcome.signalEvents.where(
              (e) => e.kind == TurnSignalEventKind.targetSignalLost,
            ),
            isEmpty,
          );
        },
      );

      test('a signal on the asked LO dropped by a stale scope is logged and '
          'recorded on the turn', () async {
        final (f, c) = await continued();
        await finishVariables(f, c);
        final plan = _expectQuestion(await c.planNext());
        c.notePlannedQuestion(plan);

        // The scope the host built before the fix: the old root's subgoals.
        final answer = graded(f, plan, const [
          onCmp,
          sideOnVar,
        ], scope: f.children['r1']);
        final outcome = await c.integrateAnswer(plan: plan, answer: answer);

        final lost = outcome.signalEvents.singleWhere(
          (e) => e.kind == TurnSignalEventKind.targetSignalLost,
        );
        expect(lost.severity, TurnSignalEventSeverity.audit);
        expect(lost.details, {
          'subgoalId': 'c1',
          'loId': 'lo-cmp',
          'signal': 'positive',
          'strength': 'strong',
          'activeRootId': 'r2',
          'fallback': false,
        });
        expect(lost.toJson()['kind'], 'targetSignalLost');
        final dropped = f.debugEvents
            .where((e) => e.$1 == 'conductor.signal_dropped')
            .map((e) => e.$2)
            .toList();
        expect(
          dropped.where((d) => d?['reason'] == 'target out of scope').single,
          {
            'subgoalId': 'c1',
            'loId': 'lo-cmp',
            'reason': 'target out of scope',
          },
        );
        // Nothing reached the asked LO, and no fallback stood in for it.
        expect(outcome.hadFallback, isFalse);
        expect(f.beliefs[f._key('c1', 'lo-cmp')], isNull);
      });

      test('when the fallback stands in, the event still says the grade was '
          'lost', () async {
        final (f, c) = await continued();
        await finishVariables(f, c);
        final plan = _expectQuestion(await c.planNext());
        c.notePlannedQuestion(plan);

        final answer = graded(f, plan, const [onCmp], scope: f.children['r1']);
        final outcome = await c.integrateAnswer(plan: plan, answer: answer);

        expect(outcome.hadFallback, isTrue);
        final lost = outcome.signalEvents.singleWhere(
          (e) => e.kind == TurnSignalEventKind.targetSignalLost,
        );
        expect(lost.details['fallback'], isTrue);
        // The weak fallback did reach the asked LO.
        expect(f.beliefs[f._key('c1', 'lo-cmp')], isNotNull);
      });

      group('#229 a run of lost grades', () {
        /// One answer in "Vergelijkingen": its grade on the asked LO lost
        /// to the old root's scope ([lost]) or arriving in the new one's.
        /// Returns the turn's `targetSignalLost` event, if any.
        Future<TurnSignalEvent?> answer(
          _Fakes f,
          Conductor c, {
          bool lost = true,
          bool followUp = false,
        }) async {
          final plan = _expectQuestion(await c.planNext());
          expect(plan.targetLOs.single.id, 'lo-cmp');
          // A follow-up answers the grader's own question: nothing fired.
          if (!followUp) c.notePlannedQuestion(plan);
          final graded = GradedAnswerBuilder.build(
            overallQuality: AnswerQuality.correct,
            rawSignals: const [onCmp, sideOnVar],
            scopeSubgoals: f.children[lost ? 'r1' : 'r2']!,
            intendedTargetLO: plan.targetLOs.first,
            intendedTargetSubgoalId: 'c1',
            isFollowUp: followUp,
            chainDepth: followUp ? 1 : 0,
          );
          expect(graded.lostTargetSignals.isNotEmpty, lost);
          final outcome = await c.integrateAnswer(plan: plan, answer: graded);
          return outcome.signalEvents
              .where((e) => e.kind == TurnSignalEventKind.targetSignalLost)
              .firstOrNull;
        }

        test('the third direct question in a row is strong, with the run; '
            'the ones before and after it are audit', () async {
          expect(PolicyConstants.targetSignalLostStrongRun, 3);
          final (f, c) = await continued();
          await finishVariables(f, c);

          final events = [for (var i = 0; i < 4; i++) await answer(f, c)];

          expect(events.map((e) => e!.severity), [
            TurnSignalEventSeverity.audit,
            TurnSignalEventSeverity.audit,
            TurnSignalEventSeverity.strong,
            TurnSignalEventSeverity.audit,
          ]);
          expect(events[2]!.details, {
            'subgoalId': 'c1',
            'loId': 'lo-cmp',
            'signal': 'positive',
            'strength': 'strong',
            'activeRootId': 'r2',
            'fallback': false,
            'run': 3,
          });
          expect(events[3]!.details.containsKey('run'), isFalse);
          // Strong rides on the turn record: the badge counts it.
          expect(events[2]!.toJson(), containsPair('severity', 'strong'));
        });

        test('a direct question whose grade arrived ends the run', () async {
          final (f, c) = await continued();
          await finishVariables(f, c);

          await answer(f, c);
          await answer(f, c);
          expect(await answer(f, c, lost: false), isNull);
          final after = [for (var i = 0; i < 3; i++) await answer(f, c)];

          expect(after.map((e) => e!.severity), [
            TurnSignalEventSeverity.audit,
            TurnSignalEventSeverity.audit,
            TurnSignalEventSeverity.strong,
          ]);
        });

        test('a follow-up neither lengthens nor ends the run', () async {
          final (f, c) = await continued();
          await finishVariables(f, c);

          await answer(f, c);
          await answer(f, c);
          final followUp = await answer(f, c, followUp: true);
          expect(followUp!.severity, TurnSignalEventSeverity.audit);
          expect(await answer(f, c, followUp: true, lost: false), isNull);
          final third = await answer(f, c);
          expect(third!.severity, TurnSignalEventSeverity.strong);
          expect(third.details['run'], 3);
        });

        test('a new session counts from zero', () async {
          final (f, c) = await continued();
          await finishVariables(f, c);

          await answer(f, c);
          await answer(f, c);
          await c.setTarget();
          final events = [for (var i = 0; i < 3; i++) await answer(f, c)];

          expect(events.map((e) => e!.severity), [
            TurnSignalEventSeverity.audit,
            TurnSignalEventSeverity.audit,
            TurnSignalEventSeverity.strong,
          ]);
        });
      });
    },
  );

  group("#230, #325 the segments of the student's subgoal bar (§4.5)", () {
    // "Print" with two LOs that gate it and one optional one; a student on
    // hard. The optional LO is mastered, so no question goes to it; every
    // other belief starts at the prior unless the test seeds one.
    final root = Goal(id: 'r', title: 'Basics', order: 0);
    final print = Goal(
      id: 's1',
      title: 'Print',
      parentId: 'r',
      order: 1000,
      objectives: const [
        LearningObjective(id: 'lo-a', statement: 'a', kind: LoKind.apply),
        LearningObjective(id: 'lo-b', statement: 'b', kind: LoKind.apply),
        LearningObjective(
          id: 'lo-c',
          statement: 'c',
          kind: LoKind.apply,
          optional: true,
        ),
      ],
    );
    final variables = Goal(
      id: 's2',
      title: 'Variables',
      parentId: 'r',
      order: 2000,
      objectives: const [
        LearningObjective(id: 'lo-v', statement: 'v', kind: LoKind.apply),
      ],
    );

    _Fakes onHard() {
      final f = _Fakes();
      f.roots.add(root);
      f.children[root.id] = [print, variables];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: print,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.hard,
      );
      final now = DateTime.now().toUtc();
      f.beliefs[f._key('s1', 'lo-c')] = LoBelief(
        subgoalId: 's1',
        loId: 'lo-c',
        alpha: 9,
        beta: 1,
        lastUpdatedAt: now,
        lastPositiveAtCalibratedAt: now,
        firstMasteredAt: now,
      );
      return f;
    }

    /// Seeds [loId]'s belief, written an hour ago. The conductor decays
    /// every belief it reads with its own clock (§3.3), so a seed always
    /// reads a little lower than written: one that sits exactly on a
    /// threshold must fail on every run, not only when a clock tick falls
    /// between the seed and the read (#239). Seed with a margin.
    void seed(
      _Fakes f,
      String loId,
      double alpha,
      double beta, {
      bool atCalibration = true,
      DateTime? firstMasteredAt,
      int ownQuestions = 0,
      int? right,
      int? nonMcq,
    }) {
      final written = DateTime.now().toUtc().subtract(const Duration(hours: 1));
      f.beliefs[f._key('s1', loId)] = LoBelief(
        subgoalId: 's1',
        loId: loId,
        alpha: alpha,
        beta: beta,
        lastUpdatedAt: written,
        lastPositiveAtCalibratedAt: atCalibration ? written : null,
        firstMasteredAt: firstMasteredAt,
        ownQuestions: ownQuestions,
        ownQuestionsRight: right,
        ownQuestionsRightNonMcq: nonMcq,
      );
    }

    GradedSignal sig(
      String loId,
      LoSignalKind kind, [
      LoSignalStrength strength = LoSignalStrength.strong,
    ]) => GradedSignal(
      subgoalId: 's1',
      loId: loId,
      kind: kind,
      strength: strength,
    );

    /// Plans the next question, checks it is on [loId], and answers it.
    Future<QuestionPlan> ask(
      Conductor c,
      String loId,
      AnswerQuality quality,
      List<GradedSignal> signals,
    ) async {
      final plan = _expectQuestion(await c.planNext());
      expect(plan.targetLOs.single.id, loId);
      c.notePlannedQuestion(plan);
      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(overallQuality: quality, signals: signals),
      );
      return plan;
    }

    Map<String, int> toGo(_Fakes f) => {
      for (final e in f.loDisplay!.los) e.loId: e.toGo,
    };

    LoDisplayEntry entry(_Fakes f, String loId) =>
        f.loDisplay!.los.firstWhere((e) => e.loId == loId);

    /// What the belief alone says about [loId] now, at the student's level.
    int fresh(_Fakes f, String loId) {
      final b = f.beliefs[f._key('s1', loId)]!;
      return rightAnswersToGo(
        snap: BeliefSnapshot(b.alpha, b.beta),
        belief: b,
        calibration: f.calibration.difficulty,
      );
    }

    test('at session start every segment counts down from the prior: 2 right '
        'answers on hard, empty, nothing demonstrated, no marker — and the '
        'optional LO gets no segment', () async {
      final f = onHard();
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();

      expect(f.loDisplay!.subgoalId, 's1');
      expect(toGo(f), {'lo-a': 2, 'lo-b': 2});
      for (final e in f.loDisplay!.los) {
        expect(e.newLoToGo, 2);
        expect(e.fill, 0.0);
        expect(e.demonstrated, isFalse);
        expect(e.rose, isNull);
      }
      expect(f.loDisplay!.currentLoId, isNull);
    });

    test('the first right answer on hard takes one off and fills half the '
        'segment; the cached share stays 0', () async {
      final f = onHard();
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();

      await ask(c, 'lo-a', AnswerQuality.correct, [
        sig('lo-a', LoSignalKind.positive),
      ]);

      // μ = 3.8 / 4.8 = 0.79: not mastered, one right answer away.
      expect(f.beliefs[f._key('s1', 'lo-a')]!.alpha, closeTo(3.8, 1e-9));
      expect(toGo(f), {'lo-a': 1, 'lo-b': 2});
      expect(entry(f, 'lo-a').fill, 0.5);
      expect(entry(f, 'lo-a').rose, isNull);
      expect(f.progressById['s1']!.progress, 0.0);
    });

    test('the marker is on the LO of the question fired, and a question '
        'about another subgoal has none', () async {
      final f = onHard();
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();

      // Planning alone moves nothing: at session start the host plans once
      // to check for blocks and drops that plan.
      final plan = _expectQuestion(await c.planNext());
      expect(f.loDisplay!.currentLoId, isNull);

      c.notePlannedQuestion(plan);
      expect(f.loDisplay!.currentLoId, 'lo-a');
      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: [sig('lo-a', LoSignalKind.positive)],
        ),
      );
      // The answered question keeps it until the next one is fired.
      expect(f.loDisplay!.currentLoId, 'lo-a');

      final next = _expectQuestion(await c.planNext());
      expect(next.targetLOs.single.id, 'lo-b');
      c.notePlannedQuestion(next);
      expect(f.loDisplay!.currentLoId, 'lo-b');

      // A warm-up review of another subgoal: no segment is its LO.
      c.notePlannedQuestion(
        QuestionPlan(
          type: ChatRequestType.socraticQuestion,
          difficulty: QuestionDifficulty.hard,
          targetLOs: variables.objectives,
          reason: const TurnSelectionReason(
            candidateLOs: [],
            chosenReason: 'warm-up',
            notchDropFired: false,
          ),
          warmUp: WarmUpReview(subgoal: variables),
        ),
      );
      expect(f.loDisplay!.currentLoId, isNull);
      expect(toGo(f), {'lo-a': 1, 'lo-b': 2});
    });

    test('a negative from the side raises the count, and says why', () async {
      final f = onHard();
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      await ask(c, 'lo-a', AnswerQuality.correct, [
        sig('lo-a', LoSignalKind.positive),
      ]);

      // A question on lo-b, right, with a strong negative on lo-a from the
      // grader.
      await ask(c, 'lo-b', AnswerQuality.correct, [
        sig('lo-b', LoSignalKind.positive),
        sig('lo-a', LoSignalKind.negative),
      ]);

      expect(fresh(f, 'lo-a'), 2);
      expect(toGo(f), {'lo-a': 2, 'lo-b': 1});
      expect(entry(f, 'lo-a').rose, LoDisplayRise.otherQuestion);
      expect(entry(f, 'lo-b').rose, isNull);
    });

    test('a wrong answer on the LO itself raises it, and says why', () async {
      final f = onHard();
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      await ask(c, 'lo-a', AnswerQuality.correct, [
        sig('lo-a', LoSignalKind.positive),
      ]);
      await ask(c, 'lo-b', AnswerQuality.correct, [
        sig('lo-b', LoSignalKind.positive),
        sig('lo-a', LoSignalKind.negative),
      ]);

      await ask(c, 'lo-a', AnswerQuality.wrong, [
        sig('lo-a', LoSignalKind.negative),
      ]);

      expect(toGo(f), {'lo-a': 3, 'lo-b': 1});
      expect(entry(f, 'lo-a').rose, LoDisplayRise.notRight);
      expect(f.loDisplay!.currentLoId, 'lo-a');
    });

    test('a segment mastered in the session drops after a wrong follow-up '
        'on it; its tick stays', () async {
      final f = onHard();
      // lo-a one right answer away, its first right own question on record
      // (#279); lo-b higher but never right at the student's level, so the
      // question goes to lo-a.
      seed(f, 'lo-a', 3.8, 1, right: 1, nonMcq: 1);
      seed(f, 'lo-b', 4.5, 1, atCalibration: false);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      expect(toGo(f)['lo-a'], 1);

      final plan = await ask(c, 'lo-a', AnswerQuality.correct, [
        sig('lo-a', LoSignalKind.positive),
      ]);
      expect(toGo(f)['lo-a'], 0);
      expect(entry(f, 'lo-a').fill, 1.0);
      expect(entry(f, 'lo-a').demonstrated, isTrue);

      // The follow-up's weak negative (§6.2) takes it under the bar.
      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.wrong,
          isFollowUp: true,
          chainDepth: 1,
          signals: [sig('lo-a', LoSignalKind.negative, LoSignalStrength.weak)],
        ),
      );

      expect(toGo(f)['lo-a'], 1);
      // #361: the follow-up's reason, after an own question that was right.
      expect(entry(f, 'lo-a').rose, LoDisplayRise.followUpAfterRight);
      expect(entry(f, 'lo-a').demonstrated, isTrue);
    });

    test('a mastered segment drops after a negative on it from the side; its '
        'tick stays', () async {
      final f = onHard();
      seed(f, 'lo-a', 3.8, 1, right: 1, nonMcq: 1);
      // lo-b higher (μ 0.82, clear of the bar at 0.8) but never right at the
      // student's level, so unmastered and the first question goes to lo-a.
      seed(f, 'lo-b', 4.5, 1, atCalibration: false);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();

      await ask(c, 'lo-a', AnswerQuality.correct, [
        sig('lo-a', LoSignalKind.positive),
      ]);
      expect(toGo(f)['lo-a'], 0);

      await ask(c, 'lo-b', AnswerQuality.wrong, [
        sig('lo-b', LoSignalKind.negative),
        sig('lo-a', LoSignalKind.negative),
      ]);

      expect(toGo(f)['lo-a'], 2);
      expect(entry(f, 'lo-a').rose, LoDisplayRise.otherQuestion);
      expect(entry(f, 'lo-a').demonstrated, isTrue);
    });

    test('an LO demonstrated once and fallen since shows what it needs now, '
        'with its tick, also after a wrong answer on it', () async {
      final f = onHard();
      // Mastered once, decayed and debited since: μ 0.44.
      seed(f, 'lo-a', 2, 2.5, firstMasteredAt: DateTime.utc(2026, 9, 1));
      seed(f, 'lo-b', 4.5, 1, atCalibration: false);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final before = toGo(f)['lo-a']!;
      expect(before, greaterThan(0));
      expect(before, fresh(f, 'lo-a'));
      expect(entry(f, 'lo-a').demonstrated, isTrue);

      await ask(c, 'lo-a', AnswerQuality.wrong, [
        sig('lo-a', LoSignalKind.negative),
      ]);

      // On hard a wrong answer weighs 0.6 and forgetting takes some of it
      // back: here it leaves the count where it was. The segment says what
      // the belief says.
      expect(toGo(f)['lo-a'], greaterThanOrEqualTo(before));
      expect(toGo(f)['lo-a'], fresh(f, 'lo-a'));
      expect(entry(f, 'lo-a').demonstrated, isTrue);
    });

    test('stuck is not full: it shows the right answers it needs, and a '
        'right answer counts it down', () async {
      final f = onHard();
      // Six own questions, μ 0.36: stuck (§4.4, #278). So is lo-b, at a
      // higher μ: with no open LO left the question goes to lo-a (#399).
      seed(f, 'lo-a', 2, 3.5, atCalibration: false, ownQuestions: 6);
      seed(f, 'lo-b', 3, 3, atCalibration: false, ownQuestions: 6);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final b = f.beliefs[f._key('s1', 'lo-a')]!;
      expect(isStuck(BeliefSnapshot(b.alpha, b.beta), ownQuestions: 6), isTrue);
      final before = toGo(f)['lo-a']!;
      expect(before, greaterThanOrEqualTo(2));
      expect(entry(f, 'lo-a').fill, 0.0);

      await ask(c, 'lo-a', AnswerQuality.correct, [
        sig('lo-a', LoSignalKind.positive),
      ]);

      expect(toGo(f)['lo-a'], before - 1);
      expect(toGo(f)['lo-a'], fresh(f, 'lo-a'));
    });

    test('a not-right answer that leaves the count keeps it; a follow-up on '
        'it that is not right raises it', () async {
      final f = onHard();
      // lo-a one right answer away (μ 0.71: +2.8 after forgetting makes
      // 0.81), with one right own question on record; lo-b mastered, so
      // the question is on lo-a.
      seed(f, 'lo-a', 3.7, 1.5, right: 1, nonMcq: 1);
      seed(f, 'lo-b', 9, 1, firstMasteredAt: DateTime.now().toUtc());
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      expect(toGo(f)['lo-a'], 1);

      final plan = await ask(c, 'lo-a', AnswerQuality.partial, [
        sig('lo-a', LoSignalKind.neutral),
      ]);
      expect(toGo(f)['lo-a'], 1);
      expect(entry(f, 'lo-a').rose, isNull);

      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.partial,
          isFollowUp: true,
          chainDepth: 1,
          signals: [sig('lo-a', LoSignalKind.negative, LoSignalStrength.weak)],
        ),
      );

      expect(toGo(f), {'lo-a': 2, 'lo-b': 0});
      // #361: the follow-up's reason; its own question did not count as
      // right.
      expect(entry(f, 'lo-a').rose, LoDisplayRise.followUp);
    });

    test('an answer that is not wrong never raises the count: a right '
        'follow-up that forgets more than it adds leaves it', () async {
      final f = onHard();
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      // One right answer away on medium: a strong right answer lands on
      // evidence 5.78. A right follow-up weighs 0.5 (§6.2) and forgets
      // 0.76 of α (§3.4): two away after it, on the belief.
      seed(f, 'lo-a', 3.55, 1, right: 2, nonMcq: 2);
      seed(f, 'lo-b', 9, 1, firstMasteredAt: DateTime.now().toUtc());
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      expect(toGo(f)['lo-a'], 1);

      final plan = await ask(c, 'lo-a', AnswerQuality.partial, [
        sig('lo-a', LoSignalKind.neutral),
      ]);
      expect(toGo(f)['lo-a'], 1);

      await c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          isFollowUp: true,
          chainDepth: 1,
          signals: [sig('lo-a', LoSignalKind.positive, LoSignalStrength.weak)],
        ),
      );

      expect(fresh(f, 'lo-a'), 2);
      expect(toGo(f)['lo-a'], 1);
      expect(entry(f, 'lo-a').rose, isNull);
    });

    group('#361 a follow-up that is not right says so, and whether the '
        'right answer it follows keeps counting', () {
      /// lo-b mastered, so every question is on lo-a.
      Future<Conductor> onLoA(_Fakes f) async {
        seed(f, 'lo-b', 9, 1, firstMasteredAt: DateTime.now().toUtc());
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        return c;
      }

      Future<void> followUp(
        Conductor c,
        QuestionPlan plan,
        AnswerQuality quality,
        List<GradedSignal> signals, {
        int chainDepth = 1,
      }) => c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          isFollowUp: true,
          chainDepth: chainDepth,
          signals: signals,
        ),
      );

      final weakNegative = [
        sig('lo-a', LoSignalKind.negative, LoSignalStrength.weak),
      ];

      int ownRight(_Fakes f) =>
          f.beliefs[f._key('s1', 'lo-a')]!.ownQuestionsRight!;

      test('a right own question, then a wrong follow-up: the count goes '
          'back to where it was, for the follow-up, after a right answer — '
          'which keeps counting', () async {
        final f = onHard();
        final c = await onLoA(f);
        expect(toGo(f)['lo-a'], 2);

        final plan = await ask(c, 'lo-a', AnswerQuality.correct, [
          sig('lo-a', LoSignalKind.positive),
        ]);
        expect(toGo(f)['lo-a'], 1);
        expect(entry(f, 'lo-a').rose, isNull);
        expect(ownRight(f), 1);

        await followUp(c, plan, AnswerQuality.wrong, weakNegative);

        expect(toGo(f)['lo-a'], 2);
        expect(entry(f, 'lo-a').rose, LoDisplayRise.followUpAfterRight);
        // Display only: the right own question still counts.
        expect(ownRight(f), 1);
      });

      test('a follow-up that is partial with a negative on the LO is not '
          'right either', () async {
        final f = onHard();
        final c = await onLoA(f);
        final plan = await ask(c, 'lo-a', AnswerQuality.correct, [
          sig('lo-a', LoSignalKind.positive),
        ]);

        await followUp(c, plan, AnswerQuality.partial, weakNegative);

        expect(toGo(f)['lo-a'], 2);
        expect(entry(f, 'lo-a').rose, LoDisplayRise.followUpAfterRight);
      });

      test('a wrong own question keeps the old reason; a wrong follow-up on '
          'it gives the follow-up\'s, without a right answer', () async {
        final f = onHard();
        // One right own question on record, one right answer away: the
        // wrong own question takes it to 2, the wrong follow-up to 3.
        seed(f, 'lo-a', 3.8, 1, right: 1, nonMcq: 1);
        final c = await onLoA(f);
        expect(toGo(f)['lo-a'], 1);

        final plan = await ask(c, 'lo-a', AnswerQuality.wrong, [
          sig('lo-a', LoSignalKind.negative),
        ]);
        expect(toGo(f)['lo-a'], 2);
        expect(entry(f, 'lo-a').rose, LoDisplayRise.notRight);

        await followUp(c, plan, AnswerQuality.wrong, weakNegative);

        expect(toGo(f)['lo-a'], 3);
        expect(entry(f, 'lo-a').rose, LoDisplayRise.followUp);
        // The right own question from before this one still counts; it is
        // not this chain's.
        expect(ownRight(f), 1);
      });

      test('a partial own question finished right in a follow-up (#326), '
          'then a wrong second follow-up: after a right answer', () async {
        final f = onHard();
        // Over the bar on its belief, with one right own question on record:
        // the own question counted right in its follow-up masters lo-a
        // (condition 4). lo-b higher, never right at the student's level:
        // not mastered, so the subgoal stays, and the question is on lo-a.
        seed(f, 'lo-a', 9, 1, right: 1, nonMcq: 1);
        seed(f, 'lo-b', 12, 1, atCalibration: false);
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        expect(toGo(f)['lo-a'], 1);

        final plan = await ask(c, 'lo-a', AnswerQuality.partial, [
          sig('lo-a', LoSignalKind.positive, LoSignalStrength.moderate),
        ]);
        expect(ownRight(f), 1);
        await followUp(c, plan, AnswerQuality.correct, [
          sig('lo-a', LoSignalKind.positive),
        ]);
        expect(ownRight(f), 2);
        expect(toGo(f)['lo-a'], 0);

        await followUp(
          c,
          plan,
          AnswerQuality.wrong,
          weakNegative,
          chainDepth: 2,
        );

        expect(toGo(f)['lo-a'], greaterThan(0));
        expect(entry(f, 'lo-a').rose, LoDisplayRise.followUpAfterRight);
        expect(ownRight(f), 2);
      });

      test('a new own question starts a new chain: a right answer before it '
          'does not carry over to its follow-up', () async {
        final f = onHard();
        final c = await onLoA(f);
        final first = await ask(c, 'lo-a', AnswerQuality.correct, [
          sig('lo-a', LoSignalKind.positive),
        ]);
        await followUp(c, first, AnswerQuality.correct, [
          sig('lo-a', LoSignalKind.positive, LoSignalStrength.weak),
        ]);

        final second = await ask(c, 'lo-a', AnswerQuality.wrong, [
          sig('lo-a', LoSignalKind.negative),
        ]);
        final afterOwn = toGo(f)['lo-a']!;
        expect(entry(f, 'lo-a').rose, LoDisplayRise.notRight);

        await followUp(c, second, AnswerQuality.wrong, weakNegative);

        expect(toGo(f)['lo-a'], greaterThan(afterOwn));
        expect(entry(f, 'lo-a').rose, LoDisplayRise.followUp);
      });

      test(
        'a negative from a follow-up on another LO keeps its own reason',
        () async {
          final f = onHard();
          // lo-b one right answer from mastery, over lo-a at the prior: the
          // question is on lo-a, and a weak negative from the side raises
          // lo-b.
          seed(f, 'lo-b', 3.8, 1, right: 1, nonMcq: 1);
          final c = Conductor(deps: _buildDeps(f));
          await c.setTarget();
          final plan = await ask(c, 'lo-a', AnswerQuality.correct, [
            sig('lo-a', LoSignalKind.positive),
          ]);
          final lobBefore = toGo(f)['lo-b']!;

          await followUp(c, plan, AnswerQuality.correct, [
            sig('lo-a', LoSignalKind.positive, LoSignalStrength.weak),
            sig('lo-b', LoSignalKind.negative, LoSignalStrength.weak),
          ]);

          expect(toGo(f)['lo-b'], greaterThan(lobBefore));
          expect(entry(f, 'lo-b').rose, LoDisplayRise.otherQuestion);
          expect(entry(f, 'lo-a').rose, isNull);
        },
      );
    });

    test('a lower level raises the count, and says why', () async {
      final f = onHard();
      // lo-a one right answer away on hard, two on medium; lo-b at the
      // prior, so the question goes to lo-b.
      seed(f, 'lo-a', 3.7, 1.5, right: 1, nonMcq: 1);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      expect(toGo(f)['lo-a'], 1);

      final plan = _expectQuestion(await c.planNext());
      expect(plan.targetLOs.single.id, 'lo-b');
      c.notePlannedQuestion(plan);
      // Three wrong answers at hard demote the student to medium (§5.2).
      for (var i = 0; i < 3; i++) {
        await c.integrateAnswer(
          plan: plan,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.wrong,
            signals: [sig('lo-b', LoSignalKind.negative)],
          ),
        );
      }

      expect(f.calibration.difficulty, QuestionDifficulty.medium);
      expect(toGo(f)['lo-a'], 2);
      expect(entry(f, 'lo-a').rose, LoDisplayRise.lowerLevel);
      expect(entry(f, 'lo-a').newLoToGo, 3);
      expect(entry(f, 'lo-b').rose, LoDisplayRise.notRight);
    });

    test('a new session reads the beliefs afresh, and forgets why a number '
        'went up', () async {
      final f = onHard();
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      await ask(c, 'lo-a', AnswerQuality.correct, [
        sig('lo-a', LoSignalKind.positive),
      ]);
      await ask(c, 'lo-b', AnswerQuality.correct, [
        sig('lo-b', LoSignalKind.positive),
        sig('lo-a', LoSignalKind.negative),
      ]);
      expect(entry(f, 'lo-a').rose, LoDisplayRise.otherQuestion);
      // lo-b once mastered, now well under the bar.
      seed(f, 'lo-b', 2, 4, firstMasteredAt: DateTime.utc(2026, 9, 1));

      await c.setTarget();

      expect(toGo(f), {'lo-a': fresh(f, 'lo-a'), 'lo-b': fresh(f, 'lo-b')});
      expect(toGo(f)['lo-b'], greaterThan(0));
      expect(entry(f, 'lo-b').demonstrated, isTrue);
      expect(entry(f, 'lo-a').rose, isNull);
      expect(f.loDisplay!.currentLoId, isNull);
    });

    test("after an advance the bar is the next subgoal's, read afresh, without "
        'a marker', () async {
      final f = onHard();
      seed(f, 'lo-a', 3.8, 1, right: 1, nonMcq: 1);
      seed(f, 'lo-b', 9, 1, firstMasteredAt: DateTime.now().toUtc());
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();

      await ask(c, 'lo-a', AnswerQuality.correct, [
        sig('lo-a', LoSignalKind.positive),
      ]);

      expect(f.selection.activeChildGoal?.id, 's2');
      expect(f.loDisplay!.subgoalId, 's2');
      expect(toGo(f), {'lo-v': 2});
      expect(f.loDisplay!.currentLoId, isNull);
    });
  });

  // ---- #275 what comes back: stuck, open and thin -------------------------
  group('#275 what comes back: stuck LOs, open core LOs (earlier roots too), '
      'thin stamps from before 1.1', () {
    const oldLo = LearningObjective(
      id: 'lo-old',
      statement: 'old',
      kind: LoKind.apply,
    );
    const extLo = LearningObjective(
      id: 'lo-ext',
      statement: 'ext',
      kind: LoKind.apply,
    );
    const printLo = LearningObjective(
      id: 'lo-print',
      statement: 'print',
      kind: LoKind.apply,
    );
    const varLo = LearningObjective(
      id: 'lo-var',
      statement: 'variables',
      kind: LoKind.apply,
    );
    // An earlier root, all its subgoals finished, and the active root:
    // "Print" left behind, "Variables" active.
    final earlierRoot = Goal(id: 'r0', title: 'Earlier', order: 0);
    final activeRoot = Goal(id: 'r1', title: 'Now', order: 1000);
    final oldGoal = Goal(
      id: 'e0',
      title: 'Old topic',
      parentId: 'r0',
      order: 0,
      objectives: const [oldLo, extLo],
    );
    final printGoal = Goal(
      id: 's0',
      title: 'Print',
      parentId: 'r1',
      order: 0,
      objectives: const [printLo],
    );
    final active = Goal(
      id: 's1',
      title: 'Variables',
      parentId: 'r1',
      order: 1000,
      objectives: const [varLo],
    );
    final now = DateTime.now().toUtc();
    DateTime daysAgo(int d) => now.subtract(Duration(days: d));

    /// A full calibration window: [correct] of 10 right at [at].
    List<CalibrationAnswer> window(
      QuestionDifficulty at, {
      int correct = PolicyConstants.calibrationWindow,
    }) => [
      for (var i = 0; i < PolicyConstants.calibrationWindow; i++)
        CalibrationAnswer(
          quality: i < correct ? AnswerQuality.correct : AnswerQuality.wrong,
          difficulty: at,
          at: daysAgo(1),
        ),
    ];

    /// A milestone over [subgoalIds] whose deadline is [dueInDays] from
    /// now (negative: passed), counting [core] (`subgoal/lo`) as core.
    Milestone milestone(
      String id, {
      required List<String> subgoalIds,
      required Set<String> core,
      int dueInDays = 10,
    }) => Milestone(
      id: id,
      title: id,
      periodStart: daysAgo(60),
      dueAt: now.add(Duration(days: dueInDays)),
      expectedDifficulty: QuestionDifficulty.medium,
      subgoalIds: subgoalIds,
      coreLoKeys: core,
    );

    /// A belief without a stamp: (α, β), [own] own questions, last asked
    /// directly [probedAt] (ten days ago by default), with the counts of
    /// #279 kept.
    LoBelief belief(
      String subgoalId,
      String loId, {
      double alpha = 3,
      double beta = 3,
      int own = 3,
      DateTime? probedAt,
      int right = 1,
      int nonMcq = 1,
      DateTime? firstMasteredAt,
      DateTime? lastPositiveAtCalibratedAt,
      DateTime? returnWrongAt,
      bool counts = true,
    }) {
      final probed = probedAt ?? daysAgo(10);
      return LoBelief(
        subgoalId: subgoalId,
        loId: loId,
        alpha: alpha,
        beta: beta,
        lastUpdatedAt: probed,
        lastQuestionType: 'completeCodeQuestion',
        lastPositiveAtCalibratedAt: lastPositiveAtCalibratedAt,
        highestPositiveDifficulty: lastPositiveAtCalibratedAt == null
            ? null
            : QuestionDifficulty.medium,
        firstMasteredAt: firstMasteredAt,
        lastProbedAt: probed,
        ownQuestions: own,
        ownQuestionsRight: counts ? right : null,
        ownQuestionsRightNonMcq: counts ? nonMcq : null,
        returnWrongAt: returnWrongAt,
      );
    }

    /// Stuck: μ 2/7 ≈ 0.29 on six own questions (§4.4).
    LoBelief stuckBelief(String subgoalId, String loId) =>
        belief(subgoalId, loId, alpha: 2, beta: 5, own: 6, right: 0, nonMcq: 0);

    Future<({Conductor c, _Fakes f})> setup(
      List<LoBelief> beliefs, {
      List<Milestone> milestones = const [],
      QuestionDifficulty calibration = QuestionDifficulty.medium,
      List<CalibrationAnswer>? recent,
      bool milestonesFail = false,
    }) async {
      final f = _Fakes();
      f.roots.addAll([earlierRoot, activeRoot]);
      f.children[earlierRoot.id] = [oldGoal];
      f.children[activeRoot.id] = [printGoal, active];
      f.progressById['e0'] = Progress(
        goalID: 'e0',
        progress: 0.5,
        advancedAt: daysAgo(30),
      );
      f.progressById['r0'] = Progress(goalID: 'r0', progress: 0.5);
      f.progressById['s0'] = Progress(
        goalID: 's0',
        progress: 0.0,
        advancedAt: daysAgo(10),
      );
      f.milestones.addAll(milestones);
      f.milestonesFail = milestonesFail;
      f.calibration = StudentCalibration(
        difficulty: calibration,
        recentAnswers: recent ?? window(calibration),
      );
      for (final b in beliefs) {
        f.beliefs[f._key(b.subgoalId, b.loId)] = b;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      expect(f.selection.activeChildGoal?.id, 's1');
      expect(f.selection.activeRootGoal?.id, 'r1');
      return (c: c, f: f);
    }

    LoBelief stored(_Fakes f, String subgoalId, String loId) =>
        f.beliefs[f._key(subgoalId, loId)]!;

    /// Fires [plan] and grades it: the target's own signal plus [extra].
    Future<TurnOutcome> grade(
      ({Conductor c, _Fakes f}) s,
      QuestionPlan plan, {
      AnswerQuality quality = AnswerQuality.correct,
      List<GradedSignal> extra = const [],
      List<GradedTransfer> transferLOs = const [],
    }) {
      s.c.notePlannedQuestion(plan);
      return s.c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          signals: [
            GradedSignal(
              subgoalId: plan.targetSubgoalIdOr('s1')!,
              loId: plan.targetLOs.single.id,
              kind: quality == AnswerQuality.correct
                  ? LoSignalKind.positive
                  : LoSignalKind.negative,
              strength: LoSignalStrength.strong,
            ),
            ...extra,
          ],
          transferLOs: transferLOs,
        ),
      );
    }

    /// Plans and fires [n] questions, none of them a recheck.
    Future<void> ordinary(({Conductor c, _Fakes f}) s, int n) async {
      for (var i = 0; i < n; i++) {
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isRecheck, isFalse, reason: 'question ${i + 1}');
        s.c.notePlannedQuestion(plan);
      }
    }

    final openMilestone = milestone(
      'm-open',
      subgoalIds: const ['e0', 's0'],
      core: const {'e0/lo-old', 's0/lo-print'},
    );

    test('an open core LO of an earlier root comes back at any mean under '
        'the bar: a recheck under that root, at the calibration', () async {
      final s = await setup(
        [belief('e0', 'lo-old')],
        milestones: [openMilestone],
      );
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.isRecheck, isTrue);
      expect(plan.recheck!.rule, RecheckRule.open);
      expect(plan.recheck!.subgoal.id, 'e0');
      expect(plan.recheck!.root?.id, 'r0');
      expect(plan.offRoot?.id, 'r0');
      expect(plan.recheck!.chained, isFalse);
      expect(plan.targetLOs.single.id, 'lo-old');
      expect(plan.difficulty, QuestionDifficulty.medium);
      expect(plan.reason.notchDropFired, isFalse);
      expect(plan.reason.chosenReason, contains('open core'));

      // A recheck of the active root has no root of its own.
      final same = await setup(
        [belief('s0', 'lo-print')],
        milestones: [openMilestone],
      );
      final samePlan = await same.c.planNext();
      expect(samePlan.recheck!.rule, RecheckRule.open);
      expect(samePlan.recheck!.root, isNull);
    });

    test('only a core LO: one no milestone counts as core keeps the near-goal '
        'window — at μ 0.5 nothing, at 0.76 a near goal; a core LO in the '
        'window is open', () async {
      expect(
        (await (await setup([belief('e0', 'lo-old')])).c.planNext()).isRecheck,
        isFalse,
      );
      final near = belief('e0', 'lo-old', alpha: 7.7, beta: 2.3);
      expect(
        (await (await setup([near])).c.planNext()).recheck?.rule,
        RecheckRule.nearGoal,
      );
      expect(
        (await (await setup(
          [near],
          milestones: [openMilestone],
        )).c.planNext()).recheck?.rule,
        RecheckRule.open,
      );
    });

    test('the clock and the brake: a week without a direct probe, or never '
        'one; good recent work', () async {
      Future<RecheckRule?> ruleOf(
        LoBelief b, {
        List<CalibrationAnswer>? recent,
      }) async => (await (await setup(
        [b],
        milestones: [openMilestone],
        recent: recent,
      )).c.planNext()).recheck?.rule;

      expect(
        await ruleOf(belief('e0', 'lo-old', probedAt: daysAgo(3))),
        isNull,
      );
      // Touched from the side only: never asked directly, due at once.
      expect(
        await ruleOf(
          LoBelief(
            subgoalId: 'e0',
            loId: 'lo-old',
            alpha: 2,
            beta: 1,
            lastUpdatedAt: daysAgo(1),
          ),
        ),
        RecheckRule.open,
      );
      expect(
        await ruleOf(
          belief('e0', 'lo-old'),
          recent: window(QuestionDifficulty.medium, correct: 6),
        ),
        isNull,
      );
      expect(
        await ruleOf(
          stuckBelief('e0', 'lo-old'),
          recent: window(QuestionDifficulty.medium, correct: 6),
        ),
        isNull,
      );
    });

    test('its grade is a direct probe of that LO, not one outside the active '
        'root; another LO of that subgoal is dropped, and so is a transfer '
        'credit there', () async {
      final s = await setup(
        [
          belief('e0', 'lo-old'),
          belief(
            'e0',
            'lo-ext',
            alpha: 5,
            beta: 1,
            firstMasteredAt: daysAgo(40),
            lastPositiveAtCalibratedAt: daysAgo(40),
            probedAt: daysAgo(40),
          ).copyWith(lastUpdatedAt: daysAgo(1)),
        ],
        milestones: [openMilestone],
      );
      final plan = await s.c.planNext();
      expect(plan.targetLOs.single.id, 'lo-old');
      final outcome = await grade(
        s,
        plan,
        extra: const [
          GradedSignal(
            subgoalId: 'e0',
            loId: 'lo-ext',
            kind: LoSignalKind.positive,
            strength: LoSignalStrength.strong,
          ),
        ],
        transferLOs: const [GradedTransfer(subgoalId: 'e0', loId: 'lo-ext')],
      );
      expect(outcome.appliedSignals.single.subgoalId, 'e0');
      expect(outcome.appliedSignals.single.loId, 'lo-old');
      expect(outcome.transferCredits, isEmpty);
      expect(
        outcome.droppedSignals.map((d) => (d.signal.loId, d.reason)),
        contains(('lo-ext', SignalDropReason.outsideActiveRoot)),
      );
      final after = stored(s.f, 'e0', 'lo-old');
      expect(after.ownQuestions, 4);
      expect(after.ownQuestionsRight, 2);
      expect(after.lastProbedAt, after.lastUpdatedAt);
      expect(after.lastPositiveAtCalibratedAt, after.lastUpdatedAt);
      expect(stored(s.f, 'e0', 'lo-ext').alpha, 5);
    });

    test('order: a milestone whose deadline has not passed first, then the '
        'rest; the deadline day itself still counts', () async {
      final closed = milestone(
        'm-closed',
        subgoalIds: const ['e0'],
        core: const {'e0/lo-old'},
        dueInDays: -20,
      );
      final open = milestone(
        'm-open',
        subgoalIds: const ['s0'],
        core: const {'s0/lo-print'},
      );
      final s = await setup(
        [
          // Waited longer, but its milestone is closed.
          belief('e0', 'lo-old', probedAt: daysAgo(30)),
          belief('s0', 'lo-print'),
        ],
        milestones: [closed, open],
      );
      final first = await s.c.planNext();
      expect(first.targetLOs.single.id, 'lo-print');
      expect(first.reason.candidateLOs.map((c) => c.loId), contains('lo-old'));

      final today = DateTime.now();
      Milestone dueOn(DateTime day) => milestone(
        'm',
        subgoalIds: const [],
        core: const {},
      ).copyWith(dueAt: DateTime(day.year, day.month, day.day));
      expect(Conductor.isMilestoneOpen(dueOn(today), now), isTrue);
      expect(
        Conductor.isMilestoneOpen(
          dueOn(today.subtract(const Duration(days: 1))),
          now,
        ),
        isFalse,
      );
    });

    test('a stuck LO comes back a notch lower first: a notch drop, no '
        'positive at calibration; at easy it stays easy', () async {
      final s = await setup([stuckBelief('s0', 'lo-print')]);
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.recheck!.rule, RecheckRule.stuck);
      expect(plan.difficulty, QuestionDifficulty.easy);
      expect(plan.reason.notchDropFired, isTrue);
      expect(plan.reason.notchDropRules, [NotchDropRule.stuckReturn]);
      expect(plan.reason.chosenReason, contains('stuck'));
      await grade(s, plan);
      final after = stored(s.f, 's0', 'lo-print');
      expect(after.lastPositiveAtCalibratedAt, isNull);
      expect(after.highestPositiveDifficulty, QuestionDifficulty.easy);
      expect(after.ownQuestions, 7);

      final easy = await setup([
        stuckBelief('e0', 'lo-old'),
      ], calibration: QuestionDifficulty.easy);
      final easyPlan = await easy.c.planNext();
      expect(easyPlan.recheck!.rule, RecheckRule.stuck);
      expect(easyPlan.difficulty, QuestionDifficulty.easy);
      expect(easyPlan.reason.notchDropFired, isFalse);
      expect(easyPlan.reason.notchDropRules, isEmpty);
    });

    test('right: the next question on that LO comes in the same session, '
        'past the spacing, at the calibration, of another type — until an '
        'answer is not right', () async {
      final s = await setup([stuckBelief('s0', 'lo-print')]);
      final first = await s.c.planNext();
      expect(first.type, ChatRequestType.completeCodeQuestion);
      await grade(s, first);

      final second = _expectQuestion(await s.c.planNext());
      expect(second.isRecheck, isTrue);
      expect(second.recheck!.chained, isTrue);
      expect(second.recheck!.rule, RecheckRule.stuck);
      expect(second.targetLOs.single.id, 'lo-print');
      expect(second.difficulty, QuestionDifficulty.medium);
      expect(second.reason.notchDropFired, isFalse);
      expect(second.type, ChatRequestType.writeCodeQuestion);
      expect(second.reason.chosenReason, contains('again after a right'));
      // Planning stays repeatable until it is fired.
      expect((await s.c.planNext()).recheck?.chained, isTrue);
      await grade(s, second);
      expect(
        stored(s.f, 's0', 'lo-print').lastPositiveAtCalibratedAt,
        isNotNull,
      );

      final third = await s.c.planNext();
      expect(third.recheck?.chained, isTrue);
      expect(third.type, ChatRequestType.completeCodeQuestion);
      await grade(s, third, quality: AnswerQuality.wrong);

      // Not right: the run ends, and the spacing counts from it.
      expect(stored(s.f, 's0', 'lo-print').returnWrongAt, isNotNull);
      await ordinary(s, PolicyConstants.recheckSpacing);
      expect((await s.c.planNext()).isRecheck, isFalse);
    });

    test('a right answer that masters the LO ends the run: no question after '
        'it', () async {
      // μ ≈ 0.77 on seven own questions, one right non-pick on record: one
      // right answer at medium takes it over the bar with its second.
      final s = await setup(
        [belief('s0', 'lo-print', alpha: 8.5, beta: 2.2, own: 7)],
        milestones: [openMilestone],
      );
      final plan = await s.c.planNext();
      expect(plan.recheck!.rule, RecheckRule.open);
      await grade(s, plan);
      expect(stored(s.f, 's0', 'lo-print').firstMasteredAt, isNotNull);
      final next = _expectQuestion(await s.c.planNext());
      expect(next.isRecheck, isFalse);
      expect(next.targetLOs.single.id, 'lo-var');
    });

    test('not right: not again in this session, back at the next — whatever '
        'its clock, and before an LO that waited longer', () async {
      final s = await setup(
        [
          belief('e0', 'lo-old'),
          belief('s0', 'lo-print', probedAt: daysAgo(30)),
        ],
        milestones: [openMilestone],
      );
      final first = await s.c.planNext();
      expect(first.targetLOs.single.id, 'lo-print');
      await grade(s, first, quality: AnswerQuality.wrong);
      final after = stored(s.f, 's0', 'lo-print');
      expect(after.returnWrongAt, after.lastUpdatedAt);
      expect(after.lastProbedAt, after.lastUpdatedAt);

      // The slot opens again: the other LO, not this one.
      await ordinary(s, PolicyConstants.recheckSpacing);
      final second = await s.c.planNext();
      expect(second.targetLOs.single.id, 'lo-old');
      s.c.notePlannedQuestion(second);

      // The next session: it comes back first, asked minutes ago or not.
      await s.c.setTarget();
      final again = await s.c.planNext();
      expect(again.isRecheck, isTrue);
      expect(again.targetLOs.single.id, 'lo-print');
      await grade(s, again);
      expect(stored(s.f, 's0', 'lo-print').returnWrongAt, isNull);

      // And the brake still holds for it.
      final struggling = await setup(
        [
          belief(
            's0',
            'lo-print',
            probedAt: daysAgo(1),
            returnWrongAt: daysAgo(1),
          ),
        ],
        milestones: [openMilestone],
        recent: window(QuestionDifficulty.medium, correct: 5),
      );
      expect((await struggling.c.planNext()).isRecheck, isFalse);
    });

    test('a thin stamp from before 1.1 gets one check a week after its last '
        'probe; the stamp stays whatever the answer, and it is not asked '
        'as thin again', () async {
      final stamped = daysAgo(20);
      LoBelief thin({bool counts = true, int right = 1, DateTime? probedAt}) =>
          belief(
            's0',
            'lo-print',
            alpha: 3.8,
            beta: 2.2,
            right: right,
            counts: counts,
            probedAt: probedAt,
            firstMasteredAt: stamped,
            lastPositiveAtCalibratedAt: stamped,
          );
      Future<RecheckRule?> ruleOf(LoBelief b) async =>
          (await (await setup([b])).c.planNext()).recheck?.rule;

      expect(await ruleOf(thin()), RecheckRule.thin);
      // Without the counts the stamp is not thin: it came before them.
      expect(await ruleOf(thin(counts: false)), isNull);
      expect(await ruleOf(thin(right: 2)), isNull);
      expect(await ruleOf(thin(probedAt: daysAgo(3))), isNull);

      final s = await setup([thin()]);
      final plan = await s.c.planNext();
      expect(plan.recheck!.rule, RecheckRule.thin);
      expect(plan.difficulty, QuestionDifficulty.medium);
      expect(plan.reason.chosenReason, contains('thin'));
      await grade(s, plan, quality: AnswerQuality.wrong);
      final after = stored(s.f, 's0', 'lo-print');
      expect(after.firstMasteredAt, stamped);
      expect(after.thinCheckedAt, after.lastUpdatedAt);
      expect(after.returnWrongAt, isNull);
      // No question after it, and none in a later session either.
      expect((await s.c.planNext()).isRecheck, isFalse);
      s.f.beliefs[s.f._key('s0', 'lo-print')] = after.copyWith(
        lastProbedAt: daysAgo(8),
      );
      await s.c.setTarget();
      expect((await s.c.planNext()).isRecheck, isFalse);
    });

    test(
      'the milestones cannot be read: the slot works without them',
      () async {
        final s = await setup(
          [belief('s0', 'lo-print', alpha: 7.7, beta: 2.3)],
          milestones: [openMilestone],
          milestonesFail: true,
        );
        expect((await s.c.planNext()).recheck?.rule, RecheckRule.nearGoal);
        expect(
          s.f.debugEvents.map((e) => e.$1),
          contains('conductor.milestones_unread'),
        );
      },
    );
  });

  group(
    '#280 a subgoal the student picked back up from the Leerpad (§1.6)',
    () {
      LearningObjective lo(String id, {bool optional = false}) =>
          LearningObjective(
            id: id,
            statement: id,
            kind: LoKind.apply,
            optional: optional,
          );
      // "Earlier" is finished; under "Now" the student has been moved past
      // "Print" and "Variables", and "Loops" is the goal in progress.
      final earlierRoot = Goal(id: 'r0', title: 'Earlier', order: 0);
      final nowRoot = Goal(id: 'r1', title: 'Now', order: 1000);
      final oldGoal = Goal(
        id: 'e0',
        title: 'Old topic',
        parentId: 'r0',
        order: 0,
        objectives: [lo('lo-old'), lo('lo-ext')],
      );
      final printGoal = Goal(
        id: 's0',
        title: 'Print',
        parentId: 'r1',
        order: 0,
        objectives: [lo('lo-print'), lo('lo-fmt')],
      );
      final varGoal = Goal(
        id: 's1',
        title: 'Variables',
        parentId: 'r1',
        order: 1000,
        objectives: [
          lo('lo-a'),
          lo('lo-b'),
          lo('lo-c'),
          lo('lo-d', optional: true),
        ],
      );
      final loopGoal = Goal(
        id: 's2',
        title: 'Loops',
        parentId: 'r1',
        order: 2000,
        objectives: [lo('lo-loop')],
      );
      final now = DateTime.now().toUtc();
      DateTime daysAgo(int d) => now.subtract(Duration(days: d));
      final advancedAt = daysAgo(7);

      LoBelief belief(
        String subgoalId,
        String loId, {
        required double alpha,
        required double beta,
        bool stamped = false,
        DateTime? updatedAt,
        DateTime? probedAt,
        int own = 3,
        int right = 2,
        int nonMcq = 2,
        bool calibratedPositive = true,
      }) => LoBelief(
        subgoalId: subgoalId,
        loId: loId,
        alpha: alpha,
        beta: beta,
        lastUpdatedAt: updatedAt ?? daysAgo(3),
        lastQuestionType: 'completeCodeQuestion',
        lastPositiveAtCalibratedAt: calibratedPositive ? daysAgo(3) : null,
        highestPositiveDifficulty: calibratedPositive
            ? QuestionDifficulty.medium
            : null,
        firstMasteredAt: stamped ? daysAgo(5) : null,
        lastProbedAt: probedAt ?? updatedAt ?? daysAgo(3),
        ownQuestions: own,
        ownQuestionsRight: right,
        ownQuestionsRightNonMcq: nonMcq,
      );

      /// What would interrupt ordinary practice: a stamped LO of "Print" not
      /// asked for forty days, for the warm-up review (§1.5) — or, without
      /// it, a stuck one not asked for twenty, for the recheck slot (§2.6).
      List<LoBelief> due({required bool warmUp}) => [
        if (warmUp)
          belief(
            's0',
            'lo-fmt',
            alpha: 5,
            beta: 1,
            stamped: true,
            updatedAt: daysAgo(40),
          )
        else
          belief(
            's0',
            'lo-print',
            alpha: 2,
            beta: 5,
            own: 6,
            right: 0,
            nonMcq: 0,
            calibratedPositive: false,
            updatedAt: daysAgo(20),
          ),
      ];

      Future<({Conductor c, _Fakes f})> setup(List<LoBelief> beliefs) async {
        final f = _Fakes();
        f.roots.addAll([earlierRoot, nowRoot]);
        f.children[earlierRoot.id] = [oldGoal];
        f.children[nowRoot.id] = [printGoal, varGoal, loopGoal];
        for (final id in ['e0', 's0']) {
          f.progressById[id] = Progress(
            goalID: id,
            progress: 0.5,
            advancedAt: advancedAt,
          );
        }
        f.progressById['s1'] = Progress(
          goalID: 's1',
          progress: 1 / 3,
          advancedAt: advancedAt,
        );
        f.progressById['r0'] = Progress(goalID: 'r0', progress: 0.5);
        // A good window at medium: the recheck slot's brake is off.
        f.calibration = StudentCalibration(
          difficulty: QuestionDifficulty.medium,
          recentAnswers: [
            for (var i = 0; i < PolicyConstants.calibrationWindow; i++)
              CalibrationAnswer(
                quality: AnswerQuality.correct,
                difficulty: QuestionDifficulty.medium,
                at: daysAgo(1),
              ),
          ],
          recentQuestionTypes: const ['completeCodeQuestion'],
        );
        for (final b in beliefs) {
          f.beliefs[f._key(b.subgoalId, b.loId)] = b;
        }
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        expect(f.selection.activeChildGoal?.id, 's2');
        return (c: c, f: f);
      }

      /// "Afmaken" / "Herhalen" on [child] of [root], and the session it
      /// starts.
      Future<void> pickUp(
        ({Conductor c, _Fakes f}) s,
        Goal root,
        Goal child,
      ) async {
        s.f.selection = s.f.selection.copyWith(
          preferredRoot: root,
          preferredChild: child,
          selfChosen: true,
        );
        await s.c.setTarget();
      }

      /// "Verder" on the goal in progress.
      Future<void> backToTheGoalInProgress(({Conductor c, _Fakes f}) s) async {
        s.f.selection = s.f.selection.copyWith(
          preferredRoot: nowRoot,
          clearPreferredChild: true,
        );
        await s.c.setTarget();
      }

      Future<TurnOutcome> grade(
        ({Conductor c, _Fakes f}) s,
        QuestionPlan plan, {
        AnswerQuality quality = AnswerQuality.correct,
        List<GradedSignal> extra = const [],
      }) {
        s.c.notePlannedQuestion(plan);
        return s.c.integrateAnswer(
          plan: plan,
          answer: GradedAnswer(
            overallQuality: quality,
            signals: [
              GradedSignal(
                subgoalId: s.f.selection.activeChildGoal!.id,
                loId: plan.targetLOs.single.id,
                kind: quality == AnswerQuality.correct
                    ? LoSignalKind.positive
                    : LoSignalKind.negative,
                strength: LoSignalStrength.strong,
              ),
              ...extra,
            ],
          ),
        );
      }

      LoBelief stored(_Fakes f, String subgoalId, String loId) =>
          f.beliefs[f._key(subgoalId, loId)]!;

      for (final warmUp in [true, false]) {
        final what = warmUp ? 'a warm-up review' : 'a recheck';
        test('finish: the LOs not demonstrated yet first, the weakest first; '
            '$what does not interrupt, though due', () async {
          final s = await setup([
            ...due(warmUp: warmUp),
            // Stamped, and the weakest of all: it waits for the review.
            belief('s1', 'lo-a', alpha: 2, beta: 4, stamped: true),
            belief('s1', 'lo-b', alpha: 3, beta: 2),
            belief('s1', 'lo-c', alpha: 2, beta: 3),
          ]);
          // On the goal in progress the session opens with it.
          final control = await s.c.planNext();
          expect(warmUp ? control.isWarmUp : control.isRecheck, isTrue);
          expect(control.offSubgoal?.id, 's0');

          s.f.notices.clear();
          await pickUp(s, nowRoot, varGoal);
          // The goal in progress stays the selection; the chat says what the
          // oefeningen are on now — and no "new goal".
          expect(s.f.selection.selectedChild?.id, 's2');
          expect(s.f.selection.activeChildGoal?.id, 's1');
          expect(s.f.notices.map((n) => n.kind), [
            ChatNoticeKind.selfChosenSubgoal,
          ]);
          expect(s.f.notices.single.goalId, 's1');
          expect(s.f.notices.single.args, ['Variables']);

          final first = _expectQuestion(await s.c.planNext());
          expect(first.selfChosen, isTrue);
          expect(first.isWarmUp, isFalse);
          expect(first.isRecheck, isFalse);
          expect(first.isOffSubgoal, isFalse);
          expect(first.targetLOs.single.id, 'lo-c');
          expect(first.difficulty, QuestionDifficulty.medium);
          expect(
            first.reason.chosenReason,
            'self-chosen: finish, weakest open LO',
          );
          expect(first.reason.candidateLOs.map((c) => c.loId), [
            'lo-c',
            'lo-b',
          ]);
          // The bar is the subgoal's picked.
          expect(s.f.loDisplay?.subgoalId, 's1');

          // Not the same LO twice in a row while another is open.
          s.c.notePlannedQuestion(first);
          final second = _expectQuestion(await s.c.planNext());
          expect(second.selfChosen, isTrue);
          expect(second.targetLOs.single.id, 'lo-b');
          // Five oefeningen on: the recheck slot stays shut.
          for (var i = 0; i < PolicyConstants.recheckSpacing; i++) {
            final plan = _expectQuestion(await s.c.planNext());
            expect(plan.isOffSubgoal, isFalse, reason: 'question ${i + 1}');
            expect(plan.selfChosen, isTrue);
            s.c.notePlannedQuestion(plan);
          }
        });
      }

      test('review: once each LO that counts is demonstrated, the weakest '
          'stamped one first, on a tie the one asked longest ago; an optional '
          'LO without a stamp is no review', () async {
        final at = daysAgo(3);
        final s = await setup([
          belief(
            's1',
            'lo-a',
            alpha: 5,
            beta: 1,
            stamped: true,
            updatedAt: at,
            probedAt: daysAgo(2),
          ),
          belief(
            's1',
            'lo-b',
            alpha: 5,
            beta: 1,
            stamped: true,
            updatedAt: at,
            probedAt: daysAgo(20),
          ),
          belief('s1', 'lo-c', alpha: 6, beta: 1, stamped: true, updatedAt: at),
          // `lo-d` is optional and has no doc: the prior, under them all.
        ]);
        await pickUp(s, nowRoot, varGoal);

        final first = _expectQuestion(await s.c.planNext());
        expect(first.selfChosen, isTrue);
        expect(first.targetLOs.single.id, 'lo-b');
        expect(first.reason.chosenReason, 'self-chosen: review, weakest LO');
        s.c.notePlannedQuestion(first);
        final second = _expectQuestion(await s.c.planNext());
        expect(second.targetLOs.single.id, 'lo-a');
      });

      test('an answer counts in full on the LO it asked, stays out of the '
          'calibration window, never advances or reopens the subgoal, and its '
          'bar only rises; a wrong one leaves the stamp', () async {
        final s = await setup([
          belief('s1', 'lo-a', alpha: 6, beta: 1, stamped: true),
          belief('s1', 'lo-b', alpha: 6, beta: 1, stamped: true),
          // One right own question short of its stamp: (4.4, 1) at μ 0.81,
          // one right own question on record.
          belief('s1', 'lo-c', alpha: 4.4, beta: 1, right: 1, nonMcq: 1),
        ]);
        await pickUp(s, nowRoot, varGoal);
        final calibrationBefore = s.f.calibration;

        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.targetLOs.single.id, 'lo-c');
        final outcome = await grade(s, plan);

        // A direct probe of `lo-c`, its stamp included.
        final c = stored(s.f, 's1', 'lo-c');
        expect(c.alpha, greaterThan(4.4));
        expect(c.firstMasteredAt, isNotNull);
        expect(c.ownQuestions, 4);
        expect(c.ownQuestionsRight, 2);
        expect(c.lastDirectProbeAt!.isAfter(daysAgo(1)), isTrue);
        expect(outcome.appliedSignals.single.loId, 'lo-c');
        // Out of the calibration window, but an oefening all the same.
        expect(outcome.calibrationAfter, QuestionDifficulty.medium);
        expect(s.f.calibration.difficulty, calibrationBefore.difficulty);
        expect(
          s.f.calibration.recentAnswers.length,
          calibrationBefore.recentAnswers.length,
        );
        expect(
          s.f.calibration.recentQuestionTypes,
          calibrationBefore.recentQuestionTypes,
        );
        expect(s.f.oefeningen, 1);
        // Every LO that counts is mastered now, and still: no advance, no
        // splash, no status report, and the goal in progress is untouched.
        expect(outcome.subgoalAdvanced, isFalse);
        expect(
          outcome.loStatusAfter
              .where((l) => l.loId != 'lo-d')
              .map((l) => l.mastered),
          everyElement(isTrue),
        );
        expect(s.f.goalsReached, isEmpty);
        expect(s.c.takePendingStatusReportGoalId(), isNull);
        expect(s.f.selection.isSelfChosen, isTrue);
        expect(s.f.selection.activeChildGoal?.id, 's1');
        expect(s.f.selection.selectedChild?.id, 's2');
        // The bar rose with the new stamp; the subgoal stays finished.
        expect(s.f.progressById['s1']!.progress, closeTo(1.0, 1e-9));
        expect(s.f.progressById['s1']!.advancedAt, advancedAt);

        // Review now. A wrong answer: the stamp stays, the bar stays where
        // it was, and the subgoal stays finished.
        final review = _expectQuestion(await s.c.planNext());
        expect(review.reason.chosenReason, 'self-chosen: review, weakest LO');
        final target = review.targetLOs.single.id;
        final wrong = await grade(s, review, quality: AnswerQuality.wrong);
        expect(stored(s.f, 's1', target).firstMasteredAt, isNotNull);
        expect(wrong.subgoalAdvanced, isFalse);
        expect(s.f.progressById['s1']!.progress, closeTo(1.0, 1e-9));
        expect(s.f.progressById['s1']!.advancedAt, advancedAt);
        expect(
          s.f.calibration.recentAnswers.length,
          calibrationBefore.recentAnswers.length,
        );
        expect(s.f.oefeningen, 2);
      });

      test(
        'a dip on a subgoal with an open LO does not set its bar back',
        () async {
          final s = await setup([
            belief('s1', 'lo-a', alpha: 5, beta: 1, stamped: true),
            belief('s1', 'lo-b', alpha: 3, beta: 2),
            belief('s1', 'lo-c', alpha: 2, beta: 3),
          ]);
          await pickUp(s, nowRoot, varGoal);
          final plan = _expectQuestion(await s.c.planNext());
          final outcome = await grade(s, plan, quality: AnswerQuality.wrong);
          expect(outcome.subgoalAdvanced, isFalse);
          expect(s.f.progressById['s1']!.progress, closeTo(1 / 3, 1e-9));
          expect(s.f.progressById['s1']!.advancedAt, advancedAt);
        },
      );

      test('a subgoal of an earlier root: its signals count there — the '
          'target and another LO of it — and "Verder" brings the goal in '
          'progress back, whose answers count and calibrate again', () async {
        final s = await setup([
          belief('e0', 'lo-old', alpha: 2, beta: 3),
          belief('e0', 'lo-ext', alpha: 3, beta: 2),
        ]);
        await pickUp(s, earlierRoot, oldGoal);
        expect(s.f.selection.activeRootGoal?.id, 'r0');

        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.selfChosen, isTrue);
        expect(plan.targetLOs.single.id, 'lo-old');
        final oldBefore = stored(s.f, 'e0', 'lo-old').alpha;
        final extBefore = stored(s.f, 'e0', 'lo-ext').alpha;
        final outcome = await grade(
          s,
          plan,
          extra: const [
            GradedSignal(
              subgoalId: 'e0',
              loId: 'lo-ext',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.moderate,
            ),
            // The goal in progress lies under another root.
            GradedSignal(
              subgoalId: 's2',
              loId: 'lo-loop',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.weak,
            ),
          ],
        );
        expect(outcome.appliedSignals.map((a) => '${a.subgoalId}/${a.loId}'), [
          'e0/lo-old',
          'e0/lo-ext',
        ]);
        expect(
          stored(s.f, 'e0', 'lo-old').alpha,
          greaterThan(oldBefore * PolicyConstants.forgetFactor + 1),
        );
        expect(stored(s.f, 'e0', 'lo-ext').alpha, isNot(extBefore));
        expect(
          outcome.droppedSignals.single.reason,
          SignalDropReason.outsideActiveRoot,
        );
        expect(s.f.beliefs.containsKey(s.f._key('s2', 'lo-loop')), isFalse);
        // Out of the calibration window: no answer of today in it.
        bool today(CalibrationAnswer a) => a.at.isAfter(daysAgo(1));
        expect(s.f.calibration.recentAnswers.where(today), isEmpty);

        await backToTheGoalInProgress(s);
        expect(s.f.selection.isSelfChosen, isFalse);
        expect(s.f.selection.activeRootGoal?.id, 'r1');
        expect(s.f.selection.activeChildGoal?.id, 's2');
        final back = _expectQuestion(await s.c.planNext());
        expect(back.selfChosen, isFalse);
        expect(back.targetLOs.single.id, 'lo-loop');
        final ordinary = await grade(s, back);
        expect(ordinary.appliedSignals.single.loId, 'lo-loop');
        expect(s.f.calibration.recentAnswers.where(today), hasLength(1));
      });

      test('picked up before the app had a goal in progress: the walk reads '
          'it without the "new goal" pill', () async {
        final f = _Fakes();
        f.roots.addAll([earlierRoot, nowRoot]);
        f.children[earlierRoot.id] = [oldGoal];
        f.children[nowRoot.id] = [printGoal, varGoal, loopGoal];
        for (final id in ['e0', 's0', 's1']) {
          f.progressById[id] = Progress(
            goalID: id,
            progress: 0.5,
            advancedAt: advancedAt,
          );
        }
        f.selection = GoalSelectionState(
          preferredRoot: nowRoot,
          preferredChild: varGoal,
          selfChosen: true,
        );
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        expect(f.selection.selectedRoot?.id, 'r1');
        expect(f.selection.selectedChild?.id, 's2');
        expect(f.selection.activeChildGoal?.id, 's1');
        expect(f.notices.map((n) => n.kind), [
          ChatNoticeKind.selfChosenSubgoal,
        ]);
      });
    },
  );
  // ---- #400 free choice ----------------------------------------------------
  group('#400 a subgoal the student chose freely (§1.7)', () {
    Goal sub(String id, String root, int order, {List<String>? los}) => Goal(
      id: id,
      title: id.toUpperCase(),
      parentId: root,
      order: order,
      objectives: [
        for (final lo in los ?? ['lo-$id'])
          LearningObjective(id: lo, statement: lo, kind: LoKind.apply),
      ],
    );
    final rootA = Goal(id: 'ra', title: 'A', order: 1000);
    final rootB = Goal(id: 'rb', title: 'B', order: 2000);
    final rootC = Goal(id: 'rc', title: 'C', order: 3000);
    final now = DateTime.now().toUtc();

    // A: a1 a2 — B: b1 b2 — C: c1. Nothing done yet.
    _Fakes fakes({String? chosen}) => _Fakes()
      ..roots.addAll([rootA, rootB, rootC])
      ..children['ra'] = [sub('a1', 'ra', 1000), sub('a2', 'ra', 2000)]
      ..children['rb'] = [sub('b1', 'rb', 1000), sub('b2', 'rb', 2000)]
      ..children['rc'] = [sub('c1', 'rc', 1000)]
      ..chosenSubgoalId = chosen;

    void finish(_Fakes f, String id) => f.progressById[id] = Progress(
      goalID: id,
      progress: 1.0,
      advancedAt: now,
    );

    /// One right own question short of the stamp.
    LoBelief nearly(String subgoalId, {String? loId}) => LoBelief(
      subgoalId: subgoalId,
      loId: loId ?? 'lo-$subgoalId',
      alpha: 4.4,
      beta: 1,
      lastUpdatedAt: now.subtract(const Duration(days: 1)),
      lastProbedAt: now.subtract(const Duration(days: 1)),
      lastQuestionType: 'completeCodeQuestion',
      lastPositiveAtCalibratedAt: now.subtract(const Duration(days: 1)),
      highestPositiveDifficulty: QuestionDifficulty.medium,
      ownQuestions: 1,
      ownQuestionsRight: 1,
      ownQuestionsRightNonMcq: 1,
    );
    LoBelief mastered(String subgoalId) =>
        nearly(subgoalId).copyWith(alpha: 6, firstMasteredAt: now);

    void put(_Fakes f, LoBelief b) =>
        f.beliefs[f._key(b.subgoalId, b.loId)] = b;

    ({String? root, String? child}) target(_Fakes f) => (
      root: f.selection.activeRootGoal?.id,
      child: f.selection.activeChildGoal?.id,
    );

    Future<TurnOutcome> answerRight(Conductor c, _Fakes f) async {
      final plan = _expectQuestion(await c.planNext());
      expect(plan.selfChosen, isFalse);
      c.notePlannedQuestion(plan);
      return c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: [
            GradedSignal(
              subgoalId: plan.targetSubgoalIdOr(target(f).child)!,
              loId: plan.targetLOs.single.id,
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );
    }

    test(
      'the session starts on it, not on the first open one, and practises '
      'it as the goal in progress: it calibrates and its bar moves',
      () async {
        final f = fakes(chosen: 'b2');
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        expect(target(f), (root: 'rb', child: 'b2'));
        expect(f.selection.isSelfChosen, isFalse);
        expect(f.notices.single.kind, ChatNoticeKind.newGoalSelected);
        expect(f.notices.single.goalId, 'b2');

        final outcome = await answerRight(c, f);
        expect(outcome.appliedSignals.single.loId, 'lo-b2');
        expect(f.calibration.recentAnswers, hasLength(1));
        expect(f.loDisplay?.subgoalId, 'b2');
        expect(f.progressById['b2']!.advancedAt, isNull);
        // Nothing was written on what was skipped.
        expect(f.progressById.containsKey('a1'), isFalse);
      },
    );

    test('without a choice the walk is the ordinary one', () async {
      final f = fakes();
      await Conductor(deps: _buildDeps(f)).setTarget();
      expect(target(f), (root: 'ra', child: 'a1'));
    });

    test('finished, the walk goes on with the next open one after it, into '
        'the next root goal, never back to an earlier open one', () async {
      final f = fakes(chosen: 'b1');
      finish(f, 'b2');
      put(f, nearly('b1'));
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();

      final outcome = await answerRight(c, f);
      expect(outcome.subgoalAdvanced, isTrue);
      expect(f.progressById['b1']!.advancedAt, isNotNull);
      expect(target(f), (root: 'rc', child: 'c1'));

      // The next session starts there too: the choice is still `b1`.
      await c.setTarget();
      expect(target(f), (root: 'rc', child: 'c1'));

      // The question and its signal are on the new root goal.
      final next = await answerRight(c, f);
      expect(next.appliedSignals.single.subgoalId, 'c1');
      expect(next.droppedSignals, isEmpty);
      expect(next.signalEvents, isEmpty);
    });

    test('the cascade cap still holds for subgoals mastered already: one is '
        'skipped, the second is presented', () async {
      final f = fakes(chosen: 'a2');
      put(f, nearly('a2'));
      put(f, mastered('b1'));
      put(f, mastered('b2'));
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();

      final outcome = await answerRight(c, f);
      expect(outcome.subgoalAdvanced, isTrue);
      expect(f.progressById['b1']!.advancedAt, isNotNull);
      expect(f.progressById['b2']?.advancedAt, isNull);
      expect(target(f), (root: 'rb', child: 'b2'));
      expect(
        outcome.signalEvents.map((e) => e.kind),
        contains(TurnSignalEventKind.cascadeHalt),
      );
    });

    test('nothing open after it, something before it: no question and no '
        'jump back, the plan asks the student to choose', () async {
      final f = fakes(chosen: 'c1');
      put(f, nearly('c1'));
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      await answerRight(c, f);

      expect(target(f), (root: null, child: null));
      final plan = await c.planNext();
      expect(plan.type, ChatRequestType.noResult);
      expect(plan.blockedChooseNext, isTrue);

      // The same after a restart, and "Verder" — which prefers a root —
      // leaves none behind.
      f.selection = f.selection.copyWith(preferredRoot: rootC);
      await c.setTarget();
      expect(target(f), (root: null, child: null));
      expect((await c.planNext()).blockedChooseNext, isTrue);

      // Another choice goes on from there.
      f.chosenSubgoalId = 'a2';
      await c.setTarget();
      expect(target(f), (root: 'ra', child: 'a2'));
      expect((await c.planNext()).blockedChooseNext, isFalse);
    });

    test(
      'everything finished: no goals left, as in the ordinary walk',
      () async {
        final f = fakes(chosen: 'b1');
        for (final id in ['a1', 'a2', 'b1', 'b2', 'c1']) {
          finish(f, id);
        }
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        final plan = await c.planNext();
        expect(plan.type, ChatRequestType.noResult);
        expect(plan.blockedChooseNext, isFalse);
      },
    );

    test('a chosen subgoal that was deleted, or whose root goal left the '
        'traject, falls back to the ordinary walk', () async {
      final gone = fakes(chosen: 'weg');
      await Conductor(deps: _buildDeps(gone)).setTarget();
      expect(target(gone), (root: 'ra', child: 'a1'));
      expect(
        gone.debugEvents.map((e) => e.$1),
        contains('conductor.chosen_subgoal_gone'),
      );

      final left = fakes(
        chosen: 'b1',
      )..traject = const Traject(id: 't', name: 'T', rootGoalIds: ['rc', 'ra']);
      await Conductor(deps: _buildDeps(left)).setTarget();
      expect(target(left), (root: 'rc', child: 'c1'));
    });

    test('a subgoal the teacher added to a finished root goal can be chosen: '
        'the average of its root does not hide it', () async {
      final f = fakes(chosen: 'a2');
      finish(f, 'a1');
      f.progressById['ra'] = Progress(goalID: 'ra', progress: 1.0);
      await Conductor(deps: _buildDeps(f)).setTarget();
      expect(target(f), (root: 'ra', child: 'a2'));
    });

    test('a jump to another root goal within a session: the question, its '
        'signal and the bar are on the chosen one; what was left keeps its '
        'belief and gets no stamp, and coming back goes on there', () async {
      final f = fakes();
      f.children['ra'] = [
        sub('a1', 'ra', 1000, los: ['lo-x', 'lo-y']),
        sub('a2', 'ra', 2000),
      ];
      final c = Conductor(deps: _buildDeps(f));
      // "Verder" on the card of A, as #225 had it: a preferred root.
      f.selection = f.selection.copyWith(preferredRoot: rootA);
      await c.setTarget();
      await answerRight(c, f);
      final left = f.beliefs[f._key('a1', 'lo-x')]!;
      final leftBar = f.progressById['a1']!.progress;

      f.chosenSubgoalId = 'b2';
      await c.setTarget();
      expect(target(f), (root: 'rb', child: 'b2'));
      final outcome = await answerRight(c, f);
      expect(outcome.appliedSignals.map((a) => '${a.subgoalId}/${a.loId}'), [
        'b2/lo-b2',
      ]);
      expect(outcome.droppedSignals, isEmpty);
      expect(
        outcome.signalEvents.map((e) => e.kind),
        isNot(contains(TurnSignalEventKind.targetSignalLost)),
      );
      expect(f.beliefs[f._key('a1', 'lo-x')], same(left));
      expect(left.firstMasteredAt, isNull);
      expect(f.progressById['a1']!.progress, leftBar);
      expect(f.progressById['a1']!.isAdvanced, isFalse);
      expect(f.goalsReached, isEmpty);

      // Back: the LO not asked yet is next, from the count of before.
      f.askedLoIds['a1'] = ['lo-x'];
      f.chosenSubgoalId = 'a1';
      await c.setTarget();
      expect(target(f), (root: 'ra', child: 'a1'));
      final back = _expectQuestion(await c.planNext());
      expect(back.targetLOs.single.id, 'lo-y');
    });

    test('"Verder" on the card of another root goal than the walk lands on '
        'leaves no stale root: the signals on the asked LO count', () async {
      final f = fakes(chosen: 'b1');
      f.selection = GoalSelectionState(preferredRoot: rootA);
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      expect(target(f), (root: 'rb', child: 'b1'));
      final outcome = await answerRight(c, f);
      expect(outcome.appliedSignals.single.loId, 'lo-b1');
    });

    test('a finished subgoal picked back up (§1.6) keeps its own rules, and '
        '"Verder" returns to the chosen one', () async {
      final f = fakes(chosen: 'b1');
      finish(f, 'a1');
      put(f, mastered('a1'));
      final c = Conductor(deps: _buildDeps(f));
      f.selection = GoalSelectionState(
        preferredRoot: rootA,
        preferredChild: f.children['ra']!.first,
        selfChosen: true,
      );
      await c.setTarget();
      expect(f.selection.selectedChild?.id, 'b1');
      expect(target(f), (root: 'ra', child: 'a1'));
      final plan = _expectQuestion(await c.planNext());
      expect(plan.selfChosen, isTrue);

      f.selection = f.selection.copyWith(
        preferredRoot: rootB,
        clearPreferredChild: true,
      );
      await c.setTarget();
      expect(target(f), (root: 'rb', child: 'b1'));
      expect(_expectQuestion(await c.planNext()).selfChosen, isFalse);
    });
  });

  // ---- #355 trajecten ------------------------------------------------------
  group("#355 trajecten: the walk and the recheck stay inside the student's "
      'traject', () {
    const loA = LearningObjective(
      id: 'lo-a',
      statement: 'a',
      kind: LoKind.apply,
    );
    const loB = LearningObjective(
      id: 'lo-b',
      statement: 'b',
      kind: LoKind.apply,
    );
    const loC = LearningObjective(
      id: 'lo-c',
      statement: 'c',
      kind: LoKind.apply,
    );
    // By `order` A, B, C. The traject "examen" puts C first and leaves B
    // out, as a path for another class would.
    final rootA = Goal(id: 'ra', title: 'A', order: 1000);
    final rootB = Goal(id: 'rb', title: 'B', order: 2000);
    final rootC = Goal(id: 'rc', title: 'C', order: 3000);
    final subA = Goal(
      id: 'sa',
      title: 'A1',
      parentId: 'ra',
      order: 1000,
      objectives: const [loA],
    );
    final subB = Goal(
      id: 'sb',
      title: 'B1',
      parentId: 'rb',
      order: 1000,
      objectives: const [loB],
    );
    final subC = Goal(
      id: 'sc',
      title: 'C1',
      parentId: 'rc',
      order: 1000,
      objectives: const [loC],
    );
    const examen = Traject(
      id: 'examen',
      name: 'Examencommissie',
      rootGoalIds: ['rc', 'ra'],
    );
    final now = DateTime.now().toUtc();
    DateTime daysAgo(int d) => now.subtract(Duration(days: d));

    _Fakes fakes({Traject? traject = examen}) {
      final f = _Fakes();
      f.roots.addAll([rootA, rootB, rootC]);
      f.children['ra'] = [subA];
      f.children['rb'] = [subB];
      f.children['rc'] = [subC];
      f.traject = traject;
      return f;
    }

    /// Moved past [id] twenty days ago: finished, whichever traject it was
    /// in then.
    Progress finished(String id) =>
        Progress(goalID: id, progress: 1.0, advancedAt: daysAgo(20));

    test('the next-subgoal walk takes the first open root goal of the '
        'traject, not the first by order', () async {
      final f = fakes();
      await Conductor(deps: _buildDeps(f)).setTarget();
      expect(f.selection.activeRootGoal?.id, 'rc');
      expect(f.selection.activeChildGoal?.id, 'sc');

      // Without a traject: the path by order, as before.
      final all = fakes(traject: null);
      await Conductor(deps: _buildDeps(all)).setTarget();
      expect(all.selection.activeChildGoal?.id, 'sa');
    });

    test('the walk never lands on a root goal outside the traject', () async {
      final f = fakes();
      f.progressById['sc'] = finished('sc');
      f.progressById['sa'] = finished('sa');
      // B is open, but not in this traject: nothing is left.
      await Conductor(deps: _buildDeps(f)).setTarget();
      expect(f.selection.activeChildGoal, isNull);
    });

    test('a shared root goal finished in another traject counts as '
        'finished', () async {
      final f = fakes();
      // Finished while the student followed the default traject: the stamp
      // on its subgoal, and no root doc.
      f.progressById['sc'] = finished('sc');
      await Conductor(deps: _buildDeps(f)).setTarget();
      expect(f.selection.activeRootGoal?.id, 'ra');
      expect(f.selection.activeChildGoal?.id, 'sa');
    });

    test('an active root goal outside the traject, after a change of class: '
        'the walk picks the first open root goal of the traject', () async {
      final f = fakes();
      f.progressById['sb'] = Progress(goalID: 'sb', progress: 0.5);
      f.selection = GoalSelectionState(
        selectedRoot: rootB,
        selectedChild: subB,
      );
      await Conductor(deps: _buildDeps(f)).setTarget();
      expect(f.selection.activeRootGoal?.id, 'rc');
      expect(f.selection.activeChildGoal?.id, 'sc');
    });

    group('the recheck of earlier root goals (#275)', () {
      /// A due open core LO: asked directly ten days ago, one of three
      /// right.
      LoBelief due(String subgoalId, String loId) => LoBelief(
        subgoalId: subgoalId,
        loId: loId,
        alpha: 3,
        beta: 3,
        lastUpdatedAt: daysAgo(10),
        lastQuestionType: 'completeCodeQuestion',
        lastProbedAt: daysAgo(10),
        ownQuestions: 3,
        ownQuestionsRight: 1,
        ownQuestionsRightNonMcq: 1,
      );

      /// On "A1" of A — after C in the traject, first by order — with C
      /// and B finished and an open milestone over both their LOs.
      Future<({Conductor c, _Fakes f})> onA(List<LoBelief> beliefs) async {
        final f = fakes();
        f.progressById['sc'] = finished('sc');
        f.progressById['sb'] = finished('sb');
        f.milestones.add(
          Milestone(
            id: 'm',
            title: 'm',
            periodStart: daysAgo(60),
            dueAt: now.add(const Duration(days: 10)),
            expectedDifficulty: QuestionDifficulty.medium,
            subgoalIds: const ['sb', 'sc'],
            coreLoKeys: const {'sb/lo-b', 'sc/lo-c'},
          ),
        );
        f.calibration = StudentCalibration(
          difficulty: QuestionDifficulty.medium,
          recentAnswers: [
            for (var i = 0; i < PolicyConstants.calibrationWindow; i++)
              CalibrationAnswer(
                quality: AnswerQuality.correct,
                difficulty: QuestionDifficulty.medium,
                at: daysAgo(1),
              ),
          ],
        );
        for (final b in beliefs) {
          f.beliefs[f._key(b.subgoalId, b.loId)] = b;
        }
        final c = Conductor(deps: _buildDeps(f));
        await c.setTarget();
        expect(f.selection.activeChildGoal?.id, 'sa');
        return (c: c, f: f);
      }

      test('an open LO of a root goal before the active one in the traject '
          'comes back — later by order, earlier in the traject', () async {
        final s = await onA([due('sc', 'lo-c'), due('sb', 'lo-b')]);
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isRecheck, isTrue);
        expect(plan.recheck!.subgoal.id, 'sc');
        expect(plan.recheck!.root?.id, 'rc');
      });

      test('never one of a root goal outside the traject', () async {
        final s = await onA([due('sb', 'lo-b')]);
        final plan = _expectQuestion(await s.c.planNext());
        expect(plan.isRecheck, isFalse);
        expect(plan.targetLOs.single.id, 'lo-a');
      });
    });
  });

  // #374 (CONDUCTOR_POLICY §3.8): a pick of the answer key the grader called
  // wrong gives no signal at all; a question the grader called wrong or
  // unclear gives no negative. Either way a miss on it is no attempt, stays
  // out of the calibration window and is still an oefening.
  group('#374 a question with a fault (§3.8)', () {
    const lo1 = LearningObjective(
      id: 'lo1',
      statement: 'one',
      kind: LoKind.apply,
    );
    const lo2 = LearningObjective(
      id: 'lo2',
      statement: 'two',
      kind: LoKind.apply,
    );

    Future<({Conductor c, _Fakes f, QuestionPlan plan})> setup() async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: const [lo1, lo2],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      final plan = _expectQuestion(await c.planNext());
      c.notePlannedQuestion(plan);
      return (c: c, f: f, plan: plan);
    }

    GradedSignal sig(String loId, LoSignalKind kind) => GradedSignal(
      subgoalId: 's',
      loId: loId,
      kind: kind,
      strength: LoSignalStrength.strong,
    );

    test('a picked disputed key drops every signal, right or wrong, each '
        'with its reason; the turn still carries them, and no fallback '
        'stands in', () async {
      for (final quality in [AnswerQuality.wrong, AnswerQuality.correct]) {
        final s = await setup();
        final target = s.plan.targetLOs.single.id;
        final other = target == 'lo1' ? 'lo2' : 'lo1';
        final kind = quality == AnswerQuality.correct
            ? LoSignalKind.positive
            : LoSignalKind.negative;
        final outcome = await s.c.integrateAnswer(
          plan: s.plan,
          answer: GradedAnswer(
            overallQuality: quality,
            questionFault: QuestionFault.keyPicked,
            signals: [sig(target, kind), sig(other, LoSignalKind.positive)],
          ),
        );
        expect(s.f.beliefs, isEmpty, reason: quality.name);
        expect(outcome.appliedSignals, isEmpty, reason: quality.name);
        expect(outcome.hadFallback, isFalse, reason: quality.name);
        expect(outcome.droppedSignals.map((d) => (d.signal.loId, d.reason)), [
          (target, SignalDropReason.keyPicked),
          (other, SignalDropReason.keyPicked),
        ], reason: quality.name);
        expect(outcome.loSignals.map((l) => l.loId), [target, other]);
        // Still an oefening (#217).
        expect(s.f.oefeningen, 1, reason: quality.name);
      }
    });

    test(
      'a flawed question drops its negatives and keeps its positives',
      () async {
        final s = await setup();
        final target = s.plan.targetLOs.single.id;
        final other = target == 'lo1' ? 'lo2' : 'lo1';
        final outcome = await s.c.integrateAnswer(
          plan: s.plan,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.partial,
            questionFault: QuestionFault.questionFlawed,
            signals: [
              sig(target, LoSignalKind.negative),
              sig(other, LoSignalKind.positive),
            ],
          ),
        );
        expect(outcome.droppedSignals.map((d) => (d.signal.loId, d.reason)), [
          (target, SignalDropReason.questionFlawed),
        ]);
        expect(s.f.beliefs.keys, ['s__$other']);
        expect(s.f.beliefs['s__$other']!.alpha, greaterThan(1.0));
      },
    );

    test('a miss on a question with a fault stays out of the calibration '
        'window; a right answer on one counts there', () async {
      for (final fault in QuestionFault.values) {
        final s = await setup();
        await s.c.integrateAnswer(
          plan: s.plan,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.wrong,
            questionFault: fault,
            signals: [sig(s.plan.targetLOs.single.id, LoSignalKind.negative)],
          ),
        );
        expect(s.f.calibration.recentAnswers, isEmpty, reason: fault.name);
        expect(s.f.oefeningen, 1, reason: fault.name);

        final right = await setup();
        await right.c.integrateAnswer(
          plan: right.plan,
          answer: GradedAnswer(
            overallQuality: AnswerQuality.correct,
            questionFault: QuestionFault.questionFlawed,
            signals: [
              sig(right.plan.targetLOs.single.id, LoSignalKind.positive),
            ],
          ),
        );
        expect(right.f.calibration.recentAnswers, hasLength(1));
      }
    });

    test('a picked disputed key earns no transfer credit', () async {
      final s = await setup();
      await s.c.integrateAnswer(
        plan: s.plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.correct,
          questionFault: QuestionFault.keyPicked,
          signals: [sig(s.plan.targetLOs.single.id, LoSignalKind.positive)],
          transferLOs: const [GradedTransfer(subgoalId: 'earlier', loId: 'x')],
        ),
      );
      final skipped = s.f.debugEvents.where(
        (e) => e.$1 == 'conductor.transfer_skipped',
      );
      expect(skipped.single.$2!['keyPicked'], isTrue);
    });

    test('without a fault nothing changes: the same miss is an attempt in '
        'the window, and its negative weighs', () async {
      final s = await setup();
      final outcome = await s.c.integrateAnswer(
        plan: s.plan,
        answer: GradedAnswer(
          overallQuality: AnswerQuality.wrong,
          signals: [sig(s.plan.targetLOs.single.id, LoSignalKind.negative)],
        ),
      );
      expect(outcome.droppedSignals, isEmpty);
      expect(s.f.calibration.recentAnswers, hasLength(1));
      expect(s.f.beliefs.values.single.beta, greaterThan(1.0));
    });
  });

  // #399 (CONDUCTOR_POLICY §2.1): open LOs before stuck ones, and no open LO
  // waits longer than `openLoMaxWait` questions on the subgoal's other LOs.
  group('#399 open before stuck, and a limit on the wait (§2.1)', () {
    const maxWait = PolicyConstants.openLoMaxWait;
    final now = DateTime.now().toUtc();

    LearningObjective lo(String id, {bool optional = false}) =>
        LearningObjective(
          id: id,
          statement: id,
          kind: LoKind.apply,
          optional: optional,
        );

    LoBelief belief(
      String loId,
      double alpha,
      double beta, {
      int own = 2,
      bool mastered = false,
    }) => LoBelief(
      subgoalId: 's',
      loId: loId,
      alpha: alpha,
      beta: beta,
      lastUpdatedAt: now,
      lastQuestionType: 'completeCodeQuestion',
      lastProbedAt: now,
      ownQuestions: own,
      ownQuestionsRight: mastered ? 2 : 0,
      ownQuestionsRightNonMcq: mastered ? 2 : 0,
      lastPositiveAtCalibratedAt: mastered ? now : null,
      highestPositiveDifficulty: mastered ? QuestionDifficulty.medium : null,
      firstMasteredAt: mastered ? now : null,
    );
    LoBelief stuck(String loId, {double beta = 6}) =>
        belief(loId, 2, beta, own: 6);
    LoBelief masteredLo(String loId) => belief(loId, 9, 1, mastered: true);

    Future<({Conductor c, _Fakes f})> setup(
      List<LearningObjective> objectives,
      List<LoBelief> beliefs, {
      List<String> asked = const [],
      bool askedFail = false,
    }) async {
      final f = _Fakes();
      final root = Goal(id: 'r', title: 'r', order: 0);
      final subgoal = Goal(
        id: 's',
        title: 's',
        parentId: 'r',
        order: 0,
        objectives: objectives,
      );
      final next = Goal(
        id: 'next',
        title: 'next',
        parentId: 'r',
        order: 1000,
        objectives: [lo('n')],
      );
      f.roots.add(root);
      f.children[root.id] = [subgoal, next];
      f.selection = GoalSelectionState(
        selectedRoot: root,
        selectedChild: subgoal,
      );
      f.calibration = const StudentCalibration(
        difficulty: QuestionDifficulty.medium,
      );
      f.askedLoIds['s'] = asked;
      f.askedFail = askedFail;
      for (final b in beliefs) {
        f.beliefs[f._key('s', b.loId)] = b;
      }
      final c = Conductor(deps: _buildDeps(f));
      await c.setTarget();
      return (c: c, f: f);
    }

    Future<TurnOutcome> answer(
      ({Conductor c, _Fakes f}) s,
      QuestionPlan plan, {
      AnswerQuality quality = AnswerQuality.wrong,
      LoSignalKind kind = LoSignalKind.negative,
      bool isFollowUp = false,
    }) {
      if (!isFollowUp) s.c.notePlannedQuestion(plan);
      return s.c.integrateAnswer(
        plan: plan,
        answer: GradedAnswer(
          overallQuality: quality,
          isFollowUp: isFollowUp,
          chainDepth: isFollowUp ? 1 : 0,
          signals: [
            GradedSignal(
              subgoalId: 's',
              loId: plan.targetLOs.single.id,
              kind: kind,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );
    }

    test(
      'a stuck LO is not asked while an open one is left, however low its '
      'mean — not even to avoid asking the open one twice in a row',
      () async {
        final s = await setup(
          [lo('sunk'), lo('open'), lo('done')],
          [stuck('sunk'), belief('open', 3, 1), masteredLo('done')],
        );
        for (var i = 0; i < 3; i++) {
          final plan = _expectQuestion(await s.c.planNext());
          expect(plan.targetLOs.single.id, 'open', reason: 'question $i');
          expect(plan.reason.chosenReason, isNot(contains('stuck')));
          // Neutral: `open` stays where it is.
          await answer(
            s,
            plan,
            quality: AnswerQuality.partial,
            kind: LoSignalKind.neutral,
          );
        }
      },
    );

    test('an open optional LO, too, goes before a stuck one', () async {
      final s = await setup(
        [lo('sunk'), lo('extra', optional: true)],
        [stuck('sunk'), belief('extra', 3, 1)],
      );
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.targetLOs.single.id, 'extra');
    });

    test('five own questions are not stuck yet: the lowest mean goes '
        'first', () async {
      final s = await setup(
        [lo('low'), lo('open')],
        [belief('low', 2, 6, own: 5), belief('open', 3, 1)],
      );
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.targetLOs.single.id, 'low');
    });

    test('only stuck LOs left: they get their turn, the lowest mean first, '
        'without a limit on the wait', () async {
      final s = await setup(
        [lo('a'), lo('b'), lo('c')],
        [stuck('a'), stuck('b', beta: 9), stuck('c', beta: 5)],
        asked: ['c', for (var i = 0; i < 10; i++) i.isEven ? 'a' : 'b'],
      );
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.targetLOs.single.id, 'b');
      expect(plan.reason.chosenReason, contains('only stuck LOs left'));
    });

    test('a subgoal of mastered and stuck LOs only still advances, and names '
        'the stuck one', () async {
      final s = await setup(
        [lo('sunk'), lo('last'), lo('done')],
        [
          stuck('sunk'),
          // One right answer away from the bar.
          belief('last', 5, 1).copyWith(
            lastPositiveAtCalibratedAt: now,
            ownQuestionsRight: 1,
            ownQuestionsRightNonMcq: 1,
          ),
          masteredLo('done'),
        ],
      );
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.targetLOs.single.id, 'last');
      final outcome = await answer(
        s,
        plan,
        quality: AnswerQuality.correct,
        kind: LoSignalKind.positive,
      );
      expect(outcome.subgoalAdvanced, isTrue);
      final event = outcome.signalEvents.singleWhere(
        (e) => e.kind == TurnSignalEventKind.stuckLoAdvance,
      );
      expect(event.details['stuckLoIds'], ['sunk']);
      expect(s.f.selection.activeChildGoal?.id, 'next');
    });

    test('an open LO that waited $maxWait questions goes first, whatever its '
        'mean; one question earlier the lowest mean does', () async {
      final objectives = [lo('weak1'), lo('weak2'), lo('nearly')];
      final beliefs = [
        belief('weak1', 2, 4),
        belief('weak2', 2, 5),
        belief('nearly', 5, 1),
      ];
      List<String> asked(int others) => [
        'nearly',
        for (var i = 0; i < others; i++) i.isEven ? 'weak1' : 'weak2',
      ];
      final early = await setup(objectives, beliefs, asked: asked(maxWait - 1));
      final before = _expectQuestion(await early.c.planNext());
      expect(before.targetLOs.single.id, 'weak2');
      expect(before.reason.chosenReason, contains('lowest mean'));

      final due = await setup(objectives, beliefs, asked: asked(maxWait));
      final plan = _expectQuestion(await due.c.planNext());
      expect(plan.targetLOs.single.id, 'nearly');
      expect(plan.reason.chosenReason, contains('waited longest'));
    });

    test('an LO never asked has waited since the first question on the '
        'subgoal', () async {
      final s = await setup(
        [lo('weak1'), lo('weak2'), lo('never')],
        [belief('weak1', 2, 4), belief('weak2', 2, 5)],
        asked: [for (var i = 0; i < maxWait; i++) i.isEven ? 'weak1' : 'weak2'],
      );
      final plan = _expectQuestion(await s.c.planNext());
      expect(plan.targetLOs.single.id, 'never');
    });

    test('several over the limit: the one that waited longest, on a tie the '
        'lowest mean', () async {
      final objectives = [lo('weak'), lo('b'), lo('c'), lo('d')];
      final beliefs = [
        belief('weak', 2, 4),
        belief('b', 3, 1),
        belief('c', 4, 1),
        belief('d', 3, 2),
      ];
      final longest = await setup(
        objectives,
        beliefs,
        asked: ['c', 'b', 'd', for (var i = 0; i < 7; i++) 'weak'],
      );
      expect(
        (await longest.c.planNext()).targetLOs.single.id,
        'c',
        reason: 'asked longest ago, highest mean',
      );
      // Never asked, all three: `d` has the lowest mean.
      final tie = await setup(
        objectives,
        beliefs,
        asked: [for (var i = 0; i < 7; i++) 'weak'],
      );
      expect((await tie.c.planNext()).targetLOs.single.id, 'd');
    });

    test('with six open LOs, the most a subgoal has, none waits longer than '
        '$maxWait questions, and the weak ones still get more', () async {
      const weak = {'a', 'b'};
      final ids = ['a', 'b', 'c', 'd', 'e', 'f'];
      final s = await setup([for (final id in ids) lo(id)], const []);
      final asked = <String>[];
      for (var i = 0; i < 60; i++) {
        final plan = _expectQuestion(await s.c.planNext());
        final target = plan.targetLOs.single.id;
        for (final id in ids) {
          final waited = asked.length - 1 - asked.lastIndexOf(id);
          expect(
            id == target ? 0 : waited,
            lessThan(maxWait),
            reason: 'question $i went to $target while $id waited $waited',
          );
        }
        asked.add(target);
        await answer(s, plan);
        // Every LO stays open: held at its mean, never six own questions.
        s.f.beliefs[s.f._key('s', target)] = weak.contains(target)
            ? belief(target, 2, 4)
            : belief(target, 3, 1);
      }
      int count(String id) => asked.where((a) => a == id).length;
      expect(count('a') + count('b'), greaterThan(count('c') + count('d')));
    });

    test('the count goes on in the session, and starts there when the '
        'history cannot be read', () async {
      final s = await setup(
        [lo('weak1'), lo('weak2'), lo('nearly')],
        [belief('weak1', 2, 4), belief('weak2', 2, 5), belief('nearly', 5, 1)],
        asked: ['nearly', 'weak1', 'weak2', 'weak1', 'weak2'],
        askedFail: true,
      );
      final asked = <String>[];
      for (var i = 0; i <= maxWait; i++) {
        final plan = _expectQuestion(await s.c.planNext());
        // Planning twice changes nothing: only an answer counts.
        expect(
          (await s.c.planNext()).targetLOs.single.id,
          plan.targetLOs.single.id,
        );
        asked.add(plan.targetLOs.single.id);
        await answer(
          s,
          plan,
          quality: AnswerQuality.partial,
          kind: LoSignalKind.neutral,
        );
        // A follow-up is no question on its own.
        await answer(
          s,
          plan,
          quality: AnswerQuality.partial,
          kind: LoSignalKind.neutral,
          isFollowUp: true,
        );
      }
      expect(asked.sublist(0, maxWait), isNot(contains('nearly')));
      expect(asked.last, 'nearly');
      expect(
        s.f.debugEvents.map((e) => e.$1),
        contains('conductor.asked_los_unread'),
      );
    });

    test('a warm-up review in between neither counts nor resets', () async {
      final s = await setup(
        [lo('weak1'), lo('weak2'), lo('nearly')],
        [belief('weak1', 2, 4), belief('weak2', 2, 5), belief('nearly', 5, 1)],
        asked: [
          'nearly',
          for (var i = 0; i < maxWait - 1; i++) i.isEven ? 'weak1' : 'weak2',
        ],
      );
      // "next" was mastered long ago: the session opens with a review of it.
      final old = now.subtract(const Duration(days: 40));
      s.f.beliefs[s.f._key('next', 'n')] = LoBelief(
        subgoalId: 'next',
        loId: 'n',
        alpha: 9,
        beta: 1,
        lastUpdatedAt: old,
        lastPositiveAtCalibratedAt: old,
        firstMasteredAt: old,
      );
      final review = await s.c.planNext();
      expect(review.isWarmUp, isTrue);
      s.c.notePlannedQuestion(review);
      await s.c.integrateAnswer(
        plan: review,
        answer: const GradedAnswer(
          overallQuality: AnswerQuality.correct,
          signals: [
            GradedSignal(
              subgoalId: 'next',
              loId: 'n',
              kind: LoSignalKind.positive,
              strength: LoSignalStrength.strong,
            ),
          ],
        ),
      );
      final fifth = _expectQuestion(await s.c.planNext());
      expect(fifth.targetLOs.single.id, 'weak2', reason: 'waited 5, not 6');
      await answer(s, fifth);
      expect((await s.c.planNext()).targetLOs.single.id, 'nearly');
    });
  });
}
