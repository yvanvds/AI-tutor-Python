# LLM contract

Part 3 of the conductor redesign. Defines what the grader LLM emits per
answer, and what the question-generator LLM is told about the question
it's being asked to produce. Together these form the data interface
between the conductor and the LLM.

This document does **not** cover:

- The curriculum data model — part 1.
- The student model — part 2.
- The conductor's decision policy (when to ask which question type at
  which difficulty, how to weight evidence into Beta updates, mastery
  decisions) — part 4.
- The exact wording of the prompts. The contract here is the data
  shape; prompt wording is teacher-authored and lives in the
  `instructions` container.

## Goals this contract serves

The LLM is the only source of grading judgment in the system. For the
student model to be updated meaningfully:

1. **Per-LO evidence** — the LLM must tell us *which LOs the answer
   reflected on, and how*. A single quality enum per question is too
   lossy.
2. **Calibrated strength** — the LLM must tell us *how clearly* the
   evidence cuts, so the conductor can weight strong signals more than
   borderline ones.
3. **Validatable** — the contract must be machine-checkable so we can
   reject bad outputs without having to argue with prose.

Part 3 nails the data shape. Part 4 decides how the conductor consumes
it (evidence weights, when to ask follow-ups, etc.).

## What we send to the LLM

Two distinct calls: question generation and answer grading. A third,
lighter one — a question about the theory page on screen — sends no LOs
and grades nothing (see "Content question").

### Question generation

The conductor decides it wants to probe specific LO(s) at a given
difficulty using a given question type. The LLM produces the question.

Inputs:

- `goal` — current root goal (title, description).
- `subgoal` — current subgoal (title, description).
- `teachingTips` — the renamed `suggestions` field from the subgoal.
- `targetLOs` — list of LOs the conductor wants probed:
  `[{id, statement, kind}, ...]`.
- `difficulty` — `easy | medium | hard`. The student's calibrated
  difficulty.
- `questionType` — `mcQuestion | writeCode | completeCode | explainCode
  | socraticQuestion | guidingQuestion`. Picked by policy.
