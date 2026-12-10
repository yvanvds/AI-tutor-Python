// One question of the question bank (#185): a question the tutor generated
// for a student, kept so the conductor can ask it again without generating
// it (#186).
//
// The students do the weeding (#215): a generated question is stored only
// when the first answer to it is graded correct, and a stored one hides
// itself once too few answers to it are correct
// (`PolicyConstants.bankAutoHideMinAnswers` / `bankAutoHideMaxShare`). A
// question in the bank is approved by being there; the teacher hides, shows
// again or deletes what is still off.
//
// A doc in the `questions` container (`/subgoalId` partition):
//
//   - what it is for: `subgoalId`, `rootGoalId`, `targetLOIds`,
//     `questionType` (the `ChatRequestType` name, as on a turn record),
//     `difficulty`, `language`;
//   - `payload`: the question as the UI renders it — the META of the
//     generation with the TEXT under `prompt` (`ChatResponse.toJson`), plus,
//     for a multiple-choice question, `correct`: the intended answer as the
//     text of an option, not as a letter, since the options are shuffled;
//     a code question's data files (#357) go with it as `files`;
//   - where it came from: `model`, `createdAt`, `createdByUid` (the student
//     who got it first; never shown);
//   - how it did: `askedCount` (times put in front of a student),
//     `answeredCount` (answers graded — a question can be left unanswered),
//     `correctCount` (of those, graded correct), `lastAskedAt`;
//   - `optionFeedback`: per multiple-choice option a student picked, the
//     feedback text the grader gave, the verdict it came with and the rule
//     it was written under (`version`, #305: a text for a wrong pick from
//     before that rule is fetched again once);
//   - `keyDisputedCount`, `keyDisputedAt`: how often the grader of a pick
//     said the answer key itself is wrong, and the last time (#198);
//   - `questionFlawedCount`, `questionFlawedAt`: how often the grader of an
//     answer said the question itself is wrong, contradicts itself or
//     leaves out what the answer depends on, and the last time (#374);
//   - `status` (`active` | `hidden`); for a hidden one `hiddenBy` (`teacher`
//     | `auto`, #215 — absent on a question hidden before #215, which was
//     the teacher) and `hiddenAt`; `keptByTeacher`: the teacher showed it
//     again after it hid itself, so it does not hide itself again.
//
// The doc id is `${subgoalId}_${contentHash}` — the same generation for the
// same subgoal is the same doc, and the id alone names the question, which
// is what a turn record's `questionId` holds. Nothing reads a question doc
// through a turn record — the tutor uses the ids only to not give a student
// the same question twice, the evaluation tooling only the turn record's own
// fields — so the teacher can delete a question; the same generation later
// gets the same id and has to pass its first answer again. The first
// characters of the hash are the question's short ID (#216, `shortIdOf`):
// what the student sees with the exercise and the teacher looks up on the
// Questions page.

import 'dart:convert';

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/chat_request_type.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/services/tutor/responses/chat_response.dart';
import 'package:ai_tutor_python/services/tutor/responses/complete_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/explain_code.dart';
import 'package:ai_tutor_python/services/tutor/responses/multiple_choice.dart';
import 'package:ai_tutor_python/services/tutor/responses/question_file.dart';
import 'package:ai_tutor_python/services/tutor/responses/socratic_question.dart';
import 'package:ai_tutor_python/services/tutor/responses/write_code.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';

/// `status` of a bank question. A hidden one stays in the container until
/// the teacher deletes it, but is not served (#186).
enum BankQuestionStatus { active, hidden }

/// Who hid a hidden bank question (#215): the teacher on the Questions
/// page, or the bank itself when too few answers to it were correct.
enum BankHiddenBy { teacher, auto }

/// The grader's feedback on one multiple-choice option, kept the first time
/// a student picks it (#185) so a later pick of the same option can be
/// answered without a model call (#186).
///
/// A text for a pick that is not correct is kept only once it was written
/// under the current rule for such feedback ([wrongPickVersion]): since
/// #305 it says which option is right and why, where it used to give only
/// a nudge. An older one is [isStale]: the next student who picks that
/// option gets a grading call, and the bank keeps the new text instead.
class BankOptionFeedback {
  const BankOptionFeedback({
    required this.option,
    required this.text,
    this.quality,
    this.version = wrongPickVersion,
  });

