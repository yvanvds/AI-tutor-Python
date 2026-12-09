import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_paths.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:ai_tutor_python/services/auth/auth_service.dart';
import 'package:ai_tutor_python/services/translation/translation_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'content.dart';

class ContentService extends Notifier<List<Content>> {
  ContentService({CosmosContainer? container}) : _containerOverride = container;

  static const String _pk = CosmosPartitions.content;

  /// What [refreshCosmosPolls] is told after a write (#381).
  static const String _topic = 'content';

  final CosmosContainer? _containerOverride;

  CosmosContainer get _container => _containerOverride ?? CosmosPaths.content();

  /// Polled while someone is signed in, like `config/global` (#345), every
  /// [kCosmosAuthoredPollInterval] (#381).
  @override
  List<Content> build() {
    if (!ref.watch(signedInProvider)) return const [];
    final sub = watchAll().listen((list) => state = List.unmodifiable(list));
    ref.onDispose(sub.cancel);
    return const [];
  }

  /// Latest cached docs; empty until the first poll completes.
  List<Content> get cachedAll => state;

  /// Every lesson, fetched again only when the partition's change stamp
  /// moved (#381).
  Stream<List<Content>> watchAll() => authoredPollingStream(
    _fetchAll,
    changeStamp: () => CosmosChangeStamp.read(_container, partitionKey: _pk),
    topic: _topic,
  );

  /// One lesson, read with `If-None-Match` (#381).
  Stream<Content?> watchById(String id) => authoredPollingRead(
    (etag) =>
        _container.readIfNoneMatch(id, partitionKey: _pk, ifNoneMatch: etag),
    (doc) => doc == null ? null : Content.fromCosmos(doc),
    topic: _topic,
  );

  Future<Content?> getById(String id) => safeCosmos(() => _fetchById(id));

  /// Stores [content] and patches the cached list with it, as [reassign]
  /// does, so what was just written shows before the next poll — the
  /// Lesinhoud tree marks a translation stale as soon as the Dutch lesson
  /// is saved (#208). The other polls of `content` on this machine fetch at
  /// once (#381).
  Future<void> upsert(Content content) async {
    await safeCosmos(
      () => _container.upsert(content.toMap(), partitionKey: _pk),
    );
    final cached = state.any((c) => c.id == content.id);
    state = List.unmodifiable([
      for (final c in state) c.id == content.id ? content : c,
      if (!cached) content,
    ]);
    refreshCosmosPolls(_topic);
  }

  /// Deletes the lesson [id] and drops it from the cached list, as
  /// [upsert] patches it (#381).
  Future<void> delete(String id) async {
    await safeCosmos(() => _container.delete(id, partitionKey: _pk));
    if (state.any((c) => c.id == id)) {
      state = List.unmodifiable([
        for (final c in state)
          if (c.id != id) c,
      ]);
    }
    refreshCosmosPolls(_topic);
  }

  /// Moves an orphaned content doc under [targetGoalId], keeping the
  /// "content id mirrors the subgoal id" invariant: the body is upserted as a
  /// new doc with id == [targetGoalId] (overwriting whatever was there), and
  /// the old doc is deleted when its id differs. Returns the new doc.
  ///
  /// The lesson's translations move with it, in every language (#206;
  /// `TranslationService.moveContent`) — before the old doc is deleted, so
  /// a failure leaves the orphan in place and the reassign can be retried.
  ///
  /// The caller is responsible for setting `Goal.contentId` on the target;
  /// this service doesn't know about goals. The cached list is patched
  /// optimistically so the UI doesn't have to wait for the next poll.
  Future<Content> reassign(Content orphan, String targetGoalId) async {
    final moved = Content(
      id: targetGoalId,
      title: orphan.title,
      body: orphan.body,
    );
    await upsert(moved);
    if (orphan.id != targetGoalId) {
      await ref
          .read(translationServiceProvider)
          .moveContent(orphan.id, targetGoalId);
      await delete(orphan.id);
    }
    state = List.unmodifiable([
      for (final c in state)
        if (c.id != orphan.id && c.id != targetGoalId) c,
      moved,
    ]);
    return moved;
  }

  Future<List<Content>> _fetchAll() async {
    final docs = await _container.query(
      'SELECT * FROM c ORDER BY c.title',
      partitionKey: _pk,
    );
    return docs.map(Content.fromCosmos).toList();
  }

  Future<Content?> _fetchById(String id) async {
    final doc = await _container.read(id, partitionKey: _pk);
    if (doc == null) return null;
    return Content.fromCosmos(doc);
  }
}

final contentServiceProvider = NotifierProvider<ContentService, List<Content>>(
  ContentService.new,
);
