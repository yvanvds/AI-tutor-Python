// #386 — the goal list in the teacher's student drawer listens to its polls
// once. The drawer rebuilds it with every round of its 5 s progress poll;
// when each build made a new goals poll, each round fetched every goal
// again, which since #381 is otherwise fetched only when one changed.

import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/features/progress/goal_tile.dart';
import 'package:ai_tutor_python/features/progress/student_progress_list.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';
import '../../helpers/localization.dart';

Map<String, dynamic> _goal(String id, int order, {String? parentId}) => {
  'id': id,
  'type': 'goal',
  'title': id.toUpperCase(),
  'parentId': parentId,
  'order': order,
  'optional': false,
  'objectives': const <Map<String, dynamic>>[],
};

/// Stands in for what rebuilds the list: the drawer around it, with the
/// student it shows.
final _uid = StateProvider<String>((ref) => 'u1');
final _builds = StateProvider<int>((ref) => 0);

void main() {
  testWidgets('a rebuild of the list does not fetch the goals or the '
      'progress again; another student gets a progress poll of their own, '
      'and a change of the goals still shows', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final goals = InMemoryCosmos([
      _goal('a', 1000),
      _goal('a1', 1000, parentId: 'a'),
    ]);
    final progress = InMemoryCosmos();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          goalsServiceProvider.overrideWithValue(
            GoalsService(container: goals.container),
          ),
          progressServiceProvider.overrideWithValue(
            ProgressService(
              container: progress.container,
              historyContainer: InMemoryCosmos().container,
              getUid: () => 'teacher',
            ),
          ),
        ],
        child: localizedTestApp(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ref.watch(_builds);
                return StudentProgressList(uid: ref.watch(_uid));
              },
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    expect(find.byType(GoalTile), findsNWidgets(2));
    final goalReads = goals.reads;
    final progressReads = progress.reads;

    final providers = ProviderScope.containerOf(
      tester.element(find.byType(StudentProgressList)),
    );
    for (var i = 1; i <= 5; i++) {
      providers.read(_builds.notifier).state = i;
      await tester.pump();
      await tester.pump();
    }
    expect(goals.reads, goalReads, reason: 'a rebuild fetched the goals');
    expect(
      progress.reads,
      progressReads,
      reason: 'a rebuild fetched the progress',
    );

    // Another student: their progress — the change stamp of their
    // partition and the docs (#387) — and the same goals poll.
    final stamps = progress.stampReads;
    providers.read(_uid.notifier).state = 'u2';
    await tester.pump();
    await tester.pump();
    expect(progress.reads, progressReads + 2);
    expect(progress.stampReads, stamps + 1);
    expect(goals.reads, goalReads, reason: 'another uid fetched the goals');

    // The poll it kept still follows the goals.
    goals.upsert(_goal('a', 1000)..['title'] = 'Basics');
    await tester.pump(kCosmosAuthoredPollInterval);
    await tester.pump();
    expect(find.text('Basics'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