  /// The rule a text for a pick that is not correct must have been written
  /// under to be shown again (#305). Raise it when that rule changes again.
  static const int wrongPickVersion = 1;

  /// The option's text, as in `payload.options`.
  final String option;

  /// The feedback the student saw.
  final String text;

  /// The verdict the text was written for. Whoever reuses [text] should
  /// check it agrees with the answer key: a text that congratulates on a
  /// pick the key calls wrong must not be shown next to a red verdict.
  final AnswerQuality? quality;

  /// The rule the text was written under; 0 on one stored before #305.
  final int version;

  /// A text for a pick that is not correct, written under an older rule
  /// than [wrongPickVersion] (#305): fetched again, once, instead of shown.
  /// A text for a correct pick never goes stale.
  bool get isStale =>
      quality != AnswerQuality.correct && version < wrongPickVersion;

  Map<String, dynamic> toJson() => {
    'option': option,
    'text': text,
    if (quality != null) 'quality': quality!.name,
    if (version > 0) 'version': version,
  };

  static BankOptionFeedback? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final option = raw['option'];
    final text = raw['text'];
    if (option is! String || text is! String) return null;
    return BankOptionFeedback(
      option: option,
      text: text,
      quality: AnswerQuality.values.firstWhereOrNull(
        (q) => q.name == raw['quality'],
      ),
      version: raw['version'] is num ? (raw['version'] as num).toInt() : 0,
    );
  }
}

class BankQuestion {
  const BankQuestion({
    required this.id,
    required this.subgoalId,
    required this.rootGoalId,
    required this.targetLOIds,
    required this.questionType,
    required this.difficulty,
    required this.language,
    required this.payload,
    required this.model,
    required this.createdAt,
    required this.createdByUid,
    this.askedCount = 0,
    this.answeredCount = 0,
    this.correctCount = 0,
    this.lastAskedAt,
    this.optionFeedback = const [],
    this.keyDisputedCount = 0,
    this.keyDisputedAt,
    this.questionFlawedCount = 0,
    this.questionFlawedAt,
    this.status = BankQuestionStatus.active,
    this.hiddenBy,
    this.hiddenAt,
    this.keptByTeacher = false,
  });

  /// `type` discriminator on every doc, like the other containers carry.
  static const String docType = 'question';

  final String id;
  final String subgoalId;
  final String rootGoalId;
  final List<String> targetLOIds;
  final ChatRequestType questionType;
  final QuestionDifficulty difficulty;

  /// The language the question is written in (`nl`, `en`, #117).
  final String language;
  final Map<String, dynamic> payload;
  final String model;
  final DateTime createdAt;
  final String createdByUid;
  final int askedCount;
  final int answeredCount;
  final int correctCount;
  final DateTime? lastAskedAt;
  final List<BankOptionFeedback> optionFeedback;

  /// How many gradings said the answer key itself is wrong (#198, META
  /// `keyDisputed`), whichever option the student had picked.
  final int keyDisputedCount;

  /// The last time one did; `null` when none ever has.
  final DateTime? keyDisputedAt;

  /// How many gradings said the question itself is wrong, contradicts
  /// itself or leaves out what the answer depends on (#374, META
  /// `questionFlawed`). From the first one the bank no longer serves it, as
  /// with a disputed key, and the Questions page says why.
  final int questionFlawedCount;

  /// The last time one did; `null` when none ever has.
  final DateTime? questionFlawedAt;
  final BankQuestionStatus status;

  /// Who hid it, as the doc says; `null` on an active question and on one
  /// hidden before #215 (the teacher then).
  final BankHiddenBy? hiddenBy;

  /// When it was hidden; `null` on an active question.
  final DateTime? hiddenAt;

  /// The teacher showed it again after it hid itself (#215): it does not
  /// hide itself again.
  final bool keptByTeacher;

  bool get isActive => status == BankQuestionStatus.active;

  /// Hidden by the bank itself (#215), not by the teacher.
  bool get isAutoHidden => !isActive && hiddenBy == BankHiddenBy.auto;

  /// Correct answers per graded answer; `null` before the first one.
  double? get shareCorrect =>
      answeredCount == 0 ? null : correctCount / answeredCount;

