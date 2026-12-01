// End-to-end (#356): the teacher makes a traject, gives a class that
// traject, and a student of that class sees only that traject on the
// learning path.
//
// The school has three root goals, by `order` "Basics", "Loops", "Strings",
// and no trajecten yet. The class 6XY has Sam in it.
//
//   1. Tracks: the default traject holds every root goal. The teacher makes
//      "Examencommissie" and puts "Strings" and then "Basics" in it — the
//      first change stores the default traject with it.
//   2. Classes: 6XY follows "Examencommissie" (its `trajectId`).
//   3. Students: Sam's traject is "Examencommissie", through the class, and
//      the traject filter keeps him there and leaves him out of the default
//      traject.
//   4. Goals: with "Examencommissie" as werktraject, picked in the top bar,
//      the root goals are "Strings" and "Basics", in that order; "All goals"
//      shows "Loops" again.
//   5. Sam signs in on the database the teacher left: the learning path
//      shows "Strings" and "Basics", in that order, and no "Loops".
//
// Real app, real navigation, real pages and top bar over the harness's
// in-memory Cosmos, real 5 s polls; the student's app is a second boot over
// the `config` docs the teacher's app wrote. No model call is made.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/traject_teacher.dart -d windows

import 'package:ai_tutor_python/features/progress/widgets/leerpad_card.dart';
import 'package:ai_tutor_python/features/trajecten/trajecten_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/app_harness.dart';
import '../harness/seed.dart';

/// "Loops" and "Strings" after the seeded "Basics" (r1), each with a
/// subgoal.
List<Map<String, dynamic>> _moreGoals() => [
  goalDoc(id: 'rl', title: 'Loops', order: 2000),
  goalDoc(
    id: 'l1',
    title: 'For loops',
    parentId: 'rl',
    order: 1000,
    objectives: [objective('lo-for', 'Repeat with for')],
  ),
  goalDoc(id: 'rs', title: 'Strings', order: 3000),
  goalDoc(
    id: 't1',
    title: 'Slicing',
    parentId: 'rs',
    order: 1000,
    objectives: [objective('lo-slice', 'Take part of a text')],
  ),
];

Map<String, dynamic> _sam() => {
  ...accountDoc(studentIdentity),
  'className': '6XY',
};

const Map<String, dynamic> _classes = {
  'id': 'classes',
  'type': 'config',
  'classes': [
    {'name': '6XY', 'lessons': []},
  ],
};

