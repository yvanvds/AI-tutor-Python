import 'package:ai_tutor_python/theme/app_theme.dart';
import 'package:ai_tutor_python/theme/code_theme.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:ai_tutor_python/widgets/paste_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

/// Markdown renderer for tutor-authored copy: chat bubbles, MCQ prompt and
/// MCQ feedback — and, since #137, the release notes on the "What's new"
/// card. Plain prose stays visually identical to the previous
/// `Text`/`SelectableText` rendering — `**bold**`, `*italic*`, lists,
/// links, inline `` `code` `` and fenced code blocks add structure when the
/// model uses them.
///
/// Surfaces that should NOT use this widget:
/// - MCQ option labels (short, code-y, letter badge handles emphasis; an
///   option that is a sentence draws its code spans with [TutorInlineCode],
///   #254)
/// - System pills / chips (single short word)
/// - Streaming chat bubbles (already use `instantMarkdown` from
///   `flyer_chat_text_stream_message`)
///
/// Emphasis follows CommonMark's rule that a delimiter followed by a space
/// does not open (#371): a Python formula in prose, `E = m * v ** 2 / 2`,
/// keeps every asterisk instead of turning ` v *` into italics.
class TutorMarkdown extends StatelessWidget {
  const TutorMarkdown(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  /// gpt_markdown's own inline components, in its order, with bold, italic
  /// and strikethrough swapped for the versions below (#371).
  static final List<MarkdownComponent> _inlineComponents = [
    for (final component in MarkdownComponent.inlineComponents)
      switch (component) {
        BoldMd() => _BoldMd(),
        ItalicMd() => _ItalicMd(),
        StrikeMd() => _StrikeMd(),
        _ => component,
      },
  ];

  /// A getter, not a cached field: `AppColors.fg` follows the active palette
  /// (#32) and a value captured once would keep the other theme's ink.
  static TextStyle get _defaultStyle =>
      TextStyle(color: AppColors.fg, fontSize: 14, height: 1.55);

  @override
  Widget build(BuildContext context) {
    final base = style ?? _defaultStyle;
    // A copy of it is a copy made in the app, to paste in the answer (#334).
    return InAppSelectionArea(
      child: GptMarkdown(
        text,
        style: base,
        inlineComponents: _inlineComponents,
        highlightBuilder: (context, span, _) =>
            TutorInlineCode(span, fontSize: base.fontSize ?? 14),
        codeBuilder: (context, language, code, closed) =>
            _CodeBlock(code: code, language: language),
      ),
    );
  }
}

/// Inline `` `code` `` as tutor copy shows it: monospace on a small chip.
/// [TutorMarkdown] draws a code span with it, and so does a quiz option
/// that is a sentence with code in it (#254), so the two look the same.
class TutorInlineCode extends StatelessWidget {
  const TutorInlineCode(this.text, {super.key, this.fontSize = 14, this.color});

  final String text;

  /// The size of the text around the code, which is drawn half a point
  /// smaller.
  final double fontSize;

  /// The colour of the code; the palette's foreground when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: AppColors.ink2,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: AppMono.code(size: fontSize - 0.5, color: color),
      ),
    );
  }
}

// gpt_markdown's emphasis patterns (1.1.4; #371 found them unchanged in
// 1.4.1) test the opening delimiter with `(?<!\s)` — a lookbehind, so it
// looks at the delimiter itself and always passes. In `m * v ** 2` the `*`
// after `m` then opened an italic span that closed on the second `*` of
// `**`, and two asterisks of the formula vanished (#371). These check the
// opener with a lookahead, as CommonMark does: a delimiter followed by a
// space does not open. Apart from that, and the italic rule below, each
// pattern, its flags and the span it builds are gpt_markdown's own.

/// `**bold**`.
class _BoldMd extends BoldMd {
  @override
  RegExp get exp => RegExp(r"(?<!\*)\*\*(?!\s)(.+?)(?<!\s)\*\*(?!\*)");
}

/// `*italic*`. A single `*` that touches another `*` belongs to a `**` run
/// and never opens or closes italics on its own: in `a ** 2 + b ** 2` the
/// first `*` of one power would otherwise open on the second `*` of the next.
class _ItalicMd extends ItalicMd {
  @override
  RegExp get exp =>
      RegExp(r"(?:(?<!\*)\*(?![\s*])(.+?)(?<![\s*])\*(?!\*))", dotAll: true);
}

/// `~~strikethrough~~`.
class _StrikeMd extends StrikeMd {
  @override
  RegExp get exp => RegExp(r"(?<!\*)\~\~(?!\s)(.+?)(?<!\s)\~\~(?!\*)");
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.code, required this.language});
  final String code;
  final String language;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.s),
      padding: const EdgeInsets.all(AppSpacing.m),
      decoration: BoxDecoration(
        color: AppColors.ink0,
        border: Border.all(color: AppColors.ink2),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: HighlightView(
        code,
        language: language.isEmpty ? 'python' : language,
        theme: tutorCodeTheme,
        textStyle: AppMono.code(size: 13),
      ),
    );
  }
}
