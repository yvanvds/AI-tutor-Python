// Teacher-only "Trajecten" page (#356): where the teacher puts root goals
// together into trajecten (#355, `lib/services/traject/traject.dart`).
//
// Left: the trajecten, each with its number of root goals and of classes
// that follow it. Right: the selected traject — rename, remove, the classes
// that follow it, and its root goals in order: drag to reorder, add one from
// every root goal the school has, take one out. A root goal that is in
// other trajecten too says which: it is one goal, so a change to it — its
// subgoals, lessons, questions — applies in every traject that holds it.
//
// The default traject can be changed but not removed: every class without a
// traject of its own and every student without a class follow it. Another
// traject can only go while no class follows it; a class is given its
// traject on the Classes page.
//
// A school without `config/trajecten` sees its default traject with every
// root goal in `order` — what its students follow — and the first change
// stores it (`TrajectenService._update`).
//
// Every change is written at once, through `TrajectenService`; the list
// comes from `trajectenServiceProvider`, which publishes a write as soon as
// it is made.

import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/classes/classes_service.dart';
import 'package:ai_tutor_python/services/classes/school_class.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/traject/trajecten_service.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TrajectenPage extends ConsumerStatefulWidget {
  const TrajectenPage({super.key});

  @override
  ConsumerState<TrajectenPage> createState() => _TrajectenPageState();
}

class _TrajectenPageState extends ConsumerState<TrajectenPage> {
  late final Stream<List<Goal>> _rootsStream;

  /// Id of the traject open on the right; `null` when none is.
  String? _selected;

