// End-to-end (#374): a question the grader calls flawed does not count
// against the student.
//
// In a teacher test session on 2026-12-08 an exercise that never said how
// two values differed cost a negative signal, and the follow-up's grader
// agreed the exercise was unclear while the signal stayed. Every grader of
// an answer the student wrote is now told it may say the question itself is
// wrong, contradicts itself or leaves out what the answer depends on (META
// `questionFlawed`, LLM_CONTRACT "A flawed question"). Then the turn's
// negatives are dropped (CONDUCTOR_POLICY §3.8), the student is told why,
// the record says so and a `questionFlawed` event names the question for
// the teacher — on a follow-up, the question that started the chain.
//
// On "Print", one LO:
//   1. code to complete, graded wrong with a negative, the question called
//      flawed → no negative on lo-a, the notice in the chat, the record and
//      its event; the next exercise comes;
//   2. code to complete, graded partial with a positive and a follow-up;
//      the follow-up's grader calls the exercise flawed and grades it
//      wrong → the follow-up's negative dropped, the event names the
//      question that started the chain, whose positive stays.
//
// Real app, real navigation, real practice view, editor and chat, real
// TutorService → InstructionGenerator → conductor → Cosmos services. Only
// the model is scripted (`ScriptedLlm`, raw assistant text through the
// production parser).
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/question_flawed.dart -d windows

import 'dart:convert';

import 'package:ai_tutor_python/features/chat/widgets/composer_idle.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/services/chat/chat_notice.dart';
import 'package:ai_tutor_python/services/chat/chat_service.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';

/// The opening line of the flawed-question directive
/// (`questionFlawedDirective`).
const String _directive = 'A FLAWED QUESTION — STRICT.';

/// The notice after an answer that was not right to a flawed question.
const String _notice =
    'This exercise had a mistake in it, so what was not right does not '
    'count against you.';

const List<String> _exercises = [
  'print(verschil(3, ___))',
  'print("a", ___)',
  'print(___)',
];

const String _followUp = 'Hoe verschillen de twee waarden?';

Map<String, String> _signal(String kind, {String strength = 'strong'}) => {
  'subgoalId': 's1',
  'loId': 'lo-a',
  'signal': kind,
  'strength': strength,
};

