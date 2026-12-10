// Issue #210 — the "Current goal" banner above the practice view shows the
// goal's title and description in the app language when the goal has a
// translation, and in Dutch, without a notice, when it has none. In Dutch
// nothing is fetched from `translations`, and a translation that arrives on
// a later poll takes the Dutch text's place.
//
// Issue #280 — on a subgoal the student picked back up from the Leerpad,
// the pill says "Your choice" / "Zelf gekozen" over that subgoal, not
// "Current goal": the goal in progress is the one "Verder" returns to.

import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/features/session/widgets/objective_banner.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/config/app_locale.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/translation/translation.dart';
import 'package:ai_tutor_python/services/translation/translation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';
import '../../helpers/localization.dart';

final _root = Goal(id: 'r1', title: 'Basis', order: 0);
final _printen = Goal(
  id: 's1',
  title: 'Printen',
  description: 'Tekst op het scherm zetten.',
  parentId: 'r1',
  order: 1,
);

Map<String, dynamic> _english() => Translation.goal(
  language: 'en',
  goalId: 's1',
  title: 'Printing',
  description: 'Putting text on the screen.',
  sourceHash: goalSourceHash(_printen),
).toMap();

class _PresetSelection extends GoalSelectionNotifier {
  @override
  GoalSelectionState build() =>
      GoalSelectionState(selectedRoot: _root, selectedChild: _printen);
}

/// "Lussen" is the goal in progress; the student picked "Printen" back up.
class _PickedUpSelection extends GoalSelectionNotifier {
  @override
  GoalSelectionState build() => GoalSelectionState(
    selectedRoot: _root,
    selectedChild: Goal(id: 's2', title: 'Lussen', parentId: 'r1', order: 2),
    preferredRoot: _root,
    preferredChild: _printen,
    selfChosen: true,
  );
}

/// The real service, recording every language it was asked to fetch.
class _RecordingTranslations extends TranslationService {
  _RecordingTranslations(InMemoryCosmos store)
    : super(container: store.container);

  final List<String> fetched = [];

  @override
  Future<List<Translation>> listLanguage(String language) {
    fetched.add(language);
    return super.listLanguage(language);
  }
}

void main() {
  late InMemoryCosmos store;
  late _RecordingTranslations service;

  setUp(() {
    store = InMemoryCosmos.partitioned('language', [_english()]);
    service = _RecordingTranslations(store);
  });

  Future<void> mount(
    WidgetTester tester,
    Locale locale, {
    GoalSelectionNotifier Function() selection = _PresetSelection.new,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // The polled lists are read for someone signed in (#345).
          signedInProvider.overrideWithValue(true),
          appLocaleProvider.overrideWithValue(locale),
          translationServiceProvider.overrideWithValue(service),
          goalSelectionProvider.overrideWith(selection),
          ambientProgressProvider.overrideWithValue(0.4),
        ],
        child: localizedTestApp(
          const Scaffold(body: Column(children: [ObjectiveBanner()])),
          locale: locale,
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
  }

  testWidgets('English with a translation: the goal in English', (
    tester,
  ) async {
    await mount(tester, const Locale('en'));

    expect(find.text('CURRENT GOAL'), findsOneWidget);
    expect(find.text('Printing'), findsOneWidget);
    expect(find.text('Putting text on the screen.'), findsOneWidget);
    expect(find.text('Printen'), findsNothing);
    expect(find.text('Tekst op het scherm zetten.'), findsNothing);
  });

  testWidgets('English without a translation: the goal in Dutch, without a '
      'notice, until a translation arrives on a later poll', (tester) async {
    store.docs.clear();
    await mount(tester, const Locale('en'));

    expect(find.text('Printen'), findsOneWidget);
    expect(find.text('Tekst op het scherm zetten.'), findsOneWidget);
    expect(find.textContaining('translat'), findsNothing);
    expect(find.textContaining('Dutch'), findsNothing);

    store.upsert(_english(), partitionKey: 'en');
    await tester.pump(kCosmosAuthoredPollInterval);
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }

    expect(find.text('Printing'), findsOneWidget);
    expect(find.text('Putting text on the screen.'), findsOneWidget);
  });

  testWidgets('Dutch: the goal as written, and nothing fetched', (
    tester,
  ) async {
    await mount(tester, const Locale('nl'));

    expect(find.text('Printen'), findsOneWidget);
    expect(find.text('Tekst op het scherm zetten.'), findsOneWidget);
    expect(find.text('Printing'), findsNothing);
    expect(service.fetched, isEmpty);
  });

  testWidgets('a subgoal picked back up (#280): "Your choice" over that '
      'subgoal, in English and in Dutch', (tester) async {
    await mount(tester, const Locale('en'), selection: _PickedUpSelection.new);
    expect(find.text('YOUR CHOICE'), findsOneWidget);
    expect(find.text('CURRENT GOAL'), findsNothing);
    expect(find.text('Printing'), findsOneWidget);
    expect(find.text('Lussen'), findsNothing);

    await mount(tester, const Locale('nl'), selection: _PickedUpSelection.new);
    expect(find.text('ZELF GEKOZEN'), findsOneWidget);
    expect(find.text('HUIDIG DOEL'), findsNothing);
    expect(find.text('Printen'), findsOneWidget);
  });
}
