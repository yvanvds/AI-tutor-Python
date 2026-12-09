// #381 — the data the teacher authors is polled every five minutes, and a
// tick asks only whether anything changed. An idle signed-in app read about
// 440 KB every 5 s before: every lesson and every instruction, changed or
// not; the explain mode, the Leerpad and the teacher pages added every goal,
// and the app in English every translation.
//
// For every candidate of the issue, held as the app holds it:
//
//   - nothing between two ticks of `kCosmosAuthoredPollInterval`, and a tick
//     that finds nothing changed brings nothing back (a change stamp of the
//     partition, or a read answered "not modified");
//   - an edit on another machine shows at the next tick;
//   - a write through the service on this machine shows at once — the
//     teacher's own editor never waits five minutes.
//
// The last test weighs what the polls of an idle signed-in app fetch, before
// and after, over half an hour, on docs the size of the school's (measured
// on 09-12: 63 lessons ~415 KB, 76 goals ~290 KB, 16 instructions ~47 KB,
// the English translations ~670 KB).

import 'dart:convert';

import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/core/question_difficulty.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/classes/classes_service.dart';
import 'package:ai_tutor_python/services/classes/school_class.dart';
import 'package:ai_tutor_python/services/config/global_config.dart';
import 'package:ai_tutor_python/services/config/global_config_service.dart';
import 'package:ai_tutor_python/services/content/content.dart';
import 'package:ai_tutor_python/services/content/content_service.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/grading/milestone.dart';
import 'package:ai_tutor_python/services/grading/milestone_service.dart';
import 'package:ai_tutor_python/services/instructions/instruction.dart';
import 'package:ai_tutor_python/services/instructions/instructions_service.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/traject/trajecten_service.dart';
import 'package:ai_tutor_python/services/translation/translation.dart';
import 'package:ai_tutor_python/services/translation/translation_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_cosmos.dart';

/// One poll of the issue's list, on its own store.
class _Case {
  _Case({
    required this.store,
    required this.stream,
    required this.editElsewhere,
    required this.writeHere,
    required this.shown,
    this.providers,
  });

  final InMemoryCosmos store;

  /// Where a service that is a notifier lives, if the case has one.
  final ProviderContainer? providers;
  final Stream<Object?> stream;

  /// Another machine writes `remote` into what [shown] reads.
  final void Function() editElsewhere;

  /// This machine writes `local` through the service.
  final Future<void> Function() writeHere;

  /// What a screen shows of an emitted value.
  final String Function(Object? value) shown;
}

Map<String, dynamic> _goal(String id, String title, {String? parentId}) => {
  'id': id,
  'type': 'goal',
  'title': title,
  'parentId': parentId,
  'order': 1000,
  'optional': false,
};

Map<String, dynamic> _lesson(String id, String title) =>
    Content(id: id, title: title, body: '<p>$title</p>').toMap();

Map<String, dynamic> _instruction(String id, String intro) =>
    Instruction(id: id, sections: {'intro': intro}).toMap();

Milestone _milestone(String title) => Milestone(
  id: 'm1',
  title: title,
  periodStart: DateTime.utc(2026, 9),
  dueAt: DateTime.utc(2026, 12, 20),
  expectedDifficulty: QuestionDifficulty.medium,
  subgoalIds: const ['s1'],
  coreLoKeys: const {},
);

Translation _translation(String title) => Translation.content(
  language: 'en',
  contentId: 's1',
  title: title,
  body: '<p>$title</p>',
  sourceHash: 'hash',
);

String _goalTitle(Object? goals, String id) =>
    (goals as List<Goal>).firstWhere((g) => g.id == id).title;

/// [provider]'s notifier on its own container, with nobody signed in so its
/// own poll stays off and every read is the stream's under test.
({ProviderContainer providers, N notifier}) _notifier<N extends Notifier<S>, S>(
  NotifierProvider<N, S> provider,
  N Function() create,
) {
  final providers = ProviderContainer(
    overrides: [
      signedInProvider.overrideWithValue(false),
      provider.overrideWith(create),
    ],
  );
  return (providers: providers, notifier: providers.read(provider.notifier));
}

