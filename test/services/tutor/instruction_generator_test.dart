import 'package:ai_tutor_python/core/chat_request_type.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/learning_objective.dart';
import 'package:ai_tutor_python/services/instructions/instruction.dart';
import 'package:ai_tutor_python/services/tutor/instruction_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Goal subgoal({String teaching = 'Tip A'}) => Goal(
    id: 'sub-1',
    title: 'Loops',
    parentId: 'root-1',
    order: 1000,
    teachingTips: [teaching],
    objectives: const [
      LearningObjective(
        id: 'iter_fixed_count',
        statement: 'You can iterate N times.',
        kind: LoKind.apply,
      ),
    ],
  );

  Goal root() => Goal(id: 'root-1', title: 'Iteration', order: 0);

  Instruction makeInstruction(String id, Map<String, String> sections) =>
      Instruction(
        id: id,
        sections: sections,
        updatedAt: DateTime.utc(2026, 5, 9),
      );

  test('substitutes new tags and drops {known concepts}', () async {
    final selection = GoalSelectionState(
      selectedRoot: root(),
      selectedChild: subgoal(),
    );
    final out = await InstructionGenerator().generateInstructions(
      ChatRequestType.mcQuestion,
      goalSelection: selection,
      cachedInstructions: [
        makeInstruction('alwaysInclude', {
          'main':
              'Goal {goal} - subgoal {subgoal}; tips: {teachingTips}; '
              'known:[{known concepts}]',
        }),
        makeInstruction('mcQuestion', {
          'main': 'Probe: {targetLOs}\nScope: {goalScopeLOs}',
        }),
      ],
      fetchInstructions: () async => const [],
      fetchRootGoals: () async => const [],
      languageCode: 'nl',
      targetLOs: const [
        LearningObjective(
          id: 'iter_fixed_count',
          statement: 'You can iterate N times.',
          kind: LoKind.apply,
        ),
      ],
      goalScopeLOs: [
        (
          subgoalId: 'sub-1',
          lo: const LearningObjective(
            id: 'iter_fixed_count',
            statement: 'You can iterate N times.',
            kind: LoKind.apply,
          ),
        ),
      ],
    );

    expect(out, contains('Goal Iteration - subgoal Loops'));
    expect(out, contains('tips: Tip A'));
    // {known concepts} resolves to empty.
    expect(out, contains('known:[]'));
    expect(out, contains('iter_fixed_count'));
    expect(out, contains('You can iterate N times.'));
    // Envelope contract is prepended.
    expect(out, contains('RESPONSE FORMAT — STRICT.'));
  });

  test('a subgoal override replaces {subgoal} and {teachingTips} in both '
      'the always-include and the type-specific sections (#102)', () async {
    final selection = GoalSelectionState(
      selectedRoot: root(),
      selectedChild: subgoal(),
    );
    final older = Goal(
      id: 'sub-0',
      title: 'Print',
      parentId: 'root-1',
      order: 0,
      teachingTips: const ['Tip P'],
    );
    final out = await InstructionGenerator().generateInstructions(
      ChatRequestType.completeCodeQuestion,
      goalSelection: selection,
      cachedInstructions: [
        makeInstruction('alwaysInclude', {
          'main': 'always: {goal} / {subgoal} / {teachingTips}',
        }),
        makeInstruction('completeCodeQuestion', {
          'main': 'type: {subgoal} / {teachingTips}',
        }),
      ],
      fetchInstructions: () async => const [],
      fetchRootGoals: () async => const [],
      languageCode: 'nl',
      subgoalOverride: older,
    );
    expect(out, contains('always: Iteration / Print / Tip P'));
    expect(out, contains('type: Print / Tip P'));
    expect(out, isNot(contains('Loops')));
  });

  group('a subgoal the student picked back up (#280)', () {
    final earlier = Goal(id: 'root-0', title: 'Basics', order: -1);
    final picked = Goal(
      id: 'sub-0',
      title: 'Print',
      parentId: 'root-0',
      order: 0,
      teachingTips: const ['Tip P'],
    );
    final sections = [
      makeInstruction('alwaysInclude', {
        'main': 'always: {goal} / {subgoal} / {teachingTips}',
      }),
      makeInstruction('completeCodeQuestion', {
        'main': 'type: {goal} / {subgoal} / {teachingTips}',
      }),
    ];
    Future<String> generate(GoalSelectionState selection) =>
        InstructionGenerator().generateInstructions(
          ChatRequestType.completeCodeQuestion,
          goalSelection: selection,
          cachedInstructions: sections,
          fetchInstructions: () async => const [],
          fetchRootGoals: () async => const [],
          languageCode: 'nl',
        );

    test('both sections describe it and its root, not the goal in '
        'progress', () async {
      final out = await generate(
        GoalSelectionState(
          selectedRoot: root(),
          selectedChild: subgoal(),
          preferredRoot: earlier,
          preferredChild: picked,
          selfChosen: true,
        ),
      );
      expect(out, contains('always: Basics / Print / Tip P'));
      expect(out, contains('type: Basics / Print / Tip P'));
      expect(out, isNot(contains('Loops')));
      expect(out, isNot(contains('Iteration')));
    });

    test('also for a student with no goal left in progress', () async {
      final out = await generate(
        GoalSelectionState(
          preferredRoot: earlier,
          preferredChild: picked,
          selfChosen: true,
        ),
      );
      expect(out, contains('always: Basics / Print / Tip P'));
    });
  });

  group('content question (#132)', () {
    Future<String> generate(
      List<Instruction> docs, {
      Goal? override,
      Goal? goal,
    }) => InstructionGenerator().generateInstructions(
      ChatRequestType.contentQuestion,
      goalSelection: GoalSelectionState(
        selectedRoot: root(),
        selectedChild: subgoal(),
      ),
      cachedInstructions: docs,
      fetchInstructions: () async => const [],
      fetchRootGoals: () async => const [],
      languageCode: 'nl',
      subgoalOverride: override,
      goalOverride: goal,
    );

    test('a teacher-authored contentQuestion doc is the body, with its tags '
        'filled in', () async {
      final out = await generate([
        makeInstruction('alwaysInclude', {'main': 'always {goal}'}),
        makeInstruction('contentQuestion', {
          'main': 'Answer about the page of {subgoal}; tips: {teachingTips}',
        }),
        makeInstruction('studentQuestion', {'main': 'the other doc'}),
      ]);
      expect(out, contains('always Iteration'));
      expect(out, contains('Answer about the page of Loops; tips: Tip A'));
      expect(out, isNot(contains('the other doc')));
      expect(out, isNot(contains(defaultContentQuestionInstruction)));
      expect(out, isNot(contains('CONTENT QUESTION')));
    });

    test('without one the prompt still assembles, around the built-in body '
        'with its tags filled in', () async {
      final out = await generate([
        makeInstruction('alwaysInclude', {'main': 'always {goal}'}),
        makeInstruction('studentQuestion', {'main': 'the other doc'}),
      ]);
      expect(out, contains('RESPONSE FORMAT — STRICT.'));
      expect(out, contains('always Iteration'));
      expect(out, contains('### CONTENT QUESTION'));
      expect(
        out,
        contains('belongs to the subgoal "Loops" of the goal "Iteration"'),
      );
      expect(out, contains('Do not start an exercise, do not grade'));
      expect(out, contains('{"type": "answer"}'));
      expect(out, isNot(contains('the other doc')));
      expect(out, isNot(contains('{subgoal}')));
      // The language directive still comes last.
      expect(
        out.indexOf('OUTPUT LANGUAGE'),
        greaterThan(out.indexOf('### CONTENT QUESTION')),
      );
    });

    test('with no docs at all the built-in body is the whole middle', () async {
      final out = await generate(const []);
      expect(out, contains('### CONTENT QUESTION'));
      expect(out, contains('Write all student-facing text in Dutch'));
    });

    test('the page of an older subgoal: the override names it, in the '
        'built-in body as in a teacher doc', () async {
      final older = Goal(
        id: 'sub-0',
        title: 'Print',
        parentId: 'root-1',
        order: 0,
        teachingTips: const ['Tip P'],
      );
      final builtIn = await generate(const [], override: older);
      expect(builtIn, contains('belongs to the subgoal "Print"'));
      expect(builtIn, isNot(contains('Loops')));

      final authored = await generate([
        makeInstruction('contentQuestion', {
          'main': 'page of {subgoal}; tips: {teachingTips}',
        }),
      ], override: older);
      expect(authored, contains('page of Print; tips: Tip P'));
      expect(authored, isNot(contains('Loops')));
    });

    // #272: the theory view pages back into earlier goals, so the page can
    // belong to another goal than the active one.
    test('the page of an earlier goal: {goal} is that goal, in the built-in '
        'body and in the always-include section', () async {
      final basics = Goal(id: 'root-0', title: 'Basics', order: -1000);
      final print = Goal(
        id: 'sub-0',
        title: 'Print',
        parentId: 'root-0',
        order: 0,
        teachingTips: const ['Tip P'],
      );
      final out = await generate(
        [
          makeInstruction('alwaysInclude', {
            'main': 'always: {goal} / {subgoal}',
          }),
        ],
        override: print,
        goal: basics,
      );
      expect(
        out,
        contains('belongs to the subgoal "Print" of the goal "Basics"'),
      );
      expect(out, contains('always: Basics / Print'));
      expect(out, isNot(contains('Iteration')));
      expect(out, isNot(contains('Loops')));
    });

    test('no other request type picks up a built-in body', () async {
      final out = await InstructionGenerator().generateInstructions(
        ChatRequestType.studentQuestion,
        goalSelection: GoalSelectionState(
          selectedRoot: root(),
          selectedChild: subgoal(),
        ),
        cachedInstructions: const [],
        fetchInstructions: () async => const [],
        fetchRootGoals: () async => const [],
        languageCode: 'nl',
      );
      expect(out, isNot(contains('CONTENT QUESTION')));
      expect(builtInInstructions.keys, ['contentQuestion']);
    });
  });

  test('returns empty when no goal selection', () async {
    final out = await InstructionGenerator().generateInstructions(
      ChatRequestType.mcQuestion,
      goalSelection: const GoalSelectionState(),
      cachedInstructions: const [],
      fetchInstructions: () async => const [],
      fetchRootGoals: () async => const [],
      languageCode: 'nl',
    );
    expect(out, isEmpty);
  });

  group('answer-key directive (#197)', () {
    Future<String> generate(ChatRequestType type) =>
        InstructionGenerator().generateInstructions(
          type,
          goalSelection: GoalSelectionState(
            selectedRoot: root(),
            selectedChild: subgoal(),
          ),
          cachedInstructions: [
            // A teacher's own grading rules, which the directive does not
            // replace.
            makeInstruction('mcqAnswer', {'main': 'Leg kort uit waarom.'}),
            makeInstruction('mcQuestion', {'main': 'Geef vier opties.'}),
          ],
          fetchInstructions: () async => const [],
          fetchRootGoals: () async => const [],
          languageCode: 'nl',
        );

    test(
      'the grader of a multiple-choice pick is told how to treat the key, '
      'after the teacher\'s body and before the language directive',
      () async {
        final out = await generate(ChatRequestType.mcqAnswer);
        expect(out, contains(answerKeyDirective));
        expect(out, contains('Leg kort uit waarom.'));
        final at = out.indexOf('ANSWER KEY — STRICT.');
        expect(at, greaterThan(out.indexOf('Leg kort uit waarom.')));
        expect(at, lessThan(out.indexOf('OUTPUT LANGUAGE')));
      },
    );

    test('it takes the key as the intended answer, yet keeps the grade the '
        'grader\'s own and the key away from the student', () {
      expect(answerKeyDirective, contains('`correct_option`'));
      expect(answerKeyDirective, contains('Take it as the intended answer'));
      expect(
        answerKeyDirective,
        contains('grade the pick by what is actually right, not by the key'),
      );
      expect(
        answerKeyDirective,
        contains('never adjust it to agree with the key'),
      );
      expect(answerKeyDirective, contains('Never mention `correct_option`'));
    });

    test('a wrong key is also said outright, whatever the pick, and never '
        'to the student (#198)', () {
      expect(
        answerKeyDirective,
        contains(
          'When you find the key wrong, add `"keyDisputed": true` to META, '
          'whichever option was picked',
        ),
      );
      expect(
        answerKeyDirective,
        contains('Leave `keyDisputed` out when the key is right'),
      );
      expect(
        answerKeyDirective,
        contains('Never mention `correct_option`, `keyDisputed`'),
      );
      expect(answerKeyDirective, contains('not even that the key is wrong'));
      expect(
        answerKeyDirective,
        contains('on its own merits, without `keyDisputed`'),
      );
    });

    test('no other request type gets it', () async {
      for (final type in [
        ChatRequestType.mcQuestion,
        ChatRequestType.submitCode,
        ChatRequestType.followUpAnswer,
        ChatRequestType.contentQuestion,
        ChatRequestType.status,
        ChatRequestType.requestHint,
      ]) {
        final out = await generate(type);
        expect(out, isNot(contains('ANSWER KEY')), reason: type.name);
        expect(out, isNot(contains('WRONG PICK')), reason: type.name);
      }
    });

    // #305 — the question is closed once picked and never asked again, so
    // a nudge leads nowhere: the feedback on a wrong pick says which option
    // is right, by its content, and why.
    test('the grader of a wrong pick says which option is right and why, by '
        'content, never by letter (#305)', () async {
      final out = await generate(ChatRequestType.mcqAnswer);
      expect(out, contains(wrongPickDirective));
      expect(answerKeyDirective, contains(wrongPickDirective));
      expect(
        out.indexOf('WRONG PICK — STRICT.'),
        lessThan(out.indexOf('OUTPUT LANGUAGE')),
      );
      expect(wrongPickDirective, contains('also without `correct_option`'));
      expect(
        wrongPickDirective,
        contains('First say briefly why the picked option is not right'),
      );
      expect(
        wrongPickDirective,
        contains('Then say which option is right and why'),
      );
      expect(wrongPickDirective, contains('never by its letter or position'));
      expect(
        wrongPickDirective,
        contains(
          'When you find the key wrong, explain what is actually right, '
          'without mentioning a key',
        ),
      );
      expect(
        wrongPickDirective,
        contains('must not ask for the answer the feedback just gave'),
      );
      expect(
        wrongPickDirective,
        contains('When the pick is right, none of this applies'),
      );
      // The old rule is gone: the directive no longer withholds the answer.
      expect(
        answerKeyDirective,
        isNot(contains('do not give away which option is right')),
      );
    });
  });

  // #372 — a follow-up after a right answer could only cost, and the ones
  // that came mostly asked to work out one more call or to repeat what the
  // feedback had just said: every grader that can ask one is told what it
  // may ask, whatever the teacher's grader docs say.
  group('follow-up directive (#372)', () {
    /// A teacher's grader doc that asks for a follow-up after a right but
    /// shallow answer, for every grading call — the directive holds
    /// whatever it says.
    const teacherBody = 'Juist maar oppervlakkig: stel een vervolgvraag.';

    Future<String> generate(ChatRequestType type) =>
        InstructionGenerator().generateInstructions(
          type,
          goalSelection: GoalSelectionState(
            selectedRoot: root(),
            selectedChild: subgoal(),
          ),
          cachedInstructions: [
            for (final type in ChatRequestType.values)
              makeInstruction(type.name, {'main': teacherBody}),
          ],
          fetchInstructions: () async => const [],
          fetchRootGoals: () async => const [],
          languageCode: 'nl',
        );

    test('every grading call whose reply can carry a followUp gets it, after '
        'the teacher\'s body and before the language directive', () async {
      expect(followUpGradingTypes, {
        ChatRequestType.submitCode,
        ChatRequestType.mcqAnswer,
        ChatRequestType.explainAnswer,
        ChatRequestType.socraticFeedback,
        ChatRequestType.followUpAnswer,
      });
      for (final type in followUpGradingTypes) {
        final out = await generate(type);
        expect(out, contains(followUpDirective), reason: type.name);
        final at = out.indexOf('FOLLOW-UP — STRICT.');
        expect(at, greaterThan(out.indexOf(teacherBody)), reason: type.name);
        expect(at, lessThan(out.indexOf('OUTPUT LANGUAGE')), reason: type.name);
      }
    });

    test('the grader of a pick gets it next to the answer-key directive, '
        'which keeps its own rule for a wrong pick', () async {
      final out = await generate(ChatRequestType.mcqAnswer);
      expect(out, contains(answerKeyDirective));
      expect(
        out.indexOf('FOLLOW-UP — STRICT.'),
        greaterThan(out.indexOf('WRONG PICK — STRICT.')),
      );
    });

    test('no other request type gets it: asking a question, a hint, a '
        'question about the page or a report is no grade', () async {
      for (final type in ChatRequestType.values) {
        if (followUpGradingTypes.contains(type)) continue;
        final out = await generate(type);
        expect(out, isNot(contains('FOLLOW-UP — STRICT.')), reason: type.name);
      }
    });

    test('it says: no follow-up after a right answer, and the grade never '
        'lowered for one; never what the feedback just said, never only one '
        'more call — the next step, taken by the student', () {
      expect(
        followUpDirective,
        contains(
          'After a right answer (`overallQuality` is `correct`), add no '
          '`followUp`',
        ),
      );
      expect(
        followUpDirective,
        contains('Never lower it to make room for a follow-up'),
      );
      expect(
        followUpDirective,
        contains('never asks for what your feedback just said'),
      );
      expect(followUpDirective, contains('never only asks to repeat or apply'));
      expect(
        followUpDirective,
        contains('never only asks to work out one more call or expression'),
      );
      expect(
        followUpDirective,
        contains('asks the student to take the next step themselves'),
      );
      expect(
        followUpDirective,
        contains('When there is no such step, add no `followUp`'),
      );
    });
  });

  // #373 — a right answer got "small remarks" on indentation and wording,
  // sometimes about what the answer already said, once an extra question:
  // every grader of an answer the student wrote is told to say what is good
  // and why, and stop, whatever the teacher's grader docs say.
  group('right-answer feedback directive (#373)', () {
    /// A teacher's grader doc that asks for the very thing: explain why it
    /// works, and a next step to improve — the directive holds whatever it
    /// says.
    const teacherBody =
        'Is de code perfect: prijs kort, leg toch uit waarom het werkt. '
        'Geef ook een volgende stap om te verbeteren.';

    Future<String> generate(ChatRequestType type) =>
        InstructionGenerator().generateInstructions(
          type,
          goalSelection: GoalSelectionState(
            selectedRoot: root(),
            selectedChild: subgoal(),
          ),
          cachedInstructions: [
            for (final type in ChatRequestType.values)
              makeInstruction(type.name, {'main': teacherBody}),
          ],
          fetchInstructions: () async => const [],
          fetchRootGoals: () async => const [],
          languageCode: 'nl',
        );

    const header = 'FEEDBACK ON A RIGHT ANSWER — STRICT.';

    test('every grader of an answer the student wrote gets it, after the '
        'teacher\'s body and the follow-up directive, before the language '
        'directive', () async {
      expect(rightAnswerFeedbackTypes, {
        ChatRequestType.submitCode,
        ChatRequestType.explainAnswer,
        ChatRequestType.socraticFeedback,
        ChatRequestType.followUpAnswer,
      });
      for (final type in rightAnswerFeedbackTypes) {
        final out = await generate(type);
        expect(out, contains(rightAnswerFeedbackDirective), reason: type.name);
        final at = out.indexOf(header);
        expect(at, greaterThan(out.indexOf(teacherBody)), reason: type.name);
        expect(
          at,
          greaterThan(out.indexOf('FOLLOW-UP — STRICT.')),
          reason: type.name,
        );
        expect(at, lessThan(out.indexOf('OUTPUT LANGUAGE')), reason: type.name);
      }
    });

    test(
      'a multiple-choice pick does not get it: the student wrote nothing '
      'to remark on, and the answer-key directive keeps its own rules',
      () async {
        final out = await generate(ChatRequestType.mcqAnswer);
        expect(out, isNot(contains(header)));
        expect(out, contains(answerKeyDirective));
        expect(out, contains(followUpDirective));
      },
    );

    test('no request that is not a grade gets it either', () async {
      for (final type in ChatRequestType.values) {
        if (followUpGradingTypes.contains(type)) continue;
        final out = await generate(type);
        expect(out, isNot(contains(header)), reason: type.name);
      }
    });

    test('it says: on a right answer, what is good and why, and stop — no '
        'remarks on style or wording, no tip or extra question, only a real '
        'error still in the answer, nothing called missing that the answer '
        'already says; an answer that is not right keeps its remarks', () {
      expect(
        rightAnswerFeedbackDirective,
        contains(
          'When the answer is right (`overallQuality` is `correct`), the '
          'feedback says briefly what is good and why it works, and stops '
          'there.',
        ),
      );
      expect(
        rightAnswerFeedbackDirective,
        contains(
          'No remarks on indentation, layout, names, spelling or wording, '
          'and nothing the question did not ask.',
        ),
      );
      expect(
        rightAnswerFeedbackDirective,
        contains(
          'No tip, next step or improvement, and no extra question to think '
          'about',
        ),
      );
      expect(
        rightAnswerFeedbackDirective,
        contains(
          'Mention something only if it is a real error that is still in the '
          'answer.',
        ),
      );
      expect(
        rightAnswerFeedbackDirective,
        contains(
          'Before you say that something is missing, check that the answer '
          'does not already say it.',
        ),
      );
      expect(
        rightAnswerFeedbackDirective,
        contains(
          'When the answer is not right, none of this applies: there the '
          'remarks are the feedback.',
        ),
      );
    });
  });

  // #374 — a gap in the question cost a student a negative signal, and the
  // follow-up's grader agreed the exercise was unclear while the signal
  // stayed: every grader of an answer the student wrote can say the question
  // itself is at fault, and the app then holds it against no one.
  group('flawed-question directive (#374)', () {
    Future<String> generate(ChatRequestType type) =>
        InstructionGenerator().generateInstructions(
          type,
          goalSelection: GoalSelectionState(
            selectedRoot: root(),
            selectedChild: subgoal(),
          ),
          cachedInstructions: [
            for (final type in ChatRequestType.values)
              makeInstruction(type.name, {'main': 'Beoordeel streng.'}),
          ],
          fetchInstructions: () async => const [],
          fetchRootGoals: () async => const [],
          languageCode: 'nl',
        );

    const header = 'A FLAWED QUESTION — STRICT.';

    test('every grader of an answer the student wrote gets it, after the '
        'right-answer directive, before the language directive', () async {
      expect(questionFlawedTypes, {
        ChatRequestType.submitCode,
        ChatRequestType.explainAnswer,
        ChatRequestType.socraticFeedback,
        ChatRequestType.followUpAnswer,
      });
      for (final type in questionFlawedTypes) {
        final out = await generate(type);
        expect(out, contains(questionFlawedDirective), reason: type.name);
        final at = out.indexOf(header);
        expect(
          at,
          greaterThan(out.indexOf('FEEDBACK ON A RIGHT ANSWER — STRICT.')),
          reason: type.name,
        );
        expect(at, lessThan(out.indexOf('OUTPUT LANGUAGE')), reason: type.name);
      }
    });

    test('a multiple-choice pick does not get it: its grader says a wrong '
        'key with keyDisputed', () async {
      final out = await generate(ChatRequestType.mcqAnswer);
      expect(out, isNot(contains(header)));
      expect(out, contains(answerKeyDirective));
    });

    test('no request that is not a grade gets it either', () async {
      for (final type in ChatRequestType.values) {
        if (questionFlawedTypes.contains(type)) continue;
        final out = await generate(type);
        expect(out, isNot(contains(header)), reason: type.name);
      }
    });

    test('it names the META flag, when to set it and when not, judged from '
        'the question, and keeps the flag from the student', () {
      expect(
        questionFlawedDirective,
        contains('Add `"questionFlawed": true` to META only when'),
      );
      expect(
        questionFlawedDirective,
        contains('for a follow-up, the question that started the exercise'),
      );
      expect(
        questionFlawedDirective,
        contains(
          'also when the question is hard, short or open to more '
          'than one right answer',
        ),
      );
      expect(
        questionFlawedDirective,
        contains(
          'Judge that from the question, not from what the student '
          'says about it.',
        ),
      );
      expect(
        questionFlawedDirective,
        contains('Do not mention `questionFlawed` to the student.'),
      );
    });
  });

  // #271 — the chat stays open while a quiz is open: a question, a question
  // about the page or a hint asked then must not give the quiz's answer
  // away, whatever the teacher's docs say.
  group('open-quiz directive (#271)', () {
    Future<String> generate(ChatRequestType type, {required bool quizOpen}) =>
        InstructionGenerator().generateInstructions(
          type,
          goalSelection: GoalSelectionState(
            selectedRoot: root(),
            selectedChild: subgoal(),
          ),
          cachedInstructions: [
            makeInstruction('studentQuestion', {'main': 'Antwoord kort.'}),
            makeInstruction('mcqAnswer', {'main': 'Leg kort uit waarom.'}),
          ],
          fetchInstructions: () async => const [],
          fetchRootGoals: () async => const [],
          languageCode: 'nl',
          quizOpen: quizOpen,
        );

    test(
      'a question next to an open quiz is told not to give its answer '
      'away, after the teacher\'s body and before the language directive',
      () async {
        final out = await generate(
          ChatRequestType.studentQuestion,
          quizOpen: true,
        );
        expect(out, contains(openQuizDirective));
        final at = out.indexOf('OPEN QUIZ — STRICT.');
        expect(at, greaterThan(out.indexOf('Antwoord kort.')));
        expect(at, lessThan(out.indexOf('OUTPUT LANGUAGE')));
      },
    );

    test('so are a question about the page and a hint; no turn without an '
        'open quiz is', () async {
      for (final type in openQuizGuardedTypes) {
        expect(
          await generate(type, quizOpen: true),
          contains('OPEN QUIZ'),
          reason: type.name,
        );
        expect(
          await generate(type, quizOpen: false),
          isNot(contains('OPEN QUIZ')),
          reason: type.name,
        );
      }
      expect(openQuizGuardedTypes, {
        ChatRequestType.studentQuestion,
        ChatRequestType.contentQuestion,
        ChatRequestType.requestHint,
      });
    });

    test('a grading call never gets it, not even with the quiz open: the '
        'pick\'s own, or a follow-up answer after it', () async {
      for (final type in [
        ChatRequestType.mcqAnswer,
        ChatRequestType.followUpAnswer,
        ChatRequestType.submitCode,
        ChatRequestType.socraticFeedback,
        ChatRequestType.explainAnswer,
        ChatRequestType.mcQuestion,
        ChatRequestType.status,
      ]) {
        expect(
          await generate(type, quizOpen: true),
          isNot(contains('OPEN QUIZ')),
          reason: type.name,
        );
      }
    });

    test('a message is no answer and the answer is not given away before the '
        'pick; after it the right answer may be explained (#305); the key is '
        'never mentioned', () {
      expect(openQuizDirective, contains('`open_quiz`'));
      expect(openQuizDirective, contains('`picked`'));
      expect(
        openQuizDirective,
        contains('This message is not an answer to the quiz'),
      );
      expect(
        openQuizDirective,
        contains('tell the student to pick their answer in the quiz'),
      );
      expect(
        openQuizDirective,
        contains('do not say or hint which option is right'),
      );
      expect(
        openQuizDirective,
        contains('Before they have picked, never give the answer away'),
      );
      expect(
        openQuizDirective,
        contains(
          'Once they have picked (`picked` is set), the feedback on their '
          'pick has already said which option is right. Then you may '
          'explain the right answer and why it is right',
        ),
      );
      expect(
        openQuizDirective,
        isNot(contains('do not add anything to what the feedback')),
      );
      expect(
        openQuizDirective,
        contains('Never mention an answer key, `correct_option`'),
      );
    });
  });

  // #273 — a message typed during a code exercise is a question, and the
  // teacher's `studentQuestion` doc said nothing about not handing over the
  // solution: "write the code for me" could get the code. The guard is the
  // app's, whatever the teacher's docs say.
  group('open-code-exercise directive (#273)', () {
    Future<String> generate(
      ChatRequestType type, {
      required bool codeExerciseOpen,
      bool quizOpen = false,
      Goal? subgoalOverride,
      Goal? goalOverride,
    }) => InstructionGenerator().generateInstructions(
      type,
      goalSelection: GoalSelectionState(
        selectedRoot: root(),
        selectedChild: subgoal(),
      ),
      cachedInstructions: [
        // The teacher's question doc as it is today: explain, freely.
        makeInstruction('studentQuestion', {
          'main': 'If question is about Python → give a clear explanation.',
        }),
        makeInstruction('submitCode', {'main': 'Beoordeel de code.'}),
      ],
      fetchInstructions: () async => const [],
      fetchRootGoals: () async => const [],
      languageCode: 'nl',
      quizOpen: quizOpen,
      codeExerciseOpen: codeExerciseOpen,
      subgoalOverride: subgoalOverride,
      goalOverride: goalOverride,
    );

    const guard = 'OPEN CODE EXERCISE — STRICT.';

    test(
      'a question during a code exercise is told not to hand over the '
      'solution, after the teacher\'s body and before the language directive',
      () async {
        final out = await generate(
          ChatRequestType.studentQuestion,
          codeExerciseOpen: true,
        );
        expect(out, contains(openCodeExerciseDirective));
        final at = out.indexOf(guard);
        expect(
          at,
          greaterThan(out.indexOf('give a clear explanation')),
          reason: 'it must come after the doc it has to hold against',
        );
        expect(at, lessThan(out.indexOf('OUTPUT LANGUAGE')));
        expect(out, isNot(contains('OPEN QUIZ')));
      },
    );

    test('so is a question about the page; no turn without an open code '
        'exercise is', () async {
      for (final type in openCodeExerciseGuardedTypes) {
        expect(
          await generate(type, codeExerciseOpen: true),
          contains(guard),
          reason: type.name,
        );
        expect(
          await generate(type, codeExerciseOpen: false),
          isNot(contains(guard)),
          reason: type.name,
        );
      }
      expect(openCodeExerciseGuardedTypes, {
        ChatRequestType.studentQuestion,
        ChatRequestType.contentQuestion,
      });
    });

    test('a grading call never gets it, not even with the exercise open: '
        'the code handed in, a follow-up answer, or the answer to an '
        'explain_code or socratic exercise typed in the chat', () async {
      for (final type in [
        ChatRequestType.submitCode,
        ChatRequestType.followUpAnswer,
        ChatRequestType.explainAnswer,
        ChatRequestType.socraticFeedback,
        ChatRequestType.mcqAnswer,
        ChatRequestType.writeCodeQuestion,
        ChatRequestType.completeCodeQuestion,
        ChatRequestType.requestHint,
        ChatRequestType.status,
      ]) {
        expect(
          await generate(type, codeExerciseOpen: true),
          isNot(contains(guard)),
          reason: type.name,
        );
      }
    });

    // #272: a page of an earlier goal names that goal; the guard still
    // holds for a question asked there with the exercise waiting.
    test('a question about a page of an earlier goal gets it along with that '
        'goal\'s names', () async {
      final basics = Goal(id: 'root-0', title: 'Basics', order: -1000);
      final print = Goal(
        id: 'sub-0',
        title: 'Print',
        parentId: 'root-0',
        order: 0,
      );
      final out = await generate(
        ChatRequestType.contentQuestion,
        codeExerciseOpen: true,
        subgoalOverride: print,
        goalOverride: basics,
      );
      expect(
        out,
        contains('belongs to the subgoal "Print" of the goal "Basics"'),
      );
      expect(out, contains(guard));
      expect(out.indexOf(guard), lessThan(out.indexOf('OUTPUT LANGUAGE')));
    });

    test('it stands next to the open-quiz directive rather than replacing '
        'it', () async {
      final out = await generate(
        ChatRequestType.studentQuestion,
        codeExerciseOpen: true,
        quizOpen: true,
      );
      expect(out, contains('OPEN QUIZ — STRICT.'));
      expect(out, contains(guard));
    });

    test('clarification is welcome; the solution, a filled-in blank or a '
        'corrected program never, not even on request', () {
      expect(openCodeExerciseDirective, contains('`write_code`'));
      expect(openCodeExerciseDirective, contains('`complete_code`'));
      expect(
        openCodeExerciseDirective,
        contains('this message is a question, not their answer'),
      );
      expect(
        openCodeExerciseDirective,
        contains('Help the student understand'),
      );
      expect(openCodeExerciseDirective, contains('Hints toward the next step'));
      expect(
        openCodeExerciseDirective,
        contains('do not write code that does what the exercise asks'),
      );
      expect(
        openCodeExerciseDirective,
        contains('not as a corrected version of the student\'s own code'),
      );
      expect(
        openCodeExerciseDirective,
        contains('do not fill in the blanks of a `complete_code` exercise'),
      );
      expect(
        openCodeExerciseDirective,
        contains('Not even when the student asks for it outright'),
      );
    });
  });

  // #324 — a student with an `explain_code` or socratic question, or a
  // follow-up, waiting for its answer in the chat reads up on the theory
  // page and types there. The message is a question about the page and is
  // not graded; the page may hold the open question's answer, and the
  // question is in the history the call carries. The guard is the app's,
  // whatever the teacher's `contentQuestion` doc says.
  group('open-chat-question directive (#324)', () {
    Future<String> generate(
      ChatRequestType type, {
      required bool chatQuestionOpen,
      bool codeExerciseOpen = false,
      List<Instruction> docs = const [],
    }) => InstructionGenerator().generateInstructions(
      type,
      goalSelection: GoalSelectionState(
        selectedRoot: root(),
        selectedChild: subgoal(),
      ),
      cachedInstructions: [
        ...docs,
        makeInstruction('socraticFeedback', {'main': 'Beoordeel het.'}),
      ],
      fetchInstructions: () async => const [],
      fetchRootGoals: () async => const [],
      languageCode: 'nl',
      codeExerciseOpen: codeExerciseOpen,
      chatQuestionOpen: chatQuestionOpen,
    );

    const guard = 'OPEN QUESTION — STRICT.';

    test('a question about the page while a question waits for its answer '
        'in the chat is told not to give that answer away, after the '
        'page-question body and before the language directive', () async {
      final out = await generate(
        ChatRequestType.contentQuestion,
        chatQuestionOpen: true,
      );
      expect(out, contains(openChatQuestionDirective));
      final at = out.indexOf(guard);
      expect(at, greaterThan(out.indexOf('### CONTENT QUESTION')));
      expect(at, lessThan(out.indexOf('OUTPUT LANGUAGE')));
      expect(out, isNot(contains('OPEN QUIZ')));
      expect(out, isNot(contains('OPEN CODE EXERCISE')));
    });

    test('it holds after a teacher-authored page-question doc too', () async {
      final out = await generate(
        ChatRequestType.contentQuestion,
        chatQuestionOpen: true,
        docs: [
          makeInstruction('contentQuestion', {
            'main': 'Leg de pagina uit, met voorbeelden.',
          }),
        ],
      );
      expect(out, isNot(contains('### CONTENT QUESTION')));
      expect(out.indexOf(guard), greaterThan(out.indexOf('Leg de pagina uit')));
    });

    test('no page question without a question waiting, and no other turn '
        'with one', () async {
      expect(
        await generate(
          ChatRequestType.contentQuestion,
          chatQuestionOpen: false,
        ),
        isNot(contains(guard)),
      );
      expect(openChatQuestionGuardedTypes, {ChatRequestType.contentQuestion});
      for (final type in ChatRequestType.values) {
        if (type == ChatRequestType.contentQuestion) continue;
        expect(
          await generate(type, chatQuestionOpen: true),
          isNot(contains(guard)),
          reason: '${type.name}: the answer itself goes to its grader',
        );
      }
    });

    test('a follow-up after a code exercise: it stands next to the '
        'open-code-exercise directive rather than replacing it', () async {
      final out = await generate(
        ChatRequestType.contentQuestion,
        chatQuestionOpen: true,
        codeExerciseOpen: true,
      );
      expect(out, contains('OPEN CODE EXERCISE — STRICT.'));
      expect(out, contains(guard));
      expect(
        out.indexOf(guard),
        greaterThan(out.indexOf('OPEN CODE EXERCISE — STRICT.')),
      );
    });

    test('the page may be explained; the open question is never answered, '
        'graded or corrected here', () {
      expect(openChatQuestionDirective, contains('`explain_code`'));
      expect(openChatQuestionDirective, contains('`socratic_question`'));
      expect(openChatQuestionDirective, contains('follow-up question'));
      expect(
        openChatQuestionDirective,
        contains('it is not their answer to that open question'),
      );
      expect(
        openChatQuestionDirective,
        contains('Explaining what the page says is fine'),
      );
      expect(
        openChatQuestionDirective,
        contains('Never give the open question\'s answer away'),
      );
      expect(
        openChatQuestionDirective,
        contains('do not work out what its code does or prints'),
      );
      expect(
        openChatQuestionDirective,
        contains('not even when the student asks for it outright'),
      );
      expect(
        openChatQuestionDirective,
        contains('do not say whether it is right or wrong'),
      );
      expect(
        openChatQuestionDirective,
        contains('they answer at the question itself'),
      );
    });
  });

  group('output-language directive (#117)', () {
    Future<String> generate(String languageCode) =>
        InstructionGenerator().generateInstructions(
          ChatRequestType.mcQuestion,
          goalSelection: GoalSelectionState(
            selectedRoot: root(),
            selectedChild: subgoal(),
          ),
          cachedInstructions: [
            // A teacher-authored body in Dutch, as the real ones are.
            makeInstruction('alwaysInclude', {
              'main': 'Stel een vraag over {subgoal}.',
            }),
            makeInstruction('mcQuestion', {'main': 'Geef vier opties.'}),
          ],
          fetchInstructions: () async => const [],
          fetchRootGoals: () async => const [],
          languageCode: languageCode,
        );

    test('names English for an English student', () async {
      final out = await generate('en');
      expect(out, contains('OUTPUT LANGUAGE — STRICT.'));
      expect(out, contains('Write all student-facing text in English'));
      expect(out, isNot(contains('Dutch (Nederlands)')));
    });

    test('names Dutch for a Dutch student', () async {
      final out = await generate('nl');
      expect(
        out,
        contains('Write all student-facing text in Dutch (Nederlands)'),
      );
    });

    test(
      'falls back to English for a language the app has no name for',
      () async {
        expect(
          await generate('fr'),
          contains('Write all student-facing text in English'),
        );
      },
    );

    test('comes after the teacher-authored bodies it must override', () async {
      final out = await generate('en');
      expect(
        out.indexOf('OUTPUT LANGUAGE'),
        greaterThan(out.indexOf('Geef vier opties.')),
        reason: 'the directive must be the last word in the system prompt',
      );
      expect(out.trimRight(), endsWith('you show the student.'));
    });

    test('exempts the machine half of the contract from translation', () async {
      final out = await generate('en');
      expect(out, contains('Never translate the machine parts'));
      expect(out, contains('learning-objective ids'));
      // The envelope contract itself is still intact above it.
      expect(out, contains('RESPONSE FORMAT — STRICT.'));
    });
  });
}
