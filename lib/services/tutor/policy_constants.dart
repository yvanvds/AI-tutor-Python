// All numeric / threshold constants the conductor reads.
//
// Adjusting calibration is meant to live here so behaviour can be tuned
// without code archaeology. Front-matter note in
// `docs/CONDUCTOR_POLICY.md`: every constant in sections 3–5 lives in one
// named module — this is it. Where the code value differs from the doc
// value, the code value wins; flag the discrepancy in the PR description.

import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';

class PolicyConstants {
  PolicyConstants._();

  // ---- Belief update (CONDUCTOR_POLICY §3) -------------------------------

  /// Beta prior; an unprobed LO starts at (1, 1).
  static const double prior = 1.0;

  /// Forgetting per answer (λ, #278, formula 1.1): before new evidence lands
  /// on an LO, what it holds above the prior shrinks by this factor —
  /// `α ← 1 + (α − 1)·λ`, `β ← 1 + (β − 1)·λ` — then the evidence is added
  /// (`belief_math.applyEvidence`). On every signal that changes `(α, β)`:
  /// the question's own, a follow-up, a side signal, a transfer credit; a
  /// neutral shrinks nothing. Symmetric, so the first answers weigh less the
  /// more answers follow, right and wrong alike: a student who learns —
  /// five wrong, then four right — reads as having it now, not as 45%.
  ///
  /// The evidence stays bounded at `2 + w / (1 − λ)` for a steady weight
  /// `w`: at most 13.7 (strong, hard, in the lesson), so the cap below is
  /// hardly reached any more. A weight under `(masteryEvidenceMin − 2)·(1 −
  /// λ)` = 1.125 cannot carry an LO to the evidence bar on its own — a weak
  /// signal, a moderate one at home on medium, a transfer credit — and a
  /// small positive on an LO with far more evidence lowers μ: the old
  /// answers fade faster than the new one adds.
  ///
  /// 0.7, chosen by the teacher on the replay (#248, 2026-11-08): it found
  /// 55 of the 68 LOs he had counted by hand (0.8: 51), left the control
  /// group's grades alone (+0.4) and cost no extra oefeningen against #276.
  /// Until #278 the only shrink was the cap's, at `α + β` = 20, where 47 of
  /// 73 near goals of the first three milestones sat out of reach (§4.4).
  static const double forgetFactor = 0.7;

  /// Cap on `α + β`. Beyond this, existing evidence shrinks toward the prior
  /// before new evidence is applied (see `belief_math.applyEvidence`). Since
  /// #278 a backstop: forgetting ([forgetFactor]) keeps the evidence under
  /// 14, and an old doc at the cap shrinks to below it at its next write.
  static const double evidenceCap = 20.0;

  /// Decay half-life. `α_eff = 1 + (α - 1) * 0.5^(elapsed_days/halfLife)`.
  static const Duration decayHalfLife = Duration(days: 60);

  /// Base `(α, β)` deltas per `(signal, strength)` from the LLM grader.
  /// `neutral` is a no-op — never represented here.
  static const double weightStrong = 2.0;
  static const double weightModerate = 1.0;
  static const double weightWeak = 0.5;

  /// Difficulty multiplier on the base weight of a *positive* signal
  /// (CONDUCTOR_POLICY §3.2, PUNTENFORMULE §1.2): `correct` at hard is more
  /// diagnostic than `correct` at easy.
  static double positiveDifficultyMultiplier(QuestionDifficulty d) {
    switch (d) {
      case QuestionDifficulty.easy:
        return 0.6;
      case QuestionDifficulty.medium:
        return 1.0;
      case QuestionDifficulty.hard:
        return 1.4;
    }
  }

