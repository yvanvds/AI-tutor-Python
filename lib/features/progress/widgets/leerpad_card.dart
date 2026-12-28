import 'package:ai_tutor_python/features/progress/widgets/leerpad_child_chip.dart';
import 'package:ai_tutor_python/features/progress/widgets/leerpad_objectives_panel.dart';
import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/progress/progress.dart';
import 'package:ai_tutor_python/services/student_state/mastery_stamps.dart';
import 'package:ai_tutor_python/services/translation/localized_text.dart';
import 'package:ai_tutor_python/theme/app_theme.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Single root goal card on the Leerpad. Active = tinted bg + accent border
/// + the child chips + "Verder" CTA. Completed = check badge, "voltooid"
/// caption, and the same child chips (#243). The chips wrap onto the next
/// line rather than scroll sideways, so every one is in view however narrow
/// the window (#252). Tapping a chip opens the list of its learning
/// objectives under the chips, each demonstrated or not yet. The root's
/// title and description are in the app language when there is a
/// translation, else in Dutch (#210).
///
/// The bars count the mastery stamp the grade reads ([stamps], #243): a
/// chip's bar is its share of non-optional LOs with the stamp, the root's
/// the average over its non-optional subgoals. While [stamps] is `null`
/// (loading, or unreadable) a bar falls back on the cached `progress`, as
/// does a subgoal without non-optional LOs.
///
/// A chip of a subgoal the student has been moved past, with learning
/// objectives, carries the button that picks it back up ([onPickUp], #280);
/// the one the oefeningen are on now ([pickedUpChildId]) says so instead.
///
/// In a class whose students choose their subgoal themselves (#400,
/// [onStart]) every root shows its chips: the active and the finished ones
/// at once, every other behind "Toon subdoelen", so the page stays as calm
/// as it was. A chip of a subgoal that is not finished then starts it.
class LeerpadCard extends ConsumerStatefulWidget {
  const LeerpadCard({
    super.key,
    required this.index,
    required this.root,
    required this.children,
    required this.progressById,
    required this.isActive,
    required this.onContinue,
    this.stamps,
    this.onPickUp,
    this.onStart,
    this.pickedUpChildId,
  });

  final int index;
  final Goal root;
  final List<Goal> children;
  final Map<String, Progress> progressById;
  final bool isActive;
  final VoidCallback onContinue;

  /// Picks a subgoal of this root back up (#280); `null`: no such buttons.
  final void Function(Goal child)? onPickUp;

  /// Makes a subgoal of this root the goal in progress (#400); `null`: the
  /// student does not choose, the app walks them through the traject.
  final void Function(Goal child)? onStart;

  /// The subgoal the student picked back up, while the oefeningen are on
  /// it (#280), or, with [onStart], the goal in progress (#400); `null`
  /// otherwise.
  final String? pickedUpChildId;

  /// The student's mastery stamps; `null` while they load or when they
  /// could not be read.
  final MasteryStamps? stamps;

  @override
  ConsumerState<LeerpadCard> createState() => _LeerpadCardState();
}

