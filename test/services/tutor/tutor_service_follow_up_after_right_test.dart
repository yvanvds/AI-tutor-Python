// Issue #372 — no follow-up after a right answer.
//
// A follow-up after a right answer could only cost: its signals are capped
// at weak (CONDUCTOR_POLICY §6.2), so a right answer to it adds almost
// nothing, while a wrong one lowers the belief — back to where it stood
// before the right answer (#361). And it mostly asked the student to work
// out one more call, or to repeat what the feedback had just said. Whether
// one came was up to the grader alone: `_shouldPresentFollowUp` checked
// depth, chains and a stuck target LO (§6.3), not the grade.
//
// Now a `correct` grade presents no follow-up, whatever the grader emitted,
// in every mode: code to write, code to complete, explain_code, socratic,
// a fresh multiple-choice pick — and a follow-up in a chain (§6.4). After a
// `partial` or `wrong` grade nothing changes.
//
// The real `TutorService` over in-memory stores; the connector replays
// canned responses and records what it was sent, the conductor is mocked
// and hands each grade back as the turn's outcome.

import 'dart:convert';

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/chat_request_type.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/chat/chat_notice.dart';
import 'package:ai_tutor_python/services/chat/chat_service.dart';
import 'package:ai_tutor_python/services/config/global_config.dart';
import 'package:ai_tutor_python/services/config/global_config_service.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/goal/learning_objective.dart';
import 'package:ai_tutor_python/services/instructions/instruction.dart';
import 'package:ai_tutor_python/services/instructions/instructions_service.dart';
import 'package:ai_tutor_python/services/question_bank/question_bank_service.dart';
import 'package:ai_tutor_python/services/sound/sound_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_content_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_history_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_record.dart';
import 'package:ai_tutor_python/services/tutor/conductor.dart';
import 'package:ai_tutor_python/services/tutor/instruction_generator.dart';
import 'package:ai_tutor_python/services/tutor/openai_connector.dart';
import 'package:ai_tutor_python/services/tutor/responses/answer.dart';
import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/code_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/complete_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/explain_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/explain_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/grader_payload.dart';
import 'package:ai_tutor_python/services/tutor/responses/mcq_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/multiple_choice.dart';
import 'package:ai_tutor_python/services/tutor/responses/socratic_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/socratic_question.dart';
import 'package:ai_tutor_python/services/tutor/responses/write_code.dart';
import 'package:ai_tutor_python/services/tutor/tutor_service.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart' hide Answer;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/in_memory_cosmos.dart';
import '../../helpers/mocks.dart';

/// Replays one canned response per streamed request and keeps what each
/// request carried.
class _Connector extends OpenaiConnector {
  final List<ChatResponse> scripts = [];
  final List<String> inputs = [];

  void reply(ChatResponse response) => scripts.add(response);

  Stream<StreamChunk> _next() {
    if (scripts.isEmpty) {
      return Stream.value(
        StreamFailed(
          StateError('script exhausted'),
          StackTrace.current,
          ChatNotice.raw('script exhausted'),
        ),
      );
    }
    return Stream.fromIterable([
      const StreamTextDelta('…'),
      StreamCompleted(scripts.removeAt(0)),
    ]);
  }

  @override
  Stream<StreamChunk> sendRequestStream({
    required String instructions,
    required String input,
    PreviousInputs inputs = PreviousInputs.includeSession,
  }) {
    this.inputs.add(input);
    return _next();
  }

  @override
  Stream<StreamChunk> resendRequestStream() => _next();

  /// The `request_type` of request [i].
  String requestType(int i) =>
      (jsonDecode(inputs[i]) as Map<String, dynamic>)['request_type'] as String;
}

class _Generator extends InstructionGenerator {
  @override
  Future<String> generateInstructions(
    ChatRequestType type, {
    required GoalSelectionState goalSelection,
    required List<Instruction> cachedInstructions,
    required Future<List<Instruction>> Function() fetchInstructions,
    required Future<List<Goal>> Function() fetchRootGoals,
    required String languageCode,
    List<LearningObjective> targetLOs = const [],
    List<({String subgoalId, LearningObjective lo})> goalScopeLOs = const [],
    Goal? subgoalOverride,
    Goal? goalOverride,
    bool quizOpen = false,
    bool codeExerciseOpen = false,
    bool chatQuestionOpen = false,
  }) async => 'system prompt';
}

class _NoInstructions extends InstructionsService {
  @override
  List<Instruction> build() => const [];
}

class _PresetSelection extends GoalSelectionNotifier {
  _PresetSelection(this.root, this.child);
  final Goal root;
  final Goal child;