  /// Difficulty multiplier on the base weight of a *negative* signal: the
  /// mirror image of the positive one (#169). `wrong` at hard is *less*
  /// diagnostic than `wrong` at easy — a mistake above the level the
  /// milestone expects says little about that level, a mistake below it
  /// says a lot.
  ///
  /// Because the two factors differ, the mean μ is level-aware: the same
  /// mastery bar (`masteryMeanThreshold`, 0,80) is ~90% raw accuracy at
  /// easy, 80% at medium and ~63% at hard, so a promotion on the
  /// calibration ladder (§5) no longer pushes a student out of mastery, and
  /// the stuck rule (§4.4) reads the level too. Before #169 the factor was
  /// symmetric and μ was plain accuracy at whatever level the ladder had
  /// parked the student — 40–75% by construction — which put every
  /// well-calibrated student under the mastery bar given enough questions.
  static double negativeDifficultyMultiplier(QuestionDifficulty d) {
    switch (d) {
      case QuestionDifficulty.easy:
        return 1.4;
      case QuestionDifficulty.medium:
        return 1.0;
      case QuestionDifficulty.hard:
        return 0.6;
    }
  }

  /// Provenance multiplier `s` on the base weight (PUNTENFORMULE §2.7, #100).
  /// Evidence produced in the lesson time of the student's class (#219,
  /// `ScheduleSupervisionSource`) is *more reliable*, not certain, so the
  /// factor is modest. Provisional until the period-1 shadow run fixes it
  /// (PUNTENFORMULE §4); must stay ≥ 1 — home evidence is never discounted,
  /// it is confirmed or contradicted by later supervised work. The teacher
  /// kept it at 1.25 with home at 1.0 when the timetable made it bite on
  /// most oefeningen (#219, 2026-10-04), rather than renormalising to
  /// supervised 1.0 and home 0.8.
  static const double supervisedWeightFactor = 1.25;

  /// Multiplier for a signal's provenance. `home` is the unit weight.
  static double provenanceMultiplier(EvidenceProvenance p) {
    switch (p) {
      case EvidenceProvenance.home:
        return 1.0;
      case EvidenceProvenance.supervised:
        return supervisedWeightFactor;
    }
  }

  /// Factor on a *positive* signal of a multiple-choice question (#279,
  /// formula 1.1, CONDUCTOR_POLICY §3.1): a right pick weighs half — a
  /// `strong` one as a `moderate` — whether the bank's answer key graded it
  /// (§2.7, always `strong`) or the grader, and for every positive of that
  /// turn, a side signal (§2.4) included. A negative weighs as it did.
  ///
  /// The guess correction was the grader's job (§3.1), and it did not do
  /// it: of the right own answers since 2026-10-05, 437 of 440 on a
  /// grader's multiple choice were `strong`, as were all 120 from the key —
  /// a clicked option weighed as much as a program the student wrote. Not a
  /// follow-up on one: its answer is free text, weighed as any follow-up
  /// (§6.2). Not a transfer credit (§3.7), which is no signal of the turn.
  ///
  /// With forgetting ([forgetFactor]) a steady run of right picks at home
  /// holds the evidence under `2 + w / (1 − λ)`: 4 on easy, 5.33 on medium,
  /// under [masteryEvidenceMin] — only on hard, 6.67, can picks alone reach
  /// the bar. The conductor asks something else when a pick can no longer
  /// bring the LO to its stamp (§2.2, `belief_math.needsNonMcqQuestion`).
  static const double multipleChoicePositiveFactor = 0.5;

  /// Weight applied to follow-up answer signals. Per CONDUCTOR_POLICY §6.2,
  /// follow-up signals are capped at `weak` and treated as `medium`
  /// difficulty for the multiplier step. (Follow-up chaining is out of scope
  /// for the current step but the constant lives here for completeness.)
  static const double followUpStrengthCap = weightWeak;

  // ---- Mastery (CONDUCTOR_POLICY §4) -------------------------------------

  /// Per-LO mastery: belief mean ≥ this.
  static const double masteryMeanThreshold = 0.8;

