// #381 — a poll fetches the full result only when something changed. Before,
// every 5 s tick read every lesson, instruction and goal again (~440 KB on
// an idle signed-in app) for data that changes a few times a week.
//
//   - `pollingStream` with a change stamp reads `CosmosChangeStamp` first
//     and runs the full fetch only when the stamp moved, or at the first
//     tick; while nothing changed the stream emits nothing.
//   - `pollingRead` reads one doc with `If-None-Match`: a "not modified"
//     emits nothing.
//   - `refreshCosmosPolls` has the polls of a topic fetch at once, past the
//     stamp: the teacher's own edit shows without waiting for the next tick.
//
// The stamp is read through the in-memory fake, which runs the same query
// interpreter as the stand-alone storage; the REST side of `If-None-Match`
// is in cosmos_client_if_none_match_test.dart.

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/core/cosmos_safety.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_cosmos.dart';

const Duration _interval = Duration(minutes: 5);
const String _pk = 'content';

Map<String, dynamic> _doc(String id, [String body = '']) => {
  'id': id,
  'type': _pk,
  'body': body,
};

/// A stamped poll of every doc in [store], counting its full fetches.
({Stream<List<String>> stream, int Function() fetches}) _stampedPoll(
  InMemoryCosmos store, {
  String? refreshOn,
}) {
  var fetches = 0;
  final stream = pollingStream<List<String>>(
    () async {
      fetches++;
      final docs = await store.container.query(
        'SELECT * FROM c',
        partitionKey: _pk,
      );
      return [for (final d in docs) '${d['id']}:${d['body']}'];
    },
    interval: _interval,
    changeStamp: () =>
        CosmosChangeStamp.read(store.container, partitionKey: _pk),
    refreshOn: refreshOn,
  );
  return (stream: stream, fetches: () => fetches);
}

