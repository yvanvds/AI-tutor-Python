import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/traject/trajecten_service.dart';
import 'package:ai_tutor_python/services/traject/werktraject.dart';
import 'package:ai_tutor_python/widgets/add_input.dart';
import 'package:flutter/material.dart';
import 'package:ai_tutor_python/widgets/undo_snackbar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'root_row.dart';

/// The root goals of the werktraject (#356), in its order — or, for "Alle
/// doelen", every root goal by `order`. Reordering reorders the traject, or
/// the `order` of every root goal; a new root goal goes at the end of the
/// werktraject.
class RootPane extends ConsumerWidget {
  const RootPane({super.key, required this.rootsAsync});

  final Stream<List<Goal>> rootsAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedRoot = ref.watch(goalSelectionProvider).editorSelectedRoot;
    final werktraject = ref.watch(werktrajectProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: AddInput(
            hint: AppLocalizations.of(context).goals_rootPane_addHint,
            onSubmit: (t) => _create(ref, werktraject, t),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Goal>>(
            stream: rootsAsync,
            builder: (context, snapshot) => _buildRootsList(
              context,
              snapshot,
              selectedRoot,
              werktraject,
              ref,
            ),
          ),
        ),
      ],
    );
  }

  /// A new root goal, at the end of the werktraject when there is one.
  static Future<void> _create(
    WidgetRef ref,
    Werktraject werktraject,
    String title,
  ) async {
    final trajecten = ref.read(trajectenServiceProvider.notifier);
    final id = await ref.read(goalsServiceProvider).createRoot(title);
    final traject = werktraject.traject;
    if (traject != null) await trajecten.appendRootGoal(traject.id, id);
  }

  Widget _buildRootsList(
    BuildContext context,
    AsyncSnapshot<List<Goal>> snapshot,
    Goal? selectedRoot,
    Werktraject werktraject,
    WidgetRef ref,
  ) {
    final l = AppLocalizations.of(context);
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(child: Text(l.goals_pane_error(snapshot.error.toString())));
    }
    if (!snapshot.hasData) {
      return Center(child: Text(l.goals_pane_noData));
    }

    final roots = werktraject.roots(snapshot.data!);
    // With a werktraject the root open in the editor may not be in it, after
    // the teacher picked another: then the first of the traject opens.
    final outside =
        selectedRoot != null &&
        !werktraject.isAll &&
        !roots.any((r) => r.id == selectedRoot.id);
    if ((selectedRoot == null || outside) && roots.isNotEmpty) {
      Future.microtask(() {
        ref
            .read(goalSelectionProvider.notifier)
            .setEditorSelectedRoot(roots.first);
        ref
            .read(goalSelectionProvider.notifier)
            .setEditorSelectedGoal(roots.first);
      });
    }
    if (roots.isEmpty) {
      return Center(child: Text(l.goals_rootPane_empty_addOne));
    }

    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      onReorderItem: (oldIndex, newIndex) =>
          _onReorder(context, roots, werktraject, oldIndex, newIndex, ref),
      itemCount: roots.length,
      itemBuilder: (_, i) {
        final g = roots[i];
        return RootRow(
          key: ValueKey(g.id),
          goal: g,
          selected: g.id == selectedRoot?.id,
          index: i,
        );
      },
    );
  }

  Future<void> _onReorder(
    BuildContext context,
    List<Goal> roots,
    Werktraject werktraject,
    int oldIndex,
    int newIndex,
    WidgetRef ref,
  ) async {
    // onReorderItem already delivers newIndex adjusted for the removed item,
    // so no manual index correction here.
    final before = [for (final g in roots) g.id];
    final list = [...roots];
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    final after = [for (final g in list) g.id];
    final messenger = ScaffoldMessenger.of(context);
    final l = AppLocalizations.of(context);
    // With a werktraject the order is the traject's; "Alle doelen" orders
    // every root goal by `order`, the path of a school without trajecten.
    final traject = werktraject.traject;
    final Future<void> Function(List<String> ids) write;
    if (traject == null) {
      final svc = ref.read(goalsServiceProvider);
      write = (ids) => svc.applyOrder(null, ids);
    } else {
      final trajecten = ref.read(trajectenServiceProvider.notifier);
      write = (ids) => trajecten.setRootGoalIds(traject.id, ids);
    }
    await write(after);

    showUndoSnackBar(
      messenger,
      message: l.goals_pane_reordered(item.title),
      undoLabel: l.common_undo,
      onUndo: () async => write(before),
    );
  }
}
