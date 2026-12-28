// #355 — a student follows the traject of their class. Under test: a class
// without `trajectId`, a student without a class, a class that is not in
// the list and an unknown `trajectId` all get the default traject; without
// the doc `config/trajecten` it is every root goal in `order` (null), as
// before; the stand-alone app follows the default traject whatever is on
// the account.
//
// And a read that fails — no network, a timeout, a 403 — never stops the
// student: the traject read last, the class's last known one, else every
// root goal in `order` (no trajecten known) or the default traject (no
// class list known). What the conductor walks never throws on it.
//
// #356: the milestones the conductor reads are those of the student's
// traject — a milestone without `trajectId`, or with one that is gone, is
// the default traject's — and every milestone without trajecten.

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/services/account/account.dart';
import 'package:ai_tutor_python/services/account/account_service.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/grading/milestone.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/traject/student_traject.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';
import '../../helpers/test_app_mode.dart';

const _global = {'id': 'global', 'type': 'config', 'Model': 'gpt-4o'};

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

const _classes = {
  'id': 'classes',
  'type': 'config',
  'classes': [
    {'name': '6EWI', 'lessons': []},
    {'name': '6XY', 'lessons': [], 'trajectId': 'examen'},
    {'name': '6ZZ', 'lessons': [], 'trajectId': 'weg'},
    {'name': 'VRIJ', 'lessons': [], 'freeChoice': true},
  ],
};

/// The `config` container, whose reads of the docs in [failing] fail with
/// [status] — 503 a dropped connection or a timeout the client gave up on,
/// 403 a refusal.
class _Flaky implements CosmosContainer {
  _Flaky(this.inner);
  final CosmosContainer inner;
  final Set<String> failing = {};
  int status = 503;

