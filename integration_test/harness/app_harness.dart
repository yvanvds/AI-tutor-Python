// End-to-end harness (#28): boots the real app — `GoalsApp` from
// `main.dart`, the real shell, pages, services and polling streams — on a
// desktop device with the two external systems swapped for fakes:
//
//   - Cosmos: `InMemoryCosmosClient` is installed as the process-wide
//     `CosmosClient.instance`, so every `CosmosPaths.*()` handle resolves to
//     an in-memory container seeded from `seed.dart`.
//   - Entra: `authServiceProvider` is overridden with a notifier that is
//     born signed in. The bypass lives only in this file, which is compiled
//     into the integration-test entrypoints and never into
//     `flutter build windows` — there is no flag in `lib/` to flip. A flow
//     that lets the start decide (`decideMode`) runs the real `AuthService`
//     instead, against a faked token endpoint (`entra`), and its database
//     requests carry the access the app decides on (#336).
//
// Also pinned so a run is deterministic and leaves no trace on the machine:
// the window size (see [AppHarness.windowSize]), the system locale, the
// system light/dark setting, SharedPreferences (in-memory), the app data and
// Documents folders the playground reads and writes (temp — see
// [AppHarness.appDataDir]), the update check (off),
// its native fallback transport (none — see [AppHarness.nativeGet]) and the
// proxy it would go through (none — see [AppHarness.proxy]), the LLM (any
// call fails loudly unless a flow passes `llm:` or `openaiClient:`), the
// school's OpenAI key (a fixed string — see
// [kSchoolApiKey]), the lesson example runner (scripted), the browser
// launcher (recorded, never opened — see [browserLaunches]) and the sound
// effects (silent — see [_NoSound]).
//
// The light/dark pin is not cosmetic (#32): with no stored preference the app
// follows the operating system, so an unpinned run renders in whatever theme
// the machine happens to be set to — green on a developer's dark desktop, red
// on a CI runner that ships in light mode. Every flow therefore states the
// brightness it wants, and the default matches the app's shipping look.
//
// Python for the practice editor stays real by default — pressing Run on a
// machine without the bundle shows the in-app host error, which is what a
// student would see; a flow that needs to drive a run deterministically
// passes `pyRunner:`.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/core/app_start.dart';
import 'package:ai_tutor_python/core/browser_launcher.dart';
import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/curriculum_bundle.dart';
import 'package:ai_tutor_python/core/local_cosmos_client.dart';
import 'package:ai_tutor_python/core/school_file.dart';
import 'package:ai_tutor_python/core/update_bootstrap.dart';
import 'package:ai_tutor_python/core/update_info.dart';
import 'package:ai_tutor_python/core/update_proxy.dart';
import 'package:ai_tutor_python/features/goals/goals_page.dart';
import 'package:ai_tutor_python/features/options/options_page.dart';
import 'package:ai_tutor_python/features/shell/app_shell.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/features/standalone/content_loading_page.dart';
import 'package:ai_tutor_python/main.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/auth/cosmos_token_source.dart';
import 'package:ai_tutor_python/services/config/app_locale.dart';
import 'package:ai_tutor_python/services/config/theme_service.dart';
import 'package:ai_tutor_python/services/github/github_device_flow.dart';
import 'package:ai_tutor_python/services/github/github_issue_service.dart';
import 'package:ai_tutor_python/services/grading/grade_proposal_service.dart';
import 'package:ai_tutor_python/services/lesson/lesson_code_runner.dart';
import 'package:ai_tutor_python/services/output/output_service.dart';
import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:ai_tutor_python/services/playground/playground_file_store.dart';
import 'package:ai_tutor_python/services/progress/progress_archive_io.dart';
import 'package:ai_tutor_python/services/sound/sound_service.dart';
import 'package:ai_tutor_python/services/supervision/supervision_source.dart';
import 'package:ai_tutor_python/services/tutor/openai_connector.dart';
import 'package:ai_tutor_python/services/tutor/openai_wiring.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:py_runner/py_runner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test/helpers/delete_dir.dart';
import '../../test/helpers/fake_lesson_code_runner.dart';
import '../../test/helpers/in_memory_cosmos.dart';
import '../../test/helpers/test_app_mode.dart';
import 'fake_github_server.dart';
import 'fake_release_server.dart';
import 'scripted_llm.dart';
import 'seed.dart';
import 'webview_warm_up.dart';

/// The fallback for the school's key, as every flow sees it (#126): the
/// school's key while `config/global` has no `ApiKey` (#337), as in the
/// seed. Pinned in place of the real `Env.apiKey` so a flow can assert on
/// the key a request carried without the developer's own key ever appearing
/// in a test.
const String kSchoolApiKey = 'sk-school-key';

/// The database key of a harness build with school data (#336): any valid
/// base64, never the developer's own. A build without school data has CI's
/// placeholder instead.
final String _kBuildDatabaseKey = base64Encode(utf8.encode('harness-database'));

/// The Entra token endpoint when a flow passes none: every request fails
/// loudly, and nothing leaves the machine.
final http.Client _noEntra = MockClient(
  (request) async => throw StateError('no Entra in this flow: ${request.url}'),
);

/// A plain school morning (#235): Wednesday 16 September 2026, 10:00 local
/// time. No weekend, no night, no early morning, no Friday afternoon, no
/// 15:14, no 14 March or 31 October — a graded turn stamped then earns no
/// time-bound secret badge. See [AppHarness.turnClockStart].
final DateTime kWeekdayMorning = DateTime(2026, 9, 16, 10);

