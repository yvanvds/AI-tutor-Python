// Thin REST wrapper around Azure Cosmos DB for NoSQL.
//
// We talk to the Cosmos REST API directly via package:http rather than pulling
// in a third-party SDK. All operations
// in this app fit a small surface area — read / query / upsert / delete plus
// transactional batch — so a hand-rolled client is the safest long-term bet.
//
// Auth is pluggable via [CosmosAuth]. [CosmosClient.instance] uses a
// [MasterKeyAuth] on the school configuration of the app mode (#262), or,
// when the school asks for [DatabaseAccess.signIn] or the build has no
// school data (#336), the user's own sign-in ([AadTokenAuth], #306) —
// without touching call sites. In stand-alone mode the same interface sits
// on local files instead (`LocalCosmosClient`, #263).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/core/local_cosmos_client.dart';
import 'package:ai_tutor_python/services/auth/cosmos_token_source.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, immutable, visibleForTesting;
import 'package:http/http.dart' as http;

const String _apiVersion = '2018-12-31';
const Duration _requestTimeout = Duration(seconds: 15);
const int _maxThrottleRetries = 3;
const Duration _maxThrottleBackoff = Duration(seconds: 5);

/// Transient failures (#7) — a dropped socket, a request timeout, or a
/// 408 / 449 / 5xx from Cosmos — are retried in-client with exponential
/// backoff before they surface, so a single blip during a graded turn
/// doesn't lose the student's answer. Cosmos' own guidance is to retry
/// 449 ("RetryWith") and 503 immediately; 5xx in general is safe to retry
/// because every write we do is an idempotent upsert / replace / delete
/// or a batch that either commits or doesn't. One exception: a replace with
/// `If-Match` (#223) whose first attempt did land answers its replay with a
/// 412 — the caller has to tell its own write from someone else's
/// (`AccountService._patchWith` does).
const int _maxTransientRetries = 3;
const Duration _kTransientRetryBaseDelay = Duration(milliseconds: 200);

/// Status code used for [CosmosException]s that wrap a network-level
/// failure (no HTTP response at all: connection refused, DNS, timeout).
const int kCosmosNetworkStatus = 0;

/// [CosmosException.code] of a 404 whose cause is a container (or its
/// database) that does not exist in the account, rather than a missing
/// document (#170). A deployment gap: the fix is to create the container
/// (README step 3), not to retry.
const String kCosmosContainerNotFound = 'ContainerNotFound';

/// [CosmosException.code] of a 401 that no server gave: with the database
/// on the user's sign-in (#306) nobody is signed in, so no request was sent
/// (#345). After a sign-out this is the normal state, not a permission
/// problem — see [CosmosException.isNotSignedIn].
const String kCosmosNotSignedIn = 'NotSignedIn';

const Set<int> _transientStatusCodes = {
  kCosmosNetworkStatus,
  408,
  449,
  500,
  502,
  503,
  504,
};

/// Thrown for any non-2xx response from Cosmos. Callers (and `safeCosmos`)
/// branch on [statusCode] — 401/403 means a bad key or revoked role
/// (force the user back through sign-in / reset), 429 means throttling
/// (the client retries internally, so by the time this surfaces we've
/// already exhausted retries). Network-level failures are wrapped with
/// [kCosmosNetworkStatus] so callers see one exception type for "Cosmos
/// didn't answer" regardless of where in the stack it failed. Nobody signed
/// in, with the database on the sign-in, is a 401 of its own
/// ([isNotSignedIn]), never an [isAuthError].
class CosmosException implements Exception {
  CosmosException(this.statusCode, this.message, {this.code, this.activityId});

  final int statusCode;
  final String message;
  final String? code;
  final String? activityId;

  /// The database refused the key or the token: 401 or 403, except
  /// [isNotSignedIn] (#345), which no server said.
  bool get isAuthError =>
      (statusCode == 401 || statusCode == 403) && !isNotSignedIn;

