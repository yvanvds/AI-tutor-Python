// End-to-end (#371): a Python formula in the tutor's text lost asterisks.
// Exercise #a36519 wrote `**E = m * v ** 2 / 2**`, and the app showed
// `E = m  v * 2 / 2`: gpt_markdown let the `*` after `m` open italics,
// closed them on the second `*` of `**`, and an answer that followed the
// screen was graded wrong. Two prompts in the question bank broke the same
// way every time they were asked. `TutorMarkdown` now checks the opening
// delimiter, as CommonMark does.
//
// The real app renders the formulas where a student reads them: the text of
// a code exercise in a chat bubble, and a quiz prompt and its feedback
// (real navigation, real tutor flow, the replies through the connector's
// real envelope parsing). Only the model is scripted.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/formula_asterisks.dart -d windows

import 'dart:convert';

import 'package:ai_tutor_python/features/chat/widgets/tutor_bubble.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/session/modes/explain_view.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/features/session/modes/quiz_view.dart';
import 'package:ai_tutor_python/widgets/tutor_markdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';

/// Exercise #a36519: the formula in bold, without backticks.
const String _exercise =
    'Zet de formule **E = m * v ** 2 / 2** om in een functie.';
const String _exerciseOnScreen =
    'Zet de formule E = m * v ** 2 / 2 om in een functie.';
const String _formula = 'E = m * v ** 2 / 2';

/// The formulas of the two bank prompts, #931d7b and #938145.
const String _prompt =
    'Welke functie berekent kost(t) = 40 + 18 * t - 3 * t ** 2 voor een t?';
const String _feedback =
    'Juist. Voor E = 0.5 * m * v ** 2 werkt het op dezelfde manier.';
const String _picked = 'def kost(t): return 40 + 18 * t - 3 * t ** 2';
const String _other = 'def kost(t): return 40 + 18 * t - 3 * t * 2';

/// The [TutorMarkdown] that draws [text], under [within]. A fresh finder per
/// call: a reused instance caches elements a mode swap has since unmounted.
Finder _markdown(Finder within, String text) => find.descendant(
  of: within,
  matching: find.byWidgetPredicate((w) => w is TutorMarkdown && w.text == text),
);

/// The paragraph as the student reads it: the plain text of the outer
/// `RichText` the markdown draws.
String _onScreen(WidgetTester tester, Finder markdown) => tester
    .widgetList<RichText>(
      find.descendant(of: markdown, matching: find.byType(RichText)),
    )
    .first
    .text
    .toPlainText();

/// Every run of text under [markdown] with the style it is painted in: the
/// span tree's styles merged down to the leaf.
List<({String text, TextStyle style})> _runs(
  WidgetTester tester,
  Finder markdown,
) {
  final runs = <({String text, TextStyle style})>[];
  void walk(InlineSpan span, TextStyle inherited) {
    final style = inherited.merge(span.style);
    if (span is TextSpan) {
      final text = span.text;
      if (text != null && text.isNotEmpty) runs.add((text: text, style: style));
      for (final child in span.children ?? const <InlineSpan>[]) {
        walk(child, style);
      }
    }
  }

  for (final rich in tester.widgetList<RichText>(
    find.descendant(of: markdown, matching: find.byType(RichText)),
  )) {
    walk(rich.text, const TextStyle());
  }
  return runs;
}

Iterable<String> _italicRuns(WidgetTester tester, Finder markdown) => _runs(
  tester,
  markdown,
).where((r) => r.style.fontStyle == FontStyle.italic).map((r) => r.text);

Future<void> _toPractice(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Learning path'));
  await pumpUntilFound(tester, find.byType(LeerpadPage));
  await tester.tap(find.text('Continue'));
  await pumpUntilFound(tester, find.byType(ExplainView));
  await tester.tap(find.text('Try it yourself'));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a code exercise keeps every asterisk of its formula in the '
      'chat', (tester) async {
    final harness = AppHarness(
      llm: ScriptedLlm([
        completeCodeReply(
          text: _exercise,
          code: 'def energie(m, v):\n    return ___',
        ),
      ]),
    );
    await harness.boot(tester);

    await _toPractice(tester);
    await pumpUntilFound(tester, find.byType(PracticeView));
    final bubble = _markdown(find.byType(TutorBubble), _exercise);
    await pumpUntilFound(tester, bubble);

    expect(_onScreen(tester, bubble), _exerciseOnScreen);
    expect(_italicRuns(tester, bubble), isEmpty);
    final formula = _runs(
      tester,
      bubble,
    ).singleWhere((r) => r.text == _formula, orElse: () => fail(_formula));
    expect(
      formula.style.fontWeight,
      FontWeight.bold,
      reason: 'the formula was written in bold',
    );

    await harness.dispose(tester);
  });

  testWidgets('a quiz prompt and its feedback keep every asterisk of their '
      'formulas', (tester) async {
    final harness = AppHarness(
      llm: ScriptedLlm([
        llmEnvelope(
          text: _prompt,
          meta: jsonEncode({
            'type': 'multiple_choice',
            'prompt': _prompt,
            'code': '',
            'options': [
              {'option': _picked},
              {'option': _other},
            ],
          }),
        ),
        llmEnvelope(
          text: _feedback,
          meta: jsonEncode({
            'type': 'mcq_feedback',
            'overallQuality': 'correct',
            'loSignals': <Object>[],
          }),
        ),
      ]),
    );
    await harness.boot(tester);

    await _toPractice(tester);
    await pumpUntilFound(tester, find.byType(QuizView));
    final prompt = _markdown(find.byType(QuizView), _prompt);
    await pumpUntilFound(tester, prompt);

    expect(_onScreen(tester, prompt), _prompt);
    expect(_italicRuns(tester, prompt), isEmpty);

    await pumpUntilFound(tester, find.text(_picked));
    await tester.tap(find.text(_picked));
    final feedback = _markdown(find.byType(QuizView), _feedback);
    await pumpUntilFound(tester, feedback);

    expect(_onScreen(tester, feedback), _feedback);
    expect(_italicRuns(tester, feedback), isEmpty);

    await harness.dispose(tester);
  });
}
