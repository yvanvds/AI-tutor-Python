import 'package:ai_tutor_python/core/chat_request_type.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goal_selection_notifier.dart';
import 'package:ai_tutor_python/services/goal/learning_objective.dart';
import 'package:ai_tutor_python/services/instructions/instruction.dart';

/// Hard-coded envelope contract appended to every system prompt. Tells the
/// model to wrap student-facing markdown in `<TEXT>...</TEXT>` and the rest
/// of the structured payload (type + any code/options/quality/...) as JSON in
/// `<META>...</META>`. This lives outside teacher-editable instructions so
/// the transport contract can never be accidentally broken.
const String envelopeContract = '''
RESPONSE FORMAT — STRICT.
Every response must be wrapped in two sections, in this order:

<TEXT>
The student-facing markdown text (what would normally go in the "prompt" field). This is what the student reads. Do not put JSON or fenced code blocks containing JSON here. Plain markdown only.
</TEXT>
<META>
{"type":"<one of the response types>", ...all other structured fields except "prompt"}
</META>

Rules:
- Do not put any other content outside these two sections.
- Do not include the "prompt" field inside META — its value is the TEXT section.
- For status_summary the TEXT section may be the report itself; the rest of the stats stay in META.
- For multiple_choice keep "options" inside META.
- If the response would be of type "error", put the error message in TEXT and {"type":"error"} in META.
''';

/// The language a code stands for, spelled out for the model. Mirrors the
/// mapping in `grading/grade_justification.dart` (#99) so the tutor and the
/// grade justification never disagree about what `nl` means.
String _languageName(String languageCode) {
  switch (languageCode) {
    case 'nl':
      return 'Dutch (Nederlands)';
    default:
      return 'English';
  }
}

/// The output-language directive appended to every system prompt (#117).
///
/// The student picks a language in Options; until now that switched only the
/// interface, because the tutor's language was implicit in the
/// teacher-authored instruction bodies — which happen to be written in Dutch.
/// So this directive has to *override* the language those bodies are written
/// in, and it is appended last, after them, saying so in as many words.
///
/// It is scoped to student-facing prose only: META's JSON keys and enum
/// values, learning-objective ids and code are the machine half of the
/// contract (see `docs/LLM_CONTRACT.md`) and translating them would break
/// parsing and belief updates.
String languageDirective(String languageCode) {
  final language = _languageName(languageCode);
  return '''
OUTPUT LANGUAGE — STRICT. This overrides the language of every instruction above.
Write all student-facing text in $language: the entire TEXT section and every student-facing string inside META (questions, multiple-choice options, hints, feedback, explanations, status reports). The instructions above may themselves be written in another language; that is not a licence to answer in it.
Never translate the machine parts: META's JSON keys and enum values (including "type"), learning-objective ids, and the code, identifiers and API names in any snippet you show the student.
''';
}

/// How the grader of a multiple-choice pick treats the question's answer key
/// (#197, LLM_CONTRACT "The answer key"), appended to every `mcqAnswer`
/// system prompt after the teacher-authored bodies.
///
/// It lives outside the teacher-editable instructions, like
/// [envelopeContract], because the question bank depends on it: the bank
/// stops serving a question once a grade contradicts its key
/// (`graderDisagreesWithKey`, CONDUCTOR_POLICY §2.7), and a grader told to
/// follow the key would never contradict a wrong one. So the key is the
/// intended answer, but the grade stays the grader's own judgement.
///
/// A grade that differs from the key shows a wrong key only when the pick
/// is the key or the option that is actually right. So the grader also
/// says outright when it finds the key wrong — META `keyDisputed` (#198) —
/// whatever the pick; the bank counts that as a contradiction too.
const String answerKeyDirective = '''
ANSWER KEY — STRICT. This is part of the app's contract and holds whatever the instructions above say.
The request may carry `correct_option`: the option the question's author marked as the right one when the question was written, as the text of that option. It comes only with a pick the student has made; the student has not seen it.
- Take it as the intended answer: a pick equal to `correct_option` is what the question meant to be right, any other pick is not.
- Check it before you grade by it. If the key is wrong — the code does not do what the key says, the key does not answer the question, or another option is at least as right — grade the pick by what is actually right, not by the key.
- Your `overallQuality` is your own judgement of the pick: never adjust it to agree with the key.
- When you find the key wrong, add `"keyDisputed": true` to META, whichever option was picked — also when the pick is wrong by the key and by you alike, so that your grade alone does not show it. Leave `keyDisputed` out when the key is right. A grade that differs from the key, or `keyDisputed`, makes the app flag the question for the teacher; that is how a wrong key gets fixed.
- The key is for your judgement, not for the student. Never mention `correct_option`, `keyDisputed`, an answer key or the author's intended answer — not even that the key is wrong.
- Without `correct_option` in the request, grade the answer on its own merits, without `keyDisputed`.
$wrongPickDirective''';

