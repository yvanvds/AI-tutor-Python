// End-to-end (#372): no follow-up after a right answer, in any mode, and
// every grader is told what a follow-up may ask.
//
// In a teacher test session on 2026-12-08, 16 of 85 right answers still got
// a follow-up, and nearly all of them only asked to work out one more call
// ("Wat zou `score(3, 20)` opleveren volgens jouw formule?") or to repeat
// what the feedback had just said. A follow-up after a right answer can only
// cost: its signals are capped at weak (CONDUCTOR_POLICY §6.2), so a right
// answer to it adds almost nothing, while a wrong one lowers the belief.
// Whether one came was up to the grader alone.
//
// Now a right answer gets none, whatever the grader emitted (§6.3), and
// every grading call carries the follow-up directive (LLM_CONTRACT "The
// follow-up directive"): no follow-up after a right answer, never what the
// feedback just said, never only one more call — the next step, taken by
// the student. After an answer that is not right the follow-up still comes.
//
// On "Print", one LO; the model grades every answer with a follow-up and
// a weak positive, so the LO stays open, and all but the last right:
//   1. code to complete, right    → no follow-up; the next exercise comes
//   2. a program to write, right  → the same
//   3. code to explain, answered in the chat, right → the same
//   4. a question to think about, answered in the chat, right → the same
//   5. a multiple-choice question, picked right → no follow-up; "Next →"
//   6. code to complete, partial  → the follow-up comes, as before
// Each grading call carries the directive; no question request does.
//
// Real app, real navigation, real practice view, editor, quiz and chat,
// real TutorService → InstructionGenerator → conductor → Cosmos services.
// Only the model is scripted (`ScriptedLlm`, raw assistant text through the
// production parser).
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/no_follow_up_after_right.dart -d windows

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

/// The opening line of the follow-up directive (`followUpDirective`).
const String _directive = 'FOLLOW-UP — STRICT.';

const String _complete = 'print("Hallo", ___)';
const String _writePrompt = 'Schrijf een programma dat je naam toont.';

/// What the editor starts a program to write with, in English.
const String _writeTemplate = '# Write your code here\n';
const String _explainCode = 'print(1, 2)';
const String _socratic = 'Waarom staat tekst tussen aanhalingstekens?';
const String _quiz = 'Wat toont print(1 + 1)?';
const String _quizKey = 'Het getal 2';
const String _last = 'print(___)';

/// The follow-up each grade asks: one more call to work out, the kind the
/// session of 2026-12-08 was full of.
String _followUp(int n) => 'Wat toont print($n, $n)?';

