import 'package:ai_tutor_python/features/progress/widgets/leerpad_card.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/account/account_service.dart';
import 'package:ai_tutor_python/services/goal/curriculum_order.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/progress/progress.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:ai_tutor_python/services/progress/teacher_signals.dart';
import 'package:ai_tutor_python/services/student_state/mastery_stamps.dart';
import 'package:ai_tutor_python/services/traject/student_traject.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Student "Leerpad" — a vertical list of root goal cards, with the
/// currently-active root and every completed one showing their children.
/// Replaces the older `StudentProgressList` view for the student-facing path.
///
/// The cards are the root goals of the student's traject, in its order
/// (#355, `studentTrajectProvider`, read once per visit): the traject of
/// their class, else the default one — every root goal by `order` while the
/// school has no trajecten.
///
/// The bars and the "x van y aangetoond" under each subgoal count the
/// mastery stamps (`masteryStampsProvider`, #243), read once per visit; the
/// "finished" marks and the active root come from the `progress` docs.
///
/// A subgoal the student has been moved past can be picked back up from
/// its tile, to finish or to review it (#280): the oefeningen go to that
/// subgoal until the student goes back with "Verder", which stays on the
/// card of the goal in progress meanwhile.
///
/// In a class whose students choose their subgoal themselves (#400,
/// `studentFreeChoiceProvider`, read once per visit) every subgoal of the
/// traject that is not finished can be started from its tile, forward and
/// back. The choice is stored with the student and is the goal in progress
/// from then on (CONDUCTOR_POLICY §1.7).
///
/// The streams of the goals and the progress are made once per visit, not
/// per build (#386): the page rebuilds with every XP change, and a new
/// subscription of the goals starts with a full fetch — of every goal, which
/// since #381 is otherwise fetched only when one changed. The progress is
/// the student's one copy (#387, `ProgressService.watchAll`): not polled,
/// patched by the conductor's write, the same the shell's XP reads.
class LeerpadPage extends ConsumerStatefulWidget {
  const LeerpadPage({super.key});

  @override
  ConsumerState<LeerpadPage> createState() => _LeerpadPageState();
}

class _LeerpadPageState extends ConsumerState<LeerpadPage> {
  late final Stream<List<Goal>> _goals = ref
      .read(goalsServiceProvider)
      .streamAllGoals();
  late final Stream<List<Progress>> _progress = ref
      .read(progressServiceProvider)
      .watchAll();

  /// A choice is being stored: a second tap meanwhile does nothing.
  bool _starting = false;

  /// "Hier starten" on [child]'s tile (#400): the student's choice is
  /// stored first, for the walk of the session that starts then to find it
  /// — and of every later one, on any computer. When it cannot be stored
  /// nothing starts, and a snack bar says so.
  Future<void> _start(Goal child) async {
    if (_starting) return;
    _starting = true;
    // Handles first, as in `_LeerpadBody._continueRoot`.
    final account = ref.read(accountServiceProvider.notifier);
    final sel = ref.read(goalSelectionProvider.notifier);
    final open = _SessionOpener(ref);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = AppLocalizations.of(context).leerpad_choice_failed;
    try {
      await account.setChosenSubgoal(child.id);
    } catch (e) {
      debugPrint('Leerpad: chosen subgoal not stored: $e');
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
      return;
    } finally {
      _starting = false;
    }
    sel.setPreferredRoot(null);
    sel.setPreferredChild(null);
    await open(SessionStart.workOnGoal);
  }

