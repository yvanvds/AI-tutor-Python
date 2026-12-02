import 'dart:async';

import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:py_runner/py_runner.dart';

/// Captured output of one lesson example run (#13).
class LessonRunResult {
  const LessonRunResult({this.stdout = '', this.stderr = ''});

  final String stdout;
  final String stderr;

  bool get hasError => stderr.isNotEmpty;

  Map<String, String> toJson() => {'stdout': stdout, 'stderr': stderr};
}

/// Executes the Python inside a lesson's `<pre class="run">` block and
/// returns what it printed. The lesson WebView asks for one run per block
/// when the page loads (and again when the student presses the block's
/// run button); the result is pushed back into the page under the code.
abstract class LessonCodeRunner {
  Future<LessonRunResult> run(String code);
}

/// [LessonCodeRunner] backed by a [PyRunner]. Runs are serialised because
/// `PyRunner.run` cancels whatever is still in flight, and a lesson with
/// several examples fires all of them at once on load.
///
/// Every example runs in the lessons' own folder (#358, [LessonWorkspace]),
/// never in the app's: a file an example writes lands there, and the next
/// example of the page finds it.
class PyLessonCodeRunner implements LessonCodeRunner {
  PyLessonCodeRunner({
    required this._pyRunner,
    this._folders,
    this.timeout = const Duration(seconds: 10),
  });

  final PyRunner _pyRunner;

  /// Where an example runs (#358). The app always passes its folders
  /// ([lessonCodeRunnerProvider]); a test that does not look at the folder
  /// leaves them out, and its runs get none.
  final RunFolders? _folders;

  /// Upper bound per example — a lesson must never hang on a stray loop.
  final Duration timeout;

  Future<void> _chain = Future.value();

  @override
  Future<LessonRunResult> run(String code) {
    final next = _chain.then((_) => _runOne(code));
    _chain = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<LessonRunResult> _runOne(String code) async {
    final cwd = await _folder();
    final RunHandle handle;
    try {
      await _pyRunner.start();
      // `run` throws synchronously if the host died right after `start`
      // resolved (#7); the lesson page must get a result either way.
      handle = _pyRunner.run(code, cwd: cwd, timeout: timeout);
    } catch (e) {
      return LessonRunResult(stderr: '[Python host error] $e');
    }
    final out = StringBuffer();
    final err = StringBuffer();
    final subs = <StreamSubscription<dynamic>>[
      handle.stdout.listen(out.write),
      handle.stderr.listen(err.write),
      // A lesson example has no keyboard; answer `input()` with an empty
      // line so the run terminates instead of waiting forever.
      handle.inputRequests.listen(
        (req) => handle.respondToInput(req.requestId, ''),
      ),
    ];

    try {
      final result = await handle.done;
      if (result.exception != null) {
        final tb = result.exception!.traceback;
        err.write(
          tb.isNotEmpty
              ? tb
              : '${result.exception!.type}: ${result.exception!.message}',
        );
      }
    } catch (e) {
      err.write('$e');
    } finally {
      for (final s in subs) {
        await s.cancel();
      }
    }

    return LessonRunResult(
      stdout: out.toString().trimRight(),
      stderr: err.toString().trimRight(),
    );
  }

  /// The path of the lessons' folder, or `null` when there are no folders
  /// or it cannot be made: the example then still runs, as before #358.
  Future<String?> _folder() async {
    final folders = _folders;
    if (folders == null) return null;
    try {
      return (await folders.folderFor(const LessonWorkspace())).path;
    } catch (e) {
      debugPrint('Run folder: none for this lesson example: $e');
      return null;
    }
  }
}

/// Own Python host for lesson examples, separate from the practice editor's
/// `OutputService` host so a lesson loading never cancels a student's run.
/// A provider of its own so that an end-to-end flow hands in its host and
/// keeps the rest of [lessonCodeRunnerProvider] as the app builds it.
final lessonPyRunnerProvider = Provider<PyRunner>((ref) {
  final pyRunner = PyRunner(
    locator: const InstallerPyHostLocator(devMode: kDebugMode),
  );
  ref.onDispose(() async {
    await pyRunner.shutdown();
  });
  return pyRunner;
});

/// The runner behind a lesson's live examples: the lessons' host, and the
/// lessons' folder under the app's temp folder (#358).
final lessonCodeRunnerProvider = Provider<LessonCodeRunner>(
  (ref) => PyLessonCodeRunner(
    pyRunner: ref.watch(lessonPyRunnerProvider),
    folders: ref.watch(runFoldersProvider),
  ),
);
