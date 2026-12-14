"""Tests for the evaluation tooling, at the level the teacher uses it: the
`evaluate.py` commands, their files and what they would write to Cosmos.

Standard library only, like the tooling:

    python -m unittest discover -s tooling/evaluation/tests

No test touches the live account. `evaluate` imports `cosmos`, which reads
the repo's `.env` and talks to Cosmos; a fake takes its place before the
import and on every test. The data is made up: no real student is in here.
"""

from __future__ import annotations

import contextlib
import dataclasses
import datetime as dt
import io
import json
import shutil
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))


class _Conflict(Exception):
    pass


def _fake_cosmos() -> types.ModuleType:
    m = types.ModuleType("cosmos")
    m.Conflict = _Conflict
    m.upserts = []
    m.milestones = lambda: [MILESTONE]
    m.goals = lambda: GOALS
    m.accounts = lambda klas: [a for a in ACCOUNTS if a["className"] == klas]
    m.turns = lambda uid: sorted(TURNS.get(uid, []), key=lambda t: t["turnAt"])
    m.beliefs = lambda uid: {}
    m.progress = lambda uid: {}
    m.classes = lambda: CLASSES_DOC
    m.read = lambda coll, doc_id, pk: None
    m.query = lambda *a, **k: []
    m.all_accounts = lambda: list(ACCOUNTS)
    m.content_reads = []

    def turn_contents(uid, since, until):
        m.content_reads.append((uid, since, until))
        return {c["id"]: c for c in CONTENTS.get(uid, []) if since <= c["turnAt"] < until}

    m.turn_contents = turn_contents

    def upsert(coll, doc, pk, etag=None):
        m.upserts.append((coll, doc, pk, etag))
        return doc

    m.upsert = upsert
    return m


sys.modules.setdefault("cosmos", _fake_cosmos())

import diagnostics as dx  # noqa: E402
import evaluate  # noqa: E402
import rules  # noqa: E402

NOW = dt.datetime(2026, 9, 24, 12, 0, tzinfo=dt.timezone.utc)
KLAS = "6TEST"

# `config/classes` (#218): no class list unless a test sets one.
CLASSES_DOC = None

# `turn_content` (#228), per uid: none unless a test's student has some.
CONTENTS: dict[str, list[dict]] = {}

GOALS = {
    "g-root": {"id": "g-root", "title": "Hoofddoel", "order": 1},
    "sg-a": {
        "id": "sg-a",
        "parentId": "g-root",
        "order": 1,
        "title": "Deel A",
        "objectives": [
            {"id": "recall_a1", "statement": "Je kan A1 benoemen."},
            {"id": "write_a2", "statement": "Je kan A2 schrijven."},
            {"id": "fix_a3", "statement": "Je kan A3 verbeteren."},
        ],
    },
    "sg-b": {
        "id": "sg-b",
        "parentId": "g-root",
        "order": 2,
        "title": "Deel B",
        "objectives": [{"id": "predict_b1", "statement": "Je kan B1 voorspellen."}],
    },
}

MILESTONE = {
    "id": "ms-1",
    "title": "Mijlpaal een",
    "periodStart": "2026-09-01T00:00:00.000Z",
    "expectedDifficulty": "medium",
    "subgoalIds": ["sg-a", "sg-b"],
    "coreLoKeys": ["sg-a/recall_a1", "sg-b/predict_b1"],
}

ACCOUNTS = [
    {"uid": "u-anna", "firstName": "Anna", "lastName": "Peeters", "className": KLAS,
     "updatedAt": "2026-09-22T10:00:00Z", "calibration": {"difficulty": "medium"}},
    {"uid": "u-bram", "firstName": "Bram", "lastName": "Janssens", "className": KLAS,
     "updatedAt": "2026-09-01T10:00:00Z"},
]


def _turn(at: str, subgoal: str, lo: str, **extra) -> dict:
    t = {
        "id": f"t-{at}",
        "type": "turn_history",
        "uid": "u-anna",
        "turnAt": at,
        "subgoalId": subgoal,
        "targetLOIds": [lo],
        "questionType": "mcQuestion",
        "difficulty": "medium",
        "isFollowUp": False,
        "chainDepth": 0,
        "overallQuality": "correct",
        "loSignals": [{"subgoalId": subgoal, "loId": lo, "signal": "positive", "strength": "strong"}],
        "appliedSignals": [],
        "provenance": "home",
        "calibrationBefore": "medium",
        "calibrationAfter": "medium",
        "subgoalProgressAfter": 0.5,
        "loStatusAfter": [],
        "subgoalAdvanced": False,
    }
    t.update(extra)
    return t


def _audit(at: str, subgoal: str, uid: str, kind: str = "emptyObjectivesBlock") -> dict:
    """The stub `TurnHistoryService.appendAudit` writes for an audit event
    (CONDUCTOR_POLICY §8.1): no question, and `wrong` and `medium` as
    placeholders. Not an oefening."""
    return {
        "id": f"t-{at}",
        "type": "turn_history",
        "uid": uid,
        "turnAt": at,
        "subgoalId": subgoal,
        "targetLOIds": [],
        "questionType": "",
        "isFollowUp": False,
        "chainDepth": 0,
        "overallQuality": "wrong",
        "loSignals": [],
        "hadFallback": False,
        "appliedSignals": [],
        "provenance": "home",
        "calibrationBefore": "medium",
        "calibrationAfter": "medium",
        "subgoalProgressAfter": 0.0,
        "loStatusAfter": [],
        "subgoalAdvanced": False,
        "signalEvents": [{"kind": kind, "severity": "audit", "details": {"subgoalId": subgoal}}],
    }


_no_provenance = _turn("2026-09-20T09:40:00.000Z", "sg-b", "predict_b1")
del _no_provenance["provenance"]  # a doc from before the field: reads as home

TURNS = {
    "u-anna": [
        # Before the period, and 45 days before the draft: recall_a1 gets no
        # evidence after this, so it is stale. Not in the period's tally.
        *[_turn(f"2026-08-10T09:0{i}:00.000Z", "sg-a", "recall_a1") for i in range(4)],
        # In the period: 3 supervised, 3 home (one explicit, one without the
        # field, one warm-up-style recheck), plus an audit record that is no
        # oefening. The fields the app added in this batch ride along.
        _turn("2026-09-20T09:00:00.000Z", "sg-b", "predict_b1", provenance="supervised",
              usage={"inputTokens": 1200, "outputTokens": 300, "totalTokens": 1500}, clientVersion="2.6.0"),
        _turn("2026-09-20T09:10:00.000Z", "sg-b", "predict_b1", provenance="supervised",
              questionId="q-sg-b-1", fromBank=True, gradedByKey=True),
        _turn("2026-09-20T09:20:00.000Z", "sg-b", "predict_b1", provenance="supervised"),
        _turn("2026-09-20T09:30:00.000Z", "sg-b", "predict_b1", provenance="home"),
        _no_provenance,
        _turn("2026-09-21T09:00:00.000Z", "sg-a", "fix_a3", isRecheck=True, activeSubgoalId="sg-b",
              questionId="q-sg-a-7", fromBank=True),
        _audit("2026-09-22T09:00:00.000Z", "sg-b", "u-anna"),
    ],
}


# #195: a class of two made-up students with the same oefeningen. recall_a1
# was left at μ 0.75 in Deel A; fix_a3 got over the bar from the side while
# the student worked in Deel B, without a direct right answer, so without a
# stamp. Then, still on Deel B and now at `hard`, one question about
# recall_a1 whose grader also names fix_a3 and the active predict_b1.
# Cas has it as the app writes a recheck since #187; Dirk as an older build
# wrote a warm-up, without `activeSubgoalId`.
KLAS_OFF = "6OPFRIS"
ACCOUNTS += [
    {"uid": "u-cas", "firstName": "Cas", "lastName": "Voorbeeld", "className": KLAS_OFF,
     "updatedAt": "2026-09-22T10:00:00Z", "calibration": {"difficulty": "hard"}},
    {"uid": "u-dirk", "firstName": "Dirk", "lastName": "Proef", "className": KLAS_OFF,
     "updatedAt": "2026-09-22T10:00:00Z", "calibration": {"difficulty": "hard"}},
]
OFF_AT = dt.datetime(2026, 9, 22, 9, 0, tzinfo=dt.timezone.utc)


def _sig(subgoal: str, lo: str, strength: str = "strong", signal: str = "positive") -> dict:
    return {"subgoalId": subgoal, "loId": lo, "signal": signal, "strength": strength}


def _off_subgoal_log(uid: str, **marker) -> list[dict]:
    side = _sig("sg-a", "fix_a3")  # a signal from Deel B on an earlier LO (§2.4)
    return [
        _turn("2026-09-10T09:00:00.000Z", "sg-a", "recall_a1", uid=uid, loSignals=[_sig("sg-a", "recall_a1", "moderate")]),
        _turn("2026-09-10T09:05:00.000Z", "sg-a", "recall_a1", uid=uid, loSignals=[_sig("sg-a", "recall_a1", "moderate")]),
        _turn("2026-09-15T09:00:00.000Z", "sg-b", "predict_b1", uid=uid, loSignals=[_sig("sg-b", "predict_b1", "moderate"), side]),
        _turn("2026-09-15T09:05:00.000Z", "sg-b", "predict_b1", uid=uid, loSignals=[_sig("sg-b", "predict_b1", "moderate"), side]),
        _turn(
            "2026-09-22T09:00:00.000Z", "sg-a", "recall_a1", uid=uid,
            difficulty="hard", calibrationBefore="hard", calibrationAfter="hard",
            loSignals=[_sig("sg-a", "recall_a1"), _sig("sg-a", "fix_a3"), _sig("sg-b", "predict_b1")],
            # The conductor reports the active subgoal's LOs on every turn;
            # predict_b1 made the stamp, so Deel B advanced on this turn.
            loStatusAfter=[{"loId": "predict_b1", "mean": 0.85, "evidence": 6.6, "mastered": True, "stuck": False}],
            subgoalProgressAfter=1.0,
            subgoalAdvanced=True,
            **marker,
        ),
    ]


TURNS["u-cas"] = _off_subgoal_log("u-cas", isRecheck=True, activeSubgoalId="sg-b")
TURNS["u-dirk"] = _off_subgoal_log("u-dirk", isWarmUp=True)

# What the conductor stored for Cas (CONDUCTOR_POLICY §3): decay toward the
# prior over the time since the last write, then the weight — the recheck's
# target and the active LO at `hard` (×1.4), fix_a3 from the side at `medium`.
CAS_STORED = {
    ("sg-a", "recall_a1"): {"alpha": 5.5411, "beta": 1.0, "highestPositiveDifficulty": "hard"},
    ("sg-a", "fix_a3"): {"alpha": 6.6893, "beta": 1.0},
    ("sg-b", "predict_b1"): {"alpha": 5.6447, "beta": 1.0, "highestPositiveDifficulty": "hard"},
}

# #201: a class of three made-up students whose logs carry audit records
# (an empty-objectives block, a redirect after a deleted subgoal). Each is
# a `wrong` at `medium` on its day in the raw log; none is an oefening.
# Eva: two oefeningen on write_a2 (one right, one wrong), then ten right on
# recall_a1, and four audit records — one on a lesson day, three on 09-17.
# Fien: works at `hard`, but her first record on the milestone is an
# empty-objectives block on Deel B from before it had objectives; she also
# opened the app on 09-17. Gust: on 09-15, while Eva and Fien worked, he
# only got a redirect. So 09-17 is no class day and 09-15 is one he missed.
KLAS_AUDIT = "6AUDIT"
ACCOUNTS += [
    {"uid": "u-eva", "firstName": "Eva", "lastName": "Monster", "className": KLAS_AUDIT,
     "updatedAt": "2026-09-17T11:00:00Z", "calibration": {"difficulty": "medium"}},
    {"uid": "u-fien", "firstName": "Fien", "lastName": "Staal", "className": KLAS_AUDIT,
     "updatedAt": "2026-09-17T09:00:00Z", "calibration": {"difficulty": "hard"}},
    {"uid": "u-gust", "firstName": "Gust", "lastName": "Model", "className": KLAS_AUDIT,
     "updatedAt": "2026-09-15T09:00:00Z", "calibration": {"difficulty": "medium"}},
]
_HARD = {"difficulty": "hard", "calibrationBefore": "hard", "calibrationAfter": "hard"}
TURNS["u-eva"] = [
    _turn("2026-09-10T09:00:00.000Z", "sg-a", "write_a2", uid="u-eva", loSignals=[_sig("sg-a", "write_a2", "moderate")]),
    _turn("2026-09-10T09:05:00.000Z", "sg-a", "write_a2", uid="u-eva", overallQuality="wrong",
          loSignals=[_sig("sg-a", "write_a2", "moderate", "negative")]),
    *[_turn(f"2026-09-15T09:{i:02d}:00.000Z", "sg-a", "recall_a1", uid="u-eva") for i in range(10)],
    _audit("2026-09-15T09:30:00.000Z", "sg-weg", "u-eva", "subgoalDeletedRedirect"),
    *[_audit(f"2026-09-17T{h}:00:00.000Z", "sg-leeg", "u-eva") for h in ("09", "10", "11")],
]
TURNS["u-fien"] = [
    _audit("2026-09-08T09:00:00.000Z", "sg-b", "u-fien"),
    *[_turn(f"2026-09-{d}T09:0{m}:00.000Z", "sg-a", "recall_a1", uid="u-fien", **_HARD) for d in ("10", "15") for m in (0, 5)],
    _audit("2026-09-17T09:00:00.000Z", "sg-leeg", "u-fien"),
]
TURNS["u-gust"] = [
    _turn("2026-09-10T09:00:00.000Z", "sg-a", "recall_a1", uid="u-gust"),
    _turn("2026-09-10T09:05:00.000Z", "sg-a", "recall_a1", uid="u-gust"),
    _audit("2026-09-15T09:00:00.000Z", "sg-weg", "u-gust", "subgoalDeletedRedirect"),
]

# #203: a class of two made-up students with the same two wrong answers:
# recall_a1 at `easy` (strong), then, in Deel B at `hard`, predict_b1
# (strong) with the grader naming recall_a1 as well (moderate, from the
# side). Hans's client stamps its build on every turn (#165) and computes
# as the app does since #167 and #169: a negative weighs ×1.4 at easy and
# ×0.6 at hard, and the incidental one is no evidence. Ivo's client has no
# `clientVersion`, and still computes the old way: ×0.6 at easy, ×1.4 at
# hard, and the incidental negative at medium after a week of decay.
KLAS_BUILD = "6BUILD"
ACCOUNTS += [
    {"uid": "u-hans", "firstName": "Hans", "lastName": "Nieuw", "className": KLAS_BUILD,
     "updatedAt": "2026-09-22T10:00:00Z", "calibration": {"difficulty": "hard"}},
    {"uid": "u-ivo", "firstName": "Ivo", "lastName": "Vroeger", "className": KLAS_BUILD,
     "updatedAt": "2026-09-22T10:00:00Z", "calibration": {"difficulty": "hard"}},
]


def _wrong_on_easy_and_hard(uid: str, **build) -> list[dict]:
    return [
        _turn("2026-09-15T09:00:00.000Z", "sg-a", "recall_a1", uid=uid, overallQuality="wrong",
              difficulty="easy", calibrationBefore="easy", calibrationAfter="medium",
              loSignals=[_sig("sg-a", "recall_a1", signal="negative")], **build),
        _turn("2026-09-22T09:00:00.000Z", "sg-b", "predict_b1", uid=uid, overallQuality="wrong", **_HARD,
              loSignals=[_sig("sg-b", "predict_b1", signal="negative"),
                         _sig("sg-a", "recall_a1", "moderate", "negative")], **build),
    ]


TURNS["u-hans"] = _wrong_on_easy_and_hard("u-hans", clientVersion="2.6.0+23")
TURNS["u-ivo"] = _wrong_on_easy_and_hard("u-ivo")
BUILD_STORED = {
    "u-hans": {  # β = 1 + 2.0 × 1.4; β = 1 + 2.0 × 0.6, and nothing for the incidental
        ("sg-a", "recall_a1"): {"alpha": 1.0, "beta": 3.8},
        ("sg-b", "predict_b1"): {"alpha": 1.0, "beta": 2.2},
    },
    "u-ivo": {  # β = 1 + 2.0 × 0.6, decayed 7 days, + 1.0 × 1.0; β = 1 + 2.0 × 1.4
        ("sg-a", "recall_a1"): {"alpha": 1.0, "beta": 3.1068},
        ("sg-b", "predict_b1"): {"alpha": 1.0, "beta": 3.8},
    },
}

# #202: a class of one made-up student whose grader answered `neutral` —
# the answer touched the LO but showed nothing either way. Jens gets
# recall_a1 right four times on 08-10 (stamped at medium), then, on 09-20,
# a partial answer on write_a2: the grader names write_a2 and recall_a1,
# both neutral. On 09-22, in Deel B, predict_b1 right, and a neutral from
# the side on fix_a3. The app writes the two direct neutrals: no weight,
# but the doc (at the prior if new) and its clock (§3.1). The one from the
# side it only logs: nobody asked fix_a3 (#204).
KLAS_NEUTRAL = "6NEUTRAAL"
ACCOUNTS += [
    {"uid": "u-jens", "firstName": "Jens", "lastName": "Grijs", "className": KLAS_NEUTRAL,
     "updatedAt": "2026-09-22T10:00:00Z", "calibration": {"difficulty": "medium"}},
]
NEUTRAL_AT = dt.datetime(2026, 9, 20, 9, 0, tzinfo=dt.timezone.utc)
_NOW_BUILD = {"clientVersion": "2.6.0+23"}
TURNS["u-jens"] = [
    *[_turn(f"2026-08-10T09:0{i}:00.000Z", "sg-a", "recall_a1", uid="u-jens", **_NOW_BUILD) for i in range(4)],
    _turn("2026-09-20T09:00:00.000Z", "sg-a", "write_a2", uid="u-jens", overallQuality="partial",
          loSignals=[_sig("sg-a", "write_a2", "weak", "neutral"), _sig("sg-a", "recall_a1", "moderate", "neutral")],
          **_NOW_BUILD),
    _turn("2026-09-22T09:00:00.000Z", "sg-b", "predict_b1", uid="u-jens",
          loSignals=[_sig("sg-b", "predict_b1"), _sig("sg-a", "fix_a3", "weak", "neutral")], **_NOW_BUILD),
]
# What the app stored: recall_a1's (9, 1) of 08-10 decayed over 41 days to
# the neutral's write; write_a2 at the prior; predict_b1 (3, 1); no doc for
# fix_a3.
JENS_STORED = {
    ("sg-a", "recall_a1"): {"alpha": 5.9819, "beta": 1.0, "highestPositiveDifficulty": "medium"},
    ("sg-a", "write_a2"): {"alpha": 1.0, "beta": 1.0},
    ("sg-b", "predict_b1"): {"alpha": 3.0, "beta": 1.0, "highestPositiveDifficulty": "medium"},
}
# A build from before #204 wrote the neutral from the side too: fix_a3 at
# the prior.
JENS_STORED_BEFORE_204 = {**JENS_STORED, ("sg-a", "fix_a3"): {"alpha": 1.0, "beta": 1.0}}

# #189: a class of one made-up student whose near-goals got their belief in
# three different ways. recall_a1: three right at `easy` on 09-02, which
# stamps it below the milestone's `medium`, and a transfer credit on 09-15.
# fix_a3: three wrong at `hard` on 09-04, then eight right in a row, the
# last one an opfrisvraag on 09-18 — μ 0.74, never stamped. write_a2, as in
# #188: two wrong at `hard` and a right follow-up on 09-11; then, in Deel B,
# ten grader remarks about it from the side (eight right, two wrong); on
# 09-18 a controlevraag from the bank, graded wrong by its key. μ 0.74 with
# no right answer to a question about it.
KLAS_HERKOMST = "6HERKOMST"
ACCOUNTS += [
    {"uid": "u-lotte", "firstName": "Lotte", "lastName": "Herkomst", "className": KLAS_HERKOMST,
     "updatedAt": "2026-09-18T10:00:00Z", "calibration": {"difficulty": "hard"}},
]
_EASY = {"difficulty": "easy", "calibrationBefore": "easy", "calibrationAfter": "easy"}
TURNS["u-lotte"] = [
    *[_turn(f"2026-09-02T09:0{i}:00.000Z", "sg-a", "recall_a1", uid="u-lotte", **_EASY) for i in range(3)],
    *[_turn(f"2026-09-04T09:0{i}:00.000Z", "sg-a", "fix_a3", uid="u-lotte", overallQuality="wrong", **_HARD,
            loSignals=[_sig("sg-a", "fix_a3", signal="negative")]) for i in range(3)],
    *[_turn(f"2026-09-10T09:0{i}:00.000Z", "sg-a", "fix_a3", uid="u-lotte", **_HARD,
            loSignals=[_sig("sg-a", "fix_a3", "moderate")]) for i in range(4)],
    _turn("2026-09-11T09:00:00.000Z", "sg-a", "write_a2", uid="u-lotte", overallQuality="wrong", **_HARD,
          loSignals=[_sig("sg-a", "write_a2", signal="negative")]),
    _turn("2026-09-11T09:01:00.000Z", "sg-a", "write_a2", uid="u-lotte", isFollowUp=True, chainDepth=1, **_HARD),
    _turn("2026-09-11T09:02:00.000Z", "sg-a", "write_a2", uid="u-lotte", overallQuality="wrong", **_HARD,
          loSignals=[_sig("sg-a", "write_a2", "moderate", "negative")]),
    *[_turn(f"2026-09-11T09:1{i}:00.000Z", "sg-a", "fix_a3", uid="u-lotte", **_HARD,
            loSignals=[_sig("sg-a", "fix_a3", "moderate")]) for i in range(3)],
    *[_turn(f"2026-09-15T09:{i:02d}:00.000Z", "sg-b", "predict_b1", uid="u-lotte", **_HARD,
            loSignals=[_sig("sg-b", "predict_b1", "moderate"),
                       _sig("sg-a", "write_a2", "moderate", "negative" if i in (4, 7) else "positive")],
            **({"transferCredits": [{"subgoalId": "sg-a", "loId": "recall_a1", "alphaDelta": 0.5}]} if i == 0 else {}))
      for i in range(10)],
    _turn("2026-09-18T09:00:00.000Z", "sg-a", "write_a2", uid="u-lotte", isRecheck=True, activeSubgoalId="sg-b",
          overallQuality="wrong", questionId="q-sg-a-2", fromBank=True, gradedByKey=True, **_HARD,
          loSignals=[_sig("sg-a", "write_a2", "moderate", "negative")]),
    _turn("2026-09-18T09:05:00.000Z", "sg-a", "fix_a3", uid="u-lotte", isWarmUp=True, activeSubgoalId="sg-b", **_HARD,
          loSignals=[_sig("sg-a", "fix_a3", "moderate")]),
]

# #219: a class of one made-up student with lessons on Tuesday 10:50–11:40,
# Belgian time. On Tuesday 22 September (summer time, UTC+2) Tom answers
# five weak questions on predict_b1 in the lesson, all `home` on the record
# as every turn was before the timetable was the source, and one on
# recall_a1 that evening. At ×1.0 the five leave predict_b1 at μ 0.78, at
# ×1.25 they take it to 0.80: demonstrated, and the core goal counts.
KLAS_LES = "6LESTIJD"
ACCOUNTS += [
    {"uid": "u-tom", "firstName": "Tom", "lastName": "Rooster", "className": KLAS_LES,
     "updatedAt": "2026-09-22T19:00:00Z", "calibration": {"difficulty": "medium"}},
]
TURNS["u-tom"] = [
    *[_turn(f"2026-09-22T09:0{i}:00.000Z", "sg-b", "predict_b1", uid="u-tom", clientVersion="2.7.0+24",
            loSignals=[_sig("sg-b", "predict_b1", "weak")]) for i in range(5)],
    _turn("2026-09-22T18:00:00.000Z", "sg-a", "recall_a1", uid="u-tom", clientVersion="2.7.0+24",
          loSignals=[_sig("sg-a", "recall_a1", "weak")]),
]
LES_CLASSES = {
    "id": "classes",
    "type": "config",
    "classes": [
        {"name": KLAS_LES, "lessons": [{"weekday": 2, "start": "10:50", "end": "11:40"}]},
        {"name": KLAS, "lessons": []},
    ],
}
# What the app stored for Tom: every turn `home`, so ×1.0 (μ 3.5 / 4.5).
TOM_STORED = {
    ("sg-b", "predict_b1"): {"alpha": 3.4999, "beta": 1.0, "highestPositiveDifficulty": "medium"},
    ("sg-a", "recall_a1"): {"alpha": 1.5, "beta": 1.0, "highestPositiveDifficulty": "medium"},
}

# #225: a class of one made-up student who lost oefeningen. Nora pressed
# "Verder" and finished Deel A; on 09-22, on Deel B, the grader's signal on
# the asked predict_b1 was dropped (the scope was still the old one) while a
# side remark on recall_a1 survived: three questions, two of them right,
# and no signal on their own LO. On 09-23, in the next goal (Deel C), the
# same twice. Not lost: a follow-up and a recheck without a signal on the
# asked LO (neither is a first direct question), and a bank pick whose
# weak fallback signal did land on predict_b1.
GOALS["g-next"] = {"id": "g-next", "title": "Volgend doel", "order": 2}
GOALS["sg-c"] = {
    "id": "sg-c",
    "parentId": "g-next",
    "order": 1,
    "title": "Deel C",
    "objectives": [{"id": "cmp_c1", "statement": "Je kan C1 vergelijken."}],
}
KLAS_LOST = "6VERLOREN"
ACCOUNTS += [
    {"uid": "u-nora", "firstName": "Nora", "lastName": "Verloren", "className": KLAS_LOST,
     "updatedAt": "2026-09-23T10:00:00Z", "calibration": {"difficulty": "medium"}},
]
_SIDE = [_sig("sg-a", "recall_a1", "weak")]
TURNS["u-nora"] = [
    *[_turn(f"2026-09-20T09:0{i}:00.000Z", "sg-a", "recall_a1", uid="u-nora") for i in range(2)],
    _turn("2026-09-22T09:00:00.000Z", "sg-b", "predict_b1", uid="u-nora", loSignals=_SIDE),
    _turn("2026-09-22T09:05:00.000Z", "sg-b", "predict_b1", uid="u-nora", loSignals=_SIDE, overallQuality="wrong"),
    _turn("2026-09-22T09:06:00.000Z", "sg-b", "predict_b1", uid="u-nora", isFollowUp=True, chainDepth=1, loSignals=[]),
    _turn("2026-09-22T09:10:00.000Z", "sg-b", "predict_b1", uid="u-nora", loSignals=_SIDE),
    _turn("2026-09-22T09:15:00.000Z", "sg-a", "fix_a3", uid="u-nora", isRecheck=True, activeSubgoalId="sg-b",
          loSignals=[_sig("sg-b", "predict_b1")]),
    _turn("2026-09-23T09:00:00.000Z", "sg-b", "predict_b1", uid="u-nora", questionId="q-sg-b-3", fromBank=True,
          gradedByKey=True, hadFallback=True, loSignals=[_sig("sg-b", "predict_b1", "weak")]),
    *[_turn(f"2026-09-23T09:1{i}:00.000Z", "sg-c", "cmp_c1", uid="u-nora", loSignals=[_sig("sg-b", "predict_b1", "weak")])
      for i in range(2)],
]

# #396: a class of one made-up student on a build with formula 1.1. Two own
# questions about fix_a3 on 09-08, both picks and right; then, on 09-10,
# four questions about write_a2 in which she writes code, three right and
# one wrong, and the grader names fix_a3 on each of them, the same way.
# Those four are direct signals on fix_a3, no own question: its herkomst
# counts 2 own questions, not 6, and none of them open, so 1.1 does not
# stamp it.
KLAS_EIGEN = "6EIGEN"
ACCOUNTS += [
    {"uid": "u-mona", "firstName": "Mona", "lastName": "Eigen", "className": KLAS_EIGEN,
     "updatedAt": "2026-09-10T10:00:00Z", "calibration": {"difficulty": "medium"}},
]
_BUILD_11 = {"clientVersion": "2.13.0+30"}
TURNS["u-mona"] = [
    *[_turn(f"2026-09-08T09:0{i}:00.000Z", "sg-a", "fix_a3", uid="u-mona", **_BUILD_11) for i in (0, 5)],
    *[_turn(f"2026-09-10T09:{m:02d}:00.000Z", "sg-a", "write_a2", uid="u-mona", questionType="writeCodeQuestion",
            overallQuality="correct" if m < 15 else "wrong",
            loSignals=[_sig("sg-a", "write_a2", "moderate", "positive" if m < 15 else "negative"),
                       _sig("sg-a", "fix_a3", "moderate", "positive" if m < 15 else "negative")],
            **_BUILD_11)
      for m in (0, 5, 10, 15)],
]

JUSTIFICATION = "Verantwoording van je score\n\nJe kan B1 voorspellen.\n\nFeedback\n\nGa zo door."
COUNTED = ("staleLoCount", "supervisedTurns", "homeTurns")


class _CommandTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.cosmos = _fake_cosmos()
        for p in (
            mock.patch.object(evaluate, "cosmos", self.cosmos),
            mock.patch.object(evaluate, "_now", lambda: NOW),
            mock.patch.object(evaluate, "BACKUP_DIR", self.tmp / "backups"),
            mock.patch.object(evaluate, "DEFAULT_OUT", self.tmp / "out"),
        ):
            p.start()
            self.addCleanup(p.stop)

    def run_cli(self, *argv: str) -> str:
        out = io.StringIO()
        with mock.patch.object(sys, "argv", ["evaluate.py", *argv]), contextlib.redirect_stdout(out):
            evaluate.main()
        return out.getvalue()

    def draft(self, klas: str = KLAS) -> tuple[Path, Path, str]:
        stdout = self.run_cli("draft", "--klas", klas, "--out", str(self.tmp / "out"))
        md = next((self.tmp / "out").glob("*.md"))
        return md, md.with_suffix(".json"), stdout

    def student(self, sidecar: dict, uid: str) -> dict:
        return next(s for s in sidecar["students"] if s["uid"] == uid)

    def section(self, md: str, name: str) -> str:
        start = md.index(f"## {name}")
        end = md.find("\n## ", start + 1)
        return md[start:] if end == -1 else md[start:end]


class DraftTest(_CommandTest):
    def test_sidecar_carries_the_counted_reliability_signals(self):
        _, json_path, _ = self.draft()
        sidecar = json.loads(json_path.read_text(encoding="utf-8"))

        self.assertEqual(sidecar["periodStart"], MILESTONE["periodStart"])
        c = self.student(sidecar, "u-anna")["computed"]
        # recall_a1 last got evidence 45 days ago; write_a2 never did.
        self.assertEqual(c["staleLoCount"], 2)
        self.assertEqual(c["neverProbedCount"], 1)
        self.assertEqual(c["supervisedTurns"], 3)
        self.assertEqual(c["homeTurns"], 3)

    def test_concept_shows_them_before_the_go(self):
        md_path, _, _ = self.draft()
        md = md_path.read_text(encoding="utf-8")

        self.assertIn(
            "**Mee op het voorstel:** verouderd 2 leerdoel(en) (nooit bevraagd: 1) · "
            "oefeningen deze periode: 3 onder toezicht, 3 thuis.",
            md,
        )
        self.assertIn("beoordeelde oefeningen sinds 2026-09-01", md)


class ApplyTest(_CommandTest):
    def sign(self, json_path: Path, drop: tuple[str, ...] = ()) -> None:
        sidecar = json.loads(json_path.read_text(encoding="utf-8"))
        anna = self.student(sidecar, "u-anna")
        anna["justification"] = JUSTIFICATION
        for f in drop:
            anna["computed"].pop(f)
        json_path.write_text(json.dumps(sidecar, ensure_ascii=False), encoding="utf-8")

    def written(self) -> list[dict]:
        return [doc for coll, doc, _, _ in self.cosmos.upserts if coll == "grade_proposals"]

    def test_writes_the_counts_from_the_sidecar_not_zeros(self):
        _, json_path, _ = self.draft()
        self.sign(json_path)

        stdout = self.run_cli("apply", str(json_path))

        docs = self.written()
        self.assertEqual([d["id"] for d in docs], ["u-anna_ms-1"])  # Bram has no data: skipped
        doc = docs[0]
        self.assertEqual(doc["staleLoCount"], 2)
        self.assertEqual(doc["neverProbedCount"], 1)
        self.assertEqual(doc["supervisedTurns"], 3)
        self.assertEqual(doc["homeTurns"], 3)
        self.assertIn("geschreven 1, conflicten 0, overgeslagen 1", stdout)
        self.assertNotIn("blijven weg", stdout)

    def test_an_older_sidecar_leaves_the_fields_out_instead_of_zero(self):
        _, json_path, _ = self.draft()
        self.sign(json_path, drop=COUNTED)

        stdout = self.run_cli("apply", str(json_path))

        doc = self.written()[0]
        for f in COUNTED:
            self.assertNotIn(f, doc)
        self.assertEqual(doc["neverProbedCount"], 1)
        self.assertIn("die velden blijven weg in plaats van 0", stdout)
        self.assertIn("Anna Peeters", stdout)

    def test_it_writes_while_the_class_works(self):
        # The student app never opens grade_proposals: a lesson in progress
        # is no reason to wait, unlike for replay-beliefs.
        _, json_path, _ = self.draft()
        self.sign(json_path)
        accounts = self.cosmos.accounts
        self.cosmos.accounts = lambda klas: [
            {**a, "updatedAt": "2026-09-24T11:55:00Z"} for a in accounts(klas)  # five minutes before NOW
        ]

        stdout = self.run_cli("apply", str(json_path))

        self.assertEqual([d["id"] for d in self.written()], ["u-anna_ms-1"])
        self.assertIn("geschreven 1, conflicten 0", stdout)


