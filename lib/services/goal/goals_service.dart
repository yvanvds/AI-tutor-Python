import 'dart:async';

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/learning_objective.dart';
import 'package:ai_tutor_python/services/goal/subtree_backup.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

class GoalsService {
  GoalsService({CosmosContainer? container}) : _containerOverride = container;

  static const String _pk = CosmosPartitions.goal;
  static const Uuid _uuid = Uuid();

  /// What [refreshCosmosPolls] is told after a write (#381).
  static const String _topic = 'goals';

  final CosmosContainer? _containerOverride;

  CosmosContainer get _container => _containerOverride ?? CosmosPaths.goals();

  // --- STREAMS -------------------------------------------------------------
  //
  // Polled every [kCosmosAuthoredPollInterval] (#381): a query again only
  // when the change stamp of the `goal` partition moved, a single goal with
  // `If-None-Match`. Every write below has them fetch at once
  // ([refreshCosmosPolls]), so the teacher's editor shows the change now and
  // not at the next tick.

  Stream<List<Goal>>? get streamRoots => _poll(_fetchRoots);

  Stream<Goal?> streamGoal(String id) => authoredPollingRead(
    (etag) =>
        _container.readIfNoneMatch(id, partitionKey: _pk, ifNoneMatch: etag),
    (doc) => doc == null ? null : Goal.fromCosmos(doc),
    topic: _topic,
  );

  Stream<List<Goal>> streamChildren(String parentId) =>
      _poll(() => _fetchChildren(parentId));

  Stream<List<Goal>> streamAllGoals() => _poll(_fetchAllByTitle);

  Stream<List<Goal>> _poll(Future<List<Goal>> Function() fetch) =>
      authoredPollingStream(
        fetch,
        changeStamp: () =>
            CosmosChangeStamp.read(_container, partitionKey: _pk),
        topic: _topic,
      );

  // --- ONE-SHOTS -----------------------------------------------------------

  Future<List<Goal>> getChildrenOnce(String? parentId) =>
      safeCosmos(() => _fetchChildrenOrRoots(parentId));

  Future<Goal?> getGoalOnce(String id) => safeCosmos(() => _fetchGoal(id));

  /// The root goals of [traject] in its order (#355), or — without one —
  /// every root goal in `order` ([trajectRoots]). The conductor and the
  /// instruction generator ask it with the student's traject
  /// (`student_traject.dart`).
  Future<List<Goal>> getRootGoalsOnce({Traject? traject}) async {
    // Every root goal comes back in `order` already.
    final roots = await safeCosmos(_fetchRoots);
    return traject == null ? roots : traject.rootsIn(roots);
  }

  Future<List<Goal>> getAllGoalsOnce() => safeCosmos(_fetchAll);

  // --- CREATE --------------------------------------------------------------

  /// Makes a root goal called [title] after the last one by `order`, and
  /// returns its id: a teacher working on a traject puts it at the end of
  /// that traject (#356).
  Future<String> createRoot(String title) async {
    final next = await _nextOrder(parentId: null);
    final goal = Goal(id: _uuid.v4(), title: title, order: next);
    await safeCosmos(() => _container.create(_docMap(goal), partitionKey: _pk));
    refreshCosmosPolls(_topic);
    return goal.id;
  }

