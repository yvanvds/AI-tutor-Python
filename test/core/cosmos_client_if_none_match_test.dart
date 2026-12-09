// Issue #381 — the polled single-doc reads (`config/global`, a lesson, an
// instruction, a goal) send the ETag they hold as `If-None-Match`, and
// Cosmos' `304 Not Modified` — no body — comes back as
// `CosmosPointRead.notModified`, so an unchanged doc costs no download.
//
// The client is driven over `MockClient`, as in cosmos_client_if_match_test.

import 'dart:convert';

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/cosmos_test_auths.dart';

CosmosClient _client(Future<http.Response> Function(http.Request) handler) {
  return CosmosClient.withHttpClient(
    endpoint: Uri.parse('https://example.documents.azure.com/'),
    auth: _access.make(),
    httpClient: MockClient(handler),
    transientRetryBaseDelay: Duration.zero,
  );
}

const Map<String, Object?> _doc = {
  'id': 'global',
  'type': 'config',
  'Model': 'gpt-5',
  '_etag': '"00000000-0000-0000-0000-000000000001"',
};

/// The auth of the running test (#306): every test runs with both.
late CosmosTestAuth _access;

void main() {
  forEachCosmosAuth((access) {
    setUp(() => _access = access());

    test('without an ETag: a plain GET, and the doc with its ETag', () async {
      final sent = <http.Request>[];
      final client = _client((request) async {
        sent.add(request);
        return http.Response(jsonEncode(_doc), 200);
      });

      final found = await client
          .container('config')
          .readIfNoneMatch('global', partitionKey: 'config');

      expect(found.notModified, isFalse);
      expect(found.doc?['Model'], 'gpt-5');
      expect(found.etag, _doc['_etag']);
      expect(sent.single.method, 'GET');
      expect(sent.single.url.path, endsWith('/docs/global'));
      expect(sent.single.headers.containsKey('If-None-Match'), isFalse);
    });

    test('with an ETag: sent as If-None-Match; a 304 is "not modified", '
        'once — not retried, not an error', () async {
      final sent = <http.Request>[];
      final client = _client((request) async {
        sent.add(request);
        return http.Response('', 304);
      });

      final found = await client
          .container('config')
          .readIfNoneMatch(
            'global',
            partitionKey: 'config',
            ifNoneMatch: _doc['_etag'] as String,
          );

      expect(found.notModified, isTrue);
      expect(found.doc, isNull);
      expect(sent, hasLength(1));
      expect(sent.single.headers['If-None-Match'], _doc['_etag']);
      expect(sent.single.headers['x-ms-documentdb-partitionkey'], '["config"]');
    });

    test(
      'with an ETag of a doc that changed: the new doc and its ETag',
      () async {
        final client = _client(
          (_) async => http.Response(
            jsonEncode({..._doc, 'Model': 'gpt-4o', '_etag': '"2"'}),
            200,
          ),
        );

        final found = await client
            .container('config')
            .readIfNoneMatch(
              'global',
              partitionKey: 'config',
              ifNoneMatch: '"1"',
            );

        expect(found.notModified, isFalse);
        expect(found.doc?['Model'], 'gpt-4o');
        expect(found.etag, '"2"');
      },
    );

    test('a doc that is gone: no doc, as a plain read answers', () async {
      final client = _client((request) async {
        // The container itself is there (#170): only the doc is missing.
        if (!request.url.path.contains('/docs')) {
          return http.Response(jsonEncode({'id': 'config'}), 200);
        }
        return http.Response(
          jsonEncode({
            'code': 'NotFound',
            'message':
                'Entity with the specified id does not exist in the system.',
          }),
          404,
        );
      });

      final found = await client
          .container('config')
          .readIfNoneMatch(
            'global',
            partitionKey: 'config',
            ifNoneMatch: '"1"',
          );

      expect(found.notModified, isFalse);
      expect(found.doc, isNull);
      expect(found.etag, isNull);
    });

    test('any other failure throws, as a plain read does', () async {
      final client = _client(
        (_) async => http.Response(
          jsonEncode({'code': 'Forbidden', 'message': 'no'}),
          403,
        ),
      );

      await expectLater(
        client
            .container('config')
            .readIfNoneMatch(
              'global',
              partitionKey: 'config',
              ifNoneMatch: '"1"',
            ),
        throwsA(
          isA<CosmosException>().having((e) => e.statusCode, 'status', 403),
        ),
      );
    });
  });
}
