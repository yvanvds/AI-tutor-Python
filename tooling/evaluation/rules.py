"""The evaluation rules, versioned. Pure arithmetic over `turn_history`.

Everything the number depends on lives here, so a grade is recomputable
from the same stored data a student can ask for (PUNTENFORMULE §3.3). The
diagnostics in `diagnostics.py` inform the teacher; they never touch the
number.

Why replay from `turn_history` instead of reading `lo_beliefs`: clients on
an older build wrote docs without the difficulty ratchet and without the
mastery stamp, and applied (or dropped) incidental signals differently.
The turn log is the one record every build wrote the same way. Replaying
it with the rules below and the logged transfer credits reproduces the
stored beliefs for a client that computes as the app does since #167 and
#169 (every build that stamps `clientVersion` on its turns, #165) —
`evaluate.py validate` checks that on demand, with this same replay (#203).
The builds before computed with the symmetric factor and took incidental
negatives as evidence; `replay(asymmetric=False,
drop_incidental_negatives=False)` is that arithmetic. It reproduced
storage for the clients of that day (checked 2026-09-23 on 6EWI and
6WEWI), before the one-time rewrite of `lo_beliefs` put their docs under
the current rules.

Rule set `1.1.3-eval13` = PUNTENFORMULE v1.1.3, replayed from the turn
log. `eval13` (#374) follows the app in not holding a student to a broken
question, from the build that brought it (`QUESTION_FAULT_FROM`, by the
turn's `clientVersion`, `fault_drops`): a multiple-choice pick of the answer
key that the grader called wrong (`keyPicked` with `keyDisputed` on the
record) gives no signal at all — the student chose what the question meant —
and a question the grader called wrong, self-contradictory or missing what
the answer depends on (`questionFlawed`) gives no negative; a positive of it
counts. A dropped signal on the target is no own question, so neither the
stuck count nor the right counts move, and a follow-up finishes nothing on
it (#326). On a follow-up the flag drops the follow-up's own negatives; the
question that started the chain counted as it was, and the draft lists it
for the teacher (`markeer`, #342). A turn from an earlier build replays as
that build wrote it — none of them carries the flags.

`eval12` (#342) skips an oefening the teacher marked as not counting
(`is_excluded`: the field `excluded` on its `turn_history` doc, which
`evaluate.py markeer` writes — an answer pasted from a chatbot). It stays
in the log, but gives no signal and no transfer credit: no μ, no stamp, no
highest level, no own question, and a follow-up on it does not count it
as right (#326). A follow-up that is not marked itself still counts, as a
follow-up: that answer is the student's own. Every command reads it so —
`draft`, `what-if`, `validate`, `replay-beliefs`; `replay(skip_excluded=
False)` is the log as the app read it, which `replay-beliefs
--uitgesloten` compares with to lower what the marked oefeningen gave.
The app does not know the field, so its `lo_beliefs` keep what they took
until that rewrite. Nothing moves without a marking.

`eval11` (#327) lets the mastery guard of `eval9` read the stamp on
the LO's doc, as the app does (`isMastered` → `everMasteredBelief`), where
`validate` and `replay-beliefs` replay (`replay(stamps=...)`). The guard
read only the replay's own stamp, and with `--regels 1.1` that has no thin
stamp from before 1.1 (fewer than two right own questions): 1.1 does not
give it, and the doc keeps it (#168). On build 2.15.0 the app guarded such
an LO and the replay forgot — four docs in 6WEWI read as a deviation
(2026-11-20). With the docs' stamps, `validate --regels 1.1` shows none in
6EWI or 6WEWI. `draft` and `what-if` pass no stamps: they replay by build,
from the log alone, and feeding them the docs' stamps moved no stamp and no
μ on the class data (2026-11-21). No grade moves; `lo_beliefs` needs no
rewrite: the docs are what the app computed.

`eval10` (#326) follows the app's count of a right follow-up from the
build that brought it (`FOLLOW_UP_RIGHT_FROM`, by the turn's
`clientVersion`, `follow_up_counts`): an own question answered `partial`
counts as answered right when a follow-up on it — at either depth of a
chain — is `correct` with a positive first signal on its LO, once per own
question: `own_right` + 1, and `own_right_open` + 1 when the own question
was no multiple choice. The follow-up's weight does not change. A turn
from an earlier build replays as that build wrote it, `--regels 1.1`
included: the teacher chose to apply the rule forward only (2026-11-20),
so `lo_beliefs` needs no rewrite. The variant "na deels juist, onbeperkt"
of the replay on #326.

`eval9` (#311) follows the app's mastery guard from the build that brought
it (`MASTERY_GUARD_FROM`, by the turn's `clientVersion`, `mastery_guard`):
a write without a negative on an LO that is mastered at that moment — the
question's signal, a follow-up, a side signal, a transfer credit — is tried
with forgetting first, and where that would leave the LO under the mean or
the evidence bar, the evidence is added without forgetting
(CONDUCTOR_POLICY §3.4). A negative forgets as before, and so does every
write on the way to mastery. The guard only acts on an LO that is mastered,
and that one has its stamp: no stamp moves, so M and P do not. What moves is
(α, β) of such an LO, which `validate` compares. A turn from an earlier
build replays as that build wrote it, `--regels 1.1` included: the docs it
wrote had no guard. It is variant "C breed" of the replay on #311, the
teacher's choice of 2026-11-18.

`eval8` (#278) follows the app's forgetting per answer from the build that
brought it (`RULES_11_FROM`, by the turn's `clientVersion`, `rules_11`):
before evidence lands on an LO, what it holds above the prior shrinks by
λ = 0.7 (`FORGET`), on every signal that carries weight — the question's,
a follow-up, a side signal, a transfer credit. The cap of 20 stays as a
backstop. It is `Variant(forget=0.7)` of #248, promoted; a turn from an
earlier build replays as that build wrote it, and every stamp from before
stays where the app put it (#168). The stuck rule moved to own questions
(≥ 6 and μ < 0.6, CONDUCTOR_POLICY §4.4); stuck moves neither M nor P, so
the replay only counts them (`LoState.own_questions`).

The same build brings #279, in the same rule set: a positive signal of a
multiple-choice question weighs ×0.5 (`MCQ_POSITIVE`), from the bank's key
or the grader, on the target and from the side — not on a follow-up on
one, which is free text — and the stamp wants a fourth condition: at
least two own questions answered right (`STAMP_OWN_RIGHT_MIN`), one of
them no multiple choice (`STAMP_OWN_RIGHT_NON_MCQ_MIN`). The replay counts
them over the whole log, every build (`LoState.own_right`,
`LoState.own_right_open`), as the app keeps them (`ownQuestionsRight`,
`ownQuestionsRightNonMcq` on `lo_beliefs`); the app starts its count at
the release, so `validate` agrees on a doc the release filled (#281). It
is `Variant(min_own_right=2, min_open_right=1, mcq_positive=0.5)` of #248.

#275, in the same build and rule set, changes which questions the app asks,
not what an answer does to a belief: stuck LOs, open core LOs (of earlier
roots too) and thin stamps from before 1.1 come back as rechecks, a stuck
one a notch lower first (`difficulty` on the record says so), and every
replayed turn already says what was asked. So the replay needs no rule of
its own for it. It reads why a recheck came (`recheckRule` on the turn,
`DirectAnswer.recheck_rule`), and it offers the two judgements the app
makes on a doc: `is_stuck` (at least `STUCK_OWN_QUESTIONS_MIN` own
questions and μ under `STUCK_MEAN`) and `is_thin_stamp` (a stamp on fewer
than `STAMP_OWN_RIGHT_MIN` right own questions). On the replay the counts
are always known; in the app a doc from before 1.1 keeps them missing, and
so is no thin stamp, until the release fills them (#281).

`eval7` (#276) follows the app's stamp from the build that fixed it
(`STAMP_RULES_276_FROM`, by the turn's `clientVersion`): mastery needs
evidence ≥ 5.75 instead of 4 (two right answers, not one — in the lesson
time one strong positive at hard reached 5.5 and a stamp), and a signal on
another LO of the active subgoal than the question's target moves no
ratchet. A turn from an earlier build replays as that build wrote it, so
every stamp from before stays where the app put it, as in the app (#168).

`eval6` (#219) weighs supervised evidence ×1.25, as the app does
(`PolicyConstants.supervisedWeightFactor`): every signal of an oefening in
the lesson time of the student's class, 10 minutes before and after each
lesson included, and its transfer credits. Supervision used to wait on
Anchor and the factor never bit; since #219 the app reads it from the
timetable (`config/classes`, #218). The turns from before that are all
`home` on the record, so `draft` and `what-if` replay them by the
timetable too (`by_timetable`): `turnAt`, in Belgian local time, against
the lessons of the class as the doc has them now. An oefening the app
recorded as `supervised` stays supervised. That makes the weight and the
tally on the proposal the same over the whole year, without rewriting
`turn_history`. M and P can move: a supervised answer weighs more, both
ways. `validate` keeps the recorded provenance — what the app weighed.
A class without lesson hours can count every oefening as lesson
(`alwaysLesson` on its entry, #365, the middenjury): then `by_timetable`
makes every turn supervised, also the ones from before the teacher set
that, as the app reads a new one. No new rule set: a class without the
flag replays as before.

`eval5` (#204) follows the conductor in skipping an *incidental*
neutral (an LO of an earlier subgoal, CONDUCTOR_POLICY §2.4): nobody asked
that LO and the grader saw nothing either way, so the app writes nothing
since #204 — no state at the prior, no clock — and only logs it. `eval4`
wrote it, as the app did before: a state for an LO that only such a
neutral reached, and a clock that read an old LO as fresh. M and P do
not move (a neutral weighs nothing, and decay composes exactly);
*verouderd* and *nooit bevraagd* on the proposal can.

`eval4` (#202) replays a direct `neutral` signal as the conductor writes it
(CONDUCTOR_POLICY §3.1): no weight, but a write all the same — the belief
decayed to that moment, the clock (`last_at`), the probe clock
(`last_direct_at`, the app's `lastProbedAt`) and the cleared review flag
(`regressed_at`), and the LO's state created at the prior if it had none.
`eval3` skipped neutrals: a clock too early where the last write was a
neutral, and no state — "never probed", stale — for an LO that only
neutrals reached, where the app has a doc. A fidelity fix, like `eval3`.

v1.0.17 and v1.0.18 (#187, #188) change nothing in M or P; they add
the recheck ("controlevraag", CONDUCTOR_POLICY §2.6), a direct question
about an LO of an earlier subgoal asked while the student works on
another. `eval3` (#195) reads those turns, and the warm-up reviews
("opfrisvraag", §1.5) that work the same way, as the conductor does
(`turn_scope`): the question's target is a direct probe of its LO, and
every other signal of the turn is read against the subgoal the student
was on — where `eval2` took the old subgoal for the active one, counting
its other LOs as direct and dropping the active subgoal's LOs as forward
references. A fidelity fix to the replay, like `eval2`.

`eval2` changed nothing in the formula either: the replay also applies
the transfer credits the conductor logged (`transferCredits`, CONDUCTOR_POLICY
§3.7), which `eval1` skipped and therefore under-read on every doc that
took one — a fidelity fix to the replay, closing the README's known limit.
Credits aside it computes exactly what `1.0.10-eval1` computed; what
changed there is the formula around it. That set was v1.0.10 with three
deliberate departures,
each decided with the teacher on 2026-09-23, which the formula has since
taken over (v1.0.12–v1.0.14):

  * asymmetric difficulty factor (#169): a wrong answer on `hard` weighs
    ×0.6, on `easy` ×1.4 — so μ becomes level-aware and promotion on the
    calibration ladder no longer pushes a student out of mastery;
  * the grade reads the one-way mastery stamp (#168): once an LO met the
    three conditions it stays demonstrated for grading;
  * incidental *negative* signals (grader remarks about an earlier subgoal's
    LO while grading another) are not evidence (#167).

and P = M. In `1.0.10-eval1` that was a framing choice (M_start = 0 for a
first report, so G = M/100 and the 60/40 mix collapsed to M); since
PUNTENFORMULE v1.0.16 (#191) it is the rule itself: the growth term G, and
with it M_start, is gone from the formula, in the app as here.
"""

