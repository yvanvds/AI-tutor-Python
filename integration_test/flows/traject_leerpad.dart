// End-to-end (#355): a student follows the traject of their class.
//
// The school has three root goals, by `order` "Basics", "Loops", "Strings".
// The traject "Examencommissie" holds "Strings" and then "Basics" — "Loops"
// is not in it — and the class 6XY follows it. Sam is in 6XY and has not
// started yet.
//
//   1. The learning path shows "Strings" and "Basics", in that order, and
//      no "Loops".
//   2. "Continue" starts on "Slicing", the first subgoal of "Strings": the
//      walk to the next subgoal reads the traject, where the path by
//      `order` would start on "Print" of "Basics".
//   3. Its lesson has nothing to page back to: "Basics" and "Loops" come
//      before it by `order`, and both have lessons, but neither is before it
//      in the traject.
//
// The stand-alone app follows the default traject of its bundle: one whose
// default traject is "Strings" then "Basics" shows those two on the
// learning path, without "Loops", and "Continue" starts on "Strings".
//
// Real app, real navigation, real Leerpad and theory view, real
// TutorService → conductor → Cosmos services over the seeded in-memory
// database (school) or the app's own local storage loaded from a bundle
// (stand-alone). No model call is made.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/traject_leerpad.dart -d windows

import 'dart:convert';
import 'dart:io';

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/core/curriculum_bundle.dart';
import 'package:ai_tutor_python/features/auth/local_key_gate_screen.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/progress/widgets/leerpad_card.dart';
import 'package:ai_tutor_python/features/session/modes/explain_view.dart';
import 'package:ai_tutor_python/features/shell/app_shell.dart';
import 'package:ai_tutor_python/features/standalone/standalone_welcome_page.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/lesson/lesson_code_runner.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;

import '../harness/app_harness.dart';
import '../harness/seed.dart';

/// The Python in the live-preview block of each lesson: the runner tells by
/// it which page loaded.
const String kLoopsExampleCode = 'for i in range(3):\n    print(i)';
const String kSlicingExampleCode = 'woord = "Python"\nprint(woord[0:2])';

String lessonBody(String title, String code) =>
    '<h2>$title</h2><pre class="run"><code>$code</code></pre>';

Map<String, dynamic> lessonDoc(String id, String title, String code) => {
  'id': id,
  'type': 'content',
  'title': title,
  'body': lessonBody(title, code),
  'updatedAt': '2026-11-30T10:00:00Z',
};

/// "Loops" and "Strings" after the seeded "Basics" (r1: "Print" with a
/// lesson, "Variables"), each with one subgoal with a lesson.
List<Map<String, dynamic>> moreGoals() => [
  goalDoc(id: 'rl', title: 'Loops', order: 2000),
  goalDoc(
    id: 'l1',
    title: 'For loops',
    parentId: 'rl',
    order: 1000,
    contentId: 'l1',
    objectives: [objective('lo-for', 'Repeat with for')],
  ),
  goalDoc(id: 'rs', title: 'Strings', order: 3000),
  goalDoc(
    id: 't1',
    title: 'Slicing',
    parentId: 'rs',
    order: 1000,
    contentId: 't1',
    objectives: [objective('lo-slice', 'Take part of a text')],
  ),
];

/// `config/trajecten`: the default traject is every goal by `order`, the
/// exam board's "Strings" then "Basics".
Map<String, dynamic> trajectenDoc({String defaultTrajectId = 'standaard'}) => {
  'id': 'trajecten',
  'type': 'config',
  'defaultTrajectId': defaultTrajectId,
  'trajecten': [
    {
      'id': 'standaard',
      'name': 'Standaard',
      'rootGoalIds': ['r1', 'rl', 'rs'],
    },
    {
      'id': 'examen',
      'name': 'Examencommissie',
      'rootGoalIds': ['rs', 'r1'],
    },
  ],
};

/// The root goals of the cards on the learning path, top to bottom.
List<String> cardRoots(WidgetTester tester) => [
  for (final card in tester.widgetList<LeerpadCard>(
    find.byType(LeerpadCard, skipOffstage: false),
  ))
    card.root.id,
];

