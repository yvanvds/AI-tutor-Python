// End-to-end (#381): what the app reads of the data the teacher writes
// while nobody does anything, and how an edit still gets through.
//
// Measured on 09-12, an idle signed-in app read about 440 KB every 5 s:
// every lesson and every instruction, changed or not; the explain view, the
// Leerpad and the teacher's pages added every goal, and the app in English
// every translation. Since #381 that data — lessons, instructions, goals,
// translations, milestones, `config/global`, classes, trajecten — is polled
// every five minutes, and a tick asks only whether anything changed: a
// change stamp of the partition, or a read with the doc's ETag that the
// server answers "not modified".
//
// The student, in Dutch and in English, reads the lesson and then looks at
// the Leerpad. Since #387 an idle student screen sends nothing to Cosmos at
// all between five-minute ticks: her progress is not polled (only her own
// app writes it, and every write shows at once), and her account doc and
// her released reports, which the teacher writes, are polled with the
// teacher's data. Not one poll runs on a shorter interval, so nothing can
// go out before the next tick; through 11 s of real time and a minute of
// 5 s ticks, not one request does. A five-minute tick — driven here with
// `debugTickCosmosPolls`, the flow cannot wait five minutes — asks every
// one of those polls once and brings back a few bytes. Then the teacher
// edits the lesson on another machine: the next tick brings the new page.
//
// What the teacher writes on the student's account — the permission to
// use the school's key, the class — reaches her app at that tick too, and
// not on the old 5 s: the local-key gate opens into the app.
//
// The teacher, on this machine, renames a subgoal in the goal editor: the
// list next to it has the new name at once, not at the next tick.
//
// The teacher's pages keep their polls too (#386): with a student's drawer
// open on the Students page, idle, nothing of the teacher's data is read
// between ticks — the goal list in the drawer used to fetch every goal
// again on each round of the drawer's 5 s progress poll. In the goal
// editor, a click on the subgoal that is already open reads nothing of the
// goals; it used to start the polls of the subgoal list and of the editor
// again, each with a full first read.
//
// The numbers are the payloads of the in-memory Cosmos, not HTTP bytes:
// headers come on top (~1 KB per request on the wire). The teacher's live
// views of a student (Students page, drawer) keep their 5 s, each tick a
// change stamp of what they show (#387).
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/authored_polls_idle.dart -d windows

import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/features/account/accounts_page.dart';
import 'package:ai_tutor_python/features/account/detail/student_detail_drawer.dart';
import 'package:ai_tutor_python/features/auth/local_key_gate_screen.dart';
import 'package:ai_tutor_python/features/goals/child_pane.dart';
import 'package:ai_tutor_python/features/goals/editor/goal_form.dart';
import 'package:ai_tutor_python/features/goals/goals_page.dart';
import 'package:ai_tutor_python/features/progress/goal_tile.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/progress/student_progress_list.dart';
import 'package:ai_tutor_python/features/session/modes/explain_view.dart';
import 'package:ai_tutor_python/features/shell/app_shell.dart';
import 'package:ai_tutor_python/services/account/account_service.dart';
import 'package:ai_tutor_python/services/content/content.dart';
import 'package:ai_tutor_python/services/lesson/lesson_code_runner.dart';
import 'package:ai_tutor_python/services/translation/translation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../../test/helpers/in_memory_cosmos.dart';
import '../harness/app_harness.dart';
import '../harness/seed.dart';

/// The containers of the data the teacher writes.
const List<String> kAuthored = [
  'content',
  'goals',
  'instructions',
  'translations',
  'milestones',
  'config',
];

/// The containers of the data of a student: her own app writes most of it,
/// the teacher's live views poll it at 5 s. Printed for a teacher's page;
/// for an idle student screen nothing is read of them between ticks.
const List<String> kLive = [
  'accounts',
  'progress',
  'progress_history',
  'status_reports',
  'lo_beliefs',
  'turn_history',
  'grade_proposals',
  'reports',
  'questions',
  'podium',
];

const String kEnglishExampleCode = 'print("Hello")';
const String kEditedExampleCode = 'print("bewerkt")';
const String kEditedEnglishCode = 'print("edited")';

Map<String, dynamic> englishLesson(String code) => Translation.content(
  language: 'en',
  contentId: 's1',
  title: 'Printing',
  body: '<h2>Printing</h2><pre class="run"><code>$code</code></pre>',
  sourceHash: contentSourceHash(
    Content(id: 's1', title: 'Print', body: kLessonBody),
  ),
).toMap();