from __future__ import annotations

import dataclasses
import datetime as dt
import re
from collections.abc import Callable, Mapping
from dataclasses import dataclass, field
from typing import NamedTuple

RULES_VERSION = "1.1.3-eval13"

PRIOR = 1.0
# A backstop since #278: forgetting keeps the evidence under 14.
EVIDENCE_CAP = 20.0
# `PolicyConstants.forgetFactor` (λ, #278): the evidence above the prior
# shrinks by this before every write that carries weight. From the build
# that brought it (`rules_11`); the teacher chose 0.7 on the replay of #248.
FORGET = 0.7
RULES_11_FROM = (2, 13, 0)
# The mastery guard (#311, `belief_math.applyEvidence`): from the build that
# brought it, a write without a negative on a mastered LO does not forget
# where forgetting would take the LO under the bar (`mastery_guard`).
MASTERY_GUARD_FROM = (2, 15, 0)
# #326 (`belief_math.countsAsRightOwnQuestion`): from the build that brought
# it, a right follow-up on an own question answered `partial` counts that
# own question as right (`follow_up_counts`).
FOLLOW_UP_RIGHT_FROM = (2, 16, 0)
# #374 (`QuestionFault` in the conductor): from the build that brought it, a
# pick of a key the grader called wrong gives no signal, and a question the
# grader called flawed gives no negative (`fault_drops`). The next release
# after 3.1.0+35.
QUESTION_FAULT_FROM = (3, 2, 0)
# #279, from the same build: a right pick weighs half
# (`PolicyConstants.multipleChoicePositiveFactor`), and the stamp wants two
# own questions answered right, one of them no multiple choice
# (`PolicyConstants.masteryRightOwnQuestionsMin`,
# `masteryRightNonMcqQuestionsMin`).
MCQ_POSITIVE = 0.5
STAMP_OWN_RIGHT_MIN = 2
STAMP_OWN_RIGHT_NON_MCQ_MIN = 1
# The stuck rule since #278 (`PolicyConstants.stuckOwnQuestionsMin`,
# `stuckMeanCeiling`): at least this many own questions and a decayed mean
# under this. Since #275 a stuck LO comes back as a recheck.
STUCK_OWN_QUESTIONS_MIN = 6
STUCK_MEAN = 0.6
DECAY_HALF_LIFE_DAYS = 60.0  # the conductor decays on every write; replay must too

WEIGHT = {"strong": 2.0, "moderate": 1.0, "weak": 0.5}
POS_FACTOR = {"easy": 0.6, "medium": 1.0, "hard": 1.4}
NEG_FACTOR = {"easy": 1.4, "medium": 1.0, "hard": 0.6}  # #169; symmetric would equal POS_FACTOR
# A transfer credit is a weak positive at `medium` (`belief_math.transferCreditDeltas`,
# CONDUCTOR_POLICY §3.7), times the provenance factor like every other signal.
TRANSFER_CREDIT_ALPHA = WEIGHT["weak"] * POS_FACTOR["medium"]
# `PolicyConstants.supervisedWeightFactor` (PUNTENFORMULE §2.7): a supervised
# oefening's signals weigh ×1.25, a home one's ×1.0. Since #219 supervised
# means "in the lesson time of the class" (`by_timetable`), so the factor bites
# on most oefeningen; the teacher kept it at 1.25 (2026-10-04).
SUPERVISED_WEIGHT_FACTOR = 1.25
# `ScheduleSupervisionSource.margin`: a lesson counts from 10 minutes before
# its start to 10 minutes after its end.
LESSON_MARGIN_MINUTES = 10

