// The Trajecten page (#356), mounted alone over the real TrajectenService,
// ClassesService and GoalsService on an in-memory Cosmos: making a traject,
// putting root goals in it and dragging them into another order; a root
// goal shared with another traject says so; a traject a class follows
// cannot be removed, the default one never; a school without trajecten sees
// its default traject with every root goal, and the first change stores it.

import 'package:ai_tutor_python/features/trajecten/trajecten_page.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/classes/classes_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';
import '../../helpers/localization.dart';

Map<String, dynamic> _goal(String id, String title, int order, {String? of}) =>
    {
      'id': id,
      'type': 'goal',
      'title': title,
      'parentId': of,
      'order': order,
      'optional': false,
      'teachingTips': const <String>[],
      'allowChains': false,
      'objectives': const <Map<String, dynamic>>[],
      'contentId': null,
    };

/// Three root goals by `order`: Basics, Loops, Strings, each with a subgoal.
List<Map<String, dynamic>> _goals() => [
  _goal('r1', 'Basics', 1000),
  _goal('s1', 'Print', 1000, of: 'r1'),
  _goal('r2', 'Loops', 2000),
  _goal('s2', 'For loops', 1000, of: 'r2'),
  _goal('r3', 'Strings', 3000),
  _goal('s3', 'Slicing', 1000, of: 'r3'),
];

const _global = {'id': 'global', 'type': 'config', 'Model': 'gpt-4o'};

Map<String, dynamic> _classes({String? trajectId}) => {
  'id': 'classes',
  'type': 'config',
  'classes': [
    {'name': '6EWI', 'lessons': []},
    {'name': '6XY', 'lessons': [], 'trajectId': ?trajectId},
  ],
};

Map<String, dynamic> _trajecten() => {
  'id': 'trajecten',
  'type': 'config',
  'defaultTrajectId': 'standaard',
  'trajecten': [
    {
      'id': 'standaard',
      'name': 'Standaard',
      'rootGoalIds': ['r1', 'r2', 'r3'],
    },
    {
      'id': 'examen',
      'name': 'Examencommissie',
      'rootGoalIds': ['r3', 'r1'],
    },
  ],
};