/// The school's classes and trajecten (#218, #355), which the teacher's
/// pages poll: with the docs there, a tick asks whether they changed and
/// gets "not modified". The seed has neither, and a read of a doc that is
/// not there is a 404 at every tick — nothing comes back, but it is not a
/// "not modified" either.
final List<Map<String, dynamic>> kSchoolConfig = [
  {
    'id': 'classes',
    'type': 'config',
    'classes': [
      {'name': '6TEST', 'lessons': <Object>[], 'trajectId': 'standaard'},
    ],
  },
  {
    'id': 'trajecten',
    'type': 'config',
    'defaultTrajectId': 'standaard',
    'trajecten': [
      {
        'id': 'standaard',
        'name': 'Standaard',
        'rootGoalIds': ['r1'],
      },
    ],
  },
];

/// Pumps frames for [duration] of real time.
Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// What the polls of the teacher's data read, per container, since the
/// last [reset].
class AuthoredReads {
  AuthoredReads(this.harness);

  final AppHarness harness;

  Iterable<InMemoryCosmos> get _stores =>
      kAuthored.map((c) => harness.cosmos[c]);

  /// Every container the app has a store of: the teacher's data, the
  /// student's, and any other.
  Iterable<InMemoryCosmos> get _all => {
    ...kAuthored,
    ...kLive,
    ...harness.cosmos.containerIds,
  }.map((c) => harness.cosmos[c]);

  void reset() {
    for (final s in _all) {
      s
        ..reads = 0
        ..stampReads = 0
        ..notModified = 0
        ..bytesRead = 0;
    }
  }

  int get requests => _stores.fold(0, (sum, s) => sum + s.reads);
  int get bytes => _stores.fold(0, (sum, s) => sum + s.bytesRead);

  /// Requests that brought back a whole result, not a stamp or "not
  /// modified".
  int get fullReads =>
      _stores.fold(0, (sum, s) => sum + s.reads - s.stampReads - s.notModified);

  /// The same over every container (#387).
  int get allRequests => _all.fold(0, (sum, s) => sum + s.reads);
  int get allBytes => _all.fold(0, (sum, s) => sum + s.bytesRead);
  int get allFullReads =>
      _all.fold(0, (sum, s) => sum + s.reads - s.stampReads - s.notModified);

  /// Every container read since the last [reset], for the record.
  String get everything => [
    for (final c in harness.cosmos.containerIds)
      if (harness.cosmos[c].reads > 0)
        '$c: ${harness.cosmos[c].reads} req '
            '(${harness.cosmos[c].stampReads} stamp, '
            '${harness.cosmos[c].notModified} not modified), '
            '${harness.cosmos[c].bytesRead} B',
  ].join('; ');

  /// The live polls since the last [reset], for the record.
  String get live => [
    for (final c in kLive)
      if (harness.cosmos[c].reads > 0)
        '$c: ${harness.cosmos[c].reads} req, '
            '${harness.cosmos[c].bytesRead} B',
  ].join('; ');

  @override
  String toString() => [
    for (final c in kAuthored)
      if (harness.cosmos[c].reads > 0)
        '$c: ${harness.cosmos[c].reads} req '
            '(${harness.cosmos[c].stampReads} stamp, '
            '${harness.cosmos[c].notModified} not modified), '
            '${harness.cosmos[c].bytesRead} B',
  ].join('; ');
}

