// #356 — the werktraject on the teacher's pages. With a werktraject, Goals
// (its root pane), Lesson content, Questions and Milestones show only the
// root goals of that traject, in the traject's order; "Alle doelen" shows
// every root goal by `order`, also the one in no traject. In Goals a new
// root goal goes at the end of the werktraject and a drag reorders the
// traject, not `order`. Milestones lists the werktraject's milestones and a
// new one belongs to it.
//
// Each page mounted alone over the real services on an in-memory Cosmos,
// with the werktraject chosen as the top bar's picker chooses it.

import 'package:ai_tutor_python/features/goals/root_pane.dart';
import 'package:ai_tutor_python/features/lesson_content/lesson_content_page.dart';
import 'package:ai_tutor_python/features/milestones/milestones_page.dart';
import 'package:ai_tutor_python/features/questions/questions_page.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/traject/werktraject.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      'objectives': [
        if (of != null)
          {
            'id': 'lo-$id',
            'statement': 'Objective of $title',
            'kind': 'apply',
            'weight': 1.0,
            'optional': false,
          },
      ],
      'contentId': of == null ? null : id,
    };

/// By `order`: Basics, Loops, Strings and Extra, which is in no traject.
/// Each has one subgoal.
List<Map<String, dynamic>> _goals() => [
  _goal('r1', 'Basics', 1000),
  _goal('s1', 'Print', 1000, of: 'r1'),
  _goal('r2', 'Loops', 2000),
  _goal('s2', 'For loops', 1000, of: 'r2'),
  _goal('r3', 'Strings', 3000),
  _goal('s3', 'Slicing', 1000, of: 'r3'),
  _goal('r4', 'Extra', 4000),
  _goal('s4', 'Bonus', 1000, of: 'r4'),
];

const _roots = ['Basics', 'Loops', 'Strings', 'Extra'];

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

Map<String, dynamic> _content(String id) => {
  'id': id,
  'type': 'content',
  'title': 'Lesson $id',
  'body': '<p>$id</p>',
};

Map<String, dynamic> _question(String subgoalId) => {
  'id': '${subgoalId}_q',
  'type': 'question',
  'subgoalId': subgoalId,
  'rootGoalId': 'r1',
  'targetLOIds': ['lo-$subgoalId'],
  'questionType': 'writeCodeQuestion',
  'difficulty': 'medium',
  'language': 'nl',
  'payload': {'type': 'write_code', 'prompt': 'Schrijf code.'},
  'model': 'gpt-5-mini',
  'createdAt': '2026-09-20T10:00:00.000Z',
  'askedCount': 1,
  'answeredCount': 1,
  'correctCount': 1,
  'optionFeedback': const <Map<String, String>>[],
  'status': 'active',
};

