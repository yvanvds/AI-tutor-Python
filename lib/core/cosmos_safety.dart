// Cosmos safety wrappers. Three concerns:
//
//   1. `safeCosmos` — wraps a one-shot async op; on auth failure (401/403)
//      pushes the CrashRecoveryScreen so the user can reset and re-sign-in.
//   2. `safeCosmosStream` — absorbs errors flowing through a polling
//      stream (logs them, keeps the last good value on screen). The polling
//      source keeps ticking, so a transient blip self-heals on the next
//      fetch instead of flipping every StreamBuilder into an error state.
//   3. `pollingStream` / `pollingRead` — periodic-fetch streams. Cosmos has a
//      change feed but consuming it from a desktop client is awkward; we
//      poll on a fixed cadence instead, and fetch the full result only when
//      something changed (#381): a change stamp for a query
//      ([CosmosChangeStamp]), an ETag for a single doc.
//
// Polling cadence and 429 retry policy are decided here, once. Don't
// relitigate inside individual services. Two cadences (#381):
// [kCosmosPollInterval] for what a student does and what the teacher
// watches live, [kCosmosAuthoredPollInterval] for what the teacher writes.

import 'dart:async';
import 'dart:io';

import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/crash_recovery_screen.dart';
import 'package:flutter/material.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Cadence of the per-student and live polls: progress, turn history, grade
/// proposals, reports, the account, supervision. They show a student's own
/// work and the teacher's live view of the class.
const Duration kCosmosPollInterval = Duration(seconds: 5);

/// Cadence of the data the teacher authors (#381): lessons, instructions,
/// goals, translations, milestones and the `config` docs (`global`,
/// `classes`, `trajecten`). It changes a few times a week, so another
/// machine's edit may take this long to show; an edit shows at once on the
/// machine that made it, because the service calls [refreshCosmosPolls]
/// after the write. Each tick asks only whether anything changed
/// ([authoredPollingStream], [authoredPollingRead]).
const Duration kCosmosAuthoredPollInterval = Duration(minutes: 5);

/// One-shot guard. On 401/403 routes to the recovery screen and rethrows;
/// the caller's UI still sees the failure so it can render an error state.
///
/// Nobody signed in, with the database on the sign-in, is not one of them
/// (#345, [CosmosException.isNotSignedIn]): after a sign-out the sign-in
/// screen is where the user belongs, and the reset would only sign out
/// again. It is rethrown like any other failure.
Future<T> safeCosmos<T>(Future<T> Function() op) async {
  try {
    return await op();
  } on CosmosException catch (e) {
    if (e.isAuthError) {
      debugPrint('safeCosmos: auth error from Cosmos: $e');
      pushCrashScreen(
        appNavigatorKey.currentState,
        const CrashRecoveryScreen.permissionDenied(),
      );
    }
    rethrow;
  }
}

/// Stream guard. `Stream.handleError` *absorbs* the error when the handler
/// returns normally, so consumers never see it: they keep the last value
/// and pick up the next successful poll. Auth errors have already routed
/// to the recovery screen inside `safeCosmos` by the time they get here.
/// Every error is logged (#7) — before, anything that wasn't a 401/403/429
/// vanished without a trace.
Stream<T> safeCosmosStream<T>(Stream<T> source) {
  return source.handleError((Object error, StackTrace stack) {
    final code = error is CosmosException
        ? '${error.statusCode}'
        : 'non-Cosmos';
    debugPrint('safeCosmosStream: $code error absorbed: $error');
  });
}

/// What a poll compares before it fetches a query's full result (#381): the
/// number of docs in one partition, the newest `_ts` and the sum of every
/// `_ts`, from one small aggregate query ([sql], about 90 bytes back instead
/// of the whole result).
///
/// The count catches a delete, the newest `_ts` an add or an edit, and the
/// sum an edit of an older doc in the same second as a newer one. `_ts`
/// counts seconds, so one gap remains: the same doc written twice within
/// the second in which a poll read the stamp shows as one change. The next
/// change closes it.
///
/// The stamp covers a whole partition, so it covers every query within it,
/// whatever its filter: a change outside a query's filter costs one fetch
/// too many, never one too few.
@immutable
class CosmosChangeStamp {
  const CosmosChangeStamp({required this.count, this.newest, this.sum = 0});

  /// What [read] asks, within one partition.
  static const String sql =
      'SELECT VALUE {n: COUNT(1), ts: MAX(c._ts), s: SUM(c._ts)} FROM c';

  /// Reads the stamp of the partition [partitionKey] of [container]. Pages
  /// are added up, in case Cosmos hands an aggregate back in parts.
  static Future<CosmosChangeStamp> read(
    CosmosContainer container, {
    required Object partitionKey,
  }) async {
    final rows = await container.query(sql, partitionKey: partitionKey);
    var count = 0;
    num? newest;
    num sum = 0;
    for (final row in rows) {
      count += (row['n'] as num?)?.toInt() ?? 0;
      final ts = row['ts'];
      if (ts is num && (newest == null || ts > newest)) newest = ts;
      final s = row['s'];
      if (s is num) sum += s;
    }
    return CosmosChangeStamp(count: count, newest: newest, sum: sum);
  }

