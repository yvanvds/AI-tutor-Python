// 2.3 — Tests `GoalsService`. Covers the order math (1000-spacing), the
// reparent flow, the subtree backup→delete→restore round-trip, and the
// transactional batch shape. Container is injected via the constructor.
//
// We don't try to verify random uuid generation; a "non-empty id" assertion
// is enough.

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/goal/learning_objective.dart';
import 'package:ai_tutor_python/services/goal/subtree_backup.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/mocks.dart';

const _pk = CosmosPartitions.goal; // 'goal'

void main() {
  late MockCosmosContainer container;

  setUpAll(() {
    registerFallbackValue(<String, Object?>{});
    registerFallbackValue(<BatchOperation>[]);
  });

  setUp(() {
    container = MockCosmosContainer();
  });

  GoalsService build() => GoalsService(container: container);

  void stubReadReturns(Map<String, Map<String, dynamic>> idToDoc) {
    when(
      () => container.read(
        any<String>(),
        partitionKey: any<Object>(named: 'partitionKey'),
      ),
    ).thenAnswer((invocation) async {
      final id = invocation.positionalArguments.first as String;
      return idToDoc[id];
    });
  }

  group('_nextOrder (via createRoot / createChild)', () {
    test('createRoot returns 1000 when no roots exist', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <Map<String, dynamic>>[]);
      when(
        () => container.create(
          any<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <String, dynamic>{});

      await build().createRoot('first');

      final captured =
          verify(
                () => container.create(
                  captureAny<Map<String, Object?>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as Map<String, Object?>;
      expect(captured['order'], 1000);
      expect(captured['title'], 'first');
      expect(captured['parentId'], isNull);
      expect(captured['type'], _pk);
    });

    test('createRoot bumps the previous max order by 1000', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer(
        (_) async => [
          {'o': 3000},
        ],
      );
      when(
        () => container.create(
          any<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <String, dynamic>{});

      await build().createRoot('next');

      final captured =
          verify(
                () => container.create(
                  captureAny<Map<String, Object?>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as Map<String, Object?>;
      expect(captured['order'], 4000);
    });

    test('createChild scopes the order query by parentId', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer(
        (_) async => [
          {'o': 2000},
        ],
      );
      when(
        () => container.create(
          any<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <String, dynamic>{});

      await build().createChild('parent-1', 'child');

      final captured = verify(
        () => container.query(
          captureAny<String>(),
          parameters: captureAny<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).captured;
      expect(captured[0], contains('c.parentId = @parentId'));
      expect(captured[1], {'@parentId': 'parent-1'});

      final createCaptured =
          verify(
                () => container.create(
                  captureAny<Map<String, Object?>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as Map<String, Object?>;
      expect(createCaptured['parentId'], 'parent-1');
      expect(createCaptured['order'], 3000);
    });
  });

  group('reparent', () {
    test(
      'reads the doc, then patches parentId + bumps order to end-of-list',
      () async {
        // First call (the read inside _nextOrder via query) returns 5000;
        // second is the actual doc read.
        when(
          () => container.query(
            any<String>(),
            parameters: any<Map<String, Object?>>(named: 'parameters'),
            partitionKey: any<Object?>(named: 'partitionKey'),
          ),
        ).thenAnswer(
          (_) async => [
            {'o': 5000},
          ],
        );
        stubReadReturns({
          'goal-1': {
            'id': 'goal-1',
            'type': _pk,
            'title': 'Loops',
            'parentId': 'old-parent',
            'order': 1000,
          },
        });
        when(
          () => container.replace(
            any<String>(),
            any<Map<String, Object?>>(),
            partitionKey: any<Object>(named: 'partitionKey'),
          ),
        ).thenAnswer((_) async => <String, dynamic>{});

        await build().reparent('goal-1', 'new-parent');

        final captured = verify(
          () => container.replace(
            captureAny<String>(),
            captureAny<Map<String, Object?>>(),
            partitionKey: any<Object>(named: 'partitionKey'),
          ),
        ).captured;
        expect(captured[0], 'goal-1');
        final doc = captured[1] as Map<String, Object?>;
        expect(doc['parentId'], 'new-parent');
        expect(doc['order'], 6000);
        // Other fields preserved.
        expect(doc['title'], 'Loops');
      },
    );
  });

  group('applyOrder', () {
    test('rewrites order with 1000 spacing and emits one upsert per id in a '
        'single batch', () async {
      stubReadReturns({
        'a': {'id': 'a', 'type': _pk, 'title': 'A', 'order': 9000},
        'b': {'id': 'b', 'type': _pk, 'title': 'B', 'order': 7000},
        'c': {'id': 'c', 'type': _pk, 'title': 'C', 'order': 8000},
      });
      when(
        () => container.executeBatch(
          any<List<BatchOperation>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async {});

      await build().applyOrder('parent-1', ['a', 'b', 'c']);

      final captured =
          verify(
                () => container.executeBatch(
                  captureAny<List<BatchOperation>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as List<BatchOperation>;
      expect(captured, hasLength(3));
      // Each op should be an Upsert with the new order + parentId.
      final docs = captured
          .map((o) => (o.toJson()['resourceBody'] as Map<String, Object?>))
          .toList();
      expect(docs[0]['id'], 'a');
      expect(docs[0]['order'], 1000);
      expect(docs[0]['parentId'], 'parent-1');
      expect(docs[1]['order'], 2000);
      expect(docs[2]['order'], 3000);
      expect(captured.map((o) => o.operationType).toSet(), {'Upsert'});
    });

    test('skips ids whose doc is missing', () async {
      stubReadReturns({
        'a': {'id': 'a', 'type': _pk, 'title': 'A', 'order': 1},
      });
      when(
        () => container.executeBatch(
          any<List<BatchOperation>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async {});

      await build().applyOrder(null, ['a', 'gone', 'also-gone']);

      final captured =
          verify(
                () => container.executeBatch(
                  captureAny<List<BatchOperation>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as List<BatchOperation>;
      expect(captured, hasLength(1));
      expect((captured.single.toJson()['resourceBody'] as Map)['id'], 'a');
    });

    test('empty input is a no-op (no batch call at all)', () async {
      await build().applyOrder('parent', const []);
      verifyNever(
        () => container.executeBatch(
          any<List<BatchOperation>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      );
    });
  });

  group('backupSubtree → deleteSubtree → restoreSubtree round-trip', () {
    Map<String, Map<String, dynamic>> tree() => {
      'root': {
        'id': 'root',
        'type': _pk,
        'title': 'Root',
        'description': 'root desc',
        'parentId': null,
        'order': 1000,
        'optional': false,
        'teachingTips': const <String>[],
        'allowChains': false,
        'objectives': const <Map<String, dynamic>>[],
      },
      'child-a': {
        'id': 'child-a',
        'type': _pk,
        'title': 'A',
        'description': null,
        'parentId': 'root',
        'order': 1000,
        'optional': false,
        'teachingTips': const <String>[],
        'allowChains': false,
        'objectives': const <Map<String, dynamic>>[],
      },
      'child-b': {
        'id': 'child-b',
        'type': _pk,
        'title': 'B',
        'description': null,
        'parentId': 'root',
        'order': 2000,
        'optional': true,
        'teachingTips': const ['x', 'y'],
        'allowChains': true,
        'objectives': const <Map<String, dynamic>>[],
        'kind': 'concept',
      },
    };

    setUp(() {
      // _collectSubtree calls _fetchAll via container.query
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => tree().values.toList());
      when(
        () => container.executeBatch(
          any<List<BatchOperation>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async {});
    });

    test('backup then restore preserves ids and core fields', () async {
      final svc = build();
      final backup = await svc.backupSubtree('root');
      expect(backup.nodes.map((n) => n.$1).toSet(), {
        'root',
        'child-a',
        'child-b',
      });

      await svc.restoreSubtree(backup);

      final captured =
          verify(
                () => container.executeBatch(
                  captureAny<List<BatchOperation>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as List<BatchOperation>;
      expect(captured, hasLength(3));
      final ids = captured
          .map((o) => (o.toJson()['resourceBody'] as Map)['id'])
          .toSet();
      expect(ids, {'root', 'child-a', 'child-b'});
      // Each upsert carries the partition-key field.
      for (final op in captured) {
        expect((op.toJson()['resourceBody'] as Map)['type'], _pk);
      }
    });

    test('backup then restore keeps the concept marking of a subgoal, and '
        'gives a goal without one none (#315)', () async {
      final svc = build();
      final backup = await svc.backupSubtree('root');
      await svc.restoreSubtree(backup);

      final captured =
          verify(
                () => container.executeBatch(
                  captureAny<List<BatchOperation>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as List<BatchOperation>;
      final docs = {
        for (final op in captured)
          (op.toJson()['resourceBody'] as Map)['id']:
              op.toJson()['resourceBody'] as Map,
      };
      expect(docs['child-b']!['kind'], 'concept');
      expect(docs['child-a']!.containsKey('kind'), isFalse);
      expect(docs['root']!.containsKey('kind'), isFalse);
    });

    test(
      'deleteSubtree fires one Delete op per node in a single batch',
      () async {
        await build().deleteSubtree('root');
        final captured =
            verify(
                  () => container.executeBatch(
                    captureAny<List<BatchOperation>>(),
                    partitionKey: any<Object>(named: 'partitionKey'),
                  ),
                ).captured.single
                as List<BatchOperation>;
        expect(captured, hasLength(3));
        expect(captured.map((o) => o.operationType).toSet(), {'Delete'});
        expect(captured.map((o) => o.toJson()['id']).toSet(), {
          'root',
          'child-a',
          'child-b',
        });
      },
    );

    test('countDescendants = subtree size minus 1', () async {
      expect(await build().countDescendants('root'), 2);
    });

    test('restoreSubtree on empty backup is a no-op', () async {
      await build().restoreSubtree(SubtreeBackup(const []));
      verifyNever(
        () => container.executeBatch(
          any<List<BatchOperation>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      );
    });
  });

  group('getRootGoalsOnce', () {
    test('queries roots and maps to Goal list', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer(
        (_) async => <Map<String, dynamic>>[
          {'id': 'r1', 'title': 'Root 1', 'order': 1000},
          {'id': 'r2', 'title': 'Root 2', 'order': 2000},
        ],
      );

      final roots = await build().getRootGoalsOnce();
      expect(roots.map((g) => g.id).toList(), ['r1', 'r2']);
    });

    test('with a traject: its root goals in its order, without the others '
        '(#355)', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer(
        (_) async => <Map<String, dynamic>>[
          {'id': 'r1', 'title': 'Root 1', 'order': 1000},
          {'id': 'r2', 'title': 'Root 2', 'order': 2000},
          {'id': 'r3', 'title': 'Root 3', 'order': 3000},
        ],
      );

      final roots = await build().getRootGoalsOnce(
        traject: const Traject(
          id: 'examen',
          name: 'Examencommissie',
          rootGoalIds: ['r3', 'gone', 'r1'],
        ),
      );
      expect(roots.map((g) => g.id).toList(), ['r3', 'r1']);
    });
  });

  group('getGoalOnce', () {
    test('returns null when the doc is missing', () async {
      when(
        () => container.read(
          any<String>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => null);

      expect(await build().getGoalOnce('missing'), isNull);
    });

    test('maps a doc to a Goal on hit', () async {
      when(
        () => container.read(
          any<String>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => {'id': 'g1', 'title': 'Loops', 'order': 1000});

      final goal = await build().getGoalOnce('g1');
      expect(goal, isNotNull);
      expect(goal!.id, 'g1');
      expect(goal.title, 'Loops');
    });
  });

  group('getChildrenOnce', () {
    test('fetches roots when parentId is null', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer(
        (_) async => <Map<String, dynamic>>[
          {'id': 'r1', 'title': 'Root 1', 'order': 1000},
        ],
      );

      final out = await build().getChildrenOnce(null);
      expect(out, hasLength(1));
      expect(out.first.id, 'r1');

      final captured =
          verify(
                () => container.query(
                  captureAny<String>(),
                  parameters: any<Map<String, Object?>>(named: 'parameters'),
                  partitionKey: any<Object?>(named: 'partitionKey'),
                ),
              ).captured.single
              as String;
      expect(captured, isNot(contains('@parentId')));
    });

    test('fetches children when parentId is supplied', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer(
        (_) async => <Map<String, dynamic>>[
          {
            'id': 'c1',
            'title': 'Child 1',
            'parentId': 'parent-x',
            'order': 1000,
          },
        ],
      );

      final out = await build().getChildrenOnce('parent-x');
      expect(out, hasLength(1));
      expect(out.first.id, 'c1');

      final captured = verify(
        () => container.query(
          captureAny<String>(),
          parameters: captureAny<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).captured;
      expect(captured[0], contains('c.parentId = @parentId'));
      expect(captured[1], {'@parentId': 'parent-x'});
    });
  });

  group('getAllGoalsOnce', () {
    test('queries all docs without an ORDER BY title clause', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer(
        (_) async => <Map<String, dynamic>>[
          {'id': 'g1', 'title': 'A', 'order': 1000},
          {'id': 'g2', 'title': 'B', 'order': 2000},
        ],
      );

      final out = await build().getAllGoalsOnce();
      expect(out, hasLength(2));

      final sql =
          verify(
                () => container.query(
                  captureAny<String>(),
                  parameters: any<Map<String, Object?>>(named: 'parameters'),
                  partitionKey: any<Object?>(named: 'partitionKey'),
                ),
              ).captured.single
              as String;
      expect(sql, contains('SELECT * FROM c'));
    });
  });

  group('createGoalWithFields', () {
    test('stores all provided fields and returns a non-empty id', () async {
      when(
        () => container.query(
          any<String>(),
          parameters: any<Map<String, Object?>>(named: 'parameters'),
          partitionKey: any<Object?>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <Map<String, dynamic>>[]);
      when(
        () => container.create(
          any<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <String, dynamic>{});

      final id = await build().createGoalWithFields(
        title: 'Lists',
        description: 'Working with lists',
        parentId: 'parent-1',
        order: 3000,
        optional: true,
        teachingTips: ['try a list comp'],
        allowChains: true,
      );

      expect(id, isNotEmpty);

      final captured =
          verify(
                () => container.create(
                  captureAny<Map<String, Object?>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as Map<String, Object?>;
      expect(captured['title'], 'Lists');
      expect(captured['description'], 'Working with lists');
      expect(captured['parentId'], 'parent-1');
      expect(captured['order'], 3000);
      expect(captured['optional'], true);
      expect(captured['teachingTips'], ['try a list comp']);
      expect(captured['allowChains'], true);
      expect(captured['objectives'], isEmpty);
      expect(captured['type'], _pk);
    });
  });

  group('kind, the concept marking (#315)', () {
    void stubWrites() {
      when(
        () => container.create(
          any<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <String, dynamic>{});
      when(
        () => container.upsert(
          any<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <String, dynamic>{});
    }

    Map<String, Object?> created() =>
        verify(
              () => container.create(
                captureAny<Map<String, Object?>>(),
                partitionKey: any<Object>(named: 'partitionKey'),
              ),
            ).captured.single
            as Map<String, Object?>;

    Map<String, Object?> upserted() =>
        verify(
              () => container.upsert(
                captureAny<Map<String, Object?>>(),
                partitionKey: any<Object>(named: 'partitionKey'),
              ),
            ).captured.single
            as Map<String, Object?>;

    Map<String, dynamic> stored({String? kind, String? contentId}) => {
      'id': 'sg',
      'type': _pk,
      'title': 'Lussen',
      'parentId': 'root',
      'order': 1000,
      'contentId': contentId,
      if (kind != null) 'kind': kind,
    };

    test('createGoalWithFields writes the kind it is given', () async {
      stubWrites();
      await build().createGoalWithFields(
        title: 'Lussen',
        parentId: 'root',
        order: 1000,
        kind: 'concept',
      );
      expect(created()['kind'], 'concept');
    });

    test('createGoalWithFields writes no kind when it is given none', () async {
      stubWrites();
      await build().createGoalWithFields(title: 'Lussen', order: 1000);
      expect(created().containsKey('kind'), isFalse);
    });

    test('upsertGoalWithFields without a kind keeps the kind of the stored '
        'doc', () async {
      stubWrites();
      stubReadReturns({'sg': stored(kind: 'concept', contentId: 'les-1')});
      await build().upsertGoalWithFields(
        id: 'sg',
        title: 'Lussen v2',
        parentId: 'root',
        order: 1000,
      );
      final doc = upserted();
      expect(doc['kind'], 'concept');
      expect(doc['title'], 'Lussen v2');
      expect(doc['contentId'], 'les-1', reason: 'the lesson link stays too');
    });

    test('upsertGoalWithFields keeps the stored kind when the caller passes '
        'a contentId', () async {
      stubWrites();
      stubReadReturns({'sg': stored(kind: 'concept', contentId: 'les-1')});
      await build().upsertGoalWithFields(
        id: 'sg',
        title: 'Lussen',
        parentId: 'root',
        order: 1000,
        contentId: 'les-2',
      );
      final doc = upserted();
      expect(doc['kind'], 'concept');
      expect(doc['contentId'], 'les-2');
    });

    test('upsertGoalWithFields writes the kind it is given on a stored doc '
        'without one', () async {
      stubWrites();
      stubReadReturns({'sg': stored()});
      await build().upsertGoalWithFields(
        id: 'sg',
        title: 'Lussen',
        parentId: 'root',
        order: 1000,
        kind: 'concept',
      );
      expect(upserted()['kind'], 'concept');
    });

    test('upsertGoalWithFields writes the kind it is given on a new '
        'doc', () async {
      stubWrites();
      stubReadReturns({});
      await build().upsertGoalWithFields(
        id: 'new',
        title: 'Nieuw',
        parentId: 'root',
        order: 2000,
        kind: 'concept',
      );
      expect(upserted()['kind'], 'concept');
    });

    test('upsertGoalWithFields writes no kind when neither the caller nor '
        'the stored doc has one', () async {
      stubWrites();
      stubReadReturns({'sg': stored()});
      await build().upsertGoalWithFields(
        id: 'sg',
        title: 'Lussen',
        parentId: 'root',
        order: 1000,
      );
      expect(upserted().containsKey('kind'), isFalse);
    });
  });

  group('update methods (_patch)', () {
    void stubReadAndReplace(String id) {
      when(
        () => container.read(
          id,
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer(
        (_) async => {
          'id': id,
          'type': _pk,
          'title': 'Old title',
          'parentId': null,
          'order': 1000,
          'teachingTips': const <String>[],
          'allowChains': false,
          'objectives': const <Map<String, dynamic>>[],
        },
      );
      when(
        () => container.replace(
          any<String>(),
          any<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => <String, dynamic>{});
    }

    test('updateTitle patches the title field', () async {
      stubReadAndReplace('g1');
      await build().updateTitle('g1', 'New title');

      final captured = verify(
        () => container.replace(
          captureAny<String>(),
          captureAny<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).captured;
      expect(captured[0], 'g1');
      expect((captured[1] as Map)['title'], 'New title');
    });

    test('updateTeachingTips patches the teachingTips field', () async {
      stubReadAndReplace('g1');
      await build().updateTeachingTips('g1', ['hint a', 'hint b']);

      final captured = verify(
        () => container.replace(
          captureAny<String>(),
          captureAny<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).captured;
      expect((captured[1] as Map)['teachingTips'], ['hint a', 'hint b']);
    });

    test('updateAllowChains patches the allowChains field', () async {
      stubReadAndReplace('g1');
      await build().updateAllowChains('g1', true);

      final captured = verify(
        () => container.replace(
          captureAny<String>(),
          captureAny<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).captured;
      expect((captured[1] as Map)['allowChains'], true);
    });

    group('updateObjectives (#313)', () {
      void stubSubgoal() {
        when(
          () => container.read(
            'sg',
            partitionKey: any<Object>(named: 'partitionKey'),
          ),
        ).thenAnswer(
          (_) async => {
            'id': 'sg',
            'type': _pk,
            'title': 'Lussen',
            'parentId': 'root',
            'order': 1000,
            'kind': 'concept',
            'teachingTips': const <String>['tip'],
            'objectives': [
              {
                'id': 'lo-a',
                'statement': 'A',
                'kind': 'apply',
                'weight': 1.0,
                'optional': false,
                'since': '2026-09',
              },
              {
                'id': 'lo-b',
                'statement': 'B',
                'kind': 'recall',
                'weight': 0.5,
                'optional': true,
              },
            ],
          },
        );
        when(
          () => container.replace(
            any<String>(),
            any<Map<String, Object?>>(),
            partitionKey: any<Object>(named: 'partitionKey'),
          ),
        ).thenAnswer((_) async => <String, dynamic>{});
      }

      Map<dynamic, dynamic> replaced() =>
          verify(
                () => container.replace(
                  'sg',
                  captureAny<Map<String, Object?>>(),
                  partitionKey: any<Object>(named: 'partitionKey'),
                ),
              ).captured.single
              as Map;

      test('writes the edited fields, keeps the fields of an objective it '
          'does not edit, and leaves the rest of the doc', () async {
        stubSubgoal();
        final written = await build().updateObjectives('sg', const [
          LearningObjective(
            id: 'lo-a',
            statement: 'A, beter',
            kind: LoKind.reason,
            weight: 2,
            optional: true,
          ),
        ]);

        expect(written, isTrue);
        final doc = replaced();
        expect(doc['objectives'], [
          {
            'id': 'lo-a',
            'statement': 'A, beter',
            'kind': 'reason',
            'weight': 2.0,
            'optional': true,
            'since': '2026-09',
          },
          // Not in the list: as stored.
          {
            'id': 'lo-b',
            'statement': 'B',
            'kind': 'recall',
            'weight': 0.5,
            'optional': true,
          },
        ]);
        expect(doc['kind'], 'concept', reason: 'the concept marking stays');
        expect(doc['title'], 'Lussen');
        expect(doc['teachingTips'], ['tip']);
      });

      test('never adds, drops or reorders an objective: ids and order are '
          'the stored ones', () async {
        stubSubgoal();
        await build().updateObjectives('sg', const [
          LearningObjective(
            id: 'lo-new',
            statement: 'Nieuw',
            kind: LoKind.apply,
          ),
          LearningObjective(
            id: 'lo-b',
            statement: 'B, beter',
            kind: LoKind.recall,
            weight: 0.5,
            optional: true,
          ),
        ]);

        final objectives = replaced()['objectives'] as List;
        expect(
          [for (final o in objectives) (o as Map)['id']],
          ['lo-a', 'lo-b'],
        );
        expect((objectives[0] as Map)['statement'], 'A');
        expect((objectives[1] as Map)['statement'], 'B, beter');
      });

      test('writes nothing when the doc is missing', () async {
        when(
          () => container.read(
            any<String>(),
            partitionKey: any<Object>(named: 'partitionKey'),
          ),
        ).thenAnswer((_) async => null);

        expect(await build().updateObjectives('gone', const []), isFalse);
        verifyNever(
          () => container.replace(
            any<String>(),
            any<Map<String, Object?>>(),
            partitionKey: any<Object>(named: 'partitionKey'),
          ),
        );
      });
    });

    test('patch is a no-op when the doc is missing', () async {
      when(
        () => container.read(
          any<String>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      ).thenAnswer((_) async => null);

      await build().updateTitle('gone', 'anything');
      verifyNever(
        () => container.replace(
          any<String>(),
          any<Map<String, Object?>>(),
          partitionKey: any<Object>(named: 'partitionKey'),
        ),
      );
    });
  });
}