  /// The response type as the model named it (`multiple_choice`, …).
  String get payloadType => (payload['type'] as String?) ?? '';
  String get prompt => (payload['prompt'] as String?) ?? '';
  String get code => (payload['code'] as String?) ?? '';
  bool get isMultipleChoice => payloadType == 'multiple_choice';

  /// The data files a code question comes with (#357); none for most.
  List<QuestionFile> get files =>
      QuestionFile.parseList(payload['files']).files;

  /// The options in the order they were generated — not the order any
  /// student saw them in.
  List<String> get options => [
    for (final o in (payload['options'] as List?) ?? const [])
      if (o is Map && o['option'] is String) o['option'] as String,
  ];

  /// The answer key of a multiple-choice question, as option text.
  String? get correctOption => payload['correct'] as String?;

  BankOptionFeedback? feedbackFor(String option) =>
      optionFeedback.firstWhereOrNull((f) => f.option == option);

  /// Whether the grader ever judged a pick differently from the answer key
  /// — the key's own option graded less than correct, or another one
  /// graded correct — or said the key is wrong ([keyDisputedCount], #198):
  /// the one sign of a wrong key when the pick was another wrong option,
  /// which grade and key agree on. A sign the question — or its key — is
  /// off.
  bool get graderDisagreesWithKey {
    final key = correctOption;
    if (key == null) return false;
    if (keyDisputedCount > 0) return true;
    return optionFeedback.any((f) {
      final q = f.quality;
      if (q == null) return false;
      return f.option == key
          ? q != AnswerQuality.correct
          : q == AnswerQuality.correct;
    });
  }

  /// The question as the response the tutor dispatches (#186): a bank
  /// question goes through the same handler as a fresh one. `null` for a
  /// payload no handler takes.
  ChatResponse? toChatResponse() {
    if (isMultipleChoice) {
      // Built directly: `MultipleChoice.fromMap` reads `correct` as a
      // position first, and a stored key is option *text*.
      return MultipleChoice(
        type: payloadType,
        prompt: prompt,
        code: code,
        options: options,
        correct: correctOption,
      );
    }
    try {
      final response = ChatResponseFactory.fromMap(
        Map<String, dynamic>.from(payload),
      );
      return questionTypeFor(response) == null ? null : response;
    } catch (_) {
      return null;
    }
  }

  // ---- Building one from a generation ------------------------------------

  /// The request type a question response answers, or `null` when
  /// [response] is not a question. Taken from what the model *returned*,
  /// not what was asked for: a bank question is served as what it is.
  static ChatRequestType? questionTypeFor(ChatResponse response) =>
      switch (response) {
        MultipleChoice() => ChatRequestType.mcQuestion,
        CompleteCode() => ChatRequestType.completeCodeQuestion,
        ExplainCode() => ChatRequestType.explainCodeQuestion,
        WriteCode() => ChatRequestType.writeCodeQuestion,
        SocraticQuestion() => ChatRequestType.socraticQuestion,
        _ => null,
      };

  /// What the bank stores of [response]: its `toJson` (the META with the
  /// TEXT as `prompt`), plus the answer key of a multiple-choice question.
  static Map<String, dynamic> payloadOf(ChatResponse response) => {
    ...response.toJson(),
    if (response is MultipleChoice && response.correct != null)
      'correct': response.correct,
  };

  /// The dedupe key of a question (#185): a hash of its type, code and
  /// options. The options are sorted, so the same options in another order
  /// are the same question. A question without options (everything but
  /// multiple choice) is its prompt — `print(___)` is the code of many a
  /// different exercise — so there the prompt joins the hash, whitespace
  /// collapsed.
  ///
  /// A code question's data [files] (#357) join it too, sorted by name: the
  /// same program over other data is another question. Without files the
  /// hash is what it was before #357, so the bank's ids stay.
  static String contentHash({
    required String payloadType,
    required String code,
    required List<String> options,
    required String prompt,
    List<QuestionFile> files = const [],
  }) {
    final sorted = options.map((o) => o.trim()).toList()..sort();
    final sortedFiles = [...files]..sort((a, b) => a.name.compareTo(b.name));
    final canonical = jsonEncode({
      'type': payloadType,
      'code': code.trim(),
      'options': sorted,
      if (sorted.isEmpty) 'prompt': prompt.replaceAll(RegExp(r'\s+'), ' '),
      if (sortedFiles.isNotEmpty)
        'files': [for (final f in sortedFiles) f.toJson()],
    });
    return sha256.convert(utf8.encode(canonical)).toString().substring(0, 32);
  }

