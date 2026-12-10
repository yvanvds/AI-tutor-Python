import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/grader_payload.dart';

class ExplainFeedback implements ChatResponse {
  @override
  final String type;
  final AnswerQuality quality;
  final String prompt;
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

  ExplainFeedback({
    required this.type,
    required this.quality,
    required this.prompt,
    this.loSignals = const [],
    this.transferLOs = const [],
    this.followUp,
    this.questionFlawed = false,
  });

  factory ExplainFeedback.fromMap(Map<String, dynamic> map) {
    return ExplainFeedback(
      type: map['type'] ?? 'explain_feedback',
      quality: _stringToQuality(map['overallQuality'] ?? map['quality']),
      prompt: map['prompt'] ?? '',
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
      'overallQuality': quality.name,
      'prompt': prompt,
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
