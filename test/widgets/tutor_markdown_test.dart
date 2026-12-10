// #371: a Python formula in tutor text lost asterisks. gpt_markdown's
// emphasis patterns never checked that the opening delimiter is not
// followed by a space, so in `**E = m * v ** 2 / 2**` the `*` after `m`
// opened an italic span that closed on the second `*` of `**`: the screen
// read `E = m  v * 2 / 2`, and an answer that followed it was graded wrong.
// `TutorMarkdown` now hands gpt_markdown emphasis patterns that check the
// opener, as CommonMark does. This pins the formulas from the report and
// the emphasis that has to keep working. The formula on screen in the real
// app, in a chat bubble and a quiz prompt, is
// `integration_test/flows/formula_asterisks.dart`.

import 'package:ai_tutor_python/widgets/tutor_markdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _markdown = find.byType(TutorMarkdown);

Future<void> _show(WidgetTester tester, String text) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: TutorMarkdown(text))));

/// The paragraph as the student reads it: the plain text of the outer
/// `RichText` (rendered Markdown is `RichText`; a code chip is a widget of
/// its own inside it).
String _screen(WidgetTester tester) => tester
    .widgetList<RichText>(
      find.descendant(of: _markdown, matching: find.byType(RichText)),
    )
    .first
    .text
    .toPlainText();

/// Every run of text under the widget with the style it is painted in: the
/// span tree's styles merged down to the leaf.
List<({String text, TextStyle style})> _runs(WidgetTester tester) {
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
    find.descendant(of: _markdown, matching: find.byType(RichText)),
  )) {
    walk(rich.text, const TextStyle());
  }
  return runs;
}

bool _italic(TextStyle s) => s.fontStyle == FontStyle.italic;
bool _bold(TextStyle s) => s.fontWeight == FontWeight.bold;
bool _struck(TextStyle s) => s.decoration == TextDecoration.lineThrough;

/// [text] is on screen exactly as written, with no emphasis anywhere.
Future<void> _expectLiteral(WidgetTester tester, String text) async {
  await _show(tester, text);
  expect(_screen(tester), text);
  final runs = _runs(tester);
  expect(runs.where((r) => _italic(r.style)), isEmpty, reason: 'italics');
  expect(runs.where((r) => _bold(r.style)), isEmpty, reason: 'bold');
  expect(runs.where((r) => _struck(r.style)), isEmpty, reason: 'struck');
}

void main() {
  group('a Python formula in prose keeps its asterisks (#371)', () {
    testWidgets('the bold formula of exercise #a36519', (tester) async {
      await _show(
        tester,
        'Zet de formule **E = m * v ** 2 / 2** om in een functie.',
      );

      expect(
        _screen(tester),
        'Zet de formule E = m * v ** 2 / 2 om in een functie.',
      );
      final runs = _runs(tester);
      final formula = runs.singleWhere((r) => r.text == 'E = m * v ** 2 / 2');
      expect(_bold(formula.style), isTrue);
      expect(runs.where((r) => _italic(r.style)), isEmpty);
    });

    testWidgets('the formula of bank prompt #938145', (tester) async {
      await _expectLiteral(
        tester,
        'Schrijf een functie die E = 0.5 * m * v ** 2 berekent.',
      );
    });

    testWidgets('the formula of bank prompt #931d7b', (tester) async {
      await _expectLiteral(
        tester,
        'De kost is kost(t) = 40 + 18 * t - 3 * t ** 2 euro.',
      );
    });

    testWidgets('two powers in one formula', (tester) async {
      // The first `*` of one `**` must not open on the second of the next.
      await _expectLiteral(
        tester,
        'De schuine zijde is c = (a ** 2 + b ** 2) ** 0.5 lang.',
      );
    });

    testWidgets('a delimiter followed by a space opens nothing', (
      tester,
    ) async {
      await _expectLiteral(tester, '** niet vet**');
      await _expectLiteral(tester, '~~ niet doorstreept~~');
    });
  });

  group('emphasis still renders as before', () {
    testWidgets('bold, italic and strikethrough', (tester) async {
      await _show(tester, '**vet**, *cursief* en ~~weg~~.');

      expect(_screen(tester), 'vet, cursief en weg.');
      final runs = _runs(tester);
      expect(_bold(runs.singleWhere((r) => r.text == 'vet').style), isTrue);
      expect(
        _italic(runs.singleWhere((r) => r.text == 'cursief').style),
        isTrue,
      );
      expect(_struck(runs.singleWhere((r) => r.text == 'weg').style), isTrue);
    });

    testWidgets('bold and italic at once', (tester) async {
      await _show(tester, '***beide***');

      expect(_screen(tester), 'beide');
      final beide = _runs(tester).singleWhere((r) => r.text == 'beide');
      expect(_bold(beide.style), isTrue);
      expect(_italic(beide.style), isTrue);
    });

    testWidgets('italics inside bold, and bold inside italics', (tester) async {
      await _show(tester, '**vet met *cursief* erin**');
      expect(_screen(tester), 'vet met cursief erin');
      var inner = _runs(tester).singleWhere((r) => r.text == 'cursief');
      expect(_bold(inner.style), isTrue);
      expect(_italic(inner.style), isTrue);

      await _show(tester, '*cursief met **vet** erin*');
      expect(_screen(tester), 'cursief met vet erin');
      inner = _runs(tester).singleWhere((r) => r.text == 'vet');
      expect(_bold(inner.style), isTrue);
      expect(_italic(inner.style), isTrue);
    });

    testWidgets('a bold phrase with a code span inside', (tester) async {
      await _show(tester, 'Een **lus met `range` erin** telt.');

      expect(
        find.descendant(
          of: _markdown,
          matching: find.byWidgetPredicate(
            (w) => w is TutorInlineCode && w.text == 'range',
          ),
        ),
        findsOneWidget,
      );
      final runs = _runs(tester);
      expect(
        _bold(runs.singleWhere((r) => r.text == 'lus met ').style),
        isTrue,
      );
      expect(_bold(runs.singleWhere((r) => r.text == ' erin').style), isTrue);
      expect(_screen(tester), isNot(contains('**')));
      expect(_screen(tester), isNot(contains('`')));
    });
  });
}