class OffSubgoalDraftTest(_CommandTest):
    """#195: a warm-up or recheck asks about an LO of another subgoal; the
    rest of its signals count against the subgoal the student was on."""

    COUNTS = ("coreCounted", "extensionMastered", "masteredTotal", "hardCount", "neverProbedCount", "proposal")

    def test_a_recheck_counts_the_active_subgoal_and_not_the_old_one(self):
        md_path, json_path, _ = self.draft(KLAS_OFF)
        cas = self.student(json.loads(json_path.read_text(encoding="utf-8")), "u-cas")["computed"]

        # recall_a1 (the question) and predict_b1 (the active LO) make the
        # stamp at hard; fix_a3, named from the side, does not.
        self.assertEqual(
            {f: cas[f] for f in self.COUNTS},
            {"coreCounted": 2, "extensionMastered": 0, "masteredTotal": 2, "hardCount": 2,
             "neverProbedCount": 1, "proposal": 70},
        )
        md = md_path.read_text(encoding="utf-8")
        self.assertIn("| Cas Voorbeeld | 2/2 | 0/2 | 2/2 | **70** |", md)
        mine = self.section(md, "Cas Voorbeeld")
        # Its μ came from the side, and the concept says so (#189).
        self.assertIn(
            "`fix_a3` (uitbreiding) — μ 0.87 — bijna — te weinig vragen om aan te tonen\n"
            "  - herkomst: 0 eigen vragen · incidenteel 3 juist / 0 fout\n"
            "  - hoogste niveau: nog geen rechtstreeks juist antwoord\n"
            "  - laatste vragen: geen\n",
            mine,
        )
        self.assertIn("**Onderdelen afgerond:** Deel B op 09-22 (1 van 2)", mine)
        self.assertNotIn("door de app weggegooid", mine)

    def test_an_older_warm_up_reads_the_active_subgoal_from_its_status(self):
        md_path, json_path, _ = self.draft(KLAS_OFF)
        sidecar = json.loads(json_path.read_text(encoding="utf-8"))
        dirk = self.student(sidecar, "u-dirk")["computed"]

        self.assertEqual(dirk["proposal"], 70)
        self.assertEqual(dirk, self.student(sidecar, "u-cas")["computed"])
        dirks = self.section(md_path.read_text(encoding="utf-8"), "Dirk Proef")
        self.assertIn("**Onderdelen afgerond:** Deel B op 09-22 (1 van 2)", dirks)


class AuditRecordDraftTest(_CommandTest):
    """#201: an audit record has no question. The app counts it nowhere
    (`listTurnsBetween`), and neither does any part of the concept."""

    def setUp(self):
        super().setUp()
        md_path, json_path, self.stdout = self.draft(KLAS_AUDIT)
        self.md = md_path.read_text(encoding="utf-8")
        self.sidecar = json.loads(json_path.read_text(encoding="utf-8"))

    def test_the_timeline_and_profile_count_only_oefeningen(self):
        eva = self.section(self.md, "Eva Monster")

        self.assertIn("- 2026-09-10: 2 · 50% · medium · 0 · sg-a:2\n", eva)
        self.assertIn("- 2026-09-15: 10 · 100% · medium · 0 · sg-a:10\n", eva)
        self.assertNotIn("2026-09-17", eva)  # only audit records that day
        self.assertIn("**Profiel:** 12 oefeningen · denktijd 60 s · juist 92% / deels 0% / fout 8%", eva)
        self.assertIn("- per moeilijkheid: gewoon 92% (12)\n", eva)
        self.assertIn("- per vraagtype: meerkeuze 92% (12)\n", eva)

    def test_recent_work_for_the_fossils_is_oefeningen(self):
        # 11 of the last 12 oefeningen right: write_a2, two weeks without a
        # question, is a fossil. Four audit "wrongs" in the window hid it.
        eva = self.section(self.md, "Eva Monster")

        self.assertIn("**Fossielen**", eva)
        self.assertIn("Je kan A2 schrijven. `write_a2` (uitbreiding) — μ 0.50, 14 dagen oud", eva)
        row = next(line for line in self.md.splitlines() if line.startswith("| Eva Monster |"))
        self.assertIn("| 1 fossiel,", row)

    def test_a_day_with_only_audit_records_is_no_class_day_and_no_presence(self):
        # 09-17 (Eva and Fien only opened the app) is no class day; on 09-15
        # the class worked and Gust only got a redirect. The concept says
        # what the data knows, not that he was absent (#396): a laptop that
        # did not work looks the same.
        gust_row = next(line for line in self.stdout.splitlines() if line.lstrip().startswith("Gust Model"))
        self.assertTrue(gust_row.endswith("geen oefeningen in de les van 2026-09-15"), gust_row)
        gust = self.section(self.md, "Gust Model")
        self.assertIn(
            "- **Geen oefeningen in de les van** 2026-09-15, terwijl de klas werkte"
            " (afwezig, of in de klas met een laptop die niet werkte: de data zegt niet welk)\n",
            gust,
        )
        row = next(line for line in self.md.splitlines() if line.startswith("| Gust Model |"))
        self.assertIn("| geen oefeningen in de les van 09-15,", row)
        self.assertNotIn("afwezig", self.stdout)
        self.assertNotIn("Afwezig", self.md)
        self.assertNotIn("09-17", self.stdout)
        for name in ("Eva Monster", "Fien Staal"):
            self.assertNotIn("**Geen oefeningen in de les van**", self.section(self.md, name))

    def test_the_level_path_starts_at_the_first_oefening(self):
        fien = self.section(self.md, "Fien Staal")

        self.assertIn("- **Niveau binnen dit onderdeel:** begon met moeilijke oefeningen, eindigde met moeilijke\n", fien)

    def test_the_tally_on_the_proposal_is_unchanged(self):
        # `rules.reliability` left them out already (#171); the same test now.
        counts = {
            uid: {f: self.student(self.sidecar, uid)["computed"][f] for f in ("supervisedTurns", "homeTurns")}
            for uid in ("u-eva", "u-fien", "u-gust")
        }
        self.assertEqual(
            counts,
            {
                "u-eva": {"supervisedTurns": 0, "homeTurns": 12},
                "u-fien": {"supervisedTurns": 0, "homeTurns": 4},
                "u-gust": {"supervisedTurns": 0, "homeTurns": 2},
            },
        )


class NeutralSignalDraftTest(_CommandTest):
    """#202: the app writes a direct neutral signal — the doc and its clock
    — and since #204 not one from the side, so the counts on the proposal
    read them as the app does."""

    def setUp(self):
        super().setUp()
        md_path, json_path, _ = self.draft(KLAS_NEUTRAL)
        self.md = md_path.read_text(encoding="utf-8")
        self.jens = self.student(json.loads(json_path.read_text(encoding="utf-8")), "u-jens")["computed"]

    def test_the_counts_on_the_proposal_are_the_apps(self):
        # recall_a1 was written on 09-20, four days ago; write_a2 has a doc.
        # fix_a3, reached only by a neutral from the side, has none (#204).
        # `eval3` had 3 stale and 2 never probed, `eval4` 0 and 0.
        self.assertEqual(
            {f: self.jens[f] for f in ("staleLoCount", "neverProbedCount", "supervisedTurns", "homeTurns")},
            {"staleLoCount": 1, "neverProbedCount": 1, "supervisedTurns": 0, "homeTurns": 2},
        )
        self.assertIn(
            "**Mee op het voorstel:** verouderd 1 leerdoel(en) (nooit bevraagd: 1) · "
            "oefeningen deze periode: 0 onder toezicht, 2 thuis.",
            self.section(self.md, "Jens Grijs"),
        )

    def test_the_number_does_not_move(self):
        # No weight: recall_a1 the one core stamp, nothing else.
        self.assertEqual((self.jens["coreCounted"], self.jens["masteredTotal"], self.jens["proposal"]), (1, 1, 25))

    def test_a_question_answered_neutral_was_asked(self):
        jens = self.section(self.md, "Jens Grijs")

        self.assertIn("Je kan A2 schrijven. `write_a2` (uitbreiding) — μ 0.50 · herkomst: 1 eigen vraag (0 juist) — te weinig vragen om aan te tonen", jens)
        self.assertIn("  - laatste vragen: 09-22 ✓m\n", jens)  # predict_b1; the side neutral on fix_a3 is none
        # A neutral from the side asked nothing and wrote nothing (#204).
        self.assertIn("Je kan A3 verbeteren. `fix_a3` (uitbreiding) — nooit bevraagd", jens)
        self.assertEqual(jens.count("— nooit bevraagd"), 1)
        self.assertIn(f"regels `{rules.RULES_VERSION}`", self.md)


class ProvenanceDraftTest(_CommandTest):
    """#189: the concept names the expected level, and per near-goal where
    its μ came from and the last answers to questions about it."""

    def setUp(self):
        super().setUp()
        md_path, json_path, self.stdout = self.draft(KLAS_HERKOMST)
        self.md = md_path.read_text(encoding="utf-8")
        self.sidecar = json.loads(json_path.read_text(encoding="utf-8"))
        self.lotte = self.section(self.md, "Lotte Herkomst")

    def test_the_header_and_the_sidecar_name_the_expected_level(self):
        self.assertIn(
            "**Verwacht niveau van de mijlpaal: `medium`** (gewoon). Kern telt vanaf hoogste niveau `medium`:"
            " een aangetoond kerndoel met hoogste niveau `medium` of `hard` telt mee, met `easy` niet.",
            self.md,
        )
        self.assertEqual(self.sidecar["expectedDifficulty"], "medium")
        self.assertIn("verwacht: medium (kern telt vanaf hoogste niveau medium)", self.stdout)

    def test_a_belief_from_the_side_says_so(self):
        # #188: μ 0.74 and "3 questions" — none of them right.
        self.assertIn(
            "- Je kan A2 schrijven. `write_a2` (uitbreiding) — μ 0.74 — bijna\n"
            "  - herkomst: 3 eigen vragen (0 juist) · vervolgvragen 1 juist / 0 fout · incidenteel 8 juist / 2 fout\n"
            "  - hoogste niveau: nog geen rechtstreeks juist antwoord\n"
            "  - laatste vragen: 09-11 ✗h ✗h · 09-18 ✗hcs\n",
            self.lotte,
        )
        self.assertNotIn("None", self.lotte)

    def test_a_goal_demonstrated_below_the_expected_level(self):
        self.assertIn(
            "- Je kan A1 benoemen. `recall_a1` — μ 0.82 — aangetoond, maar hoogste niveau onder het verwachte\n"
            "  - herkomst: 3 eigen vragen (3 juist, waarvan 0 open) · transfer-krediet 1\n"
            "  - hoogste niveau: easy\n"
            "  - laatste vragen: 09-02 ✓e ✓e ✓e\n",
            self.lotte,
        )

    def test_the_last_answers_carry_the_run_of_right_ones(self):
        # Five shown; the eight right in a row since 09-10 is what decides.
        self.assertIn(
            "- Je kan A3 verbeteren. `fix_a3` (uitbreiding) — μ 0.74 — bijna\n"
            "  - herkomst: 11 eigen vragen (8 juist, waarvan 0 open)\n"
            "  - hoogste niveau: hard\n"
            "  - laatste vragen: 09-10 ✓h · 09-11 ✓h ✓h ✓h · 09-18 ✓ho (de laatste 8 juist)\n",
            self.lotte,
        )

    def test_the_number_does_not_move(self):
        c = self.student(self.sidecar, "u-lotte")["computed"]
        self.assertEqual((c["coreCounted"], c["extensionMastered"], c["hardCount"], c["masteredTotal"], c["proposal"]), (1, 0, 1, 2, 30))


class OwnQuestionsDraftTest(_CommandTest):
    """#396: the herkomst counts a goal's own questions, as the stamp of
    1.1 does (#279), and the signals from questions about another goal of
    the subgoal apart."""

    def setUp(self):
        super().setUp()
        md_path, _, _ = self.draft(KLAS_EIGEN)
        self.md = md_path.read_text(encoding="utf-8")
        self.mona = self.section(self.md, "Mona Eigen")

    def test_the_replay_keeps_them_apart(self):
        fix = rules.replay(TURNS["u-mona"], GOALS)[("sg-a", "fix_a3")]

        self.assertEqual(
            (fix.n_direct, fix.own_questions, fix.own_right, fix.own_right_open, fix.n_other_pos, fix.n_other_neg),
            (6, 2, 2, 0, 3, 1),
        )
        self.assertEqual((fix.ratchet, fix.demonstrated), ("medium", False))  # no open own question right

    def test_the_herkomst_counts_own_questions_and_the_rest_apart(self):
        # Was "6 vragen (5 juist)".
        self.assertIn(
            "- Je kan A3 verbeteren. `fix_a3` (uitbreiding) — μ 0.59 · herkomst: 2 eigen vragen (2 juist, waarvan 0 open)"
            " · bij vragen over een ander doel 3 juist / 1 fout\n",
            self.mona,
        )
        self.assertIn(
            "- Je kan A2 schrijven. `write_a2` (uitbreiding) — μ 0.56 · herkomst: 4 eigen vragen (3 juist, waarvan 3 open)\n",
            self.mona,
        )

    def test_the_header_says_how_to_read_them(self):
        self.assertIn(
            "eerst de *eigen vragen* (een vraag met dit leerdoel als doel, geen vervolgvraag), hoeveel daarvan juist en"
            " hoeveel van die juiste *open* (geen meerkeuze): sinds formule 1.1 is een leerdoel pas aangetoond met"
            " minstens 2 juiste eigen vragen, waarvan minstens 1 open (#279).",
            self.md,
        )
        self.assertIn("*bij vragen over een ander doel*", self.md)


class WhatIfTest(_CommandTest):
    """#189: the number an adjustment comes to, from `rules.score`."""

    def rows(self, stdout: str) -> dict[str, list[str]]:
        """kern · uitbr · moeilijk · M · punt, for "nu" and "meegeteld"."""
        return {
            line.split()[0]: line.split()[1:]
            for line in stdout.splitlines()
            if line.startswith(("nu ", "meegeteld "))
        }

    def test_counting_goals_raises_them_to_the_expected_level(self):
        stdout = self.run_cli("what-if", "--klas", KLAS_HERKOMST, "--leerling", "lotte", "--tel", "recall_a1, sg-a/write_a2")

        # recall_a1 now counts as kern (easy → medium); write_a2 gets the
        # stamp: k 1, u 1/2, d 1/3, M = 50 + 50·(0.6/2 + 0.4/3).
        self.assertEqual(
            self.rows(stdout),
            {"nu": ["1/2", "0/2", "1/2", "30.0", "30"], "meegeteld": ["2/2", "1/2", "1/3", "71.7", "72"]},
        )
        self.assertIn("Lotte Herkomst · Mijlpaal een · verwacht niveau medium", stdout)
        self.assertIn(
            "- Je kan A1 benoemen. `recall_a1` — μ 0.82 · herkomst: 3 eigen vragen (3 juist, waarvan 0 open) · transfer-krediet 1"
            " · hoogste niveau: easy — geteld als hoogste niveau medium\n",
            stdout,
        )
        self.assertIn(
            "`write_a2` (uitbreiding) — μ 0.74 · herkomst: 3 eigen vragen (0 juist) · vervolgvragen 1 juist / 0 fout"
            " · incidenteel 8 juist / 2 fout · hoogste niveau: nog geen rechtstreeks juist antwoord"
            " — geteld als aangetoond en hoogste niveau medium\n",
            stdout,
        )
        self.assertEqual(self.cosmos.upserts, [])

    def test_a_goal_keeps_a_level_above_the_expected_one(self):
        # fix_a3 was answered right at hard: counted, it counts on hard too.
        # predict_b1 counts already and changes nothing.
        stdout = self.run_cli("what-if", "--klas", KLAS_HERKOMST, "--leerling", "Lotte Herkomst", "--tel", "fix_a3,predict_b1")

        self.assertEqual(
            self.rows(stdout),
            {"nu": ["1/2", "0/2", "1/2", "30.0", "30"], "meegeteld": ["1/2", "1/2", "2/3", "39.2", "39"]},
        )
        self.assertIn("`fix_a3` (uitbreiding) — μ 0.74 · herkomst: 11 eigen vragen (8 juist, waarvan 0 open) · hoogste niveau: hard — geteld als aangetoond\n", stdout)
        self.assertIn("`predict_b1` — μ 0.94 · herkomst: 10 eigen vragen (10 juist, waarvan 0 open) · hoogste niveau: hard — telt al mee\n", stdout)

    def test_a_name_that_matches_nothing_stops(self):
        for argv, message in (
            (("--leerling", "lotte", "--tel", "write_a9"), "--tel 'write_a9' matcht 0 leerdoelen"),
            (("--leerling", "niemand", "--tel", "write_a2"), "--leerling 'niemand' matcht 0 leerlingen in 6HERKOMST"),
        ):
            with self.assertRaises(SystemExit) as stop:
                self.run_cli("what-if", "--klas", KLAS_HERKOMST, *argv)
            self.assertIn(message, str(stop.exception.code))


class ValidateTest(_CommandTest):
    def row(self, stdout: str, name: str) -> list[str]:
        """docs · compared · |d mean| > 0.01 · hoogste niveau anders · laatste build"""
        line = next(line for line in stdout.splitlines() if line.startswith(name))
        return line.split()[-5:]

    def test_the_replay_reproduces_what_the_app_stored_after_a_recheck(self):
        self.cosmos.beliefs = lambda uid: CAS_STORED if uid == "u-cas" else {}

        stdout = self.run_cli("validate", "--klas", KLAS_OFF)

        self.assertEqual(self.row(stdout, "Cas Voorbeeld"), ["3", "3", "0", "0", "oud"])

    def test_negatives_as_the_current_app_stores_them_match(self):
        # #203: a wrong answer at easy and at hard, and an incidental one,
        # as the app has stored them since #167 and #169. The replay with
        # the arithmetic from before read both docs as an old build.
        self.cosmos.beliefs = lambda uid: BUILD_STORED.get(uid, {})

        stdout = self.run_cli("validate", "--klas", KLAS_BUILD)

        self.assertEqual(self.row(stdout, "Hans Nieuw"), ["2", "2", "0", "0", "2.6.0+23"])

    def test_an_old_build_still_shows(self):
        # The same oefeningen from a client without `clientVersion`, which
        # still computes the old way: both docs deviate, and the build says why.
        self.cosmos.beliefs = lambda uid: BUILD_STORED.get(uid, {})

        stdout = self.run_cli("validate", "--klas", KLAS_BUILD)

        self.assertEqual(self.row(stdout, "Ivo Vroeger"), ["2", "2", "2", "0", "oud"])
        self.assertIn(f"sinds #167 en #169 ({rules.RULES_VERSION})", stdout)
        self.assertIn("laatste build 'oud'", stdout)
        self.assertNotIn("transfer-krediet", stdout)  # replayed since eval2

    def test_docs_the_app_wrote_on_a_neutral_signal_match(self):
        # #202: `eval3` compared 2 of these 3 docs, and read recall_a1, whose
        # last write was a neutral 41 days on, as a deviation.
        self.cosmos.beliefs = lambda uid: JENS_STORED if uid == "u-jens" else {}

        stdout = self.run_cli("validate", "--klas", KLAS_NEUTRAL)

        self.assertEqual(self.row(stdout, "Jens Grijs"), ["3", "3", "0", "0", "2.6.0+23"])

    def test_a_doc_from_a_neutral_from_the_side_is_left_out_not_a_deviation(self):
        # #204: a build from before wrote fix_a3 at the prior on the neutral
        # from the side. The replay has no state for it, so it is not
        # compared; at the prior it holds no evidence to compare anyway.
        self.cosmos.beliefs = lambda uid: JENS_STORED_BEFORE_204 if uid == "u-jens" else {}

        stdout = self.run_cli("validate", "--klas", KLAS_NEUTRAL)

        self.assertEqual(self.row(stdout, "Jens Grijs"), ["4", "3", "0", "0", "2.6.0+23"])

    def test_the_old_arithmetic_is_what_the_old_build_stored(self):
        # The fixture's old-build docs are that arithmetic, not a guess.
        old = rules.replay(TURNS["u-ivo"], GOALS, asymmetric=False, drop_incidental_negatives=False)
        for key, b in BUILD_STORED["u-ivo"].items():
            self.assertAlmostEqual(old[key].beta, b["beta"], places=4)
        now = rules.replay(TURNS["u-hans"], GOALS)
        for key, b in BUILD_STORED["u-hans"].items():
            self.assertAlmostEqual(now[key].beta, b["beta"], places=9)


class TimetableDraftTest(_CommandTest):
    """#219: `draft` and `what-if` read supervision from the timetable, also
    for the oefeningen from before it; `validate` keeps what the app stored."""

    def test_without_lessons_the_turns_stay_home_and_weigh_one(self):
        _, json_path, _ = self.draft(KLAS_LES)
        c = self.student(json.loads(json_path.read_text(encoding="utf-8")), "u-tom")["computed"]
        self.assertEqual((c["supervisedTurns"], c["homeTurns"]), (0, 6))
        self.assertEqual(c["coreCounted"], 0)

    def test_the_lessons_of_the_class_make_them_supervised_and_weigh_them(self):
        self.cosmos.classes = lambda: LES_CLASSES
        md_path, json_path, stdout = self.draft(KLAS_LES)
        c = self.student(json.loads(json_path.read_text(encoding="utf-8")), "u-tom")["computed"]
        # The five in the lesson, not the one that evening.
        self.assertEqual((c["supervisedTurns"], c["homeTurns"]), (5, 1))
        # ×1.25 takes predict_b1 over the bar: the core goal counts.
        self.assertEqual(c["coreCounted"], 1)
        self.assertIn("1.1.3-eval13", stdout)
        md = md_path.read_text(encoding="utf-8")
        self.assertIn("oefeningen deze periode: 5 onder toezicht, 1 thuis.", md)
        self.assertIn("weegt ×1,25, een oefening thuis ×1,0", md)

    def test_a_class_without_lesson_hours_counts_every_oefening_as_lesson(self):
        # #365: the middenjury's class has no lessons, and the teacher ticked
        # that all its oefeningen count as work in the lesson — also the one
        # that evening, and the ones from before the tick.
        self.cosmos.classes = lambda: {"classes": [{"name": KLAS_LES, "lessons": [], "alwaysLesson": True}]}
        md_path, json_path, _ = self.draft(KLAS_LES)
        c = self.student(json.loads(json_path.read_text(encoding="utf-8")), "u-tom")["computed"]
        self.assertEqual((c["supervisedTurns"], c["homeTurns"]), (6, 0))
        # Weighed ×1.25 like the lesson: the core goal counts.
        self.assertEqual(c["coreCounted"], 1)
        md = md_path.read_text(encoding="utf-8")
        # Not "in the lesson" for work done at home: the line says what the
        # class is, as the Reports pane does.
        self.assertIn("oefeningen deze periode: 6 (klas zonder lesuren: alles telt als les).", md)
        self.assertNotIn("onder toezicht, 0 thuis", md)
        self.assertIn(f"**{KLAS_LES} is een klas zonder lesuren** (#365)", md)

    def test_the_flag_outweighs_the_stored_lessons(self):
        # Ticked on a class that still has its lessons stored: they no
        # longer count, every oefening is lesson.
        self.cosmos.classes = lambda: {"classes": [{**LES_CLASSES["classes"][0], "alwaysLesson": True}]}
        _, json_path, _ = self.draft(KLAS_LES)
        c = self.student(json.loads(json_path.read_text(encoding="utf-8")), "u-tom")["computed"]
        self.assertEqual((c["supervisedTurns"], c["homeTurns"]), (6, 0))

    def test_what_if_replays_as_the_draft_does(self):
        self.cosmos.classes = lambda: LES_CLASSES
        stdout = self.run_cli("what-if", "--klas", KLAS_LES, "--leerling", "Tom", "--tel", "recall_a1")
        now = next(line.split()[1:] for line in stdout.splitlines() if line.startswith("nu "))
        self.assertEqual(now[0], "1/2")  # predict_b1 is demonstrated already

    def test_validate_compares_with_the_weight_the_app_stored(self):
        # The app weighed these turns as home; the timetable says lesson.
        # `validate` checks the app's arithmetic, so it uses the record.
        self.cosmos.classes = lambda: LES_CLASSES
        self.cosmos.beliefs = lambda uid: TOM_STORED if uid == "u-tom" else {}

        stdout = self.run_cli("validate", "--klas", KLAS_LES)

        line = next(line for line in stdout.splitlines() if line.startswith("Tom Rooster"))
        self.assertEqual(line.split()[-5:], ["2", "2", "0", "0", "2.7.0+24"])
        self.assertIn("volgens het lesrooster", stdout)


class LessonTimeTest(unittest.TestCase):
    """#219: Belgian local time from the standard library, and the lesson
    rule of `ScheduleSupervisionSource`."""

    UTC = dt.timezone.utc
    TUESDAY = [rules.Lesson(2, 10 * 60 + 50, 11 * 60 + 40)]

    def at(self, s: str) -> dt.datetime:
        return rules.parse_at(s)

    def test_summer_time_starts_and_ends_at_one_utc_on_the_last_sunday(self):
        cases = {
            "2026-03-29T00:59:59Z": "2026-03-29T01:59:59+01:00",
            "2026-03-29T01:00:00Z": "2026-03-29T03:00:00+02:00",
            "2026-10-25T00:59:59Z": "2026-10-25T02:59:59+02:00",
            "2026-10-25T01:00:00Z": "2026-10-25T02:00:00+01:00",
            "2027-03-28T01:00:00Z": "2027-03-28T03:00:00+02:00",  # last Sunday of March 2027
            "2027-10-31T00:59:59Z": "2027-10-31T02:59:59+02:00",  # a Sunday on the 31st
            "2026-07-01T12:00:00Z": "2026-07-01T14:00:00+02:00",
            "2026-12-01T12:00:00Z": "2026-12-01T13:00:00+01:00",
        }
        for utc, local in cases.items():
            self.assertEqual(rules.belgian_time(self.at(utc)).isoformat(), local, utc)
        # A naive moment is UTC.
        self.assertEqual(rules.belgian_time(dt.datetime(2026, 12, 1, 12)).hour, 13)

    def test_it_agrees_with_the_time_zone_database_where_there_is_one(self):
        try:
            from zoneinfo import ZoneInfo

            brussels = ZoneInfo("Europe/Brussels")
        except Exception:  # no tzdata on this machine (Windows): nothing to compare with
            self.skipTest("no time zone data")
        at = dt.datetime(2025, 1, 1, tzinfo=self.UTC)
        while at.year < 2029:
            self.assertEqual(rules.belgian_time(at).utcoffset(), at.astimezone(brussels).utcoffset(), at)
            at += dt.timedelta(minutes=30)

    def test_a_lesson_counts_from_ten_minutes_before_to_ten_after_in_local_time(self):
        # Tuesday 6 October 2026, summer time: 10:50 local is 08:50 UTC.
        self.assertTrue(rules.during_lesson(self.TUESDAY, self.at("2026-10-06T08:40:00Z")))
        self.assertFalse(rules.during_lesson(self.TUESDAY, self.at("2026-10-06T08:39:59Z")))
        self.assertTrue(rules.during_lesson(self.TUESDAY, self.at("2026-10-06T09:50:00Z")))
        self.assertFalse(rules.during_lesson(self.TUESDAY, self.at("2026-10-06T09:50:01Z")))
        # Another day at the same hour, and the evening.
        self.assertFalse(rules.during_lesson(self.TUESDAY, self.at("2026-10-07T09:00:00Z")))
        self.assertFalse(rules.during_lesson(self.TUESDAY, self.at("2026-10-06T18:00:00Z")))

    def test_in_winter_time_the_same_lesson_is_an_hour_later_in_utc(self):
        # Tuesday 3 November 2026: 10:50 local is 09:50 UTC.
        self.assertTrue(rules.during_lesson(self.TUESDAY, self.at("2026-11-03T09:50:00Z")))
        self.assertTrue(rules.during_lesson(self.TUESDAY, self.at("2026-11-03T10:50:00Z")))
        self.assertFalse(rules.during_lesson(self.TUESDAY, self.at("2026-11-03T08:39:00Z")))
        self.assertFalse(rules.during_lesson(self.TUESDAY, self.at("2026-11-03T10:51:00Z")))

    def test_the_lessons_are_read_as_the_app_reads_them(self):
        doc = {
            "classes": [
                {"name": " 6EWI ", "lessons": [
                    {"weekday": 3, "start": "8:25", "end": "09:15"},
                    {"weekday": 2, "start": "10:50", "end": "11:40"},
                    {"weekday": 8, "start": "10:00", "end": "11:00"},  # no such weekday
                    {"weekday": 2.5, "start": "10:00", "end": "11:00"},
                    {"weekday": True, "start": "10:00", "end": "11:00"},
                    {"weekday": 4, "start": "24:00", "end": "11:00"},  # not a time of day
                    {"weekday": 4, "start": "11:00", "end": "11:00"},  # ends where it starts
                    "Tuesday",
                ]},
                {"name": "6EWI", "lessons": [{"weekday": 5, "start": "10:00", "end": "12:00"}]},
                {"name": "6WEWI"},
            ]
        }
        self.assertEqual(
            rules.lessons_of(doc, "6EWI"),
            [rules.Lesson(2, 650, 700), rules.Lesson(3, 505, 555)],
        )
        self.assertEqual(rules.lessons_of(doc, "6WEWI"), [])
        self.assertEqual(rules.lessons_of(doc, "6ewi"), [])  # the name is the key, exactly
        self.assertEqual(rules.lessons_of(doc, ""), [])
        self.assertEqual(rules.lessons_of(None, "6EWI"), [])

    def test_the_flag_of_a_class_without_lesson_hours_is_read_as_the_app_reads_it(self):
        # #365: `alwaysLesson: true` on the first entry of the name, exactly
        # `true` (`SchoolClass.fromMap`).
        doc = {
            "classes": [
                {"name": " MJ ", "alwaysLesson": True},
                {"name": "MJ", "alwaysLesson": False},  # a second entry: not read
                {"name": "6EWI", "alwaysLesson": "true"},  # not a bool
                {"name": "6WEWI", "alwaysLesson": 1},
                {"name": "5A"},
            ]
        }
        self.assertTrue(rules.always_lesson(doc, "MJ"))
        self.assertFalse(rules.always_lesson(doc, "mj"))  # the name is the key, exactly
        self.assertFalse(rules.always_lesson(doc, "6EWI"))
        self.assertFalse(rules.always_lesson(doc, "6WEWI"))
        self.assertFalse(rules.always_lesson(doc, "5A"))
        self.assertFalse(rules.always_lesson(doc, "7B"))
        self.assertFalse(rules.always_lesson(doc, ""))
        self.assertFalse(rules.always_lesson(None, "MJ"))


class SupervisedWeightTest(unittest.TestCase):
    """#219: a supervised oefening weighs ×1.25 in the replay, as in the app
    (`PolicyConstants.supervisedWeightFactor`); which turns are supervised
    is the record's by default, the timetable's with `by_timetable`."""

    KEY = ("sg-b", "predict_b1")
    LESSON = [rules.Lesson(2, 10 * 60 + 50, 11 * 60 + 40)]

    def one(self, at: str, **extra) -> dict:
        return _turn(at, "sg-b", "predict_b1", uid="u-x", **extra)

    def alpha(self, turns: list[dict], **kwargs) -> float:
        return rules.replay(turns, GOALS, **kwargs)[self.KEY].alpha

    def test_a_recorded_supervised_turn_weighs_one_and_a_quarter(self):
        # A strong positive at medium: 2.0, or 2.0 × 1.25.
        self.assertAlmostEqual(self.alpha([self.one("2026-10-06T09:00:00Z")]), 3.0)
        self.assertAlmostEqual(self.alpha([self.one("2026-10-06T09:00:00Z", provenance="supervised")]), 3.5)
        self.assertEqual(rules.SUPERVISED_WEIGHT_FACTOR, 1.25)

    def test_so_does_a_negative_and_a_transfer_credit(self):
        wrong = self.one("2026-10-06T09:00:00Z", provenance="supervised",
                         loSignals=[_sig("sg-b", "predict_b1", "moderate", "negative")])
        self.assertAlmostEqual(rules.replay([wrong], GOALS)[self.KEY].beta, 1 + 1.25)
        credit = self.one("2026-10-06T09:05:00Z", provenance="supervised", loSignals=[],
                          transferCredits=[{"subgoalId": "sg-a", "loId": "recall_a1", "alphaDelta": 0.625}])
        state = rules.replay([credit], GOALS)[("sg-a", "recall_a1")]
        self.assertAlmostEqual(state.alpha, 1 + 0.5 * 1.25)

    def test_the_timetable_reads_a_home_record_in_the_lesson_as_supervised(self):
        by_timetable = rules.by_timetable(self.LESSON)
        in_lesson = self.one("2026-10-06T09:00:00Z")  # 11:00 Belgian time, recorded home
        evening = self.one("2026-10-06T18:00:00Z")
        moved = self.one("2026-10-07T09:00:00Z", provenance="supervised")  # the lesson moved since
        self.assertAlmostEqual(self.alpha([in_lesson], supervised=by_timetable), 3.5)
        self.assertAlmostEqual(self.alpha([evening], supervised=by_timetable), 3.0)
        self.assertAlmostEqual(self.alpha([moved], supervised=by_timetable), 3.5)
        # The default is the record: what the app weighed.
        self.assertAlmostEqual(self.alpha([in_lesson]), 3.0)

    def test_a_class_without_lesson_hours_makes_every_turn_supervised(self):
        # #365: the evening, another day, a lesson that is not there — all
        # lesson for a class whose oefeningen all count as lesson.
        always = rules.by_timetable([], always=True)
        for at in ("2026-10-06T09:00:00Z", "2026-10-06T18:00:00Z", "2026-10-10T21:30:00Z"):
            self.assertAlmostEqual(self.alpha([self.one(at)], supervised=always), 3.5, msg=at)
        doc = {"classes": [{"name": "MJ", "alwaysLesson": True}, {"name": "6EWI", "lessons": []}]}
        self.assertAlmostEqual(self.alpha([self.one("2026-10-06T18:00:00Z")], supervised=rules.supervision_of(doc, "MJ")), 3.5)
        # Without the flag a class without lessons stays home, as before.
        self.assertAlmostEqual(self.alpha([self.one("2026-10-06T18:00:00Z")], supervised=rules.supervision_of(doc, "6EWI")), 3.0)

    def test_the_tally_follows_the_same_rule(self):
        turns = [
            self.one("2026-10-06T09:00:00Z"),
            self.one("2026-10-06T18:00:00Z"),
            self.one("2026-10-07T09:00:00Z", provenance="supervised"),
        ]
        start = dt.datetime(2026, 9, 1, tzinfo=dt.timezone.utc)
        end = dt.datetime(2026, 10, 8, tzinfo=dt.timezone.utc)
        recorded = rules.reliability([], {}, turns, start, end)
        timetable = rules.reliability([], {}, turns, start, end, supervised=rules.by_timetable(self.LESSON))
        self.assertEqual((recorded.supervised_turns, recorded.home_turns), (1, 2))
        self.assertEqual((timetable.supervised_turns, timetable.home_turns), (2, 1))