  /// Nobody is signed in, so no token and no request (#345): see
  /// [kCosmosNotSignedIn]. A sign-in fixes it; resetting the app does not.
  bool get isNotSignedIn => code == kCosmosNotSignedIn;
  bool get isThrottled => statusCode == 429;
  bool get isNotFound => statusCode == 404;

  /// 412: a conditional write (`If-Match`, see [CosmosContainer.replace])
  /// found the doc changed since it was read (#223). Nothing was written;
  /// the caller reads again and decides anew.
  bool get isPreconditionFailed => statusCode == 412;

  /// The container this call went to does not exist (#170) — see
  /// [kCosmosContainerNotFound].
  bool get isContainerNotFound => code == kCosmosContainerNotFound;

  /// No HTTP response at all (socket / DNS / timeout).
  bool get isNetworkError => statusCode == kCosmosNetworkStatus;

  /// Worth retrying: the client already did, so by the time this surfaces
  /// the retries are exhausted — but callers can still treat it as "try
  /// again later" rather than "something is broken".
  bool get isTransient => _transientStatusCodes.contains(statusCode);

  @override
  String toString() {
    final parts = <String>['CosmosException($statusCode'];
    if (code != null) parts.add(' $code');
    parts.add('): $message');
    if (activityId != null) parts.add(' [activity=$activityId]');
    return parts.join();
  }
}

/// Produces the `Authorization` header for a Cosmos REST request.
abstract class CosmosAuth {
  const CosmosAuth();

  /// [verb] is the HTTP method (`GET`, `POST`, etc.).
  /// [resourceType] is the Cosmos resource type (`docs`, `colls`, `dbs`).
  /// [resourceLink] is the path WITHOUT a leading slash to the resource the
  /// request acts on. For document-level ops it is
  /// `dbs/{db}/colls/{coll}/docs/{id}`; for collection-level ops (POST a new
  /// doc, query) it is `dbs/{db}/colls/{coll}`.
  /// [date] is the value sent in `x-ms-date` (RFC 1123, mixed case).
  ///
  /// May be async: a token can need renewing first.
  FutureOr<String> authHeader({
    required String verb,
    required String resourceType,
    required String resourceLink,
    required String date,
  });

  /// Cosmos answered 401. Returns whether this auth renewed what it sends,
  /// so the request is worth one more try. The client asks once per
  /// request.
  Future<bool> renewAfterUnauthorized() async => false;
}

/// Master-key auth: HMAC-SHA256 over the canonical request, base64-encoded,
/// then URL-encoded as `type=master&ver=1.0&sig=<sig>`.
///
/// The key is decoded on the first request, not here: a school mode can
/// start, and show its sign-in screen, before any key is usable (#307).
class MasterKeyAuth extends CosmosAuth {
  MasterKeyAuth(this._encodedKey);

  final String _encodedKey;
  late final List<int> _key = base64Decode(_encodedKey);

  @override
  String authHeader({
    required String verb,
    required String resourceType,
    required String resourceLink,
    required String date,
  }) {
    final payload =
        '${verb.toLowerCase()}\n'
        '${resourceType.toLowerCase()}\n'
        '$resourceLink\n'
        '${date.toLowerCase()}\n'
        '\n';
    final hmac = Hmac(sha256, _key);
    final sig = base64Encode(hmac.convert(utf8.encode(payload)).bytes);
    return Uri.encodeComponent('type=master&ver=1.0&sig=$sig');
  }
}

/// Entra token auth (#306): `type=aad&ver=1.0&sig=<token>`, URL-encoded.
///
/// [_token] returns an access token for the database account
/// (`CosmosTokenSource.token`); keeping it and renewing it before it expires
/// is its job. On a 401 this asks it once for a fresh token, so a token
/// revoked or expired early costs one retry, not an error.
class AadTokenAuth extends CosmosAuth {
  AadTokenAuth(this._token);

  final Future<String> Function({bool forceRefresh}) _token;

  @override
  Future<String> authHeader({
    required String verb,
    required String resourceType,
    required String resourceLink,
    required String date,
  }) async {
    final token = await _token();
    return Uri.encodeComponent('type=aad&ver=1.0&sig=$token');
  }