void main() {
  group('pollingStream with a change stamp', () {
    test('the first tick reads the stamp and the full result right after '
        'subscribe; no full fetch while the stamp is unchanged', () {
      fakeAsync((async) {
        final store = InMemoryCosmos([_doc('a', '1'), _doc('b', '2')]);
        final poll = _stampedPoll(store);
        final values = <List<String>>[];
        final sub = poll.stream.listen(values.add);

        async.flushMicrotasks();
        expect(values, [
          ['a:1', 'b:2'],
        ], reason: 'the first emission does not wait for an interval');
        expect(poll.fetches(), 1);
        expect(store.stampReads, 1);

        async.elapse(_interval * 6);
        expect(store.stampReads, 7, reason: 'one stamp per tick');
        expect(poll.fetches(), 1, reason: 'nothing changed: no full fetch');
        expect(values, hasLength(1), reason: 'and nothing emitted');

        sub.cancel();
      });
    });

    test('a full fetch at the next tick after an edit, an add and a delete '
        'on another machine', () {
      fakeAsync((async) {
        final store = InMemoryCosmos([_doc('a', '1'), _doc('b', '2')]);
        final poll = _stampedPoll(store);
        final values = <List<String>>[];
        final sub = poll.stream.listen(values.add);
        async.flushMicrotasks();

        // An edit: same count, a newer `_ts`.
        store.upsert(_doc('a', '1b'));
        async.elapse(_interval);
        expect(poll.fetches(), 2);
        expect(values.last, ['a:1b', 'b:2']);

        // An add: one more doc.
        store.upsert(_doc('c', '3'));
        async.elapse(_interval);
        expect(poll.fetches(), 3);
        expect(values.last, ['a:1b', 'b:2', 'c:3']);

        // A delete: one doc fewer.
        store.delete('b');
        async.elapse(_interval);
        expect(poll.fetches(), 4);
        expect(values.last, ['a:1b', 'c:3']);

        async.elapse(_interval * 3);
        expect(poll.fetches(), 4);
        expect(values, hasLength(4));
        sub.cancel();
      });
    });

    test('two stamps differ when any of count, newest or sum does: an older '
        'doc edited in the same second as the newest moves only the sum', () {
      const before = CosmosChangeStamp(count: 2, newest: 9, sum: 14);
      expect(before, const CosmosChangeStamp(count: 2, newest: 9, sum: 14));
      expect(
        before,
        isNot(const CosmosChangeStamp(count: 2, newest: 9, sum: 18)),
      );
      expect(
        before,
        isNot(const CosmosChangeStamp(count: 3, newest: 9, sum: 14)),
      );
      expect(
        before,
        isNot(const CosmosChangeStamp(count: 2, newest: 10, sum: 14)),
      );
    });

    test('a doc written twice in one second, the stamp read in between: '
        'the stamp does not move, and the next tick fetches anyway while '
        'that second may not be over', () {
      fakeAsync((async) {
        final clock = async.getClock(DateTime.utc(2026, 12, 9, 10));
        final seconds = clock.now().millisecondsSinceEpoch ~/ 1000;
        // One doc, written at `seconds`: the stamp of the partition.
        var body = 'first';
        const stamp = CosmosChangeStamp(count: 1);
        final stampNow = CosmosChangeStamp(
          count: stamp.count,
          newest: seconds,
          sum: seconds,
        );
        var fetches = 0;
        final values = <String>[];
        final sub = pollingStream<String>(
          () async {
            fetches++;
            return body;
          },
          interval: _interval,
          changeStamp: () async => stampNow,
          clock: clock.now,
        ).listen(values.add);
        async.flushMicrotasks();
        expect(values, ['first']);

        // Written again in the same second: the same `_ts`, the same stamp.
        body = 'second';
        async.elapse(_interval);
        expect(fetches, 2, reason: 'the stamp was recent: fetched anyway');
        expect(values.last, 'second');

        // Five minutes on, that second is long over: the stamp holds again.
        async.elapse(_interval * 3);
        expect(fetches, 2);
        sub.cancel();
      });
    });

    test('CosmosChangeStamp.isRecentAt: within kCosmosStampSettle of its '
        'newest write, never for an empty partition', () {
      final now = DateTime.utc(2026, 12, 9, 10);
      final seconds = now.millisecondsSinceEpoch ~/ 1000;
      CosmosChangeStamp at(int ts) =>
          CosmosChangeStamp(count: 1, newest: ts, sum: ts);
      expect(at(seconds).isRecentAt(now), isTrue);
      expect(at(seconds + 30).isRecentAt(now), isTrue, reason: 'clock skew');
      expect(
        at(seconds - kCosmosStampSettle.inSeconds + 1).isRecentAt(now),
        isTrue,
      );
      expect(
        at(seconds - kCosmosStampSettle.inSeconds).isRecentAt(now),
        isFalse,
      );
      expect(const CosmosChangeStamp(count: 0).isRecentAt(now), isFalse);
    });

    test('CosmosChangeStamp.read adds up the pages of an aggregate', () async {
      final rows = [
        {'n': 2, 'ts': 7, 's': 13},
        {'n': 1, 'ts': 9, 's': 9},
        {'n': 0, 's': 0},
      ];
      final stamp = await CosmosChangeStamp.read(
        _RowsContainer(rows),
        partitionKey: _pk,
      );
      expect(stamp, const CosmosChangeStamp(count: 3, newest: 9, sum: 22));
    });

    test('a stamp that cannot be read is an error on the stream, and the '
        'next tick tries again', () {
      fakeAsync((async) {
        var stampCalls = 0;
        var fetches = 0;
        final values = <int>[];
        final errors = <Object>[];
        final sub = pollingStream<int>(
          () async => ++fetches,
          interval: _interval,
          changeStamp: () async {
            stampCalls++;
            if (stampCalls == 2) throw CosmosException(503, 'blip');
            return const CosmosChangeStamp(count: 1, newest: 1, sum: 1);
          },
        ).listen(values.add, onError: errors.add);

        async.flushMicrotasks();
        async.elapse(_interval);
        expect(errors.single, isA<CosmosException>());
        async.elapse(_interval);
        expect(stampCalls, 3);
        expect(fetches, 1, reason: 'the stamp came back unchanged');
        expect(values, [1]);
        sub.cancel();
      });
    });

    test('a full fetch that fails does not keep the new stamp: the next '
        'tick fetches again', () {
      fakeAsync((async) {
        var stamp = 1;
        var fetches = 0;
        final values = <int>[];
        final errors = <Object>[];
        final sub = pollingStream<int>(
          () async {
            fetches++;
            if (fetches == 2) throw CosmosException(503, 'blip');
            return fetches;
          },
          interval: _interval,
          changeStamp: () async => stamp,
        ).listen(values.add, onError: errors.add);
        async.flushMicrotasks();

        stamp = 2;
        async.elapse(_interval);
        expect(errors, hasLength(1));
        async.elapse(_interval);
        expect(
          fetches,
          3,
          reason: 'the stamp of the failed fetch was not kept',
        );
        expect(values, [1, 3]);
        async.elapse(_interval);
        expect(fetches, 3);
        sub.cancel();
      });
    });

    test('cancelling stops the stamp and the fetch: nothing after the '
        'sign-out (#345)', () {
      fakeAsync((async) {
        final store = InMemoryCosmos([_doc('a')]);
        final poll = _stampedPoll(store, refreshOn: 'content');
        final sub = poll.stream.listen((_) {});
        async.flushMicrotasks();
        final reads = store.reads;

        sub.cancel();
        store.upsert(_doc('a', 'changed'));
        refreshCosmosPolls('content');
        async.elapse(_interval * 4);
        expect(store.reads, reads);
      });
    });
  });

  group('refreshCosmosPolls', () {
    test('fetches the polls of its topic at once, past the stamp; other '
        'topics and plain ticks keep waiting', () {
      fakeAsync((async) {
        final store = InMemoryCosmos([_doc('a', '1')]);
        final content = _stampedPoll(store, refreshOn: 'content');
        final other = _stampedPoll(store, refreshOn: 'goals');
        final values = <List<String>>[];
        final subs = [
          content.stream.listen(values.add),
          other.stream.listen((_) {}),
        ];
        async.flushMicrotasks();
        expect(content.fetches(), 1);

        // The write on this machine.
        store.container.upsert(_doc('a', '2'), partitionKey: _pk);
        refreshCosmosPolls('content');
        async.elapse(kCosmosRefreshSettle);
        expect(content.fetches(), 2);
        expect(values.last, ['a:2']);
        expect(other.fetches(), 1, reason: 'another topic');

        // Past the stamp: a refresh fetches even when it did not move.
        refreshCosmosPolls('content');
        async.elapse(kCosmosRefreshSettle);
        expect(content.fetches(), 3);

        for (final s in subs) {
          s.cancel();
        }
      });
    });

    test('a burst of writes is one fetch, after the last', () {
      fakeAsync((async) {
        final store = InMemoryCosmos([_doc('a', '1')]);
        final poll = _stampedPoll(store, refreshOn: 'content');
        final sub = poll.stream.listen((_) {});
        async.flushMicrotasks();

        for (var i = 0; i < 20; i++) {
          refreshCosmosPolls('content');
          async.elapse(kCosmosRefreshSettle ~/ 2);
        }
        expect(poll.fetches(), 1, reason: 'still writing');
        async.elapse(kCosmosRefreshSettle);
        expect(poll.fetches(), 2);
        sub.cancel();
      });
    });

    test('a refresh during a fetch fetches again after it: that fetch may '
        'have read the doc before the write', () {
      fakeAsync((async) {
        var fetches = 0;
        final values = <int>[];
        final sub = pollingStream<int>(
          () async {
            fetches++;
            await Future<void>.delayed(const Duration(seconds: 1));
            return fetches;
          },
          interval: _interval,
          changeStamp: () async => 'same',
          refreshOn: 'content',
        ).listen(values.add);

        // The first fetch is under way when the refresh lands.
        async.elapse(kCosmosRefreshSettle);
        refreshCosmosPolls('content');
        async.elapse(kCosmosRefreshSettle);
        expect(fetches, 1);
        async.elapse(const Duration(seconds: 2));
        expect(fetches, 2);
        expect(values, [1, 2]);
        sub.cancel();
      });
    });
  });

  group('the live cadence (#387)', () {
    test('CosmosChangeStamp.readAcross adds up one _ts per doc over every '
        'partition, and moves with an edit, an add and a delete', () async {
      final store = InMemoryCosmos([
        {'id': 'u1_s1', 'uid': 'u1'},
        {'id': 'u2_s1', 'uid': 'u2'},
      ]);
      final before = await CosmosChangeStamp.readAcross(store.container);
      expect(before.count, 2);
      final ts = [for (final k in store.docs.keys) store.read(k)!['_ts']];
      expect(before.newest, ts.reduce((a, b) => a > b ? a : b));
      expect(before.sum, ts.reduce((a, b) => a + b));
      expect(store.stampReads, 1);

      store.upsert({'id': 'u1_s1', 'uid': 'u1', 'x': 1});
      final edited = await CosmosChangeStamp.readAcross(store.container);
      expect(edited, isNot(before));
      store.upsert({'id': 'u3_s1', 'uid': 'u3'});
      final added = await CosmosChangeStamp.readAcross(store.container);
      expect(added.count, 3);
      store.delete('u3_s1');
      expect(await CosmosChangeStamp.readAcross(store.container), edited);
    });

    test('a write the clock calls recent: one more fetch at the next tick, '
        'then none while nothing moves — not one at every tick for five '
        'minutes', () {
      fakeAsync((async) {
        final clock = async.getClock(DateTime.utc(2026, 12, 10, 10));
        // Cosmos' `_ts`: the second of the write, by the server's clock —
        // here the same as this machine's.
        int second() => clock.now().millisecondsSinceEpoch ~/ 1000;
        var writes = 1;
        var writtenAt = second();
        var fetches = 0;
        final sub = pollingStream<int>(
          () async => ++fetches,
          changeStamp: () async => CosmosChangeStamp(
            count: 1,
            newest: writtenAt,
            sum: writtenAt + writes,
          ),
          clock: clock.now,
        ).listen((_) {});
        async.flushMicrotasks();
        expect(fetches, 1);

        // The stamp holds: one tick to confirm, then nothing.
        async.elapse(kCosmosPollInterval);
        expect(fetches, 2, reason: 'the write may share its second');
        async.elapse(kCosmosPollInterval * 12);
        expect(fetches, 2, reason: 'a minute idle on the 5 s cadence');

        writes++;
        writtenAt = second();
        async.elapse(kCosmosPollInterval);
        expect(fetches, 3);
        async.elapse(kCosmosPollInterval);
        expect(fetches, 4, reason: 'confirmed once');
        async.elapse(kCosmosPollInterval * 12);
        expect(fetches, 4);
        sub.cancel();
      });
    });

    test('debugRunningPolls counts the running polls per interval, until '
        'they are cancelled', () {
      fakeAsync((async) {
        final before = debugRunningPolls();
        int on(Duration interval) =>
            (debugRunningPolls()[interval] ?? 0) - (before[interval] ?? 0);
        final live = pollingStream<int>(() async => 1).listen((_) {});
        final authored = _stampedPoll(InMemoryCosmos()).stream.listen((_) {});
        async.flushMicrotasks();
        expect(on(kCosmosPollInterval), 1);
        expect(on(_interval), 1);
        live.cancel();
        authored.cancel();
        async.flushMicrotasks();
        expect(on(kCosmosPollInterval), 0);
        expect(on(_interval), 0);
      });
    });
  });

  test('debugTickCosmosPolls ticks the polls of its interval, with their '
      'stamp', () {
    fakeAsync((async) {
      final store = InMemoryCosmos([_doc('a', '1')]);
      final authored = _stampedPoll(store);
      final values = <List<String>>[];
      final sub = authored.stream.listen(values.add);
      var live = 0;
      final liveSub = pollingStream<int>(() async => ++live).listen((_) {});
      async.flushMicrotasks();

      debugTickCosmosPolls(interval: _interval);
      async.flushMicrotasks();
      expect(store.stampReads, 2);
      expect(authored.fetches(), 1, reason: 'the stamp did not move');

      store.upsert(_doc('a', '2'));
      debugTickCosmosPolls(interval: _interval);
      async.flushMicrotasks();
      expect(values.last, ['a:2']);
      expect(live, 1, reason: 'a 5 s poll is not on that interval');

      sub.cancel();
      liveSub.cancel();
    });
  });

  group('pollingRead (If-None-Match)', () {
    ({Stream<String?> stream, List<String?> sent}) readPoll(
      InMemoryCosmos store,
    ) {
      final sent = <String?>[];
      final stream = pollingRead<String?>(
        (etag) {
          sent.add(etag);
          return store.container.readIfNoneMatch(
            'global',
            partitionKey: 'config',
            ifNoneMatch: etag,
          );
        },
        (doc) => doc?['model'] as String?,
        interval: _interval,
      );
      return (stream: stream, sent: sent);
    }

    test('sends the ETag it holds; "not modified" emits nothing, a changed '
        'doc emits once', () {
      fakeAsync((async) {
        final store = InMemoryCosmos([
          {'id': 'global', 'type': 'config', 'model': 'gpt-5'},
        ]);
        final poll = readPoll(store);
        final values = <String?>[];
        final sub = poll.stream.listen(values.add);

        async.flushMicrotasks();
        expect(values, ['gpt-5']);
        expect(poll.sent, [null], reason: 'the first read has no ETag');

        async.elapse(_interval * 3);
        expect(values, ['gpt-5']);
        expect(store.notModified, 3);
        expect(poll.sent.skip(1), everyElement(store.etagOf('global')));

        store.upsert({'id': 'global', 'type': 'config', 'model': 'gpt-4o'});
        async.elapse(_interval);
        expect(values, ['gpt-5', 'gpt-4o']);
        async.elapse(_interval);
        expect(values, hasLength(2));
        sub.cancel();
      });
    });

    test('a missing doc emits once, and again when it is there', () {
      fakeAsync((async) {
        final store = InMemoryCosmos();
        final poll = readPoll(store);
        final values = <String?>[];
        final sub = poll.stream.listen(values.add);

        async.flushMicrotasks();
        async.elapse(_interval * 2);
        expect(values, [null]);

        store.upsert({'id': 'global', 'type': 'config', 'model': 'gpt-5'});
        async.elapse(_interval);
        expect(values, [null, 'gpt-5']);

        store.delete('global');
        async.elapse(_interval);
        expect(values, [null, 'gpt-5', null]);
        sub.cancel();
      });
    });

    test('a container that cannot ask the database compares the `_etag` '
        'itself: the same answer', () async {
      final store = InMemoryCosmos([
        {'id': 'global', 'type': 'config', 'model': 'gpt-5'},
      ]);
      final plain = _PlainContainer(store.container);
      final first = await plain.readIfNoneMatch('global', partitionKey: 'x');
      expect(first.doc?['model'], 'gpt-5');
      expect(first.etag, store.etagOf('global'));
      final again = await plain.readIfNoneMatch(
        'global',
        partitionKey: 'x',
        ifNoneMatch: first.etag,
      );
      expect(again.notModified, isTrue);
      expect(plain.reads, 2, reason: 'a plain read both times');
    });
  });
}

/// A container with only [CosmosContainer]'s own reads, as most test
/// doubles and the local storage are.
class _PlainContainer implements CosmosContainer {
  _PlainContainer(this._inner);
  final CosmosContainer _inner;
  int reads = 0;

  @override
  Future<Map<String, dynamic>?> read(
    String id, {
    required Object partitionKey,
  }) {
    reads++;
    return _inner.read(id, partitionKey: partitionKey);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Hands every query back [_rows], as Cosmos would hand back the pages of
/// an aggregate one after the other.
class _RowsContainer implements CosmosContainer {
  _RowsContainer(this._rows);
  final List<Map<String, dynamic>> _rows;

  @override
  Future<List<Map<String, dynamic>>> query(
    String sql, {
    Map<String, Object?> parameters = const {},
    Object? partitionKey,
    bool crossPartition = false,
  }) async => _rows;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