class _LeerpadCardState extends ConsumerState<LeerpadCard>
    with AutomaticKeepAliveClientMixin {
  /// The subgoal whose learning objectives are open under the chips.
  String? _openChildId;

  /// The student opened the chips of a root that does not show them by
  /// itself (#400).
  bool _expanded = false;

  /// An opened card stays open when it scrolls out of view.
  @override
  bool get wantKeepAlive => _expanded;

  void _toggleExpanded() {
    setState(() => _expanded = !_expanded);
    updateKeepAlive();
  }

  DemonstratedCount? _countOf(Goal child) {
    final count = widget.stamps?.countFor(child);
    return (count == null || count.total == 0) ? null : count;
  }

  double _barOf(Goal child) =>
      _countOf(child)?.fraction ??
      widget.progressById[child.id]?.progress ??
      0.0;

  void _toggle(String childId) =>
      setState(() => _openChildId = _openChildId == childId ? null : childId);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final root = widget.root;
    final children = widget.children;
    final progressById = widget.progressById;
    final isActive = widget.isActive;
    final shown = ref.watch(localizedGoalOf(root));
    final required = children.where((c) => !c.optional).toList();
    final progress = required.isEmpty
        ? 0.0
        : (required.map(_barOf).fold<double>(0, (a, b) => a + b) /
                  required.length)
              .clamp(0.0, 1.0);
    // Finished means every required subgoal was advanced past (#161); the
    // bar can sit below 100% when one of them advanced on a stuck LO.
    final completed =
        required.isNotEmpty &&
        required.every((c) => progressById[c.id]?.isAdvanced ?? false);
    final alwaysShown = isActive || completed;
    final canExpand =
        widget.onStart != null && !alwaysShown && children.isNotEmpty;
    final showChildren =
        (alwaysShown || (canExpand && _expanded)) && children.isNotEmpty;
    final open = showChildren
        ? children.where((c) => c.id == _openChildId).firstOrNull
        : null;

    final bg = isActive
        ? AppColors.accent.withValues(alpha: 0.06)
        : AppColors.ink1;
    final border = isActive
        ? AppColors.accent.withValues(alpha: 0.5)
        : AppColors.ink2;

    return AnimatedContainer(
      duration: AppDurations.modeFade,
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(AppRadius.cardLarge),
      ),
      padding: const EdgeInsets.all(AppSpacing.lgPlus),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardHeader(
            index: widget.index,
            title: shown.title,
            description: shown.description,
            isActive: isActive,
            completed: completed,
          ),
          const SizedBox(height: AppSpacing.m),
          _ProgressRow(value: progress, completed: completed),
          if (canExpand) ...[
            const SizedBox(height: AppSpacing.s),
            Align(
              alignment: Alignment.centerLeft,
              child: _SubgoalsToggle(
                key: ValueKey('leerpad-subgoals-${root.id}'),
                expanded: _expanded,
                onPressed: _toggleExpanded,
              ),
            ),
          ],
          if (showChildren) ...[
            SizedBox(height: canExpand ? AppSpacing.s : AppSpacing.lg),
            _ChildrenRow(
              children: children,
              progressById: progressById,
              barOf: _barOf,
              countOf: _countOf,
              openChildId: open?.id,
              onTap: _toggle,
              onPickUp: widget.onPickUp,
              onStart: widget.onStart,
              pickedUpChildId: widget.pickedUpChildId,
            ),
            AnimatedSize(
              duration: AppDurations.modeFade,
              curve: AppCurves.layout,
              alignment: Alignment.topCenter,
              child: open == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.m),
                      child: LeerpadObjectivesPanel(
                        key: ValueKey(open.id),
                        subgoal: open,
                        stamps: widget.stamps,
                      ),
                    ),
            ),
          ],
          if (isActive) ...[
            const SizedBox(height: AppSpacing.lg),
            Align(
              alignment: Alignment.centerRight,
              child: _VerderButton(onTap: widget.onContinue),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Toon subdoelen" / "Verberg subdoelen" on the card of a root goal that
/// does not show its chips by itself (#400).
class _SubgoalsToggle extends StatelessWidget {
  const _SubgoalsToggle({
    super.key,
    required this.expanded,
    required this.onPressed,
  });

  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 16),
      label: Text(
        expanded
            ? l.leerpad_card_button_hideSubgoals
            : l.leerpad_card_button_showSubgoals,
      ),
      style: TextButton.styleFrom(
        foregroundColor: AppColors.fgMute,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      ),
    );
  }
}

