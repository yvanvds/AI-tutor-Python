import 'dart:convert';

import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/services/goal/learning_objective.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';

class QuestionFormatter {
  static String _encodeRequest(
    String requestType, {
    QuestionDifficulty? difficulty,
    Map<String, dynamic>? additionalFields,
  }) {
    final request = <String, dynamic>{"request_type": requestType};
    if (difficulty != null) {
      request["difficulty"] = difficulty.toString().split('.').last;
    }
    if (additionalFields != null) {
      request.addAll(additionalFields);
    }
    return jsonEncode(request);
  }

  /// [subgoalId], when given, is written on every entry: the subgoal the
  /// target LOs belong to (LLM_CONTRACT "Answer grading", #102). Grading
  /// payloads pass it so the grader files its signal under the right
  /// subgoal even when the target is a warm-up review LO from an older one.
  static List<Map<String, dynamic>> encodeLOs(
    List<LearningObjective> los, {
    String? subgoalId,
  }) {
    return los
        .map(
          (lo) => {
            'id': lo.id,
            'statement': lo.statement,
            'kind': lo.kind.name,
            if (subgoalId != null) 'subgoalId': subgoalId,
          },
        )
        .toList(growable: false);
  }

  /// Fields of a question-generation request: the LOs to probe, and the
  /// questions asked most recently this session (#184). Generation goes out
  /// without conversation history, so `recent_questions` — one line each,
  /// oldest first, see `RecentQuestions` — is how the model can avoid
  /// asking the same thing again. Both are omitted when empty.
  static Map<String, dynamic> _questionFields({
    required List<LearningObjective> targetLOs,
    required List<String> recentQuestions,
  }) => {
    if (targetLOs.isNotEmpty) 'target_los': encodeLOs(targetLOs),
    if (recentQuestions.isNotEmpty) 'recent_questions': recentQuestions,
  };

  static String socraticQuestion(
    QuestionDifficulty difficulty, {
    List<LearningObjective> targetLOs = const [],
    List<String> recentQuestions = const [],
  }) => _encodeRequest(
    "socratic_question",
    difficulty: difficulty,
    additionalFields: _questionFields(
      targetLOs: targetLOs,
      recentQuestions: recentQuestions,
    ),
  );

  static String mcQuestion(
    QuestionDifficulty difficulty, {
    List<LearningObjective> targetLOs = const [],
    List<String> recentQuestions = const [],
  }) => _encodeRequest(
    "multiple_choice",
    difficulty: difficulty,
    additionalFields: _questionFields(
      targetLOs: targetLOs,
      recentQuestions: recentQuestions,
    ),
  );

  static String explainCodeQuestion(
    QuestionDifficulty difficulty, {
    List<LearningObjective> targetLOs = const [],
    List<String> recentQuestions = const [],
  }) => _encodeRequest(
    "explain_code",
    difficulty: difficulty,
    additionalFields: _questionFields(
      targetLOs: targetLOs,
      recentQuestions: recentQuestions,
    ),
  );

  static String completeCodeQuestion(
    QuestionDifficulty difficulty, {
    List<LearningObjective> targetLOs = const [],
    List<String> recentQuestions = const [],
  }) => _encodeRequest(
    "complete_code",
    difficulty: difficulty,
    additionalFields: _questionFields(
      targetLOs: targetLOs,
      recentQuestions: recentQuestions,
    ),
  );

  static String writeCodeQuestion(
    QuestionDifficulty difficulty, {
    List<LearningObjective> targetLOs = const [],
    List<String> recentQuestions = const [],
  }) => _encodeRequest(
    "write_code",
    difficulty: difficulty,
    additionalFields: _questionFields(
      targetLOs: targetLOs,
      recentQuestions: recentQuestions,
    ),
  );

  /// [openQuiz], when given, is the quiz the student has open (#271): see
  /// [openQuizFields].
  static String requestHint(
    String currentCode, {
    Map<String, dynamic>? openQuiz,
  }) => _encodeRequest(
    "request_hint",
    additionalFields: {
      "current_code": currentCode,
      if (openQuiz != null) "open_quiz": openQuiz,
    },
  );

  /// [openQuiz], when given, is the quiz the student has open (#271): see
  /// [openQuizFields].
  static String studentQuestion(
    String question,
    String? code, {
    Map<String, dynamic>? openQuiz,
  }) => _encodeRequest(
    "student_question",
    additionalFields: {
      "question": question,
      "code": code ?? "",
      if (openQuiz != null) "open_quiz": openQuiz,
    },
  );

  /// The multiple-choice question the student has open while they write in
  /// the chat (#271, LLM_CONTRACT "A question during an open quiz"), as it
  /// is on screen: its text, its code, and its options keyed by the letter
  /// the quiz shows them under — shuffled, so the order in the exercise's
  /// history does not tell the model what "B" is — plus the letter picked,
  /// once there is one. Never the answer key.
  static Map<String, dynamic> openQuizFields({
    required String question,
    required String code,
    required Map<String, String> options,
    String? picked,
  }) => {
    "question": question,
    if (code.isNotEmpty) "code": code,
    "options": options,
    if (picked != null) "picked": picked,
  };

