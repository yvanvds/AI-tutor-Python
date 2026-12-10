// Computes, justifies and signs off grade proposals (#99, PUNTENFORMULE
// part 2). Teacher-side only: every read is addressed by an explicit
// student uid, and the student app never opens `grade_proposals`.
//
// Three steps, each persisted on the same doc:
//   1. [compute]          — the deterministic number from the student model
//                           (`grade_formula.dart`), no LLM involved;
//   2. [writeJustification] — the AI-written narrative around that number,
//                           which [editJustification] lets the teacher
//                           rewrite in their own words (#149);
//   3. [signOff]          — the teacher's (possibly adjusted) grade, after
//                           which the doc is frozen (§5: never recomputed).

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_doc_id.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/services/config/global_config_service.dart';
import 'package:ai_tutor_python/services/config/model_preference.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/progress/progress_sample.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:ai_tutor_python/services/status_report/report_service.dart';
import 'package:ai_tutor_python/services/student_state/lo_beliefs_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_history_service.dart';
import 'package:ai_tutor_python/services/supervision/supervision_source.dart';
import 'package:ai_tutor_python/services/tutor/openai_connector.dart';
import 'package:ai_tutor_python/services/tutor/openai_wiring.dart';
import 'package:ai_tutor_python/services/tutor/policy_constants.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'grade_formula.dart';
import 'grade_justification.dart';
import 'grade_proposal.dart';
import 'milestone.dart';

/// The model call behind [GradeProposalService.writeJustification] failed.
class GradeJustificationException implements Exception {
  const GradeJustificationException(this.cause);
  final Object cause;

  @override
  String toString() => 'GradeJustificationException: $cause';
}

class GradeProposalService {
  GradeProposalService({
    CosmosContainer? container,
    required LoBeliefsService beliefs,
    required GoalsService goals,
    required ProgressService progress,
    required ReportService reports,
    required TurnHistoryService turns,
    required SupervisionSource supervision,
    required OpenaiConnector Function() connector,
    DateTime Function()? now,
  }) : this._(
         container,
         beliefs,
         goals,
         progress,
         reports,
         turns,
         supervision,
         connector,
         now ?? _utcNow,
       );

  GradeProposalService._(
    this._containerOverride,
    this._beliefs,
    this._goals,
    this._progress,
    this._reports,
    this._turns,
    this._supervision,
    this._connector,
    this._now,
  );

  static DateTime _utcNow() => DateTime.now().toUtc();

  final CosmosContainer? _containerOverride;
  final LoBeliefsService _beliefs;
  final GoalsService _goals;
  final ProgressService _progress;
  final ReportService _reports;
  final TurnHistoryService _turns;
  final SupervisionSource _supervision;
  final OpenaiConnector Function() _connector;
  final DateTime Function() _now;

  CosmosContainer get _container =>
      _containerOverride ?? CosmosPaths.gradeProposals();

  /// What [refreshCosmosPolls] is told after a proposal is stored (#389).
  static const String _topic = 'grade_proposals';

  // ---- stored proposals ----------------------------------------------------

  Future<GradeProposal?> getStored(String uid, String milestoneId) =>
      safeCosmos(() async {
        final doc = await _container.read(
          CosmosDocId.gradeProposal(uid, milestoneId),
          partitionKey: uid,
        );
        return doc == null ? null : GradeProposal.fromCosmos(doc);
      });

  /// Every stored proposal for one milestone, across students (#148).
  ///
  /// Cross-partition by necessity — the container is partitioned by `/uid`
  /// and the Reports page asks the other question ("this milestone, every
  /// student"). A handful of docs per milestone, read once when the teacher
  /// picks one.
  Future<List<GradeProposal>> getForMilestone(String milestoneId) =>
      safeCosmos(() async {
        final docs = await _container.query(
          'SELECT * FROM c WHERE c.milestoneId = @milestoneId',
          parameters: {'@milestoneId': milestoneId},
          crossPartition: true,
        );
        return docs.map(GradeProposal.fromCosmos).toList();
      });

  /// Milestone ids that already have at least one stored proposal (#148).
  /// The Milestones page flags an overdue milestone that has none — the
  /// silent pass that prompted the issue.
  Future<Set<String>> milestoneIdsWithProposals() =>
      safeCosmos(_fetchMilestoneIds);