/// Every candidate (#381).
final Map<String, _Case Function()> _cases = {
  'ContentService.watchAll': () {
    final store = InMemoryCosmos([_lesson('s1', 'seed')]);
    final (:providers, notifier: service) = _notifier(
      contentServiceProvider,
      () => ContentService(container: store.container),
    );
    return _Case(
      store: store,
      providers: providers,
      stream: service.watchAll(),
      editElsewhere: () => store.upsert(_lesson('s1', 'remote')),
      writeHere: () => service.upsert(
        Content(id: 's1', title: 'local', body: '<p>local</p>'),
      ),
      shown: (v) => (v as List<Content>).firstWhere((c) => c.id == 's1').title,
    );
  },
  'ContentService.watchById': () {
    final store = InMemoryCosmos([_lesson('s1', 'seed')]);
    final (:providers, notifier: service) = _notifier(
      contentServiceProvider,
      () => ContentService(container: store.container),
    );
    return _Case(
      store: store,
      providers: providers,
      stream: service.watchById('s1'),
      editElsewhere: () => store.upsert(_lesson('s1', 'remote')),
      writeHere: () => service.upsert(
        Content(id: 's1', title: 'local', body: '<p>local</p>'),
      ),
      shown: (v) => (v as Content?)?.title ?? 'none',
    );
  },
  'InstructionsService.watchAll': () {
    final store = InMemoryCosmos([_instruction('system_prompt', 'seed')]);
    final (:providers, notifier: service) = _notifier(
      instructionsServiceProvider,
      () => InstructionsService(container: store.container),
    );
    return _Case(
      store: store,
      providers: providers,
      stream: service.watchAll(),
      editElsewhere: () =>
          store.upsert(_instruction('system_prompt', 'remote')),
      writeHere: () => service.upsert(
        Instruction(id: 'system_prompt', sections: const {'intro': 'local'}),
      ),
      shown: (v) => (v as List<Instruction>).single.sections['intro']!,
    );
  },
  'InstructionsService.watchById': () {
    final store = InMemoryCosmos([_instruction('system_prompt', 'seed')]);
    final (:providers, notifier: service) = _notifier(
      instructionsServiceProvider,
      () => InstructionsService(container: store.container),
    );
    return _Case(
      store: store,
      providers: providers,
      stream: service.watchById('system_prompt'),
      editElsewhere: () =>
          store.upsert(_instruction('system_prompt', 'remote')),
      writeHere: () => service.upsert(
        Instruction(id: 'system_prompt', sections: const {'intro': 'local'}),
      ),
      shown: (v) => (v as Instruction?)?.sections['intro'] ?? 'none',
    );
  },
  'GoalsService.streamRoots': () {
    final store = InMemoryCosmos([
      _goal('r1', 'seed'),
      _goal('s1', 'seed', parentId: 'r1'),
    ]);
    final service = GoalsService(container: store.container);
    return _Case(
      store: store,
      stream: service.streamRoots!,
      editElsewhere: () => store.upsert(_goal('r1', 'remote')),
      writeHere: () => service.updateTitle('r1', 'local'),
      shown: (v) => _goalTitle(v, 'r1'),
    );
  },
  'GoalsService.streamChildren': () {
    final store = InMemoryCosmos([
      _goal('r1', 'seed'),
      _goal('s1', 'seed', parentId: 'r1'),
    ]);
    final service = GoalsService(container: store.container);
    return _Case(
      store: store,
      stream: service.streamChildren('r1'),
      editElsewhere: () => store.upsert(_goal('s1', 'remote', parentId: 'r1')),
      writeHere: () => service.updateTitle('s1', 'local'),
      shown: (v) => _goalTitle(v, 's1'),
    );
  },
  'GoalsService.streamGoal': () {
    final store = InMemoryCosmos([
      _goal('r1', 'seed'),
      _goal('s1', 'seed', parentId: 'r1'),
    ]);
    final service = GoalsService(container: store.container);
    return _Case(
      store: store,
      stream: service.streamGoal('s1'),
      editElsewhere: () => store.upsert(_goal('s1', 'remote', parentId: 'r1')),
      writeHere: () => service.updateTitle('s1', 'local'),
      shown: (v) => (v as Goal?)?.title ?? 'none',
    );
  },
  'GoalsService.streamAllGoals': () {
    final store = InMemoryCosmos([
      _goal('r1', 'seed'),
      _goal('s1', 'seed', parentId: 'r1'),
    ]);
    final service = GoalsService(container: store.container);
    return _Case(
      store: store,
      stream: service.streamAllGoals(),
      editElsewhere: () => store.upsert(_goal('s1', 'remote', parentId: 'r1')),
      writeHere: () => service.updateTitle('s1', 'local'),
      shown: (v) => _goalTitle(v, 's1'),
    );
  },
  'TranslationService.watchLanguage': () {
    final store = InMemoryCosmos.partitioned('language', [
      _translation('seed').toMap(),
    ]);
    final service = TranslationService(container: store.container);
    return _Case(
      store: store,
      stream: service.watchLanguage('en'),
      editElsewhere: () =>
          store.upsert(_translation('remote').toMap(), partitionKey: 'en'),
      writeHere: () => service.upsert(_translation('local')),
      shown: (v) => (v as List<Translation>).single.title,
    );
  },
  'MilestoneService.watchAll': () {
    final store = InMemoryCosmos([_milestone('seed').toMap()]);
    final service = MilestoneService(container: store.container);
    return _Case(
      store: store,
      stream: service.watchAll(),
      editElsewhere: () => store.upsert(_milestone('remote').toMap()),
      writeHere: () => service.upsert(_milestone('local')),
      shown: (v) => (v as List<Milestone>).single.title,
    );
  },
  'GlobalConfigService.watchConfig (config/global)': () {
    Map<String, dynamic> doc(String model) => {
      'id': 'global',
      'type': 'config',
      'Model': model,
    };
    final store = InMemoryCosmos([doc('seed')]);
    final (:providers, notifier: service) = _notifier(
      globalConfigServiceProvider,
      () => GlobalConfigService(container: store.container),
    );
    return _Case(
      store: store,
      providers: providers,
      stream: service.watchConfig(),
      editElsewhere: () => store.upsert(doc('remote')),
      writeHere: () => service.setModel('local'),
      shown: (v) => (v as GlobalConfig?)?.model ?? 'none',
    );
  },
  'ClassesService.watchClasses (config/classes)': () {
    Map<String, dynamic> doc(String name) => {
      'id': 'classes',
      'type': 'config',
      'classes': [
        {'name': name, 'lessons': const []},
      ],
    };
    final store = InMemoryCosmos([doc('seed')]);
    final (:providers, notifier: service) = _notifier(
      classesServiceProvider,
      () => ClassesService(container: store.container),
    );
    return _Case(
      store: store,
      providers: providers,
      stream: service.watchClasses(),
      editElsewhere: () => store.upsert(doc('remote')),
      writeHere: () => service.addClass('local'),
      shown: (v) =>
          [for (final SchoolClass c in (v as ClassList).classes) c.name]
              .join(','),
    );
  },
  'TrajectenService.watchTrajecten (config/trajecten)': () {
    Map<String, dynamic> doc(String name) => {
      'id': 'trajecten',
      'type': 'config',
      'defaultTrajectId': 't1',
      'trajecten': [
        {
          'id': 't1',
          'name': name,
          'rootGoalIds': const ['r1'],
        },
      ],
    };
    final store = InMemoryCosmos([doc('seed')]);
    final (:providers, notifier: service) = _notifier(
      trajectenServiceProvider,
      () => TrajectenService(container: store.container),
    );
    return _Case(
      store: store,
      providers: providers,
      stream: service.watchTrajecten(),
      editElsewhere: () => store.upsert(doc('remote')),
      writeHere: () => service.addTraject('local'),
      shown: (v) =>
          [for (final Traject t in (v as TrajectList).trajecten) t.name]
              .join(','),
    );
  },
};