/// Idle through two rounds of the 5 s polls: nothing of the teacher's data
/// ([reads]). Then a five-minute tick: one cheap request per poll, a few
/// bytes.
///
/// On a [student] screen (#387): nothing at all — no poll runs on a shorter
/// interval than the five minutes, 11 s of real time and a minute of 5 s
/// ticks send no request to any container, and the five-minute tick is
/// stamps and "not modified" over every container, under 1 KB.
Future<void> idleThenTick(
  WidgetTester tester,
  AuthoredReads reads,
  String where, {
  bool student = false,
}) async {
  await pumpFor(tester, const Duration(seconds: 2));
  reads.reset();
  await pumpFor(tester, kCosmosPollInterval * 2 + const Duration(seconds: 1));
  debugPrint('#381 $where, live polls in 11 s: ${reads.live}');
  expect(reads.requests, 0, reason: '$where, idle for 11 s: $reads');
  if (student) {
    final running = debugRunningPolls();
    debugPrint('#387 $where, running polls: $running');
    expect(
      running.keys.where((i) => i < kCosmosAuthoredPollInterval),
      isEmpty,
      reason: '$where: a poll runs more often than every five minutes',
    );
    expect(
      reads.allRequests,
      0,
      reason: '$where, idle for 11 s: ${reads.everything}',
    );
    for (var i = 0; i < 12; i++) {
      debugTickCosmosPolls(interval: kCosmosPollInterval);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await pumpFor(tester, const Duration(seconds: 1));
    expect(
      reads.allRequests,
      0,
      reason: '$where, a minute of 5 s ticks: ${reads.everything}',
    );
  }

  debugTickCosmosPolls();
  await pumpFor(tester, const Duration(seconds: 1));
  debugPrint('#381 $where, one five-minute tick: $reads');
  expect(reads.requests, greaterThan(0), reason: 'no poll ticked');
  expect(
    reads.fullReads,
    0,
    reason: '$where: a tick with nothing changed fetched in full: $reads',
  );
  expect(reads.bytes, lessThan(1024), reason: '$where, one tick: $reads');
  if (student) {
    debugPrint('#387 $where, one five-minute tick: ${reads.everything}');
    expect(
      reads.allFullReads,
      0,
      reason: '$where: a tick fetched in full: ${reads.everything}',
    );
    expect(
      reads.allBytes,
      lessThan(1024),
      reason: '$where, one tick: ${reads.everything}',
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final language in ['nl', 'en']) {
    final english = language == 'en';
    final pathLabel = english ? 'Learning path' : 'Leerpad';
    final continueLabel = english ? 'Continue' : 'Verder';
    final firstCode = english ? kEnglishExampleCode : kLessonExampleCode;
    final editedCode = english ? kEditedEnglishCode : kEditedExampleCode;

    testWidgets('[$language] an idle student screen sends nothing to Cosmos '
        'between five-minute ticks (#381, #387), a tick reads next to '
        'nothing, and an edit elsewhere shows at the next tick', (
      tester,
    ) async {
      final harness = AppHarness(
        prefs: {'app_locale': language},
        lessonResults: {
          kLessonExampleCode: const LessonRunResult(stdout: 'Hallo Mira'),
          kEnglishExampleCode: const LessonRunResult(stdout: 'Hello'),
          kEditedExampleCode: const LessonRunResult(stdout: 'bewerkt'),
          kEditedEnglishCode: const LessonRunResult(stdout: 'edited'),
        },
        extraDocs: {
          'translations': [englishLesson(kEnglishExampleCode)],
        },
      );
      await harness.boot(tester);
      final reads = AuthoredReads(harness);

      Future<void> lessonOnScreen(String code) => pumpUntil(
        tester,
        () =>
            harness.lessonRunner.ran.isNotEmpty &&
            harness.lessonRunner.ran.last == code,
        timeout: const Duration(seconds: 30),
        reason: 'the lesson page with "$code" never loaded',
      );

      Future<void> idle(String where) =>
          idleThenTick(tester, reads, '[$language] $where', student: true);

      // The lesson.
      await tester.tap(find.byTooltip(pathLabel));
      await pumpUntilFound(tester, find.byType(LeerpadPage));
      await tester.tap(find.text(continueLabel));
      await pumpUntilFound(tester, find.byType(ExplainView));
      await lessonOnScreen(firstCode);
      await idle('the lesson');

      // The teacher edits the lesson on another machine: not fetched
      // before the tick, the new page right after.
      if (english) {
        harness.cosmos['translations'].upsert(
          englishLesson(kEditedEnglishCode),
          partitionKey: 'en',
        );
      } else {
        final content = harness.cosmos['content'];
        content.upsert({
          ...content.read('s1')!,
          'body':
              '<h2>Print</h2><pre class="run"><code>'
              '$kEditedExampleCode</code></pre>',
        });
      }
      await pumpFor(tester, kCosmosPollInterval + const Duration(seconds: 1));
      expect(harness.lessonRunner.ran.last, firstCode);
      debugTickCosmosPolls();
      await lessonOnScreen(editedCode);

      // The Leerpad.
      await tester.tap(find.byTooltip(pathLabel));
      await pumpUntilFound(tester, find.byType(LeerpadPage));
      await idle('the Leerpad');

      await harness.dispose(tester);
    });
  }

  testWidgets('what the teacher writes on the student\'s account reaches her '
      'app at the five-minute tick, not on the old 5 s: the school\'s key '
      'opens the local-key gate, the class follows (#387)', (tester) async {
    final harness = AppHarness(
      extraDocs: {
        'accounts': [
          {
            ...accountDoc(studentIdentity),
            'mayUseGlobalKey': false,
            'className': '6TEST',
          },
        ],
      },
    );
    await harness.boot(tester, waitForShell: false);
    await pumpUntilFound(tester, find.byType(LocalKeyGateScreen));
    await pumpFor(tester, const Duration(seconds: 1));

    // The teacher, on the Students page of another machine.
    final accounts = harness.cosmos['accounts'];
    accounts.upsert({
      ...accounts.read(kStudentUid)!,
      'mayUseGlobalKey': true,
      'className': '6OTHER',
    });

    // Not on the old 5 s cadence …
    await pumpFor(tester, kCosmosPollInterval + const Duration(seconds: 1));
    expect(find.byType(LocalKeyGateScreen), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(harness.container.read(accountServiceProvider)?.className, '6TEST');

    // … but at the five-minute tick.
    debugTickCosmosPolls();
    await pumpUntilFound(tester, find.byType(AppShell));
    expect(find.byType(LocalKeyGateScreen), findsNothing);
    expect(harness.container.read(accountServiceProvider)?.className, '6OTHER');

    await harness.dispose(tester);
  });

  testWidgets('a subgoal the teacher renames on this machine is renamed in '
      'the list next to the editor at once, not at the next tick', (
    tester,
  ) async {
    final harness = AppHarness(identity: teacherIdentity);
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Goals'));
    await pumpUntilFound(tester, find.byType(GoalsPage));
    await pumpUntilFound(tester, find.text('Print'));
    await tester.tap(find.text('Print').first);
    await pumpUntil(
      tester,
      () =>
          find.byType(GoalForm).evaluate().isNotEmpty &&
          tester.widget<GoalForm>(find.byType(GoalForm)).goal.id == 's1',
      reason: 'the goal editor never opened on "Print"',
    );

    final title = find.descendant(
      of: find.byType(GoalForm),
      matching: find.widgetWithText(TextField, 'Print'),
    );
    await tester.enterText(title, 'Printing things');
    await tester.testTextInput.receiveAction(TextInputAction.done);

    // Well within a second, where the next tick is five minutes away.
    await pumpUntilFound(
      tester,
      find.descendant(
        of: find.byType(ChildPane),
        matching: find.text('Printing things'),
      ),
      timeout: const Duration(seconds: 3),
    );
    expect(harness.cosmos['goals'].read('s1')!['title'], 'Printing things');

    await harness.dispose(tester);
  });

  testWidgets('a student drawer the teacher leaves open reads nothing of the '
      'teacher\'s data between five-minute ticks (#386)', (tester) async {
    final harness = AppHarness(
      identity: teacherIdentity,
      extraDocs: {
        'accounts': [
          {...accountDoc(studentIdentity), 'className': '6TEST'},
        ],
        'config': kSchoolConfig,
      },
    );
    await harness.boot(tester);
    final reads = AuthoredReads(harness);

    await tester.tap(find.byTooltip('Students'));
    await pumpUntilFound(tester, find.byType(AccountsPage));
    await pumpUntilFound(tester, find.text('Sam Student'));
    await tester.tap(find.text('Sam Student'));
    final drawer = find.byType(StudentDetailDrawer);
    await pumpUntilEndDrawerOpen(tester, drawer);
    // The goal list in the drawer, with every goal.
    await pumpUntilFound(
      tester,
      find.descendant(
        of: find.byType(StudentProgressList),
        matching: find.byType(GoalTile),
      ),
    );

    await idleThenTick(tester, reads, 'the student drawer');

    await harness.dispose(tester);
  });

  testWidgets('a click on the subgoal open in the goal editor reads nothing '
      'of the goals, and the open editor idles like any page (#386)', (
    tester,
  ) async {
    final harness = AppHarness(
      identity: teacherIdentity,
      extraDocs: {'config': kSchoolConfig},
    );
    await harness.boot(tester);
    final reads = AuthoredReads(harness);

    await tester.tap(find.byTooltip('Goals'));
    await pumpUntilFound(tester, find.byType(GoalsPage));
    final printRow = find.descendant(
      of: find.byType(ChildPane),
      matching: find.text('Print'),
    );
    await pumpUntilFound(tester, printRow);
    await tester.tap(printRow);
    await pumpUntil(
      tester,
      () =>
          find.byType(GoalForm).evaluate().isNotEmpty &&
          tester.widget<GoalForm>(find.byType(GoalForm)).goal.id == 's1',
      reason: 'the goal editor never opened on "Print"',
    );
    await pumpFor(tester, const Duration(seconds: 2));

    reads.reset();
    for (var i = 0; i < 3; i++) {
      await tester.tap(printRow);
      await pumpFor(tester, const Duration(milliseconds: 500));
    }
    expect(
      harness.cosmos['goals'].reads,
      0,
      reason: 'a click on the open subgoal read the goals: $reads',
    );
    expect(tester.widget<GoalForm>(find.byType(GoalForm)).goal.id, 's1');

    await idleThenTick(tester, reads, 'the goal editor');

    await harness.dispose(tester);
  });
}