MASTERY_MEAN = 0.80
# `PolicyConstants.masteryEvidenceMin` since #276: two right answers, not one.
MASTERY_EVIDENCE = 5.75
# What the builds before #276 stamped on, and how they moved the ratchets:
# a turn without `clientVersion`, or from a build before this one, replays
# with these (`stamp_rules_276`).
MASTERY_EVIDENCE_BEFORE_276 = 4.0
STAMP_RULES_276_FROM = (2, 12, 0)

WEIGHT_EXTENSION = 0.6
WEIGHT_DIFFICULTY = 0.4
PASS_MARK = 50

DIFF_ORDER = {None: -1, "easy": 0, "medium": 1, "hard": 2}


def parse_at(s: str) -> dt.datetime:
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00"))


# ---- lesson time (#219) -------------------------------------------------------


def _last_sunday(year: int, month: int) -> dt.date:
    last = dt.date(year, month, 31)  # March and October both have 31 days
    return last - dt.timedelta(days=(last.weekday() + 1) % 7)


def belgian_time(at: dt.datetime) -> dt.datetime:
    """[at] on a Belgian wall clock: CET (UTC+1), and CEST (UTC+2) from the
    last Sunday of March to the last Sunday of October, both at 01:00 UTC —
    the EU rule. The laptops run on Belgian time and the app compares a
    lesson in local time (`LessonSlot.contains`); `zoneinfo` would do this,
    but it has no time zone data on Windows without the `tzdata` package, and
    the tooling uses the standard library only. A naive [at] is UTC."""
    utc = at.replace(tzinfo=dt.timezone.utc) if at.tzinfo is None else at.astimezone(dt.timezone.utc)
    summer_from = dt.datetime.combine(_last_sunday(utc.year, 3), dt.time(1), tzinfo=dt.timezone.utc)
    summer_until = dt.datetime.combine(_last_sunday(utc.year, 10), dt.time(1), tzinfo=dt.timezone.utc)
    hours = 2 if summer_from <= utc < summer_until else 1
    return utc.astimezone(dt.timezone(dt.timedelta(hours=hours)))


def _clock_minute(text) -> int | None:
    """`HH:MM` (or `H:MM`) as minutes after midnight; None for anything
    else, `24:00` included — `parseClockMinute` in the app."""
    if not isinstance(text, str):
        return None
    m = re.fullmatch(r"\s*([0-9]{1,2}):([0-9]{2})\s*", text)
    if not m:
        return None
    hour, minute = int(m.group(1)), int(m.group(2))
    if hour > 23 or minute > 59:
        return None
    return hour * 60 + minute


class Lesson(NamedTuple):
    """One weekly lesson of a class (`LessonSlot`), in local wall-clock
    time: ISO weekday (Monday 1 … Sunday 7), start and end in minutes after
    midnight."""

    weekday: int
    start: int
    end: int


def _class_entry(classes_doc: dict | None, class_name: str) -> dict | None:
    """The entry of [class_name] in the `config/classes` doc (#218), found
    as the app finds it (`ClassList.fromDoc`): a name matches exactly,
    spaces around it aside, and the first entry of a name counts. `None`
    without a doc or a class."""
    key = (class_name or "").strip()
    if not key or not isinstance(classes_doc, dict):
        return None
    for entry in classes_doc.get("classes") or []:
        if not isinstance(entry, dict):
            continue
        name = entry.get("name")
        if isinstance(name, str) and name.strip() and name.strip() == key:
            return entry
    return None


def lessons_of(classes_doc: dict | None, class_name: str) -> list[Lesson]:
    """The lessons of [class_name] in the `config/classes` doc (#218), read
    as the app reads them (`ClassList.fromDoc`): the entry as
    `_class_entry` finds it, and a lesson that cannot be one — a weekday
    outside 1–7, a time that is not `HH:MM`, an end not after the start — is
    left out. No doc, no class or no lessons: none. Whether they count is
    `always_lesson`'s to say too (#365)."""
    entry = _class_entry(classes_doc, class_name)
    if entry is None:
        return []
    out = []
    for raw in entry.get("lessons") or []:
        if not isinstance(raw, dict):
            continue
        day = raw.get("weekday")
        start, end = _clock_minute(raw.get("start")), _clock_minute(raw.get("end"))
        if isinstance(day, bool) or not isinstance(day, (int, float)):
            continue
        if isinstance(day, float) and not day.is_integer():
            continue
        if not 1 <= int(day) <= 7 or start is None or end is None or end <= start:
            continue
        out.append(Lesson(int(day), start, end))
    return sorted(out)


def always_lesson(classes_doc: dict | None, class_name: str) -> bool:
    """Whether [class_name] counts every oefening as work in the lesson
    (#365, `SchoolClass.alwaysLesson`): `alwaysLesson: true` on its entry,
    exactly `true`, as the app reads it. A class without lesson hours, such
    as the middenjury's; its stored lessons then no longer count."""
    entry = _class_entry(classes_doc, class_name)
    return entry is not None and entry.get("alwaysLesson") is True


def during_lesson(lessons: list[Lesson], at: dt.datetime, margin_minutes: int = LESSON_MARGIN_MINUTES) -> bool:
    """Whether [at], on a Belgian wall clock, falls in one of [lessons],
    [margin_minutes] before the start and after the end included, both ends
    included, to the second (`LessonSlot.contains`). The margin stays within
    the lesson's own day."""
    local = belgian_time(at)
    second = local.hour * 3600 + local.minute * 60 + local.second
    margin = margin_minutes * 60
    return any(
        local.isoweekday() == lesson.weekday and lesson.start * 60 - margin <= second <= lesson.end * 60 + margin
        for lesson in lessons
    )


def recorded_supervised(turn: dict) -> bool:
    """The provenance the app recorded and weighed the turn with; a missing
    field reads as `home` (`EvidenceProvenance.parse`)."""
    return turn.get("provenance") == "supervised"


def by_timetable(lessons: list[Lesson], always: bool = False) -> Callable[[dict], bool]:
    """Whether a turn counts as supervised by the rule since #219: the app
    recorded it as `supervised`, or its `turnAt` falls in one of [lessons]
    (`during_lesson`). The turns from before #219 are all `home` on the
    record; this reads them as the app reads a new one. An oefening the app
    recorded as `supervised` stays so even when its lesson has since moved:
    the record is what the app weighed. With [always] — a class that counts
    every oefening as lesson (#365, `always_lesson`) — every turn is
    supervised, the ones from before the teacher set that included."""

    def supervised(turn: dict) -> bool:
        return always or recorded_supervised(turn) or during_lesson(lessons, parse_at(turn["turnAt"]))

    return supervised


def supervision_of(classes_doc: dict | None, class_name: str) -> Callable[[dict], bool]:
    """The rule `draft` and `what-if` replay class [class_name] with, as
    the app reads it (`ScheduleSupervisionSource.provenanceAt`):
    `by_timetable` over the lessons of the class and its `always_lesson`."""
    return by_timetable(lessons_of(classes_doc, class_name), always_lesson(classes_doc, class_name))


