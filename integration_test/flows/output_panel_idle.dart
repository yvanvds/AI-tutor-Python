// End-to-end (#382): once a coding exercise was on screen, the app kept
// using about 5% CPU while the student did nothing. The output panel's
// status dot pulsed on a controller that never stopped: at rest the dot is
// steady, but the controller still ticked, so the app drew a frame on every
// vsync (60–144 a second) for as long as the panel was on screen — in
// Practice and in the Playground, the two pages that show the editor.
//
// In the real app this counts the frames the app asks for while nobody
// touches it: Practice idle, a run (the dot pulses, a frame asked for in
// every slot), Stop (idle again), and the Playground idle. The Cosmos polls
// are not a source any more (#381, #387): an idle student screen sends
// nothing between five-minute ticks.
//
// The Python host is faked (the app's real one needs the bundled
// interpreter); everything above it — the practice page, the run controls,
// OutputService, the output panel — is the real app.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/output_panel_idle.dart -d windows

import 'dart:math' as math;

import 'package:ai_tutor_python/features/chat/widgets/composer_idle.dart';
import 'package:ai_tutor_python/features/session/modes/playground_view.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/features/session/widgets/output_panel.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/services/code/code_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../../test/helpers/fake_py_runner.dart';
import '../harness/app_harness.dart';

const _code = 'print("hoi")';

/// What the app asked for over a stretch of real time.
class FrameRequests {
  FrameRequests(this.slots, this.asked, this.dotAlphas);

  /// Slots of [kSlot] looked at.
  final int slots;

  /// Slots in which the app asked for a frame.
  final int asked;

  /// The status dot's opacity after each slot's frame.
  final List<double> dotAlphas;

  double get dotSpread =>
      dotAlphas.reduce(math.max) - dotAlphas.reduce(math.min);

  @override
  String toString() =>
      '$asked of $slots slots asked for a frame, dot opacity '
      '${dotAlphas.reduce(math.min).toStringAsFixed(2)}–'
      '${dotAlphas.reduce(math.max).toStringAsFixed(2)}';
}

const Duration kSlot = Duration(milliseconds: 50);

double _dotAlpha(WidgetTester tester) {
  final dot = tester.widget<Container>(
    find.byKey(const Key('output-status-dot')),
  );
  return (dot.decoration! as BoxDecoration).color!.a;
}

/// Watches the app for [over] of real time without touching it.
///
/// The test binding draws a frame only when the flow pumps one, so this
/// waits one [kSlot] at a time and then looks whether anything in the app
/// asked for a frame in that slot — an animation's ticker, a widget marked
/// dirty, a caret's blink. Then it lets that frame be drawn, so an
/// animation can ask for its next one. In the real app every slot that
/// asks is at least one frame drawn; a running animation asks in every
/// slot, a screen at rest in none.
Future<FrameRequests> watchIdle(
  WidgetTester tester, {
  Duration over = const Duration(seconds: 3),
}) async {
  final binding = tester.binding;
  // Whatever the last tap left (the test pointer's fade) is drawn first.
  await pumpFor(tester, const Duration(seconds: 1));
  var slots = 0;
  var asked = 0;
  final alphas = <double>[];
  final end = DateTime.now().add(over);
  while (DateTime.now().isBefore(end)) {
    await binding.delayed(kSlot);
    slots++;
    if (binding.hasScheduledFrame || binding.transientCallbackCount > 0) {
      asked++;
    }
    await tester.pump();
    alphas.add(_dotAlpha(tester));
  }
  return FrameRequests(slots, asked, alphas);
}

/// Pumps frames for [duration] of real time.
Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// No focused text field: its caret blinks, two frames a second, and that
/// is not what this flow is about.
void _unfocus() => FocusManager.instance.primaryFocus?.unfocus();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an idle output panel asks for no frames, in Practice and in '
      'the Playground; the status dot pulses only while code runs', (
    tester,
  ) async {
    final pyRunner = FakePyRunner();
    final harness = AppHarness(pyRunner: pyRunner);
    await harness.boot(tester);
    addTearDown(pyRunner.dispose);

    // Practice: the editor with the output panel under it.
    await tester.tap(find.text('Practice'));
    await pumpUntilFound(tester, find.byType(PracticeView));
    await pumpUntilFound(tester, find.byType(ComposerIdle));
    expect(find.byType(OutputPanel), findsOneWidget);
    _unfocus();

    final practice = await watchIdle(tester);
    debugPrint('#382 Practice, idle: $practice');
    expect(
      practice.asked,
      0,
      reason: 'Practice at rest kept asking for frames: $practice',
    );
    expect(practice.dotSpread, 0, reason: 'the dot moved at rest: $practice');

    // A run: the dot pulses, and so asks for a frame in every slot.
    final editor = harness.container.read(
      codeServiceProvider(SessionMode.practice),
    );
    editor.setText(_code);
    await tester.pump();
    await tester.tap(find.text('Run'));
    await pumpUntilFound(tester, find.text('Stop'));
    // The run reaches the host once its folder is made (#357).
    await pumpUntil(
      tester,
      () => pyRunner.ran.isNotEmpty,
      reason: 'the run never reached the Python host',
    );
    expect(pyRunner.ran, [_code]);
    _unfocus();

    final running = await watchIdle(tester);
    debugPrint('#382 Practice, running: $running');
    expect(
      running.asked,
      running.slots,
      reason: 'the pulse skipped frames: $running',
    );
    expect(
      running.dotSpread,
      greaterThan(0.3),
      reason: 'the dot did not pulse while running: $running',
    );

    // Stop: at rest again.
    await tester.tap(find.text('Stop'));
    await pumpUntilFound(tester, find.text('Run'));
    expect(pyRunner.lastHandle.cancelled, isTrue);
    _unfocus();

    final stopped = await watchIdle(tester);
    debugPrint('#382 Practice, after Stop: $stopped');
    expect(
      stopped.asked,
      0,
      reason: 'after Stop the app kept asking for frames: $stopped',
    );
    expect(stopped.dotSpread, 0, reason: 'the dot moved at rest: $stopped');

    // The Playground shows the editor and the output panel too.
    await tester.tap(find.text('Playground'));
    await pumpUntilFound(tester, find.byType(PlaygroundView));
    // Practice's panel goes once the switch to the Playground is done.
    await pumpUntil(
      tester,
      () => find.byType(OutputPanel).evaluate().length == 1,
      reason: 'the Playground never had its output panel to itself',
    );
    _unfocus();

    final playground = await watchIdle(tester);
    debugPrint('#382 Playground, idle: $playground');
    expect(
      playground.asked,
      0,
      reason: 'the Playground at rest kept asking for frames: $playground',
    );

    await harness.dispose(tester);
  });
}