  /// [milestoneIdsWithProposals], for the Milestones page (#389).
  ///
  /// Only the teacher writes proposals: the Reports page on the teacher's
  /// machine and the teacher's own evaluation tooling, never a student's
  /// app. So it is polled as what the teacher authors: every
  /// `kCosmosAuthoredPollInterval`, fetched again only when the stamp
  /// across every student's partition moved ([CosmosChangeStamp.readAcross]
  /// — the gateway serves no aggregate across partitions), and at once
  /// after a proposal is stored on this machine ([_save]). A proposal the
  /// tooling writes shows at the next tick.
  Stream<Set<String>> watchMilestoneIdsWithProposals() => authoredPollingStream(
    _fetchMilestoneIds,
    changeStamp: () => CosmosChangeStamp.readAcross(_container),
    topic: _topic,
  );

  Future<Set<String>> _fetchMilestoneIds() async {
    final docs = await _container.query(
      'SELECT c.milestoneId FROM c',
      crossPartition: true,
    );
    return {
      for (final doc in docs)
        if (doc['milestoneId'] is String) doc['milestoneId'] as String,
    };
  }

  /// Stores [p]; the polls of the proposals on this machine fetch at once
  /// (#389), so a report computed or signed off here flags its milestone as
  /// reported without waiting for the next tick.
  Future<void> _save(GradeProposal p) async {
    await safeCosmos(() => _container.upsert(p.toMap(), partitionKey: p.uid));
    refreshCosmosPolls(_topic);
  }

  // ---- 1. the number ---------------------------------------------------------

  /// The proposal for [uid] on [milestone] as of now, persisted as a draft.
  ///
  /// A signed-off proposal is returned as stored, untouched: grades on a
  /// report card are never recomputed (§5). A draft is recomputed; an
  /// AI-written justification survives only when the number did not move (a
  /// narrative written for another number would mislead), a teacher-written
  /// one always survives and is flagged stale when the number moved under
  /// it (#149), and the teacher's adjustment and note always survive.
  Future<GradeProposal> compute({
    required String uid,
    required Milestone milestone,
  }) async {
    final stored = await getStored(uid, milestone.id);
    if (stored != null && stored.isSignedOff) return stored;

    final now = _now();
    final goals = await _goals.getAllGoalsOnce();
    final los = milestoneLos(milestone, goals);

    final beliefs = await _beliefs.getAllForUser(uid);
    final beliefByKey = {
      for (final b in beliefs) Milestone.loKey(b.subgoalId, b.loId): b,
    };
    final inputs = {
      for (final lo in los)
        lo.key: LoGradeInput.fromBelief(beliefByKey[lo.key]),
    };
    final end = computeMasteryScore(
      los: los,
      inputs: inputs,
      expectedDifficulty: milestone.expectedDifficulty,
    );

    // P = M (§2.6, v1.0.16): the mastery score on the stamps, rounded.
    final proposal = roundedProposal(proposalScore(mEnd: end.m));

    var stale = 0;
    var neverProbed = 0;
    for (final lo in los) {
      final b = beliefByKey[lo.key];
      if (b == null) {
        neverProbed += 1;
        stale += 1;
      } else if (now.difference(b.lastUpdatedAt) >
          PolicyConstants.warmUpStaleAfter) {
        stale += 1;
      }
    }

    final turns = await _turns.listTurnsBetween(
      uid,
      from: milestone.periodStart,
      to: now,
    );
    // An oefening counts as supervised when it was graded so, or when it
    // falls in the lesson time of the student's class (#219): the turns
    // graded before the timetable was the source are all `home` on the
    // record, and the window of the first milestone after it straddles
    // both. The same rule `tooling/evaluation` tallies with, so the app and
    // the evaluation agree on the line under the number.
    final byTimetable = await _supervision.provenancesFor(
      uid: uid,
      ats: [for (final t in turns) t.turnAt],
    );
    var supervised = 0;
    var home = 0;
    for (var i = 0; i < turns.length; i++) {
      if (turns[i].provenance == EvidenceProvenance.supervised ||
          byTimetable[i] == EvidenceProvenance.supervised) {
        supervised += 1;
      } else {
        home += 1;
      }
    }

    // The justification's fate on a recompute (#149). AI prose written
    // around a number that has since moved would mislead, so it goes. Prose
    // the teacher typed is theirs: it survives the move and is flagged
    // stale, for them to reread rather than for us to delete. Staleness,
    // once set, only a rewrite clears.
    final sameNumber = stored != null && stored.proposal == proposal;
    final teacherWrote =
        stored?.justificationSource == JustificationSource.edited;
    final kept = stored?.justification != null && (sameNumber || teacherWrote)
        ? stored
        : null;
    final result = GradeProposal(
      uid: uid,
      milestoneId: milestone.id,
      formulaVersion: GradingConstants.formulaVersion,
      computedAt: now,
      k: end.k,
      u: end.u,
      d: end.d,
      mEnd: end.m,
      proposal: proposal,
      coreTotal: end.coreTotal,
      coreCounted: end.coreCounted,
      extensionTotal: end.extensionTotal,
      extensionMastered: end.extensionMastered,
      masteredTotal: end.masteredTotal,
      hardCount: end.hardCount,
      staleLoCount: stale,
      neverProbedCount: neverProbed,
      supervisedTurns: supervised,
      homeTurns: home,
      justification: kept?.justification,
      justificationAt: kept?.justificationAt,
      justificationSource: kept?.justificationSource ?? JustificationSource.ai,
      justificationEditedAt: kept?.justificationEditedAt,
      justificationStale:
          kept != null && (!sameNumber || kept.justificationStale),
      adjustedGrade: stored?.adjustedGrade,
      adjustmentNote: stored?.adjustmentNote ?? '',
    );
    await _save(result);
    return result;
  }