/// The window the Windows runner creates the app in, in logical pixels
/// (`windows/runner/main.cpp`), and the size every flow lays out at unless
/// it says otherwise — see [AppHarness.windowSize].
const Size kRunnerWindowSize = Size(1280, 720);

/// Signed in from the first frame; `tryAcquireTokenSilent` / `signIn` are
/// never reached. `signOut` still works so a sign-out flow can be driven.
class _SignedInAuth extends AuthService {
  _SignedInAuth(this._identity);
  final AccountIdentity _identity;

  @override
  AccountIdentity? build() => _identity;

  @override
  Future<void> tryAcquireTokenSilent() async {}

  @override
  Future<void> signIn() async => state = _identity;

  @override
  Future<void> signOut() async => state = null;
}

/// Unstubbed mock: any attempt to talk to OpenAI throws `MissingStubError`,
/// so a flow that unexpectedly needs the LLM fails instead of hanging.
class _NoLlm extends Mock implements OpenaiConnector {}

/// The real tutor (session init, target selection, curriculum watch) minus
/// the one automatic LLM entry point: mounting the practice editor asks for
/// an exercise, which needs a model.
class _OfflineTutor extends TutorService {
  _OfflineTutor() : super(connectorOverride: _NoLlm());

  @override
  Future<void> requestExercise() async {}
}

/// Silent stand-in for the tutor's sound effects (#100). The real one plays
/// through the speakers of whatever machine runs the suite, and audioplayers
/// keeps a frame callback ticking past the end of the clip — a flow that
/// ends while the "correct answer" note is still sounding fails with "an
/// animation is still running even after the widget tree was disposed".
class _NoSound extends SoundService {
  @override
  Future<void> correctAnswer() async {}
  @override
  Future<void> askQuestion() async {}
  @override
  Future<void> playGoalReached() async {}
  @override
  Future<void> guidingComplete() async {}
}

/// A clock that reads [start] now and runs on at the wall clock's pace
/// (#235) — see [AppHarness.turnClockStart].
DateTime Function() _clockFrom(DateTime start) {
  final elapsed = Stopwatch()..start();
  return () => start.add(elapsed.elapsed);
}

/// What the app asked the save dialog for (#127): the name it suggested and
/// the extension filter it set — the two things the fixed path below takes
/// out of a flow's sight.
typedef FileSaveRequest = ({String suggestedName, List<String> extensions});

/// Replaces only the *dialog* half of progress export / import (#32) and of
/// the bug report's `Save as file` (#127): the path is fixed instead of
/// asked for, and the file is still written to and read from the real disk,
/// so a flow exercises the same round trip a student does.
class _FixedPathArchiveIo implements ProgressArchiveIo {
  _FixedPathArchiveIo(this.file, {required this.onSave});
  final File file;
  final void Function(FileSaveRequest request) onSave;

  @override
  Future<String?> save({
    required String suggestedName,
    required String contents,
    List<String> allowedExtensions = const ['json'],
  }) async {
    onSave((suggestedName: suggestedName, extensions: allowedExtensions));
    await file.writeAsString(contents);
    return file.path;
  }

  @override
  Future<ArchiveFile?> open() async {
    if (!file.existsSync()) return null;
    return (name: 'progress.json', contents: await file.readAsString());
  }
}

class AppHarness {
  AppHarness({
    this.identity = studentIdentity,
    this.appMode,
    this.localData,
    this.curriculumBundle,
    this.decideMode = false,
    this.buildSchool,
    this.schoolData,
    this.schoolFilePicker,
    this.entra,
    this.updateFeedUrl,
    this.forceUpdateCheck = true,
    this.nativeGet,
    this.proxy,
    this.pacUrl,
    this.appVersion,
    this.prefs = const {},
    this.windowSize = kRunnerWindowSize,
    this.pyRunner,
    this.lessonPyRunner,
    this.archiveFile,
    this.systemBrightness = Brightness.dark,
    this.github,
    this.githubOAuthClientId,
    this.llm,
    this.openaiClient,
    this.fallbackSchoolKey = true,
    this.developerTools,
    this.supervision,
    this.turnClockStart,
    this.extraDocs = const {},
    this.documentsPlaygroundFiles = const {},
    Map<String, LessonRunResult> lessonResults = const {},
  }) : assert(
         llm == null || openaiClient == null,
         'llm: replaces the connectors, openaiClient: keeps them; pick one',
       ),
       assert(
         proxy == null || pacUrl == null,
         'proxy: hands the app the resolved setting, pacUrl: makes it resolve '
         'one; pick one',
       ),
       lessonRunner = FakeLessonCodeRunner(results: lessonResults);

  final AccountIdentity identity;

  /// The mode the app runs in (#262). `null` (the default) is a test school,
  /// never the build's own: CI's dummy `.env` makes the build stand-alone.
  /// The stand-alone flow passes `const StandaloneMode()`.
  final AppMode? appMode;

  /// Stand-alone as a user meets it (#264): the app's own local storage
  /// (`LocalCosmosClient`) over this folder instead of the seeded in-memory
  /// Cosmos, and the real `AuthService` — the local profile, read before the
  /// first frame as `main()` reads it — instead of a signed-in stand-in.
  /// [identity] and [extraDocs] do not apply; [cosmos] is not set.
  final Directory? localData;

  /// The content bundle the stand-alone app loads at start (#266), as
  /// `main()` loads the one in its assets. `null` (the default) is the app's
  /// own assets: the bundle exported from the live content (#265). Only with
  /// [localData].
  final CurriculumBundleSource? curriculumBundle;