/// What the feedback on a multiple-choice pick that is not correct says
/// (#305, LLM_CONTRACT "The answer key"), part of [answerKeyDirective].
///
/// The question is closed once picked, and a student never gets the same
/// question again (CONDUCTOR_POLICY "New to the student"): a nudge leads
/// nowhere. So the feedback says which option is right and why. By its
/// content, never its letter: the options are shuffled per student, and a
/// bank question shows the stored text to the next student who picks the
/// same option (`optionFeedback`), under other letters. Code exercises,
/// hints and follow-ups on code keep their nudge; this is only about a pick.
const String wrongPickDirective = '''
WRONG PICK — STRICT. This is part of the app's contract and holds whatever the instructions above say, also without `correct_option`.
The question is closed once the student has picked, and they never get it again: when the pick is not right, the feedback is their one chance to learn the answer.
- First say briefly why the picked option is not right: the misconception behind it.
- Then say which option is right and why, in a few sentences. Name that option by its content (the value, the line of code, the statement), never by its letter or position: the letters are shuffled for each student.
- "Right" is what you find right. When you find the key wrong, explain what is actually right, without mentioning a key.
- A `followUp`, if you add one, must not ask for the answer the feedback just gave; build on it instead.
- When the pick is right, none of this applies: give the feedback as the instructions above say.
''';

/// What a `followUp` in a grade may ask (#372, LLM_CONTRACT "The follow-up
/// directive"), appended after the teacher-authored bodies of every
/// grading call whose reply can carry one: [followUpGradingTypes].
///
/// A follow-up after a right answer could only cost: its signals are
/// capped at weak (CONDUCTOR_POLICY §6.2), so a right answer to it adds
/// almost nothing and a wrong one lowers the belief. The app presents none
/// after a `correct` grade (§6.3), whatever the grader emits; this tells
/// the grader so, and keeps it from grading lower to make room for one.
/// The follow-ups that did come mostly asked the student to work out one
/// more call, or to repeat what the feedback had just said — the rule
/// [wrongPickDirective] already gave a wrong pick (#305), now for every
/// grader. It lives in code, like [answerKeyDirective]: it goes with the
/// app's own rule, and has to hold whatever the teacher's grader docs say
/// — they name "correct but shallow" as a reason for a follow-up.
const String followUpDirective = '''
FOLLOW-UP — STRICT. This is part of the app's contract and holds whatever the instructions above say.
A `followUp` in META is optional, and most graded answers have none.
- Grade first: `overallQuality` is your own judgement of the answer. Never lower it to make room for a follow-up.
- After a right answer (`overallQuality` is `correct`), add no `followUp`: the app does not ask one then.
- A `followUp` never asks for what your feedback just said — the right answer, the fix or the missing piece it named — and never only asks to repeat or apply it.
- A `followUp` never only asks to work out one more call or expression, such as what `f(3, 20)` returns or which values `range(5, 30, 5)` gives.
- A `followUp` asks the student to take the next step themselves: a step their answer still lacks that your feedback did not give away, or one that builds on what the feedback explained. When there is no such step, add no `followUp`.
''';

