"""Evaluate a class on a milestone, outside the app.

    python tooling/evaluation/evaluate.py draft    --klas 6WEWI [--mijlpaal <id|titel>] [--out DIR]
    python tooling/evaluation/evaluate.py validate --klas 6WEWI [--regels 1.1]
    python tooling/evaluation/evaluate.py backup   --klas 6WEWI [--out DIR]
    python tooling/evaluation/evaluate.py apply    <draft>.json [--force]
    python tooling/evaluation/evaluate.py what-if  --klas 6WEWI --leerling <naam> --tel lo_a,lo_b [--mijlpaal ...]
    python tooling/evaluation/evaluate.py trace    --leerling <naam> --dag 2026-10-02 [--subdoel <id>] [--klas 6WEWI]
    python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI [--leerling <naam> ...] [--regels 1.1] [--uitgesloten] [--apply [--force]]
    python tooling/evaluation/evaluate.py markeer  <bestand>.json [--wis] [--apply]

`draft` writes two files outside the repo (default `C:\\Users\\yvan\\ai-tutor-evaluaties`):
a Markdown draft to discuss, and a JSON sidecar that `apply` reads. The
JSON is the source of truth for what gets written; the Markdown is for
people. `what-if` prints the number `rules.score` gives with the named LOs
counted as demonstrated: what a teacher's adjustment comes to by the rule.
Nothing is written to Cosmos by `draft`, `validate`, `what-if` or `trace`,
nor by `replay-beliefs` or `markeer` without `--apply`.

`markeer` (#342) marks oefeningen in `turn_history` as not counting — the
field `excluded`, with the reason, the signs and the day of the decision —
from a file outside the repo that names them per student; `--wis` takes the
marking away again. Every replay skips a marked oefening (`rules.is_excluded`,
`eval12`). `replay-beliefs --uitgesloten` then lowers on `lo_beliefs` what
the marked oefeningen gave, and only that: it replays with and without them
and rewrites only an LO on which the two differ.

`replay-beliefs` (#242) replays `lo_beliefs` from `turn_history` with the
replay `validate` compares them to, and restores the fields of
`BELIEF_FIELDS` on the docs there: α and β on the doc's clock
`lastUpdatedAt`, or with the replay's clock where that is later (#328),
the stamp `firstMasteredAt`
(the earliest of stored and replayed by oefening, never cleared),
`highestPositiveDifficulty` (the highest of the two, never lowered),
`lastProbedAt` where the doc has none (#275), and the own-question counts
of formula 1.1 (the larger of the two, #281). A dry run by default;
`--apply` backs up first, refuses in the class's lesson time, and writes
with `If-Match`. `--regels 1.1`, on it and on `validate`, replays every
oefening with formula 1.1, also those of a build from before it (#281).

`trace` prints one student's oefeningen of one day (Belgian time) as they
happened (#228): per oefening the time, LO, type, level and grade from
`turn_history`, and from `turn_content` the question, the answer, the
feedback and the grader's signals — the ones that counted and the ones that
were dropped, with why. To the terminal only; it writes no file.

`apply` backs up the target `grade_proposals` docs first, then upserts one
signed-off proposal per student that is not marked `skip`, guarded by
`If-Match`. It may run during a lesson: the student app never opens
`grade_proposals`. Publishing to students stays in the app: press
"Vrijgeven" on the Reports page, which copies signed-off proposals only.
"""

from __future__ import annotations

import argparse
import bisect
import datetime as dt
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cosmos  # noqa: E402
import diagnostics as dx  # noqa: E402
import rules  # noqa: E402

DEFAULT_OUT = Path.home() / "ai-tutor-evaluaties"
BACKUP_DIR = Path.home() / "ai-tutor-backups"
LESSON_QUIET_MINUTES = 10


def _now() -> dt.datetime:
    return dt.datetime.now(dt.timezone.utc)


def _stamp() -> str:
    return _now().strftime("%Y%m%dT%H%M%S")


