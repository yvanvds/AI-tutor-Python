// Issue #13 — PyLessonCodeRunner must never let a lesson hang or throw:
// a host that cannot start becomes an error result the page can show.
//
// Real Python execution needs the bundled host next to the installed exe,
// which no test runner has; the happy path is covered by the widget test
// over a scripted runner.
//
// These tests run in the plain test zone on purpose: a spawn failure must
// reach the caller only, never as a stray unhandled error (#33).
//
// Issue #358 — an example ran in the app's own folder, usually the
// installation folder: what it wrote landed among the app's files. Now it
// runs in the lessons' folder under the app's temp folder; real folders on
// disk, over a `FakePyRunner` that records the `cwd` it was handed.

import 'dart:io';

import 'package:ai_tutor_python/services/lesson/lesson_code_runner.dart';
import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:py_runner/py_runner.dart';

import '../../helpers/delete_dir.dart';
import '../../helpers/fake_py_runner.dart';

class _MockPyRunner extends Mock implements PyRunner {}

class _MissingHostLocator implements PyHostLocator {
  @override
  Future<PyHostPaths> resolve() async {
    throw StateError('no python host here');
  }
}

void main() {
  test(
    'a host that fails to start yields an error result, not a throw',
    () async {
      final runner = PyLessonCodeRunner(
        pyRunner: PyRunner(locator: _MissingHostLocator()),
      );

      final result = await runner.run('print(1)');

      expect(result.stdout, isEmpty);
      expect(result.hasError, isTrue);
      expect(result.stderr, contains('Python host error'));
      expect(result.stderr, contains('no python host here'));
    },
  );

  test('runs are serialised and each gets its own result', () async {
    final runner = PyLessonCodeRunner(
      pyRunner: PyRunner(locator: _MissingHostLocator()),
    );

    final results = await Future.wait([
      runner.run('print(1)'),
      runner.run('print(2)'),
    ]);

    expect(results, hasLength(2));
    for (final r in results) {
      expect(r.hasError, isTrue);
    }
  });

  test(
    'a host that is gone when the run is sent yields an error result (#7)',
    () async {
      final pyRunner = _MockPyRunner();
      when(() => pyRunner.start()).thenAnswer((_) async {});
      when(
        () => pyRunner.run(
          any(),
          cwd: any(named: 'cwd'),
          timeout: any(named: 'timeout'),
        ),
      ).thenThrow(StateError('PyRunner is not ready (status: crashed)'));

      final result = await PyLessonCodeRunner(pyRunner: pyRunner)
          .run('print(1)');

      expect(result.hasError, isTrue);
      expect(result.stderr, contains('Python host error'));
      expect(result.stderr, contains('not ready'));
    },
  );

  group('the folder an example runs in (#358)', () {
    late Directory root;
    late Directory temp;
    late FakePyRunner host;

    setUp(() {
      root = Directory.systemTemp.createTempSync('lesson_runner_test_');
      temp = Directory(p.join(root.path, 'temp'))..createSync();
      host = FakePyRunner();
    });

    tearDown(() async {
      await host.dispose();
      await deleteDirRetrying(root);
    });

    PyLessonCodeRunner runner({RunFolders? folders}) => PyLessonCodeRunner(
      pyRunner: host,
      folders:
          folders ??
          DiskRunFolders(
            tempDir: () async => temp,
            playgroundDir: () async => Directory(p.join(root.path, 'pg')),
          ),
    );

    /// Runs [code] and has the fake host print [stdout] and end the run.
    Future<LessonRunResult> run(
      PyLessonCodeRunner lessons,
      String code, {
      String stdout = '',
    }) async {
      final before = host.ran.length;
      final result = lessons.run(code);
      for (var i = 0; i < 100 && host.ran.length == before; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(host.ran, hasLength(before + 1), reason: 'the run never came');
      host.lastHandle
        ..emitStdout(stdout)
        ..complete(
          const RunResult(status: RunStatus.ok, duration: Duration.zero),
        );
      return result;
    }

    test('a lesson run gets a cwd outside the installation folder: the '
        "lessons' folder under the app's temp folder", () async {
      final result = await run(runner(), 'print(1)', stdout: '1\n');

      expect(result.stdout, '1');
      final cwd = host.cwds.single;
      expect(cwd, p.joinAll([temp.path, ...DiskRunFolders.lessonPath]));
      expect(Directory(cwd!).existsSync(), isTrue);
      final exe = p.dirname(Platform.resolvedExecutable);
      expect(p.equals(cwd, exe) || p.isWithin(exe, cwd), isFalse);
      expect(p.equals(cwd, Directory.current.path), isFalse);
    });

    test('every example runs in the same folder, so the next example finds '
        'what one wrote', () async {
      final lessons = runner();
      await run(lessons, 'open("notitie.txt", "w").write("x")');
      File(p.join(host.cwds.single!, 'notitie.txt')).writeAsStringSync('x');
      await run(lessons, 'print(open("notitie.txt").read())');

      expect(host.cwds, hasLength(2));
      expect(host.cwds.last, host.cwds.first);
      expect(File(p.join(host.cwds.last!, 'notitie.txt')).existsSync(), isTrue);
    });

    test('a folder that cannot be made does not stop the example', () async {
      final result = await run(
        runner(
          folders: DiskRunFolders(
            tempDir: () async => throw const FileSystemException('no temp'),
            playgroundDir: () async => root,
          ),
        ),
        'print(1)',
        stdout: '1',
      );

      expect(result.stdout, '1');
      expect(result.hasError, isFalse);
      expect(host.cwds.single, isNull);
    });
  });

  test('LessonRunResult serialises both streams', () {
    const r = LessonRunResult(stdout: 'a', stderr: 'b');
    expect(r.toJson(), {'stdout': 'a', 'stderr': 'b'});
    expect(const LessonRunResult().hasError, isFalse);
  });
}
