// The folder a student's code runs in (#357).
//
// Before #357 a run got no working directory, so the code ran in the app's
// own: usually the installation folder. `open("punten.csv")` found nothing
// there, and a file the code wrote landed among the app's files and was
// gone at the next update. Now every run of the editor gets a folder:
//
//   - an exercise in the practice view: a folder of its own per question,
//     under the app's temp folder
//     (`<temp>/ai_tutor_python/exercises/<process>_<question>`). The
//     question's data files are written in it before the first run; what
//     the code writes there stays until the next question, whose folder
//     replaces it.
//   - the Playground: one fixed folder per student under the app data
//     (`<app data>/playground_workdir/<student>`, in stand-alone mode under
//     its own folder), so a file written there is still there the next day.
//     Not the folder the playground keeps its `.py` files in (#344): what a
//     program writes would show up among them, and the sync (#31) would
//     look at it.
//
// A lesson's live examples (`<pre class="run">`, #13) get one too (#358):
// a fixed folder under the app's temp folder
// (`<temp>/ai_tutor_python/lesson`), shared by every example, so one
// example can read what another wrote before it, and a file an example
// writes never lands in the installation folder.
//
// The folder goes to the host as the `cwd` of the `exec` frame
// (`PyRunner.run`), and the worker `os.chdir`s into it.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/playground/playground_file_store.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where a run of the editor happens (#357).
sealed class RunWorkspace {
  const RunWorkspace();
}

/// The exercise in the practice view: [serial] names the question, so a
/// new question gets a new folder; [files] are its data files.
final class ExerciseWorkspace extends RunWorkspace {
  const ExerciseWorkspace({this.serial = 0, this.files = const []});

  /// The workspace of the question that just came in — or, without
  /// [files], of the gap until the next one does. Numbered across the
  /// process, so a tutor started again (a new sign-in) never gets the
  /// folder of a question from before.
  factory ExerciseWorkspace.next({List<QuestionFile> files = const []}) =>
      ExerciseWorkspace(serial: ++_lastSerial, files: files);

  static int _lastSerial = 0;

  final int serial;
  final List<QuestionFile> files;
}

/// The Playground: always the same folder.
final class PlaygroundWorkspace extends RunWorkspace {
  const PlaygroundWorkspace();
}

/// A lesson's live examples (#358): always the same folder, for every
/// example of every lesson page.
final class LessonWorkspace extends RunWorkspace {
  const LessonWorkspace();
}

/// Makes the folder a run happens in, and reads back what the runs of an
/// exercise left there.
abstract interface class RunFolders {
  /// The folder for a run in [workspace], made when it is not there yet,
  /// with an exercise's data files in it.
  Future<Directory> folderFor(RunWorkspace workspace);

  /// The files the runs of [workspace] left in its folder (#357): written
  /// by the code, or a data file it changed. A data file as the question
  /// gave it is not one. Bounded like the question's own files: a name
  /// only, at most [QuestionFile.maxFiles] files of at most
  /// [QuestionFile.maxBytes], text; the rest is left out and logged.
  /// Empty when no run of [workspace] made its folder.
  Future<List<QuestionFile>> filesLeftBehind(ExerciseWorkspace workspace);
}

/// [RunFolders] on disk: the app's temp folder for exercises and lesson
/// examples, the Playground's folder for the Playground.
class DiskRunFolders implements RunFolders {
  /// [clock] and [processId] are this process's time and id; a test hands
  /// in its own to check the clean-up of stale folders ([sweepStale]).
  DiskRunFolders({
    required this._tempDir,
    required this._playgroundDir,
    this._clock = DateTime.now,
    int? processId,
  }) : _processId = processId ?? pid;

  /// The app's temp folder (`getTemporaryDirectory`).
  final Future<Directory> Function() _tempDir;

  /// The Playground's folder ([playgroundWorkDir]).
  final Future<Directory> Function() _playgroundDir;

  final DateTime Function() _clock;
  final int _processId;

  /// The folder under the temp folder that holds the exercise folders.
  static const List<String> exercisesPath = ['ai_tutor_python', 'exercises'];

  /// The folder under the temp folder the lesson examples run in (#358).
  /// Next to [exercisesPath], not in it: the clean-up of stale exercise
  /// folders never looks at it.
  static const List<String> lessonPath = ['ai_tutor_python', 'lesson'];