/// The grading calls [followUpDirective] is appended to: every one whose
/// reply can carry a `followUp` — the code handed in (a program to write or
/// code to complete), a multiple-choice pick, an `explain_code` or socratic
/// answer, and the answer to a follow-up itself (a chain, §6.4).
const Set<ChatRequestType> followUpGradingTypes = {
  ChatRequestType.submitCode,
  ChatRequestType.mcqAnswer,
  ChatRequestType.explainAnswer,
  ChatRequestType.socraticFeedback,
  ChatRequestType.followUpAnswer,
};

/// What the feedback on a right answer says (#373, LLM_CONTRACT "Feedback
/// on a right answer"), appended after [followUpDirective] in every grading
/// call of an answer the student wrote themselves:
/// [rightAnswerFeedbackTypes].
///
/// In a teacher test session on 2026-12-08, 24 of 98 right answers got a
/// "small remark" — mostly on indentation that works, or on wording — twice
/// one that asked for what the answer already said, and once an extra
/// question to think about. A right answer followed by a "but" reads as not
/// quite right. The teacher's grader docs asked for it ("still explain why
/// it works", "why-correct / what's-missing" with no exception when nothing
/// is missing, and a `suggestion` in the `submitCode` META, which the app
/// never showed). Feedback on an answer that is not right does not change:
/// there the remarks are the feedback. It lives in code, like
/// [followUpDirective], so it holds whatever those docs say.
const String rightAnswerFeedbackDirective = '''
FEEDBACK ON A RIGHT ANSWER — STRICT. This is part of the app's contract and holds whatever the instructions above say.
When the answer is right (`overallQuality` is `correct`), the feedback says briefly what is good and why it works, and stops there. A right answer followed by a "but" reads as not quite right.
- No remarks on indentation, layout, names, spelling or wording, and nothing the question did not ask.
- No tip, next step or improvement, and no extra question to think about: a right answer needs none.
- Mention something only if it is a real error that is still in the answer.
- Before you say that something is missing, check that the answer does not already say it.
- When the answer is not right, none of this applies: there the remarks are the feedback.
''';

/// The grading calls [rightAnswerFeedbackDirective] is appended to: the code
/// handed in (a program to write or code to complete), an `explain_code` or
/// socratic answer, and the answer to a follow-up. Not a multiple-choice
/// pick: the student wrote nothing there to remark on, and its feedback on
/// a right pick confirms it and states the key idea (#305 left it as is).
const Set<ChatRequestType> rightAnswerFeedbackTypes = {
  ChatRequestType.submitCode,
  ChatRequestType.explainAnswer,
  ChatRequestType.socraticFeedback,
  ChatRequestType.followUpAnswer,
};

/// When the grader says the question itself is at fault (#374, LLM_CONTRACT
/// "A flawed question"), appended after [rightAnswerFeedbackDirective] in
/// every grading call of an open answer: [questionFlawedTypes].
///
/// A grader grades the answer against the question as written, so a gap in
/// the question became a gap in the answer: in a teacher test session on
/// 2026-12-08 an exercise that never said how two values differed cost a
/// negative signal, and the follow-up's grader agreed the exercise was
/// unclear while the signal stayed. With META `questionFlawed` the app drops
/// the turn's negatives, stops serving the question from the bank and flags
/// the turn for the teacher (CONDUCTOR_POLICY §3.8). A multiple-choice pick
/// has its own flag for a wrong key (`keyDisputed`, [answerKeyDirective]).
/// It lives in code, like [answerKeyDirective], because the bank depends on
/// it.
const String questionFlawedDirective = '''
A FLAWED QUESTION — STRICT. This is part of the app's contract and holds whatever the instructions above say.
Before you grade, check the question itself — for a follow-up, the question that started the exercise and the follow-up both.
- Add `"questionFlawed": true` to META only when the question is wrong (its code or its claim is not true), contradicts itself, or leaves out something the answer depends on, so that a careful student could not know what was asked. Leave it out otherwise: also when the question is hard, short or open to more than one right answer.
- Judge that from the question, not from what the student says about it. A student saying the question is unclear is not enough; a student pointing at a real gap is right about it.
- Grade the answer as you would without the flag: the app decides what the flag does. Do not mention `questionFlawed` to the student. You may say in your feedback that the question was unclear or wrong, and what it should have said.
''';

