// Issue #374 — a broken question counted against the student.
//
// A multiple-choice pick of the answer key that the grader itself called
// wrong (`keyDisputed`, #198) counted as a wrong answer; and an exercise that
// left out what the answer depended on cost a negative signal, while the
// follow-up's grader agreed the exercise was unclear.
//
// Now the pick of a disputed key carries `QuestionFault.keyPicked` to the
// conductor (no signal of it counts), and a grader's META `questionFlawed`
// carries `QuestionFault.questionFlawed` (its negatives do not count). The
// turn record says so (`keyPicked`, `questionFlawed`), the student sees why
// when the answer was not right, a `questionFlawed` event flags the question
// for the teacher — on a follow-up, the question that started the chain —
// and the bank does not keep or serve a flawed question.
//
// The real `TutorService` over in-memory stores; the connector replays
// canned responses, the conductor is mocked and hands each grade back as
// the turn's outcome.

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
import 'package:ai_tutor_python/services/question_bank/bank_question.dart';
import 'package:ai_tutor_python/services/question_bank/question_bank_service.dart';
import 'package:ai_tutor_python/services/sound/sound_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_content_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_history_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_record.dart';
import 'package:ai_tutor_python/services/tutor/bank_choice.dart';
import 'package:ai_tutor_python/services/tutor/conductor.dart';
import 'package:ai_tutor_python/services/tutor/instruction_generator.dart';
import 'package:ai_tutor_python/services/tutor/openai_connector.dart';
import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/code_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/complete_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/grader_payload.dart';
import 'package:ai_tutor_python/services/tutor/responses/mcq_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/multiple_choice.dart';
import 'package:ai_tutor_python/services/tutor/responses/socratic_feedback.dart';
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

const _followUp = FollowUp(question: 'Wat zou `score(3, 20)` opleveren?');

/// The next exercise, asked for once a grade presents no follow-up.
final _next = CompleteCode(
  type: 'complete_code',
  prompt: 'De volgende oefening.',
  code: 'print(___)',
);

CompleteCode _exercise() => CompleteCode(
  type: 'complete_code',
  prompt: 'Vul de aanroep aan zodat het verschil verschijnt.',
  code: 'print(verschil(___))',
);

