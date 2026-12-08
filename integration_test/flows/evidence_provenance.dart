// End-to-end (#100, #219): the weight a graded answer adds to a belief
// depends on when the student answered. The app's own binding is the
// timetable: an answer in a lesson of the student's class (#218), 10 minutes
// before and after included, is supervised, and a strong-positive at medium
// moves α by 2.0 × s (PUNTENFORMULE §2.7); outside the lessons, or for a
// class without lessons, it moves α by 2.0 and the turn is recorded as home
// work. Both facts land in Cosmos: the `turn_history` doc names the
// provenance and the `lo_beliefs` doc carries the weighted α. A class
// without lesson hours whose oefeningen all count as lesson (#365) makes
// every answer supervised, at any moment.
//
// Real app, real navigation, real practice view and editor, real
// TutorService → conductor → belief math → Cosmos services, and the real
// timetable source over the seeded `config/classes` doc and the student's
// account. Only the model is scripted (`ScriptedLlm`, raw assistant text
// through the production parser) and, in the first test, a registry that
// has every student in session — the seam itself.
//
// Run (all flows, one app process — see app_test.dart):
//   flutter test integration_test -d windows
// Run just this flow:
//   flutter test integration_test/flows/evidence_provenance.dart -d windows

import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/session/modes/explain_view.dart';
import 'package:ai_tutor_python/features/session/modes/practice_view.dart';
import 'package:ai_tutor_python/services/classes/school_class.dart';
import 'package:ai_tutor_python/services/supervision/supervision_source.dart';
import 'package:ai_tutor_python/services/tutor/policy_constants.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/app_harness.dart';
import '../harness/scripted_llm.dart';
import '../harness/seed.dart';

/// A registry that has every student in session, and remembers who it was
/// asked about.
class _InSession extends SupervisionSource {
  final List<({String uid, DateTime at})> asked = [];

  @override
  bool isWiredFor(String className) => true;

  @override
  Future<EvidenceProvenance> provenanceFor({
    required String uid,
    required DateTime at,
  }) async {
    asked.add((uid: uid, at: at));
    return EvidenceProvenance.supervised;
  }
}

const String kExercise = 'naam = ___\nprint("Hallo, " + naam)';
const String kNextExercise = 'stad = ___\nprint("Welkom in " + stad)';

/// The student in class 6TEST, and the class's lessons: one on [weekday]
/// from [start] to [end] minutes after local midnight.
Map<String, List<Map<String, dynamic>>> classWithLesson({
  required int weekday,
  required int start,
  required int end,
}) {
  return {
    'accounts': [
      {...accountDoc(studentIdentity), 'className': '6TEST'},
    ],
    'config': [
      {
        'id': 'classes',
        'type': 'config',
        'classes': [
          {
            'name': '6TEST',
            'lessons': [
              {
                'weekday': weekday,
                'start': formatClockMinute(start),
                'end': formatClockMinute(end),
              },
            ],
          },
        ],
      },
    ],
  };
}

/// The student in class 6TEST, a class without lesson hours whose
/// oefeningen all count as work in the lesson (#365). [lessons] stays
/// stored but no longer counts.
Map<String, List<Map<String, dynamic>>> classWithoutLessonHours({
  List<Map<String, dynamic>> lessons = const [],
}) => {
  'accounts': [
    {...accountDoc(studentIdentity), 'className': '6TEST'},
  ],
  'config': [
    {
      'id': 'classes',
      'type': 'config',
      'classes': [
        {'name': '6TEST', 'lessons': lessons, 'alwaysLesson': true},
      ],
    },
  ],
};