/// Pumps a dropdown's or a menu's open/close animation through.
Future<void> _animate(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the teacher makes a traject and gives a class it; a student '
      'of that class sees only that traject on the learning path', (
    tester,
  ) async {
    final teacher = AppHarness(
      identity: teacherIdentity,
      extraDocs: {
        'accounts': [_sam()],
        'goals': _moreGoals(),
        'config': [_classes],
      },
    );
    await teacher.boot(tester);
    final config = teacher.cosmos['config'];

    // 1. Tracks: a new traject with "Strings", then "Basics".
    await tester.tap(find.byTooltip('Tracks'));
    await pumpUntilFound(tester, find.byType(TrajectenPage));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('traject-row-standaard')),
    );
    expect(config['trajecten'], isNull);

    await tester.tap(find.byKey(const Key('trajecten-new')));
    await pumpUntilFound(tester, find.byKey(const Key('traject-name-input')));
    await tester.enterText(
      find.byKey(const Key('traject-name-input')),
      'Examencommissie',
    );
    await tester.tap(find.byKey(const Key('traject-name-save')));
    await pumpUntil(
      tester,
      () => config['trajecten'] != null,
      reason: 'the new traject was never stored',
    );
    List<Map<String, dynamic>> trajecten() => [
      for (final t in config['trajecten']!['trajecten'] as List)
        Map<String, dynamic>.from(t as Map),
    ];
    final examenId = trajecten().last['id'] as String;
    expect(trajecten().map((t) => t['name']), ['Standaard', 'Examencommissie']);
    expect(trajecten().first['rootGoalIds'], ['r1', 'rl', 'rs']);
    await pumpUntilFound(
      tester,
      find.text('This track has no root goals yet.'),
    );

    for (final id in ['rs', 'r1']) {
      await tester.tap(find.byKey(const Key('traject-add-goal')));
      await _animate(tester);
      await pumpUntilFound(tester, find.byKey(Key('traject-add-goal-$id')));
      await tester.tap(find.byKey(Key('traject-add-goal-$id')));
      await _animate(tester);
      await pumpUntil(
        tester,
        () => (trajecten().last['rootGoalIds'] as List).contains(id),
        reason: 'root goal $id never went into the traject',
      );
    }
    expect(trajecten().last['rootGoalIds'], ['rs', 'r1']);
    await pumpUntilFound(
      tester,
      find.byKey(const Key('traject-goal-alsoIn-rs')),
    );
    expect(tester.takeException(), isNull);

    // 2. Classes: 6XY follows it.
    await tester.tap(find.byTooltip('Classes'));
    await pumpUntilFound(tester, find.byKey(const Key('class-row-6XY')));
    await tester.tap(find.byKey(const Key('class-row-6XY')));
    await pumpUntilFound(tester, find.byKey(const Key('class-traject')));
    await tester.tap(find.byKey(const Key('class-traject')));
    await _animate(tester);
    await tester.tap(find.text('Examencommissie').last);
    await _animate(tester);
    Map<String, dynamic> classOf(String name) => Map<String, dynamic>.from(
      (config['classes']!['classes'] as List).firstWhere(
        (c) => (c as Map)['name'] == name,
      ) as Map,
    );
    await pumpUntil(
      tester,
      () => classOf('6XY')['trajectId'] == examenId,
      reason: '6XY never got the traject',
    );

    // 3. Students: Sam follows it through his class.
    await tester.tap(find.byTooltip('Students'));
    final samTraject = find.byKey(Key('traject-cell-$kStudentUid'));
    await pumpUntil(
      tester,
      () =>
          samTraject.evaluate().isNotEmpty &&
          tester.widget<Text>(samTraject).data == 'Examencommissie',
      reason: "Sam's traject never showed",
    );
    await tester.tap(find.byKey(const Key('traject-filter')));
    await _animate(tester);
    await tester.tap(find.text('Standaard').last);
    await _animate(tester);
    await pumpUntilGone(tester, samTraject);
    await tester.tap(find.byKey(const Key('traject-filter')));
    await _animate(tester);
    await tester.tap(find.text('Examencommissie').last);
    await _animate(tester);
    await pumpUntilFound(tester, samTraject);

    // 4. Goals with the werktraject from the top bar.
    await tester.tap(find.byTooltip('Goals'));
    await pumpUntilFound(tester, find.byKey(const Key('werktraject-picker')));
    await pumpUntilFound(tester, find.text('Loops'));
    await tester.tap(find.byKey(const Key('werktraject-picker')));
    await _animate(tester);
    await tester.tap(find.text('Examencommissie').last);
    await _animate(tester);
    await pumpUntilGone(tester, find.text('Loops'));
    double top(String title) => tester.getTopLeft(find.text(title).first).dy;
    expect(top('Strings'), lessThan(top('Basics')));
    await tester.tap(find.byKey(const Key('werktraject-picker')));
    await _animate(tester);
    await tester.tap(find.text('All goals').last);
    await _animate(tester);
    await pumpUntilFound(tester, find.text('Loops'));
    expect(top('Basics'), lessThan(top('Loops')));
    expect(top('Loops'), lessThan(top('Strings')));
    expect(tester.takeException(), isNull);

    // What the teacher's app left in `config`, for the student's app.
    final written = [
      for (final id in ['classes', 'trajecten']) Map.of(config[id]!),
    ];
    await teacher.dispose(tester);

    // 5. Sam, on the same database.
    final student = AppHarness(
      extraDocs: {
        'accounts': [_sam()],
        'goals': _moreGoals(),
        'config': written,
      },
    );
    await student.boot(tester);
    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadCard));
    final roots = [
      for (final card in tester.widgetList<LeerpadCard>(
        find.byType(LeerpadCard, skipOffstage: false),
      ))
        card.root.id,
    ];
    expect(roots, ['rs', 'r1']);
    expect(find.text('Loops'), findsNothing);
    expect(tester.takeException(), isNull);

    await student.dispose(tester);
  });
}