  // ---- 2. the narrative --------------------------------------------------------

  /// Asks the model for the justification of [proposal] and stores it on
  /// the doc. [studentName], [calibrationLevel] and [className] come from
  /// the account the teacher is looking at; [languageCode] is the UI
  /// language.
  ///
  /// The supervised/home turn tally on the doc reaches the model only while
  /// the supervision source is wired for the student's class (#160, #219):
  /// unwired — a class without lessons, a student without a class — it is
  /// "0 supervised" by construction and would only feed the model a
  /// paragraph about oversight that is true of nobody in particular.
  Future<GradeProposal> writeJustification({
    required GradeProposal proposal,
    required Milestone milestone,
    required String studentName,
    required String calibrationLevel,
    required String languageCode,
    required String className,
  }) async {
    final now = _now();
    final goals = await _goals.getAllGoalsOnce();
    final goalById = {for (final g in goals) g.id: g};
    final los = milestoneLos(milestone, goals);
    final subgoalIds = {for (final lo in los) lo.subgoalId};

    final allReports = await _reports.getStatusReportsForUser(proposal.uid);
    final reports = <JustificationReport>[
      for (final r in allReports)
        if (r.updatedAt != null &&
            !r.updatedAt!.isBefore(milestone.periodStart) &&
            !r.updatedAt!.isAfter(now))
          (
            title: goalById[r.goalID]?.title ?? r.goalID,
            text: r.statusReport,
            at: r.updatedAt,
          ),
    ]..sort((a, b) => a.at!.compareTo(b.at!));

    final history = await _progress.getHistoryForUser(proposal.uid);
    final startByGoal = progressAt(history, milestone.periodStart);
    final endByGoal = progressAt(history, now);
    final trajectory = <JustificationTrajectory>[
      for (final id in milestone.subgoalIds)
        if (subgoalIds.contains(id))
          (
            title: goalById[id]?.title ?? id,
            start: startByGoal[id] ?? 0.0,
            end: endByGoal[id] ?? 0.0,
          ),
    ];

    final prompt = buildJustificationPrompt(
      proposal: proposal,
      milestone: milestone,
      studentName: studentName,
      calibrationLevel: calibrationLevel,
      reports: reports,
      trajectory: trajectory,
      languageCode: languageCode,
      supervisionWired: _supervision.isWiredFor(className),
    );
    final result = await _connector().sendRequest(
      instructions: prompt.instructions,
      input: prompt.input,
      inputs: PreviousInputs.newSession,
    );
    switch (result) {
      case ConnectorFailure(:final error):
        throw GradeJustificationException(error);
      case ConnectorOk(:final output):
        final text = extractJustificationText(output);
        if (text.isEmpty) {
          throw const GradeJustificationException('empty reply');
        }
        final updated = proposal.copyWith(
          justification: text,
          justificationAt: now,
          justificationSource: JustificationSource.ai,
          justificationStale: false,
        );
        await _save(updated);
        return updated;
    }
  }