  /// Starts as `main()` does (#307): the mode follows from the school file
  /// in [schoolData], an earlier "without a school" in [prefs], or
  /// [buildSchool] — and when none of those decides, the first-start choice
  /// asks. [appMode] does not apply. Whatever the mode, the real
  /// `AuthService` runs, so a school without a stored sign-in shows the
  /// sign-in screen. Stand-alone needs [localData].
  ///
  /// A school's database is still the seeded in-memory one, but every
  /// request to it carries the access the app itself decides on
  /// (`CosmosClient.schoolAuth`, #336), recorded in
  /// `cosmos.authorizations`: the database key, or a token from the sign-in
  /// through [entra].
  final bool decideMode;

  /// The build's own school, for [decideMode]. `null` (the default) is a
  /// build without one. It also says whether the build has school data
  /// (#336): with a school, a school on the database key gets a fixed test
  /// key; without, CI's placeholder, and every school uses the sign-in.
  final SchoolConfig? buildSchool;

  /// The app-data folder the school file is kept in (#307). `null` (the
  /// default) is a temp folder of the harness's own, gone after the flow.
  final Directory? schoolData;

  /// What the school-file dialog hands the app (#307). `null` (the default)
  /// answers as if the dialog was cancelled: never the OS dialog.
  final SchoolFilePicker? schoolFilePicker;

  /// Entra's token endpoint, faked, for [decideMode] (#336): the stored
  /// sign-in's refresh at start, and the token for the database when the
  /// school reaches it with the sign-in. `null` (the default) fails every
  /// request loudly: no flow ever reaches the real Entra.
  final http.Client? entra;

  /// The mode the app started in, once it has.
  AppMode? startedMode;

  /// Where the shell looks for a published release on launch — GitHub's
  /// `/releases/latest` in production (#50). `null` (the default) switches
  /// the update check off, so a flow never fetches, downloads or runs an
  /// installer. The update flows point this at a local test server that
  /// answers with the same API shape.
  final Uri? updateFeedUrl;

  /// Whether the harness forces the launch check on.
  ///
  /// The app itself checks only in a release build (#47), and an
  /// integration-test binary is never one, so a flow that wants to drive the
  /// check has to say so. Pass `false` to leave the app's own
  /// `kReleaseMode` default in place — which is how `update_dev_build.dart`
  /// proves a debug build never reaches out at all.
  final bool forceUpdateCheck;

  /// The transport the updater falls back to when Dart cannot complete a
  /// TLS handshake (#124). `null` (the default) means none — a test boot
  /// never spawns the `curl.exe` the production wiring would, and a flow
  /// that serves its release over a certificate Dart refuses sees the app
  /// fail the way it fails on a machine with no fallback. The TLS flow
  /// passes [TrustingLoopbackGet], which trusts that one certificate the way
  /// Schannel trusts a school filter's CA; the proxy-login flow (#140) passes
  /// one that also answers a proxy's challenge, the way SSPI answers a
  /// school proxy's with the Windows login.
  final NativeGet? nativeGet;

  /// The proxy the updater's requests go through (#133). `null` (the
  /// default) pins it to none, so a test boot never depends on the machine
  /// it runs on having a proxy set — the production wiring would read the
  /// environment, Internet Options and its PAC script. The proxy flow passes
  /// a loopback `LoopbackProxy`, the one route to its release server.
  final UpdateProxy? proxy;

  /// A proxy auto-configuration script for the app to resolve (#135), the
  /// way Internet Options would name one under "Use automatic configuration
  /// script". Unlike [proxy], this hands the app nothing resolved: the
  /// production `systemUpdateProxy` runs, with the environment and the
  /// explicit Internet Options pinned to none and the auto-configuration
  /// pinned to this URL, and the real WinHTTP fetches and evaluates the
  /// script. The PAC flow serves one from a loopback server that names its
  /// `LoopbackProxy`.
  final Uri? pacUrl;

  /// The version this build reports (#119). `null` (the default) leaves the
  /// real `kAppVersion` from `version.dart` in place, which is what every
  /// flow that is not about versions wants. A flow that has to look like the
  /// build an installer just put down — the "What's new" overlay only fires
  /// when the stashed notes name the *running* version — pins it here rather
  /// than editing a generated file.
  final String? appVersion;

  /// SharedPreferences the app starts with (#119).
  ///
  /// The store is always pinned in-memory and always starts empty, so a run
  /// leaves nothing on the machine and no flow inherits another's choices.
  /// This seeds it instead, for a flow whose subject is what a *previous*
  /// launch left behind.
  final Map<String, Object> prefs;

  /// The size, in logical pixels, the app lays out at (#138).
  ///
  /// Defaults to [kRunnerWindowSize], the window the Windows runner creates.
  /// Pinned through the test view rather than left to the real window: on a
  /// display too small for that window the app would get less, and the
  /// theory view starts with the chat folded under 1200 px — every flow that
  /// types into the chat from the theory page would then meet a strip. A
  /// flow about the window width passes its own size, and can resize
  /// mid-flow through `tester.view.physicalSize` the way this does.
  final Size windowSize;

  /// Scripted stand-in for the bundled Python behind lesson examples.
  /// `lessonRunner.ran` lists every `<pre class="run">` the page asked for.
  /// Not used — nothing lands in `ran` — when [lessonPyRunner] is set.
  final FakeLessonCodeRunner lessonRunner;

  /// Python host behind lesson examples, in place of [lessonRunner] (#358).
  /// `null` (the default) keeps the scripted [lessonRunner]. Set, the app's
  /// own lesson runner runs the examples on this host, in the run folder
  /// the app gives them (under the harness's temp folder): a
  /// [FakePyRunner] records the `cwd` of every example, a real `PyRunner`
  /// runs them.
  final PyRunner? lessonPyRunner;