  @override
  Future<bool> renewAfterUnauthorized() async {
    try {
      await _token(forceRefresh: true);
      return true;
    } on CosmosException catch (e) {
      debugPrint('AadTokenAuth: no fresh token after a 401: $e');
      return false;
    }
  }
}

/// Lazy singleton. First access builds it from the school configuration of
/// the app mode (#262); tests pre-seed it via [overrideInstance].
class CosmosClient {
  CosmosClient._({
    required this._endpoint,
    required this._auth,
    this._databaseId = kDefaultSchoolDatabaseName,
    http.Client? httpClient,
    this._transientRetryBaseDelay = _kTransientRetryBaseDelay,
  }) : _http = httpClient ?? http.Client();

  /// Test seam: a client over an injected [http.Client]. Production code
  /// goes through [instance].
  @visibleForTesting
  factory CosmosClient.withHttpClient({
    required Uri endpoint,
    required CosmosAuth auth,
    required http.Client httpClient,
    Duration transientRetryBaseDelay = _kTransientRetryBaseDelay,
  }) => CosmosClient._(
    endpoint: endpoint,
    auth: auth,
    httpClient: httpClient,
    transientRetryBaseDelay: transientRetryBaseDelay,
  );

  static CosmosClient? _instance;

  static CosmosClient get instance =>
      _instance ??= CosmosClient.forMode(AppMode.fromBuild);

  /// The client for [mode]'s data.
  ///
  /// School mode: the school's database, reached as [schoolAuth] decides
  /// from the school and the build ([databaseKey], [schoolDataInBuild] and
  /// [tokenSource] go there).
  ///
  /// Stand-alone mode: the local storage under [localDataRoot] (#263), read
  /// from disk here. Finding that folder is async, so `main` opens it
  /// (`standaloneDataDir`) and installs the client with [overrideInstance]
  /// before anything reads data; without a folder this throws, because
  /// reaching for data before then is a bug.
  static CosmosClient forMode(
    AppMode mode, {
    String Function() databaseKey = buildSchoolDatabaseKey,
    bool Function() schoolDataInBuild = buildHasSchoolData,
    Directory? localDataRoot,
    CosmosTokenSource? tokenSource,
  }) {
    final school = mode.school;
    if (school == null) {
      if (localDataRoot == null) {
        throw StateError(
          'Stand-alone mode keeps its data on the pc: open the local '
          'storage (standaloneDataDir) before reading data.',
        );
      }
      return LocalCosmosClient.open(localDataRoot);
    }
    return CosmosClient._(
      endpoint: school.databaseEndpoint,
      databaseId: school.databaseName,
      auth: schoolAuth(
        mode as SchoolMode,
        databaseKey: databaseKey,
        schoolDataInBuild: schoolDataInBuild,
        tokenSource: tokenSource,
      ),
    );
  }

  /// How the app reaches [mode]'s school database: as
  /// [SchoolConfig.databaseAccessIn] a build with or without school data
  /// ([schoolDataInBuild], this build's own unless a test passes its own)
  /// says (#336).
  ///
  /// [DatabaseAccess.masterKey]: through [databaseKey], the build's key
  /// unless a test passes its own. [DatabaseAccess.signIn] (#306): through
  /// the user's own sign-in ([tokenSource], by default the one `AuthService`
  /// keeps); [databaseKey] is then never asked for, so a build without a key
  /// works.
  static CosmosAuth schoolAuth(
    SchoolMode mode, {
    String Function() databaseKey = buildSchoolDatabaseKey,
    bool Function() schoolDataInBuild = buildHasSchoolData,
    CosmosTokenSource? tokenSource,
  }) => switch (mode.school.databaseAccessIn(
    buildHasSchoolData: schoolDataInBuild(),
  )) {
    DatabaseAccess.masterKey => MasterKeyAuth(databaseKey()),
    DatabaseAccess.signIn => AadTokenAuth(
      (tokenSource ?? CosmosTokenSource.forMode(mode)).token,
    ),
  };

