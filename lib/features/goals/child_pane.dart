import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/widgets/undo_snackbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../widgets/add_input.dart';
import 'child_row.dart';

class ChildPane extends ConsumerWidget {
  const ChildPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedRootId = ref.watch(
      goalSelectionProvider.select((s) => s.editorSelectedRoot?.id),
    );

    if (selectedRootId == null) {
      return Center(
        child: Text(
          AppLocalizations.of(context).goals_childPane_empty_pickRoot,
        ),
      );
    }

    return _ChildList(rootId: selectedRootId);
  }
}

/// The subgoals of the root [rootId], polled from the state: made once, and
/// again only for another root (#386). A rebuild — a click on a subgoal,
/// which changes the goal selection — no longer starts a new poll, whose
/// first fetch is a full one.
class _ChildList extends ConsumerStatefulWidget {
  const _ChildList({required this.rootId});

  final String rootId;

  @override
  ConsumerState<_ChildList> createState() => _ChildListState();
}

class _ChildListState extends ConsumerState<_ChildList> {
  late Stream<List<Goal>> _children = _poll(widget.rootId);

  Stream<List<Goal>> _poll(String rootId) =>
      ref.read(goalsServiceProvider).streamChildren(rootId);

  @override
  void didUpdateWidget(covariant _ChildList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rootId != widget.rootId) _children = _poll(widget.rootId);
  }

  @override
  Widget build(BuildContext context) {
    final selectedRootId = widget.rootId;
    final l = AppLocalizations.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: AddInput(
            hint: l.goals_childPane_addHint,
            onSubmit: (t) =>
                ref.read(goalsServiceProvider).createChild(selectedRootId, t),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Goal>>(
            stream: _children,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              } else if (snapshot.hasError) {
                return Center(
                  child: Text(l.goals_pane_error(snapshot.error.toString())),
                );
              } else if (snapshot.hasData) {
                final children = snapshot.data!;
                if (children.isEmpty) {
                  return Center(child: Text(l.goals_childPane_empty_addOne));
                }
                return ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  // onReorderItem already delivers newIndex adjusted for the
                  // removed item, so no manual index correction here.
                  onReorderItem: (oldIndex, newIndex) async {
                    final before = [...children];
                    final list = [...children];
                    final item = list.removeAt(oldIndex);
                    list.insert(newIndex, item);
                    final messenger = ScaffoldMessenger.of(context);
                    final svc = ref.read(goalsServiceProvider);
                    await svc.applyOrder(
                      selectedRootId,
                      list.map((g) => g.id).toList(),
                    );
                    showUndoSnackBar(
                      messenger,
                      message: l.goals_pane_reordered(item.title),
                      undoLabel: l.common_undo,
                      onUndo: () async => svc.applyOrder(
                        selectedRootId,
                        before.map((g) => g.id).toList(),
                      ),
                    );
                  },
                  itemCount: children.length,
                  itemBuilder: (_, i) {
                    final c = children[i];
                    return ChildRow(
                      key: ValueKey('child_${c.id}'),
                      goal: c,
                      selectedRootId: selectedRootId,
                      index: i,
                    );
                  },
                );
              } else {
                return Center(child: Text(l.goals_pane_noData));
              }
            },
          ),
        ),
      ],
    );
  }
}