  /// Per-LO mastery: `α + β ≥ this`, the prior's 2 included.
  ///
  /// 5.75, not 4, since #276: two right answers, not one. In the lesson
  /// time (×`supervisedWeightFactor`, #219) one strong positive at hard
  /// lifts the prior to (4.5, 1) — μ 0.82, evidence 5.5, the most one answer
  /// can give — and at 4 that alone was mastery, as were two moderate
  /// in-subgoal side signals. At home the same answer gives μ 0.79, just
  /// under the bar, which is what §4.5 relied on. Two strong positives on
  /// medium at home give exactly 6; the decay between them takes that a
  /// hair lower, hence 5.75 and not 6. A right follow-up (§6.2) after the
  /// first answer counts as the second. One threshold everywhere, the
  /// legacy reading of [everMastered] included: a separate one there would
  /// stamp a new doc between 4 and 5.75 at its next write.
  ///
  /// Since #278 forgetting ([forgetFactor]) shrinks the first answer before
  /// the second lands, so a new LO takes three strong right answers on
  /// medium at home (evidence 5.4 after two, 6.38 after three) and still
  /// two on hard or in the lesson time. The bar itself did not move.
  static const double masteryEvidenceMin = 5.75;

  /// Per-LO mastery, condition 4 (#279, formula 1.1, CONDUCTOR_POLICY
  /// §4.1): at least this many own questions on the LO answered right
  /// (`LoBelief.ownQuestionsRight`) — a direct question with the LO as its
  /// target, not a follow-up, whose answer was `correct` with a positive
  /// signal on the LO; a `partial` with a positive is not right, unless a
  /// follow-up on it is (#326) — and at least
  /// [masteryRightNonMcqQuestionsMin] of them no multiple choice. What
  /// counts is `belief_math.countsAsRightOwnQuestion`.
  ///
  /// A side signal (§2.4) still moves `(α, β)` but counts for neither, so
  /// it can no longer give the stamp: of the 201 stamps since 21 October,
  /// 71 fell after a single own question — 31 on that
  /// question, carried by side weight, 40 on a later side signal or
  /// transfer credit — and 83 rested on multiple choice alone. The teacher
  /// (2026-11-08): two multiple-choice questions are no achieved goal.
  ///
  /// A stamp that is there stays (one-way, #168): an LO with
  /// `firstMasteredAt` met this condition, or came before it, and counts as
  /// mastered again on conditions 1–3 alone after a dip
  /// (`belief_math.isMastered`).
  static const int masteryRightOwnQuestionsMin = 2;

  /// Of [masteryRightOwnQuestionsMin], how many must be no multiple choice
  /// (`LoBelief.ownQuestionsRightNonMcq`, #279).
  static const int masteryRightNonMcqQuestionsMin = 1;

  /// Stuck rule (§4.4, #278): at least this many own questions on the LO
  /// (`LoBelief.ownQuestions`: a direct question with the LO as its target,
  /// not a follow-up) AND mean < [stuckMeanCeiling] → stuck.
  ///
  /// Counted in questions since formula 1.1: with forgetting
  /// ([forgetFactor]) the evidence stays bounded, so "tried enough" can no
  /// longer be read from `α + β`. Six, the teacher's choice: the attempts
  /// rule (§2.3, #227) asks a notch lower after four attempts without a
  /// right answer, and that leaves two questions at the lower level. Until
  /// #278 the rule was `α + β ≥ 10`, with a second, saturated branch at the
  /// cap (`α + β ≥ 18` and mean < 0.75). On the series wrong, wrong, right,
  /// wrong, right, right, wrong, right, right, right (strong, medium) the
  /// old rule made the LO stuck at the ninth answer, μ 0.55 on evidence 20,
  /// while the student was getting it (#245); with forgetting μ ends at
  /// 0.75.
  static const int stuckOwnQuestionsMin = 6;
  static const double stuckMeanCeiling = 0.6;

  /// Cap on the cascade-skip when advancing through pre-mastered subgoals.
  /// At most this many subgoals can auto-skip in a row.
  static const int cascadeSkipCap = 1;

  // ---- LO choice (CONDUCTOR_POLICY §2.1) ----------------------------------

  /// The most questions on other LOs of its subgoal an open LO — not
  /// mastered, not stuck — waits before it is asked again (#399), however
  /// low the others' means are. Six, the teacher's choice (2026-12-28): on
  /// "lowest mean first" alone two weak LOs took 18 of 27 questions, while
  /// one that needed a single right answer waited 15.
  static const int openLoMaxWait = 6;