void main() {
  for (final MapEntry(key: name, value: make) in _cases.entries) {
    test('$name: every five minutes and only what changed; an edit '
        'elsewhere at the next tick, a write here at once', () {
      fakeAsync((async) {
        final c = make();
        final values = <Object?>[];
        final sub = c.stream.listen(values.add);

        async.flushMicrotasks();
        expect(values.map(c.shown), [
          'seed',
        ], reason: 'the first poll, right away');
        final first = c.store.reads;
        final bytes = c.store.bytesRead;

        // No longer every 5 s.
        async.elapse(kCosmosAuthoredPollInterval - kCosmosPollInterval);
        expect(c.store.reads, first, reason: 'polled before five minutes');
        // The tick: one small request, and nothing new.
        async.elapse(kCosmosPollInterval);
        expect(c.store.reads, first + 1);
        expect(values, hasLength(1), reason: 'nothing changed');
        expect(
          c.store.bytesRead - bytes,
          lessThan(100),
          reason: 'an unchanged tick brings back the stamp at most',
        );

        // Edited on another machine: not before the next tick, then yes.
        c.editElsewhere();
        async.elapse(kCosmosAuthoredPollInterval - const Duration(seconds: 1));
        expect(values, hasLength(1));
        async.elapse(const Duration(seconds: 1));
        expect(values, hasLength(2));
        expect(c.shown(values.last), 'remote');

        // Written on this machine: at once, not at the next tick.
        c.writeHere();
        async.flushMicrotasks();
        async.elapse(kCosmosRefreshSettle);
        expect(values, hasLength(3), reason: 'the write did not show at once');
        expect(c.shown(values.last), contains('local'));

        sub.cancel();
        c.providers?.dispose();
      });
    });
  }

  test('ContentService.delete and InstructionsService.delete patch their '
      'cache, as upsert does', () {
    fakeAsync((async) {
      final lessons = InMemoryCosmos([
        _lesson('s1', 'one'),
        _lesson('s2', 'two'),
      ]);
      final prompts = InMemoryCosmos([
        _instruction('a', 'one'),
        _instruction('b', 'two'),
      ]);
      final providers = ProviderContainer(
        overrides: [
          signedInProvider.overrideWithValue(true),
          contentServiceProvider.overrideWith(
            () => ContentService(container: lessons.container),
          ),
          instructionsServiceProvider.overrideWith(
            () => InstructionsService(container: prompts.container),
          ),
        ],
      );
      providers.listen(contentServiceProvider, (_, _) {});
      providers.listen(instructionsServiceProvider, (_, _) {});
      async.flushMicrotasks();
      expect(providers.read(contentServiceProvider), hasLength(2));
      expect(providers.read(instructionsServiceProvider), hasLength(2));

      providers.read(contentServiceProvider.notifier).delete('s1');
      providers.read(instructionsServiceProvider.notifier).delete('a');
      async.flushMicrotasks();
      expect(providers.read(contentServiceProvider).map((c) => c.id), ['s2']);
      expect(providers.read(instructionsServiceProvider).map((i) => i.id), [
        'b',
      ]);
      providers.dispose();
    });
  });

  test(
    'an idle signed-in app, in English on the explain view: what the '
    'polls of the authored data fetch over half an hour, before and after',
    () {
      fakeAsync((async) {
        // Docs the size of the school's on 09-12.
        String text(int bytes) => 'x' * bytes;
        final content = InMemoryCosmos([
          for (var i = 0; i < 63; i++)
            {..._lesson('c$i', 'Les $i'), 'body': text(415000 ~/ 63)},
        ]);
        final instructions = InMemoryCosmos([
          for (var i = 0; i < 16; i++)
            {..._instruction('i$i', text(47000 ~/ 16))},
        ]);
        final goals = InMemoryCosmos([
          for (var i = 0; i < 76; i++)
            {..._goal('g$i', 'Doel $i'), 'description': text(290000 ~/ 76)},
        ]);
        final translations = InMemoryCosmos.partitioned('language', [
          for (var i = 0; i < 476; i++)
            Translation.content(
              language: 'en',
              contentId: 'c$i',
              title: 'Lesson $i',
              body: text(670000 ~/ 476),
              sourceHash: 'h',
            ).toMap(),
        ]);
        final config = InMemoryCosmos([
          {
            'id': 'global',
            'type': 'config',
            'Model': 'gpt-5',
            'pad': text(400),
          },
        ]);
        final stores = [content, instructions, goals, translations, config];

        const idle = Duration(minutes: 30);
        const ticksBefore = 30 * 60 ~/ 5;

        // Before #381: every poll read its whole result every 5 s.
        Stream<Object?> everyFiveSeconds(
          InMemoryCosmos store,
          String sql,
          Object pk,
        ) => pollingStream(() => store.container.query(sql, partitionKey: pk));
        final before = [
          everyFiveSeconds(
            content,
            'SELECT * FROM c ORDER BY c.title',
            'content',
          ),
          everyFiveSeconds(
            instructions,
            'SELECT * FROM c ORDER BY c.updatedAt DESC',
            'instruction',
          ),
          everyFiveSeconds(goals, 'SELECT * FROM c ORDER BY c.title', 'goal'),
          everyFiveSeconds(translations, 'SELECT * FROM c', 'en'),
          pollingStream(
            () => config.container.read('global', partitionKey: 'config'),
          ),
        ].map((s) => s.listen((_) {})).toList();
        async.flushMicrotasks();
        final startup = stores.fold(0, (sum, s) => sum + s.bytesRead);
        async.elapse(idle);
        for (final s in before) {
          s.cancel();
        }
        final beforeIdle =
            stores.fold(0, (sum, s) => sum + s.bytesRead) - startup;
        final beforeRequests = stores.fold(0, (sum, s) => sum + s.reads);
        expect(beforeRequests, 5 * (ticksBefore + 1));

        // After: the services' own polls.
        for (final s in stores) {
          s
            ..reads = 0
            ..bytesRead = 0;
        }
        // Their streams, without their notifiers: nothing here writes.
        final after = [
          ContentService(container: content.container).watchAll(),
          InstructionsService(container: instructions.container).watchAll(),
          GoalsService(container: goals.container).streamAllGoals(),
          TranslationService(container: translations.container)
              .watchLanguage('en'),
          GlobalConfigService(container: config.container).watchConfig(),
        ].map((s) => s.listen((_) {})).toList();
        async.flushMicrotasks();
        final afterStartup = stores.fold(0, (sum, s) => sum + s.bytesRead);
        final afterStartupRequests = stores.fold(0, (sum, s) => sum + s.reads);
        async.elapse(idle);
        final afterIdle =
            stores.fold(0, (sum, s) => sum + s.bytesRead) - afterStartup;
        final afterRequests =
            stores.fold(0, (sum, s) => sum + s.reads) - afterStartupRequests;
        for (final s in after) {
          s.cancel();
        }

        const fiveSecondsInIdle = ticksBefore;
        debugPrint(
          '#381 idle half hour, authored data, payload only: '
          'before ${beforeIdle ~/ fiveSecondsInIdle} B per 5 s '
          '(${beforeRequests - 5} requests), '
          'after ${afterIdle ~/ fiveSecondsInIdle} B per 5 s '
          '($afterRequests requests); start-up '
          '${jsonEncode({'before': startup, 'after': afterStartup})} B',
        );
        // One stamp or "not modified" per poll per five minutes.
        expect(afterRequests, 5 * 6);
        expect(afterIdle / fiveSecondsInIdle, lessThan(10));
        expect(beforeIdle / fiveSecondsInIdle, greaterThan(1000000));
      });
    },
  );
}