/// A bundle of three files in [dir]: the goals of the school above, `global`
/// and [trajecten].
void writeBundle(Directory dir, Map<String, dynamic> trajecten) {
  final goals = [
    goalDoc(id: 'r1', title: 'Basics'),
    goalDoc(
      id: 's1',
      title: 'Print',
      parentId: 'r1',
      objectives: [objective('lo-print', 'Use print() to show text')],
    ),
    ...moreGoals(),
  ];
  final config = [
    {'id': 'global', 'type': 'config', 'Model': 'gpt-test'},
    trajecten,
  ];
  void write(String name, Object json) =>
      File(p.join(dir.path, name)).writeAsStringSync(jsonEncode(json));
  write('goals.json', {
    'container': 'goals',
    'partitionKeyField': 'type',
    'docs': goals,
  });
  write('config.json', {
    'container': 'config',
    'partitionKeyField': 'type',
    'docs': config,
  });
  write('manifest.json', {
    'format': kCurriculumBundleFormat,
    'contentVersion': 'traject-flow',
    'exportedAt': '2026-11-30T10:00:00.000000Z',
    'containers': {
      'goals': {'file': 'goals.json', 'count': goals.length},
      'config': {'file': 'config.json', 'count': config.length},
    },
  });
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a student of a class with a traject sees only its root goals, '
      'in its order, starts on its first open goal, and pages back only '
      'within it', (tester) async {
    final harness = AppHarness(
      extraDocs: {
        'accounts': [
          {...accountDoc(studentIdentity), 'className': '6XY'},
        ],
        'goals': moreGoals(),
        'content': [
          lessonDoc('l1', 'For loops', kLoopsExampleCode),
          lessonDoc('t1', 'Slicing', kSlicingExampleCode),
        ],
        'config': [
          trajectenDoc(),
          {
            'id': 'classes',
            'type': 'config',
            'classes': [
              {'name': '6XY', 'lessons': [], 'trajectId': 'examen'},
            ],
          },
        ],
      },
      lessonResults: {
        kLessonExampleCode: const LessonRunResult(stdout: 'Hallo Mira'),
        kLoopsExampleCode: const LessonRunResult(stdout: '0\n1\n2'),
        kSlicingExampleCode: const LessonRunResult(stdout: 'Py'),
      },
    );
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadCard));
    expect(cardRoots(tester), ['rs', 'r1']);
    expect(find.text('Loops'), findsNothing);
    expect(tester.takeException(), isNull);

    // "Strings" is the goal in progress: its card has "Continue".
    final continueButton = find.text('Continue');
    await pumpUntilFound(tester, continueButton);
    await tester.tap(continueButton);
    await pumpUntilFound(tester, find.byType(ExplainView));

    ({String? root, String? child}) target() {
      final s = harness.container.read(goalSelectionProvider);
      return (root: s.activeRootGoal?.id, child: s.activeChildGoal?.id);
    }

    await pumpUntil(
      tester,
      () =>
          harness.lessonRunner.ran.isNotEmpty &&
          harness.lessonRunner.ran.last == kSlicingExampleCode,
      timeout: const Duration(seconds: 30),
      reason: 'the Slicing lesson never loaded',
    );
    // By `order` the walk would have started on "Print" of "Basics".
    expect(target(), (root: 'rs', child: 't1'));
    // Nothing to page back to: the lessons of "Basics" and "Loops" are not
    // before "Strings" in this traject.
    await pumpUntilFound(tester, find.text('Previous'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<Text>(find.text('Previous')).style!.color,
      isNot(AppColors.fgMute),
      reason: 'Previous pages back to a goal outside the traject',
    );
    await tester.tap(find.text('Previous'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(harness.lessonRunner.ran.last, kSlicingExampleCode);
    expect(harness.lessonRunner.ran, isNot(contains(kLoopsExampleCode)));
    expect(target(), (root: 'rs', child: 't1'));

    await harness.dispose(tester);
  });

  testWidgets('the stand-alone app follows the default traject of its '
      'bundle', (tester) async {
    final data = Directory.systemTemp.createTempSync('ai_tutor_traject_');
    final bundle = Directory.systemTemp.createTempSync('ai_tutor_bundle_');
    addTearDown(() {
      for (final d in [data, bundle]) {
        if (d.existsSync()) d.deleteSync(recursive: true);
      }
    });
    writeBundle(bundle, trajectenDoc(defaultTrajectId: 'examen'));

    final harness = AppHarness(
      appMode: const StandaloneMode(),
      localData: data,
      curriculumBundle: DirectoryCurriculumBundleSource(bundle),
    );
    await harness.boot(tester, waitForShell: false);

    await pumpUntilFound(tester, find.byType(StandaloneWelcomePage));
    await tester.enterText(
      find.byKey(const ValueKey('standalone-welcome-first-name')),
      'Alex',
    );
    await tester.tap(find.byKey(const ValueKey('standalone-welcome-start')));
    await pumpUntilFound(tester, find.byType(LocalKeyGateScreen));
    await tester.enterText(find.byType(TextFormField), 'sk-own-key');
    await tester.tap(find.text('Save key'));
    await pumpUntilFound(tester, find.byType(AppShell));

    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadPage));
    await pumpUntilFound(tester, find.byType(LeerpadCard));
    expect(cardRoots(tester), ['rs', 'r1']);
    expect(find.text('Loops'), findsNothing);
    expect(tester.takeException(), isNull);

    // The key screen's snack may sit over the page for a moment.
    for (var i = 0; i < 60; i++) {
      if (find.byType(SnackBar).evaluate().isEmpty) break;
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Continue'));
    await pumpUntil(
      tester,
      () =>
          harness.container.read(goalSelectionProvider).activeChildGoal?.id ==
          't1',
      reason: 'the stand-alone walk did not start on the default traject',
    );
    expect(
      harness.container.read(goalSelectionProvider).activeRootGoal?.id,
      'rs',
    );

    await harness.dispose(tester);
  });
}