  // ---- Difficulty per question (CONDUCTOR_POLICY §2.3) --------------------

  /// The second notch-drop rule (#227): after this many attempts on one LO
  /// in a session — the question or a follow-up on it — without a single
  /// `correct`, the next question on that LO is asked one notch below the
  /// calibration, until a correct answer on it. Four: a student who gets
  /// the LO right half the time sees four in a row without one about once
  /// in sixteen runs, and with follow-ups four attempts are often only two
  /// questions — the student in #227 had nine in 22 minutes.
  static const int notchDropAfterAttempts = 4;

  // ---- Warm-up review (CONDUCTOR_POLICY §1.5, #102) ------------------------

  /// How long a once-mastered LO in another subgoal must go without a
  /// belief write before it is due for a warm-up review question. Half the
  /// decay half-life: at that age a `(5, 1)` belief has decayed to
  /// `(3.8, 1)` — mean 0.79, just under the mastery threshold — so the
  /// review lands right where decay starts to read as "forgotten". Any
  /// write resets the clock, including a transfer credit (§3.7), which is
  /// how LOs that recur in later work stay out of the warm-up pool. An LO
  /// flagged `regressedAt` (#112) is due regardless of this clock, and so is
  /// one whose last warm-up was not answered right (`returnWrongAt`, #275):
  /// it comes back at the next session.
  static const Duration warmUpStaleAfter = Duration(days: 30);

  // ---- Recheck slot (CONDUCTOR_POLICY §2.6, #187, #188) --------------------

  /// How long a not-yet-demonstrated LO of an earlier subgoal must go
  /// without a *direct* probe (`LoBelief.lastDirectProbeAt`) before a
  /// recheck rule asks it again — every rule alike (the open core LO, the
  /// near goal, the unconfirmed high belief, the stuck LO and the thin
  /// stamp, #187, #188, #275); the unconfirmed one, an open one and a thin
  /// stamp are due at once when the LO was never asked directly. A question
  /// that brought the LO back and was not answered right makes it due at
  /// the next session instead (`LoBelief.returnWrongAt`, #275), whatever
  /// this clock says. A week: long enough that the student has
  /// moved on and the answer says something new, short enough to land
  /// inside a three-week report period — the 30-day warm-up clock never
  /// does (#187). Same value as the evaluation tooling's fossil rule
  /// (`tooling/evaluation/diagnostics.py`, `FOSSIL_MIN_AGE_DAYS`).
  static const Duration recheckAfter = Duration(days: 7);

  /// Near-goal band, lower edge: a decayed mean at or above this (and below
  /// [masteryMeanThreshold]) is close enough that one or two good answers
  /// at the calibrated level can earn the stamp. The tooling's near-miss
  /// list uses the same edge (`NEAR_MISS_MEAN`).
  static const double recheckMeanFloor = 0.70;

  /// "The student's recent work at their level is good": the level-weighted
  /// share of correct answers over a full calibration window
  /// (`StudentCalibration.levelWeightedAccuracy`) must reach this. Weighted
  /// like μ since #169, so the bar is ~56% raw at hard and ~88% at easy —
  /// a student who is struggling now is not sent back to old material.
  static const double recheckRecentAccuracy = 0.75;

  /// The slot opens again only after this many ordinary questions since the
  /// last question on another subgoal (a recheck or a warm-up review). It
  /// is open at session start. Spaces a backlog of near-goals through the
  /// practice instead of stacking them, and bounds the belief read the
  /// slot needs to once per this many questions.
  static const int recheckSpacing = 5;

  // ---- Question bank (CONDUCTOR_POLICY §2.7, #186) -------------------------

  /// How many bank questions must fit a plan — its subgoal, target LO,
  /// type, difficulty and language, active, and not yet asked of this
  /// student — before an ordinary question may come from the bank. Below
  /// it the conductor generates, so the bank keeps growing per level and
  /// students do not all get the same few. `config/global`'s
  /// `QuestionBankMinimum` overrides it.
  static const int bankMinimum = 8;

