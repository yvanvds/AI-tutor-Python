// #386 — the teacher's student drawer listens to its goals poll once while
// it is open.
//
// #387 — the drawer's polls of the student (progress, status reports,
// signal events, history) keep their subscription through a rebuild too,
// and a tick on an idle student reads only the change stamp of the
// student's partition: what the student's app writes on another machine
// shows at the next tick. The drawer rebuilds with the Students page behind it, and the
// goal list inside it with every round of the drawer's 5 s progress poll;
// when each build made a new goals poll, each of those fetched every goal
// again, which since #381 is otherwise fetched only when one changed.

import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/features/account/detail/student_detail_drawer.dart';
import 'package:ai_tutor_python/features/progress/goal_tile.dart';
import 'package:ai_tutor_python/features/progress/student_progress_list.dart';
import 'package:ai_tutor_python/services/account/account.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:ai_tutor_python/services/status_report/report_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_history_service.dart';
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

/// Stands in for what rebuilds the drawer: the Students page behind it,
/// which hands it the account again.
final _builds = StateProvider<int>((ref) => 0);

void main() {
  testWidgets('an open student drawer does not fetch the goals again when '
      'it rebuilds or when its progress poll comes back; a change of the '
      'goals still shows', (tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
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
          turnHistoryServiceProvider.overrideWithValue(
            TurnHistoryService(
              container: InMemoryCosmos().container,
              getUid: () => 'teacher',
            ),
          ),
          reportServiceProvider.overrideWithValue(
            ReportService(
              container: InMemoryCosmos().container,
              getUid: () => 'teacher',
            ),
          ),
        ],
        child: localizedTestApp(
          Scaffold(
            body: Consumer(
              // A new account each time, as the page's account poll hands
              // it over.
              builder: (context, ref, _) => StudentDetailDrawer(
                account: Account(
                  uid: 'u1',
                  email: 'sam@example.com',
                  firstName: 'Sam',
                  lastName: 'Student',
                  targetGoal: '',
                  oefeningCount: ref.watch(_builds),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }
    expect(find.byType(StudentProgressList), findsOneWidget);
    expect(find.byType(GoalTile), findsNWidgets(2));
    final goalReads = goals.reads;
    final progressReads = progress.reads;

    // The page behind it rebuilds the drawer, five times.
    final providers = ProviderScope.containerOf(
      tester.element(find.byType(StudentDetailDrawer)),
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

    // Three rounds of the 5 s progress poll, each of which rebuilds the
    // goal list in the drawer.
    for (var i = 0; i < 3; i++) {
      await tester.pump(kCosmosPollInterval);
      await tester.pump();
    }
    expect(progress.reads, greaterThan(progressReads));
    expect(
      goals.reads,
      goalReads,
      reason: 'a round of the progress poll fetched the goals',
    );

    // The polls it kept still follow the goals.
    goals.upsert(_goal('a1', 1000, parentId: 'a')..['title'] = 'Printing');
    await tester.pump(kCosmosAuthoredPollInterval);
    await tester.pump();
    expect(find.text('Printing'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an open drawer on an idle student reads only the change '
      "stamps; a rebuild starts no poll again; what the student's app "
      'writes shows at the next tick (#387)', (tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final goals = InMemoryCosmos([
      _goal('a', 1000),
      _goal('a1', 1000, parentId: 'a'),
    ]);
    final progress = InMemoryCosmos([
      {'id': 'u1_a1', 'uid': 'u1', 'goalId': 'a1', 'progress': 0.5},
    ]);
    final history = InMemoryCosmos();
    final turns = InMemoryCosmos();
    final reports = InMemoryCosmos();
    final live = [progress, history, turns, reports];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          goalsServiceProvider.overrideWithValue(
            GoalsService(container: goals.container),
          ),
          progressServiceProvider.overrideWithValue(
            ProgressService(
              container: progress.container,
              historyContainer: history.container,
              getUid: () => 'teacher',
            ),
          ),
          turnHistoryServiceProvider.overrideWithValue(
            TurnHistoryService(
              container: turns.container,
              getUid: () => 'teacher',
            ),
          ),
          reportServiceProvider.overrideWithValue(
            ReportService(
              container: reports.container,
              getUid: () => 'teacher',
            ),
          ),
        ],
        child: localizedTestApp(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) => StudentDetailDrawer(
                account: Account(
                  uid: 'u1',
                  email: 'sam@example.com',
                  firstName: 'Sam',
                  lastName: 'Student',
                  targetGoal: '',
                  oefeningCount: ref.watch(_builds),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }
    expect(find.text('No status reports yet.'), findsOneWidget);
    for (final c in live) {
      c
        ..reads = 0
        ..stampReads = 0;
    }

    // Rebuilt by the page behind it: no poll starts again.
    final providers = ProviderScope.containerOf(
      tester.element(find.byType(StudentDetailDrawer)),
    );
    for (var i = 1; i <= 3; i++) {
      providers.read(_builds.notifier).state = i;
      await tester.pump();
      await tester.pump();
    }
    expect([for (final c in live) c.reads], [0, 0, 0, 0]);

    // Idle for a minute: the stamps, nothing else.
    for (var i = 0; i < 12; i++) {
      await tester.pump(kCosmosPollInterval);
    }
    for (final c in live) {
      expect(c.reads, greaterThan(0));
      expect(c.reads, c.stampReads, reason: 'a full fetch of an idle student');
    }

    // The student's app writes a status report: there at the next tick.
    reports.upsert({
      'id': 'u1_a1',
      'uid': 'u1',
      'goalId': 'a1',
      'statusReport': 'Sam prints with confidence.',
    });
    await tester.pump(kCosmosPollInterval);
    await tester.pump();
    expect(find.text('No status reports yet.'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