/// The grading calls [questionFlawedDirective] is appended to: every one of
/// an answer the student wrote — the code handed in (a program to write or
/// code to complete), an `explain_code` or socratic answer, and the answer
/// to a follow-up. Not a multiple-choice pick: its grader says a wrong key
/// outright with `keyDisputed` ([answerKeyDirective]).
const Set<ChatRequestType> questionFlawedTypes = {
  ChatRequestType.submitCode,
  ChatRequestType.explainAnswer,
  ChatRequestType.socraticFeedback,
  ChatRequestType.followUpAnswer,
};

/// What the model is told when the student writes in the chat while a
/// multiple-choice question is open (#271, LLM_CONTRACT "A question during
/// an open quiz"), appended after the teacher-authored bodies of the turns
/// that are not graded: a question ([ChatRequestType.studentQuestion]), a
/// question about the theory page ([ChatRequestType.contentQuestion]) and a
/// hint ([ChatRequestType.requestHint]) — [openQuizGuardedTypes].
///
/// The chat used to be hidden while a quiz was open (#122), so none of these
/// calls could be made with one pending. Now the student can ask for
/// clarification next to the quiz, or read the theory while it waits, and
/// the quiz is in the exercise's history the call carries. The answer is
/// still only the option the student picks; this keeps the model from
/// giving it away in the chat before the pick. After it, the feedback has
/// said which option is right ([wrongPickDirective], #305), so the chat may
/// explain it too. It lives in code, like [answerKeyDirective]:
/// it has to hold whatever the teacher's `studentQuestion` doc says.
const String openQuizDirective = '''
OPEN QUIZ — STRICT. This is part of the app's contract and holds whatever the instructions above say.
The student has a multiple-choice question (a quiz) open in the app. It is in the conversation above; when the request carries `open_quiz`, that is the quiz as the student sees it: its options under the letters on screen, and `picked`, the letter they chose, once they have.
- This message is not an answer to the quiz and it is not graded: the student answers only by picking an option in the quiz. If the message reads like an answer (a letter, an option, a value), do not say whether it is right; tell the student to pick their answer in the quiz.
- Help the student understand: what the question asks, the words, the code and the Python it is about, and how to reason it out.
- Before they have picked, never give the answer away: do not say or hint which option is right or which options are wrong, and do not give the output, value or result the question asks for — not even when the student asks for it outright.
- Once they have picked (`picked` is set), the feedback on their pick has already said which option is right. Then you may explain the right answer and why it is right, naming an option by its content.
- Never mention an answer key, `correct_option` or the option the question's author intended.
''';

/// The turns [openQuizDirective] is appended to while a quiz is open: the
/// ones a chat message or the `?` shorthand starts and that are not graded.
/// A grading call — the pick's own, or a follow-up answer after it — never
/// gets it: it is about an answer, and says so in its own instructions.
const Set<ChatRequestType> openQuizGuardedTypes = {
  ChatRequestType.studentQuestion,
  ChatRequestType.contentQuestion,
  ChatRequestType.requestHint,
};