def build_version(turn: dict) -> tuple[int, ...] | None:
    """The `clientVersion` of the build that wrote [turn] (#165), as
    numbers without the build suffix: "2.12.0+29" is (2, 12, 0). None for a
    turn without it, or one that does not parse."""
    m = re.match(r"(\d+)\.(\d+)\.(\d+)", turn.get("clientVersion") or "")
    return tuple(int(x) for x in m.groups()) if m else None


def stamp_rules_276(turn: dict) -> bool:
    """Whether the build that wrote [turn] stamps as the app does since
    #276: evidence ≥ `MASTERY_EVIDENCE`, and ratchets only for the
    question's target. Older builds, and turns without `clientVersion`,
    stamped at `MASTERY_EVIDENCE_BEFORE_276` and moved the ratchets on
    every direct signal."""
    v = build_version(turn)
    return v is not None and v >= STAMP_RULES_276_FROM


def rules_11(turn: dict) -> bool:
    """Whether the build that wrote [turn] computes with formula 1.1:
    forgetting per answer (`FORGET`, #278), a pick at half weight and the
    stamp's fourth condition (#279), and the stamp of #276. Older builds,
    and turns without `clientVersion`, only shrank at the cap."""
    v = build_version(turn)
    return v is not None and v >= RULES_11_FROM


def mastery_guard(turn: dict) -> bool:
    """Whether the build that wrote [turn] has the mastery guard (#311):
    an answer that is not wrong never takes mastery away. Older builds, and
    turns without `clientVersion`, forgot on every write of 1.1."""
    v = build_version(turn)
    return v is not None and v >= MASTERY_GUARD_FROM


def follow_up_counts(turn: dict) -> bool:
    """Whether the build that wrote [turn] counts a right follow-up on an
    own question answered `partial` as that own question answered right
    (#326). Older builds, and turns without `clientVersion`, counted no
    follow-up."""
    v = build_version(turn)
    return v is not None and v >= FOLLOW_UP_RIGHT_FROM


def question_faults(turn: dict) -> bool:
    """Whether the build that wrote [turn] drops the signals a fault of the
    question covers (#374). Older builds, and turns without `clientVersion`,
    knew no fault and wrote no flag for one."""
    v = build_version(turn)
    return v is not None and v >= QUESTION_FAULT_FROM


def fault_drops(turn: dict, kind: str) -> bool:
    """Whether the conductor dropped a signal of [kind] on [turn] because the
    question itself was wrong (#374, `QuestionFault.covers`): every signal of
    a pick of the answer key the grader called wrong (`keyPicked` with
    `keyDisputed`), a negative of a question the grader called flawed
    (`questionFlawed`). Only from `QUESTION_FAULT_FROM`."""
    if not question_faults(turn):
        return False
    if turn.get("keyPicked") is True and turn.get("keyDisputed") is True:
        return True
    return turn.get("questionFlawed") is True and kind == "negative"


def is_flawed(turn: dict) -> bool:
    """A turn on which the grader called the question itself wrong or
    unclear (#374): `questionFlawed` on the record. The app flags it for the
    teacher; `draft` lists it, so the teacher can mark the question with
    `markeer` (#342) — on a follow-up, the question that started the chain."""
    return turn.get("questionFlawed") is True


def is_audit(turn: dict) -> bool:
    """An audit record: the stub `TurnHistoryService.appendAudit` writes for
    an empty-objectives block, a redirect after a deleted subgoal or a
    provenance gap (#107) (CONDUCTOR_POLICY §8.1). No question was asked, so `questionType` is
    empty, and its `wrong` and `medium` are placeholders. It is no
    oefening: the app counts it nowhere (`listTurnsBetween` tests
    `questionType.isEmpty`), and neither does the tooling (#171, #201)."""
    return not turn.get("questionType")


def is_excluded(turn: dict) -> bool:
    """An oefening the teacher marked as not counting (#342): its
    `turn_history` doc has the field `excluded`, as `evaluate.py markeer`
    writes it — `{"reason": "chatbot", "signs": [...], "decidedAt": ...}`.
    The app does not read the field; the replay skips the oefening's
    signals and transfer credits (`replay(skip_excluded=True)`)."""
    return bool(turn.get("excluded"))


class DirectAnswer(NamedTuple):
    """One direct question about an LO, as the replay counted it: what the
    concept shows under *laatste vragen* (#189)."""

    at: dt.datetime
    signal: str  # positive | negative | neutral
    strength: str
    difficulty: str
    # "recheck" (controlevraag, CONDUCTOR_POLICY §2.6) or "warmup"
    # (opfrisvraag, §1.5) when this LO was the question's target on such a
    # turn: asked while the student worked on another subgoal.
    asked_as: str = ""
    # The question bank's answer key decided, not the grader (`gradedByKey`,
    # #186): a multiple-choice pick on a bank question, its target LO only.
    by_key: bool = False
    # Why the recheck brought the LO back (`recheckRule`, #275): "open",
    # "nearGoal", "unconfirmed", "stuck" or "thin"; "" for any other
    # question, and for a recheck written before the field.
    recheck_rule: str = ""


@dataclass
class LoState:
    """One LO as the conductor stored it. A state exists where the app has
    a doc in `lo_beliefs` (a direct neutral signal creates one too, #202;
    an incidental one does not, #204)."""

    alpha: float = PRIOR
    beta: float = PRIOR
    # `lastUpdatedAt`: every write, a direct neutral one included (#202).
    last_at: dt.datetime | None = None
    positive_at_calibrated_at: dt.datetime | None = None
    first_mastered_at: dt.datetime | None = None
    ratchet: str | None = None
    # Direct probes of the LO, neutral ones included: the questions asked.
    n_direct: int = 0
    # The app's direct-probe clock `lastProbedAt` (#187): what the one-time
    # post-release replay can backfill on docs without it (README).
    last_direct_at: dt.datetime | None = None
    direct_signals: list[DirectAnswer] = field(default_factory=list)
    # Where the rest of the belief came from (#189), counted after the
    # conductor's filter — only what reached this LO in the replay. A
    # follow-up (§6.2) and an incidental signal (§2.4) move (α, β) but are
    # no question. An incidental negative weighs nothing since #167; it is
    # counted where the app has a doc to flag, and creates none. An
    # incidental neutral is not replayed at all (#204).
    n_follow_up_pos: int = 0
    n_follow_up_neg: int = 0
    n_incidental_pos: int = 0
    n_incidental_neg: int = 0
    n_transfer: int = 0  # transfer credits (§3.7)
    # The direct signals on this LO from a question about another LO — of
    # the same subgoal, or of the active one on a warm-up or recheck — in
    # `n_direct`, but no own question (#396). They move μ; since #276 they
    # raise no ratchet. A neutral one is in neither.
    n_other_pos: int = 0
    n_other_neg: int = 0
    # The warm-up review flag `regressedAt` (#112, #167), as the app keeps
    # it: set by an incidental negative on a once-demonstrated LO, kept if
    # already set, cleared by every write that is not incidental (§2.4),
    # follow-ups and neutrals included.
    regressed_at: dt.datetime | None = None
    # The LO's own questions (#278): a direct question with the LO as its
    # target, no follow-up, once per question whichever way it went — what
    # the app counts as `ownQuestions` for the stuck rule.
    own_questions: int = 0
    # The LO's own questions answered right — a `correct` answer with a
    # positive signal on it, once per question, or from 2.16.0 one answered
    # `partial` and finished right in a follow-up (#326) — all of them and
    # those that were no multiple choice: the app's `ownQuestionsRight` and
    # `ownQuestionsRightNonMcq`, the stamp's fourth condition since 1.1
    # (#279). And the run of the streak, for a `Variant` (#246).
    own_right: int = 0
    own_right_open: int = 0
    own_streak: int = 0
    # The first oefening marked as not counting (#342, `is_excluded`) that
    # wrote this LO — a signal, a neutral one included, or a transfer
    # credit — on a replay that reads them (`skip_excluded=False`). Where
    # `replay-beliefs --uitgesloten` may take a stamp away from.
    first_excluded_at: dt.datetime | None = None

    @property
    def mean(self) -> float:
        return self.alpha / (self.alpha + self.beta)

    @property
    def evidence(self) -> float:
        return self.alpha + self.beta

    @property
    def n_direct_pos(self) -> int:
        """The questions answered right."""
        return sum(1 for d in self.direct_signals if d.signal == "positive")

    def mastered_at(self, evidence_min: float = MASTERY_EVIDENCE) -> bool:
        """The three conditions of CONDUCTOR_POLICY §4.1, with the evidence
        bar of the build that wrote the turn (`stamp_rules_276`)."""
        return (
            self.mean >= MASTERY_MEAN
            and self.evidence >= evidence_min
            and self.positive_at_calibrated_at is not None
        )

    @property
    def demonstrated(self) -> bool:
        """What the grade reads (#168): the one-way stamp."""
        return self.first_mastered_at is not None


