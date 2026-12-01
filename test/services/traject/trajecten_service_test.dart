// #355 — `TrajectenService` keeps the school's trajecten in one doc,
// `trajecten`, in the `config` container next to `global` and `classes`.
//
// Under test: every write is a read-modify-write of that one doc (so
// `global`, `classes` and fields this build does not know are left alone);
// a school without the doc starts from the default traject with every root
// goal in `order` — what its students already follow; names are unique up
// to case; the default traject cannot go.

import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/traject/trajecten_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';

const _global = {
  'id': 'global',
  'type': 'config',
  'Model': 'gpt-4o',
  'ApiKey': 'sk-school',
};

const _classes = {
  'id': 'classes',
  'type': 'config',
  'classes': [
    {'name': '6XY', 'lessons': [], 'trajectId': 'examen'},
  ],
};

Map<String, dynamic> _trajectenDoc() => {
  'id': 'trajecten',
  'type': 'config',
  'defaultTrajectId': 'standaard',
  'note': 'kept',
  'trajecten': [
    {
      'id': 'standaard',
      'name': 'Standaard',
      'rootGoalIds': ['a', 'b'],
      'colour': 'green',
    },
    {
      'id': 'examen',
      'name': 'Examencommissie',
      'rootGoalIds': ['b'],
    },
  ],
};

void main() {
  late InMemoryCosmos config;
  late ProviderContainer container;

  TrajectenService service() =>
      container.read(trajectenServiceProvider.notifier);

  void setUpWith(List<Map<String, dynamic>> docs) {
    config = InMemoryCosmos(docs);
    container = ProviderContainer(
      overrides: [
        signedInProvider.overrideWithValue(true),
        trajectenServiceProvider.overrideWith(
          () => TrajectenService(
            container: config.container,
            rootGoalIds: () async => ['a', 'b', 'c'],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
  }

  List<Map<String, dynamic>> stored() => [
    for (final t in config['trajecten']!['trajecten'] as List)
      Map<String, dynamic>.from(t as Map),
  ];

  test('no doc yet reads as "none", not as "unknown"', () async {
    setUpWith([_global]);
    final list = await service().getTrajecten();
    expect(list.isStored, isFalse);
    expect(
      await TrajectenService.readOnce(container: config.container),
      TrajectList.none,
    );
  });

  test('the provider publishes the list once it is read', () async {
    setUpWith([_global, _trajectenDoc()]);
    expect(container.read(trajectenServiceProvider), isNull);
    await pumpEventQueue();
    final list = container.read(trajectenServiceProvider)!;
    expect(list.trajecten.map((t) => t.id), ['standaard', 'examen']);
  });

  test('the first write to a school without the doc stores the default '
      'traject with every root goal in order, next to global and '
      'classes', () async {
    setUpWith([_global, _classes]);

    final added = await service().addTraject(' Examencommissie ');

    final doc = config['trajecten']!;
    expect(doc['type'], 'config');
    expect(doc['defaultTrajectId'], kDefaultTrajectId);
    expect(stored(), [
      {
        'id': kDefaultTrajectId,
        'name': kDefaultTrajectName,
        'rootGoalIds': ['a', 'b', 'c'],
      },
      {'id': added.id, 'name': 'Examencommissie', 'rootGoalIds': <String>[]},
    ]);
    expect(config['global'], _global);
    expect(config['classes'], _classes);
    // Published at once, without waiting for the poll.
    expect(
      container.read(trajectenServiceProvider)!.byId(added.id)!.name,
      'Examencommissie',
    );
  });

  test('a write keeps the fields of the doc and of a traject it does not '
      'know', () async {
    setUpWith([_global, _trajectenDoc()]);

    await service().setRootGoalIds('examen', ['c', 'b', 'c', '']);

    final doc = config['trajecten']!;
    expect(doc['note'], 'kept');
    expect(doc['updatedAt'], isA<String>());
    expect(stored(), [
      {
        'colour': 'green',
        'id': 'standaard',
        'name': 'Standaard',
        'rootGoalIds': ['a', 'b'],
      },
      {
        'id': 'examen',
        'name': 'Examencommissie',
        'rootGoalIds': ['c', 'b'],
      },
    ]);
    await expectLater(
      service().setRootGoalIds('weg', ['a']),
      throwsA(isA<UnknownTrajectException>()),
    );
  });

  test(
    'names are unique up to case and not empty; a rename keeps the id',
    () async {
      setUpWith([_global, _trajectenDoc()]);

      await expectLater(
        service().addTraject('examencommissie'),
        throwsA(isA<TrajectNameException>()),
      );
      await expectLater(
        service().addTraject('  '),
        throwsA(isA<TrajectNameException>()),
      );
      await expectLater(
        service().renameTraject('examen', 'STANDAARD'),
        throwsA(isA<TrajectNameException>()),
      );
      await expectLater(
        service().renameTraject('weg', 'Iets'),
        throwsA(isA<UnknownTrajectException>()),
      );

      await service().renameTraject('examen', 'Examen 2027');
      await service().renameTraject('examen', 'examen 2027');
      expect(stored()[1]['id'], 'examen');
      expect(stored()[1]['name'], 'examen 2027');
    },
  );

  test('a new root goal goes at the end of a traject, once (#356)', () async {
    setUpWith([_global, _trajectenDoc()]);

    await service().appendRootGoal('examen', 'c');
    await service().appendRootGoal('examen', 'c');
    await service().appendRootGoal('examen', 'b');
    expect(stored()[1]['rootGoalIds'], ['b', 'c']);
    // The other traject and the rest of the doc stay.
    expect(stored()[0]['rootGoalIds'], ['a', 'b']);
    expect(stored()[0]['colour'], 'green');
    expect(config['trajecten']!['note'], 'kept');
    await expectLater(
      service().appendRootGoal('weg', 'c'),
      throwsA(isA<UnknownTrajectException>()),
    );
  });

  test('a new root goal in a school without the doc stores the default '
      'traject with every root goal, the new one in its place', () async {
    setUpWith([_global]);

    // `c` is the root goal just made: the default traject already has it.
    await service().appendRootGoal(kDefaultTrajectId, 'c');
    expect(stored(), [
      {
        'id': kDefaultTrajectId,
        'name': kDefaultTrajectName,
        'rootGoalIds': ['a', 'b', 'c'],
      },
    ]);
  });

  test('a root goal replaced by one with another id: the new one takes its '
      'place in every traject that held it (#356)', () async {
    setUpWith([_global, _trajectenDoc()]);

    await service().replaceRootGoal('b', 'x');
    expect(stored()[0]['rootGoalIds'], ['a', 'x']);
    expect(stored()[1]['rootGoalIds'], ['x']);
    expect(stored()[0]['colour'], 'green');

    // A traject that holds the new one already keeps it where it is.
    await service().setRootGoalIds('standaard', ['a', 'x', 'c']);
    await service().replaceRootGoal('a', 'c');
    expect(stored()[0]['rootGoalIds'], ['x', 'c']);
    expect(stored()[1]['rootGoalIds'], ['x']);
  });

  test('replacing a root goal in a school without the doc writes '
      'nothing', () async {
    setUpWith([_global]);

    await service().replaceRootGoal('a', 'x');
    expect(config['trajecten'], isNull);
  });

  test('a traject can go, the default one cannot', () async {
    setUpWith([_global, _trajectenDoc()]);

    await expectLater(
      service().removeTraject('standaard'),
      throwsA(isA<DefaultTrajectException>()),
    );
    await service().removeTraject('examen');
    await service().removeTraject('examen');
    expect(stored().map((t) => t['id']), ['standaard']);
  });
}
