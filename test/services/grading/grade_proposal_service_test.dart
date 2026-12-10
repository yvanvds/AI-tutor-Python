// `GradeProposalService` (#99) over in-memory Cosmos and the real services:
// the number from beliefs + milestone, M_start from the stored history,
// the reliability counts, the frozen signed-off doc, the justification
// round trip (only in-window reports reach the model; the stored text is
// the model's, the stored number is not), and sign-off. And the poll of the
// Milestones page (#389): what the teacher writes, so every five minutes,
// and at once after a write on this machine.

import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/services/chat/chat_notice.dart';
import 'package:ai_tutor_python/services/classes/school_class.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/grading/grade_proposal.dart';
import 'package:ai_tutor_python/services/grading/grade_proposal_service.dart';
import 'package:ai_tutor_python/services/grading/milestone.dart';
import 'package:ai_tutor_python/services/progress/progress_sample.dart';
import 'package:ai_tutor_python/services/progress/progress_service.dart';
import 'package:ai_tutor_python/services/status_report/report_service.dart';
import 'package:ai_tutor_python/services/student_state/lo_beliefs_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_history_service.dart';
import 'package:ai_tutor_python/services/supervision/supervision_source.dart';
import 'package:ai_tutor_python/services/tutor/openai_connector.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';

const _student = 'stu';
const _teacher = 'tea';

/// Canned model; records what it was asked.
class _FakeConnector extends OpenaiConnector {
  _FakeConnector(this.reply);
  final ConnectorResult reply;
  String? lastInstructions;
  String? lastInput;
  PreviousInputs? lastScope;

  @override
  Future<ConnectorResult> sendRequest({
    required String instructions,
    required String input,
    PreviousInputs inputs = PreviousInputs.includeSession,
  }) async {
    lastInstructions = instructions;
    lastInput = input;
    lastScope = inputs;
    return reply;
  }
}

/// A source wired for every class that reads every moment as `home`: the
/// tally stays what the turn records say, and that it is wired is what
/// these tests are about (#160).
class _WiredRegistry extends SupervisionSource {
  const _WiredRegistry();

  @override
  bool isWiredFor(String className) => true;

  @override
  Future<EvidenceProvenance> provenanceFor({
    required String uid,
    required DateTime at,
  }) async => EvidenceProvenance.home;
}

/// Tuesday 10:50–11:40, local time: the one lesson of class 5A.
const _tuesday = LessonSlot(
  weekday: DateTime.tuesday,
  startMinute: 10 * 60 + 50,
  endMinute: 11 * 60 + 40,
);

/// The timetable source (#219) over a fixed class list, counting how often
/// it looked the student's class up.
class _Timetable {
  _Timetable({this.classOf = const {_student: '5A'}});

  final Map<String, String> classOf;
  int lookups = 0;

  final ClassList classes = ClassList.sorted([
    const SchoolClass(name: '5A', lessons: [_tuesday]),
    const SchoolClass(name: '5B'),
  ]);

  late final ScheduleSupervisionSource source = ScheduleSupervisionSource(
    classNameOf: (uid) async {
      lookups += 1;
      return classOf[uid] ?? '';
    },
    readClasses: () async => classes,
    cachedClasses: () => classes,
  );
}

final DateTime _now = DateTime.utc(2026, 10, 15, 12);
final DateTime _periodStart = DateTime.utc(2026, 9, 1);

Map<String, dynamic> _goal(
  String id, {
  String? parentId,
  int order = 1000,
  List<String> los = const [],
}) => {
  'id': id,
  'type': 'goal',
  'title': 'Goal $id',
  'parentId': parentId,
  'order': order,
  'optional': false,
  'objectives': [
    for (final lo in los)
      {'id': lo, 'statement': 'LO $lo', 'kind': 'apply', 'weight': 1.0},
  ],
  'moduleId': 'python-basics',
};

Map<String, dynamic> _belief(
  String subgoalId,
  String loId, {
  required double alpha,
  required double beta,
  required DateTime at,
  String? highest = 'medium',
  bool calibrated = true,

  /// The one-way stamp the grade reads as "mastered" (#168). Off for a doc
  /// that never crossed the §1.5 bar, or one an old client rewrote without
  /// the field (#165) before the one-off reconstruction.
  bool mastered = true,
}) => {
  'id': '${_student}_${subgoalId}_$loId',
  'type': 'lo_belief',
  'uid': _student,
  'subgoalId': subgoalId,
  'loId': loId,
  'alpha': alpha,
  'beta': beta,
  'lastUpdatedAt': at.toIso8601String(),
  if (calibrated) 'lastPositiveAtCalibratedAt': at.toIso8601String(),
  if (highest != null) 'highestPositiveDifficulty': highest,
  'recentNegativesAtCalibrated': 0,
  if (mastered) 'firstMasteredAt': at.toIso8601String(),
};

