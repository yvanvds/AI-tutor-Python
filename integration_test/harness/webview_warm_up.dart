// Starts WebView2 before the first flow of a test process.
//
// The first WebView of a process starts WebView2's own browser processes.
// On the hosted Windows runner, a machine that never ran them before, how
// long that takes varies a lot: in 59 green runs (19 November to 14 December
// 2026) the first test, which waits for the lesson page to run its example,
// took 4 to 27 s — more with one WebView2 version than with the next, over
// many commits — while the WebView test after it takes about 1 s. In run
// 52377400106 it did not make the 30 s that test gives a lesson page; every
// test after it went at its usual speed. On a desktop it takes under 1 s,
// with a new WebView2 user-data folder too.
//
// How long the machine takes to start a browser is not what a flow is
// about, so the harness waits for that here, once, with a limit of its own,
// and prints it. The limits inside the flows stay as they are: they time
// the app.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:webview_all/webview_all.dart';

/// How long WebView2 may take to start.
const Duration kWebViewStartTimeout = Duration(minutes: 3);

Future<void>? _started;

/// Waits until a WebView of its own has loaded a page and heard a message
/// from it — the way a lesson page asks for its example. Does the work for
/// the first call of the process only.
///
/// Prints how long it took. A WebView2 that does not start is printed and
/// not thrown: most flows show no web page, and one that does fails on its
/// own check.
Future<void> warmUpWebView() => _started ??= _warmUp();

Future<void> _warmUp() async {
  final sw = Stopwatch()..start();
  try {
    await _firstPage().timeout(kWebViewStartTimeout);
    debugPrint('WebView2 started in ${sw.elapsedMilliseconds} ms');
  } catch (e) {
    debugPrint(
      'WebView2 did not start (${sw.elapsedMilliseconds} ms): $e — a flow '
      'that shows a lesson will fail',
    );
  }
}

Future<void> _firstPage() async {
  final heard = Completer<void>();
  final controller = WebViewController();
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  await controller.addJavaScriptChannel(
    'WarmUp',
    onMessageReceived: (_) {
      if (!heard.isCompleted) heard.complete();
    },
  );
  await controller.loadHtmlString(
    '<!DOCTYPE html><html><body>'
    '<script>window.WarmUp.postMessage("ready");</script>'
    '</body></html>',
  );
  await heard.future;
}