class StampRules276Test(unittest.TestCase):
    """#276: since 2.12.0 the stamp needs evidence ≥ 5.75 — two right
    answers — and only the question's target moves the ratchets. The replay
    follows the build that wrote each turn (`clientVersion`), so a stamp an
    older build set stays."""

    KEY = ("sg-b", "predict_b1")
    NEW = {"clientVersion": "2.12.0+29"}
    OLD = {"clientVersion": "2.11.0+28"}

    def right_on_hard(self, at: str, build: dict, **extra) -> dict:
        return _turn(at, "sg-b", "predict_b1", uid="u-x", difficulty="hard",
                     calibrationBefore="hard", calibrationAfter="hard",
                     provenance="supervised", **build, **extra)

    def test_one_right_answer_in_the_lesson_stamped_before_and_not_since(self):
        old = rules.replay([self.right_on_hard("2026-10-14T09:00:00Z", self.OLD)], GOALS)[self.KEY]
        new = rules.replay([self.right_on_hard("2026-10-28T09:00:00Z", self.NEW)], GOALS)[self.KEY]
        for lo in (old, new):
            self.assertAlmostEqual(lo.alpha, 4.5)  # 1 + 2.0 × 1.4 × 1.25
        self.assertIsNotNone(old.first_mastered_at)
        self.assertIsNone(new.first_mastered_at)

    def test_the_second_right_answer_stamps(self):
        turns = [self.right_on_hard("2026-10-28T09:00:00Z", self.NEW),
                 self.right_on_hard("2026-10-28T09:05:00Z", self.NEW)]
        lo = rules.replay(turns, GOALS)[self.KEY]
        self.assertEqual(lo.first_mastered_at, rules.parse_at("2026-10-28T09:05:00Z"))

    def test_a_turn_without_client_version_replays_as_before(self):
        lo = rules.replay([self.right_on_hard("2026-09-20T09:00:00Z", {})], GOALS)[self.KEY]
        self.assertIsNotNone(lo.first_mastered_at)

    def test_a_side_signal_moves_no_ratchet_since(self):
        # predict_b2: another LO of the active subgoal; the replay reads the
        # subgoal, not the goal tree's list of its LOs.
        side = [_sig("sg-b", "predict_b1"), _sig("sg-b", "predict_b2")]
        key = ("sg-b", "predict_b2")
        old = rules.replay([self.right_on_hard("2026-10-14T09:00:00Z", self.OLD, loSignals=side)], GOALS)[key]
        new = rules.replay([self.right_on_hard("2026-10-28T09:00:00Z", self.NEW, loSignals=side)], GOALS)[key]
        self.assertEqual(old.ratchet, "hard")
        self.assertIsNotNone(old.positive_at_calibrated_at)
        self.assertAlmostEqual(new.alpha, old.alpha)  # the weight stays
        self.assertIsNone(new.ratchet)
        self.assertIsNone(new.positive_at_calibrated_at)

    def test_the_build_version_reads_the_numbers_without_the_suffix(self):
        self.assertEqual(rules.build_version({"clientVersion": "2.12.0+29"}), (2, 12, 0))
        self.assertIsNone(rules.build_version({}))
        self.assertFalse(rules.stamp_rules_276({"clientVersion": "2.11.0+28"}))
        self.assertTrue(rules.stamp_rules_276({"clientVersion": "2.12.1+30"}))


class VariantTest(unittest.TestCase):
    """#248: the candidate rules for 1.1 replay beside the rule of now, on the
    same answers. `Variant()` is the rule of now."""

    KEY = ("sg-b", "predict_b1")
    NEW = {"clientVersion": "2.12.0+29"}

    def answer(self, minute: int, quality: str = "correct", **extra) -> dict:
        signal = "positive" if quality == "correct" else "negative"
        t = _turn(f"2026-10-28T09:{minute:02d}:00Z", "sg-b", "predict_b1", uid="u-x",
                  questionType="completeCodeQuestion", overallQuality=quality,
                  loSignals=[_sig("sg-b", "predict_b1", "strong", signal)], **self.NEW)
        t.update(extra)
        return t

    def lo(self, turns: list[dict], **variant) -> rules.LoState:
        return rules.replay(turns, GOALS, variant=rules.Variant(**variant))[self.KEY]

    def test_the_default_is_the_rule_of_now(self):
        turns = [self.answer(m, q) for m, q in enumerate(["wrong", "correct", "correct", "wrong", "correct"])]
        now, default = rules.replay(turns, GOALS)[self.KEY], self.lo(turns)
        self.assertEqual((now.alpha, now.beta, now.first_mastered_at), (default.alpha, default.beta, default.first_mastered_at))

    def test_three_right_in_a_row_stamp_after_a_bad_start(self):
        turns = [self.answer(m, "wrong") for m in range(6)] + [self.answer(m, "correct") for m in range(6, 9)]
        self.assertIsNone(self.lo(turns).first_mastered_at)  # μ ≈ 0.42
        lo = self.lo(turns, streak=3)
        self.assertLess(lo.mean, rules.MASTERY_MEAN)
        self.assertEqual(lo.first_mastered_at, rules.parse_at("2026-10-28T09:08:00Z"))

    def test_the_streak_skips_multiple_choice_and_breaks_on_a_partial(self):
        mcq = self.answer(10, questionType="mcQuestion")
        partial = self.answer(11, overallQuality="partial")  # a positive signal, not right
        turns = [self.answer(m, "wrong") for m in range(6)]
        skipped = turns + [self.answer(6), self.answer(7), mcq, self.answer(12)]
        broken = turns + [self.answer(6), self.answer(7), partial, self.answer(12)]
        self.assertIsNotNone(self.lo(skipped, streak=3).first_mastered_at)
        self.assertIsNone(self.lo(broken, streak=3).first_mastered_at)
        mcqs = turns + [self.answer(6), self.answer(7, questionType="mcQuestion")]
        self.assertIsNone(self.lo(mcqs, streak=3).first_mastered_at)
        self.assertIsNone(self.lo(mcqs, streak=2).first_mastered_at)
        self.assertIsNotNone(self.lo(mcqs, streak=2, streak_counts_mcq=True).first_mastered_at)

    def test_no_stamp_on_multiple_choice_alone(self):
        mcqs = [self.answer(m, questionType="mcQuestion") for m in range(3)]
        self.assertIsNotNone(self.lo(mcqs).first_mastered_at)
        self.assertIsNotNone(self.lo(mcqs, min_own_right=2).first_mastered_at)
        self.assertIsNone(self.lo(mcqs, min_own_right=2, min_open_right=1).first_mastered_at)
        lo = self.lo(mcqs + [self.answer(5)], min_own_right=2, min_open_right=1)
        self.assertEqual(lo.first_mastered_at, rules.parse_at("2026-10-28T09:05:00Z"))

    def test_a_side_signal_does_not_count_as_an_own_question(self):
        side = _turn("2026-10-28T09:00:00Z", "sg-b", "predict_b2", uid="u-x",
                     questionType="completeCodeQuestion", difficulty="hard",
                     loSignals=[_sig("sg-b", "predict_b2"), _sig("sg-b", "predict_b1")], **self.NEW)
        turns = [side, self.answer(5, difficulty="hard", calibrationBefore="hard")]
        self.assertIsNotNone(self.lo(turns).first_mastered_at)
        self.assertIsNone(self.lo(turns, min_own_right=2).first_mastered_at)

    def test_a_multiple_choice_positive_weighs_the_factor(self):
        lo = self.lo([self.answer(0, questionType="mcQuestion")], mcq_positive=0.5)
        self.assertAlmostEqual(lo.alpha, 1 + 2.0 * 0.5)

    def test_forgetting_shrinks_the_old_answers_before_the_new_one(self):
        turns = [self.answer(0, "wrong"), self.answer(1)]
        lo = self.lo(turns, forget=0.8)
        self.assertAlmostEqual(lo.beta, 1 + 2.0 * 0.8, places=3)  # and a minute of decay
        self.assertAlmostEqual(lo.alpha, 1 + 2.0)
        many = [self.answer(m) for m in range(40)]
        self.assertLess(self.lo(many, forget=0.8).evidence, 2 + 2.0 / (1 - 0.8) + 1e-9)

    def test_as_276_replays_an_older_build_with_the_stamp_of_now(self):
        old = self.answer(0, difficulty="hard", calibrationBefore="hard", provenance="supervised",
                          clientVersion="2.11.0+28")
        self.assertIsNotNone(self.lo([old]).first_mastered_at)
        self.assertIsNone(self.lo([old], as_276=True).first_mastered_at)


class Rules11Test(unittest.TestCase):
    """#278, formula 1.1: from 2.13.0 the app forgets per answer — before
    evidence lands on an LO, what it holds above the prior shrinks by
    λ = 0.7 — on every signal that carries weight. The replay follows the
    build that wrote each turn (`clientVersion`), so a turn from an older
    build replays as that build computed it, and a stamp it set stays."""

    KEY = ("sg-b", "predict_b1")
    NEW = {"clientVersion": "2.13.0+30"}
    OLD = {"clientVersion": "2.12.0+29"}

    def answer(self, minute: int, quality: str = "correct", build: dict | None = None, **extra) -> dict:
        signal = "positive" if quality == "correct" else "negative"
        t = _turn(f"2026-11-16T09:{minute:02d}:00Z", "sg-b", "predict_b1", uid="u-x",
                  questionType="completeCodeQuestion", overallQuality=quality,
                  loSignals=[_sig("sg-b", "predict_b1", "strong", signal)],
                  **(self.NEW if build is None else build))
        t.update(extra)
        return t

    def series(self, answers: str, build: dict | None = None) -> list[dict]:
        """J right, F wrong, a minute apart."""
        return [self.answer(m, "correct" if c == "J" else "wrong", build) for m, c in enumerate(answers)]

    def test_the_rule_set_and_the_build_it_starts_from(self):
        self.assertEqual(rules.RULES_VERSION, "1.1.3-eval13")
        self.assertEqual(rules.FORGET, 0.7)
        self.assertTrue(rules.rules_11({"clientVersion": "2.13.0+30"}))
        self.assertTrue(rules.rules_11({"clientVersion": "2.13.1+31"}))
        self.assertFalse(rules.rules_11({"clientVersion": "2.12.0+29"}))
        self.assertFalse(rules.rules_11({}))

    def test_a_turn_of_1_1_forgets_the_old_answers_before_the_new_one(self):
        new = rules.replay(self.series("FJ"), GOALS)[self.KEY]
        self.assertAlmostEqual(new.beta, 1 + 2.0 * 0.7, places=3)  # and a minute of decay
        self.assertAlmostEqual(new.alpha, 1 + 2.0)
        old = rules.replay(self.series("FJ", self.OLD), GOALS)[self.KEY]
        self.assertAlmostEqual(old.beta, 1 + 2.0, places=3)

    def test_a_neutral_forgets_nothing(self):
        turns = [self.answer(0), self.answer(1, overallQuality="partial",
                                             loSignals=[_sig("sg-b", "predict_b1", "weak", "neutral")])]
        self.assertAlmostEqual(rules.replay(turns, GOALS)[self.KEY].alpha, 3.0, places=3)

    def test_the_series_of_the_issue(self):
        # #245: under the cap the student read as 0.59 and stuck; with
        # forgetting the last answers count.
        self.assertAlmostEqual(rules.replay(self.series("FFJFJJFJJJ"), GOALS)[self.KEY].mean, 0.75, places=2)
        self.assertAlmostEqual(rules.replay(self.series("FFJFJJFJJJ", self.OLD), GOALS)[self.KEY].mean, 0.59, places=2)
        self.assertAlmostEqual(rules.replay(self.series("JF" * 10), GOALS)[self.KEY].mean, 0.43, places=2)

    def test_a_new_lo_needs_three_right_answers_on_medium_at_home(self):
        new = rules.replay(self.series("JJJ"), GOALS)[self.KEY]
        self.assertEqual(new.first_mastered_at, rules.parse_at("2026-11-16T09:02:00Z"))
        old = rules.replay(self.series("JJJ", self.OLD), GOALS)[self.KEY]
        self.assertEqual(old.first_mastered_at, rules.parse_at("2026-11-16T09:01:00Z"))

    def test_it_is_the_chosen_variant_and_as_11_replays_older_builds_with_it(self):
        turns = self.series("FFJFJJFJJJ")
        old_turns = self.series("FFJFJJFJJJ", self.OLD)
        now = rules.replay(turns, GOALS)[self.KEY]
        chosen = rules.Variant(forget=0.7, min_own_right=2, min_open_right=1, mcq_positive=0.5)
        for lo in (
            rules.replay(old_turns, GOALS, variant=chosen)[self.KEY],
            rules.replay(old_turns, GOALS, variant=rules.Variant(as_11=True))[self.KEY],
        ):
            self.assertAlmostEqual(lo.alpha, now.alpha)
            self.assertAlmostEqual(lo.beta, now.beta)
            self.assertEqual(lo.first_mastered_at, now.first_mastered_at)
        # as_11 brings the stamp of #276 with it, as the app has it.
        before_276 = self.answer(0, difficulty="hard", calibrationBefore="hard", provenance="supervised",
                                 build={"clientVersion": "2.11.0+28"})
        self.assertIsNotNone(rules.replay([before_276], GOALS)[self.KEY].first_mastered_at)
        self.assertIsNone(rules.replay([before_276], GOALS, variant=rules.Variant(as_11=True))[self.KEY].first_mastered_at)

    def test_a_transfer_credit_forgets_too(self):
        mastered = [_turn(f"2026-11-16T08:0{m}:00Z", "sg-a", "recall_a1", uid="u-x", **self.NEW) for m in range(3)]
        before = rules.replay(mastered, GOALS)[("sg-a", "recall_a1")]
        credit = self.answer(0, turnAt="2026-11-16T08:03:00Z",
                             transferCredits=[{"subgoalId": "sg-a", "loId": "recall_a1", "alphaDelta": 0.5}])
        after = rules.replay(mastered + [credit], GOALS)[("sg-a", "recall_a1")]
        self.assertAlmostEqual(after.alpha, 1 + (before.alpha - 1) * 0.7 + 0.5, places=3)
        self.assertLess(after.mean, before.mean)  # a small credit on much evidence lowers μ

    def test_own_questions_count_once_per_question_whichever_way_it_went(self):
        neutral = self.answer(1, overallQuality="partial", loSignals=[_sig("sg-b", "predict_b1", "weak", "neutral")])
        follow_up = self.answer(2, isFollowUp=True, chainDepth=1)
        twice = self.answer(3, "wrong", loSignals=[_sig("sg-b", "predict_b1", "strong", "negative"),
                                                   _sig("sg-b", "predict_b1", "weak", "negative")])
        side = _turn("2026-11-16T09:04:00Z", "sg-b", "predict_b2", uid="u-x", **self.NEW,
                     loSignals=[_sig("sg-b", "predict_b2"), _sig("sg-b", "predict_b1")])
        st = rules.replay([self.answer(0), neutral, follow_up, twice, side], GOALS)
        self.assertEqual(st[self.KEY].own_questions, 3)
        self.assertEqual(st[("sg-b", "predict_b2")].own_questions, 1)


class Rules279Test(unittest.TestCase):
    """#279, formula 1.1 from the same build as #278: a positive of a
    multiple-choice question weighs ×0.5 — from the key or the grader, on
    the target and from the side, not on a follow-up on one — and the stamp
    wants two own questions right, one of them no multiple choice. Same rule
    set (`1.1.3-eval11`), same switch (`rules_11`)."""

    KEY = ("sg-b", "predict_b1")
    NEW = {"clientVersion": "2.13.0+30"}
    OLD = {"clientVersion": "2.12.0+29"}

    def answer(self, minute: int, quality: str = "correct", build: dict | None = None,
               questionType: str = "completeCodeQuestion", **extra) -> dict:
        signal = "positive" if quality == "correct" else "negative"
        t = _turn(f"2026-11-16T09:{minute:02d}:00Z", "sg-b", "predict_b1", uid="u-x",
                  questionType=questionType, overallQuality=quality,
                  loSignals=[_sig("sg-b", "predict_b1", "strong", signal)],
                  **(self.NEW if build is None else build))
        t.update(extra)
        return t

    def pick(self, minute: int, build: dict | None = None, **extra) -> dict:
        return self.answer(minute, build=build, questionType="mcQuestion", **extra)

    def lo(self, turns: list[dict], key=None, **variant) -> rules.LoState:
        return rules.replay(turns, GOALS, variant=rules.Variant(**variant))[key or self.KEY]

    def test_the_constants(self):
        self.assertEqual(rules.MCQ_POSITIVE, 0.5)
        self.assertEqual((rules.STAMP_OWN_RIGHT_MIN, rules.STAMP_OWN_RIGHT_NON_MCQ_MIN), (2, 1))
        self.assertEqual(rules.RULES_VERSION, "1.1.3-eval13")

    def test_a_pick_of_1_1_weighs_half_on_the_target_and_from_the_side(self):
        side = [_sig("sg-b", "predict_b1"), _sig("sg-b", "predict_b2")]
        st = rules.replay([self.pick(0, loSignals=side)], GOALS)
        self.assertAlmostEqual(st[self.KEY].alpha, 1 + 2.0 * 0.5)
        self.assertAlmostEqual(st[("sg-b", "predict_b2")].alpha, 1 + 2.0 * 0.5)
        # An older build weighed it in full.
        self.assertAlmostEqual(self.lo([self.pick(0, self.OLD)]).alpha, 1 + 2.0)
        # A wrong pick weighs as any wrong answer.
        wrong = self.answer(0, "wrong", questionType="mcQuestion")
        self.assertAlmostEqual(self.lo([wrong]).beta, 1 + 2.0)

    def test_a_follow_up_on_a_pick_is_free_text_and_weighs_as_any_follow_up(self):
        lo = self.lo([self.pick(0), self.pick(1, isFollowUp=True, chainDepth=1)])
        self.assertAlmostEqual(lo.alpha, 1 + 1.0 * 0.7 + 0.5, places=3)  # and a minute of decay

    def test_no_stamp_on_picks_alone_the_right_open_question_stamps(self):
        # On hard in the lesson a pick weighs 1.75: three take the LO over
        # the bar, (4.83, 1) — no stamp under 1.1, a stamp before.
        hard = {"difficulty": "hard", "calibrationBefore": "hard", "provenance": "supervised"}
        picks = [self.pick(m, **hard) for m in range(3)]
        lo = self.lo(picks)
        self.assertTrue(lo.mastered_at())
        self.assertEqual((lo.own_right, lo.own_right_open), (3, 0))
        self.assertIsNone(lo.first_mastered_at)
        old = self.lo([self.pick(m, self.OLD, **hard) for m in range(3)])
        self.assertIsNotNone(old.first_mastered_at)
        stamped = self.lo(picks + [self.answer(3, questionType="socraticQuestion", **hard)])
        self.assertEqual(stamped.first_mastered_at, rules.parse_at("2026-11-16T09:03:00Z"))

    def test_one_own_question_after_side_weight_is_not_enough(self):
        side = _turn("2026-11-16T09:00:00Z", "sg-b", "predict_b2", uid="u-x",
                     questionType="completeCodeQuestion", difficulty="hard", calibrationBefore="hard",
                     provenance="supervised", loSignals=[_sig("sg-b", "predict_b2"), _sig("sg-b", "predict_b1")],
                     **self.NEW)
        hard = {"difficulty": "hard", "calibrationBefore": "hard", "provenance": "supervised"}
        once = self.lo([side, self.answer(1, **hard)])
        self.assertTrue(once.mastered_at())
        self.assertEqual(once.own_right, 1)
        self.assertIsNone(once.first_mastered_at)
        twice = self.lo([side, self.answer(1, **hard), self.answer(2, **hard)])
        self.assertEqual(twice.first_mastered_at, rules.parse_at("2026-11-16T09:02:00Z"))

    def test_right_counts_once_per_question_and_not_on_a_partial(self):
        twice = self.answer(0, loSignals=[_sig("sg-b", "predict_b1"), _sig("sg-b", "predict_b1", "weak")])
        partial = self.answer(1, overallQuality="partial")  # a positive signal, not right
        lo = self.lo([twice, partial, self.pick(2)])
        self.assertEqual((lo.own_questions, lo.own_right, lo.own_right_open), (3, 2, 1))

    def test_as_11_replays_an_older_build_with_it(self):
        hard = {"difficulty": "hard", "calibrationBefore": "hard", "provenance": "supervised"}
        old = [self.pick(m, self.OLD, **hard) for m in range(3)]
        self.assertIsNone(self.lo(old, as_11=True).first_mastered_at)
        self.assertAlmostEqual(self.lo(old[:1], as_11=True).alpha, 1 + 1.75)


class MasteryGuard311Test(unittest.TestCase):
    """#311, rule set `1.1-eval9`: from the build that brought the mastery
    guard (`mastery_guard`), a write without a negative on an LO that is
    mastered does not forget where forgetting would take it under the bar.
    No stamp moves; (α, β) of the mastered LO does."""

    KEY = ("sg-b", "predict_b1")
    GUARD = {"clientVersion": "2.15.0+32"}
    BEFORE = {"clientVersion": "2.14.0+31"}

    def answer(self, minute: int, quality: str = "correct", build: dict | None = None, **extra) -> dict:
        signal = "positive" if quality == "correct" else "negative"
        t = _turn(f"2026-11-20T09:{minute:02d}:00Z", "sg-b", "predict_b1", uid="u-x",
                  questionType="completeCodeQuestion", overallQuality=quality,
                  loSignals=[_sig("sg-b", "predict_b1", "strong", signal)],
                  **(self.GUARD if build is None else build))
        t.update(extra)
        return t

    def mastered(self, build: dict | None = None, **extra) -> list[dict]:
        """Three right own questions on medium at home: (5.38, 1), stamped
        at the third — and 0.5 after forgetting leaves 5.57, under 5.75."""
        return [self.answer(m, build=build, **extra) for m in range(3)]

    def follow_up(self, minute: int, quality: str = "correct", build: dict | None = None) -> dict:
        return self.answer(minute, quality, build, isFollowUp=True, chainDepth=1)

    def lo(self, turns: list[dict], key=None, **variant) -> rules.LoState:
        return rules.replay(turns, GOALS, variant=rules.Variant(**variant))[key or self.KEY]

    def test_the_rule_set_and_the_build_it_starts_from(self):
        self.assertEqual(rules.RULES_VERSION, "1.1.3-eval13")
        self.assertTrue(rules.mastery_guard({"clientVersion": "2.15.0+32"}))
        self.assertFalse(rules.mastery_guard({"clientVersion": "2.14.0+31"}))
        self.assertFalse(rules.mastery_guard({}))

    def test_a_right_follow_up_leaves_a_mastered_lo_mastered(self):
        before = self.lo(self.mastered())
        self.assertTrue(before.mastered_at())
        self.assertAlmostEqual(before.alpha, 5.38, places=2)
        after = self.lo(self.mastered() + [self.follow_up(3)])
        self.assertAlmostEqual(after.alpha, before.alpha + 0.5, places=2)  # added, not forgotten
        self.assertTrue(after.mastered_at())
        self.assertEqual(after.first_mastered_at, before.first_mastered_at)

    def test_a_build_before_the_guard_replays_as_it_wrote(self):
        turns = self.mastered(self.BEFORE) + [self.follow_up(3, build=self.BEFORE)]
        after = self.lo(turns)
        self.assertAlmostEqual(after.alpha, 1 + 4.38 * 0.7 + 0.5, places=2)
        self.assertFalse(after.mastered_at())  # the issue: 5.57 < 5.75
        self.assertIsNotNone(after.first_mastered_at)  # the stamp stayed, as in the app
        # `--regels 1.1` (as_11) leaves it so: the docs it wrote had no guard.
        self.assertAlmostEqual(self.lo(turns, as_11=True).alpha, after.alpha)
        # A variant can ask for the guard on every turn.
        self.assertTrue(self.lo(turns, mastery_guard=True).mastered_at())
        self.assertFalse(self.lo(self.mastered() + [self.follow_up(3)], mastery_guard=False).mastered_at())

    def test_a_transfer_credit_leaves_a_mastered_lo_mastered(self):
        key = ("sg-a", "recall_a1")
        mastered = [_turn(f"2026-11-20T08:0{m}:00Z", "sg-a", "recall_a1", uid="u-x",
                          questionType="completeCodeQuestion", **self.GUARD) for m in range(3)]
        before = self.lo(mastered, key)
        self.assertTrue(before.mastered_at())
        credit = self.answer(0, turnAt="2026-11-20T08:03:00Z",
                             transferCredits=[{"subgoalId": "sg-a", "loId": "recall_a1", "alphaDelta": 0.5}])
        after = self.lo(mastered + [credit], key)
        self.assertAlmostEqual(after.alpha, before.alpha + 0.5, places=2)
        self.assertTrue(after.mastered_at())
        credit_before = dict(credit, **self.BEFORE)
        self.assertFalse(self.lo(mastered + [credit_before], key).mastered_at())

    def test_a_side_signal_leaves_a_mastered_lo_mastered(self):
        side = _turn("2026-11-20T09:03:00Z", "sg-b", "predict_b2", uid="u-x",
                     questionType="completeCodeQuestion", **self.GUARD,
                     loSignals=[_sig("sg-b", "predict_b2"), _sig("sg-b", "predict_b1", "weak")])
        after = self.lo(self.mastered() + [side])
        self.assertAlmostEqual(after.alpha, 5.38 + 0.5, places=2)
        self.assertTrue(after.mastered_at())

    def test_a_negative_forgets_as_before(self):
        after = self.lo(self.mastered() + [self.follow_up(3, "wrong")])
        self.assertAlmostEqual(after.alpha, 1 + 4.38 * 0.7, places=2)
        self.assertAlmostEqual(after.beta, 1.5, places=2)
        self.assertFalse(after.mastered_at())

    def test_it_forgets_where_the_lo_stays_mastered_anyway(self):
        # Two more right answers: (6.94, 1). A follow-up after forgetting
        # leaves 6.66 of evidence — over the bar, so it forgets as ever.
        turns = [self.answer(m) for m in range(5)]
        before = self.lo(turns)
        after = self.lo(turns + [self.follow_up(5)])
        self.assertAlmostEqual(after.alpha, 1 + (before.alpha - 1) * 0.7 + 0.5, places=2)
        self.assertTrue(after.mastered_at())

    def test_the_road_to_mastery_forgets_as_before(self):
        # Two right answers: (4.4, 1), not mastered — a follow-up forgets.
        turns = [self.answer(0), self.answer(1), self.follow_up(2)]
        after = self.lo(turns)
        self.assertAlmostEqual(after.alpha, 1 + 3.4 * 0.7 + 0.5, places=2)
        self.assertIsNone(after.first_mastered_at)


class FollowUp326Test(unittest.TestCase):
    """#326, rule set `1.1.3-eval10`: from the build that brought it
    (`follow_up_counts`), a right follow-up on an own question answered
    `partial` counts that own question as right — once, in a chain too —
    as the conductor counts it (`belief_math.countsAsRightOwnQuestion`).
    Forward only: a turn of an earlier build counts as it did."""

    KEY = ("sg-b", "predict_b1")
    NEW = {"clientVersion": "2.16.0+33"}
    BEFORE = {"clientVersion": "2.15.0+32"}

    def answer(self, minute: int, quality: str = "correct", build: dict | None = None,
               signal: str | None = None, strength: str | None = None, **extra) -> dict:
        kind = signal or ("negative" if quality == "wrong" else "positive")
        t = _turn(f"2026-11-23T09:{minute:02d}:00Z", "sg-b", "predict_b1", uid="u-x",
                  questionType="completeCodeQuestion", overallQuality=quality,
                  loSignals=[_sig("sg-b", "predict_b1", strength or ("moderate" if quality == "partial" else "strong"), kind)],
                  **(self.NEW if build is None else build))
        t.update(extra)
        return t

    def follow_up(self, minute: int, quality: str = "correct", depth: int = 1, **kw) -> dict:
        return self.answer(minute, quality, isFollowUp=True, chainDepth=depth, **kw)

    def lo(self, turns: list[dict], **variant) -> rules.LoState:
        return rules.replay(turns, GOALS, variant=rules.Variant(**variant))[self.KEY]

    def test_the_rule_set_and_the_build_it_starts_from(self):
        self.assertEqual(rules.RULES_VERSION, "1.1.3-eval13")
        self.assertTrue(rules.follow_up_counts({"clientVersion": "2.16.0+33"}))
        self.assertTrue(rules.follow_up_counts({"clientVersion": "2.17.1+40"}))
        self.assertFalse(rules.follow_up_counts({"clientVersion": "2.15.0+32"}))
        self.assertFalse(rules.follow_up_counts({}))

    def test_partial_then_a_right_follow_up_counts_once(self):
        lo = self.lo([self.answer(0, "partial"), self.follow_up(1)])
        self.assertEqual((lo.own_questions, lo.own_right, lo.own_right_open), (1, 1, 1))
        # The follow-up's weight is a follow-up's: 0.5 after forgetting.
        self.assertAlmostEqual(lo.alpha, 1 + 1.0 * 0.7 + 0.5, places=4)
        # The chain's second follow-up, right again, does not count it again.
        lo = self.lo([self.answer(0, "partial"), self.follow_up(1), self.follow_up(2, depth=2)])
        self.assertEqual((lo.own_right, lo.own_right_open), (1, 1))

    def test_in_a_chain_the_second_follow_up_can_finish_it(self):
        turns = [self.answer(0, "partial"), self.follow_up(1, "partial"), self.follow_up(2, depth=2)]
        self.assertEqual(self.lo(turns).own_right, 1)

    def test_a_partial_pick_finished_right_is_no_open_question(self):
        turns = [self.answer(0, "partial", questionType="mcQuestion"),
                 self.follow_up(1, questionType="mcQuestion")]
        lo = self.lo(turns)
        self.assertEqual((lo.own_right, lo.own_right_open), (1, 0))

    def test_nothing_else_counts(self):
        turns = [
            self.answer(0), self.follow_up(1),                 # right: the own question
            self.answer(2, "wrong"), self.follow_up(3),        # wrong
            self.answer(4, "partial"), self.follow_up(5, "partial"),
            self.answer(6, "partial"), self.follow_up(7, "wrong"),
            # Right, but its first signal on the LO is neutral.
            self.answer(8, "partial"),
            self.follow_up(9, loSignals=[_sig("sg-b", "predict_b1", "weak", "neutral"),
                                          _sig("sg-b", "predict_b1")]),
        ]
        self.assertEqual(self.lo(turns).own_right, 1)

    def test_a_new_question_ends_the_chain(self):
        # A wrong own question after the partial one: its follow-up finishes
        # nothing.
        turns = [self.answer(0, "partial"), self.answer(1, "wrong"), self.follow_up(2)]
        self.assertEqual(self.lo(turns).own_right, 0)
        # Nor after a question whose grade named no signal on its target —
        # no own question (#278), but a new chain all the same.
        no_own = self.answer(1, loSignals=[_sig("sg-b", "predict_b2")])
        lo = self.lo([self.answer(0, "partial"), no_own, self.follow_up(2)])
        self.assertEqual((lo.own_questions, lo.own_right), (1, 0))

    def test_forward_only_an_earlier_build_counts_as_it_did(self):
        before = [self.answer(0, "partial", self.BEFORE), self.follow_up(1, build=self.BEFORE)]
        self.assertEqual(self.lo(before).own_right, 0)
        # `--regels 1.1` (as_11) leaves it so: the rule applies forward only.
        self.assertEqual(self.lo(before, as_11=True).own_right, 0)
        # A variant can ask for it on every turn, or on none.
        self.assertEqual(self.lo(before, follow_up_after_partial=True).own_right, 1)
        now = [self.answer(0, "partial"), self.follow_up(1)]
        self.assertEqual(self.lo(now, follow_up_after_partial=False).own_right, 0)

    def test_twice_partial_with_a_right_follow_up_stamps_on_the_second_follow_up(self):
        # Hard, in the lesson: a strong positive on the partial weighs 3.5,
        # the follow-up 0.625. (6.65, 1) after the second partial is over
        # the bar, but with one right own question; the follow-up makes two.
        lesson = {"difficulty": "hard", "calibrationBefore": "hard", "provenance": "supervised"}
        turns = [
            self.answer(0, "partial", strength="strong", **lesson), self.follow_up(1, **lesson),
            self.answer(2, "partial", strength="strong", **lesson), self.follow_up(3, **lesson),
        ]
        self.assertIsNone(self.lo(turns[:3]).first_mastered_at)
        lo = self.lo(turns)
        self.assertEqual((lo.own_right, lo.own_right_open), (2, 2))
        self.assertTrue(lo.mastered_at())
        self.assertEqual(lo.first_mastered_at, rules.parse_at(turns[3]["turnAt"]))
        # Before the build of #326: the same answers stamp nothing.
        self.assertIsNone(self.lo(turns, follow_up_after_partial=False).first_mastered_at)


