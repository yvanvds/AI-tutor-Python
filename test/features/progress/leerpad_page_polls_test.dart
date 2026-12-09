// #386 — the Leerpad listens to its polls once per visit. It rebuilds with
// every XP change the 5 s progress poll brings; when each build made a new
// goals poll, each rebuild fetched every goal again, which since #381 is
// otherwise fetched only when one changed.

import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/progress/widgets/leerpad_card.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/config/app_locale.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:ai_tutor_python/services/student_state/mastery_stamps.dart';
import 'package:ai_tutor_python/services/traject/student_traject.dart';
import 'package:ai_tutor_python/services/translation/translation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';
import '../../helpers/localization.dart';

Profile _profile(int xp) => Profile(
  name: 'Sam',
  topic: '',
  level: 1,
  xp: xp,
  xpNext: 500,
  streak: 0,
  role: Role.student,
);

final _xp = StateProvider<int>((ref) => 0);

Map<String, dynamic> _goal(String id, int order, {String? parentId}) => {
  'id': id,
  'type': 'goal',
  'title': id.toUpperCase(),
  'parentId': parentId,
  'order': order,
  'optional': false,
  'objectives': const <Map<String, dynamic>>[],
};

void main() {
  testWidgets('a rebuild of the Leerpad does not fetch the goals or the '
      'progress again; a change of the goals still shows', (tester) async {
    tester.view.physicalSize = const Size(1280, 2000);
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
          signedInProvider.overrideWithValue(true),
          appLocaleProvider.overrideWithValue(const Locale('en')),
          translationServiceProvider.overrideWithValue(
            TranslationService(
              container: InMemoryCosmos.partitioned('language').container,
            ),
          ),
          profileProvider.overrideWith((ref) => _profile(ref.watch(_xp))),
          goalsServiceProvider.overrideWithValue(
            GoalsService(container: goals.container),
          ),
          progressServiceProvider.overrideWithValue(
            ProgressService(
              container: progress.container,
              historyContainer: InMemoryCosmos().container,
              getUid: () => 'u1',
            ),
          ),
          masteryStampsProvider.overrideWith(
            (ref) async => MasteryStamps.fromBeliefs(const []),
          ),
          studentTrajectProvider.overrideWith((ref) async => null),
        ],
        child: localizedTestApp(const Scaffold(body: LeerpadPage())),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    expect(find.byType(LeerpadCard), findsOneWidget);
    final goalReads = goals.reads;
    final progressReads = progress.reads;

    // XP comes in, as the progress poll brings it, five times.
    final providers = ProviderScope.containerOf(
      tester.element(find.byType(LeerpadPage)),
    );
    for (var xp = 10; xp <= 50; xp += 10) {
      providers.read(_xp.notifier).state = xp;
      await tester.pump();
      await tester.pump();
    }
    expect(goals.reads, goalReads, reason: 'a rebuild fetched the goals');
    expect(
      progress.reads,
      progressReads,
      reason: 'a rebuild fetched the progress',
    );

    // The poll it kept still follows the goals.
    goals.upsert(_goal('a', 1000)..['title'] = 'Basics');
    await tester.pump(kCosmosAuthoredPollInterval);
    await tester.pump();
    expect(find.text('Basics'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