def _decay(a: float, b: float, last: dt.datetime | None, now: dt.datetime) -> tuple[float, float]:
    if last is None or now <= last:
        return a, b
    d = 0.5 ** (((now - last).total_seconds() / 86400.0) / DECAY_HALF_LIFE_DAYS)
    return PRIOR + (a - PRIOR) * d, PRIOR + (b - PRIOR) * d


def decayed(lo: LoState, now: dt.datetime) -> tuple[float, float]:
    """(α, β) of [lo] decayed from its clock to [now], as the app decays at
    its next write; as they are at or before the clock. Composable: decayed
    to a moment and on from there is decayed in one go (#328)."""
    return _decay(lo.alpha, lo.beta, lo.last_at, now)


def _apply(a: float, b: float, da: float, db: float) -> tuple[float, float]:
    """Cap-then-add, as `belief_math.applyEvidence`."""
    nd = da + db
    if a + b + nd > EVIDENCE_CAP:
        excess_capacity = EVIDENCE_CAP - 2 * PRIOR - nd
        existing_excess = a + b - 2 * PRIOR
        if existing_excess > 0 and excess_capacity > 0:
            s = excess_capacity / existing_excess
            a = PRIOR + (a - PRIOR) * s
            b = PRIOR + (b - PRIOR) * s
        elif excess_capacity <= 0:
            a = b = PRIOR
    return a + da, b + db


@dataclass(frozen=True)
class Variant:
    """A candidate rule for formula 1.1 (#249), replayed beside the current
    one to compare them (#248). No rule set of its own: `Variant()` is the
    rule set of now, each turn by the build that wrote it. The chosen ones,
    `forget=0.7` (#278) and `min_own_right=2, min_open_right=1,
    mcq_positive=0.5` (#279), are that rule set since `eval8`; `as_11`
    replays every turn with them.

    An *own question* is a direct question with the LO as its target, no
    follow-up; it is *right* when the answer was `correct` and the signal on
    the LO positive. A `partial` with a positive signal is not right — until
    a follow-up on it is, from the build of #326 (`follow_up_after_partial`)."""

    # Every turn replays with the stamp rules of #276, whatever build wrote
    # it: what the candidate would have done on these answers, not what the
    # app did.
    as_276: bool = False
    # Every turn replays with the rules of 1.1 (`rules_11`, the stamp of
    # #276 with it), whatever build wrote it: what 1.1 would have made of
    # the answers from before it.
    as_11: bool = False
    # #278: before evidence lands on an LO, what it holds above the prior
    # shrinks by this factor (λ). The cap stays, as a backstop it hardly
    # reaches. With `forget_own_only` only an own question shrinks. Set,
    # it holds for every turn; unset, a turn of 1.1 forgets by `FORGET`.
    forget: float | None = None
    forget_own_only: bool = False
    # #246: this many own questions right in a row stamp the LO, whatever
    # μ. Only an answer at `streak_level` or higher and no multiple choice
    # (unless `streak_counts_mcq`) counts; a right one that does not count
    # leaves the run alone, a neutral too, anything else ends it.
    streak: int | None = None
    streak_level: str = "medium"
    streak_counts_mcq: bool = False
    # #279: no stamp before this many own questions right, and this many of
    # them no multiple choice. Set, it holds for every turn; unset, a turn
    # of 1.1 asks `STAMP_OWN_RIGHT_MIN` and `STAMP_OWN_RIGHT_NON_MCQ_MIN`.
    min_own_right: int | None = None
    min_open_right: int | None = None
    # #279: the weight of a positive signal on a multiple-choice turn, not
    # a follow-up on one. Set, it holds for every turn; unset, a turn of
    # 1.1 weighs `MCQ_POSITIVE`.
    mcq_positive: float | None = None
    # #311: the mastery guard on every turn (True) or on none (False),
    # whatever build wrote it; unset, a turn of a build that has it
    # (`mastery_guard`). `as_11` does not set it: the docs `--regels 1.1`
    # wrote, and the builds of 1.1 before the guard, had none.
    mastery_guard: bool | None = None
    # #326: a right follow-up on an own question answered `partial` counts
    # that own question as right, on every turn (True) or on none (False),
    # whatever build wrote it; unset, a turn of a build that does
    # (`follow_up_counts`). `as_11` does not set it: the rule applies
    # forward only.
    follow_up_after_partial: bool | None = None


CURRENT = Variant()


def _shrink(a: float, b: float, factor: float) -> tuple[float, float]:
    return PRIOR + (a - PRIOR) * factor, PRIOR + (b - PRIOR) * factor


def _mastered_now(lo: LoState, a: float, b: float, min_right: int, min_open: int, doc_stamped: bool = False) -> bool:
    """`belief_math.isMastered` on the decayed belief `(a, b)`: mean and
    evidence at today's bar, a positive at calibration, and the stamp or
    the right own questions the stamp wants. The stamp is the replay's, or
    [doc_stamped]: the doc's, which the app reads (#327)."""
    return (
        a / (a + b) >= MASTERY_MEAN
        and a + b >= MASTERY_EVIDENCE
        and lo.positive_at_calibrated_at is not None
        and (lo.demonstrated or doc_stamped or (lo.own_right >= min_right and lo.own_right_open >= min_open))
    )


def _doc_stamped(stamps: Mapping[tuple[str, str], dt.datetime], key: tuple[str, str], now: dt.datetime) -> bool:
    """Whether the doc of [key] had its stamp before the write at [now]:
    one strictly earlier. The app stamps when it writes, a second or so
    after `turnAt`; `replay-beliefs` writes a replayed stamp at `turnAt`,
    and before that oefening's write the doc had none."""
    at = stamps.get(key)
    return at is not None and at < now


def _add_positive(a: float, b: float, da: float, forget: float | None, guarded: bool) -> tuple[float, float]:
    """A positive of weight [da] on the decayed `(a, b)`: forget, then
    cap-then-add. [guarded] (#311): the LO is mastered now and the turn's
    build has the mastery guard — where forgetting would leave it under the
    mean or the evidence bar, the weight is added without forgetting."""
    if forget is None:
        return _apply(a, b, da, 0.0)
    na, nb = _apply(*_shrink(a, b, forget), da, 0.0)
    if guarded and da > 0 and not (na / (na + nb) >= MASTERY_MEAN and na + nb >= MASTERY_EVIDENCE):
        return _apply(a, b, da, 0.0)
    return na, nb