class Rules275Test(unittest.TestCase):
    """#275, formula 1.1 from the same build: what comes back as a recheck.
    It changes which questions the app asks, not what an answer does, so the
    replay has no rule of its own for it; it reads why a recheck came, and
    offers the app's two judgements for the dry run of #281: `is_stuck` and
    `is_thin_stamp`."""

    KEY = ("sg-b", "predict_b1")
    NEW = {"clientVersion": "2.13.0+30"}

    def answer(self, minute: int, quality: str = "correct", **extra) -> dict:
        signal = "positive" if quality == "correct" else "negative"
        return _turn(
            f"2026-11-16T09:{minute:02d}:00Z", "sg-b", "predict_b1", uid="u-x",
            questionType="completeCodeQuestion", overallQuality=quality,
            loSignals=[_sig("sg-b", "predict_b1", signal=signal)], **{**self.NEW, **extra},
        )

    def test_is_stuck_is_the_apps_rule_in_own_questions(self):
        wrong = [self.answer(m, "wrong") for m in range(6)]
        self.assertFalse(rules.is_stuck(rules.replay(wrong[:5], GOALS)[self.KEY]))
        stuck = rules.replay(wrong, GOALS)[self.KEY]
        self.assertEqual(stuck.own_questions, rules.STUCK_OWN_QUESTIONS_MIN)
        self.assertTrue(rules.is_stuck(stuck))
        # Decay to a later moment pulls the mean toward 0.5, never over 0.6.
        self.assertTrue(rules.is_stuck(stuck, dt.datetime(2027, 6, 1, tzinfo=dt.timezone.utc)))
        # Right answers lift it off: with forgetting a few do it.
        lifted = rules.replay(wrong + [self.answer(10 + m) for m in range(3)], GOALS)[self.KEY]
        self.assertFalse(rules.is_stuck(lifted))

    def test_is_thin_stamp_is_a_stamp_on_fewer_than_two_right_own_questions(self):
        # A build before 1.1 stamped on one right own question (#276 asked
        # for evidence 5.75: two right answers at hard did it, picks or not).
        old = {"clientVersion": "2.12.0+29"}
        one = rules.replay([self.answer(0, difficulty="hard", calibrationBefore="hard", **old),
                            self.answer(1, difficulty="hard", calibrationBefore="hard", **old)], GOALS)[self.KEY]
        self.assertTrue(one.demonstrated)
        self.assertEqual(one.own_right, 2)
        self.assertFalse(rules.is_thin_stamp(one))
        # A stamp a side signal completed, on one right own question: thin.
        side = _turn("2026-11-16T09:30:00Z", "sg-b", "write_b2", uid="u-x", **old,
                     loSignals=[_sig("sg-b", "write_b2", "weak"), _sig("sg-b", "predict_b1", "strong")])
        thin = rules.replay(
            [self.answer(0, difficulty="hard", calibrationBefore="hard", **old), side], GOALS
        )[self.KEY]
        self.assertTrue(thin.demonstrated)
        self.assertEqual(thin.own_right, 1)
        self.assertTrue(rules.is_thin_stamp(thin))
        # No stamp: never thin.
        self.assertFalse(rules.is_thin_stamp(rules.LoState(own_right=0)))
        self.assertTrue(rules.is_thin_stamp(rules.LoState(
            first_mastered_at=dt.datetime(2026, 10, 1, tzinfo=dt.timezone.utc), own_right=1)))

    def test_the_rule_a_recheck_came_by_is_on_its_direct_answer(self):
        turns = [
            self.answer(0, isRecheck=True, recheckRule="stuck", activeSubgoalId="sg-a", difficulty="easy"),
            self.answer(1, isRecheck=True, activeSubgoalId="sg-a"),  # before the field
            self.answer(2),
        ]
        signals = rules.replay(turns, GOALS)[self.KEY].direct_signals
        self.assertEqual([d.asked_as for d in signals], ["recheck", "recheck", ""])
        self.assertEqual([d.recheck_rule for d in signals], ["stuck", "", ""])
        # The lower question is replayed at the level it was asked.
        self.assertEqual(signals[0].difficulty, "easy")


class NotchDropReplayTest(unittest.TestCase):
    """#227: a question the app asked a notch below the calibration
    (CONDUCTOR_POLICY §2.3, either rule) replays from the turn's own
    `difficulty` and `calibrationBefore`, as the conductor weighed it — no
    change to the replay. Which rule dropped it (`notchDropRules`) is on the
    record for the reader and moves nothing."""

    KEY = ("sg-a", "write_a2")

    def lower(self, **reason) -> dict:
        return _turn(
            "2026-10-02T09:00:00.000Z", "sg-a", "write_a2", uid="u-x",
            difficulty="medium", calibrationBefore="hard", calibrationAfter="hard",
            selectionReason={"candidateLOs": [], "chosenReason": "lowest mean unmastered",
                             "notchDropFired": True, **reason},
        )

    def test_it_weighs_at_the_level_asked_and_certifies_nothing_at_calibration(self):
        lo = rules.replay([self.lower(notchDropRules=["attemptsWithoutCorrect"])], GOALS)[self.KEY]
        self.assertAlmostEqual(lo.alpha, 1 + 2.0 * 1.0)  # strong × medium, not × 1.4
        self.assertIsNone(lo.positive_at_calibrated_at)  # below the calibration (§4.3)
        self.assertEqual(lo.ratchet, "medium")  # the level asked (#103)
        self.assertEqual(lo.direct_signals[0].difficulty, "medium")

    def test_the_rule_on_the_record_changes_nothing(self):
        named = rules.replay([self.lower(notchDropRules=["attemptsWithoutCorrect"])], GOALS)[self.KEY]
        before = rules.replay([self.lower()], GOALS)[self.KEY]
        self.assertEqual(named, before)


class TurnScopeTest(unittest.TestCase):
    """The conductor's reading of a warm-up or recheck, at its edges."""

    def test_the_probe_clock_is_what_the_app_stores_as_lastProbedAt(self):
        st = rules.replay(TURNS["u-cas"], GOALS)

        self.assertEqual(st[("sg-a", "recall_a1")].last_direct_at, OFF_AT)
        self.assertEqual(st[("sg-b", "predict_b1")].last_direct_at, OFF_AT)
        fix = st[("sg-a", "fix_a3")]
        self.assertEqual(fix.last_at, OFF_AT)  # its evidence moved,
        self.assertIsNone(fix.last_direct_at)  # but nobody asked it
        self.assertEqual((fix.n_direct, fix.ratchet), (0, None))

    def test_an_incidental_negative_on_the_old_subgoal_is_not_evidence(self):
        t = _turn("2026-09-22T09:00:00.000Z", "sg-a", "recall_a1", isRecheck=True, activeSubgoalId="sg-b",
                  difficulty="hard", loSignals=[_sig("sg-a", "write_a2", signal="negative")])

        self.assertNotIn(("sg-a", "write_a2"), rules.replay([t], GOALS))  # #167
        # Counted anyway, it lands at `medium` and not as a question.
        s = rules.replay([t], GOALS, drop_incidental_negatives=False)[("sg-a", "write_a2")]
        self.assertEqual((s.beta, s.n_direct), (3.0, 0))

    def test_without_a_status_that_names_it_the_old_subgoal_stands_in(self):
        warm = dict(TURNS["u-dirk"][-1])
        self.assertEqual(rules.turn_scope(warm, GOALS).active, "sg-b")
        for status in ([], [{"loId": "an_lo_since_removed"}]):
            warm["loStatusAfter"] = status
            self.assertEqual(rules.turn_scope(warm, GOALS).active, "sg-a")
        # An ordinary turn is about the active subgoal, whatever it reports.
        plain = _turn("2026-09-22T09:00:00.000Z", "sg-a", "recall_a1", loStatusAfter=[{"loId": "predict_b1"}])
        self.assertEqual(rules.turn_scope(plain, GOALS).active, "sg-a")

    def test_a_warm_up_target_in_a_later_subgoal_is_still_a_direct_probe(self):
        # Back in Deel A, a review of Deel B: §1.5 takes any other subgoal of
        # the root, and the conductor checks the target before the order.
        t = _turn("2026-09-22T09:00:00.000Z", "sg-b", "predict_b1", isWarmUp=True, activeSubgoalId="sg-a",
                  difficulty="hard", calibrationBefore="hard")
        s = rules.replay([t], GOALS)[("sg-b", "predict_b1")]
        self.assertEqual((s.n_direct, s.ratchet), (1, "hard"))


class BadgeFieldsTest(unittest.TestCase):
    """#220 put two fields on the turn record for the badges: `keyDisputed`
    (the grader called the answer key wrong, #198) and `askedAt` (when the
    question went up). Neither is evidence: a record carrying them replays
    and counts exactly as one without."""

    def _log(self, **extra) -> list[dict]:
        return [
            _turn("2026-10-05T09:00:00.000Z", "sg-a", "recall_a1", **extra),
            _turn("2026-10-05T09:04:00.000Z", "sg-a", "recall_a1", overallQuality="wrong",
                  loSignals=[_sig("sg-a", "recall_a1", signal="negative")], **extra),
        ]

    def test_the_replay_is_the_same(self):
        plain = rules.replay(self._log(), GOALS)
        marked = rules.replay(self._log(keyDisputed=True, askedAt="2026-10-05T08:58:30.000Z"), GOALS)
        self.assertEqual(plain.keys(), marked.keys())
        for key in plain:
            self.assertEqual(plain[key], marked[key], key)

    def test_they_are_oefeningen_like_any_other(self):
        for turn in self._log(keyDisputed=True, askedAt="2026-10-05T08:58:30.000Z"):
            self.assertFalse(rules.is_audit(turn))


class NeutralSignalTest(unittest.TestCase):
    """#202: a neutral signal down the conductor's write path, at its edges."""

    def test_it_moves_the_clocks_and_not_the_belief(self):
        st = rules.replay(TURNS["u-jens"], GOALS)

        recall = st[("sg-a", "recall_a1")]
        self.assertEqual((recall.last_at, recall.last_direct_at), (NEUTRAL_AT, NEUTRAL_AT))
        before = rules.replay(TURNS["u-jens"][:4], GOALS)[("sg-a", "recall_a1")]
        a, b = rules._decay(before.alpha, before.beta, before.last_at, NEUTRAL_AT)
        self.assertEqual((recall.alpha, recall.beta), (a, b))  # decayed to its moment, nothing added
        self.assertEqual((recall.n_direct, recall.ratchet), (5, "medium"))
        self.assertEqual(recall.direct_signals[-1], rules.DirectAnswer(NEUTRAL_AT, "neutral", "moderate", "medium"))
        self.assertEqual((recall.n_direct_pos, recall.n_incidental_pos, recall.n_incidental_neg), (4, 0, 0))
        # A new LO starts at the prior: asked, with nothing to show for it.
        write = st[("sg-a", "write_a2")]
        self.assertEqual((write.alpha, write.beta, write.last_at, write.last_direct_at), (1.0, 1.0, NEUTRAL_AT, NEUTRAL_AT))
        self.assertEqual((write.n_direct, write.ratchet, write.demonstrated), (1, None, False))
        # From the side nobody asked it, and nothing was seen: no state (#204).
        self.assertNotIn(("sg-a", "fix_a3"), st)

    def test_a_neutral_from_the_side_writes_nothing(self):
        # #204: recall_a1, stamped on 08-10, is named neutral from Deel B on
        # 09-22. The app leaves its doc as it was — no decay persisted, no
        # clock — so it stays stale; the old arithmetic replays it the same.
        side = _turn("2026-09-22T09:00:00.000Z", "sg-b", "predict_b1", uid="u-jens",
                     loSignals=[_sig("sg-b", "predict_b1"), _sig("sg-a", "recall_a1", "moderate", "neutral")])
        before = rules.replay(TURNS["u-jens"][:4], GOALS)[("sg-a", "recall_a1")]
        for kwargs in ({}, {"asymmetric": False, "drop_incidental_negatives": False}):
            st = rules.replay([*TURNS["u-jens"][:4], side], GOALS, **kwargs)
            recall = st[("sg-a", "recall_a1")]
            self.assertEqual((recall.alpha, recall.beta, recall.last_at), (before.alpha, before.beta, before.last_at))
            self.assertEqual((recall.n_direct, recall.n_incidental_pos, recall.n_incidental_neg), (4, 0, 0))
            self.assertEqual(st[("sg-b", "predict_b1")].n_direct, 1)  # the target is replayed as ever
            los = [rules.MilestoneLo("sg-a", "recall_a1", True)]
            self.assertEqual(rules.reliability(los, st, [], None, NOW).stale_lo_count, 1)  # last written 08-10

    def test_a_neutral_from_the_side_leaves_the_review_flag(self):
        # #204: flagged from the side on 09-21, named neutral from the side on
        # 09-22: the flag and the clock stay as the negative left them.
        flag_at = dt.datetime(2026, 9, 21, 9, 0, tzinfo=dt.timezone.utc)
        side = [
            _turn(f"2026-09-2{d}T09:00:00.000Z", "sg-b", "predict_b1", uid="u-jens",
                  loSignals=[_sig("sg-b", "predict_b1"), _sig("sg-a", "recall_a1", "moderate", signal)])
            for d, signal in ((1, "negative"), (2, "neutral"))
        ]
        flagged = rules.replay([*TURNS["u-jens"][:4], side[0]], GOALS)[("sg-a", "recall_a1")]
        recall = rules.replay([*TURNS["u-jens"][:4], *side], GOALS)[("sg-a", "recall_a1")]
        self.assertEqual(recall.regressed_at, flag_at)
        self.assertEqual((recall.alpha, recall.beta, recall.last_at), (flagged.alpha, flagged.beta, flagged.last_at))

    def test_the_next_evidence_lands_as_if_it_were_not_there(self):
        # Decay composes: the belief a later answer lands on is the same
        # with or without the neutral write in between.
        later = _turn("2026-10-01T09:00:00.000Z", "sg-a", "recall_a1", uid="u-jens")
        with_neutral = rules.replay([*TURNS["u-jens"][:5], later], GOALS)[("sg-a", "recall_a1")]
        without = rules.replay([*TURNS["u-jens"][:4], later], GOALS)[("sg-a", "recall_a1")]
        self.assertAlmostEqual(with_neutral.alpha, without.alpha, places=12)
        self.assertAlmostEqual(with_neutral.beta, without.beta, places=12)

    def test_a_follow_up_or_a_forward_neutral_is_no_probe(self):
        follow = _turn("2026-09-21T09:00:00.000Z", "sg-a", "write_a2", uid="u-jens", isFollowUp=True,
                       loSignals=[_sig("sg-a", "write_a2", "weak", "neutral"), _sig("sg-b", "predict_b1", "weak", "neutral")])
        st = rules.replay([*TURNS["u-jens"][:5], follow], GOALS)

        write = st[("sg-a", "write_a2")]
        self.assertEqual(write.last_at, dt.datetime(2026, 9, 21, 9, 0, tzinfo=dt.timezone.utc))
        self.assertEqual((write.last_direct_at, write.n_direct), (NEUTRAL_AT, 1))  # §6.2: not a probe
        self.assertNotIn(("sg-b", "predict_b1"), st)  # a later subgoal: dropped, no doc

    def test_the_review_flag_clears_on_a_neutral_review(self):
        # recall_a1 is stamped; in Deel B the grader blames it twice from the
        # side, then names it neutral from the side: the oldest flag stands.
        # write_a2, never asked, is blamed too. A warm-up review answered
        # neutral is the direct measurement.
        side = [
            _turn(f"2026-09-2{d}T09:00:00.000Z", "sg-b", "predict_b1", uid="u-jens",
                  loSignals=[_sig("sg-b", "predict_b1"), _sig("sg-a", "recall_a1", "moderate", signal),
                             _sig("sg-a", "write_a2", "moderate", "negative")])
            for d, signal in ((1, "negative"), (2, "negative"), (3, "neutral"))
        ]
        flagged_at = dt.datetime(2026, 9, 21, 9, 0, tzinfo=dt.timezone.utc)
        st = rules.replay([*TURNS["u-jens"][:4], *side], GOALS)
        self.assertEqual(st[("sg-a", "recall_a1")].regressed_at, flagged_at)
        self.assertNotIn(("sg-a", "write_a2"), st)  # never demonstrated: no flag, and no doc

        review = _turn("2026-09-24T09:00:00.000Z", "sg-a", "recall_a1", uid="u-jens", isWarmUp=True,
                       activeSubgoalId="sg-b", overallQuality="partial",
                       loSignals=[_sig("sg-a", "recall_a1", "weak", "neutral")])
        recall = rules.replay([*TURNS["u-jens"][:4], *side, review], GOALS)[("sg-a", "recall_a1")]
        self.assertIsNone(recall.regressed_at)
        self.assertEqual(recall.last_direct_at, dt.datetime(2026, 9, 24, 9, 0, tzinfo=dt.timezone.utc))


class ReliabilityTest(unittest.TestCase):
    """The window and the threshold at their edges, as the app draws them."""

    LOS = [rules.MilestoneLo("sg", "lo_fresh", True), rules.MilestoneLo("sg", "lo_old", True)]
    START = dt.datetime(2026, 9, 1, tzinfo=dt.timezone.utc)

    def state(self, age: dt.timedelta) -> dict:
        return {
            ("sg", "lo_fresh"): rules.LoState(last_at=NOW - dt.timedelta(days=30)),
            ("sg", "lo_old"): rules.LoState(last_at=NOW - age),
        }

    def test_stale_is_strictly_more_than_thirty_days(self):
        exactly = rules.reliability(self.LOS, self.state(dt.timedelta(days=30)), [], self.START, NOW)
        past = rules.reliability(self.LOS, self.state(dt.timedelta(days=30, seconds=1)), [], self.START, NOW)
        self.assertEqual(exactly.stale_lo_count, 0)
        self.assertEqual(past.stale_lo_count, 1)

    def test_never_probed_is_stale(self):
        r = rules.reliability(self.LOS, {("sg", "lo_fresh"): rules.LoState(last_at=NOW)}, [], self.START, NOW)
        self.assertEqual(r.stale_lo_count, 1)

    def test_the_tally_counts_graded_oefeningen_inside_the_window(self):
        turns = [
            {"turnAt": "2026-08-31T23:59:59Z", "questionType": "mcQuestion", "provenance": "supervised"},
            {"turnAt": "2026-09-01T00:00:00Z", "questionType": "mcQuestion", "provenance": "supervised"},
            {"turnAt": "2026-09-10T00:00:00Z", "questionType": "writeCodeQuestion"},
            {"turnAt": "2026-09-11T00:00:00Z", "questionType": "", "provenance": "supervised"},
            {"turnAt": "2026-09-11T00:00:00Z", "provenance": "home"},
            {"turnAt": "2026-09-24T12:00:00Z", "questionType": "mcQuestion", "provenance": "home"},
            {"turnAt": "2026-09-24T12:00:01Z", "questionType": "mcQuestion", "provenance": "home"},
        ]
        r = rules.reliability([], {}, turns, self.START, NOW)
        self.assertEqual((r.supervised_turns, r.home_turns), (1, 2))

        everything = rules.reliability([], {}, turns, None, NOW)
        self.assertEqual((everything.supervised_turns, everything.home_turns), (2, 2))


class LostOefeningenDraftTest(_CommandTest):
    """#225: the direct questions whose grade left no signal on their own
    LO, per student in the concept — they counted for nothing there."""

    def setUp(self):
        super().setUp()
        md_path, json_path, _ = self.draft(KLAS_LOST)
        self.md = md_path.read_text(encoding="utf-8")
        self.sidecar = json.loads(json_path.read_text(encoding="utf-8"))
        self.nora = self.section(self.md, "Nora Verloren")

    def test_the_concept_lists_them_per_lo(self):
        self.assertIn(
            "**Oefeningen die niet telden voor hun eigen leerdoel:** 5, waarvan 4 juist (3 over deze mijlpaal).",
            self.nora,
        )
        self.assertIn(
            "- Je kan B1 voorspellen. `predict_b1` (Deel B) ×3, 2 juist (09-22) — mijlpaal\n"
            "- Je kan C1 vergelijken. `cmp_c1` (Deel C) ×2, 2 juist (09-23)\n",
            self.nora,
        )

    def test_the_overview_flags_them(self):
        row = next(line for line in self.md.splitlines() if line.startswith("| Nora Verloren |"))
        self.assertIn("5 oefeningen telden niet voor hun leerdoel", row)

    def test_a_student_without_them_gets_no_line(self):
        md_path, _, _ = self.draft(KLAS_OFF)
        md = md_path.read_text(encoding="utf-8")
        self.assertNotIn("telden niet", md)

    def test_the_sidecar_and_the_number_do_not_change(self):
        # Diagnostics only: nothing of it goes on the proposal.
        nora = self.student(self.sidecar, "u-nora")
        self.assertNotIn("lost", nora)
        self.assertNotIn("lostOefeningen", nora["computed"])
        self.assertEqual(self.sidecar["rulesVersion"], rules.RULES_VERSION)


class LostOefeningenTest(unittest.TestCase):
    """Which turns `diagnostics.lost_oefeningen` counts (#225)."""

    def lost(self, *turns: dict) -> dict:
        return dx.lost_oefeningen(list(turns), GOALS, {"sg-a", "sg-b"})

    def test_a_first_direct_question_without_a_signal_on_its_lo(self):
        r = self.lost(_turn("2026-09-22T09:00:00.000Z", "sg-b", "predict_b1", loSignals=[_sig("sg-a", "recall_a1")]))
        self.assertEqual((r["total"], r["correct"], r["in_milestone"]), (1, 1, 1))

    def test_its_lo_under_another_subgoal_is_no_signal_on_it(self):
        r = self.lost(_turn("2026-09-22T09:00:00.000Z", "sg-c", "cmp_c1", loSignals=[_sig("sg-b", "cmp_c1")]))
        self.assertEqual((r["total"], r["in_milestone"]), (1, 0))
        self.assertEqual(r["per"][0]["subgoal_title"], "Deel C")

    def test_not_counted(self):
        at = "2026-09-22T09:00:00.000Z"
        r = self.lost(
            # A signal on its own LO, also the weak fallback one.
            _turn(at, "sg-b", "predict_b1"),
            _turn(at, "sg-b", "predict_b1", hadFallback=True, loSignals=[_sig("sg-b", "predict_b1", "weak")]),
            # A neutral is a signal too.
            _turn(at, "sg-b", "predict_b1", loSignals=[_sig("sg-b", "predict_b1", signal="neutral")]),
            # Not a first direct question: a follow-up, a warm-up, a recheck.
            _turn(at, "sg-b", "predict_b1", isFollowUp=True, chainDepth=1, loSignals=[]),
            _turn(at, "sg-a", "recall_a1", isWarmUp=True, activeSubgoalId="sg-b", loSignals=[]),
            _turn(at, "sg-a", "fix_a3", isRecheck=True, activeSubgoalId="sg-b", loSignals=[]),
            # No question at all: an audit record; and a turn without a target.
            _audit(at, "sg-b", "u-anna"),
            _turn(at, "sg-b", "predict_b1", targetLOIds=[], loSignals=[]),
        )
        self.assertEqual(r, {"total": 0, "correct": 0, "in_milestone": 0, "per": []})



# ---- trace (#228) -------------------------------------------------------------

# Wout's Friday 2 October, Belgian time (CEST, UTC+2): an oefening at 00:30
# that the app wrote before it kept content; a multiple-choice pick with a
# side remark outside the goal; a code question on which every signal
# dropped and the fallback stood in, after two hints; its follow-up; and the
# content of a turn whose record is gone. Not on the day: 00:30 on Saturday,
# and an audit record is no oefening.
KLAS_SPOOR = "6SPOOR"
ACCOUNTS += [
    {"uid": "u-wout", "firstName": "Wout", "lastName": "Spoor", "className": KLAS_SPOOR,
     "updatedAt": "2026-10-02T10:00:00Z"},
]
_W = {"uid": "u-wout"}
TURNS["u-wout"] = [
    _turn("2026-10-01T22:30:00.000Z", "sg-b", "predict_b1", **_W),
    _turn("2026-10-02T07:15:00.000Z", "sg-a", "recall_a1", **_W, overallQuality="wrong",
          loSignals=[_sig("sg-a", "recall_a1", "moderate", "negative")]),
    _turn("2026-10-02T07:20:00.000Z", "sg-a", "write_a2", **_W, questionType="completeCodeQuestion",
          difficulty="hard", overallQuality="partial", hadFallback=True,
          loSignals=[_sig("sg-a", "write_a2", "weak", "neutral")]),
    _turn("2026-10-02T07:25:00.000Z", "sg-a", "write_a2", **_W, questionType="completeCodeQuestion",
          isFollowUp=True, chainDepth=1, overallQuality="correct", selfChosen=True,
          loSignals=[_sig("sg-a", "write_a2", "weak"), _sig("sg-b", "predict_b1", "weak", "negative")]),
    _audit("2026-10-02T08:30:00.000Z", "sg-a", "u-wout"),
    _turn("2026-10-02T22:30:00.000Z", "sg-a", "recall_a1", **_W),
]


def _content(turn_at: str, subgoal: str, **fields) -> dict:
    doc = {
        "id": f"t-{turn_at}",
        "uid": "u-wout",
        "type": "turn_content",
        "turnAt": turn_at,
        "subgoalId": subgoal,
        "questionType": "mcQuestion",
        "isFollowUp": False,
        "question": None,
        "answer": None,
        "feedback": "",
        "rawSignals": [],
        "droppedSignals": [],
        "context": {"activeRootId": "g-root", "activeSubgoalId": subgoal, "selectedRootId": "g-root",
                    "selectedChildId": subgoal, "preferredRootId": None, "preferredChildId": None,
                    "sessionStart": "startup"},
        "hintCount": 0,
        "keepUntil": "2027-06-30T22:00:00.000Z",
        "ttl": 23_000_000,
    }
    doc.update(fields)
    return doc


CONTENTS["u-wout"] = [
    _content(
        "2026-10-02T07:15:00.000Z", "sg-a",
        question={"text": "Wat drukt print(1 + 1) af?", "code": "print(1 + 1)",
                  "options": ["11", "2", "Error"], "correctOption": "2", "questionId": "sg-a_abc123"},
        answer={"picked": "11"},
        feedback="Nee: 1 + 1 is een som, geen tekst.",
        rawSignals=[_sig("sg-a", "recall_a1", "moderate", "negative"), _sig("sg-z", "lo-x", "weak")],
        droppedSignals=[{**_sig("sg-z", "lo-x", "weak"), "reason": "outOfScope"}],
        context={"activeRootId": "g-root", "activeSubgoalId": "sg-a", "selectedRootId": "g-root",
                 "selectedChildId": "sg-a", "preferredRootId": "g-root", "preferredChildId": None,
                 "sessionStart": "continueLearningPath"},
    ),
    _content(
        "2026-10-02T07:20:00.000Z", "sg-a", questionType="completeCodeQuestion",
        question={"text": "Vul de som in.", "code": "a = 1\nprint(a ___ 1)"},
        answer={"code": "a = 1\nprint(a + 1)"},
        feedback="Bijna.\nKijk naar de haakjes.",
        rawSignals=[_sig("sg-q", "lo-q")],
        droppedSignals=[{**_sig("sg-q", "lo-q"), "reason": "targetOutOfScope"}],
        hintCount=2,
    ),
    _content(
        "2026-10-02T07:25:00.000Z", "sg-a", questionType="completeCodeQuestion", isFollowUp=True,
        question={"text": "Waarom werkt het nu?"},
        answer={"text": "Omdat + optelt."},
        feedback="Juist.",
        rawSignals=[_sig("sg-a", "write_a2", "weak"), _sig("sg-b", "predict_b1", "weak", "negative")],
        droppedSignals=[{**_sig("sg-b", "predict_b1", "weak", "negative"), "reason": "laterSubgoal"}],
    ),
    _content("2026-10-02T08:00:00.000Z", "sg-b", id="t-gone", answer={"picked": "B"}, feedback="Ja.",
             question={"text": "Welke?", "options": ["A", "B"]}),
    # Saturday 3 October, 00:30 Belgian time: not on the day.
    _content("2026-10-02T22:30:00.000Z", "sg-a", feedback="Later."),
]


class TraceTest(_CommandTest):
    """#228: `trace` prints one student's oefeningen of one day as they
    happened — from `turn_history` and `turn_content` — and writes nothing."""

    def trace(self, *extra: str) -> str:
        return self.run_cli("trace", "--leerling", "wout", "--dag", "2026-10-02", *extra)

    def block(self, stdout: str, time: str) -> str:
        """The lines of the oefening at [time], up to the next one."""
        lines = stdout.splitlines()
        start = next(i for i, line in enumerate(lines) if line.startswith(f"{time}  "))
        end = next((i for i in range(start + 1, len(lines)) if lines[i] == ""), len(lines))
        return "\n".join(lines[start:end])

    def test_every_oefening_of_the_belgian_day_in_order(self):
        out = self.trace()
        self.assertTrue(out.startswith("Wout Spoor · vrijdag 2026-10-02 · 5 oefeningen\nzonder bewaarde inhoud: 1\n"))
        times = [line[:5] for line in out.splitlines() if line[:2].isdigit() and line[5:7] == "  "]
        # 00:30 on Friday is 22:30 UTC on Thursday; 00:30 on Saturday is not
        # the day, and the audit record at 10:30 is no oefening.
        self.assertEqual(times, ["00:30", "09:15", "09:20", "09:25", "10:00"])
        self.assertEqual(self.cosmos.upserts, [])
        # The content of the Belgian day, read from the UTC days around it.
        self.assertEqual(self.cosmos.content_reads, [("u-wout", "2026-10-01", "2026-10-04")])

    def test_a_pick_with_a_side_remark_outside_the_goal(self):
        self.assertEqual(
            self.block(self.trace(), "09:15"),
            "09:15  Deel A · Je kan A1 benoemen. `recall_a1` · meerkeuze · gewoon · fout\n"
            "  vraag     Wat drukt print(1 + 1) af?\n"
            "            | print(1 + 1)\n"
            "            opties: 11 · 2 · Error — sleutel: 2\n"
            "  antwoord  gekozen: 11\n"
            "  feedback  Nee: 1 + 1 is een som, geen tekst.\n"
            "  signalen  telt        sg-a/recall_a1 negatief, matig\n"
            "            weggegooid  sg-z/lo-x positief, zwak — buiten de scope\n"
            "  context   hoofddoel g-root, subdoel sg-a · begon met: Verder in Leerpad · hints: 0\n"
            "            voorkeur: preferredRootId g-root",
        )

    def test_a_code_question_whose_signals_all_dropped(self):
        self.assertEqual(
            self.block(self.trace(), "09:20"),
            "09:20  Deel A · Je kan A2 schrijven. `write_a2` · code aanvullen · moeilijk · deels juist\n"
            "  vraag     Vul de som in.\n"
            "            | a = 1\n"
            "            | print(a ___ 1)\n"
            "  antwoord  code:\n"
            "            | a = 1\n"
            "            | print(a + 1)\n"
            "  feedback  Bijna.\n"
            "            Kijk naar de haakjes.\n"
            "  signalen  weggegooid  sg-q/lo-q positief, sterk — gevraagd leerdoel buiten de scope\n"
            "            terugval (alle signalen weggegooid) sg-a/write_a2 neutraal, zwak\n"
            "  context   hoofddoel g-root, subdoel sg-a · begon met: opstart · hints: 2",
        )

    def test_a_follow_up_with_a_forward_reference(self):
        block = self.block(self.trace(), "09:25")
        # #280: on a subgoal the student picked back up in the Leerpad.
        self.assertIn("· code aanvullen · gewoon · juist · vervolgvraag · zelf gekozen\n", block)
        self.assertIn("  vraag     Waarom werkt het nu?\n  antwoord  Omdat + optelt.\n", block)
        self.assertIn(
            "  signalen  telt        sg-a/write_a2 positief, zwak\n"
            "            weggegooid  sg-b/predict_b1 negatief, zwak — later subdoel\n",
            block,
        )

    def test_without_content_or_without_a_record(self):
        out = self.trace()
        self.assertEqual(
            self.block(out, "00:30"),
            "00:30  Deel B · Je kan B1 voorspellen. `predict_b1` · meerkeuze · gewoon · juist\n"
            "  (geen inhoud bewaard: van vóór #228, of de schrijving mislukte)\n"
            "  signalen  aanvaard    sg-b/predict_b1 positief, sterk",
        )
        gone = self.block(out, "10:00")
        self.assertIn("10:00  Deel B · ? · meerkeuze\n  (geen turn_history-record: gewist bij een reset?)\n", gone)
        self.assertIn("  antwoord  gekozen: B\n", gone)

    def test_one_subgoal(self):
        out = self.trace("--subdoel", "sg-b")
        self.assertTrue(out.startswith("Wout Spoor · vrijdag 2026-10-02 · subdoel Deel B `sg-b` · 2 oefeningen\n"))
        times = [line[:5] for line in out.splitlines() if line[:2].isdigit() and line[5:7] == "  "]
        self.assertEqual(times, ["00:30", "10:00"])

    def test_the_student_is_found_in_every_class_or_in_one(self):
        self.assertIn("Wout Spoor", self.trace("--klas", KLAS_SPOOR))
        with self.assertRaises(SystemExit) as stop:
            self.trace("--klas", KLAS)
        self.assertIn("--leerling 'wout' matcht 0 leerlingen in 6TEST", str(stop.exception.code))
        with self.assertRaises(SystemExit) as stop:
            self.run_cli("trace", "--leerling", "niemand", "--dag", "2026-10-02")
        self.assertIn("--leerling 'niemand' matcht 0 leerlingen in de database", str(stop.exception.code))

    def test_a_day_that_is_no_date_stops(self):
        with self.assertRaises(SystemExit) as stop:
            self.run_cli("trace", "--leerling", "wout", "--dag", "2-10")
        self.assertIn("--dag '2-10' is geen datum", str(stop.exception.code))

    def test_a_day_without_oefeningen(self):
        out = self.run_cli("trace", "--leerling", "wout", "--dag", "2026-09-30")
        self.assertEqual(out, "Wout Spoor · woensdag 2026-09-30 · 0 oefeningen\n")