  final int count;

  /// The newest `_ts`; `null` for an empty partition.
  final num? newest;
  final num sum;

  /// Whether a write may still land with [newest] as its `_ts`, at [now].
  /// Cosmos counts `_ts` in whole seconds: a second write of the same doc
  /// within that second leaves the stamp as it was. [kCosmosStampSettle]
  /// of margin, for this machine's clock against the server's.
  bool isRecentAt(DateTime now) {
    final ts = newest;
    if (ts == null) return false;
    return ts * 1000 >
        now.millisecondsSinceEpoch - kCosmosStampSettle.inMilliseconds;
  }

  @override
  bool operator ==(Object other) =>
      other is CosmosChangeStamp &&
      other.count == count &&
      other.newest == newest &&
      other.sum == sum;

  @override
  int get hashCode => Object.hash(count, newest, sum);

  @override
  String toString() => 'CosmosChangeStamp(n: $count, ts: $newest, s: $sum)';
}

/// Has every running poll of [topic] on this machine fetch now, past its
/// change stamp (#381): what a service calls after it wrote [topic], so the
/// teacher's own edit shows at once and not up to
/// [kCosmosAuthoredPollInterval] later.
///
/// "Now" is [kCosmosRefreshSettle] after the last of a burst of writes — an
/// import writes every goal, and the polls fetch once, after it. A poll in
/// the middle of a fetch fetches again when it is done: that fetch may have
/// started before the write landed.
void refreshCosmosPolls(String topic) =>
    _pollSignals.add(_PollSignal.refresh(topic));

/// How long a poll waits after a [refreshCosmosPolls] for the next one
/// before it fetches (#381).
const Duration kCosmosRefreshSettle = Duration(milliseconds: 200);

/// How long after its newest write a change stamp is not trusted to show
/// the next one ([CosmosChangeStamp.isRecentAt]).
const Duration kCosmosStampSettle = Duration(minutes: 5);

/// Test seam (#381): every running poll on [interval] ticks now, as if its
/// interval had passed — with its change stamp or ETag, as a real tick. A
/// flow cannot wait five minutes for an edit made on another machine.
@visibleForTesting
void debugTickCosmosPolls({Duration interval = kCosmosAuthoredPollInterval}) =>
    _pollSignals.add(_PollSignal.tick(interval));

class _PollSignal {
  const _PollSignal.refresh(String this.topic) : interval = null;
  const _PollSignal.tick(Duration this.interval) : topic = null;

  final String? topic;
  final Duration? interval;
}

final StreamController<_PollSignal> _pollSignals =
    StreamController<_PollSignal>.broadcast();

/// A fetched value, as opposed to "nothing new" (`null`): the value itself
/// may be `null`.
class _Fresh<T> {
  const _Fresh(this.value);
  final T value;
}

/// Polls [fetch] on [interval], emitting each result on the returned stream.
///
/// Contract:
///   - The first emission happens **synchronously after subscribe**, not
///     after one full interval. Goal-tree screens assume a value within the
///     first frame; without this they'd flash a spinner on every navigation.
///   - Errors thrown by [fetch] surface on the stream as errors but do NOT
///     stop polling — a transient 429 or network blip shouldn't kill the
///     subscription.
///   - Single-subscription stream. Cancelling the subscription cancels the
///     timer and aborts any in-flight fetch result.
///   - If a fetch is still running when the timer fires, the tick is
///     skipped — no overlapping requests per stream.
///
/// With [changeStamp] (#381) each tick reads the stamp first and runs
/// [fetch] only when it differs from the stamp of the last successful
/// fetch, or at the first tick: while nothing changed the stream emits
/// nothing. A stamp that cannot be read, or a fetch that fails, is an error
/// on the stream, and the next tick tries again. With [refreshOn], a
/// [refreshCosmosPolls] of that topic runs [fetch] at once, past the stamp.
/// After a fetch with a [CosmosChangeStamp] whose newest write is recent at
/// [clock] ([CosmosChangeStamp.isRecentAt]), the next tick fetches too: a
/// write in the same second would not have moved the stamp.
///
/// Services compose this with `safeCosmos` inside the [fetch] closure when
/// they want auth-error routing:
///
///     pollingStream(() => safeCosmos(() => container.query(...)))
Stream<T> pollingStream<T>(
  Future<T> Function() fetch, {
  Duration interval = kCosmosPollInterval,
  Future<Object?> Function()? changeStamp,
  String? refreshOn,
  DateTime Function() clock = DateTime.now,
}) {
  Object? lastStamp;
  var fetched = false;
  var confirm = false;
  return _poll<T>(
    interval: interval,
    refreshOn: refreshOn,
    tick: ({required bool force}) async {
      if (changeStamp == null) return _Fresh(await fetch());
      // The stamp first: a write that lands between the two reads is in the
      // result or in the next stamp, never lost between them.
      final stamp = await changeStamp();
      if (!force && fetched && !confirm && stamp == lastStamp) return null;
      final value = await fetch();
      lastStamp = stamp;
      fetched = true;
      confirm = stamp is CosmosChangeStamp && stamp.isRecentAt(clock());
      return _Fresh(value);
    },
  );
}

