import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:ai_tutor_python/widgets/question_files_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The data files of the exercise in front of the student (#357), above the
/// editor: one chip per file, and a click on one opens what is in it below
/// the chips, so the student sees the data without writing code. Nothing
/// when the exercise has no files — most have none.
///
/// The code reads them by their name (`open("punten.csv")`): the run
/// happens in the exercise's folder, where they are written
/// (`DiskRunFolders`). The chips themselves are [QuestionFilesList], which
/// the teacher's Questions page shows too (#359).
class QuestionFilesPanel extends ConsumerWidget {
  const QuestionFilesPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(exerciseWorkspaceProvider);
    final files = workspace.files;
    if (files.isEmpty) return const SizedBox.shrink();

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
      // Keyed on the exercise: the next one starts with its files closed.
      child: QuestionFilesList(key: ValueKey(workspace.serial), files: files),
    );
  }
}