  @override
  Widget build(BuildContext context) {
    final topic = ref.watch(profileProvider).topic;
    final trajectRead = ref.watch(studentTrajectProvider);
    // A traject that could not be read is no reason to keep the path from
    // the student (the reader already fell back on what it read last): the
    // one read before, else every root goal by `order`, as before #355.
    final traject = trajectRead.valueOrNull;
    final freeChoice =
        ref.watch(studentFreeChoiceProvider).valueOrNull ?? false;

    // Both builders stay mounted for the whole visit: a poll is listened to
    // once (#386).
    return Container(
      color: AppColors.ink0,
      child: StreamBuilder<List<Goal>>(
        stream: _goals,
        builder: (context, goalsSnap) => StreamBuilder<List<Progress>>(
          stream: _progress,
          builder: (context, progressSnap) {
            if (!trajectRead.hasValue && !trajectRead.hasError) {
              return const Center(child: CircularProgressIndicator());
            }
            if (goalsSnap.hasError) {
              return _Centered(AppLocalizations.of(context).progress_loadError);
            }
            if (!goalsSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final goals = goalsSnap.data!;
            if (trajectRoots(goals, traject).isEmpty) {
              return _Centered(AppLocalizations.of(context).progress_empty);
            }

            return _LeerpadBody(
              goals: goals,
              traject: traject,
              progress: progressSnap.data ?? const [],
              topic: topic,
              onStart: freeChoice ? _start : null,
            );
          },
        ),
      ),
    );
  }
}

class _LeerpadBody extends ConsumerWidget {
  const _LeerpadBody({
    required this.goals,
    required this.traject,
    required this.progress,
    required this.topic,
    required this.onStart,
  });

  final List<Goal> goals;

  /// The student's traject; `null` is every root goal by `order`.
  final Traject? traject;
  final List<Progress> progress;
  final String topic;

  /// Makes a subgoal the goal in progress (#400); `null` in a class whose
  /// students do not choose.
  final void Function(Goal child)? onStart;

  static const _maxWidth = 760.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progressById = {for (final p in progress) p.goalID: p};
    // The theory view pages back through earlier goals in this same order
    // (#272).
    final curriculum = CurriculumOrder(goals, traject: traject);
    final roots = curriculum.roots;
    final childrenByParent = curriculum.childrenByParent;

    final activeRootId = _resolveActiveRoot(
      ref: ref,
      roots: roots,
      progressById: progressById,
      progressAll: progress,
      childrenByParent: childrenByParent,
    );
    // `null` until the read is back, and on a failed read: the bars then
    // show the cached `progress`, and no count.
    final stamps = ref.watch(masteryStampsProvider).valueOrNull;
    final selection = ref.watch(goalSelectionProvider);
    final pickedUpChildId = selection.isSelfChosen
        ? selection.preferredChild?.id
        // #400: every other open tile has a button, so the goal in progress
        // says that it is.
        : (onStart == null ? null : selection.activeChildGoal?.id);

    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xxxl,
        vertical: AppSpacing.xxl,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxWidth),
            child: _Header(topic: topic),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        for (var i = 0; i < roots.length; i++)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWidth),
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.m),
                child: LeerpadCard(
                  index: i + 1,
                  root: roots[i],
                  children: childrenByParent[roots[i].id] ?? const [],
                  progressById: progressById,
                  isActive: roots[i].id == activeRootId,
                  onContinue: () => _continueRoot(ref, roots[i]),
                  stamps: stamps,
                  onPickUp: (child) => _pickUp(ref, roots[i], child),
                  onStart: onStart,
                  pickedUpChildId: pickedUpChildId,
                ),
              ),
            ),
          ),
      ],
    );
  }

  String? _resolveActiveRoot({
    required WidgetRef ref,
    required List<Goal> roots,
    required Map<String, Progress> progressById,
    required List<Progress> progressAll,
    required Map<String, List<Goal>> childrenByParent,
  }) {
    final selection = ref.watch(goalSelectionProvider);
    // #280: while the oefeningen are on a subgoal the student picked back
    // up, the goal in progress is the selection's — the one "Verder"
    // returns to — not the root of the subgoal picked.
    final fromSelection = selection.isSelfChosen
        ? selection.selectedRoot?.id
        : selection.activeRootGoal?.id;
    if (fromSelection != null && roots.any((r) => r.id == fromSelection)) {
      return fromSelection;
    }

    final mostRecent = mostRecentlyActive(progressAll);
    if (mostRecent != null) {
      final goal = goals.where((g) => g.id == mostRecent.goalID).firstOrNull;
      if (goal == null) return roots.first.id;
      final rootId = goal.parentId ?? goal.id;
      // #355: work on a root goal outside the traject (another class's,
      // before a change of class) says nothing about this path.
      if (roots.any((r) => r.id == rootId)) return rootId;
    }

    for (final root in roots) {
      final children = childrenByParent[root.id] ?? const <Goal>[];
      final p = _aggregateRootProgress(children, progressById);
      if (p > 0 && p < 1) return root.id;
    }
    return roots.isEmpty ? null : roots.first.id;
  }

  Future<void> _continueRoot(WidgetRef ref, Goal root) async {
    // Capture handles before flipping section — sectionProvider switch disposes
    // this widget, after which ref is unusable. Notifier/service instances live
    // on the ProviderContainer and survive.
    final sel = ref.read(goalSelectionProvider.notifier);
    final open = _SessionOpener(ref);

    sel.setPreferredRoot(root);
    sel.setPreferredChild(null);
    await open(SessionStart.continueLearningPath);
  }

  /// "Afmaken" / "Herhalen" on [child]'s tile (#280): the oefeningen go to
  /// that subgoal, under its own [root], until "Verder". A subgoal the
  /// student was moved past opens on practice; its lesson stays a tap away
  /// in the mode switcher.
  Future<void> _pickUp(WidgetRef ref, Goal root, Goal child) async {
    // Handles first, as in [_continueRoot]: the section switch disposes
    // this widget.
    final sel = ref.read(goalSelectionProvider.notifier);
    final section = ref.read(sectionProvider.notifier);
    final tutor = ref.read(tutorServiceProvider.notifier);
    final mode = ref.read(modeProvider.notifier);

    sel.chooseSubgoal(root: root, child: child);
    section.state = Section.session;
    await tutor.startSession(SessionStart.workOnGoal);
    mode.state = SessionMode.practice;
  }
}