  @override
  GoalSelectionState build() =>
      GoalSelectionState(selectedRoot: root, selectedChild: child);
}

class _SignedIn extends AuthService {
  @override
  AccountIdentity? build() => const AccountIdentity(
    oid: 'u1',
    displayName: 'Sam Student',
    email: 'sam@example.com',
    firstName: 'Sam',
    lastName: 'Student',
    isTeacher: false,
  );
}

class _Config extends GlobalConfigService {
  @override
  GlobalConfig? build() => const GlobalConfig(model: 'gpt-5-mini', apiKey: '');
}

class _RecordingHistory extends TurnHistoryService {
  _RecordingHistory() : super(getUid: () => 'u1');

  final List<PersistedTurnRecord> records = [];

  @override
  Future<void> append(PersistedTurnRecord record) async => records.add(record);
}

const _lo = LearningObjective(
  id: 'lo-a',
  statement: 'call a function with arguments',
  kind: LoKind.apply,
);

const _reason = TurnSelectionReason(
  candidateLOs: [],
  chosenReason: 'test',
  notchDropFired: false,
);

QuestionPlan _plan(ChatRequestType type) => QuestionPlan(
  type: type,
  difficulty: QuestionDifficulty.hard,
  targetLOs: const [_lo],
  reason: _reason,
);

/// The follow-up every grade here asks: one more call to work out, as in
/// the session of 2026-12-08.
const _followUp = FollowUp(question: 'Wat zou `score(3, 20)` opleveren?');

/// The one a follow-up's own grade asks, in a chain (§6.4).
const _secondFollowUp = FollowUp(question: 'En `score(0, 20)`?');

/// The next exercise, asked for once a grade presents no follow-up.
final _next = CompleteCode(
  type: 'complete_code',
  prompt: 'De volgende oefening.',
  code: 'print(___)',
);

/// One way into a grade: the question the model asks, how the student
/// answers it, and the grade the model gives — with [_followUp] when asked.
class _Mode {
  const _Mode({
    required this.name,
    required this.planType,
    required this.question,
    required this.answer,
    required this.answerRequest,
    required this.grade,
    this.quiz = false,
  });

  final String name;
  final ChatRequestType planType;
  final ChatResponse Function() question;
  final Future<void> Function(TutorService tutor) answer;

  /// The `request_type` of the answer's grading call.
  final String answerRequest;
  final ChatResponse Function(AnswerQuality quality, FollowUp? followUp) grade;

  /// A multiple-choice question: the next one waits for "Volgende".
  final bool quiz;
}

String _text(AnswerQuality q) => switch (q) {
  AnswerQuality.correct => 'Juist.',
  AnswerQuality.partial => 'Bijna.',
  AnswerQuality.wrong => 'Nee.',
};

