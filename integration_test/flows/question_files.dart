// End-to-end (#357): a code exercise that comes with a data file.
//
// The vakfiche asks students to read data from CSV and text files and to
// write data to them, but an exercise could not bring a file, and the code
// ran in the app's own folder — usually the installation folder — where
// `open("punten.csv")` found nothing and a file the code wrote landed among
// the app's files.
//
// The model hands the tutor a `write_code` exercise with `punten.csv` in its
// META. Three tests:
//
//   1. The app around the interpreter, always: the file shows above the
//      editor and opens; every run of the exercise is handed the same
//      folder, with `punten.csv` in it; a file left there goes to the grader
//      (`written_files`); the bank keeps the question with its data, and
//      the content of the oefening (`turn_content`) both the data file and
//      the file left behind (#359); the next exercise gets a folder of its
//      own. The Python host is faked (`FakePyRunner`, which records the
//      `cwd` of every run); the folders are real, under the harness's temp
//      folder.
//   2. The teacher (#359): on the Questions page the question from the
//      bank shows its data file under it, as the student sees it, and the
//      file opens.
//   3. A real Python: the student reads `punten.csv` and prints the
//      average, writes `resultaat.txt` in a second run and reads it back in
//      a third. It needs an interpreter: `PY_RUNNER_TEST_PYTHON`, or the
//      checkout's dev bundle (`tooling/python/build_bundle.ps1`), with the
//      checkout's `host.py`. CI has neither, and no flow there runs Python,
//      so there this test is skipped and says why; test 1 and the unit
//      tests (`test/services/output/run_folders_test.dart`) cover the `cwd`
//      contract.
//
// Real app, real navigation, real practice view, run controls, output panel
// and OutputService. Only the model is scripted (`ScriptedLlm`, raw
// assistant text through the production parser).
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/question_files.dart -d windows

import 'dart:convert';
import 'dart:io';

import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/questions/questions_page.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/features/session/widgets/output_panel.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/services/code/code_service.dart';
import 'package:ai_tutor_python/services/output/output_service.dart';
import 'package:ai_tutor_python/services/question_bank/bank_question.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:ai_tutor_python/services/tutor/responses/write_code.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:py_runner/py_runner.dart';

import '../../test/helpers/fake_py_runner.dart';
import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';
import '../harness/test_python.dart';

const String _csv = 'naam,punt\nAn,14\nBert,11\nCas,17\n';

const String _prompt =
    'In punten.csv staan de punten van de klas. Druk het gemiddelde af.';

const String _average =
    'bestand = open("punten.csv")\n'
    'regels = bestand.read().splitlines()[1:]\n'
    'bestand.close()\n'
    'punten = [int(regel.split(",")[1]) for regel in regels]\n'
    'print("Gemiddelde:", sum(punten) / len(punten))\n';

const String _write =
    'regels = open("punten.csv").read().splitlines()[1:]\n'
    'punten = [int(regel.split(",")[1]) for regel in regels]\n'
    'with open("resultaat.txt", "w") as uit:\n'
    '    uit.write("gemiddelde " + str(sum(punten) / len(punten)))\n'
    'print("Weggeschreven.")\n';

const String _readBack =
    'with open("resultaat.txt") as f:\n'
    '    print("Teruggelezen:", f.read())\n';

/// The exercise, as the model sends it: `punten.csv`, and a second file
/// whose name is a path — left out, the question stays.
String _exerciseReply() => llmEnvelope(
  text: _prompt,
  meta: jsonEncode({
    'type': 'write_code',
    'files': [
      {'name': 'punten.csv', 'content': _csv},
      {'name': '../buiten.txt', 'content': 'x'},
    ],
  }),
);

Finder _inOutput(String text) => find.descendant(
  of: find.byType(OutputPanel),
  matching: find.textContaining(text, findRichText: true),
);