  /// Python host behind the editor's Run button. `null` (the default) leaves
  /// the real one in place — pressing Run on a machine without the bundle
  /// then shows the in-app host error, which is what a student would see.
  /// Pass a [FakePyRunner] to drive a run that starts and keeps running
  /// regardless of what is installed on the machine.
  final PyRunner? pyRunner;

  /// The operating system's light/dark setting, as the app sees it (#32).
  ///
  /// Defaults to dark — the theme the app shipped with, and the one the rest
  /// of the flows describe. Pass `Brightness.light` to drive the other
  /// resolution of "follow the system". Never left to the real machine: that
  /// is what made the theme flow pass on a dark desktop and fail on CI.
  final Brightness systemBrightness;

  /// Where "Export progress…" writes and "Import progress…" reads (#32), and
  /// where the bug report's "Save as file" lands (#127). `null` (the
  /// default) leaves the real OS file dialogs in place, which no test can
  /// click; pass a path in a temp directory to drive the round trip.
  final File? archiveFile;

  /// Every save dialog the app would have opened over [archiveFile], in
  /// order: the file name it suggested and the extension filter it asked
  /// for (#127). The fixed path hides both from the file on disk.
  final List<FileSaveRequest> fileSaves = <FileSaveRequest>[];

  /// GitHub, as the bug reporter talks to it (#57). `null` (the default)
  /// leaves the production hosts in place, which costs nothing: no flow
  /// starts a sign-in by itself, and a build with no OAuth client id has no
  /// sign-in to start.
  final FakeGitHubServer? github;

  /// The OAuth client id the app believes it was compiled with.
  ///
  /// `null` leaves the real one from `.env` — which on a developer checkout
  /// and on CI is empty, i.e. "no OAuth app registered". A flow that drives
  /// the sign-in passes one; a flow that drives the *unconfigured* card
  /// passes `''` explicitly rather than relying on the machine's `.env`.
  final String? githubOAuthClientId;

  /// The model behind the tutor (#78).
  ///
  /// `null` (the default) leaves the LLM off entirely: any call throws and
  /// mounting the practice editor never asks for an exercise, which is what
  /// every flow that is not about the tutor wants. Pass a [ScriptedLlm] to
  /// run the *real* `TutorService` — session init, conductor, request
  /// building, streaming, response dispatch and retry — against canned
  /// assistant text.
  final ScriptedLlm? llm;

  /// OpenAI as an HTTP endpoint, for a flow about what the app puts *on the
  /// wire* (#126).
  ///
  /// Where [llm] swaps the connectors for a scripted stand-in, this leaves
  /// the production wiring in place — the tutor's connector, the grade
  /// justification's and the Test button's, each built the way `lib/`
  /// builds it, resolving its key through `resolveTutorApiKeyProvider` — and
  /// only replaces the socket underneath, through `openaiClientProvider`.
  /// Pass a `FakeOpenAi().client` (test/helpers) to read back every request
  /// the real app made, header and body, and to answer it. Mounting the
  /// practice editor then really asks the model for an exercise, so the
  /// client has to be ready to answer one.
  final http.Client? openaiClient;

  /// Whether there is a fallback for the school's key (#337):
  /// [kSchoolApiKey], for a `config/global` without `ApiKey`. `false` is a
  /// build without school data (#308, step 3), which has none: the school's
  /// key is `ApiKey` or nothing. Never the developer's real key either
  /// way.
  final bool fallbackSchoolKey;

  /// Whether developer-only surfaces (the instructions editor, the developer
  /// card and — on its own — the AI model card in Options) are exposed.
  ///
  /// `null` (the default) leaves the app's own rule in place, which is
  /// `kDebugMode` — and an integration-test binary is a debug build, so by
  /// default every flow runs *with* developer tools. A flow about who gets
  /// to see something that developer builds see anyway (#90) passes `false`,
  /// so it proves the role gate rather than the debug gate.
  final bool? developerTools;

  /// The classroom-supervision registry the tutor consults when it grades an
  /// answer (#100). `null` (the default) leaves the app's own binding in
  /// place: the timetable (#219), which reads the student's class from the
  /// account and its lessons from `config/classes` — with neither seeded,
  /// every turn is home work. A flow about the supervised weight seeds a
  /// lesson or passes a stand-in that says "in session"; a flow about what
  /// the grade justification prompt may claim passes one that is merely
  /// wired (#160).
  final SupervisionSource? supervision;

  /// The moment the tutor's clock for graded turns reads at boot (#235),
  /// running on at the wall clock's pace from there: what a turn is stamped
  /// with (`turnClockProvider` — its `turnAt`, and the `askedAt` of its
  /// question), so a flow's turns still come one after the other and a
  /// question still goes up before its answer. `null` (the default) leaves
  /// the wall clock in place.
  ///
  /// The time-bound secret badges are counted from those stamps in local
  /// time (`badge_facts.dart`). On the wall clock, the graded answer that
  /// earns "Effort" earns "Night owl" and "Weekend warrior" as well on a
  /// Saturday or Sunday from 22:00 — on the CI runner, which keeps UTC — and
  /// three badges at once are announced as one summary, not as the notice a
  /// flow looks for. So a flow that counts the badges a graded answer earns
  /// starts the clock on [kWeekdayMorning]; a flow about a time-bound badge
  /// starts it on the moment it needs.
  final DateTime? turnClockStart;