Map<String, dynamic> _sample(String goalId, double progress, DateTime at) =>
    ProgressSample(
      goalID: goalId,
      progress: progress,
      at: at,
    ).toMap(uid: _student);

Map<String, dynamic> _turn(DateTime at, {String provenance = 'home'}) => {
  'id': '${at.toIso8601String()}_x',
  'type': 'turn_history',
  'uid': _student,
  'turnAt': at.toIso8601String(),
  'subgoalId': 's1',
  'questionType': 'completeCodeQuestion',
  'provenance': provenance,
  'overallQuality': 'correct',
};

Map<String, dynamic> _report(String goalId, String text, DateTime at) => {
  'id': '${_student}_$goalId',
  'uid': _student,
  'goalId': goalId,
  'statusReport': text,
  'updatedAt': at.toIso8601String(),
};

Milestone _milestone({DateTime? periodStart}) => Milestone(
  id: 'm1',
  title: 'Rapport 1',
  periodStart: periodStart ?? _periodStart,
  dueAt: DateTime.utc(2026, 10, 15),
  expectedDifficulty: QuestionDifficulty.medium,
  subgoalIds: const ['s1', 's2'],
  coreLoKeys: {Milestone.loKey('s1', 'a'), Milestone.loKey('s1', 'b')},
);

class _Fixture {
  _Fixture({
    List<Map<String, dynamic>> beliefs = const [],
    List<Map<String, dynamic>> history = const [],
    List<Map<String, dynamic>> turns = const [],
    List<Map<String, dynamic>> reports = const [],
    List<Map<String, dynamic>> proposals = const [],
    ConnectorResult reply = const ConnectorOk('Sam did well.'),
    this.supervision = const NoSupervisionSource(),
  }) : goals = InMemoryCosmos([
         _goal('r'),
         _goal('s1', parentId: 'r', los: ['a', 'b']),
         _goal('s2', parentId: 'r', order: 2000, los: ['c', 'd']),
       ]),
       beliefs = InMemoryCosmos(beliefs),
       progress = InMemoryCosmos(),
       history = InMemoryCosmos(history),
       turns = InMemoryCosmos(turns),
       reports = InMemoryCosmos(reports),
       proposals = InMemoryCosmos(proposals),
       connector = _FakeConnector(reply);

  final InMemoryCosmos goals;
  final InMemoryCosmos beliefs;
  final InMemoryCosmos progress;
  final InMemoryCosmos history;
  final InMemoryCosmos turns;
  final InMemoryCosmos reports;
  final InMemoryCosmos proposals;
  final _FakeConnector connector;

  /// No registry unless a test says otherwise: the tally is the record's
  /// (#160).
  final SupervisionSource supervision;

  GradeProposalService service({DateTime? now}) => GradeProposalService(
    container: proposals.container,
    beliefs: LoBeliefsService(
      container: beliefs.container,
      getUid: () => _teacher,
    ),
    goals: GoalsService(container: goals.container),
    progress: ProgressService(
      container: progress.container,
      historyContainer: history.container,
      getUid: () => _teacher,
    ),
    reports: ReportService(
      container: reports.container,
      getUid: () => _teacher,
    ),
    turns: TurnHistoryService(
      container: turns.container,
      getUid: () => _teacher,
    ),
    supervision: supervision,
    connector: () => connector,
    now: () => now ?? _now,
  );
}

