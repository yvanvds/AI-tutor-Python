import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/grader_payload.dart';

/*
{
  "type": "code_feedback",
  "summary": "brief explanation of correctness or errors",
  "overallQuality": "wrong | partial | correct",
  "loSignals": [...],
  "transferLOs": [{ "subgoalId": "...", "loId": "..." }],   // optional (#101)
  "followUp": { "question": "...", "rationale": "..." },  // optional
  "questionFlawed": true                                   // optional (#374)
}

No `suggestion` (#373): the app never showed it, and asking for a next step
to improve only pushed the grader to find something to improve on a right
answer. A reply that still carries one (an older `submitCode` doc) parses
as before; the field is dropped, also from the reply on the history.
*/

class CodeFeedback implements ChatResponse {
  @override
  final String type;
  final String prompt;
  final AnswerQuality quality;
  final List<LoSignal> loSignals;
  final List<TransferLoRef> transferLOs;
  final FollowUp? followUp;

  /// META's `questionFlawed` (#374, LLM_CONTRACT "A flawed question"): the
  /// grader said the question itself is wrong, contradicts itself or leaves
  /// out what the answer depends on. Only `true` counts.
  ///
  /// A message to the app, not part of the conversation: [toJson] leaves it
  /// out, so it is not on the exercise's history a later call reads.
  final bool questionFlawed;

  CodeFeedback({
    required this.type,
    required this.prompt,
    required this.quality,
    this.loSignals = const [],
    this.transferLOs = const [],
    this.followUp,
    this.questionFlawed = false,
  });

  factory CodeFeedback.fromMap(Map<String, dynamic> map) {
    return CodeFeedback(
      type: map['type'] ?? 'code_feedback',
      prompt: map['prompt'] ?? '',
      quality: _stringToQuality(map['overallQuality'] ?? map['quality']),
      loSignals: parseLoSignals(map['loSignals']),
      transferLOs: parseTransferLOs(map['transferLOs']),
      followUp: FollowUp.tryParse(map['followUp']),
      questionFlawed: map['questionFlawed'] == true,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'prompt': prompt,
      'overallQuality': quality.name,
      'loSignals': loSignals.map((s) => s.toJson()).toList(),
      if (transferLOs.isNotEmpty)
        'transferLOs': transferLOs.map((t) => t.toJson()).toList(),
      if (followUp != null) 'followUp': followUp!.toJson(),
    };
  }

  static AnswerQuality _stringToQuality(Object? value) {
    if (value is! String) return AnswerQuality.wrong;
    switch (value.toLowerCase()) {
      case 'wrong':
        return AnswerQuality.wrong;
      case 'partial':
        return AnswerQuality.partial;
      case 'correct':
        return AnswerQuality.correct;
      default:
        return AnswerQuality.wrong;
    }
  }
}
