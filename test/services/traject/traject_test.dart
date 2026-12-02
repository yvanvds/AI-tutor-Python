// #355 — a traject is a name and an ordered list of root goals, stored in
// `config/trajecten`. Under test: the root goals of a traject come in the
// traject's order and without the others; no traject is every root goal in
// `order` (the path as it was); and which traject a class follows when its
// `trajectId` is missing or unknown.

import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/curriculum_order.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:flutter_test/flutter_test.dart';

/// Three root goals by `order` A, B, C, each with a subgoal; served out of
/// order, as a query by title would.
final List<Goal> _goals = [
  Goal(id: 'c', title: 'C', order: 3000),
  Goal(id: 'c1', title: 'C1', parentId: 'c', order: 1000),
  Goal(id: 'a', title: 'A', order: 1000),
  Goal(id: 'a1', title: 'A1', parentId: 'a', order: 1000),
  Goal(id: 'b', title: 'B', order: 2000),
  Goal(id: 'b1', title: 'B1', parentId: 'b', order: 1000),
];

List<String> _ids(Iterable<Goal> goals) => [for (final g in goals) g.id];

Map<String, dynamic> _doc({
  String? defaultTrajectId = 'standaard',
  List<Map<String, dynamic>>? trajecten,
}) => {
  'id': 'trajecten',
  'type': 'config',
  'defaultTrajectId': ?defaultTrajectId,
  'trajecten':
      trajecten ??
      [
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

void main() {
  group('the root goals of a traject', () {
    test('come in the traject\'s order, without the others', () {
      const examen = Traject(
        id: 'examen',
        name: 'Examencommissie',
        rootGoalIds: ['c', 'a'],
      );
      expect(_ids(trajectRoots(_goals, examen)), ['c', 'a']);
      expect(_ids(examen.rootsIn(_goals)), ['c', 'a']);
      expect(_ids(CurriculumOrder(_goals, traject: examen).roots), ['c', 'a']);
    });

    test('no traject is every root goal in `order`: the path as it is now', () {
      expect(_ids(trajectRoots(_goals, null)), ['a', 'b', 'c']);
      expect(_ids(CurriculumOrder(_goals).roots), ['a', 'b', 'c']);
    });

    test('an id that is no root goal (deleted, a subgoal) or there twice is '
        'skipped', () {
      const t = Traject(
        id: 't',
        name: 't',
        rootGoalIds: ['gone', 'b', 'a1', 'b', 'a'],
      );
      expect(_ids(trajectRoots(_goals, t)), ['b', 'a']);
      expect(trajectRoots(_goals, const Traject(id: 'e', name: 'e')), isEmpty);
    });

    test('the subgoals keep their own order, in or out of the traject', () {
      const examen = Traject(id: 'examen', name: 'E', rootGoalIds: ['c']);
      final order = CurriculumOrder(_goals, traject: examen);
      expect(_ids(order.childrenOf('c')), ['c1']);
    });
  });

  group('Traject', () {
    test('round-trips, keeps fields it does not know, and reads a missing '
        'name as its id', () {
      final t = Traject.fromMap({
        'id': ' examen ',
        'name': 'Examencommissie',
        'rootGoalIds': ['c', 3, '', 'a'],
        'colour': 'blue',
      })!;
      expect(t.id, 'examen');
      expect(t.rootGoalIds, ['c', 'a']);
      expect(t.toMap(), {
        'colour': 'blue',
        'id': 'examen',
        'name': 'Examencommissie',
        'rootGoalIds': ['c', 'a'],
      });
      expect(Traject.fromMap({'id': 'x'})!.name, 'x');
      expect(Traject.fromMap({'name': 'no id'}), isNull);
      expect(Traject.fromMap('examen'), isNull);
      expect(t.contains('c'), isTrue);
      expect(t.contains('b'), isFalse);
      expect(t.copyWith(rootGoalIds: ['a']).rootGoalIds, ['a']);
      expect(t.copyWith(name: 'E').id, 'examen');
    });
  });

  group('TrajectList', () {
    test('no doc: no stored list, and the default traject is every root '
        'goal in order (null)', () {
      final none = TrajectList.fromDoc(null);
      expect(none.isStored, isFalse);
      expect(none, TrajectList.none);
      expect(none.defaultTraject, isNull);
      expect(none.followedWith('examen'), isNull);
      expect(none.followedWith(null), isNull);
    });

    test('a class without trajectId, or with an empty one, follows the '
        'default traject', () {
      final list = TrajectList.fromDoc(_doc());
      expect(list.followedWith(null)!.id, 'standaard');
      expect(list.followedWith('')!.id, 'standaard');
      expect(list.followedWith('  ')!.id, 'standaard');
    });

    test('a class follows its own traject', () {
      final list = TrajectList.fromDoc(_doc());
      expect(list.followedWith('examen')!.rootGoalIds, ['c', 'a']);
    });

    test('an unknown trajectId is the default traject', () {
      final list = TrajectList.fromDoc(_doc());
      expect(list.followedWith('weg')!.id, 'standaard');
    });

    test('followedIdOf names the traject a class follows by id, the default '
        'for none or an unknown one (#356)', () {
      final list = TrajectList.fromDoc(_doc());
      expect(list.followedIdOf('examen'), 'examen');
      expect(list.followedIdOf(' examen '), 'examen');
      expect(list.followedIdOf(null), 'standaard');
      expect(list.followedIdOf(''), 'standaard');
      expect(list.followedIdOf('weg'), 'standaard');
      // No doc: the default traject the teacher's pages show.
      expect(TrajectList.none.followedIdOf('examen'), kDefaultTrajectId);
    });

    test('a default that is not in the list is every root goal in order', () {
      final list = TrajectList.fromDoc(_doc(defaultTrajectId: 'weg'));
      expect(list.defaultTraject, isNull);
      expect(list.followedWith(null), isNull);
      expect(list.followedWith('examen')!.id, 'examen');
    });

    test('a missing defaultTrajectId is "standaard"; an id there twice is '
        'kept once', () {
      final list = TrajectList.fromDoc(
        _doc(
          defaultTrajectId: null,
          trajecten: [
            {
              'id': 'standaard',
              'name': 'S',
              'rootGoalIds': ['a'],
            },
            {
              'id': 'standaard',
              'name': 'S2',
              'rootGoalIds': ['b'],
            },
            {'name': 'zonder id'},
          ],
        ),
      );
      expect(list.defaultTrajectId, kDefaultTrajectId);
      expect(list.trajecten, hasLength(1));
      expect(list.defaultTraject!.rootGoalIds, ['a']);
    });

    test('orDefault: before the doc exists the teacher meets one default '
        'traject with every root goal in order; a stored list stays', () {
      final made = TrajectList.none.orDefault(['a', 'b', 'c']);
      expect(made.isStored, isTrue);
      expect(made.defaultTrajectId, kDefaultTrajectId);
      expect(made.defaultTraject!.name, kDefaultTrajectName);
      expect(made.defaultTraject!.rootGoalIds, ['a', 'b', 'c']);

      final stored = TrajectList.fromDoc(_doc());
      expect(identical(stored.orDefault(['x']), stored), isTrue);
    });

    test('clashWith goes by the name up to case, except the one named', () {
      final list = TrajectList.fromDoc(_doc());
      expect(list.clashWith('examencommissie')!.id, 'examen');
      expect(list.clashWith('Examencommissie', except: 'examen'), isNull);
      expect(list.clashWith('Anders'), isNull);
    });

    test('compares by value: two reads of the same doc are equal', () {
      expect(TrajectList.fromDoc(_doc()), TrajectList.fromDoc(_doc()));
      expect(
        TrajectList.fromDoc(_doc()) ==
            TrajectList.fromDoc(_doc(defaultTrajectId: 'examen')),
        isFalse,
      );
    });
  });
}
