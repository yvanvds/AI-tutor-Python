// Reads and writes the school's trajecten (#355): the `trajecten` doc in the
// `config` container, next to `global` and `classes`. See `traject.dart` for
// the shape and for what a missing doc means.
//
// Students never write it and never poll it: the traject a student follows
// is read once where it is needed (`student_traject.dart`). This service is
// for the teacher's pages (#356), which watch [trajectenServiceProvider] and
// write through it.

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_doc_id.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'traject.dart';

/// A traject name that is empty, or that another traject already has (up to
/// case).
class TrajectNameException implements Exception {
  const TrajectNameException(this.name, {required this.taken});

  final String name;

  /// `true`: another traject has this name; `false`: the name is empty.
  final bool taken;

  @override
  String toString() => taken
      ? 'TrajectNameException: there already is a traject "$name"'
      : 'TrajectNameException: a traject needs a name';
}

/// A traject that is not in the list (any more).
class UnknownTrajectException implements Exception {
  const UnknownTrajectException(this.id);

  final String id;

  @override
  String toString() => 'UnknownTrajectException: no traject "$id"';
}

/// The default traject cannot go: every class without a traject of its own
/// and every student without a class follows it.
class DefaultTrajectException implements Exception {
  const DefaultTrajectException(this.id);

  final String id;

  @override
  String toString() =>
      'DefaultTrajectException: "$id" is the default traject and stays';
}

/// The trajecten, polled like `config/classes`: `null` until the first read
/// is back, then the list — [TrajectList.none] while the doc does not exist,
/// so "no trajecten yet" and "not known yet" stay apart. A failed poll keeps
/// the last list (see `safeCosmosStream`).
class TrajectenService extends Notifier<TrajectList?> {
  /// [container] is the test seam: production leaves it null and gets
  /// `CosmosPaths.config()`. [rootGoalIds] lists every root goal in `order`,
  /// for the first write to a school without the doc ([_update]); by
  /// default `GoalsService.getRootGoalsOnce`.
  TrajectenService({
    CosmosContainer? container,
    Future<List<String>> Function()? rootGoalIds,
  }) : _containerOverride = container,
       _rootGoalIdsOverride = rootGoalIds;

  static const String _pk = CosmosPartitions.config;
  static const String _docId = CosmosDocId.trajecten;
  static const Uuid _uuid = Uuid();

  /// What [refreshCosmosPolls] is told after a write (#381).
  static const String _topic = 'config/trajecten';

  final CosmosContainer? _containerOverride;
  final Future<List<String>> Function()? _rootGoalIdsOverride;

  CosmosContainer get _container => _containerOverride ?? CosmosPaths.config();

  Future<List<String>> _rootGoalIds() async =>
      await _rootGoalIdsOverride?.call() ??
      [
        for (final g in await ref.read(goalsServiceProvider).getRootGoalsOnce())
          g.id,
      ];

  /// Polled while someone is signed in and something watches it: every
  /// `kCosmosAuthoredPollInterval`, with `If-None-Match` (#381).
  @override
  TrajectList? build() {
    if (!ref.watch(signedInProvider)) return null;
    final sub = watchTrajecten().listen((list) => state = list);
    ref.onDispose(sub.cancel);
    return null;
  }

  /// Only a list that differs is news (as `ClassesService`).
  @override
  bool updateShouldNotify(TrajectList? previous, TrajectList? next) =>
      previous != next;

  /// One read of the list, now.
  Future<TrajectList> getTrajecten() => safeCosmos(_fetchOnce);

  Stream<TrajectList> watchTrajecten() => authoredPollingRead(
    (etag) => _container.readIfNoneMatch(
      _docId,
      partitionKey: _pk,
      ifNoneMatch: etag,
    ),
    TrajectList.fromDoc,
    topic: _topic,
  );

  /// Adds a traject called [name] (trimmed), without root goals, at the end
  /// of the list. Returns it, with its new id.
  ///
  /// Throws [TrajectNameException] for an empty name or one another traject
  /// already has, up to case.
  Future<Traject> addTraject(String name) async {
    final key = name.trim();
    final traject = Traject(id: _uuid.v4(), name: key);
    await _update((current) {
      _checkName(current, key);
      return _withTrajecten(current, [...current.trajecten, traject]);
    });
    return traject;
  }

  /// Renames traject [id] to [name] (trimmed). Classes name the traject by
  /// its id, so they follow it under the new name.
  ///
  /// Throws [TrajectNameException] when [name] is empty or another traject
  /// has it, [UnknownTrajectException] when [id] is not in the list.
  Future<void> renameTraject(String id, String name) => _update((current) {
    final key = name.trim();
    if (current.byId(id) == null) throw UnknownTrajectException(id);
    _checkName(current, key, except: id);
    return _withTrajecten(current, [
      for (final t in current.trajecten)
        if (t.id == id) t.copyWith(name: key) else t,
    ]);
  });