/// A grade of [type], [quality], with [_followUp] ([n]) and a weak
/// positive on lo-a, so the LO stays open: weak evidence alone never brings
/// its mean to the mastery bar. Positive on the partial answer too — the
/// part on lo-a was right: a negative there, on the sixth own question,
/// would leave lo-a stuck (mean under 0.6, §4.4), and a stuck LO gets no
/// follow-up (§6.3 condition 3).
String _grade(String type, String quality, int n) => llmEnvelope(
  text: quality == 'correct' ? 'Juist ($n).' : 'Bijna ($n).',
  meta: jsonEncode({
    'type': type,
    if (type == 'code_feedback') 'suggestion': '',
    'overallQuality': quality,
    'loSignals': [
      {
        'subgoalId': 's1',
        'loId': 'lo-a',
        'signal': 'positive',
        'strength': 'weak',
      },
    ],
    'followUp': {'question': _followUp(n)},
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

  testWidgets('a right answer gets no follow-up in any mode, though the '
      'grader asked one; every grader is told what a follow-up may ask; '
      'after a partial answer the follow-up still comes', (tester) async {
    final llm = ScriptedLlm([
      completeCodeReply(text: 'Vul de aanroep aan.', code: _complete),
      _grade('code_feedback', 'correct', 1),
      llmEnvelope(
        text: _writePrompt,
        meta: jsonEncode({'type': 'write_code', 'prompt': _writePrompt}),
      ),
      _grade('code_feedback', 'correct', 2),
      llmEnvelope(
        text: 'Wat toont deze code?',
        meta: jsonEncode({'type': 'explain_code', 'code': _explainCode}),
      ),
      _grade('explain_feedback', 'correct', 3),
      llmEnvelope(
        text: _socratic,
        meta: jsonEncode({'type': 'socratic_question', 'prompt': _socratic}),
      ),
      _grade('socratic_feedback', 'correct', 4),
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
      _grade('mcq_feedback', 'correct', 5),
      completeCodeReply(text: 'Nog een.', code: _last),
      _grade('code_feedback', 'partial', 6),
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

    int turns() => harness.cosmos['turn_history'].docs.length;

    /// The grade [n] is in the chat, and its follow-up is not — not even
    /// once the next request has gone out and the tutor is idle again.
    Future<void> noFollowUp(int n, {required int sends}) async {
      await pumpUntil(
        tester,
        () => llm.sends >= sends - 1,
        timeout: const Duration(seconds: 30),
        reason: 'answer $n was never graded (${llm.sends} requests went out)',
      );
      await inChat('Juist ($n).');
      await sent(sends);
      await idle();
      await pumpUntil(tester, () => turns() == n, reason: 'turn $n');
      expect(
        find.textContaining(_followUp(n), findRichText: true),
        findsNothing,
        reason: 'the follow-up of a right answer ($n) was presented',
      );
    }

    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadPage));
    await tester.tap(find.text('Continue'));
    await pumpUntilFound(tester, find.byType(PracticeView));

    // 1. Code to complete, handed in, right: no follow-up; the program to
    //    write comes straight after.
    await inEditor(_complete);
    await idle();
    await tester.tap(find.byTooltip('Send to tutor'));
    await noFollowUp(1, sends: 3);
    expect(requestType(1), 'submit_code');

    // 2. A program to write, handed in, right: the same.
    await inChat(_writePrompt);
    await inEditor(_writeTemplate);
    await idle();
    await tester.tap(find.byTooltip('Send to tutor'));
    await noFollowUp(2, sends: 5);
    expect(requestType(3), 'submit_code');

    // 3. Code to explain, answered in the chat, right: the same.
    await inEditor(_explainCode);
    await idle();
    await typeInChat('Het toont 1 en 2, met een spatie ertussen.');
    await noFollowUp(3, sends: 7);
    expect(requestType(5), 'explain_answer');

    // 4. A question to think about, answered in the chat, right: the same.
    await inChat(_socratic);
    await idle();
    await typeInChat('Zo weet Python dat het tekst is.');
    await noFollowUp(4, sends: 9);
    expect(requestType(7), 'socratic_feedback');

    // 5. A multiple-choice question, picked right: no follow-up in the
    //    chat; the next question waits for "Next →".
    await pumpUntilFound(tester, find.byType(QuizView));
    await pumpUntilFound(tester, find.text(_quizKey));
    await idle();
    await tester.tap(find.text(_quizKey));
    await noFollowUp(5, sends: 10);
    expect(requestType(9), 'mcq_answer');
    await tester.tap(find.text('Next →'));

    // 6. Code to complete, partial: its follow-up comes, as before.
    await inEditor(_last);
    await idle();
    await tester.tap(find.byTooltip('Send to tutor'));
    await inChat('Bijna (6).');
    await inChat(_followUp(6));
    await idle();
    expect(requestType(11), 'submit_code');
    expect(llm.sends, 12, reason: 'a follow-up is answered before anything');
    expect(llm.remaining, 0);

    // The directive goes with each grading call, and with nothing else.
    for (var i = 0; i < llm.sentInstructions.length; i++) {
      final grading = i.isOdd;
      expect(
        llm.sentInstructions[i].contains(_directive),
        grading,
        reason: 'request $i (${requestType(i)})',
      );
    }

    // Six oefeningen, none a follow-up.
    final recorded = harness.cosmos['turn_history'].docs.values.toList();
    expect(recorded, hasLength(6));
    expect(recorded.where((t) => t['isFollowUp'] == true), isEmpty);

    await harness.dispose(tester);
  });
}