  /// How old the exercise folder of another process must be before it is
  /// cleared away: one left behind by an app that did not close cleanly.
  static const Duration staleAfter = Duration(hours: 12);

  /// The name of an exercise folder: `<process id>_<question serial>`.
  static final RegExp _exerciseFolderName = RegExp(r'^(\d+)_(\d+)$');

  _ExerciseFolder? _exercise;
  Future<void>? _sweep;

  /// The clean-up the first exercise folder of this process started
  /// ([sweepStale]); `null` before that. A test waits for it.
  @visibleForTesting
  Future<void>? get sweeping => _sweep;

  /// `<temp>/ai_tutor_python/exercises`: the exercise folders, and the only
  /// folder the clean-up looks in.
  Future<Directory> exercisesRoot() async =>
      Directory(p.joinAll([(await _tempDir()).path, ...exercisesPath]));

  @override
  Future<Directory> folderFor(RunWorkspace workspace) async {
    switch (workspace) {
      case PlaygroundWorkspace():
        final dir = await _playgroundDir();
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
      case ExerciseWorkspace():
        return _exerciseFolder(workspace);
      case LessonWorkspace():
        final dir = Directory(
          p.joinAll([(await _tempDir()).path, ...lessonPath]),
        );
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
    }
  }

  Future<Directory> _exerciseFolder(ExerciseWorkspace workspace) async {
    final current = _exercise;
    if (current != null && current.serial == workspace.serial) {
      if (await current.dir.exists()) return current.dir;
    } else if (current != null) {
      // The question before: its folder goes with it.
      unawaited(_deleteQuietly(current.dir));
    }
    final base = await exercisesRoot();
    _sweep ??= sweepStale();
    final dir = Directory(
      p.join(base.path, '${_processId}_${workspace.serial}'),
    );
    await dir.create(recursive: true);
    for (final file in workspace.files) {
      try {
        await File(p.join(dir.path, file.name))
            .writeAsString(file.content, flush: true);
      } catch (e) {
        debugPrint('Run folder: cannot write ${file.name}: $e');
      }
    }
    _exercise = _ExerciseFolder(workspace.serial, dir);
    return dir;
  }

  @override
  Future<List<QuestionFile>> filesLeftBehind(
    ExerciseWorkspace workspace,
  ) async {
    final current = _exercise;
    if (current == null || current.serial != workspace.serial) return const [];
    try {
      if (!await current.dir.exists()) return const [];
      final given = {
        for (final f in workspace.files) f.name: _sameLineEnds(f.content),
      };
      final files = <File>[];
      await for (final entity in current.dir.list(followLinks: false)) {
        if (entity is File) files.add(entity);
      }
      files.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
      final out = <QuestionFile>[];
      final dropped = <String>[];
      for (final file in files) {
        final name = p.basename(file.path);
        final problem = QuestionFile.problemWithName(name);
        if (problem != null) {
          dropped.add('$name: $problem');
          continue;
        }
        final length = await file.length();
        if (length > QuestionFile.maxBytes) {
          dropped.add(
            '$name: $length bytes, more than ${QuestionFile.maxBytes}',
          );
          continue;
        }
        final String content;
        try {
          content = _sameLineEnds(utf8.decode(await file.readAsBytes()));
        } on FormatException {
          dropped.add('$name: not text');
          continue;
        }
        if (given[name] == content) continue;
        if (out.length == QuestionFile.maxFiles) {
          dropped.add('$name: more than ${QuestionFile.maxFiles} files');
          continue;
        }
        out.add(QuestionFile(name: name, content: content));
      }
      if (dropped.isNotEmpty) {
        debugPrint('Run folder: files left out (#357): ${dropped.join('; ')}');
      }
      return out;
    } catch (e) {
      debugPrint('Run folder: cannot read ${current.dir.path}: $e');
      return const [];
    }
  }

  /// Python on Windows writes `\r\n`; the grader reads the text, not the
  /// line ends, and a data file the code did not change must not look
  /// changed.
  static String _sameLineEnds(String text) => text.replaceAll('\r\n', '\n');