/// Starts a session on the goal in progress and opens it: on its lesson
/// when there is one and the student has nothing on it yet, else on
/// practice. Made before the section flips, which disposes the page and its
/// `ref`.
class _SessionOpener {
  _SessionOpener(WidgetRef ref)
    : _sel = ref.read(goalSelectionProvider.notifier),
      _section = ref.read(sectionProvider.notifier),
      _tutor = ref.read(tutorServiceProvider.notifier),
      _progress = ref.read(progressServiceProvider),
      _mode = ref.read(modeProvider.notifier);

  final GoalSelectionNotifier _sel;
  final StateController<Section> _section;
  final TutorService _tutor;
  final ProgressService _progress;
  final StateController<SessionMode> _mode;

  Future<void> call(SessionStart how) async {
    _section.state = Section.session;
    await _tutor.startSession(how);

    final child = _sel.current.activeChildGoal;
    final hasContent = child != null && (child.contentId?.isNotEmpty ?? false);
    final persisted = child == null
        ? null
        : await _progress.getByGoalId(child.id);
    final hasProgress = (persisted?.progress ?? 0) > 0;

    _mode.state = (!hasContent || hasProgress)
        ? SessionMode.practice
        : SessionMode.explain;
  }
}

double _aggregateRootProgress(
  List<Goal> children,
  Map<String, Progress> progressById,
) {
  final required = children.where((c) => !c.optional).toList();
  if (required.isEmpty) return 0;
  double sum = 0;
  for (final c in required) {
    sum += progressById[c.id]?.progress ?? 0;
  }
  return (sum / required.length).clamp(0.0, 1.0);
}

class _Header extends StatelessWidget {
  const _Header({required this.topic});
  final String topic;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.leerpad_header_title,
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
          topic.isEmpty ? l.leerpad_header_subtitle_default : topic,
          style: TextStyle(color: AppColors.fgFaint, fontSize: 13, height: 1.4),
        ),
      ],
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        text,
        style: TextStyle(color: AppColors.fgMute, fontSize: 14),
      ),
    );
  }
}
