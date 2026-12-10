// End-to-end (#28, exercising #32): the three things the Options panel grew —
// a light theme, a per-device AI model, and export / import of progress.
//
// Why this has to run against the real app rather than the widget test next
// to it:
//
//   - the theme is a *global* palette behind flat `AppColors.x` tokens. What
//     can break is not the Options card but everything else: a widget that
//     kept a colour from the palette that was active when it was first built.
//     Only a real shell — sidebar, top bar, workspace — can show that, and
//     only after a real switch.
//   - progress export / import is a round trip through a file on disk and
//     back into Cosmos, and its effect is visible in the top bar's XP pill,
//     which is derived three providers away from the docs that move.
//   - the teacher's school-wide model (#118) is a *write* to the one config
//     doc the whole app reads: the card that renames itself afterwards is a
//     different widget from the one that was tapped, fed by the real polling
//     service rather than a fixture.
//   - both model cards are a typed id behind a Test button (#125): the probe
//     goes out through the connector provider the real page reads, which the
//     harness points at the scripted model, and Save only unlocks once it
//     has answered — a typo in the school-wide field must never reach the
//     config doc.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/options_panel.dart -d windows

import 'dart:convert';
import 'dart:io';

import 'package:ai_tutor_python/features/options/options_page.dart';
import 'package:ai_tutor_python/features/shell/sidebar.dart';
import 'package:ai_tutor_python/services/config/model_preference.dart';
import 'package:ai_tutor_python/services/progress/progress.dart';
import 'package:ai_tutor_python/services/progress/progress_archive.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:ai_tutor_python/services/tutor/openai_connector.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';

/// One completed subgoal = 100 XP, every oefening 20 (#217) and every level
/// is 500 XP wide (`shell_state.dart`, #116). With the [_oefeningen] the
/// student has made, the pill reads "160 / 500" while the seeded progress is
/// in place and "60 / 500" once it has been wiped: a reset takes the mastery
/// away, never the oefeningen that were made.
const int _oefeningen = 3;
const String _xpWithProgress = '160 / 500';
const String _xpWiped = '60 / 500';

/// Brings a card further down the Options list into view. The panel is a real
/// `ListView` in a real window, so anything below the fold is not built yet —
/// and a widget that is built but off-screen would be "tapped" at the wrong
/// place without a sound.
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  final scrollable = optionsScrollable();
  // Always search downwards from the top: `scrollUntilVisible` only moves one
  // way, and a flow steps between cards in both directions.
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(finder, 120, scrollable: scrollable);
  // It stops as soon as the widget is *built*, which on a real window still
  // leaves it below the fold.
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _scrollTo(tester, finder);
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _tapRow(WidgetTester tester, String label) =>
    _tap(tester, find.text(label));

/// The model field and its buttons in one of the two AI-model cards (#125):
/// `device` for the per-device override, `global` for the teacher's
/// school-wide pick. A teacher sees both cards at once, so everything is
/// keyed by card.
Finder _modelField(String card) => find.byKey(ValueKey('model-field-$card'));
Finder _testButton(String card) => find.byKey(ValueKey('model-test-$card'));
Finder _saveButton(String card) => find.byKey(ValueKey('model-save-$card'));

bool _enabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).onPressed != null;

/// Clicks into a card's field, types [id], presses Test and waits for the
/// probe to report back on screen. The click is what a person does before
/// typing, and it is load-bearing here: once a click elsewhere (the Test
/// button) has taken focus off the field, `enterText`'s own programmatic
/// refocus does not get the typed text into the field on a real window —
/// the text is silently dropped. A real click puts the caret back first.
Future<void> _typeAndTest(
  WidgetTester tester,
  String card,
  String id, {
  required String expectStatus,
}) async {
  await _tap(tester, _modelField(card));
  await tester.enterText(_modelField(card), id);
  await tester.pump();
  await _tap(tester, _testButton(card));
  await pumpUntilFound(tester, find.text(expectStatus));
}