- `recentQuestions` (`recent_questions` in the request, #184) — the last
  12 questions asked this session, oldest first, one line each:
  `type | loId | code | prompt` (#244, `RecentQuestions`). `code` is the
  shape of the code shown with the question: on one line (its lines
  joined with `; `), every string literal as `"…"`, comments left out,
  cut at 200 characters; `-` when the question has no code. `prompt` is
  the question's text on one line, cut at 100 characters — 160 when there
  is no code (`write_code`, a socratic question). `loId` is `-` when the
  question had no target LO. Omitted before the first question.
  Generation carries no conversation history (see "Conversation
  history"), so this block is what the model knows about what it asked
  before; the teacher-authored question instructions point at it for "do
  not repeat yourself" and say what counts as a repeat: the same exercise
  with other names, texts or numbers is one (section "05 Variety" of each
  question doc, its text in `instructions-export.md`, #244). Since #399
  that section also asks for another aspect of the LO when the latest
  lines on it test the same one, also in other code. Kept by the app,
  dropped on sign-out.

  Through 2.8.0 a line was `type | loId | core`: the prompt followed by the
  code, cut at 160 characters together. A prompt is mostly the story
  around the exercise and usually filled those 160 on its own, so the
  model saw a new story and none of the code, and the same exercise with
  other names passed for a new one (#244). The code now comes first,
  without the texts a new story changes, and the prompt has its own cap.

Outputs: same envelope as today, the META payload matches the existing
per-question-type schema (MCQ options, code snippet, prompt text, etc.).
No structural change on this side — only the inputs gain `targetLOs`
and the question-type prompt is told to focus on those LOs.

A multiple-choice META's `correct` (the positional letter, `"A"` = the
first option) is read since #185: `MultipleChoice.correct` resolves it to
the option's *text* — the options are shuffled before the student sees
them — and the question bank stores it as the answer key. The grading call
of a pick carries it as `correct_option` (#197, see "The answer key"); the
question on the exercise's history does not. A letter past the last
option, or a value that is neither a letter nor an option's text, is no
key.

The options must look different in a tile (#254). The app compares them
as a tile shows them — whitespace at the end of a line and empty lines at
the end do not show — once the key is resolved and before the options are
shuffled. Options that look the same are merged into the first of them,
and the key stays on its option. When the key looks the same as a
distractor, or merging leaves fewer than three options, the question is
not asked: the parser returns an `ErrorResponse` (`optionsLookAlike`) and
the one retry asks again, as for a `complete_code` without a blank (#78).
A question that came with two options that look different is taken as it
is. An option may be a sentence with code between backticks; the tile then
draws it in the app font with the code as inline code. An option without
backticks is drawn monospace, as output or code.

A question served from the bank (#186, conductor policy 2.7) makes no
generation call at all. A multiple-choice pick on one is graded by its key
on the student's machine; the one `mcqAnswer` call it can still cost — for
the feedback text of an option no student picked before — is a grading
call like any other, on the exercise's own exchange (the bank question is
its first entry) and told the key like any other (#197), and its
`overallQuality` is compared with the key: if the two disagree — or the
grader says the key is wrong (`keyDisputed`, #198) — its grade stands and
the bank stops serving the question.

The conductor may request a question that probes a single LO or
multiple LOs. The LLM should weight the question to those LOs but is
not forbidden from incidentally probing others.

### Answer grading

The student has answered. The LLM judges what the answer reveals.

Inputs:

- `goal`, `subgoal`, `teachingTips` — same as generation.
- `targetLOs` — the LOs the question was meant to probe (the same list
  passed to generation; carried through so the grader knows the
  intent). Each entry also carries `subgoalId`: the subgoal the target
  LO belongs to — the current subgoal on an ordinary probe, an *older*
  subgoal of the root on a warm-up review question (conductor policy
  1.5, #102). Signals on the target go under that id.
- `goalScopeLOs` — every LO from every subgoal in the **current root
  goal**, including earlier subgoals. `[{subgoalId, loId, statement,
  kind}, ...]`. The grader may emit signals against any of these,
  not just `targetLOs`.
- `question` — the prompt the student received plus any code/options.
- `studentAnswer` — what the student typed or selected.
- `correctOption` (`correct_option`, #197) — multiple choice only, and only
  on the grading call of a pick: the answer key as option text. See "The
  answer key".
- `difficulty` — what difficulty the question was set at.
- `writtenFiles` (`written_files`, #357) — `submit_code` only, and only
  when there are any: the files the student's runs left in the folder of
  the exercise. See "Data files with a code exercise".

Note: `goalScopeLOs` does not include LOs from earlier root goals.
Forgetting from earlier roots is handled by belief decay (part 2), not
by per-question signals. Keeps prompt token cost bounded. The one
exception is a recheck of an earlier root's LO (below): that one subgoal
joins the list.

**Warm-up review questions (conductor policy 1.5, #102).** Once per
session the conductor may ask one review question on an LO of an
*older* subgoal of the current root. For both generation and grading of
that question, `subgoal` and `teachingTips` describe *that* older
subgoal, not the one the student is working on, and `targetLOs` name its
LO with its `subgoalId`. Nothing else in the contract changes: the
grader emits the same shape, `goalScopeLOs` is the same root-wide list,
and the scope check (below) accepts the signal because the older subgoal
is in scope. A recheck (conductor policy 2.6, #187) works the same way.

**A recheck of an earlier root goal (conductor policy 2.6, #275).** Since
formula 1.1 a recheck can ask about an LO of an *earlier root goal*: an
open core LO, a stuck LO or a thin stamp. The question takes that context
along, as an extension of the older-subgoal case above, not a new
mechanism: `goal` names that earlier root, `subgoal` and `teachingTips`
its subgoal, `targetLOs` the LO with its `subgoalId`, and that one
subgoal's LOs are added to `goalScopeLOs` — not the rest of the earlier
root. The scope check accepts the signal on the asked LO, which counts as
a direct question, as for an earlier subgoal. A signal on any other LO
of that root still falls outside the active root and is dropped
(`outsideActiveRoot`), and a transfer nomination there earns nothing.

### The answer key (#197)

The `mcQuestion` instructions make the model commit to an intended answer
(`correct`, "for the grader's downstream call"). That call now gets it: an
`mcqAnswer` request for a pick carries `correct_option`, the key as the
text of an option (the options are shuffled, so a letter would mean
nothing), for a fresh question and a bank one alike — the bank's
feedback-fetch call (conductor policy 2.7) is the same call.

**How the grader treats it** — `answerKeyDirective` in
`lib/services/tutor/instruction_generator.dart`, appended by
`InstructionGenerator` to every `mcqAnswer` system prompt after the
teacher-authored bodies and before the output-language directive:

- the key is the intended answer: the pick equal to it is what the question
  meant to be right, any other pick is not;
- but the grader checks it, and when the key is wrong (the code does not do
  what it says, it does not answer the question, another option is at least
  as right) it grades the pick by what is actually right;
- `overallQuality` stays the grader's own judgement, never adjusted to agree
  with the key. A grade that differs from the key is one flag: the app
  compares the two;
- a grader that finds the key wrong also says so outright, whatever the
  pick: `"keyDisputed": true` in META (#198, see "A disputed key" below),
  the other flag;
- the key is not for the student: no mention of it, of `correct_option` or
  of `keyDisputed` — not even that the key is wrong;
- on a pick that is not right, the feedback says why it is not, then which
  option is right and why, in a few sentences (#305, `wrongPickDirective`,
  part of the directive and also without a key). The question is closed
  once picked and never asked of that student again, so a nudge leads
  nowhere. The right option is named by its content, never by its letter:
  the options are shuffled per student, and a bank question's stored text
  reaches the next student under other letters. "Right" is what the grader
  finds right — with a wrong key, what is actually right, still without a
  word about a key. A `followUp` does not ask for the answer the feedback
  just gave — since #372 a rule for every grader (see "The follow-up
  directive"). A right pick's feedback is unchanged, and so are code
  exercises, hints and follow-ups on code: there a nudge still holds.

The directive lives in code, like the envelope contract, not in the
teacher-editable `mcqAnswer` doc: the question bank depends on it. It
stops serving a question once a grade contradicts its key
(`graderDisagreesWithKey`), and a grader told to follow the key would
never contradict a wrong one — a wrong key would be served to every student
from then on.

**Only the grading call of a pick.** The key never reaches the model
before the student has committed to an option. It is not on the exercise's
history (`MultipleChoice.toJson` leaves it out), which every call on the
exercise reads; and text typed in the chat never reaches the grader of a
quiz at all — it is a question (#271, see "A question during an open
quiz"), and `TutorService._keyForPick` still gives the key only to the
pick itself. After the pick the grading input stays
on the exercise's history like any other turn. Nothing the app draws shows
the key: the quiz knows the options, the pick and the verdict, not the key
(`ActiveMcq`).

**Considered and left.** Grading a fresh question locally from its key, as
a bank question is (#186): a fresh key is unchecked, and the bank serves
and key-grades only questions whose key no grading has contradicted — the
grader's own judgement on a fresh question is that check. Dropping the
sentence from the `mcQuestion` instructions instead: the key is worth
having — it is what the bank grades by, and the grader now judges against
the author's intent rather than guessing it.

### A disputed key (#198)

The grade alone reveals a wrong key only when the pick is the key or the
option that is actually right. When the student picks yet another wrong
option, grade and key agree — the pick is wrong — and a wrong key went
unnoticed, even though the grader, told the key, could see it was wrong.
So the grader of a pick says so in a field of its own: `answerKeyDirective`
tells it to add `"keyDisputed": true` to the `mcq_feedback` META when it
finds the key wrong, whichever option was picked, and to leave the field
out when the key is right or the request carried no `correct_option`.

What the app does with it (`McqFeedback.keyDisputed`, only a JSON `true`
counts):

- **Heard only from the grading call of a pick that carried the key**
  (`TutorService._keyOfPick`): a key the grader was not told is not one it
  can dispute, so text typed in the chat, a follow-up's grading and a
  question without a key ignore the field.
- **The bank counts it** on the question (`keyDisputedCount`, the last time
  in `keyDisputedAt`), and `graderDisagreesWithKey` holds from the first
  one: the Questions page warns the teacher ("the grading called the
  answer key wrong n times"), and the bank no longer serves the question
  (conductor policy 2.7).
- **On a bank question it is a contradiction**, as a grade against the key
  is: the grader's grade and signals stand for this turn, not the key's
  (`gradedByKey` stays false).
- **Never to the student.** The quiz is given the text and the verdict,
  as before; `McqFeedback.toJson` leaves the field out, so it is not on the
  exercise's history a later call on the exercise reads. The TEXT is held
  to the directive: no word about the key.
- **A pick of the disputed key does not count** (#374). When the student
  picked the very option the key names, they chose what the question
  meant, and the question had no right option, or one its author got
  wrong too: the turn carries `QuestionFault.keyPicked`, the conductor
  drops every signal of it (conductor policy 3.8), the record says
  `keyPicked`, and the student is told in a notice that the question had a
  mistake and the answer does not count — the app's notice, not the
  grader's TEXT. A pick of another option is the student's own, and
  counts as graded.

The field is optional and additive: a grader that never sets it changes
nothing, and a reply that sets it on a right key costs one question the
bank stops serving and, if the student picked the key, one pick that does
not count — the teacher sees why and can look.

### The follow-up directive (#372)

Every grading call whose reply can carry a `followUp` — `submit_code`
(a program to write or code to complete), `mcq_answer`, `explain_answer`,
`socratic_feedback` and `follow_up_answer` (`followUpGradingTypes`) —
gets `followUpDirective` from `lib/services/tutor/instruction_generator.dart`,
appended by `InstructionGenerator` after the teacher-authored bodies (and
after the answer-key directive on a pick) and before the output-language
directive:

- grade first: `overallQuality` is the grader's own judgement, never
  lowered to make room for a follow-up;
- after a right answer (`overallQuality` is `correct`) no `followUp`:
  the app does not ask one then;
- a `followUp` never asks for what the feedback just said — the right
  answer, the fix or the missing piece it named — and never only asks to
  repeat or apply it;
- a `followUp` never only asks to work out one more call or expression
  (what `f(3, 20)` returns, which values `range(5, 30, 5)` gives);
- a `followUp` asks the student to take the next step themselves: a
  step their answer still lacks that the feedback did not give away, or
  one that builds on what the feedback explained. Without such a step,
  no `followUp`.

Why: a follow-up after a right answer can only cost — its signals are
capped at weak (conductor policy 6.2), so a right answer to it adds almost
nothing and a wrong one lowers the belief. In a teacher test session on
2026-12-08, 16 of 85 right answers still got one, nearly all asking to
work out one more call or to repeat the feedback; after a partly right
answer, too, the follow-up often only asked to apply the fix the feedback
had named. The rule against asking for what the feedback just gave was
only in `wrongPickDirective` (#305), for a wrong pick; it now holds for
every grader, and the wrong-pick directive keeps its own line.

The directive lives in code, like the answer-key directive: it goes with
the app's own rule and has to hold whatever the teacher-editable grader
docs say — they name "correct but shallow" as a reason for a follow-up.
The app does not rely on it alone: whatever the grader emits, a `correct`
grade presents no follow-up (conductor policy 6.3, condition 7).

### Feedback on a right answer (#373)

Every grading call of an answer the student wrote themselves —
`submit_code` (a program to write or code to complete), `explain_answer`,
`socratic_feedback` and `follow_up_answer` (`rightAnswerFeedbackTypes`) —
gets `rightAnswerFeedbackDirective` from
`lib/services/tutor/instruction_generator.dart`, appended by
`InstructionGenerator` right after the follow-up directive and before the
output-language directive. When the answer is right (`overallQuality` is
`correct`), the feedback says briefly what is good and why it works, and
stops there:

- no remarks on indentation, layout, names, spelling or wording, and
  nothing the question did not ask;
- no tip, next step or improvement, and no extra question to think about;
- something is mentioned only if it is a real error still in the answer;
- before saying something is missing, the grader checks that the answer
  does not already say it.

Feedback on an answer that is not right does not change: there the
remarks are the feedback. A multiple-choice pick does not get the
directive: the student wrote nothing there to remark on, and the feedback
on a right pick confirms it and states the key idea (#305 left it as is).

Why: in a teacher test session on 2026-12-08, 24 of 98 right answers got
a "small remark" ("Klein detail", "Kleine nuance") — mostly on indentation
that works or on wording, twice asking for what the answer already said,
once an extra question to think about. A right answer followed by a "but"
reads as not quite right; at `hard` it reads as nitpicking. The
teacher-editable grader docs asked for it: `submitCode` "still explain why
it works", `explainAnswer` and `socraticFeedback` a "why-correct /
what's-missing" text with no exception when nothing is missing.

`code_feedback` has no `suggestion` any more (#373). The `submitCode` doc
asked for one in META — "next step to improve or think about" — which the
app parsed but never showed, so it only pushed the grader to find something
to improve. `CodeFeedback` no longer reads it, and the reply on the
exercise's history (what the model reads next) leaves it out; a reply that
still carries one parses as before. The `submitCode` doc in
`instructions-export.md` drops the field; the live docs change when the
teacher imports it.

The directive lives in code, like the follow-up directive, so it holds
whatever the teacher-editable grader docs say.

### A flawed question (#374)

A grader grades the answer against the question as it was written, so a
gap in the question becomes a gap in the answer. In a teacher test session
on 2026-12-08 an exercise that never said how two values differed cost a
negative signal; the follow-up's grader agreed the exercise was unclear,
and the signal stayed. The grader of an answer the student wrote can now
say so in a field of its own.

Every grading call of an answer the student wrote — `submit_code`,
`explain_answer`, `socratic_feedback` and `follow_up_answer`
(`questionFlawedTypes`, the same calls as the right-answer directive) —
gets `questionFlawedDirective` from
`lib/services/tutor/instruction_generator.dart`, appended right after the
right-answer directive and before the output-language directive:

- check the question itself before grading — on a follow-up, the
  question that started the exercise and the follow-up both;
- add `"questionFlawed": true` to META only when the question is wrong
  (its code or its claim is not true), contradicts itself, or leaves out
  something the answer depends on, so that a careful student could not
  know what was asked; not when it is merely hard, short or open to more
  than one right answer;
- judge that from the question, not from what the student says about it;
- grade the answer as without the flag, never mention the field to the
  student — the feedback may say the question was unclear or wrong.

A multiple-choice pick does not get it: its grader says a wrong key
outright with `keyDisputed` ("A disputed key").

What the app does with it (`CodeFeedback`, `ExplainFeedback` and
`SocraticFeedback.questionFlawed`, only a JSON `true` counts; the reply on
the exercise's history leaves it out):

- **No negative counts** (`QuestionFault.questionFlawed`, conductor
  policy 3.8): the conductor drops the turn's negatives — a positive still
  counts, as what the answer showed all the same. An answer that was not
  right is no attempt and stays out of the calibration window; the
  student is told in a notice that the exercise had a mistake and what
  was not right does not count against them.
- **On the record**: `questionFlawed` on `turn_history`, and a
  `questionFlawed` event (audit) for the teacher with the question's bank
  id. On a follow-up the flaw may be the question's that started the
  chain, whose own signals were already applied: the event names that
  question (`questionId`) and its turn (`chainStartId`), with
  `followUp: true`, and the evaluation draft lists it for the teacher to
  mark (`markeer`, #342).
- **The bank** counts it on the question (`questionFlawedCount`, the last
  time in `questionFlawedAt`) — on a follow-up, on the question that
  started the chain — and no longer serves it (conductor policy 2.7); a
  new question its first grader calls flawed is not stored. The Questions
  page warns the teacher.

The field is optional and additive, and lives in code for the same reason
as the answer-key directive: the bank and the belief update depend on it.
A grader that sets it on a sound question costs one question the bank
stops serving and the negatives of one answer — the teacher sees why.

### Conversation history (#184)

Every call carries the system prompt and its input; what sits between
them is set per request type (`PreviousInputs`):

- **Question generation** — none (`newSession`). The call opens a new
  exercise; earlier questions reach the model through `recentQuestions`.
- **Grading, hints, follow-ups, student and content questions** — the
  current exercise's own exchange (`exercise`): the question as the
  generator returned it (its META as JSON), then every turn since — a
  hint asked for, the answer, the grade. Nothing of earlier exercises:
  what the grader needs about older subgoals is in `goalScopeLOs`.
- **Status report** — everything recorded (`includeAll`, capped at 50
  messages).

A question put in front of the student without a generation call has to
open the exercise itself, with that question as its first entry.

### Data files with a code exercise (#357)

A code question can bring a few small data files: a CSV of marks, a text
with names. The student's program reads them with a plain
`open("punten.csv")`, and a program can write a file and read it back.

**Generation.** The META of `write_code`, `complete_code` and
`explain_code` may carry `files`:

```json
{
  "type": "write_code",
  "files": [
    {"name": "punten.csv", "content": "naam,punt\nAn,14\nBert,11\n"}
  ]
}
```

- `name` is a file name only, no path: no `/`, `\` or `..`, and none of
  `<>:"|?*`; at most 64 characters, not ending in a dot or a space.
- `content` is the text of the file (CSV or plain text), at most 4 KB of
  UTF-8.
- At most 3 files, no two with the same name (case does not count).
- A file that breaks a rule is left out and logged
  (`tutor.question_files_dropped` in the debug log); the question itself
  stays. `QuestionFile.parseList` checks it, where the META is read.
- Most questions have no files, and then the field is left out: the
  question instructions say to add files only when the exercise is about
  working with data from a file (section "06 Data files" of each of the
  three question docs, its text in `instructions-export.md`).

**The run.** The app writes the files in a folder of the question's own,
under the app's temp folder (`<temp>/ai_tutor_python/exercises/…`), and
every run of that exercise happens there: the folder goes to the host as
the `cwd` of the `exec` frame. What the code writes there stays until the
next question, which gets a new folder. A run of an exercise without files
gets a folder too: no run happens in the app's installation folder any
more. The Playground runs in a folder of its own that stays
(`<app data>/playground_workdir/<student>`), not the folder of its `.py`
files.

**On screen.** The files show above the editor as chips; a click on one
opens what is in it, so the student sees the data without writing code.
The teacher's Questions page shows the same chips under a bank question's
code (#359).

**Grading.** The question on the exercise's history — the grader's, the
hint's, a follow-up's — is its META as JSON, so it carries its `files`.
The `submit_code` call adds `written_files`: the files the runs left in
the folder that the question did not bring as they are — a file the code
wrote, or a data file it changed — in the same shape and within the same
bounds (3 files, 4 KB, text; the rest left out and logged), with `\r\n`
line ends as `\n`. A task that asks to write a file is graded on what is
in it. Left out when there are none, as for a program that was never run.

**Question bank.** `files` is part of the bank payload (#185), and of the
content hash: the same program over other data is another question. A
question without files hashes as before #357, so its bank id stays.

**Content of the oefening.** The `turn_content` doc (#228, conductor
policy 8.1) keeps the question's `files` with the question, and the
`written_files` that went to the grader with the code as the answer's
`writtenFiles` (#359); both left out when there are none.

### Content question (#132)

The student is reading a theory page (`SessionMode.explain`, a `content`
doc in the WebView) and types a question in the chat. The question is
about the page they are looking at — which, after paging back (#115), is
not always the active subgoal's — so the page goes along with it.

Inputs (`request_type: content_question`, built by
`QuestionFormatter.contentQuestion`):

- `question` — what the student typed.
- `content_title` — the page's `Content.title`.
- `content` — the page's `Content.body` as plain text
  (`lessonHtmlToText`): headings and list items on their own lines,
  `<pre>` blocks as fenced code, tags gone, entities decoded, capped at
  12 000 characters.
- Both are the page as the student sees it (#207): in the app language
  when the lesson has a translation into it, else the Dutch text the page
  falls back to (`localizedContentProvider`).
- The system prompt is the `contentQuestion` instruction doc when the
  teacher has authored one, else the built-in default
  (`defaultContentQuestionInstruction`), plus `alwaysInclude`; `{goal}`,
  `{subgoal}` and `{teachingTips}` describe the subgoal whose page is on
  screen, as they describe the older subgoal of a warm-up review — and
  `{goal}` its own goal when the student paged back into an earlier goal
  (#272).

Output: the plain `answer` envelope — TEXT is the answer, META is
`{"type": "answer"}`. No `overallQuality`, no `loSignals`, no
`followUp`: a content question is not evidence, so nothing on the
conductor side moves — no `turn_history` record, no belief or XP change,
and the exercise in flight (if any) is still pending afterwards. The
debug turn is recorded like every other request, so Recent turns and a
bug report show what was sent.

Out of scope: questions about a *practice* question's code (still
`student_question` with `code`) and multi-page context — only the page on
screen is sent.

### A question during an open quiz (#271)

The chat used to be hidden while a multiple-choice question (a quiz,
`ActiveMcq`) was open (#122), so nothing could be typed next to one. It
stays open now, and a quiz is answered by the option the student picks and
by nothing else: a message typed while one is open is never graded as its
answer and never clears or replaces it.

Routing (`TutorService.handleStudentMessage`):

- Theory page on screen → `content_question`, as above (#132).
- The exercise in flight is the quiz and it waits for its pick →
  `student_question`, the same request a question during a code exercise
  is. Ahead of the follow-up check below; a follow-up of an exercise
  before the quiz lapsed when the quiz was planned (#340).
- After the pick, a follow-up the grader asked under the feedback is
  answered in the chat as for any exercise (`follow_up_answer`, "Grading
  follow-up answers" below). Any other message is a `student_question`.

Inputs: a `student_question` — and a `request_hint` (the `?` shorthand) —
asked while a quiz is open carries `open_quiz`, the quiz as it is on
screen (`QuestionFormatter.openQuizFields`):

- `question` — the quiz's text; `code` — its code, when it has any.
- `options` — the options keyed by the letter the quiz shows them under,
  in screen order. The options are shuffled for display, so the order on
  the exercise's history does not tell the model what "B" is.
- `picked` — the letter the student picked, once they have.

Never the key: `correct_option` stays the grading call's alone. A hint
asked next to a quiz sends `current_code` empty — the editor is not the
exercise then; what it holds is left from the one before.

System prompt: `openQuizDirective` (`instruction_generator.dart`),
appended after the teacher-authored body and before the output-language
directive, whenever a quiz is open, to the turns that are not graded —
`studentQuestion`, `contentQuestion`, `requestHint`
(`openQuizGuardedTypes`). It says the message is no answer and is not
graded (one that reads like an answer is sent back to the quiz), that the
model may clarify the question, its words, its code and the Python behind
it, and that before the pick it never gives the answer away — which option
is right or wrong, or the output or value asked for — not even when asked
outright. After the pick the feedback has already said which option is
right (#305), so the chat may explain the right answer too, by content. It
never mentions an answer key. A grading call
never gets it. Like the answer-key directive it lives in code, so it holds
whatever the teacher's `studentQuestion` doc says.

Output: the plain `answer` envelope. Nothing on the conductor side moves —
no `turn_history` record, no belief, calibration or XP change — and the
quiz, its plan and the exercise type are as they were. The quiz takes no
pick while the tutor is still answering (the grading call could not go
out), and an answered quiz leaves the practice view when the next exercise
is asked for, also when the grade of a follow-up asks for it rather than
"Volgende".

### A question during a code exercise (#273)

A code exercise — a program to write (`write_code`) or code to complete
(`complete_code`) — is answered by the code the student hands in through
the editor (`submit_code`). What they type in the chat meanwhile is a
`student_question` (`TutorService.handleStudentMessage`, its last branch),
or a `content_question` when the theory page is on screen (#132); a
follow-up the grader asked is still answered as a `follow_up_answer` —
and so is code handed in through the editor while that follow-up is
open (#349, "Grading follow-up answers" below). The
exercise is on the exercise's history the call carries, and the teacher's
`studentQuestion` doc says to explain Python questions clearly — nothing in
the prompt said not to give the solution away, so "write the code for me"
could get the code. The hint and the graders say so in their own docs.

System prompt: `openCodeExerciseDirective` (`instruction_generator.dart`),
appended after the teacher-authored body (and after `openQuizDirective`,
when that is there too) and before the output-language directive,
whenever the exercise in flight is a `write_code` or `complete_code` one
(`TutorService._codeExerciseOpen`, on screen in practice or behind the
theory view), to the turns such a message starts — `studentQuestion` and
`contentQuestion` (`openCodeExerciseGuardedTypes`); a content question
about a page of an earlier goal (#272) gets it too, with that goal in
`{goal}`. It says the message is a question and is not graded — the code
handed in through the editor is — that the model may clarify what the
exercise asks, its words, the Python it needs and how to approach it, with
hints toward the next step and a short example of a concept on a different
problem, and may say where the student's own code goes wrong; and that it
never writes code that does what the exercise asks — not under other
names, not piece by piece, not as a corrected version of the student's
code — nor fills in or names the blanks of a `complete_code` exercise, not
even when the student asks outright or gives up. Like the open-quiz
directive it lives in code, so it holds whatever the teacher's
`studentQuestion` doc says.

Not affected: a grading call never gets it (`submit_code`,
`follow_up_answer`, and the answer to an `explain_code` or socratic
exercise, which is what the student types in the chat there:
`explain_answer`, `socratic_feedback`), nor does the `?` hint
(`request_hint`, whose own doc says not to reveal the solution). Inputs
and output are unchanged: the plain `answer` envelope, no `turn_history`
record, no belief, calibration or XP change.

### A page question while an open question waits (#324)

An `explain_code` or socratic exercise, and a follow-up the grader asked,
is answered by what the student types in the chat. The chat next to the
theory page is the same chat, but there a message is a question about the
page (`content_question`, #132), so a student who read up and typed their
answer there got a reply about the page, no grade and no next question.
It stays a question about the page — a real question about the lesson must
never count as the answer — and two things are added
(`TutorService._chatAnswerAwaited`: what the student types in practice
would go to a grader — `explain_answer`, `socratic_feedback` or
`follow_up_answer`; not next to a code exercise, answered in the editor,
nor a quiz that waits for its pick):

- System prompt: `openChatQuestionDirective` (`instruction_generator.dart`),
  appended after the teacher-authored body (and after the open-quiz and
  open-code-exercise directives when those are there too — a follow-up
  after a code exercise gets both) and before the output-language
  directive, to the page question only (`openChatQuestionGuardedTypes`).
  It says the message is a question about the page and not the answer to
  the open question, which is the last question in the conversation the
  call carries and is not graded here; that the model may explain the page
  and give a short example on a different problem; that it never gives the
  open question's answer away — does not answer it, work out what its code
  does or prints, or say what a right answer contains, not even on
  request; and that a message that reads like an answer is neither judged
  nor corrected: the student is told it did not count and that they answer
  at the question itself. Like the other two it lives in code, so it holds
  whatever the teacher's `contentQuestion` doc says.
- In the chat, under the reply: `ChatNoticeKind.pageQuestionNotAnAnswer`,
  drawn as a plain notice with a button "Naar de vraag" that switches to
  the practice view, where the question is.

Inputs and output are unchanged: the plain `answer` envelope, no
`turn_history` record, no belief, calibration or XP change, and the
question still waits: back in practice what the student types is graded
against it as before.

### Output language (#117)

Both calls end with a fixed output-language directive, appended by
`InstructionGenerator` after the teacher-authored instruction bodies
(`languageDirective` in `lib/services/tutor/instruction_generator.dart`).
It names the language the student picked in Options — `appLocaleProvider`,
resolved per turn — and it is deliberately the *last* thing in the system
prompt, because the teacher-authored bodies it has to override are
themselves written in Dutch.

It is scoped to student-facing prose: the TEXT section and every
student-facing string in META (`feedbackText`, question text, MCQ
options, follow-up questions, status reports). It explicitly exempts the
machine half of this contract — META's JSON keys and enum values, LO ids,
and the code and identifiers in any snippet — which are language-neutral
by construction and would break parsing and belief updates if translated.

Out of scope: the teacher-authored instruction documents themselves and
the lesson/theory HTML. Those stay in the language their author wrote
them in.

#### Client-side script guard (#147)

The directive is a request, and a small model can ignore it by accident:
#147 is a Dutch reply with one word replaced by a run of non-Latin
lookalikes, out of a nano-class model. Since the model's output is not
something the app can correct, the app refuses it instead — the same
treatment a reply truncated in transit gets (#7). `offScriptRunInReply`
(`lib/services/tutor/responses/script_guard.dart`) reads the TEXT
section of every completion, streamed and not; a run of adjacent
characters from a non-Latin script in an otherwise Latin reply comes
back as `ChatNoticeKind.replyGarbled`, the half-streamed message is
withdrawn, and `TutorService`'s one automatic re-send asks again.

Deliberately narrow, and the rule lives in that file's header: code
spans and fenced blocks are exempt (a Python string may hold any
script), a single off-script character is not a run, and a reply
genuinely written in another script is not touched — nothing a re-send
would fix. META's own student-facing strings are not scanned, because
META also carries code.

## What the grader returns

```json
{
  "overallQuality": "wrong" | "partial" | "correct",
  "feedbackText": "student-facing message, in the student's language",
  "loSignals": [
    {
      "subgoalId": "use_if_else",
      "loId": "predict_branch",
      "signal": "positive" | "negative" | "neutral",
      "strength": "strong" | "moderate" | "weak"
    }
  ],
  "transferLOs": [
    { "subgoalId": "use_print", "loId": "print_text" }
  ],
  "followUp": {
    "question": "Wat als de afgeleide nul wordt?",
    "rationale": "test understanding of edge case"
  }
}
```

`followUp` is optional / nullable. The grader emits it when it
judges the previous answer would benefit from a next step the student
takes themselves — an answer that was partly right or wrong in an
instructive way that dialogue would clarify. Never after a `correct`
answer (#372): the app presents none then, and the grader is told so
("The follow-up directive"). Most graded turns omit it.

`transferLOs` is optional (#101); absent or empty means "nothing to
report". It lists the goal-scope LOs from *other* subgoals of the root
that the answer **correctly used in service of the task** — the
constructs the solution genuinely needed and got right, not everything
that happens to appear in it. Meaningful for answers that contain code;
prose answers rarely have anything to list.

`keyDisputed` is optional and on `mcq_feedback` only (#198): `true` when
the grader of a pick found the answer key it was told (`correct_option`)
wrong, whichever option was picked; absent otherwise. For the app, never
for the student — see "A disputed key".

`questionFlawed` is optional and on the grade of an answer the student
wrote — `code_feedback`, `explain_feedback`, `socratic_feedback` (also a
follow-up's grade) — only (#374): `true` when the question itself is
wrong, contradicts itself or leaves out what the answer depends on;
absent otherwise. For the app, never for the student — see "A flawed
question".

### Field semantics

**`overallQuality`** — coarse single-question verdict. Functions as a
self-consistency check on `loSignals`: if every signal is negative,
`overallQuality` shouldn't be `correct`. The LLM sees both as a
constraint when generating. Whether/how the UI surfaces this value is a
downstream decision, not part of the contract.

**`feedbackText`** — one message for the student, in the language they
picked in Options (#117; see "Output language" below). Same role as
the existing `prompt`/`feedback` text. Granular per-LO feedback is for
the conductor's eyes only; the student gets one readable message. On a
right answer it says what is good and why, and stops (#373, "Feedback on
a right answer").

**`followUp`** — optional. When present, contains a `question` (the
text the conductor will show the student verbatim, in the student's
language) and a
`rationale` (for debugging and teacher visibility, not shown to the
student). The grader emits this when continuing the dialogue would
deepen understanding more than a fresh probe would, within the
follow-up directive (#372). Whether the conductor actually presents it
depends on conductor-side conditions (see conductor policy section
6.3): default depth limit is 1, raised to 2 when the subgoal's
`allowChains` flag is `true`, and never after a `correct` grade.

**`loSignals`** — the array that updates belief. Always present,
possibly empty.

- `subgoalId`, `loId` — must identify a real LO in `goalScopeLOs`.
- `signal` — three values:
  - `positive` — the answer demonstrated the student has this LO
  - `negative` — the answer demonstrated the student lacks this LO
  - `neutral` — the answer touched on this LO but gave no clear
    evidence either way. Meant to be rare; the LLM is told to commit
    when it can.
- `strength` — three buckets:
  - `strong` — the answer cleanly demonstrates or fails to demonstrate
    the LO
  - `moderate` — the answer is mostly informative but has noise (e.g.
    correct logic, wrong vocabulary)
  - `weak` — the answer is informative only at the margin

Three strength buckets, not two: forcing a binary choice rounds away
the "correct but ugly" / "almost right" cases that show up constantly
in real grading.

The LLM may emit at most one signal per `(subgoalId, loId)` pair per
question.

**`transferLOs`** — the transfer-credit nominations (conductor policy
section 3.7). Each entry is a `(subgoalId, loId)` that must identify a
real LO in `goalScopeLOs`, in a subgoal other than the current one. The
grader reports what the solution demonstrates; it is *not* told which
LOs the student has mastered and must not guess — the conductor keeps
only nominations on LOs the student once mastered by direct probing,
and only from a `correct` answer. A nomination is not a signal: it
carries no strength, is never negative, and does not replace the
`loSignals` entry an LO would get if the answer *revealed a gap* in it
(that stays a negative signal on the LO, as today).

## Grading follow-up answers

When the student answers a follow-up (a question the conductor
presented because the previous grader response had a `followUp`
field, per conductor policy section 6), the LLM is invoked again
with the follow-up question and the student's answer. The grading
contract is the same shape as for primary probes — same
`overallQuality`, `feedbackText`, `loSignals`, and an optional
nested `followUp` if chains are allowed and the follow-up's answer was
not right (#372; the call carries the follow-up directive too).

Inputs (`QuestionFormatter.followUpAnswer`): `follow_up_question`, the
answer, `chain_depth`, `follow_up_rationale` when the grader gave one,
and the `target_los` of the question the follow-up came after with the
`goal_scope_los`. The answer is one of two fields:

- `answer` — what the student typed in the chat
  (`TutorService.handleStudentMessage`);
- `code` — the code they sent from the editor with "Stuur naar tutor"
  while the follow-up was open (`TutorService.submitCode`, #349). A
  follow-up like "how would you change the code so that…" is answered
  there as naturally as in the chat. That code used to go out as a
  `submit_code` without a plan: graded, but recorded nowhere, and the
  next exercise was asked for. It is the follow-up's record now, with the
  code as its answer in `turn_content`.

Two semantic differences from primary probe grading:

- **No calibrated difficulty.** Follow-up questions don't carry a
  `difficulty` field; they're dialogue, not calibrated probes. The
  conductor treats follow-up signals as `medium` for the
  difficulty-multiplier step in belief updates.
- **Conductor caps strength at `weak`** for any `loSignals` emitted
  on a follow-up answer. The LLM may emit `strong` or `moderate`,
  but the conductor downgrades to `weak` before applying. This
  reflects that follow-up answers, while real evidence, weren't
  designed as calibrated probes of a specific LO at a specific
  difficulty.

Other than these two, follow-up answer grading uses the same
schema, scope, and validation rules as primary grading — except that
`transferLOs` on a follow-up answer are ignored (conductor policy 3.7:
dialogue is not a solution).

## Validation on the conductor side

Every grader response is validated before it touches the student
model:

1. **Schema validation.** All required fields present, enums in the
   allowed set.
2. **LO id resolution.** Each `(subgoalId, loId)` must resolve to a
   live LO in the current goal's scope. Unresolved signals are
   dropped; the drop is logged.
3. **Scope check.** `subgoalId` must be the current subgoal or an
   earlier subgoal *within the current root goal* — or the subgoal of a
   recheck of an earlier root, for the asked LO (#275). Forward-references
   (next subgoal, future goal) are dropped and logged. A signal on the
   question's own target LO, filed under the target's subgoal, can
   only fail this check when the scope itself is wrong — the conductor
   chose that LO — so it is dropped and logged like the rest, and also
   recorded on the turn as a `targetSignalLost` event (conductor
   policy 8.2, #225; strong on the third direct question in a row,
   #229). Every dropped signal is also kept, with its
   reason, on the turn's `turn_content` doc next to the grader's raw
   signals (conductor policy 8.1, #228).
4. **Self-consistency.** If `overallQuality = correct` but every
   surviving signal is negative (or vice versa), log it. The conductor
   trusts `loSignals` over `overallQuality` for belief updates;
   `overallQuality` is for the UI/debug only.
5. **Transfer nominations.** Each `transferLOs` entry gets the same LO
   id resolution and scope check; duplicates collapse to one. Surviving
   entries never count as "a signal" for the fallback rule below, and
   the conductor applies its own gates (conductor policy 3.7) before any
   of them touches a belief.

If the response fails to parse or every signal is dropped, the
conductor falls back to a single weak signal on the question's
**intended LO** (or the first `targetLO` if there were several), filed
under the target's own subgoal (the older one on a warm-up review), sign
matching `overallQuality`:

- `correct → (positive, weak)`
- `partial → (neutral, weak)`
- `wrong → (negative, weak)`

The fallback exists so the conductor doesn't dead-end on a bad LLM
call. It deliberately under-credits/under-debits — a malformed
response shouldn't have full evidence weight.

## Cross-student isolation

Every grading call is scoped to one student. The LLM is never told the
ids of other students, never sees other students' belief data, and
never receives prompts that would let it correlate across students.
Belief updates happen against exactly one student model: the one whose
answer was just graded.

## Settled decisions

- **Three strength buckets:** `strong | moderate | weak`. Two would
  round away the common borderline cases.
- **`neutral` signals are kept** but the LLM is told they should be
  rare.
- **Scope of `loSignals` is the current root goal**, not just the
  current subgoal. Cross-goal forgetting is handled by belief decay
  (part 2), not per-question signals. A signal on an earlier subgoal's
  LO is handled by the conductor per its sign (conductor policy 2.4): a
  positive is ordinary evidence on that LO, treated as `medium`
  difficulty and without any ratchet (#108); a negative is not applied
  to the belief but flags the LO for a direct re-probe at the next
  session start (#167) — it is how a prerequisite gap suspected from
  later work gets checked rather than assumed; a neutral is only logged,
  not written (#204).
- **Categorical signals only.** No numeric scores from the LLM. The
  conductor maps `(signal, strength)` to evidence weights — keeping
  calibration in code, not prompts.
- **`overallQuality` is kept as a self-consistency check** for the
  generator, not because the UI requires it. UI usage is a downstream
  decision.
- **Cross-student isolation is absolute.** The LLM never sees data
  about students other than the one being graded.
- **`followUp` is a question text**, not a hint. When present, the
  conductor shows it to the student verbatim. Whether to present it
  is a conductor-side decision (policy section 6.3); the contract
  just provides the question.
- **No follow-up after a right answer, and one asks for the next step**
  (#372). Every grader that can emit `followUp` carries the follow-up
  directive, in code; the conductor presents none after a `correct`
  grade, whatever the grader emits.
- **Feedback on a right answer says what is good and why, and stops**
  (#373). Every grader of an answer the student wrote carries the
  right-answer directive, in code: no remarks on style or wording, no tip
  or extra question, nothing called missing that the answer already says.
  `code_feedback` has no `suggestion`.
- **Follow-up answer grading reuses the primary grading shape**
  with two semantic differences: signals are treated as
  `medium`-difficulty for weight calculation, and the conductor
  caps emitted strength at `weak`.
- **`transferLOs` is a nomination, not evidence** (#101). The grader
  lists what a solution correctly used from earlier subgoals; the
  conductor turns that into a small positive only for LOs the student
  once mastered, and only on a `correct` answer. Keeps the "which LOs
  count" judgment in code, not in the prompt.
- **The grader of a multiple-choice pick is told the answer key and
  judges it** (#197). The key is the intended answer, not the verdict:
  the grade stays the grader's, and a grade that contradicts the key
  flags a wrong key. The key goes to that call only, never before the
  pick and never to the student.
- **A wrong key is also said outright** (#198): `keyDisputed` in the
  `mcq_feedback` META, whatever the pick — the grade cannot show a wrong
  key when the pick is another wrong option. The bank treats it as a
  contradiction; the student never sees it. A pick of that key does not
  count (#374).
- **A broken question does not count against the student** (#374). The
  grader of an answer the student wrote says a wrong, self-contradictory
  or incomplete question with `questionFlawed`, by a directive in code;
  the conductor drops the turn's negatives, the bank stops serving the
  question, and the teacher sees it.

## What this contract deliberately does not do

- **Does not let the LLM update beliefs directly.** The LLM emits
  evidence; the conductor decides how to weight it.
- **Does not ask the LLM to calibrate difficulty.** Difficulty is
  per-student state, set by the conductor before generation.
- **Does not let the LLM second-guess question difficulty after the
  fact.** If the question turned out badly calibrated, that's evidence
  for updating *student* difficulty, not for re-tagging the question.
- **Does not emit per-LO numeric scores.** Categorical only, by design.
- **Does not promise per-aspect feedback to the student.**
  `feedbackText` is one message; signal granularity is for the
  conductor.
- **Does not handle multi-turn grading as a single call.** Each call
  is one question / one answer. Follow-up exchanges produce their own
  grading events with their own `loSignals`.
- **Does not carry `suspectedConcepts`.** The LO model replaces it: a
  shaky concept surfaces as a signal on the LO that owns it. No
  parallel free-text taxonomy.
- **Does not let the LLM control whether a follow-up is presented.**
  The grader emits a `followUp` if it judges one warranted; the
  conductor decides whether to actually present it (chunk 6.3
  conditions).