Map<String, dynamic> _milestone(String id, String title, {String? traject}) => {
  'id': id,
  'type': 'milestone',
  'title': title,
  'periodStart': '2026-09-01T00:00:00.000Z',
  'dueAt': '2027-01-20T00:00:00.000Z',
  'expectedDifficulty': 'medium',
  'subgoalIds': ['s1'],
  'coreLoKeys': const <String>[],
  'trajectId': ?traject,
};

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late InMemoryCosmosClient cosmos;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Mounts [page] with the werktraject [werktraject] chosen on this device
  /// (`null`: "Alle doelen").
  Future<void> mount(
    WidgetTester tester,
    Widget page, {
    String? werktraject,
  }) async {
    SharedPreferences.setMockInitialValues({
      kWerktrajectPrefsKey: ?werktraject,
    });
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    cosmos = InMemoryCosmosClient({
      'goals': InMemoryCosmos(_goals()),
      'config': InMemoryCosmos([_trajecten()]),
      'content': InMemoryCosmos([
        for (final s in ['s1', 's2', 's3', 's4']) _content(s),
      ]),
      'questions': InMemoryCosmos([
        for (final s in ['s1', 's2', 's3', 's4']) _question(s),
      ]),
      'milestones': InMemoryCosmos([
        _milestone('m1', 'Kerst'),
        _milestone('m2', 'Examen januari', traject: 'examen'),
      ]),
    })..install();
    await tester.pumpWidget(
      ProviderScope(
        // The polled lists are read for someone signed in (#345).
        overrides: [signedInProvider.overrideWithValue(true)],
        child: localizedTestApp(Scaffold(body: page)),
      ),
    );
    await settle(tester);
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

  Future<void> choose(WidgetTester tester, String? id) async {
    await containerOf(tester)
        .read(werktrajectChoiceProvider.notifier)
        .choose(id);
    await settle(tester);
  }

  /// Which of [titles] are on screen, top to bottom.
  List<String> shown(WidgetTester tester, List<String> titles) {
    final found = [
      for (final t in titles)
        if (find.text(t).evaluate().isNotEmpty) t,
    ];
    double top(String t) => tester.getTopLeft(find.text(t).first).dy;
    return found..sort((a, b) => top(a).compareTo(top(b)));
  }

  List<dynamic> storedRoots(String id) =>
      ((cosmos['config']['trajecten']!['trajecten'] as List).firstWhere(
            (t) => (t as Map)['id'] == id,
          ) as Map)['rootGoalIds']
          as List;

  group('Goals', () {
    Widget rootPane() => Consumer(
      builder: (context, ref, _) =>
          RootPane(rootsAsync: ref.read(goalsServiceProvider).streamRoots!),
    );

    testWidgets('shows the root goals of the werktraject in its order; '
        '"Alle doelen" shows every one by order', (tester) async {
      await mount(tester, rootPane(), werktraject: 'examen');
      expect(shown(tester, _roots), ['Strings', 'Basics']);

      await choose(tester, null);
      expect(shown(tester, _roots), _roots);

      await choose(tester, 'standaard');
      expect(shown(tester, _roots), ['Basics', 'Loops', 'Strings']);
    });

    testWidgets('a new root goal goes at the end of the werktraject; a drag '
        'reorders the traject, not order', (tester) async {
      await mount(tester, rootPane(), werktraject: 'examen');

      await tester.enterText(find.byType(TextField), 'Functions');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);

      final made = cosmos['goals'].docs.values.firstWhere(
        (d) => d['title'] == 'Functions',
      );
      expect(made['parentId'], isNull);
      expect(storedRoots('examen'), ['r3', 'r1', made['id']]);
      // Only that traject: the default one does not get it.
      expect(storedRoots('standaard'), ['r1', 'r2', 'r3']);
      expect(shown(tester, [..._roots, 'Functions']), [
        'Strings',
        'Basics',
        'Functions',
      ]);

      // Basics above Strings, by its handle.
      final handle = find.descendant(
        of: find.ancestor(
          of: find.text('Basics'),
          matching: find.byType(ListTile),
        ),
        matching: find.byIcon(Icons.drag_handle),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(const Offset(0, -4));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      await settle(tester);

      expect(storedRoots('examen'), ['r1', 'r3', made['id']]);
      expect(shown(tester, _roots), ['Basics', 'Strings']);
      // `order` is the path of "Alle doelen": unchanged.
      expect(cosmos['goals']['r1']!['order'], 1000);
      expect(cosmos['goals']['r3']!['order'], 3000);
    });
  });

  testWidgets('Lesson content shows the root goals of the werktraject; "Alle '
      'doelen" shows every one', (tester) async {
    await mount(tester, const LessonContentPage(), werktraject: 'examen');
    expect(shown(tester, _roots), ['Strings', 'Basics']);
    expect(find.text('EXAMENCOMMISSIE'), findsOneWidget);
    expect(find.text('For loops'), findsNothing);

    await choose(tester, null);
    expect(shown(tester, _roots), _roots);
    expect(find.text('ALL GOALS'), findsOneWidget);
  });

  testWidgets('Questions shows the root goals of the werktraject; "Alle '
      'doelen" shows every one', (tester) async {
    await mount(tester, const QuestionsPage(), werktraject: 'examen');
    final upper = [for (final t in _roots) t.toUpperCase()];
    expect(shown(tester, upper), ['STRINGS', 'BASICS']);
    expect(find.byKey(const Key('questions-subgoal-s2')), findsNothing);

    await choose(tester, null);
    expect(shown(tester, upper), upper);
  });

  testWidgets('Milestones lists the milestones of the werktraject and offers '
      'its root goals; a new milestone belongs to it', (tester) async {
    await mount(tester, const MilestonesPage(), werktraject: 'examen');
    Finder row(String id) => find.byKey(Key('milestone-row-$id'));

    expect(row('m2'), findsOneWidget);
    expect(row('m1'), findsNothing);

    await tester.tap(find.text('New milestone'));
    await settle(tester);
    expect(shown(tester, _roots), ['Strings', 'Basics']);
    await tester.enterText(
      find.byKey(const Key('milestone-title')),
      'Examen juni',
    );
    await tester.enterText(
      find.byKey(const Key('milestone-due-at')),
      '2027-06-20',
    );
    await tester.tap(find.byKey(const Key('milestone-subgoal-s3')));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('milestone-save')));
    await tester.tap(find.byKey(const Key('milestone-save')));
    await settle(tester);
    final saved = cosmos['milestones'].docs.values.firstWhere(
      (d) => d['title'] == 'Examen juni',
    );
    expect(saved['trajectId'], 'examen');
    expect(saved['subgoalIds'], ['s3']);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(row(saved['id'] as String), findsOneWidget);

    // The default traject: the milestones without a traject.
    await choose(tester, 'standaard');
    expect(row('m1'), findsOneWidget);
    expect(row('m2'), findsNothing);
    expect(row(saved['id'] as String), findsNothing);

    // "Alle doelen": every milestone, every root goal.
    await choose(tester, null);
    expect(row('m1'), findsOneWidget);
    expect(row('m2'), findsOneWidget);
    await tester.tap(row('m1'));
    await settle(tester);
    expect(shown(tester, _roots), _roots);
  });
}
