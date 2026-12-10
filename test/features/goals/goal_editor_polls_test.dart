// #386 — the panes of the goal editor listen to their polls once per goal:
// the subgoal list once per root goal, the editor panel once per goal. Both
// rebuild with every change of the goal selection — a click on a subgoal,
// a click on the goal already open; when each build made a new poll, each
// click fetched the subgoals, or the goal, again, which since #381 are
// otherwise fetched only when they changed.

import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/features/goals/child_pane.dart';
import 'package:ai_tutor_python/features/goals/editor/edit_goal_panel.dart';
import 'package:ai_tutor_python/features/goals/editor/goal_form.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/content/content_service.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/translation/translation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';
import '../../helpers/localization.dart';

Map<String, dynamic> _goal({
  required String id,
  required String title,
  required int order,
  String? parentId,
}) => {
  'id': id,
  'type': 'goal',
  'title': title,
  'parentId': parentId,
  'order': order,
  'optional': false,
  'teachingTips': const <String>[],
  'allowChains': false,
  'objectives': const <Map<String, dynamic>>[],
  'contentId': null,
  'moduleId': 'python-basics',
};

void main() {
  late InMemoryCosmos goals;
  late ProviderContainer container;

  setUp(() {
    goals = InMemoryCosmos([
      _goal(id: 'r1', title: 'Variables', order: 1000),
      _goal(id: 'r2', title: 'Loops', order: 2000),
      _goal(id: 'c1', title: 'Assignment', order: 1000, parentId: 'r1'),
      _goal(id: 'c2', title: 'Naming', order: 2000, parentId: 'r1'),
      _goal(id: 'c3', title: 'While', order: 1000, parentId: 'r2'),
    ]);
    container = ProviderContainer(
      overrides: [
        // The polled lists are read for someone signed in (#345).
        signedInProvider.overrideWithValue(true),
        goalsServiceProvider.overrideWithValue(
          GoalsService(container: goals.container),
        ),
        contentServiceProvider.overrideWith(
          () => ContentService(container: InMemoryCosmos().container),
        ),
        translationServiceProvider.overrideWithValue(
          TranslationService(
            container: InMemoryCosmos.partitioned('language').container,
          ),
        ),
      ],
    );
  });

  Goal stored(String id) => Goal.fromCosmos(goals[id]!);

  GoalSelectionNotifier selection() =>
      container.read(goalSelectionProvider.notifier);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
  }

  Future<void> mount(WidgetTester tester, Widget pane) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: localizedTestApp(Scaffold(body: Row(children: [pane]))),
      ),
    );
    // The panel's slide, then the polls.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await settle(tester);
  }

  /// The tree, then the container: the content cache polls in it.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  }

  testWidgets('a click on a subgoal does not fetch the subgoal list again; '
      'another root goal gets a poll of its own, and a change of the '
      'subgoals still shows', (tester) async {
    selection().setEditorSelectedRoot(stored('r1'));
    await mount(tester, const Expanded(child: ChildPane()));
    expect(find.text('Assignment'), findsOneWidget);
    expect(find.text('Naming'), findsOneWidget);
    final reads = goals.reads;

    // Clicks on the subgoals, and on their root goal again.
    for (final id in ['c1', 'c2', 'c1']) {
      selection().setEditorSelectedGoal(stored(id));
      await settle(tester);
    }
    selection()
      ..setEditorSelectedGoal(stored('r1'))
      ..setEditorSelectedRoot(stored('r1'));
    await settle(tester);
    expect(goals.reads, reads, reason: 'a click fetched the subgoals again');

    // Another root goal: its subgoals.
    selection().setEditorSelectedRoot(stored('r2'));
    await settle(tester);
    expect(goals.reads, greaterThan(reads));
    expect(find.text('While'), findsOneWidget);
    expect(find.text('Assignment'), findsNothing);

    // The poll it kept still follows the subgoals.
    goals.upsert(_goal(id: 'c3', title: 'For', order: 1000, parentId: 'r2'));
    await tester.pump(kCosmosAuthoredPollInterval);
    await settle(tester);
    expect(find.text('For'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('a click on the goal already open, or another change of the '
      'goal selection, does not fetch the goal again; another goal gets a '
      'poll of its own', (tester) async {
    selection()
      ..setEditorSelectedRoot(stored('r1'))
      ..setEditorSelectedGoal(stored('c1'));
    await mount(tester, const SizedBox(width: 720, child: EditGoalPanel()));
    expect(tester.widget<GoalForm>(find.byType(GoalForm)).goal.id, 'c1');
    final reads = goals.reads;

    // The open goal clicked again, three times; the root goal picked again.
    for (var i = 0; i < 3; i++) {
      selection().setEditorSelectedGoal(stored('c1'));
      await settle(tester);
    }
    selection().setEditorSelectedRoot(stored('r1'));
    await settle(tester);
    expect(goals.reads, reads, reason: 'a rebuild fetched the goal again');
    expect(tester.widget<GoalForm>(find.byType(GoalForm)).goal.id, 'c1');

    // Another goal: read for the editor.
    selection().setEditorSelectedGoal(stored('c2'));
    await settle(tester);
    expect(goals.reads, greaterThan(reads));
    expect(tester.widget<GoalForm>(find.byType(GoalForm)).goal.id, 'c2');

    await unmount(tester);
  });
}