  static String idFor({required String subgoalId, required String hash}) =>
      '${subgoalId}_$hash';

  /// The [contentHash] of [response], or `null` when it is not a question
  /// — what its doc id ends in, on whichever subgoal it is asked.
  static String? contentHashOf(ChatResponse response) =>
      questionTypeFor(response) == null
      ? null
      : _hashOfPayload(response.type, payloadOf(response));

  static String _hashOfPayload(
    String payloadType,
    Map<String, dynamic> payload,
  ) => contentHash(
    payloadType: payloadType,
    code: (payload['code'] as String?) ?? '',
    options: [
      for (final o in (payload['options'] as List?) ?? const [])
        if (o is Map && o['option'] is String) o['option'] as String,
    ],
    prompt: (payload['prompt'] as String?) ?? '',
    files: QuestionFile.parseList(payload['files']).files,
  );

  // ---- The short ID (#216) -------------------------------------------------
  //
  // What the student sees in the header of an exercise and the teacher types
  // on the Questions page to find that question: the first characters of the
  // content hash, as `#3fa91c`. 16.7 million possibilities — a clash among
  // the questions of a school is rare, and the lookup shows every question
  // that has the ID. The hash is known as soon as the question exists, so a
  // generated question shows its ID before the bank has it, if it ever does.

  /// How many characters of the content hash the short ID shows.
  static const int shortIdLength = 6;

  /// The short ID of the question [id] names: `#` and the first
  /// [shortIdLength] characters of its content hash. [id] is a doc id
  /// ([idFor]) or the content hash alone.
  static String shortIdOf(String id) {
    final hash = id.substring(id.lastIndexOf('_') + 1);
    return '#${hash.length <= shortIdLength ? hash : hash.substring(0, shortIdLength)}';
  }

  /// This question's short ID ([shortIdOf]).
  String get shortId => shortIdOf(id);

  /// What the teacher typed to look a question up, as [matchesIdQuery]
  /// compares it: trimmed, without a leading `#`, in lower case — or `null`
  /// when it cannot name a question: neither a doc id (`<subgoal>_<hash>`)
  /// nor at least [shortIdLength] characters of a hash. A short ID in
  /// capitals, a longer piece of the hash and the whole doc id all do.
  static String? idQueryOf(String raw) {
    var query = raw.trim().toLowerCase();
    if (query.startsWith('#')) query = query.substring(1).trimLeft();
    final hash = query.substring(query.lastIndexOf('_') + 1);
    return _hashPiece.hasMatch(hash) ? query : null;
  }

  static final RegExp _hashPiece = RegExp('^[0-9a-f]{$shortIdLength,32}\$');

  /// Whether [query], as [idQueryOf] made it, names the question [id]: the
  /// whole doc id, or the start of its content hash.
  static bool matchesIdQuery(String id, String query) {
    final lower = id.toLowerCase();
    if (query.contains('_')) return lower == query;
    return lower.substring(lower.lastIndexOf('_') + 1).startsWith(query);
  }

  /// The bank entry for [response], asked on [subgoalId] at [createdAt] —
  /// or `null` when [response] is not a question. Counters start at zero:
  /// the bank stores it, ask and answer counted, only when the first answer
  /// to it is correct (`QuestionBankService.recordFirstAnswer`, #215).
  static BankQuestion? fromResponse(
    ChatResponse response, {
    required String subgoalId,
    required String rootGoalId,
    required List<String> targetLOIds,
    required QuestionDifficulty difficulty,
    required String language,
    required String model,
    required String createdByUid,
    required DateTime createdAt,
  }) {
    final questionType = questionTypeFor(response);
    if (questionType == null) return null;
    final payload = payloadOf(response);
    final hash = _hashOfPayload(response.type, payload);
    return BankQuestion(
      id: idFor(subgoalId: subgoalId, hash: hash),
      subgoalId: subgoalId,
      rootGoalId: rootGoalId,
      targetLOIds: List.unmodifiable(targetLOIds),
      questionType: questionType,
      difficulty: difficulty,
      language: language,
      payload: payload,
      model: model,
      createdAt: createdAt.toUtc(),
      createdByUid: createdByUid,
    );
  }