# #359: Wout's Monday 5 October: a write_code exercise with a data file, and
# the file his runs left behind that went to the grader with the code.
TURNS["u-wout"] += [
    _turn("2026-10-05T07:00:00.000Z", "sg-a", "write_a2", **_W, questionType="writeCodeQuestion"),
]
CONTENTS["u-wout"] += [
    _content(
        "2026-10-05T07:00:00.000Z", "sg-a", questionType="writeCodeQuestion",
        question={"text": "Druk het gemiddelde af.",
                  "files": [{"name": "punten.csv", "content": "naam,punt\nAn,14\nBert,11\n"},
                            {"name": "leeg.txt", "content": ""}]},
        answer={"code": 'print(open("punten.csv").read())',
                "writtenFiles": [{"name": "resultaat.txt", "content": "gemiddelde 12.5"}]},
        feedback="Juist.",
    ),
]


class TraceFilesTest(_CommandTest):
    """#359: `trace` shows a code question's data files under the question,
    and the files the runs left behind under the code handed in; a doc
    without them (every one from before #359) shows as before."""

    def test_the_data_files_and_the_files_left_behind(self):
        out = self.run_cli("trace", "--leerling", "wout", "--dag", "2026-10-05")
        self.assertIn(
            "  vraag     Druk het gemiddelde af.\n"
            "            bestand punten.csv:\n"
            "            | naam,punt\n"
            "            | An,14\n"
            "            | Bert,11\n"
            "            bestand leeg.txt: (leeg)\n"
            "  antwoord  code:\n"
            '            | print(open("punten.csv").read())\n'
            "            weggeschreven resultaat.txt:\n"
            "            | gemiddelde 12.5\n"
            "  feedback  Juist.\n",
            out,
        )
        self.assertEqual(self.cosmos.upserts, [])


# #334: a class of three made-up students whose records say how many
# pastes from outside the app were blocked. Zara, on Friday 9 October
# (CEST): three oefeningen from a build that counts — two blocked pastes of
# 340 characters together, none, one of a single character — and one from
# an older build without the fields. Pim has the same oefeningen without any
# of the fields, so his number is hers. Ruth's records all say none.
KLAS_PLAK = "6PLAK"
ACCOUNTS += [
    {"uid": "u-zara", "firstName": "Zara", "lastName": "Plak", "className": KLAS_PLAK,
     "updatedAt": "2026-10-09T10:00:00Z", "calibration": {"difficulty": "medium"}},
    {"uid": "u-pim", "firstName": "Pim", "lastName": "Typ", "className": KLAS_PLAK,
     "updatedAt": "2026-10-09T10:00:00Z", "calibration": {"difficulty": "medium"}},
    {"uid": "u-ruth", "firstName": "Ruth", "lastName": "Toets", "className": KLAS_PLAK,
     "updatedAt": "2026-10-09T10:00:00Z", "calibration": {"difficulty": "medium"}},
]


def _paste_log(uid: str, pastes: list[tuple[int, int] | None]) -> list[dict]:
    log = []
    for minute, blocked in zip(("00", "05", "10", "15"), pastes):
        fields = {} if blocked is None else {"blockedPastes": blocked[0], "blockedPasteChars": blocked[1]}
        log.append(_turn(f"2026-10-09T07:{minute}:00.000Z", "sg-a", "recall_a1", uid=uid, **fields))
    return log


TURNS["u-zara"] = _paste_log("u-zara", [(2, 340), (0, 0), (1, 1), None])
TURNS["u-pim"] = _paste_log("u-pim", [None] * 4)
TURNS["u-ruth"] = _paste_log("u-ruth", [(0, 0)] * 4)


class BlockedPastesTest(unittest.TestCase):
    """#334: a record says how many pastes from outside the app were
    blocked only with both fields as numbers; without them it is unknown."""

    def test_one_record(self):
        self.assertEqual(dx.blocked_paste({"blockedPastes": 2, "blockedPasteChars": 340}), (2, 340))
        self.assertEqual(dx.blocked_paste({"blockedPastes": 0, "blockedPasteChars": 0}), (0, 0))
        self.assertIsNone(dx.blocked_paste({}))
        self.assertIsNone(dx.blocked_paste(None))
        self.assertIsNone(dx.blocked_paste({"blockedPastes": 2}))
        self.assertIsNone(dx.blocked_paste({"blockedPastes": True, "blockedPasteChars": 4}))
        self.assertIsNone(dx.blocked_paste({"blockedPastes": "2", "blockedPasteChars": 4}))

    def test_over_the_oefeningen(self):
        self.assertEqual(
            dx.blocked_pastes(TURNS["u-zara"]),
            {"oefeningen": 4, "known": 3, "with": 2, "attempts": 3, "chars": 341},
        )
        self.assertEqual(
            dx.blocked_pastes(TURNS["u-pim"]),
            {"oefeningen": 4, "known": 0, "with": 0, "attempts": 0, "chars": 0},
        )


class BlockedPastesTraceTest(_CommandTest):
    """#334: `trace` says per oefening how many pastes from outside the app
    were blocked, and how many characters they held; nothing where none
    were, or where the record does not say."""

    def block(self, stdout: str, time: str) -> str:
        lines = stdout.splitlines()
        start = next(i for i, line in enumerate(lines) if line.startswith(f"{time}  "))
        end = next((i for i in range(start + 1, len(lines)) if lines[i] == ""), len(lines))
        return "\n".join(lines[start:end])

    def test_the_oefeningen_with_blocked_pastes_say_so(self):
        out = self.run_cli("trace", "--leerling", "zara", "--dag", "2026-10-09")
        self.assertTrue(out.startswith("Zara Plak · vrijdag 2026-10-09 · 4 oefeningen\n"))
        self.assertEqual(
            self.block(out, "09:00").splitlines()[-1],
            "  plakken   geblokkeerd: 2 keer, 340 tekens",
        )
        self.assertEqual(
            self.block(out, "09:10").splitlines()[-1],
            "  plakken   geblokkeerd: 1 keer, 1 teken",
        )
        # None blocked, or not known: no line.
        self.assertNotIn("plakken", self.block(out, "09:05"))
        self.assertNotIn("plakken", self.block(out, "09:15"))
        self.assertEqual(self.cosmos.upserts, [])


class BlockedPastesDraftTest(_CommandTest):
    """#334: the concept counts per student the oefeningen with a blocked
    paste from outside the app — diagnostics: the number does not change —
    and keeps the oefeningen whose record does not say apart."""

    def setUp(self):
        super().setUp()
        md_path, json_path, _ = self.draft(KLAS_PLAK)
        self.md = md_path.read_text(encoding="utf-8")
        self.sidecar = json.loads(json_path.read_text(encoding="utf-8"))

    def row(self, name: str) -> str:
        return next(line for line in self.md.splitlines() if line.startswith(f"| {name} |"))

    def test_the_overview_flags_them(self):
        self.assertIn("plakken geblokkeerd bij 2 oefeningen", self.row("Zara Plak"))
        self.assertNotIn("plakken", self.row("Pim Typ"))
        self.assertNotIn("plakken", self.row("Ruth Toets"))

    def test_the_diagnostics_count_them_and_keep_the_unknown_apart(self):
        self.assertIn(
            "**Plakken van buiten de app geblokkeerd:** bij 2 van de 3 oefeningen met gegevens"
            " (3 keer, 341 tekens); 1 oefening zonder gegevens (een oudere build, of het"
            " blokkeren stond uit).",
            self.section(self.md, "Zara Plak"),
        )
        self.assertIn(
            "**Plakken van buiten de app geblokkeerd:** bij geen van de 4 oefeningen met gegevens.",
            self.section(self.md, "Ruth Toets"),
        )
        # No record says: no line, never "none".
        self.assertNotIn("Plakken", self.section(self.md, "Pim Typ"))

    def test_the_number_and_the_sidecar_do_not_change(self):
        zara = self.student(self.sidecar, "u-zara")
        pim = self.student(self.sidecar, "u-pim")
        self.assertEqual(zara["computed"], pim["computed"])
        self.assertNotIn("paste", json.dumps(zara).lower())
        self.assertEqual(self.sidecar["rulesVersion"], rules.RULES_VERSION)


class TraceSignalsTest(unittest.TestCase):
    """What `diagnostics.trace_signals` makes of a turn's signals (#228)."""

    def test_a_pick_graded_by_its_key(self):
        # The grader's own signal was not used: the key decided, and its
        # signal on the asked LO is what was checked.
        turn = _turn("2026-10-02T07:15:00.000Z", "sg-a", "recall_a1", gradedByKey=True,
                     loSignals=[_sig("sg-a", "recall_a1", "moderate", "negative")])
        content = _content("2026-10-02T07:15:00.000Z", "sg-a", rawSignals=[_sig("sg-a", "recall_a1", "weak")])
        self.assertEqual(
            [(s["status"], s["strength"]) for s in dx.trace_signals(turn, content)],
            [("sleutel", "weak"), ("telt", "moderate")],
        )

    def test_a_signal_twice_drops_once_per_drop(self):
        twice = [_sig("sg-z", "lo-x", "weak"), _sig("sg-z", "lo-x", "weak")]
        content = _content("2026-10-02T07:15:00.000Z", "sg-a", rawSignals=twice,
                           droppedSignals=[{**twice[0], "reason": "outOfScope"}])
        self.assertEqual([s["status"] for s in dx.trace_signals(None, content)], ["weggegooid", "telt"])


# #242: a class of two made-up students for `replay-beliefs`. Rik ran a
# build from before #108 until 09-15: it wrote no stamp and no highest level,
# and computed the old way. recall_a1: four right on 09-10, the replay stamps
# the second; on 09-22, on 2.8.0, one more right, and the new build stamped
# the doc then. write_a2: one weak right at `easy`, no stamp either way.
# predict_b1: wrong and then three right at `hard` on 09-15 — the old build
# weighed the wrong one ×1.4, so μ 0.71 and no stamp; the replay weighs it
# ×0.6 and stamps the last. One of those turns names fix_a3 neutral from the
# side, which that build wrote at the prior and the replay does not reach.
# Sara is on the current build throughout: her doc is the replay, stamped
# by the app a second after the oefening's `turnAt`.
KLAS_REPLAY = "6HERSPEEL"
ACCOUNTS += [
    {"uid": "u-rik", "firstName": "Rik", "lastName": "Herspeel", "className": KLAS_REPLAY,
     "updatedAt": "2026-09-22T10:00:00Z", "calibration": {"difficulty": "hard"}},
    {"uid": "u-sara", "firstName": "Sara", "lastName": "Gelijk", "className": KLAS_REPLAY,
     "updatedAt": "2026-09-22T10:00:00Z", "calibration": {"difficulty": "medium"}},
]
_NEW_BUILD = {"clientVersion": "2.8.0+25"}
TURNS["u-rik"] = [
    *[_turn(f"2026-09-10T09:0{i}:00.000Z", "sg-a", "recall_a1", uid="u-rik") for i in range(4)],
    _turn("2026-09-12T09:00:00.000Z", "sg-a", "write_a2", uid="u-rik", difficulty="easy",
          loSignals=[_sig("sg-a", "write_a2", "weak")]),
    _turn("2026-09-15T09:00:00.000Z", "sg-b", "predict_b1", uid="u-rik", overallQuality="wrong", **_HARD,
          loSignals=[_sig("sg-b", "predict_b1", signal="negative"), _sig("sg-a", "fix_a3", "weak", "neutral")]),
    *[_turn(f"2026-09-15T09:{m}:00.000Z", "sg-b", "predict_b1", uid="u-rik", **_HARD) for m in ("05", "10", "15")],
    _turn("2026-09-22T09:00:00.000Z", "sg-a", "recall_a1", uid="u-rik", **_NEW_BUILD),
]
TURNS["u-sara"] = [
    _turn(f"2026-09-10T09:0{i}:00.000Z", "sg-a", "recall_a1", uid="u-sara", **_NEW_BUILD) for i in range(4)
]


def _belief_doc(uid: str, key: tuple[str, str], alpha: float, beta: float, **fields) -> dict:
    sg, lo = key
    return {
        "id": f"{uid}_{sg}_{lo}", "type": "lo_belief", "uid": uid, "subgoalId": sg, "loId": lo,
        "alpha": alpha, "beta": beta, "recentNegativesAtCalibrated": 0, "_etag": f'"etag-{uid}-{lo}"', **fields,
    }


def _replay_stored() -> dict[str, dict[tuple[str, str], dict]]:
    now = rules.replay(TURNS["u-rik"], GOALS)
    old = rules.replay(TURNS["u-rik"][:-1], GOALS, asymmetric=False, drop_incidental_negatives=False)
    sara = rules.replay(TURNS["u-sara"], GOALS)
    recall, write, predict, fix = (
        ("sg-a", "recall_a1"), ("sg-a", "write_a2"), ("sg-b", "predict_b1"), ("sg-a", "fix_a3")
    )
    return {
        "u-rik": {
            # The new build went on from the old doc: right answers at
            # `medium` weigh the same both ways. It stamped on its own write.
            recall: _belief_doc("u-rik", recall, now[recall].alpha, now[recall].beta,
                                lastUpdatedAt="2026-09-22T09:00:01.250Z", lastProbedAt="2026-09-22T09:00:01.250Z",
                                firstMasteredAt="2026-09-22T09:00:01.250Z", highestPositiveDifficulty="medium"),
            write: _belief_doc("u-rik", write, now[write].alpha, now[write].beta,
                               lastUpdatedAt="2026-09-12T09:00:01.000Z", lastQuestionType="mcQuestion"),
            predict: _belief_doc("u-rik", predict, old[predict].alpha, old[predict].beta,
                                 lastUpdatedAt="2026-09-15T09:15:01.000Z",
                                 lastPositiveAtCalibratedAt="2026-09-15T09:15:01.000Z"),
            fix: _belief_doc("u-rik", fix, 1.0, 1.0, lastUpdatedAt="2026-09-15T09:00:01.000Z"),
        },
        "u-sara": {
            # The app's numbers, a few millionths apart, and its stamp a
            # second after the replay's: the same oefening. The counts of
            # 1.1 as a release that filled them left them (#281).
            recall: _belief_doc("u-sara", recall, sara[recall].alpha + 3e-6, sara[recall].beta,
                                lastUpdatedAt="2026-09-10T09:03:01.200Z", lastProbedAt="2026-09-10T09:03:01.200Z",
                                firstMasteredAt="2026-09-10T09:01:01.200Z", highestPositiveDifficulty="medium",
                                ownQuestions=sara[recall].own_questions, ownQuestionsRight=sara[recall].own_right,
                                ownQuestionsRightNonMcq=sara[recall].own_right_open),
        },
    }


REPLAY_STORED = _replay_stored()


# #281: a class of one made-up student on a build from before formula 1.1
# (2.12.0), with no multiple choice, for `--regels 1.1`. Wim's docs are what
# that build wrote: the replay per build, a second after each `turnAt`, and
# no counts. predict_b1: wrong then three right, four times over on 09-16 —
# without forgetting μ hovers around 0.7 on the cap and never stamps; with
# it the last answers count. write_a2: six wrong on 09-14, μ far under 0.6.
# recall_a1: one right at `hard`, then a question on fix_a3 whose grader
# names recall_a1 too — that build stamped on it, on one right own question.
# That question came from a build before #276 (2.11.0), and its grader also
# named write_a2 right: that build raised write_a2's highest level to
# `hard`, which 1.1 would not have (only the target moves it).
KLAS_REGELS = "6REGELS"
ACCOUNTS += [
    {"uid": "u-wim", "firstName": "Wim", "lastName": "Regel", "className": KLAS_REGELS,
     "updatedAt": "2026-09-16T10:00:00Z", "calibration": {"difficulty": "hard"}},
]
_BUILD_12 = {"clientVersion": "2.12.0+29", "questionType": "completeCodeQuestion"}


def _wim_answer(at: str, subgoal: str, lo: str, right: bool, **extra) -> dict:
    signals = [_sig(subgoal, lo, signal="positive" if right else "negative")]
    return _turn(at, subgoal, lo, uid="u-wim", overallQuality="correct" if right else "wrong",
                 **{"loSignals": signals, **_BUILD_12, **extra})


TURNS["u-wim"] = [
    *[_wim_answer(f"2026-09-14T09:0{m}:00.000Z", "sg-a", "write_a2", False) for m in range(6)],
    _wim_answer("2026-09-14T10:00:00.000Z", "sg-a", "recall_a1", True, **_HARD),
    _wim_answer("2026-09-14T10:01:00.000Z", "sg-a", "fix_a3", True, **_HARD, clientVersion="2.11.0+28",
                loSignals=[_sig("sg-a", "fix_a3"), _sig("sg-a", "recall_a1"), _sig("sg-a", "write_a2")]),
    *[_wim_answer(f"2026-09-16T09:{m:02d}:00.000Z", "sg-b", "predict_b1", c == "J")
      for m, c in enumerate("FJJJ" * 4 + "J")],
]


def _as_the_app_wrote(uid: str, key: tuple[str, str], s: rules.LoState) -> dict:
    """The doc a build wrote for [s], a second after the oefening."""
    at = lambda t: evaluate._app_iso(t + dt.timedelta(seconds=1))  # noqa: E731
    fields = {"lastUpdatedAt": at(s.last_at), "lastQuestionType": "completeCodeQuestion"}
    for name, value in (("lastProbedAt", s.last_direct_at), ("lastPositiveAtCalibratedAt", s.positive_at_calibrated_at),
                        ("firstMasteredAt", s.first_mastered_at)):
        if value is not None:
            fields[name] = at(value)
    if s.ratchet:
        fields["highestPositiveDifficulty"] = s.ratchet
    return _belief_doc(uid, key, s.alpha, s.beta, **fields)


WIM_STORED = {key: _as_the_app_wrote("u-wim", key, s) for key, s in rules.replay(TURNS["u-wim"], GOALS).items()}


class ReplayedBeliefTest(unittest.TestCase):
    """The merge `replay-beliefs` writes (#242): the stamp is the earliest,
    and never cleared; the level the highest; the counts of 1.1 the larger
    (#281); only `BELIEF_FIELDS` change."""

    AT = dt.datetime(2026, 9, 15, 9, 15, tzinfo=dt.timezone.utc)
    OEFENINGEN = [AT - dt.timedelta(minutes=5), AT, AT + dt.timedelta(minutes=5), AT + dt.timedelta(days=7)]
    # The counts of formula 1.1 (#279): one right own question, so the doc
    # does not read as mastered without its stamp (condition 4).
    COUNTS = {"ownQuestions": 2, "ownQuestionsRight": 1, "ownQuestionsRightNonMcq": 1}

    def stored(self, **fields) -> dict:
        base = {"lastUpdatedAt": "2026-09-22T09:00:01.000Z", "lastProbedAt": "2026-09-22T09:00:01.000Z",
                "regressedAt": "2026-09-20T09:00:00.000Z", "lastPositiveAtCalibratedAt": "2026-09-15T09:15:01.000Z"}
        return _belief_doc("u-x", ("sg-b", "predict_b1"), 9.4, 2.2, **{**base, **self.COUNTS, **fields})

    def before_11(self, **fields) -> dict:
        """[stored] as a build from before formula 1.1 wrote it: no counts."""
        return {k: v for k, v in self.stored(**fields).items() if k not in self.COUNTS}

    def merged(self, stored: dict, stamp=None, level=None, alpha=9.4, beta=2.2) -> dict:
        state = rules.LoState(alpha=alpha, beta=beta, first_mastered_at=stamp, ratchet=level)
        return evaluate.replayed_belief(stored, state, self.OEFENINGEN)

    def test_a_stamp_is_gained(self):
        new = self.merged(self.stored(), stamp=self.AT)
        self.assertEqual(new["firstMasteredAt"], "2026-09-15T09:15:00.000Z")
        self.assertEqual(evaluate.belief_changes(self.stored(), new), {"stamp gained"})

    def test_a_stamp_on_a_later_oefening_moves_to_the_replayed_one(self):
        stored = self.stored(firstMasteredAt="2026-09-22T09:15:01.250Z")
        new = self.merged(stored, stamp=self.AT)
        self.assertEqual(new["firstMasteredAt"], "2026-09-15T09:15:00.000Z")
        self.assertEqual(evaluate.belief_changes(stored, new), {"stamp earlier"})

    def test_the_apps_stamp_on_the_same_oefening_stays(self):
        # The app stamps when it writes, a second or so after `turnAt`.
        stored = self.stored(firstMasteredAt="2026-09-15T09:15:01.250Z")
        self.assertEqual(self.merged(stored, stamp=self.AT), stored)

    def test_an_earlier_stored_stamp_stays(self):
        stored = self.stored(firstMasteredAt="2026-09-01T08:00:00.000Z")
        self.assertEqual(self.merged(stored, stamp=self.AT), stored)

    def test_the_stamp_is_never_cleared(self):
        stored = self.stored(firstMasteredAt="2026-09-15T09:20:01.000Z")
        self.assertEqual(self.merged(stored, stamp=None), stored)
        # Without either, the field stays away: no null on the doc.
        self.assertNotIn("firstMasteredAt", self.merged(self.stored(), stamp=None))

    def test_the_level_is_the_highest_of_the_two(self):
        for stored_level, replayed, expected in (
            (None, "easy", "easy"),
            ("medium", "hard", "hard"),
            ("hard", "medium", "hard"),
            ("hard", None, "hard"),
            ("weird", "easy", "easy"),  # an unknown level reads as none, as in the app
        ):
            with self.subTest(stored=stored_level, replayed=replayed):
                fields = {"highestPositiveDifficulty": stored_level} if stored_level else {}
                self.assertEqual(self.merged(self.stored(**fields), level=replayed)["highestPositiveDifficulty"], expected)
        self.assertNotIn("highestPositiveDifficulty", self.merged(self.stored(), level=None))

    def test_alpha_and_beta_come_from_the_replay(self):
        new = self.merged(self.stored(), alpha=9.4, beta=3.8)
        self.assertEqual((new["alpha"], new["beta"]), (9.4, 3.8))
        self.assertEqual(evaluate.belief_changes(self.stored(), new), {"alpha/beta"})

    def test_the_same_numbers_computed_twice_are_no_change(self):
        stored = self.stored()
        self.assertEqual(self.merged(stored, alpha=9.4 + 4e-6, beta=2.2 - 4e-6), stored)

    def test_only_the_replays_fields_change(self):
        stored = self.stored(firstMasteredAt="2026-09-22T09:15:01.250Z", highestPositiveDifficulty="medium",
                             returnWrongAt="2026-09-21T09:00:00.000Z", thinCheckedAt="2026-09-21T09:00:00.000Z")
        new = self.merged(stored, stamp=self.AT, level="hard", alpha=10.0, beta=3.8)
        self.assertEqual(set(new), set(stored))
        # The stored probe clock is the app's: it stays (#275); so does
        # `lastUpdatedAt` where the replay wrote no later (#328), counts the
        # replay does not exceed (#281), and the session state of #275.
        self.assertEqual(
            {k for k in new if new[k] != stored[k]},
            set(evaluate.BELIEF_FIELDS) - {"lastUpdatedAt", "lastProbedAt", *self.COUNTS},
        )
        self.assertEqual(stored["firstMasteredAt"], "2026-09-22T09:15:01.250Z")  # the stored doc is not touched
        # Every field of BELIEF_FIELDS, and nothing else, on a doc from
        # before 1.1 without the probe clock, which the replay wrote a day
        # after the app last did.
        bare = {k: v for k, v in self.before_11(firstMasteredAt="2026-09-22T09:15:01.250Z").items()
                if k != "lastProbedAt"}
        state = rules.LoState(alpha=10.0, beta=3.8, first_mastered_at=self.AT, ratchet="hard",
                              last_at=dt.datetime(2026, 9, 23, 9, tzinfo=dt.timezone.utc),
                              last_direct_at=self.AT, own_questions=4, own_right=3, own_right_open=1)
        new = evaluate.replayed_belief(bare, state, self.OEFENINGEN)
        self.assertEqual({k for k in new if new.get(k) != bare.get(k)}, set(evaluate.BELIEF_FIELDS))
        self.assertEqual(
            evaluate.belief_changes(bare, new),
            {"alpha/beta", "stamp earlier", "level raised", "clock filled", "counts"},
        )

    def test_the_counts_of_1_1_are_filled_on_a_doc_without_them(self):
        # #281: what the app would have counted, from the whole log.
        bare = self.before_11(lastPositiveAtCalibratedAt=None)
        state = rules.LoState(alpha=9.4, beta=2.2, own_questions=7, own_right=3, own_right_open=1)
        new = evaluate.replayed_belief(bare, state, self.OEFENINGEN)
        self.assertEqual(
            (new["ownQuestions"], new["ownQuestionsRight"], new["ownQuestionsRightNonMcq"]), (7, 3, 1)
        )
        self.assertEqual(evaluate.belief_changes(bare, new), {"counts"})

    def test_each_count_is_the_larger_of_stored_and_replayed(self):
        state = rules.LoState(alpha=9.4, beta=2.2, own_questions=5, own_right=1, own_right_open=1)
        stored = self.stored(ownQuestions=9, ownQuestionsRight=4, ownQuestionsRightNonMcq=2)
        self.assertEqual(evaluate.replayed_belief(stored, state, self.OEFENINGEN), stored)
        stored = self.stored(ownQuestions=2, ownQuestionsRight=2, ownQuestionsRightNonMcq=0)
        new = evaluate.replayed_belief(stored, state, self.OEFENINGEN)
        self.assertEqual(
            (new["ownQuestions"], new["ownQuestionsRight"], new["ownQuestionsRightNonMcq"]), (5, 2, 1)
        )

    def test_a_right_count_of_0_is_written_ownquestions_0_is_not(self):
        # The app reads a missing `ownQuestions` as 0, and a missing right
        # count as missing (#279): a doc that has them is one the rewrite
        # filled, and a stamp on it can be thin (#275).
        bare = self.before_11(lastPositiveAtCalibratedAt=None)
        new = evaluate.replayed_belief(bare, rules.LoState(alpha=9.4, beta=2.2), self.OEFENINGEN)
        self.assertNotIn("ownQuestions", new)
        self.assertEqual((new["ownQuestionsRight"], new["ownQuestionsRightNonMcq"]), (0, 0))
        self.assertEqual(evaluate.belief_changes(bare, new), {"counts"})

    def test_the_stamp_the_app_reads_on_an_old_doc_is_written_before_the_counts_end_it(self):
        # Over the bar with a positive at calibration and no `firstMasteredAt`:
        # the app reads it as mastered (`everMasteredBelief`) and writes the
        # stamp at `lastUpdatedAt` at its next write. With one right own
        # question in the counts it would not any more.
        old = self.before_11()
        self.assertTrue(evaluate.app_ever_mastered(old))
        state = rules.LoState(alpha=9.4, beta=2.2, own_questions=2, own_right=1, own_right_open=1)
        new = evaluate.replayed_belief(old, state, self.OEFENINGEN)
        self.assertEqual(new["firstMasteredAt"], "2026-09-22T09:00:01.000Z")
        self.assertTrue(evaluate.app_ever_mastered(new))
        self.assertEqual(evaluate.belief_changes(old, new), {"stamp kept", "counts"})
        # A replayed stamp on an earlier oefening goes first, as everywhere.
        earlier = evaluate.replayed_belief(old, dataclasses.replace(state, first_mastered_at=self.AT), self.OEFENINGEN)
        self.assertEqual(earlier["firstMasteredAt"], "2026-09-15T09:15:00.000Z")
        self.assertEqual(evaluate.belief_changes(old, earlier), {"stamp earlier", "counts"})
        # With the counts kept and condition 4 open, the doc reads as not
        # mastered: no stamp to write.
        self.assertFalse(evaluate.app_ever_mastered(self.stored()))
        self.assertNotIn("firstMasteredAt", self.merged(self.stored()))

    def test_the_probe_clock_is_filled_only_where_the_doc_has_none(self):
        # #275: the backfill of #187 the README describes — the replay's
        # last direct probe, on a doc without the field.
        probed = dt.datetime(2026, 9, 20, 9, 0, 1, 250000, tzinfo=dt.timezone.utc)
        bare = {k: v for k, v in self.stored().items() if k != "lastProbedAt"}
        state = rules.LoState(alpha=9.4, beta=2.2, last_direct_at=probed)
        new = evaluate.replayed_belief(bare, state, self.OEFENINGEN)
        self.assertEqual(new["lastProbedAt"], "2026-09-20T09:00:01.250Z")
        self.assertEqual(evaluate.belief_changes(bare, new), {"clock filled"})
        # What the app wrote goes first; an unreadable value is none.
        self.assertEqual(evaluate.replayed_belief(self.stored(), state, self.OEFENINGEN), self.stored())
        unreadable = {**bare, "lastProbedAt": "soon"}
        self.assertEqual(
            evaluate.replayed_belief(unreadable, state, self.OEFENINGEN)["lastProbedAt"], "2026-09-20T09:00:01.250Z"
        )
        # Never asked directly: the field stays away, as the app reads it.
        never = evaluate.replayed_belief(bare, rules.LoState(alpha=9.4, beta=2.2), self.OEFENINGEN)
        self.assertNotIn("lastProbedAt", never)

    def test_a_stamp_is_written_as_the_app_writes_a_moment(self):
        at = dt.datetime(2026, 10, 7, 9, 4, 11, 818589, tzinfo=dt.timezone.utc)
        self.assertEqual(evaluate._app_iso(at), "2026-10-07T09:04:11.818589Z")
        self.assertEqual(evaluate._app_iso(at.replace(microsecond=818000)), "2026-10-07T09:04:11.818Z")
        self.assertEqual(evaluate._app_iso(at.replace(microsecond=0)), "2026-10-07T09:04:11.000Z")


class BeliefEffectsTest(unittest.TestCase):
    """What the app reads differently of a rewritten doc (#281): off the
    cap, stuck, a thin stamp — the dry run's last three columns."""

    def doc(self, alpha: float, beta: float, **fields) -> dict:
        return _belief_doc("u-x", ("sg-b", "predict_b1"), alpha, beta,
                           lastUpdatedAt="2026-09-22T09:00:01.000Z", **fields)

    def effects(self, stored: dict, **new) -> set[str]:
        return evaluate.belief_effects(stored, {**stored, **new}, NOW)

    def test_off_the_cap(self):
        on_cap = self.doc(14.2, 3.8)  # α + β = 18: not practiceable before 1.1
        self.assertEqual(self.effects(on_cap, alpha=6.0, beta=2.0), {"off the cap"})
        self.assertEqual(self.effects(on_cap, alpha=15.0, beta=4.0), set())
        self.assertEqual(self.effects(self.doc(12.0, 4.0), alpha=6.0, beta=2.0), set())

    def test_stuck_once_the_own_questions_are_counted(self):
        # A doc from before 1.1 reads 0 own questions: never stuck. With six
        # filled in and μ under 0.6 it is, and comes back as a recheck.
        low = self.doc(1.6, 7.6)
        self.assertFalse(evaluate.app_stuck(low, NOW))
        self.assertEqual(self.effects(low, ownQuestions=6), {"stuck"})
        self.assertEqual(self.effects(low, ownQuestions=5), set())
        self.assertEqual(self.effects(self.doc(5.0, 3.0), ownQuestions=6), set())  # μ 0.62
        # A stamp is no stuck LO: it does not come back as one (#275).
        stamped = self.doc(1.6, 7.6, firstMasteredAt="2026-09-01T09:00:00.000Z")
        self.assertEqual(self.effects(stamped, ownQuestions=6, ownQuestionsRight=2, ownQuestionsRightNonMcq=1), set())
        # The app decays to the moment it reads; a year on, μ is near ½.
        later = NOW + dt.timedelta(days=365)
        self.assertTrue(evaluate.app_stuck({**low, "ownQuestions": 6}, later))

    def test_thin_once_the_right_counts_are_filled(self):
        # The effect the teacher weighs at the release: without the counts a
        # stamp is never thin, so filling them decides which ones are.
        stamped = self.doc(9.0, 1.0, firstMasteredAt="2026-09-01T09:00:00.000Z")
        self.assertFalse(evaluate.app_thin_stamp(stamped))
        self.assertEqual(self.effects(stamped, ownQuestionsRight=1, ownQuestionsRightNonMcq=1), {"thin"})
        self.assertEqual(self.effects(stamped, ownQuestionsRight=0, ownQuestionsRightNonMcq=0), {"thin"})
        self.assertEqual(self.effects(stamped, ownQuestionsRight=2, ownQuestionsRightNonMcq=0), set())
        # No stamp: never thin, whatever the counts.
        self.assertEqual(self.effects(self.doc(9.0, 1.0), ownQuestionsRight=0, ownQuestionsRightNonMcq=0), set())


