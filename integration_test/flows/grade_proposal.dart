// End-to-end (#99, #148, #149, #150, #160, #166, #168, #170, #173, #200,
// #219, #365): the
// periodic grade proposal, teacher side, now as a class-wide workflow that
// ends in a published report.
//
//   1. The teacher defines a milestone on the Milestones page — subgoals,
//      the Angoff split per learning objective, the expected level, the
//      period — and it lands in `milestones`. A milestone whose report date
//      has gone by with nothing generated for it is flagged in that list
//      (#148), and the flag clears once the reports exist.
//   2. On the Reports page the teacher picks the milestone (the selector
//      shows its title — an untitled milestone used to make it render
//      blank), narrows to one class and presses "Generate reports". The
//      batch computes the deterministic number for every student in one
//      pass (PUNTENFORMULE §2.3 arithmetic; the proposal is the mastery
//      score itself, P = M since v1.0.16 — no growth term, no period-start
//      baseline, #191) and asks the model for one justification per student who needs one. A student
//      with no belief data on the milestone lands on "no data" instead of a
//      computed 0, and costs no model call. "Mastered" is the one-way
//      `firstMasteredAt` stamp, not the live belief (#168): an LO whose
//      (α, β) later signals pushed under the bar still counts, a doc
//      without the stamp does not, and no later evidence can lower the
//      number. Supervision comes from the timetable (#219): while the
//      student's class has no lessons, every oefening is home by
//      construction, so the prompt carries no supervised/home split and no
//      hint to name one — a split that reads "0 supervised" is not a
//      measurement (#160). Once the class has lessons it is back, and it
//      counts an oefening in lesson time as supervised also where the
//      record, written before the timetable was the source, says home. The
//      detail pane's reliability line follows the same rule (#173): the
//      staleness counts always, the turn tally only for a class with
//      lessons — counted as oefeningen, the teacher's word, in Dutch as in
//      English (#200). A class without lesson hours whose oefeningen all
//      count as lesson (#365) has every oefening supervised on the doc, but
//      the pane and the prompt do not say "in the lesson" about work done
//      at home: the pane says what the class is, the prompt leaves the
//      split out. The teacher then walks the class in the detail pane,
//      adjusts a grade with a note and signs off.
//   3. The justification is the teacher's to rewrite (#149), before signing
//      and after: a recompute that moves the number drops AI prose but
//      keeps theirs, flagged stale, and PUNTENFORMULE §5 freezes the grade,
//      not the sentence explaining it. "Recompute" on one student is an
//      order, not a resume (#166): it rewrites AI prose even when the
//      number stayed put, and the pane says the number did not move rather
//      than looking like a dead button — a teacher-written text still stays.
//   4. Nothing reaches a student until the teacher presses "Release" (#150),
//      once per milestone: every signed-off report becomes a frozen doc in
//      the `reports` container, carrying the grade, the prose and the
//      breakdown — and deliberately not the turn tally or the staleness
//      diagnostics. A rewrite after release republishes that one copy.
//      On an account where `reports` was never created, release fails with
//      an error that names the container (#170) instead of a gateway 404,
//      and pressing it again once the container exists publishes.
//   5. The student detail drawer no longer carries any of this: sign-off
//      lives in exactly one place.
//   6. A student's shell has no Milestones and no Reports entry at all.
//
// Real app, real navigation, the real Students page, Milestones page and
// Reports page over the in-memory Cosmos; only the model is scripted.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/grade_proposal.dart -d windows

import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/features/account/accounts_page.dart';
import 'package:ai_tutor_python/features/account/detail/student_detail_drawer.dart';
import 'package:ai_tutor_python/features/milestones/milestones_page.dart';
import 'package:ai_tutor_python/features/reports/reports_page.dart';
import 'package:ai_tutor_python/services/grading/grade_formula.dart';
import 'package:ai_tutor_python/services/supervision/supervision_source.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../../test/helpers/unprovisioned_cosmos.dart';
import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';

const String kJustification =
    'Sam beheerst de kern en toonde print() op moeilijk niveau aan.';

/// A classmate of Sam's who never worked on the milestone's objectives.
const String kQuietUid = 'it-quiet';

/// A source wired for every class. No turn is graded in these flows and
/// none is seeded where it is used, so what it answers per turn never
/// matters here; that it is *wired* does (#160).
class _Wired extends SupervisionSource {
  const _Wired();

  @override
  bool isWiredFor(String className) => true;

  @override
  Future<EvidenceProvenance> provenanceFor({
    required String uid,
    required DateTime at,
  }) async => EvidenceProvenance.supervised;
}

final DateTime _now = DateTime.now().toUtc();
final DateTime _periodStart = _now.subtract(const Duration(days: 30));

Map<String, dynamic> _belief(
  String subgoalId,
  String loId, {
  required double alpha,
  required double beta,
  required int daysAgo,

  /// `null`: the doc shape from before the ratchet field existed (#164).
  required String? highest,
  String uid = kStudentUid,

  /// The one-way stamp the grade reads as "mastered" (#168). `false`: a
  /// doc that never crossed the §1.5 bar, or one an old client rewrote
  /// without the field (#165) before the one-off reconstruction.
  bool mastered = true,
}) {
  final at = _now.subtract(Duration(days: daysAgo)).toIso8601String();
  return {
    'id': '${uid}_${subgoalId}_$loId',
    'type': 'lo_belief',
    'uid': uid,
    'subgoalId': subgoalId,
    'loId': loId,
    'alpha': alpha,
    'beta': beta,
    'lastUpdatedAt': at,
    'lastPositiveAtCalibratedAt': at,
    if (highest != null) 'highestPositiveDifficulty': highest,
    'recentNegativesAtCalibrated': 0,
    if (mastered) 'firstMasteredAt': at,
  };
}

