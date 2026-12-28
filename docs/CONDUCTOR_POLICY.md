# Conductor policy

Part 4 of the conductor redesign. Defines how the conductor uses the
curriculum data (part 1), the student model (part 2), and the LLM
contract (part 3) to decide what to do next.

The conductor's responsibilities, in one sentence: pick the next
question (which LO, which type, which difficulty), grade and
integrate the answer, and decide when the student has shown enough
understanding to advance.

**Section map:**

1. Subgoal entry — what happens when the student lands on a subgoal
2. Per-question decisions during practice — picking the next question
3. Belief update mechanics — the (α, β) arithmetic
4. Subgoal mastery rules — when is the subgoal done
5. Difficulty calibration updates — promotion and demotion
6. Follow-up and chaining behaviour — non-graded depth turns
7. Edge cases — defensive defaults
8. Observability — what's captured, who sees it

Numeric constants throughout are tunable; they belong in one named
constants module, adjustable without code archaeology. Authoring
experience will calibrate them; this document commits to coherent
starting values, not final ones.

---

## Section 1: Subgoal entry

When the student lands on a subgoal — whether through cold start,
resume, or manual selection — the conductor uses one unified path to
decide the first question. Phase distinctions ("guiding", "warm-up",
"practice") are gone; everything is just "practice with the right
inputs."

### 1.1 Cold start (fresh subgoal)

Student opens a subgoal where no LO beliefs exist yet. This happens
the first time a student reaches a subgoal in normal progression flow,
or any time a teacher adds a new subgoal to the curriculum.

**LO selection.** First LO in the subgoal's `objectives` list, by
`order`. The teacher's authoring order is treated as pedagogical
information: the LO marked first is the one the teacher wants
introduced first. The policy does not second-guess this.

