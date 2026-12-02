/*
{
  "type": "write_code",
  "prompt": "Write a Python program that prints your name to the screen.",
  "files": [{"name": "punten.csv", "content": "naam,punt\nAn,14\n"}]
}
*/

import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';

class WriteCode implements ChatResponse, WithQuestionFiles {
  @override
  final String type;
  final String prompt;

  /// The data files the program works with (#357); usually none.
  @override
  final List<QuestionFile> files;

  @override
  final List<String> droppedFiles;

  WriteCode({
    required this.type,
    required this.prompt,
    this.files = const [],
    this.droppedFiles = const [],
  });

  factory WriteCode.fromMap(Map<String, dynamic> map) {
    final files = QuestionFile.parseList(map['files']);
    return WriteCode(
      type: map['type'] ?? '',
      prompt: map['prompt'] ?? '',
      files: files.files,
      droppedFiles: files.dropped,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'prompt': prompt,
    'files': ?questionFilesJson(files),
  };
}
