/*
{
  "type": "explain_code",
  "prompt": "What does this code do?",
  "code": "print('Hello, world!')"
}
*/

import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';

class ExplainCode implements ChatResponse, WithQuestionFiles {
  @override
  final String type;
  final String prompt;
  final String code;

  /// The data files the code works with (#357); usually none.
  @override
  final List<QuestionFile> files;

  @override
  final List<String> droppedFiles;

  ExplainCode({
    required this.type,
    required this.prompt,
    required this.code,
    this.files = const [],
    this.droppedFiles = const [],
  });

  factory ExplainCode.fromMap(Map<String, dynamic> map) {
    final files = QuestionFile.parseList(map['files']);
    return ExplainCode(
      type: map['type'] ?? '',
      prompt: map['prompt'] ?? '',
      code: map['code'] ?? '',
      files: files.files,
      droppedFiles: files.dropped,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'prompt': prompt,
    'code': code,
    'files': ?questionFilesJson(files),
  };
}