/// The scripted model's answer to the Test button for [model] (#125).
ModelProbeOk _answers(String model) =>
    ModelProbeOk(model, const Duration(milliseconds: 1200));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Options: light theme repaints the whole shell', (tester) async {
    // The starting theme is stated, not inherited. With no stored preference
    // the app follows the operating system, so a flow that assumed dark was
    // really asserting that whoever ran it had a dark desktop.
    final harness = AppHarness(systemBrightness: Brightness.dark);
    await harness.boot(tester);

    Brightness themeBrightness() =>
        Theme.of(tester.element(find.byType(OptionsPage))).brightness;

    // The colour a widget actually painted with, not the one the theme says:
    // the page reads `AppColors.ink0` directly.
    Color pageBackground() => tester
        .widget<Container>(
          find
              .descendant(
                of: find.byType(OptionsPage),
                matching: find.byType(Container),
              )
              .first,
        )
        .color!;

    await tester.tap(find.byTooltip('Options'));
    await pumpUntilFound(tester, find.byType(OptionsPage));

    expect(themeBrightness(), Brightness.dark);
    expect(pageBackground(), AppPalette.dark.ink0);

    await tester.tap(find.text('Light'));
    await pumpUntil(
      tester,
      () => themeBrightness() == Brightness.light,
      reason: 'the app never repainted in the light theme',
    );

    expect(pageBackground(), AppPalette.light.ink0);
    // The sidebar is built from `const` widgets that read `AppColors`; it is
    // the surface that went stale before the palette switch remounted the
    // shell.
    expect(find.byType(Sidebar), findsOneWidget);
    expect(
      tester
          .widget<Container>(
            find
                .descendant(
                  of: find.byType(Sidebar),
                  matching: find.byType(Container),
                )
                .first,
          )
          .color,
      AppPalette.light.ink1,
    );
    // Still the same app, in the same place.
    expect(find.text('Options'), findsWidgets);
    expect(find.byTooltip('Learning path'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_theme'), 'light');

    await tester.tap(find.text('Dark'));
    await pumpUntil(
      tester,
      () => themeBrightness() == Brightness.dark,
      reason: 'the app never went back to the dark theme',
    );
    expect(pageBackground(), AppPalette.dark.ink0);

    await harness.dispose(tester);
  });

  // The other resolution of "follow the system" — and the one that broke the
  // aggregated CI run, whose Windows runner ships in light mode while the
  // machine this was written on is dark.
  testWidgets('Options: a light desktop starts the app light, until the '
      'student says otherwise', (tester) async {
    final harness = AppHarness(systemBrightness: Brightness.light);
    await harness.boot(tester);

    Brightness themeBrightness() =>
        Theme.of(tester.element(find.byType(OptionsPage))).brightness;

    await tester.tap(find.byTooltip('Options'));
    await pumpUntilFound(tester, find.byType(OptionsPage));

    // Nothing stored yet: the app takes the desktop's word for it.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_theme'), isNull);
    expect(themeBrightness(), Brightness.light);

    // An explicit choice overrides the system, in the direction the system
    // was not pointing.
    await tester.tap(find.text('Dark'));
    await pumpUntil(
      tester,
      () => themeBrightness() == Brightness.dark,
      reason: 'the explicit Dark choice never overrode the light desktop',
    );
    expect(prefs.getString('app_theme'), 'dark');

    // …and handing it back to the system returns to light.
    await tester.tap(find.text('Follow the system'));
    await pumpUntil(
      tester,
      () => themeBrightness() == Brightness.light,
      reason: 'the app never went back to following the desktop',
    );
    expect(prefs.getString('app_theme'), isNull);

    await harness.dispose(tester);
  });

  testWidgets('Options: a model typed and tested for this device is stored '
      'on Save', (tester) async {
    final llm = ScriptedLlm(
      const [],
      probeResults: {'gpt-5-mini': _answers('gpt-5-mini')},
    );
    final harness = AppHarness(llm: llm);
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Options'));
    await pumpUntilFound(tester, find.byType(OptionsPage));

    // The seeded config doc names gpt-4o as the school-wide default, and the
    // field is closed until this device is told to go its own way.
    await _scrollTo(tester, find.text('School default (gpt-4o)'));
    expect(find.text('School default (gpt-4o)'), findsOneWidget);
    expect(_modelField('device'), findsNothing);
    // A developer build gets the per-device card, never the school-wide one:
    // that gate is the Entra teacher role alone (#118).
    expect(find.text('School-wide AI model'), findsNothing);

    await _tapRow(tester, 'Another model on this device');
    await pumpUntilFound(tester, _modelField('device'));
    expect(_enabled(tester, _saveButton('device')), isFalse);

    await _typeAndTest(
      tester,
      'device',
      'gpt-5-mini',
      expectStatus: 'gpt-5-mini answered in 1.2 s.',
    );
    expect(llm.probed, ['gpt-5-mini']);
    // Tested is not stored.
    expect(harness.container.read(modelPreferenceProvider), isNull);

    await _tap(tester, _saveButton('device'));
    await pumpUntil(
      tester,
      () => harness.container.read(modelPreferenceProvider) != null,
      reason: 'the model choice never reached the app state',
    );
    expect(harness.container.read(modelPreferenceProvider), 'gpt-5-mini');
    await pumpUntilFound(tester, find.text('This device now uses gpt-5-mini.'));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('openai_model'), 'gpt-5-mini');

    // Back to the school default: the override goes and the field closes.
    await _tapRow(tester, 'School default (gpt-4o)');
    await pumpUntil(
      tester,
      () => harness.container.read(modelPreferenceProvider) == null,
      reason: 'the override was never cleared',
    );
    expect(prefs.getString('openai_model'), isNull);
    expect(_modelField('device'), findsNothing);

    await harness.dispose(tester);
  });

  // #90 — the model card was gated on paying for the calls yourself (an
  // own-key account) or on a developer build, so a teacher on the school's
  // key had no way to see or change the model. Both flows below switch the
  // developer tools *off*: an integration-test binary is a debug build, and
  // with the debug gate open the card is there for everyone — which is why
  // the flow above never had to say who it was signed in as.
  testWidgets('Options: a teacher on the school key sees the AI model card '
      'and can name a model for this device', (tester) async {
    final llm = ScriptedLlm(
      const [],
      probeResults: {'gpt-4.1': _answers('gpt-4.1')},
    );
    final harness = AppHarness(
      identity: teacherIdentity,
      developerTools: false,
      llm: llm,
    );
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Options'));
    await pumpUntilFound(tester, find.byType(OptionsPage));

    await _scrollTo(tester, find.text('AI model'));
    expect(find.text('AI model'), findsOneWidget);
    // The seeded config doc names gpt-4o as the school-wide default, and the
    // teacher is on that key — so no key card, and the default is named.
    expect(find.text('School default (gpt-4o)'), findsOneWidget);
    expect(find.text('OpenAI API key'), findsNothing);

    await _tapRow(tester, 'Another model on this device');
    await pumpUntilFound(tester, _modelField('device'));
    await _typeAndTest(
      tester,
      'device',
      'gpt-4.1',
      expectStatus: 'gpt-4.1 answered in 1.2 s.',
    );
    await _tap(tester, _saveButton('device'));
    await pumpUntil(
      tester,
      () => harness.container.read(modelPreferenceProvider) != null,
      reason: "the teacher's model choice never reached the app state",
    );
    expect(harness.container.read(modelPreferenceProvider), 'gpt-4.1');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('openai_model'), 'gpt-4.1');
    // A device override, and nothing more: the class is still on gpt-4o.
    expect(harness.cosmos['config']['global']!['Model'], 'gpt-4o');

    await harness.dispose(tester);
  });

  // #118 — the picker #32 shipped wrote SharedPreferences, so a teacher who
  // changed the model changed only the machine they were sitting at. The
  // school-wide doc now has a writer, behind a teacher-only card.
  //
  // Only a real run can show this end to end: the write goes out through the
  // real `GlobalConfigService` to the container the whole app reads, and the
  // card *above* it — a different widget, three providers away — has to
  // rename its "School default (…)" row off the same value.
  testWidgets('Options: a teacher moves the whole school onto another model, '
      'and only after the model has answered', (tester) async {
    // The typo is not scripted, so the probe fails the way an unknown id
    // fails at OpenAI; the real id answers.
    final llm = ScriptedLlm(
      const [],
      probeResults: {'gpt-4.1': _answers('gpt-4.1')},
    );
    final harness = AppHarness(
      identity: teacherIdentity,
      developerTools: false,
      llm: llm,
      // A school key worth losing: `GlobalConfig.toMap()` writes ApiKey too,
      // so a blind upsert would blank it.
      extraDocs: {
        'config': [
          {
            'id': 'global',
            'type': 'config',
            'Model': 'gpt-4o',
            'ApiKey': 'sk-school',
          },
        ],
      },
    );
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Options'));
    await pumpUntilFound(tester, find.byType(OptionsPage));

    await _scrollTo(tester, find.text('School-wide AI model'));
    expect(find.text('School-wide AI model'), findsOneWidget);
    // The field opens on what the whole app reads — the real polling
    // service delivered the seeded doc, not a fixture.
    await pumpUntil(
      tester,
      () =>
          tester.widget<TextField>(_modelField('global')).controller!.text ==
          'gpt-4o',
      reason: 'the school-wide field never showed the stored model',
    );
    expect(_enabled(tester, _saveButton('global')), isFalse);

    // A typo: the test fails, says why, and Save stays locked — the class
    // is still on gpt-4o.
    await _typeAndTest(
      tester,
      'global',
      'gpt-4.1-typo',
      expectStatus:
          'Test failed: The model `gpt-4.1-typo` does not exist or you do '
          'not have access to it.',
    );
    expect(_enabled(tester, _saveButton('global')), isFalse);
    expect(harness.cosmos['config']['global']!['Model'], 'gpt-4o');

    // The right id answers, and only then can it be saved.
    await _typeAndTest(
      tester,
      'global',
      'gpt-4.1',
      expectStatus: 'gpt-4.1 answered in 1.2 s.',
    );
    expect(llm.probed, ['gpt-4.1-typo', 'gpt-4.1']);
    expect(harness.cosmos['config']['global']!['Model'], 'gpt-4o');

    await _tap(tester, _saveButton('global'));
    await pumpUntil(
      tester,
      () => harness.cosmos['config']['global']!['Model'] == 'gpt-4.1',
      reason: "the teacher's pick never reached the config doc",
    );

    expect(
      harness.cosmos['config']['global']!['ApiKey'],
      'sk-school',
      reason: 'the school-wide write blanked the stored API key',
    );
    expect(
      find.text('The school now uses gpt-4.1.'),
      findsOneWidget,
      reason: 'the teacher was never told the write landed',
    );

    // Nothing was stored for this machine — the teacher moved the class, not
    // their own desk.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('openai_model'), isNull);
    expect(harness.container.read(modelPreferenceProvider), isNull);

    // …and the per-device card above now offers to follow the new default.
    await _scrollTo(tester, find.text('School default (gpt-4.1)'));
    expect(find.text('School default (gpt-4.1)'), findsOneWidget);
    expect(find.text('School default (gpt-4o)'), findsNothing);

    await harness.dispose(tester);
  });

  testWidgets('Options: a student on the school key still sees no AI model '
      'card', (tester) async {
    final harness = AppHarness(developerTools: false);
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Options'));
    await pumpUntilFound(tester, find.byType(OptionsPage));

    // The list is lazy, so "not found" only means something where the card
    // would have to be on screen. It sits between Appearance and Progress —
    // so look right below Appearance at the top of the list, and again just
    // above Progress once that has been scrolled in (the window is shorter
    // than the three cards together, so the two spots are checked one at a
    // time). The teacher flow above finds the card with this same scrolling.
    await _scrollTo(tester, find.text('Appearance'));
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('AI model'), findsNothing);
    expect(find.text('School-wide AI model'), findsNothing);
    await _scrollTo(tester, find.text('Progress'));
    expect(find.text('Progress'), findsOneWidget);
    expect(find.text('AI model'), findsNothing);
    expect(find.text('School-wide AI model'), findsNothing);
    expect(find.text('School default (gpt-4o)'), findsNothing);
    expect(_modelField('device'), findsNothing);
    expect(_modelField('global'), findsNothing);

    await harness.dispose(tester);
  });

  testWidgets('Options: progress survives a round trip through a file', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('ai_tutor_archive_');
    final file = File('${dir.path}/progress.json');
    final harness = AppHarness(
      archiveFile: file,
      extraDocs: {
        'accounts': [
          {...accountDoc(studentIdentity), 'oefeningCount': _oefeningen},
        ],
      },
    );
    await harness.boot(tester);
    int? oefeningCount() =>
        harness.cosmos['accounts'].docs[kStudentUid]!['oefeningCount'] as int?;

    // A finished subgoal, written the way the conductor does: through the
    // app's own progress service, which shows it at once (#387 — the
    // student's progress is not polled).
    await harness.container
        .read(progressServiceProvider)
        .upsert(Progress(goalID: 's1', progress: 1.0));

    await pumpUntil(
      tester,
      () => find.text(_xpWithProgress).evaluate().isNotEmpty,
      reason: 'the XP pill never picked up the seeded progress',
    );

    await tester.tap(find.byTooltip('Options'));
    await pumpUntilFound(tester, find.byType(OptionsPage));

    await _tapRow(tester, 'Export progress…');
    await pumpUntil(
      tester,
      file.existsSync,
      reason: 'export never wrote the file',
    );
    final written = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(written['kind'], ProgressArchive.kind);
    expect(written['progress'], hasLength(1));
    expect(file.readAsStringSync(), isNot(contains(kStudentUid)));
    // The oefeningen are the account's, not progress to carry around (#217).
    expect(file.readAsStringSync(), isNot(contains('oefeningCount')));

    // Wipe it the way a student would, and watch the shell agree.
    await _tapRow(tester, 'Reset all progress');
    await pumpUntilFound(tester, find.text('Reset all progress?'));
    await tester.tap(find.widgetWithText(FilledButton, 'Reset everything'));
    await pumpUntil(
      tester,
      () => find.text(_xpWiped).evaluate().isNotEmpty,
      reason: 'the reset never reached the XP pill',
    );
    expect(oefeningCount(), _oefeningen);

    await _tapRow(tester, 'Import progress…');
    await pumpUntilFound(tester, find.text('Replace your progress?'));
    await tester.tap(find.widgetWithText(FilledButton, 'Import and replace'));
    await pumpUntil(
      tester,
      () => find.text(_xpWithProgress).evaluate().isNotEmpty,
      reason: 'the imported progress never reached the XP pill',
    );

    expect(harness.cosmos['progress']['${kStudentUid}_s1'], isNotNull);
    expect(oefeningCount(), _oefeningen);

    await harness.dispose(tester);
    dir.deleteSync(recursive: true);
  });
}