/// Boots the app on a subgoal without a lesson and opens the practice view,
/// where the exercise of [llm] comes in with its file above the editor,
/// closed — and the one with a path for a name nowhere.
Future<AppHarness> _openExercise(
  WidgetTester tester,
  ScriptedLlm llm,
  PyRunner pyRunner,
) async {
  final harness = AppHarness(
    llm: llm,
    pyRunner: pyRunner,
    extraDocs: {
      'goals': [
        goalDoc(
          id: 's1',
          title: 'Files',
          parentId: 'r1',
          order: 1000,
          objectives: [
            {
              ...objective('lo-files', 'Read data from a CSV file'),
              'kind': 'apply',
            },
          ],
        ),
      ],
    },
  );
  await harness.boot(tester);
  await tester.tap(find.byTooltip('Learning path'));
  await pumpUntilFound(tester, find.byType(LeerpadPage));
  await tester.tap(find.text('Continue'));
  await pumpUntilFound(tester, find.byType(PracticeView));
  await pumpUntilFound(
    tester,
    find.byKey(const Key('question-file-punten.csv')),
    timeout: const Duration(seconds: 30),
  );
  expect(
    find.textContaining('Druk het gemiddelde af', findRichText: true),
    findsWidgets,
  );
  expect(
    find.descendant(
      of: find.byKey(const Key('question-files')),
      matching: find.text('Files'),
    ),
    findsOneWidget,
  );
  expect(find.textContaining('buiten.txt'), findsNothing);
  expect(find.byKey(const Key('question-file-content')), findsNothing);
  await pumpUntil(
    tester,
    () => harness.container.read(tutorServiceProvider) == TutorState.idle,
    timeout: const Duration(seconds: 30),
    reason: 'the tutor never went idle',
  );
  return harness;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a write_code exercise with punten.csv: the student opens the '
      'file; every run of the exercise gets the same folder with punten.csv '
      'in it; a file left there goes to the grader, the bank keeps the '
      'question with its data, the content of the oefening both files, and '
      'the next exercise gets a new folder', (tester) async {
    final llm = ScriptedLlm([
      _exerciseReply(),
      codeFeedbackReply(
        text: 'Helemaal juist: het gemiddelde staat in resultaat.txt.',
        quality: 'correct',
        loSignals: [
          {
            'subgoalId': 's1',
            'loId': 'lo-files',
            'signal': 'positive',
            'strength': 'strong',
          },
        ],
      ),
      completeCodeReply(text: 'Nog een.', code: 'print(___)'),
    ]);
    final pyRunner = FakePyRunner();
    addTearDown(pyRunner.dispose);
    final harness = await _openExercise(tester, llm, pyRunner);
    final output = harness.container.read(outputServiceProvider);
    final editor = harness.container.read(
      codeServiceProvider(SessionMode.practice),
    );

    // The student opens the file and sees the data without writing code.
    await tester.tap(find.byKey(const Key('question-file-punten.csv')));
    await tester.pump();
    expect(find.textContaining('Bert,11'), findsOneWidget);

    /// Runs the editor's code; the fake host ends the run at once. The
    /// folder the run was handed.
    Future<String> run() async {
      final before = pyRunner.ran.length;
      await tester.tap(find.text('Run'));
      await pumpUntil(
        tester,
        () => pyRunner.ran.length == before + 1,
        reason: 'the run never reached the host',
      );
      pyRunner.lastHandle.complete(
        const RunResult(status: RunStatus.ok, duration: Duration.zero),
      );
      await pumpUntil(tester, () => !output.isRunning.value);
      final cwd = pyRunner.cwds.last;
      expect(cwd, isNotNull, reason: 'a run without a folder');
      return cwd!;
    }

    // 1. The run is handed the exercise's folder, under the app's temp
    //    folder, with punten.csv in it — not the folder the app runs from.
    editor.setText(_average);
    await tester.pump();
    final folder = await run();
    expect(p.isWithin(p.join(harness.appDataDir.path, 'temp'), folder), isTrue);
    final appDir = p.dirname(Platform.resolvedExecutable);
    expect(p.equals(folder, appDir) || p.isWithin(appDir, folder), isFalse);
    expect(File(p.join(folder, 'punten.csv')).readAsStringSync(), _csv);

    // 2. What the program writes there (the host is faked: the test writes
    //    it, as test 3's real Python does) is there at the next run, which
    //    gets the same folder.
    File(p.join(folder, 'resultaat.txt')).writeAsStringSync('gemiddelde 14.0');
    editor.setText(_readBack);
    await tester.pump();
    expect(await run(), folder);
    expect(
      File(p.join(folder, 'resultaat.txt')).readAsStringSync(),
      'gemiddelde 14.0',
    );

    // 3. The code goes to the tutor with the file the runs left; the data
    //    file, unchanged, is on the history with the question.
    await tester.tap(find.byTooltip('Send to tutor'));
    await pumpUntil(
      tester,
      () => llm.sentInputs.length >= 2,
      timeout: const Duration(seconds: 30),
      reason: 'the code never went to the grader',
    );
    final graded = jsonDecode(llm.sentInputs[1]) as Map<String, dynamic>;
    expect(graded['request_type'], 'submit_code');
    expect(graded['written_files'], [
      {'name': 'resultaat.txt', 'content': 'gemiddelde 14.0'},
    ]);
    final question = jsonDecode(
      llm.sentHistories[1].firstWhere(
        (m) => m['role'] == 'assistant',
      )['content']!,
    ) as Map<String, dynamic>;
    expect(question['files'], [
      {'name': 'punten.csv', 'content': _csv},
    ]);

    // 4. Answered right the first time: the bank keeps the question with
    //    its data file (#185).
    final bank = harness.cosmos['questions'];
    await pumpUntil(
      tester,
      () => bank.docs.isNotEmpty,
      timeout: const Duration(seconds: 30),
      reason: 'the question was not stored',
    );
    expect(bank.docs.values.single['payload'], {
      'type': 'write_code',
      'prompt': _prompt,
      'files': [
        {'name': 'punten.csv', 'content': _csv},
      ],
    });

    // 4b. The content of the oefening (#228) keeps the data the student
    //     worked on (#359): the data file with the question, the file the
    //     runs left behind — what the grader got — with the code.
    final contents = harness.cosmos['turn_content'];
    await pumpUntil(
      tester,
      () => contents.docs.isNotEmpty,
      timeout: const Duration(seconds: 30),
      reason: 'no content was written for the oefening',
    );
    final content = contents.docs.values.single;
    expect(content['question'], {
      'text': _prompt,
      'questionId': bank.docs.keys.single,
      'files': [
        {'name': 'punten.csv', 'content': _csv},
      ],
    });
    expect(content['answer'], {
      'code': graded['code'],
      'writtenFiles': [
        {'name': 'resultaat.txt', 'content': 'gemiddelde 14.0'},
      ],
    });
    expect(content['ttl'], isA<int>());

    // 5. The next exercise has no files: the strip goes, its runs get a
    //    folder of their own, and the one before is cleared away.
    await pumpUntil(
      tester,
      () => editor.getText() == 'print(___)',
      timeout: const Duration(seconds: 30),
      reason: 'the next exercise never reached the editor',
    );
    expect(find.byKey(const Key('question-files')), findsNothing);
    final next = await run();
    expect(next, isNot(folder));
    expect(Directory(next).listSync(), isEmpty);
    await pumpUntil(
      tester,
      () => !Directory(folder).existsSync(),
      reason: 'the folder of the exercise before was not cleared',
    );

    await harness.dispose(tester);
  });

  testWidgets('the teacher\'s Questions page shows the question with its '
      'data file under it, as the student sees it above the editor, and the '
      'file opens (#359)', (tester) async {
    // The bank doc as test 1's student left it: the question with
    // punten.csv, answered right once.
    final stored = BankQuestion.fromResponse(
      WriteCode(
        type: 'write_code',
        prompt: _prompt,
        files: const [QuestionFile(name: 'punten.csv', content: _csv)],
      ),
      subgoalId: 's1',
      rootGoalId: 'r1',
      targetLOIds: const ['lo-files'],
      difficulty: QuestionDifficulty.medium,
      language: 'nl',
      model: 'gpt-5-mini',
      createdByUid: kStudentUid,
      createdAt: DateTime.utc(2026, 12, 1, 10),
    )!;
    final harness = AppHarness(
      identity: teacherIdentity,
      extraDocs: {
        'goals': [
          goalDoc(
            id: 's1',
            title: 'Files',
            parentId: 'r1',
            order: 1000,
            objectives: [objective('lo-files', 'Read data from a CSV file')],
          ),
        ],
        'questions': [
          {
            ...stored.toMap(),
            'askedCount': 1,
            'answeredCount': 1,
            'correctCount': 1,
          },
        ],
      },
    );
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Questions'));
    await pumpUntilFound(tester, find.byType(QuestionsPage));
    await pumpUntilFound(tester, find.byKey(const Key('questions-tree')));
    await tester.tap(find.byKey(const Key('questions-subgoal-s1')));
    await pumpUntilFound(
      tester,
      find.byKey(Key('questions-card-${stored.id}')),
    );

    // In the question's card, under its prompt: the files, closed.
    final files = find.byKey(Key('questions-files-${stored.id}'));
    Finder inFiles(Finder f) => find.descendant(of: files, matching: f);
    expect(
      find.descendant(
        of: find.byKey(Key('questions-card-${stored.id}')),
        matching: files,
      ),
      findsOneWidget,
    );
    expect(inFiles(find.text('Files')), findsOneWidget);
    expect(inFiles(find.text('punten.csv')), findsOneWidget);
    expect(find.textContaining('Bert,11'), findsNothing);
    expect(
      tester.getTopLeft(files).dy,
      greaterThan(
        tester
            .getBottomLeft(
              find.textContaining('Druk het gemiddelde af', findRichText: true),
            )
            .dy,
      ),
    );

    // A click shows the data, as the student sees it; another hides it.
    await tester.tap(inFiles(find.text('punten.csv')));
    await tester.pumpAndSettle();
    expect(inFiles(find.text(_csv)), findsOneWidget);
    await tester.tap(inFiles(find.text('punten.csv')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bert,11'), findsNothing);

    await harness.dispose(tester);
  });

  final python = testPython();
  if (python.paths == null) {
    debugPrint(
      'question_files: the run with a real Python is skipped — '
      '${python.why}',
    );
  }

  testWidgets('with a real Python: the student reads punten.csv and prints '
      'the average, writes resultaat.txt in a second run and reads it back '
      'in a third', (tester) async {
    final pyRunner = PyRunner(locator: FixedPython(python.paths!));
    addTearDown(pyRunner.shutdown);
    final harness = await _openExercise(
      tester,
      ScriptedLlm([_exerciseReply()]),
      pyRunner,
    );
    final editor = harness.container.read(
      codeServiceProvider(SessionMode.practice),
    );
    final output = harness.container.read(outputServiceProvider);
    Future<void> run(String code, String expected) async {
      // The whole program: the editor folds an indented block, and its
      // `text` is only what is unfolded.
      editor.setText(code);
      await tester.pump();
      expect(editor.getText(), code);
      await tester.tap(find.text('Run'));
      await pumpUntil(
        tester,
        () =>
            !output.isRunning.value &&
            output.lines.value.any((l) => l.text.contains(expected)),
        timeout: const Duration(seconds: 60),
        reason: 'the run never printed "$expected"',
      );
      expect(_inOutput(expected), findsWidgets);
      expect(output.lines.value.where((l) => l.isError), isEmpty);
    }

    // A plain open("punten.csv") finds the file: the run happens in the
    // exercise's folder.
    await run(_average, 'Gemiddelde: 14.0');

    // A second run writes resultaat.txt, and a third reads it back: it
    // stayed in the folder between the runs.
    await run(_write, 'Weggeschreven.');
    await run(_readBack, 'Teruggelezen: gemiddelde 14.0');

    // Nothing of it in the folder the app runs from.
    final appDir = p.dirname(Platform.resolvedExecutable);
    expect(File(p.join(appDir, 'resultaat.txt')).existsSync(), isFalse);
    expect(File(p.join(appDir, 'punten.csv')).existsSync(), isFalse);

    await harness.dispose(tester);
  }, skip: python.paths == null);
}