  static void overrideInstance(CosmosClient client) => _instance = client;

  final Uri _endpoint;
  final CosmosAuth _auth;
  final String _databaseId;
  final http.Client _http;
  final Duration _transientRetryBaseDelay;

  CosmosContainer container(String containerId) =>
      _RestContainer(this, _databaseId, containerId);

  /// Collection links (`dbs/{db}/colls/{coll}`) this client has seen exist.
  /// A container does not vanish while the app runs, so one positive answer
  /// per container is enough; a missing one is asked again, so creating it
  /// while the app is open fixes the next attempt without a restart.
  final Set<String> _knownContainers = <String>{};

  /// Whether a 404 from [collLink] means the container itself is missing.
  ///
  /// Cosmos cannot be asked this from the 404 alone (#170): a document read
  /// answers "Entity with the specified id does not exist in the system"
  /// both for a missing document and for a missing container, with no
  /// documented sub-status to tell them apart. So the container's own
  /// metadata is read once — `GET dbs/{db}/colls/{coll}`, 404 only when the
  /// container (or its database) is absent.
  ///
  /// Anything but a clean 404 — a 403 from a token without metadata rights,
  /// a network failure — counts as "exists": the caller then keeps its
  /// ordinary 404 handling, which is what it did before this check existed.
  Future<bool> _containerMissing(String collLink) async {
    if (_knownContainers.contains(collLink)) return false;
    final http.Response response;
    try {
      response = await _send(
        verb: 'GET',
        resourceType: 'colls',
        resourceLink: collLink,
        pathSegment: collLink,
      );
    } on CosmosException {
      return false;
    }
    if (response.statusCode == 404) return true;
    if (response.statusCode >= 200 && response.statusCode < 300) {
      _knownContainers.add(collLink);
    }
    return false;
  }

  Future<http.Response> _send({
    required String verb,
    required String resourceType,
    required String resourceLink,
    required String pathSegment,
    Map<String, String>? extraHeaders,
    Object? body,
  }) async {
    final url = _endpoint.resolve(pathSegment);
    final encodedBody = body == null ? null : utf8.encode(jsonEncode(body));

    int throttleAttempt = 0;
    int transientAttempt = 0;
    bool authRenewed = false;
    while (true) {
      final date = HttpDate.format(DateTime.now().toUtc());
      final header = _auth.authHeader(
        verb: verb,
        resourceType: resourceType,
        resourceLink: resourceLink,
        date: date,
      );
      final headers = <String, String>{
        'x-ms-version': _apiVersion,
        'x-ms-date': date,
        'Authorization': header is Future<String> ? await header : header,
        if (encodedBody != null) 'Content-Type': 'application/json',
        ...?extraHeaders,
      };

      final request = http.Request(verb, url)..headers.addAll(headers);
      if (encodedBody != null) request.bodyBytes = encodedBody;

      final http.Response response;
      try {
        final streamed = await _http.send(request).timeout(_requestTimeout);
        response = await http.Response.fromStream(streamed);
      } on Object catch (e) {
        if (!_isNetworkFailure(e)) rethrow;
        if (transientAttempt < _maxTransientRetries) {
          await Future.delayed(_transientBackoff(transientAttempt));
          transientAttempt++;
          continue;
        }
        throw CosmosException(
          kCosmosNetworkStatus,
          'No response from Cosmos after ${transientAttempt + 1} attempts: $e',
          code: 'NetworkError',
        );
      }

      // A token can expire or be revoked before its time (#306): renew it
      // once and try again. A key never renews, so with a key a 401
      // surfaces as it always did.
      if (response.statusCode == 401 &&
          !authRenewed &&
          await _auth.renewAfterUnauthorized()) {
        authRenewed = true;
        continue;
      }

      if (response.statusCode == 429 && throttleAttempt < _maxThrottleRetries) {
        final retryMs =
            int.tryParse(response.headers['x-ms-retry-after-ms'] ?? '') ??
            (200 * (1 << throttleAttempt));
        final delay = Duration(
          milliseconds: retryMs.clamp(0, _maxThrottleBackoff.inMilliseconds),
        );
        await Future.delayed(delay);
        throttleAttempt++;
        continue;
      }

      if (_transientStatusCodes.contains(response.statusCode) &&
          transientAttempt < _maxTransientRetries) {
        await Future.delayed(_transientBackoff(transientAttempt));
        transientAttempt++;
        continue;
      }

      return response;
    }
  }