Map<String, dynamic> _milestone({
  String id = 'm1',
  String title = 'Rapport 1',
  int dueInDays = 7,
}) => {
  'id': id,
  'type': 'milestone',
  'title': title,
  'periodStart': _periodStart.toIso8601String(),
  'dueAt': _now.add(Duration(days: dueInDays)).toIso8601String(),
  'expectedDifficulty': 'medium',
  'subgoalIds': ['s1', 's2'],
  'coreLoKeys': ['s1/lo-print'],
  'updatedAt': _now.toIso8601String(),
};

Map<String, dynamic> _sample(String goalId, double progress, int daysAgo) {
  final at = _now.subtract(Duration(days: daysAgo));
  return {
    'id': '${at.toIso8601String()}_seed$goalId',
    'uid': kStudentUid,
    'goalId': goalId,
    'progress': progress,
    'at': at.toIso8601String(),
  };
}

Map<String, dynamic> _report(String goalId, String text, int daysAgo) => {
  'id': '${kStudentUid}_$goalId',
  'uid': kStudentUid,
  'goalId': goalId,
  'statusReport': text,
  'updatedAt': _now.subtract(Duration(days: daysAgo)).toIso8601String(),
};

/// The seeded student, plus a classmate in the same class who has no belief
/// data at all. Both carry the class the Reports page filters on.
List<Map<String, dynamic>> _classDocs() => [
  {...accountDoc(studentIdentity), 'className': '5A'},
  {
    'id': kQuietUid,
    'uid': kQuietUid,
    'email': 'kim@example.com',
    'firstName': 'Kim',
    'lastName': 'Zwijger',
    'targetGoal': 'Python',
    'mayUseGlobalKey': true,
    'className': '5A',
    'calibration': {
      'difficulty': 'medium',
      'recentAnswers': <String>[],
      'recentQuestionTypes': <String>[],
    },
  },
];