void main() {
  final fresh = _now.subtract(const Duration(days: 3));
  final stale = _now.subtract(const Duration(days: 45));

  group('compute', () {
    test('reads the student\'s belief docs against the milestone and '
        'persists a draft with the counts', () async {
      final f = _Fixture(
        beliefs: [
          // Core: a mastered at hard, b mastered at medium.
          _belief('s1', 'a', alpha: 6, beta: 1, at: fresh, highest: 'hard'),
          _belief('s1', 'b', alpha: 5, beta: 1, at: fresh),
          // Extension: c mastered, d not (one easy positive, never at
          // calibration, never stamped).
          _belief('s2', 'c', alpha: 5, beta: 1, at: fresh),
          _belief(
            's2',
            'd',
            alpha: 1.6,
            beta: 1,
            at: fresh,
            highest: 'easy',
            calibrated: false,
            mastered: false,
          ),
        ],
        turns: [
          _turn(_now.subtract(const Duration(days: 10))),
          _turn(
            _now.subtract(const Duration(days: 9)),
            provenance: 'supervised',
          ),
          // Before the period: not counted.
          _turn(_periodStart.subtract(const Duration(days: 1))),
        ],
      );
      final p = await f.service().compute(
        uid: _student,
        milestone: _milestone(),
      );

      expect(p.coreTotal, 2);
      expect(p.coreCounted, 2);
      expect(p.k, 1.0);
      expect(p.extensionTotal, 2);
      expect(p.extensionMastered, 1);
      expect(p.u, 0.5);
      expect(p.masteredTotal, 3);
      expect(p.hardCount, 1);
      expect(p.d, closeTo(1 / 3, 1e-9));
      // M = 50 + 50·(0.6·0.5 + 0.4·(1/3)) = 50 + 50·0.4333 = 71.67
      expect(p.mEnd, closeTo(71.667, 1e-3));
      // P = M (§2.6, v1.0.16) = 71.67 → 72
      expect(p.proposal, 72);
      expect(p.staleLoCount, 0);
      expect(p.neverProbedCount, 0);
      expect(p.supervisedTurns, 1);
      expect(p.homeTurns, 1);
      expect(p.isSignedOff, isFalse);
      expect(p.formulaVersion, '1.1.3');

      final stored = f.proposals.docs['${_student}_m1'];
      expect(stored, isNotNull);
      expect(stored!['proposal'], 72);
      expect(stored['type'], 'grade_proposal');
      // No period-start baseline and no growth term are written (#191).
      for (final key in ['mStart', 'g', 'mStartSource', 'mStartInexactCount']) {
        expect(stored.containsKey(key), isFalse, reason: key);
      }
    });

    test('mastery is the one-way stamp, not the live belief (#168): a core '
        'LO whose (α, β) later collapsed still counts, and a doc without the '
        'stamp does not, however high it stands', () async {
      final f = _Fixture(
        beliefs: [
          // Core a: stamped at hard; two strong incidental negatives since
          // left the stored belief at mean 0,29 (#167's pattern), and the
          // tutor no longer probes a mastered LO.
          _belief('s1', 'a', alpha: 2, beta: 5, at: fresh, highest: 'hard'),
          // Core b: stamped, healthy.
          _belief('s1', 'b', alpha: 5, beta: 1, at: fresh),
          // Extension c: (5, 1) with the old flag but no stamp — the doc an
          // old client keeps rewriting (#165), before the reconstruction.
          // The live belief is not a fallback: reading it would quietly
          // keep exactly these students' grades on the belief.
          _belief('s2', 'c', alpha: 5, beta: 1, at: fresh, mastered: false),
          // Extension d: stamped at medium.
          _belief('s2', 'd', alpha: 5, beta: 1, at: fresh),
        ],
      );
      final p = await f.service().compute(
        uid: _student,
        milestone: _milestone(),
      );
      // Read live, a would fail the 0,80 bar: k = 0.5. The stamp: k = 1.
      expect(p.coreCounted, 2);
      expect(p.k, 1.0);
      expect(p.extensionMastered, 1);
      expect(p.u, 0.5);
      expect(p.masteredTotal, 3);
      expect(p.hardCount, 1);
      // M = 50 + 50·(0.6·0.5 + 0.4·(1/3)) = 71.67, as in the first test.
      expect(p.mEnd, closeTo(71.667, 1e-3));
      // Grading is a read: the collapsed belief and the missing stamp are
      // left exactly as they were.
      expect(f.beliefs.docs['${_student}_s1_a']!['alpha'], 2);
      expect(
        f.beliefs.docs['${_student}_s2_c']!.containsKey('firstMasteredAt'),
        isFalse,
      );
    });

    test('a belief doc from before the ratchet field (#164) is read under '
        '§2.5 at grade time — medium when the old flag is set — and the doc '
        'itself is left without a level', () async {
      final f = _Fixture(
        beliefs: [
          // Core a: mastered, old flag set, no level on disk (a pre-#103
          // doc, or one an older client rewrote — #165).
          _belief('s1', 'a', alpha: 5, beta: 1, at: fresh, highest: null),
          // Core b: mastered, level stored.
          _belief('s1', 'b', alpha: 5, beta: 1, at: fresh),
        ],
      );
      final p = await f.service().compute(
        uid: _student,
        milestone: _milestone(),
      );
      // Both core LOs count at the milestone's medium: k = 1.
      expect(p.coreCounted, 2);
      expect(p.k, 1.0);
      // The reading is medium, so it never buys the hard band.
      expect(p.masteredTotal, 2);
      expect(p.hardCount, 0);
      expect(p.d, 0.0);
      // The reading stayed in the formula: the stored doc still says
      // "unknown", ready for the next measured positive.
      final doc = f.beliefs.docs['${_student}_s1_a']!;
      expect(doc.containsKey('highestPositiveDifficulty'), isFalse);

      // At a milestone expecting hard, the same reading gates the LO out.
      final hard = await f.service().compute(
        uid: _student,
        milestone: _milestone().copyWith(
          expectedDifficulty: QuestionDifficulty.hard,
        ),
      );
      expect(hard.coreCounted, 0);
      expect(hard.k, 0.0);
    });

    test('P = M (#191): where the student stood at the period start does '
        'not move the proposal', () async {
      final beliefs = [
        _belief('s1', 'a', alpha: 6, beta: 1, at: fresh, highest: 'hard'),
        _belief('s1', 'b', alpha: 5, beta: 1, at: fresh),
        _belief('s2', 'c', alpha: 5, beta: 1, at: fresh),
        _belief('s2', 'd', alpha: 5, beta: 1, at: fresh),
      ];
      // Same end state; one student started from nothing, the other had s1
      // half done before the period. Under the old growth mix (v1.0.15)
      // these came out 85 and 83.
      final fromScratch = await _Fixture(beliefs: beliefs)
          .service()
          .compute(uid: _student, milestone: _milestone());
      final headStart = await _Fixture(
        beliefs: beliefs,
        history: [
          _sample('s1', 0.5, _periodStart.subtract(const Duration(days: 5))),
          _sample('s1', 1.0, _periodStart.add(const Duration(days: 5))),
          _sample('s2', 1.0, _periodStart.add(const Duration(days: 20))),
        ],
      ).service().compute(uid: _student, milestone: _milestone());

      // End: k = 1, u = 1, d = 1/4 → M = 50 + 50·(0.6 + 0.1) = 85 = P.
      for (final p in [fromScratch, headStart]) {
        expect(p.mEnd, closeTo(85.0, 1e-9));
        expect(p.proposal, 85);
      }
    });

    test('a proposal doc from before v1.0.16 that carries M_start and G '
        'still reads; the old fields are read past, not kept', () {
      final p = GradeProposal.fromCosmos({
        'uid': _student,
        'milestoneId': 'm1',
        'formulaVersion': '1.0.15',
        'mEnd': 85,
        'mStart': 25,
        'g': 0.8,
        'mStartSource': 'snapshot',
        'mStartInexactCount': 2,
        'proposal': 83,
      });
      expect(p.mEnd, 85);
      expect(p.proposal, 83);
      expect(p.formulaVersion, '1.0.15');
      final back = p.toMap();
      for (final key in ['mStart', 'g', 'mStartSource', 'mStartInexactCount']) {
        expect(back.containsKey(key), isFalse, reason: key);
      }
    });

    test('stale and never-probed LOs are counted as the honest uncertainty '
        'signal; a narrow posterior is not', () async {
      final f = _Fixture(
        beliefs: [
          _belief('s1', 'a', alpha: 5, beta: 1, at: fresh),
          _belief('s1', 'b', alpha: 5, beta: 1, at: stale),
          // c, d never probed.
        ],
      );
      final p = await f.service().compute(
        uid: _student,
        milestone: _milestone(),
      );
      expect(p.neverProbedCount, 2);
      expect(p.staleLoCount, 3);
    });

    test(
      'a signed-off proposal is returned frozen, never recomputed',
      () async {
        final signed = GradeProposal(
          uid: _student,
          milestoneId: 'm1',
          formulaVersion: '1.0.5',
          computedAt: _now.subtract(const Duration(days: 2)),
          k: 1,
          u: 1,
          d: 0,
          mEnd: 80,
          proposal: 80,
          coreTotal: 2,
          coreCounted: 2,
          extensionTotal: 2,
          extensionMastered: 2,
          masteredTotal: 4,
          hardCount: 0,
          staleLoCount: 0,
          neverProbedCount: 0,
          supervisedTurns: 0,
          homeTurns: 0,
          adjustedGrade: 78,
          adjustmentNote: 'ill in week 3',
          signedOffAt: _now.subtract(const Duration(days: 1)),
        );
        final f = _Fixture(proposals: [signed.toMap()]);
        // The beliefs would now say "nothing mastered" — irrelevant.
        final p = await f.service().compute(
          uid: _student,
          milestone: _milestone(),
        );
        expect(p.proposal, 80);
        expect(p.finalGrade, 78);
        expect(p.isSignedOff, isTrue);
        expect(f.proposals.docs['${_student}_m1']!['proposal'], 80);
      },
    );

    test('the tally reads an oefening in the lesson time of the student\'s '
        'class as supervised, also one the record calls home (#219)', () async {
      // Local wall-clock moments: the lesson is Tuesday 10:50–11:40 wherever
      // the test runs, and the records carry them in UTC as the app does.
      DateTime local(int day, int hour, int minute) =>
          DateTime(2026, 10, day, hour, minute).toUtc();
      final timetable = _Timetable();
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
        turns: [
          // Graded before the timetable was the source: home on the record,
          // in the lesson by the clock.
          _turn(local(6, 11, 0)),
          // Ten minutes after the bell: still the lesson.
          _turn(local(6, 11, 50)),
          // Graded as supervised: counted once.
          _turn(local(13, 10, 55), provenance: 'supervised'),
          // Supervised on the record, outside today's timetable (the lesson
          // moved since): the record stands.
          _turn(local(8, 9, 0), provenance: 'supervised'),
          // The evening, and a minute past the margin: home.
          _turn(local(6, 20, 0)),
          _turn(local(13, 11, 51)),
        ],
        supervision: timetable.source,
      );
      final p = await f.service().compute(
        uid: _student,
        milestone: _milestone(),
      );
      expect(p.supervisedTurns, 4);
      expect(p.homeTurns, 2);
      // One lookup of the student's class for the whole window.
      expect(timetable.lookups, 1);
    });

    test('a student without a class tallies the record as it is', () async {
      final timetable = _Timetable(classOf: const {});
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
        turns: [
          _turn(DateTime(2026, 10, 6, 11, 0).toUtc()),
          _turn(
            _now.subtract(const Duration(days: 9)),
            provenance: 'supervised',
          ),
        ],
        supervision: timetable.source,
      );
      final p = await f.service().compute(
        uid: _student,
        milestone: _milestone(),
      );
      expect(p.supervisedTurns, 1);
      expect(p.homeTurns, 1);
    });

    test('recomputing a draft keeps the teacher\'s adjustment and drops a '
        'justification written for another number', () async {
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
      );
      final svc = f.service();
      final first = await svc.compute(uid: _student, milestone: _milestone());
      final justified = await svc.writeJustification(
        proposal: first,
        milestone: _milestone(),
        studentName: 'Sam',
        calibrationLevel: 'medium',
        languageCode: 'en',
        className: '5A',
      );
      expect(justified.justification, 'Sam did well.');
      // Teacher typed an adjustment but did not sign yet.
      f.proposals.upsert(
        justified.copyWith(adjustedGrade: 40, adjustmentNote: 'note').toMap(),
      );

      // Same data → same number → the justification survives.
      final again = await svc.compute(uid: _student, milestone: _milestone());
      expect(again.proposal, first.proposal);
      expect(again.justification, 'Sam did well.');
      expect(again.adjustedGrade, 40);
      expect(again.adjustmentNote, 'note');

      // More mastery → different number → the narrative is stale and goes.
      f.beliefs.upsert(_belief('s1', 'b', alpha: 5, beta: 1, at: fresh));
      final moved = await svc.compute(uid: _student, milestone: _milestone());
      expect(moved.proposal, isNot(first.proposal));
      expect(moved.justification, isNull);
      expect(moved.adjustedGrade, 40);
    });

    test('recomputing a draft keeps a justification the teacher wrote and '
        'flags it stale once the number moved under it', () async {
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
      );
      final svc = f.service();
      final first = await svc.compute(uid: _student, milestone: _milestone());
      const own = 'Sam kan de kern, maar rekent nog traag.';
      final edited = await svc.editJustification(proposal: first, text: own);
      expect(edited.justificationSource, JustificationSource.edited);
      expect(edited.justificationStale, isFalse);

      // Same data → same number → nothing moves, nothing is flagged.
      final again = await svc.compute(uid: _student, milestone: _milestone());
      expect(again.justification, own);
      expect(again.justificationStale, isFalse);

      // More mastery → different number. AI prose would go here; the
      // teacher's stays, marked for rereading.
      f.beliefs.upsert(_belief('s1', 'b', alpha: 5, beta: 1, at: fresh));
      final moved = await svc.compute(uid: _student, milestone: _milestone());
      expect(moved.proposal, isNot(first.proposal));
      expect(moved.justification, own);
      expect(moved.justificationSource, JustificationSource.edited);
      expect(moved.justificationStale, isTrue);
      expect(f.proposals.docs['${_student}_m1']!['justificationStale'], true);

      // A later recompute on the new number does not quietly unflag it: the
      // text was still written around the old one.
      final settled = await svc.compute(uid: _student, milestone: _milestone());
      expect(settled.justificationStale, isTrue);
    });
  });

  group('writeJustification', () {
    test('hands the model the number and the in-window evidence in a fresh '
        'session, stores the reply, leaves the number alone', () async {
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
        reports: [
          _report('s1', 'Werkt vlot.', _now.subtract(const Duration(days: 4))),
          _report(
            's2',
            'OUD RAPPORT',
            _periodStart.subtract(const Duration(days: 3)),
          ),
        ],
        history: [
          _sample('s1', 0.5, _periodStart.subtract(const Duration(days: 1))),
          _sample('s1', 1.0, _now.subtract(const Duration(days: 4))),
        ],
        reply: const ConnectorOk(
          '<TEXT>Sam beheerst de kern.</TEXT><META>{"type":"x"}</META>',
        ),
      );
      final svc = f.service();
      final draft = await svc.compute(uid: _student, milestone: _milestone());
      final result = await svc.writeJustification(
        proposal: draft,
        milestone: _milestone(),
        studentName: 'Sam',
        calibrationLevel: 'hard',
        languageCode: 'nl',
        className: '5A',
      );

      expect(f.connector.lastScope, PreviousInputs.newSession);
      expect(f.connector.lastInstructions, contains('${draft.proposal}/100'));
      expect(f.connector.lastInput, contains('Werkt vlot.'));
      expect(f.connector.lastInput, isNot(contains('OUD RAPPORT')));
      expect(f.connector.lastInput, contains('"atPeriodStart":0.5'));
      expect(f.connector.lastInput, contains('"now":1.0'));
      // P = M (#191): no period-start score or growth among the facts.
      expect(f.connector.lastInput, isNot(contains('masteryScoreStart')));
      expect(f.connector.lastInput, isNot(contains('"growth"')));

      expect(result.justification, 'Sam beheerst de kern.');
      expect(result.justificationAt, _now);
      expect(result.proposal, draft.proposal);
      final stored = f.proposals.docs['${_student}_m1']!;
      expect(stored['justification'], 'Sam beheerst de kern.');
      expect(stored['proposal'], draft.proposal);
    });

    test('the supervised/home tally reaches the model only while a '
        'supervision registry is bound (#160)', () async {
      final turns = [
        _turn(_now.subtract(const Duration(days: 10))),
        _turn(_now.subtract(const Duration(days: 9)), provenance: 'supervised'),
      ];
      final beliefs = [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)];

      // No registry: the tally is "0 supervised" by construction and says
      // nothing about this student, so neither the facts nor the contract
      // carry it. The counts still land on the doc (§2.7 stands).
      final unwired = _Fixture(beliefs: beliefs, turns: turns);
      var svc = unwired.service();
      var draft = await svc.compute(uid: _student, milestone: _milestone());
      expect(draft.supervisedTurns, 1);
      expect(draft.homeTurns, 1);
      await svc.writeJustification(
        proposal: draft,
        milestone: _milestone(),
        studentName: 'Sam',
        calibrationLevel: 'hard',
        languageCode: 'nl',
        className: '5A',
      );
      expect(
        unwired.connector.lastInput,
        isNot(contains('supervisedTurnsInPeriod')),
      );
      expect(unwired.connector.lastInput, isNot(contains('homeTurnsInPeriod')));
      expect(
        unwired.connector.lastInput,
        contains('"staleLearningObjectives"'),
      );
      expect(
        unwired.connector.lastInstructions,
        isNot(contains('no supervised work')),
      );

      // Wired: the same tally is a measurement, and it is back.
      final wired = _Fixture(
        beliefs: beliefs,
        turns: turns,
        supervision: const _WiredRegistry(),
      );
      svc = wired.service();
      draft = await svc.compute(uid: _student, milestone: _milestone());
      await svc.writeJustification(
        proposal: draft,
        milestone: _milestone(),
        studentName: 'Sam',
        calibrationLevel: 'hard',
        languageCode: 'nl',
        className: '5A',
      );
      expect(
        wired.connector.lastInput,
        contains('"supervisedTurnsInPeriod":1'),
      );
      expect(wired.connector.lastInput, contains('"homeTurnsInPeriod":1'));
      expect(wired.connector.lastInstructions, contains('no supervised work'));
    });

    test('with the timetable the tally reaches the model for a class with '
        'lessons, and not for one without (#219)', () async {
      final beliefs = [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)];
      final turns = [_turn(DateTime(2026, 10, 6, 11, 0).toUtc())];

      Future<String> promptFor(String className) async {
        final f = _Fixture(
          beliefs: beliefs,
          turns: turns,
          supervision: _Timetable(classOf: {_student: className}).source,
        );
        final svc = f.service();
        final draft = await svc.compute(uid: _student, milestone: _milestone());
        await svc.writeJustification(
          proposal: draft,
          milestone: _milestone(),
          studentName: 'Sam',
          calibrationLevel: 'hard',
          languageCode: 'nl',
          className: className,
        );
        return f.connector.lastInput!;
      }

      final withLessons = await promptFor('5A');
      expect(withLessons, contains('"supervisedTurnsInPeriod":1'));
      expect(withLessons, contains('"homeTurnsInPeriod":0'));

      // 5B has no lessons yet: every oefening is home by construction.
      final withoutLessons = await promptFor('5B');
      expect(withoutLessons, isNot(contains('supervisedTurnsInPeriod')));
      expect(withoutLessons, isNot(contains('homeTurnsInPeriod')));
    });

    test('a transport failure surfaces as GradeJustificationException and '
        'stores nothing', () async {
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
        reply: ConnectorFailure(
          StateError('boom'),
          StackTrace.current,
          const ChatNotice(ChatNoticeKind.tutorUnreachable),
        ),
      );
      final svc = f.service();
      final draft = await svc.compute(uid: _student, milestone: _milestone());
      await expectLater(
        svc.writeJustification(
          proposal: draft,
          milestone: _milestone(),
          studentName: 'Sam',
          calibrationLevel: 'medium',
          languageCode: 'en',
          className: '5A',
        ),
        throwsA(isA<GradeJustificationException>()),
      );
      expect(
        f.proposals.docs['${_student}_m1']!.containsKey('justification'),
        isFalse,
      );
    });

    test('regenerating over the teacher\'s own text hands provenance back to '
        'the model and clears the stale flag', () async {
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
      );
      final svc = f.service();
      final draft = await svc.compute(uid: _student, milestone: _milestone());
      await svc.editJustification(proposal: draft, text: 'Mijn eigen tekst.');
      f.beliefs.upsert(_belief('s1', 'b', alpha: 5, beta: 1, at: fresh));
      final stale = await svc.compute(uid: _student, milestone: _milestone());
      expect(stale.justificationStale, isTrue);

      final rewritten = await svc.writeJustification(
        proposal: stale,
        milestone: _milestone(),
        studentName: 'Sam',
        calibrationLevel: 'medium',
        languageCode: 'en',
        className: '5A',
      );
      expect(rewritten.justification, 'Sam did well.');
      expect(rewritten.justificationSource, JustificationSource.ai);
      expect(rewritten.justificationStale, isFalse);
      final stored = f.proposals.docs['${_student}_m1']!;
      expect(stored['justificationSource'], 'ai');
      expect(stored.containsKey('justificationStale'), isFalse);
    });
  });

  group('editJustification', () {
    test('stores the teacher\'s text as theirs and leaves every number the '
        'formula reads alone', () async {
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
      );
      final svc = f.service();
      final draft = await svc.compute(uid: _student, milestone: _milestone());
      final written = await svc.writeJustification(
        proposal: draft,
        milestone: _milestone(),
        studentName: 'Sam',
        calibrationLevel: 'medium',
        languageCode: 'en',
        className: '5A',
      );

      final edited = await svc.editJustification(
        proposal: written,
        text: '  Sam legde de lus zelf uit in de les.  ',
      );
      expect(edited.justification, 'Sam legde de lus zelf uit in de les.');
      expect(edited.justificationSource, JustificationSource.edited);
      expect(edited.justificationEditedAt, _now);
      // The model's stamp survives: it says when the text first existed.
      expect(edited.justificationAt, written.justificationAt);
      // PUNTENFORMULE §3.3: the prose is not an input to the number.
      expect(edited.proposal, draft.proposal);
      expect(edited.mEnd, draft.mEnd);
      expect(edited.adjustedGrade, draft.adjustedGrade);

      final stored = f.proposals.docs['${_student}_m1']!;
      expect(stored['justification'], 'Sam legde de lus zelf uit in de les.');
      expect(stored['justificationSource'], 'edited');
      expect(stored['justificationEditedAt'], _now.toIso8601String());
      expect(stored['proposal'], draft.proposal);
    });

    test('an empty text is refused and nothing is stored', () async {
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
      );
      final svc = f.service();
      final draft = await svc.compute(uid: _student, milestone: _milestone());
      await expectLater(
        svc.editJustification(proposal: draft, text: '   '),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        f.proposals.docs['${_student}_m1']!.containsKey('justification'),
        isFalse,
      );
    });

    test('a signed-off report can still be rewritten: §5 freezes the grade, '
        'not the sentence explaining it', () async {
      final f = _Fixture(
        beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
      );
      final svc = f.service();
      final draft = await svc.compute(uid: _student, milestone: _milestone());
      final written = await svc.writeJustification(
        proposal: draft,
        milestone: _milestone(),
        studentName: 'Sam',
        calibrationLevel: 'medium',
        languageCode: 'en',
        className: '5A',
      );
      final signed = await svc.signOff(
        proposal: written,
        adjustedGrade: 61,
        note: 'ill in week 3',
      );

      final edited = await svc.editJustification(
        proposal: signed,
        text: 'Na ons gesprek: Sam had de opdracht wel begrepen.',
      );
      expect(edited.justification, startsWith('Na ons gesprek'));
      expect(edited.isSignedOff, isTrue);
      expect(edited.signedOffAt, signed.signedOffAt);
      expect(edited.finalGrade, 61);
      expect(edited.adjustmentNote, 'ill in week 3');

      // And the frozen doc stays frozen where it matters: a recompute after
      // the rewrite still hands back the signed numbers.
      f.beliefs.upsert(_belief('s1', 'b', alpha: 5, beta: 1, at: fresh));
      final after = await svc.compute(uid: _student, milestone: _milestone());
      expect(after.proposal, draft.proposal);
      expect(after.justification, edited.justification);
      expect(after.justificationStale, isFalse);
    });
  });

  test('signOff stores the adjusted grade, the note and the stamp', () async {
    final f = _Fixture(
      beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
    );
    final svc = f.service();
    final draft = await svc.compute(uid: _student, milestone: _milestone());
    final signed = await svc.signOff(
      proposal: draft,
      adjustedGrade: 61,
      note: '  copied in class, week 4 ',
    );
    expect(signed.isSignedOff, isTrue);
    expect(signed.finalGrade, 61);
    expect(signed.adjustmentNote, 'copied in class, week 4');
    expect(signed.signedOffAt, _now);
    final stored = GradeProposal.fromCosmos(
      f.proposals.docs['${_student}_m1']!,
    );
    expect(stored.adjustedGrade, 61);
    expect(stored.signedOffAt, _now);
    expect(stored.proposal, draft.proposal);
  });

  // The nudge on the Milestones page (#148) reads which milestones have a
  // proposal. Only the teacher writes proposals — the Reports page and the
  // teacher's evaluation tooling — so it is polled as what the teacher
  // authors (#389), not every 5 s across every student's partition.
  group('watchMilestoneIdsWithProposals', () {
    /// A proposal as the teacher's evaluation tooling writes it, from
    /// another machine: straight into the container.
    Map<String, dynamic> fromTooling(String uid, String milestoneId) =>
        GradeProposal(
          uid: uid,
          milestoneId: milestoneId,
          formulaVersion: '1.1.3',
          computedAt: _now,
          k: 1,
          u: 0.5,
          d: 0.5,
          mEnd: 80,
          proposal: 80,
          coreTotal: 2,
          coreCounted: 2,
          extensionTotal: 2,
          extensionMastered: 1,
          masteredTotal: 3,
          hardCount: 0,
          staleLoCount: 0,
          neverProbedCount: 0,
          supervisedTurns: 0,
          homeTurns: 0,
        ).toMap();

    test('an idle page asks only the stamp across every partition, every '
        'five minutes, and a proposal the tooling writes shows at the next '
        'tick', () {
      fakeAsync((async) {
        final f = _Fixture(proposals: [fromTooling('other', 'm0')]);
        final seen = <Set<String>>[];
        final sub = f.service().watchMilestoneIdsWithProposals().listen(
          seen.add,
        );
        async.flushMicrotasks();
        expect(seen, [
          {'m0'},
        ]);
        f.proposals
          ..reads = 0
          ..stampReads = 0;

        // A minute of the old 5 s cadence: not one request.
        async.elapse(kCosmosPollInterval * 12);
        expect(f.proposals.reads, 0);

        // The tooling writes Sam's proposal for m1, on another machine.
        f.proposals.upsert(fromTooling(_student, 'm1'));
        async.elapse(kCosmosPollInterval);
        expect(seen, hasLength(1), reason: 'not before the tick');
        async.elapse(kCosmosAuthoredPollInterval - kCosmosPollInterval * 13);
        expect(seen.last, {'m0', 'm1'});
        expect(f.proposals.reads, 2, reason: 'the stamp, then the fetch');
        expect(f.proposals.stampReads, 1);

        // Idle again: one stamp a tick, nothing fetched, nothing emitted.
        async.elapse(kCosmosAuthoredPollInterval * 3);
        expect(f.proposals.reads, 5);
        expect(f.proposals.stampReads, 4);
        expect(seen, hasLength(2));
        sub.cancel();
      });
    });

    test('a report computed on this machine flags its milestone as reported '
        'at once, not at the next tick', () {
      fakeAsync((async) {
        final f = _Fixture(
          beliefs: [_belief('s1', 'a', alpha: 5, beta: 1, at: fresh)],
        );
        final svc = f.service();
        final seen = <Set<String>>[];
        final sub = svc.watchMilestoneIdsWithProposals().listen(seen.add);
        async.flushMicrotasks();
        expect(seen, [<String>{}]);

        svc.compute(uid: _student, milestone: _milestone());
        async.flushMicrotasks();
        expect(f.proposals.docs.keys, ['${_student}_m1']);
        expect(seen, hasLength(1), reason: 'after the settle, not before');

        async.elapse(kCosmosRefreshSettle);
        expect(seen.last, {'m1'});
        sub.cancel();
      });
    });
  });
}