class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.index,
    required this.title,
    required this.description,
    required this.isActive,
    required this.completed,
  });

  final int index;
  final String title;
  final String? description;
  final bool isActive;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _IndexBadge(index: index, isActive: isActive, completed: completed),
        const SizedBox(width: AppSpacing.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.fg,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
              if (description != null && description!.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  description!,
                  style: TextStyle(
                    color: AppColors.fgMute,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _IndexBadge extends StatelessWidget {
  const _IndexBadge({
    required this.index,
    required this.isActive,
    required this.completed,
  });

  final int index;
  final bool isActive;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final Widget child;

    if (completed) {
      bg = AppColors.accent2;
      fg = AppColors.ink0;
      child = Icon(Icons.check, size: 16, color: AppColors.ink0);
    } else if (isActive) {
      bg = AppColors.accent;
      fg = AppColors.ink0;
      child = Text(
        '$index',
        style: AppMono.tnum(
          size: 13,
          weight: FontWeight.w700,
          color: AppColors.ink0,
        ),
      );
    } else {
      bg = AppColors.ink2;
      fg = AppColors.fgMute;
      child = Text(
        '$index',
        style: AppMono.tnum(size: 13, weight: FontWeight.w600, color: fg),
      );
    }

    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: child,
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({required this.value, required this.completed});
  final double value;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    final color = completed ? AppColors.accent2 : AppColors.accent;
    final label = completed
        ? AppLocalizations.of(context).leerpad_card_completed
        : '${(value * 100).round()}%';

    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: SizedBox(
              height: 6,
              child: Stack(
                children: [
                  Container(color: AppColors.ink2),
                  AnimatedFractionallySizedBox(
                    duration: AppDurations.progressFill,
                    curve: AppCurves.layout,
                    alignment: Alignment.centerLeft,
                    widthFactor: value,
                    child: Container(color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.m),
        SizedBox(
          width: 70,
          child: Text(
            label,
            textAlign: TextAlign.right,
            style: AppMono.tnum(
              size: 12,
              weight: FontWeight.w500,
              color: completed ? AppColors.accent2 : AppColors.fgMute,
            ),
          ),
        ),
      ],
    );
  }
}

class _ChildrenRow extends StatelessWidget {
  const _ChildrenRow({
    required this.children,
    required this.progressById,
    required this.barOf,
    required this.countOf,
    required this.openChildId,
    required this.onTap,
    required this.onPickUp,
    required this.onStart,
    required this.pickedUpChildId,
  });

  final List<Goal> children;
  final Map<String, Progress> progressById;
  final double Function(Goal) barOf;
  final DemonstratedCount? Function(Goal) countOf;
  final String? openChildId;
  final void Function(String childId) onTap;
  final void Function(Goal child)? onPickUp;
  final void Function(Goal child)? onStart;
  final String? pickedUpChildId;

  /// "Terug oppakken" (#280): a subgoal the student was moved past — the
  /// goal in progress and the ones after it are what "Verder" is for — and
  /// one with something to ask.
  bool _canPickUp(Goal child) =>
      onPickUp != null &&
      child.objectives.isNotEmpty &&
      (progressById[child.id]?.isAdvanced ?? false);

  /// "Hier starten" (#400): a subgoal that is not finished, with something
  /// to ask. A finished one is picked back up instead.
  bool _canStart(Goal child) =>
      onStart != null &&
      child.objectives.isNotEmpty &&
      !(progressById[child.id]?.isAdvanced ?? false);

  // A wrap, not a sideways scroll (#252): Flutter does not drag a
  // scroll view with the mouse, and shows no bar, so tiles past the edge
  // were out of reach for a student without a touchpad.
  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.s,
      runSpacing: AppSpacing.s,
      children: [
        for (final c in children)
          LeerpadChildChip(
            goal: c,
            progress: barOf(c),
            completed: progressById[c.id]?.isAdvanced ?? false,
            demonstrated: countOf(c),
            selected: c.id == openChildId,
            onTap: c.objectives.isEmpty ? null : () => onTap(c.id),
            onPickUp: _canPickUp(c) ? () => onPickUp!(c) : null,
            onStart: _canStart(c) ? () => onStart!(c) : null,
            pickedUp: c.id == pickedUpChildId,
          ),
      ],
    );
  }
}

class _VerderButton extends StatefulWidget {
  const _VerderButton({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_VerderButton> createState() => _VerderButtonState();
}

class _VerderButtonState extends State<_VerderButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: AppDurations.hover,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.s,
          ),
          decoration: BoxDecoration(
            color: _hovering
                ? Color.alphaBlend(
                    Colors.white.withValues(alpha: 0.06),
                    AppColors.accent,
                  )
                : AppColors.accent,
            borderRadius: BorderRadius.circular(AppRadius.inputLarge),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppLocalizations.of(context).leerpad_card_button_continue,
                style: TextStyle(
                  color: AppColors.ink0,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.arrow_forward, size: 14, color: AppColors.ink0),
            ],
          ),
        ),
      ),
    );
  }
}