  // ---- Cosmos --------------------------------------------------------------

  Map<String, dynamic> toMap() => {
    'id': id,
    'type': docType,
    'subgoalId': subgoalId,
    'rootGoalId': rootGoalId,
    'targetLOIds': targetLOIds,
    'questionType': questionType.name,
    'difficulty': difficulty.name,
    'language': language,
    'payload': payload,
    'model': model,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'createdByUid': createdByUid,
    'askedCount': askedCount,
    'answeredCount': answeredCount,
    'correctCount': correctCount,
    if (lastAskedAt != null)
      'lastAskedAt': lastAskedAt!.toUtc().toIso8601String(),
    'optionFeedback': optionFeedback.map((f) => f.toJson()).toList(),
    if (keyDisputedCount > 0) 'keyDisputedCount': keyDisputedCount,
    if (keyDisputedAt != null)
      'keyDisputedAt': keyDisputedAt!.toUtc().toIso8601String(),
    if (questionFlawedCount > 0) 'questionFlawedCount': questionFlawedCount,
    if (questionFlawedAt != null)
      'questionFlawedAt': questionFlawedAt!.toUtc().toIso8601String(),
    'status': status.name,
    if (hiddenBy != null) 'hiddenBy': hiddenBy!.name,
    if (hiddenAt != null) 'hiddenAt': hiddenAt!.toUtc().toIso8601String(),
    if (keptByTeacher) 'keptByTeacher': true,
  };

  /// A doc as `toMap` wrote it, or `null` when it is not one a later reader
  /// can use (no id or subgoal, a question type this build does not know).
  static BankQuestion? tryFromCosmos(Map<String, dynamic> doc) {
    final id = doc['id'];
    final subgoalId = doc['subgoalId'];
    final questionType = ChatRequestType.values.firstWhereOrNull(
      (t) => t.name == doc['questionType'],
    );
    final payload = doc['payload'];
    if (id is! String ||
        subgoalId is! String ||
        questionType == null ||
        payload is! Map) {
      return null;
    }
    DateTime? date(Object? raw) =>
        raw is String ? DateTime.tryParse(raw)?.toUtc() : null;
    int count(Object? raw) => raw is num ? raw.toInt() : 0;
    return BankQuestion(
      id: id,
      subgoalId: subgoalId,
      rootGoalId: (doc['rootGoalId'] as String?) ?? '',
      targetLOIds: [
        for (final lo in (doc['targetLOIds'] as List?) ?? const [])
          if (lo is String) lo,
      ],
      questionType: questionType,
      difficulty:
          QuestionDifficulty.values.firstWhereOrNull(
            (d) => d.name == doc['difficulty'],
          ) ??
          QuestionDifficulty.medium,
      language: (doc['language'] as String?) ?? '',
      payload: Map<String, dynamic>.from(payload),
      model: (doc['model'] as String?) ?? '',
      createdAt: date(doc['createdAt']) ?? DateTime.utc(1970),
      createdByUid: (doc['createdByUid'] as String?) ?? '',
      askedCount: count(doc['askedCount']),
      answeredCount: count(doc['answeredCount']),
      correctCount: count(doc['correctCount']),
      lastAskedAt: date(doc['lastAskedAt']),
      optionFeedback: [
        for (final f in (doc['optionFeedback'] as List?) ?? const [])
          ?BankOptionFeedback.tryFromJson(f),
      ],
      keyDisputedCount: count(doc['keyDisputedCount']),
      keyDisputedAt: date(doc['keyDisputedAt']),
      questionFlawedCount: count(doc['questionFlawedCount']),
      questionFlawedAt: date(doc['questionFlawedAt']),
      status: doc['status'] == BankQuestionStatus.hidden.name
          ? BankQuestionStatus.hidden
          : BankQuestionStatus.active,
      hiddenBy: BankHiddenBy.values.firstWhereOrNull(
        (b) => b.name == doc['hiddenBy'],
      ),
      hiddenAt: date(doc['hiddenAt']),
      keptByTeacher: doc['keptByTeacher'] == true,
    );
  }
}
