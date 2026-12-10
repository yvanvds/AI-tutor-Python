// Round trip of the `turn_history` doc fields added by #100 and since.

import 'package:ai_tutor_python/core/answer_quality.dart';
import 'package:ai_tutor_python/core/blocked_pastes.dart';
import 'package:ai_tutor_python/core/evidence_provenance.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/core/token_usage.dart';
import 'package:ai_tutor_python/services/student_state/turn_record.dart';
import 'package:flutter_test/flutter_test.dart';

PersistedTurnRecord _record({
  String? clientVersion,
  TurnUsage? usage,
  String? questionId,
  bool fromBank = false,
  bool gradedByKey = false,
  EvidenceProvenance? provenance,
  List<TurnTransferCredit> transferCredits = const [],
  List<TurnReviewFlag> reviewFlags = const [],
  List<TurnAppliedSignal> appliedSignals = const [],
  bool isWarmUp = false,
  bool isRecheck = false,
  String? recheckRule,
  bool selfChosen = false,
  String? activeSubgoalId,
  bool keyDisputed = false,
  bool keyPicked = false,
  bool questionFlawed = false,
  DateTime? askedAt,
  List<TurnLoStatus> loStatusAfter = const [],
  TurnSelectionReason? selectionReason,
  BlockedPastes? blockedPastes,
}) => PersistedTurnRecord(
  blockedPastes: blockedPastes,
  keyDisputed: keyDisputed,
  keyPicked: keyPicked,
  questionFlawed: questionFlawed,
  askedAt: askedAt,
  clientVersion: clientVersion,
  usage: usage,
  questionId: questionId,
  fromBank: fromBank,
  gradedByKey: gradedByKey,
  reviewFlags: reviewFlags,
  isWarmUp: isWarmUp,
  isRecheck: isRecheck,
  recheckRule: recheckRule,
  selfChosen: selfChosen,
  activeSubgoalId: activeSubgoalId,
  id: 't1',
  turnAt: DateTime.utc(2026, 9, 2, 10),
  subgoalId: 's1',
  targetLOIds: const ['lo1'],
  questionType: 'completeCodeQuestion',
  difficulty: QuestionDifficulty.medium,
  isFollowUp: false,
  chainDepth: 0,
  selectionReason: selectionReason,
  overallQuality: AnswerQuality.correct,
  loSignals: const [],
  hadFallback: false,
  appliedSignals: appliedSignals,
  calibrationBefore: QuestionDifficulty.medium,
  calibrationAfter: QuestionDifficulty.medium,
  subgoalProgressAfter: 0.0,
  loStatusAfter: loStatusAfter,
  subgoalAdvanced: false,
  provenance: provenance ?? EvidenceProvenance.home,
  transferCredits: transferCredits,
);

