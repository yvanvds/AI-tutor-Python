// End-to-end (#400): in a class whose students choose their subgoal
// themselves, any subgoal of any goal on the learning path can be started
// from its tile, forward and back.
//
// Sam is in class MJ, which has the setting, and is busy with "Print" of
// "Basics". "Conditions" (Comparisons, Branches) and "Loops" (For loops)
// come after it.
//
//   1. The learning path is as calm as before: only the goal in progress
//      shows its subgoals. "Show subgoals" opens "Conditions"; each tile
//      has "Start here", whole inside its tile, in the runner window and in
//      a 700 px one.
//   2. With an exercise on "Print" on screen, "Start here" on
//      "Comparisons" — under another goal — practises it as the goal in
//      progress: the answer is graded in the scope of "Conditions", its
//      signal on the asked objective counts (#225, #234), it enters the
//      calibration window, and the record does not call it a review. The
//      choice is on the account doc. "Print" keeps its bar and belief,
//      unfinished.
//   3. The answer finishes "Comparisons": the oefeningen go on with
//      "Branches", after it, not back to "Print".
//   4. The app starts again: still on "Branches". From there the student
//      goes back, to "Variables" of "Basics".
//   5. Nothing open after the chosen subgoal: the chat says so, once, with
//      a button to the learning path, where another subgoal starts.
//   6. The setting off, with a choice still stored: no buttons, and the
//      walk is the ordinary one.
//
// Real app, real navigation, real Leerpad, chat, practice view and editor,
// real TutorService → conductor → grader payload → belief math → Cosmos
// services, with the real font in a narrow window too. Only the model is
// scripted (`ScriptedLlm`).
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/leerpad_free_choice.dart -d windows

import 'dart:convert';

import 'package:ai_tutor_python/features/chat/widgets/chat_action_notice.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/progress/widgets/leerpad_card.dart';
import 'package:ai_tutor_python/features/progress/widgets/leerpad_child_chip.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/features/session/widgets/objective_banner.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:ai_tutor_python/widgets/goal_splash_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';

const String kPrintExercise = 'print(___)';
const String kCompareExercise = 'print(3 ___ 5)';
const String kBranchExercise = 'if 3 < 5___\n    print("ja")';
const String kVariableExercise = 'stad = ___\nprint(stad)';

/// The exercise on "Print", then — after the choice — the one on
/// "Comparisons", its grade, the status report on the finished subgoal and
/// the exercise on "Branches".
List<String> script() => [
  completeCodeReply(text: 'Toon een tekst.', code: kPrintExercise),
  completeCodeReply(text: 'Vergelijk twee getallen.', code: kCompareExercise),
  codeFeedbackReply(
    text: 'Juist vergeleken.',
    quality: 'correct',
    loSignals: const [
      {
        'subgoalId': 's3',
        'loId': 'lo-cmp',
        'signal': 'positive',
        'strength': 'strong',
      },
    ],
  ),
  llmEnvelope(
    text: 'Sam kan vergelijken.',
    meta:
        '{"type":"status_summary","stats":{"hints_used":0,'
        '"common_issues":[],"last_exercise_type":"complete_code"}}',
  ),
  completeCodeReply(text: 'Maak de keuze af.', code: kBranchExercise),
];

/// "Conditions" and "Loops" after the seeded "Basics" (Print, Variables).
List<Map<String, dynamic>> moreGoals() => [
  goalDoc(id: 'r2', title: 'Conditions', order: 2000),
  goalDoc(
    id: 's3',
    title: 'Comparisons',
    parentId: 'r2',
    order: 1000,
    objectives: [objective('lo-cmp', 'Compare two values')],
  ),
  goalDoc(
    id: 's4',
    title: 'Branches',
    parentId: 'r2',
    order: 2000,
    objectives: [objective('lo-if', 'Choose with if')],
  ),
  goalDoc(id: 'r3', title: 'Loops', order: 3000),
  goalDoc(
    id: 's5',
    title: 'For loops',
    parentId: 'r3',
    order: 1000,
    objectives: [objective('lo-for', 'Repeat with for')],
  ),
];

Map<String, dynamic> account({String? chosen}) => {
  ...accountDoc(studentIdentity),
  'className': 'MJ',
  'chosenSubgoalId': ?chosen,
};

Map<String, dynamic> classesDoc({required bool freeChoice}) => {
  'id': 'classes',
  'type': 'config',
  'classes': [
    {'name': 'MJ', 'lessons': [], if (freeChoice) 'freeChoice': true},
  ],
};

