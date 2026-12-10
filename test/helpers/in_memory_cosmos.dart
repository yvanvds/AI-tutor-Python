// In-memory stand-in for `CosmosContainer` / `CosmosClient`, so real
// services (GoalsService, ContentService, AccountService, ...)
// can run unmodified against a map of docs. Queries run through
// `CosmosQuery` (lib/core/cosmos_query.dart), the interpreter the
// stand-alone storage uses too (#263): a query it does not understand is a
// 400, not an empty or unfiltered result.
//
// Two ways to use it:
//
//   - per service: `GoalsService(container: InMemoryCosmos([...]).container)`
//     (widget tests under `test/`);
//   - process-wide: `InMemoryCosmosClient(...).install()` swaps the
//     `CosmosClient.instance` singleton so every `CosmosPaths.*()` handle —
//     including the services without a `container:` seam — resolves to an
//     in-memory container (the `integration_test/` harness, #28).
//
// Pure Dart, no mocktail: `implements` on `CosmosContainer` / `CosmosClient`
// is enough because nothing outside `cosmos_client.dart` touches their
// private members.
//
// Ids are unique per container, which is what every container but one
// relies on. `translations` (#206) holds the same id once per language, so
// it runs [InMemoryCosmos.partitioned]: keyed on (partition, id) the way
// Cosmos keys it, with single-partition queries kept to their partition.
//
// Every write gives the doc a fresh `_etag`, which every doc handed out
// carries, as in Cosmos; a replace with `ifMatch` answers 412 when the doc
// changed since (#223). [InMemoryCosmos.beforeReplace] lets a test put
// another app's write between a read and the replace that follows it.
//
// Every write also gives the doc a newer `_ts`, which the polls' change
// stamp reads (#381, `CosmosChangeStamp`). Unlike Cosmos' seconds it is a
// counter, one up per write, so a test never depends on two writes falling
// in different seconds. A read with `If-None-Match` of a doc that still has
// that `_etag` answers "not modified", as Cosmos' 304 does.
//
// [InMemoryCosmosClient.auth] puts the app's own access in front of every
// request (#336): the header the real client would send is made, and
// recorded, so a test sees how the app reached its database.

import 'dart:convert';
import 'dart:io';

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_query.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';

class InMemoryCosmos {
  InMemoryCosmos([Iterable<Map<String, dynamic>> seed = const []])
    : partitionKeyField = null {
    _init(seed);
  }

  /// A container partitioned on the doc field [partitionKeyField] in which
  /// one id can exist in several partitions (`translations`, #206). Docs are
  /// kept under `'$partitionKey/$id'` — `cosmos['en/content_s1']` — a write
  /// whose partition key does not match the doc's field fails as it does in
  /// Cosmos, and a query sent to one partition sees only that partition.
  InMemoryCosmos.partitioned(
    String this.partitionKeyField, [
    Iterable<Map<String, dynamic>> seed = const [],
  ]) {
    _init(seed);
  }

  void _init(Iterable<Map<String, dynamic>> seed) {
    for (final d in seed) {
      _put(_keyOf(d), Map<String, dynamic>.from(d));
    }
    container = _InMemoryContainer(this);
  }

  /// The doc field holding the partition key, when ids are unique per
  /// partition rather than per container (see [InMemoryCosmos.partitioned]).
  final String? partitionKeyField;

  late final CosmosContainer container;

  /// Keyed on id, or on `'$partitionKey/$id'` for a partitioned container.
  ///
  /// Each doc as it was last written — what the writer sent, so a test sees
  /// whether a service echoed Cosmos' system fields back. The `_etag` the
  /// docs handed out carry is kept apart ([etagOf]); a test that changes a
  /// doc here directly changes no `_etag`, and one it puts here directly has
  /// none until the store writes it. To stand in for another app's write,
  /// go through [upsert] or [replace].
  final Map<String, Map<String, dynamic>> docs = {};

  /// Runs before every replace through [container], after the caller read
  /// the doc and before the replace's `If-Match` is checked (#223): a test
  /// puts another app's write here — the teacher's badge landing between
  /// the student's read and replace. It sees the id and the doc as sent.
  Future<void> Function(String id, Map<String, Object?> doc)? beforeReplace;

  /// How many reads and queries went through [container]: what a test
  /// counts polls by (#345). A change stamp ([stampReads]) and a read
  /// answered "not modified" ([notModified]) count too.
  int reads = 0;