  /// A write is in flight: the controls that start another wait for it.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _rootsStream = ref.read(goalsServiceProvider).streamRoots!;
  }

  TrajectenService get _service => ref.read(trajectenServiceProvider.notifier);

  /// Runs one write with the controls held, and says so when it fails.
  Future<void> _run(Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    final l = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(l.trajecten_actionFailed(e.toString()))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _add(TrajectList list) async {
    final l = AppLocalizations.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _TrajectNameDialog(
        title: l.trajecten_dialog_new_title,
        initial: '',
        clashWith: (name) => list.clashWith(name)?.name,
      ),
    );
    if (name == null || !mounted) return;
    await _run(() async {
      final traject = await _service.addTraject(name);
      if (mounted) setState(() => _selected = traject.id);
    });
  }

  Future<void> _rename(TrajectList list, Traject traject) async {
    final l = AppLocalizations.of(context);
    final to = await showDialog<String>(
      context: context,
      builder: (_) => _TrajectNameDialog(
        title: l.trajecten_dialog_rename_title,
        initial: traject.name,
        clashWith: (name) => list.clashWith(name, except: traject.id)?.name,
      ),
    );
    if (to == null || to == traject.name || !mounted) return;
    await _run(() => _service.renameTraject(traject.id, to));
  }

  Future<void> _remove(Traject traject) async {
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.trajecten_delete_dialog_title(traject.name)),
        content: Text(l.trajecten_delete_dialog_body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.trajecten_dialog_cancel),
          ),
          FilledButton(
            key: const Key('traject-delete-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.trajecten_delete_dialog_confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final service = _service;
    final classes = ref.read(classesServiceProvider.notifier);
    await _run(() async {
      // Checked again right before the remove: the list on screen can be a
      // poll behind, and a traject a class follows may not go.
      final now = await classes.getClasses();
      if (now.classes.any((c) => c.trajectId == traject.id)) {
        _say(l.trajecten_delete_hasClasses(traject.name));
        return;
      }
      await service.removeTraject(traject.id);
      if (mounted) setState(() => _selected = null);
    });
  }

  Future<void> _setRoots(Traject traject, List<String> ids) =>
      _run(() => _service.setRootGoalIds(traject.id, ids));

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final stored = ref.watch(trajectenServiceProvider);
    final classes = ref.watch(classesServiceProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxxl,
        AppSpacing.xxl,
        AppSpacing.xxxl,
        AppSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.trajecten_page_title,
            style: TextStyle(
              color: AppColors.fg,
              fontSize: 30,
              fontWeight: FontWeight.w700,
              height: 1.15,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l.trajecten_page_subtitle,
            style: TextStyle(
              color: AppColors.fgFaint,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Expanded(
            // The roots stream is single-subscription (`pollingStream`), so
            // its builder sits outside every conditional branch.
            child: StreamBuilder<List<Goal>>(
              stream: _rootsStream,
              builder: (context, snap) {
                final roots = snap.data;
                if (stored == null || roots == null) {
                  return const Align(
                    alignment: Alignment.topCenter,
                    child: LinearProgressIndicator(minHeight: 2),
                  );
                }
                // Without the doc: the default traject with every root goal
                // in `order`, as the students follow it.
                final list = stored.orDefault([for (final r in roots) r.id]);
                final selected = _selected == null
                    ? null
                    : list.byId(_selected!);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 300,
                      child: _buildList(l, list, classes, roots),
                    ),
                    const VerticalDivider(width: 24),
                    Expanded(
                      child: selected == null
                          ? Center(
                              child: Text(
                                l.trajecten_placeholder,
                                style: TextStyle(color: AppColors.fgFaint),
                              ),
                            )
                          : _buildEditor(l, list, selected, classes, roots),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// The classes that follow [traject]: those that name it, and for the
  /// default traject also those that name none or one that is not there.
  /// `null` while the class list loads.
  static List<SchoolClass>? _followers(
    TrajectList list,
    ClassList? classes,
    Traject traject,
  ) => classes == null
      ? null
      : [
          for (final c in classes.classes)
            if (list.followedIdOf(c.trajectId) == traject.id) c,
        ];

  Widget _buildList(
    AppLocalizations l,
    TrajectList list,
    ClassList? classes,
    List<Goal> roots,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const Key('trajecten-new'),
          onPressed: _busy ? null : () => _add(list),
          icon: const Icon(Icons.add),
          label: Text(l.trajecten_button_new),
        ),
        const SizedBox(height: AppSpacing.m),
        Expanded(
          child: ListView(
            children: [
              for (final t in list.trajecten)
                ListTile(
                  key: Key('traject-row-${t.id}'),
                  selected: t.id == _selected,
                  title: Text(t.name),
                  subtitle: Text(
                    [
                      l.trajecten_goalCount(t.rootsIn(roots).length),
                      if (_followers(list, classes, t) case final followers?)
                        l.trajecten_classCount(followers.length),
                      if (t.id == list.defaultTrajectId)
                        l.trajecten_default_badge,
                    ].join(' · '),
                  ),
                  onTap: () => setState(() => _selected = t.id),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEditor(
    AppLocalizations l,
    TrajectList list,
    Traject traject,
    ClassList? classes,
    List<Goal> roots,
  ) {
    final isDefault = traject.id == list.defaultTrajectId;
    final followers = _followers(list, classes, traject);
    // Unknown until the classes are in: then nothing may be removed yet.
    final mayRemove = !isDefault && followers != null && followers.isEmpty;
    final goals = traject.rootsIn(roots);
    final inTraject = {for (final g in goals) g.id};
    final candidates = [
      for (final r in roots)
        if (!inTraject.contains(r.id)) r,
    ];
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final hintStyle = TextStyle(color: AppColors.fgFaint, fontSize: 12);

    return Column(
      key: const Key('traject-editor'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                traject.name,
                key: const Key('traject-editor-name'),
                style: TextStyle(
                  color: AppColors.fg,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              key: const Key('traject-rename'),
              tooltip: l.trajecten_rename_tooltip,
              icon: const Icon(Icons.edit_outlined),
              onPressed: _busy ? null : () => _rename(list, traject),
            ),
            // A disabled button shows no tooltip of its own, so the reason
            // it is disabled sits on a Tooltip around it.
            Tooltip(
              message: isDefault
                  ? l.trajecten_delete_blocked_default
                  : mayRemove
                  ? l.trajecten_delete_tooltip
                  : l.trajecten_delete_blocked_classes,
              child: IconButton(
                key: const Key('traject-delete'),
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy || !mayRemove ? null : () => _remove(traject),
              ),
            ),
          ],
        ),
        if (isDefault)
          Text(
            l.trajecten_default_note,
            key: const Key('traject-default-note'),
            style: TextStyle(color: AppColors.fgMute, fontSize: 13),
          ),
        const SizedBox(height: AppSpacing.lg),
        Text(l.trajecten_classes_header, style: labelStyle),
        const SizedBox(height: AppSpacing.s),
        if (followers != null && followers.isEmpty)
          Text(l.trajecten_classes_none, style: hintStyle)
        else if (followers != null)
          Wrap(
            key: const Key('traject-classes'),
            spacing: AppSpacing.s,
            runSpacing: AppSpacing.xs,
            children: [
              for (final c in followers)
                Chip(
                  key: Key('traject-class-${c.name}'),
                  label: Text(c.name),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(child: Text(l.trajecten_goals_header, style: labelStyle)),
            _AddGoalButton(
              candidates: candidates,
              enabled: !_busy,
              onAdd: (goal) =>
                  _run(() => _service.appendRootGoal(traject.id, goal.id)),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(l.trajecten_goals_hint, style: hintStyle),
        const SizedBox(height: AppSpacing.s),
        Expanded(
          child: goals.isEmpty
              ? Text(l.trajecten_goals_empty, style: hintStyle)
              : ReorderableListView.builder(
                  key: const Key('traject-goals'),
                  buildDefaultDragHandles: false,
                  itemCount: goals.length,
                  onReorderItem: (from, to) {
                    // `to` is already adjusted for the item taken out.
                    final ids = [for (final g in goals) g.id];
                    final moved = ids.removeAt(from);
                    ids.insert(to, moved);
                    _setRoots(traject, ids);
                  },
                  itemBuilder: (context, i) {
                    final goal = goals[i];
                    final alsoIn = [
                      for (final t in list.trajecten)
                        if (t.id != traject.id && t.contains(goal.id)) t.name,
                    ];
                    return ListTile(
                      key: ValueKey('traject-goal-${goal.id}'),
                      dense: true,
                      leading: ReorderableDragStartListener(
                        index: i,
                        enabled: !_busy,
                        child: const MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                      title: Text(goal.title),
                      subtitle: alsoIn.isEmpty
                          ? null
                          : Text(
                              l.trajecten_goal_alsoIn(alsoIn.join(', ')),
                              key: Key('traject-goal-alsoIn-${goal.id}'),
                            ),
                      trailing: IconButton(
                        key: Key('traject-goal-remove-${goal.id}'),
                        tooltip: l.trajecten_goal_remove_tooltip,
                        icon: const Icon(Icons.close),
                        onPressed: _busy
                            ? null
                            : () => _setRoots(traject, [
                                for (final g in goals)
                                  if (g.id != goal.id) g.id,
                              ]),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// "Add root goal": a menu of the root goals that are not in the traject,
/// by `order`.
class _AddGoalButton extends StatelessWidget {
  const _AddGoalButton({
    required this.candidates,
    required this.enabled,
    required this.onAdd,
  });

  final List<Goal> candidates;
  final bool enabled;
  final ValueChanged<Goal> onAdd;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final byId = {for (final g in candidates) g.id: g};
    return PopupMenuButton<String>(
      key: const Key('traject-add-goal'),
      enabled: enabled && candidates.isNotEmpty,
      tooltip: candidates.isEmpty
          ? l.trajecten_add_goal_none
          : l.trajecten_add_goal,
      onSelected: (id) => onAdd(byId[id]!),
      itemBuilder: (_) => [
        for (final g in candidates)
          PopupMenuItem(
            key: Key('traject-add-goal-${g.id}'),
            value: g.id,
            child: Text(g.title),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.add,
              size: 18,
              color: enabled && candidates.isNotEmpty
                  ? AppColors.accent
                  : AppColors.fgFaint,
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              l.trajecten_add_goal,
              style: TextStyle(
                color: enabled && candidates.isNotEmpty
                    ? AppColors.accent
                    : AppColors.fgFaint,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a traject name: a new traject, or a new name for one. Pops the
/// trimmed name, or nothing when cancelled. Owns its text controller so it
/// is disposed with the dialog, not mid-animation.
class _TrajectNameDialog extends StatefulWidget {
  const _TrajectNameDialog({
    required this.title,
    required this.initial,
    required this.clashWith,
  });

  final String title;
  final String initial;

  /// The name of the traject [name] would clash with, up to case; `null`
  /// when it is free.
  final String? Function(String name) clashWith;

  @override
  State<_TrajectNameDialog> createState() => _TrajectNameDialogState();
}

class _TrajectNameDialogState extends State<_TrajectNameDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial,
  );
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final l = AppLocalizations.of(context);
    final name = _ctrl.text.trim();
    final clash = name.isEmpty ? null : widget.clashWith(name);
    final error = name.isEmpty
        ? l.trajecten_validation_empty
        : clash != null
        ? l.trajecten_validation_taken(clash)
        : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 320,
        child: TextField(
          key: const Key('traject-name-input'),
          controller: _ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: l.trajecten_dialog_name_label,
            errorText: _error,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.trajecten_dialog_cancel),
        ),
        FilledButton(
          key: const Key('traject-name-save'),
          onPressed: _save,
          child: Text(l.trajecten_dialog_save),
        ),
      ],
    );
  }
}
