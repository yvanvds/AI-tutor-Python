// The data files a code exercise can come with (#357): a few small CSV or
// text files the student's program reads with a plain `open("punten.csv")`.
//
// They come in the META of a `write_code`, `complete_code` or
// `explain_code` question as `files: [{name, content}]` (LLM_CONTRACT
// "Data files with a code exercise"). Before the run the app writes them in
// a folder of the question's own, and runs the code there
// (`DiskRunFolders`); the student sees them next to the exercise
// (`QuestionFilesPanel`).
//
// What the model sends is checked here, once, where the META is read:
//
//   - a name only, no path: no `/`, `\` or `..`, and none of the characters
//     Windows does not allow in a file name (a `:` would even write an
//     alternate data stream);
//   - at most [QuestionFile.maxBytes] of UTF-8 per file;
//   - at most [QuestionFile.maxFiles] files, and no two with the same name
//     (Windows does not tell `Punten.csv` from `punten.csv`).
//
// A file that does not pass is left out and said in `droppedFiles` (the
// tutor logs it); the question itself stays.

import 'dart:convert';

import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:flutter/foundation.dart';

class QuestionFile {
  const QuestionFile({required this.name, required this.content});

  /// How many files a question can bring.
  static const int maxFiles = 3;

  /// How large a file can be, in bytes of UTF-8.
  static const int maxBytes = 4096;

  /// How long a name can be.
  static const int maxNameLength = 64;

  /// The file name, without a folder: `punten.csv`.
  final String name;

  /// The text in the file.
  final String content;

  Map<String, dynamic> toJson() => {'name': name, 'content': content};

  /// Why [name] cannot be the name of a question's file, or `null` when it
  /// can.
  static String? problemWithName(String name) {
    if (name.isEmpty) return 'empty name';
    if (name.length > maxNameLength) return 'name longer than $maxNameLength';
    if (name.contains('/') || name.contains(r'\') || name.contains('..')) {
      return 'a path, not a name';
    }
    if (_notInAName.hasMatch(name)) return 'a character not allowed in a name';
    if (name.endsWith('.') || name.endsWith(' ')) {
      return 'a name ending in a dot or a space';
    }
    return null;
  }

  /// `<>:"|?*` and the control characters: what Windows refuses in a file
  /// name.
  static final RegExp _notInAName = RegExp(r'[<>:"|?*\x00-\x1F]');

  /// The files of a META's `files` field, and why the others were left out.
  ///
  /// [raw] is whatever the META held: anything but a list is no files. An
  /// entry without a string `name` and `content`, with a name that is a
  /// path ([problemWithName]), larger than [maxBytes], with the name of a
  /// file kept before it, or past the [maxFiles]th file kept, is dropped.
  static QuestionFilesParse parseList(Object? raw) {
    if (raw == null) return const QuestionFilesParse([], []);
    if (raw is! List) {
      return const QuestionFilesParse([], ['files: not a list']);
    }
    final files = <QuestionFile>[];
    final dropped = <String>[];
    final names = <String>{};
    for (final entry in raw) {
      final name = entry is Map ? entry['name'] : null;
      final content = entry is Map ? entry['content'] : null;
      if (name is! String || content is! String) {
        dropped.add('an entry without a name and a text');
        continue;
      }
      final trimmed = name.trim();
      final problem = problemWithName(trimmed);
      if (problem != null) {
        dropped.add('$trimmed: $problem');
        continue;
      }
      final bytes = utf8.encode(content).length;
      if (bytes > maxBytes) {
        dropped.add('$trimmed: $bytes bytes, more than $maxBytes');
        continue;
      }
      if (!names.add(trimmed.toLowerCase())) {
        dropped.add('$trimmed: a second file with that name');
        continue;
      }
      if (files.length == maxFiles) {
        dropped.add('$trimmed: more than $maxFiles files');
        continue;
      }
      files.add(QuestionFile(name: trimmed, content: content));
    }
    if (dropped.isNotEmpty) {
      debugPrint('Question files left out (#357): ${dropped.join('; ')}');
    }
    return QuestionFilesParse(List.unmodifiable(files), dropped);
  }

  @override
  bool operator ==(Object other) =>
      other is QuestionFile && other.name == name && other.content == content;

  @override
  int get hashCode => Object.hash(name, content);

  @override
  String toString() => 'QuestionFile($name, ${content.length} chars)';
}

/// What [QuestionFile.parseList] made of a META's `files`.
class QuestionFilesParse {
  const QuestionFilesParse(this.files, this.dropped);

  /// The files that passed, in the order the META gave them.
  final List<QuestionFile> files;

  /// For every file left out: its name and why.
  final List<String> dropped;
}

/// A question that can bring data files (#357): `write_code`,
/// `complete_code` and `explain_code`.
abstract interface class WithQuestionFiles implements ChatResponse {
  /// The files that passed [QuestionFile.parseList].
  List<QuestionFile> get files;

  /// Why the others were left out; never stored, only logged.
  List<String> get droppedFiles;
}

/// [files] as the META and the bank payload hold them; `null` when there
/// are none, so a question without files keeps the shape (and the content
/// hash, #185) it had before #357.
List<Map<String, dynamic>>? questionFilesJson(List<QuestionFile> files) =>
    files.isEmpty ? null : [for (final f in files) f.toJson()];