void main() {
  late InMemoryCosmosClient cosmos;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> mount(
    WidgetTester tester,
    List<Map<String, dynamic>> config,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    cosmos = InMemoryCosmosClient({
      'goals': InMemoryCosmos(_goals()),
      'config': InMemoryCosmos(config),
    })..install();
    await tester.pumpWidget(
      ProviderScope(
        // The polled lists are read for someone signed in (#345).
        overrides: [signedInProvider.overrideWithValue(true)],
        child: localizedTestApp(const Scaffold(body: TrajectenPage())),
      ),
    );
    await settle(tester);
  }

  List<Map<String, dynamic>> stored() => [
    for (final t in cosmos['config']['trajecten']!['trajecten'] as List)
      Map<String, dynamic>.from(t as Map),
  ];

  List<dynamic> storedRoots(String name) =>
      stored().firstWhere((t) => t['name'] == name)['rootGoalIds'] as List;

  /// The root goals in the editor, top to bottom.
  List<String> shownGoals(WidgetTester tester) {
    final tiles = tester
        .widgetList<ListTile>(
          find.descendant(
            of: find.byKey(const Key('traject-goals')),
            matching: find.byType(ListTile),
          ),
        )
        .toList();
    final entries = [
      for (final t in tiles)
        ((t.title! as Text).data!, tester.getTopLeft(find.byWidget(t)).dy),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final e in entries) e.$1];
  }

  Future<void> addGoal(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(const Key('traject-add-goal')));
    await settle(tester);
    await tester.tap(find.byKey(Key('traject-add-goal-$id')));
    await settle(tester);
  }

  /// Drags the handle of root goal [id] by [dy] and lets the drop finish.
  Future<void> drag(WidgetTester tester, String id, double dy) async {
    final handle = find.descendant(
      of: find.byKey(ValueKey('traject-goal-$id')),
      matching: find.byIcon(Icons.drag_handle),
    );
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    // In small steps, so the list opens the gap under the pointer as it
    // does for a real drag.
    const steps = 20;
    for (var i = 0; i < steps; i++) {
      await gesture.moveBy(Offset(0, dy / steps));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await settle(tester);
  }

  IconButton deleteButton(WidgetTester tester) =>
      tester.widget<IconButton>(find.byKey(const Key('traject-delete')));

  testWidgets('a school without trajecten sees its default traject with '
      'every root goal; a new traject gets root goals added and dragged into '
      'another order', (tester) async {
    await mount(tester, [_global, _classes()]);

    // Nothing stored yet: the default traject, as the students follow it.
    expect(cosmos['config']['trajecten'], isNull);
    expect(
      find.descendant(
        of: find.byKey(const Key('traject-row-standaard')),
        matching: find.text('3 root goals · 2 classes · default'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('trajecten-new')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const Key('traject-name-input')),
      ' Examencommissie ',
    );
    await tester.tap(find.byKey(const Key('traject-name-save')));
    await settle(tester);

    // The first write stores the default traject with it.
    expect(stored().map((t) => t['name']), ['Standaard', 'Examencommissie']);
    expect(storedRoots('Standaard'), ['r1', 'r2', 'r3']);
    expect(storedRoots('Examencommissie'), isEmpty);
    // The new one is open on the right.
    expect(
      tester.widget<Text>(find.byKey(const Key('traject-editor-name'))).data,
      'Examencommissie',
    );
    expect(find.text('This track has no root goals yet.'), findsOneWidget);
    expect(find.text('No class follows this track.'), findsOneWidget);

    await addGoal(tester, 'r3');
    await addGoal(tester, 'r1');
    expect(storedRoots('Examencommissie'), ['r3', 'r1']);
    expect(shownGoals(tester), ['Strings', 'Basics']);
    // Shared with the default traject: one goal, so the page says so.
    expect(
      tester.widget<Text>(find.byKey(const Key('traject-goal-alsoIn-r3'))).data,
      'Also in: Standaard',
    );
    // Only what is not in it yet is offered.
    await tester.tap(find.byKey(const Key('traject-add-goal')));
    await settle(tester);
    expect(find.byKey(const Key('traject-add-goal-r2')), findsOneWidget);
    expect(find.byKey(const Key('traject-add-goal-r1')), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);

    // Basics above Strings: dragged by its handle.
    await drag(tester, 'r1', -60);
    expect(storedRoots('Examencommissie'), ['r1', 'r3']);
    expect(shownGoals(tester), ['Basics', 'Strings']);
    // The default traject keeps its own order.
    expect(storedRoots('Standaard'), ['r1', 'r2', 'r3']);

    await tester.tap(find.byKey(const Key('traject-goal-remove-r3')));
    await settle(tester);
    expect(storedRoots('Examencommissie'), ['r1']);
    expect(storedRoots('Standaard'), ['r1', 'r2', 'r3']);
  });

  testWidgets('a traject a class follows cannot be removed; once no class '
      'follows it, it can; the default traject never', (tester) async {
    await mount(tester, [_global, _classes(trajectId: 'examen'), _trajecten()]);

    await tester.tap(find.byKey(const Key('traject-row-examen')));
    await settle(tester);
    expect(find.byKey(const Key('traject-class-6XY')), findsOneWidget);
    expect(find.byKey(const Key('traject-class-6EWI')), findsNothing);
    expect(deleteButton(tester).onPressed, isNull);
    expect(
      find.byTooltip('Only a track no class follows can be removed'),
      findsOneWidget,
    );

    // The default traject: every class without a traject of its own.
    await tester.tap(find.byKey(const Key('traject-row-standaard')));
    await settle(tester);
    expect(find.byKey(const Key('traject-default-note')), findsOneWidget);
    expect(find.byKey(const Key('traject-class-6EWI')), findsOneWidget);
    expect(deleteButton(tester).onPressed, isNull);
    expect(
      find.byTooltip('The default track cannot be removed'),
      findsOneWidget,
    );

    // 6XY goes back to the default traject (on the Classes page).
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TrajectenPage)),
    );
    await container
        .read(classesServiceProvider.notifier)
        .setTrajectId('6XY', null);
    await tester.tap(find.byKey(const Key('traject-row-examen')));
    await settle(tester);
    expect(find.text('No class follows this track.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('traject-delete')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('traject-delete-confirm')));
    await settle(tester);
    expect(stored().map((t) => t['id']), ['standaard']);
    expect(find.byKey(const Key('traject-row-examen')), findsNothing);
    // The rest of `config` is left alone.
    expect(cosmos['config']['global'], _global);
  });

  testWidgets('a rename keeps the id, and a name another traject has is '
      'refused', (tester) async {
    await mount(tester, [_global, _classes(trajectId: 'examen'), _trajecten()]);

    await tester.tap(find.byKey(const Key('traject-row-examen')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('traject-rename')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const Key('traject-name-input')),
      'standaard',
    );
    await tester.tap(find.byKey(const Key('traject-name-save')));
    await settle(tester);
    expect(find.text('There already is a track Standaard.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('traject-name-input')),
      'Examen 2027',
    );
    await tester.tap(find.byKey(const Key('traject-name-save')));
    await settle(tester);
    expect(stored()[1], {
      'id': 'examen',
      'name': 'Examen 2027',
      'rootGoalIds': ['r3', 'r1'],
    });
    // The class follows it under its new name.
    expect(find.byKey(const Key('traject-class-6XY')), findsOneWidget);
  });
}
