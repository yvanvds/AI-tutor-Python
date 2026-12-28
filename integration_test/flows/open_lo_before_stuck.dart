// End-to-end (#399): which learning objective the next exercise is about.
//
// A student needed 27 exercises on a subgoal and still was not done: the
// tutor always took the LO with the lowest mean, so the two weakest got 18
// of them — also once they were stuck and held nothing back — while an LO
// that needed one more right answer waited. Now (CONDUCTOR_POLICY §2.1) an
// open LO goes before a stuck one, and no open LO waits longer than six
// questions on the others.
//
// "Variables" as an earlier session left it: `lo-sunk` stuck, with the
// lowest mean; `lo-weak` open; `lo-near` open and nearly there, not asked
// for five exercises (`turn_history`).
//
//   1. The first exercise is on `lo-weak`, not on the stuck LO.
//   2. That was the sixth without `lo-near`: the next one is on `lo-near`,
//      though its mean is the highest. The count comes from the session
//      before.
//
// Real app, real navigation, real practice view and editor, real
// TutorService → `turn_history` read → conductor → question request →
// Cosmos. Only the model is scripted (`ScriptedLlm`).
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/open_lo_before_stuck.dart -d windows

import 'dart:convert';

import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';

const String kWeakExercise = 'stad = ___\nprint("Welkom in " + stad)';
const String kNearExercise = 'punten = ___\nprint(punten + 1)';

/// "Print" is done.
Map<String, dynamic> printDone() => {
  'id': '${kStudentUid}_s1',
  'uid': kStudentUid,
  'goalId': 's1',
  'progress': 1.0,
  'advancedAt': '2026-08-03T10:00:00Z',
  'updatedAt': '2026-08-03T10:00:00Z',
  'lastSessionAt': '2026-08-03T10:00:00Z',
};

List<Map<String, dynamic>> curriculum() => [
  goalDoc(
    id: 's2',
    title: 'Variables',
    parentId: 'r1',
    order: 2000,
    objectives: [
      objective('lo-sunk', 'Convert text input to a number'),
      objective('lo-weak', 'Assign a value to a name'),
      objective('lo-near', 'Use a name in a calculation'),
    ],
  ),
];

Map<String, dynamic> beliefDoc(
  String loId,
  double alpha,
  double beta,
  DateTime at, {
  required int ownQuestions,
}) => {
  'id': '${kStudentUid}_s2_$loId',
  'type': 'lo_belief',
  'uid': kStudentUid,
  'subgoalId': 's2',
  'loId': loId,
  'alpha': alpha,
  'beta': beta,
  'lastUpdatedAt': at.toIso8601String(),
  'lastQuestionType': 'writeCodeQuestion',
  'recentNegativesAtCalibrated': 0,
  'ownQuestions': ownQuestions,
};

/// The exercises of the session before, [los] in the order they came.
List<Map<String, dynamic>> earlierTurns(List<String> los, DateTime from) => [
  for (final (i, loId) in los.indexed)
    {
      'id': 'earlier-$i',
      'type': 'turn_history',
      'uid': kStudentUid,
      'turnAt': from.add(Duration(minutes: 3 * i)).toIso8601String(),
      'subgoalId': 's2',
      'targetLOIds': [loId],
      'questionType': 'writeCodeQuestion',
      'difficulty': 'medium',
      'isFollowUp': false,
      'overallQuality': 'wrong',
    },
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  String editorText(WidgetTester tester) =>
      tester.widget<CodeField>(find.byType(CodeField)).controller.text;

  Future<void> waitForExercise(WidgetTester tester, String code) => pumpUntil(
    tester,
    () => editorText(tester) == code,
    timeout: const Duration(seconds: 30),
    reason: 'the exercise never reached the editor:\n$code',
  );

  testWidgets('an open LO goes before the stuck one, and one that waited six '
      'exercises goes first, counted across sessions', (tester) async {
    final yesterday = DateTime.now().toUtc().subtract(const Duration(days: 1));
    final harness = AppHarness(
      llm: ScriptedLlm([
        completeCodeReply(text: 'Vul de stad in.', code: kWeakExercise),
        codeFeedbackReply(
          text: 'Nog niet helemaal.',
          quality: 'wrong',
          loSignals: const [
            {
              'subgoalId': 's2',
              'loId': 'lo-weak',
              'signal': 'negative',
              'strength': 'strong',
            },
          ],
        ),
        completeCodeReply(text: 'Vul de punten in.', code: kNearExercise),
      ]),
      extraDocs: {
        'goals': curriculum(),
        'progress': [printDone()],
        'lo_beliefs': [
          // μ 0.25 on six own questions: stuck (§4.4).
          beliefDoc('lo-sunk', 2, 6, yesterday, ownQuestions: 6),
          // μ 0.4, open.
          beliefDoc('lo-weak', 2, 3, yesterday, ownQuestions: 2),
          // μ 0.75, open.
          beliefDoc('lo-near', 3, 1, yesterday, ownQuestions: 1),
        ],
        'turn_history': earlierTurns([
          'lo-near',
          'lo-sunk',
          'lo-weak',
          'lo-sunk',
          'lo-weak',
          'lo-sunk',
        ], yesterday),
      },
    );
    await harness.boot(tester);
    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadPage));
    await tester.tap(find.text('Continue'));
    await pumpUntilFound(tester, find.byType(PracticeView));

    String targetAt(int i) {
      final request =
          jsonDecode(harness.llm!.sentInputs[i]) as Map<String, dynamic>;
      return (request['target_los'] as List).cast<Map>().single['id'] as String;
    }

    // 1. Not the stuck LO, though its mean is the lowest.
    await waitForExercise(tester, kWeakExercise);
    expect(targetAt(0), 'lo-weak');
    await tester.tap(find.byTooltip('Send to tutor'));

    // 2. `lo-near` waited six exercises, five of them yesterday's.
    await waitForExercise(tester, kNearExercise);
    expect(targetAt(2), 'lo-near');
    await pumpUntil(
      tester,
      () => harness.container.read(tutorServiceProvider) == TutorState.idle,
      timeout: const Duration(seconds: 30),
      reason: 'the tutor never went idle after the second exercise',
    );
    expect(harness.llm!.remaining, 0);

    await harness.dispose(tester);
  });
}
