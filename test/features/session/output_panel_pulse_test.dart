// Issue #382 — once a coding exercise was on screen the app kept using
// about 5% CPU while the student did nothing. The output panel started its
// status-dot pulse in `initState` with `repeat` and never stopped it: the
// dot only pulses while code runs, but the controller kept ticking, so
// Flutter drew a frame on every vsync for as long as the panel was mounted.
//
// This mounts the real `PracticeView` (run controls, editor, output panel)
// over the real `OutputService`; only the Python host is faked. The run is
// started with the real Run button. An idle view must ask for no frames —
// no ticker, nothing scheduled, so `pumpAndSettle` settles — and the dot
// must still pulse while a run is on, from the first frame of a panel that
// mounts mid-run too.

import 'dart:math' as math;

import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/features/session/widgets/output_panel.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/chat/chat_service.dart';
import 'package:ai_tutor_python/services/output/output_service.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:py_runner/py_runner.dart';

import '../../helpers/fake_py_runner.dart';
import '../../helpers/localization.dart';

class _FakeTutorService extends TutorService {
  @override
  TutorState build() => TutorState.idle;

  @override
  Future<void> requestExercise() async {}

  @override
  Future<void> initializeSession({bool force = false}) async {}
}

void main() {
  late FakePyRunner runner;
  late OutputService output;
  late ChatService chat;

  setUp(() {
    runner = FakePyRunner();
    output = OutputService(
      pyRunner: runner,
      localizations: testLocalizations(),
    );
    chat = ChatService();
  });

  tearDown(() async {
    chat.dispose();
    await runner.dispose();
  });

  Widget buildApp(Widget body) => ProviderScope(
    overrides: [
      tutorServiceProvider.overrideWith(() => _FakeTutorService()),
      outputServiceProvider.overrideWithValue(output),
      chatServiceProvider.overrideWithValue(chat),
      modeProvider.overrideWith((_) => SessionMode.practice),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: body),
    ),
  );

  Future<void> mount(
    WidgetTester tester, {
    Widget body = const PracticeView(showObjective: false),
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildApp(body));
    await tester.pump();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
  }

  double dotAlpha(WidgetTester tester) {
    final dot = tester.widget<Container>(
      find.byKey(const Key('output-status-dot')),
    );
    return (dot.decoration! as BoxDecoration).color!.a;
  }

  /// The dot's opacity over [frames] frames, 100 ms apart.
  Future<List<double>> sampleDot(WidgetTester tester, {int frames = 12}) async {
    final alphas = <double>[];
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      alphas.add(dotAlpha(tester));
    }
    return alphas;
  }

  double spread(List<double> values) =>
      values.reduce(math.max) - values.reduce(math.min);

  /// Nothing in the view asks for another frame: no ticker, no frame
  /// scheduled.
  void expectIdle(WidgetTester tester, String where) {
    expect(
      tester.binding.transientCallbackCount,
      0,
      reason: '$where: a ticker is still running',
    );
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: '$where: a frame is still scheduled',
    );
  }

  testWidgets('an idle practice view asks for no frames', (tester) async {
    await mount(tester);

    await tester.pump(const Duration(seconds: 30));
    expectIdle(tester, 'idle for 30 s');
    expect(dotAlpha(tester), 1.0);
    // Used to time out: the pulse never let the view settle.
    await tester.pumpAndSettle();

    await unmount(tester);
  });

  testWidgets('the dot pulses while code runs and stops when the run ends', (
    tester,
  ) async {
    await mount(tester);

    await tester.tap(find.text('Run'));
    await tester.pump();
    await tester.pump();
    expect(output.isRunning.value, isTrue);
    expect(runner.ran, hasLength(1));

    final running = await sampleDot(tester);
    expect(
      spread(running),
      greaterThan(0.3),
      reason: 'the dot did not pulse while running: $running',
    );
    expect(tester.binding.transientCallbackCount, 1);

    // The run ends: the dot is steady, and nothing ticks any more.
    runner.lastHandle.complete(
      const RunResult(status: RunStatus.ok, duration: Duration.zero),
    );
    await tester.pump();
    await tester.pump();
    expect(output.isRunning.value, isFalse);
    expect(dotAlpha(tester), 1.0);
    expectIdle(tester, 'after the run');
    await tester.pumpAndSettle();

    await unmount(tester);
  });

  // One run per test: a second run first cancels the previous run's stream
  // subscriptions, and that cancel resolves on the real event loop, which a
  // widget test's `pump` never drains.
  testWidgets('Stop ends the pulse like a finished run', (tester) async {
    await mount(tester);

    await tester.tap(find.text('Run'));
    await tester.pump();
    await tester.pump();
    expect(output.isRunning.value, isTrue);
    final running = await sampleDot(tester);
    expect(
      spread(running),
      greaterThan(0.3),
      reason: 'the dot did not pulse while running: $running',
    );

    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.pump();
    expect(output.isRunning.value, isFalse);
    expect(runner.lastHandle.cancelled, isTrue);
    expect(dotAlpha(tester), 1.0);
    expectIdle(tester, 'after Stop');
    await tester.pumpAndSettle();

    await unmount(tester);
  });

  testWidgets('a panel that mounts while code runs pulses from the start', (
    tester,
  ) async {
    // The run is already on when the panel comes on screen, as when the
    // student switches to the other editor mid-run.
    await mount(tester, body: const SizedBox.shrink());
    final run = output.run('while True: pass');
    await tester.pump();
    expect(output.isRunning.value, isTrue);

    await tester.pumpWidget(buildApp(const OutputPanel()));
    await tester.pump();
    final running = await sampleDot(tester);
    expect(
      spread(running),
      greaterThan(0.3),
      reason: 'a panel mounted mid-run did not pulse: $running',
    );

    runner.lastHandle.complete(
      const RunResult(status: RunStatus.ok, duration: Duration.zero),
    );
    await run;
    await tester.pump();
    await tester.pump();
    expect(dotAlpha(tester), 1.0);
    expectIdle(tester, 'after the run');

    await unmount(tester);
  });
}
