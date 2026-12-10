// Issue #392 — Run turns into Stop at once, but the run reaches the Python
// host only after it is set up: its folder made (#357) and the host started
// (on the first run of a session that spawns Python). Stop in that window
// found no run to cancel and did nothing, and the code ran anyway once the
// setup was done. Now a run stopped there ends at once and never reaches
// the host.

import 'dart:async';
import 'dart:io';

import 'package:ai_tutor_python/services/output/output_service.dart';
import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_py_runner.dart';
import '../../helpers/localization.dart';

/// Folders that are made when the test says so.
class _SlowFolders implements RunFolders {
  final made = Completer<void>();
  int asked = 0;

  @override
  Future<Directory> folderFor(RunWorkspace workspace) async {
    asked++;
    await made.future;
    return Directory('run-folder');
  }

  @override
  Future<List<QuestionFile>> filesLeftBehind(
    ExerciseWorkspace workspace,
  ) async => const [];
}

/// A host whose start — spawning Python — ends when the test says so.
class _SlowHost extends FakePyRunner {
  final started = Completer<void>();
  int starts = 0;

  @override
  Future<void> start() async {
    starts++;
    await started.future;
  }
}

void main() {
  test('Stop while the folder is made: the run ends and never reaches '
      'the host', () async {
    final host = FakePyRunner();
    addTearDown(host.dispose);
    final folders = _SlowFolders();
    final output = OutputService(
      pyRunner: host,
      localizations: testLocalizations(),
      folders: folders,
    );

    final running = output.run('print("hoi")');
    await pumpEventQueue();
    expect(folders.asked, 1);
    expect(output.isRunning.value, isTrue, reason: 'Stop shows');

    await output.stop();
    expect(output.isRunning.value, isFalse, reason: 'Run is back');
    expect(output.lines.value.single.text, 'Stopped.');
    expect(output.lines.value.single.isMeta, isTrue);

    folders.made.complete();
    await running;
    expect(host.ran, isEmpty);
    expect(output.isRunning.value, isFalse);
    expect(output.lines.value, hasLength(1));
  });

  test(
    'Stop while the host starts: the run ends and never reaches it',
    () async {
      final host = _SlowHost();
      addTearDown(host.dispose);
      final output = OutputService(
        pyRunner: host,
        localizations: testLocalizations(),
      );

      final running = output.run('print("hoi")');
      await pumpEventQueue();
      expect(host.starts, 1);

      await output.stop();
      expect(output.isRunning.value, isFalse);
      expect(output.lines.value.single.text, 'Stopped.');

      host.started.complete();
      await running;
      expect(host.ran, isEmpty);
      expect(output.isRunning.value, isFalse);
    },
  );

  test('the host failing to start after Stop shows no error', () async {
    final host = _SlowHost();
    addTearDown(host.dispose);
    final output = OutputService(
      pyRunner: host,
      localizations: testLocalizations(),
    );

    final running = output.run('print("hoi")');
    await pumpEventQueue();
    await output.stop();

    host.started.completeError(StateError('no Python'));
    await running;
    expect(output.lines.value.single.text, 'Stopped.');
    expect(output.lines.value.where((l) => l.isError), isEmpty);
  });

  test('a Run after a stopped setup runs, and the stopped one starts '
      'nothing when its setup ends', () async {
    final host = FakePyRunner();
    addTearDown(host.dispose);
    final folders = _SlowFolders();
    final output = OutputService(
      pyRunner: host,
      localizations: testLocalizations(),
      folders: folders,
    );

    final first = output.run('print(1)');
    await pumpEventQueue();
    await output.stop();

    final second = output.run('print(2)');
    await pumpEventQueue();
    expect(output.isRunning.value, isTrue);
    expect(output.lines.value, isEmpty, reason: 'a new run clears the panel');

    folders.made.complete();
    await Future.wait([first, second]);
    expect(host.ran, ['print(2)']);
    expect(host.cwds, ['run-folder']);
    expect(output.isRunning.value, isTrue);

    // Stop on that run cancels it in the host, as always.
    await output.stop();
    expect(host.lastHandle.cancelled, isTrue);
    expect(output.lines.value.single.text, 'Stopped.');
    await pumpEventQueue();
    expect(output.isRunning.value, isFalse);
  });
}
