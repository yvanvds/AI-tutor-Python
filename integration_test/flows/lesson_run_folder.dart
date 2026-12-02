// End-to-end (#358): a lesson example that writes a file and reads it back.
//
// Since #357 the code of an exercise runs in a folder of its own and the
// Playground's in one of its own, but a lesson's live examples
// (`<pre class="run">`, #13) still got no folder: they ran in the app's own,
// usually the installation folder. An example that wrote a file wrote it
// among the app's files — gone at the next update, or refused because the
// folder is protected.
//
// The lesson of "Print" here has one example: write `notitie.txt`, read it
// back and print it. Two tests:
//
//   1. The app around the interpreter, always: the page asks for the run,
//      the app's own lesson runner hands it the lessons' folder under the
//      app's temp folder — not the folder the app runs from — and the page
//      shows what the run printed. The Python host is faked
//      (`FakePyRunner`, which records the `cwd` of every run, and the test
//      does what the program would: write the file there and print it).
//   2. A real Python: the example itself writes and reads the file, the
//      page shows the text it read back, and the file is in the lessons'
//      folder and not in the app's. It needs an interpreter
//      (`harness/test_python.dart`); CI has none, so there it is skipped
//      and says why; test 1 and the unit tests
//      (`test/services/lesson/lesson_code_runner_test.dart`) cover the
//      `cwd` contract.
//
// Real app, real navigation, real explain view, real WebView and JS bridge,
// and the app's own lesson runner and run folders. The text under the
// example is read inside the rendered page.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/lesson_run_folder.dart -d windows

import 'dart:io';

import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/session/modes/explain_view.dart';
import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:ai_tutor_python/widgets/lesson_html_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:py_runner/py_runner.dart';
import 'package:webview_all/webview_all.dart';

import '../../test/helpers/fake_py_runner.dart';
import '../harness/app_harness.dart';
import '../harness/test_python.dart';

const String _note = 'Hallo uit de les';

/// The example: writes a file and reads it back, as a lesson about files
/// would.
const String _example =
    'with open("notitie.txt", "w") as f:\n'
    '    f.write("$_note")\n'
    'with open("notitie.txt") as f:\n'
    '    print("Teruggelezen:", f.read())';

const String _shown = 'Teruggelezen: $_note';

/// The lesson of "Print" (the first subgoal of the seed, where Continue
/// lands), with [_example] as its one live example.
Map<String, List<Map<String, dynamic>>> _lesson() => {
  'content': [
    {
      'id': 's1',
      'type': 'content',
      'title': 'Print',
      'body':
          '<h2>Bestanden</h2>'
          '<p>Een programma schrijft een bestand en leest het terug.</p>'
          '<pre class="run"><code>$_example</code></pre>',
      'updatedAt': '2026-05-01T10:00:00Z',
    },
  ],
};

/// The text under the example, as WebView2 shows it.
Future<String> _outputOnPage(WidgetTester tester) async {
  final controller = tester
      .widget<WebViewWidget>(
        find.descendant(
          of: find.byType(LessonHtmlView),
          matching: find.byType(WebViewWidget),
        ),
      )
      .platform
      .params
      .controller;
  final result = await controller.runJavaScriptReturningResult(
    "(document.querySelector('.run-output-body') || {textContent: ''})"
    '.textContent',
  );
  return result as String;
}

/// Boots the app, opens the lesson through Learning path → Continue, and
/// waits until its page is up in the WebView.
Future<AppHarness> _openLesson(WidgetTester tester, PyRunner host) async {
  final harness = AppHarness(lessonPyRunner: host, extraDocs: _lesson());
  await harness.boot(tester);
  await tester.tap(find.byTooltip('Learning path'));
  await pumpUntilFound(tester, find.byType(LeerpadPage));
  await tester.tap(find.text('Continue'));
  await pumpUntilFound(tester, find.byType(ExplainView));
  await pumpUntilFound(
    tester,
    find.descendant(
      of: find.byType(LessonHtmlView),
      matching: find.byType(Texture),
    ),
  );
  return harness;
}