  /// Replaces the justification with [text], the teacher's own (#149).
  ///
  /// Prose only. PUNTENFORMULE §3.3 keeps the two apart — the formula
  /// computes, the teacher signs — so nothing the formula reads is touched
  /// here, and a signed-off doc keeps its number and its signature: §5
  /// freezes the grade, not the sentence explaining it. That is what makes
  /// a rewrite after a conversation with the student possible at all.
  ///
  /// The text is recorded as teacher-written, so a later recompute keeps it
  /// (flagging it stale if the number moved) instead of dropping it, and
  /// the class batch leaves that student's model call unspent.
  Future<GradeProposal> editJustification({
    required GradeProposal proposal,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(text, 'text', 'justification cannot be empty');
    }
    final now = _now();
    final edited = proposal.copyWith(
      justification: trimmed,
      justificationAt: proposal.justificationAt ?? now,
      justificationSource: JustificationSource.edited,
      justificationEditedAt: now,
      justificationStale: false,
    );
    await _save(edited);
    return edited;
  }

  // ---- 3. the signature ---------------------------------------------------------

  /// Records the teacher's decision. [adjustedGrade] is what goes on the
  /// report card; [note] is the context the system could not see.
  Future<GradeProposal> signOff({
    required GradeProposal proposal,
    required int adjustedGrade,
    required String note,
  }) async {
    final signed = proposal.copyWith(
      adjustedGrade: adjustedGrade.clamp(0, 100),
      adjustmentNote: note.trim(),
      signedOffAt: _now(),
    );
    await _save(signed);
    return signed;
  }

  // ---- helpers (pure; unit-tested through the service) ------------------------

  /// The milestone's LOs in curriculum order, from the live goal tree. A
  /// subgoal that no longer exists contributes nothing.
  static List<MilestoneLo> milestoneLos(Milestone milestone, List<Goal> goals) {
    final goalById = {for (final g in goals) g.id: g};
    return [
      for (final sid in milestone.subgoalIds)
        for (final o in goalById[sid]?.objectives ?? const [])
          MilestoneLo(
            subgoalId: sid,
            loId: o.id,
            isCore: milestone.isCore(sid, o.id),
          ),
    ];
  }

  /// Latest stored progress fraction per subgoal at or before [at].
  static Map<String, double> progressAt(
    List<ProgressSample> history,
    DateTime at,
  ) {
    final latestAt = <String, DateTime>{};
    final out = <String, double>{};
    for (final s in history) {
      if (s.at.isAfter(at)) continue;
      final prev = latestAt[s.goalID];
      if (prev == null || !s.at.isBefore(prev)) {
        latestAt[s.goalID] = s.at;
        out[s.goalID] = s.progress;
      }
    }
    return out;
  }
}

/// The model behind the justification. Its own connector, not the tutor's:
/// the tutor's carries the student's conversation history and resend
/// state, neither of which belongs in a teacher-side call. The harness
/// overrides this with the scripted model.
final gradeJustificationConnectorProvider = Provider<OpenaiConnector>(
  (ref) => OpenaiConnector(
    getConfig: () => ref.read(globalConfigServiceProvider),
    getModelOverride: () => ref.read(modelPreferenceProvider),
    getApiKey: () => ref.read(resolveTutorApiKeyProvider)(),
    client: ref.watch(openaiClientProvider),
  ),
);

final gradeProposalServiceProvider = Provider<GradeProposalService>(
  (ref) => GradeProposalService(
    beliefs: ref.read(loBeliefsServiceProvider),
    goals: ref.read(goalsServiceProvider),
    progress: ref.read(progressServiceProvider),
    reports: ref.read(reportServiceProvider),
    turns: ref.read(turnHistoryServiceProvider),
    supervision: ref.read(supervisionSourceProvider),
    connector: () => ref.read(gradeJustificationConnectorProvider),
  ),
);
