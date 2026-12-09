import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'instruction.dart';

class InstructionsService extends Notifier<List<Instruction>> {
  /// [container] is the test seam every other Cosmos-backed service here has
  /// (`GoalsService`, `ContentService`, `ModuleService`, …): production leaves
  /// it null and the service resolves the process-wide `CosmosPaths` handle,
  /// a test passes an `InMemoryCosmos().container` so the instructions editor
  /// can be mounted without a live database (#69).
  InstructionsService({CosmosContainer? container})
    : _containerOverride = container;

  static const String _pk = CosmosPartitions.instruction;

  /// What [refreshCosmosPolls] is told after a write (#381).
  static const String _topic = 'instructions';

  final CosmosContainer? _containerOverride;

  CosmosContainer get _container =>
      _containerOverride ?? CosmosPaths.instructions();

  /// Polled while someone is signed in, like `config/global` (#345), every
  /// [kCosmosAuthoredPollInterval] (#381).
  @override
  List<Instruction> build() {
    if (!ref.watch(signedInProvider)) return const [];
    final sub = watchAll().listen((list) => state = List.unmodifiable(list));
    ref.onDispose(sub.cancel);
    return const [];
  }

  /// Synchronous fast-path: latest cached docs, empty until first fetch.
  List<Instruction> get cachedAll => state;

  /// Every instruction, fetched again only when the partition's change
  /// stamp moved (#381).
  Stream<List<Instruction>> watchAll() => authoredPollingStream(
    _fetchAll,
    changeStamp: () => CosmosChangeStamp.read(_container, partitionKey: _pk),
    topic: _topic,
  );

  Future<List<Instruction>> getAll() => safeCosmos(_fetchAll);

  /// One instruction, read with `If-None-Match` (#381).
  Stream<Instruction?> watchById(String id) => authoredPollingRead(
    (etag) =>
        _container.readIfNoneMatch(id, partitionKey: _pk, ifNoneMatch: etag),
    (doc) => doc == null ? null : Instruction.fromCosmos(doc),
    topic: _topic,
  );

  Future<Instruction?> getById(String id) => safeCosmos(() => _fetchById(id));

  /// Stores [instruction] and patches the cached list with it, so the
  /// tutor works with it before the next poll; the other polls of
  /// `instructions` on this machine — the editor's — fetch at once (#381).
  Future<void> upsert(Instruction instruction) async {
    await safeCosmos(
      () => _container.upsert(instruction.toMap(), partitionKey: _pk),
    );
    final cached = state.any((i) => i.id == instruction.id);
    state = List.unmodifiable([
      for (final i in state) i.id == instruction.id ? instruction : i,
      if (!cached) instruction,
    ]);
    refreshCosmosPolls(_topic);
  }

  /// Deletes the instruction [id] and drops it from the cached list, as
  /// [upsert] patches it (#381).
  Future<void> delete(String id) async {
    await safeCosmos(() => _container.delete(id, partitionKey: _pk));
    if (state.any((i) => i.id == id)) {
      state = List.unmodifiable([
        for (final i in state)
          if (i.id != id) i,
      ]);
    }
    refreshCosmosPolls(_topic);
  }

  Future<List<Instruction>> _fetchAll() async {
    final docs = await _container.query(
      'SELECT * FROM c ORDER BY c.updatedAt DESC',
      partitionKey: _pk,
    );
    return docs.map(Instruction.fromCosmos).toList();
  }

  Future<Instruction?> _fetchById(String id) async {
    final doc = await _container.read(id, partitionKey: _pk);
    if (doc == null) return null;
    return Instruction.fromCosmos(doc);
  }
}

final instructionsServiceProvider =
    NotifierProvider<InstructionsService, List<Instruction>>(
      InstructionsService.new,
    );
