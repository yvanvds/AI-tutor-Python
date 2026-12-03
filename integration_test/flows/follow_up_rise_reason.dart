// End-to-end (#361): when a follow-up that is not right raises a segment of
// the subgoal bar, the popup says it was the follow-up — and, when the
// exercise itself was answered right, that this right answer keeps
// counting.
//
// In the lesson of 6EWI on 2026-12-02 a student answered an exercise right,
// saw the number in its segment go down, made a small mistake in the
// follow-up and saw it go back up, with "Went up after an answer that was
// not right." He read it as: my right answer does not count any more. It
// does: the right own question stays counted (`ownQuestionsRight`); only
// the belief went down, as a follow-up weighs 0.5 after the forgetting of
// §3.4. The rule stays (the teacher, 2026-12-03); the popup now says what
// happened. Only the display: belief, selection, formula and grade are as
// before.
//
// The student is on hard, on "Print" with two LOs. lo-a is new (two right
// answers on hard); lo-b is one right answer away, with one right own
// question on record.
//   0. start                          → lo-a 2, lo-b 1
//   1. lo-a right, with a follow-up   → lo-a 1
//   2. the follow-up, wrong           → lo-a 2 "after your answer to the
//                                       follow-up question", "your right
//                                       answer to the exercise itself still
//                                       counts"; still one right own
//                                       question
//   3. lo-b wrong, with a follow-up   → lo-b 2 "after an answer that was not
//                                       right", as before
//   4. the follow-up, wrong           → lo-b 3 "after your answer to the
//                                       follow-up question", without the
//                                       right answer
// checked on the segments' popups (tooltip and screen-reader label, and
// by hover), in the objective banner.
//
// Real app, real navigation, real practice view, editor, chat and banner,
// real TutorService → conductor → belief math → Cosmos services. Only the
// model is scripted (`ScriptedLlm`, raw assistant text through the
// production parser).
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/follow_up_rise_reason.dart -d windows

import 'dart:convert';

import 'package:ai_tutor_python/features/chat/widgets/composer_idle.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/features/session/widgets/subgoal_progress_bar.dart';
import 'package:ai_tutor_python/services/student_state/lo_belief.dart';
import 'package:ai_tutor_python/services/tutor/lo_display.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';

const List<String> _exercises = [
  'print(___)',
  'print("a", ___)',
  'print("nog", ___)',
];

const _sentence = 'Print a sentence';
const _values = 'Print several values at once';

const _followUpA = 'Waarom staan er aanhalingstekens rond de tekst?';
const _followUpB = 'Wat zet je tussen twee waarden?';

Map<String, String> _signal(
  String loId,
  String kind, {
  String strength = 'strong',
}) => {'subgoalId': 's1', 'loId': loId, 'signal': kind, 'strength': strength};

/// The grade of an exercise, with a follow-up.
String _feedbackWithFollowUp({
  required String text,
  required String quality,
  required Map<String, String> signal,
  required String followUp,
}) => llmEnvelope(
  text: text,
  meta: jsonEncode({
    'type': 'code_feedback',
    'suggestion': '',
    'overallQuality': quality,
    'loSignals': [signal],
    'followUp': {'question': followUp},
  }),
);

/// The grade of a follow-up answered in the chat: wrong, with the weak
/// negative a follow-up carries (§6.2).
String _wrongFollowUp(String text, String loId) => llmEnvelope(
  text: text,
  meta: jsonEncode({
    'type': 'socratic_feedback',
    'overallQuality': 'wrong',
    'loSignals': [_signal(loId, 'negative', strength: 'weak')],
  }),
);

/// The student on `hard`, with a window of ten right answers there — the
/// one wrong answer of this flow demotes nothing (§5.2).
Map<String, dynamic> _hardStudent() {
  final t0 = DateTime.now().toUtc().subtract(const Duration(days: 2));
  return {
    ...accountDoc(studentIdentity),
    'calibration': {
      'difficulty': 'hard',
      'recentAnswers': [
        for (var i = 0; i < 10; i++)
          {
            'quality': 'correct',
            'difficulty': 'hard',
            'at': t0.add(Duration(minutes: i)).toIso8601String(),
          },
      ],
      'recentQuestionTypes': const <String>[],
    },
  };
}

