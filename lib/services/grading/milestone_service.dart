// Reads / writes the `milestones` Cosmos container (#99). Single partition
// (`/type = "milestone"`), teacher-edited, a handful of docs per year.

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'milestone.dart';

class MilestoneService {
  MilestoneService({CosmosContainer? container})
    : _containerOverride = container;

  static const String _pk = CosmosPartitions.milestone;

  /// What [refreshCosmosPolls] is told after a write (#381).
  static const String _topic = 'milestones';

  final CosmosContainer? _containerOverride;

  CosmosContainer get _container =>
      _containerOverride ?? CosmosPaths.milestones();

  /// Every milestone, earliest due date first.
  Future<List<Milestone>> getAllOnce() => safeCosmos(_fetchAll);

  /// Every milestone, fetched again only when the partition's change stamp
  /// moved, which is asked every `kCosmosAuthoredPollInterval` (#381).
  Stream<List<Milestone>> watchAll() => authoredPollingStream(
    _fetchAll,
    changeStamp: () => CosmosChangeStamp.read(_container, partitionKey: _pk),
    topic: _topic,
  );

  Future<Milestone?> getById(String id) => safeCosmos(() async {
    final doc = await _container.read(id, partitionKey: _pk);
    return doc == null ? null : Milestone.fromCosmos(doc);
  });

  /// Stores [m]; the milestone polls on this machine fetch at once (#381).
  Future<void> upsert(Milestone m) async {
    await safeCosmos(() => _container.upsert(m.toMap(), partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  /// Deletes milestone [id]; the milestone polls on this machine fetch at
  /// once (#381).
  Future<void> delete(String id) async {
    await safeCosmos(() => _container.delete(id, partitionKey: _pk));
    refreshCosmosPolls(_topic);
  }

  Future<List<Milestone>> _fetchAll() async {
    final docs = await _container.query(
      'SELECT * FROM c ORDER BY c.dueAt',
      partitionKey: _pk,
    );
    final out = docs.map(Milestone.fromCosmos).toList()
      ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
    return out;
  }
}

final milestoneServiceProvider = Provider<MilestoneService>(
  (ref) => MilestoneService(),
);