  /// The chance that an ordinary question the bank could serve is taken
  /// from it rather than generated: the mix keeps new questions coming.
  /// `config/global`'s `QuestionBankShare` overrides it; 0 switches serving
  /// from the bank off.
  static const double bankShare = 0.5;

  /// A warm-up review (§1.5) or a recheck (§2.6) is taken from the bank
  /// whenever one question fits — no minimum, no mix: one short question on
  /// older material, and the bank has it at once and for no tokens.
  static const int bankMinimumOffSubgoal = 1;

  /// A bank question hides itself (`hiddenBy: auto`, #215) once it has at
  /// least this many graded answers — `answeredCount`, not `askedCount`: a
  /// question put on the screen and left unanswered says nothing about the
  /// question — and less than [bankAutoHideMaxShare] of them were correct.
  /// One the teacher showed again after that (`keptByTeacher`) stays.
  static const int bankAutoHideMinAnswers = 10;

  /// The share of correct answers below which [bankAutoHideMinAnswers]
  /// answers hide a bank question. Exactly this share stays.
  static const double bankAutoHideMaxShare = 0.5;

  // ---- Calibration (CONDUCTOR_POLICY §5) ---------------------------------

  /// Recent-answer window size on the account doc.
  static const int calibrationWindow = 10;

  /// Promotion: ≥ `promotionMinSamples` at-calibrated answers in the window
  /// AND fraction-correct ≥ `promotionCorrectRatio`.
  static const int promotionMinSamples = 4;
  static const double promotionCorrectRatio = 0.75;

  /// Demotion: ≥ `demotionMinSamples` at-calibrated answers in the window
  /// AND fraction (wrong+partial) ≥ `demotionBadRatio`.
  static const int demotionMinSamples = 3;
  static const double demotionBadRatio = 0.60;

  /// Cap promotion/demotion at one notch per check.
  static const int calibrationStepCap = 1;

  // ---- LLM contract failure (CONDUCTOR_POLICY §7.3) ----------------------

  /// Sustained-failure rule: enter degraded mode when `degradedThreshold` of
  /// the last `degradedWindow` grading calls fell back.
  static const int degradedWindow = 5;
  static const int degradedThreshold = 3;

  // ---- Teacher-dashboard signal events (CONDUCTOR_POLICY §8.2) -----------

  /// Repeated-demotions strong-signal threshold. Three consecutive demotions
  /// (no intervening promotion) on the same student fires
  /// `repeatedDemotions`. The doc says "tunable; suggest 3."
  static const int repeatedDemotionsThreshold = 3;

  // ---- Provenance gap (CONDUCTOR_POLICY §8.2, PUNTENFORMULE §2.7, #107) ---
  //
  // Home credit is confirmed or contradicted by later supervised work on the
  // same LO. The `provenanceGap` event tells the teacher where it was clearly
  // contradicted: on one LO, the direct signals of the home oefeningen were
  // mostly positive and those of the supervised oefeningen after them mostly
  // negative. It is a passive check for the teacher only: it changes no
  // belief, no weight and no grade, and the student never sees it.
  //
  // Frugal on purpose. There is very little home work — a median of 0 home
  // oefeningen per student in September 2026 — so a handful of answers is
  // all the check ever has, and a handful is noisy. Replayed over the
  // September turns, read by the lesson times those turns show, these
  // values do not fire once; two signals a side instead of three would
  // have fired three times.

  /// How far back from the oefening it runs after the check looks: six
  /// weeks. Long enough to hold the warm-up review (§1.5, [warmUpStaleAfter]
  /// after the last write) that is often the first supervised answer on an
  /// LO finished at home; short enough not to hold this week's student
  /// against last month's.
  static const Duration provenanceGapWindow = Duration(days: 42);