  /// How many of [reads] were a poll's change stamp
  /// (`CosmosChangeStamp.sql`, #381; `CosmosChangeStamp.acrossSql`, #387).
  int stampReads = 0;

  /// How many of [reads] were a read with `If-None-Match` answered "not
  /// modified" (#381): nothing handed out.
  int notModified = 0;

  /// The bytes handed out through [container], as the JSON the docs would
  /// be on the wire: what a test weighs a poll by (#381).
  int bytesRead = 0;

  final Map<String, String> _etags = {};
  final Map<String, int> _tss = {};
  int _writes = 0;

  /// The `_ts` of the first write; each write after it is one more.
  static const int _firstTs = 1700000000;

  /// The `_etag` of the doc under [key]: a new one on every write.
  String? etagOf(String key) => _etags[key];

  void _put(String key, Map<String, dynamic> d) {
    docs[key] = d;
    _etags[key] = '"etag-${++_writes}"';
    _tss[key] = _firstTs + _writes;
  }

  void _remove(String key) {
    docs.remove(key);
    _etags.remove(key);
    _tss.remove(key);
  }

  /// A copy of the doc under [key] as Cosmos hands it out, with its `_etag`
  /// and `_ts`.
  Map<String, dynamic> _out(String key) {
    final d = _copy(docs[key]!);
    final etag = _etags[key];
    if (etag != null) d['_etag'] = etag;
    final ts = _tss[key];
    if (ts != null) d['_ts'] = ts;
    return d;
  }

  T _handOut<T>(T result) {
    if (result != null) bytesRead += utf8.encode(jsonEncode(result)).length;
    return result;
  }

  Map<String, dynamic>? operator [](String key) => docs[key];

  static Map<String, dynamic> _copy(Map<String, Object?> d) =>
      Map<String, dynamic>.from(d);

  String _key(String id, Object? partitionKey) =>
      partitionKeyField == null ? id : '$partitionKey/$id';

  String _keyOf(Map<String, dynamic> d) => _key(
    d['id'] as String,
    partitionKeyField == null ? null : d[partitionKeyField],
  );

  /// Cosmos rejects a write whose partition-key header is not the doc's own
  /// partition key; a partitioned fake does too.
  void _checkPartition(Map<String, dynamic> d, Object? partitionKey) {
    final field = partitionKeyField;
    if (field == null || d[field] == partitionKey) return;
    throw CosmosException(
      400,
      'PartitionKey extracted from document (${d[field]}) does not match the '
      'one specified in the header ($partitionKey)',
      code: 'BadRequest',
    );
  }

  Map<String, dynamic>? read(String id, {Object? partitionKey}) {
    final key = _key(id, partitionKey);
    return docs.containsKey(key) ? _out(key) : null;
  }

  Map<String, dynamic> create(
    Map<String, Object?> doc, {
    Object? partitionKey,
  }) {
    final d = _copy(doc);
    _checkPartition(d, partitionKey);
    final id = d['id'] as String;
    if (docs.containsKey(_keyOf(d))) {
      throw CosmosException(409, 'id $id exists', code: 'Conflict');
    }
    _put(_keyOf(d), d);
    return _out(_keyOf(d));
  }

  Map<String, dynamic> upsert(
    Map<String, Object?> doc, {
    Object? partitionKey,
  }) {
    final d = _copy(doc);
    _checkPartition(d, partitionKey);
    _put(_keyOf(d), d);
    return _out(_keyOf(d));
  }

  /// With [ifMatch], only when the stored doc still has that `_etag`: a 412
  /// otherwise, as Cosmos answers, and a 404 when the doc is gone.
  Map<String, dynamic> replace(
    String id,
    Map<String, Object?> doc, {
    Object? partitionKey,
    String? ifMatch,
  }) {
    final d = _copy(doc);
    _checkPartition(d, partitionKey);
    final key = _key(id, partitionKey);
    if (ifMatch != null) {
      if (!docs.containsKey(key)) {
        throw CosmosException(
          404,
          'Entity with the specified id does not exist in the system.',
          code: 'NotFound',
        );
      }
      if (_etags[key] != ifMatch) {
        throw CosmosException(
          412,
          'Operation cannot be performed because one of the specified '
          'precondition is not met.',
          code: 'PreconditionFailed',
        );
      }
    }
    _put(key, d);
    return _out(key);
  }

  void delete(String id, {Object? partitionKey}) =>
      _remove(_key(id, partitionKey));

