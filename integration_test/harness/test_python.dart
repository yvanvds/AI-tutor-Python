// A real Python for the flows that run one (#357, #358).
//
// Explicit only — never whatever `python` happens to be on the PATH:
// `PY_RUNNER_TEST_PYTHON` (as the py_runner package's own tests take it),
// else the dev bundle of the checkout the app runs from, as `flutter run`
// finds it (#75); with the checkout's `host.py` (stdlib only). CI has
// neither, and no flow there runs Python: a flow skips its real-Python test
// and prints [testPython]'s reason.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:py_runner/py_runner.dart';

/// The Python to run, or why there is none.
({PyHostPaths? paths, String? why}) testPython() {
  var dir = Directory(p.dirname(Platform.resolvedExecutable));
  String? root;
  for (var i = 0; i < 8; i++) {
    final host = p.join(dir.path, 'packages', 'py_runner', 'python', 'host.py');
    if (File(host).existsSync()) {
      root = dir.path;
      break;
    }
    dir = dir.parent;
  }
  if (root == null) return (paths: null, why: 'no checkout above the app');
  final host = p.join(root, 'packages', 'py_runner', 'python', 'host.py');
  final override = Platform.environment['PY_RUNNER_TEST_PYTHON'];
  if (override != null && override.isNotEmpty) {
    return (
      paths: PyHostPaths(pythonExecutable: override, hostScript: host),
      why: null,
    );
  }
  final bundle = p.join(root, 'build', 'python_bundle', 'python', 'python.exe');
  if (File(bundle).existsSync()) {
    return (
      paths: PyHostPaths(pythonExecutable: bundle, hostScript: host),
      why: null,
    );
  }
  return (
    paths: null,
    why:
        'no Python: set PY_RUNNER_TEST_PYTHON or build the dev bundle '
        '(tooling/python/build_bundle.ps1)',
  );
}

/// A [PyHostLocator] that hands out [paths], whatever is installed.
class FixedPython extends PyHostLocator {
  const FixedPython(this.paths);
  final PyHostPaths paths;

  @override
  Future<PyHostPaths> resolve() async => paths;
}
