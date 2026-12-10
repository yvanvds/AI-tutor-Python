import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'goal_form.dart';

class EditGoalPanel extends ConsumerWidget {
  const EditGoalPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editingId = ref.watch(
      goalSelectionProvider.select((s) => s.editorSelectedGoal?.id),
    );
    final isOpen = editingId != null;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      width: isOpen ? 420 : 0,
      decoration: BoxDecoration(
        border: isOpen
            ? Border(left: BorderSide(color: Theme.of(context).dividerColor))
            : null,
        color: Theme.of(context).colorScheme.surface,
      ),
      child: isOpen ? _EditedGoal(goalId: editingId) : const SizedBox.shrink(),
    );
  }
}

/// The goal [goalId] in the editor, polled from the state: made once, and
/// again only for another goal (#386). A rebuild — a click on the goal that
/// is already open, any other change of the goal selection — no longer
/// starts a new poll, whose first read is a full one.
class _EditedGoal extends ConsumerStatefulWidget {
  const _EditedGoal({required this.goalId});

  final String goalId;

  @override
  ConsumerState<_EditedGoal> createState() => _EditedGoalState();
}

class _EditedGoalState extends ConsumerState<_EditedGoal> {
  late Stream<Goal?> _goal = _poll(widget.goalId);

  Stream<Goal?> _poll(String id) =>
      ref.read(goalsServiceProvider).streamGoal(id);

  @override
  void didUpdateWidget(covariant _EditedGoal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.goalId != widget.goalId) _goal = _poll(widget.goalId);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Goal?>(
      stream: _goal,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final l = AppLocalizations.of(context);
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l.goals_editorPanel_loadError(snapshot.error.toString()),
              ),
            ),
          );
        }
        final goal = snapshot.data;
        if (goal == null) {
          return Center(child: Text(l.goals_editorPanel_noGoalSelected));
        }
        return GoalForm(goal: goal);
      },
    );
  }
}