  /// The fewest direct home signals — and the fewest direct supervised
  /// signals after the first of them — on one LO before the check can fire.
  /// A home signal counts only when supervised work on the LO came after it:
  /// the comparison is between home credit and the class work that could
  /// confirm it, not with the class work that came before (a student who
  /// struggled in class and then learned it at home is the system working).
  static const int provenanceGapMinSignals = 3;

  /// The share of positive home signals minus the share of positive later
  /// supervised signals must reach this, and the two shares must lie on
  /// either side of one half — at home mostly positive, in class mostly
  /// negative. With three a side: 3 of 3 against at most 1 of 3, or 2 of 3
  /// against 0 of 3. For a student who is right 60% of the time anywhere,
  /// chance alone does that on about 1 in 10 of the LOs that reach three a
  /// side — which is why it is audit severity: a line in the student's
  /// detail drawer, a reason to look, no badge.
  static const double provenanceGapMinShareGap = 0.4;

  /// A gap is strong — it drives the "needs attention" badge — only with at
  /// least this many signals on each side …
  static const int provenanceGapStrongMinSignals = 6;

  /// … and a share gap of at least this: e.g. 6 of 6 at home against at most
  /// 2 of 6 in class. For the same student, chance alone does that on fewer
  /// than 1 in 50 of the LOs that reach six a side.
  static const double provenanceGapStrongMinShareGap = 0.6;

  // ---- No progress (CONDUCTOR_POLICY §8.2, #229) --------------------------
  //
  // A student who works long on the active subgoal without progress and
  // with mostly wrong answers is stuck, and should not have to say so: the
  // `noProgress` event drives the "needs attention" badge during the
  // lesson. Progress is an LO newly mastered or a subgoal advance; the
  // clock also starts when the student starts on the subgoal, and again
  // after a pause. Long work without a newly mastered LO is ordinary — long
  // work with mostly wrong answers is not.
  //
  // Replayed over `turn_history` of two classes up to 2026-10-04: 25
  // minutes and half the answers not right gave 20 alerts (about 3 to 4
  // per two-hour lesson in a class of 17), 30 minutes 14, 20 minutes 28;
  // 60% not right instead of half, 13. A count of questions without a
  // newly mastered LO alone gave 45 (twelve questions) or 61 (ten). A
  // choice for the teacher: adjust after a few lessons.

  /// The fewest minutes since the last moment of progress on the subgoal.
  static const int noProgressMinMinutes = 25;

  /// The share of the last answers on the subgoal that were not right
  /// (wrong or partly right) must reach this.
  static const double noProgressMinBadShare = 0.5;

  /// The last answers it reads: at most this many since the last moment of
  /// progress, follow-ups included …
  static const int noProgressWindow = 10;

  /// … and at least this many, or it does not fire.
  static const int noProgressMinAnswers = 6;

  /// A pause longer than this between two answers starts a new session:
  /// the clock starts again and the event may fire again.
  static const Duration noProgressSessionGap = Duration(minutes: 30);

  /// How far back the check reads the student's records. A session longer
  /// than this counts from the start of the read.
  static const Duration noProgressLookback = Duration(hours: 4);

  // ---- Lost grades on the asked LO (CONDUCTOR_POLICY §8.2, #225, #229) ----

  /// A `targetSignalLost` event is audit, except on the direct question
  /// (no follow-up, no warm-up review, no recheck) that makes this many in
  /// a row whose grade on the asked LO was lost: that one is strong, once
  /// per run. Oefeningen that count for nothing while mostly right are not
  /// what `noProgress` catches.
  static const int targetSignalLostStrongRun = 3;

  // ---- Follow-up chains (CONDUCTOR_POLICY §6.4) --------------------------

  /// Default depth limit for follow-up chains. Original probe + N follow-ups
  /// allowed when the subgoal does not opt in.
  static const int followUpDepthDefault = 1;

  /// Depth limit when the active subgoal has `allowChains: true`.
  static const int followUpDepthWithChains = 2;

  // ---- Recent question type ring buffer (STUDENT_MODEL §3) ---------------

  /// Window on the account doc for cross-LO type variety.
  static const int recentQuestionTypesWindow = 5;
}
