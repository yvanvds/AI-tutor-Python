// Issue #374 — the grader of an answer the student wrote can say the question
// itself is wrong, contradicts itself or leaves out what the answer depends
// on: `"questionFlawed": true` in the META, which `questionFlawedDirective`
// asks for. The app reads it for the belief update and the question bank; it
// is not part of the conversation, so `toJson` — the reply as it goes on the
// exercise's history — leaves it out.

import 'package:ai_tutor_python/services/tutor/responses/ai_response_parser.dart';
import 'package:ai_tutor_python/services/tutor/responses/code_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/explain_feedback.dart';
import 'package:ai_tutor_python/services/tutor/responses/socratic_feedback.dart';
import 'package:flutter_test/flutter_test.dart';

Object _parse(String type, String extra) => AIResponseParser.parse(
  '<TEXT>De vraag zei niet hoe de waarden verschillen.</TEXT>'
  '<META>{"type":"$type","overallQuality":"wrong","loSignals":[]$extra}'
  '</META>',
);

bool _flawed(Object r) => switch (r) {
  CodeFeedback(:final questionFlawed) => questionFlawed,
  ExplainFeedback(:final questionFlawed) => questionFlawed,
  SocraticFeedback(:final questionFlawed) => questionFlawed,
  _ => throw StateError('not a grade of an open answer: $r'),
};

Map<String, dynamic> _json(Object r) => switch (r) {
  CodeFeedback() => r.toJson(),
  ExplainFeedback() => r.toJson(),
  SocraticFeedback() => r.toJson(),
  _ => throw StateError('not a grade of an open answer: $r'),
};

const _types = ['code_feedback', 'explain_feedback', 'socratic_feedback'];

void main() {
  test('the parser reads questionFlawed off the META of every grade of an '
      'open answer', () {
    for (final type in _types) {
      expect(
        _flawed(_parse(type, ',"questionFlawed":true')),
        isTrue,
        reason: type,
      );
    }
  });

  test('absent, false, or anything but a JSON true is no flaw', () {
    for (final type in _types) {
      for (final value in [
        '',
        ',"questionFlawed":false',
        ',"questionFlawed":"true"',
      ]) {
        expect(_flawed(_parse(type, value)), isFalse, reason: '$type$value');
      }
    }
  });

  test('the reply on the exercise\'s history does not carry it', () {
    for (final type in _types) {
      final json = _json(_parse(type, ',"questionFlawed":true'));
      expect(json.containsKey('questionFlawed'), isFalse, reason: type);
    }
  });
}
