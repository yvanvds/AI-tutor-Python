// Issue #357 — a code question can bring a few small data files in its
// META (`files: [{name, content}]`): read where the META is read, a name
// with a path or a file that is too large left out, the question kept.

import 'dart:convert';

import 'package:ai_tutor_python/services/tutor/responses/ai_response_parser.dart';
import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/complete_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/explain_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:ai_tutor_python/services/tutor/responses/write_code.dart';
import 'package:flutter_test/flutter_test.dart';

const _csv = 'naam,punt\nAn,14\nBert,11\n';

/// A reply as the model sends it, with [meta] as its META.
ChatResponse _parse(Map<String, dynamic> meta) => AIResponseParser.parse(
  '<TEXT>Lees punten.csv en druk het gemiddelde af.</TEXT>'
  '<META>${jsonEncode(meta)}</META>',
);

Map<String, String> _file(String name, String content) => {
  'name': name,
  'content': content,
};

void main() {
  group('META files are read', () {
    test('a write_code question keeps its files, in order', () {
      final r = _parse({
        'type': 'write_code',
        'files': [_file('punten.csv', _csv), _file('namen.txt', 'An\nBert\n')],
      });
      expect(r, isA<WriteCode>());
      final q = r as WriteCode;
      expect(q.prompt, 'Lees punten.csv en druk het gemiddelde af.');
      expect(q.files, const [
        QuestionFile(name: 'punten.csv', content: _csv),
        QuestionFile(name: 'namen.txt', content: 'An\nBert\n'),
      ]);
      expect(q.droppedFiles, isEmpty);
    });

    test('complete_code and explain_code bring files too', () {
      final complete = _parse({
        'type': 'complete_code',
        'code': 'f = open("punten.csv")\nprint(___)',
        'files': [_file('punten.csv', _csv)],
      });
      expect((complete as CompleteCode).files.single.name, 'punten.csv');
      final explain = _parse({
        'type': 'explain_code',
        'code': 'print(open("punten.csv").read())',
        'files': [_file('punten.csv', _csv)],
      });
      expect((explain as ExplainCode).files.single.content, _csv);
    });

    test('the files go on with the question: toJson holds them, and reads '
        'back the same', () {
      final q = _parse({
        'type': 'write_code',
        'files': [_file('punten.csv', _csv)],
      }) as WriteCode;
      final json = q.toJson();
      expect(json['files'], [
        {'name': 'punten.csv', 'content': _csv},
      ]);
      final again = ChatResponseFactory.fromMap(json) as WriteCode;
      expect(again.files, q.files);
    });

    test('a question without files keeps the shape it had: no files key', () {
      final q = _parse({'type': 'write_code'}) as WriteCode;
      expect(q.files, isEmpty);
      expect(q.toJson().containsKey('files'), isFalse);
      final cc = _parse({
        'type': 'complete_code',
        'code': 'print(___)',
      }) as CompleteCode;
      expect(cc.toJson().containsKey('files'), isFalse);
    });
  });

  group('a file that does not fit is left out; the question stays', () {
    for (final name in [
      'data/punten.csv',
      r'data\punten.csv',
      '../punten.csv',
      '..',
      r'C:\temp\punten.csv',
      '/etc/passwd',
      'punten:stream.csv',
      'wat?.txt',
      '',
      '   ',
      'punten.csv.',
    ]) {
      test('a name with a path or a character a name cannot have: '
          '"$name"', () {
        final q = _parse({
          'type': 'write_code',
          'files': [_file(name, _csv), _file('ok.csv', _csv)],
        }) as WriteCode;
        expect(q.files.map((f) => f.name), ['ok.csv']);
        expect(q.droppedFiles, hasLength(1));
        expect(q.prompt, isNotEmpty);
      });
    }

    test('a file larger than 4 KB is refused; one of exactly 4 KB is not', () {
      final exact = 'a' * QuestionFile.maxBytes;
      final tooLarge = 'a' * (QuestionFile.maxBytes + 1);
      final q = _parse({
        'type': 'write_code',
        'files': [_file('groot.txt', tooLarge), _file('net.txt', exact)],
      }) as WriteCode;
      expect(q.files.map((f) => f.name), ['net.txt']);
      expect(q.droppedFiles.single, contains('groot.txt'));
    });

    test('the size is counted in bytes of UTF-8, not in characters', () {
      // 2048 characters of two bytes each fit; one more does not.
      final fits = 'é' * (QuestionFile.maxBytes ~/ 2);
      final over = '$fitsé';
      final parsed = QuestionFile.parseList([
        _file('a.txt', fits),
        _file('b.txt', over),
      ]);
      expect(parsed.files.map((f) => f.name), ['a.txt']);
    });

    test('at most 3 files, and no two with the same name (case does not '
        'count)', () {
      final parsed = QuestionFile.parseList([
        _file('a.csv', '1'),
        _file('A.CSV', '2'),
        _file('b.csv', '3'),
        _file('c.csv', '4'),
        _file('d.csv', '5'),
      ]);
      expect(parsed.files.map((f) => f.name), ['a.csv', 'b.csv', 'c.csv']);
      expect(parsed.dropped, hasLength(2));
    });

    test('an entry without a name or a text, or files that are no list, '
        'is nothing', () {
      expect(
        QuestionFile.parseList([
          {'name': 'a.csv'},
          {'content': 'x'},
          'punten.csv',
          {'name': 3, 'content': 'x'},
        ]).files,
        isEmpty,
      );
      final notAList = QuestionFile.parseList({'name': 'a.csv'});
      expect(notAList.files, isEmpty);
      expect(notAList.dropped, isNotEmpty);
      expect(QuestionFile.parseList(null).dropped, isEmpty);
    });

    test('a name is trimmed', () {
      expect(
        QuestionFile.parseList([_file(' punten.csv ', _csv)]).files.single.name,
        'punten.csv',
      );
    });
  });
}
