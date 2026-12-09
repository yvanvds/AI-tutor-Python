// End-to-end (#373): the feedback on a right answer says what is good and
// why, and stops — every grader of an answer the student wrote is told so,
// and the `suggestion` a code grade may still carry goes nowhere.
//
// In a teacher test session on 2026-12-08, 24 of 98 right answers got a
// "small remark": on indentation that works, on wording, twice on something
// the answer already said, once an extra question to think about. A right
// answer followed by a "but" reads as not quite right. The teacher's grader
// docs asked for it, and the `submitCode` META asked for a `suggestion` — a
// next step to improve — that the app never showed.
//
// Now every grading call of an answer the student wrote carries the
// right-answer directive (LLM_CONTRACT "Feedback on a right answer"); a pick
// does not, and no question request does. `CodeFeedback` has no
// `suggestion` any more: a grade that still carries one (an older
// `submitCode` doc) is read as before, the suggestion is not on screen, and
// the reply on the exercise's history — what the model reads next — leaves
// it out.
//
// On "Print", one LO; the model grades every answer with a weak positive,
// so the LO stays open:
//   1. code to complete, right, with a suggestion → submit_code
//   2. code to explain, answered in the chat, right → explain_answer
//   3. a question to think about, answered in the chat, right
//      → socratic_feedback
//   4. a multiple-choice question, picked right → mcq_answer, no directive
//   5. code to complete, partial, with a suggestion and a follow-up
//   6. the follow-up, answered in the chat, right → follow_up_answer; its
//      history has the grade of 5 without the suggestion
//
// Real app, real navigation, real practice view, editor, quiz and chat,
// real TutorService → InstructionGenerator → connector history → Cosmos
// services. Only the model is scripted (`ScriptedLlm`, raw assistant text
// through the production parser).
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/right_answer_feedback.dart -d windows

import 'dart:convert';

import 'package:ai_tutor_python/features/chat/widgets/composer_idle.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/features/session/modes/quiz_view.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';

/// The opening line of the right-answer directive
/// (`rightAnswerFeedbackDirective`).
const String _directive = 'FEEDBACK ON A RIGHT ANSWER — STRICT.';

const String _complete = 'print("Hallo", ___)';
const String _explainCode = 'print(1, 2)';
const String _socratic = 'Waarom staat tekst tussen aanhalingstekens?';
const String _quiz = 'Wat toont print(1 + 1)?';
const String _quizKey = 'Het getal 2';
const String _partial = 'print(___)';
const String _followUp = 'Wat moet er rond de tekst staan?';
const String _next = 'print(___ + 1)';

/// What a code grade still suggests: a remark on names, the kind the
/// session of 2026-12-08 was full of.
String _suggestion(int n) => 'Gebruik liever een duidelijkere naam ($n).';

/// A grade of [type], [quality], with a weak positive on lo-a, so the LO
/// stays open: weak evidence alone never brings its mean to the mastery
/// bar. A code grade carries a [_suggestion]; [followUp] is added when
/// given.
String _grade(String type, String quality, int n, {String? followUp}) =>
    llmEnvelope(
      text: quality == 'correct' ? 'Juist ($n).' : 'Bijna ($n).',
      meta: jsonEncode({
        'type': type,
        if (type == 'code_feedback') 'suggestion': _suggestion(n),
        'overallQuality': quality,
        'loSignals': [
          {
            'subgoalId': 's1',
            'loId': 'lo-a',
            'signal': 'positive',
            'strength': 'weak',
          },
        ],
        if (followUp != null) 'followUp': {'question': followUp},
      }),
    );

