// #356 — the werktraject: which traject the teacher's pages (Goals, Lesson
// content, Questions, Milestones) show. Under test: nothing chosen is "Alle
// doelen", every root goal by `order`; a chosen traject gives its root goals
// in its order; a traject that is gone, or a list not read yet, is "Alle
// doelen"; a school without the doc has its default traject, which is every
// root goal in `order`; and the choice is kept on the device.

import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/traject/trajecten_service.dart';
import 'package:ai_tutor_python/services/traject/werktraject.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/in_memory_cosmos.dart';

/// Root goals A, B, C by `order`, and a root goal D in no traject; served
/// out of order.
final List<Goal> _goals = [
  Goal(id: 'c', title: 'C', order: 3000),
  Goal(id: 'a', title: 'A', order: 1000),
  Goal(id: 'a1', title: 'A1', parentId: 'a', order: 1000),
  Goal(id: 'd', title: 'D', order: 4000),
  Goal(id: 'b', title: 'B', order: 2000),
];

const _trajecten = {
  'id': 'trajecten',
  'type': 'config',
  'defaultTrajectId': 'standaard',
  'trajecten': [
    {
      'id': 'standaard',
      'name': 'Standaard',
      'rootGoalIds': ['a', 'b', 'c'],
    },
    {
      'id': 'examen',
      'name': 'Examencommissie',
      'rootGoalIds': ['c', 'a'],
    },
  ],
};

List<String> _ids(Iterable<Goal> goals) => [for (final g in goals) g.id];

void main() {
  late ProviderContainer container;

  Future<void> setUpWith(
    List<Map<String, dynamic>> config, {
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final store = InMemoryCosmos(config);
    container = ProviderContainer(
      overrides: [
        signedInProvider.overrideWithValue(true),
        trajectenServiceProvider.overrideWith(
          () => TrajectenService(container: store.container),
        ),
      ],
    );
    addTearDown(container.dispose);
    // Keep the werktraject watched, as the pages do.
    container.listen(werktrajectProvider, (_, _) {});
    await pumpEventQueue();
  }

  Werktraject werktraject() => container.read(werktrajectProvider);

  Future<void> choose(String? id) async {
    await container.read(werktrajectChoiceProvider.notifier).choose(id);
    await pumpEventQueue();
  }

  test('nothing chosen: every root goal by order, those in no traject '
      'too', () async {
    await setUpWith([_trajecten]);

    expect(werktraject(), Werktraject.all);
    expect(werktraject().isAll, isTrue);
    expect(_ids(werktraject().roots(_goals)), ['a', 'b', 'c', 'd']);
  });

  test('a chosen traject: its root goals, in its order', () async {
    await setUpWith([_trajecten]);

    await choose('examen');
    expect(werktraject().traject!.name, 'Examencommissie');
    expect(_ids(werktraject().roots(_goals)), ['c', 'a']);

    await choose(null);
    expect(werktraject().isAll, isTrue);
  });

  test('a chosen traject that is gone is "Alle doelen"', () async {
    await setUpWith([_trajecten], prefs: {kWerktrajectPrefsKey: 'weg'});

    expect(container.read(werktrajectChoiceProvider), 'weg');
    expect(werktraject().isAll, isTrue);
  });

  test('a school without trajecten: its default traject is every root goal '
      'in order', () async {
    await setUpWith(const []);

    await choose(kDefaultTrajectId);
    expect(werktraject().traject!.name, kDefaultTrajectName);
    expect(werktraject().everyRootInOrder, isTrue);
    expect(_ids(werktraject().roots(_goals)), ['a', 'b', 'c', 'd']);
  });

  test('the choice is kept on the device and read back at the next '
      'launch', () async {
    await setUpWith([_trajecten]);
    await choose('examen');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kWerktrajectPrefsKey), 'examen');

    await setUpWith([_trajecten], prefs: {kWerktrajectPrefsKey: 'examen'});
    expect(werktraject().traject!.id, 'examen');

    await choose(null);
    expect(
      (await SharedPreferences.getInstance()).containsKey(kWerktrajectPrefsKey),
      isFalse,
    );
  });
}
