import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:ai_tutor_python/theme/app_theme.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';

/// A question's data files (#357): a label, one chip per file, and a click
/// on one opens what is in it below the chips; another click, or a click on
/// another file, closes it. All of them start closed.
///
/// Above the student's editor, in the strip of `QuestionFilesPanel`; on the
/// teacher's Questions page under a bank question's code (#359), so the
/// teacher sees the data the student gets with it. Every chip is keyed
/// `question-file-<name>`, the open text `question-file-content`.
class QuestionFilesList extends StatefulWidget {
  const QuestionFilesList({super.key, required this.files});

  final List<QuestionFile> files;

  @override
  State<QuestionFilesList> createState() => _QuestionFilesListState();
}

class _QuestionFilesListState extends State<QuestionFilesList> {
  /// The name of the file shown open, if any.
  String? _open;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final open = widget.files.where((f) => f.name == _open).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Icon(
                Icons.description_outlined,
                size: 14,
                color: AppColors.fgMute,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l.session_questionFiles_label,
                style: TextStyle(
                  color: AppColors.fgMute,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.s),
            Expanded(
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: [
                  for (final file in widget.files)
                    _FileChip(
                      file: file,
                      isOpen: file.name == open?.name,
                      onTap: () => setState(() {
                        _open = file.name == open?.name ? null : file.name;
                      }),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (open != null) ...[
          const SizedBox(height: AppSpacing.s),
          _FileContent(file: open),
        ],
      ],
    );
  }
}

class _FileChip extends StatelessWidget {
  const _FileChip({
    required this.file,
    required this.isOpen,
    required this.onTap,
  });

  final QuestionFile file;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Tooltip(
      message: isOpen
          ? l.session_questionFiles_tooltip_hide(file.name)
          : l.session_questionFiles_tooltip_show(file.name),
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: isOpen ? AppColors.ink3 : AppColors.ink2,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: InkWell(
          key: Key('question-file-${file.name}'),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 3, 10, 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isOpen ? Icons.expand_more_rounded : Icons.chevron_right,
                  size: 16,
                  color: AppColors.fgMute,
                ),
                const SizedBox(width: 2),
                Text(
                  file.name,
                  style: AppMono.code(color: AppColors.fg, size: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FileContent extends StatefulWidget {
  const _FileContent({required this.file});

  final QuestionFile file;

  @override
  State<_FileContent> createState() => _FileContentState();
}

class _FileContentState extends State<_FileContent> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('question-file-content'),
      constraints: const BoxConstraints(maxHeight: 160),
      decoration: BoxDecoration(
        color: AppColors.ink0,
        borderRadius: BorderRadius.circular(AppRadius.inputSmall),
        border: Border.all(color: AppColors.ink2),
      ),
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.s,
          ),
          child: Text(
            widget.file.content,
            style: AppMono.code(color: AppColors.fg, size: 12),
          ),
        ),
      ),
    );
  }
}