def _stamps(lo: LoState, evidence_min: float, v: Variant, min_right: int, min_open: int) -> bool:
    if lo.own_right < min_right or lo.own_right_open < min_open:
        return False
    if v.streak and lo.own_streak >= v.streak:
        return True
    return lo.mastered_at(evidence_min)


def same_root_backward(goals: dict, signal_sg: str, active_sg: str) -> bool:
    """The conductor's filter for an incidental signal: same root goal, and
    the signal's subgoal is not later in the curriculum than the active one."""
    a, s = goals.get(active_sg), goals.get(signal_sg)
    return bool(
        a and s and a.get("parentId") == s.get("parentId") and s.get("order", 0) <= a.get("order", 0)
    )


@dataclass(frozen=True)
class TurnScope:
    """How the conductor read a turn's signals (`Conductor.integrateAnswer`).

    `probed` is the subgoal of the question's target LO (`subgoalId` on the
    record), `active` the subgoal the student was on, `target` the LO the
    question was about. They differ only on a warm-up review (`isWarmUp`,
    CONDUCTOR_POLICY §1.5) or a recheck (`isRecheck`, §2.6): a direct
    question about an LO of another subgoal (`QuestionPlan.offSubgoal`)."""

    active: str
    probed: str
    target: str | None

    @property
    def off_subgoal(self) -> bool:
        return self.active != self.probed

    def reading(self, goals: dict, signal_sg: str, lo_id: str) -> str | None:
        """`"direct"`, `"incidental"` (§2.4), or None when the conductor
        drops the signal (another root, or later than the active subgoal).
        Direct: an LO of the active subgoal, or the target of a warm-up or
        recheck — ratchets, stamp and probe clock included. Anything else,
        another LO of the warm-up's subgoal included, is incidental."""
        if signal_sg == self.active:
            return "direct"
        if self.off_subgoal and signal_sg == self.probed and lo_id == self.target:
            return "direct"
        if same_root_backward(goals, signal_sg, self.active):
            return "incidental"
        return None


def turn_scope(turn: dict, goals: dict) -> TurnScope:
    """The turn's scope as the conductor had it.

    Since #187 the app names the active subgoal on every warm-up and
    recheck (`activeSubgoalId`). A warm-up from an older build does not,
    but its `loStatusAfter` lists the active subgoal's LOs (the conductor
    reports them on every turn), so the one other subgoal of the same root
    whose objectives cover them is the active one. When nothing singles
    one out — no status, or a goal tree edited since — the probed subgoal
    stands in: the `eval2` reading, a known limit (README, Grenzen)."""
    probed = turn["subgoalId"]
    targets = turn.get("targetLOIds") or []
    active = turn.get("activeSubgoalId")
    if not active and (turn.get("isWarmUp") or turn.get("isRecheck")):
        active = _active_from_status(turn, goals, probed)
    return TurnScope(active or probed, probed, targets[0] if targets else None)


def _active_from_status(turn: dict, goals: dict, probed: str) -> str | None:
    status = {s.get("loId") for s in turn.get("loStatusAfter") or []} - {None}
    root = (goals.get(probed) or {}).get("parentId")
    if not status or not root:
        return None
    hits = [
        sid
        for sid, g in goals.items()
        if sid != probed
        and g.get("parentId") == root
        and status <= {o.get("id") for o in g.get("objectives") or []}
    ]
    return hits[0] if len(hits) == 1 else None


