// #165: every `turn_history` doc says which build wrote it, so a laptop that
// has fallen behind — and whose `toMap`s therefore drop the fields newer
// builds added, on every write — shows in the audit trail instead of having
// to be inferred from the shape of the belief docs it leaves behind.

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/services/student_state/turn_history_service.dart';
import 'package:ai_tutor_python/services/student_state/turn_record.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/in_memory_cosmos.dart';

PersistedTurnRecord _record({String? clientVersion}) => PersistedTurnRecord(
  id: 't1',
  turnAt: DateTime.utc(2026, 9, 23, 8, 33),
  subgoalId: 's1',
  targetLOIds: const ['lo1'],
  questionType: 'completeCodeQuestion',
  difficulty: QuestionDifficulty.medium,
  isFollowUp: false,
  chainDepth: 0,
  selectionReason: null,
  overallQuality: AnswerQuality.correct,
  loSignals: const [],
  hadFallback: false,
  appliedSignals: const [],
  calibrationBefore: QuestionDifficulty.medium,
  calibrationAfter: QuestionDifficulty.medium,
  subgoalProgressAfter: 0.0,
  loStatusAfter: const [],
  subgoalAdvanced: false,
  clientVersion: clientVersion,
);

void main() {
  late InMemoryCosmos store;

  TurnHistoryService service({String? clientVersion}) => TurnHistoryService(
    container: store.container,
    getUid: () => 'u1',
    clientVersion: clientVersion,
  );

  setUp(() => store = InMemoryCosmos());

  test(
    'a graded turn is written with the version its record carries',
    () async {
      await service(clientVersion: '2.5.0+22')
          .append(_record(clientVersion: '2.5.0+22'));

      final doc = store.docs.values.single;
      expect(doc['clientVersion'], '2.5.0+22');
      expect(doc['uid'], 'u1');
    },
  );

  test("an audit stub carries the service's own version", () async {
    await service(clientVersion: '2.5.0+22').appendAudit(
      subgoalId: 's1',
      event: TurnSignalEvent.of(TurnSignalEventKind.emptyObjectivesBlock),
      at: DateTime.utc(2026, 9, 23, 8, 33),
    );

    final doc = store.docs.values.single;
    expect(doc['clientVersion'], '2.5.0+22');
    expect(doc['questionType'], '', reason: 'still the audit stub shape');
    expect((doc['signalEvents'] as List), hasLength(1));
  });

  test('with no version known, nothing is written for it', () async {
    await service().appendAudit(
      subgoalId: 's1',
      event: TurnSignalEvent.of(TurnSignalEventKind.emptyObjectivesBlock),
    );
    await service().append(_record());

    for (final doc in store.docs.values) {
      expect(doc.containsKey('clientVersion'), isFalse);
    }
  });

  test('listQuestionIdsFor names the bank questions the student answered on '
      'one subgoal (#186)', () async {
    Map<String, dynamic> doc(
      String id, {
      String uid = 'u1',
      String subgoalId = 's1',
      String? questionId,
    }) => {
      'id': id,
      'type': 'turn_history',
      'uid': uid,
      'subgoalId': subgoalId,
      'questionType': 'mcQuestion',
      'questionId': ?questionId,
    };
    store = InMemoryCosmos([
      doc('t1', questionId: 's1_a'),
      doc('t2', questionId: 's1_b'),
      doc('t3'),
      doc('t4', subgoalId: 's0', questionId: 's0_c'),
      doc('t5', uid: 'u2', questionId: 's1_d'),
    ]);

    expect(await service().listQuestionIdsFor('s1'), {'s1_a', 's1_b'});
    expect(await service().listQuestionIdsFor('s0'), {'s0_c'});
    expect(await service().listQuestionIdsFor('s9'), isEmpty);

    final signedOut = TurnHistoryService(
      container: store.container,
      getUid: () => null,
    );
    expect(await signedOut.listQuestionIdsFor('s1'), isEmpty);
  });

  test('listAskedLoIds names the LO of every question on one subgoal, oldest '
      'first, without follow-ups and audit stubs (#399)', () async {
    Map<String, dynamic> doc(
      String id, {
      required int minute,
      String uid = 'u1',
      String subgoalId = 's1',
      List<String> los = const ['a'],
      bool isFollowUp = false,
    }) => {
      'id': id,
      'type': 'turn_history',
      'uid': uid,
      'subgoalId': subgoalId,
      'turnAt': DateTime.utc(2026, 12, 1, 9, minute).toIso8601String(),
      'targetLOIds': los,
      'isFollowUp': isFollowUp,
    };
    store = InMemoryCosmos([
      doc('t4', minute: 4, los: ['c']),
      doc('t1', minute: 1),
      doc('t2', minute: 2, isFollowUp: true),
      doc('t3', minute: 3, los: ['b']),
      doc('audit', minute: 5, los: const []),
      doc('other-subgoal', minute: 6, subgoalId: 's0'),
      doc('other-student', minute: 7, uid: 'u2'),
    ]);

    expect(await service().listAskedLoIds('s1'), ['a', 'b', 'c']);
    expect(await service().listAskedLoIds('s9'), isEmpty);
    final signedOut = TurnHistoryService(
      container: store.container,
      getUid: () => null,
    );
    expect(await signedOut.listAskedLoIds('s1'), isEmpty);
  });

  test('listSubgoalSince reads one student\'s records on one subgoal from a '
      'moment on, audit records included, oldest first (#107)', () async {
    Map<String, dynamic> doc(
      String id,
      String turnAt, {
      String uid = 'u1',
      String subgoalId = 's1',
      String questionType = 'mcQuestion',
    }) => {
      'id': id,
      'type': 'turn_history',
      'uid': uid,
      'subgoalId': subgoalId,
      'turnAt': turnAt,
      'questionType': questionType,
      'targetLOIds': ['lo1'],
      'appliedSignals': [
        {'subgoalId': subgoalId, 'loId': 'lo1', 'alphaDelta': 2.0},
      ],
    };
    store = InMemoryCosmos([
      doc('late', '2026-10-03T09:00:00.000Z'),
      doc('early', '2026-10-01T09:00:00.000Z'),
      doc('audit', '2026-10-02T09:00:00.000Z', questionType: ''),
      doc('before', '2026-09-01T09:00:00.000Z'),
      doc('other-student', '2026-10-02T09:00:00.000Z', uid: 'u2'),
      doc('other-subgoal', '2026-10-02T09:00:00.000Z', subgoalId: 's0'),
    ]);

    final records = await service().listSubgoalSince(
      'u1',
      's1',
      from: DateTime.utc(2026, 9, 15),
    );

    expect(records.map((r) => r.id), ['early', 'audit', 'late']);
    expect(records.first.appliedSignals.single.alphaDelta, 2.0);
    expect(records.first.targetLOIds, ['lo1']);
  });

  test('listSince reads the records of one student on every subgoal from a '
      'moment on, audit records included, oldest first, with what the '
      'no-progress check reads (#229, #385)', () async {
    Map<String, dynamic> doc(
      String id,
      String turnAt, {
      String uid = 'u1',
      String subgoalId = 's1',
      String questionType = 'completeCodeQuestion',
      Map<String, dynamic> extra = const {},
    }) => {
      'id': id,
      'type': 'turn_history',
      'uid': uid,
      'subgoalId': subgoalId,
      'turnAt': turnAt,
      'questionType': questionType,
      'targetLOIds': ['lo1'],
      'isFollowUp': true,
      'isWarmUp': true,
      'overallQuality': 'partial',
      'calibrationAfter': 'hard',
      'loStatusAfter': [
        {'loId': 'lo1', 'mean': 0.69, 'evidence': 8.0, 'mastered': true},
      ],
      'subgoalAdvanced': true,
      'signalEvents': [
        {'kind': 'noProgress', 'severity': 'strong'},
      ],
      ...extra,
    };
    store = InMemoryCosmos([
      doc('late', '2026-10-02T11:00:00.000Z', extra: {'questionFlawed': true}),
      doc(
        'early',
        '2026-10-02T09:30:00.000Z',
        subgoalId: 's0',
        extra: {'keyDisputed': true, 'keyPicked': true},
      ),
      doc('audit', '2026-10-02T10:00:00.000Z', questionType: ''),
      doc('before', '2026-10-02T08:59:00.000Z'),
      doc('other-student', '2026-10-02T10:00:00.000Z', uid: 'u2'),
    ]);

    final records = await service().listSince(
      'u1',
      from: DateTime.utc(2026, 10, 2, 9),
    );

    expect(records.map((r) => r.id), ['early', 'audit', 'late']);
    final r = records.last;
    expect(r.subgoalId, 's1');
    expect(r.targetLOIds, ['lo1']);
    expect(r.isFollowUp, isTrue);
    expect(r.isWarmUp, isTrue);
    expect(r.overallQuality, AnswerQuality.partial);
    expect(r.calibrationAfter, QuestionDifficulty.hard);
    expect(r.loStatusAfter.single.mean, 0.69);
    expect(r.loStatusAfter.single.mastered, isTrue);
    expect(r.subgoalAdvanced, isTrue);
    expect(r.signalEvents.single.kind, TurnSignalEventKind.noProgress);
    // Whether the question had a fault (#374): such an answer is not read.
    expect(r.questionFlawed, isTrue);
    expect(r.keyPicked, isFalse);
    expect(records.first.keyPicked, isTrue);
    expect(records.first.questionFlawed, isFalse);
  });

  // #342: the evaluation tooling marks an oefening as not counting with a
  // field the app does not know (`excluded`, `evaluate.py markeer`). The
  // only place the app writes an existing record again is the teacher's
  // acknowledgement; it must keep the marking, or the next replay counts
  // the answer once more.
  test('acknowledgeAllFor keeps a field the app does not know', () async {
    const marking = {
      'reason': 'chatbot',
      'signs': ['vet', 'snel'],
      'decidedAt': '2026-11-25',
    };
    store = InMemoryCosmos([
      {
        'id': 't1',
        'type': 'turn_history',
        'uid': 'u1',
        'subgoalId': 's1',
        'turnAt': '2026-11-23T09:00:00.000Z',
        'questionType': 'completeCodeQuestion',
        'loSignals': [
          {
            'subgoalId': 's1',
            'loId': 'lo1',
            'signal': 'positive',
            'strength': 'strong',
          },
        ],
        'signalEvents': [
          {'kind': 'noProgress', 'severity': 'strong'},
        ],
        'excluded': marking,
      },
    ]);

    await service().acknowledgeAllFor('u1');

    final doc = store.docs['t1']!;
    expect(doc['acknowledgedAt'], isA<String>(), reason: 'it was written');
    expect(doc['excluded'], marking);
    expect((doc['loSignals'] as List).single, containsPair('loId', 'lo1'));
  });
}
