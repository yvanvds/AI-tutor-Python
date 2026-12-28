// #355 — the Leerpad shows the root goals of the student's traject, in its
// order. A traject that cannot be read is no reason to keep the path from
// the student: the goals loaded, so the Leerpad shows them — every root goal
// by `order`, as before trajecten — and never an error.
//
// Mounts the real `LeerpadPage` over the real `GoalsService` and
// `ProgressService` on in-memory Cosmos; the student's traject is
// `studentTrajectProvider`, overridden. The end-to-end version (a class
// with a traject, and the stand-alone default traject) lives in
// `integration_test/flows/traject_leerpad.dart`.

import 'package:ai_tutor_python/services/account/account.dart';
import 'package:ai_tutor_python/services/account/account_service.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/progress/widgets/leerpad_card.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/config/app_locale.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:ai_tutor_python/services/student_state/mastery_stamps.dart';
import 'package:ai_tutor_python/services/traject/student_traject.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/translation/translation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';
import '../../helpers/localization.dart';

const _profile = Profile(
  name: 'Sam',
  topic: '',
  level: 1,
  xp: 0,
  xpNext: 500,
  streak: 0,
  role: Role.student,
);

Map<String, dynamic> _goal(String id, int order, {String? parentId}) => {
  'id': id,
  'type': 'goal',
  'title': id.toUpperCase(),
  'parentId': parentId,
  'order': order,
  'optional': false,
  'teachingTips': const <String>[],
  'allowChains': false,
  'objectives': const <Map<String, dynamic>>[],
  'contentId': null,
  'moduleId': 'python-basics',
};

const _examen = Traject(
  id: 'examen',
  name: 'Examencommissie',
  rootGoalIds: ['c', 'a'],
);

class _Account extends AccountService {
  _Account(this.log, {required this.works});
  final List<String> log;
  final bool works;

  @override
  Account? build() => null;

  @override
  Future<void> setChosenSubgoal(String subgoalId) async {
    log.add('choose $subgoalId');
    if (!works) throw StateError('not stored');
  }
}

class _Tutor extends TutorService {
  _Tutor(this.log);
  final List<String> log;

  @override
  TutorState build() => TutorState.idle;

  @override
  Future<void> startSession(SessionStart how) async =>
      log.add('start ${how.name}');
}

void main() {
  /// The Leerpad with the student's traject from [traject]: its value, or
  /// the error it throws.
  Future<void> mount(
    WidgetTester tester,
    Future<Traject?> Function() traject, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final goals = InMemoryCosmos([
      _goal('a', 1000),
      _goal('a1', 1000, parentId: 'a'),
      _goal('b', 2000),
      _goal('b1', 1000, parentId: 'b'),
      _goal('c', 3000),
      {
        ..._goal('c1', 1000, parentId: 'c'),
        'objectives': [
          {'id': 'lo-c1', 'statement': 'Je kan c1.', 'kind': 'apply'},
        ],
      },
    ]);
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
          profileProvider.overrideWithValue(_profile),
          goalsServiceProvider.overrideWithValue(
            GoalsService(container: goals.container),
          ),
          progressServiceProvider.overrideWithValue(
            ProgressService(
              container: InMemoryCosmos().container,
              historyContainer: InMemoryCosmos().container,
              getUid: () => 'u1',
            ),
          ),
          masteryStampsProvider.overrideWith(
            (ref) async => MasteryStamps.fromBeliefs(const []),
          ),
          studentTrajectProvider.overrideWith((ref) => traject()),
          ...overrides,
        ],
        child: localizedTestApp(const Scaffold(body: LeerpadPage())),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
  }

  Future<void> unmount(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  List<String> cardRoots(WidgetTester tester) => [
    for (final card in tester.widgetList<LeerpadCard>(
      find.byType(LeerpadCard, skipOffstage: false),
    ))
      card.root.id,
  ];

  final loadError = testLocalizations()().progress_loadError;

  testWidgets('the root goals of the traject, in its order, without the '
      'others', (tester) async {
    await mount(tester, () async => _examen);
    expect(cardRoots(tester), ['c', 'a']);
    expect(find.text('B'), findsNothing);
    await unmount(tester);
  });

  testWidgets('no trajecten: every root goal by order', (tester) async {
    await mount(tester, () async => null);
    expect(cardRoots(tester), ['a', 'b', 'c']);
    await unmount(tester);
  });

  group('the student chooses (#400)', () {
    final toggleC = find.byKey(const ValueKey('leerpad-subgoals-c'));

    testWidgets('no toggle and no start button without the setting', (
      tester,
    ) async {
      await mount(
        tester,
        () async => null,
        overrides: [studentFreeChoiceProvider.overrideWith((ref) => false)],
      );
      expect(toggleC, findsNothing);
      expect(find.text('Start here'), findsNothing);
      await unmount(tester);
    });

    for (final works in [true, false]) {
      testWidgets(
        works
            ? 'the choice is stored before the session starts'
            : 'a choice that cannot be stored starts nothing and says so',
        (tester) async {
          final log = <String>[];
          await mount(
            tester,
            () async => null,
            overrides: [
              studentFreeChoiceProvider.overrideWith((ref) => true),
              accountServiceProvider.overrideWith(
                () => _Account(log, works: works),
              ),
              tutorServiceProvider.overrideWith(() => _Tutor(log)),
            ],
          );
          await tester.tap(toggleC);
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('leerpad-start-c1')));
          for (var i = 0; i < 6; i++) {
            await tester.pump();
          }
          expect(log, ['choose c1', if (works) 'start workOnGoal']);
          expect(
            find.text(testLocalizations()().leerpad_choice_failed),
            works ? findsNothing : findsOneWidget,
          );
          await unmount(tester);
        },
      );
    }
  });

  testWidgets('a traject that cannot be read: every root goal by order, '
      'never an error', (tester) async {
    await mount(tester, () async => throw StateError('config not read'));
    expect(find.text(loadError), findsNothing);
    expect(cardRoots(tester), ['a', 'b', 'c']);
    await unmount(tester);
  });
}
