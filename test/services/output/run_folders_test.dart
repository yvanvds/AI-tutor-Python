// Issue #357 — the code of a run used to run in the app's own folder,
// usually the installation folder: `open("punten.csv")` found nothing
// there, and what the code wrote landed among the app's files. Now every
// run gets a folder: the question's own under the app's temp folder, with
// its data files in it, or the Playground's fixed one under the app data.
//
// Real folders on disk (a temp folder of the test's own), the real
// `OutputService` over a `FakePyRunner` that records the `cwd` it was
// handed.

import 'dart:io';

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/services/output/output_service.dart';
import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:ai_tutor_python/services/playground/playground_file_store.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/delete_dir.dart';
import '../../helpers/fake_py_runner.dart';
import '../../helpers/localization.dart';
import '../../helpers/test_app_mode.dart';

const _csv = 'naam,punt\nAn,14\nBert,11\n';
const _punten = QuestionFile(name: 'punten.csv', content: _csv);

void main() {
  late Directory root;
  late Directory temp;
  late Directory appData;
  late DiskRunFolders folders;

  setUp(() {
    root = Directory.systemTemp.createTempSync('run_folders_test_');
    temp = Directory(p.join(root.path, 'temp'))..createSync();
    appData = Directory(p.join(root.path, 'appdata'))..createSync();
    folders = DiskRunFolders(
      tempDir: () async => temp,
      playgroundDir: () async =>
          playgroundWorkDir(kTestSchoolMode, appData, 'student-1'),
    );
  });

  tearDown(() => deleteDirRetrying(root));

  /// Waits for [dir] to be gone: the folder of the question before is
  /// deleted without being waited for.
  Future<void> gone(Directory dir) async {
    for (var i = 0; i < 100 && dir.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(dir.existsSync(), isFalse, reason: '${dir.path} is still there');
  }

  group('an exercise', () {
    test('runs in a folder of its own under the app\'s temp folder, with its '
        'data files in it', () async {
      final workspace = ExerciseWorkspace.next(files: const [_punten]);
      final dir = await folders.folderFor(workspace);
      expect(
        p.isWithin(
          p.joinAll([temp.path, ...DiskRunFolders.exercisesPath]),
          dir.path,
        ),
        isTrue,
      );
      expect(File(p.join(dir.path, 'punten.csv')).readAsStringSync(), _csv);
    });

    test('keeps what its runs wrote until the next question, whose folder '
        'replaces it', () async {
      final first = ExerciseWorkspace.next(files: const [_punten]);
      final dir = await folders.folderFor(first);
      File(p.join(dir.path, 'resultaat.txt')).writeAsStringSync('12.5');

      // A second run of the same question: the same folder, the file kept.
      expect((await folders.folderFor(first)).path, dir.path);
      expect(File(p.join(dir.path, 'resultaat.txt')).existsSync(), isTrue);

      final next = ExerciseWorkspace.next();
      final nextDir = await folders.folderFor(next);
      expect(nextDir.path, isNot(dir.path));
      expect(nextDir.listSync(), isEmpty);
      await gone(dir);
    });

    test(
      'a folder that went missing is made again, with the data files',
      () async {
        final workspace = ExerciseWorkspace.next(files: const [_punten]);
        final dir = await folders.folderFor(workspace);
        dir.deleteSync(recursive: true);
        final again = await folders.folderFor(workspace);
        expect(File(p.join(again.path, 'punten.csv')).readAsStringSync(), _csv);
      },
    );
  });

  group('the Playground', () {
    test('runs in one fixed folder under the app data, per student, that '
        'stays', () async {
      final dir = await folders.folderFor(const PlaygroundWorkspace());
      expect(dir.path, p.join(appData.path, 'playground_workdir', 'student-1'));
      expect(dir.existsSync(), isTrue);
      File(p.join(dir.path, 'log.txt')).writeAsStringSync('x');
      // An exercise in between does not touch it.
      await folders.folderFor(ExerciseWorkspace.next());
      expect(
        (await folders.folderFor(const PlaygroundWorkspace())).path,
        dir.path,
      );
      expect(File(p.join(dir.path, 'log.txt')).existsSync(), isTrue);
    });

    test('is not the folder the playground keeps its .py files in (#344)', () {
      final files = playgroundBaseDir(kTestSchoolMode, appData).path;
      final work = playgroundWorkDir(
        kTestSchoolMode,
        appData,
        'student-1',
      ).path;
      expect(p.isWithin(files, work), isFalse);
      expect(p.equals(files, work), isFalse);
    });

    test('stand-alone, it is in the stand-alone mode\'s own data folder', () {
      const mode = StandaloneMode();
      expect(
        p.isWithin(
          mode.localDataDir(appData).path,
          playgroundWorkDir(mode, appData, 'local').path,
        ),
        isTrue,
      );
    });
  });

  // #358: a lesson's live examples ran in the app's own folder too.
  group('a lesson example', () {
    test('runs in one fixed folder under the app\'s temp folder, made when it '
        'is not there, that keeps what an example wrote', () async {
      final dir = await folders.folderFor(const LessonWorkspace());
      expect(dir.path, p.joinAll([temp.path, ...DiskRunFolders.lessonPath]));
      expect(dir.existsSync(), isTrue);
      File(p.join(dir.path, 'notitie.txt')).writeAsStringSync('x');

      expect((await folders.folderFor(const LessonWorkspace())).path, dir.path);
      expect(File(p.join(dir.path, 'notitie.txt')).existsSync(), isTrue);

      dir.deleteSync(recursive: true);
      expect(
        (await folders.folderFor(const LessonWorkspace())).existsSync(),
        isTrue,
      );
    });

    test('is not an exercise\'s folder nor the Playground\'s, and neither an '
        'exercise coming and going nor the clean-up of stale exercise '
        'folders touches it', () async {
      final lesson = await folders.folderFor(const LessonWorkspace());
      File(p.join(lesson.path, 'notitie.txt')).writeAsStringSync('x');
      final exercises = p.joinAll([temp.path, ...DiskRunFolders.exercisesPath]);
      expect(p.isWithin(exercises, lesson.path), isFalse);
      final playground = await folders.folderFor(const PlaygroundWorkspace());
      expect(p.equals(playground.path, lesson.path), isFalse);

      // Another process, to which the lesson folder is a day old.
      final later = DiskRunFolders(
        tempDir: () async => temp,
        playgroundDir: () async => appData,
        clock: () => DateTime.now().add(const Duration(days: 1)),
        processId: 4243,
      );
      final first = await later.folderFor(ExerciseWorkspace.next());
      await later.sweeping;
      await later.folderFor(ExerciseWorkspace.next());
      await gone(first);
      expect(File(p.join(lesson.path, 'notitie.txt')).existsSync(), isTrue);
    });
  });

  group('filesLeftBehind', () {
    test('is what the runs wrote or changed, not a data file as it was '
        'given', () async {
      const namen = QuestionFile(name: 'namen.txt', content: 'An\n');
      final workspace = ExerciseWorkspace.next(files: const [_punten, namen]);
      final dir = await folders.folderFor(workspace);
      // Python on Windows writes \r\n; the grader gets \n.
      File(p.join(dir.path, 'resultaat.txt'))
          .writeAsStringSync('12.5\r\nok\r\n');
      File(p.join(dir.path, 'namen.txt')).writeAsStringSync('An\nBert\n');

      final left = await folders.filesLeftBehind(workspace);
      expect(left, const [
        QuestionFile(name: 'namen.txt', content: 'An\nBert\n'),
        QuestionFile(name: 'resultaat.txt', content: '12.5\nok\n'),
      ]);
    });

    test('is bounded like the question\'s files: 3 files of 4 KB, text, and '
        'no folders', () async {
      final workspace = ExerciseWorkspace.next();
      final dir = await folders.folderFor(workspace);
      File(p.join(dir.path, 'a_groot.txt'))
          .writeAsStringSync('a' * (QuestionFile.maxBytes + 1));
      File(p.join(dir.path, 'b_beeld.png'))
          .writeAsBytesSync([0xff, 0xfe, 0x00, 0x81]);
      Directory(p.join(dir.path, 'c_map')).createSync();
      for (final name in ['d.txt', 'e.txt', 'f.txt', 'g.txt']) {
        File(p.join(dir.path, name)).writeAsStringSync(name);
      }

      final left = await folders.filesLeftBehind(workspace);
      expect(left.map((f) => f.name), ['d.txt', 'e.txt', 'f.txt']);
    });

    test('is nothing for a question whose folder no run made, or one that '
        'is not the last', () async {
      expect(await folders.filesLeftBehind(ExerciseWorkspace.next()), isEmpty);
      final old = ExerciseWorkspace.next();
      final dir = await folders.folderFor(old);
      File(p.join(dir.path, 'x.txt')).writeAsStringSync('x');
      await folders.folderFor(ExerciseWorkspace.next());
      expect(await folders.filesLeftBehind(old), isEmpty);
    });
  });

  // An app that did not close cleanly leaves its last question's folder in
  // the temp folder. The first exercise folder of a process clears those,
  // once they are 12 h old — and nothing else.
  group('clean-up of stale exercise folders', () {
    const me = 4242;
    late Directory exercises;

    /// A process with id [me] whose clock runs [age] ahead of the folders
    /// the test makes: they are that old to it.
    DiskRunFolders process({Duration age = const Duration(hours: 13)}) =>
        DiskRunFolders(
          tempDir: () async => temp,
          playgroundDir: () async => appData,
          clock: () => DateTime.now().add(age),
          processId: me,
        );

    Directory folder(String name, {Directory? under}) =>
        Directory(p.join((under ?? exercises).path, name))
          ..createSync(recursive: true);

    File fileIn(Directory dir, [String name = 'resultaat.txt']) =>
        File(p.join(dir.path, name))..writeAsStringSync('x');

    setUp(() {
      exercises = Directory(
        p.joinAll([temp.path, ...DiskRunFolders.exercisesPath]),
      )..createSync(recursive: true);
    });

    test('deletes what another process left more than 12 h ago, and '
        'nothing younger', () async {
      final left = folder('1001_7');
      fileIn(left);

      await process(age: const Duration(hours: 11)).sweepStale();
      expect(left.existsSync(), isTrue, reason: '11 h old is not stale');

      await process().sweepStale();
      expect(left.existsSync(), isFalse);
      expect(exercises.existsSync(), isTrue);
    });

    test('runs once, started by the first exercise folder', () async {
      final left = folder('1001_7');
      final folders = process();
      expect(folders.sweeping, isNull);
      await folders.folderFor(ExerciseWorkspace.next());
      final sweep = folders.sweeping;
      expect(sweep, isNotNull);
      await sweep;
      expect(left.existsSync(), isFalse);
      await folders.folderFor(ExerciseWorkspace.next());
      expect(folders.sweeping, same(sweep));
    });

    test('never deletes a folder of this process, nor the live folder of the '
        'question in front of the student', () async {
      final mine = folder('${me}_0');
      fileIn(mine);
      final folders = process();
      final live = await folders.folderFor(
        ExerciseWorkspace.next(files: const [_punten]),
      );
      await folders.sweeping;
      await folders.sweepStale();

      expect(mine.existsSync(), isTrue);
      expect(await folders.deleteIfStale(live), isFalse);
      expect(File(p.join(live.path, 'punten.csv')).existsSync(), isTrue);
    });

    test('never deletes anything outside its own root, nor what is not an '
        'exercise folder in it', () async {
      final besideRoot = folder('1001_1', under: exercises.parent);
      final inTemp = folder('1001_2', under: temp);
      final elsewhere = folder('1001_3', under: appData);
      final deeper = folder(p.join('notes', '1001_4'));
      final notOurs = [folder('notes'), folder('1001_x'), folder('_1001')];
      final aFile = File(p.join(exercises.path, '1001_5'))
        ..writeAsStringSync('x');
      final folders = process();

      for (final dir in [besideRoot, inTemp, elsewhere, deeper]) {
        expect(await folders.deleteIfStale(dir), isFalse, reason: dir.path);
      }
      await folders.sweepStale();

      for (final dir in [besideRoot, inTemp, elsewhere, deeper, ...notOurs]) {
        expect(dir.existsSync(), isTrue, reason: dir.path);
      }
      expect(aFile.existsSync(), isTrue);
    });

    test('never follows a link out of its root: neither a link named like '
        'an exercise folder nor one inside a stale folder', () async {
      final outside = folder('buiten', under: temp);
      final kept = fileIn(outside, 'bewaren.txt');
      Link(p.join(exercises.path, '1001_8')).createSync(outside.path);
      final left = folder('1001_9');
      Link(p.join(left.path, 'naar_buiten')).createSync(outside.path);

      await process().sweepStale();

      expect(left.existsSync(), isFalse);
      expect(kept.existsSync(), isTrue);
      expect(kept.readAsStringSync(), 'x');
    });

    test('survives a folder with a file still open: the rest is cleared, '
        'and it goes once the file is closed', () async {
      final held = folder('1001_6');
      final open = File(p.join(held.path, 'open.txt'))
          .openSync(mode: FileMode.write);
      addTearDown(() {
        try {
          open.closeSync();
        } on FileSystemException {
          // Closed by the test.
        }
      });
      final free = folder('1001_7');
      fileIn(free);

      await expectLater(process().sweepStale(), completes);
      expect(free.existsSync(), isFalse);
      if (Platform.isWindows) expect(held.existsSync(), isTrue);

      open.closeSync();
      await process().sweepStale();
      expect(held.existsSync(), isFalse);
    });

    test('survives a folder that is gone already, and a root that is not '
        'there', () async {
      final folders = process();
      expect(
        await folders.deleteIfStale(
          Directory(p.join(exercises.path, '1001_404')),
        ),
        isFalse,
      );

      // Two clean-ups at once: each finds folders the other deleted.
      for (var i = 0; i < 20; i++) {
        fileIn(folder('1001_$i'));
      }
      await expectLater(
        Future.wait([process().sweepStale(), process().sweepStale()]),
        completes,
      );
      expect(exercises.listSync(), isEmpty);

      exercises.deleteSync(recursive: true);
      await expectLater(process().sweepStale(), completes);
    });
  });

  group('OutputService', () {
    late FakePyRunner runner;
    late OutputService output;

    setUp(() {
      runner = FakePyRunner();
      output = OutputService(
        pyRunner: runner,
        localizations: testLocalizations(),
        folders: folders,
      );
    });

    tearDown(() => runner.dispose());

    test('a run for a question with files gets a cwd in which those files '
        'are', () async {
      await output.run(
        'print(open("punten.csv").read())',
        workspace: ExerciseWorkspace.next(files: const [_punten]),
      );
      final cwd = runner.cwds.single;
      expect(cwd, isNotNull);
      expect(File(p.join(cwd!, 'punten.csv')).readAsStringSync(), _csv);
    });

    test('a run without files does not run in the installation folder any '
        'more', () async {
      await output.run('print(1)');
      await output.run('print(2)', workspace: ExerciseWorkspace.next());
      for (final cwd in runner.cwds) {
        expect(cwd, isNotNull);
        expect(p.isWithin(temp.path, cwd!), isTrue);
        final exe = p.dirname(Platform.resolvedExecutable);
        expect(p.equals(cwd, exe) || p.isWithin(exe, cwd), isFalse);
        expect(p.equals(cwd, Directory.current.path), isFalse);
      }
    });

    test('a Playground run gets the Playground\'s folder', () async {
      await output.run('print(1)', workspace: const PlaygroundWorkspace());
      expect(
        runner.cwds.single,
        p.join(appData.path, 'playground_workdir', 'student-1'),
      );
    });

    test('without folders (a test that does not look) a run gets none, as '
        'before', () async {
      final bare = OutputService(
        pyRunner: runner,
        localizations: testLocalizations(),
      );
      await bare.run('print(1)');
      expect(runner.cwds.single, isNull);
    });

    test('a folder that cannot be made does not stop the run', () async {
      final broken = OutputService(
        pyRunner: runner,
        localizations: testLocalizations(),
        folders: DiskRunFolders(
          tempDir: () async => throw const FileSystemException('no temp'),
          playgroundDir: () async => appData,
        ),
      );
      await broken.run('print(1)');
      expect(runner.ran, ['print(1)']);
      expect(runner.cwds.single, isNull);
    });
  });
}