  void executeBatch(List<BatchOperation> ops, {Object? partitionKey}) {
    for (final op in ops) {
      switch (op.operationType) {
        case 'Delete':
          _remove(_key(op.id!, partitionKey));
        case 'Create':
        case 'Upsert':
          final d = _copy(op.resourceBody!);
          _checkPartition(d, partitionKey);
          _put(_keyOf(d), d);
        case 'Replace':
          final d = _copy(op.resourceBody!);
          _checkPartition(d, partitionKey);
          _put(_key(op.id!, partitionKey), d);
      }
    }
  }

  List<Map<String, dynamic>> query(
    String sql,
    Map<String, Object?> params, {
    Object? partitionKey,
    bool crossPartition = false,
  }) {
    Iterable<Map<String, dynamic>> rows = docs.keys.map(_out);

    final field = partitionKeyField;
    if (field != null && !crossPartition && partitionKey != null) {
      rows = rows.where((d) => d[field] == partitionKey);
    }

    // The same interpreter as the stand-alone storage (#263): a query it
    // does not understand fails here too, instead of matching everything.
    return CosmosQuery.run(sql, rows, params);
  }
}

class _InMemoryContainer implements CosmosContainer, CosmosConditionalReader {
  _InMemoryContainer(this._store);

  final InMemoryCosmos _store;

  @override
  Future<Map<String, dynamic>?> read(
    String id, {
    required Object partitionKey,
  }) async {
    _store.reads++;
    return _store._handOut(_store.read(id, partitionKey: partitionKey));
  }

  @override
  Future<CosmosPointRead> readUnlessMatch(
    String id, {
    required Object partitionKey,
    required String etag,
  }) async {
    _store.reads++;
    final key = _store._key(id, partitionKey);
    if (_store.docs.containsKey(key) && _store._etags[key] == etag) {
      _store.notModified++;
      return const CosmosPointRead.notModified();
    }
    return CosmosPointRead(
      _store._handOut(_store.read(id, partitionKey: partitionKey)),
    );
  }