def replay(
    turns: list[dict],
    goals: dict,
    *,
    asymmetric: bool = True,
    drop_incidental_negatives: bool = True,
    apply_transfer_credits: bool = True,
    supervised: Callable[[dict], bool] = recorded_supervised,
    variant: Variant = CURRENT,
    stamps: Mapping[tuple[str, str], dt.datetime] | None = None,
    skip_excluded: bool = True,
) -> dict[tuple[str, str], LoState]:
    """Replays the student's whole turn log into per-LO states.

    [variant] replays a candidate rule for 1.1 instead (#248); the default
    is the rule of now.

    [skip_excluded] (#342, `eval12`): an oefening the teacher marked as not
    counting (`is_excluded`) gives no signal and no transfer credit. It is
    still an oefening of its own, so it ends a follow-up chain as any
    question does, and a follow-up on it finishes nothing (#326); a
    follow-up that is not marked itself counts as one. False replays the
    marked oefeningen as the app read them, and notes on each LO the first
    of them that wrote it (`LoState.first_excluded_at`): the replay "with"
    that `replay-beliefs --uitgesloten` compares the default to.

    [stamps] are the stamps on the student's `lo_beliefs` docs, per LO (the
    stamp the app reads, `evaluate.app_stamp`), for the mastery guard
    (#311, #327). The app decides the guard on the doc (`isMastered` reads
    `everMasteredBelief`), so with them an LO counts as stamped there from
    its doc's stamp on (`_doc_stamped`), whether the replay gives that stamp
    or not: a stamp from before 1.1 on fewer than two right own questions,
    which `--regels 1.1` does not replay and no rewrite clears (#168), or a
    stamp only 1.1 gives on a replay by build. `validate` and
    `replay-beliefs` pass them, to compare to and write what the app
    computed. Only the guard reads them: the replay's own stamp, which the
    grade reads, comes from the log alone. None, as `draft` and `what-if`
    replay: the replay's own stamps only, a model by build of its own
    (README, `eval11`).

    [supervised] says which turns weigh ×`SUPERVISED_WEIGHT_FACTOR`, every
    signal and transfer credit of the turn (PUNTENFORMULE §2.7). The default
    is the provenance the app recorded — what it weighed, so what `validate`
    compares to; `draft` and `what-if` pass `by_timetable` (#219).

    The defaults are the app's own arithmetic since #167 and #169: what
    `draft` grades on and what `validate` compares `lo_beliefs` to (#203).
    `asymmetric=False, drop_incidental_negatives=False` is the arithmetic
    of the builds before, which write no `clientVersion` (#165).
    `apply_transfer_credits=False` is the `eval1` replay, which skipped the
    credits and under-read every doc that took one.

    A direct `neutral` signal goes down the same write as the others
    (#202, CONDUCTOR_POLICY §3.1): no weight, so `(α, β)` only decay to its
    moment, but the clock moves, the state is created at the prior, and
    (not on a follow-up) the probe clock moves; the review flag clears. An
    incidental neutral (§2.4) is skipped: the app writes nothing for it
    since #204. `regressed_at` follows the app since #167, and the
    incidental neutral since #204, whatever the keyword arguments: the
    builds before #204 wrote that neutral, but it moves neither M nor P.
    """
    st: dict[tuple[str, str], LoState] = {}
    stamps = stamps or {}
    # #326: the own question of the follow-up chain under way, while its
    # answer was `partial` and it has not counted as right — its LO's key.
    # A follow-up only ever comes right after its own question (§6.5); any
    # turn that is no follow-up starts a new chain, as in the conductor
    # (`Conductor._partialOwnQuestion`).
    partial_own: tuple[str, str] | None = None
    for t in turns:
        now = parse_at(t["turnAt"])
        follow_up = t.get("isFollowUp") is True
        if not follow_up:
            partial_own = None
        excluded = is_excluded(t)
        if excluded and skip_excluded:
            # #342: in the log, and no evidence. A marked own question has
            # just ended the chain, so its follow-up finishes nothing; a
            # marked follow-up leaves the chain to the next one.
            continue
        counts_follow_up = (
            variant.follow_up_after_partial if variant.follow_up_after_partial is not None
            else follow_up_counts(t)
        )
        # The follow-up's first signal on the target is the one that may
        # count, as the own question's first signal is (#278).
        follow_up_target_seen = False
        diff = t.get("difficulty") or "medium"
        cal = t.get("calibrationBefore") or "medium"
        scope = turn_scope(t, goals)
        s_factor = SUPERVISED_WEIGHT_FACTOR if supervised(t) else 1.0
        r11 = rules_11(t) or variant.as_11
        rules_276 = stamp_rules_276(t) or variant.as_276 or r11
        evidence_min = MASTERY_EVIDENCE if rules_276 else MASTERY_EVIDENCE_BEFORE_276
        forget = variant.forget if variant.forget is not None else (FORGET if r11 else None)
        min_right = variant.min_own_right if variant.min_own_right is not None else (
            STAMP_OWN_RIGHT_MIN if r11 else 0)
        min_open = variant.min_open_right if variant.min_open_right is not None else (
            STAMP_OWN_RIGHT_NON_MCQ_MIN if r11 else 0)
        guard = variant.mastery_guard if variant.mastery_guard is not None else mastery_guard(t)
        own_counted = False
        mcq = t.get("questionType") == "mcQuestion"
        # #279: a pick weighs half; a follow-up on one is free text (§6.2).
        pick = mcq and not follow_up
        mcq_factor = variant.mcq_positive if variant.mcq_positive is not None else (
            MCQ_POSITIVE if r11 else 1.0)
        right = t.get("overallQuality") == "correct"
        for s in t.get("loSignals") or []:
            kind = s.get("signal")
            if kind not in ("positive", "negative", "neutral"):
                continue
            if fault_drops(t, kind):
                continue  # #374: the question's fault, not the student's; the app drops it first
            sig_sg = s.get("subgoalId") or scope.probed
            reading = scope.reading(goals, sig_sg, s["loId"])
            if reading is None:
                continue  # cross-root or forward: the conductor drops it
            incidental = reading == "incidental"
            if incidental and kind == "neutral":
                continue  # #204: nobody asked it, nothing was seen; the app only logs it
            key = (sig_sg, s["loId"])
            if incidental and kind == "negative":
                # #167: a prompt for the warm-up review, not evidence. It
                # flags a once-demonstrated LO (the oldest flag stands) and
                # writes nothing else: no clock, no state for a new LO.
                flagged = st.get(key)
                if flagged is not None and flagged.demonstrated and flagged.regressed_at is None:
                    flagged.regressed_at = now
                if drop_incidental_negatives:
                    if flagged is not None:
                        flagged.n_incidental_neg += 1  # said, not weighed (#189)
                    continue
            lo = st.setdefault(key, LoState())
            a, b = _decay(lo.alpha, lo.beta, lo.last_at, now)
            strength = s.get("strength") or "moderate"
            if follow_up and WEIGHT.get(strength, 1.0) > WEIGHT["weak"]:
                strength = "weak"  # §6.2
            eff_diff = "medium" if (follow_up or incidental) else diff
            base = WEIGHT.get(strength, 1.0) * s_factor
            target = sig_sg == scope.probed and s["loId"] == scope.target
            own = target and not follow_up and not incidental
            if kind == "positive" and pick:
                base *= mcq_factor
            forgets = forget if (own or not variant.forget_own_only) else None
            if kind == "positive":
                guarded = guard and _mastered_now(lo, a, b, min_right, min_open, _doc_stamped(stamps, key, now))
                a, b = _add_positive(a, b, base * POS_FACTOR[eff_diff], forgets, guarded)
            elif kind == "negative":
                if forgets is not None:
                    a, b = _shrink(a, b, forgets)
                factor = NEG_FACTOR if asymmetric else POS_FACTOR
                a, b = _apply(a, b, 0.0, base * factor[eff_diff])
            # A direct neutral adds nothing, and is written all the same:
            # the decayed values, with the clock at its moment (#202).
            lo.alpha, lo.beta, lo.last_at = a, b, now
            if excluded and lo.first_excluded_at is None:
                lo.first_excluded_at = now
            if not incidental:
                lo.regressed_at = None  # a direct measurement, whichever way it went
            if incidental:
                if kind == "positive":
                    lo.n_incidental_pos += 1
                elif kind == "negative":
                    lo.n_incidental_neg += 1  # the old arithmetic's evidence
            elif follow_up:
                if kind == "positive":
                    lo.n_follow_up_pos += 1
                elif kind == "negative":
                    lo.n_follow_up_neg += 1
            direct = not follow_up and not incidental
            # Once per question, should the grader name the target twice:
            # the first signal on it is the question's, as in the app.
            first_own = own and not own_counted
            if first_own:
                lo.own_questions += 1
                own_counted = True
            if first_own and kind == "positive" and right:
                lo.own_right += 1
                if not mcq:
                    lo.own_right_open += 1
                if (not mcq or variant.streak_counts_mcq) and DIFF_ORDER[diff] >= DIFF_ORDER[variant.streak_level]:
                    lo.own_streak += 1
            elif first_own and kind != "neutral":
                lo.own_streak = 0
            if first_own and t.get("overallQuality") == "partial":
                partial_own = key
            # #326: a right follow-up finishes the `partial` own question —
            # once, at either depth of a chain. The follow-up's record
            # carries its own question's type.
            first_follow_up = follow_up and target and not incidental and not follow_up_target_seen
            if first_follow_up:
                follow_up_target_seen = True
                if counts_follow_up and partial_own == key and kind == "positive" and right:
                    partial_own = None
                    lo.own_right += 1
                    if not mcq:
                        lo.own_right_open += 1
            if direct:
                lo.n_direct += 1
                lo.last_direct_at = now
                if not target:
                    if kind == "positive":
                        lo.n_other_pos += 1
                    elif kind == "negative":
                        lo.n_other_neg += 1
                asked_as = ""
                if target and t.get("isRecheck"):
                    asked_as = "recheck"
                elif target and t.get("isWarmUp"):
                    asked_as = "warmup"
                by_key = target and t.get("gradedByKey") is True
                recheck_rule = (t.get("recheckRule") or "") if asked_as == "recheck" else ""
                lo.direct_signals.append(DirectAnswer(now, kind, strength, diff, asked_as, by_key, recheck_rule))
                # #276: since then only the question's target moves the
                # ratchets; another LO of the active subgoal takes the weight.
                if kind == "positive" and (target or not rules_276):
                    if DIFF_ORDER[diff] >= DIFF_ORDER[cal]:
                        lo.positive_at_calibrated_at = now
                    if DIFF_ORDER[diff] > DIFF_ORDER[lo.ratchet]:
                        lo.ratchet = diff
            if lo.first_mastered_at is None and _stamps(lo, evidence_min, variant, min_right, min_open):
                lo.first_mastered_at = now
        if apply_transfer_credits:
            # Transfer credit (#101, CONDUCTOR_POLICY §3.7). After the turn's
            # signals the conductor adds a weak positive at `medium` to each
            # once-mastered LO of an earlier subgoal that the grader named,
            # and logs it under `transferCredits` (its `alphaDelta` is the
            # post-cap difference `next.alpha - snap.alpha`). Replayed as the
            # conductor computed it — decay, then cap-then-add — in the
            # logged order; eligibility is not re-decided here, the log is.
            # The stamp follows the three conditions, as everywhere in this
            # file, not the conductor's `firstMasteredAt ?? lastUpdatedAt`
            # fallback for pre-#101 docs.
            for c in t.get("transferCredits") or []:
                credited = (c["subgoalId"], c["loId"])
                lo = st.setdefault(credited, LoState())
                a, b = _decay(lo.alpha, lo.beta, lo.last_at, now)
                forgets = None if variant.forget_own_only else forget
                guarded = guard and _mastered_now(lo, a, b, min_right, min_open, _doc_stamped(stamps, credited, now))
                lo.alpha, lo.beta = _add_positive(a, b, TRANSFER_CREDIT_ALPHA * s_factor, forgets, guarded)
                lo.last_at = now
                if excluded and lo.first_excluded_at is None:
                    lo.first_excluded_at = now
                lo.n_transfer += 1
                if lo.first_mastered_at is None and _stamps(lo, evidence_min, variant, min_right, min_open):
                    lo.first_mastered_at = now
    return st