  /// A question about the theory page on screen (#132, LLM_CONTRACT
  /// "Content question"): the question plus the page itself — its title and
  /// its body as plain text (`lessonHtmlToText`), so the model answers from
  /// what the student is looking at.
  static String contentQuestion(
    String question, {
    required String contentTitle,
    required String contentText,
  }) => _encodeRequest(
    "content_question",
    additionalFields: {
      "question": question,
      "content_title": contentTitle,
      "content": contentText,
    },
  );

  static String explainAnswer(
    String answer, {
    List<LearningObjective> targetLOs = const [],
    String? targetSubgoalId,
    List<({String subgoalId, LearningObjective lo})> goalScopeLOs = const [],
  }) => _encodeRequest(
    "explain_answer",
    additionalFields: _gradingFields(
      {"answer": answer},
      targetLOs: targetLOs,
      targetSubgoalId: targetSubgoalId,
      goalScopeLOs: goalScopeLOs,
    ),
  );

  static String socraticFeedback(
    String answer, {
    List<LearningObjective> targetLOs = const [],
    String? targetSubgoalId,
    List<({String subgoalId, LearningObjective lo})> goalScopeLOs = const [],
  }) => _encodeRequest(
    "socratic_feedback",
    additionalFields: _gradingFields(
      {"answer": answer},
      targetLOs: targetLOs,
      targetSubgoalId: targetSubgoalId,
      goalScopeLOs: goalScopeLOs,
    ),
  );

  /// [writtenFiles] are the files the student's runs left in the folder of
  /// the exercise (#357, LLM_CONTRACT "Data files with a code exercise"):
  /// what the code wrote, so the grader of a task that writes a file sees
  /// what is in it. Omitted when there are none. The question's own data
  /// files are on the exercise's history, with the question.
  static String submitCode(
    String code, {
    List<QuestionFile> writtenFiles = const [],
    List<LearningObjective> targetLOs = const [],
    String? targetSubgoalId,
    List<({String subgoalId, LearningObjective lo})> goalScopeLOs = const [],
  }) => _encodeRequest(
    "submit_code",
    additionalFields: _gradingFields(
      {"code": code, "written_files": ?questionFilesJson(writtenFiles)},
      targetLOs: targetLOs,
      targetSubgoalId: targetSubgoalId,
      goalScopeLOs: goalScopeLOs,
    ),
  );

  /// Grading payload for a multiple-choice answer. [correctOption] is the
  /// question's answer key as option text (#197, LLM_CONTRACT "The answer
  /// key"); the tutor passes it only for a pick the student has made, and
  /// `answerKeyDirective` tells the grader how to use it. Omitted when null.
  static String mcqAnswer(
    String answer, {
    String? correctOption,
    List<LearningObjective> targetLOs = const [],
    String? targetSubgoalId,
    List<({String subgoalId, LearningObjective lo})> goalScopeLOs = const [],
  }) => _encodeRequest(
    "mcq_answer",
    additionalFields: _gradingFields(
      {"answer": answer, "correct_option": ?correctOption},
      targetLOs: targetLOs,
      targetSubgoalId: targetSubgoalId,
      goalScopeLOs: goalScopeLOs,
    ),
  );

  /// Grading payload for a chained follow-up answer
  /// (CONDUCTOR_POLICY §6 / LLM_CONTRACT "Grading follow-up answers"). The
  /// grader is told the original follow-up question text plus the student's
  /// answer; the conductor caps signal strength to `weak` and treats the
  /// effective difficulty as `medium` regardless of `targetLOs[*].kind`.
  ///
  /// The answer is what the student typed in the chat ([studentAnswer],
  /// `answer`) or the code they sent from the editor ([code], `code`,
  /// #349); the field of the other one is left out.
  static String followUpAnswer({
    required String followUpQuestion,
    String? studentAnswer,
    String? code,
    String? rationale,
    int chainDepth = 1,
    List<LearningObjective> targetLOs = const [],
    String? targetSubgoalId,
    List<({String subgoalId, LearningObjective lo})> goalScopeLOs = const [],
  }) => _encodeRequest(
    "follow_up_answer",
    additionalFields: _gradingFields(
      {
        "follow_up_question": followUpQuestion,
        "answer": ?studentAnswer,
        "code": ?code,
        "chain_depth": chainDepth,
        if (rationale != null && rationale.isNotEmpty)
          "follow_up_rationale": rationale,
      },
      targetLOs: targetLOs,
      targetSubgoalId: targetSubgoalId,
      goalScopeLOs: goalScopeLOs,
    ),
  );

  static String status() => _encodeRequest("status");

  static Map<String, dynamic> _gradingFields(
    Map<String, dynamic> base, {
    required List<LearningObjective> targetLOs,
    required List<({String subgoalId, LearningObjective lo})> goalScopeLOs,
    String? targetSubgoalId,
  }) {
    if (targetLOs.isNotEmpty) {
      base['target_los'] = encodeLOs(targetLOs, subgoalId: targetSubgoalId);
    }
    if (goalScopeLOs.isNotEmpty) {
      base['goal_scope_los'] = goalScopeLOs
          .map(
            (e) => {
              'subgoalId': e.subgoalId,
              'id': e.lo.id,
              'statement': e.lo.statement,
              'kind': e.lo.kind.name,
            },
          )
          .toList(growable: false);
    }
    return base;
  }
}