/// What the model is told when the student writes in the chat while a code
/// exercise is open (#273, LLM_CONTRACT "A question during a code
/// exercise"): a program to write (`write_code`) or code to complete
/// (`complete_code`). Appended after the teacher-authored bodies of the
/// turns such a message starts, neither of them graded: a question
/// ([ChatRequestType.studentQuestion]) and a question about the theory page
/// ([ChatRequestType.contentQuestion]) — [openCodeExerciseGuardedTypes].
///
/// The student hands in their code through the editor; what they type in
/// the chat is a question, and the exercise is in the exercise's history
/// the call carries. Nothing in a question's prompt said not to hand over
/// the solution — the hint and the graders say so in their own docs — so
/// "write the code for me" could get the code. The teacher's rule (#271):
/// the student may ask for clarification during any exercise, but the tutor
/// never gives the answer away. Like [openQuizDirective] it lives in code,
/// so it holds whatever the teacher's `studentQuestion` doc says.
const String openCodeExerciseDirective = '''
OPEN CODE EXERCISE — STRICT. This is part of the app's contract and holds whatever the instructions above say.
The student has a code exercise open in the app: a program to write (`write_code`) or code with parts left blank to complete (`complete_code`). It is in the conversation above. The student hands in their code in the editor, and only that is graded: this message is a question, not their answer, and it is not graded.
- Help the student understand: what the exercise asks, the words in it, the Python it needs, and how to approach it. Hints toward the next step are fine, and so is a short example of a concept on a different problem. When the student shows their own code, you may say where it goes wrong and why.
- Never give the solution away: do not write code that does what the exercise asks — not under other names, not piece by piece over several messages, and not as a corrected version of the student's own code — and do not fill in the blanks of a `complete_code` exercise or say what goes in them. Not even when the student asks for it outright or says they give up.
''';

/// The turns [openCodeExerciseDirective] is appended to while a code
/// exercise is open: the ones a chat message starts and that are not
/// graded. A grading call — the code handed in, or a follow-up answer after
/// it — never gets it: it is about an answer, and says so in its own
/// instructions. Neither does the `?` hint, whose own doc says not to
/// reveal the solution; and an `explain_code` or socratic exercise is
/// answered in the chat, so a message there goes to its grader.
const Set<ChatRequestType> openCodeExerciseGuardedTypes = {
  ChatRequestType.studentQuestion,
  ChatRequestType.contentQuestion,
};

/// What the model is told when the student asks about the theory page
/// while a question they answer in the chat waits for that answer (#324,
/// LLM_CONTRACT "A page question while an open question waits"): an
/// `explain_code` or socratic exercise, or a follow-up the grader asked.
/// Appended after the teacher-authored body of the one turn such a message
/// starts, a question about the page ([ChatRequestType.contentQuestion]) —
/// [openChatQuestionGuardedTypes].
///
/// The chat next to the theory is the same chat the open question is in,
/// so a student who read up and then types their answer there means it as
/// the answer. It goes out as a question about the page (#132) and is not
/// graded; the chat says so under the reply, with a way back to the
/// question. The open question is in the exercise's history the call
/// carries, and the page may well hold its answer: like
/// [openQuizDirective] and [openCodeExerciseDirective], this keeps the
/// model from giving it away or grading it here.
const String openChatQuestionDirective = '''
OPEN QUESTION — STRICT. This is part of the app's contract and holds whatever the instructions above say.
The student has a question open in the app that they answer by typing in the chat: a question about code (`explain_code`), a question to think about (`socratic_question`) or a follow-up question. It is the last question in the conversation above. They are reading the theory page now, and what they type here is a question about the page: it is not their answer to that open question, and it is not graded. They answer it at the question itself.
- Answer the question about the page as the instructions above say. Explaining what the page says is fine, and so is a short example on a different problem.
- Never give the open question's answer away: do not answer it, do not work out what its code does or prints, and do not say what a right answer to it contains — not even when the student asks for it outright.
- If the message reads like an answer to the open question, do not say whether it is right or wrong and do not correct or complete it. Tell the student that it did not count as their answer and that they answer at the question itself.
''';

/// The turns [openChatQuestionDirective] is appended to while a question
/// the student answers in the chat waits: only a question about the theory
/// page. Next to the question itself a message is that answer and goes to
/// its grader, which never gets it; and the `?` hint's own doc says not to
/// reveal the answer.
const Set<ChatRequestType> openChatQuestionGuardedTypes = {
  ChatRequestType.contentQuestion,
};