/// Fresh finders per call: a reused instance caches elements that a mode
/// swap has since unmounted (#133).
Finder _composer() => find.descendant(
  of: find.byType(ComposerIdle),
  matching: find.byType(TextField),
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every grader of an answer the student wrote is told how to '
      'give feedback on a right answer, a pick and a question are not; a '
      'code grade\'s suggestion is neither shown nor kept on the history', (
    tester,
  ) async {
    final llm = ScriptedLlm([
      completeCodeReply(text: 'Vul de aanroep aan.', code: _complete),
      _grade('code_feedback', 'correct', 1),
      llmEnvelope(
        text: 'Wat toont deze code?',
        meta: jsonEncode({'type': 'explain_code', 'code': _explainCode}),
      ),
      _grade('explain_feedback', 'correct', 2),
      llmEnvelope(
        text: _socratic,
        meta: jsonEncode({'type': 'socratic_question', 'prompt': _socratic}),
      ),
      _grade('socratic_feedback', 'correct', 3),
      llmEnvelope(
        text: _quiz,
        meta: jsonEncode({
          'type': 'multiple_choice',
          'code': '',
          'options': [
            {'option': _quizKey},
            {'option': 'De tekst 11'},
            {'option': 'Een foutmelding'},
          ],
          'correct': 'A',
        }),
      ),
      _grade('mcq_feedback', 'correct', 4),
      completeCodeReply(text: 'Nog een.', code: _partial),
      _grade('code_feedback', 'partial', 5, followUp: _followUp),
      _grade('socratic_feedback', 'correct', 6),
      completeCodeReply(text: 'Volgende.', code: _next),
    ]);
    final harness = AppHarness(
      llm: llm,
      extraDocs: {
        // "Print" without its lesson, so the leerpad opens the practice
        // view, with one LO.
        'goals': [
          goalDoc(
            id: 's1',
            title: 'Print',
            parentId: 'r1',
            order: 1000,
            objectives: [objective('lo-a', 'Print text and values')],
          ),
        ],
      },
    );
    await harness.boot(tester);

    /// The editor's text; none while the quiz is up in its place.
    String? editorText() {
      final editor = find.byType(CodeField);
      if (editor.evaluate().isEmpty) return null;
      return tester.widget<CodeField>(editor).controller.text;
    }

    Future<void> idle() => pumpUntil(
      tester,
      () => harness.container.read(tutorServiceProvider) == TutorState.idle,
      timeout: const Duration(seconds: 30),
      reason: 'the tutor never went idle',
    );

    Future<void> sent(int count) => pumpUntil(
      tester,
      () => llm.sends == count,
      timeout: const Duration(seconds: 30),
      reason: 'request $count never went out (${llm.sends} did)',
    );

    Future<void> inEditor(String code) => pumpUntil(
      tester,
      () => editorText() == code,
      timeout: const Duration(seconds: 30),
      reason: 'the editor never showed "$code"',
    );

    Future<void> inChat(String text) =>
        pumpUntilFound(tester, find.textContaining(text, findRichText: true));

    Future<void> typeInChat(String text) async {
      await pumpUntilFound(tester, _composer());
      await tester.tap(_composer());
      await tester.pump();
      await tester.enterText(_composer(), text);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await tester.pump();
    }

    String requestType(int i) =>
        (jsonDecode(llm.sentInputs[i]) as Map<String, dynamic>)['request_type']
            as String;

    Future<void> turns(int n) => pumpUntil(
      tester,
      () => harness.cosmos['turn_history'].docs.length == n,
      timeout: const Duration(seconds: 30),
      reason: 'turn $n was never recorded',
    );

    /// The grade [n] is in the chat, and its suggestion is not.
    Future<void> graded(int n, {required String quality}) async {
      await inChat(quality == 'correct' ? 'Juist ($n).' : 'Bijna ($n).');
      await turns(n);
      expect(
        find.textContaining(_suggestion(n), findRichText: true),
        findsNothing,
        reason: 'the suggestion of grade $n is on screen',
      );
    }

    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadPage));
    await tester.tap(find.text('Continue'));
    await pumpUntilFound(tester, find.byType(PracticeView));

    // 1. Code to complete, handed in, right.
    await inEditor(_complete);
    await idle();
    await tester.tap(find.byTooltip('Send to tutor'));
    await graded(1, quality: 'correct');
    expect(requestType(1), 'submit_code');

    // 2. Code to explain, answered in the chat, right.
    await inEditor(_explainCode);
    await idle();
    await typeInChat('Het toont 1 en 2, met een spatie ertussen.');
    await graded(2, quality: 'correct');
    expect(requestType(3), 'explain_answer');

    // 3. A question to think about, answered in the chat, right.
    await inChat(_socratic);
    await idle();
    await typeInChat('Zo weet Python dat het tekst is.');
    await graded(3, quality: 'correct');
    expect(requestType(5), 'socratic_feedback');

    // 4. A multiple-choice question, picked right; the next question waits
    //    for "Next →".
    await pumpUntilFound(tester, find.byType(QuizView));
    await pumpUntilFound(tester, find.text(_quizKey));
    await idle();
    await tester.tap(find.text(_quizKey));
    await sent(8);
    await turns(4);
    await idle();
    expect(requestType(7), 'mcq_answer');
    await tester.tap(find.text('Next →'));

    // 5. Code to complete, partial: the follow-up comes in the chat, the
    //    suggestion does not.
    await inEditor(_partial);
    await idle();
    await tester.tap(find.byTooltip('Send to tutor'));
    await graded(5, quality: 'partial');
    expect(requestType(9), 'submit_code');
    await inChat(_followUp);
    await idle();

    // 6. The follow-up, answered in the chat, right; the next exercise
    //    comes.
    await typeInChat('Aanhalingstekens.');
    await inChat('Juist (6).');
    await turns(6);
    await inEditor(_next);
    await idle();
    expect(requestType(10), 'follow_up_answer');
    expect(llm.sends, 12);
    expect(llm.remaining, 0);

    // The directive goes with every grade of an answer the student wrote,
    // and with nothing else: not with a pick, not with a question.
    const graders = {1, 3, 5, 9, 10};
    for (var i = 0; i < llm.sentInstructions.length; i++) {
      expect(
        llm.sentInstructions[i].contains(_directive),
        graders.contains(i),
        reason: 'request $i (${requestType(i)})',
      );
    }

    // The follow-up's grader reads the grade it follows from on the
    // exercise's history — without the suggestion.
    final grades = [
      for (final turn in llm.sentHistories[10])
        if (turn['role'] == 'assistant' &&
            turn['content']!.contains('"code_feedback"'))
          turn['content']!,
    ];
    expect(grades, hasLength(1), reason: '${llm.sentHistories[10]}');
    expect(grades.single, contains('Bijna (5).'));
    expect(grades.single, isNot(contains('suggestion')));
    expect(grades.single, isNot(contains(_suggestion(5))));

    // Nowhere on screen.
    for (final n in const [1, 5]) {
      expect(
        find.textContaining(_suggestion(n), findRichText: true),
        findsNothing,
      );
    }

    await harness.dispose(tester);
  });
}