/// One graded turn: the exercise on mount, the grade for the submitted code
/// (a clean strong positive on the seeded LO), and the exercise the app asks
/// for next so the script is never exhausted mid-flow.
List<String> gradedTurnScript() => [
  completeCodeReply(text: 'Vul de naam in.', code: kExercise),
  codeFeedbackReply(
    text: 'Helemaal juist.',
    quality: 'correct',
    loSignals: const [
      {
        'subgoalId': 's1',
        'loId': 'lo-print',
        'signal': 'positive',
        'strength': 'strong',
      },
    ],
  ),
  completeCodeReply(text: 'Nu de stad.', code: kNextExercise),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// The text actually rendered in the practice editor.
  String editorText(WidgetTester tester) =>
      (tester.widget<CodeField>(find.byType(CodeField)).controller).text;

  /// Boots, reaches the practice editor with the first exercise loaded, and
  /// sends that code to the tutor — the moment the grade is integrated.
  Future<void> answerOnce(WidgetTester tester, AppHarness harness) async {
    await harness.boot(tester);

    await tester.tap(find.byTooltip('Learning path'));
    await pumpUntilFound(tester, find.byType(LeerpadPage));
    await tester.tap(find.text('Continue'));
    await pumpUntilFound(tester, find.byType(ExplainView));
    await tester.tap(find.text('Try it yourself'));
    await pumpUntilFound(tester, find.byType(PracticeView));
    await pumpUntil(
      tester,
      () => editorText(tester) == kExercise,
      timeout: const Duration(seconds: 30),
      reason: 'the exercise never reached the editor',
    );

    await tester.tap(find.byTooltip('Send to tutor'));
    await pumpUntil(
      tester,
      () => harness.cosmos['turn_history'].docs.isNotEmpty,
      timeout: const Duration(seconds: 30),
      reason: 'no turn was recorded after the code was sent',
    );
    // The grade was integrated and the app moved on to the next exercise.
    await pumpUntil(
      tester,
      () => editorText(tester) == kNextExercise,
      timeout: const Duration(seconds: 30),
      reason: 'the next exercise never reached the editor',
    );
  }

  Map<String, dynamic> singleTurn(AppHarness harness) =>
      harness.cosmos['turn_history'].docs.values.single;

  Map<String, dynamic> singleBelief(AppHarness harness) =>
      harness.cosmos['lo_beliefs'].docs.values.single;

  double appliedAlpha(Map<String, dynamic> turn) {
    final applied = (turn['appliedSignals'] as List).cast<Map>();
    expect(applied, hasLength(1));
    expect(applied.single['loId'], 'lo-print');
    return (applied.single['alphaDelta'] as num).toDouble();
  }

  testWidgets('an answer given in a supervised session is recorded as such '
      'and weighted by the supervised factor', (tester) async {
    final registry = _InSession();
    final harness = AppHarness(
      llm: ScriptedLlm(gradedTurnScript()),
      supervision: registry,
    );
    await answerOnce(tester, harness);

    // The registry was asked about this student, not about the class.
    expect(registry.asked.map((q) => q.uid), [kStudentUid]);

    const s = PolicyConstants.supervisedWeightFactor;
    final turn = singleTurn(harness);
    expect(turn['provenance'], 'supervised');
    // strong (2.0) × medium (1.0) × s
    expect(appliedAlpha(turn), closeTo(2.0 * s, 1e-9));

    final belief = singleBelief(harness);
    expect(belief['loId'], 'lo-print');
    expect(belief['alpha'], closeTo(PolicyConstants.prior + 2.0 * s, 1e-9));
    expect(belief['beta'], closeTo(PolicyConstants.prior, 1e-9));

    await harness.dispose(tester);
  });

  testWidgets('without lessons for the student\'s class the same answer is '
      'home work at the unit weight', (tester) async {
    final harness = AppHarness(llm: ScriptedLlm(gradedTurnScript()));
    await answerOnce(tester, harness);

    final turn = singleTurn(harness);
    expect(turn['provenance'], 'home');
    expect(appliedAlpha(turn), closeTo(2.0, 1e-9));

    final belief = singleBelief(harness);
    expect(belief['alpha'], closeTo(PolicyConstants.prior + 2.0, 1e-9));

    await harness.dispose(tester);
  });

  testWidgets('the timetable: an answer during a lesson of the student\'s '
      'class is supervised and weighted by the supervised factor (#219)', (
    tester,
  ) async {
    // A lesson of the class around this very moment, in local time.
    final now = DateTime.now();
    final minute = now.hour * 60 + now.minute;
    final harness = AppHarness(
      llm: ScriptedLlm(gradedTurnScript()),
      extraDocs: classWithLesson(
        weekday: now.weekday,
        start: minute < 60 ? 0 : minute - 60,
        end: minute > 23 * 60 - 1 ? 23 * 60 + 59 : minute + 60,
      ),
    );
    await answerOnce(tester, harness);

    const s = PolicyConstants.supervisedWeightFactor;
    final turn = singleTurn(harness);
    expect(turn['provenance'], 'supervised');
    expect(appliedAlpha(turn), closeTo(2.0 * s, 1e-9));

    final belief = singleBelief(harness);
    expect(belief['alpha'], closeTo(PolicyConstants.prior + 2.0 * s, 1e-9));
    expect(belief['beta'], closeTo(PolicyConstants.prior, 1e-9));

    await harness.dispose(tester);
  });

  testWidgets('the timetable: an answer outside the lessons of the class is '
      'home work at the unit weight (#219)', (tester) async {
    // The class's one lesson is the day after tomorrow, all day.
    final dayAfterTomorrow = (DateTime.now().weekday + 1) % 7 + 1;
    final harness = AppHarness(
      llm: ScriptedLlm(gradedTurnScript()),
      extraDocs: classWithLesson(
        weekday: dayAfterTomorrow,
        start: 0,
        end: 23 * 60 + 59,
      ),
    );
    await answerOnce(tester, harness);

    final turn = singleTurn(harness);
    expect(turn['provenance'], 'home');
    expect(appliedAlpha(turn), closeTo(2.0, 1e-9));

    final belief = singleBelief(harness);
    expect(belief['alpha'], closeTo(PolicyConstants.prior + 2.0, 1e-9));

    await harness.dispose(tester);
  });

  testWidgets('a class without lesson hours whose oefeningen all count as '
      'lesson: the answer is supervised at any moment and weighted by the '
      'supervised factor (#365)', (tester) async {
    // Its one stored lesson is the day after tomorrow: it no longer counts.
    final dayAfterTomorrow = (DateTime.now().weekday + 1) % 7 + 1;
    final harness = AppHarness(
      llm: ScriptedLlm(gradedTurnScript()),
      extraDocs: classWithoutLessonHours(
        lessons: [
          {'weekday': dayAfterTomorrow, 'start': '00:00', 'end': '23:59'},
        ],
      ),
    );
    await answerOnce(tester, harness);

    const s = PolicyConstants.supervisedWeightFactor;
    final turn = singleTurn(harness);
    expect(turn['provenance'], 'supervised');
    expect(appliedAlpha(turn), closeTo(2.0 * s, 1e-9));

    final belief = singleBelief(harness);
    expect(belief['alpha'], closeTo(PolicyConstants.prior + 2.0 * s, 1e-9));
    expect(belief['beta'], closeTo(PolicyConstants.prior, 1e-9));

    await harness.dispose(tester);
  });
}