/// Pumps until the page shows [expected] under the example; [onPump] runs
/// on every round (the fake host answers there).
Future<void> _untilShown(
  WidgetTester tester,
  String expected, {
  Duration timeout = const Duration(seconds: 30),
  void Function()? onPump,
}) async {
  final deadline = DateTime.now().add(timeout);
  var shown = '';
  while (true) {
    onPump?.call();
    shown = await _outputOnPage(tester);
    if (shown == expected) return;
    if (DateTime.now().isAfter(deadline)) {
      fail(
        'the page never showed "$expected" under the example '
        '(it shows "$shown")',
      );
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The folders the program must not write in: the one the app runs from
/// and the process's own working directory (what a host without a `cwd`
/// inherits).
List<String> _appFolders() => [
  p.dirname(Platform.resolvedExecutable),
  Directory.current.path,
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the page asks for its example, the run is handed the '
      'lessons\' folder under the app\'s temp folder and not the app\'s own, '
      'and the page shows what it printed', (tester) async {
    final host = FakePyRunner();
    addTearDown(host.dispose);
    final harness = await _openLesson(tester, host);
    final lessons = p.joinAll([
      harness.appDataDir.path,
      'temp',
      ...DiskRunFolders.lessonPath,
    ]);

    // Every run the page asks for (a reload asks again) gets the lessons'
    // folder; the test does what the program does there: write the file,
    // read it back, print it.
    var answered = 0;
    void answer() {
      while (answered < host.handles.length) {
        final i = answered++;
        expect(host.ran[i], _example);
        final cwd = host.cwds[i];
        expect(cwd, isNotNull, reason: 'a lesson run without a folder');
        expect(p.equals(cwd!, lessons), isTrue, reason: cwd);
        for (final app in _appFolders()) {
          expect(p.equals(cwd, app) || p.isWithin(app, cwd), isFalse);
        }
        final note = File(p.join(cwd, 'notitie.txt'))..writeAsStringSync(_note);
        host.handles[i]
          ..emitStdout('Teruggelezen: ${note.readAsStringSync()}\n')
          ..complete(
            const RunResult(status: RunStatus.ok, duration: Duration.zero),
          );
      }
    }

    await pumpUntil(
      tester,
      () => host.ran.isNotEmpty,
      timeout: const Duration(seconds: 30),
      reason: 'the lesson page never asked to run its example',
    );
    await _untilShown(tester, _shown, onPump: answer);

    expect(File(p.join(lessons, 'notitie.txt')).readAsStringSync(), _note);
    for (final app in _appFolders()) {
      expect(File(p.join(app, 'notitie.txt')).existsSync(), isFalse);
    }

    await harness.dispose(tester);
  });

  final python = testPython();
  if (python.paths == null) {
    debugPrint(
      'lesson_run_folder: the run with a real Python is skipped — '
      '${python.why}',
    );
  }

  testWidgets('with a real Python: the example writes notitie.txt and reads '
      'it back, the page shows the text, and the file is in the lessons\' '
      'folder, not in the app\'s', (tester) async {
    final host = PyRunner(locator: FixedPython(python.paths!));
    addTearDown(host.shutdown);
    final harness = await _openLesson(tester, host);

    await _untilShown(tester, _shown, timeout: const Duration(seconds: 60));

    final lessons = p.joinAll([
      harness.appDataDir.path,
      'temp',
      ...DiskRunFolders.lessonPath,
    ]);
    expect(File(p.join(lessons, 'notitie.txt')).readAsStringSync(), _note);
    for (final app in _appFolders()) {
      expect(File(p.join(app, 'notitie.txt')).existsSync(), isFalse);
    }

    await harness.dispose(tester);
  }, skip: python.paths == null);
}
