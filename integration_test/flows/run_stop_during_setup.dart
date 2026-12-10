// End-to-end (#392): Run turns into Stop at once, but the run reaches
// Python only once it is set up — its folder made (#357) and the Python
// host started, which on the first run of a session spawns the interpreter
// (0.2–0.3 s on a desktop, longer on a slow laptop). A press on Stop in
// that window did nothing: the button stayed Stop, and the code ran as soon
// as the host was up. Now the run ends there: "Stopped.", Run is back, and
// nothing reaches Python. The next Run works as always.
//
// The Python host is faked, and its start is held until the flow lets it
// go: the window a real first run has. Everything above it — the practice
// page, the editor, the run controls, the output panel, the run folders —
// is the real app.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/run_stop_during_setup.dart -d windows

import 'dart:async';

import 'package:ai_tutor_python/features/chat/widgets/composer_idle.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/features/session/widgets/output_panel.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/services/code/code_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../../test/helpers/fake_py_runner.dart';
import '../harness/app_harness.dart';

const _code = 'print("hoi")';

/// A host whose start — spawning Python — ends when the flow says so.
class _SlowStartHost extends FakePyRunner {
  final _up = Completer<void>();

  /// Calls to [start], and how many of them have returned.
  int starts = 0;
  int startsDone = 0;

  void finishStart() {
    if (!_up.isCompleted) _up.complete();
  }

  @override
  Future<void> start() async {
    starts++;
    await _up.future;
    startsDone++;
  }
}

Finder _inPanel(String text) => find.descendant(
  of: find.byType(OutputPanel),
  matching: find.textContaining(text, findRichText: true),
);

Future<void> _ctrlEnter(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Stop while the run is still being set up ends it, and the '
      'code never runs', (tester) async {
    final host = _SlowStartHost();
    final harness = AppHarness(pyRunner: host);
    await harness.boot(tester);
    addTearDown(host.dispose);
    addTearDown(host.finishStart);

    await tester.tap(find.text('Practice'));
    await pumpUntilFound(tester, find.byType(PracticeView));
    await pumpUntilFound(tester, find.byType(ComposerIdle));

    final editor = harness.container.read(
      codeServiceProvider(SessionMode.practice),
    );
    await tester.tap(find.byType(CodeField));
    await tester.pump();
    editor.setText(_code);
    await tester.pump();

    // The first run of the session: its folder is made, and it waits on
    // the host's start. The button is Stop already.
    await _ctrlEnter(tester);
    await pumpUntilFound(tester, find.text('Stop'));
    await pumpUntil(
      tester,
      () => host.starts == 1,
      reason: 'the run never got as far as starting the host',
    );
    expect(host.ran, isEmpty);

    // Ctrl+Enter again in that window starts nothing (counted at the end).
    await _ctrlEnter(tester);
    expect(find.text('Stop'), findsOneWidget);

    // Stop: the run ends here. Before #392 the button stayed Stop.
    await tester.tap(find.text('Stop'));
    await pumpUntilFound(tester, find.text('Run'));
    expect(_inPanel('Stopped.'), findsOneWidget);

    // The host comes up: the stopped run does not reach it.
    host.finishStart();
    await pumpUntil(
      tester,
      () => host.startsDone == host.starts,
      reason: 'the host start never returned',
    );
    expect(host.ran, isEmpty, reason: 'the stopped run ran');
    expect(find.text('Run'), findsOneWidget);
    expect(find.text('Stop'), findsNothing);

    // The next Run works as always, and Stop stops it in the host.
    await tester.tap(find.text('Run'));
    await pumpUntilFound(tester, find.text('Stop'));
    await pumpUntil(
      tester,
      () => host.ran.isNotEmpty,
      reason: 'the next run never reached the Python host',
    );
    expect(host.ran, [_code]);
    expect(host.lastHandle.cancelled, isFalse);
    expect(_inPanel('Stopped.'), findsNothing, reason: 'a new run clears it');

    await tester.tap(find.text('Stop'));
    await pumpUntilFound(tester, find.text('Run'));
    expect(host.lastHandle.cancelled, isTrue);
    expect(_inPanel('Stopped.'), findsOneWidget);

    // One run reached Python, and the host was started for two: the
    // stopped one and this one. A third start would be the second
    // Ctrl+Enter's.
    expect(host.ran, [_code]);
    expect(
      host.starts,
      2,
      reason: 'the second Ctrl+Enter during the setup started a run',
    );

    await harness.dispose(tester);
  });
}