  /// Cosmos docs upserted on top of the standard seed before the app boots,
  /// keyed by container name as `CosmosPaths` names them (#101). A doc whose
  /// id already exists in the seed replaces it, so a flow can start a
  /// student mid-curriculum — beliefs, progress, an edited goal — instead
  /// of on the first exercise. Docs for `translations` land in the
  /// partition their `language` names (#207).
  final Map<String, List<Map<String, dynamic>>> extraDocs;

  /// Every URL the app asked the operating system to open (#57): GitHub's
  /// verification page, and the school's sign-in page (#345), whose answer a
  /// flow then plays itself on the app's loopback address.
  ///
  /// The launcher is always replaced, in every flow: the production one hands
  /// a URL to Windows, which during a test run means a browser window opening
  /// on the machine running the suite.
  final List<Uri> browserLaunches = <Uri>[];

  /// Every installer handover the app performed, as `(executable, arguments)`
  /// (#49).
  ///
  /// The launcher is *always* replaced, in every flow: the production one
  /// spawns a real setup binary on the machine running the suite and then
  /// calls `exit(0)`, which would take the test runner with it. Everything
  /// above it — the feed, the download, the checksum — stays the real wiring,
  /// so a flow can assert on the switches the app passes the installer.
  final List<({String executable, List<String> arguments})> installerLaunches =
      <({String executable, List<String> arguments})>[];

  late final InMemoryCosmosClient cosmos;

  /// The app data the playground keeps its files in (#344), as
  /// `getApplicationSupportDirectory()` is on a pc: a temp folder of the
  /// harness's own, gone after the flow. The real path logic runs on it —
  /// a folder per student, the stand-alone mode's own folder.
  late final Directory appDataDir;

  /// The Documents folder, where the playground kept its files before #344
  /// and still copies them from: a temp folder of the harness's own, seeded
  /// with [documentsPlaygroundFiles]. Never the user's real Documents.
  late final Directory documentsDir;

  /// Files in the playground's old folder in Documents, before the app
  /// starts (#344): by path under `AI Tutor Python/playground` — a folder
  /// per student, e.g. `'$kStudentUid/loops.py'` — to their contents.
  final Map<String, String> documentsPlaygroundFiles;

  /// The signed-in student's playground folder, where a save lands: in the
  /// app data, `playground/<uid>` — under `standalone/` in stand-alone mode.
  /// Spelled out here rather than asked from `lib/`, so a flow notices when
  /// the app puts the files anywhere else. Only once the app has started.
  Directory get playgroundDir {
    final uid = container.read(authServiceProvider)!.oid;
    final standalone = container.read(appModeProvider) is StandaloneMode;
    return Directory(
      p.joinAll([
        appDataDir.path,
        if (standalone) 'standalone',
        'playground',
        uid,
      ]),
    );
  }

  /// Where the goals export lands (#320): a temp folder of the harness's
  /// own, never the real Downloads. Gone after the flow.
  late final Directory exportDir;
  late final SchoolFileStore _schoolFiles;
  Directory? _ownSchoolDir;
  ProviderContainer? _container;

  /// The own container of the first-start choice (#307) or of the
  /// stand-alone loading page (#346), while it is up.
  ProviderContainer? _choiceContainer;

  /// The app's provider container; read services / state the way the
  /// widgets do (e.g. `harness.container.read(codeServiceProvider(mode))`).
  ProviderContainer get container => _container!;