/// What the model is told on a `contentQuestion` turn (#132) until the
/// teacher authors an instruction doc with that id — the seed text, and the
/// one request type that ships with a default. The other types have always
/// had a teacher-authored doc; this one is new, and a question about the
/// page must land as a plain `answer` from the first launch, not as an
/// exercise or a grade because the model was told nothing.
///
/// Rendered through the same tag replacement as a teacher doc, so
/// `{goal}`, `{subgoal}` and `{teachingTips}` name the page's subgoal.
const String defaultContentQuestionInstruction = '''
### CONTENT QUESTION

The student is reading the lesson page given in `content` (its title in `content_title`) and asks a question about it. The page belongs to the subgoal "{subgoal}" of the goal "{goal}".
Answer from the page, quoting it where that helps. If the page does not answer the question, say so and answer briefly anyway.
Do not start an exercise, do not grade, do not ask a follow-up question.

### TEXT section

The answer, in markdown. Keep it short.

### META section (JSON)

{"type": "answer"}
''';

/// Type-specific instruction bodies that ship with the app, keyed by the
/// instruction doc id a teacher would author to replace them. Only consulted
/// when no doc with that id exists.
const Map<String, String> builtInInstructions = {
  'contentQuestion': defaultContentQuestionInstruction,
};

class InstructionGenerator {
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
  }) async {
    // A subgoal the student picked back up (#280) is what they work on:
    // both sections describe it and its root, not the goal in progress
    // the selection keeps for "Verder" — also for a student who has none
    // left.
    final chosen = goalSelection.isSelfChosen;
    final selectedRoot = chosen
        ? goalSelection.preferredRoot
        : goalSelection.selectedRoot;
    final selectedChild = chosen
        ? goalSelection.preferredChild
        : goalSelection.selectedChild;
    if (selectedRoot == null || selectedChild == null) return '';

    final instructions = cachedInstructions.isNotEmpty
        ? cachedInstructions
        : await fetchInstructions();

    final typeString = _chatRequestTypeToString(type);

    String alwaysInclude = '';
    String typeSpecific = '';
    // A content question about a page of an earlier goal (#272): `{goal}`
    // is that page's goal, the one its `{subgoal}` belongs to.
    final root = goalOverride ?? goalSelection.preferredRoot ?? selectedRoot;
    final alwaysIncludeRoot = goalOverride ?? selectedRoot;
    // A warm-up review question (#102) is about an older subgoal of the same
    // root: `{subgoal}` and `{teachingTips}` then describe that one, so the
    // model writes and grades the question in its proper context.
    final subgoal =
        subgoalOverride ?? goalSelection.preferredChild ?? selectedChild;
    final alwaysIncludeSubgoal = subgoalOverride ?? selectedChild;
    for (final instruction in instructions) {
      if (instruction.id == typeString) {
        for (final content in instruction.sections.entries) {
          final processed = _replaceTags(
            content.value,
            root,
            subgoal,
            targetLOs: targetLOs,
            goalScopeLOs: goalScopeLOs,
          );
          typeSpecific += '$processed\n';
        }
      } else if (instruction.id == 'alwaysInclude') {
        for (final content in instruction.sections.entries) {
          final processed = _replaceTags(
            content.value,
            alwaysIncludeRoot,
            alwaysIncludeSubgoal,
            targetLOs: targetLOs,
            goalScopeLOs: goalScopeLOs,
          );
          alwaysInclude += '$processed\n';
        }
      }
    }

    // A type the teacher has not written a doc for yet falls back to the
    // body that ships with the app, if there is one (#132).
    final builtIn = builtInInstructions[typeString];
    if (typeSpecific.isEmpty && builtIn != null) {
      final processed = _replaceTags(
        builtIn,
        root,
        subgoal,
        targetLOs: targetLOs,
        goalScopeLOs: goalScopeLOs,
      );
      typeSpecific = '$processed\n';
    }

    // The grader of a multiple-choice pick is told how to treat the answer
    // key (#197) whatever the teacher's `mcqAnswer` doc says.
    final answerKey = type == ChatRequestType.mcqAnswer
        ? '\n$answerKeyDirective'
        : '';

    // Every grader that can ask a follow-up is told what it may ask, and
    // that a right answer gets none (#372).
    final followUp = followUpGradingTypes.contains(type)
        ? '\n$followUpDirective'
        : '';

    // Every grader of an answer the student wrote is told that a right one
    // gets no remarks on style or wording, and none about what it already
    // says (#373).
    final rightAnswer = rightAnswerFeedbackTypes.contains(type)
        ? '\n$rightAnswerFeedbackDirective'
        : '';

    // And when the question itself is at fault, to say so (#374).
    final flawed = questionFlawedTypes.contains(type)
        ? '\n$questionFlawedDirective'
        : '';

    // A question, a page question or a hint while a quiz is open is told
    // not to give the quiz's answer away (#271).
    final openQuiz = quizOpen && openQuizGuardedTypes.contains(type)
        ? '\n$openQuizDirective'
        : '';

    // So is a question, or a page question, while a code exercise is open:
    // not to hand over its solution (#273).
    final openCode =
        codeExerciseOpen && openCodeExerciseGuardedTypes.contains(type)
        ? '\n$openCodeExerciseDirective'
        : '';

    // And a page question while a question answered in the chat waits:
    // not to give that answer away, nor grade it there (#324).
    final openChat =
        chatQuestionOpen && openChatQuestionGuardedTypes.contains(type)
        ? '\n$openChatQuestionDirective'
        : '';

    // The language directive goes last, after the teacher-authored bodies it
    // has to override (#117).
    return '$envelopeContract\n$alwaysInclude$typeSpecific$answerKey$followUp'
        '$rightAnswer$flawed$openQuiz$openCode$openChat\n'
        '${languageDirective(languageCode)}';
  }

  String _chatRequestTypeToString(ChatRequestType type) =>
      type.toString().split('.').last;

  String _replaceTags(
    String input,
    Goal goal,
    Goal subGoal, {
    required List<LearningObjective> targetLOs,
    required List<({String subgoalId, LearningObjective lo})> goalScopeLOs,
  }) {
    String output = input;
    final teachingTips = subGoal.teachingTips.join('\n');
    final replacements = {
      'goal': goal.title,
      'subgoal': subGoal.title,
      // `{teachingTips}` is the canonical name; `{suggestions}` is kept as
      // an alias for any teacher-authored instruction docs that haven't been
      // updated yet.
      'teachingTips': teachingTips,
      'suggestions': teachingTips,
      'targetLOs': _renderTargetLOs(targetLOs),
      'goalScopeLOs': _renderGoalScopeLOs(goalScopeLOs),
      // `{known concepts}` no longer expands to a real list — the LO model
      // replaces concept-scope fencing. Stale instruction docs that still
      // reference it resolve to an empty string.
      'known concepts': '',
    };
    for (final entry in replacements.entries) {
      final pattern = RegExp(
        r'\{\s*' + entry.key + r'\s*\}',
        caseSensitive: false,
      );
      output = output.replaceAll(pattern, entry.value);
    }
    return output;
  }

  String _renderTargetLOs(List<LearningObjective> los) {
    if (los.isEmpty) return '';
    return los
        .map((lo) => '- (${lo.kind.name}) ${lo.id}: ${lo.statement}')
        .join('\n');
  }

  String _renderGoalScopeLOs(
    List<({String subgoalId, LearningObjective lo})> entries,
  ) {
    if (entries.isEmpty) return '';
    return entries
        .map(
          (e) =>
              '- [${e.subgoalId}] (${e.lo.kind.name}) ${e.lo.id}: ${e.lo.statement}',
        )
        .join('\n');
  }
}