class ReplayBeliefsTest(_CommandTest):
    """`replay-beliefs` (#242) against the fake Cosmos: dry by default; with
    `--apply` a backup first, `If-Match`, and not in the lesson time."""

    def setUp(self):
        super().setUp()
        self.cosmos.beliefs = lambda uid: {k: dict(v) for k, v in REPLAY_STORED.get(uid, {}).items()}

    def row(self, stdout: str, name: str) -> list[str]:
        """docs · replayed · to write · stamps gained · earlier · level raised · α/β · clock filled ·
        counts · off the cap · stuck · thin · last build"""
        line = next(line for line in stdout.splitlines() if line.startswith(name))
        return line.split()[-13:]

    def written(self) -> dict[str, dict]:
        return {doc["loId"]: doc for coll, doc, _, _ in self.cosmos.upserts if coll == "lo_beliefs"}

    def backups(self) -> list[Path]:
        return sorted((self.tmp / "backups").glob("*.json"))

    def test_a_dry_run_counts_and_writes_nothing(self):
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY)

        # The two docs without a probe clock get the replay's (#275), the
        # three the replay reaches the counts of 1.1 (#281).
        self.assertEqual(
            self.row(stdout, "Rik Herspeel"), ["4", "3", "3", "1", "1", "2", "1", "2", "3", "0", "0", "0", "2.8.0+25"]
        )
        self.assertEqual(
            self.row(stdout, "Sara Gelijk"), ["1", "1", "0", "0", "0", "0", "0", "0", "0", "0", "0", "0", "2.8.0+25"]
        )
        self.assertIn("te schrijven: 3 documenten bij 1 leerling(en)", stdout)
        self.assertIn("klok erbij 2, tellingen 3.", stdout)
        self.assertIn("Daarna in de app: van het plafond 0", stdout)
        self.assertNotIn("stempel vastgelegd", stdout)
        self.assertIn("Droge run: er is niets geschreven", stdout)
        self.assertEqual(self.cosmos.upserts, [])
        self.assertEqual(self.backups(), [])

    def test_apply_backs_up_first_and_writes_only_the_replays_fields(self):
        backed_up_before = []
        upsert = self.cosmos.upsert

        def watched(coll, doc, pk, etag=None):
            backed_up_before.append(bool(self.backups()))
            return upsert(coll, doc, pk, etag)

        self.cosmos.upsert = watched

        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--apply")

        self.assertEqual(backed_up_before, [True, True, True])
        backup = json.loads(self.backups()[0].read_text(encoding="utf-8"))
        self.assertIn("replay-beliefs", self.backups()[0].name)
        self.assertEqual(len(backup["lo_beliefs"]), 4)  # every doc of the student it writes for
        written = self.written()
        self.assertEqual(sorted(written), ["predict_b1", "recall_a1", "write_a2"])
        stored = REPLAY_STORED["u-rik"]
        for coll, doc, pk, etag in self.cosmos.upserts:
            before = stored[(doc["subgoalId"], doc["loId"])]
            self.assertEqual((coll, pk, etag), ("lo_beliefs", "u-rik", before["_etag"]))
            self.assertLessEqual(set(before), set(doc))  # nothing taken away
            self.assertLessEqual({k for k in doc if doc[k] != before.get(k)}, set(evaluate.BELIEF_FIELDS))
        replay = rules.replay(TURNS["u-rik"], GOALS)
        predict = written["predict_b1"]
        # The replay's, on the doc's clock: the app wrote a second after
        # `turnAt` (#328).
        on_its_clock = rules.decayed(replay[("sg-b", "predict_b1")], rules.parse_at(predict["lastUpdatedAt"]))
        self.assertEqual(predict["lastUpdatedAt"], stored[("sg-b", "predict_b1")]["lastUpdatedAt"])
        self.assertEqual((predict["alpha"], predict["beta"]), on_its_clock)
        self.assertEqual(predict["firstMasteredAt"], "2026-09-15T09:15:00.000Z")
        self.assertEqual(predict["highestPositiveDifficulty"], "hard")
        self.assertEqual(written["recall_a1"]["firstMasteredAt"], "2026-09-10T09:01:00.000Z")
        self.assertEqual(written["recall_a1"]["lastProbedAt"], "2026-09-22T09:00:01.250Z")
        self.assertEqual(written["write_a2"]["highestPositiveDifficulty"], "easy")
        self.assertNotIn("firstMasteredAt", written["write_a2"])
        # #275: the probe clock where the doc had none — the replay's last
        # direct probe — and the app's own where it had one.
        self.assertEqual(written["write_a2"]["lastProbedAt"], "2026-09-12T09:00:00.000Z")
        self.assertEqual(written["predict_b1"]["lastProbedAt"], "2026-09-15T09:15:00.000Z")
        # #281: the counts over the whole log; every question was a pick.
        counts = lambda d: (d["ownQuestions"], d["ownQuestionsRight"], d["ownQuestionsRightNonMcq"])  # noqa: E731
        self.assertEqual(counts(written["recall_a1"]), (5, 5, 0))
        self.assertEqual(counts(written["predict_b1"]), (4, 3, 0))
        self.assertEqual(counts(written["write_a2"]), (1, 1, 0))
        self.assertIn("geschreven 3, conflicten 0", stdout)
        self.assertIn(f"Controleer met: evaluate.py validate --klas {KLAS_REPLAY}\n", stdout)

    def test_validate_reads_the_written_docs_as_matching(self):
        before = self.run_cli("validate", "--klas", KLAS_REPLAY)
        self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--apply")
        after_apply = {k: dict(v) for k, v in REPLAY_STORED["u-rik"].items()}
        after_apply.update({(d["subgoalId"], d["loId"]): d for d in self.written().values()})
        self.cosmos.beliefs = lambda uid: after_apply if uid == "u-rik" else {}

        after = self.run_cli("validate", "--klas", KLAS_REPLAY)

        rik = lambda out: next(line for line in out.splitlines() if line.startswith("Rik Herspeel")).split()[-5:]  # noqa: E731
        self.assertEqual(rik(before), ["4", "3", "1", "0", "2.8.0+25"])
        self.assertEqual(rik(after), ["4", "3", "0", "0", "2.8.0+25"])

    def test_one_student(self):
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--leerling", "sara")

        self.assertEqual(
            self.row(stdout, "Sara Gelijk"), ["1", "1", "0", "0", "0", "0", "0", "0", "0", "0", "0", "0", "2.8.0+25"]
        )
        self.assertNotIn("Rik Herspeel", stdout)

        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--leerling", "sara", "--apply")
        self.assertIn("Niets te schrijven.", stdout)
        self.assertEqual((self.cosmos.upserts, self.backups()), ([], []))

    def test_it_refuses_in_the_lesson_time_of_the_class(self):
        # NOW is Thursday 24 September, 14:00 in Belgium: inside the ten
        # minutes before the lesson, which count as lesson time.
        self.cosmos.classes = lambda: {
            "classes": [{"name": KLAS_REPLAY, "lessons": [{"weekday": 4, "start": "14:05", "end": "15:00"}]}]
        }
        with self.assertRaises(SystemExit) as stop:
            self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--apply")
        self.assertIn(f"{KLAS_REPLAY} heeft nu les volgens het lesrooster", str(stop.exception.code))
        self.assertEqual((self.cosmos.upserts, self.backups()), ([], []))

        self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--apply", "--force")
        self.assertEqual(len(self.written()), 3)

    def test_a_class_without_lesson_hours_has_no_lesson_time_to_wait_out(self):
        # #365: the flag makes every oefening lesson for the weight, not every
        # moment a lesson to stay away from; the stored lessons still say
        # when the class is in a classroom.
        self.cosmos.classes = lambda: {"classes": [{"name": KLAS_REPLAY, "lessons": [], "alwaysLesson": True}]}
        self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--apply")
        self.assertEqual(len(self.written()), 3)

    def test_it_refuses_while_a_student_works(self):
        rik, sara = (next(a for a in ACCOUNTS if a["uid"] == uid) for uid in ("u-rik", "u-sara"))
        working = {**rik, "updatedAt": "2026-09-24T11:55:00Z"}  # five minutes before NOW
        self.cosmos.accounts = lambda klas: [working, sara] if klas == KLAS_REPLAY else []
        with self.assertRaises(SystemExit) as stop:
            self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--apply")
        self.assertIn("de laatste minuten actief: Rik Herspeel", str(stop.exception.code))
        self.assertEqual((self.cosmos.upserts, self.backups()), ([], []))

    def test_a_doc_the_app_wrote_in_between_is_named_and_left(self):
        upsert = self.cosmos.upsert

        def racing(coll, doc, pk, etag=None):
            if doc["loId"] == "predict_b1":
                raise self.cosmos.Conflict(doc["id"])
            return upsert(coll, doc, pk, etag)

        self.cosmos.upsert = racing

        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_REPLAY, "--apply")

        self.assertIn("Rik Herspeel: sg-b/predict_b1 veranderde intussen", stdout)
        self.assertIn("geschreven 2, conflicten 1 (draai het opnieuw voor die)", stdout)


class ReplayBeliefsRules11Test(_CommandTest):
    """`--regels 1.1` on `replay-beliefs` and `validate` (#281): every
    oefening replayed with formula 1.1, the ones of a build from before it
    too, and the dry run's count of what the app then reads differently."""

    def setUp(self):
        super().setUp()
        self.cosmos.beliefs = lambda uid: {k: dict(v) for k, v in WIM_STORED.items()} if uid == "u-wim" else {}

    def row(self, stdout: str, columns: int = 13) -> list[str]:
        line = next(line for line in stdout.splitlines() if line.startswith("Wim Regel"))
        return line.split()[-columns:]

    def written(self) -> dict[str, dict]:
        return {doc["loId"]: doc for coll, doc, _, _ in self.cosmos.upserts if coll == "lo_beliefs"}

    def test_without_the_flag_each_oefening_replays_by_its_build(self):
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_REGELS)

        # The docs are that replay: only the counts are new. Filling them
        # makes write_a2 stuck (six own questions, μ 0.07) and the stamp of
        # recall_a1 thin (one right own question).
        self.assertEqual(self.row(stdout), ["4", "4", "4", "0", "0", "0", "0", "0", "4", "0", "1", "1", "2.12.0+29"])
        self.assertIn("van het plafond 0", stdout)
        self.assertIn("Door de tellingen aan te vullen beslist deze herschrijving welke stempels van vóór 1.1 dun zijn", stdout)
        self.assertIn("Schrijven: dezelfde opdracht met --apply erbij", stdout)
        self.assertNotIn("stempel erbij met --regels", stdout)
        self.assertEqual(self.cosmos.upserts, [])

    def test_with_the_flag_every_oefening_replays_with_1_1(self):
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_REGELS, "--regels", "1.1")

        # predict_b1 comes off the cap, and 1.1 stamps it on its last answer;
        # write_a2 and recall_a1 forget too, fix_a3 had one answer.
        self.assertEqual(self.row(stdout), ["4", "4", "4", "1", "0", "0", "3", "0", "4", "1", "1", "1", "2.12.0+29"])
        self.assertIn("van het plafond 1", stdout)
        self.assertIn("vastgelopen 1", stdout)
        self.assertIn("dun 1", stdout)
        self.assertIn("stempel erbij met --regels 1.1", stdout)
        self.assertIn("zoals validate --regels 1.1", stdout)
        self.assertIn("Schrijven: dezelfde opdracht (met --regels 1.1) met --apply erbij", stdout)
        self.assertEqual(self.cosmos.upserts, [])

    def test_apply_with_the_flag_writes_the_replay_of_1_1_and_validate_with_it_matches(self):
        before = self.run_cli("validate", "--klas", KLAS_REGELS, "--regels", "1.1")
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_REGELS, "--regels", "1.1", "--apply")

        replay = rules.replay(TURNS["u-wim"], GOALS, variant=rules.Variant(as_11=True))
        written = self.written()
        self.assertEqual(sorted(written), ["fix_a3", "predict_b1", "recall_a1", "write_a2"])
        predict = written["predict_b1"]
        self.assertEqual((predict["alpha"], predict["beta"]),
                         rules.decayed(replay[("sg-b", "predict_b1")], rules.parse_at(predict["lastUpdatedAt"])))
        self.assertEqual(predict["lastUpdatedAt"], WIM_STORED[("sg-b", "predict_b1")]["lastUpdatedAt"])
        self.assertFalse(evaluate.on_the_cap(predict))
        self.assertEqual(predict["firstMasteredAt"], "2026-09-16T09:16:00.000Z")
        counts = lambda d: (d["ownQuestions"], d["ownQuestionsRight"], d["ownQuestionsRightNonMcq"])  # noqa: E731
        self.assertEqual(counts(predict), (17, 13, 13))
        self.assertEqual(counts(written["write_a2"]), (6, 0, 0))
        self.assertTrue(evaluate.app_stuck(written["write_a2"], NOW))
        # The level the old build raised from the side stays (#103), though
        # 1.1 raises it on the target only; validate must not flag it.
        self.assertEqual(written["write_a2"]["highestPositiveDifficulty"], "hard")
        self.assertIsNone(replay[("sg-a", "write_a2")].ratchet)
        # The stamp 1.1 would not give stays (#168), and is thin now.
        self.assertEqual(written["recall_a1"]["firstMasteredAt"], "2026-09-14T10:01:01.000Z")
        self.assertEqual(counts(written["recall_a1"]), (1, 1, 1))
        self.assertTrue(evaluate.app_thin_stamp(written["recall_a1"]))
        for doc in written.values():
            self.assertNotIn("returnWrongAt", doc)
            self.assertNotIn("thinCheckedAt", doc)
        self.assertIn(f"Controleer met: evaluate.py validate --klas {KLAS_REGELS} --regels 1.1", stdout)

        rewritten = {(d["subgoalId"], d["loId"]): d for d in written.values()}
        self.cosmos.beliefs = lambda uid: rewritten if uid == "u-wim" else {}
        after = self.run_cli("validate", "--klas", KLAS_REGELS, "--regels", "1.1")
        by_build = self.run_cli("validate", "--klas", KLAS_REGELS)

        self.assertEqual(self.row(before, 5), ["4", "4", "3", "0", "2.12.0+29"])
        self.assertEqual(self.row(after, 5), ["4", "4", "0", "0", "2.12.0+29"])
        # Replayed by build, the rewritten docs read as a deviation.
        self.assertEqual(self.row(by_build, 5), ["4", "4", "3", "0", "2.12.0+29"])
        self.assertIn("--regels 1.1: elke oefening herspeeld met de regels van 1.1", after)
        self.assertNotIn("zoals het concept", after)
        self.assertIn("vergelijk met --regels 1.1", by_build)

    def test_the_flag_takes_only_rules_it_knows(self):
        for command in ("replay-beliefs", "validate"):
            err = io.StringIO()
            with self.subTest(command=command), self.assertRaises(SystemExit), contextlib.redirect_stderr(err):
                self.run_cli(command, "--klas", KLAS_REGELS, "--regels", "1.0")
            self.assertIn("argument --regels: invalid choice: '1.0'", err.getvalue())


# #327: a class of one made-up student. recall_a1 got its stamp from a
# build before 1.1 (2.11.0) on one right own question, at `hard` in the
# lesson: evidence 5.5 was enough then. Two right side signals on it the
# same morning (questions on write_a2) take it over the bar of today, but
# 1.1 wants two right own questions for a stamp, so `--regels 1.1` replays
# no stamp. The rewrite at the release of 1.1 left the doc's stamp (#168).
# Five weeks on, on 2.15.0, a weak side signal: the app reads the doc's
# stamp, finds the LO mastered and adds 0.625 without forgetting (#311).
KLAS_STEMPEL = "6STEMPEL"
ACCOUNTS += [
    {"uid": "u-lien", "firstName": "Lien", "lastName": "Stempel", "className": KLAS_STEMPEL,
     "updatedAt": "2026-11-20T10:00:00Z", "calibration": {"difficulty": "hard"}},
]
_LIEN_KEY = ("sg-a", "recall_a1")
_LIEN_STAMP = dt.datetime(2026, 10, 14, 9, 0, 1, tzinfo=dt.timezone.utc)  # the app's, a second after the oefening
_LIEN_GUARD_AT = dt.datetime(2026, 11, 20, 9, 0, tzinfo=dt.timezone.utc)


def _lien_turn(at: str, lo: str, build: str, signals: list[dict], **extra) -> dict:
    return _turn(at, "sg-a", lo, uid="u-lien", questionType="completeCodeQuestion", provenance="supervised",
                 clientVersion=build, loSignals=signals, **extra)


def _lien_turns(guard_build: str = "2.15.0+32", guard_signals: list[dict] | None = None, **guard_turn) -> list[dict]:
    side = lambda strength: [_sig("sg-a", "write_a2"), _sig("sg-a", "recall_a1", strength)]  # noqa: E731
    return [
        _lien_turn("2026-10-14T09:00:00.000Z", "recall_a1", "2.11.0+28", [_sig("sg-a", "recall_a1")], **_HARD),
        _lien_turn("2026-10-14T09:05:00.000Z", "write_a2", "2.11.0+28", side("strong")),
        _lien_turn("2026-10-14T09:10:00.000Z", "write_a2", "2.11.0+28", side("strong")),
        _lien_turn("2026-11-20T09:00:00.000Z", "write_a2", guard_build,
                   side("weak") if guard_signals is None else guard_signals, **guard_turn),
    ]


TURNS["u-lien"] = _lien_turns()


def _lien_as_the_app_wrote() -> dict:
    """recall_a1 as the app on 2.15.0 wrote it: the doc the rewrite with 1.1
    left — the replay of 1.1 before the last oefening, the old stamp kept,
    the counts filled — decayed to the oefening, and 0.625 added without
    forgetting."""
    before = rules.replay(TURNS["u-lien"][:-1], GOALS, variant=rules.Variant(as_11=True))[_LIEN_KEY]
    a, b = rules._decay(before.alpha, before.beta, before.last_at, _LIEN_GUARD_AT)
    at = lambda t: evaluate._app_iso(t + dt.timedelta(seconds=1))  # noqa: E731
    return _belief_doc(
        "u-lien", _LIEN_KEY, a + 0.5 * rules.SUPERVISED_WEIGHT_FACTOR, b,
        lastUpdatedAt=at(_LIEN_GUARD_AT), lastProbedAt=at(before.last_direct_at),
        lastPositiveAtCalibratedAt=at(before.positive_at_calibrated_at), firstMasteredAt=evaluate._app_iso(_LIEN_STAMP),
        highestPositiveDifficulty="hard", ownQuestions=1, ownQuestionsRight=1, ownQuestionsRightNonMcq=1,
    )


class DocStamp327Test(unittest.TestCase):
    """#327, rule set `1.1.3-eval11`: the mastery guard reads the stamp on
    the doc, as the app does (`isMastered` → `everMasteredBelief`), not
    only the replay's own: a thin stamp from before 1.1, which `--regels
    1.1` does not replay, guards there too."""

    def lo(self, turns: list[dict], stamps=None, **variant) -> rules.LoState:
        return rules.replay(turns, GOALS, variant=rules.Variant(**variant), stamps=stamps)[_LIEN_KEY]

    def test_the_rule_set(self):
        self.assertEqual(rules.RULES_VERSION, "1.1.3-eval13")

    def test_a_doc_stamp_the_replay_does_not_give_guards_as_in_the_app(self):
        turns = _lien_turns()
        before = self.lo(turns[:-1], as_11=True)
        self.assertIsNone(before.first_mastered_at)  # 1.1 does not replay the thin stamp
        self.assertEqual(before.own_right, 1)
        a, b = rules._decay(before.alpha, before.beta, before.last_at, _LIEN_GUARD_AT)
        self.assertTrue(a / (a + b) >= rules.MASTERY_MEAN and a + b >= rules.MASTERY_EVIDENCE)
        side = 0.5 * rules.SUPERVISED_WEIGHT_FACTOR

        guarded = self.lo(turns, {_LIEN_KEY: _LIEN_STAMP}, as_11=True)
        self.assertAlmostEqual(guarded.alpha, a + side, places=9)  # added, not forgotten
        self.assertTrue(guarded.mastered_at())
        self.assertIsNone(guarded.first_mastered_at)  # only the guard reads the doc's stamp

        # Without the doc's stamp the replay forgets, and takes the LO under
        # the bar: what `validate --regels 1.1` read as a deviation.
        forgot = self.lo(turns, as_11=True)
        self.assertAlmostEqual(forgot.alpha, 1 + (a - 1) * rules.FORGET + side, places=9)
        self.assertFalse(forgot.mastered_at())

    def test_by_build_the_replay_has_the_stamp_itself(self):
        turns = _lien_turns()
        self.assertEqual(self.lo(turns[:1]).first_mastered_at, rules.parse_at(turns[0]["turnAt"]))
        self.assertAlmostEqual(self.lo(turns, {_LIEN_KEY: _LIEN_STAMP}).alpha, self.lo(turns).alpha, places=12)

    def test_a_transfer_credit_reads_the_doc_stamp_too(self):
        credit = [{"subgoalId": "sg-a", "loId": "recall_a1", "alphaDelta": 0.625}]
        turns = _lien_turns(guard_signals=[_sig("sg-a", "write_a2")], transferCredits=credit)
        guarded = self.lo(turns, {_LIEN_KEY: _LIEN_STAMP}, as_11=True)
        self.assertAlmostEqual(guarded.alpha, self.lo(_lien_turns(), {_LIEN_KEY: _LIEN_STAMP}, as_11=True).alpha, places=9)
        self.assertFalse(self.lo(turns, as_11=True).mastered_at())

    def test_only_a_stamp_from_before_the_write_counts(self):
        turns = _lien_turns()
        forgot = self.lo(turns, as_11=True).alpha
        # `replay-beliefs` writes a replayed stamp at `turnAt`: the doc had
        # none before that oefening's write.
        self.assertAlmostEqual(self.lo(turns, {_LIEN_KEY: _LIEN_GUARD_AT}, as_11=True).alpha, forgot, places=12)
        self.assertAlmostEqual(
            self.lo(turns, {_LIEN_KEY: _LIEN_GUARD_AT - dt.timedelta(seconds=1)}, as_11=True).alpha,
            self.lo(turns, {_LIEN_KEY: _LIEN_STAMP}, as_11=True).alpha, places=12)

    def test_a_build_before_the_guard_ignores_it(self):
        turns = _lien_turns("2.14.0+31")
        self.assertAlmostEqual(self.lo(turns, {_LIEN_KEY: _LIEN_STAMP}, as_11=True).alpha,
                               self.lo(turns, as_11=True).alpha, places=12)

    def test_doc_stamps_are_the_stamps_the_app_reads(self):
        doc = _lien_as_the_app_wrote()
        old = dict(doc)
        del old["firstMasteredAt"], old["ownQuestionsRight"], old["ownQuestionsRightNonMcq"]
        none = _belief_doc("u-lien", ("sg-a", "write_a2"), 2.0, 2.0, lastUpdatedAt="2026-10-14T09:10:01.000Z")
        stamps = evaluate.doc_stamps({_LIEN_KEY: doc, ("sg-a", "write_a2"): none})
        self.assertEqual(stamps, {_LIEN_KEY: _LIEN_STAMP})
        # An old doc without the field that reads as mastered: its clock,
        # the stamp the app writes at its next write (`app_stamp`).
        self.assertEqual(evaluate.doc_stamps({_LIEN_KEY: old}), {_LIEN_KEY: _LIEN_GUARD_AT + dt.timedelta(seconds=1)})


class DocStamp327CommandTest(_CommandTest):
    """`validate --regels 1.1` and `replay-beliefs --regels 1.1` replay the
    guard with the docs' stamps (#327): the doc the app wrote matches, and
    there is nothing to rewrite."""

    def setUp(self):
        super().setUp()
        self.cosmos.beliefs = lambda uid: {_LIEN_KEY: _lien_as_the_app_wrote()} if uid == "u-lien" else {}

    def row(self, stdout: str, columns: int) -> list[str]:
        line = next(line for line in stdout.splitlines() if line.startswith("Lien Stempel"))
        return line.split()[-columns:]

    def test_validate_with_1_1_matches_the_doc_the_app_guarded(self):
        stdout = self.run_cli("validate", "--klas", KLAS_STEMPEL, "--regels", "1.1")
        self.assertEqual(self.row(stdout, 5), ["1", "1", "0", "0", "2.15.0+32"])

    def test_replay_beliefs_with_1_1_has_nothing_to_write(self):
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_STEMPEL, "--regels", "1.1")
        self.assertIn("te schrijven: 0 documenten", stdout)
        self.assertEqual(self.cosmos.upserts, [])


class DocClock328Test(unittest.TestCase):
    """#328: `replay-beliefs` writes α and β that fit the doc's clock
    `lastUpdatedAt`, from which the app decays at its next write, and
    `validate` compares on that clock (`evaluate._on_one_clock`)."""

    KEY = ("sg-a", "recall_a1")
    # The replay's last write on the LO, and its numbers then.
    REPLAYED_AT = dt.datetime(2026, 9, 4, 9, 29, tzinfo=dt.timezone.utc)
    STATE = rules.LoState(alpha=6.2, beta=1.4, last_at=REPLAYED_AT)

    def doc(self, at: dt.datetime, alpha: float = 6.2, beta: float = 1.4, **fields) -> dict:
        counts = {"ownQuestionsRight": 0, "ownQuestionsRightNonMcq": 0}  # those of 1.1, so none to fill
        return _belief_doc("u-x", self.KEY, alpha, beta, lastUpdatedAt=evaluate._app_iso(at),
                           lastProbedAt="2026-09-04T09:29:01.000Z", **{**counts, **fields})

    def merged(self, stored: dict) -> dict:
        return evaluate.replayed_belief(stored, self.STATE, [self.REPLAYED_AT])

    def test_on_a_later_doc_clock_the_replays_numbers_decayed_to_it(self):
        # What the rewrite of 09-11 left: the replay's numbers, and the clock
        # of an incidental negative an old build wrote a week later (#167).
        later = self.REPLAYED_AT + dt.timedelta(days=7, minutes=22)
        stored = self.doc(later)
        new = self.merged(stored)
        self.assertEqual((new["alpha"], new["beta"]), rules.decayed(self.STATE, later))
        self.assertEqual(new["lastUpdatedAt"], stored["lastUpdatedAt"])  # the app's clock stays
        self.assertEqual(evaluate.belief_changes(stored, new), {"alpha/beta"})
        self.assertEqual(self.merged(new), new)  # and a second run has nothing to write

    def test_on_an_earlier_doc_clock_the_replays_clock_is_written(self):
        # The replay read a signal on 09-04 that the build dropped: the doc
        # was last written a week before. Same numbers, but the app would
        # decay them from the doc's clock: a week too long.
        earlier = self.REPLAYED_AT - dt.timedelta(days=7)
        stored = self.doc(earlier)
        new = self.merged(stored)
        self.assertEqual((new["alpha"], new["beta"]), (6.2, 1.4))
        self.assertEqual(new["lastUpdatedAt"], "2026-09-04T09:29:00.000Z")
        self.assertEqual(evaluate.belief_changes(stored, new), {"alpha/beta"})
        self.assertEqual(self.merged(new), new)
        # A doc without a readable clock gets the replay's with new numbers.
        bare = {k: v for k, v in self.doc(earlier, alpha=5.0).items() if k != "lastUpdatedAt"}
        self.assertEqual(self.merged(bare)["lastUpdatedAt"], "2026-09-04T09:29:00.000Z")

    def test_within_the_tolerance_on_one_clock_nothing_moves(self):
        # The app's own write, a second after `turnAt`, on the same numbers.
        at = self.REPLAYED_AT + dt.timedelta(seconds=1)
        a, b = rules.decayed(self.STATE, at)
        stored = self.doc(at, a + 4e-6, b)
        self.assertEqual(self.merged(stored), stored)

    def test_a_stamp_the_app_reads_on_the_old_clock_stays_there(self):
        # An old doc without `firstMasteredAt` over the bar, with the counts
        # the stamp wants: the app stamps it at `lastUpdatedAt` at its next
        # write. A later clock would move that stamp, so it is written as
        # the app would.
        earlier = self.REPLAYED_AT - dt.timedelta(days=7)
        old = self.doc(earlier, 9.4, 1.2, lastPositiveAtCalibratedAt="2026-08-28T09:00:01.000Z",
                       ownQuestions=2, ownQuestionsRight=2, ownQuestionsRightNonMcq=1)
        self.assertTrue(evaluate.app_ever_mastered(old))
        state = dataclasses.replace(self.STATE, alpha=9.6, beta=1.2)
        new = evaluate.replayed_belief(old, state, [self.REPLAYED_AT])
        self.assertEqual(new["lastUpdatedAt"], "2026-09-04T09:29:00.000Z")
        self.assertEqual(new["firstMasteredAt"], old["lastUpdatedAt"])
        self.assertEqual(evaluate.belief_changes(old, new), {"alpha/beta", "stamp kept"})

    def test_validate_reads_a_rewritten_doc_on_its_clock(self):
        # Two weeks between the replay's write and the doc's clock: the raw
        # means are more than 0.01 apart, the same belief on one clock not.
        later = self.REPLAYED_AT + dt.timedelta(days=14)
        rewritten = self.merged(self.doc(later))
        self.assertGreater(abs(self.STATE.mean - rewritten["alpha"] / (rewritten["alpha"] + rewritten["beta"])), 0.01)
        self.assertLess(evaluate.mean_deviation(rewritten, self.STATE), 1e-12)
        # A real deviation still reads as one: an extra negative on the doc.
        self.assertGreater(evaluate.mean_deviation({**rewritten, "beta": rewritten["beta"] + 1.0}, self.STATE), 0.01)


# #328: a class of one made-up student. Kees answered recall_a1 right three
# times on 09-04 on a build from before #108 (no stamp, no level, no probe
# clock). On 09-11 the grader of a question on predict_b1 named recall_a1
# wrong from the side: that build wrote it as evidence, with its clock;
# the replay drops it (#167) and has its last write on 09-04. The rewrite
# with 1.1 puts the replay on the doc; on 11-13, on 2.14.0, the app writes
# a right own question on recall_a1, decaying from the doc's clock.
KLAS_KLOK = "6KLOK"
ACCOUNTS += [
    {"uid": "u-kees", "firstName": "Kees", "lastName": "Klok", "className": KLAS_KLOK,
     "updatedAt": "2026-11-13T09:00:05Z", "calibration": {"difficulty": "medium"}},
]
_KEES_KEY = ("sg-a", "recall_a1")


def _kees_turn(at: str, subgoal: str, lo: str, signals: list[dict], **extra) -> dict:
    return _turn(at, subgoal, lo, uid="u-kees", questionType="completeCodeQuestion", loSignals=signals, **extra)


_KEES_SEPTEMBER = [
    *[_kees_turn(f"2026-09-04T09:{m}:00.000Z", "sg-a", "recall_a1", [_sig("sg-a", "recall_a1", "moderate")])
      for m in ("20", "25", "29")],
    _kees_turn("2026-09-11T09:51:00.000Z", "sg-b", "predict_b1",
               [_sig("sg-b", "predict_b1", "moderate"), _sig("sg-a", "recall_a1", "moderate", "negative")]),
]
_KEES_NOVEMBER = _kees_turn("2026-11-13T09:00:00.000Z", "sg-a", "recall_a1", [_sig("sg-a", "recall_a1", "moderate")],
                            clientVersion="2.14.0+31")


def _kees_as_the_old_build_wrote() -> dict:
    """recall_a1 as that build wrote it on 09-11: the old arithmetic, the
    incidental negative as evidence, its clock a second after; no stamp,
    level or probe clock (#108, #187)."""
    old = rules.replay(_KEES_SEPTEMBER, GOALS, asymmetric=False, drop_incidental_negatives=False)[_KEES_KEY]
    doc = _as_the_app_wrote("u-kees", _KEES_KEY, old)
    for f in ("firstMasteredAt", "highestPositiveDifficulty", "lastProbedAt"):
        doc.pop(f, None)
    return doc


def _the_app_writes(doc: dict, turn: dict) -> dict:
    """[doc] after the app's write of [turn], a right own question on it at
    `medium`, at home, on 2.14.0 (forgetting, no mastery guard): decayed
    from the doc's own clock to the moment it writes, a second after
    `turnAt`, forgotten, then the weight added; the counts and the clocks
    as the app keeps them."""
    at = rules.parse_at(turn["turnAt"]) + dt.timedelta(seconds=1)
    clock = rules.parse_at(doc["lastUpdatedAt"])
    a, b = rules.decayed(rules.LoState(alpha=doc["alpha"], beta=doc["beta"], last_at=clock), at)
    a, b = rules._add_positive(a, b, rules.WEIGHT["moderate"] * rules.POS_FACTOR["medium"], rules.FORGET, False)
    written = evaluate._app_iso(at)
    return {
        **doc, "alpha": a, "beta": b, "lastUpdatedAt": written, "lastProbedAt": written,
        "lastPositiveAtCalibratedAt": written, "ownQuestions": doc["ownQuestions"] + 1,
        "ownQuestionsRight": doc["ownQuestionsRight"] + 1, "ownQuestionsRightNonMcq": doc["ownQuestionsRightNonMcq"] + 1,
        "_etag": '"etag-u-kees-recall_a1-2"',
    }