  /// Boots the app and, by default, waits for the shell — the screen every
  /// flow on a seeded account lands on. A flow about the screens *before*
  /// the shell (the local-key gate, #126) passes `waitForShell: false` and
  /// waits for what it expects itself.
  ///
  /// Stand-alone, the app starts as `main()` starts it (#346): the loading
  /// page first, the local storage and the content after the first frame.
  /// [boot] waits for that ([pumpUntilStarted]); a flow about the loading
  /// page passes `waitForContent: false` and waits itself.
  Future<void> boot(
    WidgetTester tester, {
    bool waitForShell = true,
    bool waitForContent = true,
  }) async {
    // Once per process: the cold start of WebView2 is the machine's, not the
    // flow's to time.
    await warmUpWebView();
    // Logical size times the machine's ratio: the layout is the same on a
    // 100 % desktop and a 150 % laptop. Reset in a tear-down, not in
    // [dispose], so a failed flow cannot hand its size to the next one in
    // the same process (app_test.dart).
    tester.view.physicalSize = windowSize * tester.view.devicePixelRatio;
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues(Map<String, Object>.of(prefs));
    appDataDir = Directory.systemTemp.createTempSync('ai_tutor_it_');
    documentsDir = Directory.systemTemp.createTempSync('ai_tutor_docs_');
    documentsPlaygroundFiles.forEach((path, text) {
      File(p.join(documentsDir.path, 'AI Tutor Python', 'playground', path))
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    });
    exportDir = Directory.systemTemp.createTempSync('ai_tutor_export_');
    final schoolDir =
        schoolData ?? Directory.systemTemp.createTempSync('ai_tutor_school_');
    if (schoolData == null) _ownSchoolDir = schoolDir;
    _schoolFiles = SchoolFileStore(() async => schoolDir);
    // Torn down even when the flow fails before its own [dispose] (#235).
    // Left alive, this container keeps polling the account doc every 5 s
    // through `CosmosClient.instance` — which the next flow's boot replaces
    // with its own fake — so it reads the next flow's docs for the same
    // student, and announces and marks seen what that flow is waiting for.
    addTearDown(() => dispose(tester));

    // Stand-alone, the mode `main()` starts behind the loading page (#346).
    AppMode? standalone;
    if (decideMode) {
      // As in `main()` (#307), with the build's school kept as the school
      // file (#308).
      final prefs = await SharedPreferences.getInstance();
      final mode = decideStartMode(
        stored: await keepBuildSchoolAsFile(
          stored: await _schoolFiles.read(),
          build: buildSchool,
          prefs: prefs,
          store: _schoolFiles,
        ),
        build: buildSchool,
        prefs: prefs,
      );
      if (mode == null) {
        // Nothing decided: the first-start choice, which then boots the
        // chosen mode through [_start].
        final choice = ProviderContainer(
          overrides: [
            ..._schoolFileOverrides(),
            systemLocaleProvider.overrideWithValue(const Locale('en', 'US')),
            systemBrightnessProvider.overrideWithValue(systemBrightness),
          ],
        );
        _choiceContainer = choice;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: choice,
            child: FirstStartApp(boot: _start),
          ),
        );
        return;
      }
      if (mode is StandaloneMode) {
        standalone = mode;
      } else {
        await _start(mode);
      }
    } else if (localData != null) {
      standalone = appMode ?? const StandaloneMode();
    } else {
      await _start(appMode ?? kTestSchoolMode);
    }

    if (standalone != null) {
      // The loading page puts the app there itself.
      await _startStandalone(
        tester,
        standalone,
        waitForContent: waitForContent,
      );
      if (!waitForContent) return;
    } else {
      // Same root and scope as `main()`.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GoalsApp(),
        ),
      );
    }
    if (waitForShell) {
      await pumpUntil(
        tester,
        () => find.byType(AppShell).evaluate().isNotEmpty,
      );
    }
  }

  /// Stand-alone as `main()` starts it (#346): [StandaloneStartApp], which
  /// shows the loading page and boots [mode] through [_start] after the
  /// first frame. With [waitForContent], waits for the app ([pumpUntilStarted]).
  Future<void> _startStandalone(
    WidgetTester tester,
    AppMode mode, {
    required bool waitForContent,
  }) async {
    final loading = ProviderContainer(
      overrides: [
        systemLocaleProvider.overrideWithValue(const Locale('en', 'US')),
        systemBrightnessProvider.overrideWithValue(systemBrightness),
      ],
    );
    _choiceContainer = loading;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: loading,
        child: StandaloneStartApp(mode: mode, boot: _start),
      ),
    );
    if (waitForContent) await pumpUntilStarted(tester);
  }

  /// Pumps until the stand-alone start is done (#346): the app's container
  /// is up and the loading page gone. A first start writes every doc of the
  /// shipped content to disk, so this waits up to [kContentLoadTimeout].
  Future<void> pumpUntilStarted(WidgetTester tester) => pumpUntil(
    tester,
    () =>
        _container != null &&
        find.byType(ContentLoadingPage).evaluate().isEmpty,
    timeout: kContentLoadTimeout,
    reason: 'the stand-alone start never got past the loading page',
  );

  /// The app's container for [mode], as `bootApp` in `main.dart` makes it:
  /// the data behind `CosmosClient.instance`, then the container with every
  /// fake, then the stored sign-in or profile. Stand-alone, [onProgress]
  /// hears how far the content is.
  Future<ProviderContainer> _start(
    AppMode mode, [
    CurriculumProgress? onProgress,
  ]) async {
    startedMode = mode;
    final localData = this.localData;
    final useLocal = decideMode ? mode is StandaloneMode : localData != null;
    final realAuth = decideMode || localData != null;
    if (useLocal) {
      if (localData == null) {
        throw StateError('stand-alone needs localData');
      }
      final client = LocalCosmosClient.open(localData);
      CosmosClient.overrideInstance(client);
      // The shipped content, as in `main()`.
      await installCurriculumBundleAtStart(
        client: client,
        localDataRoot: localData,
        source: curriculumBundle,
        onProgress: onProgress,
      );
    } else {
      // As `bootApp` reaches the school's database (#336): the access the
      // app decides on for this school in this build, in front of the
      // in-memory one.
      final hasSchoolData = buildSchool != null;
      final auth = decideMode && mode is SchoolMode
          ? CosmosClient.schoolAuth(
              mode,
              databaseKey: () => hasSchoolData ? _kBuildDatabaseKey : 'dummy',
              schoolDataInBuild: () => hasSchoolData,
              tokenSource: CosmosTokenSource.forMode(
                mode,
                httpClient: entra ?? _noEntra,
              ),
            )
          : null;
      cosmos = InMemoryCosmosClient(seedCosmos(identity), auth)..install();
      for (final entry in extraDocs.entries) {
        final store = cosmos[entry.key];
        // `translations` is partitioned on a doc field (#206): a write names
        // the partition, as the app's own writes do.
        final field = store.partitionKeyField;
        for (final doc in entry.value) {
          store.upsert(doc, partitionKey: field == null ? null : doc[field]);
        }
      }
    }

    final openaiClient = this.openaiClient;
    _container = ProviderContainer(
      overrides: [
        // School mode unless the flow is about stand-alone (#262) or lets
        // the start decide (#307): never the build's own, which is
        // stand-alone on CI's dummy `.env`.
        appModeProvider.overrideWithValue(mode),
        ..._schoolFileOverrides(),
        if (!realAuth)
          authServiceProvider.overrideWith(() => _SignedInAuth(identity)),
        // Never the build's real key (#126): the school-key account's calls
        // are asserted against this string, and a developer's own key must
        // not leak into a test. `null` is no fallback at all (#337).
        fallbackSchoolApiKeyProvider.overrideWithValue(
          fallbackSchoolKey ? kSchoolApiKey : null,
        ),
        if (openaiClient != null)
          // The production connectors, over a scripted socket.
          openaiClientProvider.overrideWithValue(openaiClient)
        else ...[
          tutorServiceProvider.overrideWith(
            llm == null
                ? _OfflineTutor.new
                : () => TutorService(connectorOverride: llm!),
          ),
          // The grade justification (#99) has its own connector; the same
          // scripted model stands in for it, and with no script it fails
          // loudly like every other LLM call.
          gradeJustificationConnectorProvider.overrideWithValue(
            llm ?? _NoLlm(),
          ),
          // So does the Test button behind the model fields in Options
          // (#125): `ScriptedLlm.probeResults` says what each id answers.
          modelProbeConnectorProvider.overrideWithValue(llm ?? _NoLlm()),
        ],
        if (lessonPyRunner != null)
          lessonPyRunnerProvider.overrideWithValue(lessonPyRunner!)
        else
          lessonCodeRunnerProvider.overrideWithValue(lessonRunner),
        // The real playground store (#344) over the harness's folders.
        playgroundAppDataDirProvider.overrideWithValue(() async => appDataDir),
        playgroundDocumentsDirProvider.overrideWithValue(
          () async => documentsDir,
        ),
        goalsExportDirectoryProvider.overrideWithValue(() async => exportDir),
        // The exercises' and the lesson examples' run folders (#357, #358)
        // under the harness's app data, which [dispose] deletes; the
        // Playground's is in there already.
        runTempDirProvider.overrideWithValue(
          () async => Directory(p.join(appDataDir.path, 'temp')),
        ),
        if (pyRunner != null) pyRunnerProvider.overrideWithValue(pyRunner!),
        if (archiveFile != null)
          progressArchiveIoProvider.overrideWithValue(
            _FixedPathArchiveIo(archiveFile!, onSave: fileSaves.add),
          ),
        if (github != null) ...[
          gitHubOAuthBaseProvider.overrideWithValue(github!.base),
          gitHubApiBaseProvider.overrideWithValue(github!.base),
        ],
        if (githubOAuthClientId != null)
          gitHubOAuthClientIdProvider.overrideWithValue(githubOAuthClientId!),
        if (developerTools != null)
          developerToolsProvider.overrideWithValue(developerTools!),
        if (supervision != null)
          supervisionSourceProvider.overrideWithValue(supervision!),
        if (turnClockStart != null)
          turnClockProvider.overrideWithValue(_clockFrom(turnClockStart!)),
        soundServiceProvider.overrideWithValue(_NoSound()),
        browserLauncherProvider.overrideWithValue((Uri url) async {
          browserLaunches.add(url);
          return true;
        }),
        if (appVersion != null)
          appVersionProvider.overrideWithValue(appVersion!),
        updateFeedUrlProvider.overrideWithValue(updateFeedUrl),
        nativeGetProvider.overrideWithValue(nativeGet),
        if (pacUrl == null)
          updateProxyProvider.overrideWithValue(fixedUpdateProxy(proxy))
        else
          updateProxyProvider.overrideWithValue(
            updateProxyResolvedOnce(
              () => systemUpdateProxy(
                updateFeedUrl!,
                environment: const <String, String>{},
                internetSettings: () =>
                    (enabled: false, server: null, override: null),
                autoProxyConfig: () =>
                    (autoDetect: false, configUrl: pacUrl.toString()),
                windows: true,
              ),
            ),
          ),
        installerLauncherProvider.overrideWithValue((executable, arguments) {
          installerLaunches.add((executable: executable, arguments: arguments));
          // The real launcher never returns — it exits the process. Hanging
          // here keeps the app in `applying`, which is the state a student
          // actually sees for the moment before the window closes.
          return Completer<void>().future;
        }),
        if (forceUpdateCheck)
          updateAutoCheckProvider.overrideWithValue(updateFeedUrl != null),
        systemLocaleProvider.overrideWithValue(const Locale('en', 'US')),
        systemBrightnessProvider.overrideWithValue(systemBrightness),
      ],
    );

    // The stored local profile or sign-in, before the first frame, as in
    // `main()`. A sign-in is refreshed with [entra], never the real one.
    if (realAuth) {
      await http.runWithClient(
        () => container
            .read(authServiceProvider.notifier)
            .tryAcquireTokenSilent(),
        () => entra ?? _noEntra,
      );
    }

    return container;
  }

  /// The school file kept in the harness's folder, and the dialog's answer.
  List<Override> _schoolFileOverrides() => [
    schoolFileStoreProvider.overrideWithValue(_schoolFiles),
    schoolFilePickerProvider.overrideWithValue(
      schoolFilePicker ?? () async => null,
    ),
  ];

  /// Unmounts the app and tears down services, timers and temp files.
  ///
  /// [boot] also registers this as a tear-down, so a flow that fails half
  /// way leaves nothing running; once done, a second call does nothing.
  Future<void> dispose(WidgetTester tester) async {
    final container = _container;
    final choice = _choiceContainer;
    if (container == null && choice == null) return;
    _container = null;
    _choiceContainer = null;
    await tester.pumpWidget(const SizedBox.shrink());
    container?.dispose();
    choice?.dispose();
    await _deletePlaygroundDirs();
    if (exportDir.existsSync()) exportDir.deleteSync(recursive: true);
    final ownSchoolDir = _ownSchoolDir;
    if (ownSchoolDir != null && ownSchoolDir.existsSync()) {
      ownSchoolDir.deleteSync(recursive: true);
    }
  }

  /// Deletes [appDataDir] and [documentsDir], waiting out the app's last
  /// write to the playground folder.
  ///
  /// That write can outlive a flow (#143). A save goes to disk, then to the
  /// account, and only then does the sync layer record the stamp it agreed
  /// with in its sidecar (`_sync.json`: `PlaygroundSyncService.push` →
  /// `PlaygroundFileStore.writeSyncMeta`) — after the account write a flow
  /// waits on, with nothing left for the flow to observe. While that write
  /// is still in its `flush` or `close` the directory cannot be deleted on
  /// Windows, so the delete is retried ([deleteDirRetrying]).
  Future<void> _deletePlaygroundDirs() async {
    await deleteDirRetrying(appDataDir);
    await deleteDirRetrying(documentsDir);
  }
}