Rejected: random selection (throws away ordering), highest-weight
first (often selects a synthesis LO that's a bad opener).

**Question type.** Picked from a default mapping by LO `kind`, choosing
the gentlest type in the kind's set. The cold-start defaults:

| LO kind | Cold-start question type |
| --- | --- |
| `recall` | `mcQuestion` |
| `apply` | `completeCode` |
| `predict` | `mcQuestion` |
| `reason` | `explainCode` |

A pick stays the way in for `recall` and `predict`: the #279 rule of
2.2 asks another type only after the LO's first right own answer.

The full mapping of *acceptable* (not just default) types per LO kind
is deferred to section 2.2. It depends on tightening the question-type
prompt definitions; without that, the mapping isn't trustworthy. The
defaults above are the cold-start commitment.

**Gentleness ordering** (used when picking among acceptable types,
once section 2.2 lands):

```
mcQuestion < completeCode < explainCode < writeCode < socraticQuestion
```

Known issue, deliberately not fixing: `socraticQuestion` is currently
an underdefined umbrella covering both light prediction prompts ("Wat
denk je dat dit afdrukt?") and open-ended reasoning. The ordering is
honest for the latter, wrong for the former. The misclassification
mostly affects the simplest early subgoals and self-corrects once the
content gets harder. Not worth splitting the question type; flagged
for awareness when section 2.2 lands.

**Difficulty.** Read directly from the student's calibration. New
students start at `medium` (per part 2). No cold-start adjustment,
no notch-drop for "ramping into a new subgoal."

The argument for a notch-drop ("ease into new content") was rejected:
it punishes the cross-subgoal stickiness that the calibration was
designed to provide. A student calibrated at `hard` who chokes on the
first question of a new subgoal will see calibration drop within ~2
questions; the system reacts fast. Permanently dropping a notch at
every subgoal boundary would force strong students to re-climb every
time, costing dozens of turns over a curriculum.

**No marker progress.** Subgoal progress starts at 0 and only moves on
real evidence. The current `_guidingDoneMarker = 0.05` artifact
disappears.

### 1.2 Resume (existing beliefs)

Student returns to a subgoal where LO beliefs already exist. Decay has
applied lazily on read; the conductor sees the decayed `(α, β)` per
LO.

**No warm-up phase.** The current "1–3 warm-up questions with credit
suppressed" logic is dropped entirely. Decay does the re-verification
work: LOs the student has forgotten show up as low-belief LOs and get
probed first, naturally. The "gentle re-entry" purpose is handled by
curriculum-ordered LO selection (below), not by easier questions.
(The single *warm-up review question* of 1.5 is a different thing: one
fully credited probe of an *older* subgoal's LO, not a credit-suppressed
phase on the active one.)

This is communicated to the student as a feature: practice during
holidays or your progress fades. Programming requires frequent
practice; the system reflects that honestly.

**LO selection.** First *unmastered* LO in curriculum order. "Mastered"
means belief mean ≥ threshold AND evidence count ≥ minimum (exact
numbers in section 4). Same rule as cold start, with mastered LOs
skipped. In the code the entry and the questions after it share one path
(`Conductor.planNext`): as soon as an LO has a belief, 2.1's order
decides, with a stuck LO last and the wait counted on from the sessions
before (#399).

**The type rotation carries over (#312).** The variety rule "don't ask
the same type as last time on this LO" (2.2) reads the stored
`lastQuestionType` of the LO, so it also holds on the first question of
a session: an `apply` LO that last got `completeCode`, however long ago,
now gets `writeCode`. (Until #312 the rule read the question before this
one in memory, which a new session cleared — and which was seldom on the
same LO, so the rotation hardly ever happened.)

**No automatic session greeting from the conductor.** The conductor's
job is to ask good questions; greetings, if wanted, belong in the
chat/UI layer, not in conductor logic.

**Decay can demote.** A previously-mastered LO whose decayed belief
falls below threshold is treated as unmastered and re-probed.
Subgoal progress chip can drop from "done" back to "in progress."
Confirmed as desired behaviour: it's an honest signal of decay and
encourages regular practice.

### 1.3 Mastered subgoal on entry

The case: student lands on a subgoal where, after decay, every LO is
still above the mastery threshold.

**There is no separate "review mode."** Belief updates always run
normally — positive *and* negative signals apply, regardless of
current mastery state. The earlier idea of "drop positive signals on
mastered LOs" was rejected because it creates a motivational
dead-end: a student who sees their leerpad chip slightly decayed and
wants to top it up would be unable to do so without further decay
first. That's a perverse incentive.

**LO selection extends to mastered LOs.** The rule becomes:

1. First unmastered LO in curriculum order, if any.
2. Otherwise, the mastered LO with the **lowest belief mean** — i.e.
   the LO most due for refresh.

This lets a student top up a partially-decayed subgoal: they practice
the LOs that have slipped, positive signals arrive, beliefs climb
back, the chip refills. Working as intended.

Rejected: lowest-evidence-count fallback. Targets where the *system's*
confidence is shakiest rather than where the *student's* belief has
slipped. The student-intent reading is the right one for the
top-up use case.

**No saturation case since #278.** Until formula 1.1 a subgoal whose
LOs all sat near the evidence cap (`α + β ≥ cap − 2`, "not
practiceable") was "saturated": the conductor declined to ask and
surfaced a "verder?" prompt, since at the cap one more answer hardly
moved the mean. With forgetting per answer (3.4) every answer moves the
mean, and an old doc at the cap shrinks below it at its next write, so
a mastered subgoal the student opens again is topped up like any other.
That replaced an earlier "auto-advance on a fully-mastered subgoal"
rule, which ignored student intent (they tapped *this* subgoal).

**Conductor-driven entry to a mastered subgoal doesn't happen by
construction.** The conductor's "next subgoal" selection skips
mastered subgoals.

### 1.4 The unified entry algorithm

Putting it all together, every subgoal entry runs the same logic:

```
entry(subgoal, student):
    if warm-up not settled yet this session:  # settled = fired, or none found
        warm_up = pickWarmUp(root, subgoal, student)   # 1.5
        if warm_up: return warm_up
        settle warm-up                                 # nothing due: none this session
    if recheck slot open:                              # 2.6 (open at entry)
        recheck = pickRecheck(root, subgoal, student)
        if recheck: return recheck
    beliefs = read lo_beliefs for (student, subgoal), apply decay
    unmastered = LOs with mean < threshold OR evidence < minimum
    if unmastered is non-empty:
        target_lo = first unmastered LO in curriculum order
    else:
        target_lo = mastered LO with lowest mean       # no saturation since #278
    type = gentlest acceptable type for target_lo.kind
    difficulty = student.calibration.difficulty
    last_question_type = null   // session reset
    return Question(targetLOs=[target_lo], type=type, difficulty=difficulty)
```

Cold start, resume, and manual revisit all hit this same path. The
only differences between them are which inputs are non-empty (no
beliefs vs. some beliefs vs. all-mastered beliefs). The algorithm
falls through correctly in each case.

### 1.5 Warm-up review question (#102, PUNTENFORMULE §2.8)

The conductor never returns to a mastered subgoal by itself: 1.2's
decay-driven re-probing only reaches LOs of the subgoal the student is
*on*. An LO mastered in September that nothing later builds on is never
asked again, so by December its belief reads as decayed — not because
the student forgot, but because nobody asked. Once grades are computed
from beliefs (#99) that is a fairness bug for early finishers. Transfer
credit (3.7) covers the LOs that recur in later work for free; this
section covers the rest: the October topic nothing builds on.

**One question, at the start of the session.** When a session opens
(`setTarget`), the first question the conductor plans may be a review
question on an older subgoal's LO instead of the active subgoal's probe.
At most one per session; the slot is spent the moment the question is
*fired* (`notePlannedQuestion`), not when it is planned — the host plans
once at session start only to check for blocks (7.1, 1.3) and discards
that plan. The check itself is made once (#194): when the session's first
plan finds nothing due, there is no review this session. An LO that
becomes due during practice — a review flag set by an incidental
negative (2.4) — waits for the next session's review instead of
interrupting the practice, and the belief read the selection needs
happens once per session, not once per question. A fixed, predictable
ritual — "start the engine" — rather than surprise checks scattered
through practice; after it the session is ordinary practice with no
further review. The chat announces it
(`warmUpReview` notice, naming the old subgoal) so the student knows why
the first question is off-topic. Spaced retrieval is the point; fresh
report-time evidence is the by-product.

**Selection.** Candidates are the LOs of the active root's *other*
subgoals (the grading scope, part 3 — an older root's LOs cannot be
graded and are out) whose belief doc:

1. **was ever mastered by direct probing** — `firstMasteredAt` set, or
   the legacy reading of 3.7 (the same `everMastered` gate as transfer
   credit); an LO the student never had is not "review" material;
2. **is due** — either of:
   - **stale:** no belief write for `warmUpStaleAfter` (30 days, half
     the decay half-life: at that age a `(5, 1)` belief has decayed to
     a mean of 0.79, just under mastery, so the review lands where
     decay starts to read as forgetting); or
   - **flagged for review (#112, #167):** `regressedAt` set on
     `lo_beliefs` (part 2) — an incidental cross-subgoal negative (2.4)
     suggested a gap in this once-mastered LO and no direct probe has
     happened since. The negative itself is not applied to the belief
     (2.4); the flag is all it leaves behind;
   - **missed last time (#275):** `returnWrongAt` set — the LO's last
     warm-up review, in an earlier session, was not answered right, so it
     comes back at the next session instead of after another 30 days
     (2.6, "after the answer").

There is no separate "not naturally recurring" test: any write bumps
`lastUpdatedAt`, and a transfer credit (3.7) is a write, so an LO that
later work keeps using never *becomes* stale. A neutral from the side is
no write (2.4, #204): later work that touches the LO without showing
anything either way does not count as using it. Staleness is what keeps
the recurring LOs out. The review flag exists because staleness alone
would never get a suspected gap checked: a fresh, once-mastered LO that
later work casts doubt on would wait out the full 30 days (and before
#167, when the negative was still a belief write, that write itself
made the LO *fresh* again — the opposite of what the evidence said).
Two designs were weighed (#112): a separate "last direct probe" clock
for staleness, or a second "due regardless of staleness" candidate
rule. The second was chosen: it leaves the staleness rule — and with it
transfer credit's "recurring, skip" effect — exactly as it was, and it
needs one marker rather than a second clock plus a new reason to skip
credited LOs. The marker is set by the incidental negative (2.4) — kept
if already set — and cleared only by the next direct probe of the LO
(this review, or a probe while its subgoal is active — follow-up grading
included). An indirect write — a transfer credit, a positive incidental
— leaves it as it was, whatever it does to the belief (#167): good news
from the side does not answer the question the negative raised; the
review does, and it is one short question. Orphaned belief docs (LO or
subgoal deleted, 7.4) are skipped because they resolve to no live LO.

Among candidates a **flagged LO wins over a stale one** — regressed, or
missed last time: a suspected or shown gap before suspected forgetting;
among flagged LOs the oldest flag first — then the **most stale wins**
(oldest `lastUpdatedAt`); ties go to the lowest decayed mean. Staleness
order, not mean order, so the pool is rotated through predictably: once
asked, an LO's clock resets, its flag clears, and it goes to the back of
the queue. A *failed* review does not re-flag the LO as regressed (it was
a direct probe); until #275 a regressed LO then came back only once it
was stale again. Since #275 a review that is not answered right (`wrong`
or `partial`) sets `returnWrongAt`, and the LO comes back at the next
session — the teacher's rule for every question that brought an LO back,
"in plaats van na 7 of 30 dagen" (2.6). A right review clears it. The
active subgoal's own
LOs are never candidates — those are 1.2's business. An earlier LO that
was *never* mastered is not review material either; the recheck slot
(2.6) is its way back.

**The question.** The gentlest acceptable type for the LO's kind (the
1.1 cold-start table — an MCQ for `recall`, `completeCode` for `apply`,
…) at the student's calibrated difficulty, no notch-drop override (2.3).
It comes from the question bank whenever one fits the plan (2.7, no
minimum, no roll), else it is generated.
"Light" is the cadence and the type, not the difficulty: a review asked
at `easy` would carry the 0.6 weight and could not confirm anything at
the level the LO was mastered at.

**Grading: like any probe.** The answer goes through the normal
pipeline (3) with the plan's difficulty and the turn's provenance
(3.2, #100); the signal lands on the *old* LO's doc — decayed first,
then updated, `lastUpdatedAt = now`. Both ratchets move on a positive
(4.3): unlike a transfer credit, a warm-up is a direct probe of that LO
at a difficulty chosen for it, so a positive at `hard` certifies the LO
at `hard`. The 2.3 counter and `lastQuestionType` update as usual, and
`regressedAt` is cleared (#112) whichever way the answer went. A
negative debits the old belief honestly — a forgotten LO should read as
forgotten. Incidental signals the grader emits on the *active* subgoal's
LOs are consumed normally (2.4); a signal on any other LO of the root —
another LO of the warm-up subgoal included — is a cross-subgoal
incidental under 2.4's rules (#108).

**What a warm-up does not do.**

- **No calibration.** The answer does not enter the section 5 window: a
  slip on months-old material is forgetting, not miscalibration, and a
  review must not earn a promotion either. Same treatment as a follow-up
  (6.2).
- **No follow-up.** One short question; the grader's `followUp` on a
  warm-up turn is not presented (6.3, condition 5).
- **No advancement, no cache write.** The old subgoal's cached
  `progress` is left alone even after a wrong answer, exactly as for
  transfer credit: a review is not a re-enrolment, and rewriting the
  doc would drop its `advancedAt` stamp (4.5, #161), which is what
  keeps the conductor's next-subgoal walk from dragging the student
  back to the old topic next session. The honest belief is on
  `lo_beliefs`, where the grade formula and the teacher drawer read it;
  the LO simply comes up for review again once it is stale again. The
  active subgoal is untouched too: unless the grader landed an incidental
  signal on one of its LOs, no cache, history or advancement check runs
  for it on this turn.
- **No transfer credit on itself.** A nomination on the warm-up target
  is dropped (it already took its direct signal); nominations on other
  once-mastered LOs still count under 3.7's rules.

**Audit.** The turn record (8.1) carries `isWarmUp: true`, names the old
subgoal in `subgoalId` and the LO in `targetLOIds`; `selectionReason`
lists the top candidates with their decayed stats under `chosenReason:
"warm-up review: most stale mastered LO"`, `"warm-up review:
regressed mastered LO"` or (#275) `"warm-up review: again after an
answer that was not right"`, saying which rule picked it. The debug event
`conductor.warm_up_planned` carries `regressed`, `missed` and, when
regressed, the flag's age.

### 1.6 A subgoal the student picks back up (#280)

The conductor brings LOs back by itself (1.5, 2.6), but the student can
also do it: on the Leerpad, the tile of every subgoal they were moved past
(`advancedAt`, under the root in progress or a finished one) carries a
button — **"Afmaken"** while one of its non-optional LOs has no mastery
stamp, **"Herhalen"** when all do. Decided by the teacher on 2026-11-08:
it puts more of the responsibility with the student, and it lets a student
who watches a milestone's deadline do something about an LO still open.
It is not a rule of the formula (PUNTENFORMULE 1.1 is unchanged): a stamp
earned this way counts like any other.

**What changes.** The button makes the subgoal and its root the
preference (`GoalSelectionNotifier.chooseSubgoal`,
`GoalSelectionState.isSelfChosen`) and starts a session
(`SessionStart.workOnGoal`). The selection keeps the goal in progress:
`setTarget` walks nothing (it reads the goal in progress without the
"new goal" pill when the app had none yet), and the chat says what the
oefeningen are about now and how to go back (`selfChosenSubgoal`). The
subgoal is the *active* one for everything else — the prompt (`{goal}`
and `{subgoal}` in every section), the grading scope (its root's
subgoals), the scope check and the signal reading of 2.4 — so the answer
counts on its LOs as on any active subgoal's, also under a root that is
not the one in progress. The banner says "Zelf gekozen" over it.

**Which LO.** `Conductor._planSelfChosen`, instead of 2.1:

- **Afmaken** first: the non-optional LOs without the stamp, open or
  stuck.
- **Herhalen** once each of them has it: the stamped LOs (an optional LO
  without a stamp is no review).
- In either group the weakest first (lowest decayed mean), on a tie the
  one asked longest ago (`lastProbedAt`, never asked first), then
  authoring order; the LO of the question before is skipped while the
  group has another (2.1's recency guard). Type (2.2, with #279's rule
  while the LO is not mastered now) and difficulty (2.3, notch drops
  included) as for any probe.

2.1's order of #399 — a stuck LO last, a limit on the wait — does not
hold here. The subgoal advances on nothing, so a stuck LO keeps nobody
back, and it is often what the student came to finish.

Nothing interrupts it: no warm-up review (1.5), no recheck (2.6), no
chained return. The student chose what to practise; those wait until
"Verder" starts a new session on the goal in progress, which opens both
slots again.

**What it does not do.**

- **It reopens nothing.** A wrong answer leaves the stamp (it is one-way,
  4.1). The subgoal never advances (4.5) — no splash, no status report,
  no walk — and its cached `progress` is written only when it rises, with
  its `advancedAt` kept (`_raiseSubgoalCache`): a new stamp shows, a dip
  does not set the bar back, and the walk stays on the goal in progress.
  An LO the teacher adds to it meanwhile does not reopen it either (7.4).
- **It stays out of the calibration window** (5.3), like a warm-up or a
  recheck: a strong student must not climb on old material, nor one
  stuck on an LO sink, and find that in the goal in progress. It is an
  oefening all the same (#217).
- **It ends only when the student says so**: "Verder" on the card of the
  goal in progress — which stays that card meanwhile — clears the
  preference. A restart keeps it; an app start does not. Where students
  choose their subgoal themselves (1.7) this mode stays as it is for the
  subgoals they finished, and "Verder" goes back to the one they chose.

**Audit.** The turn record (8.1) carries `selfChosen: true`, follow-ups
on its questions included, so the evaluation can tell these oefeningen
apart and the teacher can see who uses the button — also who escapes to
old, easy material in the lesson. `chosenReason` is `"self-chosen: finish,
weakest open LO"` or `"self-chosen: review, weakest LO"`; the debug event
`conductor.self_chosen_planned`.

### 1.7 A subgoal the student chooses freely (#400)

By default the app decides what comes next: the first subgoal not yet
advanced past, in the order of the traject (4.5). A student who prepares
for an exam on their own already knows part of the material, or wants to
start with what they find hardest. The teacher can therefore let a class
choose: `freeChoice` on its entry in `config/classes`, a tick on the
Classes page, off when the field is missing. Decided by the teacher
(December 2026): any subgoal of any root goal of the traject, forward and
back, at any moment, with no minimum to reach first. Without the setting
nothing in this section applies, and the stand-alone app has no classes,
so no setting.

**What the student sees.** On the Leerpad every subgoal not advanced past
that has LOs carries **"Hier starten"**. The root goals that are neither
in progress nor finished stay closed until the student opens them with
"Toon subdoelen". A subgoal they were moved past keeps "Afmaken" /
"Herhalen" (1.6).

**It is ordinary practice.** The chosen subgoal becomes the goal in
progress, not a review on the side: entry (1.4), the selection of 2.1 with
its limit on the wait, the warm-up and the recheck, calibration, the bar
and advancement all work as for any goal in progress. `selfChosen` stays
off the turn record; that one is for 1.6.

**Where the choice lives.** `chosenSubgoalId` on the student's account
doc, so it holds after a restart, an app start and on another computer.
It is stored before the session starts; when that fails, nothing starts
and the student is told. The reset of all progress (Options) clears it.

**The walk with a choice.** The choice is where the walk of 4.5 starts:
the first subgoal not advanced past *from the chosen one on*, in the order
of the traject, into the next root goals too.

- While the chosen subgoal is open, that is the chosen one.
- Once it is finished, the next open one after it. The walk never goes
  back to an earlier open subgoal by itself. The choice is not rewritten;
  it goes on pointing at the place the student started from.
- The cascade cap (4.5) holds for subgoals mastered already.
- Nothing open from there on, but something before it: no question. The
  chat says so, with a button to the Leerpad, and the student chooses
  (`QuestionPlan.chooseNext`).
- Nothing open anywhere: the traject is done, as always.

**What is left behind stays as it was.** Leaving a subgoal writes nothing
on it: LOs, evidence and bar are kept, no stamp, no `advancedAt`, no badge.
Coming back goes on from there; how long each LO has waited (2.1) is read
again from `turn_history`.

**Falling back.** A chosen subgoal that was deleted, or that is not in the
student's traject (any more), is no choice: the ordinary walk, with the
debug event `conductor.chosen_subgoal_gone`. The same when the teacher
switches the setting off; the choice stays stored and counts again if the
setting comes back. When the class list cannot be read, a choice that is
stored is followed. The setting is read at a walk, only for a student with
a stored choice, and once per visit of the Leerpad; it is not polled.

### 1.8 What this section deliberately does not address

- **Picking the next question after the first.** "Which LO next, given
  belief just updated?" is section 2.1. The entry algorithm above
  produces only the first question of a session/subgoal.
- **Multi-LO questions.** Whether the conductor ever picks two LOs to
  probe in one question (cheaper coverage) is deferred to section 2.4.
- **The full type-by-kind acceptable-set table.** Cold-start defaults
  are committed; the rest is section 2.2.
- **What happens when an LO has no acceptable types** (empty
  intersection of "kind is X" and "type is appropriate"). Edge case;
  section 7.

---

## Section 2: Per-question decisions during practice

After the first question, every subsequent question runs through the
same four-step decision: which LO, which type, which difficulty,
single- or multi-LO. The section 1 entry algorithm picked the first
question; this section picks every question after that.

### 2.1 Which LO to probe next

Every LO of the subgoal is *mastered* (4.1), *stuck* (4.4) or, neither
of the two, *open*. In this order (#399):

1. **Open before stuck.** A stuck LO is a candidate only when every
   unmastered LO is stuck.
2. **No open LO waits too long.** One that would otherwise wait longer
   than `openLoMaxWait` (6) questions on other LOs goes first, whatever
   its mean.
3. Else the **lowest belief mean**, with `weight` as tiebreaker (higher
   weight wins on near-equal means).

A recency guard holds in every step.

**Why not the lowest mean alone (#399).** That was the rule until
December 2026, and it let the weak LOs crowd out the ones nearly done. A
student got 27 questions on a subgoal of five LOs: 18 went to the two
weakest, which ended up stuck, while an LO answered right the first time
was not asked again for 15 questions. The stuck ones no longer held the
subgoal back; the three others each needed one right answer, and the next
question went to a stuck one again. Lowest mean first stays the rule
within the open LOs: a weak LO needs the practice.

**A stuck LO is not dropped.** It gets its turn when nothing else is left
in the subgoal, and the recheck slot (2.6) brings it back after the
advance: a week later, a notch lower first. An answer on another LO can
also lift its mean over 0.6; then it is open again.

**The wait** is the number of questions answered on other LOs of the
subgoal since the last one on this LO; for an LO never asked, all of them.

- **What counts** is an answered question with a target LO in this
  subgoal, right or wrong, with a fault (3.8) or not. Not a follow-up
  (6): the same oefening continued. Not a warm-up review (1.5) or a
  recheck (2.6) in between either: a question on another subgoal takes no
  turn from these LOs. It does not reset the count.
- **Across sessions.** The count is read from `turn_history` at the first
  plan on the subgoal (`TurnHistoryService.listAskedLoIds`), so a restart
  or a next lesson goes on where it was, and it is kept in memory from
  there. When the read fails it starts at the session.
- **Several at once.** One question serves one LO, so the LO that waited
  longest goes first (on a tie the lowest mean), and it goes early enough
  for the ones behind it: with the longest wait first, the LO at position
  `i` gets its turn after `i` more questions, and once that would be past
  the limit for any of them the first goes now. With up to seven open LOs
  no wait gets over 6; a subgoal has at most six LOs. With six, about one
  question in seven is left for the lowest mean.
- **Which LOs.** Every open one, an optional LO too. Not a stuck one.
  An LO that was mastered or stuck and is open again has waited since its
  last question like any other.

6 is the teacher's choice (2026-12-28).

**Recency guard, `K = 1`.** Don't probe the LO that was probed in the
immediately previous question, unless no other candidate exists. This
avoids hammering the same LO repeatedly on consecutive turns — bad
pedagogy and bad evidence policy. Two wrongs in a row on the same LO
doesn't tell us more than one wrong; move on, come back later. The
exception since #399: the last open LO is asked twice in a row rather
than a stuck one in between.

`K = 1` over `K = 2`: variety is real but secondary to picking the
right LO. On small subgoals (3 LOs), `K = 2` would force a rigid
A → B → C → A cycle; `K = 1` lets the policy pick freely as long as it
doesn't repeat.

**`weight` as tiebreaker only.** The primary signal is belief; weight
breaks ties. A high-weight, slightly-stronger LO does not beat a
low-weight, much-weaker LO. Authoring experience may push us to a
stronger weighting later (e.g. `weight × (1 − mean)` as the sort key);
not now.

**Mastered LOs are skipped during practice.** Mastered is the four
conditions of 4.1, so since #279 an LO over the bar on fewer than two
right own questions, or on picks alone, is no mastered LO: it stays a
candidate until the questions it lacks are answered. They re-enter the
candidate pool only via decay (section 1.2), a new answer that takes
them under the bar, or the top-up of a mastered subgoal (section 1.3).
No within-session refresh of mastered LOs — that
conflicts with goal 3 ("don't poke at things they've shown they
handle"). Cross-session decay handles forgetting; mastered LOs that
later work keeps using are refreshed without being probed, by transfer
credit (3.7); mastered LOs of *earlier* subgoals that nothing refreshes
get one review question at the start of a session (1.5); LOs of earlier
subgoals the student left *without* mastering — since #275 of earlier
root goals too, stuck ones included, and stamps from before 1.1 on one
right own question — get an occasional recheck question (2.6).

**Every open LO is a candidate (#278).** Until formula 1.1 an LO
at `α + β ≥ cap − 2` was filtered out as "not practiceable": at the cap
one answer hardly moved the mean, and the saturated branch of the stuck
rule (4.4) was to mark it stuck. When every unmastered LO was saturated
but not stuck, the conductor fell back to the *highest* mean. In the
class data of the first three milestones that purgatory held 47 of the
73 core LOs without a stamp at μ 0.70–0.80: not stuck, not demonstrated, hardly ever
asked again, and the teacher counted them by hand. Since forgetting per
answer (3.4) the mean moves on every answer and the evidence stays far
under the cap, so the filter, the fallback and the saturated branch are
gone; an old doc at the cap shrinks below it at its next write.

**Convergence with curriculum order.** Early in a subgoal, "first
unmastered in order" (section 1) and "lowest mean unmastered" pick
different LOs because beliefs are sparse. After a few turns, every LO
has been touched and "lowest mean" effectively becomes "the one
they're stuck on" — same target the order rule would converge on.
The two rules agree in the limit; they differ in the early turns,
and "lowest mean" is the better fit there because it uses the data
the order rule throws away.

### 2.2 Which question type

Two parts: what types are *acceptable* for each LO kind, and how the
policy picks among them.

**Acceptable types per LO kind.**

| LO kind | Acceptable question types |
| --- | --- |
| `recall` | `mcQuestion`, `socraticQuestion` (short-answer style) |
| `apply` | `completeCode`, `writeCode` |
| `predict` | `mcQuestion`, `explainCode`, `socraticQuestion` (predict style) |
| `reason` | `explainCode`, `socraticQuestion` (open-ended) |

Notes:

- `recall` excludes code-production types. Producing code isn't the
  right way to test "you know this fact."
- `apply` excludes `mcQuestion` and `explainCode`. To test "you can
  write a loop," they have to write one.
- `predict` and `reason` overlap on `explainCode` because both
  involve reading code. The LLM has to interpret the LO statement to
  pick the right framing — predict ("what will this output?") vs
  reason ("why does this work?").
- `socraticQuestion` appears in three of four kinds because the type
  is currently underdefined. Once the prompt is rewritten to a
  specific job, this table will narrow.

This table is a draft. Real revision happens when we rewrite the
question-type instruction prompts.

**Selection rule.**

```
1. Take the acceptable types for the target LO's kind.
   (#279) Without mcQuestion when a right pick can no longer bring an
   unmastered LO to its stamp, and the kind has another type (below).
2. Exclude the type of the previous question on this LO, if other types
   remain. That is the LO's stored `lastQuestionType` (#312), whatever
   was asked on other LOs in between and in whichever session.
3. If LO belief is weak (mean < 0.5), pick the gentlest remaining type
   (gentleness order from section 1.1).
4. Otherwise pick the type least-recently-used for this LO.
```

**No pick when a pick can no longer get the LO there (#279).** A right
multiple-choice answer weighs half (3.1), and the stamp wants a right own
question that was no pick (condition 4 of 4.1). Without this rule a
`recall` or `predict` LO, asked as multiple choice whenever the rotation
lands on its first type, would never be stamped. So for an LO that is not
mastered now (4.1) the conductor drops `mcQuestion` — `recall` gets
`socraticQuestion`, `predict` `explainCode` or `socraticQuestion` — once
the LO has its first right own answer (`ownQuestionsRight`; before it, a
pick is the gentle way in, as it was), when

1. **the right non-pick is missing**: no stamp, and none of the right own
   questions was no multiple choice — condition 4 can only be met by
   another type. The teacher's rule: "ontbreekt alleen de open vraag nog";
2. **picks cannot get there**: at the student's calibration a run of right
   picks never reaches conditions 1 and 2. With forgetting (3.4) a steady
   pick at home holds the evidence under `2 + w / (1 − λ)`: 4 on easy,
   5.33 on medium, under 5.75; only on hard (6.67) do picks alone get over
   the bar. On easy and medium an LO stamped once that dipped under the
   bar — a weak positive from the side can do that to a just-stamped
   `(5.38, 1)` — would otherwise be asked picks that never take it back;
3. **the next right answer decides**: one right answer of another type
   would master the LO and a right pick would not. The bar shows that
   segment at 1 to go (4.5); the answer must count.

An LO without a doc, or with no right own question yet, keeps every type;
so does a mastered LO in the top-up of a mastered subgoal (1.3), with no
stamp at stake. Keeping every type is not "a pick every time": step 2
still rotates on the LO's previous type (#312), so a `recall` LO whose
last question was a pick — right or wrong — gets `socraticQuestion` next,
and a pick again after that while this rule allows one. The rule is `belief_math.needsNonMcqQuestion`. The same
filter applies to the recheck (2.6), and not to the warm-up review (1.5),
whose LO has its stamp.

**Where the previous type comes from (#312).** Step 2 reads
`lastQuestionType` on the LO's belief doc: the type of the last question
that had this LO as its target, written with the answer (part 2 §3), also
by a top-up (1.3), a warm-up review (1.5) or a recheck (2.6), and read
whether the LO is mastered now or not. It is not the type of the question
before this one: the recency guard (2.1) seldom asks an LO twice in a
row, so that question is nearly always on another LO. Reading it from
memory (as the code did until #312) left step 2 with nothing to exclude,
and every LO got the first type of its kind — an `apply` LO `completeCode`
every time. An LO without a doc, or with a doc no question ever targeted,
has no previous type: nothing is excluded. Steps 2 and 3 together mean an
`apply` LO under 0.5 that just got `completeCode` gets `writeCode`: the
gentlest of what remains.

Step 4 is approximated: only the last type is stored, so "least recently
used" is the first acceptable type that is not the last one. A kind with
two types left alternates (`apply`: `completeCode` ↔ `writeCode`;
`predict` once the pick is dropped: `explainCode` ↔ `socraticQuestion`).

The `mean < 0.5` threshold is the prior midpoint: the student has
shown net-negative evidence on this LO. That's the right moment to be
gentle.

**Cross-LO type variety** is a soft preference: when 2.2 has multiple
candidates remaining, prefer one that wasn't used in the last 2
questions overall. Cross-LO variety yields to per-LO rotation if they
conflict.

### 2.3 Which difficulty

**Default: read from the student's calibration.** Same as cold start.

**Override: drop one notch on this LO (the strike rule).** Two
strong-negative signals on this LO at the calibrated difficulty, with
no positive signal in between, triggers a one-notch drop *for this LO
only*. The student's overall calibration doesn't change; just this LO
gets gentler probing until it recovers. A second rule drops the same
notch after four attempts without a correct answer (below, #227).

Concretely, the conductor maintains a per-LO counter
`recentNegativesAtCalibrated`. The counter:

- Increments by 1 on a `(negative, strong)` signal whose answer was
  asked at the student's calibration *at the time of the answer*.
- Resets to 0 on any positive signal on this LO, at any difficulty
  and any strength.
- Is unchanged on `(negative, moderate)`, `(negative, weak)`,
  negatives at non-calibrated difficulties, neutrals, and signals
  on other LOs.

The notch-drop fires when, at plan time, both:

- `recentNegativesAtCalibrated >= 2` *and*
- The LO has never had a positive at calibrated-or-higher
  (`lastPositiveAtCalibratedAt is null`).

The second condition means: once a student has demonstrated this LO
at calibration, the system trusts that demonstration and stops
gating subsequent probes back to easy. Recovery from the gate is via
the counter reset on the next positive (any difficulty), not via the
ratchet.

Why strong-only counts as a strike: moderate and weak negatives are
the LLM grader's own way of saying "the answer was informative but
not clean" — a one-letter typo, partially-right reasoning, ambiguous
phrasing. Counting those would make the gate trip on noise. The
strong qualifier is what makes "two strikes" meaningful as evidence
that the difficulty is wrong for this student × this LO, rather than
just two unlucky questions.

Why two strikes and not one: one-strike fires on slip answers (typo,
momentary lapse). Two confirmed strong-negatives at calibration,
without an intervening positive, is the signal we need.

**Second override: four attempts without a correct answer (#227).**
The strike rule reads the grader's *signals*, and a run of "partial"
answers slips through it. In #227 a student got the same `completeCode`
LO nine times in 22 minutes on hard — six partial, three wrong, never
correct. The direct partials came with a positive on the asked LO
(moderate, once strong): each reset the strike counter, and the first
closed the `lastPositiveAtCalibratedAt` guard for good. Six of the nine
were follow-ups, which are no strike (6.2) and stay out of the
calibration window, and right answers on another LO in between kept the
window under the demotion bar (5.2). No rule lowered anything; the only
way out was a correct answer on hard. So a second rule counts answers,
not signals:

- **The rule.** After `notchDropAfterAttempts` = 4 attempts on the same
  LO in one session without a single fully correct answer, the next
  question on that LO is asked one notch below calibration — this LO
  only, like the strike rule.
- **An attempt** is a graded answer to a question whose target is that
  LO: the question itself (generated or from the bank, a multiple-choice
  pick graded by its key included, 2.7) and every follow-up on it (6),
  whose grade is integrated against the question's plan and so has the
  same target. Follow-ups count because the run in #227 was mostly
  follow-ups: a follow-up asks about the same LO with the student's own
  answer still in view, and not getting that right either says as much
  about the level as the question did. A **warm-up review or a recheck** (1.5, 2.6) is no attempt: one
  question on older material, where a miss says "forgotten" rather than
  "too hard" — the reason those answers stay out of the calibration
  window too (5.3); it is never notch-dropped itself (condition 3 of 4.1
  wants a positive at calibration); and its LO belongs to an earlier
  subgoal, which this session's planning (2.1) does not ask, so a count
  there could only ever leak onto an active LO with the same id. An
  incidental signal on the LO from a question about another LO is no
  attempt either way: nobody asked it.
- **Fully correct** means `overallQuality == correct` — the answer's
  verdict, whatever signal the grader filed with it. A `partial` is "not
  yet", as for promotion (5.1). This is what the strike rule cannot see.
- **Every level counts.** An answer to the lower question is an attempt
  too, so the drop holds until the first correct answer.
- **Release.** The first correct answer on the LO — at the lower level,
  or on a follow-up — ends the run: the count goes back to 0 and the
  next question on that LO is at calibration again, where mastery
  condition 3 is still to be met (4.3). Four more attempts without a
  correct one drop it again. There is no `lastPositiveAtCalibratedAt`
  guard, unlike the strike rule: in #227 that guard was closed by a
  partial.
- **Per session.** The count is in-flight conductor state, never
  persisted: a new session (`setTarget`, at every session start) starts
  every LO at 0. The pattern is a run inside one sitting; after a break
  the student gets a fresh go at calibration, and the strike counter and
  the calibration window carry the longer memory.
- **Same notch.** The drop is one notch below the calibration in force
  at plan time, as for the strike rule; a demotion in between does not
  reset the count. When both rules fire it is still one notch, never two.
- **Floor.** At `easy` there is no lower level: neither rule drops
  anything, and the count goes on without effect. A student stuck at
  easy is the stuck rule's business (4.4), and the teacher's (`noProgress`,
  8.2).
- **The lower question is an ordinary probe at the level asked.** Its
  answers weigh at that level (3.2) — a strong positive at medium is
  `2.0 × 1.0`, not the `× 1.4` of hard — and its `difficulty`, on the turn
  record and in the calibration window, is that level, so it filters out
  of the at-calibration set like the strike rule's (5.3). A positive on it
  sets `highestPositiveDifficulty` to the level asked and not
  `lastPositiveAtCalibratedAt` (4.3). From the bank it is served at the
  lower level (2.7).
- **On the record.** The turn says `selectionReason.notchDropFired:
  true`, as for the strike rule, and `notchDropRules` names which rule
  fired — `strongNegatives`, `attemptsWithoutCorrect`, or both (8.1). The
  field is omitted when no rule fired; older docs carry
  `notchDropFired` only.
- **The evaluation replay needs no change.** `tooling/evaluation`
  replays beliefs from each turn's logged signals, `difficulty` and
  `calibrationBefore`, which already say the level asked; it never
  re-decides a notch drop and does not read `selectionReason`
  (`NotchDropReplayTest`).

Why four (the teacher's choice, 2026-10-04): for a student who gets the
LO right half the time, four in a row without a correct one happens by
chance about once in sixteen runs; with follow-ups, four attempts are
often only two questions — the student in #227 had nine in 22 minutes.

**A stuck LO's return (#275).** The recheck slot (2.6) brings a stuck LO
(4.4) back one notch below the calibration first — at easy it stays easy
— and asks the questions after it in the same session at the
calibration. The lower question works as the two rules above do: weighed
at the level asked, out of the calibration window (every recheck is),
no `lastPositiveAtCalibratedAt`, `highestPositiveDifficulty` at the level
asked; the record says `notchDropFired: true` and `notchDropRules:
[stuckReturn]`. The two rules above do not apply to a recheck: they read
this session's attempts and the strike counter on the active subgoal.

**No upward override.** If belief on a target LO is high but not yet
mastered (e.g. mean 0.78, just below threshold), the policy does *not*
bump a notch above calibration. Two reasons:

1. Mastery declarations should be unambiguous. Bumping a notch to push
   over the threshold feels like a shortcut — passed on a question
   harder than the student normally handles.
2. The E.1 fix (section 4.3) requires evidence at the calibrated
   difficulty for mastery. Bumping a notch defeats that.

Calibration changes are slow and Bayesian (section 5). The right way to
push a strong student onto harder questions is to promote their
calibration, not to override it per-question.

### 2.4 Single-LO vs multi-LO targeting

**Default: single-LO targeting.** Every question targets exactly one
LO. The question generator focuses; the grader scores cleanly against
the target.

**Incidental multi-LO signals are accepted.** Per the part-3 LLM
contract, the grader may emit signals for non-target LOs based on
what the answer revealed. Those are consumed as ordinary evidence.
A `writeCode` question targeting `for_loop_structure` may reveal the
student handles `indentation_defines_block`; that signal lands in the
indentation LO's belief.

**But only the target is certified (#276, the narrow #257).** A signal
on another LO of the active subgoal is a direct write: the question's
difficulty and provenance in its weight, the strike counter (2.3), the
probe clock (2.6). It moves neither ratchet (`lastPositiveAtCalibratedAt`,
`highestPositiveDifficulty`, 4.3): the difficulty was chosen for the
target, so a hard loop exercise does not show `indentation_defines_block`
at hard. Mastery condition 3 for that LO waits for a question about it,
which 2.1 asks anyway — an LO not mastered stays in the selection. Until
#276 it moved both, and in the lesson time (3.2) two `moderate` side
mentions — 2 × 1.0 × 1.4 × 1.25 = 3.5 on hard — stamped an LO nobody
asked: 24 LOs in the week of 13–21 October.

**Cross-subgoal incidental signals reach the earlier LO too (#108,
#167).** The contract's scope for `loSignals` is the whole root goal,
and the grading instructions ask for a signal on an *earlier* subgoal's
LO when a mistake points to a gap there (a `print()` slip inside a loop
exercise). What the conductor does with it depends on its sign, because
the two are not equally trustworthy:

- **A positive is evidence.** It lands on that LO's own belief doc —
  created at the prior if the student was never probed on it (3.5) —
  with the grader's `strength`, treated as `medium` difficulty
  (multiplier 1.0), times provenance (3.2). The question's difficulty
  was set for the target LO, not this one — the same reasoning that
  keeps a transfer credit (3.7) and a follow-up signal (6.2) at
  `medium`. On a code answer the instructions route "correctly used" to
  `transferLOs`, so in practice this path is rare (an MCQ that shows a
  prerequisite is solid).
- **A neutral is not written at all (#204).** It carries no weight
  (3.1), and unlike a direct neutral it is no measurement either: nobody
  asked this LO, and the grader saw nothing either way. So no doc is
  created at the prior for an LO never probed (it stays "never probed",
  `neverProbedCount`), and an existing doc keeps its `lastUpdatedAt` —
  the clock that decides whether a once-mastered LO is stale enough for
  the warm-up review (1.5) and that `staleLoCount` on the grade proposal
  reads. Before #204 the neutral was written like a positive, and an old
  LO that later work only touched neutrally stayed out of the warm-up
  review for another 30 days on nothing new. It says even less than a
  negative, which writes nothing to the belief either. The signal is
  logged as declined (`conductor.signal_dropped`, reason `incidental
  neutral`) and stays on record under `loSignals`.
- **A negative is a prompt, not evidence (#167).** It is the least
  reliable verdict the system produces: inferred from an answer about
  something else, by a probe not designed for this LO. And it lands by
  definition on LOs the student has left behind — which the tutor no
  longer probes directly, so a debit here would never be contradicted.
  Before #167 it was applied like a positive, and one week of `input()`
  exercises took a six-times-demonstrated earlier LO from a mean of
  0.82 to 0.65 for good, eroding everything the belief steers (2.1
  question choice, 4.4 stuck detection, the progress bar) on the
  strength of a judgement nobody ever tested. Now it writes **nothing**
  to the belief: not `(α, β)`, not `lastUpdatedAt`. On a once-mastered
  LO (`everMastered`, 3.7) it sets `regressedAt` — kept if already set
  — which makes the LO due for the next session's warm-up review
  (1.5). That review is a direct probe at full weight: the measurement
  the negative asked for. On an LO never mastered nothing is written at
  all — no doc is created for an LO never probed, and a not-mastered LO
  is not review material; the signal is logged
  (`conductor.incidental_negative`).
- **Nothing certified:** a positive moves neither ratchet
  (`lastPositiveAtCalibratedAt`, `highestPositiveDifficulty`, 4.3), and
  leaves the notch-drop counter (2.3) and `lastQuestionType` alone.
  Mastery condition 3 therefore still needs a direct probe: an LO cannot
  be brought to mastery sideways, only confirmed in `(α, β)`. When such
  positives lift a belief over the bar with condition 3 still open, the
  recheck slot (2.6, #188) asks that direct probe.
- **No re-enrolment:** the other subgoal's cached `progress` is not
  recomputed, as for 1.5 and 3.7. The honest belief is on `lo_beliefs`,
  where the warm-up selection and the teacher drawer read it.
- **Once per LO per answer:** a `transferLOs` nomination on an LO that
  already took a signal — or a review flag — this turn is dropped (3.7).
  So is one on an LO the grader named neutral this turn (#204): the same
  answer cannot call the LO inconclusive and credit it.
- **Forward references are dropped and logged**, per the contract's
  scope check: only the active subgoal and subgoals *before* it in the
  root can receive a signal.

The turn record lists every applied signal with its `subgoalId` and
every LO flagged for review under `reviewFlags` (8.1), so both are
visible in the audit trail: a negative on an earlier LO appears in
`loSignals` and `reviewFlags`, never in `appliedSignals`; a neutral on
one only in `loSignals`.

**Deliberate multi-LO targeting is structurally allowed but not yet
triggered by any rule.** The `targetLOs` field is a list; nothing
prevents the policy from passing two LOs. We just don't have a
heuristic to invoke it. The conceptual case is two LOs that are hard
to probe separately ("use range()" and "iterate a fixed count" might
be one skill in practice). We'll know when that pattern shows up; for
now, single-target keeps evidence clean.

### 2.5 The per-question algorithm

After belief has been updated from the previous answer:

```
nextQuestion(subgoal, student, lastQuestionLOId):
    if recheck slot open:                          # 2.6
        recheck = pickRecheck(root, subgoal, student)
        if recheck: return recheck
    beliefs = read lo_beliefs for (student, subgoal), apply decay
    if every LO is mastered:
        return entry(subgoal, student)             # section 1.3 behaviour
    open = unmastered LOs that are not stuck       # 4.4, #399
    group = open, or the unmastered LOs when open is empty
    candidates = group, excluding lastQuestionLOId
    if candidates is empty:
        candidates = group             # relax recency guard
    target_lo = candidates sorted by (mean ascending, weight descending)[0]
    if open is non-empty:                          # the wait, 2.1, #399
        waiting = candidates sorted by (waited descending, mean ascending)
        if any waited(waiting[i]) + i >= openLoMaxWait:
            target_lo = waiting[0]
    type = pickType(target_lo, beliefs[target_lo])
    difficulty = student.calibration.difficulty
    if shouldDropNotch(target_lo, beliefs[target_lo]):   # either rule, one notch
        difficulty = oneStepDown(difficulty)
    return Question(targetLOs=[target_lo], type=type, difficulty=difficulty)
    # the host then serves it from the bank or generates it (2.7)

pickType(lo, belief):
    acceptable = acceptableTypes(lo.kind)    # from table
    # the LO's own previous type, from its doc (#312) — not the type of
    # the question before this one, which was mostly on another LO
    candidates = acceptable \ {belief.lastQuestionType}
    if candidates is empty:
        candidates = acceptable
    if belief.mean < 0.5:
        return gentlest(candidates)
    return first(candidates)    # least recently used, approximated (2.2)

shouldDropNotch(lo, belief):                       # 2.3; the rules that fire
    if calibration is easy: return []               # no lower level
    rules = []
    if belief.recentNegativesAtCalibrated >= 2
       and belief.lastPositiveAtCalibratedAt is null:
        rules += strongNegatives
    if attemptsWithoutCorrect[lo] >= 4:              # this session, #227
        rules += attemptsWithoutCorrect
    return rules
```

The previous type of an LO is `lastQuestionType` on its belief doc
(part 2 §3), written when the LO is the target of an answered question;
`lastQuestionLOId` is the conductor's in-memory recency guard (2.1). The
pseudocode glosses the per-type recency behind "least recently used":
only the last type is stored.

### 2.6 The recheck slot (#187, #188, #275)

2.1 only ever probes the active subgoal, and the warm-up review (1.5)
only LOs that were once mastered. An LO the student left behind *without*
the mastery stamp — its subgoal advanced on the other LOs, or on the
stuck rule (4.4) — was therefore never asked again, and the stamp the
grade reads (`firstMasteredAt`, 4.3; PUNTENFORMULE §2.2) could never be
earned: decay pulls a belief toward the prior, never over the bar. The
first report round showed the cost: ten of fifteen reports needed a
teacher adjustment for LOs at a mean of 0.74–0.80, asked on hard, then
left alone for 12–19 days while the student did well on later subgoals
(#187). The same round had the mirror case (#188): a belief at 0.93 with
the evidence at the cap, and not demonstrated — both direct questions on
it answered wrong, the mean lifted by 27 positives the grader saw in
scripts of the next subgoal. Those are evidence (2.4) but move no
ratchet, so condition 3 of 4.1 stayed open with nothing left to close
it. The recheck slot is that LO's way back: now and then, one direct
question on it in the middle of practice.

**What comes back since formula 1.1 (#275, with #247).** Until 1.1 the
slot reached only the earlier subgoals of the active root goal, and under
the bar only at μ 0.70–0.80. A stuck LO (4.4), at μ < 0.6, never came
back; once the student moved on to the next root goal, nothing of the
old one did; and a stamp from before 1.1 that fell on one right own
question was never looked at again. In the week of 13–21 October 35 LOs
of 22 finished subgoals stood on stuck, and on 23 September 70 core LOs
of the first milestone had no stamp. The teacher decided (2026-11-08):
stuck is "not now", not "never"; the open core LOs of a milestone come
back, of earlier root goals too, the milestone still open first; a thin
stamp from before 1.1 gets one check after a week and keeps its stamp.
The brake stays as it was. The student can also take a subgoal up again
themselves in the Leerpad (#280), so the app need not bring everything
back.

**The slot.** `planNext` checks it after the warm-up (1.5) and before
2.1's selection, when it is *open*: at session entry, and again once
`recheckSpacing` (5) ordinary questions have been fired since the last
question on another subgoal — a recheck or a warm-up review. Firing a
recheck or a warm-up closes it; so does a check that finds nothing due,
which keeps the belief read it needs to once per spacing instead of once
per question. Planning stays repeatable: a found recheck changes nothing
until the host fires it (`notePlannedQuestion`), like the warm-up's
session-start plan-and-discard. The spacing spreads a backlog through the
practice instead of stacking it; each candidate's own clock (below)
keeps the same LO from coming back every few questions. The question
after a right answer (below) is the one exception: it is not held by the
spacing.

**Candidates.** The LOs before the active subgoal in curriculum order:
the earlier subgoals of the active root and, since #275, every subgoal of
an earlier root goal (the roots in curriculum order, as the next-subgoal
walk reads them). A later subgoal would be a forward reference. An LO
needs a belief doc: one that was never asked or touched never came, so
nothing brings it back. Each rule is one branch of
`Conductor._recheckRuleFor` plus one `RecheckRule` value; the rules are
the only part that differs per case, everything else about the question
is shared. An LO gets the first rule that fits, in this order:

- **Open core LO (#275).** A core LO of a milestone
  (`Milestone.coreLoKeys`, PUNTENFORMULE §2.1: the Angoff set K) without
  a stamp (`everMastered` false, 3.7), under the bar (conditions 1 and 2
  of 4.1 not both met) and not stuck (4.4), at any mean: the near goal's
  window falls away for it, since with forgetting per answer (3.4, #278)
  its mean moves again — from (3, 3), μ 0.5, four right answers in a
  row at medium take it over the bar. No direct probe for `recheckAfter` (7 days), or never one
  (a doc that only side signals wrote); and good recent work (the brake,
  below).
- **Near goal (#187).** Not demonstrated; decayed mean in
  [`recheckMeanFloor`, `masteryMeanThreshold`) — 0.70 to 0.80, close
  enough that one or two good answers at the calibrated level can earn
  the stamp (with forgetting, 3.4, from 0.76 one right answer reaches
  0.799, so a low near goal takes two; and the stamp wants its two right
  own questions, 4.1); no *direct* probe for `recheckAfter`; and the
  student's recent work at their level is good: the calibration window
  (section 5, ten answers) is full and its level-weighted share of
  correct answers (`StudentCalibration.levelWeightedAccuracy`: a correct
  answer weighs the positive difficulty factor, anything else the
  negative one, as μ does since #169) is at least `recheckRecentAccuracy`
  (0.75). A student who is struggling now is not sent back to old
  material. This is the evaluation tooling's "fossil"
  (`tooling/evaluation/diagnostics.py`), which the teacher otherwise has
  to settle by hand at report time. Since #275 it covers what the open
  rule does not: an LO no milestone counts as core — an extension LO, or
  one of a subgoal no milestone has yet.
- **Unconfirmed (#188).** The belief says "known" — decayed mean and
  evidence meet the bar (`meetsMasteryMeanAndEvidence`, conditions 1 and
  2 of 4.1) — but no direct right answer backs it: no positive at
  calibration (`lastPositiveAtCalibratedAt` unset, condition 3 open), or
  no recorded level (`highestPositiveDifficulty` unset under a set
  calibrated-positive flag: an old client's doc, #165, where the grade
  can only guess the level), or — without a stamp — fewer than two right
  own questions behind it, one of them no pick (condition 4 of 4.1, #279:
  a belief a side signal lifted over the bar on one own question). And no
  direct probe for `recheckAfter` — or never one: an LO never asked
  directly is due at once. There is no recent-work gate: the belief
  already says the student has it; the question lets them show it. A
  right answer at the calibrated level sets the positive, the ratchet at
  the level asked (#164: the model records what was asked, never a
  guess) and — with 1, 2 and 4 met — the stamp. A wrong one debits the
  belief like any probe; the LO comes back at the next session (below),
  and a belief that dropped under the bar follows the open or near-goal
  rule from there.
- **Stuck (#275).** Stuck (4.4: at least `stuckOwnQuestionsMin` (6) own
  questions and μ under `stuckMeanCeiling` (0.6)) and no stamp. No direct
  probe for `recheckAfter`, and good recent work. Its first question
  comes a notch below the calibration (below).
- **Thin stamp (#275).** A stamp on fewer than two right own questions
  (`belief_math.isThinStamp`, by the counts of #279) — only a stamp from
  before 1.1 can be one, since 1.1 stamps on two. A doc without the counts
  is no thin stamp: its stamp came before they were kept, and the
  conductor leaves them missing (4.1) until the release fills them from
  `turn_history` (#281), so the old stamps do not all come back at once.
  One check question a week after its last direct probe (or at once,
  never asked directly), with good recent work; `thinCheckedAt` on the
  doc then says it had it. The stamp stays whatever the answer
  (PUNTENFORMULE §5).

**Order.** Among candidates:

1. **A milestone whose deadline has not passed first (#275)**: an LO of a
   subgoal of a milestone whose `dueAt` is still ahead — its report day
   counts, as the students work up to it that day. There a stamp still
   counts for the report; a stamp after the release counts for the
   learning, not for that report (PUNTENFORMULE §5). The rest after.
2. **Missed in an earlier session (#275)**: an LO whose last return was
   not answered right (below) — so it does come back in the next session.
3. Rule priority, in the order above.
4. The oldest direct probe — never asked directly first.
5. The highest decayed mean — the one closest to the stamp.

**The brake (#187; kept by #275).** At most one warm-up review at the
start of a session (1.5), and one recheck per `recheckSpacing` ordinary
oefeningen; the open, near-goal, stuck and thin rules only when the
student's recent work is good (`recheckRecentAccuracy`). The dose per
lesson hour was the one open question; the teacher kept the brake of
now.

The clock is the **last direct probe**, `lastProbedAt` on the belief doc
(part 2): set on every write that may move the ratchets — the target of a
question, or a signal on the LO while its own subgoal is active, a
neutral one included (3.1) — and
left alone by a follow-up (6.2), a positive from a later subgoal (2.4)
and a transfer credit (3.7). `lastUpdatedAt` cannot serve: an LO that
later work keeps touching from the side would read as freshly asked while
nobody asked it — exactly the LO most likely to pass now. A doc written
before the field existed reads `lastUpdatedAt` instead when the LO was
ever the target of a question (`lastQuestionType` set) — never earlier
than the real last probe, so an old doc is at worst due late, never
early — and a non-probe write on such a doc stores that reading, so its
own clock bump does not pass for a probe. The release can fill the field
from `turn_history` (`replay-beliefs`, #275). An LO never asked directly
has no clock: it is no near goal, and an unconfirmed or open one is due
at once. After a return that was not answered right, the next session
takes the place of the week (below).

**The question and its answer: like a warm-up.** The gentlest acceptable
type for the LO's kind at the student's calibrated difficulty, never
notch-dropped (condition 3 of 4.1 wants a positive at calibration) — and
no pick when a pick can no longer bring the LO to its stamp (2.2, #279):
a recheck is that LO's way to the stamp. **A stuck LO** (#275) is the
exception: its first question comes one notch below the calibration, at
easy it stays easy. That question works as a notch drop (2.3): out of the
calibration window like every recheck, and asked under the calibration it
sets no `lastPositiveAtCalibratedAt` — the questions after it are at the
calibration, where condition 3 is earned. The record says
`notchDropRules: [stuckReturn]` (8.1). From
here on a recheck is handled exactly like a warm-up review (1.5) — the
plan carries the other subgoal (`QuestionPlan.offSubgoal`) and every
consumer reads that: prompted and graded in that subgoal's context; the
target signal is a direct probe of that LO, decayed then updated with the
full weight, both ratchets, the counter, `lastQuestionType`, the probe
clock and — when the answer completes the four conditions of 4.1 — the
one-way stamp; no calibration window entry (5), no follow-up (6.3), no
cache write or advancement for either subgoal; a transfer nomination on
the target itself is dropped (3.7); other signals are incidental under
2.4. Right, wrong or neutral (3.1), the probe clock restarts. The chat
announces it (`recheck` notice, naming the old subgoal). Like a warm-up,
the question comes from the question bank whenever one fits (2.7).

**An earlier root goal (#275).** The grader gets the active root as its
scope (LLM_CONTRACT part 3). A question about another root's LO takes its
context along, as an extension of `offSubgoal`, not a new mechanism: the
plan names that root (`Recheck.root`, `QuestionPlan.offRoot`), `{goal}` in
the prompt is that root and `{subgoal}` its subgoal, and that one subgoal
joins the scope (`goal_scope_los` and the scope check), so the signal on
the asked LO is no `targetSignalLost` (8.2) and lands as a direct probe —
as for an earlier subgoal. Any other signal on that root is dropped as
`outsideActiveRoot`, as before, and so is a transfer nomination on it:
transfer credit (3.7) stays within the active root.

**After the answer (#275).**

- **Right** (`correct`), on an LO whose stamp is still to earn (every
  rule but the thin stamp) and that is not mastered after it: the next
  question is on that LO again, in the same session, not held by the
  spacing — at the calibration, never notch-dropped, of another type than
  the one before when the kind has one, announced as such
  (`recheckAgain` notice: "Nog een controlevraag over …: de vorige was
  juist."). So the two right own questions the stamp wants (4.1, #279)
  can fall in one session; without it a run of returns would take weeks.
  The run goes on while the answers are right and the LO is not mastered;
  once it ends, the spacing counts from its last question.
- **Not right** (`wrong` or `partial`): no question after it, and the LO
  comes back at the *next* session instead of after `recheckAfter` (or
  `warmUpStaleAfter` for a warm-up review, 1.5): the answer sets
  `returnWrongAt` on its doc, which makes it due at a later session
  whatever its clock, and first in the order above (under the open
  milestone). In this session it does not come back. The LO's next own
  question that is not such a miss clears it — a right return, or any
  question on its own subgoal.
- **A thin stamp's check**: one question. The stamp stays whatever the
  answer; `thinCheckedAt` marks it as checked, nothing follows, and
  `returnWrongAt` is not set.

**Audit.** The turn record (8.1) carries `isRecheck: true`, names the old
subgoal in `subgoalId`, the LO in `targetLOIds`, the subgoal the student
was practising in `activeSubgoalId`, and why the LO came back in
`recheckRule` (#275: `open`, `nearGoal`, `unconfirmed`, `stuck` or
`thin`), so the evaluation can tell them apart; `selectionReason` lists
the top candidates with the rule's `chosenReason`: `"recheck: open core
LO not asked for a week"`, `"recheck: near goal not asked for a week"`,
`"recheck: high belief not confirmed by a direct right answer"`,
`"recheck: stuck LO, a notch lower first"`, `"recheck: thin stamp from
before formula 1.1"`, and for the question after a right answer
`"recheck: again after a right answer"` (with the rule that brought the
LO back). The debug event `conductor.recheck_planned` carries the rule,
the mean, the days since the last direct probe, the recent accuracy, the
root of an earlier root's LO, whether its milestone is open and whether
it was missed — and `chained` for the question after a right answer.

**Adding a rule.** A new case adds its `RecheckRule` value and its
branch in `_recheckRuleFor`, its `chosenReason`, and its tests; the slot,
spacing, ordering, question, grading, notice and record are reused as
they are.

### 2.7 Where the question comes from: the question bank (#186)

2.1–2.3 (or 1.5, 2.6) decide *what* to ask: one target LO, of a subgoal,
with a type and a difficulty. A question the tutor generates is kept in
the question bank (the `questions` container, #185) when its first answer
is correct (below). Once the bank holds enough questions that fit a plan,
the question can come from there instead of a generation call: no wait, a
question that passed its first test, and — for multiple choice — no
tokens at all. The rule lives in `BankChoice`
(`lib/services/tutor/bank_choice.dart`); the tutor does the reads and
hands it what it found.

**What the bank keeps (#215).** The students do the weeding; the bank is
too big to review by hand, and how a question is answered says enough
about it:

- *A new question goes in only when its first answer is correct.* A
  generated question is stored at the first graded answer to it, not when
  it is asked, and only when that answer is `correct` — `partial` is not
  (as in `correctCount`; on a code question a partial answer often points
  at a question that is not clear-cut). A question left unanswered is not
  stored either. It is stored with its ask and that answer counted
  (`askedCount`, `answeredCount`, `correctCount` 1, `lastAskedAt` when it
  was asked, the feedback on a multiple-choice pick). When the bank already
  has the same generation — another student's correct answer stored it,
  also in the same instant (a 409 on the create) — the ask and the answer
  count on that doc, whatever the answer. Socratic questions are never
  stored: the bank does not serve them. Nor is a question whose first
  grader called it flawed (#374, 3.8), even when that answer was
  correct. The turn record names the
  question (`questionId`) either way: the id is a content hash, fixed once
  the question exists.
- *A question hides itself when too few answers are correct.* After an
  answer is counted, a question with at least
  `PolicyConstants.bankAutoHideMinAnswers` (10) graded answers —
  `answeredCount`, not `askedCount`: a question left unanswered says
  nothing about it — and less than `bankAutoHideMaxShare` (0.5) of them
  correct gets `status: hidden`, `hiddenBy: auto` and `hiddenAt`. Exactly
  half stays. A question the teacher shows again after that gets
  `keptByTeacher` and does not hide itself again; otherwise the next answer
  would hide it at once.
- *The teacher hides, shows again or deletes the rest* on the Questions
  page. Delete removes the doc: turn records keep its id, but nothing reads
  a question through them (the tutor uses the ids only to not ask a
  student the same question twice, `tooling/evaluation` only the turn
  record's own fields). The same generation, asked again later, gets the
  same id and has to pass its first answer again. There is no review step:
  a question in the bank is approved by being there.

Builds from before #215 store a question when it is asked and do not hide
one; once `MinimumVersion` keeps them out, every client follows the rules.
`tooling/question_bank/cleanup.py` brings the questions stored before in
line (a dry run first; it writes only with `--apply`, after a backup).

**What fits a plan.** A bank question that is active (not hidden), filed
under the plan's target subgoal — the active one, or the older one of a
warm-up or recheck — with the plan's target LO among its `targetLOIds`, the
plan's type (as the model returned it) and the plan's difficulty, in the
student's language (#117). A notch-dropped plan (2.3) takes a question of
the dropped level: levels are never mixed, so the evidence weighs what was
asked (3.2).

**What may be served.** Multiple choice, `completeCode`, `explainCode` and
`writeCode`. Socratic questions are not: an umbrella for dialogue openers
(1.1) that lean on the moment they were asked in. A multiple-choice question
needs an answer key that is one of its options (stored as option text,
since the options are shuffled) and that no grading ever contradicted or
called wrong (#198) — `graderDisagreesWithKey`, the warning on the
Questions page: a key the grader doubted is not one to grade by. No
question of any type that a grading called flawed itself (#374, 3.8,
`questionFlawedCount` with `questionFlawedAt`): the grader of an answer
said it is wrong, contradicts itself or leaves out what the answer depends
on; the Questions page warns about it first. Nor one
with two options that look the same in a tile (#254,
`MultipleChoice.hasLookAlikeOptions`: the same text but for whitespace at
the end of a line or empty lines at the end), which a fresh question would
have had merged or been asked again for.

**New to the student.** Never the same question twice for one student: not
one on their turn records (`questionId`, 8.1, read once per subgoal per
session), not one this session already put in front of them (answered or
not, generated or served), and not one they got first (`createdByUid`). A
question served and left unanswered in an earlier session can come back:
nothing was graded on it.

**The mix.** An ordinary question comes from the bank only when at least
**N** questions fit, may be served and are new (`QuestionBankMinimum` in
`config/global`, default `PolicyConstants.bankMinimum` = 8), and then with
chance **p** (`QuestionBankShare`, default `bankShare` = 0.5); otherwise it
is generated, and the bank grows with every one answered right first time.
So the bank fills per level, a level with fewer than N keeps generating,
and students do not all get the same few questions. Both knobs are set
from the Cosmos portal and can change per period without a build; p = 0
switches serving off (the bank still fills).
The dice are rolled before the bank is read — the same odds as rolling
after the count, and a plan the roll gives to generation costs no read.

**Warm-up reviews and rechecks come from the bank whenever they can.** A
warm-up review (1.5) or a recheck (2.6) takes a bank question as soon as one
fits, with no minimum and no roll (`bankMinimumOffSubgoal` = 1): one short
question on older material, which the bank has at once and for no tokens.
The mix is there against copying and for variety in a class; a question on
an LO each student reaches on their own schedule needs neither. The
question is still a direct probe of that LO at the calibrated level —
everything 1.5 and 2.6 say about grading it holds. p = 0 switches this off
too.

**Which one.** The least recently asked (`lastAskedAt` on the bank doc —
across the school, which during a lesson is the class), then the least
asked, then the id. With the options in random order (the handler shuffles
them; the UI draws the letters) and the mix, that is what keeps neighbours
from copying each other's answers.

**Put in front of the student like a generated one.** The same handler,
the same `notePlannedQuestion` (so the per-LO rotation, the recheck spacing
and the warm-up slot move exactly as for a generated question), the same
`recent_questions` line (#184). A generation call opens the exercise its
reply starts; a bank question opens its exercise itself, so a later grading
or hint call reads it as the exercise's own. The ask is counted on the bank
doc, and so is the graded answer — which can hide the question (above).

**A multiple-choice pick is graded from the key.** Right or wrong is known.
The target LO's signal is fixed — the key: `positive`/`strong`; any other
option: `negative`/`moderate` — and integrated exactly like a grader's
signal on a direct probe, a pick's included: a right pick weighs ×0.5
(3.1, #279), and counts as a right own question that was a pick (4.1): the plan's difficulty multiplier (3.2) and the
provenance, both ratchets and the stamp (4.3), the notch-drop counter
(2.3 — a moderate negative is no strike), `lastQuestionType`, the probe
clock, the calibration window (5), the cache and advancement (4.5); for a
warm-up or recheck, everything 1.5 and 2.6 say instead. No incidental
signals, no transfer nominations, and no follow-up (6.3): the same pick of
the same question gives the same evidence every time. The feedback text is
the grader's text for that option, kept in the bank (`optionFeedback`) the
first time a student picked it, shown in the colour it was written with.
When the bank has no text for the pick — or one whose verdict does not
match the key, or a stale one — one `mcqAnswer` grading call fetches it, on
the exercise's own exchange; the verdict and the signal still come from the
key, and the bank keeps the text for the next student ("the next time for
free"). A text for a pick that is not right says which option is right and
why (#305, LLM_CONTRACT "The answer key"), by content, not by letter, so it
reads true under any shuffle. One written before that rule
(`optionFeedback[].version` below `BankOptionFeedback.wrongPickVersion`)
is stale: it is not shown, the call writes it again and the new text
replaces it — once per question and wrong option. A text for the right
option never goes stale. That
call is told the key (`correct_option`, #197), as the grading call of a
pick on a fresh question is: the grader takes it as the intended answer
but judges the pick itself (LLM_CONTRACT "The answer key"), so a wrong key
can still be contradicted — the check below means something. If
the grader on that call judges the pick the other way, or says the key
itself is wrong (`keyDisputed`, #198 — the only sign of a wrong key when
the pick is another wrong option, on which grade and key agree), the key
is in doubt: the grader's grade stands for this turn, as for a fresh
question, and the bank records the contradiction, so the question is not
served again and the teacher sees it. Nor does the stand-alone export
(`tooling/curriculum/export_bundle.py`) ship one with a disputed key
(#384): the counter that says so stays home, and without it the
stand-alone app would serve the question. A key grade is not a grading
call: it stays out of the degraded-mode window (7.3).

**A pick of the disputed key does not count (#374).** When the grader says
the key is wrong and the student picked the very option the key names —
on a bank question or a fresh one — the student chose what the question
meant: the question had no right option, or one its author got wrong too.
No signal of that pick counts (3.8, `QuestionFault.keyPicked`); the turn
record says `keyPicked`, and the student is told the question had a
mistake and the answer does not count. A pick of another option under a
disputed key is the student's own and counts as graded.

**A code question from the bank is graded by the model**, as a fresh one
is: `submitCode` / `explainAnswer` on the exercise's own exchange, whose
first entry is the bank question; follow-ups as usual. A grader that calls
the question flawed (`questionFlawed`, #374, 3.8) is counted on the bank
doc, and the question is no longer served.

**The bank is best-effort.** It never breaks or delays an exercise: a
missing `questions` container, an error, or a bank or turn history that
does not answer within `kQuestionBankReadTimeout` (2 s) means the question
is generated as before; a missing container or a bank read that timed out
leaves the bank alone — reads and writes — for 10 minutes. A question
hidden or deleted while it is open at a student runs out that exercise;
after it, it is not chosen again (the bank is read afresh for every
question that may come from it), and the counts of a deleted one are not
written back.

**Audit.** The turn record (8.1) carries `questionId` as for any question,
`fromBank: true` for a served one and `gradedByKey: true` when the key
decided; a pick graded without a call has no `usage`. The debug recorder
logs `tutor.question_from_bank` (the question, how many were eligible) and
`tutor.bank_mcq_graded` (the pick, the key's verdict, the grader's quality
if a call was made, whether it disputed the key), and
`tutor.answer_key_disputed` whenever a grader says a key is wrong (#198),
on a bank question or a fresh one.

### 2.8 What this section deliberately does not address

- **How belief updates compute** (`(α, β)` arithmetic, weight
  conversions). Section 3.
- **When the subgoal is mastered** (the threshold and minimum-evidence
  rule). Section 4.
- **When the student's calibration promotes/demotes.** Section 5.
- **What happens after a wrong answer:** does the conductor immediately
  ask a follow-up, or move on? Section 6.
- **What `gentlest()` resolves to within an acceptable set.** The
  section 1.1 ordering applies, but the table in section 2.2 needs
  refinement when the question-type instruction prompts are
  rewritten.

---

## Section 3: Belief update mechanics

After the LLM grades an answer (per part 3), the conductor consumes
each `(loId, signal, strength)` tuple and updates the corresponding
`(α, β)` in the student's belief for that LO. This section specifies
the arithmetic.

### 3.1 Evidence weight table

The base weight per `(signal, strength)`:

| signal | strong | moderate | weak |
| --- | --- | --- | --- |
| `positive` | `α += 2.0` | `α += 1.0` | `α += 0.5` |
| `negative` | `β += 2.0` | `β += 1.0` | `β += 0.5` |
| `neutral` | (no weight) | (no weight) | (no weight) |

**Symmetric in positive/negative.** Asymmetry here would distort
calibration. The conductor's *base* weights stay symmetric; the
asymmetries it applies are by difficulty (3.2, #169), about the level
of the question relative to the student, and by question type, below.

**A right pick weighs half (#279, formula 1.1).** A positive signal of a
multiple-choice question is multiplied by
`PolicyConstants.multipleChoicePositiveFactor`, 0.5 — a `strong` pick
weighs as a `moderate` answer — whether the bank's key graded it (2.7,
always `strong`) or the grader, and for every positive of that turn, a
side signal on another LO (2.4) included. A negative weighs as before. A
follow-up on a multiple-choice question (6.2) is free text and weighs as
any follow-up; a transfer credit (3.7) is no signal of the turn. The
"right is less diagnostic on a guessable format" correction was meant to
live in the LLM contract, the grader emitting `moderate` or `weak` there.
It did not: of the right own answers since 2026-10-05, 437 of 440 on a
grader's multiple choice were `strong`, and all 120 from the key — a
clicked option weighed as much as a program the student wrote. The
factor lives in the conductor now (`signalDeltas(multipleChoice:)`), not
in the grader's instructions, and the turn record carries what a replay
needs to apply it (`questionType`, `isFollowUp`).

**`neutral` carries no weight, but it is written.** A neutral signal
means "the answer touched the LO but gave no clear evidence." Adding
`(α + 0.5, β + 0.5)` would inflate the evidence count without informing
belief — wrong. The LLM still emits `neutral` for grading honesty (per
part 3), and when grading fails on a `partial` answer the fallback
signal is `(neutral, weak)` (LLM contract). The conductor adds nothing to `(α, β)`
(`signalDeltas` returns zero), but a direct neutral — on the question's
target or on an LO of the active subgoal, in a follow-up too — goes
down the same write as any other signal, so it is a measurement without
weight:

- `(α, β)` are persisted decayed to now and `lastUpdatedAt = now` (3.3).
  Decay composes exactly, so the belief the next signal lands on is the
  same as without the neutral write.
- An LO without a doc gets one at the prior (3.5).
- A direct probe (the question's target, or a signal on an LO of the
  active subgoal; not a follow-up, 6.2) also sets `lastProbedAt = now`,
  the recheck clock (2.6), and `lastQuestionType` when it is the target.
  Every direct write, a follow-up's included, clears `regressedAt` (1.5,
  #112). The question was asked, whichever way the answer went.
- Neither ratchet nor the notch-drop counter moves (2.3, 4.3), and the
  mastery stamp cannot be set by it: decay only moves a belief toward
  the prior.
- The turn record lists it under `appliedSignals` with zero deltas (8.1).

Why a write and not a no-op: a recheck or warm-up answered only
partially was still asked. Without the clock bump the same LO would be
due again in the next free recheck slot. The evaluation replay
(`tooling/evaluation/rules.replay`) writes a neutral the same way since
rule set `eval4` (#202).

**A neutral from the side is not written (#204).** On an LO of an
earlier subgoal (2.4) nothing was asked, so there is no clock to
restart, and the grader saw nothing either way: no doc, no
`lastUpdatedAt`, nothing under `appliedSignals`. It is logged as a
declined signal (`conductor.signal_dropped`, reason `incidental
neutral`). Writing it, as the conductor did before #204, created a doc
for an LO nobody probed and made an old LO read as freshly updated to
the warm-up review (1.5) and to `staleLoCount` on the grade proposal.
The replay skips it since rule set `eval5`.

### 3.2 Difficulty modulation

Multiply the base weight by a difficulty factor — one for positives,
its mirror image for negatives (#169):

| Question difficulty | `positive` | `negative` |
| --- | --- | --- |
| `easy` | 0.6 | 1.4 |
| `medium` | 1.0 | 1.0 |
| `hard` | 1.4 | 0.6 |

A `correct` at hard is more diagnostic of mastery than a `correct` at
easy; a `wrong` at hard is *less* diagnostic of a gap than a `wrong`
at easy — a mistake above the level the milestone expects says little
about that level, a mistake below it says a lot. The consequence is a
**level-aware mean**: the same mastery bar (mean ≥ 0.8, 4.1) is ~90%
raw accuracy at easy, 80% at medium and ~63% at hard, and the stuck
ceilings (4.4) shift the same way. That is what keeps the calibration
ladder (5) from pushing a student out of mastery: a student promoted
at 76% on medium who then scores ~60% on hard keeps a mean of ~0.78.
Until #169 the factor was the same for both signs, so the mean was
plain accuracy at whatever level the ladder had parked the student —
40–75% by construction (5.1, 5.2) — and a well-calibrated student
probed long enough ended under the mastery bar by design.
(`PolicyConstants.positiveDifficultyMultiplier` /
`negativeDifficultyMultiplier`; `belief_math.signalDeltas` picks by
signal kind.)

For the grade formula (PUNTENFORMULE §2.5) the per-LO
`highestPositiveDifficulty` ratchet (4.3) still carries *which* level
was demonstrated — the mean says whether the bar at the student's own
level was met, not how high that bar was — so for now difficulty
counts twice there (a softer mean at hard, plus the `d` bonus);
PUNTENFORMULE keeps that deliberately until its part 2 is revised.

**E.1 interaction.** The lower easy-weight on positives is one of two
mechanisms that fix the "good student grinds easy answers to mastery"
problem (and the higher easy-weight on negatives makes each easy
mistake cost more, so easy-only mastery needs ~90% raw accuracy). The
multiplier alone caps how fast easy-only mastery can accrue: it takes
more easy-correct answers to reach the same evidence count as one
medium-correct. The second mechanism — requiring evidence at the
calibrated difficulty for mastery — lives in section 4.

**Provenance modulation (#100, PUNTENFORMULE §2.7).** A second
multiplier on the same base weight says *where* the answer was
produced:

| Provenance | Multiplier |
| --- | --- |
| `home` | 1.0 |
| `supervised` | `s` = 1.25 (`PolicyConstants.supervisedWeightFactor`) |

`supervised` means the answer was graded in the lesson time of the
student's class (#219): the moment, in the laptop's local time, falls in
one of the weekly lessons of the class on the student's account
(`config/classes`, #218), from 10 minutes before the lesson starts to 10
minutes after it ends. It is answered per student, per turn, by the
`SupervisionSource` the host consults before building the `GradedAnswer`
(`ScheduleSupervisionSource`). Where the student sits does not matter — no
network check, and a sick student practising at home during the lesson
counts as lesson time. Everything else is `home`: outside the lessons, a
student without a class, a class without lessons, or a timetable that
cannot be read (fail-safe: no extra weight). There is no manual toggle.
One exception is set per class, never per answer (#365): a class without
lesson hours whose oefeningen all count as lesson (`alwaysLesson` on its
entry in `config/classes`, a tick on the Classes page — the middenjury's
students always work at home). Every answer of its students is
`supervised`, at any moment; its stored lessons no longer count, and since
nothing is measured the source is not wired for it
(`SupervisionSource.isWiredFor`), so no supervised/home split reaches the
proposal pane or the justification prompt.
The factor is symmetric in
positive and negative (unlike difficulty since #169: provenance changes
how *hard* the evidence is, not which way it points), applies to follow-up signals
as well, and never drops below 1 — home evidence keeps full weight and
is confirmed or contradicted by later supervised work on the same LO.
Where it is clearly contradicted, the teacher sees a `provenanceGap`
event (8.2, #107); nothing about the weighting changes.
Before #219 the signal was to come from Anchor and every turn resolved to
`home`; no backfill is done, the grade proposal's supervised/home tally
and the evaluation tooling read those turns by the timetable instead. With
the timetable the factor bites on most oefeningen; the teacher kept it at
1.25 with home at 1.0 (2026-10-04) rather than renormalising. The value is
provisional until the period-1 shadow run (PUNTENFORMULE §4).

### 3.3 Decay

**Exponential decay, half-life 60 days.** Applied lazily on read.

```
elapsed_days = (now - lastUpdatedAt) in days
d = 0.5 ^ (elapsed_days / 60)
α_effective = 1 + (α - 1) × d
β_effective = 1 + (β - 1) × d
```

The `1 + (...) × d` form preserves the prior, so an LO untouched for
years drifts toward `(1, 1)` (uniform), not zero.

**Felt-right at the inflection points** for a 2-hour-a-week course
with holidays:

- 1 week between sessions: `d ≈ 0.92` — barely visible.
- 2 weeks (Christmas / Easter break): `d ≈ 0.85` — small drop.
- 10 weeks (summer): `d ≈ 0.31` — substantial. A `(10, 2)` LO becomes
  `(3.79, 1.31)`; mean drops from 0.83 to 0.74. Just below threshold.
- 6 months: `d ≈ 0.10` — near-uniform; student starts mostly fresh.

**On read.** The conductor reads `lo_beliefs[id]`, computes elapsed,
applies decay, uses decayed values for decisions. **On write after
update**, the persisted values are post-decay-then-post-update — so
the next read doesn't double-decay. `lastUpdatedAt` is bumped to
`now` on every write.

No background job. Decay is part of the read path.

### 3.4 Forgetting per answer and the evidence cap

**Forgetting, λ = 0.7 (#278, formula 1.1).** Before new evidence
lands, what the LO holds above the prior shrinks by a fixed factor,
then the evidence is added:

```
applyEvidence(α, β, w_α, w_β, mastered):
    if w_α + w_β == 0: return (α, β)        // a neutral forgets nothing
    forgotten = capThenAdd(1 + (α - 1) × λ, 1 + (β - 1) × λ, w_α, w_β)
    if mastered and w_β == 0 and not meetsMeanAndEvidence(forgotten):
        return capThenAdd(α, β, w_α, w_β)   // the mastery guard (#311)
    return forgotten

capThenAdd(α, β, w_α, w_β):
    if α + β + w_α + w_β > CAP:             // the cap, a backstop
        excess_capacity = CAP - 2 - w_α - w_β   // 2 = prior contribution
        existing_excess = α + β - 2
        scale = excess_capacity / existing_excess
        α = 1 + (α - 1) × scale
        β = 1 + (β - 1) × scale
    return (α + w_α, β + w_β)
```

On every write that carries weight: the question's own signal, a
follow-up (6.2), a side signal (2.4), a transfer credit (3.7).
Symmetric in right and wrong, so the first answers weigh less the more
answers follow — the teacher's wish: "de eerste antwoorden hebben nog
niet zoveel impact, zowel de goede als de foute". The mean was in
effect the average of every answer, which assumes the student was
equally good all along; a student who learns is not. Five wrong and
then four right is "has it now", not "can do it 45% of the time".
Decay in time (3.3) stays as it was; forgetting is per answer, decay
per day.

Strong answers on medium at home, μ after the series:

| series | cap of 20 (until #278) | λ = 0.7 |
| --- | --- | --- |
| right, right, right (new LO) | 0.88, mastered at the 2nd | 0.84, mastered at the 3rd |
| W W R W R R W R R R | 0.59 (stuck at the 9th, #245) | 0.75 |
| 6 wrong, then 4 right | 0.42 | 0.72 |
| 12 wrong, then 4 right | 0.39 | 0.70 |
| 20 × alternating | 0.48 | 0.43 |
| 10 right, then 1 wrong | 0.85 | 0.65 |

- **A new LO needs three right answers at home on medium, not two**
  (4.1): the evidence grows slower, so 5.75 falls at the third. On
  hard, and in the lesson time, two still do it.
- **After many wrong answers the road to the stamp is bounded**,
  however long the history.
- **Alternating right and wrong stays around 0.45**: no stamp from
  volume alone.
- **μ moves more.** The stamp stays (one-way, 4.3), but the conductor
  asks the LO again when it falls under the bar — which only a wrong
  answer or decay in time does (the mastery guard, below).

**The evidence stays bounded**: a steady weight `w` converges to
`α + β = 2 + w / (1 − λ)`, at most 13.7 for the heaviest answer
(strong, hard, in the lesson time: 3.5). Two consequences. A weight
under `(5.75 − 2) × (1 − λ)` = 1.125 cannot carry an LO to the
evidence bar of mastery (4.1) on its own: a weak signal, a moderate one
on medium at home, a transfer credit (0.5). And a small positive on an
LO with much more evidence lowers the mean: the old answers fade faster
than the new one adds — a transfer credit on a `(7, 1)` LO leaves it at
`(5.7, 1)`.

**The mastery guard (#311): an answer that is not wrong never takes
mastery away.** That last consequence went further than meant on an LO
just over the bar. Three right answers on medium leave `(5.38, 1)`,
mastered; a right follow-up (0.5, 6.2) after forgetting leaves
`(4.07, 1) + 0.5`, evidence 5.57 — under 5.75, not mastered, so the LO
came back into the selection (2.1), was asked again, and the subgoal's
share fell after a right answer. In a session of the teacher's, twenty
right answers on hard gave 4 of 6 LOs, with the progress falling after
every right follow-up. In the class data of the first week of 1.1
(1068 oefeningen, 23 students) a mastered LO lost mastery 33 times on
an answer without a negative signal: 6 times on a follow-up, 20 times
on a transfer credit (3.7), 7 times on a positive from the side (2.4).

So a write without a negative on an LO that is mastered at that moment
(`isMastered` on its decayed belief, 4.1) is tried with forgetting
first. Would that leave it under condition 1 or 2 of 4.1 (the mean or
the evidence), the evidence is added without forgetting instead:
`(5.38, 1) + 0.5` = `(5.88, 1)`. It holds for every such write — the
LO's own question, a follow-up, a side signal, a signal on an earlier
subgoal's LO, a transfer credit. Everything else is as it was:

- **A negative forgets as ever.** A wrong answer on a mastered LO takes
  it under the bar as often as before (in the replay 10 or 11 times
  out of 12).
- **The road to mastery is unchanged.** The guard only acts on an LO
  that is mastered, so every answer before that forgets and counts as
  it did. An LO that is mastered has its stamp (4.3): no stamp moves,
  and neither does a grade.
- **Where forgetting leaves the LO mastered, it forgets.** The `(7, 1)`
  LO above still becomes `(5.7, 1)`. The evidence does not pile up: in
  the replay the median evidence of the mastered LOs was 9.29 with the
  guard, 9.43 without.

It is a rule of the belief, not a separate state in the conductor: the
selection, the progress and the Leerpad read the belief as before. The
teacher chose it on 2026-11-18 on a replay of the class data ("brede
C"). Considered and not chosen: a follow-up that never forgets (it
left 24 of the 33 cases, and moved stamps later for a student who
started with wrong answers, whose old wrongs then fade less); no
forgetting on any positive that is not the LO's own question (all 33
gone, but strong side signals then add up undiminished, the purgatory
#278 took away); the guard for the two light signals only (8 cases
left).

λ = 0.7 is the teacher's choice on the replay of #248 (2026-11-08): it
found 55 of the 68 LOs he had counted by hand in three evaluation
rounds (λ = 0.8: 51), left the proposals he had accepted alone (+0.4)
and cost no extra oefeningen against #276. Forgetting only on the LO's
own questions found fewer (50 of 68) and stamped more often on side
signals, which then keep adding up undiminished. Considered and not
chosen: a run-in, where the first ~5 answers count partly and then
everything in full — after thirty oefeningen old evidence weighs as
much as new again.

**The cap, `α + β ≤ 20`, stays as a backstop.** When new evidence would
push past it, existing evidence-above-prior shrinks proportionally to
make room. With forgetting a doc under the cap never reaches it again:
after the shrink the most it holds is `2 + 18 × 0.7` = 14.6, plus at
most 3.5. An old doc at the cap shrinks below it at its next write: a
capped `(18, 2)` (μ 0.9) receiving a strong negative becomes
`(12.9, 1.7) + (0, 2)` = `(12.9, 3.7)`, μ 0.78, where the cap alone made
it `(16.1, 3.89)`, μ 0.81.

Until #278 the cap was the only shrink. At the cap the mean hardly
moved: in the class data of the first three milestones 47 of the 73
core LOs without a stamp at μ 0.70–0.80 sat at `α + β ≥ 18`, out of
reach (2.1, 4.4), and from μ 0.60 a strong right answer at a time took
8 answers to the stamp, a moderate one 15.

### 3.5 Edge cases in the update step

- **Multiple signals on the same LO from one question.** Forbidden by
  the part-3 LLM contract (one signal per `(subgoalId, loId)` per
  question). Conductor doesn't need defensive logic.
- **Signal on a deleted LO** (teacher removed it between question
  generation and grading). Drop the signal, log. Already covered by
  part-3 validation.
- **Signal on an LO with no existing belief doc** (incidental signal
  on an LO the student has never been probed on before). Create the
  belief doc with prior `(α=1, β=1)`, `lastUpdatedAt = now`, then
  apply the update normally — a direct neutral too, which leaves the
  doc at the prior (3.1). Same code path; only the create-or-load
  step is special. A cross-subgoal *negative* is an exception (2.4,
  #167): it writes nothing, so no doc is created — a never-asked LO
  must not start life in debit on a verdict nobody will re-test. A
  cross-subgoal *neutral* is the other (2.4, #204): it writes nothing
  either, so an LO only ever named neutral from the side stays never
  probed. Only a cross-subgoal positive creates a doc from the side.

### 3.6 Worked example

Sanity check, medium student at home, "use if/else" subgoal, three
LOs. Every write that carries weight forgets first (3.4, λ = 0.7); decay
between the questions is left out.

State after the first five questions:

| LO | α | β | mean | evidence |
| --- | --- | --- | --- | --- |
| `predict_branch` | 5.38 | 1 | 0.84 | 6.38 |
| `write_if_only` | 2.4 | 2 | 0.55 | 4.4 |
| `write_if_else` | 1 | 1 | 0.50 | 2 |

`predict_branch` formally meets mastery (mean ≥ 0.8, evidence ≥ 5.75):
three strong positives at medium on its own `explainCode` questions —
`(3, 1)`, `(4.4, 1)`, `(5.38, 1)`; after two the evidence was 5.4. As
picks they would have weighed half (3.1, #279) and left it at
`(3.38, 1)`, and with no right non-pick it would not be mastered (4.1). `write_if_only` had a strong positive,
`(3, 1)`, then a moderate negative: forgotten to `(2.4, 1)`, `β += 1.0`.

**Q6: target `write_if_else`** (lowest mean unmastered), type
`completeCode`, difficulty medium.

Answer correct. LLM emits strong-positive on `write_if_else`,
moderate-positive on `predict_branch` (incidental).

- `write_if_else`: nothing to forget at the prior; `α += 2.0 × 1.0 =
  2.0` → `(3, 1)`, mean 0.75.
- `predict_branch`: forgotten to `(4.07, 1)`, `α += 1.0 × 1.0` →
  `(5.07, 1)`, mean 0.84, evidence 6.07. A weak positive here (0.5)
  would have left evidence 5.57, under the bar again (3.4).

**Q7: target `write_if_only`** (now lowest at 0.55), type `writeCode`
(least-recently-used), difficulty medium.

Answer wrong. Strong-negative.

- `write_if_only`: forgotten to `(1.98, 1.7)`, `β += 2.0 × 1.0` →
  `(1.98, 3.7)`, mean 0.35.

**Q8: target `write_if_else`** (`write_if_only` excluded by recency
guard; `write_if_else` is unmastered). Partly right; the grader's signal
is neutral, so nothing is added and nothing forgotten (3.1).

**Q9: target `write_if_only` again.** Wrong again. Strong-negative.

- `write_if_only`: forgotten to `(1.69, 2.89)`, `β += 2.0` →
  `(1.69, 4.89)`, mean 0.26.

Now two negatives at calibrated medium on this LO.

**Q10: target `write_if_only`** (recency guard relaxed; still lowest).
Notch-drop fires per section 2.3 → difficulty `easy`. Type rotates to
`completeCode`.

Answer correct. Strong-positive at easy: forgotten to `(1.48, 3.72)`,
`α += 2.0 × 0.6 = 1.2`.

- `write_if_only`: `(2.68, 3.72)`, mean 0.42.

Override releases (positive received). Next probe of `write_if_only`
goes back to medium.

The progression feels right: notch-drop fires after two strikes, easy
answers count for less than medium, mastery doesn't lock in too fast
or too slow.

### 3.7 Transfer credit (#101, PUNTENFORMULE §2.8)

Older LOs live on inside newer work: December's while-loop exercise
still uses September's `print()` and variables. When a *working*
solution to a later exercise correctly uses an LO the student mastered
earlier, that LO's belief gets a small positive update. This counters
the 60-day decay without re-quizzing old material, and it rewards
transfer — using a skill in a new context is a stronger demonstration
than answering a targeted question about it.

**The grader nominates, the conductor gates.** The grading response
carries one extra field, `transferLOs: [{subgoalId, loId}]` (LLM
contract, part 3): the goal-scope LOs from *other* subgoals that the
solution *correctly used in service of the task*. That phrasing is the
guard against padding code with gratuitous constructs to farm credit;
the small weight bounds the payoff anyway. The grader is not told which
LOs are mastered — it reports what the code demonstrates; the conductor
decides what counts. No hand-authored mapping, no Q-matrix.

A nominated LO earns credit only when **all** of these hold:

1. **The answer is `correct`.** A working solution is unambiguous
   evidence that the constructs in it still work. A `partial` or `wrong`
   answer gives *nothing* to older LOs through this path — not negative
   evidence (a nomination is never a blame assignment; spreading a
   failure across every old LO the code touched is unsolvable) and not
   positive evidence either. The evidence really is asymmetric. A gap
   the grader can actually *name* is a different thing: that is a
   `negative` in `loSignals` on the earlier LO, consumed under 2.4's
   cross-subgoal rule (#108).
2. **The turn is a primary probe, not a follow-up (6.2), and not a
   fallback turn (7.2).** Dialogue is not a solution, and a response
   whose primary signals failed validation is not trusted for extras.
3. **The LO is outside the active subgoal, and inside the active
   root.** LOs inside the subgoal already get ordinary incidental
   signals at full weight (2.4); a nomination there is dropped. So is one
   on another root's LO (#275): a recheck of an earlier root (2.6) puts
   that one subgoal in the grader's scope for its asked LO, not for a
   credit.
4. **The LO was ever mastered by direct probing.** An LO that was never
   directly probed — or probed but never mastered — cannot be brought
   to mastery sideways. Tracked by the one-way `firstMasteredAt` stamp on
   `lo_beliefs` (part 2), set the first time all four mastery
   conditions (4.1) hold after a write. Docs written before the stamp
   existed read as "mastered as of the last direct write" when their
   stored `(α, β)` meet conditions 1–2 and the calibrated-positive
   ratchet is set — and, on a doc that keeps the right own questions
   (#279), condition 4 too: such a doc was written by 1.1, which stamps
   in the write itself; one without the counts is from before 1.1 and is
   read by the rules of its day. The stamp is then written on the next
   update, dated to that write. Nothing is backfilled.

**Refresh-and-raise, small weight.** The credit is an ordinary
`(positive, weak)` signal treated as `medium` — the same footing as a
follow-up signal (6.2) — so it is `0.5 × s` on α, with `s` the
provenance multiplier (3.2). Applied to the *decayed* belief and
persisted with `lastUpdatedAt = now`: that bump is the "decay clock
reset", and the added α is the "raise". Chosen over merely resetting
the clock because transfer deserves reward, and kept small because
this mechanism counters decay, it does not establish mastery. Diminishing
returns come free from the Beta arithmetic: the more evidence an LO
already carries, the less each credit moves its mean.

**Nothing else on the old doc moves.** Neither ratchet — not
`lastPositiveAtCalibratedAt`, not `highestPositiveDifficulty` (4.3): the
exercise's difficulty was set for the target LO, not for the transferred
one, and a hard loop exercise must not certify `print()` at hard — nor
the notch-drop counter (2.3), nor `lastQuestionType`. The other subgoal's
cached `progress` is not recomputed: positive-only credit cannot lower
it. Credits do not enter the calibration window (section 5).

**Audit.** Every credit applied is listed on the turn record as
`transferCredits: [{subgoalId, loId, alphaDelta}]` (8.1), next to the
target's own `appliedSignals`; declined nominations are logged in the
debug recorder with the reason. `alphaDelta` is the credit itself since
#278; before, it was the change in α after the cap.

**Forgetting (3.4, #278).** A credit forgets first, like every write
that carries weight. Its weight (0.5 × s) is under what keeps an LO at
the evidence bar, so on an LO with much evidence it lowers the mean — a
`(7, 1)` LO becomes `(5.7, 1)`. Since #311 it never takes mastery away:
on an LO that is mastered now, where forgetting would leave it under
the bar, the credit is added without forgetting (the mastery guard,
3.4). An LO that decay took under the bar forgets as before, and many
credits in a row on it would settle at `(2.67, 1)` at home, μ 0.73.
What the credit refreshes is the clock: `lastUpdatedAt`, which keeps a
recurring LO out of the warm-up review. The stamp the grade reads stays
(4.3).

**Complement: warm-up review (1.5, #102).** LOs that naturally recur in
later work are refreshed here for free; LOs that nothing later builds on
are the review question's business. `firstMasteredAt` is the "once
mastered" signal both mechanisms share, and a credit's `lastUpdatedAt`
bump is what keeps a recurring LO out of the review pool. A credit does
not touch the review flag (`regressedAt`, 1.5, #112): since #167 only a
direct probe of the LO clears it — the incidental negative that set it
was never applied to the belief, so there is no "restored" state for a
credit to detect, and the question it raised is the review's to answer.
On a warm-up or recheck turn (1.5, 2.6) a nomination on its target
itself is dropped — it already took a direct signal; likewise a nomination on an LO that
took a cross-subgoal incidental signal, or a review flag, this turn
(2.4, #108, #167). Other nominations follow the rules above.

### 3.8 A question with a fault (#374)

A grade measures the student only if the question was sound. Two faults
are the question's, not the student's, and the student is not held to
them (`QuestionFault`, carried on `GradedAnswer.questionFault`):

- **`keyPicked`** — a multiple-choice pick of the answer key that the
  grader of the pick called wrong (`keyDisputed`, #198, 2.7). The student
  chose what the question meant. **No signal of the pick counts**,
  whichever way it was graded, and it earns no transfer credit (3.7).
- **`questionFlawed`** — the grader of an answer the student wrote said
  the question itself is wrong, contradicts itself or leaves out what the
  answer depends on (META `questionFlawed`, LLM contract "A flawed
  question", by a directive in code). **Its negatives do not count**,
  incidental ones (2.4) included; a positive counts, as what the answer
  showed all the same. A grader of a follow-up may set it too: then the
  follow-up's negatives are dropped.

A dropped signal is dropped before anything else reads it, with its
reason (`SignalDropReason.keyPicked` / `questionFlawed`, in
`turn_content.droppedSignals`, 8.1): no weight, no clock, no own question
(4.1), no ratchet, no review flag. It stays on the turn record's
`loSignals` — it is the grader's — so a replay can drop it again by the
record's flags (`keyPicked`, `questionFlawed`, 8.1).

An answer that was **not right** to a question with a fault
(`GradedAnswer.notRightOnFaultyQuestion`) also:

- is no attempt on its LO (2.3, #227): the counter of attempts without a
  correct answer neither rises nor resets;
- stays out of the calibration window (section 5): the level was not too
  high, the question was wrong;
- raises no number in the session bar (#325) — nothing was written;
- on a recheck (2.6), does not mark the LO missed for the session.

A right answer to a flawed question counts there as usual, and every
answer is still an oefening (#217): XP and the oefening count stay.

**What the student sees.** A notice after the feedback: for a picked
disputed key, that the question had a mistake and the answer does not
count; for a flawed question answered not right, that the exercise had a
mistake and what was not right does not count against them. Nothing after
a right answer: nothing was held against it.

**What the teacher sees.** A `questionFlawed` event (audit, 8.2) on the
turn, with the question's bank id. On a follow-up the flaw may be the
question's that started the chain, whose own signals were applied before
the follow-up's grader saw the gap: the event names that question
(`questionId`) and its turn (`chainStartId`), with `followUp: true`. The
app does not take back what that turn already wrote; the evaluation draft
lists every flagged oefening with the id to mark if it should not count
(`tooling/evaluation`, `markeer`, #342), and the replay drops what the
app dropped (rule set `eval13`, by `clientVersion`).

**The bank** (2.7) counts a flawed question (`questionFlawedCount`,
`questionFlawedAt`) and no longer serves it — on a follow-up, the question
that started the chain, when the bank has it, without counting the
follow-up as an answer to it. A new one its first grader calls flawed is
not stored, and the stand-alone export
(`tooling/curriculum/export_bundle.py`) leaves out one that was.

### 3.9 What this section deliberately does not address

- **The mastery decision** (when does an LO count as mastered, given
  the belief shape we just defined). Section 4.
- **The student's calibration update** (when does `easy/medium/hard`
  itself change). Section 5.
- **Per-question-type weight modulation beyond multiple choice.** A
  right pick weighs half since #279 (3.1); the other types weigh alike.
  Until #279 the guess correction was left to the LLM contract, and the
  grader did not apply it.

---

## Section 4: Subgoal mastery rules

When does an LO count as mastered? When does the *subgoal* count as
mastered? What if a student is genuinely stuck on one LO?

### 4.1 Per-LO mastery

An LO is mastered when **all four** conditions hold:

1. **Belief mean ≥ 0.8.** The conductor is confident the student has
   it.
2. **`α + β ≥ 5.75`.** That confidence is grounded in evidence beyond
   the prior, not just one signal: two right answers, not one. The most
   one answer can add is 3.5 (strong, hard, in the lesson time: 2.0 ×
   1.4 × 1.25), which takes the prior to evidence 5.5; two strong right
   answers on medium at home give 6, a hair less after the decay between
   them. Until #276 the bar was 4, and since #219 weighs the lesson time
   ×1.25 (3.2) one strong right answer on hard there was mastery on its
   own — μ 0.82, evidence 5.5 — where at home it leaves μ at 0.79 (4.5).
   57% of the stamps after 5 October fell on the first signal, against
   13% before. Since forgetting per answer (3.4, #278) the first answer
   shrinks before the second lands, so on medium at home a new LO takes
   three strong right answers (evidence 5.4 after two, 6.38 after three);
   on hard, or in the lesson time, two still do it. The bar did not move.
3. **At least one positive signal contributing to current belief was
   at the student's calibration *at the time of the answer*, or
   higher.** This is the E.1 fix (see 4.3).
4. **At least two own questions answered right, one of them no
   multiple choice (#279, formula 1.1).** An *own question* is a direct
   question with the LO as its target (4.4); *right* is a `correct`
   answer with a positive signal on the LO — a `partial` with a positive
   is not right — counted once per question. Since formula 1.1.3 (#326)
   an own question answered `partial` also counts as right when a
   follow-up on it is `correct` with a positive signal on the LO: the
   student finished the answer (6.2). A side signal (2.4), any other
   follow-up and a transfer credit (3.7) move `(α, β)` but count for
   neither. One rule decides what counts
   (`belief_math.countsAsRightOwnQuestion`). The conductor keeps both
   counts on the belief doc (`ownQuestionsRight`,
   `ownQuestionsRightNonMcq`, part 2; `masteryRightOwnQuestionsMin` 2,
   `masteryRightNonMcqQuestionsMin` 1).

All four are tunable constants (see the front-matter note on
constants).

**Why condition 4.** Of the 201 stamps since 21 October, 71 fell after a
single own question — 31 on that question, carried by side weight; 40 on
a later side signal or a transfer credit — and 83 rested, as own
questions, on multiple choice alone, 34 of them on one. The teacher
(2026-11-08): two multiple-choice questions are no achieved goal. It
absorbs the rest of #257: since #276 a side signal moves no ratchet, and
now it cannot carry the count either, so it can no longer give the
stamp. With the half-weight pick (3.1) and forgetting (3.4), the replay
put the cost at +17% oefeningen against #276 if every extra question is
answered right, nearer +23% at the 73% right of open questions in the
data. An LO that lacks its right own questions simply stays in the
selection (2.1), and the type rule of 2.2 asks the non-pick it needs.

**A missing count reads 0; a stamp that is there stays.** A doc from
before 1.1 has no counts: without a stamp, its LO earns its two right own
questions anew, unless the release fills them from `turn_history`
(#281). With a stamp, the LO met condition 4 when it was stamped, or was
stamped before it existed: it is mastered again on conditions 1–3 after
a dip (`belief_math.isMastered`), as before 1.1. Such a doc keeps its
counts missing — a count started at the release would read the old
stamp as a thin one (#275) — until the release fills them.

**Mastery is checked on every belief update.** No latching. If decay
or new negative evidence drops the belief below conditions 1 or 2,
the LO is unmastered again. (Condition 3 is satisfied by a timestamp
field; once set, it doesn't reset. Condition 4's counts only grow.)

### 4.2 Subgoal-level aggregation

A subgoal is mastered when **all non-optional LOs are either
mastered or stuck** (4.4).

Rejected: weighted-majority aggregation. The whole point of LO-level
granularity is to *not* let things slip through. A student with one
clearly-missing core LO shouldn't pass because they aced the others.

**Optional LOs.** The schema gains `optional: bool` (default `false`)
on the LO. Optional LOs are still probed for variety/coverage but
don't gate advancement. Use case: "nice to have" LOs the teacher
includes for completeness without making them blockers.

> Schema amendment: part 1 (curriculum data model) needs `optional`
> added to the LO field list. Default `false`.

**`weight` does not affect aggregation.** It influences LO selection
(section 2.1, as tiebreaker) but not mastery. Mastery is binary per LO;
aggregation is "all non-optional mastered or stuck." If a teacher
wants an LO to not gate advancement, that's `optional: true` —
cleaner than fractional weighting.

### 4.3 The E.1 fix (mastery requires calibrated-difficulty evidence)

Without this rule, the easy-grinder problem persists: a student
calibrated at `easy` (or one for whom the section 2.3 notch-drop
override fires repeatedly) can accumulate enough easy-correct
positive evidence to satisfy conditions 1 and 2 alone. The 0.6
difficulty multiplier (section 3.2) makes this slower but doesn't
prevent it.

**Condition 3** (4.1) closes the gap: the student must have
demonstrated this LO at calibrated-or-higher difficulty at least
once for mastery to stick.

**Tracking.** Add field `lastPositiveAtCalibratedAt: timestamp?` to
`lo_beliefs`. Set whenever a positive signal arrives at the student's
calibration *at the time of the answer*, or higher, on a question about
this LO — not from the side on another LO's question (2.4, #276).
Mastery condition 3 = field is non-null.

**Calibration changes don't invalidate old timestamps.** A student
who was at `medium` and got demoted to `easy` retains the meaning of
"once demonstrated at medium" — they did it, the calibration change
doesn't undo that fact. The interpretation is "did the student ever
demonstrate this LO at a non-easy level?" — a one-way ratchet for the
purposes of condition 3.

**The notch-drop override cannot bypass this.** A student whose
override (section 2.3) keeps firing on a specific LO at easy gets a
softer path through, but the override releases — the strike rule on a
positive signal, the attempts rule (#227) on a correct answer. The next
probe is at calibrated difficulty. Mastery requires demonstrating there.

**Three-level ratchet (#103, PUNTENFORMULE §2.5).** A second field,
`highestPositiveDifficulty: "easy" | "medium" | "hard" | absent`,
records the highest difficulty at which this LO ever earned a
positive signal — any strength, the difficulty *actually asked* (a
notch-dropped probe at easy counts as easy), absolute rather than
relative to the calibration in force. It only ever rises: a later
positive at a lower difficulty leaves it, and calibration shifts never
touch it. Negatives, neutrals and follow-up grading (6.2) leave it
alone, exactly like `lastPositiveAtCalibratedAt`. So does transfer
credit (3.7): a credit is not a probe of the LO at any difficulty, so
neither ratchet moves — only a direct, non-follow-up positive on the LO
itself, as the question's target (2.4, #276), is ratchet-worthy. A warm-up review or recheck positive (1.5,
2.6) *is* one: the question was generated for that LO at a difficulty
chosen for it, so
both ratchets move exactly as on an active-subgoal probe. The conductor does
not read it — mastery condition 3 stays on the calibration-relative
timestamp — it exists for the grade formula, where it is the only
signal that can tell medium from hard. Docs written before the field
existed stay absent, in the model and on disk (#164): the reading rule —
`medium` when `lastPositiveAtCalibratedAt` is set (the old flag's
documented "ever demonstrated at non-easy" meaning), absent otherwise —
lives in the grade formula's reader alone, so a guess is never written
back as if it had been measured, and the next positive records the level
actually asked; nothing is backfilled.

**Mastery stamp (#101).** A third field, `firstMasteredAt`, records
when the LO first met all the conditions after a belief write — four
since #279. One-way:
decay and later negatives unmaster the LO (4.1, no latching) but never
clear the stamp, which answers a different question — "was this ever
mastered by direct probing?" — the gate for transfer credit (3.7) and,
since #168, what the grade formula reads as "mastered" (PUNTENFORMULE
§2.2: the belief steers the teaching, the stamp steers the grade). Set in
the same write that first satisfies the conditions; nothing is
backfilled (3.7 says how older docs are read by the conductor; the grade
applies no such fallback).

### 4.4 The stuck rule (advancing despite a missed LO)

A student is stuck on one LO. Belief plateaus around mean 0.4 with
plenty of evidence. Other LOs in the subgoal are all mastered.

Pure "never advance until everything is mastered" traps real
students who get genuinely stuck on specific things, damaging
motivation and burning the calibration system. Pure "advance after
N attempts" treats unmastered as mastered, which it isn't.

**Compound rule, in own questions (#278):** an LO is *stuck* when it
got **at least 6 own questions** AND its mean is < 0.6. A subgoal
advances when all non-optional LOs are either **mastered or stuck**.

An *own question* is a direct question with the LO as its target: an
ordinary question on the active subgoal, or a warm-up review (1.5) or
recheck (2.6) of it. Not a follow-up (6.2), and not a signal on the LO
from a question about another one (2.4). One per question, whichever
way the answer went, a neutral included; a question whose signal on its
LO was lost (#225, 8.2) never reaches the doc and is not counted. The
conductor keeps the count on the belief doc (`ownQuestions`,
`stuckOwnQuestionsMin`); a doc from before formula 1.1 has none and
reads 0, so its LO is stuck only after six new own questions.

Numbers:

- **6 own questions** is the "tried enough" threshold, the teacher's
  choice (2026-11-08): the attempts rule (2.3, #227) asks a notch lower
  after four attempts without a right answer, and six leaves two
  questions at that level.
- mean < 0.6 is "still not getting it." Above 0.6 is on the upswing —
  keep probing. The mean reads the level (3.2): at hard 0.6 is about 39%
  raw, at easy about 78%.

**Why in questions.** Until #278 the rule was `α + β ≥ 10` (8 until
#276) AND mean < 0.6, with a second, saturated branch: `α + β ≥ 18`
AND mean < 0.75, for an LO stuck at the cap where the cap-then-shrink
rule made the mean too slow to move. With forgetting per answer (3.4)
the evidence stays bounded, so `α + β` no longer says how often the
student tried, and nothing saturates. The evidence rule also wrote
students off while they were getting it (#245): on the series wrong,
wrong, right, wrong, right, right, wrong, right, right, right the old
rule made the LO stuck at the ninth answer, μ 0.55 on evidence 20, and
around 40% of the stuck-advances in the class came after at least two
right answers in a row. With forgetting μ ends that series at 0.75.

**Stuck is computed live, not stored.** Every mastery check evaluates
each LO as `mastered | stuck | neither` (open) from the decayed mean and
the stored count. No flag. The count only grows, so an LO leaves stuck
when its mean climbs back to 0.6 — with forgetting a few right answers
do that — and decay alone, which pulls the mean toward 0.5, does not.

**A stuck LO waits for the open ones (#399).** While the subgoal has an
open LO — one that is neither mastered nor stuck — the next question is
on that one (2.1). The open LOs are what holds the subgoal back; more
questions on the stuck one, whose mean is mostly the lowest, only put off
the advance. Once every other LO is mastered the subgoal advances; when
all that is left is stuck and none is mastered, the stuck ones are asked
again (7.7).

**Stuck is "not now", not "never" (#275).** Once its subgoal advanced, a
stuck LO comes back as a recheck (2.6): a week after its last direct
probe, when the student's recent work is good, a notch lower first (2.3);
a right answer brings the next question on it in the same session, at the
calibration, a wrong one brings it back at the next session. Until #275
nothing brought it back: a stuck LO stood under the near goal's window
for good.

**No message at the advance; the real state in the bar (#325).** The
advance itself says nothing to the student: no "you didn't really master
this but we're moving on" message. But the state is not hidden. Until
#325 a stuck LO looked full in the bar (4.5), as the advance it allows
looks normal; the teacher (2026-11-20) reversed that. In the lesson of
that day a student answered right and the bar did not move: one LO was
stuck at the session start, so its segment was full, the subgoal could
not advance on four other open LOs, and the app asked the stuck LO 12 of
26 oefeningen — climbing from μ 0.19 past 0.6, where it was no longer
stuck — while its segment, full, stayed full. (Since #399 the open LOs
would have had those questions.) Correct information
frustrates less than a bar that disagrees with the questions, the
student already sees the stamps per subgoal in the Leerpad (#243), and
demotivation by a goal not reached does not show in practice. So a
stuck LO's segment shows the right answers it still needs, like any
other, and a subgoal that advances with one closes on a segment that is
not full; the LO comes back as a recheck (2.6, #275). Teacher-side
surfacing is for section 8.

**Teacher visibility (see section 8).** A subgoal advancing
with one or more stuck LOs is a real gap in the student's
knowledge — strong signal for the teacher dashboard. Stronger than
the audit-trail signal in 4.5.

### 4.5 Mastery checks and advancement flow

After every answer:

```
on_answer_processed():
    update beliefs for affected LOs    # section 3
    for each affected lo:
        recompute mastered status      # 4.1
    recompute subgoal mastered status   # 4.2 (using 4.4 stuck rule)
    if subgoal is mastered:
        advance()
```

Advancement:

- The subgoal's `progress` doc is stamped `advancedAt` (#161). Its
  cached fraction is *not* forced to 1.0: it stays the share of
  non-optional LOs actually mastered, so a stuck-advance (4.4) leaves
  the bar honestly below 100% — the same gap the grade formula sees
  per LO. The next-subgoal walk skips on the stamp, not on the
  fraction (a doc written before #161 carries "finished" only as
  `progress == 1.0`, and still counts).
- The conductor selects the next unmastered subgoal in curriculum
  order — for a student who chose a subgoal freely, the next one from
  there on (1.7).
- Any preference the student entered the old subgoal with goes first:
  the preferred root *and* the preferred child, as soon as either is
  set (#225). The walk sets the selection, and the active root and
  subgoal read a preference over it, so one left behind shadows what
  the walk chose. "Verder" in the leerpad prefers only a root; until
  #225 only a preferred child cleared both, and after the last subgoal
  of that root the student landed on the next root's first subgoal
  with the *old* root still active. The grader's scope (LLM_CONTRACT
  part 3) and the signal check then stayed on the old root, and every
  signal on the asked LO was dropped — oefening after oefening, until
  the app restarted. A session start does the same with the root that
  "Verder" prefers when its walk lands under another one (#400): a
  subgoal chosen freely, or stored from another computer, need not be
  under that card. A signal on the asked LO that still falls outside
  the scope is recorded as `targetSignalLost` (8.2).
- The next question targets the new subgoal's first LO using the
  cold-start path (section 1.1) — fresh subgoal has no beliefs yet.
- The subgoal-completion event fires (existing splash/celebration UI
  hooks).

**Cascading auto-skip cap: 1.** If the next subgoal is also already
mastered (data inconsistency, prior LO sharing across subgoals via
some future mechanism, or restored beliefs from migration), the
conductor advances past it once. If a *second* consecutive subgoal
would also auto-skip, the conductor stops and presents that subgoal
to the student.

**Audit trail when the cascade halts.** The cascade-stop is a "data
looks weird, teacher might want to know" event, not "student in
trouble." Log to the student's record for teacher audit. Passive
surfacing — the student experience is fine. (Section 8 details.)

**The bar in the session shows the real state per LO, not the cached
share (#230, #325).** The cached fraction above is what the teacher's
overview, the report and the XP read, and it stays exactly that. The
Leerpad counts the `firstMasteredAt` stamps instead, the reading the
grade uses (#243): "3 of 4 demonstrated" per subgoal, its bar that
share, the root's the average over its non-optional subgoals; the check
marks and the active root still come from the progress docs. The bar the
student watches while practising — under the subgoal in the objective
banner, and the 2px line at the top of the window — shows instead one
segment per non-optional LO of the active subgoal (an optional LO gets
none). It is only the display: the belief, the selection, the formula
and the grade read none of it.

- **The count.** Each segment shows how many right answers its LO still
  needs to be mastered (`lo_display.rightAnswersToGo`): 0 when it is
  mastered now (the four conditions of 4.1, `belief_math.isMastered`).
  Counted as the student would get them: each a `(positive, strong)`
  at the home factor (×1.0, the lower bound), no pick, applied to the
  decayed `(α, β)` as every answer is — forgetting, then the cap (3.4)
  — and counting as a right own question (condition 4, #279). The first
  at the level the app would ask the LO at now — a notch lower while a
  rule of 2.3 drops it — every next one at the calibration, since a
  right answer releases the drop; condition 3 wants one of them at the
  calibration. A stamp waives condition 4, as in `isMastered`. From the
  prior that is 2 right answers on hard, 3 on medium and 8 on easy
  (#278). One to go is what #230 showed as half.
- **The fill** follows the count: the share of the way a new LO has to
  go at the student's level that is behind it (`loSegmentFill`), so a
  new LO starts empty and every right answer fills a step — on medium
  ⅓ per answer, on hard ½, on easy ⅛ — and 0 to go is full. Further than
  a new LO, after wrong answers, is empty. The number stands in the
  segment, drawn so it reads on the fill and on the empty part. The 2px
  line is the mean of the fills, without numbers.
- **Stuck is not full** (4.4): a stuck LO shows its count like any
  other.
- **The stamp apart.** An LO with `firstMasteredAt` carries a tick of
  its own, which stays when its fill drops: the stamp the grade and the
  Leerpad read never goes away, the belief can.
- **The marker.** The segment of the LO of the question on screen is
  framed, from the moment the question is fired (`notePlannedQuestion`)
  until the next one; a follow-up keeps it. A warm-up review or a
  recheck (1.5, 2.6) is about another subgoal: no frame.
- **The popup.** Hovering or tapping a segment shows the LO's "Je kan
  …" sentence in the app language (the Dutch one when it has no
  translation), the count in words ("nog 2 juiste antwoorden",
  "beheerst"), "aangetoond" when it carries the stamp, why the count
  went up when it did, and that the exercise on screen is about it.
  Hovering between the segments, and the screen-reader label of the bar,
  give the whole subgoal: "2 van 5 onderdelen beheerst, nog 6 juiste
  antwoorden". Each segment has its own screen-reader label, the popup's
  text.

**The count follows the belief, both ways.** Nothing holds a segment any
more (until #325 full stayed full, and half was held against a negative
from the side). After a wrong answer, a negative from the side or decay
between two sessions the segment shows what the belief says, also when
it was full. It goes up for a reason, and the popup names it:

- **not right**: the question on the LO itself was not answered right
  (a `partial` included), or carried a negative on it;
- **the follow-up** (#361): a follow-up on the LO was not answered right
  (a `partial` included), or carried a negative on it. When the own
  question it follows counted as right — answered right (#279), or
  finished right in a follow-up before it (#326, 6.2) — the popup adds
  that this right answer keeps counting: it stays a right own question
  (4.1 condition 4), only the belief went down. The conductor keeps the
  chain's right own question for this, next to the partial one #326
  keeps; any answer that is no follow-up starts a new chain. Until #361 a
  follow-up gave the reason of the question itself: in the lesson of
  2026-12-02 a student whose number went back up after a right answer
  and a small mistake in its follow-up read "after an answer that was not
  right" as his right answer no longer counting. Since #372 a right
  answer gets no follow-up (6.3, condition 7), and both ways to count as
  right end in a `correct` grade, so in the app the added line no longer
  comes up; the conductor keeps the rule for a follow-up it is handed
  after one, as the gate is the TutorService's;
- **another question**: a negative on the LO from a question about
  another one (2.4), a warm-up review or a recheck included;
- **a lower level**: the student's calibration went down (5.2), or a
  rule of 2.3 now asks the LO a notch lower. A right answer weighs less
  there.

Without one of them the count does not go up: an answer that is not
wrong never sets it back. Forgetting can do that on its own — a light
right answer (a weak signal, a follow-up at 0.5, a pick at easy) adds
less than forgetting takes from an LO with much evidence, as it could
take away mastery before the guard of #311 (3.4). On medium, an LO one
right answer away at `(3.55, 1)` is two away after a right follow-up, on
the belief; the segment stays at one. A strong right answer at the level
asked never raises the count, at home or in the lesson time. The reason
stays while the count does and goes when it drops; at session start
(`setTarget`) every segment follows the beliefs afresh, without reasons.

**No message at the advance** (4.4). A subgoal that advances with a
stuck LO closes on a segment that is not full; the LO comes back as a
recheck (2.6, #275), as before.

The shape #230 replaced: from the prior one strong positive on hard
leaves μ at 0.79, just under 0.8 (and since #276 the evidence under
5.75 in the lesson time too), and 2.1 asks every LO once before it asks
one twice — so the cached share sat on 0 for the first round and then
jumped. In the class data of 2026-10-04 half the subgoals started from
cold kept the bar on 0 for at least 41% of their oefeningen; with
segments it moves from the first right answer. The shape #325 replaced:
empty, half or full, with stuck full and a hold, which left a student
who climbed from μ 0.19 on a stuck LO watching a bar that did not move
(4.4).

The conductor publishes the segments next to the cached share — at
session start, at every planned question on the active subgoal, when a
question is fired (the marker), and after every graded answer (at the
calibration of the next question; after an advance, the next subgoal's,
read afresh) — in `subgoalLoDisplayProvider`
(`lib/services/tutor/lo_display.dart`). Until the active subgoal's
segments are published — and for a subgoal without LOs — the bar is the
plain bar of the cached share.

### 4.6 Worked example

Continuing from 3.6, end of Q10:

| LO | α | β | mean | evidence | own questions | mastered? | stuck? |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `predict_branch` | 5.07 | 1 | 0.84 | 6.07 | 3 | yes | no |
| `write_if_only` | 2.68 | 3.72 | 0.42 | 6.4 | 5 | no | no |
| `write_if_else` | 3 | 1 | 0.75 | 4 | 2 | no | no |

`write_if_only` is not stuck yet: mean 0.42 < 0.6, but five own
questions (Q4, Q5, Q7, Q9, Q10), one short of six (4.4).

**Q11: target `write_if_else`** (`write_if_only` excluded by the
recency guard). Type rotates. Difficulty `medium` (calibrated). Answer
correct, strong-positive: forgotten to `(2.4, 1)`, `α += 2.0` →
`(4.4, 1)`, mean 0.81 but evidence 5.4 — not yet (4.1).

**Q12: target `write_if_only`** (lowest mean; back at medium, the
override released). Answer wrong, strong-negative: forgotten to
`(2.18, 2.9)`, `β += 2.0` → `(2.18, 4.9)`, mean 0.31. Its sixth own
question: **stuck** (6 ≥ 6, mean 0.31 < 0.6).

**Q13: target `write_if_else`.** Answer correct, strong-positive at
medium: forgotten to `(3.38, 1)`, `α += 2.0` → `(5.38, 1)`, mean 0.84,
evidence 6.38. Condition 1 ✓, condition 2 ✓, condition 3 ✓ (positive at
calibrated medium → `lastPositiveAtCalibratedAt` set), condition 4 ✓
(Q6, Q11 and Q13 right, code questions). **Mastered.**

Subgoal mastery check:
- `predict_branch`: mastered ✓
- `write_if_only`: stuck ✓
- `write_if_else`: just mastered ✓

All non-optional LOs are mastered or stuck → **subgoal mastered.**
Advancement triggers.

Student advances to "use elif and combine conditions logically."
`write_if_only`'s `(2.18, 4.9)` belief and its six own questions
persist in the student model; on manual revisit its mean can move with
every answer (3.4). Teacher dashboard flags `write_if_only` as a stuck
LO at advancement (section 8).

### 4.7 What this section deliberately does not address

- **Difficulty calibration updates** (when does `easy → medium →
  hard` itself shift). Section 5.
- **Follow-up / chaining behaviour** (does the conductor immediately
  re-probe a wrong answer, or move on?). Section 6.
- **Empty `objectives` list** (subgoal authored without LOs). Section 7.
- **Teacher-side surfacing of stuck LOs and cascade-halt events.**
  Section 8.

---

## Section 5: Difficulty calibration updates

The student carries a `calibration: easy | medium | hard` value on the
account doc (per part 2). Sections 1–4 read this value as a given;
this section decides when and how it changes.

All numeric values in this section are tunable constants (see the
front-matter note on constants).

### 5.1 Promotion (medium → hard, easy → medium)

A student sustaining good performance at their current calibration
should see harder questions.

**Rule.** Examine the recent-answer window (last 10 answers, per
part 2). Filter to answers whose `difficulty` equals the student's
current calibration. The student promotes when:

- **at least 4** at-calibrated answers exist in the window, AND
- **at least 75%** of those are `correct` (not `partial`, not
  `wrong`).

**Why behavior at-difficulty, not belief mass.** A student can
accumulate high LO belief from low-difficulty grinding (sections 3.2,
4.3 already worry about this). Calibration must measure
"are they handling the current difficulty?" — that's a behavioral
signal, not a belief signal.

**Why partial doesn't count as correct for promotion.** A partial at
calibrated difficulty is "not yet ready." The 75% threshold (not
100%) already softens the bar; counting partials would soften it
twice.

**Cap promotion at one notch per check.** Even if a student would
warrant `easy → hard`, advance one step at a time. The numerics make
double-promotion mathematically unlikely, but explicit costs nothing.

### 5.2 Demotion (hard → medium, medium → easy)

Asymmetric to promotion: should fire faster.

**Why faster.** A miscalibrated-too-high student is in active
distress. Every wrong question at too-hard reinforces frustration
and pollutes belief data with "wrongs that mean 'too hard,' not
'don't have the LO.'" The system needs to react. A
miscalibrated-too-low student has the opposite problem (slow
advancement) but not the same urgency.

**Rule.** Filter recent-answer window to at-calibrated answers. The
student demotes when:

- **at least 3** at-calibrated answers exist in the window, AND
- **at least 60%** of those are `wrong` or `partial`.

**Why partial counts as bad here** (asymmetric to promotion). A
partial at the student's current level is evidence of struggle. For
promotion, it's "not yet ready"; for demotion, it's "currently
struggling." Both interpretations point at "current calibration
isn't solid"; the asymmetry just reflects which direction we're
moving.

**Hint usage does not influence calibration.** The current conductor
blocks promotion when the student took hints; the new conductor drops
this rule. Reasoning:

- Hints are help the student asks for. Penalizing them discourages
  help-seeking — bad pedagogy.
- A student who takes hints and gets correct still demonstrates
  something. The Beta belief update already weights the resulting
  `correct` accordingly (the LLM, seeing hint history, may rate the
  answer `moderate` rather than `strong`).
- Putting hint logic in calibration *and* in evidence weights is
  double-counting.

Hints continue to be tracked for the LLM's grading context. They
just don't enter the calibration calculation directly.

**Cap demotion at one notch per check** (same reasoning as
promotion).

### 5.3 State and timing

Tracked state on the account doc (already defined in part 2):

```
account.calibration {
  difficulty: "easy" | "medium" | "hard"
  recentAnswers: [
    { quality, difficulty, at }
  ]   // window of 10
  recentQuestionTypes: string[]   // section 2
}
```

**Window size: 10.** Big enough to absorb noise from individual
answers, small enough to react to sustained patterns. Bigger windows
delay reaction; smaller windows allow noise to flip calibration.

**Check timing.** After every answer:

1. Append `{quality, difficulty, at}` to the window (oldest evicted
   if at capacity).
2. Evaluate promotion (5.1).
3. If no promotion, evaluate demotion (5.2).
4. If calibration changed, persist the new value.

**Calibration changes take effect immediately.** The next question
generated reads the new calibration.

**Old `lastPositiveAtCalibratedAt` timestamps on LO beliefs are not
retroactively re-evaluated.** They were set against the calibration
at the time of that answer, which is the correct interpretation. A
demoted student doesn't lose their "ever demonstrated at medium"
flag on previously-mastered LOs. The same holds for
`highestPositiveDifficulty` (4.3), which does not reference the
calibration at all.

**Per-LO override (section 2.3) is independent of student-level
calibration.** The notch-drop on a struggling LO — either rule —
doesn't appear in the recent-answer window as a special case — the answer's
`difficulty` field records the actual difficulty asked, which may be
below the student's calibration if the override fired. Those answers
filter out of the at-calibrated set. They influence neither
promotion nor demotion.

**Warm-up review and recheck answers (1.5, 2.6) do not enter the window
at all**, like follow-up answers (6.2): the question is on older material
from another subgoal, so a wrong answer says "forgotten", not "too hard",
and a right one must not buy a promotion on the current topic. Neither
the answer nor its question type is appended. For a recheck there is a
second reason: the window is its own gate (`levelWeightedAccuracy`), and
must not be fed by the questions it lets through. Nor do the answers on
a subgoal the student picked back up (1.6, #280): the level holds across
all goals, and old material must not move it.

### 5.4 Edge cases

**New student.** Calibration starts at `medium`. Window starts empty.
The minimum-data-points rule (4 for promotion, 3 for demotion)
prevents action until enough data accumulates. Student stays at
medium for the first 3–4 questions regardless of performance.

**Calibration just changed.** The student's recent window contains
answers at the *old* calibration. The at-calibrated filter excludes
them. Immediately post-change, only new answers count toward the
next promotion/demotion check. This creates a short stabilization
period — desirable, prevents thrashing.

**Sustained inactivity.** Calibration does not decay. The reactive
demotion rule handles post-hiatus rust: a returning student gets
questions at their old calibration, struggles with decayed beliefs,
and the rule demotes them within a few turns. Adding calibration
decay on top would be redundant.

**Hypothetical fast-flux.** A student alternating correct/wrong
exactly at calibrated medium. With 60% bad for demotion and 75%
correct for promotion, neither rule fires on a 50/50 split. Window
absorbs the noise. The student stays at medium until a sustained
pattern emerges. Working as intended.

### 5.5 What this section deliberately does not address

- **Follow-up behavior on a wrong answer.** Whether the conductor
  immediately re-probes or moves on. Section 6.
- **Calibration messaging to the student** ("Laten we het wat
  eenvoudiger aanpakken"). UI concern, not policy.
- **Calibration messaging to the teacher.** Observability — section 8.

---

## Section 6: Follow-up and chaining behaviour

After a graded answer, the conductor may present a non-graded
follow-up question that deepens or extends the previous answer
before moving to the next regular probe. Follow-ups are how the
conductor takes advantage of cognitive scaffolding the student has
already built — instead of context-switching to a fresh probe, it
asks "what about Y?" while their working memory is still loaded.

### 6.1 What a follow-up is, and isn't

A **follow-up** is a non-graded conversational turn that deepens or
extends the previous answer. It is:

- **Not a new probe.** The section 2 algorithm doesn't pick a new
  target LO for the follow-up.
- **Not a re-attempt.** The follow-up doesn't ask the student to
  redo the original question.
- **Triggered by the LLM grader,** which judges (per the part-3
  contract) when an answer would benefit from extension.
- **Optional.** Most answers don't get follow-ups; only the ones
  with pedagogical value beyond the original probe.

The LLM emits the follow-up question in the same response as the
grading. The conductor presents it after the feedback message. The
student answers; the LLM produces a free-form pedagogical reply
(potentially with weak `loSignals`); then the conductor moves to the
next regular probe via section 2.

**Why follow-ups exist.** Examples that motivated the design:

- "You wrote correct Newton-Raphson — what happens if the derivative
  is zero?" Probes robustness without throwing away the cognitive
  setup.
- "You're partially right; what if the samplerate doubles?" Uses the
  student's existing reasoning as a launchpad.

Skipping these costs real pedagogical value. A regular probe after
"correct" wastes the student's loaded context; a regular probe after
"wrong" replaces a teaching moment with feedback text.

**Not after a right answer (#372).** The first example is where the
design began, and it did not hold up. A follow-up after a right answer
can only cost (6.3, condition 7), and in practice it mostly asked the
student to work out one more call, or to repeat what the feedback had
just said. Since #372 a follow-up comes only after an answer that is not
right — `partial` or `wrong` — and every grader is told what one may ask
(LLM_CONTRACT "The follow-up directive").

### 6.2 Belief impact of follow-up answers

Follow-up answers may produce belief evidence — but at reduced
weight.

**`loSignals` are allowed on follow-up answers**, capped at
`strength: weak`. The LLM may emit `signal: positive | negative |
neutral` on any LO touched by the follow-up answer (per the part-3
scope rules), but the conductor forces strength to `weak` before
applying.

**Why allow signals at all.** The follow-up answer is real evidence:
a student demonstrating robustness understanding *is* signal about
the relevant LO. Discarding it loses information.

**Why cap at `weak`.** The follow-up question wasn't generated to
probe a specific LO at a calibrated difficulty. Treating its answer
as a primary probe is wrong. Cap-at-weak prevents over-weighting and
keeps belief grounded in the regular-probe loop.

**Difficulty multiplier on follow-up signals.** Follow-up questions
don't carry a `difficulty` field (they're generated as dialogue, not
as calibrated probes). For weight calculation, treat as `medium`
(multiplier 1.0). Combined with the `weak` strength cap, this means
follow-up signals contribute `0.5` to belief — meaningful but
secondary to a primary probe at medium (`1.0`).

**A right follow-up never takes mastery away (#311).** Like every
write, a follow-up signal forgets first (3.4), and 0.5 is less than
forgetting takes from an LO just over the bar. On an LO that the
question itself just mastered, a follow-up signal without a negative is
therefore added without forgetting where forgetting would leave the LO
under the bar (the mastery guard, 3.4). A wrong follow-up forgets and
counts as before.

**A right follow-up finishes a `partial` own question (#326, formula
1.1.3).** When the own question (4.1, 4.4) was answered `partial` and a
follow-up on it is `correct` with a positive as its first signal on the
question's LO, that own question counts as answered right for condition
4 of 4.1: `ownQuestionsRight` + 1, and `ownQuestionsRightNonMcq` + 1 when
the own question was no multiple choice (a follow-up runs on its
question's plan, so the type is the question's). Once per own question,
in a chain too (6.4): a partial or wrong first follow-up leaves the
second one to finish it; a right one spends it. No cap per LO. Nothing
else about the follow-up changes: it weighs 0.5, forgets first (3.4)
with the mastery guard, moves no ratchet, and is no own question itself
(`ownQuestions` does not move). A follow-up after a `wrong` own question
counts for neither count, as before; after a `correct` one none comes
(6.3, condition 7). The conductor holds the own question of the chain
under way (`_partialOwnQuestion`); any answer that is no follow-up
starts a new chain, and the credit is logged
(`conductor.follow_up_counted`).

Why: a follow-up after "partial" is there to let the student finish the
answer, yet it could never bring an LO its stamp, while a wrong one could
take mastery away. In the class data of 10–20 November 71% of the
`partial` own questions got a follow-up, 79% of those answered right; the
replay counts 68 follow-ups, 17 stamps fall earlier and none later. The
teacher chose this without a cap per LO (2026-11-20): with at most one per
LO nothing changed, since the bar stays two and μ ≥ 0.80 is the brake.
Without the cap an LO could in theory be stamped without a single fully
right own question — about four `partial` answers with a right follow-up
in a row, on hard in the lesson; the data had none. The rule applies
forward only, from the build that brings it: stored counts are not
rewritten, and the replay (`tooling/evaluation`, rule set
`1.1.3-eval10`) follows it by `clientVersion`.

**Calibration window: follow-up answers are skipped.** They don't
have a meaningful `difficulty` to file against, and they're not
probes of the student's calibration. The section 5 promotion/demotion
rules ignore follow-up answers entirely.

**No transfer credit on follow-up answers** (3.7). A follow-up is
dialogue, not a solution; any `transferLOs` the grader emits on one are
dropped.

**A follow-up's grader may call the question flawed (#374, 3.8).** It
sees the question that started the exercise and the follow-up both, and
is told to check them. Then the follow-up's negatives are dropped, and a
`questionFlawed` event names the question that started the chain
(`chainStartId`, its bank id as `questionId`): that question's own signals
were applied before the gap came out, and stay; the teacher decides
whether it counts. The bank stops serving that question (2.7).

### 6.3 When follow-ups fire

A follow-up presents when **all** of the following hold:

1. **The LLM grader emitted a `followUp` field** in the response.
2. **The previous turn was not itself a follow-up** — unless
   `allowChains` is set on the subgoal (see 6.4).
3. **The current target LO is not stuck** (section 4.4). A stuck LO is
   one the system has decided to advance past despite low belief;
   piling on a depth-probe fights that decision.
4. **The subgoal didn't just advance.** A subgoal-mastering answer
   triggers clean advancement; the follow-up is dangled on a
   subgoal the student has already left.
5. **The turn was not a warm-up review or a recheck (1.5, 2.6).** One
   short question on old material; no dialogue is opened on it.
6. **The question was not a multiple-choice question from the bank
   (2.7).** Its grade is the answer key's, the same for every student who
   picks the same option; a grader's follow-up on the one call that
   fetched a feedback text is dropped.
7. **The answer was not right (#372).** After an answer graded
   `correct` no follow-up comes, whatever the grader emitted: in every
   mode (code to write or complete, `explain_code`, socratic, a fresh
   multiple-choice pick), and for a follow-up in a chain (6.4) too.
   After `partial` or `wrong` nothing changes, and a right follow-up
   after `partial` still finishes its own question (6.2, #326).

   A follow-up after a right answer can only cost. Its signals are
   capped at weak (6.2), so a right answer to it adds almost nothing,
   while a wrong one lowers the belief — back to where it stood before
   the right answer, which is what #361 had to explain in the bar. And it
   rarely took the student further: in a teacher test session on
   2026-12-08, 16 of 85 right answers still got a follow-up, nearly all
   asking to work out one more call or to repeat what the feedback had
   just said; three of them, answered not quite right, cost a negative
   signal. In class since 2026-11-01, 15.7% of the right answers of
   6EWI (83 of 530) and 19.1% of 6WEWI (228 of 1192) got one, 42 of those
   with a negative signal. The grader alone decided: the conditions above
   checked depth, chains and a stuck LO, not the grade, and the grader
   docs named "correct but shallow" as a reason. Since #372 the grader is
   told to add none after a right answer (`followUpDirective`,
   LLM_CONTRACT "The follow-up directive"); this condition holds whatever
   it emits. The teacher's decision of 2026-12-03 (#361) to let a
   follow-up after a right answer set the number back is moot with it:
   that follow-up no longer comes.

If any condition fails, the follow-up is suppressed and the
conductor moves directly to the next regular probe via section 2.

### 6.4 Chains: opt-in via subgoal flag

By default, follow-ups are limited to depth 1 — original question,
one follow-up, then back to regular probes. This is the right
default for procedural and foundational content where chained
dialogue is mostly noise.

For depth-worthy content (math, physics, conceptual subgoals where
edge-case reasoning matters), one follow-up is too few. The teacher
opts in via a per-subgoal flag.

**Schema amendment to part 1:**

```
Subgoal {
  ...
  allowChains: bool   // default false
}
```

When `allowChains` is `true` for the current subgoal, the conductor
permits follow-ups up to depth 2 (original question + two follow-ups
maximum). Each follow-up still requires the LLM to emit a
`followUp` field; the flag enables chaining but doesn't force it.

**Why subgoal-level, not LO-level.** Whether a topic warrants
depth-probing is a property of the content area, not individual
LOs. A subgoal where some LOs allow chains and others don't is a
sign the LOs should be in different subgoals.

**Why `bool`, not `int` or enum.** Depth 2 is the only meaningful
"more than one" value. Beyond that, dialogue gets exhausting and
the LLM's judgment about whether to extend further becomes
unreliable. A bool keeps authoring decisions binary and clear.

**Why teacher-authored.** The system can read coarse signals (`kind:
reason` correlates with depth-worthiness; multi-paragraph answers
invite extension) but can't reliably distinguish "this is
depth-worthy content" from "this is currently being taught at a
depth level." The same LO content could be taught procedurally
early and conceptually later. That's a pedagogical decision the
teacher owns.

### 6.5 Updated post-answer flow

```
on_answer_processed(answer):
    update_beliefs(answer.loSignals)            # section 3
    update_calibration_window(answer)           # section 5
    recompute_lo_mastery(affected_los)          # section 4
    if subgoal_mastered:
        advance()
        return
    if answer.followUp and follow_up_allowed():
        return present_followup(answer.followUp)
    return pick_next_question()                 # section 2.5

on_followup_answered(followup_answer):
    if followup_answer.loSignals:
        weakened = cap_strength_to_weak(followup_answer.loSignals)
        update_beliefs(weakened)                # section 3
        recompute_lo_mastery(affected_los)
        if subgoal_mastered:
            advance()
            return
    # follow-up answers do NOT update calibration window
    if followup_answer.followUp and follow_up_allowed_in_chain():
        return present_followup(followup_answer.followUp)
    return pick_next_question()

follow_up_allowed():
    return answer.overallQuality != correct      # 6.3 condition 7, #372
       and previous_turn_was_not_followup
       and current_lo not in stuck_los
       and not subgoal_just_advanced

follow_up_allowed_in_chain():
    return followup_answer.overallQuality != correct
       and current_subgoal.allowChains
       and chain_depth < 2
       and current_lo not in stuck_los
       and not subgoal_just_advanced
```

The two `follow_up_allowed` variants encode the depth-1-default vs.
depth-2-with-flag rule.

**A follow-up lapses when a new question comes (#340).** A follow-up is
answered before anything else is put in front of the student. When the
next question comes first — "Volgende" under a quiz whose follow-up is
open — the follow-up is closed the moment that question is planned, and
never graded. The answer that follows is the answer to the new question:
no follow-up, its own plan, level, question ID and `askedAt`, and into
the bank as any new question (2.7). Until #340 the follow-up stayed
open, and the answer to the new question was recorded as the
follow-up's — capped at weak, no own question, without its question ID,
with the old follow-up as its question in `turn_content`.

**Code from the editor answers an open follow-up (#349).** A follow-up
is answered in the chat or in the editor: code sent with "Stuur naar
tutor" while a follow-up is open is the answer to it, as a message typed
in the chat is (`on_followup_answered`). It goes out as
`follow_up_answer` with the follow-up and the code, on the plan of the
question it followed, and becomes the follow-up's record — `isFollowUp`,
capped at weak, the follow-up as its question and the code as its answer
in `turn_content`, the cost of its grading in its `usage` — and the next
question comes after it as after an answer in the chat. Until #349 that
code went out as `submit_code` without a plan: graded, never recorded,
its cost on the next exercise's record, and the next exercise was asked
for (the follow-up then lapsed, as above).

### 6.6 The follow-up field on the grader response

Part 3 carries a `followUp` field on the grader response:

```json
{
  "overallQuality": "...",
  "feedbackText": "...",
  "loSignals": [...],
  "followUp": {
    "question": "Wat als de afgeleide nul wordt?",
    "rationale": "test understanding of edge case"
  }
}
```

`followUp` is optional / nullable. Present when the grader judges
the previous answer would benefit from extension; absent otherwise.
The `rationale` field is for debugging and teacher visibility, not
shown to the student. Every grading call carries the follow-up
directive (#372, `followUpDirective`, LLM_CONTRACT "The follow-up
directive"): no follow-up after a right answer, and one never asks for
what the feedback just said, nor only to work out one more call — it
asks the student to take the next step themselves.

When present, the conductor shows the question text to the student
verbatim — provided the conditions in 6.3 (or 6.4 for chained
follow-ups) are met.

### 6.7 What this section deliberately does not address

- **Re-attempt UX after a wrong answer.** Whether the student gets
  a "probeer nog eens" affordance is a UI concern, not conductor
  policy. The conductor moves to feedback + (optional follow-up) +
  next probe, regardless of how the UI surfaces that.
- **The "ik snap dit al, sla over" fast-forward affordance** from
  TODO Phase D. That's a different mechanic (a check before normal
  practice begins, not a follow-up after an answer). Deferred to a
  future design pass — likely unnecessary if section 5 calibration is
  responsive enough that strong students don't waste many turns.
- **Free-form student questions** (`studentQuestion` request type
  today). Non-graded chat the student initiates, doesn't touch
  belief or calibration. Out of scope for this section; existing
  handling is fine.

---

## Section 7: Edge cases

Defensive rules for states that shouldn't happen but will. The goal
isn't elegant behavior for every weird case — it's guaranteeing the
conductor doesn't crash, doesn't silently corrupt belief, and
surfaces enough that the teacher (or the developer reading logs) can
debug.

Most rules in this section are conservative on purpose. The cost of
"didn't advance the student" is a teacher-visible nudge; the cost of
"silently advanced past unlearned content" is invisible damage.

### 7.1 Empty `objectives` list

A subgoal exists with `objectives: []` — teacher mid-authoring, or a
curriculum import without LOs.

**The conductor blocks the subgoal.** It surfaces a system message
("Dit subdoel is nog niet helemaal klaar — vraag je leerkracht om
het af te ronden, of kies een ander subdoel."), generates no
question, makes no state change.

**No auto-skip past empty subgoals.** Even if conductor-driven
advancement would land on an empty subgoal, it stops there. The
cap-at-1 cascade rule (section 4.5) applies to mastered subgoals, not
authored-empty ones. Cascading past empty subgoals would silently
bypass content the teacher *intends* to author.

**Logged for teacher dashboard** (section 8).

### 7.2 LLM contract failure (single)

The grader returns an unparseable response, or a response whose
every signal is dropped during validation (per part 3).

**Single-failure fallback** is already in part 3: weak signal on
the question's intended LO, sign matching `overallQuality`. The
conductor applies this and continues.

### 7.3 LLM contract failure (sustained)

Repeated failures suggest a contract-level break — instruction
corruption, model regression, or a network pattern. The
single-failure fallback shouldn't become the primary signal source.

**Rule.** Track grading-call outcomes per session. If 3 of the last
5 grading calls produced fallback signals (couldn't be parsed
normally), enter **degraded mode**. A multiple-choice pick graded from a
bank question's answer key (2.7) is not a grading call and does not enter
the window: it says nothing about the grader.

- Stop applying belief updates from the LLM.
- Surface a system message: "Er is iets mis met de feedback. Probeer
  het over een paar minuten opnieuw."
- Halt the session.
- Log for debugging.

**Recovery.** The failure counter is per-session, not persisted. The
next session starts fresh. If the underlying issue is fixed, the
next session works.

3-of-5 is tunable.

### 7.4 Mid-flight curriculum edits

Teacher edits the goal tree while a student is actively working.
Multiple flavors:

**LO renamed (id changed):** prohibited at the editor level. LO ids
are immutable per part 2; the goals editor must enforce this. No
runtime handling needed if the editor honors the constraint.

**LO deleted.** Existing belief docs orphan (per part 2). The next
LO selection reads the current `objectives` list and won't see the
deleted LO. If the deleted LO was the *current target*:

- **In-flight question already shown:** let it complete normally.
  The grading call's signals on the deleted LO will fail validation
  and be dropped (per part 3). Student's effort isn't wasted; it
  just doesn't update an LO that no longer exists.
- **In-flight question not yet shown:** in practice, hard to detect
  reliably. Simplest rule: always let in-flight complete. Validation
  drops orphan signals.

**LO added.** The new LO has no belief — i.e. unmastered. A
previously-mastered subgoal can flip back to "in progress." This is
correct behavior; the teacher decided this LO matters. Student
returning to leerpad sees the chip slip from done back to
in-progress. The section 1 entry algorithm picks up the new LO via
"first unmastered in curriculum order" on next entry. Not for a subgoal
the student picked back up (1.6, #280): practising it does not reopen
it, so it keeps its finished mark like any finished subgoal the student
is not on; the new LO is in its order (open, so first) from the next
question.

**Subgoal deleted.** If the conductor's current subgoal is deleted,
surface a message ("Je vorige onderwerp is verwijderd door je
leerkracht. Ga verder met het volgende.") and advance to the next
unmastered subgoal in curriculum order. Logged for teacher
dashboard. A subgoal the student picked back up (1.6) that is deleted
ends the choice: back to the goal in progress, as "Verder" would. One the
student chose freely (1.7) that is deleted is no choice any more: the
ordinary walk.

**Flag toggles** (e.g. `allowChains`, `optional`): read fresh on
each evaluation. No retroactive effect on chains already in
progress; rules apply from the next evaluation onward.

### 7.5 Student abandons mid-question

Student answers and then closes the app, or connection drops
mid-grading.

**No mid-question persistence.** State changes only on full grading
turn completion. Belief updates are atomic at the post-grade write.
If grading didn't complete, no belief change.

**Resume after abandonment:** the next session starts with a fresh
question via section 2 probe selection. The abandoned answer is
silently discarded.

Cost: occasional lost answer. Acceptable for the simplicity gained.

**Persistence failures during write** retry per existing Cosmos
rules (already covered by `safeCosmos` in the codebase). Repeated
failures fall through to a generic system error message.

### 7.6 Calibration data loss / corruption

A student's `account.calibration` substructure is missing or
malformed (migration bug, Cosmos blip, manual editing).

**Treat as new student.** Reset to default (`difficulty: medium`,
empty windows). Log the event.

The student loses calibration history; the section 5 update rules
re-establish calibration in 3–4 turns of normal probing. Better
than crashing or freezing.

### 7.7 Single-LO stuck-subgoal deadlock

A subgoal contains only one LO. The student's belief on it satisfies
the section 4.4 stuck rule. By section 4.4, "all non-optional LOs
mastered or stuck" would advance the subgoal — on a stuck-only
basis, no mastery anywhere.

This is worse than the multi-LO case where stuck-advances means "the
student knows most of this." Single-LO + stuck means "the student
knows none of this."

**Stricter rule:** stuck-advances requires at least one *mastered*
LO in the subgoal. Single-LO subgoals where that LO is stuck do
**not** advance.

The student can pick another subgoal manually. The teacher
dashboard (section 8) surfaces the gap; a teacher-side override to
manually advance is a future feature.

Implication for curriculum authoring: single-LO subgoals are a
smell. Either merge with adjacent subgoals or split the LO. Not
enforced; teachers will do it.

### 7.8 Stale `recentAnswers` window after long absence

Student returns after months. The calibration window contains old
answers.

**No special handling.** The window is bounded at 10 entries. After
3–4 fresh answers, the window is mostly current. The section 5
minimum-data-points rule (3 for demotion, 4 for promotion at
calibrated difficulty) prevents action during the transition.

The student may also have learned LO content through other means
(coding outside the app, classes, self-study) — old answers aren't
necessarily stale data, just data the system doesn't trust as much
as fresh data. Self-cleaning is the right behavior.

### 7.9 Concurrent updates from multiple sessions

Pathological case: same student opens the app from two devices and
grades two answers within Cosmos's last-write-wins window.

**Last-write-wins.** No optimistic concurrency in v1. Cost: one
belief update lost in pathological cases. Minor.

The deployment is currently desktop-only (Windows); concurrent
sessions would require running the app twice on the same machine,
which is unlikely in practice.

### 7.10 What this section deliberately does not address

- **Teacher-side override to manually advance a stuck student** (7.7).
  Future feature; not part of the conductor.
- **Optimistic concurrency** (7.9). Defer until we see actual data
  issues from concurrent sessions.
- **Explicit calibration reset on long absence** (7.8). Defer until
  practice shows self-cleaning is insufficient.
- **In-flight question persistence and replay** (7.5). Defer; the
  cost of occasional lost answers is acceptable.

---

## Section 8: Observability

Two distinct audiences: **the teacher**, who needs to know how
students are doing and when to intervene, and the **developer**, who
needs to debug what the conductor decided and why.

This section commits to *what data is captured* and *what categories
of teacher signals matter*. Detailed dashboard design is a UI pass
after the conductor lands.

### 8.1 Per-turn data capture

A new container, `turn_history`, holds one append-only doc per
graded turn. Partition `/uid` (consistent with `lo_beliefs` and
`progress`); single-partition queries for "this student's recent
turns" are the hot path.

```
TurnRecord {
  id: string                       // ISO timestamp + suffix
  uid: string                      // partition key
  turnAt: string                   // ISO 8601
  clientVersion: string            // #165: kAppVersion of the build that wrote the doc; absent on older docs
  subgoalId: string                // the target LO's subgoal: the active
                                   // one, or the older one on a warm-up
                                   // or a recheck
  activeSubgoalId: string?         // #187: the subgoal the student was on
                                   // when the turn was about another one
                                   // (warm-up, recheck); omitted otherwise

  // What was asked
  targetLOIds: string[]            // typically one
  questionType: string             // ChatRequestType
  difficulty: string               // easy/medium/hard
  isFollowUp: bool                 // section 6
  chainDepth: int                  // 0, 1, or 2
  isWarmUp: bool                   // section 1.5, #102; omitted when false
  isRecheck: bool                  // section 2.6, #187; omitted when false
  recheckRule: string              // 2.6, #275: why the recheck brought the LO back —
                                   // open | nearGoal | unconfirmed | stuck | thin; omitted
                                   // on other turns and older rechecks
  selfChosen: bool                 // 1.6, #280: on a subgoal the student picked back up
                                   // in the Leerpad (the active subgoal then, and
                                   // `subgoalId`); omitted when false

  // Why these were picked (section 2 decisions)
  selectionReason: {
    candidateLOs: [{loId, mean, evidence}]   // top 3
    chosenReason: string                     // "lowest mean", "recency relaxed", "waited longest", "only stuck LOs left", "warm-up review: …", "recheck: …"
    notchDropFired: bool
    notchDropRules: string[]                 // 2.3, #227: strongNegatives | attemptsWithoutCorrect; #275: stuckReturn (2.6); omitted when none fired
  }

  // What happened
  overallQuality: string            // wrong | partial | correct
  loSignals: [{subgoalId, loId, signal, strength}]
  hadFallback: bool                 // grader response was unparseable
  appliedSignals: [{subgoalId, loId, alphaDelta, betaDelta}]   // post-modulation; subgoalId since #108 (2.4 cross-subgoal signals); since #278 the evidence added, not the change in (α, β), which forgetting (3.4) folds in
  provenance: string                // home | supervised (3.2, #100); absent on older docs = home
  transferCredits: [{subgoalId, loId, alphaDelta}]  // 3.7, #101; omitted when none; alphaDelta the credit since #278
  reviewFlags: [{subgoalId, loId}]  // 2.4, #167: earlier LOs an incidental negative flagged for review instead of debiting; omitted when none

  // Calibration impact
  calibrationBefore: string
  calibrationAfter: string

  // Subgoal status after this turn
  subgoalProgressAfter: float
  loStatusAfter: [{loId, mean, evidence, mastered, stuck}]
  subgoalAdvanced: bool

  // Teacher acknowledgment (8.2)
  acknowledgedAt: string?          // null until teacher reviews

  // Observability events fired during this turn (8.2). Empty for an
  // ordinary graded turn; one or more entries when the conductor
  // detected a strong-signal or audit-only condition.
  signalEvents: [
    {
      kind: string,                  // see 8.2 enum
      severity: "strong" | "audit",
      details: object?               // optional, kind-specific payload
    }
  ]

  // What the LLM calls behind this record cost (#183). Every call made
  // since the previous record: normally the exercise's question, grading,
  // hints and follow-up; a status report or a question left ungraded rides
  // along with the next record. Omitted when no call reported usage, and on
  // docs written before the field existed.
  // The question bank (2.7). `questionId`: the bank doc of the question
  // this turn graded (#185) — set on the grade of the question itself, not
  // a follow-up's; a content hash, so set whether or not the bank keeps
  // the question (#215: a generated one only when this grade is correct, a
  // socratic one never) and even when the bank write failed.
  // `fromBank`: the question was served from the bank, not generated
  // (#186). `gradedByKey`: the verdict and the target signal came from the
  // bank question's answer key, not the grader (#186). Each omitted when
  // absent / false.
  questionId: string?
  fromBank: bool?
  gradedByKey: bool?

  // For the badges (#220); neither is evidence, nothing in the conductor
  // or a replay reads them. `keyDisputed`: the grader of a multiple-choice
  // pick said the answer key is wrong (#198) — the bank counts it on the
  // question, this on the student's own record ("Bugjager"); omitted when
  // false. `askedAt`: when the question this turn grades went up — the
  // question's arrival, or the follow-up's for a follow-up ("Rome …");
  // omitted when unknown, and on docs written before the field.
  keyDisputed: bool?
  askedAt: string?

  // A question with a fault (#374, 3.8). `keyPicked`: the pick was the
  // answer key the grader called wrong (with `keyDisputed`) — no signal of
  // it counted. `questionFlawed`: the grader said the question itself is
  // wrong, contradicts itself or leaves out what the answer depends on —
  // its negatives did not count. The signals stay in `loSignals`; the
  // replay drops them again by these flags. Each omitted when false.
  keyPicked: bool?
  questionFlawed: bool?

  usage: {
    model: string,                   // the model of the last call
    promptTokens: int,               // OpenAI's prompt_tokens, cached included
    cachedTokens: int,               // prompt_tokens_details.cached_tokens
    completionTokens: int,           // reasoning included
    byCall: {                        // same three counts per kind of call:
      question?, grading?, followUp?, hint?, dialogue?, status?
    }
  }?
}
```

**Events outside graded turns** (empty-objectives blocks,
subgoal-deleted redirects, provenance gaps — 8.2) are written to the
same `turn_history` container as a stub record: `targetLOIds: []`, `questionType: ''`,
`overallQuality: "wrong"` (sentinel), `loSignals/appliedSignals/
loStatusAfter: []`, `subgoalAdvanced: false`, with exactly one entry
in `signalEvents`. This keeps the dashboard query path uniform — a
single partition query against `turn_history` returns both graded
turns and audit events.

**Storage estimate.** ~500 bytes per turn × ~50 turns/student/week
× ~30 students ≈ 750 KB/week. Negligible for Cosmos.

**Deliberately not captured in `turn_history`:**

- Full LLM response text (redundant with `loSignals` + `feedbackText`).
- Rendered question prompt text — kept, until the end of the school
  year, in `turn_content` (below).
- Student's literal answer text — the same.
- Time-on-question or engagement signals.

#### The content of an oefening: `turn_content` (#228)

`turn_history` says *that* an oefening went wrong and how the rules
reacted. It cannot say *why*: whether a "partial" was fair, which
misconception was behind nine wrong answers on one LO, or that the app
threw away the grader's signal on the asked LO (#225 was visible only by
what was missing). And a question enters the bank only when its first
answer was right (#215), so the questions where it goes wrong are the ones
the bank does not have. A second container, `turn_content`, holds that
part: one doc per graded turn — follow-ups included — with the id of its
`turn_history` doc, partition `/uid`.

```
TurnContent {
  id: string                  // the turn_history doc's id
  uid: string                 // partition key
  type: "turn_content"
  turnAt: string              // as on the turn record
  subgoalId: string           // as on the turn record
  questionType: string        // as on the turn record
  isFollowUp: bool

  question: {                 // as the student saw it; the follow-up
    text: string              //   question itself for a follow-up
    code: string?             // complete-code skeleton, code to explain,
                              //   or the code of a multiple-choice question
    options: string[]?        // multiple choice, in the order on screen
    correctOption: string?    // its key, as option text
    questionId: string?       // the bank id (2.7), as on the turn record
    files: [{name, content}]? // a code question's data files (#357, #359),
                              //   as the student saw them; absent without
  }?                          // null when the app restarted in between
  answer: { code? | picked? | text? }?   // the code handed in, the option
                              //   picked, or the text typed; a follow-up
                              //   answered from the editor has the code
                              //   (6.5, #349)
                              // + writtenFiles: [{name, content}]? with the
                              //   code of a code exercise: what its runs
                              //   left behind and went to the grader as
                              //   `written_files` (#357, #359); absent
                              //   without
  feedback: string            // the grade's <TEXT>, as shown
  rawSignals: [{subgoalId, loId, signal, strength}]
                              // the grader's own, before any check; on a
                              //   pick graded by its key (2.7) the key's
                              //   signal is what was checked
  droppedSignals: [{subgoalId, loId, signal, strength, reason}]
                              // every signal that did not count, reason
                              //   outOfScope | targetOutOfScope (#225) |
                              //   unknownLo (the scope check), then
                              //   laterSubgoal | outsideActiveRoot |
                              //   unknownLo | incidentalNeutral (#204) |
                              //   incidentalNegative (#167) | keyPicked |
                              //   questionFlawed (#374, 3.8) (the conductor)
  context: {
    activeRootId, activeSubgoalId,        // when the answer was graded
    selectedRootId, selectedChildId,
    preferredRootId, preferredChildId,
    sessionStart: startup | continueLearningPath | workOnGoal | restart
                                          // workOnGoal: a subgoal picked
                                          //   back up in the Leerpad (1.6)
  }
  hintCount: int              // hints since the question (or the last
                              //   graded answer) went up
  clientVersion: string?
  keepUntil: string           // when it expires (8.4)
  ttl: int                    // seconds from this write until keepUntil
}
```

The drops come from where they are decided: `GradedAnswerBuilder` hands
on its own with their reason (`GradedAnswer.droppedSignals`, of which
`lostTargetSignals` is the asked-LO part), the conductor adds its own and
returns them all on the turn (`TurnOutcome.droppedSignals`). Nothing reads
them back to decide anything. Not in it: the full prompts (the instructions
are in `instructions`) and the model's raw output. About 1–3 KB a doc;
one with data files at most about 24 KB more (3 files of 4 KB with the
question, 3 with the answer, as #357 bounds them).

**Written like the question bank (2.7): best-effort.** `TutorService`
assembles the doc once the turn record is built and hands it to
`TurnContentService` unawaited: the oefening never waits for it, a failure
is logged and swallowed, and a missing container leaves the service alone
for 10 minutes. The writes of one app run are queued in order.

**Read by the teacher only**, in the tooling first: `evaluate.py trace
--leerling <naam> --dag <datum> [--subdoel <id>]` prints a student's day
per oefening (`tooling/evaluation`). Seeing an oefening in the student's
drawer in the app is later work (#229). As for `turn_history`, "teacher
only" is a boundary in the app, not access control: the app holds the
account key.

### 8.2 Teacher-facing surfaces

#### Signal-event `kind` enum

Each `signalEvents[*].kind` is one of:

**Strong (badge-driving):**

- `stuckLoAdvance` — subgoal advanced with one or more stuck LOs
  (section 4.4). Real knowledge gaps the conductor passed despite low
  belief. `details: {subgoalId, stuckLoIds: [...]}`.
- `singleLoDeadlock` — single-LO subgoal stuck, conductor blocked
  from advancing (section 7.7). `details: {subgoalId, loId}`. Fires
  once per (session, subgoal) pair.
- `repeatedDemotions` — `repeatedDemotionsThreshold` consecutive
  demotions in this session with no intervening promotion. Threshold
  lives in the constants module (default 3). `details: {count,
  calibrationAfter}`. Fires once per session; promotion resets the
  counter.
- `sustainedLlmFailure` — `degradedThreshold` of the last
  `degradedWindow` grading calls fell back; the conductor flips
  into degraded mode (section 7.3). `details: {fallbackCount,
  window}`. Fires once per session.
- `noProgress` — the student has worked long on the active subgoal
  without progress, with mostly wrong answers (#229; see "No
  progress" below). `details: {subgoalId, since, minutes, oefeningen,
  answers, notRight, loId, mean, calibration}`. Written on an audit
  stub record (8.1) on the subgoal, not on the graded turn. Fires once
  per (session, subgoal).

**Audit-only (no badge, drawer-only):**

- `cascadeHalt` — auto-skip cascade exceeded `cascadeSkipCap`
  (section 4.5). Data-inconsistency signal. `details:
  {haltedAtSubgoalId, depth}`.
- `emptyObjectivesBlock` — student landed on a subgoal with
  `objectives: []` (section 7.1). Authoring incomplete. `details:
  {subgoalId}`. Fires once per (session, subgoal).
- `subgoalDeletedRedirect` — teacher deleted the active subgoal
  mid-session (section 7.4). `details: {subgoalId}`.
- `targetSignalLost` — the grader's signal on the LO the question
  asked about was dropped because its subgoal is not in the grading
  scope (#225, section 4.5). The app chose that LO, so this is the
  app's error, not the grader's: the oefening counted for nothing on
  its own LO, or only through the weak fallback. Also logged as a
  declined signal (`conductor.signal_dropped`, reason `target out of
  scope`). `details: {subgoalId, loId, signal, strength, activeRootId,
  fallback}`; `fallback` is true when every signal dropped and the
  weak fallback on the target stood in. An LO missing from a subgoal
  that *is* in scope is a curriculum edit (7.4) and is not this event.
  **Strong on a run** (#229): the direct question — no follow-up, no
  warm-up review, no recheck — that makes
  `targetSignalLostStrongRun` (3) in a row whose grade on the asked LO
  was lost carries the event at `severity: strong`, with `run: 3` in
  `details`; the ones before and after it in the run stay audit, so a
  run raises the badge once. A direct question whose grade on its LO
  arrived ends the run; follow-ups, warm-up reviews and rechecks
  neither lengthen nor end it. The count is the conductor's,
  per session (reset on `setTarget`). Oefeningen that count for
  nothing while mostly right are what `noProgress` does not catch;
  with #225 fixed this is the watch for the next bug of its kind.
- `questionFlawed` — the grader of an answer said the question itself
  is wrong, contradicts itself or leaves out what the answer depends on
  (#374, 3.8): the turn's negatives did not count. `details: {questionId,
  followUp, chainStartId}`: the question's bank id; on a follow-up
  (`followUp: true`), the question that started the chain and its turn
  (`chainStartId`), whose own signals did count. The drawer shows the
  question by its short ID; on a follow-up it says that question counted,
  for the teacher to check and, if need be, mark (`markeer`, #342).

**Audit, strong when well-evidenced (the event carries its severity):**

- `provenanceGap` — on one LO, home credit that the supervised work
  after it contradicts (#107, PUNTENFORMULE §2.7; see "Provenance gap"
  below). `details: {subgoalId, loId, homeSignals, homePositive,
  supervisedSignals, supervisedPositive, windowDays}`. Written on an
  audit stub record (8.1) on the LO's subgoal, not on the graded turn.

#### Provenance gap (#107)

A passive check for the teacher, replacing routine spot-check tests:
home credit counts in full at once (3.2) and is confirmed or
contradicted by later supervised work on the same LO, and a structural
gap — home answers mostly right, the class answers after them mostly
wrong — is what help from a chatbot at home looks like. It changes no
belief, no weight and no grade, and the student never sees it.

**When it runs.** After every graded turn, on the student's laptop,
off the student's path: alongside the write of the turn's record, which
it takes as it has it, and silent when it fails. For each of the turn's target LOs with a direct applied
signal it reads the student's records on that LO's subgoal over the
last `provenanceGapWindow` (42 days, six weeks — long enough to hold
the warm-up review (1.5) that is often the first supervised answer on
an LO finished at home).

**What it compares.** The *direct* signals on the LO: the entries of
`appliedSignals` on a turn whose `targetLOIds` hold the LO — an
ordinary question, a follow-up, a warm-up review or a recheck — not
incidental signals on other LOs and not transfer credits. Each counts
by the sign of its belief delta (`alphaDelta − betaDelta`); the size
is left out, because the supervised factor would make class answers
look heavier, and on a turn from before #278 a delta at the evidence
cap (3.4) was mostly the shrink toward the prior. Since #278 the delta
is the evidence the signal added, without the forgetting, so its sign
is the signal's. A turn is supervised when it was recorded so or
falls in a lesson of the student's class (#219) — the turns graded
before the timetable was the source are all `home` on the record, and
the grade proposal's tally reads them the same way.

- The **home side** is the home signals that some supervised signal
  came after: home credit not yet confronted with class work can still
  be confirmed.
- The **supervised side** is the supervised signals after the first of
  those. Class work from *before* the home work is left out: failing in
  class and then getting it at home is the system working.

**When it fires** (`PolicyConstants.provenanceGap*`): each side has at
least 3 signals (`provenanceGapMinSignals`), the share of positive home
signals is above one half and the share of positive supervised signals
below it, and the two shares lie at least 0.4 apart
(`provenanceGapMinShareGap`) — with three a side, 3 of 3 against at
most 1 of 3, or 2 of 3 against 0 of 3. That is **audit** severity: a
line in the drawer, no badge. It is **strong** only with at least 6
signals on each side (`provenanceGapStrongMinSignals`) and the shares
at least 0.6 apart (`provenanceGapStrongMinShareGap`).

Frugal on purpose: there is very little home work (a median of 0 home
oefeningen per student in September 2026), so a handful of answers is
all the check ever has, and a handful is noisy — for a student who is
right 60% of the time anywhere, chance alone gives an audit gap on
about 1 in 10 of the LOs that reach three a side, a strong one on fewer
than 1 in 50 of those that reach six. Replayed over the September
turns, read by the lesson times those turns show, it does not fire
once; with two signals a side it would have fired three times.

**Once per LO per window.** A gap already raised in the window, at the
same severity or strong, is not raised again; an audit gap that grows
strong is. Acknowledgment is the usual per-student one.

**In the drawer** the line names the LO by its statement and gives the
two counts in words ("at home 3 of 3 positive, in class afterwards 0 of
3 (last 42 days)").

#### No progress (#229)

The teacher's "this student is stuck" during the lesson. Long work on a
subgoal without a newly mastered LO is ordinary; long work with mostly
wrong answers is not, and the student should not have to say so. It
changes no belief, no weight and no grade, and the student never sees
it.

**When it runs.** Like the provenance gap: after every graded turn, on
the student's laptop, off the student's path, alongside the write of
the turn's record (which it takes as it has it), and silent when it
fails. It reads the student's records of the last `noProgressLookback`
(4 hours) on every subgoal (`TurnHistoryService.listSince`). A warm-up
review, a recheck or an answer to a question with a fault is not
checked; the next answer on the active subgoal that counts is.

**What it reads.** The answers on the subgoal the student practised:
graded turns, follow-ups included, not audit records, warm-up reviews
or rechecks (those are about another subgoal; they neither count nor
end the work on this one). In order, the clock starts again:

- on the first answer on a subgoal after an answer on another one —
  the start of the work on this subgoal in this session;
- after a pause of more than `noProgressSessionGap` (30 minutes)
  between two answers — a new session; a session longer than the read
  counts from its start;
- on progress: an answer that advanced the subgoal, or after which an
  LO of the subgoal is mastered (`loStatusAfter`) that no earlier
  answer read left mastered. That answer is progress, not one of the
  answers since. An LO that slips under the bar and comes back is not
  new; the first answer read on a subgoal is the baseline.

An answer to a question with a fault (3.8, #385) is not one of the
answers read: a pick of the disputed answer key (`keyPicked`), however
it was graded — none of its signals counted — and a not-right answer to
a question the grader called flawed (`questionFlawed`) — its negatives
did not count. A right answer to a flawed question is read as right,
and may be progress: its positives counted. The faulty answer stays in
the walk all the same: it belongs to the subgoal and the session, so
it starts the clock as the first answer on a subgoal or after a pause,
keeps a session from looking paused (the minutes were spent), and is
one of the `oefeningen` — as it keeps its XP and its oefening in the
conductor. It is no progress and does not start the clock again: an LO
it left mastered is new at the next answer that counts. The alert is
never raised on it; the next answer that counts is checked as usual.
On a follow-up chain only the turn that carries the flag is left out:
the question that started the chain keeps its grade, as its own signals
counted. Records written before 3.2.0 carry neither flag.

**When it fires** (`PolicyConstants.noProgress*`), on the subgoal of
the answer just graded: at least `noProgressMinMinutes` (25) since the
clock started, and at least `noProgressMinBadShare` (half) of the last
answers since then not right — wrong or partly right — over at most
`noProgressWindow` (10) and at least `noProgressMinAnswers` (6) of
them. Always **strong**: it drives the "needs attention" badge, which
the Students page polls, so the teacher sees it in the lesson.

**Once per (session, subgoal).** An alert on the subgoal whose clock
started in the current session is not raised again, whatever happened
since — read from the `since` in its details, so a second laptop or a
restarted app does not raise it twice. A new session, or another
subgoal, may.

**What it says** (`details`): the subgoal; `since`, the moment the
clock started; `minutes` since then; `oefeningen`, the questions since
then (follow-ups left out); `answers` and `notRight`, the last answers
read and how many were not right; `loId`, the LO asked most since the
clock started (of two asked as often, the one asked last) and `mean`,
its μ after the answer; `calibration`, the level after it. **In the
drawer**: "Print since 11:20 (33 min): 7 of the last 10 answers not
right, most asked: Use print() to show text (μ 0.69)" — the subgoal by
its title, the LO by its statement. The oefeningen themselves are in
`turn_content` (8.1, #228); the drawer does not open them yet.

**Calibration.** Replayed over `turn_history` of 6EWI and 6WEWI up to
2026-10-04 (five two-hour lessons in 6WEWI, about ten lesson hours in
6EWI), read only: 25 minutes and half not right gave 20 alerts — about
3 to 4 per two-hour lesson in a class of 17 — among them the two
students who said in class on 2026-10-02 that they got nowhere, 14 and
59 minutes before the end of the lesson. 20 minutes gave 28, 30
minutes 14, 25 minutes with 60% not right 13. A threshold on the
number of questions without a newly mastered LO alone gave 45 (twelve
questions) or 61 (ten). The thresholds are the teacher's choice, to be
adjusted after a few lessons.

#### Strong signals — needs attention

The "needs attention" badge on the accounts page fires when a
student has any unacknowledged record whose `signalEvents` contains
at least one entry with `severity: strong`. The count shown on the
badge is the number of such records (one per turn, regardless of
how many strong events that turn carried).

Drilling into the student opens the detail drawer where each event
is listed (strong first, then audit) and can be acknowledged.

#### Audit-trail signals — informational

Audit-severity events are visible in the detail drawer but do not
contribute to the badge count.

#### Acknowledgment

**Per-student**, not per-event. The teacher's mental model is "I
dealt with this student"; the UI matches. Acknowledging clears all
of that student's currently-listed strong-signal events
(`acknowledgedAt` set to now on each).

**No time-based aging out.** Unacknowledged events stay on the list
indefinitely until the teacher explicitly acknowledges. A teacher
distracted by a different student's situation doesn't lose track of
the first.

#### Per-LO belief detail in the detail drawer

When the teacher drills into a student's subgoal, show per-LO:

- Belief mean
- Evidence count (`α + β`)
- Status: mastered, stuck, active
- Last probed timestamp

Replaces / extends the existing per-subgoal progress view with the
finer-grained data the LO model provides.

#### Existing surfaces to retain

- Per-subgoal progress list (uses cached `progress`).
- Per-subgoal AI status reports.
- 30-day progress-history line chart (uses `progress_history`).

#### Grade proposal (#99, PUNTENFORMULE part 2)

The last section of the detail drawer. The teacher picks a milestone
(`milestones` container, edited on the teacher-only Milestones page:
subgoals, the Angoff core/extension split per LO, the expected
difficulty, the period), computes the proposal, asks for the AI-written
justification, adjusts, signs off. The number is
`lib/services/grading/grade_formula.dart` over the student's `lo_beliefs`
read post-decay (§4.1 mastery + the `highestPositiveDifficulty` ratchet of
§4.3), and nothing else: P = M since PUNTENFORMULE v1.0.16 (#191), with
no period-start baseline; the
justification is a separate, non-streaming model call with its own
connector, fed the status reports whose `updatedAt` falls in the period
and the per-subgoal trajectory — the number goes in as a fixed fact. The
result lives in `grade_proposals` (`/uid`, id `${uid}_${milestoneId}`) and
is frozen once signed. The conductor is not involved and reads none of
this; the student shell never routes
to the page or the drawer.

#### Deferred to post-v1

- **Calibration timeline.** Line chart of student's calibration
  over time with promotion/demotion markers. Data is in
  `turn_history`; UI work deferred.
- **Curriculum-health surface.** Cross-student aggregations
  ("which LOs do most students get stuck on?", "which subgoals see
  the most calibration drops?"). Useful for the teacher iterating
  on the curriculum itself. Data feasible from `turn_history`; not
  v1 priority.

### 8.3 Developer-facing debug

The current `DebugSessionRecorder` + `DebugDialog` (in-memory
circular buffer of `TurnRecord` events, viewable in `kDebugMode`)
becomes the in-memory mirror of the persisted `turn_history`. Same
shape, two storage layers.

**Changes for the new conductor:**

- **`TurnRecord` shape unifies in-memory and persisted formats.** The
  schema in 8.1 is canonical for both.
- **Selection reasoning is shown explicitly.** `chosenReason`,
  `notchDropFired`, candidate LOs and stats. Crucial for
  understanding "why did the conductor pick this question?"
- **Fallback turns are highlighted** (`hadFallback: true`). Color
  marker or filter affordance.
- **Decay-effective values shown alongside persisted values.** When
  the dialog displays an LO belief, show both `α`/`β` (persisted)
  and `α_effective`/`β_effective` (after decay applied on read).
  Otherwise it's hard to understand why the conductor saw an LO as
  unmastered when the doc says `(8, 1)`.

**Replay-with-different-constants** is a future tool for tuning the
constants stacked across sections 3–5. The data is there in
`turn_history` to support it. Build the tool when constants need
actual tuning; until then, debug-dialog inspection of what *did*
happen is sufficient.

### 8.4 Data lifecycle

`turn_history` accumulates indefinitely by default. No automatic
pruning.

`turn_content` (8.1, #228) does not: it is kept **until the end of the
school year**, then Cosmos removes it. The container has `defaultTtl: -1`
(TTL on, no default), and every doc carries `ttl`: the seconds from that
write until midnight Belgian time on the day `config/global` names
(`TurnContentKeepUntil: "MM-DD"`, default `07-01` — after the
deliberations at the end of June) that comes after the turn
(`KeepUntil`). Cosmos counts the ttl from the doc's last write (`_ts`), so
it is computed at every write. A doc without `ttl` would be kept forever;
a container created without TTL ignores the field altogether (README
step 3). A progress reset takes them along (#232): resetting everything,
or a goal or subgoal, deletes the `turn_content` docs next to the
`turn_history` records it deletes — last, best-effort, so a missing
container or a failed delete never fails the reset. An import of a progress
archive keeps both. The question bank (`questions`) is never touched by
either: it is kept for next year, also the questions the student was the
first to get.

**Manual clean action (deferred admin feature).** A teacher-only
action to purge `turn_history` (and optionally `progress_history`)
for a configurable date range or specific students. Use case: end
of school year — archive everything older than the new course start
date.

The data model supports this (partitioned by `/uid`, bounded by
`turnAt`); the UI/action itself is post-v1. Belief docs don't
depend on `turn_history` content, so deletion is safe — the
conductor will not crash or behave incorrectly with empty turn
history. Only debug/teacher views are affected.

**Other persistence** (`lo_beliefs`, `progress`, `account.calibration`)
is treated as live student state and not cleaned by the same
action. Cleaning those is "reset student" — different feature,
different button, not part of the year-end-archive flow.

### 8.5 Privacy and isolation

- **Cross-student isolation continues at runtime** (per part 3).
  The LLM never sees data about students other than the one being
  graded. Teacher-side aggregations happen post-hoc, in the
  conductor's process.
- **No engagement metrics.** No time-on-question, mouse movements,
  keystrokes, or attention proxies in `turn_history`.
- **No literal student answer text** in `turn_history`. The LLM's
  extracted `loSignals` and `overallQuality` are what's stored.
- **`turn_content` (#228) does hold it**: the answers of minors, and a
  free text field can hold anything. Nothing is filtered; the expiry at
  the end of the school year (8.4) is the limit, or sooner a progress
  reset by the student (#232). Students are told in
  Options, in one sentence: their questions and answers are kept until
  the end of the school year, so their teacher can see where they get
  stuck. None of it goes into the repo, an issue or a PR (#190).

### 8.6 What this section deliberately does not address

- **Detailed dashboard layout.** UI work, follows conductor
  implementation.
- **The replay-with-different-constants tool** for tuning. Future
  work.
- **The clean / archive action UI.** Deferred admin feature; data
  model supports it.
- **Curriculum-health cross-student aggregation surfaces.**
  Data-feasible but post-v1.