class DocClock328CommandTest(_CommandTest):
    """#328 end to end: a doc with a later clock than the replay, rewritten
    with `replay-beliefs --regels 1.1`, then a write of the app: `validate
    --regels 1.1` and the dry run show nothing, as right after the rewrite."""

    def setUp(self):
        super().setUp()
        patch = mock.patch.object(evaluate, "_now", lambda: dt.datetime(2026, 11, 20, 12, tzinfo=dt.timezone.utc))
        patch.start()
        self.addCleanup(patch.stop)
        self.log(_KEES_SEPTEMBER, _kees_as_the_old_build_wrote())

    def log(self, turns: list[dict], doc: dict) -> None:
        """What the fake Cosmos holds for Kees: [turns] and the doc [doc]."""
        self.cosmos.turns = lambda uid: list(turns) if uid == "u-kees" else []
        self.cosmos.beliefs = lambda uid: {_KEES_KEY: dict(doc)} if uid == "u-kees" else {}

    def nothing_to_show(self) -> None:
        dry = self.run_cli("replay-beliefs", "--klas", KLAS_KLOK, "--regels", "1.1")
        self.assertIn("te schrijven: 0 documenten", dry)
        checked = self.run_cli("validate", "--klas", KLAS_KLOK, "--regels", "1.1")
        row = next(line for line in checked.splitlines() if line.startswith("Kees Klok")).split()
        self.assertEqual(row[-4:-1], ["1", "0", "0"])  # compared, |Δμ| > 0.01, level

    def test_after_the_rewrite_the_apps_next_write_matches_the_replay(self):
        self.run_cli("replay-beliefs", "--klas", KLAS_KLOK, "--regels", "1.1", "--apply")
        (_, rewritten, _, _), = self.cosmos.upserts
        replay = rules.replay(_KEES_SEPTEMBER, GOALS, variant=rules.Variant(as_11=True))[_KEES_KEY]
        clock = _kees_as_the_old_build_wrote()["lastUpdatedAt"]
        self.assertEqual(replay.last_at, rules.parse_at("2026-09-04T09:29:00Z"))  # the negative is no write
        self.assertEqual(rewritten["lastUpdatedAt"], clock)
        self.assertEqual((rewritten["alpha"], rewritten["beta"]), rules.decayed(replay, rules.parse_at(clock)))
        self.log(_KEES_SEPTEMBER, rewritten)
        self.nothing_to_show()

        # The app's next write decays from the doc's clock; the replay from
        # its own last write. They meet.
        turns = [*_KEES_SEPTEMBER, _KEES_NOVEMBER]
        self.log(turns, _the_app_writes(rewritten, _KEES_NOVEMBER))
        self.assertIsNone(rules.replay(turns, GOALS, variant=rules.Variant(as_11=True))[_KEES_KEY].first_mastered_at)
        self.nothing_to_show()


# #342: oefeningen the teacher marked as not counting — answers pasted from a
# chatbot. The marking is the field `excluded` on the `turn_history` doc.
_MARK = {"reason": "chatbot", "signs": ["vet", "snel"], "decidedAt": "2026-11-25"}
_PASTED = {"reason": "geplakt", "signs": ["snel"], "decidedAt": "2026-11-25"}
_BUILD_16 = {"clientVersion": "2.16.0+33", "questionType": "completeCodeQuestion"}


def _marked_turn(uid: str, minute: int, subgoal: str, lo: str, quality: str = "correct", signal: str = "positive",
                 strength: str = "strong", mark: dict | None = None, **extra) -> dict:
    """An oefening on 2026-11-23 on build 2.16.0 (formula 1.1.3), an open
    question at home, with the etag Cosmos hands out; [mark] marks it."""
    t = _turn(f"2026-11-23T09:{minute:02d}:00.000Z", subgoal, lo, uid=uid, overallQuality=quality,
              loSignals=[_sig(subgoal, lo, strength, signal)], **_BUILD_16)
    t["_etag"] = f'"etag-{uid}-{t["id"]}"'
    if mark is not None:
        t["excluded"] = mark
    t.update(extra)
    return t


class Exclusion342Test(unittest.TestCase):
    """#342, rule set `1.1.3-eval12`: a marked oefening stays in the log and
    gives nothing — no μ, no stamp, no highest level, no own question, no
    transfer credit — and a follow-up on it does not count it as right
    (#326). A follow-up that is not marked counts, as a follow-up."""

    KEY = ("sg-b", "predict_b1")

    def answer(self, minute: int, quality: str = "correct", mark: dict | None = None, **extra) -> dict:
        signal = "negative" if quality == "wrong" else "positive"
        strength = "moderate" if quality == "partial" else "strong"
        return _marked_turn("u-x", minute, "sg-b", "predict_b1", quality, signal, strength, mark, **extra)

    def follow_up(self, minute: int, quality: str = "correct", depth: int = 1, mark: dict | None = None) -> dict:
        return self.answer(minute, quality, mark, isFollowUp=True, chainDepth=depth)

    def lo(self, turns: list[dict], **kw) -> rules.LoState | None:
        return rules.replay(turns, GOALS, **kw).get(self.KEY)

    def test_the_rule_set_and_the_field(self):
        self.assertEqual(rules.RULES_VERSION, "1.1.3-eval13")
        self.assertTrue(rules.is_excluded({"excluded": _MARK}))
        for t in ({}, {"excluded": None}, {"excluded": {}}, {"excluded": False}):
            self.assertFalse(rules.is_excluded(t))

    def test_a_marked_oefening_gives_nothing(self):
        # Two right answers, the second at hard in the lesson: it stamps.
        lesson = {"difficulty": "hard", "provenance": "supervised"}
        own = [self.answer(0), self.answer(5, **lesson)]
        self.assertIsNotNone(self.lo(own).first_mastered_at)
        marked = [own[0], self.answer(5, mark=_MARK, **lesson)]
        # As if it were not there: no weight, no stamp, no level, no own
        # question, no clock.
        self.assertEqual(self.lo(marked), self.lo(own[:1]))
        self.assertEqual((self.lo(marked).ratchet, self.lo(marked).own_questions), ("medium", 1))
        # Read as the app read it, it is the oefening it was, and the state
        # says where the marking starts.
        app = self.lo(marked, skip_excluded=False)
        at = rules.parse_at(marked[1]["turnAt"])
        self.assertEqual((app.first_mastered_at, app.first_excluded_at), (at, at))
        self.assertEqual(dataclasses.replace(app, first_excluded_at=None), self.lo(own))

    def test_nor_does_its_negative_or_its_transfer_credit(self):
        credit = [{"subgoalId": "sg-a", "loId": "recall_a1", "alphaDelta": 0.5}]
        turns = [self.answer(0), self.answer(5, "wrong", _MARK, transferCredits=credit)]
        st = rules.replay(turns, GOALS)
        self.assertEqual(st[self.KEY], self.lo(turns[:1]))
        self.assertNotIn(("sg-a", "recall_a1"), st)
        app = rules.replay(turns, GOALS, skip_excluded=False)
        self.assertEqual(app[("sg-a", "recall_a1")].n_transfer, 1)
        self.assertGreater(app[self.KEY].beta, 1.0)

    def test_a_marked_own_question_is_none_and_its_follow_up_does_not_finish_it(self):
        turns = [self.answer(0, "partial", _MARK), self.follow_up(1)]
        lo = self.lo(turns)
        self.assertEqual((lo.own_questions, lo.own_right, lo.own_right_open), (0, 0, 0))
        # The follow-up is the student's own answer: it counts, as a
        # follow-up — weak, at medium (§6.2) — and moves no level.
        self.assertEqual(lo.n_follow_up_pos, 1)
        self.assertAlmostEqual(lo.alpha, 1 + rules.WEIGHT["weak"], places=9)
        self.assertIsNone(lo.ratchet)
        # As the app read it, the follow-up finished the partial own
        # question (#326).
        app = self.lo(turns, skip_excluded=False)
        self.assertEqual((app.own_questions, app.own_right, app.own_right_open), (1, 1, 1))

    def test_a_marked_own_question_ends_the_chain_before_it(self):
        # The follow-up is on the marked question, not on the partial one.
        turns = [self.answer(0, "partial"), self.answer(1, "partial", _MARK), self.follow_up(2)]
        lo = self.lo(turns)
        self.assertEqual((lo.own_questions, lo.own_right), (1, 0))

    def test_a_marked_follow_up_finishes_nothing_an_own_one_after_it_does(self):
        partial = self.answer(0, "partial")
        lo = self.lo([partial, self.follow_up(1, mark=_MARK)])
        self.assertEqual((lo.own_right, lo.n_follow_up_pos), (0, 0))
        lo = self.lo([partial, self.follow_up(1, mark=_MARK), self.follow_up(2, depth=2)])
        self.assertEqual((lo.own_right, lo.own_right_open, lo.n_follow_up_pos), (1, 1, 1))

    def test_a_marking_that_moves_only_the_clock_makes_no_difference(self):
        neutral = self.follow_up(1, "partial", mark=_MARK)
        neutral["loSignals"] = [_sig("sg-b", "predict_b1", "weak", "neutral")]
        turns = [self.answer(0), neutral]
        app, without = self.lo(turns, skip_excluded=False), self.lo(turns)
        self.assertNotEqual(app.last_at, without.last_at)
        self.assertFalse(evaluate.marking_differs(app, without))
        # A marked own question does: it is no own question any more.
        own = [self.answer(0), self.answer(1, "partial", _MARK, loSignals=[_sig("sg-b", "predict_b1", "weak", "neutral")])]
        self.assertTrue(evaluate.marking_differs(self.lo(own, skip_excluded=False), self.lo(own)))


# #342: a class of one made-up student, on build 2.16.0. On 2026-11-23 she
# answers recall_a1, write_a2, fix_a3 and predict_b1 right at medium, the
# last with a follow-up, neutral, that the teacher later marks (pasted). Then
# recall_a1, write_a2 and fix_a3 right at hard, three answers marked too (a
# chatbot): each stamps its LO, at hard. Then fix_a3 right at hard again,
# her own: without the marked ones that is where fix_a3 stamps. Her docs are
# what the app wrote, which knows no marking. Two stamps the replay does not
# give: write_a2 got its stamp at 09:01 (an older rewrite), predict_b1 on
# 11-09.
KLAS_MARKEER = "6MARKEER"
ACCOUNTS += [
    {"uid": "u-mila", "firstName": "Mila", "lastName": "Markeer", "className": KLAS_MARKEER,
     "updatedAt": "2026-11-23T09:20:05Z", "calibration": {"difficulty": "hard"}},
]
_MILA_NOW = dt.datetime(2026, 11, 26, 18, 0, tzinfo=dt.timezone.utc)
_HARD_ANSWER = {"difficulty": "hard"}  # asked at medium's calibration: a positive at calibration
_RECALL, _WRITE, _FIX, _PREDICT = ("sg-a", "recall_a1"), ("sg-a", "write_a2"), ("sg-a", "fix_a3"), ("sg-b", "predict_b1")
_mila = lambda minute, key, *a, **k: _marked_turn("u-mila", minute, key[0], key[1], *a, **k)  # noqa: E731
TURNS["u-mila"] = [
    _mila(0, _RECALL), _mila(1, _WRITE), _mila(2, _FIX), _mila(3, _PREDICT),
    _mila(4, _PREDICT, "partial", "neutral", "weak", mark=_PASTED, isFollowUp=True, chainDepth=1),
    _mila(10, _RECALL, mark=_MARK, **_HARD_ANSWER),
    _mila(11, _WRITE, mark=_MARK, **_HARD_ANSWER),
    _mila(12, _FIX, mark=_MARK, **_HARD_ANSWER),
    _mila(20, _FIX, **_HARD_ANSWER),
]


def _mila_as_the_app_wrote() -> dict[tuple[str, str], dict]:
    docs = {}
    for key, s in rules.replay(TURNS["u-mila"], GOALS, skip_excluded=False).items():
        doc = _as_the_app_wrote("u-mila", key, s)
        doc.update(ownQuestions=s.own_questions, ownQuestionsRight=s.own_right, ownQuestionsRightNonMcq=s.own_right_open)
        docs[key] = doc
    docs[_WRITE]["firstMasteredAt"] = "2026-11-23T09:01:01.000Z"
    docs[_PREDICT]["firstMasteredAt"] = "2026-11-09T21:00:00.000Z"
    return docs


MILA_STORED = _mila_as_the_app_wrote()


class _MilaTest(_CommandTest):
    def setUp(self):
        super().setUp()
        patch = mock.patch.object(evaluate, "_now", lambda: _MILA_NOW)
        patch.start()
        self.addCleanup(patch.stop)
        self.stored = {k: dict(v) for k, v in MILA_STORED.items()}
        self.cosmos.beliefs = lambda uid: {k: dict(v) for k, v in self.stored.items()} if uid == "u-mila" else {}

    def row(self, stdout: str, columns: int) -> list[str]:
        line = next(line for line in stdout.splitlines() if line.startswith("Mila Markeer"))
        return line.split()[-columns:]

    def written(self) -> dict[str, dict]:
        return {doc["loId"]: doc for coll, doc, _, _ in self.cosmos.upserts if coll == "lo_beliefs"}

    def backups(self) -> list[Path]:
        return sorted((self.tmp / "backups").glob("*.json"))


class ReplayBeliefsExcluded342Test(_MilaTest):
    """`replay-beliefs --uitgesloten` (#342) against the fake Cosmos: it
    replays with and without the marked oefeningen and lowers, on an LO where
    the two differ, only what the marked ones gave."""

    def without(self) -> dict:
        return rules.replay(TURNS["u-mila"], GOALS, stamps=evaluate.doc_stamps(MILA_STORED))

    def test_a_dry_run_counts_and_writes_nothing(self):
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten")

        # docs · marked · differ · to write · stamp gone · later · level lower · α/β · calibration · counts · build
        self.assertEqual(self.row(stdout, 11), ["4", "4", "3", "3", "1", "1", "2", "3", "2", "3", "2.16.0+33"])
        self.assertIn("te schrijven: 3 documenten bij 1 leerling(en) — stempel weg 1, stempel later 1", stdout)
        self.assertIn("Een leerdoel zonder verschil blijft onaangeroerd.", stdout)
        self.assertIn("weer open (#325)", stdout)
        self.assertIn("Droge run: er is niets geschreven", stdout)
        self.assertEqual((self.cosmos.upserts, self.backups()), ([], []))

    def test_without_the_flag_nothing_is_lowered(self):
        # The plain rewrite is one-way (#168): it keeps every stamp, level
        # and count, and only writes α and β of the replay without.
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER)
        self.assertEqual(self.row(stdout, 13)[:9], ["4", "4", "3", "0", "0", "0", "3", "0", "0"])

    def test_apply_lowers_only_what_the_marked_oefeningen_gave(self):
        backed_up_before = []
        upsert = self.cosmos.upsert

        def watched(coll, doc, pk, etag=None):
            backed_up_before.append(bool(self.backups()))
            return upsert(coll, doc, pk, etag)

        self.cosmos.upsert = watched
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten", "--apply")

        self.assertEqual(backed_up_before, [True, True, True])
        self.assertIn("replay-beliefs-uitgesloten", self.backups()[0].name)
        self.assertEqual(len(json.loads(self.backups()[0].read_text(encoding="utf-8"))["lo_beliefs"]), 4)
        written = self.written()
        # predict_b1: a marked follow-up moved its clock and nothing else,
        # so its stamp of 11-09, which the replay does not give, is not
        # touched.
        self.assertEqual(sorted(written), ["fix_a3", "recall_a1", "write_a2"])
        lowered = {"alpha", "beta", "lastUpdatedAt", "firstMasteredAt", "lastPositiveAtCalibratedAt",
                   "highestPositiveDifficulty", "ownQuestions", "ownQuestionsRight", "ownQuestionsRightNonMcq"}
        for coll, doc, pk, etag in self.cosmos.upserts:
            before = MILA_STORED[(doc["subgoalId"], doc["loId"])]
            self.assertEqual((coll, pk, etag), ("lo_beliefs", "u-mila", before["_etag"]))
            self.assertLessEqual({k for k in set(doc) | set(before) if doc.get(k) != before.get(k)}, lowered)
        without = self.without()
        counts = lambda d: (d["ownQuestions"], d["ownQuestionsRight"], d["ownQuestionsRightNonMcq"])  # noqa: E731

        # recall_a1: the stamp fell on the marked oefening — gone, and the
        # doc does not read as mastered any more; level, positive at
        # calibration and counts back to her own answer.
        recall = written["recall_a1"]
        self.assertNotIn("firstMasteredAt", recall)
        self.assertIsNone(evaluate.app_stamp(recall))
        self.assertEqual(recall["highestPositiveDifficulty"], "medium")
        self.assertEqual(recall["lastPositiveAtCalibratedAt"], "2026-11-23T09:00:00.000Z")
        self.assertEqual(counts(recall), (1, 1, 1))
        self.assertEqual(counts(MILA_STORED[_RECALL]), (2, 2, 2))
        self.assertEqual((recall["alpha"], recall["beta"]),
                         rules.decayed(without[_RECALL], rules.parse_at(recall["lastUpdatedAt"])))
        self.assertEqual(recall["lastUpdatedAt"], MILA_STORED[_RECALL]["lastUpdatedAt"])
        # write_a2: the doc's stamp is from before the first marked
        # oefening: it stays. The rest is lowered as on recall_a1.
        write = written["write_a2"]
        self.assertEqual(write["firstMasteredAt"], "2026-11-23T09:01:01.000Z")
        self.assertEqual((write["highestPositiveDifficulty"], counts(write)), ("medium", (1, 1, 1)))
        # fix_a3: without the marked oefening it stamps on her own answer at
        # 09:20: later. That one was at hard, so the level stays.
        fix = written["fix_a3"]
        self.assertEqual(fix["firstMasteredAt"], "2026-11-23T09:20:00.000Z")
        self.assertEqual(MILA_STORED[_FIX]["firstMasteredAt"], "2026-11-23T09:12:01.000Z")
        self.assertEqual(fix["highestPositiveDifficulty"], "hard")
        self.assertEqual(fix["lastPositiveAtCalibratedAt"], MILA_STORED[_FIX]["lastPositiveAtCalibratedAt"])
        self.assertEqual((counts(fix), counts(MILA_STORED[_FIX])), ((2, 2, 2), (3, 3, 3)))
        self.assertIn("geschreven 3, conflicten 0", stdout)
        self.assertIn(f"Controleer met: evaluate.py validate --klas {KLAS_MARKEER}\n", stdout)

    def test_validate_reads_the_lowered_docs_as_the_replay_and_a_second_run_has_nothing(self):
        before = self.run_cli("validate", "--klas", KLAS_MARKEER)
        self.assertEqual(self.row(before, 5), ["4", "4", "3", "2", "2.16.0+33"])
        self.assertIn("Oefeningen die niet meetellen (markeer, #342), overgeslagen in de herspeling: Mila Markeer (4).", before)
        self.assertIn(f"replay-beliefs --klas {KLAS_MARKEER} --uitgesloten", before)

        self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten", "--apply")
        self.stored.update({(d["subgoalId"], d["loId"]): d for d in self.written().values()})
        self.cosmos.upserts.clear()

        self.assertEqual(self.row(self.run_cli("validate", "--klas", KLAS_MARKEER), 5), ["4", "4", "0", "0", "2.16.0+33"])
        again = self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten")
        self.assertIn("te schrijven: 0 documenten", again)
        self.assertEqual(self.row(again, 11)[:4], ["4", "4", "3", "0"])

    def test_it_refuses_in_the_lesson_time_of_the_class(self):
        # 18:00 UTC on Thursday is 19:00 in Belgium.
        self.cosmos.classes = lambda: {
            "classes": [{"name": KLAS_MARKEER, "lessons": [{"weekday": 4, "start": "18:55", "end": "20:00"}]}]
        }
        with self.assertRaises(SystemExit) as stop:
            self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten", "--apply")
        self.assertIn(f"{KLAS_MARKEER} heeft nu les volgens het lesrooster", str(stop.exception.code))
        self.assertEqual((self.cosmos.upserts, self.backups()), ([], []))


# #352: Mila's bars as the app keeps them. Both subgoals finished on 11-23
# with every core LO mastered, so 1.0, and the root the average.
_MILA_AT = "2026-11-23T09:20:30.000Z"
_MILA_BARS = {
    gid: {"id": f"u-mila_{gid}", "uid": "u-mila", "goalId": gid, "progress": 1.0, "updatedAt": _MILA_AT,
          "lastSessionAt": _MILA_AT, "_etag": f"p-{gid}", **({} if gid == "g-root" else {"advancedAt": _MILA_AT})}
    for gid in ("sg-a", "sg-b", "g-root")
}


class ReplayBeliefsBars352Test(_MilaTest):
    """`replay-beliefs --uitgesloten` lowers the bar in `progress` of a
    subgoal where it takes a stamp away, and of its root (#352): the app
    never lowers the bar of a finished subgoal itself."""

    def setUp(self):
        super().setUp()
        self.bars = {k: dict(v) for k, v in _MILA_BARS.items()}
        self.cosmos.progress = lambda uid: {k: dict(v) for k, v in self.bars.items()} if uid == "u-mila" else {}

    def bars_written(self) -> dict[str, tuple[dict, str]]:
        return {doc["goalId"]: (doc, etag) for coll, doc, _, etag in self.cosmos.upserts if coll == "progress"}

    def apply(self) -> str:
        return self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten", "--apply")

    def test_a_dry_run_counts_the_bars_and_writes_nothing(self):
        stdout = self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten")
        self.assertIn("balk lager (progress, #352): 1 subdoel(en) en 1 hoofddoel(en) bij 1 leerling(en).", stdout)
        self.assertEqual((self.cosmos.upserts, self.backups()), ([], []))

    def test_apply_lowers_the_bar_to_the_share_and_the_root_to_the_average(self):
        stdout = self.apply()

        # The beliefs first, then the bars, all after the back-up, which
        # holds the bars too.
        self.assertEqual([c for c, *_ in self.cosmos.upserts], ["lo_beliefs"] * 3 + ["progress"] * 2)
        backup = json.loads(self.backups()[0].read_text(encoding="utf-8"))
        self.assertEqual(sorted(p["goalId"] for p in backup["progress"]), ["g-root", "sg-a", "sg-b"])
        written = self.bars_written()
        # sg-b: no stamp went, so its bar is not touched.
        self.assertEqual(sorted(written), ["g-root", "sg-a"])
        # sg-a: recall_a1 lost its stamp, write_a2 and fix_a3 keep one: 2
        # of 3. Only the number changes: advancedAt stays (the student keeps
        # working where she is), and so do the clocks.
        sg_a, etag = written["sg-a"]
        self.assertAlmostEqual(sg_a["progress"], 2 / 3)
        self.assertEqual(etag, "p-sg-a")
        self.assertEqual({k for k in sg_a if sg_a[k] != _MILA_BARS["sg-a"][k]}, {"progress"})
        self.assertEqual(sg_a["advancedAt"], _MILA_AT)
        # The root: the average of sg-a and sg-b, as the app computes it.
        root, etag = written["g-root"]
        self.assertAlmostEqual(root["progress"], (2 / 3 + 1.0) / 2)
        self.assertEqual((etag, set(root) - {"progress"} <= set(_MILA_BARS["g-root"])), ("p-g-root", True))
        self.assertIn("balken geschreven 2, conflicten 0\n", stdout)

    def test_a_bar_already_lower_stays_and_so_does_its_root(self):
        self.bars["sg-a"]["progress"] = 0.5
        self.apply()
        self.assertEqual(self.bars_written(), {})
        self.assertEqual(len(self.written()), 3)

    def test_a_belief_that_was_not_written_holds_back_its_bar_and_root(self):
        upsert = self.cosmos.upsert

        def conflicting(coll, doc, pk, etag=None):
            if coll == "lo_beliefs" and doc["loId"] == "recall_a1":
                raise _Conflict()
            return upsert(coll, doc, pk, etag)

        self.cosmos.upsert = conflicting
        stdout = self.apply()
        self.assertEqual(self.bars_written(), {})
        self.assertIn("balken geschreven 0, conflicten 0, wachten op een volgende run 2", stdout)

    def test_a_second_run_lowers_no_bar(self):
        self.apply()
        self.stored.update({(d["subgoalId"], d["loId"]): d for d in self.written().values()})
        self.bars.update({gid: doc for gid, (doc, _) in self.bars_written().items()})
        self.cosmos.upserts.clear()
        again = self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten")
        self.assertIn("balk lager (progress, #352): 0 subdoel(en) en 0 hoofddoel(en) bij 0 leerling(en).", again)


class LoweredBars352Test(unittest.TestCase):
    """`lowered_bars` (#352) on its own: only the subgoals given, only
    lower, the root as the app averages it."""

    BARS = {gid: {"goalId": gid, "progress": 1.0} for gid in ("sg-a", "sg-b", "g-root")}

    @staticmethod
    def mastered(*keys: tuple[str, str]) -> dict:
        return {k: {"subgoalId": k[0], "loId": k[1], "firstMasteredAt": "2026-11-23T09:00:00.000Z"} for k in keys}

    def test_a_subgoal_not_given_stays_even_above_its_stamps(self):
        # sg-b's 1.0 is from before #161, not from a stamp taken away.
        planned = evaluate.lowered_bars(GOALS, self.BARS, self.mastered(_RECALL), {"sg-a"})
        self.assertEqual([(new["goalId"], new["progress"]) for _, new in planned], [("sg-a", 1 / 3), ("g-root", 2 / 3)])

    def test_a_missing_subgoal_counts_zero_in_the_root(self):
        bars = {gid: doc for gid, doc in self.BARS.items() if gid != "sg-b"}
        planned = evaluate.lowered_bars(GOALS, bars, self.mastered(_RECALL, _WRITE), {"sg-a"})
        self.assertEqual([new["progress"] for _, new in planned], [2 / 3, 1 / 3])

    def test_optional_los_do_not_count_and_without_core_los_the_bar_is_full(self):
        goals = {**GOALS, "sg-a": {**GOALS["sg-a"], "objectives": [
            {**lo, "optional": lo["id"] == "fix_a3"} for lo in GOALS["sg-a"]["objectives"]]}}
        self.assertEqual(evaluate.mastered_share(goals["sg-a"], self.mastered(_RECALL)), 1 / 2)
        self.assertEqual(evaluate.mastered_share({"id": "x", "objectives": []}, {}), 1.0)

    def test_nothing_is_raised_and_a_goal_without_a_doc_gets_none(self):
        bars = {"sg-a": {"goalId": "sg-a", "progress": 0.2}}
        self.assertEqual(evaluate.lowered_bars(GOALS, bars, self.mastered(_RECALL), {"sg-a", "sg-b"}), [])


# #351: `--uitgesloten --regels 1.1` replays by build too. A class of three
# made-up students on builds from before 1.1 and after. Their docs are what
# the app keeps since the rewrite with 1.1 at its release (09-11), which
# knows no marking: α, β, the positive at calibration and the counts of
# 1.1, the higher level of 1.1 and by build (`_kept_level`), the earliest
# stamp of the two.
#
# Hanne: on 10-14 a build from before #276 (2.11.0) raised write_a2 to
# `hard` from a question on fix_a3; 1.1 raises only the target. On 11-23 a
# marked answer on write_a2 at hard. Without it 1.1 has no level on
# write_a2, by build still `hard`: earned without a marked answer (#168).
#
# Lars: recall_a1 right at medium, then on 2.11.0 a marked question on
# fix_a3 whose grader named recall_a1 at hard: by build that raised
# recall_a1 to `hard`; 1.1, which raises the target only, did not see it.
#
# Sven: three right answers on recall_a1 at medium on 2.12.0, asked under
# his calibration (no positive at calibration, no forgetting), then on
# 11-23 a marked one at medium and his own at hard. By build he stamps on
# his own answer with or without the marked one; 1.1 forgets the old ones
# and stamps there only with it.
KLAS_BEIDE = "6BEIDE"
ACCOUNTS += [
    {"uid": uid, "firstName": first, "lastName": last, "className": KLAS_BEIDE,
     "updatedAt": "2026-11-23T09:20:05Z", "calibration": {"difficulty": "hard"}}
    for uid, first, last in (("u-hanne", "Hanne", "Hoog"), ("u-lars", "Lars", "Laag"), ("u-sven", "Sven", "Stempel"))
]
_BUILD_11 = {"clientVersion": "2.11.0+28", "questionType": "completeCodeQuestion"}
_RULES_11 = rules.Variant(as_11=True)


def _sg_a_turn(uid: str, at: str, lo: str, signals: list[dict], build: dict, mark: dict | None = None,
               **extra) -> dict:
    """An open question on an LO of sg-a, with the etag Cosmos hands out;
    [mark] marks it."""
    t = _turn(at, "sg-a", lo, uid=uid, loSignals=signals, **{**build, **extra})
    t["_etag"] = f'"etag-{uid}-{t["id"]}"'
    if mark is not None:
        t["excluded"] = mark
    return t


TURNS["u-hanne"] = [
    _sg_a_turn("u-hanne", "2026-10-14T09:00:00.000Z", "fix_a3", [_sig("sg-a", "fix_a3"), _sig("sg-a", "write_a2")],
               _BUILD_11, **_HARD),
    _sg_a_turn("u-hanne", "2026-11-23T09:10:00.000Z", "write_a2", [_sig("sg-a", "write_a2")], _BUILD_16, _MARK,
               **_HARD),
]
TURNS["u-lars"] = [
    _sg_a_turn("u-lars", "2026-10-14T09:00:00.000Z", "recall_a1", [_sig("sg-a", "recall_a1")], _BUILD_11),
    _sg_a_turn("u-lars", "2026-10-14T09:05:00.000Z", "fix_a3", [_sig("sg-a", "fix_a3"), _sig("sg-a", "recall_a1", "weak")],
               _BUILD_11, _MARK, **_HARD),
]
_UNDER_CALIBRATION = {"calibrationBefore": "hard"}
TURNS["u-sven"] = [
    *[_sg_a_turn("u-sven", f"2026-10-14T09:0{m}:00.000Z", "recall_a1", [_sig("sg-a", "recall_a1")], _BUILD_12,
                 **_UNDER_CALIBRATION) for m in range(3)],
    _sg_a_turn("u-sven", "2026-11-23T09:10:00.000Z", "recall_a1", [_sig("sg-a", "recall_a1")], _BUILD_16, _MARK,
               **_UNDER_CALIBRATION),
    _sg_a_turn("u-sven", "2026-11-23T09:20:00.000Z", "recall_a1", [_sig("sg-a", "recall_a1", "moderate")], _BUILD_16,
               **_HARD),
]
_SVEN_STAMP = dt.datetime(2026, 11, 23, 9, 20, tzinfo=dt.timezone.utc)


def _as_the_app_keeps(uid: str) -> dict[tuple[str, str], dict]:
    eleven = rules.replay(TURNS[uid], GOALS, variant=_RULES_11, skip_excluded=False)
    by_build = rules.replay(TURNS[uid], GOALS, skip_excluded=False)
    docs = {}
    for key, s in eleven.items():
        b = by_build[key]
        stamp = min((at for at in (s.first_mastered_at, b.first_mastered_at) if at is not None), default=None)
        kept = dataclasses.replace(s, ratchet=evaluate._kept_level(s, b), first_mastered_at=stamp)
        doc = _as_the_app_wrote(uid, key, kept)
        doc.update(ownQuestions=s.own_questions, ownQuestionsRight=s.own_right, ownQuestionsRightNonMcq=s.own_right_open)
        docs[key] = doc
    return docs


class _TwoRuleSetsTest(_CommandTest):
    KLAS = KLAS_BEIDE
    UIDS = ("u-hanne", "u-lars", "u-sven")

    def setUp(self):
        super().setUp()
        patch = mock.patch.object(evaluate, "_now", lambda: _MILA_NOW)
        patch.start()
        self.addCleanup(patch.stop)
        self.stored = {uid: self.keeps(uid) for uid in self.UIDS}
        self.cosmos.beliefs = lambda uid: {k: dict(v) for k, v in self.stored.get(uid, {}).items()}

    def keeps(self, uid: str) -> dict[tuple[str, str], dict]:
        return _as_the_app_keeps(uid)

    def run_lowering(self, *extra: str) -> str:
        return self.run_cli("replay-beliefs", "--klas", self.KLAS, "--uitgesloten", *extra)

    def written(self) -> dict[tuple[str, str, str], dict]:
        return {(doc["uid"], doc["subgoalId"], doc["loId"]): doc for coll, doc, _, _ in self.cosmos.upserts
                if coll == "lo_beliefs"}

    def take_written(self) -> None:
        """The docs as the run left them, for the next run."""
        for (uid, sg, lo), doc in self.written().items():
            self.stored[uid][(sg, lo)] = doc
        self.cosmos.upserts.clear()

    def row(self, stdout: str, name: str, columns: int) -> list[str]:
        line = next(line for line in stdout.splitlines() if line.startswith(name))
        return line.split()[-columns:]