Map<String, List<Map<String, dynamic>>> _gradedClass() => {
  'accounts': _classDocs(),
  'milestones': [_milestone()],
  'lo_beliefs': [
    // Core LO, mastered and demonstrated at hard: k = 1, and the one hard
    // ratchet among the two mastered LOs: d = 0.5.
    _belief('s1', 'lo-print', alpha: 6, beta: 1, daysAgo: 5, highest: 'hard'),
    // Extension LO, mastered at medium: u = 1.
    _belief('s2', 'lo-var', alpha: 5, beta: 1, daysAgo: 3, highest: 'medium'),
  ],
  // "Print" was already done before the period, "Variables" was finished
  // inside it. Only the justification's trajectory reads this: the number
  // has no period-start baseline since v1.0.16 (#191).
  'progress_history': [_sample('s1', 1.0, 45), _sample('s2', 1.0, 10)],
  'status_reports': [
    _report('s2', 'Werkt vlot met variabelen.', 2),
    _report('s1', 'OUD RAPPORT van voor de periode.', 60),
  ],
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Opens the Reports page and waits for the class list to be there.
  /// [tooltip] is the sidebar entry's name in the language the app runs in.
  Future<void> openReports(
    WidgetTester tester, {
    String tooltip = 'Reports',
  }) async {
    await pumpUntilFound(tester, find.byTooltip(tooltip));
    await tester.tap(find.byTooltip(tooltip));
    await pumpUntilFound(tester, find.byType(ReportsPage));
    await pumpUntilFound(tester, find.byKey(const Key('reports-milestone')));
  }

  /// Scrolls [key] into the detail pane's view and taps it. The pane is a
  /// `ListView`, so an action below the fold is not hit-testable yet.
  Future<void> tapInDetail(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await tester.pump();
  }

  String chipText(WidgetTester tester, String uid) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(Key('reports-status-$uid')),
          matching: find.byType(Text),
        ),
      )
      .data!;

  testWidgets('teacher defines a milestone with an Angoff split and it is '
      'stored', (tester) async {
    final harness = AppHarness(identity: teacherIdentity);
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Milestones'));
    await pumpUntilFound(tester, find.byType(MilestonesPage));
    await tester.tap(find.text('New milestone'));
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('milestone-title')),
      'Rapport 1',
    );
    final due = formatIsoDate(_now.add(const Duration(days: 40)));
    await tester.enterText(find.byKey(const Key('milestone-due-at')), due);
    // The goal tree arrives on the 5 s poll.
    await pumpUntilFound(tester, find.byKey(const Key('milestone-subgoal-s1')));
    await tester.tap(find.byKey(const Key('milestone-subgoal-s1')));
    await tester.pump();
    // The LO row appears with the default answer "extension"; flip it.
    final loToggle = find.byKey(const Key('milestone-lo-s1/lo-print'));
    expect(loToggle, findsOneWidget);
    await tester.tap(
      find.descendant(of: loToggle, matching: find.text('core')),
    );
    await tester.pump();
    expect(
      find.text('1 core, 0 extension learning objectives'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('milestone-save')));
    await pumpUntilFound(tester, find.text('Milestone saved.'));

    final docs = harness.cosmos['milestones'].docs.values.toList();
    expect(docs, hasLength(1));
    final doc = docs.single;
    expect(doc['title'], 'Rapport 1');
    expect(doc['subgoalIds'], ['s1']);
    expect(doc['coreLoKeys'], ['s1/lo-print']);
    expect(doc['expectedDifficulty'], 'medium');
    expect(
      DateTime.parse(doc['dueAt'] as String).toLocal().day,
      _now.add(const Duration(days: 40)).toLocal().day,
    );
    // And the list on the left now shows it — with no overdue flag: the
    // report date is still ahead.
    await pumpUntilFound(tester, find.byKey(Key('milestone-row-${doc['id']}')));
    expect(find.byKey(Key('milestone-overdue-${doc['id']}')), findsNothing);

    await harness.dispose(tester);
  });

  testWidgets('an untitled milestone cannot be saved from the bottom of the '
      'editor', (tester) async {
    final harness = AppHarness(identity: teacherIdentity);
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Milestones'));
    await pumpUntilFound(tester, find.byType(MilestonesPage));
    await tester.tap(find.text('New milestone'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('milestone-due-at')),
      formatIsoDate(_now.add(const Duration(days: 40))),
    );
    await pumpUntilFound(tester, find.byKey(const Key('milestone-subgoal-s1')));
    await tester.tap(find.byKey(const Key('milestone-subgoal-s1')));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('milestone-save')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('milestone-save')));
    await pumpUntilFound(tester, find.byKey(const Key('milestone-save-error')));

    expect(
      tester.widget<Text>(find.byKey(const Key('milestone-save-error'))).data,
      'Give the milestone a title.',
    );
    expect(harness.cosmos['milestones'].docs, isEmpty);

    await harness.dispose(tester);
  });

  testWidgets('teacher generates the class\'s reports, walks the list and '
      'signs one off', (tester) async {
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: _gradedClass(),
    );
    await harness.boot(tester);

    await openReports(tester);

    // The selector shows the milestone by name. (An untitled milestone used
    // to leave this blank — #148.)
    expect(
      find.descendant(
        of: find.byKey(const Key('reports-milestone')),
        matching: find.text('Rapport 1'),
      ),
      findsOneWidget,
    );

    // Both classmates are listed, on "no data" until the run.
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kQuietUid')));
    expect(chipText(tester, kStudentUid), 'no data');

    // Narrow to the class, then run the batch.
    await tester.tap(find.byKey(const Key('reports-class-filter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('5A').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const Key('reports-generate')));
    await pumpUntil(
      tester,
      () => chipText(tester, kStudentUid) == 'justification',
      reason: 'the batch never justified Sam',
    );

    // The classmate with no belief data is skipped, not handed a 0 — and
    // cost no model call.
    expect(chipText(tester, kQuietUid), 'no data');
    expect(
      tester.widget<Text>(find.byKey(Key('reports-grade-$kQuietUid'))).data,
      '—',
    );
    expect(llm.sends, 1);
    expect(harness.cosmos['grade_proposals'].docs.keys, ['${kStudentUid}_m1']);

    // M = 50 + 50·(0.6·1 + 0.4·0.5) = 90, and P = M (#191): 90. Under the
    // old growth mix (M_start = 50, G = 0.8) this student got 86.
    expect(
      tester.widget<Text>(find.byKey(Key('reports-grade-$kStudentUid'))).data,
      '90',
    );

    // The detail pane carries the whole report.
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-detail-proposal')),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-detail-proposal')))
          .data,
      '90',
    );
    expect(find.text('Mastery now: 90.0'), findsOneWidget);
    // P = M (#191): no period-start score, no source line, no growth.
    expect(find.textContaining('period start'), findsNothing);
    expect(find.textContaining('Period start'), findsNothing);
    expect(find.textContaining('Growth'), findsNothing);
    expect(find.text('Core at level: 1 / 1'), findsOneWidget);
    expect(find.text('Extension mastered: 1 / 1'), findsOneWidget);
    expect(find.text('Demonstrated at hard: 1 / 2 mastered'), findsOneWidget);
    // The reliability line stops at the staleness counts: class 5A has no
    // lessons, so the turn tally would read "0 supervised" against every
    // name in the class, which is not a measurement (#173). It comes back
    // once the class has lessons — the timetable flow below. The counts
    // stay on the doc.
    final stored = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-detail-reliability')))
          .data,
      'Stale: ${stored['staleLoCount']} LOs '
      '(never probed: ${stored['neverProbedCount']}).',
    );
    expect(find.textContaining('Exercises this period'), findsNothing);
    expect(stored['supervisedTurns'], 0);
    expect(find.text(kJustification), findsOneWidget);
    // The model was told the number, and only the period's reports.
    final prompt = llm.sentInputs.single;
    expect(prompt, contains('"proposal":90'));
    // Nor is there a growth term or a period-start score to explain.
    expect(prompt, isNot(contains('masteryScoreStart')));
    expect(prompt, isNot(contains('"growth"')));
    expect(prompt, contains('Werkt vlot met variabelen.'));
    expect(prompt, isNot(contains('OUD RAPPORT')));
    // The shipped app's own binding, the timetable, with no lessons for
    // 5A: the supervised/home split is not a measurement, so it stays out
    // of the facts, and the contract does not ask the model to name it
    // (#160). The uncertainty signals that are real stay.
    expect(prompt, contains('"staleLearningObjectives"'));
    expect(prompt, isNot(contains('supervisedTurnsInPeriod')));
    expect(prompt, isNot(contains('homeTurnsInPeriod')));
    final contract = llm.sentInstructions.single;
    expect(contract, isNot(contains('no supervised work')));
    expect(contract, isNot(contains('where the evidence was produced')));
    expect(contract, contains('staleness'));

    // Next/prev walk the class without going back to the list.
    await tester.tap(find.byKey(const Key('reports-next')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('reports-detail-name'))).data,
      'Kim Zwijger',
    );
    await tester.tap(find.byKey(const Key('reports-previous')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('reports-detail-name'))).data,
      'Sam Student',
    );

    // Adjust for what the system cannot see, then sign.
    await tester.enterText(find.byKey(const Key('reports-adjusted')), '84');
    await tester.enterText(
      find.byKey(const Key('reports-note')),
      'Ziek in week 3.',
    );
    await tester.tap(find.byKey(const Key('reports-sign-off')));
    await pumpUntilFound(tester, find.byKey(const Key('reports-signed')));
    expect(
      tester.widget<Text>(find.byKey(const Key('reports-signed'))).data,
      contains('84/100'),
    );
    expect(chipText(tester, kStudentUid), 'signed off');
    // The signed proposal is locked: no recompute, no rewrite.
    expect(find.byKey(const Key('reports-run-one')), findsNothing);
    expect(find.byKey(const Key('reports-sign-off')), findsNothing);

    final doc = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(doc['proposal'], 90);
    expect(doc['adjustedGrade'], 84);
    expect(doc['adjustmentNote'], 'Ziek in week 3.');
    expect(doc['justification'], kJustification);
    expect(doc['signedOffAt'], isA<String>());
    for (final key in ['mStart', 'g', 'mStartSource', 'mStartInexactCount']) {
      expect(doc.containsKey(key), isFalse, reason: key);
    }
    expect(doc['formulaVersion'], GradingConstants.formulaVersion);

    // And the drawer that used to own all of this has let it go.
    await tester.tap(find.byTooltip('Students'));
    await pumpUntilFound(tester, find.byType(AccountsPage));
    await pumpUntilFound(tester, find.text('Sam Student'));
    await tester.tap(find.text('Sam Student'));
    await pumpUntilFound(tester, find.byType(StudentDetailDrawer));
    expect(find.byKey(const Key('grade-milestone')), findsNothing);
    expect(find.byKey(const Key('grade-compute')), findsNothing);

    await harness.dispose(tester);
  });

  testWidgets('a student whose belief doc predates the ratchet field is '
      'graded under §2.5\'s reading — medium, never hard — and the doc is '
      'left without a level (#164)', (tester) async {
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: {
        ..._gradedClass(),
        'lo_beliefs': [
          // Core LO: mastered, old flag set, no level on disk — the doc
          // shape from before #103 (or after an older client rewrote it,
          // #165). The formula reads it as medium: k = 1 at this medium
          // milestone, and no hard demonstration: d = 0.
          _belief(
            's1',
            'lo-print',
            alpha: 6,
            beta: 1,
            daysAgo: 5,
            highest: null,
          ),
          // Extension LO, mastered at medium: u = 1.
          _belief(
            's2',
            'lo-var',
            alpha: 5,
            beta: 1,
            daysAgo: 3,
            highest: 'medium',
          ),
        ],
      },
    );
    await harness.boot(tester);

    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(const Key('reports-class-filter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('5A').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('reports-generate')));
    await pumpUntil(
      tester,
      () => chipText(tester, kStudentUid) == 'justification',
      reason: 'the batch never justified Sam',
    );

    // M = 50 + 50·(0.6·1 + 0.4·0) = 80 = P. Had the reading gone missing
    // with the model's guess, k = 0 and P = 0; had the guess been read as
    // hard, d = 0.5 and P = 90.
    expect(
      tester.widget<Text>(find.byKey(Key('reports-grade-$kStudentUid'))).data,
      '80',
    );
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-detail-proposal')),
    );
    expect(find.text('Core at level: 1 / 1'), findsOneWidget);
    expect(find.text('Demonstrated at hard: 0 / 2 mastered'), findsOneWidget);

    // Grading is a read: the doc still carries no level, for the next
    // measured positive to set.
    final doc =
        harness.cosmos['lo_beliefs'].docs['${kStudentUid}_s1_lo-print']!;
    expect(doc.containsKey('highestPositiveDifficulty'), isFalse);

    await harness.dispose(tester);
  });

  testWidgets('the grade reads the one-way mastery stamp, not the live belief '
      '(#168): a core LO whose belief later collapsed still counts, and a doc '
      'without the stamp does not', (tester) async {
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: {
        ..._gradedClass(),
        'lo_beliefs': [
          // Core LO: the stamp fell when six answers in a row earned it, at
          // hard; two strong incidental negatives from later input() work
          // then left the stored belief at mean 0,29 (#167's pattern), and
          // the tutor no longer probes a mastered LO, so read live it would
          // stay there for good.
          _belief(
            's1',
            'lo-print',
            alpha: 2,
            beta: 5,
            daysAgo: 5,
            highest: 'hard',
          ),
          // Extension LO: (5, 1) with the old flag, no stamp — the doc an
          // old client keeps rewriting without the field (#165), before the
          // one-off reconstruction from turn_history. The live belief is no
          // fallback: reading it here would put exactly these students'
          // grades back on the belief, silently.
          _belief(
            's2',
            'lo-var',
            alpha: 5,
            beta: 1,
            daysAgo: 3,
            highest: 'medium',
            mastered: false,
          ),
        ],
      },
    );
    await harness.boot(tester);

    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(const Key('reports-class-filter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('5A').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('reports-generate')));
    await pumpUntil(
      tester,
      () => chipText(tester, kStudentUid) == 'justification',
      reason: 'the batch never justified Sam',
    );

    // k = 1 (the stamp), u = 0 (no stamp), d = 1/1: M = 50 + 50·0.4 = 70
    // = P. Read from the live belief instead, the core
    // LO fails the 0,80 bar: k = 0, M_end = 0, P = 0.
    expect(
      tester.widget<Text>(find.byKey(Key('reports-grade-$kStudentUid'))).data,
      '70',
    );
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-detail-proposal')),
    );
    expect(find.text('Mastery now: 70.0'), findsOneWidget);
    expect(find.text('Core at level: 1 / 1'), findsOneWidget);
    expect(find.text('Extension mastered: 0 / 1'), findsOneWidget);
    expect(find.text('Demonstrated at hard: 1 / 1 mastered'), findsOneWidget);

    // Grading is a read: the collapsed belief keeps its stamp and its
    // (α, β), and the formula stamps nothing onto the unstamped doc.
    final printDoc =
        harness.cosmos['lo_beliefs'].docs['${kStudentUid}_s1_lo-print']!;
    expect(printDoc['alpha'], 2);
    expect(printDoc['firstMasteredAt'], isA<String>());
    final varDoc =
        harness.cosmos['lo_beliefs'].docs['${kStudentUid}_s2_lo-var']!;
    expect(varDoc.containsKey('firstMasteredAt'), isFalse);
    final doc = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(doc['proposal'], 70);
    expect(doc['formulaVersion'], GradingConstants.formulaVersion);

    await harness.dispose(tester);
  });

  testWidgets('once the class has lessons, the justification prompt and the '
      'detail pane carry the supervised/home split again, with the '
      'oefeningen in lesson time counted as supervised (#219)', (tester) async {
    // Three days ago, in local time: a lesson of 5A from 10:50 to 11:40.
    // Sam answered once in it and once that evening; both records say home,
    // as every turn did before the timetable was the source.
    final day = DateTime.now().subtract(const Duration(days: 3));
    DateTime at(int hour, int minute) =>
        DateTime(day.year, day.month, day.day, hour, minute).toUtc();
    Map<String, dynamic> turn(DateTime when) => {
      'id': '${when.toIso8601String()}_seed',
      'type': 'turn_history',
      'uid': kStudentUid,
      'turnAt': when.toIso8601String(),
      'subgoalId': 's1',
      'questionType': 'completeCodeQuestion',
      'overallQuality': 'correct',
      'provenance': 'home',
    };
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: {
        ..._gradedClass(),
        'turn_history': [turn(at(11, 0)), turn(at(20, 0))],
        'config': [
          {
            'id': 'classes',
            'type': 'config',
            'classes': [
              {
                'name': '5A',
                'lessons': [
                  {'weekday': day.weekday, 'start': '10:50', 'end': '11:40'},
                ],
              },
            ],
          },
        ],
      },
    );
    await harness.boot(tester);

    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('reports-run-one')));
    await pumpUntilFound(tester, find.text(kJustification));
    expect(llm.sends, 1);

    // The oefening in the lesson counts as supervised, the one that
    // evening as home: the timetable reads the old records too.
    final stored = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(stored['supervisedTurns'], 1);
    expect(stored['homeTurns'], 1);
    // The pane shows the tally again, after the staleness counts: the line
    // cut short for a class without lessons (#173) is whole.
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-detail-reliability')))
          .data,
      'Stale: ${stored['staleLoCount']} LOs '
      '(never probed: ${stored['neverProbedCount']}). '
      'Exercises this period: 1 supervised, 1 at home.',
    );

    // Now the split is a measurement, so the model gets it and is asked to
    // weigh it (#160 — the same prompt that leaves it out unwired).
    final prompt = llm.sentInputs.single;
    expect(prompt, contains('"supervisedTurnsInPeriod":1'));
    expect(prompt, contains('"homeTurnsInPeriod":1'));
    expect(llm.sentInstructions.single, contains('no supervised work'));

    await harness.dispose(tester);
  });

  testWidgets('a class without lesson hours whose oefeningen all count as '
      'lesson: every oefening supervised on the doc, and neither the pane nor '
      'the prompt calls that work in the lesson (#365)', (tester) async {
    // An evening, twice, both recorded home before the tick.
    final day = DateTime.now().subtract(const Duration(days: 3));
    DateTime at(int hour) =>
        DateTime(day.year, day.month, day.day, hour).toUtc();
    Map<String, dynamic> turn(DateTime when) => {
      'id': '${when.toIso8601String()}_seed',
      'type': 'turn_history',
      'uid': kStudentUid,
      'turnAt': when.toIso8601String(),
      'subgoalId': 's1',
      'questionType': 'completeCodeQuestion',
      'overallQuality': 'correct',
      'provenance': 'home',
    };
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: {
        ..._gradedClass(),
        'turn_history': [turn(at(20)), turn(at(22))],
        'config': [
          {
            'id': 'classes',
            'type': 'config',
            'classes': [
              {'name': '5A', 'lessons': [], 'alwaysLesson': true},
            ],
          },
        ],
      },
    );
    await harness.boot(tester);

    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('reports-run-one')));
    await pumpUntilFound(tester, find.text(kJustification));

    // Both count as lesson: the class says so.
    final stored = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(stored['supervisedTurns'], 2);
    expect(stored['homeTurns'], 0);
    // The pane says what the class is, not "2 supervised".
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-detail-reliability')))
          .data,
      'Stale: ${stored['staleLoCount']} LOs '
      '(never probed: ${stored['neverProbedCount']}). '
      'Class without lesson hours: everything counts as lesson.',
    );
    expect(find.textContaining('supervised'), findsNothing);
    // The split is set, not measured: the model does not get it.
    final prompt = llm.sentInputs.single;
    expect(prompt, isNot(contains('supervisedTurnsInPeriod')));
    expect(prompt, isNot(contains('homeTurnsInPeriod')));
    expect(llm.sentInstructions.single, isNot(contains('no supervised work')));

    await harness.dispose(tester);
  });

  testWidgets('in Dutch the tally counts oefeningen, the word the teacher '
      'uses for them (#200)', (tester) async {
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: _gradedClass(),
      supervision: const _Wired(),
      // The language the teacher picked on the Options page last time.
      prefs: {'app_locale': 'nl'},
    );
    await harness.boot(tester);

    await openReports(tester, tooltip: 'Rapporten');
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('reports-run-one')));
    await pumpUntilFound(tester, find.text(kJustification));

    final stored = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-detail-reliability')))
          .data,
      'Verouderd: ${stored['staleLoCount']} leerdoelen '
      '(nooit bevraagd: ${stored['neverProbedCount']}). '
      'Oefeningen deze periode: ${stored['supervisedTurns']} onder toezicht, '
      '${stored['homeTurns']} thuis.',
    );
    expect(find.textContaining('Beurten'), findsNothing);

    await harness.dispose(tester);
  });

  testWidgets('teacher rewrites the justification; a recompute keeps the text '
      'and flags it stale, and a signed report can still be rewritten', (
    tester,
  ) async {
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: _gradedClass(),
    );
    await harness.boot(tester);

    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await tester.pump();

    // One student from the detail pane: compute + one model call.
    await tester.tap(find.byKey(const Key('reports-run-one')));
    await pumpUntilFound(tester, find.text(kJustification));
    expect(llm.sends, 1);

    // The model wrote a first draft; the prose is the teacher's (#149).
    const own = 'Sam legde de lus zelf uit tijdens de les.';
    await tapInDetail(tester, const Key('reports-justification-edit'));
    expect(
      tester
          .widget<TextField>(
            find.byKey(const Key('reports-justification-field')),
          )
          .controller!
          .text,
      kJustification,
    );
    await tester.enterText(
      find.byKey(const Key('reports-justification-field')),
      own,
    );
    await tapInDetail(tester, const Key('reports-justification-save'));
    await pumpUntilFound(tester, find.text(own));
    expect(find.text(kJustification), findsNothing);
    expect(
      find.byKey(const Key('reports-justification-edited')),
      findsOneWidget,
    );

    var doc = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(doc['justification'], own);
    expect(doc['justificationSource'], 'edited');
    expect(doc['justificationEditedAt'], isA<String>());
    // Prose only (PUNTENFORMULE §3.3): the number did not move.
    expect(doc['proposal'], 90);

    // Now the evidence moves under the text — upward, the only direction
    // new evidence can move a grade since #168: Sam demonstrates the
    // extension LO at hard, so d = 1 and P = M = 100. AI
    // prose would be dropped here; the teacher's survives, flagged for
    // rereading — and costs no second model call.
    harness.cosmos['lo_beliefs'].upsert(
      _belief('s2', 'lo-var', alpha: 6, beta: 1, daysAgo: 1, highest: 'hard'),
    );
    await tester.tap(find.byKey(const Key('reports-run-one')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-justification-stale')),
    );
    expect(find.text(own), findsOneWidget);
    expect(llm.sends, 1);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-detail-proposal')))
          .data,
      '100',
    );
    doc = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(doc['proposal'], 100);
    expect(doc['justification'], own);
    expect(doc['justificationStale'], true);

    // Sign off, then rewrite after a conversation with the student: §5
    // freezes the grade, not the sentence explaining it.
    await tester.enterText(find.byKey(const Key('reports-adjusted')), '95');
    await tapInDetail(tester, const Key('reports-sign-off'));
    await pumpUntilFound(tester, find.byKey(const Key('reports-signed')));

    const afterTalk = 'Na ons gesprek: Sam had de opdracht wel begrepen.';
    await tapInDetail(tester, const Key('reports-justification-edit'));
    await tester.enterText(
      find.byKey(const Key('reports-justification-field')),
      afterTalk,
    );
    await tapInDetail(tester, const Key('reports-justification-save'));
    await pumpUntilFound(tester, find.text(afterTalk));

    doc = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(doc['justification'], afterTalk);
    expect(doc['signedOffAt'], isA<String>());
    expect(doc['adjustedGrade'], 95);
    expect(doc['proposal'], 100);
    // The signed report is still locked against a recompute.
    expect(find.byKey(const Key('reports-run-one')), findsNothing);

    await harness.dispose(tester);
  });

  testWidgets('"Recompute" on a settled grade rewrites the AI justification '
      'and says the number did not move; a teacher-written text stays', (
    tester,
  ) async {
    const second =
        'Sam beheerst de kern en gebruikt variabelen nu zonder aarzelen.';
    final llm = ScriptedLlm([kJustification, second]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: _gradedClass(),
    );
    await harness.boot(tester);

    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await tester.pump();

    // The first compute: a number, one model call, and nothing to compare
    // the number against yet.
    await tester.tap(find.byKey(const Key('reports-run-one')));
    await pumpUntilFound(tester, find.text(kJustification));
    expect(llm.sends, 1);
    expect(find.byKey(const Key('reports-recompute-unchanged')), findsNothing);

    // Nothing moved. Before #166 this press was a no-op with no feedback:
    // same number → the AI text was kept → `runOne` returned before the
    // model was asked → the pane looked exactly as it did.
    await tapInDetail(tester, const Key('reports-run-one'));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-recompute-unchanged')),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-recompute-unchanged')))
          .data,
      'The grade did not change: 90/100. The justification was rewritten.',
    );
    expect(find.text(second), findsOneWidget);
    expect(find.text(kJustification), findsNothing);
    expect(llm.sends, 2);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-detail-proposal')))
          .data,
      '90',
    );
    var doc = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(doc['proposal'], 90);
    expect(doc['justification'], second);
    expect(doc['justificationSource'], 'ai');

    // The teacher rewrites it. The notice was about that recompute, and
    // goes with the next thing that happens to the row.
    const own = 'Sam legde de lus zelf uit tijdens de les.';
    await tapInDetail(tester, const Key('reports-justification-edit'));
    await tester.enterText(
      find.byKey(const Key('reports-justification-field')),
      own,
    );
    await tapInDetail(tester, const Key('reports-justification-save'));
    await pumpUntilFound(tester, find.text(own));
    expect(find.byKey(const Key('reports-recompute-unchanged')), findsNothing);

    // Recompute again: the number still stands and the text is the
    // teacher's (#149) — no model call, and the notice says which.
    await tapInDetail(tester, const Key('reports-run-one'));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-recompute-unchanged')),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const Key('reports-recompute-unchanged')))
          .data,
      'The grade did not change: 90/100. Your own text stays as it is.',
    );
    expect(find.text(own), findsOneWidget);
    expect(llm.sends, 2);
    expect(llm.remaining, 0);
    doc = harness.cosmos['grade_proposals'].docs['${kStudentUid}_m1']!;
    expect(doc['justification'], own);
    expect(doc['justificationSource'], 'edited');

    // Once the number does move there is nothing to announce: the new grade
    // is the feedback (the extension LO demonstrated at hard: d = 1,
    // P = M = 100, as in the rewrite flow above), and the
    // teacher's text is flagged for rereading.
    harness.cosmos['lo_beliefs'].upsert(
      _belief('s2', 'lo-var', alpha: 6, beta: 1, daysAgo: 1, highest: 'hard'),
    );
    await tapInDetail(tester, const Key('reports-run-one'));
    await pumpUntil(
      tester,
      () =>
          tester
              .widget<Text>(find.byKey(const Key('reports-detail-proposal')))
              .data ==
          '100',
      reason: 'the recompute never moved the grade',
    );
    expect(find.byKey(const Key('reports-recompute-unchanged')), findsNothing);
    expect(
      find.byKey(const Key('reports-justification-stale')),
      findsOneWidget,
    );
    expect(llm.sends, 2);

    await harness.dispose(tester);
  });

  testWidgets('nothing reaches a student until the milestone is released, and '
      'a later rewrite republishes the same doc', (tester) async {
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: _gradedClass(),
    );
    await harness.boot(tester);

    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(const Key('reports-generate')));
    await pumpUntil(
      tester,
      () => chipText(tester, kStudentUid) == 'justification',
      reason: 'the batch never justified Sam',
    );

    // Sign Sam off — and nothing a student can read exists yet: release is
    // its own action, pressed once for the whole milestone.
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-detail-proposal')),
    );
    await tester.enterText(find.byKey(const Key('reports-adjusted')), '84');
    await tester.enterText(
      find.byKey(const Key('reports-note')),
      'Ziek in week 3.',
    );
    await tapInDetail(tester, const Key('reports-sign-off'));
    await pumpUntilFound(tester, find.byKey(const Key('reports-signed')));
    expect(harness.cosmos['reports'].docs, isEmpty);
    expect(find.byKey(const Key('reports-published')), findsNothing);
    expect(find.byKey(Key('reports-published-$kStudentUid')), findsNothing);

    // The dialog guards an irreversible, class-visible action: cancelling
    // publishes nothing.
    await tester.tap(find.byKey(const Key('reports-release')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-release-cancel')),
    );
    await tester.tap(find.byKey(const Key('reports-release-cancel')));
    await pumpUntilGone(
      tester,
      find.byKey(const Key('reports-release-cancel')),
    );
    expect(harness.cosmos['reports'].docs, isEmpty);

    // Release the milestone.
    await tester.tap(find.byKey(const Key('reports-release')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-release-confirm')),
    );
    await tester.tap(find.byKey(const Key('reports-release-confirm')));
    await pumpUntilFound(tester, find.byKey(const Key('reports-published')));
    expect(find.byKey(Key('reports-published-$kStudentUid')), findsOneWidget);

    // Exactly one doc: the classmate with no data in the period has nothing
    // signed, so they are not published at all.
    final published = harness.cosmos['reports'].docs;
    expect(published.keys, ['${kStudentUid}_m1']);
    final report = published['${kStudentUid}_m1']!;
    expect(report['type'], 'report');
    expect(report['uid'], kStudentUid);
    expect(report['milestoneId'], 'm1');
    expect(report['milestoneTitle'], 'Rapport 1');
    // The teacher's number, their note, and the prose as published.
    expect(report['grade'], 84);
    expect(report['note'], 'Ziek in week 3.');
    expect(report['justification'], kJustification);
    // The breakdown a student may recompute, and when it was measured.
    expect(report['formulaVersion'], GradingConstants.formulaVersion);
    expect(report['mEnd'], 90);
    expect(report.containsKey('mStart'), isFalse);
    expect(report.containsKey('g'), isFalse);
    expect(report['coreCounted'], 1);
    expect(report['coreTotal'], 1);
    expect(report['extensionMastered'], 1);
    expect(report['extensionTotal'], 1);
    expect(report['expectedDifficulty'], 'medium');
    expect(report['computedAt'], isA<String>());
    final publishedAt = report['publishedAt'] as String;
    // What a student's own page must never carry (#150): the turn tally
    // reads as surveillance, the staleness counts as an accusation.
    for (final key in const [
      'supervisedTurns',
      'homeTurns',
      'staleLoCount',
      'neverProbedCount',
    ]) {
      expect(
        report.containsKey(key),
        isFalse,
        reason: '$key must not reach the published report',
      );
    }

    // PUNTENFORMULE §5 freezes the grade, not the sentence explaining it, so
    // a rewrite after release is a republish: the same doc, overwritten with
    // a fresh updatedAt and no revision history. Let the wall clock move
    // first, so "republished later" is a real comparison.
    await tester.pump(const Duration(milliseconds: 50));
    const afterTalk = 'Na ons gesprek: Sam had de opdracht wel begrepen.';
    await tapInDetail(tester, const Key('reports-justification-edit'));
    await tester.enterText(
      find.byKey(const Key('reports-justification-field')),
      afterTalk,
    );
    await tapInDetail(tester, const Key('reports-justification-save'));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-published-revised')),
    );

    final revised = harness.cosmos['reports'].docs;
    expect(revised.keys, ['${kStudentUid}_m1'], reason: 'no revision history');
    final after = revised['${kStudentUid}_m1']!;
    expect(after['justification'], afterTalk);
    expect(
      after['publishedAt'],
      publishedAt,
      reason: 'still the first release',
    );
    expect(
      DateTime.parse(after['updatedAt'] as String)
          .isAfter(DateTime.parse(publishedAt)),
      isTrue,
    );
    // Prose only: the signed number did not move.
    expect(after['grade'], 84);

    await harness.dispose(tester);
  });

  testWidgets('release on an account without a `reports` container names the '
      'container, and works once it is created (#170)', (tester) async {
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: _gradedClass(),
    );
    await harness.boot(tester);
    // The live deployment's state when this was reported: every other
    // container exists, `reports` was never created. It goes through the
    // real REST client, which is where the 404 used to be misread.
    final missing = UnprovisionedCosmos('reports');
    harness.cosmos.route('reports', missing.container);

    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(const Key('reports-generate')));
    await pumpUntil(
      tester,
      () => chipText(tester, kStudentUid) == 'justification',
      reason: 'the batch never justified Sam',
    );
    await tester.tap(find.byKey(Key('reports-row-$kStudentUid')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-detail-proposal')),
    );
    await tapInDetail(tester, const Key('reports-sign-off'));
    await pumpUntilFound(tester, find.byKey(const Key('reports-signed')));

    await tester.tap(find.byKey(const Key('reports-release')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-release-confirm')),
    );
    await tester.tap(find.byKey(const Key('reports-release-confirm')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-release-error')),
    );
    // The failure lands while the confirm dialog is still fading out. Let it
    // leave before the second attempt below: otherwise that attempt's
    // "confirm is there" can be answered by the leaving button, and on a
    // slow runner the new dialog and the leaving one are both in the tree
    // when the test taps confirm (two matches, the CI failure on PR #196).
    await pumpUntilGone(
      tester,
      find.byKey(const Key('reports-release-confirm')),
    );

    // The teacher reads what is wrong and what to do about it — not a
    // gateway dump that looks like a missing document.
    expect(
      tester.widget<Text>(find.byKey(const Key('reports-release-error'))).data,
      'Releasing failed: CosmosException(404 ContainerNotFound): Container '
      '"reports" does not exist in Cosmos database "python-tutor". Create it '
      'with the partition key listed in README step 3.',
    );
    // It failed on the read, before anything was sent to be written.
    expect(missing.writes, isEmpty);
    expect(find.byKey(Key('reports-published-$kStudentUid')), findsNothing);
    // The signed-off proposal is untouched, so a retry has what it needs.
    expect(
      harness
          .cosmos['grade_proposals']
          .docs['${kStudentUid}_m1']!['signedOffAt'],
      isNotNull,
    );

    // Create the container and press release again: no restart, no new
    // sign-off.
    harness.cosmos.route('reports', null);
    await tester.tap(find.byKey(const Key('reports-release')));
    await pumpUntilFound(
      tester,
      find.byKey(const Key('reports-release-confirm')),
    );
    await tester.tap(find.byKey(const Key('reports-release-confirm')));
    await pumpUntilFound(
      tester,
      find.byKey(Key('reports-published-$kStudentUid')),
    );
    expect(find.byKey(const Key('reports-release-error')), findsNothing);
    expect(harness.cosmos['reports'].docs.keys, ['${kStudentUid}_m1']);

    await harness.dispose(tester);
  });

  testWidgets('a milestone whose report date has passed with no reports is '
      'flagged on the Milestones page', (tester) async {
    final llm = ScriptedLlm([kJustification]);
    final harness = AppHarness(
      identity: teacherIdentity,
      llm: llm,
      extraDocs: {
        ..._gradedClass(),
        'milestones': [_milestone(dueInDays: -2)],
      },
    );
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Milestones'));
    await pumpUntilFound(tester, find.byType(MilestonesPage));
    await pumpUntilFound(tester, find.byKey(const Key('milestone-overdue-m1')));

    // Generating the reports answers the nudge, and it clears on the poll.
    await openReports(tester);
    await pumpUntilFound(tester, find.byKey(Key('reports-row-$kStudentUid')));
    await tester.tap(find.byKey(const Key('reports-generate')));
    await pumpUntil(
      tester,
      () => chipText(tester, kStudentUid) == 'justification',
      reason: 'the batch never justified Sam',
    );

    await tester.tap(find.byTooltip('Milestones'));
    await pumpUntilFound(tester, find.byType(MilestonesPage));
    await pumpUntilGone(tester, find.byKey(const Key('milestone-overdue-m1')));

    await harness.dispose(tester);
  });

  testWidgets('a student has no Milestones or Reports entry and no grade '
      'anywhere', (tester) async {
    final harness = AppHarness(
      extraDocs: {
        'milestones': [_milestone()],
      },
    );
    await harness.boot(tester);
    expect(find.byTooltip('Milestones'), findsNothing);
    expect(find.byTooltip('Reports'), findsNothing);
    expect(find.byTooltip('Students'), findsNothing);
    await harness.dispose(tester);
  });
}