/// Polls one doc with `If-None-Match` (#381), as [pollingStream] polls a
/// query: [read] gets the ETag of the last doc it returned (`null` at the
/// first tick, and while there is no doc) and returns
/// [CosmosReadIfNoneMatch.readIfNoneMatch]'s answer; [decode] turns the doc
/// — `null` when there is none — into the emitted value. A `304` emits
/// nothing, and neither does a doc that is still missing. Same contract as
/// [pollingStream] otherwise; [refreshOn] reads at once, with the ETag
/// (which, unlike a stamp, misses nothing).
Stream<T> pollingRead<T>(
  Future<CosmosPointRead> Function(String? ifNoneMatch) read,
  T Function(Map<String, dynamic>? doc) decode, {
  Duration interval = kCosmosPollInterval,
  String? refreshOn,
}) {
  String? etag;
  var fetched = false;
  var missing = false;
  return _poll<T>(
    interval: interval,
    refreshOn: refreshOn,
    tick: ({required bool force}) async {
      final found = await read(etag);
      if (found.notModified) return null;
      if (fetched && missing && found.doc == null) return null;
      final value = decode(found.doc);
      etag = found.etag;
      missing = found.doc == null;
      fetched = true;
      return _Fresh(value);
    },
  );
}

/// [pollingStream] for data the teacher authors (#381): every
/// [kCosmosAuthoredPollInterval], the full [fetch] only when the
/// [changeStamp] of its partition moved, and at once after a write to
/// [topic] on this machine. With `safeCosmos` around both reads and
/// `safeCosmosStream` around the stream.
Stream<T> authoredPollingStream<T>(
  Future<T> Function() fetch, {
  required Future<CosmosChangeStamp> Function() changeStamp,
  required String topic,
}) => safeCosmosStream(
  pollingStream(
    () => safeCosmos(fetch),
    interval: kCosmosAuthoredPollInterval,
    changeStamp: () => safeCosmos(changeStamp),
    refreshOn: topic,
  ),
);

/// [pollingRead] for one doc the teacher authors (#381): every
/// [kCosmosAuthoredPollInterval] with `If-None-Match`, and at once after a
/// write to [topic] on this machine. With `safeCosmos` around the read and
/// `safeCosmosStream` around the stream.
Stream<T> authoredPollingRead<T>(
  Future<CosmosPointRead> Function(String? ifNoneMatch) read,
  T Function(Map<String, dynamic>? doc) decode, {
  required String topic,
}) => safeCosmosStream(
  pollingRead(
    (etag) => safeCosmos(() => read(etag)),
    decode,
    interval: kCosmosAuthoredPollInterval,
    refreshOn: topic,
  ),
);

/// The timer, the signals and the one-fetch-at-a-time rule shared by
/// [pollingStream] and [pollingRead]. [tick] returns `null` when there is
/// nothing new to emit; `force` is a [refreshCosmosPolls].
Stream<T> _poll<T>({
  required Future<_Fresh<T>?> Function({required bool force}) tick,
  required Duration interval,
  String? refreshOn,
}) {
  late StreamController<T> controller;
  Timer? timer;
  Timer? refreshTimer;
  StreamSubscription<_PollSignal>? signals;
  bool cancelled = false;
  bool inFlight = false;
  bool refreshPending = false;

  Future<void> run({bool force = false}) async {
    if (cancelled) return;
    if (inFlight) {
      // Started before the write may have landed: run again after it.
      if (force) refreshPending = true;
      return;
    }
    inFlight = true;
    try {
      final fresh = await tick(force: force);
      if (!cancelled && fresh != null) controller.add(fresh.value);
    } catch (error, stack) {
      if (!cancelled) controller.addError(error, stack);
    } finally {
      inFlight = false;
    }
    if (refreshPending && !cancelled) {
      refreshPending = false;
      await run(force: true);
    }
  }

  controller = StreamController<T>(
    onListen: () {
      run();
      timer = Timer.periodic(interval, (_) => run());
      signals = _pollSignals.stream.listen((signal) {
        if (signal.topic != null && signal.topic == refreshOn) {
          refreshTimer?.cancel();
          refreshTimer = Timer(kCosmosRefreshSettle, () => run(force: true));
        } else if (signal.interval == interval) {
          run();
        }
      });
    },
    onCancel: () async {
      cancelled = true;
      timer?.cancel();
      timer = null;
      refreshTimer?.cancel();
      refreshTimer = null;
      await signals?.cancel();
      signals = null;
    },
  );

  return controller.stream;
}

/// Azure-aware nuke-and-restart, called from `CrashRecoveryScreen`.
Future<void> resetAuthAndCacheAndExit([
  Future<void> Function()? signOut,
]) async {
  if (signOut != null) {
    try {
      await signOut();
    } catch (e) {
      debugPrint('resetAuthAndCacheAndExit: signOut threw: $e');
    }
  }

  // No local Cosmos response cache today. If/when we add one, wipe it here.

  exit(0);
}