class ReplayBeliefsBothRules351Test(_TwoRuleSetsTest):
    """`replay-beliefs --uitgesloten --regels 1.1` (#351) decides on the
    replay with 1.1 and the one by build, with and without the marked
    oefeningen: the level goes to the one `validate` keeps without them
    (`_kept_level`), and a stamp a replay without them still gives stays."""

    def apply(self) -> str:
        return self.run_lowering("--regels", "1.1", "--apply")

    def test_a_level_an_old_build_raised_from_the_side_without_a_marked_answer_stays(self):
        key = ("sg-a", "write_a2")
        without = rules.replay(TURNS["u-hanne"], GOALS, variant=_RULES_11)[key]
        by_build = rules.replay(TURNS["u-hanne"], GOALS)[key]
        self.assertEqual((without.ratchet, by_build.ratchet, self.stored["u-hanne"][key]["highestPositiveDifficulty"]),
                         (None, "hard", "hard"))

        self.apply()
        # The marked answer comes off α, β and the counts; the level stays.
        doc = self.written()[("u-hanne", *key)]
        self.assertEqual(doc["highestPositiveDifficulty"], "hard")
        self.assertEqual((doc["ownQuestions"], doc["ownQuestionsRight"]), (0, 0))

    def test_a_level_a_marked_oefening_of_an_old_build_gave_comes_down(self):
        key = ("sg-a", "recall_a1")
        marked = lambda **kw: rules.replay(TURNS["u-lars"], GOALS, skip_excluded=False, **kw)[key].ratchet  # noqa: E731
        # 1.1 did not see it: only by build did the marked side signal raise it.
        self.assertEqual((marked(variant=_RULES_11), marked()), ("medium", "hard"))
        self.assertEqual(self.stored["u-lars"][key]["highestPositiveDifficulty"], "hard")

        self.apply()
        self.assertEqual(self.written()[("u-lars", *key)]["highestPositiveDifficulty"], "medium")

    def test_a_stamp_only_the_replay_by_build_without_them_gives_stays(self):
        key = ("sg-a", "recall_a1")
        without = lambda **kw: rules.replay(TURNS["u-sven"], GOALS, **kw)[key].first_mastered_at  # noqa: E731
        self.assertEqual((without(variant=_RULES_11), without()), (None, _SVEN_STAMP))
        self.assertEqual(
            rules.replay(TURNS["u-sven"], GOALS, variant=_RULES_11, skip_excluded=False)[key].first_mastered_at,
            _SVEN_STAMP)
        stamp = self.stored["u-sven"][key]["firstMasteredAt"]

        self.apply()
        # The marked answer comes off α, β and the counts; the stamp stays.
        doc = self.written()[("u-sven", *key)]
        self.assertEqual(doc["firstMasteredAt"], stamp)
        self.assertEqual((doc["ownQuestions"], doc["ownQuestionsRight"]), (4, 4))

    def test_the_dry_run_counts_what_the_two_rule_sets_lower(self):
        stdout = self.run_lowering("--regels", "1.1")
        # docs · marked · differ · to write · stamp gone · later · level lower · α/β · calibration · counts
        rows = {name: self.row(stdout, name, 11) for name in ("Hanne Hoog", "Lars Laag", "Sven Stempel")}
        self.assertEqual(rows["Hanne Hoog"], ["2", "1", "1", "1", "0", "0", "0", "1", "1", "1", "2.16.0+33"])
        self.assertEqual(rows["Lars Laag"], ["2", "1", "2", "2", "0", "0", "2", "2", "1", "1", "2.11.0+28"])
        self.assertEqual(rows["Sven Stempel"], ["1", "1", "1", "1", "0", "0", "0", "1", "0", "1", "2.16.0+33"])
        self.assertIn("met de regels van 1.1 en met die per build, zoals de app rekende (#351)", stdout)
        self.assertEqual(self.cosmos.upserts, [])

    def test_a_second_run_has_nothing_to_write_and_validate_keeps_every_level(self):
        self.apply()
        self.take_written()
        again = self.run_lowering("--regels", "1.1")
        self.assertIn("te schrijven: 0 documenten", again)
        after = self.run_cli("validate", "--klas", KLAS_BEIDE, "--regels", "1.1")
        for name in ("Hanne Hoog", "Lars Laag", "Sven Stempel"):
            # compared · |d mean| > 0.01 · highest level different
            self.assertEqual(self.row(after, name, 4)[1:3], ["0", "0"], name)

    def test_without_the_flag_the_replay_by_build_decides_alone(self):
        self.run_lowering("--apply")
        written = self.written()
        self.assertEqual(written[("u-hanne", "sg-a", "write_a2")]["highestPositiveDifficulty"], "hard")
        self.assertEqual(written[("u-lars", "sg-a", "recall_a1")]["highestPositiveDifficulty"], "medium")
        self.assertEqual(written[("u-sven", "sg-a", "recall_a1")]["firstMasteredAt"],
                         self.stored["u-sven"][("sg-a", "recall_a1")]["firstMasteredAt"])


class LoweredBelief351Test(unittest.TestCase):
    """`marking_differs` and `lowered_belief` with the pair by build (#351),
    on states built by hand: α and β of the doc are those of the replay
    without, so only the stamp and the level can move."""

    AT = dt.datetime(2026, 11, 23, 9, 10, tzinfo=dt.timezone.utc)

    def state(self, ratchet: str | None = None, stamp: dt.datetime | None = None,
              marked: bool = False) -> rules.LoState:
        return rules.LoState(alpha=3.0, beta=1.0, last_at=self.AT, ratchet=ratchet, first_mastered_at=stamp,
                             first_excluded_at=self.AT if marked else None)

    def doc(self, **fields) -> dict:
        return _belief_doc("u-x", ("sg-a", "recall_a1"), 3.0, 1.0, lastUpdatedAt=evaluate._app_iso(self.AT), **fields)

    def lowered(self, doc: dict, marked: tuple, without: tuple) -> dict:
        """[marked] and [without]: the state with `--regels`, then by build."""
        return evaluate.lowered_belief(doc, marked[0], without[0], (marked[1], without[1]))

    def test_an_lo_differs_where_only_the_pair_by_build_does(self):
        same = (self.state("medium", marked=True), self.state("medium"))
        by_build = (self.state("hard", marked=True), self.state("medium"))
        self.assertFalse(evaluate.marking_differs(*same))
        self.assertTrue(evaluate.marking_differs(*same, by_build))
        self.assertFalse(evaluate.marking_differs(*same, same))

    def test_the_level_goes_down_to_the_one_validate_keeps_without_them(self):
        level = lambda doc, marked, without: self.lowered(  # noqa: E731
            self.doc(highestPositiveDifficulty=doc), tuple(self.state(r, marked=True) for r in marked),
            tuple(self.state(r) for r in without)).get("highestPositiveDifficulty")
        # 1.1 never saw it; by build the marked oefening gave it.
        self.assertEqual(level("hard", ("medium", "hard"), (None, "medium")), "medium")
        # By build it was earned without them: it stays.
        self.assertEqual(level("hard", ("hard", "hard"), (None, "hard")), "hard")
        # Neither replay without them has a level: it goes.
        self.assertIsNone(level("medium", (None, "hard"), (None, None)))
        # Never up, and a level no replay with them reaches is not theirs.
        self.assertEqual(level("easy", ("hard", "hard"), ("medium", "medium")), "easy")
        self.assertEqual(level("hard", ("medium", "medium"), ("easy", "easy")), "hard")

    def test_a_stamp_stays_moves_to_the_earliest_later_one_or_goes(self):
        hour = dt.timedelta(hours=1)
        doc = self.doc(firstMasteredAt=evaluate._app_iso(self.AT + dt.timedelta(seconds=1)))
        marked = (self.state(stamp=self.AT, marked=True), self.state(stamp=self.AT, marked=True))
        stamp = lambda r, b: self.lowered(  # noqa: E731
            doc, marked, (self.state(stamp=r), self.state(stamp=b))).get("firstMasteredAt")
        self.assertEqual(stamp(None, self.AT - hour), doc["firstMasteredAt"])
        self.assertEqual(stamp(self.AT + 2 * hour, self.AT + hour), evaluate._app_iso(self.AT + hour))
        self.assertEqual(stamp(self.AT + 2 * hour, None), evaluate._app_iso(self.AT + 2 * hour))
        self.assertIsNone(stamp(None, None))


# #351: a second run of `--uitgesloten` has nothing to write. A made-up
# student on 2.16.0 (the mastery guard of #311). recall_a1 right at hard in
# the lesson, then right from the side of a question on write_a2: over the
# bar, but one right own question, so no stamp. A marked right answer on
# recall_a1 makes it two: it stamps there. Then a weak side signal. With the
# stamp on the doc the app guards it there (#327): forgetting would take it
# under the bar, so the weight is added without. Without the marked answer
# there is no stamp, and nothing to guard on.
KLAS_WACHT = "6WACHT"
ACCOUNTS += [
    {"uid": "u-ward", "firstName": "Ward", "lastName": "Wacht", "className": KLAS_WACHT,
     "updatedAt": "2026-11-23T09:20:05Z", "calibration": {"difficulty": "medium"}},
]
TURNS["u-ward"] = [
    _sg_a_turn("u-ward", "2026-11-23T09:00:00.000Z", "recall_a1", [_sig("sg-a", "recall_a1")], _BUILD_16,
               difficulty="hard", provenance="supervised"),
    _sg_a_turn("u-ward", "2026-11-23T09:05:00.000Z", "write_a2", [_sig("sg-a", "write_a2"), _sig("sg-a", "recall_a1")],
               _BUILD_16),
    _sg_a_turn("u-ward", "2026-11-23T09:10:00.000Z", "recall_a1", [_sig("sg-a", "recall_a1")], _BUILD_16, _MARK),
    _sg_a_turn("u-ward", "2026-11-23T09:20:00.000Z", "write_a2",
               [_sig("sg-a", "write_a2"), _sig("sg-a", "recall_a1", "weak")], _BUILD_16),
]
_WARD_KEY = ("sg-a", "recall_a1")
_WARD_MARKED = dt.datetime(2026, 11, 23, 9, 10, tzinfo=dt.timezone.utc)


def _ward_as_the_app_wrote() -> dict[tuple[str, str], dict]:
    docs = {}
    for key, s in rules.replay(TURNS["u-ward"], GOALS, skip_excluded=False).items():
        doc = _as_the_app_wrote("u-ward", key, s)
        doc.update(ownQuestions=s.own_questions, ownQuestionsRight=s.own_right, ownQuestionsRightNonMcq=s.own_right_open)
        docs[key] = doc
    return docs


class ReplayBeliefsSecondRun351Test(_TwoRuleSetsTest):
    """A second run of `replay-beliefs --uitgesloten` has nothing to write
    (#351). The replays with the marked oefeningen read the stamps the app
    read, a stamp an earlier run took away included; the replays without
    them the stamps the rewrite leaves, as `validate` reads them after."""

    KLAS = KLAS_WACHT
    UIDS = ("u-ward",)

    def keeps(self, uid: str) -> dict[tuple[str, str], dict]:
        return _ward_as_the_app_wrote()

    def test_the_premise_the_stamp_on_the_doc_guards_the_replay_without(self):
        stamp = evaluate.doc_stamps(self.stored["u-ward"])
        self.assertEqual(stamp, {_WARD_KEY: _WARD_MARKED + dt.timedelta(seconds=1)})
        guarded = rules.replay(TURNS["u-ward"], GOALS, stamps=stamp)[_WARD_KEY]
        free = rules.replay(TURNS["u-ward"], GOALS)[_WARD_KEY]
        self.assertIsNone(free.first_mastered_at)
        self.assertGreater(guarded.alpha, free.alpha + 1)

    def test_the_stamp_goes_and_alpha_beta_are_the_replay_without_it(self):
        self.run_lowering("--apply")
        doc = self.written()[("u-ward", *_WARD_KEY)]
        self.assertNotIn("firstMasteredAt", doc)
        self.assertIsNone(evaluate.app_stamp(doc))
        free = rules.replay(TURNS["u-ward"], GOALS)[_WARD_KEY]
        self.assertEqual((doc["alpha"], doc["beta"]), rules.decayed(free, rules.parse_at(doc["lastUpdatedAt"])))

    def test_a_second_run_has_nothing_to_write_and_validate_matches(self):
        for flags in ((), ("--regels", "1.1")):
            with self.subTest(flags=flags):
                self.stored = {"u-ward": _ward_as_the_app_wrote()}
                self.cosmos.upserts.clear()
                self.run_lowering(*flags, "--apply")
                self.assertEqual(len(self.written()), 1)
                self.take_written()
                again = self.run_lowering(*flags)
                self.assertIn("te schrijven: 0 documenten", again)
                # docs · compared · |d mean| > 0.01 · highest level different · last build
                self.assertEqual(self.row(self.run_cli("validate", "--klas", KLAS_WACHT, *flags), "Ward Wacht", 5),
                                 ["2", "2", "0", "0", "2.16.0+33"])

    def test_the_replay_with_them_reads_the_stamp_an_earlier_run_took(self):
        self.run_lowering("--apply")
        self.take_written()
        after = self.stored["u-ward"]
        self.assertEqual(evaluate.doc_stamps(after), {})
        turns = self.cosmos.turns("u-ward")
        marked = rules.replay(turns, GOALS, skip_excluded=False)
        self.assertEqual(evaluate.marked_stamps(turns, after, [marked]), {_WARD_KEY: _WARD_MARKED})


class LoweringRounds351Test(_MilaTest):
    """An LO whose stamp has not settled after `LOWERING_ROUNDS` replays
    is not rewritten, and the dry run names it (#351); the LOs that did
    settle are. Mila needs two rounds: recall_a1 loses its stamp and fix_a3
    gets a later one, so the replays without read other stamps the second
    time. write_a2 keeps its stamp from before the marked oefeningen."""

    def plan(self) -> tuple:
        return evaluate.lowering_plan(TURNS["u-mila"], GOALS, MILA_STORED, rules.CURRENT)

    def test_two_rounds_settle_it(self):
        differ, planned, unsettled = self.plan()
        self.assertEqual((sorted(lo for _, lo in planned), unsettled), (["fix_a3", "recall_a1", "write_a2"], []))

    def test_one_round_leaves_the_moving_stamps_unwritten_and_names_them(self):
        with mock.patch.object(evaluate, "LOWERING_ROUNDS", 1):
            differ, planned, unsettled = self.plan()
            self.assertEqual(unsettled, [_FIX, _RECALL])
            self.assertEqual(sorted(lo for _, lo in planned), ["write_a2"])
            self.assertEqual(len(differ), 3)

            dry = self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten")
            self.assertIn("let op: na 1 herspeling(en) zonder de gemarkeerde oefeningen kwam de stempel", dry)
            self.assertIn("niet herschreven en blijven zoals ze zijn; meld het: Mila Markeer: fix_a3, recall_a1", dry)
            self.assertIn("te schrijven: 1 documenten bij 1 leerling(en) — stempel weg 0, stempel later 0", dry)

            stdout = self.run_cli("replay-beliefs", "--klas", KLAS_MARKEER, "--uitgesloten", "--apply")
        self.assertEqual(sorted(self.written()), ["write_a2"])
        self.assertIn("geschreven 1, conflicten 0", stdout)
        self.assertNotIn("progress", [coll for coll, *_ in self.cosmos.upserts])


class MarkedDraftTest(_MilaTest):
    """`draft`, `what-if` and `trace` read the marking too (#342): the number
    comes from the replay without the marked oefeningen, and the concept says
    per student how many do not count."""

    def test_the_number_is_the_replay_without_them_and_the_concept_counts_them(self):
        md_path, json_path, _ = self.draft(KLAS_MARKEER)
        md = md_path.read_text(encoding="utf-8")
        computed = self.student(json.loads(json_path.read_text(encoding="utf-8")), "u-mila")["computed"]

        turns = TURNS["u-mila"]
        los = rules.milestone_los(MILESTONE, GOALS)
        without = rules.score(los, rules.replay(turns, GOALS), "medium")
        app = rules.score(los, rules.replay(turns, GOALS, skip_excluded=False), "medium")
        self.assertEqual((computed["coreCounted"], computed["proposal"]), (without.core_counted, without.proposal))
        self.assertGreater(app.proposal, without.proposal)
        self.assertIn("4 oefeningen tellen niet mee", self.section(md, "Overzicht"))
        self.assertIn("**Telt niet mee:** 4 oefeningen (chatbot 3, geplakt 1), gemarkeerd door de leerkracht (#342).",
                      self.section(md, "Mila Markeer"))
        self.assertIn("markeerde als niet meetellend", md)

    def test_what_if_starts_from_the_replay_without_them(self):
        stdout = self.run_cli("what-if", "--klas", KLAS_MARKEER, "--leerling", "Mila", "--tel", "recall_a1")
        without = rules.score(rules.milestone_los(MILESTONE, GOALS), rules.replay(TURNS["u-mila"], GOALS), "medium")
        now = next(line for line in stdout.splitlines() if line.startswith("nu"))
        self.assertEqual(now.split()[-1], str(without.proposal))
        self.assertIn("geteld als aangetoond", stdout)

    def test_the_trace_says_which_signals_do_not_count(self):
        stdout = self.run_cli("trace", "--leerling", "Mila", "--dag", "2026-11-23", "--klas", KLAS_MARKEER)
        marks = [line for line in stdout.splitlines() if line.lstrip().startswith("telt niet")]
        self.assertEqual(len(marks), 4)
        self.assertIn("geplakt (snel), beslist 2026-11-25", marks[0])
        self.assertIn("chatbot (vet, snel), beslist 2026-11-25 — gemarkeerd: de signalen hieronder tellen niet mee", marks[1])


# #342: a class of one made-up student for `markeer`: four oefeningen, one of
# them already marked, and an audit record.
KLAS_PLAK = "6PLAK"
ACCOUNTS += [
    {"uid": "u-noor", "firstName": "Noor", "lastName": "Plakker", "className": KLAS_PLAK,
     "updatedAt": "2026-11-23T09:30:00Z", "calibration": {"difficulty": "medium"}},
]
_noor = lambda minute, *a, **k: _marked_turn("u-noor", minute, "sg-a", "recall_a1", *a, **k)  # noqa: E731
_NOOR_AUDIT = {**_audit("2026-11-23T09:05:00.000Z", "sg-a", "u-noor"), "_etag": '"etag-u-noor-audit"'}
TURNS["u-noor"] = [_noor(0), _noor(1), _noor(2), _noor(3, mark=_MARK), _NOOR_AUDIT]
_NOOR_IDS = [t["id"] for t in TURNS["u-noor"]]


class MarkeerTest(_MilaTest):
    """`markeer` (#342) against the fake Cosmos: a dry run by default; with
    `--apply` a backup of the docs first and `If-Match`; `--wis` takes the
    marking away."""

    def file(self, data: dict) -> str:
        path = self.tmp / "markeer.json"
        path.write_text(json.dumps(data), encoding="utf-8")
        return str(path)

    def marking(self, **extra) -> str:
        return self.file({"reason": "chatbot", "decidedAt": "2026-11-25", **extra, "students": {"u-noor": [
            {"id": _NOOR_IDS[0], "signs": ["vet", "snel"]},
            {"id": _NOOR_IDS[1], "signs": ["aanspreking"], "reason": "geplakt"},
            {"id": _NOOR_IDS[3], "signs": ["vet", "snel"]},  # already so
            _NOOR_IDS[4],  # an audit record: no oefening
            "t-bestaat-niet",
        ]}})

    def turn_upserts(self) -> list[tuple]:
        return [u for u in self.cosmos.upserts if u[0] == "turn_history"]

    def test_a_dry_run_writes_nothing(self):
        stdout = self.run_cli("markeer", self.marking())

        # in the file · found · to mark · already so · not found · no oefening
        self.assertEqual(self.row_of(stdout, "Noor Plakker"), ["5", "4", "2", "1", "1", "1"])
        self.assertIn("te markeren: 2 oefeningen bij 1 leerling(en).", stdout)
        self.assertIn("Noor Plakker: t-bestaat-niet", stdout)
        self.assertIn("Droge run: er is niets geschreven", stdout)
        self.assertEqual((self.cosmos.upserts, self.backups()), ([], []))

    def test_apply_backs_up_first_and_writes_with_if_match(self):
        backed_up_before = []
        upsert = self.cosmos.upsert

        def watched(coll, doc, pk, etag=None):
            backed_up_before.append(bool(self.backups()))
            return upsert(coll, doc, pk, etag)

        self.cosmos.upsert = watched
        stdout = self.run_cli("markeer", self.marking(), "--apply")

        self.assertEqual(backed_up_before, [True, True])
        backup = json.loads(self.backups()[0].read_text(encoding="utf-8"))
        self.assertIn("markeer", self.backups()[0].name)
        self.assertEqual([d["id"] for d in backup["turn_history"]], _NOOR_IDS[:2])
        self.assertTrue(all("excluded" not in d for d in backup["turn_history"]))
        by_id = {t["id"]: t for t in TURNS["u-noor"]}
        for coll, doc, pk, etag in self.turn_upserts():
            before = by_id[doc["id"]]
            self.assertEqual((pk, etag), ("u-noor", before["_etag"]))
            self.assertEqual({k: v for k, v in doc.items() if k != "excluded"}, before)  # only the marking
        first, second = (doc for _, doc, _, _ in self.turn_upserts())
        self.assertEqual(first["excluded"], {"reason": "chatbot", "signs": ["vet", "snel"], "decidedAt": "2026-11-25"})
        self.assertEqual(second["excluded"], {"reason": "geplakt", "signs": ["aanspreking"], "decidedAt": "2026-11-25"})
        self.assertTrue(rules.is_excluded(first))
        self.assertIn("geschreven 2, conflicten 0", stdout)
        self.assertIn(f"Daarna, droog: evaluate.py replay-beliefs --klas {KLAS_PLAK} --uitgesloten", stdout)

    def test_without_a_day_it_is_today_in_belgium_and_without_a_reason_it_stops(self):
        path = self.file({"reason": "chatbot", "students": {"u-noor": [_NOOR_IDS[0]]}})
        self.run_cli("markeer", path, "--apply")
        (_, doc, _, _), = self.turn_upserts()
        self.assertEqual(doc["excluded"], {"reason": "chatbot", "signs": [], "decidedAt": "2026-11-26"})
        with self.assertRaises(SystemExit) as stop:
            self.run_cli("markeer", self.file({"students": {"u-noor": [_NOOR_IDS[0]]}}))
        self.assertIn("heeft geen reden", str(stop.exception.code))

    def test_wis_takes_the_marking_away(self):
        path = self.file({"students": {"u-noor": [_NOOR_IDS[3], _NOOR_IDS[0]]}})
        stdout = self.run_cli("markeer", path, "--wis")
        # in the file · found · to clear · already so (never marked)
        self.assertEqual(self.row_of(stdout, "Noor Plakker"), ["2", "2", "1", "1", "0", "0"])
        self.assertEqual(self.cosmos.upserts, [])

        stdout = self.run_cli("markeer", path, "--wis", "--apply")
        (coll, doc, pk, etag), = self.turn_upserts()
        before = TURNS["u-noor"][3]
        self.assertEqual((doc["id"], pk, etag), (before["id"], "u-noor", before["_etag"]))
        self.assertNotIn("excluded", doc)
        self.assertEqual(doc, {k: v for k, v in before.items() if k != "excluded"})
        self.assertIn("markeer-wis", self.backups()[0].name)
        self.assertEqual(json.loads(self.backups()[0].read_text(encoding="utf-8"))["turn_history"], [before])

    def test_a_doc_changed_in_between_is_named_and_left(self):
        upsert = self.cosmos.upsert

        def racing(coll, doc, pk, etag=None):
            if doc["id"] == _NOOR_IDS[1]:
                raise self.cosmos.Conflict(doc["id"])
            return upsert(coll, doc, pk, etag)

        self.cosmos.upsert = racing
        stdout = self.run_cli("markeer", self.marking(), "--apply")
        self.assertIn(f"Noor Plakker: {_NOOR_IDS[1]} veranderde intussen", stdout)
        self.assertIn("geschreven 1, conflicten 1 (draai het opnieuw voor die)", stdout)

    def test_a_file_in_the_repo_or_an_unknown_student_stops(self):
        with self.assertRaises(SystemExit) as stop:
            self.run_cli("markeer", str(evaluate.REPO_ROOT / "markeer.json"))
        self.assertIn("staat in de repo", str(stop.exception.code))
        with self.assertRaises(SystemExit) as stop:
            self.run_cli("markeer", self.file({"reason": "chatbot", "students": {"u-niemand": ["t-1"]}}))
        self.assertIn("onbekende leerling(en) (uid): u-niemand", str(stop.exception.code))
        self.assertEqual(self.cosmos.upserts, [])

    def row_of(self, stdout: str, name: str) -> list[str]:
        line = next(line for line in stdout.splitlines() if line.startswith(name))
        return line.split()[-6:]



# #374: a question with a fault. From build 3.2.0 the app drops every signal
# of a pick of the answer key the grader called wrong, and the negatives of a
# question the grader called wrong or unclear; the replay does the same.
_BUILD_32 = {"clientVersion": "3.2.0+36"}
_BUILD_31 = {"clientVersion": "3.1.0+35"}


def _fault_turn(uid: str, minute: int, subgoal: str, lo: str, quality: str = "correct", signal: str = "positive",
                strength: str = "strong", build: dict | None = None, **extra) -> dict:
    """An oefening on 2026-11-30 on [build] (3.2.0 by default), at home."""
    t = _turn(f"2026-11-30T09:{minute:02d}:00.000Z", subgoal, lo, uid=uid, overallQuality=quality,
              loSignals=[_sig(subgoal, lo, strength, signal)], **(build or _BUILD_32))
    t.update(extra)
    return t


_PICKED = {"keyPicked": True, "keyDisputed": True}
_FLAWED = {"questionFlawed": True}


class QuestionFault374Test(unittest.TestCase):
    """#374, rule set `1.1.3-eval13`: from the build that brought it
    (`question_faults`), a pick of the answer key the grader called wrong
    gives no signal, and a question the grader called flawed gives no
    negative — its positives count. Forward only: an earlier build counts
    the signals as it wrote them."""

    KEY = ("sg-b", "predict_b1")

    def answer(self, minute: int, quality: str = "correct", build: dict | None = None, **extra) -> dict:
        signal = "negative" if quality == "wrong" else "positive"
        strength = "moderate" if quality == "partial" else "strong"
        return _fault_turn("u-x", minute, "sg-b", "predict_b1", quality, signal, strength, build, **extra)

    def lo(self, turns: list[dict]) -> rules.LoState | None:
        return rules.replay(turns, GOALS).get(self.KEY)

    def test_the_rule_set_and_the_build_it_starts_from(self):
        self.assertEqual(rules.RULES_VERSION, "1.1.3-eval13")
        self.assertTrue(rules.question_faults(_BUILD_32))
        self.assertTrue(rules.question_faults({"clientVersion": "3.4.1+40"}))
        self.assertFalse(rules.question_faults(_BUILD_31))
        self.assertFalse(rules.question_faults({}))

    def test_a_picked_disputed_key_gives_nothing(self):
        before = [self.answer(0)]
        for quality in ("wrong", "correct"):
            turns = before + [self.answer(5, quality, questionType="mcQuestion", **_PICKED)]
            # As if it were not there: no weight, no clock, no own question.
            self.assertEqual(self.lo(turns), self.lo(before), quality)
        # On its own it writes no state at all.
        self.assertIsNone(self.lo([self.answer(0, "wrong", questionType="mcQuestion", **_PICKED)]))

    def test_a_disputed_key_not_picked_counts(self):
        # The grader disputed the key and the student picked another option:
        # the pick is the student's own.
        turns = [self.answer(0, "wrong", questionType="mcQuestion", keyDisputed=True)]
        self.assertGreater(self.lo(turns).beta, 1.0)
        self.assertEqual(self.lo(turns).own_questions, 1)

    def test_a_flawed_question_drops_its_negative_and_keeps_its_positive(self):
        before = [self.answer(0)]
        wrong = before + [self.answer(5, "wrong", **_FLAWED)]
        self.assertEqual(self.lo(wrong), self.lo(before))
        right = self.lo([self.answer(0, **_FLAWED)])
        self.assertEqual((right.own_questions, right.own_right), (1, 1))
        self.assertGreater(right.alpha, 1.0)

    def test_a_flawed_follow_up_drops_its_own_negative_only(self):
        own = self.answer(0, "partial")
        follow_up = self.answer(1, "wrong", isFollowUp=True, chainDepth=1, **_FLAWED)
        # The own question counted as it was; the follow-up's negative not.
        self.assertEqual(self.lo([own, follow_up]), self.lo([own]))

    def test_an_earlier_build_counts_them_as_it_wrote_them(self):
        picked = [self.answer(0, "wrong", _BUILD_31, questionType="mcQuestion", **_PICKED)]
        flawed = [self.answer(0, "wrong", _BUILD_31, **_FLAWED)]
        for turns in (picked, flawed):
            self.assertGreater(self.lo(turns).beta, 1.0)
            self.assertEqual(self.lo(turns).own_questions, 1)


class FlawedOefeningen374Test(unittest.TestCase):
    """`diagnostics.flawed_oefeningen` (#374): the oefeningen whose question
    the grader said was at fault, with the id to give `markeer`."""

    def test_a_follow_up_names_the_question_that_started_the_chain(self):
        own = _fault_turn("u-x", 0, "sg-b", "predict_b1", "partial", "positive", "moderate")
        other = _fault_turn("u-x", 1, "sg-b", "predict_b1", isFollowUp=True, chainDepth=1)
        event = {"kind": "questionFlawed", "severity": "audit",
                 "details": {"followUp": True, "chainStartId": own["id"]}}
        flawed = _fault_turn("u-x", 2, "sg-b", "predict_b1", "wrong", "negative", "weak",
                             isFollowUp=True, chainDepth=2, signalEvents=[event], **_FLAWED)
        rows = dx.flawed_oefeningen([flawed, other, own])
        self.assertEqual([(r["id"], r["mark"], r["follow_up"], r["kind"]) for r in rows],
                         [(flawed["id"], own["id"], True, "vraag")])
        # Without the event (it went missing), the last question before it
        # that is no follow-up.
        flawed.pop("signalEvents")
        self.assertEqual(dx.flawed_oefeningen([own, other, flawed])[0]["mark"], own["id"])

    def test_an_own_question_and_a_picked_key_name_themselves(self):
        picked = _fault_turn("u-x", 0, "sg-b", "predict_b1", "wrong", "negative", questionType="mcQuestion", **_PICKED)
        flawed = _fault_turn("u-x", 5, "sg-a", "recall_a1", "partial", "negative", "moderate", **_FLAWED)
        disputed_only = _fault_turn("u-x", 9, "sg-a", "recall_a1", "wrong", "negative", keyDisputed=True)
        rows = dx.flawed_oefeningen([picked, flawed, disputed_only])
        self.assertEqual([(r["mark"], r["kind"], r["excluded"]) for r in rows],
                         [(picked["id"], "sleutel", False), (flawed["id"], "vraag", False)])
        flawed["excluded"] = _MARK
        self.assertTrue(dx.flawed_oefeningen([flawed])[0]["excluded"])


# #374: a class of one made-up student on build 3.2.0. Fons answered
# predict_b1 half right, and its follow-up wrong, which the grader blamed on
# the question that started the chain; then he picked an answer key that the
# grader called wrong, and answered a question with a gap in it wrong.
KLAS_FOUT = "6FOUT"
ACCOUNTS += [
    {"uid": "u-fons", "firstName": "Fons", "lastName": "Fout", "className": KLAS_FOUT,
     "updatedAt": "2026-11-30T09:20:05Z", "calibration": {"difficulty": "medium"}},
]
_FONS_OWN = _fault_turn("u-fons", 0, "sg-b", "predict_b1", "partial", "positive", "moderate")
TURNS["u-fons"] = [
    _FONS_OWN,
    _fault_turn("u-fons", 1, "sg-b", "predict_b1", "wrong", "negative", "weak", isFollowUp=True, chainDepth=1,
                signalEvents=[{"kind": "questionFlawed", "severity": "audit",
                               "details": {"followUp": True, "chainStartId": _FONS_OWN["id"]}}],
                **_FLAWED),
    _fault_turn("u-fons", 5, "sg-a", "recall_a1", "wrong", "negative", questionType="mcQuestion", **_PICKED),
    _fault_turn("u-fons", 10, "sg-a", "write_a2", "wrong", "negative", **_FLAWED),
]


class FlawedDraft374Test(_CommandTest):
    """`draft` lists the oefeningen with a fault in the question (#374), with
    the ids for `markeer`; the number is the replay without their dropped
    signals."""

    def setUp(self):
        super().setUp()
        patch = mock.patch.object(evaluate, "_now", lambda: dt.datetime(2026, 12, 1, 18, 0, tzinfo=dt.timezone.utc))
        patch.start()
        self.addCleanup(patch.stop)

    def test_the_concept_lists_them_with_the_id_to_mark(self):
        md = self.draft(KLAS_FOUT)[0].read_text(encoding="utf-8")
        self.assertIn("3 oefeningen met een fout in de vraag", self.section(md, "Overzicht"))
        fons = self.section(md, "Fons Fout")
        self.assertIn("**Fout in de vraag:** 3 oefeningen (#374).", fons)
        follow_up, picked = TURNS["u-fons"][1]["id"], TURNS["u-fons"][2]["id"]
        self.assertIn(f"vervolgvraag `{follow_up}`, op vraag `{_FONS_OWN['id']}`", fons)
        self.assertIn(f"foute sleutel gekozen · fout · `{picked}`", fons)
        self.assertIn(f"fout in de vraag · fout · `{TURNS['u-fons'][3]['id']}`", fons)

    def test_no_dropped_signal_weighs(self):
        st = rules.replay(TURNS["u-fons"], GOALS)
        # The picked key wrote nothing, nor did the flawed question's negative.
        self.assertNotIn(("sg-a", "recall_a1"), st)
        self.assertNotIn(("sg-a", "write_a2"), st)
        self.assertEqual(st[("sg-b", "predict_b1")], rules.replay(TURNS["u-fons"][:1], GOALS)[("sg-b", "predict_b1")])


if __name__ == "__main__":
    unittest.main()
