import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:ai_tutor_python/theme/app_theme.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The data files of the exercise in front of the student (#357), above the
/// editor: one chip per file, and a click on one opens what is in it below
/// the chips, so the student sees the data without writing code. Nothing
/// when the exercise has no files — most have none.
///
/// The code reads them by their name (`open("punten.csv")`): the run
/// happens in the exercise's folder, where they are written
/// (`DiskRunFolders`).
class QuestionFilesPanel extends ConsumerStatefulWidget {
  const QuestionFilesPanel({super.key});

  @override
  ConsumerState<QuestionFilesPanel> createState() => _QuestionFilesPanelState();
}

class _QuestionFilesPanelState extends ConsumerState<QuestionFilesPanel> {
  /// The file shown open, in the exercise [_openSerial]: a new exercise
  /// starts with all of them closed.
  String? _open;
  int? _openSerial;

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(exerciseWorkspaceProvider);
    final files = workspace.files;
    if (files.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final open = _openSerial == workspace.serial
        ? files.where((f) => f.name == _open).firstOrNull
        : null;

    return Container(
      key: const Key('question-files'),
      decoration: BoxDecoration(
        color: AppColors.ink1,
        border: Border(bottom: BorderSide(color: AppColors.ink2)),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.m,
        AppSpacing.xs,
        AppSpacing.m,
        AppSpacing.s,
      ),
      child: Column(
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
                    for (final file in files)
                      _FileChip(
                        file: file,
                        isOpen: identical(file, open),
                        onTap: () => setState(() {
                          final closing = identical(file, open);
                          _open = closing ? null : file.name;
                          _openSerial = workspace.serial;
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
      ),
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