  Duration _transientBackoff(int attempt) {
    final ms = _transientRetryBaseDelay.inMilliseconds * (1 << attempt);
    return Duration(
      milliseconds: ms.clamp(0, _maxThrottleBackoff.inMilliseconds),
    );
  }

  static bool _isNetworkFailure(Object e) =>
      e is SocketException ||
      e is TimeoutException ||
      e is http.ClientException ||
      e is HttpException;
}

/// Handle to one container. Cheap to create — `CosmosPaths` makes new
/// instances per call without caching.
class CosmosContainer {
  CosmosContainer._(this._client, this._db, this._coll);

  final CosmosClient _client;
  final String _db;
  final String _coll;

  String get _collLink => 'dbs/$_db/colls/$_coll';
  String _docLink(String id) => '$_collLink/docs/$id';
  String _docsPath() => '$_collLink/docs';
  String _docPath(String id) => '${_docsPath()}/${Uri.encodeComponent(id)}';

  Map<String, String> _pkHeader(Object? partitionKey) => {
    'x-ms-documentdb-partitionkey': jsonEncode([partitionKey]),
  };

  /// Reads a single document. Returns `null` when the document does not
  /// exist; throws [kCosmosContainerNotFound] when the container does not
  /// (#170) — "no report yet" and "no `reports` container" must not look
  /// the same to the caller.
  Future<Map<String, dynamic>?> read(
    String id, {
    required Object partitionKey,
  }) async {
    final response = await _client._send(
      verb: 'GET',
      resourceType: 'docs',
      resourceLink: _docLink(id),
      pathSegment: _docPath(id),
      extraHeaders: _pkHeader(partitionKey),
    );
    if (response.statusCode == 404) {
      await _throwIfContainerMissing();
      return null;
    }
    await _ensureOk(response);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// Runs a SQL query. Pass `crossPartition: true` to fan out across all
  /// logical partitions (required for queries that don't filter on the
  /// partition key path).
  ///
  /// Pagination is handled internally — the returned list is the full result
  /// set. Fine for our scale (≲100 docs per container).
  Future<List<Map<String, dynamic>>> query(
    String sql, {
    Map<String, Object?> parameters = const {},
    Object? partitionKey,
    bool crossPartition = false,
  }) async {
    final body = <String, Object?>{
      'query': sql,
      'parameters': parameters.entries
          .map((e) => {'name': e.key, 'value': e.value})
          .toList(),
    };

    final out = <Map<String, dynamic>>[];
    String? continuation;
    do {
      final headers = <String, String>{
        'Content-Type': 'application/query+json',
        'x-ms-documentdb-isquery': 'true',
        if (crossPartition)
          'x-ms-documentdb-query-enablecrosspartition': 'true'
        else if (partitionKey != null)
          ..._pkHeader(partitionKey),
        if (continuation != null) 'x-ms-continuation': continuation,
      };
      final response = await _client._send(
        verb: 'POST',
        resourceType: 'docs',
        resourceLink: _collLink,
        pathSegment: _docsPath(),
        extraHeaders: headers,
        body: body,
      );
      await _ensureOk(response);
      final decoded =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final docs = (decoded['Documents'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      out.addAll(docs);
      continuation = response.headers['x-ms-continuation'];
    } while (continuation != null && continuation.isNotEmpty);
    return out;
  }

  /// Creates a new doc. Fails with 409 if the id already exists.
  Future<Map<String, dynamic>> create(
    Map<String, Object?> doc, {
    required Object partitionKey,
  }) async {
    final response = await _client._send(
      verb: 'POST',
      resourceType: 'docs',
      resourceLink: _collLink,
      pathSegment: _docsPath(),
      extraHeaders: _pkHeader(partitionKey),
      body: doc,
    );
    await _ensureOk(response);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// Creates or replaces a doc. The doc must contain its `id` field.
  Future<Map<String, dynamic>> upsert(
    Map<String, Object?> doc, {
    required Object partitionKey,
  }) async {
    final response = await _client._send(
      verb: 'POST',
      resourceType: 'docs',
      resourceLink: _collLink,
      pathSegment: _docsPath(),
      extraHeaders: {
        ..._pkHeader(partitionKey),
        'x-ms-documentdb-is-upsert': 'true',
      },
      body: doc,
    );
    await _ensureOk(response);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// Replaces an existing doc. Fails with 404 if the id is missing.
  ///
  /// With [ifMatch] — the `_etag` of the doc as it was read — the replace
  /// lands only when nobody wrote the doc since (#223); otherwise Cosmos
  /// answers 412, which surfaces as a [CosmosException] with
  /// [CosmosException.isPreconditionFailed] and nothing is written.
  Future<Map<String, dynamic>> replace(
    String id,
    Map<String, Object?> doc, {
    required Object partitionKey,
    String? ifMatch,
  }) async {
    final response = await _client._send(
      verb: 'PUT',
      resourceType: 'docs',
      resourceLink: _docLink(id),
      pathSegment: _docPath(id),
      extraHeaders: {
        ..._pkHeader(partitionKey),
        if (ifMatch != null) 'If-Match': ifMatch,
      },
      body: doc,
    );
    await _ensureOk(response);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// Deletes a doc. A missing doc is success (idempotent); a missing
  /// container is not (#170).
  Future<void> delete(String id, {required Object partitionKey}) async {
    final response = await _client._send(
      verb: 'DELETE',
      resourceType: 'docs',
      resourceLink: _docLink(id),
      pathSegment: _docPath(id),
      extraHeaders: _pkHeader(partitionKey),
    );
    if (response.statusCode == 404) {
      await _throwIfContainerMissing();
      return;
    }
    await _ensureOk(response);
  }

  /// Transactional batch — all ops succeed or none do. Every op MUST share
  /// the same logical partition key (Cosmos requirement).
  Future<void> executeBatch(
    List<BatchOperation> ops, {
    required Object partitionKey,
  }) async {
    if (ops.isEmpty) return;
    final response = await _client._send(
      verb: 'POST',
      resourceType: 'docs',
      resourceLink: _collLink,
      pathSegment: _docsPath(),
      extraHeaders: {
        ..._pkHeader(partitionKey),
        'x-ms-cosmos-is-batch-request': 'true',
        'x-ms-cosmos-batch-atomic': 'true',
      },
      body: ops.map((o) => o.toJson()).toList(),
    );
    await _ensureOk(response);
  }

  /// A 404 that comes from a missing container, turned into an error that
  /// says so (#170). Before, a document read swallowed it as "no such
  /// document" and the first write then failed with a bare gateway 404,
  /// which reads like a missing document rather than a deployment gap.
  Future<void> _throwIfContainerMissing() async {
    if (!await _client._containerMissing(_collLink)) return;
    throw CosmosException(
      404,
      'Container "$_coll" does not exist in Cosmos database "$_db". '
      'Create it with the partition key listed in README step 3.',
      code: kCosmosContainerNotFound,
    );
  }

  Future<void> _ensureOk(http.Response response) async {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    if (response.statusCode == 404) await _throwIfContainerMissing();
    String message = response.body;
    String? code;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        message = (decoded['message'] as String?) ?? message;
        code = decoded['code'] as String?;
      }
    } catch (_) {
      // body wasn't JSON; keep raw text
    }
    throw CosmosException(
      response.statusCode,
      message,
      code: code,
      activityId: response.headers['x-ms-activity-id'],
    );
  }
}

/// What a read with `If-None-Match` found (#381): the doc as it is stored
/// now ([doc], `null` when there is none), or [notModified] — the doc still
/// has the ETag that was sent, so nothing came over the wire.
@immutable
class CosmosPointRead {
  const CosmosPointRead(this.doc) : notModified = false;

  const CosmosPointRead.notModified() : doc = null, notModified = true;

  final Map<String, dynamic>? doc;
  final bool notModified;

  /// The ETag of [doc] (its `_etag`): what the next read sends as
  /// `If-None-Match`. `null` without a doc.
  String? get etag => switch (doc?['_etag']) {
    final String etag => etag,
    _ => null,
  };
}

/// A container that answers a read with "not modified" when the doc still
/// has the ETag the caller holds (#381): Cosmos' `If-None-Match`, a `304`
/// without a body. The database's own containers do; the local storage and
/// test doubles may.
abstract interface class CosmosConditionalReader {
  Future<CosmosPointRead> readUnlessMatch(
    String id, {
    required Object partitionKey,
    required String etag,
  });
}

/// Reads with `If-None-Match` on any [CosmosContainer] (#381).
extension CosmosReadIfNoneMatch on CosmosContainer {
  /// Reads [id] unless it still has the ETag [ifNoneMatch]: then the answer
  /// is [CosmosPointRead.notModified]. Without [ifNoneMatch] this is a plain
  /// [CosmosContainer.read]. A container that cannot ask the database
  /// ([CosmosConditionalReader]) reads the doc and compares its `_etag`
  /// here: the same answer, without the saving.
  Future<CosmosPointRead> readIfNoneMatch(
    String id, {
    required Object partitionKey,
    String? ifNoneMatch,
  }) async {
    if (ifNoneMatch != null) {
      if (this case final CosmosConditionalReader reader) {
        return reader.readUnlessMatch(
          id,
          partitionKey: partitionKey,
          etag: ifNoneMatch,
        );
      }
    }
    final found = CosmosPointRead(await read(id, partitionKey: partitionKey));
    if (ifNoneMatch != null && found.etag == ifNoneMatch) {
      return const CosmosPointRead.notModified();
    }
    return found;
  }
}

/// The database's own container: [CosmosContainer] with `If-None-Match`
/// (#381). On a subclass rather than on [CosmosContainer] itself, so the
/// local storage and the test doubles that implement [CosmosContainer]'s
/// interface need not: [CosmosReadIfNoneMatch.readIfNoneMatch] falls back
/// to a plain read for them.
class _RestContainer extends CosmosContainer
    implements CosmosConditionalReader {
  _RestContainer(super._client, super._db, super._coll) : super._();

  @override
  Future<CosmosPointRead> readUnlessMatch(
    String id, {
    required Object partitionKey,
    required String etag,
  }) async {
    final response = await _client._send(
      verb: 'GET',
      resourceType: 'docs',
      resourceLink: _docLink(id),
      pathSegment: _docPath(id),
      extraHeaders: {..._pkHeader(partitionKey), 'If-None-Match': etag},
    );
    if (response.statusCode == 304) return const CosmosPointRead.notModified();
    if (response.statusCode == 404) {
      await _throwIfContainerMissing();
      return const CosmosPointRead(null);
    }
    await _ensureOk(response);
    return CosmosPointRead(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }
}

/// One entry in a transactional batch. Mirrors the JSON shape Cosmos expects.
class BatchOperation {
  BatchOperation._(this.operationType, {this.id, this.resourceBody});

  factory BatchOperation.create(Map<String, Object?> doc) =>
      BatchOperation._('Create', resourceBody: doc);

  factory BatchOperation.upsert(Map<String, Object?> doc) =>
      BatchOperation._('Upsert', resourceBody: doc);

  factory BatchOperation.replace(String id, Map<String, Object?> doc) =>
      BatchOperation._('Replace', id: id, resourceBody: doc);

  factory BatchOperation.delete(String id) =>
      BatchOperation._('Delete', id: id);

  final String operationType;
  final String? id;
  final Map<String, Object?>? resourceBody;

  Map<String, Object?> toJson() => {
    'operationType': operationType,
    if (id != null) 'id': id,
    if (resourceBody != null) 'resourceBody': resourceBody,
  };
}