/// lo-b, one right answer away (μ 0.79), one right own question on record;
/// a higher mean than lo-a at the prior, so lo-a is asked first.
Map<String, dynamic> _oneAway() {
  final at = DateTime.now().toUtc().subtract(const Duration(hours: 1));
  return LoBelief(
    subgoalId: 's1',
    loId: 'lo-b',
    alpha: 3.8,
    beta: 1,
    lastUpdatedAt: at,
    lastPositiveAtCalibratedAt: at,
    lastProbedAt: at,
    ownQuestions: 1,
    ownQuestionsRight: 1,
    ownQuestionsRightNonMcq: 1,
  ).toMap(uid: kStudentUid);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  String editorText(WidgetTester tester) =>
      (tester.widget<CodeField>(find.byType(CodeField)).controller).text;

  Future<void> waitForExercise(WidgetTester tester, int i) => pumpUntil(
    tester,
    () => editorText(tester) == _exercises[i],
    timeout: const Duration(seconds: 30),
    reason: 'exercise ${i + 1} never reached the editor',
  );

  List<LoSegment> segmentWidgets(WidgetTester tester) =>
      tester.widgetList<LoSegment>(find.byType(LoSegment)).toList();

  /// The right answers to go in each segment.
  List<int> counts(WidgetTester tester) => [
    for (final s in segmentWidgets(tester)) s.entry.toGo,
  ];

  Future<void> waitForCounts(WidgetTester tester, List<int> expected) =>
      pumpUntil(
        tester,
        () => listEquals(counts(tester), expected),
        timeout: const Duration(seconds: 30),
        reason: 'the bar never showed $expected (last: ${counts(tester)})',
      );

  LoDisplayRise? rose(WidgetTester tester, String loId) =>
      segmentWidgets(tester).firstWhere((s) => s.entry.loId == loId).entry.rose;

  Finder segment(String loId) => find.byKey(ValueKey('lo-segment-$loId'));

  /// The follow-up [question] comes in the chat; the student answers it
  /// there with [answer].
  Future<void> answerFollowUp(
    WidgetTester tester,
    AppHarness harness,
    String question,
    String answer,
  ) async {
    await pumpUntilFound(
      tester,
      find.textContaining(question, findRichText: true),
    );
    await pumpUntil(
      tester,
      () => harness.container.read(tutorServiceProvider) == TutorState.idle,
    );
    final composer = find.descendant(
      of: find.byType(ComposerIdle),
      matching: find.byType(TextField),
    );
    await pumpUntilFound(tester, composer);
    await tester.tap(composer);
    await tester.pump();
    await tester.enterText(composer, answer);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
  }

  testWidgets('a follow-up that is not right raises its segment with a '
      'reason of its own, and says the right answer to the exercise itself '
      'still counts — only when there was one', (tester) async {
    final llm = ScriptedLlm([
      completeCodeReply(text: 'Print een zin.', code: _exercises[0]),
      // 1. lo-a right, with a follow-up.
      _feedbackWithFollowUp(
        text: 'Helemaal juist.',
        quality: 'correct',
        signal: _signal('lo-a', 'positive'),
        followUp: _followUpA,
      ),
      // 2. The follow-up, wrong.
      _wrongFollowUp('Niet helemaal: ze maken er tekst van.', 'lo-a'),
      completeCodeReply(text: 'Print twee waarden.', code: _exercises[1]),
      // 3. lo-b wrong, with a follow-up.
      _feedbackWithFollowUp(
        text: 'Niet juist: er ontbreekt een waarde.',
        quality: 'wrong',
        signal: _signal('lo-b', 'negative'),
        followUp: _followUpB,
      ),
      // 4. The follow-up, wrong.
      _wrongFollowUp('Niet juist: een komma.', 'lo-b'),
      completeCodeReply(text: 'Nog een zin.', code: _exercises[2]),
    ]);
    final harness = AppHarness(
      llm: llm,
      extraDocs: {
        'accounts': [_hardStudent()],
        // "Print" without its lesson, so the leerpad opens the editor.
        'goals': [
          goalDoc(
            id: 's1',
            title: 'Print',
            parentId: 'r1',
            order: 1000,
            objectives: [
              objective('lo-a', _sentence),
              objective('lo-b', _values),
            ],
          ),
        ],
        'lo_beliefs': [_oneAway()],
      },
    );
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadPage));
    await tester.tap(find.text('Continue'));
    await pumpUntilFound(tester, find.byType(PracticeView));

    int? ownRightA() =>
        (harness
                    .cosmos['lo_beliefs']
                    .docs['${kStudentUid}_s1_lo-a']?['ownQuestionsRight']
                as num?)
            ?.toInt();

    // 0. lo-a new, two right answers on hard; lo-b one away. lo-a first.
    await waitForExercise(tester, 0);
    await waitForCounts(tester, [2, 1]);

    // 1. lo-a right: one fewer, and one right own question.
    await tester.tap(find.byTooltip('Send to tutor'));
    await waitForCounts(tester, [1, 1]);
    expect(rose(tester, 'lo-a'), isNull);
    await pumpUntil(
      tester,
      () => ownRightA() == 1,
      reason: 'the right own question was never counted',
    );

    // 2. The follow-up, wrong: back up, for the follow-up, after a right
    //    answer. The right own question still counts.
    await answerFollowUp(tester, harness, _followUpA, 'Omdat het mooi is.');
    await waitForExercise(tester, 1);
    await waitForCounts(tester, [2, 1]);
    expect(rose(tester, 'lo-a'), LoDisplayRise.followUpAfterRight);
    expect(ownRightA(), 1);
    const afterRight =
        '$_sentence\n2 more right answers\n'
        'Went up after your answer to the follow-up question.\n'
        'Your right answer to the exercise itself still counts.';
    expect(find.byTooltip(afterRight), findsOneWidget);

    // 3. lo-b wrong: the reason of a question that was not right, as
    //    before. The follow-up keeps the frame on lo-b.
    await tester.tap(find.byTooltip('Send to tutor'));
    await waitForCounts(tester, [2, 2]);
    expect(rose(tester, 'lo-b'), LoDisplayRise.notRight);
    expect(
      find.byTooltip(
        '$_values\n2 more right answers\n'
        'Went up after an answer that was not right.\n'
        'Your current exercise is about this.',
      ),
      findsOneWidget,
    );

    // 4. The follow-up, wrong: up again, for the follow-up — and nothing
    //    about a right answer, as there was none.
    await answerFollowUp(tester, harness, _followUpB, 'Een punt.');
    await waitForExercise(tester, 2);
    await waitForCounts(tester, [2, 3]);
    expect(rose(tester, 'lo-b'), LoDisplayRise.followUp);
    const withoutRight =
        '$_values\n3 more right answers\n'
        'Went up after your answer to the follow-up question.';
    expect(find.byTooltip(withoutRight), findsOneWidget);

    // lo-a keeps its reason while its number stays, and is framed again.
    const framedAfterRight =
        '$afterRight\nYour current exercise is about this.';
    expect(find.byTooltip(framedAfterRight), findsOneWidget);

    // The screen-reader label of each segment is its popup.
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(find.bySemanticsLabel(framedAfterRight), findsOneWidget);
    expect(find.bySemanticsLabel(withoutRight), findsOneWidget);
    semantics.dispose();

    // The popup as the student sees it, by hover.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(segment('lo-a')));
    await pumpUntilFound(tester, find.text(framedAfterRight));
    await mouse.moveTo(Offset.zero);
    await pumpUntil(
      tester,
      () => find.text(framedAfterRight).evaluate().isEmpty,
      reason: 'the popup never closed',
    );
    await mouse.moveTo(tester.getCenter(segment('lo-b')));
    await pumpUntilFound(tester, find.text(withoutRight));

    expect(llm.remaining, 0);
    await harness.dispose(tester);
  });
}