def is_stuck(lo: LoState, now: dt.datetime | None = None) -> bool:
    """The app's stuck rule since #278 (`belief_math.isStuck`): at least
    `STUCK_OWN_QUESTIONS_MIN` own questions and a mean under `STUCK_MEAN` —
    decayed to [now] as the app reads it, or as stored without [now].
    Since #275 such an LO comes back as a recheck, a notch lower first."""
    a, b = (lo.alpha, lo.beta) if now is None else _decay(lo.alpha, lo.beta, lo.last_at, now)
    return lo.own_questions >= STUCK_OWN_QUESTIONS_MIN and a / (a + b) < STUCK_MEAN


def is_thin_stamp(lo: LoState) -> bool:
    """A thin stamp (#275, `belief_math.isThinStamp`): a stamp on fewer than
    `STAMP_OWN_RIGHT_MIN` right own questions, counted over the whole log.
    Only a stamp from before 1.1 can be one; the app gives it one recheck a
    week after its last direct probe, and the stamp stays. In the app a doc
    without the counts is no thin stamp until the release fills them
    (#281); on the replay the counts are always there."""
    return lo.demonstrated and lo.own_right < STAMP_OWN_RIGHT_MIN


@dataclass
class MilestoneLo:
    subgoal_id: str
    lo_id: str
    is_core: bool
    statement: str = ""  # the LO's own Dutch "Je kan ..." sentence; student-facing text uses this, never the id
    subgoal_title: str = ""

    @property
    def key(self) -> tuple[str, str]:
        return (self.subgoal_id, self.lo_id)


def milestone_los(milestone: dict, goals: dict) -> list[MilestoneLo]:
    """The milestone's LOs in curriculum order, from the live goal tree —
    `GradeProposalService.milestoneLos`."""
    core = set(milestone.get("coreLoKeys") or [])
    out = []
    for sid in milestone.get("subgoalIds") or []:
        for o in (goals.get(sid) or {}).get("objectives") or []:
            out.append(
                MilestoneLo(
                    sid,
                    o["id"],
                    f"{sid}/{o['id']}" in core,
                    o.get("statement") or o["id"],
                    (goals.get(sid) or {}).get("title") or sid,
                )
            )
    return out


@dataclass
class Score:
    k: float
    u: float
    d: float
    m: float
    proposal: int
    core_total: int
    core_counted: int
    extension_total: int
    extension_mastered: int
    mastered_total: int
    hard_count: int
    never_probed: int


def mastery_from_fractions(k: float, u: float, d: float) -> float:
    return 50 * k + 50 * k * (WEIGHT_EXTENSION * u + WEIGHT_DIFFICULTY * d)


def score(los: list[MilestoneLo], st: dict, expected_difficulty: str) -> Score:
    """`M = 50·k + 50·k·(w_u·u + w_d·d)` (§2.3) over the stamps, and P = M."""
    exp = DIFF_ORDER[expected_difficulty]
    ct = cc = et = em = mt = hc = never = 0
    for lo in los:
        s = st.get(lo.key)
        if s is None:
            never += 1
        demonstrated = bool(s and s.demonstrated)
        ratchet = s.ratchet if s else None
        if demonstrated:
            mt += 1
            if ratchet == "hard":
                hc += 1
        if lo.is_core:
            ct += 1
            if demonstrated and DIFF_ORDER[ratchet] >= exp:
                cc += 1
        else:
            et += 1
            if demonstrated:
                em += 1
    k = (1.0 if los else 0.0) if ct == 0 else cc / ct
    u = 0.0 if et == 0 else em / et
    d = 0.0 if mt == 0 else hc / mt
    m = mastery_from_fractions(k, u, d)
    return Score(k, u, d, m, max(0, min(100, round(m))), ct, cc, et, em, mt, hc, never)


def score_counting(
    los: list[MilestoneLo], st: dict, expected_difficulty: str, keys: list[tuple[str, str]]
) -> Score:
    """`score` with the LOs in [keys] counted as demonstrated: the number a
    teacher's adjustment comes to by the rule (`evaluate.py what-if`, #189).
    Each gets the stamp, and its highest level is raised to the expected one
    where it is lower or empty — the two things `score` reads of an LO. The
    replayed states are left alone. `never_probed` reads the forced states,
    so it is no count to report from here."""
    forced = dict(st)
    for key in keys:
        s = st.get(key) or LoState()
        ratchet = s.ratchet
        if DIFF_ORDER[ratchet] < DIFF_ORDER[expected_difficulty]:
            ratchet = expected_difficulty
        stamp = s.first_mastered_at or s.last_at or dt.datetime.min.replace(tzinfo=dt.timezone.utc)
        forced[key] = dataclasses.replace(s, first_mastered_at=stamp, ratchet=ratchet)
    return score(los, forced, expected_difficulty)


WARM_UP_STALE_AFTER_DAYS = 30  # PolicyConstants.warmUpStaleAfter


@dataclass
class Reliability:
    """The proposal's reliability signals (PUNTENFORMULE §3.2) that `score`
    does not already carry, counted as `GradeProposalService.compute` counts
    them. They sit on the proposal beside the number; they never enter it."""

    stale_lo_count: int
    supervised_turns: int
    home_turns: int


def reliability(
    los: list[MilestoneLo],
    st: dict,
    turns: list[dict],
    period_start: dt.datetime | None,
    now: dt.datetime,
    supervised: Callable[[dict], bool] = recorded_supervised,
) -> Reliability:
    """Stale = a milestone LO whose replayed state was not written for more
    than `WARM_UP_STALE_AFTER_DAYS` before [now], or has no state at all
    (the app's `lastUpdatedAt` test on the belief doc, which a direct
    neutral signal moves too since the app writes it, #202 — an incidental
    one not, #204; not the diagnostics' fossils, which ask another
    question). The tally counts the graded
    oefeningen in `[period_start, now]` by [supervised] — the recorded
    `provenance` by default, a missing one reading as `home` like
    `EvidenceProvenance.parse`; `by_timetable` as `draft` passes it, the rule
    `GradeProposalService.compute` tallies with since #219. Audit records
    (`is_audit`) are not evidence and not counted (`listTurnsBetween`). No
    [period_start] counts from the first turn, as the app's 1970 fallback."""
    stale_after = dt.timedelta(days=WARM_UP_STALE_AFTER_DAYS)
    stale = 0
    for lo in los:
        s = st.get(lo.key)
        if s is None or s.last_at is None or now - s.last_at > stale_after:
            stale += 1
    n_supervised = home = 0
    for t in turns:
        if is_audit(t):
            continue
        at = parse_at(t["turnAt"])
        if (period_start is not None and at < period_start) or at > now:
            continue
        if supervised(t):
            n_supervised += 1
        else:
            home += 1
    return Reliability(stale, n_supervised, home)


def stamps_needed_to_pass(sc: Score) -> tuple[int, int] | None:
    """(extra core stamps, resulting grade) with u and d held as they are."""
    if sc.core_total == 0:
        return None
    for extra in range(0, sc.core_total - sc.core_counted + 1):
        k = (sc.core_counted + extra) / sc.core_total
        p = round(mastery_from_fractions(k, sc.u, sc.d))
        if p >= PASS_MARK:
            return extra, p
    return None