MultipleChoice _quiz() => MultipleChoice(
  type: 'multiple_choice',
  prompt: 'Wat geeft score(3, 20)?',
  code: '',
  options: const ['1.5', '15', 'Error'],
  correct: '1.5',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Connector connector;
  late MockConductor conductor;
  late _RecordingHistory history;
  late ChatService chat;
  late ProviderContainer pc;
  late InMemoryCosmos bankStore;
  final graded = <GradedAnswer>[];

  final root = Goal(id: 'r1', title: 'Functies', order: 0);
  final subgoal = Goal(
    id: 's1',
    title: 'Parameters',
    parentId: 'r1',
    order: 1000,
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

  Future<void> start() async {
    SharedPreferences.setMockInitialValues({});
    connector = _Connector();
    history = _RecordingHistory();
    chat = ChatService();
    bankStore = InMemoryCosmos();
    graded.clear();
    conductor = MockConductor();
    when(() => conductor.setTarget()).thenAnswer((_) async {});
    when(() => conductor.notePlannedQuestion(any())).thenReturn(null);
    when(() => conductor.takePendingStatusReportGoalId()).thenReturn(null);
    when(() => conductor.planNext())
        .thenAnswer((_) async => _plan(ChatRequestType.completeCodeQuestion));
    when(
      () => conductor.integrateAnswer(
        plan: any(named: 'plan'),
        answer: any(named: 'answer'),
      ),
    ).thenAnswer((inv) async {
      final answer = inv.namedArguments[#answer] as GradedAnswer;
      graded.add(answer);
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

    final goals = MockGoalsService();
    when(() => goals.streamChildren(any())).thenAnswer((_) => Stream.empty());
    when(() => goals.getChildrenOnce(any())).thenAnswer((_) async => [subgoal]);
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
          () => _PresetSelection(root, subgoal),
        ),
        soundServiceProvider.overrideWithValue(sound),
        turnHistoryServiceProvider.overrideWithValue(history),
        questionBankServiceProvider.overrideWithValue(
          QuestionBankService(container: bankStore.container),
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

  /// The notices of a question's fault the chat shows, in order (#374);
  /// the others — "preparing an exercise" and such — are not this test's.
  List<ChatNoticeKind> notices() => [
    for (final m in chat.controller.messages.whereType<SystemMessage>())
      if (ChatNotice.fromJson(m.metadata?[ChatNotice.metadataKey])?.kind
          case final kind?
          when kind == ChatNoticeKind.disputedKeyPicked ||
              kind == ChatNoticeKind.questionFlawed)
        kind,
  ];

  /// Lets the bank's queued writes land.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// The code exercise up, answered, and graded [quality] by a grader that
  /// says [flawed]; with [followUp] the grade asks one.
  Future<void> answerExercise(
    AnswerQuality quality, {
    bool flawed = false,
    FollowUp? followUp,
  }) async {
    connector.reply(_exercise());
    await tutor().requestExercise();
    connector.reply(
      CodeFeedback(
        type: 'code_feedback',
        quality: quality,
        prompt: 'De opdracht zei niet hoe de waarden verschillen.',
        followUp: followUp,
        questionFlawed: flawed,
      ),
    );
    if (followUp == null) connector.reply(_next);
    await tutor().submitCode('print(verschil(3, 20))');
    await settle();
  }

  /// The quiz up, [picked] picked, and graded [quality] by a grader that
  /// says the key is wrong ([disputed]).
  Future<void> pick(
    String picked,
    AnswerQuality quality, {
    bool disputed = true,
  }) async {
    when(() => conductor.planNext())
        .thenAnswer((_) async => _plan(ChatRequestType.mcQuestion));
    connector.reply(_quiz());
    await tutor().requestExercise();
    connector.reply(
      McqFeedback(
        type: 'mcq_feedback',
        quality: quality,
        prompt: 'Nee: score(3, 20) geeft 15.',
        keyDisputed: disputed,
      ),
    );
    await tutor().submitMcqAnswer(picked);
    await settle();
  }

  group('a pick of the answer key the grader called wrong:', () {
    test('carries keyPicked to the conductor, says so on the record, and '
        'tells the student it does not count', () async {
      await start();
      await pick('1.5', AnswerQuality.wrong);

      expect(graded.single.questionFault, QuestionFault.keyPicked);
      final record = history.records.single;
      expect(record.keyDisputed, isTrue);
      expect(record.keyPicked, isTrue);
      expect(record.questionFlawed, isFalse);
      expect(notices(), [ChatNoticeKind.disputedKeyPicked]);
    });

    test('another option picked is the student\'s own pick: it counts, and '
        'nothing is said', () async {
      await start();
      await pick('Error', AnswerQuality.wrong);

      expect(graded.single.questionFault, isNull);
      final record = history.records.single;
      expect(record.keyDisputed, isTrue);
      expect(record.keyPicked, isFalse);
      expect(notices(), isEmpty);
    });

    test('the key picked without a dispute is an ordinary pick', () async {
      await start();
      await pick('1.5', AnswerQuality.correct, disputed: false);

      expect(graded.single.questionFault, isNull);
      expect(history.records.single.keyPicked, isFalse);
      expect(notices(), isEmpty);
    });
  });

  group('a grader that calls the question flawed:', () {
    test('a miss carries questionFlawed to the conductor, is on the record '
        'and flagged for the teacher with the question, and the student '
        'hears it does not count against them', () async {
      await start();
      await answerExercise(AnswerQuality.wrong, flawed: true);

      expect(graded.single.questionFault, QuestionFault.questionFlawed);
      final record = history.records.single;
      expect(record.questionFlawed, isTrue);
      expect(record.keyPicked, isFalse);
      final event = record.signalEvents.singleWhere(
        (e) => e.kind == TurnSignalEventKind.questionFlawed,
      );
      expect(event.severity, TurnSignalEventSeverity.audit);
      expect(event.details['questionId'], record.questionId);
      expect(event.details.containsKey('followUp'), isFalse);
      expect(notices(), [ChatNoticeKind.questionFlawed]);
      // Wrong at its first answer: not stored, as ever.
      expect(bankStore.docs, isEmpty);
    });

    test('a right answer on it counts, with no notice; the bank does not '
        'keep the question all the same', () async {
      await start();
      await answerExercise(AnswerQuality.correct, flawed: true);

      expect(graded.single.questionFault, QuestionFault.questionFlawed);
      expect(history.records.single.questionFlawed, isTrue);
      expect(notices(), isEmpty);
      expect(bankStore.docs, isEmpty);
    });

    test('without the flag a right first answer stores the question, and '
        'nothing is flagged', () async {
      await start();
      await answerExercise(AnswerQuality.correct);

      expect(graded.single.questionFault, isNull);
      final record = history.records.single;
      expect(record.questionFlawed, isFalse);
      expect(
        record.signalEvents.where(
          (e) => e.kind == TurnSignalEventKind.questionFlawed,
        ),
        isEmpty,
      );
      expect(bankStore.docs, hasLength(1));
    });

    test(
      'on a follow-up, the event names the question that started the '
      'chain — its turn and its bank id — whose own signals counted',
      () async {
        await start();
        await answerExercise(AnswerQuality.partial, followUp: _followUp);
        expect(graded.single.questionFault, isNull);

        connector.reply(
          SocraticFeedback(
            type: 'socratic_feedback',
            quality: AnswerQuality.wrong,
            prompt: 'Klopt: de opdracht was niet duidelijk.',
            questionFlawed: true,
          ),
        );
        connector.reply(_next);
        await tutor().handleStudentMessage('Dat staat niet in de opdracht.');
        await settle();

        expect(connector.requestType(2), 'follow_up_answer');
        expect(graded[1].questionFault, QuestionFault.questionFlawed);
        final start_ = history.records[0];
        final followUp = history.records[1];
        expect(followUp.isFollowUp, isTrue);
        expect(followUp.questionFlawed, isTrue);
        final event = followUp.signalEvents.singleWhere(
          (e) => e.kind == TurnSignalEventKind.questionFlawed,
        );
        expect(event.details['followUp'], isTrue);
        expect(event.details['chainStartId'], start_.id);
        expect(event.details['questionId'], start_.questionId);
        expect(start_.questionId, isNotNull);
        expect(notices(), [ChatNoticeKind.questionFlawed]);
      },
    );

    test('on a follow-up, the question that started the chain is flagged in '
        'the bank when the bank has it: it is not served again', () async {
      await start();
      // The same generation another student answered right first.
      final already = BankQuestion.fromResponse(
        _exercise(),
        subgoalId: 's1',
        rootGoalId: 'r1',
        targetLOIds: const ['lo-a'],
        difficulty: QuestionDifficulty.hard,
        language: 'nl',
        model: 'gpt-5-mini',
        createdByUid: 'another-student',
        createdAt: DateTime.utc(2026, 12, 1),
      )!;
      bankStore.upsert({
        ...already.toMap(),
        'askedCount': 1,
        'answeredCount': 1,
        'correctCount': 1,
        'lastAskedAt': '2026-12-01T00:00:00.000Z',
      });
      await answerExercise(AnswerQuality.partial, followUp: _followUp);
      expect(history.records.single.questionId, already.id);

      connector.reply(
        SocraticFeedback(
          type: 'socratic_feedback',
          quality: AnswerQuality.wrong,
          prompt: 'Klopt: de opdracht was niet duidelijk.',
          questionFlawed: true,
        ),
      );
      connector.reply(_next);
      await tutor().handleStudentMessage('Dat staat niet in de opdracht.');
      await pc.read(questionBankServiceProvider).idle;

      final stored = BankQuestion.tryFromCosmos(bankStore[already.id]!)!;
      // The partial answer counted on it, the follow-up did not.
      expect(stored.answeredCount, 2);
      expect(stored.questionFlawedCount, 1);
      expect(BankChoice.servable(stored), isFalse);
    });
  });
}