  static Future<void> _deleteQuietly(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      // A program of the question before that still holds a file open; the
      // folder is left for the next sweep.
      debugPrint('Run folder: cannot delete ${dir.path}: $e');
    }
  }

  /// Clears the exercise folders other processes left behind: an app that
  /// did not close cleanly leaves its last question's folder. Run once, by
  /// the first exercise folder of this process. Looks only in
  /// [exercisesRoot], and deletes only what [deleteIfStale] allows. Best
  /// effort: never throws.
  Future<void> sweepStale() async {
    try {
      final root = await exercisesRoot();
      if (!await root.exists()) return;
      final entries = <FileSystemEntity>[];
      await for (final entity in root.list(followLinks: false)) {
        entries.add(entity);
      }
      for (final entity in entries) {
        // A link (a junction, on Windows) is listed as a link, not as a
        // folder: what it points to is never looked at.
        if (entity is Directory) await deleteIfStale(entity);
      }
    } catch (e) {
      debugPrint('Run folder: clean-up of stale folders failed: $e');
    }
  }

  /// Deletes [dir] when it is an exercise folder of another process that
  /// nothing touched for [staleAfter]: a folder right in [exercisesRoot]
  /// (not a link to one), named `<process id>_<serial>` with another
  /// process id than this one's, and not the folder of the question in
  /// front of the student. Whether it deleted it.
  ///
  /// A folder that is gone already, or that holds a file still open (a
  /// program of that other app, the virus scanner), is left as it is, or
  /// as far as the delete got: the next clean-up tries again.
  @visibleForTesting
  Future<bool> deleteIfStale(Directory dir) async {
    try {
      final root = await exercisesRoot();
      final path = p.normalize(dir.absolute.path);
      if (!p.equals(p.dirname(path), p.normalize(root.absolute.path))) {
        return false;
      }
      final match = _exerciseFolderName.firstMatch(p.basename(path));
      final owner = match == null ? null : int.tryParse(match.group(1)!);
      if (owner == null || owner == _processId) return false;
      final live = _exercise?.dir;
      if (live != null && p.equals(p.normalize(live.absolute.path), path)) {
        return false;
      }
      final type = await FileSystemEntity.type(dir.path, followLinks: false);
      if (type != FileSystemEntityType.directory) return false;
      final modified = (await dir.stat()).modified;
      if (_clock().difference(modified) <= staleAfter) return false;
      await dir.delete(recursive: true);
      return true;
    } catch (e) {
      debugPrint('Run folder: stale ${dir.path} not deleted: $e');
      return false;
    }
  }
}

class _ExerciseFolder {
  const _ExerciseFolder(this.serial, this.dir);
  final int serial;
  final Directory dir;
}

/// The Playground's working folder (#357): `<app data>/playground_workdir`
/// with a folder per student in it ([uid]; none before a sign-in), in the
/// mode's own data folder (`AppMode.localDataDir`), as the playground's
/// files are (`playgroundBaseDir`) — but not in theirs.
Directory playgroundWorkDir(AppMode mode, Directory appData, String? uid) {
  final base = p.join(mode.localDataDir(appData).path, 'playground_workdir');
  return Directory(uid == null ? base : p.join(base, uid));
}

/// The app's temp folder, which holds the exercise folders. A provider so
/// that the end-to-end harness points it at a folder of its own.
final runTempDirProvider = Provider<Future<Directory> Function()>(
  (ref) => getTemporaryDirectory,
);

/// The folders runs of the editor happen in. Built once: the student and
/// the mode are read when the Playground's folder is needed, so a sign-in
/// does not replace it, nor the output service that holds it.
final runFoldersProvider = Provider<RunFolders>(
  (ref) => DiskRunFolders(
    tempDir: () => ref.read(runTempDirProvider)(),
    playgroundDir: () async => playgroundWorkDir(
      ref.read(appModeProvider),
      await ref.read(playgroundAppDataDirProvider)(),
      ref.read(authServiceProvider)?.oid,
    ),
  ),
);

/// The workspace of the question in front of the student (#357): set by
/// the tutor when a question comes in, with the data files of a code
/// question, and replaced by an empty one when the next is planned.
final exerciseWorkspaceProvider = StateProvider<ExerciseWorkspace>(
  (_) => const ExerciseWorkspace(),
);