/// The Options page's own scroll view — the one a flow means when it scrolls
/// down to a card below the fold.
///
/// Never `find.byType(Scrollable)` or its `.first` for this. The navigation
/// rail is a scroll view of its own since it learned to fit a short window
/// (#156), and it comes *first* in the tree, so `.first` hands a flow the
/// rail: `scrollUntilVisible` then drags the rail up and down 50 times and
/// gives up on a target that was never going to appear, with a bare
/// `Bad state: No element` from deep inside `dragUntilVisible`. Name the
/// scrollable you mean — the shell has more than one.
Finder optionsScrollable() => find
    .descendant(of: find.byType(OptionsPage), matching: find.byType(Scrollable))
    .first;

/// The Students page's free-text search box, and the class choice of the
/// "Assign class" dialog it opens (#158, #218).
///
/// Same rule as [optionsScrollable], one level in: these two were
/// `find.byType(TextField).first` and `.last`, which only worked because the
/// page happens to lay its fields out in that order. Add one field above the
/// search box, or leave a dialog open that keeps a field of its own, and the
/// ordinal re-points at a different widget — the flow then fails somewhere
/// unrelated, with nothing static to warn anyone. Both keys come from lib/
/// (`accounts_page.dart`, `class_choice_dialog.dart`), so the key guard in
/// `test/tooling/integration_flow_symbols_test.dart` keeps them honest.
Finder studentsSearchField() => find.byKey(const Key('students-search-field'));