/// A grade of [type], [quality], with [signals]; with [flawed] the grader
/// says the question itself is at fault, with [followUp] it asks one.
String _grade(
  String type,
  String quality,
  String text,
  List<Map<String, String>> signals, {
  bool flawed = false,
  String? followUp,
}) => llmEnvelope(
  text: text,
  meta: jsonEncode({
    'type': type,
    'overallQuality': quality,
    'loSignals': signals,
    'followUp': ?(followUp == null ? null : {'question': followUp}),
    if (flawed) 'questionFlawed': true,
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

  testWidgets('a question the grader calls flawed takes no negative, the '
      'student is told why, and the teacher sees the question — on a '
      'follow-up, the one that started the chain', (tester) async {
    final llm = ScriptedLlm([
      completeCodeReply(text: 'Toon het verschil.', code: _exercises[0]),
      // 1. Wrong, and the grader says the exercise never said how the
      //    values differ.
      _grade(
        'code_feedback',
        'wrong',
        'De opdracht zei niet hoe de waarden verschillen.',
        [_signal('negative')],
        flawed: true,
      ),
      completeCodeReply(text: 'Toon twee waarden.', code: _exercises[1]),
      // 2. Partial, with a positive and a follow-up …
      _grade('code_feedback', 'partial', 'Bijna: er ontbreekt een waarde.', [
        _signal('positive', strength: 'moderate'),
      ], followUp: _followUp),
      // … whose grader finds the exercise unclear.
      _grade(
        'socratic_feedback',
        'wrong',
        'Klopt: de opdracht was daar niet duidelijk over.',
        [_signal('negative')],
        flawed: true,
      ),
      completeCodeReply(text: 'Nog een.', code: _exercises[2]),
    ]);
    final harness = AppHarness(
      llm: llm,
      extraDocs: {
        // "Print" without its lesson, so the leerpad opens the editor.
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

    String editorText() =>
        tester.widget<CodeField>(find.byType(CodeField)).controller.text;

    Future<void> inEditor(String code) => pumpUntil(
      tester,
      () => editorText() == code,
      timeout: const Duration(seconds: 30),
      reason: 'the editor never showed "$code"',
    );

    Future<void> idle() => pumpUntil(
      tester,
      () => harness.container.read(tutorServiceProvider) == TutorState.idle,
      timeout: const Duration(seconds: 30),
      reason: 'the tutor never went idle',
    );

    List<Map<String, dynamic>> turns() =>
        harness.cosmos['turn_history'].docs.values.toList()..sort(
          (a, b) => (a['turnAt'] as String).compareTo(b['turnAt'] as String),
        );

    Future<void> waitForTurns(int n) => pumpUntil(
      tester,
      () => harness.cosmos['turn_history'].docs.length == n,
      timeout: const Duration(seconds: 30),
      reason: 'turn $n was never recorded',
    );

    Map<String, dynamic> flawedEvent(Map<String, dynamic> turn) =>
        (turn['signalEvents'] as List).cast<Map<String, dynamic>>().singleWhere(
          (e) => e['kind'] == 'questionFlawed',
        );

    /// The reasons `turn_content` gives for the signals of [turnId] that
    /// did not count.
    Future<List<String>> dropReasons(String turnId) async {
      await pumpUntil(
        tester,
        () => harness.cosmos['turn_content'].docs.containsKey(turnId),
        reason: 'the content of $turnId was never written',
      );
      return [
        for (final d
            in (harness.cosmos['turn_content'][turnId]!['droppedSignals']
                    as List? ??
                const []))
          (d as Map)['reason'] as String,
      ];
    }

    Map<String, dynamic>? beliefA() =>
        harness.cosmos['lo_beliefs'].docs['${kStudentUid}_s1_lo-a'];

    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadPage));
    await tester.tap(find.text('Continue'));
    await pumpUntilFound(tester, find.byType(PracticeView));

    // 1. The flawed exercise, handed in, graded wrong.
    await inEditor(_exercises[0]);
    await idle();
    await tester.tap(find.byTooltip('Send to tutor'));
    await waitForTurns(1);
    // The student sees why it does not count, under the grade.
    await pumpUntilFound(tester, find.text(_notice));
    final first = turns()[0];
    expect(first['questionFlawed'], isTrue);
    expect(first['overallQuality'], 'wrong');
    // The grader's negative is on the record, and was not applied.
    expect((first['loSignals'] as List).single['signal'], 'negative');
    expect(first['appliedSignals'], isEmpty);
    expect(beliefA(), isNull, reason: 'nothing was written on lo-a');
    expect(await dropReasons(first['id'] as String), ['questionFlawed']);
    // The teacher's event names the question.
    final firstEvent = flawedEvent(first);
    expect(firstEvent['severity'], 'audit');
    expect(firstEvent['details']['questionId'], first['questionId']);
    expect((firstEvent['details'] as Map).containsKey('followUp'), isFalse);
    // The grading call carried the directive; the question request not.
    expect(llm.sentInstructions[1], contains(_directive));
    expect(llm.sentInstructions[0], isNot(contains(_directive)));

    // 2. The next exercise, partial, with a follow-up.
    await inEditor(_exercises[1]);
    await idle();
    await tester.tap(find.byTooltip('Send to tutor'));
    await waitForTurns(2);
    await pumpUntilFound(
      tester,
      find.textContaining(_followUp, findRichText: true),
    );
    await idle();
    final own = turns()[1];
    expect(own['questionFlawed'], isNull);
    final alphaAfterOwn = (beliefA()!['alpha'] as num).toDouble();
    final betaAfterOwn = (beliefA()!['beta'] as num).toDouble();
    expect(alphaAfterOwn, greaterThan(1.0));

    // The student answers the follow-up in the chat; its grader finds the
    // exercise unclear.
    await pumpUntilFound(tester, _composer());
    await tester.tap(_composer());
    await tester.pump();
    await tester.enterText(_composer(), 'Dat stond niet in de opdracht.');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    await waitForTurns(3);
    final followUp = turns()[2];
    expect(followUp['isFollowUp'], isTrue);
    expect(followUp['questionFlawed'], isTrue);
    expect(
      (jsonDecode(llm.sentInputs[4]) as Map)['request_type'],
      'follow_up_answer',
    );
    expect(llm.sentInstructions[4], contains(_directive));
    // The follow-up's negative was dropped: lo-a holds what the question
    // that started the chain gave it.
    expect(followUp['appliedSignals'], isEmpty);
    expect((beliefA()!['beta'] as num).toDouble(), betaAfterOwn);
    expect(await dropReasons(followUp['id'] as String), ['questionFlawed']);
    // The event names that question — its turn and its bank id.
    final chainEvent = flawedEvent(followUp);
    expect(chainEvent['details']['followUp'], isTrue);
    expect(chainEvent['details']['chainStartId'], own['id']);
    expect(chainEvent['details']['questionId'], own['questionId']);
    // The student was told again, under the follow-up's grade: the chat
    // holds two notices now (the first may be scrolled out of view), and
    // the last one is on screen.
    int notices() => harness.container
        .read(chatServiceProvider)
        .controller
        .messages
        .where(
          (m) =>
              ChatNotice.fromJson(m.metadata?[ChatNotice.metadataKey])?.kind ==
              ChatNoticeKind.questionFlawed,
        )
        .length;
    await pumpUntil(
      tester,
      () => notices() == 2,
      reason: 'the second notice never came',
    );
    await pumpUntilFound(tester, find.text(_notice));

    await inEditor(_exercises[2]);
    expect(llm.remaining, 0);

    await harness.dispose(tester);
  });
}
