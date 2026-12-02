# py_runner

Dart side of the long-lived Python host that drives the AI tutor's Output
panel. Owns one `python.exe` process per app session, talks to it over
newline-delimited UTF-8 JSON frames on stdin/stdout, and exposes a streaming
`PyRunner` / `RunHandle` API.

The full design — wire protocol, package layout, multi-step rollout — lives in
[`PYTHON_IMPLEMENTATION.md`](../../PYTHON_IMPLEMENTATION.md) at the repo root.

This step (3) ships only the path-package skeleton and the `Frame` codec used
by both ends of the pipe. Process spawning, the `PyRunner` class, and the
`RunHandle` type land in step 4.

## Bundled packages (issue #5)

The interpreter shipped by the installer (`tooling/python/build_bundle.ps1`,
pinned in `tooling/python/manifest.toml`) carries `numpy`, `pandas`,
`matplotlib` and `requests`, plus the stdlib `tkinter` / `turtle` backed by the
Tcl/Tk that python.org's Python ships. Students never `pip install`.

The interpreter is python.org's CPython, unpacked with the Python install
manager (`py install --target`, #353). The Python Software Foundation signs
`python.exe`, `python3*.dll`, the stdlib `.pyd` and Tcl/Tk, which Smart App
Control on a new Windows 11 laptop requires; `build_bundle.ps1` fails if
`python.exe`, `python3*.dll` or `_tkinter.pyd` lack a valid signature. The
launchers the app never starts (`Scripts\*.exe`, pip's own) are left out.

What "supported" means on the student machine:

- `numpy`, `pandas`: import and use as normal.
- `matplotlib`: the default backend is `TkAgg`, so `plt.show()` opens a native
  window owned by `python.exe` (not embedded in the Flutter window, and not
  z-ordered with it). `plt.savefig(...)` renders headlessly through `Agg` and
  works without any window.
- `turtle`: draws in a native Tk window owned by `python.exe`, same caveat as
  `plt.show()`. The run stays active until the window closes or the student
  presses Stop. The cursor is a turtle, not the stock `classic` arrow:
  `build_bundle.ps1` writes `Lib/turtle.cfg` with `shape = turtle` (#180).

`build_bundle.ps1` fails the build unless `tooling/python/verify_bundle.py`
passes inside the bundle (imports, Tcl/Tk start, turtle shape, Agg render). The same promise
is checked through the real `host.py` path by
`test/bundled_packages_test.dart`, gated on `PY_RUNNER_E2E_PYTHON`:

```powershell
$env:PY_RUNNER_E2E_PYTHON = "D:\path\to\build\python_bundle\python\python.exe"
dart test test/bundled_packages_test.dart
```