/// The class choice of the "Assign class" dialog — the per-row one and the
/// bulk one are the same widget. Until #218 a typed class name; now a list
/// of the classes on the Classes page, plus "No class". See
/// [studentsSearchField].
Finder classChoiceField() => find.byKey(const Key('class-choice'));

/// Picks [className] — `''` for "No class" — in the open "Assign class"
/// dialog, and saves (#218).
///
/// The menu's entry is the *last* copy of the label: the dialog's button may
/// show the same text, and so may a class badge on the page behind it, but
/// the menu is the route on top. Each tap gets the menu's open or close
/// animation pumped through before the next, the way the Reports flow
/// drives its class filter — the menu's barrier would otherwise take the
/// tap meant for Save.
Future<void> chooseClassAndSave(WidgetTester tester, String className) async {
  await tester.tap(classChoiceField());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text(className.isEmpty ? 'No class' : className).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.byKey(const Key('class-choice-save')));
  await tester.pump();
}

/// How long a stand-alone start may take to load the content it ships with
/// (#346): on a first start every doc is written to disk, which on a busy
/// runner with a virus scanner takes a good while longer than on a desktop.
const Duration kContentLoadTimeout = Duration(minutes: 3);

/// Pumps real frames until [condition] holds. Preferred over
/// `pumpAndSettle` here: the code editor's cursor blink and the 5 s Cosmos
/// polls mean the app never fully settles.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 15),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail(
        'pumpUntil timed out after $timeout${reason == null ? '' : ': $reason'}',
      );
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump();
}

/// Pumps until [finder] matches at least one widget.
///
/// The reason names the finder itself (`describeSelf`), not its last result:
/// a plain `$finder` prints what the finder *found last time*, and a finder
/// shared across the tests of one flow still holds the previous test's
/// elements — unmounted with that test's app, and a null-check crash to
/// describe (#133).
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
}) => pumpUntil(
  tester,
  () => finder.evaluate().isNotEmpty,
  timeout: timeout,
  reason: 'nothing matched ${finder.toString(describeSelf: true)}',
);

/// Pumps until the end drawer [drawer] has slid all the way in: its right
/// edge on the window's right edge.
///
/// A drawer is in the tree from the first frame of its opening slide, so
/// [pumpUntilFound] on it — or on something inside it — can return a few
/// frames in, with the drawer still partly beyond the window. A tap then
/// aims where the button is at that moment: on the 1280 px runner window of
/// CI that was past its right edge, and the tap went nowhere (#221: the
/// student drawer's "Acknowledge" and "Award badge" at x 1294 and 1288,
/// with the drawer at 704–1280 once open). Wait for this before tapping in
/// a drawer.
Future<void> pumpUntilEndDrawerOpen(
  WidgetTester tester,
  Finder drawer,
) => pumpUntil(tester, () {
  if (drawer.evaluate().isEmpty) return false;
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  return (tester.getRect(drawer).right - width).abs() < 0.5;
}, reason: 'never slid all the way in: ${drawer.toString(describeSelf: true)}');

/// Pumps until [finder] matches nothing — e.g. a dialog route that is still
/// animating out after its result has already been acted on.
Future<void> pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
}) => pumpUntil(
  tester,
  () => finder.evaluate().isEmpty,
  timeout: timeout,
  reason: 'still matched ${finder.toString(describeSelf: true)}',
);