final DateTime _before = DateTime.utc(2026, 12, 10, 10);

/// The bar of [goalId], moved past when [advanced].
Map<String, dynamic> progressDoc(
  String goalId,
  double progress, {
  bool advanced = false,
}) => {
  'id': '${kStudentUid}_$goalId',
  'uid': kStudentUid,
  'goalId': goalId,
  'progress': progress,
  'updatedAt': _before.toIso8601String(),
  'lastSessionAt': _before.toIso8601String(),
  if (advanced) 'advancedAt': _before.toIso8601String(),
};

/// A belief as in `next_root_signal.dart`; at (4.4, 1) one strong positive
/// short of mastery.
Map<String, dynamic> beliefDoc(String subgoalId, String loId, double alpha) {
  final at = DateTime.now().toUtc().toIso8601String();
  return {
    'id': '${kStudentUid}_${subgoalId}_$loId',
    'type': 'lo_belief',
    'uid': kStudentUid,
    'subgoalId': subgoalId,
    'loId': loId,
    'alpha': alpha,
    'beta': 1.0,
    'lastUpdatedAt': at,
    'lastQuestionType': 'completeCodeQuestion',
    'lastPositiveAtCalibratedAt': at,
    'highestPositiveDifficulty': 'medium',
    'recentNegativesAtCalibrated': 0,
    'ownQuestionsRight': 1,
    'ownQuestionsRightNonMcq': 1,
  };
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Finder card(String rootId) =>
      find.byWidgetPredicate((w) => w is LeerpadCard && w.root.id == rootId);
  Finder chip(String goalId) => find.byWidgetPredicate(
    (w) => w is LeerpadChildChip && w.goal.id == goalId,
  );
  Finder start(String goalId) => find.byKey(ValueKey('leerpad-start-$goalId'));
  Finder toggle(String rootId) =>
      find.byKey(ValueKey('leerpad-subgoals-$rootId'));
  Finder inBanner(String text) => find.descendant(
    of: find.byType(ObjectiveBanner),
    matching: find.text(text),
  );
  final chooseNext = find.widgetWithText(
    ChatActionNotice,
    'Nothing is left to do after the subgoal you chose. Pick where you want '
    'to go on in the learning path.',
  );

  Future<void> openLearningPath(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadPage));
    await pumpUntilFound(tester, card('r3'));
  }

  Future<void> waitForExercise(WidgetTester tester, String code) async {
    await pumpUntilFound(tester, find.byType(PracticeView));
    await pumpUntil(
      tester,
      () =>
          tester.widget<CodeField>(find.byType(CodeField)).controller.text ==
          code,
      timeout: const Duration(seconds: 30),
      reason: 'the exercise never reached the editor:\n$code',
    );
  }

  Future<void> waitForIdle(WidgetTester tester, AppHarness harness) =>
      pumpUntil(
        tester,
        () => harness.container.read(tutorServiceProvider) == TutorState.idle,
        timeout: const Duration(seconds: 30),
        reason: 'the tutor never went idle',
      );

  /// The start of the app opens on the theory, without the banner: the goal
  /// in progress is read from the app's own selection.
  Future<void> waitForGoal(
    WidgetTester tester,
    AppHarness harness,
    String goalId,
  ) => pumpUntil(
    tester,
    () =>
        harness.container.read(goalSelectionProvider).activeChildGoal?.id ==
        goalId,
    reason: '$goalId never became the goal in progress',
  );

  /// Each start button whole inside its tile and inside the window.
  void buttonsInReach(WidgetTester tester, List<String> ids, String where) {
    bool inside(Rect outer, Rect inner) =>
        inner.left >= outer.left &&
        inner.top >= outer.top &&
        inner.right <= outer.right &&
        inner.bottom <= outer.bottom;
    final window =
        Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
    for (final id in ids) {
      final rect = tester.getRect(start(id));
      expect(inside(tester.getRect(chip(id)), rect), isTrue, reason: where);
      expect(inside(window, rect), isTrue, reason: '$where: $id');
    }
    expect(tester.takeException(), isNull, reason: where);
  }

  testWidgets('"Start here" on a subgoal of another goal: practised as the '
      'goal in progress, the walk goes on after it, and a new start of the '
      'app keeps the choice', (tester) async {
    final harness = AppHarness(
      llm: ScriptedLlm(script()),
      extraDocs: {
        'accounts': [account()],
        'config': [classesDoc(freeChoice: true)],
        'goals': moreGoals(),
        'progress': [progressDoc('s1', 0.4)],
        'lo_beliefs': [
          beliefDoc('s1', 'lo-print', 2),
          beliefDoc('s3', 'lo-cmp', 4.4),
        ],
      },
    );
    await harness.boot(tester);

    // 1. Calm at first; "Conditions" opens on request.
    await openLearningPath(tester);
    await pumpUntilFound(tester, toggle('r2'));
    expect(toggle('r1'), findsNothing);
    expect(chip('s2'), findsOneWidget);
    expect(chip('s3'), findsNothing);
    expect(chip('s5'), findsNothing);
    expect(
      find.descendant(of: chip('s1'), matching: find.text('practising now')),
      findsOneWidget,
    );
    await tester.tap(toggle('r2'));
    await pumpUntilFound(tester, start('s4'));
    expect(chip('s5'), findsNothing, reason: 'only the card that was opened');
    buttonsInReach(tester, ['s2', 's3', 's4'], 'runner window');

    tester.view.physicalSize =
        Size(700, kRunnerWindowSize.height) * tester.view.devicePixelRatio;
    await pumpUntil(
      tester,
      () => tester.getSize(card('r1')).width < 760,
      reason: 'the card never narrowed with the window',
    );
    buttonsInReach(tester, ['s2', 's3', 's4'], '700 px');
    tester.view.physicalSize = kRunnerWindowSize * tester.view.devicePixelRatio;
    await tester.pump();

    // 2. An exercise on "Print" is on screen when the student chooses
    //    "Comparisons".
    await tester.tap(
      find.descendant(of: card('r1'), matching: find.text('Continue')),
    );
    await waitForExercise(tester, kPrintExercise);
    await waitForIdle(tester, harness);
    final printBar = {...harness.cosmos['progress']['${kStudentUid}_s1']!};
    final printBelief = {
      ...harness.cosmos['lo_beliefs']['${kStudentUid}_s1_lo-print']!,
    };

    await openLearningPath(tester);
    await pumpUntilFound(tester, toggle('r2'));
    await tester.tap(toggle('r2'));
    await pumpUntilFound(tester, start('s3'));
    await tester.tap(start('s3'));
    await waitForExercise(tester, kCompareExercise);
    expect(inBanner('Comparisons'), findsOneWidget);
    expect(inBanner('YOUR CHOICE'), findsNothing);
    expect(harness.cosmos['accounts'][kStudentUid]!['chosenSubgoalId'], 's3');

    // 3. The answer finishes it; the oefeningen go on with "Branches".
    await tester.tap(find.byTooltip('Send to tutor'));
    final celebration = find.descendant(
      of: find.byType(GoalSplashOverlay),
      matching: find.text('Goal reached!'),
    );
    await pumpUntilFound(
      tester,
      celebration,
      timeout: const Duration(seconds: 30),
    );
    await tester.tap(celebration);
    await pumpUntilGone(tester, celebration);
    await waitForExercise(tester, kBranchExercise);
    await waitForIdle(tester, harness);
    expect(inBanner('Branches'), findsOneWidget);
    expect(harness.llm!.remaining, 0);

    final grading = [
      for (final input in harness.llm!.sentInputs)
        jsonDecode(input) as Map<String, dynamic>,
    ].singleWhere((r) => r['request_type'] == 'submit_code');
    Iterable<String> keysOf(String field) => (grading[field] as List)
        .cast<Map>()
        .map((lo) => '${lo['subgoalId']}/${lo['id']}');
    expect(keysOf('target_los'), ['s3/lo-cmp']);
    expect(
      keysOf('goal_scope_los'),
      unorderedEquals(['s3/lo-cmp', 's4/lo-if']),
    );

    final turn = harness.cosmos['turn_history'].docs.values.single;
    expect(turn['subgoalId'], 's3');
    expect(
      (turn['appliedSignals'] as List).cast<Map>().map(
        (a) => '${a['subgoalId']}/${a['loId']}',
      ),
      ['s3/lo-cmp'],
    );
    expect(turn.containsKey('signalEvents'), isFalse);
    expect(turn['selfChosen'], isNot(isTrue));
    expect(turn['subgoalAdvanced'], isTrue);
    expect(
      (harness.cosmos['accounts'][kStudentUid]!['calibration']
          as Map)['recentAnswers'],
      hasLength(1),
    );
    expect(
      harness.cosmos['progress']['${kStudentUid}_s3']!['advancedAt'],
      isNotNull,
    );
    // What was left is as it was: bar and belief kept, not finished.
    expect(
      harness.cosmos['progress']['${kStudentUid}_s1']!['progress'],
      printBar['progress'],
    );
    expect(
      harness.cosmos['progress']['${kStudentUid}_s1']!['advancedAt'],
      isNull,
    );
    expect(
      harness.cosmos['lo_beliefs']['${kStudentUid}_s1_lo-print'],
      printBelief,
    );

    // 4. A new start of the app, on what the database holds now.
    List<Map<String, dynamic>> stored(String container) => [
      for (final doc in harness.cosmos[container].docs.values) {...doc},
    ];
    final docs = {
      for (final c in [
        'accounts',
        'config',
        'goals',
        'progress',
        'lo_beliefs',
        'turn_history',
      ])
        c: stored(c),
    };
    await harness.dispose(tester);

    final again = AppHarness(
      llm: ScriptedLlm([
        completeCodeReply(text: 'Geef een waarde.', code: kVariableExercise),
      ]),
      extraDocs: docs,
    );
    await again.boot(tester);
    await waitForGoal(tester, again, 's4');
    await openLearningPath(tester);
    await pumpUntilFound(
      tester,
      find.descendant(of: chip('s4'), matching: find.text('practising now')),
    );

    // Back, to a subgoal before it, under another goal.
    await tester.tap(toggle('r1'));
    await pumpUntilFound(tester, start('s2'));
    await tester.tap(start('s2'));
    await waitForExercise(tester, kVariableExercise);
    await waitForIdle(tester, again);
    expect(inBanner('Variables'), findsOneWidget);
    expect(again.cosmos['accounts'][kStudentUid]!['chosenSubgoalId'], 's2');

    await again.dispose(tester);
  });

  testWidgets('nothing open after the chosen subgoal: the chat says so once, '
      'and its button leads to the learning path, where the next choice '
      'starts', (tester) async {
    final harness = AppHarness(
      llm: ScriptedLlm([
        completeCodeReply(text: 'Geef een waarde.', code: kVariableExercise),
      ]),
      extraDocs: {
        'accounts': [account(chosen: 's5')],
        'config': [classesDoc(freeChoice: true)],
        'goals': moreGoals(),
        'progress': [progressDoc('s5', 1, advanced: true)],
      },
    );
    await harness.boot(tester);
    await pumpUntilFound(tester, chooseNext);
    expect(harness.llm!.sends, 0);

    await tester.tap(
      find.descendant(
        of: chooseNext,
        matching: find.text('Go to the learning path'),
      ),
    );
    await pumpUntilFound(tester, find.byType(LeerpadPage));

    // "Continue" finds nothing either: practice opens empty and asks for
    // an exercise of its own, and the chat still says it once.
    await pumpUntilFound(tester, card('r3'));
    await tester.tap(
      find.descendant(of: card('r3'), matching: find.text('Continue')),
    );
    await pumpUntilFound(tester, find.byType(PracticeView));
    await waitForIdle(tester, harness);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(chooseNext, findsOneWidget);
    expect(harness.llm!.sends, 0);

    await openLearningPath(tester);
    await pumpUntilFound(tester, toggle('r1'));
    await tester.tap(toggle('r1'));
    await pumpUntilFound(tester, start('s2'));
    await tester.tap(start('s2'));
    await waitForExercise(tester, kVariableExercise);
    await waitForIdle(tester, harness);
    expect(inBanner('Variables'), findsOneWidget);
    expect(chooseNext, findsNothing);

    await harness.dispose(tester);
  });

  testWidgets('the setting off: no way to start a subgoal, and a choice '
      'stored before does not move the student', (tester) async {
    final harness = AppHarness(
      extraDocs: {
        'accounts': [account(chosen: 's3')],
        'config': [classesDoc(freeChoice: false)],
        'goals': moreGoals(),
      },
    );
    await harness.boot(tester);
    await waitForGoal(tester, harness, 's1');

    await openLearningPath(tester);
    await pumpUntilFound(tester, chip('s2'));
    // Time for a setting that would be on to arrive.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (final root in ['r1', 'r2', 'r3']) {
      expect(toggle(root), findsNothing);
    }
    expect(find.text('Start here'), findsNothing);
    expect(chip('s3'), findsNothing);

    await harness.dispose(tester);
  });
}