def _slug(s: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")[:40]


def _pick_milestone(arg: str | None) -> dict:
    ms = cosmos.milestones()
    if not ms:
        sys.exit("geen mijlpalen in de database")
    if arg is None:
        if len(ms) == 1:
            return ms[0]
        sys.exit("meerdere mijlpalen; geef --mijlpaal <id|titel>:\n  " + "\n  ".join(f"{m['id']}  {m['title']}" for m in ms))
    hits = [m for m in ms if m["id"] == arg or arg.lower() in m["title"].lower()]
    if len(hits) != 1:
        sys.exit(f"--mijlpaal {arg!r} matcht {len(hits)} mijlpalen")
    return hits[0]


def _period_start(milestone: dict) -> dt.datetime | None:
    """Where the milestone's grading window opens (`Milestone.periodStart`).
    Missing or unreadable reads as "from the first turn", as the app's 1970
    fallback does."""
    raw = milestone.get("periodStart")
    if not isinstance(raw, str):
        return None
    try:
        at = rules.parse_at(raw)
    except ValueError:
        return None
    return at if at.tzinfo else at.replace(tzinfo=dt.timezone.utc)


def _lesson_in_progress(students: list[dict]) -> list[str]:
    cutoff = _now() - dt.timedelta(minutes=LESSON_QUIET_MINUTES)
    return [
        f"{a.get('firstName')} {a.get('lastName')}"
        for a in students
        if a.get("updatedAt") and rules.parse_at(a["updatedAt"]) > cutoff
    ]


# ---- draft -------------------------------------------------------------------


def cmd_draft(args) -> None:
    out_dir = Path(args.out or DEFAULT_OUT)
    out_dir.mkdir(parents=True, exist_ok=True)
    milestone = _pick_milestone(args.mijlpaal)
    goals = cosmos.goals()
    los = rules.milestone_los(milestone, goals)
    ms_subgoals = set(milestone.get("subgoalIds") or [])
    students = cosmos.accounts(args.klas)
    if not students:
        sys.exit(f"geen leerlingen met className={args.klas!r}")
    now = _now()
    period_start = _period_start(milestone)
    # Supervised = in the lesson time of the class (#219), also for the
    # oefeningen from before the app read it so: one rule over the year.
    # A class without lesson hours can count them all as lesson (#365).
    classes_doc = cosmos.classes()
    supervised = rules.supervision_of(classes_doc, args.klas)
    always = rules.always_lesson(classes_doc, args.klas)

    per_student = []
    all_turns = {}
    for a in students:
        # An audit record is no oefening (#201): left out here, once, it
        # counts nowhere — not as a wrong answer in the timeline, profile or
        # fossils, not as a day at work, not as a level. The replay does not
        # change: the record carries no signals.
        all_turns[a["uid"]] = [t for t in cosmos.turns(a["uid"]) if not rules.is_audit(t)]
    # Een klasdag is een dag waarop minstens de helft van de klas (en
    # minstens twee leerlingen) werkte; wie alleen thuis of in het weekend
    # werkt, maakt geen klasdag. Een klasdag zonder oefeningen is geen
    # afwezigheid: ook een laptop die niet werkte geeft er een (#396).
    active_per_day: dict[str, set[str]] = {}
    for uid_, ts in all_turns.items():
        for t in ts:
            active_per_day.setdefault(t["turnAt"][:10], set()).add(uid_)
    quorum = max(2, len(students) // 2)
    class_days = {d for d, who in active_per_day.items() if len(who) >= quorum}

    for a in students:
        uid = a["uid"]
        turns = all_turns[uid]
        st = rules.replay(turns, goals, supervised=supervised)
        sc = rules.score(los, st, milestone["expectedDifficulty"])
        tl = dx.timeline(turns)
        # Accuracy is not a growth measure here: later subgoals are harder and
        # the calibration ladder raises the questions as the student improves,
        # so a percentage falls while skill rises. Growth a report can state
        # honestly is what was demonstrated when, and the level climbed.
        ms_turns = [t for t in turns if t["subgoalId"] in ms_subgoals]
        level_start = ms_turns[0].get("calibrationBefore") if ms_turns else None
        level_end = ms_turns[-1].get("calibrationAfter") if ms_turns else None
        level_hard_from = next((t["turnAt"][:10] for t in ms_turns if t.get("calibrationAfter") == "hard"), None)
        # When each part of the milestone was finished, and between which
        # dates the goals were demonstrated: the "wanneer" a report needs.
        order = {sid: i for i, sid in enumerate(milestone.get("subgoalIds") or [])}
        seen: set[str] = set()
        reached = []
        for t in turns:
            # What advances is the subgoal the student was on, also on a
            # warm-up or recheck about another one (#195).
            sid = rules.turn_scope(t, goals).active
            if t.get("subgoalAdvanced") and sid in ms_subgoals and sid not in seen:
                seen.add(sid)
                reached.append((order.get(sid, 99), (goals.get(sid) or {}).get("title") or sid, t["turnAt"][:10]))
        reached.sort()
        stamps = [st[lo.key].first_mastered_at for lo in los if lo.key in st and st[lo.key].first_mastered_at]
        per_student.append(
            {
                "uid": uid,
                "name": f"{a.get('firstName', '')} {a.get('lastName', '')}".strip(),
                "calibration": (a.get("calibration") or {}).get("difficulty"),
                "score": sc,
                "reliability": rules.reliability(los, st, turns, period_start, now, supervised=supervised),
                "needed": rules.stamps_needed_to_pass(sc),
                "timeline": tl,
                "level_start": level_start,
                "level_end": level_end,
                "level_hard_from": level_hard_from,
                "reached": [(title, day) for _, title, day in reached],
                "stamp_first": min(stamps).date().isoformat() if stamps else None,
                "stamp_last": max(stamps).date().isoformat() if stamps else None,
                "no_oefeningen": dx.days_without_oefeningen(turns, class_days),
                "near": dx.near_misses(los, st, milestone["expectedDifficulty"]),
                "profile": dx.profile(turns),
                "fossils": dx.fossils(los, st, turns, now),
                "cross_root": dx.discarded_cross_root(turns, goals, ms_subgoals),
                "lost": dx.lost_oefeningen(turns, goals, ms_subgoals),
                "blocked_pastes": dx.blocked_pastes(turns),
                "excluded": _excluded_reasons(turns),
                "flawed": dx.flawed_oefeningen(turns),
                "has_data": any(lo.key in st for lo in los),
            }
        )

    base = f"{now.strftime('%Y%m%d')}-{_slug(args.klas)}-{_slug(milestone['title'])}"
    md_path = out_dir / f"{base}.md"
    json_path = out_dir / f"{base}.json"
    md_path.write_text(_render_md(milestone, args.klas, per_student, now, json_path, period_start, always_lesson=always), encoding="utf-8")
    json_path.write_text(json.dumps(_render_json(milestone, args.klas, per_student, now), ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"concept : {md_path}")
    print(f"sidecar : {json_path}")
    print(f"regels  : {rules.RULES_VERSION}")
    exp = milestone["expectedDifficulty"]
    print(f"verwacht: {exp} (kern telt vanaf hoogste niveau {exp})")
    print("\nOverzicht:")
    for p in sorted(per_student, key=lambda p: -p["score"].proposal):
        sc = p["score"]
        flag = "  (geen data)" if not p["has_data"] else (
            "  geen oefeningen in de les van " + ", ".join(p["no_oefeningen"]) if p["no_oefeningen"] else "")
        print(f"  {p['name']:26} kern {sc.core_counted:2}/{sc.core_total}  uitbr {sc.extension_mastered}/{sc.extension_total}  moeilijk {sc.hard_count:2}/{sc.mastered_total:<2}  punt {sc.proposal:3}{flag}")


def _excluded_reasons(turns: list[dict]) -> dict[str, int]:
    """The oefeningen marked as not counting (#342, `rules.is_excluded`), by
    reason, most first; a marking without a readable reason under `?`."""
    reasons: dict[str, int] = {}
    for t in turns:
        if rules.is_excluded(t):
            mark = t["excluded"]
            reason = mark.get("reason") if isinstance(mark, dict) else None
            key = reason if isinstance(reason, str) and reason else "?"
            reasons[key] = reasons.get(key, 0) + 1
    return dict(sorted(reasons.items(), key=lambda kv: (-kv[1], kv[0])))


def _flawed_lines(flawed: list[dict]) -> list[str]:
    """The concept's paragraph on oefeningen whose question the grader said
    was at fault (#374, `dx.flawed_oefeningen`): what the app already did not
    count, and per row the id to give `markeer` (#342) if the question that
    started it should not count either."""
    out = [
        f"**Fout in de vraag:** {_oefeningen(len(flawed))} (#374). De app telde bij een gekozen foute sleutel"
        " niets en bij een fout in de vraag geen negatief; een vervolgvraag laat de vraag ervoor wel meetellen."
        " Kijk de vraag na en markeer ze met `markeer` als ze niet mag tellen.",
    ]
    for f in flawed:
        what = "foute sleutel gekozen" if f["kind"] == "sleutel" else "fout in de vraag"
        quality = QUALITY_NL.get(f["quality"], f["quality"]) if f["quality"] else "?"
        line = f"- {(f['at'] or '')[:16].replace('T', ' ')} · {f['subgoal']} · {what} · {quality}"
        if f["follow_up"]:
            mark = f"`{f['mark']}`" if f["mark"] else "onbekend"
            line += f" · vervolgvraag `{f['id']}`, op vraag {mark}"
        else:
            line += f" · `{f['id']}`"
        if f["excluded"]:
            line += " · al gemarkeerd"
        out.append(line)
    out.append("")
    return out


def _oefeningen(n: int) -> str:
    return f"{n} {'oefening' if n == 1 else 'oefeningen'}"


def _lo_label(lo: rules.MilestoneLo) -> str:
    # The statement is what the report text must use; the id is for the teacher.
    return f"{lo.statement} `{lo.lo_id}`" + ("" if lo.is_core else " (uitbreiding)")


LEVELS = ("easy", "medium", "hard")
SIGNAL_MARK = {"positive": "✓", "negative": "✗", "neutral": "○"}
LEVEL_LETTER = {"easy": "e", "medium": "m", "hard": "h"}
ASKED_MARK = {"recheck": "c", "warmup": "o"}


def _or(items: list[str]) -> str:
    return items[0] if len(items) == 1 else ", ".join(items[:-1]) + " of " + items[-1]


def _expected_level(exp: str) -> str:
    """The concept's header line on the milestone's expected level (#189)."""
    ok = [f"`{d}`" for d in LEVELS if rules.DIFF_ORDER[d] >= rules.DIFF_ORDER[exp]]
    low = [f"`{d}`" for d in LEVELS if rules.DIFF_ORDER[d] < rules.DIFF_ORDER[exp]]
    return (
        f"**Verwacht niveau van de mijlpaal: `{exp}`** ({dx.DIFF_NL.get(exp, exp)}). Kern telt vanaf hoogste niveau `{exp}`:"
        f" een aangetoond kerndoel met hoogste niveau {_or(ok)} telt mee" + (f", met {_or(low)} niet." if low else ".")
    )


def _herkomst(ev: dict) -> str:
    """Where μ came from: `dx.evidence`, in the concept's words (#189). The
    own questions first, as the stamp of 1.1 counts them (#279, #396); the
    signals from questions about another goal apart, never among them."""
    n, right, open_right = ev["own"]
    own = f"{n} eigen {'vraag' if n == 1 else 'vragen'}"
    if n:
        own += f" ({right} juist" + (f", waarvan {open_right} open" if right else "") + ")"
    parts = [own]
    for label, (pos, neg) in (
        ("bij vragen over een ander doel", ev["other"]),
        ("vervolgvragen", ev["follow_up"]),
        ("incidenteel", ev["incidental"]),
    ):
        if pos or neg:
            parts.append(f"{label} {pos} juist / {neg} fout")
    if ev["transfer"]:
        parts.append(f"transfer-krediet {ev['transfer']}")
    return " · ".join(parts)


def _highest(ratchet: str | None) -> str:
    return ratchet or "nog geen rechtstreeks juist antwoord"


def _last_answers(ev: dict) -> str:
    """The last direct answers per day, e.g. `09-04 ✗h ✗h · 09-11 ✓mc ✓h`."""
    days: list[tuple[str, list[str]]] = []
    for d in ev["recent"]:
        day = d.at.strftime("%m-%d")
        mark = SIGNAL_MARK.get(d.signal, "?") + LEVEL_LETTER.get(d.difficulty, "?") + ASKED_MARK.get(d.asked_as, "") + ("s" if d.by_key else "")
        if days and days[-1][0] == day:
            days[-1][1].append(mark)
        else:
            days.append((day, [mark]))
    if not days:
        return "geen"
    text = " · ".join(f"{day} {' '.join(marks)}" for day, marks in days)
    if ev["streak"] > len(ev["recent"]):
        text += f" (de laatste {ev['streak']} juist)"
    return text


def _render_md(milestone, klas, per_student, now, json_path, period_start, always_lesson: bool = False) -> str:
    since = f"sinds {period_start.date().isoformat()}" if period_start else "sinds de eerste oefening (de mijlpaal heeft geen begin van de periode)"
    L = []
    L.append(f"# Evaluatie — {milestone['title']} — {klas}")
    L.append("")
    L.append(f"Opgesteld {now.strftime('%Y-%m-%d %H:%M')} UTC · regels `{rules.RULES_VERSION}` · sidecar `{json_path.name}`")
    L.append("")
    L.append(_expected_level(milestone["expectedDifficulty"]))
    L.append("")
    L.append("**Zo is het getal gemaakt.** Elke oefening uit `turn_history` is herspeeld met de regels van v1.1. Drie daarvan zijn op 23-09 met de leerkracht beslist: een fout op `hard` weegt ×0,6 en op `easy` ×1,4 (#169); een leerdoel dat ooit aan de drie beheersingsvoorwaarden voldeed blijft aangetoond (#168); een opmerking van de grader over een eerder subdoel telt niet als negatief bewijs (#167). Een oefening onder toezicht — in de lestijd van de klas, 10 minuten ervoor en erna inbegrepen, ook van vóór de app dat zo bijhield (#219) — weegt ×1,25, een oefening thuis ×1,0. Een leerdoel is aangetoond vanaf twee juiste antwoorden (bewijs ≥ 5,75, en alleen een vraag over het leerdoel zelf toont het aan) voor een oefening van een build vanaf 2.12.0; daarvoor volstond bewijs 4, zoals de app toen stempelde (#276). Voor een oefening van een build vanaf 2.13.0 krimpt vóór elk nieuw antwoord wat een leerdoel aan bewijs heeft met 0,7: oude antwoorden wegen minder naarmate er meer volgen, juist en fout (#278). Een opfris- of controlevraag telt zoals in de app: als rechtstreekse vraag over haar eigen leerdoel, en de andere signalen van die oefening tegenover het subdoel waar de leerling toen mee bezig was. Kern = aangetoond én hoogste niveau (waarop het doel juist beantwoord werd) ≥ verwacht niveau van de mijlpaal. `M = 50·k + 50·k·(0,6·u + 0,4·d)`, en het punt is `P = M`, zonder groeiterm (v1.0.16). Een oefening die de leerkracht markeerde als niet meetellend (bijvoorbeeld een antwoord uit een chatbot, #342) blijft in de tijdlijn en het profiel, maar geeft geen bewijs: geen μ, geen stempel, geen hoogste niveau.")
    L.append("")
    if always_lesson:
        L.append(f"**{klas} is een klas zonder lesuren** (#365): elke oefening telt als werk in de les en weegt ×1,25, op elk moment, ook die van vóór de leerkracht dat zo instelde. Op het voorstel staan ze dus allemaal onder toezicht; de app toont die telling niet, maar zegt 'klas zonder lesuren: alles telt als les'.")
        L.append("")
    L.append("**Wat hieronder géén invloed heeft op het getal:** alles onder *diagnostiek*. Dat is er om de leerkracht te informeren. Een aanpassing van het punt is een beslissing van de leerkracht en krijgt een reden in het vak *Aanpassing*; die reden gaat mee naar het rapport.")
    L.append("")
    L.append(f"**Mee op het voorstel, naast het getal** (de app toont ze bij het voorstel; ze raken het getal niet): *verouderd* telt de leerdoelen van de mijlpaal waarover de app langer dan {rules.WARM_UP_STALE_AFTER_DAYS} dagen vóór dit concept niets meer noteerde (ook een neutraal oordeel op een rechtstreekse vraag telt, al is het geen bewijs; een neutraal oordeel van opzij niet), of nog nooit iets — de drempel van de app, een andere vraag dan de fossielen in de diagnostiek. *Oefeningen deze periode* telt de beoordeelde oefeningen {since}, onder toezicht (in de lestijd van de klas, 10 minuten marge) of thuis, met dezelfde regel als de app (#219); heeft de klas geen lessen in de app, dan is elke oefening 'thuis' en toont de app die telling niet (#173), maar ze staat wel op het voorstel.")
    L.append("")
    L.append(
        "**Zo lees je de leerdoelen onder *Bijna* en *Ver*.** *herkomst*: waar μ vandaan komt — eerst de *eigen vragen* (een vraag met dit leerdoel"
        " als doel, geen vervolgvraag), hoeveel daarvan juist en hoeveel van die juiste *open* (geen meerkeuze): sinds formule 1.1 is een leerdoel pas"
        f" aangetoond met minstens {rules.STAMP_OWN_RIGHT_MIN} juiste eigen vragen, waarvan minstens {rules.STAMP_OWN_RIGHT_NON_MCQ_MIN} open (#279)."
        " Dan wat de grader erover zei *bij vragen over een ander doel* (van hetzelfde subdoel, of bij een opfris- of controlevraag van het subdoel"
        " waar de leerling mee bezig was): rechtstreeks, maar geen eigen vraag. Dan vervolgvragen, wat de grader er *incidenteel* over zei terwijl"
        " een ander leerdoel beoordeeld werd (na de filter van de app: hetzelfde doel, een eerder subdoel; een incidentele fout weegt niet, #167),"
        " en transfer-krediet. Alleen een eigen vraag geeft een hoogste niveau en kan het leerdoel aangetoond maken (#276; vóór 2.12.0 ook een vraag"
        " over een ander doel); de rest beweegt alleen μ. *hoogste niveau*: het hoogste niveau waarop een vraag over het leerdoel juist beantwoord werd."
        f" *laatste vragen*: de laatste {dx.LAST_ANSWERS} rechtstreekse oordelen, ook die bij een vraag over een ander doel, per dag — ✓ juist, ✗ fout, ○ neutraal; e/m/h makkelijk/gewoon/moeilijk; c een controlevraag,"
        " o een opfrisvraag (allebei gesteld terwijl de leerling aan een ander subdoel werkte); s nagekeken met de sleutel van de vragenbank, niet door de grader."
    )
    L.append("")
    L.append("**Drie teksten per leerling.** *Diagnostiek* en *Voor de leerkracht* blijven hier. *Tekst voor het rapport* gaat letterlijk naar de leerling en de ouders: je-vorm, gewone taal, twee koppen als gewone regels (de app toont platte tekst). Benoem een leerdoel met zijn eigen zin ('Je kan …'), nooit met de code erachter. De woordregels staan in de skill.")
    L.append("")
    L.append("## Overzicht")
    L.append("")
    L.append("| leerling | kern | uitbr | moeilijk | **punt** | nodig om te slagen | signalen |")
    L.append("|---|---|---|---|---|---|---|")
    for p in sorted(per_student, key=lambda p: -p["score"].proposal):
        sc = p["score"]
        need = p["needed"]
        need_s = "—" if not p["has_data"] else ("geslaagd" if sc.proposal >= rules.PASS_MARK else (f"+{need[0]} kern → {need[1]}" if need else "?"))
        sig = []
        if not p["has_data"]:
            sig.append("geen data")
        if p["no_oefeningen"]:
            sig.append("geen oefeningen in de les van " + ", ".join(d[5:] for d in p["no_oefeningen"]))
        if p["fossils"]:
            sig.append(f"{len(p['fossils'])} fossiel")
        thin = sum(1 for r in p["near"] if r["thin"])
        if thin >= 2:
            sig.append(f"{thin} doelen te weinig bevraagd")
        if p["cross_root"]["positive"] >= 10:
            sig.append(f"{p['cross_root']['positive']} weggegooide positieven")
        if p["lost"]["total"]:
            sig.append(f"{p['lost']['total']} oefeningen telden niet voor hun leerdoel")
        pasted = p["blocked_pastes"]["with"]
        if pasted:
            sig.append(f"plakken geblokkeerd bij {pasted} {'oefening' if pasted == 1 else 'oefeningen'}")
        excluded = sum(p["excluded"].values())
        if excluded:
            sig.append(f"{_oefeningen(excluded)} {'telt' if excluded == 1 else 'tellen'} niet mee")
        if p["flawed"]:
            sig.append(f"{_oefeningen(len(p['flawed']))} met een fout in de vraag")
        L.append(f"| {p['name']} | {sc.core_counted}/{sc.core_total} | {sc.extension_mastered}/{sc.extension_total} | {sc.hard_count}/{sc.mastered_total} | **{sc.proposal}** | {need_s} | {', '.join(sig)} |")
    L.append("")
    for p in sorted(per_student, key=lambda p: p["name"]):
        sc = p["score"]
        L.append(f"## {p['name']}")
        L.append("")
        if not p["has_data"]:
            L.append("_Geen enkele vraag over de leerdoelen van deze mijlpaal. Niet beoordelen._")
            L.append("")
            L.append("**Observatie leerkracht:** ")
            L.append("")
            L.append("**Beslissing:** overslaan")
            L.append("")
            continue
        L.append(f"**Punt {sc.proposal}** — kern {sc.core_counted}/{sc.core_total} (k = {sc.k:.2f}), uitbreiding {sc.extension_mastered}/{sc.extension_total} (u = {sc.u:.2f}), op moeilijk {sc.hard_count}/{sc.mastered_total} (d = {sc.d:.2f}), M = {sc.m:.1f}. Kalibratie nu: {p['calibration']}.")
        if sc.proposal < rules.PASS_MARK and p["needed"]:
            L.append(f"Nog **+{p['needed'][0]} kernleerdoel(en)** nodig om te slagen (→ {p['needed'][1]}).")
        L.append("")
        rel = p["reliability"]
        if always_lesson:
            tally = f"{rel.supervised_turns + rel.home_turns} (klas zonder lesuren: alles telt als les)"
        else:
            tally = f"{rel.supervised_turns} onder toezicht, {rel.home_turns} thuis"
        L.append(f"**Mee op het voorstel:** verouderd {rel.stale_lo_count} leerdoel(en) (nooit bevraagd: {sc.never_probed}) · oefeningen deze periode: {tally}.")
        L.append("")
        if p["excluded"]:
            n = sum(p["excluded"].values())
            why = ", ".join(f"{reason} {count}" for reason, count in p["excluded"].items())
            L.append(
                f"**Telt niet mee:** {_oefeningen(n)} ({why}), gemarkeerd door de leerkracht (#342)."
                " Ze staan in de tijdlijn en het profiel, maar geven geen bewijs; de oefeningen deze periode tellen ze mee."
            )
            L.append("")
        if p["flawed"]:
            L += _flawed_lines(p["flawed"])
        L.append("### Diagnostiek")
        L.append("")
        L.append("**Per lesdag** (oefeningen · % juist · kalibratie · afgeronde subdoelen · waar):")
        L.append("")
        for r in p["timeline"]:
            L.append(f"- {r['day']}: {r['turns']} · {r['correct_pct']}% · {r['calibration_end']} · {r['advanced']} · {r['subgoals']}")
        if p["no_oefeningen"]:
            L.append(
                f"- **Geen oefeningen in de les van** {', '.join(p['no_oefeningen'])}, terwijl de klas werkte"
                " (afwezig, of in de klas met een laptop die niet werkte: de data zegt niet welk)"
            )
        if p["level_start"]:
            nl = {"easy": "makkelijke", "medium": "gewone", "hard": "moeilijke"}
            path = f"begon met {nl.get(p['level_start'], p['level_start'])} oefeningen, eindigde met {nl.get(p['level_end'], p['level_end'])}"
            if p["level_hard_from"] and p["level_start"] != "hard":
                path += f" (moeilijk vanaf {p['level_hard_from'][5:]})"
            L.append(f"- **Niveau binnen dit onderdeel:** {path}")
        L.append("")
        if p["reached"]:
            n_ms = len(milestone.get("subgoalIds") or [])
            L.append("**Onderdelen afgerond:** " + "; ".join(f"{t} op {d[5:]}" for t, d in p["reached"]) + f" ({len(p['reached'])} van {n_ms})")
            L.append("")
        if p["stamp_first"]:
            L.append(f"**Doelen aangetoond tussen** {p['stamp_first']} en {p['stamp_last']}.")
            L.append("")
        near = [r for r in p["near"] if r["status"] != "ver"]
        far = [r for r in p["near"] if r["status"] == "ver"]
        if near:
            L.append("**Bijna / aandacht:**")
            L.append("")
            for r in near:
                thin = " — te weinig vragen om aan te tonen" if r["thin"] else ""
                if r["status"] == "nooit bevraagd":
                    L.append(f"- {_lo_label(r['lo'])} — nooit bevraagd{thin}")
                    continue
                L.append(f"- {_lo_label(r['lo'])} — μ {r['mean']:.2f} — {r['status']}{thin}")
                L.append(f"  - herkomst: {_herkomst(r)}")
                L.append(f"  - hoogste niveau: {_highest(r['ratchet'])}")
                L.append(f"  - laatste vragen: {_last_answers(r)}")
            L.append("")
        if far:
            L.append("**Ver:**")
            L.append("")
            for r in far:
                L.append(f"- {_lo_label(r['lo'])} — μ {r['mean']:.2f} · herkomst: {_herkomst(r)}{' — te weinig vragen om aan te tonen' if r['thin'] else ''}")
            L.append("")
        pr = p["profile"]
        L.append(f"**Profiel:** {pr['turns']} oefeningen · denktijd {pr['think_time_s']} s · juist {pr['correct_pct']}% / deels {pr['partial_pct']}% / fout {pr['wrong_pct']}% · vervolgvragen {pr['follow_up_pct']}%")
        L.append(f"- per moeilijkheid: {', '.join(f'{k} {v}' for k, v in pr['by_difficulty'].items())}")
        L.append(f"- per vraagtype: {', '.join(f'{k} {v}' for k, v in pr['by_type'].items())}")
        if pr["by_kind"]:
            L.append(f"- per soort leerdoel: {', '.join(f'{k} {v}' for k, v in pr['by_kind'].items())}")
        L.append("")
        pasted_line = _blocked_pastes_line(p["blocked_pastes"])
        if pasted_line:
            L.append(pasted_line)
            L.append("")
        if p["fossils"]:
            L.append("**Fossielen** — niet aangetoond, al minstens een week niet meer bevraagd, terwijl recent werk op zijn niveau goed is:")
            L.append("")
            for f in p["fossils"]:
                L.append(f"- {_lo_label(f['lo'])} — μ {f['mean']:.2f}, {f['age_days']} dagen oud")
            L.append("")
        cr = p["cross_root"]
        if cr["positive"] or cr["negative"]:
            L.append(f"**Signalen vanuit ander doel, door de app weggegooid:** {cr['positive']} positief, {cr['negative']} negatief.")
            for r in cr["top"][:4]:
                L.append(f"- {r['lo']} +{r['pos']}/−{r['neg']} ({', '.join(r['days'])})")
            L.append("")
        lost = p["lost"]
        if lost["total"]:
            L.append(
                f"**Oefeningen die niet telden voor hun eigen leerdoel:** {lost['total']}, waarvan {lost['correct']} juist"
                f" ({lost['in_milestone']} over deze mijlpaal). Rechtstreekse vragen zonder oordeel op het gevraagde leerdoel:"
                " de app gooide het weg (#225) of de grader gaf het niet. Wat weg is, komt niet terug; alleen juist of fout bleef bewaard."
            )
            for r in lost["per"]:
                ms = " — mijlpaal" if r["in_milestone"] else ""
                L.append(
                    f"- {r['statement']} `{r['lo']}` ({r['subgoal_title']}) ×{r['n']}, {r['correct']} juist ({', '.join(r['days'])}){ms}"
                )
            L.append("")
        L.append("### Voor de leerkracht (concept)")
        L.append("")
        L.append("_[2 à 4 zinnen, vaktaal mag, blijft hier: wat moet de leerkracht weten om te beslissen — bijna-doelen, fossielen, lessen zonder oefeningen, een profiel dat op iets wijst]_")
        L.append("")
        L.append("**Observatie leerkracht:** ")
        L.append("")
        L.append("**Beslissing:** aftekenen / uitstellen / overslaan")
        L.append("")
        L.append("**Aanpassing:** — **Reden** (gaat mee naar het rapport, in je-vorm): ")
        L.append("")
        L.append("### Tekst voor het rapport (concept)")
        L.append("")
        L.append("_[gaat letterlijk naar de leerling en de ouders — pas schrijven ná de observaties van de leerkracht; twee koppen als gewone regels; je-vorm; geen vaktaal; zie de skill]_")
        L.append("")
        L.append("Verantwoording van je score")
        L.append("")
        L.append("_[3 à 5 zinnen]_")
        L.append("")
        L.append("Feedback")
        L.append("")
        L.append("_[4 à 8 zinnen]_")
        L.append("")
    return "\n".join(L)


def _render_json(milestone, klas, per_student, now) -> dict:
    return {
        "rulesVersion": rules.RULES_VERSION,
        "computedAt": now.isoformat().replace("+00:00", "Z"),
        "klas": klas,
        "milestoneId": milestone["id"],
        "milestoneTitle": milestone["title"],
        "periodStart": milestone.get("periodStart"),
        # Kern counts from this highest level on (#189); `apply` does not read it.
        "expectedDifficulty": milestone["expectedDifficulty"],
        "students": [
            {
                "uid": p["uid"],
                "name": p["name"],
                "skip": not p["has_data"],
                "skipReason": "geen data" if not p["has_data"] else "",
                "computed": {
                    "k": p["score"].k,
                    "u": p["score"].u,
                    "d": p["score"].d,
                    "mEnd": p["score"].m,
                    "proposal": p["score"].proposal,
                    "coreTotal": p["score"].core_total,
                    "coreCounted": p["score"].core_counted,
                    "extensionTotal": p["score"].extension_total,
                    "extensionMastered": p["score"].extension_mastered,
                    "masteredTotal": p["score"].mastered_total,
                    "hardCount": p["score"].hard_count,
                    "neverProbedCount": p["score"].never_probed,
                    "staleLoCount": p["reliability"].stale_lo_count,
                    "supervisedTurns": p["reliability"].supervised_turns,
                    "homeTurns": p["reliability"].home_turns,
                },
                "justification": None,
                "justificationSource": "ai",
                "adjustedGrade": None,
                "adjustmentNote": "",
            }
            for p in per_student
        ],
    }


# ---- validate ----------------------------------------------------------------


# `--regels` (#281): the rules every oefening replays with on `validate` and
# `replay-beliefs`. Without it each oefening replays with the rules of the
# build that wrote it (`rules.CURRENT`); `1.1` replays every one with
# formula 1.1, the ones from before 2.13.0 too — what the one-time rewrite
# at the release of 1.1 writes, if the teacher chooses it (#278).
RULE_CHOICES = {"1.1": rules.Variant(as_11=True)}


def _variant(args) -> rules.Variant:
    return RULE_CHOICES[args.regels] if getattr(args, "regels", None) else rules.CURRENT


def _rules_flag(args) -> str:
    """The flag again, for a command line the output suggests."""
    return f" --regels {args.regels}" if getattr(args, "regels", None) else ""


def _replay_student(uid: str, goals: dict, variant: rules.Variant = rules.CURRENT) -> tuple[list[dict], dict, dict]:
    """One student's turn log, `lo_beliefs` docs and the replay `validate`
    compares them to: `rules.replay` with the provenance the app recorded,
    so with the weight the app wrote the docs with, and with [variant]
    (`--regels`). `replay-beliefs` writes this same replay (#242), so
    `validate` with the same `--regels` reads its docs back as matching.

    The mastery guard reads the docs' stamps (`doc_stamps`, #327), as the
    app does: a stamp the replay does not give still guards there."""
    turns, stored = cosmos.turns(uid), cosmos.beliefs(uid)
    return turns, stored, rules.replay(turns, goals, variant=variant, stamps=doc_stamps(stored))


def doc_stamps(stored: dict) -> dict[tuple[str, str], dt.datetime]:
    """The stamp the app reads on each of [stored] that has one
    (`app_stamp`): what its mastery guard decides on (#327)."""
    return {key: at for key, doc in stored.items() if (at := app_stamp(doc)) is not None}


def _last_build(turns: list[dict]) -> str:
    """The `clientVersion` on the last oefening (#165); `oud` for a build
    without the field, `geen` without oefeningen."""
    return (turns[-1].get("clientVersion") or "oud") if turns else "geen"


def cmd_validate(args) -> None:
    """Replays with the rules the app computes with now and compares to
    `lo_beliefs`. A student whose client computes the same, on docs no older
    replay rewrote, matches to the rounding.

    The replay is `rules.replay` as `draft` calls it, not a variant of its
    own: until #203 this passed the flags of the arithmetic from before #167
    and #169, and every doc with a negative on `easy` or `hard`, or an
    incidental negative, read as an old build. Which build wrote the last
    oefening is on the record since #165 (`clientVersion`); a record
    without it comes from a build that still computes the old way. The
    oefeningen are not replayed each with its own build's arithmetic: the
    one-time rewrite of `lo_beliefs` (2026-09-23) recomputed the docs of
    every student on a client since #108 from the whole log, with the
    arithmetic of #167 and #169. The old arithmetic lives on in storage only
    where an old build wrote after that, or on a doc the rewrite left alone,
    and that is the deviation this command is for (README, *validate*).

    Unlike `draft`, it weighs a turn as supervised only where the app
    recorded it so (#219): that is what the app weighed when it wrote the
    doc. The turns from before #219, which `draft` reads by the timetable,
    are all `home` here, as they are in `lo_beliefs`.

    With `--regels 1.1` (#281) every oefening replays with formula 1.1, the
    ones of a build from before 2.13.0 too: the replay `replay-beliefs
    --regels 1.1` writes. After that rewrite this is the comparison that
    matches; without the flag every doc it rewrote reads as a deviation.
    The highest level is compared to the higher of that replay's and the
    replay by build (`_kept_level`): a rewrite never lowers it.

    μ is compared on one clock (`mean_deviation`, #328): the doc's and the
    replay's, each decayed to the later of the doc's `lastUpdatedAt` and
    the replay's last write. That is where the app's next write starts, and
    where `replay-beliefs` puts α and β."""
    goals = cosmos.goals()
    students = cosmos.accounts(args.klas)
    variant = _variant(args)
    print(f"{'leerling':26}{'docs':>6}{'vergeleken':>12}{'|d mean|>0.01':>14}{'hoogste niveau anders':>24}{'laatste build':>16}")
    marked = []
    for a in students:
        turns, stored, st = _replay_student(a["uid"], goals, variant)
        n_marked = sum(1 for t in turns if rules.is_excluded(t))
        if n_marked:
            marked.append(f"{_full_name(a)} ({n_marked})")
        by_build = st if variant == rules.CURRENT else rules.replay(turns, goals)
        n = off = rat = 0
        for key, b in stored.items():
            s = st.get(key)
            if not s:
                continue
            n += 1
            if mean_deviation(b, s) > 0.01:
                off += 1
            if b.get("highestPositiveDifficulty") and b["highestPositiveDifficulty"] != _kept_level(s, by_build.get(key)):
                rat += 1
        build = _last_build(turns)
        print(f"{a.get('firstName','')+' '+a.get('lastName',''):26}{len(stored):>6}{n:>12}{off:>14}{rat:>24}{build:>16}")
    print(
        f"\nHerspeeld met de regels van de app sinds #167 en #169 ({rules.RULES_VERSION})"
        + ("." if getattr(args, "regels", None) else ", zoals het concept.") +
        " Een afwijking wijst op een document dat een oude build schreef (laatste build 'oud': de laatste oefening"
        " kwam van een build zonder clientVersion, die nog met de oude rekenregels werkt), of op een document"
        " dat met een oudere herspeling herschreven werd."
        " Ze raken het concept niet, dat leest alleen turn_history."
        " Anders dan in het concept weegt een oefening hier alleen als 'onder toezicht' (×1,25) als de app ze zo"
        " bewaarde, want zo schreef de app het document; het concept leest ook de oefeningen van vóór #219 volgens"
        " het lesrooster van de klas."
    )
    print(_rules_note(args))
    if marked:
        print(
            "Oefeningen die niet meetellen (markeer, #342), overgeslagen in de herspeling: " + ", ".join(marked) + "."
            " De app kent de markering niet: een document waar zo'n oefening bewijs gaf, wijkt af tot"
            f" replay-beliefs --klas {args.klas}{_rules_flag(args)} --uitgesloten het verlaagt."
        )


def _kept_level(state: rules.LoState, by_build: rules.LoState | None) -> str | None:
    """The highest level a doc keeps after a rewrite with [state]'s replay:
    the higher of it and the replay by build's ([by_build]). The level is
    one-way (#103), so `replay-beliefs` never lowers it, and a build from
    before #276 raised it on every direct signal, where 1.1 raises it only
    on the question's target. Without `--regels` the two are the same."""
    levels = [state.ratchet] + ([by_build.ratchet] if by_build is not None else [])
    return max(levels, key=lambda level: rules.DIFF_ORDER[level])


def _rules_note(args) -> str:
    """What `--regels` did to the replay, for `validate` and `replay-beliefs`."""
    if getattr(args, "regels", None):
        return (
            f"--regels {args.regels}: elke oefening herspeeld met de regels van {args.regels}, ook die van een build"
            " van vóór 2.13.0 (vergeten per antwoord, een meerkeuzevraag weegt de helft, de vierde voorwaarde"
            " voor de stempel), anders dan het concept, dat elke oefening met de regels van haar build herspeelt."
            " Zo herschrijft replay-beliefs --regels 1.1 de documenten bij de release."
        )
    return (
        "Elke oefening herspeeld met de regels van de build die ze schreef: een oefening van vóór 2.13.0 zonder"
        " vergeten. Na een herschrijving met replay-beliefs --regels 1.1: vergelijk met --regels 1.1."
    )


# ---- backup ------------------------------------------------------------------


def _backup(
    students: list[dict], milestone_id: str | None, out_dir: Path, label: str, progress: bool = False,
) -> Path:
    """The students' docs before a write. With [progress] their `progress`
    docs too, which `replay-beliefs --uitgesloten` lowers (#352)."""
    out_dir.mkdir(parents=True, exist_ok=True)
    dump = {"takenAt": _stamp(), "accounts": students, "grade_proposals": [], "lo_beliefs": []}
    if progress:
        dump["progress"] = []
    for a in students:
        uid = a["uid"]
        if milestone_id:
            doc = cosmos.read("grade_proposals", f"{uid}_{milestone_id}", uid)
            if doc:
                dump["grade_proposals"].append(doc)
        else:
            dump["grade_proposals"] += cosmos.query("grade_proposals", "SELECT * FROM c WHERE c.uid=@u", {"@u": uid}, pk=uid, cross=False)
            dump["lo_beliefs"] += list(cosmos.beliefs(uid).values())
        if progress:
            dump["progress"] += list(cosmos.progress(uid).values())
    path = out_dir / f"backup_{label}_{dump['takenAt']}.json"
    path.write_text(json.dumps(dump, ensure_ascii=False), encoding="utf-8")
    return path


def cmd_backup(args) -> None:
    students = cosmos.accounts(args.klas)
    path = _backup(students, None, Path(args.out or BACKUP_DIR), _slug(args.klas))
    print(f"back-up: {path}")


# ---- apply -------------------------------------------------------------------

# Counted by `draft` since #171 (`rules.reliability`); `neverProbedCount`
# comes with the score.
RELIABILITY_FIELDS = ("staleLoCount", "supervisedTurns", "homeTurns")


def cmd_apply(args) -> None:
    data = json.loads(Path(args.draft).read_text(encoding="utf-8"))
    mid = data["milestoneId"]
    students = cosmos.accounts(data["klas"])
    by_uid = {a["uid"]: a for a in students}

    # No lesson guard, unlike `replay-beliefs`: the student app never opens
    # `grade_proposals`, so a write in the lesson collides with nothing a
    # student does, and a teacher editing the same proposal meets If-Match.
    todo = [s for s in data["students"] if not s.get("skip")]
    missing = [s["name"] for s in todo if not s.get("justification")]
    if missing and not args.force:
        sys.exit("Zonder verantwoording niet aftekenen (of --force):\n  " + ", ".join(missing))

    for s in todo:
        j = s.get("justification") or ""
        if "Verantwoording van je score" not in j or "\nFeedback" not in j:
            print(f"  let op: {s['name']}: de rapporttekst mist een van de twee koppen")
    # A sidecar drafted before these were counted has no value for them. A
    # missing field on the proposal is honest; a 0 the teacher then reads
    # as "0 thuis" beside 200 oefeningen is not.
    uncounted = [s["name"] for s in todo if any(f not in s["computed"] for f in RELIABILITY_FIELDS)]
    if uncounted:
        print("  let op: dit concept telt verouderde leerdoelen en oefeningen onder toezicht/thuis nog niet; die velden blijven weg in plaats van 0 (maak een nieuw concept om ze te tellen): " + ", ".join(uncounted))
    path = _backup([by_uid[s["uid"]] for s in todo if s["uid"] in by_uid], mid, BACKUP_DIR, f"{_slug(data['klas'])}_apply")
    print(f"back-up: {path}")

    now = _now().isoformat().replace("+00:00", "Z")
    written = conflicts = 0
    for s in todo:
        c = s["computed"]
        doc = {
            "id": f"{s['uid']}_{mid}",
            "type": "grade_proposal",
            "uid": s["uid"],
            "milestoneId": mid,
            "formulaVersion": data["rulesVersion"],
            "computedAt": data["computedAt"],
            "k": c["k"], "u": c["u"], "d": c["d"],
            "mEnd": c["mEnd"],
            "proposal": c["proposal"],
            "coreTotal": c["coreTotal"], "coreCounted": c["coreCounted"],
            "extensionTotal": c["extensionTotal"], "extensionMastered": c["extensionMastered"],
            "masteredTotal": c["masteredTotal"], "hardCount": c["hardCount"],
            "neverProbedCount": c["neverProbedCount"],
            **{f: c[f] for f in RELIABILITY_FIELDS if f in c},
            "justification": s["justification"],
            "justificationAt": now,
            "justificationSource": s.get("justificationSource") or "ai",
            "adjustmentNote": s.get("adjustmentNote") or "",
            "signedOffAt": now,
        }
        if s.get("adjustedGrade") is not None:
            doc["adjustedGrade"] = int(s["adjustedGrade"])
        existing = cosmos.read("grade_proposals", doc["id"], s["uid"])
        if existing and existing.get("signedOffAt") and not args.force:
            print(f"  {s['name']}: al afgetekend op {existing['signedOffAt'][:10]} — overgeslagen (--force om te overschrijven)")
            continue
        try:
            cosmos.upsert("grade_proposals", doc, s["uid"], etag=existing["_etag"] if existing else None)
            written += 1
            final = doc.get("adjustedGrade", doc["proposal"])
            print(f"  {s['name']}: {doc['proposal']}" + (f" → {final} (aangepast)" if "adjustedGrade" in doc else "") + "  afgetekend")
        except cosmos.Conflict:
            conflicts += 1
            print(f"  {s['name']}: CONFLICT — doc veranderde intussen, niet geschreven")
    skipped = [s["name"] for s in data["students"] if s.get("skip")]
    print(f"\ngeschreven {written}, conflicten {conflicts}, overgeslagen {len(skipped)}" + (f" ({', '.join(skipped)})" if skipped else ""))
    print("Vrijgeven naar de leerlingen gebeurt in de app: Rapporten → Vrijgeven.")


# ---- replay-beliefs (#242) ---------------------------------------------------

# What `replay-beliefs` writes on a `lo_beliefs` doc; `lastUpdatedAt` only
# with new α and β, where the replay wrote the LO later than the app did
# (#328, `_on_one_clock`); `lastProbedAt` only where the doc has none (#275:
# "neem het mee"); the own-question counts of formula 1.1 (#278, #279) as
# the larger of stored and replayed (#281). Every other field —
# `regressedAt`, the calibration clock, and the session state of #275,
# `returnWrongAt` and `thinCheckedAt` (what the app did with a return, no
# belief a replay recomputes) — stays as the app wrote it.
BELIEF_FIELDS = (
    "alpha", "beta", "lastUpdatedAt", "firstMasteredAt", "highestPositiveDifficulty", "lastProbedAt",
    "ownQuestions", "ownQuestionsRight", "ownQuestionsRightNonMcq",
)
# α + β from which an LO was "on the cap" until formula 1.1: not
# practiceable any more (CONDUCTOR_POLICY §2.1, §3.4 before #278). The dry
# run counts the docs a rewrite takes under it (#281).
SATURATED_EVIDENCE = 18.0
# α and β within this of the stored ones, on one clock (`_on_one_clock`),
# are the same numbers computed twice: Dart and Python round apart in the
# last bits. On 6EWI (2026-10-07) that stayed under 1e-5, and every real
# deviation was over 1e-2. The doc keeps its own.
BELIEF_TOLERANCE = 1e-4


def _app_iso(at: dt.datetime) -> str:
    """[at] as the app stores a moment (`DateTime.toUtc().toIso8601String()`):
    milliseconds always, microseconds only when there are any, and `Z`."""
    utc = at.replace(tzinfo=dt.timezone.utc) if at.tzinfo is None else at.astimezone(dt.timezone.utc)
    micro = utc.microsecond % 1000
    return f"{utc:%Y-%m-%dT%H:%M:%S}.{utc.microsecond // 1000:03d}" + (f"{micro:03d}" if micro else "") + "Z"


def _stored_at(raw) -> dt.datetime | None:
    """A moment on a stored doc; None where the app would read none
    (`DateTime.tryParse` on a missing or unreadable value)."""
    if not isinstance(raw, str):
        return None
    try:
        at = rules.parse_at(raw)
    except ValueError:
        return None
    return at.replace(tzinfo=dt.timezone.utc) if at.tzinfo is None else at


def _stored_number(raw) -> float:
    """α or β on a stored doc; the prior where the app would read it so."""
    return float(raw) if isinstance(raw, (int, float)) and not isinstance(raw, bool) else rules.PRIOR


def _stored_count(raw) -> int | None:
    """A count on a stored doc; None where the app reads none, a missing or
    unreadable value: `ownQuestions` then reads 0, and the two right counts
    stay missing, which is not 0 (#279, #275)."""
    return int(raw) if isinstance(raw, (int, float)) and not isinstance(raw, bool) else None


# `LoBelief.fromCosmos` reads a doc without a readable `lastUpdatedAt` as
# written in 1970.
_APP_EPOCH = dt.datetime(1970, 1, 1, tzinfo=dt.timezone.utc)


def _app_state(doc: dict) -> rules.LoState:
    """[doc] as the app reads it, as a `rules.LoState` for the rules'
    judgements. A missing count reads 0 here; `_has_right_counts` tells the
    missing right counts apart."""
    return rules.LoState(
        alpha=_stored_number(doc.get("alpha")),
        beta=_stored_number(doc.get("beta")),
        last_at=_stored_at(doc.get("lastUpdatedAt")) or _APP_EPOCH,
        positive_at_calibrated_at=_stored_at(doc.get("lastPositiveAtCalibratedAt")),
        first_mastered_at=_stored_at(doc.get("firstMasteredAt")),
        own_questions=_stored_count(doc.get("ownQuestions")) or 0,
        own_right=_stored_count(doc.get("ownQuestionsRight")) or 0,
        own_right_open=_stored_count(doc.get("ownQuestionsRightNonMcq")) or 0,
    )


def _on_one_clock(
    stored: dict, state: rules.LoState
) -> tuple[tuple[float, float], tuple[float, float], dt.datetime | None]:
    """(α, β) of [stored] and of [state] on one clock (#328), and that
    clock: each decayed to the later of the doc's `lastUpdatedAt` and the
    replay's last write (`LoState.last_at`). The app decays from the doc's
    clock at its next write, the replay from its own, and the two differ
    where a build wrote what the replay does not (an incidental negative,
    #167) or dropped what it reads. Decay is composable, so two pairs equal
    here stay equal at every later write.

    Without a clock on one side, that side reads as it is: a replay without
    one (a state built by hand) on the doc's clock, and a doc without a
    readable `lastUpdatedAt` (none in the class data, 2026-11-21) on the
    replay's — not from 1970, as the app would read it."""
    clock = _stored_at(stored.get("lastUpdatedAt"))
    doc = rules.LoState(alpha=_stored_number(stored.get("alpha")), beta=_stored_number(stored.get("beta")), last_at=clock)
    at = max((c for c in (clock, state.last_at) if c is not None), default=None)
    if at is None:
        return (doc.alpha, doc.beta), (state.alpha, state.beta), None
    return rules.decayed(doc, at), rules.decayed(state, at), at


def mean_deviation(stored: dict, state: rules.LoState) -> float:
    """|Δμ| between [stored] and [state] on one clock (`_on_one_clock`):
    what `validate` counts over 0.01. A doc `replay-beliefs` wrote reads 0
    here, whatever its clock (#328)."""
    (a, b), (ra, rb), _ = _on_one_clock(stored, state)
    return abs(ra / (ra + rb) - a / (a + b))


def _has_right_counts(doc: dict) -> bool:
    """`LoBelief.hasRightCounts`: false on a doc from before formula 1.1."""
    return any(_stored_count(doc.get(f)) is not None for f in ("ownQuestionsRight", "ownQuestionsRightNonMcq"))


def app_ever_mastered(doc: dict) -> bool:
    """`belief_math.everMasteredBelief`: the stamp, or on a doc without it
    the reading of an old one — conditions 1–3 of §4.1 on the stored
    numbers, and condition 4 where the doc keeps the counts (#279)."""
    s = _app_state(doc)
    if s.first_mastered_at is not None:
        return True
    if not s.mastered_at():
        return False
    return not _has_right_counts(doc) or (
        s.own_right >= rules.STAMP_OWN_RIGHT_MIN and s.own_right_open >= rules.STAMP_OWN_RIGHT_NON_MCQ_MIN
    )


def app_stamp(doc: dict) -> dt.datetime | None:
    """The stamp the app reads on [doc]: `firstMasteredAt`, or on an old doc
    without it that reads as mastered (`app_ever_mastered`) its
    `lastUpdatedAt`, which the app writes as the stamp at its next write."""
    at = _stored_at(doc.get("firstMasteredAt"))
    if at is None and app_ever_mastered(doc):
        at = _app_state(doc).last_at
    return at


def app_stuck(doc: dict, now: dt.datetime) -> bool:
    """Stuck as #275 brings it back (`Conductor`, `RecheckRule.stuck`): no
    stamp (`app_ever_mastered`), and `rules.is_stuck` on the doc decayed to
    [now] — at least 6 own questions and μ under 0.6. A doc without
    `ownQuestions` reads 0, so it is not stuck until the count is filled."""
    return not app_ever_mastered(doc) and rules.is_stuck(_app_state(doc), now)


def app_thin_stamp(doc: dict) -> bool:
    """`belief_math.isThinStamp`: a stamp on fewer than two right own
    questions, on a doc that keeps the counts. A stamp without them is no
    thin one, so filling them decides which stamps from before 1.1 are."""
    return _has_right_counts(doc) and rules.is_thin_stamp(_app_state(doc))


def on_the_cap(doc: dict) -> bool:
    """α + β at `SATURATED_EVIDENCE` or more: an LO the app did not ask any
    more until formula 1.1."""
    return _stored_number(doc.get("alpha")) + _stored_number(doc.get("beta")) >= SATURATED_EVIDENCE


def _on_a_later_oefening(replayed: dt.datetime, stored: dt.datetime, oefening_times: list[dt.datetime]) -> bool:
    """Whether the stored stamp fell on a later oefening than the replayed
    one: an oefening began after the replayed stamp and no later than the
    stored one. The replay stamps at the oefening's `turnAt`, the app when it
    writes the doc, a second or so later: on the same oefening the two differ
    without one being earlier."""
    i = bisect.bisect_right(oefening_times, replayed)
    return i < len(oefening_times) and oefening_times[i] <= stored


def replayed_belief(stored: dict, state: rules.LoState, oefening_times: list[dt.datetime]) -> dict:
    """[stored] with the fields the replay restores (#242, `BELIEF_FIELDS`),
    and nothing else changed. [oefening_times] are the student's oefeningen, by
    `turnAt`, sorted.

    - α and β: the replay's on the doc's clock (#328), unless they are the
      stored ones to within `BELIEF_TOLERANCE` there (`_on_one_clock`).
      The app decays from `lastUpdatedAt` at its next write, so they must
      fit that clock: where the doc's is later than the replay's last write
      (a build wrote what the replay does not, an incidental negative,
      #167), the replay's α and β decayed to it, and the clock stays; where
      it is earlier (the replay reads what the build dropped) or missing,
      the replay's α and β with its clock as `lastUpdatedAt`: the write
      the app would have made. Decay is composable, so the app's next
      write comes out where the replay does;
    - `firstMasteredAt`: the earliest of the stored and the replayed stamp,
      by oefening — on the same oefening the app's own stamp stays
      (`_on_a_later_oefening`). Never cleared: a stamp the replay does not
      reach stays, and without either the field stays away. The stored
      stamp is the one the app reads (`app_stamp`): on an old doc without
      the field that reads as mastered, its `lastUpdatedAt`, which the app
      writes as the stamp at its next write. Where the counts below, or new
      α and β, would end that reading, or a later clock would move it, it
      is written here, as the app would;
    - `highestPositiveDifficulty`: the highest of the stored and the
      replayed level. Never lowered; an unknown stored level reads as none,
      as the app reads it;
    - `lastProbedAt` (#275, the backfill of #187 the README describes):
      the replay's last direct probe, only on a doc without the field —
      what the app wrote goes first — and not at all when the replay has
      none (never asked directly, as the app already reads it). A doc
      without it reads `lastUpdatedAt`, at worst late; since #275 the
      recheck slot reaches earlier roots too, where those docs are;
    - `ownQuestions`, `ownQuestionsRight` and `ownQuestionsRightNonMcq`
      (#281): each the larger of the stored and the replayed count
      (`LoState.own_questions`, `own_right`, `own_right_open`). The replay
      counts every oefening in `turn_history`, the ones the app counted
      too. The two right counts are written together, also as 0 on a doc
      without them: missing is not 0 for the app (#279). `ownQuestions`
      reads 0 when missing, so a 0 leaves it away.

    The stamp, the level and the counts are one-way in the app too (#168,
    #103, #279): this restores what an old build never wrote, and takes
    nothing away. Filling the right counts does change one reading: a
    stamp on a doc without them is no thin stamp (#275), and with them it
    can be (`app_thin_stamp`)."""
    doc = dict(stored)
    (alpha, beta), (new_alpha, new_beta), at = _on_one_clock(stored, state)
    if abs(new_alpha - alpha) > BELIEF_TOLERANCE or abs(new_beta - beta) > BELIEF_TOLERANCE:
        doc["alpha"], doc["beta"] = new_alpha, new_beta
        if at is not None and at != _stored_at(stored.get("lastUpdatedAt")):
            doc["lastUpdatedAt"] = _app_iso(at)
    replayed, stamp = state.first_mastered_at, app_stamp(stored)
    if replayed is not None and (
        stamp is None or (replayed < stamp and _on_a_later_oefening(replayed, stamp, oefening_times))
    ):
        doc["firstMasteredAt"] = _app_iso(replayed)
    questions = _stored_count(stored.get("ownQuestions")) or 0
    if state.own_questions > questions:
        doc["ownQuestions"] = state.own_questions
    right = (_stored_count(stored.get("ownQuestionsRight")), _stored_count(stored.get("ownQuestionsRightNonMcq")))
    counts = (max(right[0] or 0, state.own_right), max(right[1] or 0, state.own_right_open))
    if counts != right:
        doc["ownQuestionsRight"], doc["ownQuestionsRightNonMcq"] = counts
    level = stored.get("highestPositiveDifficulty")
    rank = rules.DIFF_ORDER.get(level, -1) if isinstance(level, str) else -1
    if rules.DIFF_ORDER[state.ratchet] > rank:
        doc["highestPositiveDifficulty"] = state.ratchet
    if _stored_at(stored.get("lastProbedAt")) is None and state.last_direct_at is not None:
        doc["lastProbedAt"] = _app_iso(state.last_direct_at)
    after = app_stamp(doc)
    if stamp is not None and (after is None or after > stamp):
        # The stamp the app read on the old doc, which this write would end,
        # or move to the later clock (#328).
        doc["firstMasteredAt"] = _app_iso(stamp)
    return doc


def belief_changes(stored: dict, new: dict) -> set[str]:
    """What [new] changes on [stored]: `alpha/beta` (with their clock
    `lastUpdatedAt`, where it moves, #328), `stamp gained` (the app read
    none), `stamp earlier`, `stamp kept` (the stamp the app read on an old
    doc without the field, now written, `app_stamp`), `level raised`,
    `clock filled` (#275), `counts` (#281). Empty: nothing to write."""
    changes = set()
    if any(new.get(f) != stored.get(f) for f in ("alpha", "beta", "lastUpdatedAt")):
        changes.add("alpha/beta")
    if new.get("firstMasteredAt") != stored.get("firstMasteredAt"):
        before = app_stamp(stored)
        if before is None:
            changes.add("stamp gained")
        else:
            changes.add("stamp kept" if _stored_at(new.get("firstMasteredAt")) == before else "stamp earlier")
    if new.get("highestPositiveDifficulty") != stored.get("highestPositiveDifficulty"):
        changes.add("level raised")
    if new.get("lastProbedAt") != stored.get("lastProbedAt"):
        changes.add("clock filled")
    if any(new.get(f) != stored.get(f) for f in ("ownQuestions", "ownQuestionsRight", "ownQuestionsRightNonMcq")):
        changes.add("counts")
    return changes


def belief_effects(stored: dict, new: dict, now: dt.datetime) -> set[str]:
    """What the app reads differently of [new] than of [stored] at [now]
    (#281, the dry run's last columns): `off the cap` (α + β was at
    `SATURATED_EVIDENCE` or more, now under it: practiceable again),
    `stuck` (`app_stuck`: comes back as a recheck, a notch lower first,
    #275) and `thin` (`app_thin_stamp`: one check question a week after its
    last direct probe; the stamp stays)."""
    effects = set()
    if on_the_cap(stored) and not on_the_cap(new):
        effects.add("off the cap")
    if app_stuck(new, now) and not app_stuck(stored, now):
        effects.add("stuck")
    if app_thin_stamp(new) and not app_thin_stamp(stored):
        effects.add("thin")
    return effects


# ---- replay-beliefs --uitgesloten (#342) ----------------------------------------

# The own-question counts on a doc and on a `rules.LoState`.
_COUNTS = (("ownQuestions", "own_questions"), ("ownQuestionsRight", "own_right"),
           ("ownQuestionsRightNonMcq", "own_right_open"))


def marking_differs(
    marked: rules.LoState, without: rules.LoState | None,
    by_build: tuple[rules.LoState | None, rules.LoState | None] | None = None,
) -> bool:
    """Whether the oefeningen marked as not counting changed an LO (#342):
    [marked] is its replay with them (`skip_excluded=False`), [without] the
    replay without them, None where only marked oefeningen reached it, both
    with the rules of `--regels`. With `--regels` (#351) [by_build] is the
    same pair (with, without) replayed by build, as the app computed: a
    build from before #276 raised the level on every direct signal, 1.1
    only on the question's target, so a level a marked oefening gave under
    its build's rules shows only there. Without `--regels` the two pairs
    are one, and [by_build] is None.

    The LO differs where either pair does: in α and β on one clock (beyond
    `BELIEF_TOLERANCE`), the stamp, the highest level, the positive at
    calibration or the counts. A marked neutral moves only the clock: no
    difference."""
    pairs = [(marked, without), *([by_build] if by_build is not None else [])]
    return any(m is not None and _pair_differs(m, w) for m, w in pairs)


def _pair_differs(marked: rules.LoState, without: rules.LoState | None) -> bool:
    if marked.first_excluded_at is None:
        return False
    w = without or rules.LoState()
    at = max((c for c in (marked.last_at, w.last_at) if c is not None), default=None)
    (a, b), (c, d) = rules.decayed(marked, at), rules.decayed(w, at)
    return (
        abs(a - c) > BELIEF_TOLERANCE or abs(b - d) > BELIEF_TOLERANCE
        or marked.first_mastered_at != w.first_mastered_at
        or marked.ratchet != w.ratchet
        or marked.positive_at_calibrated_at != w.positive_at_calibrated_at
        or any(getattr(marked, attr) != getattr(w, attr) for _, attr in _COUNTS)
    )


def lowered_belief(
    stored: dict, marked: rules.LoState, without: rules.LoState | None,
    by_build: tuple[rules.LoState | None, rules.LoState | None] | None = None,
) -> dict:
    """[stored] with what the oefeningen marked as not counting gave taken
    away (#342, `replay-beliefs --uitgesloten`), for an LO where
    `marking_differs`. [marked] and [without] are its replays with and
    without them with the rules of `--regels`; [by_build] the same pair
    replayed by build, with `--regels` only (#351): `validate` keeps the
    higher level of the two rule sets (`_kept_level`), and a stamp either
    gives without the marked oefeningen was earned without them (#168).
    Without `--regels` the two are one. Unlike `replayed_belief` this may
    lower, and only by what the marking changes:

    - α and β: those of the replay without (`--regels`), on the doc's
      clock (#328, `_on_one_clock`), unless within `BELIEF_TOLERANCE`
      there;
    - `firstMasteredAt`, where the marked oefeningen gave a replay its
      stamp (without them it falls later or not at all, in either rule
      set), and the stamp the app reads (`app_stamp`) does not fall before
      the first marked oefening on the LO (`LoState.first_excluded_at`):
      it stays when a replay without them, of either rule set, gives a
      stamp on or before it; else it goes to the earliest later one they
      give, or away when neither gives one. A stamp from before the first
      marked oefening stays, as does one no replay with them gives
      (another reason, an old build, the rewrite of 09-11);
    - `lastPositiveAtCalibratedAt` (condition 3 of the stamp), where a
      marked oefening was the last positive at calibration of the replay
      with `--regels` and the doc's does not fall before the first marked
      one: that of the replay without, or gone. Otherwise a doc without its
      stamp that is still over the bar reads as mastered
      (`everMasteredBelief`), and the app would stamp it again at its next
      write;
    - `highestPositiveDifficulty`: down to the level `validate` keeps
      without the marked oefeningen, `_kept_level` of the two replays
      without — where the doc's is higher, and no higher than the level
      the replays with them keep: one they explain. Never raised, and a
      level neither replay with them reaches stays;
    - `ownQuestions`, `ownQuestionsRight`, `ownQuestionsRightNonMcq`, where
      the marked oefeningen added to the count in the replay (`--regels`):
      down to the count of the replay without them, where the doc has
      more. A doc counts as the replay with them does (the app counts each
      own question as the replay does, and the rewrite of 09-11 filled the
      counts from the whole log, #281), so that is what the marked
      oefeningen added — and never under 0. Not "the doc minus what they
      added": that would take it again on a second run, or on a later
      marking of the same LO. A count the doc does not have stays away.

    Every other field stays as the app wrote it. A second run has nothing
    to write: every rule above lands where the replays without land, and
    `lowering_plan` replays them on the stamps this leaves, and the
    replays with on the stamps the app read (#351)."""
    doc = dict(stored)
    w = without or rules.LoState()
    pairs = [(marked, w)]
    if by_build is not None:
        pairs.append((by_build[0] or rules.LoState(), by_build[1] or rules.LoState()))
    first_marked = min((m.first_excluded_at for m, _ in pairs if m.first_excluded_at is not None), default=None)
    (alpha, beta), (new_alpha, new_beta), at = _on_one_clock(stored, w)
    if abs(new_alpha - alpha) > BELIEF_TOLERANCE or abs(new_beta - beta) > BELIEF_TOLERANCE:
        doc["alpha"], doc["beta"] = new_alpha, new_beta
        if at is not None and at != _stored_at(stored.get("lastUpdatedAt")):
            doc["lastUpdatedAt"] = _app_iso(at)
    stamp = app_stamp(stored)
    target = stamp
    gave_stamp = any(
        m.first_mastered_at is not None and (p.first_mastered_at is None or p.first_mastered_at > m.first_mastered_at)
        for m, p in pairs
    )
    if gave_stamp and stamp is not None and first_marked is not None and stamp >= first_marked:
        replayed = [p.first_mastered_at for _, p in pairs if p.first_mastered_at is not None]
        if not any(r <= stamp for r in replayed):
            target = min(replayed, default=None)
    if target is None:
        doc.pop("firstMasteredAt", None)
    elif target != stamp:
        doc["firstMasteredAt"] = _app_iso(target)
    calibrated = _stored_at(stored.get("lastPositiveAtCalibratedAt"))
    if (
        calibrated is not None and first_marked is not None and calibrated >= first_marked
        and marked.positive_at_calibrated_at != w.positive_at_calibrated_at
    ):
        if w.positive_at_calibrated_at is None:
            doc.pop("lastPositiveAtCalibratedAt", None)
        elif w.positive_at_calibrated_at < calibrated:
            doc["lastPositiveAtCalibratedAt"] = _app_iso(w.positive_at_calibrated_at)
    level = stored.get("highestPositiveDifficulty")
    rank = rules.DIFF_ORDER.get(level, -1) if isinstance(level, str) else -1
    kept = _kept_level(w, pairs[1][1] if by_build is not None else None)
    given = _kept_level(marked, pairs[1][0] if by_build is not None else None)
    if rules.DIFF_ORDER[kept] < rank <= rules.DIFF_ORDER[given]:
        if kept is None:
            doc.pop("highestPositiveDifficulty", None)
        else:
            doc["highestPositiveDifficulty"] = kept
    for field_name, attr in _COUNTS:
        n, floor = _stored_count(stored.get(field_name)), getattr(w, attr)
        if n is not None and getattr(marked, attr) > floor and n > floor:
            doc[field_name] = max(0, floor)
    if target is not None and app_stamp(doc) != target:
        # The stamp the app read on an old doc without the field, which the
        # new α and β would end (as in `replayed_belief`).
        doc["firstMasteredAt"] = _app_iso(target)
    return doc


def lowered_changes(stored: dict, new: dict) -> set[str]:
    """What [new] changes on [stored] in `--uitgesloten` (#342), by what the
    app reads: `alpha/beta` (with their clock), `stamp removed`, `stamp
    later`, `stamp kept` (written as the app read it), `stamp gained` (a
    marked wrong answer taken away lets an old doc read as mastered),
    `level lowered`, `calibration` (the positive at calibration earlier or
    gone), `counts lowered`. Empty: nothing to write."""
    changes = set()
    if any(new.get(f) != stored.get(f) for f in ("alpha", "beta", "lastUpdatedAt")):
        changes.add("alpha/beta")
    before, after = app_stamp(stored), app_stamp(new)
    if before is not None and after is None:
        changes.add("stamp removed")
    elif before is None and after is not None:
        changes.add("stamp gained")
    elif before is not None and after > before:
        changes.add("stamp later")
    elif new.get("firstMasteredAt") != stored.get("firstMasteredAt"):
        changes.add("stamp kept")
    if new.get("highestPositiveDifficulty") != stored.get("highestPositiveDifficulty"):
        changes.add("level lowered")
    if new.get("lastPositiveAtCalibratedAt") != stored.get("lastPositiveAtCalibratedAt"):
        changes.add("calibration")
    if any(new.get(f) != stored.get(f) for f, _ in _COUNTS):
        changes.add("counts lowered")
    return changes


def marked_stamps(
    turns: list[dict], stored: dict, marked: list[dict | None],
) -> dict[tuple[str, str], dt.datetime]:
    """The stamps the replays with the marked oefeningen ([marked], the
    replays of [turns] with `skip_excluded=False`) read for the mastery
    guard (#327, #351): those on the docs (`doc_stamps`), and where a doc
    no longer has the stamp those replays give — the earliest of them; an
    earlier `--uitgesloten` took it away or moved it later, or the teacher
    did — that one. The app read it when it read those oefeningen, so a
    second run replays them as the first did. A doc with its stamp on the
    same oefening, or an earlier one, keeps its own
    (`_on_a_later_oefening`)."""
    stamps = doc_stamps(stored)
    times = sorted(rules.parse_at(t["turnAt"]) for t in turns if not rules.is_audit(t))
    for key in stored:
        given = [st[key].first_mastered_at for st in marked if st is not None and key in st]
        given = [at for at in given if at is not None]
        if not given:
            continue
        at, own = min(given), stamps.get(key)
        if own is None or _on_a_later_oefening(at, own, times):
            stamps[key] = at
    return stamps


# How often `lowering_plan` replays without the marked oefeningen, at most
# (#351): once where no stamp goes or moves, twice where one does.
LOWERING_ROUNDS = 4


def lowering_plan(
    turns: list[dict], goals: dict, stored: dict, variant: rules.Variant,
) -> tuple[list[tuple[str, str]], dict[tuple[str, str], dict], list[tuple[str, str]]]:
    """One student's rewrite by `replay-beliefs --uitgesloten` (#342,
    #351): the LOs whose replays with and without the marked oefeningen
    differ (`marking_differs`), the new doc of each where `lowered_belief`
    changes something (`lowered_changes`), and the LOs left unsettled.

    The replays use the rules of [variant] (`--regels`), and with
    `--regels` the rules by build too, as `validate` reads the level
    (`_kept_level`): four replays, two without the flag. The mastery guard
    in them reads stamps (#327). The replays with the marked oefeningen,
    the app as it read them, read the stamps the app read
    (`marked_stamps`): the docs', and one an earlier run took away. The
    replays without them read the stamps the rewrite leaves on the docs,
    as `validate` reads them afterwards: first the docs' own, then, where
    the rewrite takes a stamp away or moves it, again on what it leaves,
    until that no longer changes (`LOWERING_ROUNDS` at most). So a stamp
    the marked oefeningen gave does not guard the replay without them,
    `validate` reads the rewritten α and β as its replay, and a second run
    has nothing to write.

    The guard reads each LO's own stamp only, so an LO whose stamp has not
    settled after the last round (the stamp the plan leaves differs from
    the one its replays without read) is unsettled: it gets no new doc,
    and the dry run names it. The others are planned as they settled."""
    by_build = variant != rules.CURRENT

    def replay(stamps: dict, skip_excluded: bool) -> tuple[dict, dict | None]:
        st = rules.replay(turns, goals, variant=variant, stamps=stamps, skip_excluded=skip_excluded)
        return st, (rules.replay(turns, goals, stamps=stamps, skip_excluded=skip_excluded) if by_build else None)

    on_docs = doc_stamps(stored)
    marked, marked_b = replay(on_docs, False)
    read = marked_stamps(turns, stored, [marked, marked_b])
    if read != on_docs:
        marked, marked_b = replay(read, False)
    stamps = on_docs
    unsettled: set[tuple[str, str]] = set()
    for _ in range(LOWERING_ROUNDS):
        without, without_b = replay(stamps, True)
        differ: list[tuple[str, str]] = []
        planned: dict[tuple[str, str], dict] = {}
        for key in sorted(stored):
            state = marked.get(key)
            pair = (marked_b.get(key), without_b.get(key)) if by_build else None
            if state is None or not marking_differs(state, without.get(key), pair):
                continue
            differ.append(key)
            new = lowered_belief(stored[key], state, without.get(key), pair)
            if lowered_changes(stored[key], new):
                planned[key] = new
        left = doc_stamps({**stored, **planned})
        unsettled = {key for key in set(left) | set(stamps) if left.get(key) != stamps.get(key)}
        if not unsettled:
            break
        stamps = left
    for key in unsettled:
        planned.pop(key, None)
    return differ, planned, sorted(unsettled)


# A bar within this of its target is left as it is.
BAR_TOLERANCE = 1e-9


def mastered_share(goal: dict, beliefs: dict[tuple[str, str], dict]) -> float:
    """The bar the app writes for [goal], a subgoal: the share of its core
    (non-optional) LOs that read as mastered (`app_ever_mastered`), as the
    conductor caches it (#161). 1.0 without core LOs, as in the app."""
    core = [lo["id"] for lo in goal.get("objectives", []) if not lo.get("optional")]
    if not core:
        return 1.0
    mastered = sum(1 for lo in core if (d := beliefs.get((goal["id"], lo))) is not None and app_ever_mastered(d))
    return mastered / len(core)


def lowered_bars(
    goals: dict, bars: dict[str, dict], beliefs: dict[tuple[str, str], dict], subgoals: set[str],
) -> list[tuple[dict, dict]]:
    """The `progress` docs to lower for one student after `--uitgesloten`
    took a stamp away on each of [subgoals] (#352), as (stored, new).
    [bars] are the student's `progress` docs by goalId, [beliefs] the
    `lo_beliefs` docs as they are after the write.

    The app writes the bar of a subgoal only while the student works in it,
    and on a subgoal already finished only higher (`_raiseSubgoalCache`,
    #280): a stamp taken away here never reaches it. So the bar of each of
    [subgoals] goes to `mastered_share`, and the bar of its root to the
    average of the root's subgoals (a missing one counts 0), as
    `_recomputeRoot` computes it. Only lower, never higher: a bar already
    below stays. `advancedAt` stays, so the student keeps working where
    they are and an LO without its stamp comes back as a recheck (#275);
    `updatedAt` and `lastSessionAt` stay too, since the student did
    nothing. A subgoal or root without a doc gets none."""
    planned: list[tuple[dict, dict]] = []
    level = {gid: float(doc.get("progress") or 0.0) for gid, doc in bars.items()}
    roots = set()
    for gid in sorted(subgoals):
        goal, doc = goals.get(gid), bars.get(gid)
        if goal is None or doc is None:
            continue
        share = mastered_share(goal, beliefs)
        if level[gid] <= share + BAR_TOLERANCE:
            continue
        planned.append((doc, {**doc, "progress": share}))
        level[gid] = share
        if goal.get("parentId"):
            roots.add(goal["parentId"])
    for rid in sorted(roots):
        doc = bars.get(rid)
        children = [g["id"] for g in goals.values() if g.get("parentId") == rid]
        if doc is None or not children:
            continue
        average = sum(level.get(c, 0.0) for c in children) / len(children)
        if level[rid] <= average + BAR_TOLERANCE:
            continue
        planned.append((doc, {**doc, "progress": average}))
    return planned


def _class_at_work(students: list[dict], klas: str) -> list[str]:
    """Why a write to `lo_beliefs` now would race the class: its lesson time
    by the timetable (#219, the 10-minute margin included), or a student
    active in the last minutes, as `apply` refuses. The lessons as stored,
    not `always_lesson` (#365): a class without lesson hours has no hour to
    wait out, and the second check still sees a student at work."""
    reasons = []
    if rules.during_lesson(rules.lessons_of(cosmos.classes(), klas), _now()):
        reasons.append(f"{klas} heeft nu les volgens het lesrooster")
    busy = _lesson_in_progress(students)
    if busy:
        reasons.append("de laatste minuten actief: " + ", ".join(busy))
    return reasons


def cmd_replay_beliefs(args) -> None:
    """Replays `lo_beliefs` from `turn_history` and restores α, β, the stamp
    and the highest level on the docs there (#242): for students whose
    client wrote docs without `firstMasteredAt` and `highestPositiveDifficulty`
    and whom the one-time rewrite of 2026-09-23 passed by. And it fills the
    direct-probe clock `lastProbedAt` on a doc without one (#275, the
    backfill of #187), and the own-question counts of formula 1.1 (#281).

    The replay is the one `validate` compares to (`_replay_student`), so
    `validate` with the same `--regels` shows no deviation on a doc this
    wrote, and α and β fit the doc's clock (#328), so neither does it after
    the app's next write. `--regels 1.1` replays every oefening with
    formula 1.1 (#281): the one-time rewrite the teacher can choose at the
    release, which takes LOs off the cap at once (#278). It only updates
    docs that exist: a replayed LO without a doc gets none (the app creates
    it on the next write), and a doc the replay does not reach stays as it
    is.

    The dry run also says what the app reads differently afterwards
    (`belief_effects`): LOs off the cap, LOs stuck and stamps thin — the
    last two come back as rechecks (#275), and filling the counts is what
    makes them so.

    `--uitgesloten` (#342) lowers instead what the oefeningen marked as not
    counting gave (`_plan_lowering`), and only that, and the bar in
    `progress` of each subgoal where it takes a stamp away (#352).

    A dry run unless `--apply`. With it: refuses in the lesson time of the
    class or while a student works (`--force` to go on), backs up every
    `lo_beliefs` and `grade_proposals` doc of the students it writes for to
    `BACKUP_DIR` (with `--uitgesloten` their `progress` docs too), then
    upserts each changed doc with `If-Match` on the etag it was planned
    from — a doc the app wrote in between is skipped and named. Run it
    again for those. The bars of a subgoal with such a doc, and of its root,
    wait for that run too: they were planned on the stamp coming away."""
    goals = cosmos.goals()
    in_class = cosmos.accounts(args.klas)
    if not in_class:
        sys.exit(f"geen leerlingen met className={args.klas!r}")
    students = in_class
    if args.leerling:
        picked = [_pick_student(in_class, name, args.klas) for name in args.leerling]
        students = [a for a in in_class if any(p["uid"] == a["uid"] for p in picked)]

    if args.uitgesloten:
        planned, bars = _plan_lowering(args, students, goals)
    else:
        planned, bars = _plan_restoring(args, students, goals), []
    if not args.apply:
        keep = f" (met{_rules_flag(args)})" if args.regels else ""
        print(f"\nDroge run: er is niets geschreven. Schrijven: dezelfde opdracht{keep} met --apply erbij, buiten de lesuren.")
        return
    if not planned and not bars:
        print("\nNiets te schrijven.")
        return
    busy = _class_at_work(students, args.klas)
    if busy and not args.force:
        sys.exit("De klas werkt; niets geschreven. Wacht, of --force:\n  " + "\n  ".join(busy))
    writers = {a["uid"] for a, _, _ in planned + bars}
    label = f"{_slug(args.klas)}_replay-beliefs" + ("-uitgesloten" if args.uitgesloten else "")
    path = _backup([a for a in students if a["uid"] in writers], None, BACKUP_DIR, label, progress=args.uitgesloten)
    print(f"\nback-up: {path}")

    written = conflicts = 0
    blocked: set[tuple[str, str]] = set()
    for a, stored, new in planned:
        try:
            cosmos.upsert("lo_beliefs", new, a["uid"], etag=stored.get("_etag"))
            written += 1
        except cosmos.Conflict:
            conflicts += 1
            blocked.add((a["uid"], stored["subgoalId"]))
            print(f"  {_full_name(a)}: {stored['subgoalId']}/{stored['loId']} veranderde intussen — niet geschreven")
    print(f"geschreven {written}, conflicten {conflicts}" + (" (draai het opnieuw voor die)" if conflicts else ""))
    if bars:
        _write_bars(bars, blocked, goals)
    print(f"Controleer met: evaluate.py validate --klas {args.klas}{_rules_flag(args)}")


def _write_bars(bars: list[tuple[dict, dict, dict]], blocked: set[tuple[str, str]], goals: dict) -> None:
    """Writes the lowered `progress` docs of `--uitgesloten` (#352) with
    `If-Match`. A subgoal with an `lo_beliefs` doc that was not written
    ([blocked], by uid and subgoalId) keeps its bar, and so does its root:
    the bar was planned on that stamp coming away, and the next run plans
    it again."""
    waiting = {(uid, goals.get(sg, {}).get("parentId")) for uid, sg in blocked} | blocked
    written = conflicts = skipped = 0
    for a, stored, new in bars:
        if (a["uid"], stored.get("goalId")) in waiting:
            skipped += 1
            continue
        try:
            cosmos.upsert("progress", new, a["uid"], etag=stored.get("_etag"))
            written += 1
        except cosmos.Conflict:
            conflicts += 1
            print(f"  {_full_name(a)}: balk van {stored.get('goalId')} veranderde intussen — niet geschreven")
    print(
        f"balken geschreven {written}, conflicten {conflicts}"
        + (f", wachten op een volgende run {skipped}" if skipped else "")
    )


def _plan_restoring(args, students: list[dict], goals: dict) -> list[tuple[dict, dict, dict]]:
    """The rewrite `replay-beliefs` plans without `--uitgesloten`, printed
    as its dry run: per student the docs `replayed_belief` changes, with
    `belief_changes` and `belief_effects`. Returns (student, stored doc,
    new doc) for each."""
    print(
        f"{'leerling':26}{'docs':>6}{'herspeeld':>11}{'te schrijven':>14}{'stempel erbij':>15}"
        f"{'stempel vroeger':>17}{'niveau hoger':>14}{'α/β anders':>12}{'klok erbij':>12}{'tellingen':>11}"
        f"{'van plafond':>13}{'vastgelopen':>13}{'dun':>5}{'laatste build':>16}"
    )
    variant, now = _variant(args), _now()
    planned: list[tuple[dict, dict, dict]] = []  # (student, stored doc, new doc)
    totals = dict.fromkeys(
        ("stamp gained", "stamp earlier", "stamp kept", "level raised", "alpha/beta", "clock filled", "counts",
         "off the cap", "stuck", "thin"), 0,
    )
    old_build = []
    for a in students:
        turns, stored, st = _replay_student(a["uid"], goals, variant)
        oefening_times = sorted(rules.parse_at(t["turnAt"]) for t in turns if not rules.is_audit(t))
        replayed = mine = 0
        counts = dict.fromkeys(totals, 0)
        for key in sorted(stored):
            state = st.get(key)
            if state is None:
                continue
            replayed += 1
            new = replayed_belief(stored[key], state, oefening_times)
            changes = belief_changes(stored[key], new)
            if not changes:
                continue
            mine += 1
            planned.append((a, stored[key], new))
            for c in changes | belief_effects(stored[key], new, now):
                counts[c] += 1
                totals[c] += 1
        build = _last_build(turns)
        if build == "oud":
            old_build.append(_full_name(a))
        print(
            f"{_full_name(a):26}{len(stored):>6}{replayed:>11}{mine:>14}{counts['stamp gained']:>15}"
            f"{counts['stamp earlier']:>17}{counts['level raised']:>14}{counts['alpha/beta']:>12}"
            f"{counts['clock filled']:>12}{counts['counts']:>11}{counts['off the cap']:>13}"
            f"{counts['stuck']:>13}{counts['thin']:>5}{build:>16}"
        )
    writers = {a["uid"] for a, _, _ in planned}
    print(
        f"\nte schrijven: {len(planned)} documenten bij {len(writers)} leerling(en) — stempel erbij"
        f" {totals['stamp gained']}, stempel vroeger {totals['stamp earlier']}, hoogste niveau hoger"
        f" {totals['level raised']}, α/β anders {totals['alpha/beta']}, klok erbij {totals['clock filled']},"
        f" tellingen {totals['counts']}."
    )
    if args.regels and totals["stamp gained"]:
        print(
            f"stempel erbij met --regels {args.regels}: de regels van {args.regels} op de oude antwoorden. De app leest"
            " die leerdoelen daarna als aangetoond; het concept herspeelt elke oefening met de regels van haar build"
            f" en telt een stempel die alleen {args.regels} geeft niet."
        )
    if totals["stamp kept"]:
        print(
            f"stempel vastgelegd {totals['stamp kept']}: een oud document zonder firstMasteredAt dat de app als"
            " aangetoond leest, krijgt de stempel die de app er bij haar volgende schrijving op zet (lastUpdatedAt);"
            " met de tellingen of de nieuwe alpha en beta zou ze hem niet meer zo lezen."
        )
    stuck_mean = f"{rules.STUCK_MEAN}".replace(".", ",")
    print(
        f"Daarna in de app: van het plafond {totals['off the cap']} (α + β was {SATURATED_EVIDENCE:.0f} of meer,"
        f" nu minder: weer te oefenen, #278), vastgelopen {totals['stuck']} (geen stempel,"
        f" {rules.STUCK_OWN_QUESTIONS_MIN} of meer eigen vragen en μ onder {stuck_mean}: komt terug als"
        f" controlevraag, eerst een niveau lager, #275), dun {totals['thin']} (een stempel op minder dan"
        f" {rules.STAMP_OWN_RIGHT_MIN} juiste eigen vragen: één controlevraag een week na de laatste rechtstreekse"
        " vraag, de stempel blijft, #275)."
    )
    print(
        "Een stempel op een document zonder de tellingen van 1.1 is in de app nooit dun. Door de tellingen aan te"
        " vullen beslist deze herschrijving welke stempels van vóór 1.1 dun zijn; zonder herschrijving krijgt geen"
        " enkele een controlevraag. Een leerdoel zonder ownQuestions leest 0 eigen vragen en loopt pas na zes"
        " nieuwe vast."
    )
    print(
        f"Herspeeld met {rules.RULES_VERSION}, zoals validate{_rules_flag(args)}: een oefening weegt alleen als"
        " 'onder toezicht' als de app ze zo bewaarde. Alleen alpha en beta (op de klok van het document,"
        " lastUpdatedAt, of met die van de herspeling als die later is), firstMasteredAt (de vroegste, nooit"
        " leeg), highestPositiveDifficulty (het hoogste), lastProbedAt (alleen waar het ontbreekt) en de"
        " tellingen ownQuestions, ownQuestionsRight en ownQuestionsRightNonMcq (de grootste van opgeslagen en"
        " herspeeld) veranderen; een leerdoel zonder document krijgt er geen."
    )
    print(_rules_note(args))
    _warn_old_build(old_build)
    return planned


def _warn_old_build(names: list[str]) -> None:
    if names:
        print(
            "let op: de laatste oefening kwam van een build zonder clientVersion, die nog met de oude regels"
            " schrijft: " + ", ".join(names)
        )


def _plan_lowering(
    args, students: list[dict], goals: dict,
) -> tuple[list[tuple[dict, dict, dict]], list[tuple[dict, dict, dict]]]:
    """The rewrite of `replay-beliefs --uitgesloten` (#342), printed as its
    dry run. Per student the replays of `lowering_plan`: with the oefeningen
    marked as not counting, as the app read them, and without
    (`rules.is_excluded`), with the rules of `--regels` and with them by
    build too (#351). Only a doc whose LO they replay differently
    (`marking_differs`) is rewritten, by `lowered_belief`; every other doc
    stays untouched, so no stamp the replay does not find for another
    reason is touched. Where it takes a stamp away, the bar of that subgoal
    and its root in `progress` comes down with it (`lowered_bars`, #352).
    Returns (student, stored doc, new doc) for each `lo_beliefs` doc to
    write, and the same for each `progress` doc."""
    print(
        f"{'leerling':26}{'docs':>6}{'gemarkeerd':>12}{'anders':>8}{'te schrijven':>14}{'stempel weg':>13}"
        f"{'stempel later':>15}{'niveau lager':>14}{'α/β anders':>12}{'kalibratie':>12}{'tellingen lager':>17}"
        f"{'laatste build':>16}"
    )
    variant = _variant(args)
    planned: list[tuple[dict, dict, dict]] = []
    bars_planned: list[tuple[dict, dict, dict]] = []
    totals = dict.fromkeys(
        ("stamp removed", "stamp later", "stamp kept", "stamp gained", "level lowered", "alpha/beta", "calibration",
         "counts lowered"), 0,
    )
    old_build: list[str] = []
    unsettled: list[str] = []
    for a in students:
        turns, stored = cosmos.turns(a["uid"]), cosmos.beliefs(a["uid"])
        n_marked = sum(1 for t in turns if rules.is_excluded(t) and not rules.is_audit(t))
        differ, lowered, open_stamps = lowering_plan(turns, goals, stored, variant)
        if open_stamps:
            unsettled.append(f"{_full_name(a)}: " + ", ".join(lo for _, lo in open_stamps))
        mine = len(lowered)
        counts = dict.fromkeys(totals, 0)
        after = dict(stored)
        stamp_gone: set[str] = set()
        for key, new in lowered.items():
            changes = lowered_changes(stored[key], new)
            planned.append((a, stored[key], new))
            after[key] = new
            if "stamp removed" in changes:
                stamp_gone.add(key[0])
            for c in changes:
                counts[c] += 1
                totals[c] += 1
        if stamp_gone:
            bars = lowered_bars(goals, cosmos.progress(a["uid"]), after, stamp_gone)
            bars_planned += [(a, old, new) for old, new in bars]
        build = _last_build(turns)
        if build == "oud":
            old_build.append(_full_name(a))
        print(
            f"{_full_name(a):26}{len(stored):>6}{n_marked:>12}{len(differ):>8}{mine:>14}{counts['stamp removed']:>13}"
            f"{counts['stamp later']:>15}{counts['level lowered']:>14}{counts['alpha/beta']:>12}"
            f"{counts['calibration']:>12}{counts['counts lowered']:>17}{build:>16}"
        )
    writers = {a["uid"] for a, _, _ in planned}
    print(
        f"\nte schrijven: {len(planned)} documenten bij {len(writers)} leerling(en) — stempel weg"
        f" {totals['stamp removed']}, stempel later {totals['stamp later']}, hoogste niveau lager"
        f" {totals['level lowered']}, α/β anders {totals['alpha/beta']}, positief op kalibratie"
        f" {totals['calibration']}, tellingen lager {totals['counts lowered']}."
    )
    bar_subgoals = sum(1 for _, old, _ in bars_planned if goals.get(old.get("goalId"), {}).get("parentId"))
    print(
        f"balk lager (progress, #352): {bar_subgoals} subdoel(en) en {len(bars_planned) - bar_subgoals}"
        f" hoofddoel(en) bij {len({a['uid'] for a, _, _ in bars_planned})} leerling(en). Een subdoel waarin een"
        " stempel weggaat, zakt naar het aandeel aangetoonde kerndoelen, zijn hoofddoel naar het gemiddelde van"
        " zijn subdoelen; alleen lager. advancedAt blijft: de leerling werkt verder waar hij zit."
    )
    if totals["stamp kept"]:
        print(
            f"stempel vastgelegd {totals['stamp kept']}: een oud document zonder firstMasteredAt dat de app als"
            " aangetoond leest, met een stempel van vóór de gemarkeerde oefeningen: die blijft, nu als veld."
        )
    if totals["stamp gained"]:
        print(
            f"stempel erbij {totals['stamp gained']}: zonder een gemarkeerd fout antwoord leest de app een oud"
            " document zonder firstMasteredAt als aangetoond."
        )
    two = (
        f"met de regels van {args.regels} en met die per build, zoals de app rekende (#351)" if args.regels
        else "met de regels per build"
    )
    print(
        f"Herspeeld met en zonder de oefeningen die niet meetellen (markeer), {two}. Alleen een leerdoel waarop"
        " met en zonder verschillen (anders" + (", bij een van de twee regelsets" if args.regels else "") + "),"
        " wordt herschreven: alpha en beta van de herspeling zonder (op de klok van het document); firstMasteredAt"
        " weg of later als de stempel niet vroeger valt dan de eerste gemarkeerde oefening op dat leerdoel en geen"
        " herspeling zonder een stempel geeft op of vóór die van het document (later: de vroegste die ze geven);"
        " lastPositiveAtCalibratedAt evenzo; highestPositiveDifficulty omlaag naar het niveau dat validate zonder"
        " die oefeningen houdt (het hoogste van de herspelingen zonder), als het document hoger staat en de"
        " herspeling met hen dat niveau haalt, nooit omhoog; de tellingen tot die van de herspeling zonder, waar"
        " die oefeningen eraan bijdroegen: wat ze bijdroegen, nooit onder 0. Een leerdoel zonder verschil blijft"
        " onaangeroerd."
    )
    print(
        "De bewaking van beheerst (#327) leest in de herspeling met de gemarkeerde oefeningen de stempels zoals de"
        " app ze las, ook een die een vorige run weghaalde; in die zonder de stempels zoals deze herschrijving ze"
        " laat, zoals validate ze daarna leest. Een tweede run heeft niets te schrijven."
    )
    print(
        "Daarna in de app: een leerdoel zonder stempel staat in de balk van de sessie weer open (#325) en komt"
        " terug als controlevraag, ook bij een eerder hoofddoel (#275). Badges en XP blijven; een gepubliceerd"
        " rapport verandert niet vanzelf."
    )
    print(_rules_note(args))
    _warn_old_build(old_build)
    if unsettled:
        print(
            f"let op: na {LOWERING_ROUNDS} herspeling(en) zonder de gemarkeerde oefeningen kwam de stempel van deze"
            " leerdoelen niet tot rust (lowering_plan, #351). Ze worden niet herschreven en blijven zoals ze zijn;"
            " meld het: " + "; ".join(unsettled)
        )
    return planned, bars_planned


# ---- markeer (#342) ----------------------------------------------------------

REPO_ROOT = Path(__file__).resolve().parents[2]
MARKEER_FORMAT = (
    '{"reason": "chatbot", "decidedAt": "2026-11-25", "students": {"<uid>": ['
    '{"id": "<turn_history-id>", "signs": ["vet", "snel"]}, "<turn_history-id>"]}}'
)


def _markeer_file(path_arg: str) -> dict:
    """The `markeer` file: per student (uid) the oefeningen (their
    `turn_history` ids), each an id or `{"id", "signs", "reason"}`, and the
    `reason` and `decidedAt` for all of them. Student data, so outside the
    repo: a file inside it is refused."""
    path = Path(path_arg).expanduser().resolve()
    if path == REPO_ROOT or REPO_ROOT in path.parents:
        sys.exit(f"{path} staat in de repo; leerlingdata horen erbuiten (bv. {DEFAULT_OUT})")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        sys.exit(f"kan {path} niet lezen: {e}")
    if not isinstance(data, dict) or not isinstance(data.get("students"), dict):
        sys.exit(f"{path}: verwacht een object met 'students' per uid, bv.\n  {MARKEER_FORMAT}")
    return data


def _markings(data: dict, wis: bool, today: str) -> dict[str, dict[str, dict | None]]:
    """Per uid, per oefening id, the `excluded` value to write; None with
    `--wis`. Stops on an entry that is no oefening id, or, without
    `--wis`, on an oefening without a reason or a `decidedAt` that is no
    date."""
    default_reason, decided = data.get("reason"), data.get("decidedAt") or today
    if not wis:
        try:
            dt.date.fromisoformat(decided)
        except (TypeError, ValueError):
            sys.exit(f"decidedAt {decided!r} is geen datum (JJJJ-MM-DD)")
    out: dict[str, dict[str, dict | None]] = {}
    for uid, entries in data["students"].items():
        if not isinstance(entries, list):
            sys.exit(f"students[{uid!r}]: verwacht een lijst van oefeningen")
        per: dict[str, dict | None] = {}
        for entry in entries:
            entry = {"id": entry} if isinstance(entry, str) else entry
            if not isinstance(entry, dict) or not isinstance(entry.get("id"), str) or not entry["id"]:
                sys.exit(f"students[{uid!r}]: {entry!r} is geen oefening (een id, of een object met 'id')")
            if wis:
                per[entry["id"]] = None
                continue
            reason = entry.get("reason") or default_reason
            if not isinstance(reason, str) or not reason:
                sys.exit(f"students[{uid!r}]: oefening {entry['id']} heeft geen reden ('reason')")
            signs = entry.get("signs") or []
            if not isinstance(signs, list) or not all(isinstance(x, str) for x in signs):
                sys.exit(f"students[{uid!r}]: oefening {entry['id']}: 'signs' is een lijst van woorden")
            per[entry["id"]] = {"reason": reason, "signs": list(signs), "decidedAt": decided}
        out[uid] = per
    return out


def _backup_docs(container: str, docs: list[dict], label: str) -> Path:
    """The docs as they are, before a write, to `BACKUP_DIR`."""
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    stamp = _stamp()
    path = BACKUP_DIR / f"backup_{label}_{stamp}.json"
    path.write_text(json.dumps({"takenAt": stamp, container: docs}, ensure_ascii=False), encoding="utf-8")
    return path


def cmd_markeer(args) -> None:
    """Marks oefeningen in `turn_history` as not counting (#342): the field
    `excluded` on each, `{"reason", "signs", "decidedAt"}`, which every
    replay skips (`rules.is_excluded`, `eval12`). `--wis` takes it away.

    A dry run unless `--apply`. With it: backs up the docs it writes
    (`BACKUP_DIR`), then upserts each with `If-Match` on the etag it read; a
    doc that changed in between is named and left. No lesson guard: the app
    only creates `turn_history` docs, and rewrites one only when the teacher
    acknowledges its signals (`TurnHistoryService.acknowledgeAllFor`), which
    reads the whole doc and keeps the field. That write has no `If-Match`:
    should the teacher acknowledge while this writes, run the dry run again.

    The app's `lo_beliefs` keep what the marked oefeningen gave until
    `replay-beliefs --uitgesloten` lowers it."""
    data = _markeer_file(args.bestand)
    today = rules.belgian_time(_now()).date().isoformat()
    plan = _markings(data, args.wis, today)
    accounts = {a["uid"]: a for a in cosmos.all_accounts()}
    unknown = [uid for uid in plan if uid not in accounts]
    if unknown:
        sys.exit("onbekende leerling(en) (uid): " + ", ".join(unknown))

    verb = "te wissen" if args.wis else "te markeren"
    print(f"{'leerling':26}{'in bestand':>12}{'gevonden':>10}{verb:>13}{'al zo':>7}{'niet gevonden':>15}{'geen oefening':>15}")
    planned: list[tuple[dict, dict, dict]] = []  # (student, stored doc, new doc)
    missing: list[str] = []
    for uid, wanted in plan.items():
        a = accounts[uid]
        by_id = {t["id"]: t for t in cosmos.turns(uid)}
        found = same = audit = 0
        lost = []
        for tid, mark in wanted.items():
            doc = by_id.get(tid)
            if doc is None:
                lost.append(tid)
                continue
            found += 1
            if rules.is_audit(doc):
                audit += 1  # no oefening: nothing to count, nothing to mark
                continue
            new = {k: v for k, v in doc.items() if k != "excluded"}
            if mark is not None:
                new["excluded"] = mark
            if new == doc:
                same += 1
                continue
            planned.append((a, doc, new))
        todo = found - same - audit
        missing += [f"{_full_name(a)}: {tid}" for tid in lost]
        print(f"{_full_name(a):26}{len(wanted):>12}{found:>10}{todo:>13}{same:>7}{len(lost):>15}{audit:>15}")
    writers = {a["uid"] for a, _, _ in planned}
    print(f"\n{verb}: {len(planned)} oefeningen bij {len(writers)} leerling(en).")
    if missing:
        print("niet gevonden in turn_history (niets geschreven):\n  " + "\n  ".join(missing))
    if not args.apply:
        print("\nDroge run: er is niets geschreven. Schrijven: dezelfde opdracht met --apply erbij.")
        return
    if not planned:
        print("\nNiets te schrijven.")
        return
    path = _backup_docs("turn_history", [doc for _, doc, _ in planned], "markeer-wis" if args.wis else "markeer")
    print(f"\nback-up: {path}")
    written = conflicts = 0
    for a, doc, new in planned:
        try:
            cosmos.upsert("turn_history", new, a["uid"], etag=doc.get("_etag"))
            written += 1
        except cosmos.Conflict:
            conflicts += 1
            print(f"  {_full_name(a)}: {doc['id']} veranderde intussen — niet geschreven")
    print(f"geschreven {written}, conflicten {conflicts}" + (" (draai het opnieuw voor die)" if conflicts else ""))
    classes = sorted({accounts[uid].get("className") or "?" for uid in writers})
    for klas in classes:
        print(f"Daarna, droog: evaluate.py replay-beliefs --klas {klas} --uitgesloten")


# ---- what-if -----------------------------------------------------------------


def _full_name(a: dict) -> str:
    return f"{a.get('firstName', '')} {a.get('lastName', '')}".strip()


def _pick_student(students: list[dict], arg: str, klas: str) -> dict:
    q = arg.strip().lower()
    hits = [a for a in students if a["uid"] == arg or _full_name(a).lower() == q]
    if not hits:
        hits = [a for a in students if q in _full_name(a).lower()]
    if len(hits) != 1:
        sys.exit(f"--leerling {arg!r} matcht {len(hits)} leerlingen in {klas}" + ("".join(f"\n  {_full_name(a)}" for a in hits)))
    return hits[0]


def _pick_los(los: list[rules.MilestoneLo], arg: str) -> list[rules.MilestoneLo]:
    picked = []
    for name in (x.strip() for x in arg.split(",")):
        if not name:
            continue
        hits = [lo for lo in los if name in (lo.lo_id, f"{lo.subgoal_id}/{lo.lo_id}")]
        if len(hits) != 1:
            sys.exit(
                f"--tel {name!r} matcht {len(hits)} leerdoelen van de mijlpaal (geef subdoel/leerdoel bij twee); de leerdoelen:\n  "
                + "\n  ".join(f"{lo.subgoal_id}/{lo.lo_id}" for lo in los)
            )
        if hits[0] not in picked:
            picked.append(hits[0])
    if not picked:
        sys.exit("--tel: geen leerdoelen")
    return picked


def cmd_what_if(args) -> None:
    """What the number becomes when the teacher counts LOs as demonstrated
    (#189): `rules.score_counting` on the replay `draft` grades on, so the
    number keeps coming from `rules.py` and nobody forces a state by hand.
    Reads only."""
    milestone = _pick_milestone(args.mijlpaal)
    goals = cosmos.goals()
    los = rules.milestone_los(milestone, goals)
    exp = milestone["expectedDifficulty"]
    a = _pick_student(cosmos.accounts(args.klas), args.leerling, args.klas)
    counted = _pick_los(los, args.tel)
    supervised = rules.supervision_of(cosmos.classes(), args.klas)
    st = rules.replay([t for t in cosmos.turns(a["uid"]) if not rules.is_audit(t)], goals, supervised=supervised)
    now = rules.score(los, st, exp)
    then = rules.score_counting(los, st, exp, [lo.key for lo in counted])

    print(f"{_full_name(a)} · {milestone['title']} · verwacht niveau {exp} · regels {rules.RULES_VERSION}")
    print()
    print(f"{'':11}{'kern':>6}{'uitbr':>7}{'moeilijk':>10}{'M':>7}{'punt':>6}")
    for label, sc in (("nu", now), ("meegeteld", then)):
        print(
            f"{label:11}{f'{sc.core_counted}/{sc.core_total}':>6}{f'{sc.extension_mastered}/{sc.extension_total}':>7}"
            f"{f'{sc.hard_count}/{sc.mastered_total}':>10}{sc.m:>7.1f}{sc.proposal:>6}"
        )
    print()
    print(f"Meegeteld als aangetoond, met hoogste niveau minstens {exp}:")
    for lo in counted:
        s = st.get(lo.key)
        state = "nooit bevraagd" if s is None else f"μ {s.mean:.2f} · herkomst: {_herkomst(dx.evidence(s))} · hoogste niveau: {_highest(s.ratchet)}"
        change = []
        if not (s and s.demonstrated):
            change.append("aangetoond")
        if rules.DIFF_ORDER[s.ratchet if s else None] < rules.DIFF_ORDER[exp]:
            change.append(f"hoogste niveau {exp}")
        print(f"- {_lo_label(lo)} — {state} — " + ("telt al mee" if not change else "geteld als " + " en ".join(change)))


# ---- trace (#228) ------------------------------------------------------------

QUALITY_NL = {"correct": "juist", "partial": "deels juist", "wrong": "fout"}
SIGNAL_NL = {"positive": "positief", "negative": "negatief", "neutral": "neutraal"}
STRENGTH_NL = {"strong": "sterk", "moderate": "matig", "weak": "zwak"}
STATUS_NL = {
    "telt": "telt",
    "aanvaard": "aanvaard",
    "weggegooid": "weggegooid",
    "sleutel": "niet gebruikt (de sleutel besliste)",
    "terugval": "terugval (alle signalen weggegooid)",
}
WEEKDAY_NL = ("maandag", "dinsdag", "woensdag", "donderdag", "vrijdag", "zaterdag", "zondag")


def _parse_day(text: str) -> dt.date:
    try:
        return dt.date.fromisoformat(text)
    except ValueError:
        sys.exit(f"--dag {text!r} is geen datum (JJJJ-MM-DD)")


def _block(label: str, text: str) -> list[str]:
    """[text] after [label], its continuation lines indented to match."""
    lines = (text or "").splitlines() or [""]
    return [f"  {label:<9} {lines[0]}"] + [f"  {'':<9} {line}" for line in lines[1:]]


def _code(text: str) -> list[str]:
    return [f"  {'':<9} | {line}" for line in (text or "").splitlines()]


def _files(label: str, raw) -> list[str]:
    """The data files of a code question (`question.files`, #357) or the
    files its runs left behind (`answer.writtenFiles`) on a `turn_content`
    doc (#359): per file [label] and its name, then its text as code. None
    on a doc without them — most, and every one from before #359."""
    out = []
    for f in raw if isinstance(raw, list) else []:
        if not isinstance(f, dict) or not isinstance(f.get("name"), str):
            continue
        content = f.get("content") if isinstance(f.get("content"), str) else ""
        out.append(f"  {'':<9} {label} {f['name']}:" + ("" if content else " (leeg)"))
        out += _code(content)
    return out


def _signal_line(s: dict) -> str:
    signal = SIGNAL_NL.get(s.get("signal"), s.get("signal"))
    strength = STRENGTH_NL.get(s.get("strength"), s.get("strength"))
    what = f"{s.get('subgoalId')}/{s.get('loId')} {signal}, {strength}"
    reason = s.get("reason")
    status = STATUS_NL.get(s["status"], s["status"])
    return f"{status:<11} {what}" + (f" — {dx.DROP_NL.get(reason, reason)}" if reason else "")


def _times_chars(times: int, chars: int) -> str:
    """`2 keer, 340 tekens` (#334)."""
    return f"{times} keer, {chars} {'teken' if chars == 1 else 'tekens'}"


def _blocked_pastes_line(b: dict) -> str | None:
    """The concept's line on the pastes from outside the app that were
    blocked (#334), or None when no record says: the oefeningen with one,
    out of those whose record says, and those without the fields — an older
    build, or the block switched off — apart, never as none."""
    if not b["known"]:
        return None
    known = f"{b['known']} {'oefening' if b['known'] == 1 else 'oefeningen'} met gegevens"
    if b["with"]:
        line = f"bij {b['with']} van de {known} ({_times_chars(b['attempts'], b['chars'])})"
    else:
        line = f"bij geen van de {known}"
    unknown = b["oefeningen"] - b["known"]
    if unknown:
        line += (
            f"; {unknown} {'oefening' if unknown == 1 else 'oefeningen'} zonder gegevens"
            " (een oudere build, of het blokkeren stond uit)"
        )
    return f"**Plakken van buiten de app geblokkeerd:** {line}."


def _excluded_line(mark) -> str:
    """The trace's line on a marking (#342): `chatbot (vet, snel), beslist
    2026-11-25 — de signalen hieronder tellen niet mee`."""
    mark = mark if isinstance(mark, dict) else {}
    reason = mark.get("reason") if isinstance(mark.get("reason"), str) else "?"
    signs = [x for x in mark.get("signs") or [] if isinstance(x, str)]
    line = reason + (f" ({', '.join(signs)})" if signs else "")
    if isinstance(mark.get("decidedAt"), str):
        line += f", beslist {mark['decidedAt']}"
    return line + " — gemarkeerd: de signalen hieronder tellen niet mee"


def _render_trace_row(r: dict) -> list[str]:
    kind = " · ".join(
        x
        for x in (
            r["type"],
            dx.DIFF_NL.get(r["difficulty"], r["difficulty"]) if r["difficulty"] else None,
            QUALITY_NL.get(r["quality"], r["quality"]) if r["quality"] else None,
            "vervolgvraag" if r["follow_up"] else None,
            "opwarmer" if r["warm_up"] else None,
            "hercontrole" if r["recheck"] else None,
            "zelf gekozen" if r["self_chosen"] else None,
            "beoordeeld met de sleutel" if r["graded_by_key"] else None,
        )
        if x
    )
    if r["statement"]:
        lo = f"{r['statement']} `{r['lo']}`"
    else:
        lo = f"`{r['lo']}`" if r["lo"] else "?"
    out = [f"{r['at']:%H:%M}  {r['subgoal_title']} · {lo} · {kind}"]
    if r.get("excluded") is not None:
        out.append(f"  {'telt niet':<9} {_excluded_line(r['excluded'])}")
    if not r["has_turn"]:
        out.append("  (geen turn_history-record: gewist bij een reset?)")
    if not r["has_content"]:
        out.append("  (geen inhoud bewaard: van vóór #228, of de schrijving mislukte)")
    else:
        q = r["question"] or {}
        if q:
            out += _block("vraag", q.get("text", ""))
            out += _code(q.get("code"))
            out += _files("bestand", q.get("files"))
            if q.get("options"):
                key = f" — sleutel: {q['correctOption']}" if q.get("correctOption") else ""
                out.append(f"  {'':<9} opties: {' · '.join(q['options'])}{key}")
        else:
            out.append("  vraag     (onbekend: de app herstartte tussen vraag en antwoord)")
        a = r["answer"] or {}
        if "code" in a:
            out.append("  antwoord  code:")
            out += _code(a["code"])
            out += _files("weggeschreven", a.get("writtenFiles"))
        elif "picked" in a:
            out.append(f"  antwoord  gekozen: {a['picked']}")
        elif "text" in a:
            out += _block("antwoord", a["text"])
        else:
            out.append("  antwoord  (onbekend)")
        out += _block("feedback", r["feedback"] or "")
    sigs = r["signals"]
    if sigs:
        out.append(f"  signalen  {_signal_line(sigs[0])}")
        out += [f"  {'':<9} {_signal_line(s)}" for s in sigs[1:]]
    else:
        out.append("  signalen  geen")
    blocked = r.get("blocked_pastes")
    if blocked and blocked[0] > 0:
        out.append(f"  plakken   geblokkeerd: {_times_chars(*blocked)}")
    if r["has_content"]:
        ctx = r["context"]
        out.append(
            f"  context   hoofddoel {ctx.get('activeRootId')}, subdoel {ctx.get('activeSubgoalId')}"
            f" · begon met: {r['session_start']} · hints: {r['hints'] or 0}"
        )
        pref = [f"{k} {ctx[k]}" for k in ("preferredRootId", "preferredChildId") if ctx.get(k)]
        if pref:
            out.append(f"  {'':<9} voorkeur: {', '.join(pref)}")
    return out


def cmd_trace(args) -> None:
    """What happened on one student's oefeningen on one day (#228): the turn
    records and the content next to them, by `diagnostics.trace`. Reads only;
    prints to the terminal, writes no file."""
    day = _parse_day(args.dag)
    students = cosmos.accounts(args.klas) if args.klas else cosmos.all_accounts()
    a = _pick_student(students, args.leerling, args.klas or "de database")
    goals = cosmos.goals()

    def on_day(at: str) -> bool:
        return rules.belgian_time(rules.parse_at(at)).date() == day

    # The Belgian day lies inside the UTC days around it; `turnAt` is stored
    # as an ISO string, so the bounds compare as text.
    since = (day - dt.timedelta(days=1)).isoformat()
    until = (day + dt.timedelta(days=2)).isoformat()
    turns = [t for t in cosmos.turns(a["uid"]) if on_day(t["turnAt"])]
    contents = {
        cid: c for cid, c in cosmos.turn_contents(a["uid"], since, until).items() if on_day(c["turnAt"])
    }
    if args.subdoel:
        turns = [t for t in turns if t.get("subgoalId") == args.subdoel]
        contents = {cid: c for cid, c in contents.items() if c.get("subgoalId") == args.subdoel}
    rows = dx.trace(turns, contents, goals)

    title = f"{_full_name(a)} · {WEEKDAY_NL[day.weekday()]} {day.isoformat()}"
    if args.subdoel:
        title += f" · subdoel {(goals.get(args.subdoel) or {}).get('title') or args.subdoel} `{args.subdoel}`"
    print(f"{title} · {len(rows)} {'oefening' if len(rows) == 1 else 'oefeningen'}")
    without = sum(1 for r in rows if not r["has_content"])
    if without:
        print(f"zonder bewaarde inhoud: {without}")
    for r in rows:
        print()
        print("\n".join(_render_trace_row(r)))


# ---- main --------------------------------------------------------------------


def main() -> None:
    # Windows-consoles staan vaak op cp1252; namen met ë en tekens als μ
    # mogen de run niet breken.
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    d = sub.add_parser("draft"); d.add_argument("--klas", required=True); d.add_argument("--mijlpaal"); d.add_argument("--out")
    regels = {
        "choices": sorted(RULE_CHOICES),
        "help": "herspeel elke oefening met deze regels, ook die van een oudere build (zonder: per build)",
    }
    v = sub.add_parser("validate"); v.add_argument("--klas", required=True); v.add_argument("--regels", **regels)
    b = sub.add_parser("backup"); b.add_argument("--klas", required=True); b.add_argument("--out")
    a = sub.add_parser("apply"); a.add_argument("draft"); a.add_argument("--force", action="store_true")
    w = sub.add_parser("what-if"); w.add_argument("--klas", required=True); w.add_argument("--leerling", required=True)
    w.add_argument("--tel", required=True, help="leerdoelen, komma-gescheiden: lo_id of subdoel/lo_id"); w.add_argument("--mijlpaal")
    t = sub.add_parser("trace"); t.add_argument("--leerling", required=True); t.add_argument("--dag", required=True, help="JJJJ-MM-DD, Belgische tijd")
    t.add_argument("--subdoel"); t.add_argument("--klas", help="zoek de leerling alleen in deze klas")
    r = sub.add_parser("replay-beliefs"); r.add_argument("--klas", required=True)
    r.add_argument("--leerling", action="append", help="alleen deze leerling (naam, deel ervan of uid); herhaalbaar")
    r.add_argument("--regels", **regels)
    r.add_argument(
        "--uitgesloten", action="store_true",
        help="verlaag wat de oefeningen die niet meetellen (markeer) gaven, alleen op leerdoelen waar dat verschil maakt",
    )
    r.add_argument("--apply", action="store_true", help="na een back-up echt schrijven, buiten de lesuren")
    r.add_argument("--force", action="store_true", help="ook schrijven als de klas les heeft of werkt")
    m = sub.add_parser("markeer"); m.add_argument("bestand", help="JSON buiten de repo: per uid de ids van de oefeningen")
    m.add_argument("--wis", action="store_true", help="haal de markering weg in plaats van ze te zetten")
    m.add_argument("--apply", action="store_true", help="na een back-up echt schrijven")
    args = ap.parse_args()
    commands = {
        "draft": cmd_draft, "validate": cmd_validate, "backup": cmd_backup, "apply": cmd_apply,
        "what-if": cmd_what_if, "trace": cmd_trace, "replay-beliefs": cmd_replay_beliefs, "markeer": cmd_markeer,
    }
    commands[args.cmd](args)


if __name__ == "__main__":
    main()
