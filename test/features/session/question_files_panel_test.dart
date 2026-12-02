// Issue #357 — the data files of an exercise show above the editor: a chip
// per file, and a click on one opens what is in it, so the student sees the
// data without writing code. Nothing at all for an exercise without files.

import 'package:ai_tutor_python/features/session/widgets/question_files_panel.dart';
import 'package:ai_tutor_python/services/output/run_folders.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/localization.dart';

const _punten = QuestionFile(name: 'punten.csv', content: 'naam,punt\nAn,14');
const _namen = QuestionFile(name: 'namen.txt', content: 'An\nBert');

void main() {
  late ProviderContainer container;

  Future<void> mount(WidgetTester tester, {Locale? locale}) async {
    container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: localizedTestApp(
          const Scaffold(body: Column(children: [QuestionFilesPanel()])),
          locale: locale ?? const Locale('en'),
        ),
      ),
    );
  }

  Future<void> show(WidgetTester tester, List<QuestionFile> files) async {
    container.read(exerciseWorkspaceProvider.notifier).state =
        ExerciseWorkspace.next(files: files);
    await tester.pump();
  }

  testWidgets('an exercise without files shows nothing', (tester) async {
    await mount(tester);
    await show(tester, const []);
    expect(find.byKey(const Key('question-files')), findsNothing);
  });

  testWidgets('a chip per file; a click opens its text, another click '
      'closes it, and a click on another file shows that one', (tester) async {
    await mount(tester);
    await show(tester, const [_punten, _namen]);

    expect(find.text('Files'), findsOneWidget);
    expect(find.text('punten.csv'), findsOneWidget);
    expect(find.text('namen.txt'), findsOneWidget);
    expect(find.byKey(const Key('question-file-content')), findsNothing);

    await tester.tap(find.text('punten.csv'));
    await tester.pump();
    expect(find.text('naam,punt\nAn,14'), findsOneWidget);

    await tester.tap(find.text('namen.txt'));
    await tester.pump();
    expect(find.text('naam,punt\nAn,14'), findsNothing);
    expect(find.text('An\nBert'), findsOneWidget);

    await tester.tap(find.text('namen.txt'));
    await tester.pump();
    expect(find.byKey(const Key('question-file-content')), findsNothing);
  });

  testWidgets('the next exercise starts with its files closed, and one '
      'without files takes the strip away', (tester) async {
    await mount(tester);
    await show(tester, const [_punten]);
    await tester.tap(find.text('punten.csv'));
    await tester.pump();
    expect(find.byKey(const Key('question-file-content')), findsOneWidget);

    await show(tester, const [_punten]);
    expect(find.text('punten.csv'), findsOneWidget);
    expect(find.byKey(const Key('question-file-content')), findsNothing);

    await show(tester, const []);
    expect(find.byKey(const Key('question-files')), findsNothing);
  });

  testWidgets('in Dutch the strip says Bestanden', (tester) async {
    await mount(tester, locale: const Locale('nl'));
    await show(tester, const [_punten]);
    expect(find.text('Bestanden'), findsOneWidget);
  });
}