  @override
  Future<List<Map<String, dynamic>>> query(
    String sql, {
    Map<String, Object?> parameters = const {},
    Object? partitionKey,
    bool crossPartition = false,
  }) async {
    _store.reads++;
    if (sql == CosmosChangeStamp.sql || sql == CosmosChangeStamp.acrossSql) {
      _store.stampReads++;
    }
    return _store._handOut(
      _store.query(
        sql,
        parameters,
        partitionKey: partitionKey,
        crossPartition: crossPartition,
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> create(
    Map<String, Object?> doc, {
    required Object partitionKey,
  }) async => _store.create(doc, partitionKey: partitionKey);

  @override
  Future<Map<String, dynamic>> upsert(
    Map<String, Object?> doc, {
    required Object partitionKey,
  }) async => _store.upsert(doc, partitionKey: partitionKey);

  @override
  Future<Map<String, dynamic>> replace(
    String id,
    Map<String, Object?> doc, {
    required Object partitionKey,
    String? ifMatch,
  }) async {
    await _store.beforeReplace?.call(id, doc);
    return _store.replace(
      id,
      doc,
      partitionKey: partitionKey,
      ifMatch: ifMatch,
    );
  }

  @override
  Future<void> delete(String id, {required Object partitionKey}) async =>
      _store.delete(id, partitionKey: partitionKey);

  @override
  Future<void> executeBatch(
    List<BatchOperation> ops, {
    required Object partitionKey,
  }) async => _store.executeBatch(ops, partitionKey: partitionKey);
}

/// Whole-database fake: one [InMemoryCosmos] per container name, created on
/// first use. [install] makes it the process-wide `CosmosClient.instance`.
class InMemoryCosmosClient implements CosmosClient {
  InMemoryCosmosClient([
    Map<String, InMemoryCosmos> containers = const {},
    this.auth,
  ]) : _containers = Map.of(containers);

  final Map<String, InMemoryCosmos> _containers;
  final Map<String, CosmosContainer> _routed = {};

  /// The access the app would send to the real database (#336), or `null`
  /// (the default) for none. With one, every request through [container]
  /// first asks it for its `Authorization` header, as `CosmosClient` does,
  /// and the header lands in [authorizations]; a header it cannot give
  /// fails the request, as it would fail the real one.
  final CosmosAuth? auth;

  /// The `Authorization` header of every request, in order, while [auth]
  /// is set.
  final List<String> authorizations = [];

  /// Every request the app tried while [auth] is set, in order, as
  /// `'<verb> <container>'` — also the ones [auth] could give no header for,
  /// which never reach [authorizations] (#345): a poll after a sign-out is
  /// still a poll.
  final List<String> requests = [];

  /// The containers whose ids are unique per partition rather than per
  /// container, with the doc field their partition key is read from.
  static const Map<String, String> _partitionedBy = {
    'translations': 'language',
  };

  /// Every container the app or a seed has touched so far.
  Iterable<String> get containerIds => List.unmodifiable(_containers.keys);

  /// The store behind [containerId], e.g. `cosmos['goals'].docs`.
  InMemoryCosmos operator [](String containerId) =>
      _containers.putIfAbsent(containerId, () {
        final field = _partitionedBy[containerId];
        return field == null
            ? InMemoryCosmos()
            : InMemoryCosmos.partitioned(field);
      });

  /// Serves [containerId] from [container] instead of its in-memory store —
  /// e.g. the real REST container of an account where it was never created
  /// (`UnprovisionedCosmos`, #170). `null` puts the in-memory store back,
  /// as creating the container would.
  void route(String containerId, CosmosContainer? container) {
    if (container == null) {
      _routed.remove(containerId);
    } else {
      _routed[containerId] = container;
    }
  }

  @override
  CosmosContainer container(String containerId) {
    final container = _routed[containerId] ?? this[containerId].container;
    final auth = this.auth;
    return auth == null
        ? container
        : _AuthorizedContainer(
            container,
            containerId,
            auth,
            authorizations,
            requests,
          );
  }

  /// Routes every `CosmosPaths.*()` handle through this fake.
  void install() => CosmosClient.overrideInstance(this);
}

/// [_inner], with an `Authorization` header asked of [_auth] before each
/// request (see [InMemoryCosmosClient.auth]).
class _AuthorizedContainer implements CosmosContainer, CosmosConditionalReader {
  _AuthorizedContainer(
    this._inner,
    this._id,
    this._auth,
    this._seen,
    this._tried,
  );

  final CosmosContainer _inner;
  final String _id;
  final CosmosAuth _auth;
  final List<String> _seen;
  final List<String> _tried;

  /// As the real client signs it: the verb, and the doc or the container.
  Future<void> _authorize(String verb, [String? docId]) async {
    _tried.add('$verb $_id');
    final coll = 'dbs/in-memory/colls/$_id';
    _seen.add(
      await _auth.authHeader(
        verb: verb,
        resourceType: 'docs',
        resourceLink: docId == null ? coll : '$coll/docs/$docId',
        date: HttpDate.format(DateTime.now()),
      ),
    );
  }

  @override
  Future<Map<String, dynamic>?> read(
    String id, {
    required Object partitionKey,
  }) async {
    await _authorize('GET', id);
    return _inner.read(id, partitionKey: partitionKey);
  }

  @override
  Future<CosmosPointRead> readUnlessMatch(
    String id, {
    required Object partitionKey,
    required String etag,
  }) async {
    await _authorize('GET', id);
    return _inner.readIfNoneMatch(
      id,
      partitionKey: partitionKey,
      ifNoneMatch: etag,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> query(
    String sql, {
    Map<String, Object?> parameters = const {},
    Object? partitionKey,
    bool crossPartition = false,
  }) async {
    await _authorize('POST');
    return _inner.query(
      sql,
      parameters: parameters,
      partitionKey: partitionKey,
      crossPartition: crossPartition,
    );
  }

  @override
  Future<Map<String, dynamic>> create(
    Map<String, Object?> doc, {
    required Object partitionKey,
  }) async {
    await _authorize('POST');
    return _inner.create(doc, partitionKey: partitionKey);
  }

  @override
  Future<Map<String, dynamic>> upsert(
    Map<String, Object?> doc, {
    required Object partitionKey,
  }) async {
    await _authorize('POST');
    return _inner.upsert(doc, partitionKey: partitionKey);
  }

  @override
  Future<Map<String, dynamic>> replace(
    String id,
    Map<String, Object?> doc, {
    required Object partitionKey,
    String? ifMatch,
  }) async {
    await _authorize('PUT', id);
    return _inner.replace(
      id,
      doc,
      partitionKey: partitionKey,
      ifMatch: ifMatch,
    );
  }

  @override
  Future<void> delete(String id, {required Object partitionKey}) async {
    await _authorize('DELETE', id);
    return _inner.delete(id, partitionKey: partitionKey);
  }

  @override
  Future<void> executeBatch(
    List<BatchOperation> ops, {
    required Object partitionKey,
  }) async {
    await _authorize('POST');
    return _inner.executeBatch(ops, partitionKey: partitionKey);
  }
}