  @override
  Future<Map<String, dynamic>?> read(
    String id, {
    required Object partitionKey,
  }) async {
    if (failing.contains(id)) throw CosmosException(status, 'refused');
    return inner.read(id, partitionKey: partitionKey);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The signed-in student, without the account poll.
class _Signed extends AccountService {
  _Signed(this.className, {this.chosenSubgoalId});
  final String className;
  final String? chosenSubgoalId;

  @override
  Account? build() => Account(
    uid: 'u1',
    email: 'u1@example.com',
    firstName: 'Testa',
    lastName: 'Voorbeeld',
    targetGoal: '',
    className: className,
    chosenSubgoalId: chosenSubgoalId,
  );
}

/// A milestone of traject [traject] (`null`: none named), due on day
/// [day] of January.
Map<String, dynamic> _milestone(String id, int day, {String? traject}) => {
  'id': id,
  'type': 'milestone',
  'title': id,
  'periodStart': '2026-09-01T00:00:00.000Z',
  'dueAt': '2027-01-${day.toString().padLeft(2, '0')}T00:00:00.000Z',
  'expectedDifficulty': 'medium',
  'subgoalIds': ['a1'],
  'coreLoKeys': ['a1/lo'],
  'trajectId': ?traject,
};

Map<String, dynamic> _root(String id, int order) => {
  'id': id,
  'type': 'goal',
  'title': id.toUpperCase(),
  'parentId': null,
  'order': order,
};

void main() {
  group('StudentTrajectReader', () {
    Future<String?> trajectOf(
      String className, {
      List<Map<String, dynamic>> docs = const [_global, _trajecten, _classes],
    }) async {
      final config = InMemoryCosmos(docs).container;
      return (await StudentTrajectReader(config: config)
              .read(className: className))
          ?.id;
    }

    test('a class with a traject follows it', () async {
      expect(await trajectOf('6XY'), 'examen');
    });

    test('a class without trajectId gets the default traject', () async {
      expect(await trajectOf('6EWI'), 'standaard');
    });

    test('a student without a class gets the default traject', () async {
      expect(await trajectOf(''), 'standaard');
      expect(await trajectOf('  '), 'standaard');
    });

    test('a class that is not in the list gets the default traject', () async {
      expect(await trajectOf('7A'), 'standaard');
      expect(
        await trajectOf('6XY', docs: const [_global, _trajecten]),
        'standaard',
      );
    });

    test('an unknown trajectId gets the default traject', () async {
      expect(await trajectOf('6ZZ'), 'standaard');
    });

    test('without config/trajecten it is every root goal in order, whatever '
        'the class; the class list is not even read', () async {
      final store = InMemoryCosmos(const [_global, _classes]);
      expect(
        await StudentTrajectReader(config: store.container)
            .read(className: '6XY'),
        isNull,
      );
      expect(store.reads, 1);
    });

    group('a read that fails', () {
      late _Flaky config;
      late StudentTrajectReader reader;

      setUp(() {
        config = _Flaky(
          InMemoryCosmos(const [_global, _trajecten, _classes]).container,
        );
        reader = StudentTrajectReader(config: config);
      });

      test('of config/trajecten, before any read worked: every root goal in '
          'order, not an error', () async {
        config.failing.add('trajecten');
        expect(await reader.read(className: '6XY'), isNull);
        config.status = 403;
        expect(await reader.read(className: '6XY'), isNull);
      });

      test('of config/trajecten, after one worked: the class\'s last known '
          'traject; the next read that works is followed again', () async {
        expect((await reader.read(className: '6XY'))!.id, 'examen');

        config.failing.add('trajecten');
        expect((await reader.read(className: '6XY'))!.id, 'examen');
        expect((await reader.read(className: ''))!.id, 'standaard');

        config.failing.clear();
        expect((await reader.read(className: '6EWI'))!.id, 'standaard');
      });

      test('of the class list, before any read worked: the default '
          'traject', () async {
        config.failing.add('classes');
        expect((await reader.read(className: '6XY'))!.id, 'standaard');
      });

      test('of the class list, after one worked: the class\'s last known '
          'traject', () async {
        expect((await reader.read(className: '6XY'))!.id, 'examen');
        config
          ..status = 403
          ..failing.add('classes');
        expect((await reader.read(className: '6XY'))!.id, 'examen');
      });
    });
  });

  group('the providers', () {
    late InMemoryCosmosClient cosmos;
    late _Flaky config;

    setUp(() {
      config = _Flaky(
        InMemoryCosmos(const [_global, _trajecten, _classes]).container,
      );
      cosmos = InMemoryCosmosClient({
        'goals': InMemoryCosmos([
          _root('c', 3000),
          _root('a', 1000),
          _root('b', 2000),
        ]),
        // Every milestone on the root goal `a`, which both trajecten hold.
        'milestones': InMemoryCosmos([
          _milestone('m-none', 10),
          _milestone('m-standaard', 11, traject: 'standaard'),
          _milestone('m-examen', 12, traject: 'examen'),
          _milestone('m-weg', 13, traject: 'weg'),
        ]),
      })..install();
      cosmos.route('config', config);
      addTearDown(() => CosmosClient.overrideInstance(InMemoryCosmosClient()));
    });

    ProviderContainer containerFor(
      String className,
      AppMode mode, {
      List<Override> overrides = const [],
    }) {
      final c = ProviderContainer(
        overrides: [
          appModeProvider.overrideWithValue(mode),
          accountServiceProvider.overrideWith(() => _Signed(className)),
          goalsServiceProvider.overrideWithValue(GoalsService()),
          ...overrides,
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    List<String> ids(List<Goal> goals) => [for (final g in goals) g.id];

    test('the reader reads the class on the signed-in student\'s '
        'account', () async {
      final c = containerFor('6XY', kTestSchoolMode);
      expect((await c.read(studentTrajectReaderProvider)())!.id, 'examen');
      expect((await c.read(studentTrajectProvider.future))!.id, 'examen');
    });

    test('the stand-alone app follows the default traject', () async {
      final c = containerFor('6XY', const StandaloneMode());
      expect((await c.read(studentTrajectReaderProvider)())!.id, 'standaard');
    });

    test('the reader keeps the last trajecten for the next failure', () async {
      final c = containerFor('6XY', kTestSchoolMode);
      expect((await c.read(studentTrajectReaderProvider)())!.id, 'examen');
      config.failing.add('trajecten');
      expect((await c.read(studentTrajectReaderProvider)())!.id, 'examen');
    });

    test('the conductor\'s root goals: those of the traject, in its order; '
        'with config/trajecten unreadable every root goal in order, never '
        'an error', () async {
      final c = containerFor('6XY', kTestSchoolMode);
      expect(ids(await c.read(studentRootGoalsProvider)()), ['c', 'a']);

      final fresh = containerFor('6XY', kTestSchoolMode);
      config.failing.add('trajecten');
      expect(ids(await fresh.read(studentRootGoalsProvider)()), [
        'a',
        'b',
        'c',
      ]);
    });

    test('the conductor\'s root goals: a reader that still throws is every '
        'root goal in order', () async {
      final c = containerFor(
        '6XY',
        kTestSchoolMode,
        overrides: [
          studentTrajectReaderProvider.overrideWithValue(
            () async => throw StateError('no traject'),
          ),
        ],
      );
      expect(ids(await c.read(studentRootGoalsProvider)()), ['a', 'b', 'c']);
    });

    Future<List<String>> milestones(ProviderContainer c) async => [
      for (final m in await c.read(studentMilestonesProvider)()) m.id,
    ];

    test('the milestones of the conductor (#356): those of the traject of '
        'the student '
        'traject only, also on a root goal both trajecten share', () async {
      expect(await milestones(containerFor('6XY', kTestSchoolMode)), [
        'm-examen',
      ]);
      // The default traject: no trajectId, its own id, or one that is gone.
      expect(await milestones(containerFor('6EWI', kTestSchoolMode)), [
        'm-none',
        'm-standaard',
        'm-weg',
      ]);
      expect(await milestones(containerFor('', kTestSchoolMode)), [
        'm-none',
        'm-standaard',
        'm-weg',
      ]);
      // A class whose traject is gone follows the default one.
      expect(await milestones(containerFor('6ZZ', kTestSchoolMode)), [
        'm-none',
        'm-standaard',
        'm-weg',
      ]);
    });

    test('the milestones of the conductor: with config/trajecten unreadable '
        'and '
        'nothing read before, every milestone, as before trajecten', () async {
      config.failing.add('trajecten');
      expect(await milestones(containerFor('6XY', kTestSchoolMode)), [
        'm-none',
        'm-standaard',
        'm-examen',
        'm-weg',
      ]);
    });
  });

  group('the student chooses their subgoal (#400)', () {
    late InMemoryCosmos store;
    late _Flaky config;

    setUp(() {
      store = InMemoryCosmos(const [_global, _classes]);
      config = _Flaky(store.container);
      InMemoryCosmosClient(const {})
        ..install()
        ..route('config', config);
      addTearDown(() => CosmosClient.overrideInstance(InMemoryCosmosClient()));
    });

    ProviderContainer signedIn(
      String className, {
      String? chosen,
      AppMode? mode,
    }) {
      final c = ProviderContainer(
        overrides: [
          appModeProvider.overrideWithValue(mode ?? kTestSchoolMode),
          accountServiceProvider.overrideWith(
            () => _Signed(className, chosenSubgoalId: chosen),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    Future<bool> onLeerpad(ProviderContainer c) {
      c.listen(studentFreeChoiceProvider, (_, _) {});
      return c.read(studentFreeChoiceProvider.future);
    }

    test('the Leerpad: on for a class with the setting, off for one without, '
        'for no class and in the stand-alone app', () async {
      expect(await onLeerpad(signedIn('VRIJ')), isTrue);
      expect(await onLeerpad(signedIn('6EWI')), isFalse);
      expect(await onLeerpad(signedIn('7A')), isFalse);
      final reads = store.reads;
      expect(await onLeerpad(signedIn('')), isFalse);
      expect(
        await onLeerpad(signedIn('VRIJ', mode: const StandaloneMode())),
        isFalse,
      );
      expect(store.reads, reads);
    });

    test('the walk: the stored choice while the class has the setting, none '
        'once it is off; no read for a student who never chose', () async {
      Future<String?> walk(ProviderContainer c) =>
          c.read(chosenSubgoalProvider)();
      expect(await walk(signedIn('VRIJ', chosen: 's5')), 's5');
      expect(await walk(signedIn('6EWI', chosen: 's5')), isNull);
      final reads = store.reads;
      expect(await walk(signedIn('VRIJ')), isNull);
      expect(store.reads, reads);
    });

    test('a class list that cannot be read keeps the choice; the setting '
        'read before counts', () async {
      config.failing.add('classes');
      final chose = signedIn('6EWI', chosen: 's5');
      expect(await chose.read(chosenSubgoalProvider)(), 's5');
      expect(await onLeerpad(chose), isTrue);
      expect(await onLeerpad(signedIn('VRIJ')), isFalse);

      final knew = signedIn('6EWI', chosen: 's5');
      config.failing.clear();
      expect(await knew.read(chosenSubgoalProvider)(), isNull);
      config.failing.add('classes');
      expect(await knew.read(chosenSubgoalProvider)(), isNull);
    });
  });

  group('milestonesFollowed', () {
    final all = [
      for (final (id, traject) in [
        ('m-none', null),
        ('m-examen', 'examen'),
        ('m-weg', 'weg'),
      ])
        Milestone.fromCosmos(_milestone(id, 10, traject: traject)),
    ];
    List<String> ids(List<Milestone> ms) => [for (final m in ms) m.id];
    final list = TrajectList.fromDoc(_trajecten);

    test('no doc, or no traject: every milestone', () {
      expect(
        ids(
          milestonesFollowed(all, trajecten: TrajectList.none, traject: null),
        ),
        ['m-none', 'm-examen', 'm-weg'],
      );
      expect(ids(milestonesFollowed(all, trajecten: null, traject: null)), [
        'm-none',
        'm-examen',
        'm-weg',
      ]);
      expect(ids(milestonesFollowed(all, trajecten: list, traject: null)), [
        'm-none',
        'm-examen',
        'm-weg',
      ]);
    });

    test('a traject: the milestones that name it; the default one also '
        'those that name none or one that is gone', () {
      expect(
        ids(
          milestonesFollowed(
            all,
            trajecten: list,
            traject: list.byId('examen'),
          ),
        ),
        ['m-examen'],
      );
      expect(
        ids(
          milestonesFollowed(
            all,
            trajecten: list,
            traject: list.byId('standaard'),
          ),
        ),
        ['m-none', 'm-weg'],
      );
    });
  });
}