  /// Sets the root goals of traject [id], first to last; an id that is
  /// there twice is kept once (the first).
  ///
  /// Throws [UnknownTrajectException] when [id] is not in the list.
  Future<void> setRootGoalIds(String id, List<String> rootGoalIds) =>
      _update((current) {
        if (current.byId(id) == null) throw UnknownTrajectException(id);
        final seen = <String>{};
        final ids = [
          for (final r in rootGoalIds)
            if (r.isNotEmpty && seen.add(r)) r,
        ];
        return _withTrajecten(current, [
          for (final t in current.trajecten)
            if (t.id == id) t.copyWith(rootGoalIds: ids) else t,
        ]);
      });

  /// Puts root goal [rootGoalId] at the end of traject [id] (#356): a new
  /// root goal made while the teacher works on that traject. One that is in
  /// it already stays where it is. Worked out from the stored list, not from
  /// the last poll.
  ///
  /// Throws [UnknownTrajectException] when [id] is not in the list.
  Future<void> appendRootGoal(String id, String rootGoalId) =>
      _update((current) {
        final traject = current.byId(id);
        if (traject == null) throw UnknownTrajectException(id);
        if (traject.contains(rootGoalId)) return current;
        return _withTrajecten(current, [
          for (final t in current.trajecten)
            if (t.id == id)
              t.copyWith(rootGoalIds: [...t.rootGoalIds, rootGoalId])
            else
              t,
        ]);
      });

  /// Puts root goal [newId] in the place of [oldId] in every traject that
  /// holds [oldId] (#356): an import that replaces a root goal by one with
  /// another id. A traject that holds [newId] already keeps it where it is
  /// and only loses [oldId]. A school without the doc: nothing is written.
  Future<void> replaceRootGoal(String oldId, String newId) => _update(
    (current) => _withTrajecten(current, [
      for (final t in current.trajecten)
        if (!t.contains(oldId))
          t
        else
          t.copyWith(
            rootGoalIds: [
              for (final r in t.rootGoalIds)
                if (r == oldId) ...[if (!t.contains(newId)) newId] else r,
            ],
          ),
    ]),
    ifStored: true,
  );

  /// Removes traject [id]. Removing one that is not there is not an error.
  ///
  /// **Whether a class still follows it is the caller's to check**: the
  /// list does not know the classes. A class that names a removed traject
  /// follows the default one.
  ///
  /// Throws [DefaultTrajectException] for the default traject.
  Future<void> removeTraject(String id) => _update((current) {
    if (id == current.defaultTrajectId) throw DefaultTrajectException(id);
    return _withTrajecten(current, [
      for (final t in current.trajecten)
        if (t.id != id) t,
    ]);
  });

  static TrajectList _withTrajecten(
    TrajectList current,
    List<Traject> trajecten,
  ) => TrajectList(
    trajecten: List<Traject>.unmodifiable(trajecten),
    defaultTrajectId: current.defaultTrajectId,
  );

  static void _checkName(TrajectList list, String name, {String? except}) {
    if (name.isEmpty) throw TrajectNameException(name, taken: false);
    if (list.clashWith(name, except: except) != null) {
      throw TrajectNameException(name, taken: true);
    }
  }

  /// Read-modify-write of the doc, as `ClassesService` writes `classes`: the
  /// stored doc is the base, so a field this build does not model survives,
  /// and the list is worked out from what is stored now, not from the last
  /// poll. A school without the doc starts from the default traject with
  /// every root goal in `order` ([TrajectList.orDefault]) — what its
  /// students follow — and the doc is created.
  ///
  /// [ifStored]: a school without the doc keeps it that way — nothing is
  /// written, as every root goal follows in `order` anyway.
  Future<void> _update(
    TrajectList Function(TrajectList current) change, {
    bool ifStored = false,
  }) async {
    await safeCosmos(() async {
      final stored = await _container.read(_docId, partitionKey: _pk);
      if (stored == null && ifStored) return;
      final current = stored == null
          ? TrajectList.none.orDefault(await _rootGoalIds())
          : TrajectList.fromDoc(stored);
      final next = change(current);
      final base = Map<String, dynamic>.from(stored ?? const {})
        // Cosmos owns `_rid`, `_etag`, `_ts`…
        ..removeWhere((k, _) => k.startsWith('_'));
      final doc = <String, dynamic>{
        ...base,
        'id': _docId,
        'type': _pk,
        'trajecten': next.toMaps(),
        'defaultTrajectId': next.defaultTrajectId,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
      await _container.upsert(doc, partitionKey: _pk);
      state = next;
    });
    refreshCosmosPolls(_topic);
  }

  Future<TrajectList> _fetchOnce() => readOnce(container: _container);

  /// One read of the list, without a service and without its poll: what a
  /// student's app asks where it needs its traject (`student_traject.dart`).
  /// [container] defaults to `CosmosPaths.config()`. Not wrapped in
  /// `safeCosmos`; the caller decides.
  static Future<TrajectList> readOnce({CosmosContainer? container}) async {
    final doc = await (container ?? CosmosPaths.config()).read(
      _docId,
      partitionKey: _pk,
    );
    return TrajectList.fromDoc(doc);
  }
}

/// The trajecten. Watch it for the list (`null` while it loads); read its
/// notifier to change it, or for [TrajectenService.getTrajecten] — one fresh
/// read.
final trajectenServiceProvider =
    NotifierProvider<TrajectenService, TrajectList?>(TrajectenService.new);