  Future<void> createChild(String parentId, String title) async {
    final next = await _nextOrder(parentId: parentId);
    final goal = Goal(
      id: _uuid.v4(),
      title: title,
      parentId: parentId,
      order: next,
    );
    await safeCosmos(() => _container.create(_docMap(goal), partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  Future<String> createGoalWithFields({
    String? id,
    required String title,
    String? description,
    String? parentId,
    required int order,
    bool optional = false,
    List<String> teachingTips = const [],
    bool allowChains = false,
    List<Map<String, dynamic>> objectives = const [],
    String? contentId,
    String? kind,
  }) async {
    final goal = Goal(
      id: id ?? _uuid.v4(),
      title: title,
      description: description,
      parentId: parentId,
      order: order,
      optional: optional,
      teachingTips: teachingTips,
      allowChains: allowChains,
      objectives: objectives
          .map(LearningObjective.fromMap)
          .toList(growable: false),
      contentId: contentId,
      kind: kind,
    );
    await safeCosmos(() => _container.create(_docMap(goal), partitionKey: _pk));
    refreshCosmosPolls(_topic);
    return goal.id;
  }

  /// Upserts a goal/subgoal at the given [id]. If a doc with that id already
  /// exists, its `contentId` (the link to the authored Lesinhoud) is carried
  /// over unless the caller passes a non-null [contentId] explicitly. Used by
  /// the "Replace" import path so authored lesson content survives a re-import
  /// of the goal tree.
  ///
  /// The same goes for `kind` (the concept marking, #315): a non-null [kind]
  /// is written, and without one the stored doc keeps the kind it has, so a
  /// marking set in the goal editor survives an import whose file does not
  /// name it.
  Future<void> upsertGoalWithFields({
    required String id,
    required String title,
    String? description,
    String? parentId,
    required int order,
    bool optional = false,
    List<String> teachingTips = const [],
    bool allowChains = false,
    List<Map<String, dynamic>> objectives = const [],
    String? contentId,
    String? kind,
  }) async {
    String? finalContentId = contentId;
    String? finalKind = kind;
    if (finalContentId == null || finalKind == null) {
      final existing = await safeCosmos(
        () => _container.read(id, partitionKey: _pk),
      );
      final existingCid = existing?['contentId'];
      if (finalContentId == null &&
          existingCid is String &&
          existingCid.isNotEmpty) {
        finalContentId = existingCid;
      }
      final existingKind = existing?['kind'];
      if (finalKind == null &&
          existingKind is String &&
          existingKind.isNotEmpty) {
        finalKind = existingKind;
      }
    }

    final goal = Goal(
      id: id,
      title: title,
      description: description,
      parentId: parentId,
      order: order,
      optional: optional,
      teachingTips: teachingTips,
      allowChains: allowChains,
      objectives: objectives
          .map(LearningObjective.fromMap)
          .toList(growable: false),
      contentId: finalContentId,
      kind: finalKind,
    );
    await safeCosmos(() => _container.upsert(_docMap(goal), partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  /// Deletes the listed goal docs in a single transactional batch. All goal
  /// docs share the `/type = "goal"` partition, so this is safe.
  Future<void> deleteGoalsByIds(List<String> ids) async {
    if (ids.isEmpty) return;
    final ops = ids
        .map((id) => BatchOperation.delete(id))
        .toList(growable: false);
    await safeCosmos(() => _container.executeBatch(ops, partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  // --- UPDATE --------------------------------------------------------------

  Future<void> updateTitle(String id, String title) =>
      _patch(id, {'title': title});

  Future<void> updateDescription(String id, String? description) =>
      _patch(id, {'description': description});

  Future<void> updateOptional(String id, bool optional) =>
      _patch(id, {'optional': optional});

  Future<void> updateKind(String id, String? kind) =>
      _patch(id, {'kind': kind});

  Future<void> updateTags(String id, List<String> tags) =>
      _patch(id, {'tags': tags});

  Future<void> updateTeachingTips(String id, List<String> teachingTips) =>
      _patch(id, {'teachingTips': teachingTips});

  Future<void> updateAllowChains(String id, bool allowChains) =>
      _patch(id, {'allowChains': allowChains});

  /// Stores the edited text, kind, weight and optional flag of the learning
  /// objectives of the subgoal [id] (#313). Returns whether the doc was
  /// written.
  ///
  /// An objective is matched on its id. The stored list keeps its ids and
  /// its order: student beliefs, stamps, `turn_history`, milestones and
  /// translations are keyed on the id, so an entry of [objectives] whose id
  /// the subgoal does not have is ignored, and a stored objective that is
  /// not in [objectives] stays as it is. Fields of an objective this does
  /// not edit stay too, as does the rest of the doc.
  Future<bool> updateObjectives(
    String id,
    List<LearningObjective> objectives,
  ) async {
    final doc = await safeCosmos(() => _container.read(id, partitionKey: _pk));
    if (doc == null) return false;
    final edits = {for (final o in objectives) o.id: o};
    final stored = doc['objectives'];
    doc['objectives'] = [
      if (stored is List)
        for (final raw in stored)
          if (raw is Map && edits[raw['id']] != null)
            {
              ...raw,
              'statement': edits[raw['id']]!.statement,
              'kind': edits[raw['id']]!.kind.name,
              'weight': edits[raw['id']]!.weight,
              'optional': edits[raw['id']]!.optional,
            }
          else
            raw,
    ];
    await safeCosmos(() => _container.replace(id, doc, partitionKey: _pk));
    refreshCosmosPolls(_topic);
    return true;
  }

  Future<void> setContentId(String id, String? contentId) =>
      _patch(id, {'contentId': contentId});

  Future<void> reparent(String id, String? newParentId) async {
    final next = await _nextOrder(parentId: newParentId);
    await _patch(id, {'parentId': newParentId, 'order': next});
  }

  Future<void> applyOrder(String? parentId, List<String> orderedIds) async {
    if (orderedIds.isEmpty) return;
    final ops = <BatchOperation>[];
    for (var i = 0; i < orderedIds.length; i++) {
      final id = orderedIds[i];
      final doc = await safeCosmos(
        () => _container.read(id, partitionKey: _pk),
      );
      if (doc == null) continue;
      doc['order'] = (i + 1) * 1000;
      doc['parentId'] = parentId;
      ops.add(BatchOperation.upsert(doc));
    }
    if (ops.isEmpty) return;
    await safeCosmos(() => _container.executeBatch(ops, partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  // --- SUBTREE BACKUP/RESTORE ----------------------------------------------

  Future<SubtreeBackup> backupSubtree(String rootId) async {
    final nodes = await _collectSubtree(rootId);
    final out = <(String, Map<String, dynamic>)>[];
    for (final g in nodes) {
      out.add((
        g.id,
        {
          'title': g.title,
          'description': g.description,
          'parentId': g.parentId,
          'order': g.order,
          'optional': g.optional,
          'teachingTips': g.teachingTips,
          'allowChains': g.allowChains,
          'objectives': g.objectives.map((o) => o.toMap()).toList(),
          'contentId': g.contentId,
          if (g.kind != null) 'kind': g.kind,
        },
      ));
    }
    return SubtreeBackup(out);
  }

  Future<void> deleteSubtree(String rootId) async {
    final nodes = await _collectSubtree(rootId);
    if (nodes.isEmpty) return;
    final ops = nodes
        .map((g) => BatchOperation.delete(g.id))
        .toList(growable: false);
    await safeCosmos(() => _container.executeBatch(ops, partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  Future<void> restoreSubtree(SubtreeBackup backup) async {
    if (backup.nodes.isEmpty) return;
    final ops = <BatchOperation>[];
    for (final (id, data) in backup.nodes) {
      ops.add(BatchOperation.upsert({'id': id, 'type': _pk, ...data}));
    }
    await safeCosmos(() => _container.executeBatch(ops, partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  Future<int> countDescendants(String rootId) async {
    final subtree = await _collectSubtree(rootId);
    return (subtree.length - 1).clamp(0, 1 << 31);
  }

  // --- HELPERS -------------------------------------------------------------

  Future<int> _nextOrder({String? parentId}) async {
    final sql = parentId == null
        ? 'SELECT TOP 1 c["order"] AS o FROM c '
              'WHERE NOT IS_DEFINED(c.parentId) OR IS_NULL(c.parentId) '
              'ORDER BY c["order"] DESC'
        : 'SELECT TOP 1 c["order"] AS o FROM c '
              'WHERE c.parentId = @parentId '
              'ORDER BY c["order"] DESC';
    final results = await safeCosmos(
      () => _container.query(
        sql,
        parameters: parentId == null ? const {} : {'@parentId': parentId},
        partitionKey: _pk,
      ),
    );
    if (results.isEmpty) return 1000;
    final current = (results.first['o'] as int?) ?? 0;
    return current + 1000;
  }

  Future<void> _patch(String id, Map<String, Object?> changes) async {
    final doc = await safeCosmos(() => _container.read(id, partitionKey: _pk));
    if (doc == null) return;
    doc.addAll(changes);
    await safeCosmos(() => _container.replace(id, doc, partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  Future<List<Goal>> _fetchRoots() async {
    final docs = await _container.query(
      'SELECT * FROM c '
      'WHERE NOT IS_DEFINED(c.parentId) OR IS_NULL(c.parentId) '
      'ORDER BY c["order"]',
      partitionKey: _pk,
    );
    return docs.map(Goal.fromCosmos).toList();
  }

  Future<List<Goal>> _fetchChildren(String parentId) async {
    final docs = await _container.query(
      'SELECT * FROM c WHERE c.parentId = @parentId ORDER BY c["order"]',
      parameters: {'@parentId': parentId},
      partitionKey: _pk,
    );
    return docs.map(Goal.fromCosmos).toList();
  }

  Future<List<Goal>> _fetchChildrenOrRoots(String? parentId) =>
      parentId == null ? _fetchRoots() : _fetchChildren(parentId);

  Future<List<Goal>> _fetchAll() async {
    final docs = await _container.query('SELECT * FROM c', partitionKey: _pk);
    return docs.map(Goal.fromCosmos).toList();
  }

  Future<List<Goal>> _fetchAllByTitle() async {
    final docs = await _container.query(
      'SELECT * FROM c ORDER BY c.title',
      partitionKey: _pk,
    );
    return docs.map(Goal.fromCosmos).toList();
  }

  Future<Goal?> _fetchGoal(String id) async {
    final doc = await _container.read(id, partitionKey: _pk);
    if (doc == null) return null;
    return Goal.fromCosmos(doc);
  }

  Map<String, Object?> _docMap(Goal goal) => {
    'id': goal.id,
    'type': _pk,
    'title': goal.title,
    'description': goal.description,
    'parentId': goal.parentId,
    'order': goal.order,
    'optional': goal.optional,
    'teachingTips': goal.teachingTips,
    'allowChains': goal.allowChains,
    'objectives': goal.objectives.map((o) => o.toMap()).toList(),
    'contentId': goal.contentId,
    if (goal.kind != null) 'kind': goal.kind,
  };

  Future<Map<String, Goal>> _getAllGoalsMap() async {
    final all = await _fetchAll();
    return {for (final g in all) g.id: g};
  }

  Future<List<Goal>> _collectSubtree(String rootId) async {
    final all = await _getAllGoalsMap();
    final out = <Goal>[];
    final q = <String>[rootId];
    while (q.isNotEmpty) {
      final id = q.removeLast();
      final node = all[id];
      if (node == null) continue;
      out.add(node);
      for (final g in all.values) {
        if (g.parentId == id) q.add(g.id);
      }
    }
    return out;
  }
}

final goalsServiceProvider = Provider<GoalsService>((_) => GoalsService());