void main() {
  group('PersistedTurnRecord isWarmUp (#102)', () {
    test('an ordinary turn writes no field and reads back false', () {
      final map = _record().toMap(uid: 'u1');
      expect(map.containsKey('isWarmUp'), isFalse);
      expect(PersistedTurnRecord.fromCosmos(map).isWarmUp, isFalse);
    });

    test('a warm-up turn writes the flag and reads it back', () {
      final map = _record(isWarmUp: true).toMap(uid: 'u1');
      expect(map['isWarmUp'], isTrue);
      expect(PersistedTurnRecord.fromCosmos(map).isWarmUp, isTrue);
    });
  });

  group('PersistedTurnRecord selectionReason notchDropRules (#227)', () {
    test('a plan without a notch drop writes no rules, as before', () {
      final map = _record(
        selectionReason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'lowest mean unmastered',
          notchDropFired: false,
        ),
      ).toMap(uid: 'u1');
      final reason = map['selectionReason'] as Map<String, dynamic>;
      expect(reason['notchDropFired'], isFalse);
      expect(reason.containsKey('notchDropRules'), isFalse);
    });

    test('a dropped plan names the rules that dropped it, by name', () {
      final map = _record(
        selectionReason: const TurnSelectionReason(
          candidateLOs: [],
          chosenReason: 'lowest mean (recency relaxed)',
          notchDropFired: true,
          notchDropRules: [
            NotchDropRule.strongNegatives,
            NotchDropRule.attemptsWithoutCorrect,
          ],
        ),
      ).toMap(uid: 'u1');
      final reason = map['selectionReason'] as Map<String, dynamic>;
      expect(reason['notchDropFired'], isTrue);
      expect(reason['notchDropRules'], [
        'strongNegatives',
        'attemptsWithoutCorrect',
      ]);
    });
  });

  group('PersistedTurnRecord isRecheck and activeSubgoalId (#187)', () {
    test('an ordinary turn writes neither field and reads back false / '
        'null', () {
      final map = _record().toMap(uid: 'u1');
      expect(map.containsKey('isRecheck'), isFalse);
      expect(map.containsKey('activeSubgoalId'), isFalse);
      final back = PersistedTurnRecord.fromCosmos(map);
      expect(back.isRecheck, isFalse);
      expect(back.activeSubgoalId, isNull);
    });

    test('a recheck turn writes the flag and the subgoal the student was '
        'on, and reads both back', () {
      final map = _record(
        isRecheck: true,
        activeSubgoalId: 's3',
      ).toMap(uid: 'u1');
      expect(map['isRecheck'], isTrue);
      expect(map['subgoalId'], 's1');
      expect(map['activeSubgoalId'], 's3');
      expect(map.containsKey('isWarmUp'), isFalse);
      final back = PersistedTurnRecord.fromCosmos(map);
      expect(back.isRecheck, isTrue);
      expect(back.activeSubgoalId, 's3');
    });

    test('#275: why the recheck brought the LO back is written and read '
        'back; an older recheck has none', () {
      final map = _record(
        isRecheck: true,
        recheckRule: 'stuck',
        activeSubgoalId: 's3',
      ).toMap(uid: 'u1');
      expect(map['recheckRule'], 'stuck');
      expect(PersistedTurnRecord.fromCosmos(map).recheckRule, 'stuck');
      final older = _record(isRecheck: true).toMap(uid: 'u1');
      expect(older.containsKey('recheckRule'), isFalse);
      expect(PersistedTurnRecord.fromCosmos(older).recheckRule, isNull);
    });

    test('#280: an oefening on a subgoal the student picked back up says '
        'so, and is read back; any other leaves the field out', () {
      final map = _record(selfChosen: true).toMap(uid: 'u1');
      expect(map['selfChosen'], isTrue);
      // The subgoal is the active one: no other subgoal to name.
      expect(map.containsKey('activeSubgoalId'), isFalse);
      expect(PersistedTurnRecord.fromCosmos(map).selfChosen, isTrue);
      final other = _record().toMap(uid: 'u1');
      expect(other.containsKey('selfChosen'), isFalse);
      expect(PersistedTurnRecord.fromCosmos(other).selfChosen, isFalse);
    });
  });

  group('PersistedTurnRecord appliedSignals (#108)', () {
    test('each applied signal is written with the subgoal it landed on', () {
      final map = _record(
        appliedSignals: const [
          TurnAppliedSignal(
            subgoalId: 's1',
            loId: 'lo1',
            alphaDelta: 2.0,
            betaDelta: 0.0,
          ),
          TurnAppliedSignal(
            subgoalId: 's0',
            loId: 'lo-print',
            alphaDelta: 0.0,
            betaDelta: 1.0,
          ),
        ],
      ).toMap(uid: 'u1');
      expect(map['appliedSignals'], [
        {'subgoalId': 's1', 'loId': 'lo1', 'alphaDelta': 2.0, 'betaDelta': 0.0},
        {
          'subgoalId': 's0',
          'loId': 'lo-print',
          'alphaDelta': 0.0,
          'betaDelta': 1.0,
        },
      ]);
    });

    test('they are read back (#107)', () {
      final back = PersistedTurnRecord.fromCosmos(
        _record(
          appliedSignals: const [
            TurnAppliedSignal(
              subgoalId: 's0',
              loId: 'lo-print',
              alphaDelta: -0.2,
              betaDelta: 1.4,
            ),
          ],
        ).toMap(uid: 'u1'),
      );
      final s = back.appliedSignals.single;
      expect(s.subgoalId, 's0');
      expect(s.loId, 'lo-print');
      expect(s.alphaDelta, -0.2);
      expect(s.betaDelta, 1.4);
    });

    test('an entry from before #108 lands on the record\'s own subgoal; one '
        'without an LO is skipped', () {
      final back = PersistedTurnRecord.fromCosmos({
        ..._record().toMap(uid: 'u1'),
        'appliedSignals': [
          {'loId': 'lo1', 'alphaDelta': 2, 'betaDelta': 0},
          {'alphaDelta': 1.0, 'betaDelta': 0.0},
          'garbage',
        ],
      });
      final s = back.appliedSignals.single;
      expect(s.subgoalId, 's1');
      expect(s.loId, 'lo1');
      expect(s.alphaDelta, 2.0);
    });
  });

  group('TurnSignalEvent provenanceGap (#107)', () {
    test('audit by default; a strong one keeps its severity through the '
        'doc', () {
      expect(
        TurnSignalEvent.of(TurnSignalEventKind.provenanceGap).severity,
        TurnSignalEventSeverity.audit,
      );
      const strong = TurnSignalEvent(
        kind: TurnSignalEventKind.provenanceGap,
        severity: TurnSignalEventSeverity.strong,
        details: {'loId': 'lo1'},
      );
      final back = TurnSignalEvent.tryFromJson(strong.toJson())!;
      expect(back.kind, TurnSignalEventKind.provenanceGap);
      expect(back.severity, TurnSignalEventSeverity.strong);
      expect(back.details, {'loId': 'lo1'});
    });
  });

  group('TurnSignalEvent noProgress and targetSignalLost (#229)', () {
    test('noProgress is strong: it drives the badge', () {
      final e = TurnSignalEvent.of(TurnSignalEventKind.noProgress);
      expect(e.severity, TurnSignalEventSeverity.strong);
      final back = TurnSignalEvent.tryFromJson(e.toJson())!;
      expect(back.kind, TurnSignalEventKind.noProgress);
      expect(back.severity, TurnSignalEventSeverity.strong);
    });

    test('targetSignalLost is audit by default; a strong one keeps its '
        'severity through the doc', () {
      expect(
        TurnSignalEvent.of(TurnSignalEventKind.targetSignalLost).severity,
        TurnSignalEventSeverity.audit,
      );
      const strong = TurnSignalEvent(
        kind: TurnSignalEventKind.targetSignalLost,
        severity: TurnSignalEventSeverity.strong,
        details: {'loId': 'lo1', 'run': 3},
      );
      final back = TurnSignalEvent.tryFromJson(strong.toJson())!;
      expect(back.severity, TurnSignalEventSeverity.strong);
      expect(back.details, {'loId': 'lo1', 'run': 3});
    });
  });

  group('PersistedTurnRecord transferCredits (#101)', () {
    test('an ordinary turn writes no field at all', () {
      expect(
        _record().toMap(uid: 'u1').containsKey('transferCredits'),
        isFalse,
      );
    });

    test('credits are written with their subgoal, LO and delta', () {
      final map = _record(
        transferCredits: const [
          TurnTransferCredit(
            subgoalId: 's0',
            loId: 'lo-print',
            alphaDelta: 0.5,
          ),
        ],
      ).toMap(uid: 'u1');
      expect(map['transferCredits'], [
        {'subgoalId': 's0', 'loId': 'lo-print', 'alphaDelta': 0.5},
      ]);
    });
  });

  group('PersistedTurnRecord reviewFlags (#167)', () {
    test('an ordinary turn writes no field at all', () {
      expect(_record().toMap(uid: 'u1').containsKey('reviewFlags'), isFalse);
    });

    test('flags are written with their subgoal and LO', () {
      final map = _record(
        reviewFlags: const [TurnReviewFlag(subgoalId: 's0', loId: 'lo-print')],
      ).toMap(uid: 'u1');
      expect(map['reviewFlags'], [
        {'subgoalId': 's0', 'loId': 'lo-print'},
      ]);
    });
  });

  group('PersistedTurnRecord provenance (#100)', () {
    test('defaults to home', () {
      expect(_record().provenance, EvidenceProvenance.home);
    });

    test('is written by name and read back', () {
      final map = _record(provenance: EvidenceProvenance.supervised)
          .toMap(uid: 'u1');
      expect(map['provenance'], 'supervised');
      expect(
        PersistedTurnRecord.fromCosmos(map).provenance,
        EvidenceProvenance.supervised,
      );
    });

    test('a doc written before the field existed reads as home', () {
      final map = _record().toMap(uid: 'u1')..remove('provenance');
      expect(
        PersistedTurnRecord.fromCosmos(map).provenance,
        EvidenceProvenance.home,
      );
    });

    test('an unknown value reads as home, never as supervised', () {
      final map = _record().toMap(uid: 'u1')..['provenance'] = 'anchor?';
      expect(
        PersistedTurnRecord.fromCosmos(map).provenance,
        EvidenceProvenance.home,
      );
    });
  });

  group('EvidenceProvenance.parse', () {
    test('round-trips every value', () {
      for (final p in EvidenceProvenance.values) {
        expect(EvidenceProvenance.parse(p.name), p);
      }
    });

    test('null and non-strings are home', () {
      expect(EvidenceProvenance.parse(null), EvidenceProvenance.home);
      expect(EvidenceProvenance.parse(1), EvidenceProvenance.home);
    });
  });

  group('PersistedTurnRecord clientVersion (#165)', () {
    test('a record with no version writes no field and reads back null', () {
      final map = _record().toMap(uid: 'u1');
      expect(map.containsKey('clientVersion'), isFalse);
      expect(PersistedTurnRecord.fromCosmos(map).clientVersion, isNull);
    });

    test('the build that wrote the doc is written and read back', () {
      final map = _record(clientVersion: '2.5.0+22').toMap(uid: 'u1');
      expect(map['clientVersion'], '2.5.0+22');
      expect(PersistedTurnRecord.fromCosmos(map).clientVersion, '2.5.0+22');
    });
  });

  group('PersistedTurnRecord questionId (#185)', () {
    test('a turn without a bank question writes no field and reads back '
        'null — as does every doc from before the bank', () {
      final map = _record().toMap(uid: 'u1');
      expect(map.containsKey('questionId'), isFalse);
      expect(PersistedTurnRecord.fromCosmos(map).questionId, isNull);
    });

    test('the bank question the turn graded is written and read back', () {
      final map = _record(questionId: 's1_abc123').toMap(uid: 'u1');
      expect(map['questionId'], 's1_abc123');
      expect(PersistedTurnRecord.fromCosmos(map).questionId, 's1_abc123');
    });
  });

  group('PersistedTurnRecord fromBank / gradedByKey (#186)', () {
    test('a generated question graded by the model writes neither flag and '
        'reads back false — as does every doc from before the bank served', () {
      final map = _record(questionId: 's1_abc').toMap(uid: 'u1');
      expect(map.containsKey('fromBank'), isFalse);
      expect(map.containsKey('gradedByKey'), isFalse);
      final back = PersistedTurnRecord.fromCosmos(map);
      expect(back.fromBank, isFalse);
      expect(back.gradedByKey, isFalse);
    });

    test('a bank question, and a pick graded by its key, are written and '
        'read back', () {
      final map = _record(
        questionId: 's1_abc',
        fromBank: true,
        gradedByKey: true,
      ).toMap(uid: 'u1');
      expect(map['fromBank'], isTrue);
      expect(map['gradedByKey'], isTrue);
      final back = PersistedTurnRecord.fromCosmos(map);
      expect(back.fromBank, isTrue);
      expect(back.gradedByKey, isTrue);

      final byModel = _record(
        questionId: 's1_abc',
        fromBank: true,
      ).toMap(uid: 'u1');
      expect(byModel['fromBank'], isTrue);
      expect(byModel.containsKey('gradedByKey'), isFalse);
    });
  });

  group('PersistedTurnRecord keyDisputed / askedAt (#220)', () {
    test('an ordinary turn writes neither and reads back false and null — as '
        'does every doc from before the fields', () {
      final map = _record().toMap(uid: 'u1');
      expect(map.containsKey('keyDisputed'), isFalse);
      expect(map.containsKey('askedAt'), isFalse);
      final back = PersistedTurnRecord.fromCosmos(map);
      expect(back.keyDisputed, isFalse);
      expect(back.askedAt, isNull);
    });

    test('a disputed key and the moment the question was asked are written '
        'and read back', () {
      final asked = DateTime.utc(2026, 9, 2, 9, 53, 12);
      final map = _record(keyDisputed: true, askedAt: asked).toMap(uid: 'u1');
      expect(map['keyDisputed'], isTrue);
      expect(map['askedAt'], '2026-09-02T09:53:12.000Z');
      final back = PersistedTurnRecord.fromCosmos(map);
      expect(back.keyDisputed, isTrue);
      expect(back.askedAt, asked);
    });

    test('#374: a picked disputed key and a flawed question are written '
        'and read back; an ordinary turn writes neither — nor did any doc '
        'from before the fields', () {
      final plain = _record().toMap(uid: 'u1');
      expect(plain.containsKey('keyPicked'), isFalse);
      expect(plain.containsKey('questionFlawed'), isFalse);
      final old = PersistedTurnRecord.fromCosmos(plain);
      expect((old.keyPicked, old.questionFlawed), (false, false));

      final picked = _record(
        keyDisputed: true,
        keyPicked: true,
      ).toMap(uid: 'u1');
      expect(picked['keyPicked'], isTrue);
      expect(PersistedTurnRecord.fromCosmos(picked).keyPicked, isTrue);
      final flawed = _record(questionFlawed: true).toMap(uid: 'u1');
      expect(flawed['questionFlawed'], isTrue);
      expect(PersistedTurnRecord.fromCosmos(flawed).questionFlawed, isTrue);
      // Only a JSON true.
      expect(
        PersistedTurnRecord.fromCosmos({...plain, 'questionFlawed': 'true'})
            .questionFlawed,
        isFalse,
      );
    });

    test('#374: a flawed question is an audit event for the teacher, and '
        'round-trips with its details', () {
      final e = TurnSignalEvent.of(
        TurnSignalEventKind.questionFlawed,
        details: {
          'questionId': 's1_abc',
          'followUp': true,
          'chainStartId': 't0',
        },
      );
      expect(e.severity, TurnSignalEventSeverity.audit);
      final back = TurnSignalEvent.tryFromJson(e.toJson())!;
      expect(back.kind, TurnSignalEventKind.questionFlawed);
      expect(back.details['chainStartId'], 't0');
    });

    test('an askedAt that is not a date reads back null', () {
      final map = _record().toMap(uid: 'u1')..['askedAt'] = 'soon';
      expect(PersistedTurnRecord.fromCosmos(map).askedAt, isNull);
    });
  });

  group(
    'PersistedTurnRecord statuses and transfer credits read back (#220)',
    () {
      test('the LO statuses and the transfer credits on the doc come back, '
          'malformed entries left out', () {
        final map = _record(
          loStatusAfter: const [
            TurnLoStatus(
              loId: 'lo1',
              mean: 0.85,
              evidence: 6,
              mastered: true,
              stuck: false,
            ),
            TurnLoStatus(
              loId: 'lo2',
              mean: 0.4,
              evidence: 9,
              mastered: false,
              stuck: true,
            ),
          ],
          transferCredits: const [
            TurnTransferCredit(
              subgoalId: 's0',
              loId: 'lo-old',
              alphaDelta: 0.5,
            ),
          ],
        ).toMap(uid: 'u1');
        // As read from Cosmos: plain JSON, with entries this build cannot use.
        map['loStatusAfter'] = [
          ...map['loStatusAfter'] as List,
          'not a status',
        ];
        map['transferCredits'] = [
          ...map['transferCredits'] as List,
          {'subgoalId': 's0'},
        ];

        final back = PersistedTurnRecord.fromCosmos(map);
        expect(back.loStatusAfter.map((s) => s.loId), ['lo1', 'lo2']);
        expect(back.loStatusAfter.first.mastered, isTrue);
        expect(back.loStatusAfter.last.stuck, isTrue);
        expect(back.loStatusAfter.first.mean, 0.85);
        expect(back.transferCredits, hasLength(1));
        expect(back.transferCredits.single.loId, 'lo-old');
        expect(back.transferCredits.single.alphaDelta, 0.5);
      });
    },
  );

  group('PersistedTurnRecord usage (#183)', () {
    test('a record whose calls reported nothing writes no field and reads '
        'back null — as does every doc from before the field', () {
      final map = _record().toMap(uid: 'u1');
      expect(map.containsKey('usage'), isFalse);
      expect(PersistedTurnRecord.fromCosmos(map).usage, isNull);
    });

    test('the sum, the split per call and the model are written and read '
        'back', () {
      const usage = TurnUsage(
        model: 'gpt-5-mini',
        byCall: {
          UsageCallKind.question: TokenUsage(
            promptTokens: 1200,
            cachedTokens: 1024,
            completionTokens: 150,
          ),
          UsageCallKind.grading: TokenUsage(
            promptTokens: 1500,
            cachedTokens: 1024,
            completionTokens: 300,
          ),
        },
      );
      final map = _record(usage: usage).toMap(uid: 'u1');
      expect(map['usage'], {
        'model': 'gpt-5-mini',
        'promptTokens': 2700,
        'cachedTokens': 2048,
        'completionTokens': 450,
        'byCall': {
          'question': {
            'promptTokens': 1200,
            'cachedTokens': 1024,
            'completionTokens': 150,
          },
          'grading': {
            'promptTokens': 1500,
            'cachedTokens': 1024,
            'completionTokens': 300,
          },
        },
      });
      expect(PersistedTurnRecord.fromCosmos(map).usage, usage);
    });
  });

  group('PersistedTurnRecord blockedPastes (#334)', () {
    test('the blocked pastes and their characters are written and read '
        'back', () {
      final map = _record(
        blockedPastes: const BlockedPastes(count: 2, chars: 340),
      ).toMap(uid: 'u1');
      expect(map['blockedPastes'], 2);
      expect(map['blockedPasteChars'], 340);
      expect(
        PersistedTurnRecord.fromCosmos(map).blockedPastes,
        const BlockedPastes(count: 2, chars: 340),
      );
    });

    test('none blocked is written as 0 and 0, and reads back as 0', () {
      final map = _record(blockedPastes: BlockedPastes.none).toMap(uid: 'u1');
      expect(map['blockedPastes'], 0);
      expect(map['blockedPasteChars'], 0);
      expect(
        PersistedTurnRecord.fromCosmos(map).blockedPastes,
        BlockedPastes.none,
      );
    });

    test('unknown writes neither field; a doc without them (an older build, '
        'or the block switched off) reads as unknown, never 0', () {
      final map = _record().toMap(uid: 'u1');
      expect(map.containsKey('blockedPastes'), isFalse);
      expect(map.containsKey('blockedPasteChars'), isFalse);
      expect(PersistedTurnRecord.fromCosmos(map).blockedPastes, isNull);
      // Half a pair, or not numbers, is no count either.
      expect(
        PersistedTurnRecord.fromCosmos({...map, 'blockedPastes': 1})
            .blockedPastes,
        isNull,
      );
      expect(
        PersistedTurnRecord.fromCosmos({
          ...map,
          'blockedPastes': '1',
          'blockedPasteChars': 4,
        }).blockedPastes,
        isNull,
      );
    });
  });
}