final _modes = [
  _Mode(
    name: 'a program to write',
    planType: ChatRequestType.writeCodeQuestion,
    question: () => WriteCode(type: 'write_code', prompt: 'Schrijf score().'),
    answer: (t) => t.submitCode('def score(a, b):\n    return a / b * 10'),
    answerRequest: 'submit_code',
    grade: (q, f) => CodeFeedback(
      type: 'code_feedback',
      quality: q,
      prompt: _text(q),
      suggestion: '',
      followUp: f,
    ),
  ),
  _Mode(
    name: 'code to complete',
    planType: ChatRequestType.completeCodeQuestion,
    question: () => CompleteCode(
      type: 'complete_code',
      prompt: 'Vul de aanroep aan.',
      code: 'print(score(___))',
    ),
    answer: (t) => t.submitCode('print(score(3, 20))'),
    answerRequest: 'submit_code',
    grade: (q, f) => CodeFeedback(
      type: 'code_feedback',
      quality: q,
      prompt: _text(q),
      suggestion: '',
      followUp: f,
    ),
  ),
  _Mode(
    name: 'code to explain',
    planType: ChatRequestType.explainCodeQuestion,
    question: () => ExplainCode(
      type: 'explain_code',
      prompt: 'Wat doet deze code?',
      code: 'print(score(3, 20))',
    ),
    answer: (t) => t.handleStudentMessage('Het toont 1.5.'),
    answerRequest: 'explain_answer',
    grade: (q, f) => ExplainFeedback(
      type: 'explain_feedback',
      quality: q,
      prompt: _text(q),
      followUp: f,
    ),
  ),
  _Mode(
    name: 'a question to think about',
    planType: ChatRequestType.socraticQuestion,
    question: () => SocraticQuestion(
      type: 'socratic_question',
      prompt: 'Waarom geeft een functie haar resultaat terug?',
    ),
    answer: (t) => t.handleStudentMessage('Zodat je er verder mee rekent.'),
    answerRequest: 'socratic_feedback',
    grade: (q, f) => SocraticFeedback(
      type: 'socratic_feedback',
      quality: q,
      prompt: _text(q),
      followUp: f,
    ),
  ),
  _Mode(
    name: 'a multiple-choice question',
    planType: ChatRequestType.mcQuestion,
    question: () => MultipleChoice(
      type: 'multiple_choice',
      prompt: 'Wat geeft score(3, 20)?',
      code: '',
      options: const ['1.5', '15', 'Error'],
      correct: '1.5',
    ),
    answer: (t) => t.submitMcqAnswer('1.5'),
    answerRequest: 'mcq_answer',
    grade: (q, f) => McqFeedback(
      type: 'mcq_feedback',
      quality: q,
      prompt: _text(q),
      followUp: f,
    ),
    quiz: true,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Connector connector;
  late MockConductor conductor;
  late _RecordingHistory history;
  late ChatService chat;
  late ProviderContainer pc;

  final root = Goal(id: 'r1', title: 'Functies', order: 0);
  Goal subgoal({bool allowChains = false}) => Goal(
    id: 's1',
    title: 'Parameters',
    parentId: 'r1',
    order: 1000,
    allowChains: allowChains,
    objectives: const [_lo],
  );

  setUpAll(() {
    registerFallbackValue(QuestionPlan.noResult);
    registerFallbackValue(
      const GradedAnswer(
        overallQuality: AnswerQuality.wrong,
        signals: [],
        hadFallback: true,
      ),
    );
  });

  Future<void> start({bool allowChains = false}) async {
    SharedPreferences.setMockInitialValues({});
    connector = _Connector();
    history = _RecordingHistory();
    chat = ChatService();
    conductor = MockConductor();
    when(() => conductor.setTarget()).thenAnswer((_) async {});
    when(() => conductor.notePlannedQuestion(any())).thenReturn(null);
    when(() => conductor.takePendingStatusReportGoalId()).thenReturn(null);
    when(() => conductor.planNext())
        .thenAnswer((_) async => _plan(ChatRequestType.completeCodeQuestion));
    // The grade is the turn's outcome: nothing stuck, no advance.
    when(
      () => conductor.integrateAnswer(
        plan: any(named: 'plan'),
        answer: any(named: 'answer'),
      ),
    ).thenAnswer((inv) async {
      final answer = inv.namedArguments[#answer] as GradedAnswer;
      return TurnOutcome(
        overallQuality: answer.overallQuality,
        subgoalAdvanced: false,
        degraded: false,
        loSignals: const [],
        appliedSignals: const [],
        loStatusAfter: const [],
        subgoalProgressAfter: 0.2,
        calibrationBefore: QuestionDifficulty.hard,
        calibrationAfter: QuestionDifficulty.hard,
        hadFallback: answer.hadFallback,
      );
    });

    final active = subgoal(allowChains: allowChains);
    final goals = MockGoalsService();
    when(() => goals.streamChildren(any())).thenAnswer((_) => Stream.empty());
    when(() => goals.getChildrenOnce(any())).thenAnswer((_) async => [active]);
    final sound = MockSoundService();
    when(() => sound.askQuestion()).thenAnswer((_) async {});

    pc = ProviderContainer(
      overrides: [
        tutorServiceProvider.overrideWith(
          () => TutorService(
            connectorOverride: connector,
            conductorOverride: conductor,
            instructionGeneratorOverride: _Generator(),
          ),
        ),
        authServiceProvider.overrideWith(_SignedIn.new),
        chatServiceProvider.overrideWithValue(chat),
        instructionsServiceProvider.overrideWith(_NoInstructions.new),
        goalsServiceProvider.overrideWithValue(goals),
        goalSelectionProvider.overrideWith(
          () => _PresetSelection(root, active),
        ),
        soundServiceProvider.overrideWithValue(sound),
        turnHistoryServiceProvider.overrideWithValue(history),
        questionBankServiceProvider.overrideWithValue(
          QuestionBankService(container: InMemoryCosmos().container),
        ),
        turnContentServiceProvider.overrideWithValue(
          TurnContentService(
            container: InMemoryCosmos().container,
            getUid: () => 'u1',
          ),
        ),
        globalConfigServiceProvider.overrideWith(_Config.new),
      ],
    );
    pc.read(globalConfigServiceProvider);
    pc.read(modeProvider.notifier).state = SessionMode.practice;
    pc.read(tutorServiceProvider.notifier);
    await Future<void>.delayed(Duration.zero);
  }

  tearDown(() {
    pc.dispose();
    chat.dispose();
  });

  TutorService tutor() => pc.read(tutorServiceProvider.notifier);

  Iterable<String> chatTexts() =>
      chat.controller.messages.whereType<TextMessage>().map((m) => m.text);

  /// Puts [mode]'s question up and answers it; the model grades it
  /// [quality], with [_followUp]. After a grade that presents none, the
  /// next exercise is asked for — not after a quiz, whose next one waits
  /// for "Volgende".
  Future<void> answerWith(_Mode mode, AnswerQuality quality) async {
    when(() => conductor.planNext())
        .thenAnswer((_) async => _plan(mode.planType));
    connector.reply(mode.question());
    await tutor().requestExercise();
    when(() => conductor.planNext())
        .thenAnswer((_) async => _plan(ChatRequestType.completeCodeQuestion));
    connector.reply(mode.grade(quality, _followUp));
    final presents = quality != AnswerQuality.correct;
    if (!presents && !mode.quiz) connector.reply(_next);
    await mode.answer(tutor());
    expect(connector.requestType(1), mode.answerRequest, reason: mode.name);
    expect(history.records, hasLength(1), reason: mode.name);
    expect(history.records.single.isFollowUp, isFalse, reason: mode.name);
  }

  /// What the student types next goes out as — the answer to a follow-up
  /// in flight, or a question.
  Future<String> nextMessageGoesOutAs() async {
    connector.reply(Answer(type: 'answer', prompt: 'Goed gevraagd.'));
    final before = connector.inputs.length;
    await tutor().handleStudentMessage('Mag ik iets vragen?');
    return connector.requestType(before);
  }

  for (final mode in _modes) {
    group('${mode.name}:', () {
      test('a right answer gets no follow-up, though the grader asked '
          'one', () async {
        await start();
        await answerWith(mode, AnswerQuality.correct);

        expect(chatTexts(), isNot(contains(_followUp.question)));
        if (mode.quiz) {
          // The next quiz waits for "Volgende"; nothing was asked for.
          expect(connector.inputs, hasLength(2));
        } else {
          // The next exercise came straight after the grade.
          expect(connector.inputs, hasLength(3));
          expect(connector.requestType(2), 'complete_code');
        }
        // No follow-up waits for its answer: a message is a question.
        expect(await nextMessageGoesOutAs(), 'student_question');
      });

      for (final quality in [AnswerQuality.partial, AnswerQuality.wrong]) {
        test('a ${quality.name} answer still gets the follow-up', () async {
          await start();
          await answerWith(mode, quality);

          expect(chatTexts(), contains(_followUp.question));
          // No next exercise: the follow-up is the question now.
          expect(connector.inputs, hasLength(2));
          expect(await nextMessageGoesOutAs(), 'follow_up_answer');
        });
      }
    });
  }

  group('a chain (§6.4, allowChains):', () {
    /// A code exercise answered `partial`, its follow-up up; the student
    /// answers that follow-up, graded [quality] with a follow-up of its own.
    Future<void> followUpGraded(AnswerQuality quality) async {
      await start(allowChains: true);
      await answerWith(_modes[1], AnswerQuality.partial);
      expect(chatTexts(), contains(_followUp.question));

      connector.reply(
        SocraticFeedback(
          type: 'socratic_feedback',
          quality: quality,
          prompt: _text(quality),
          followUp: _secondFollowUp,
        ),
      );
      if (quality == AnswerQuality.correct) connector.reply(_next);
      await tutor().handleStudentMessage('Dat geeft 1.5.');
      expect(connector.requestType(2), 'follow_up_answer');
      expect(history.records, hasLength(2));
      expect(history.records[1].isFollowUp, isTrue);
    }

    test('a right answer to the follow-up gets no second one', () async {
      await followUpGraded(AnswerQuality.correct);

      expect(chatTexts(), isNot(contains(_secondFollowUp.question)));
      // The next exercise came straight after the grade.
      expect(connector.inputs, hasLength(4));
      expect(connector.requestType(3), 'complete_code');
      expect(await nextMessageGoesOutAs(), 'student_question');
    });

    test('one that is not right still does', () async {
      await followUpGraded(AnswerQuality.partial);

      expect(chatTexts(), contains(_secondFollowUp.question));
      expect(connector.inputs, hasLength(3));
      expect(await nextMessageGoesOutAs(), 'follow_up_answer');
    });
  });
}
