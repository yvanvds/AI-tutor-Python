// The traject the signed-in student follows (#355): the traject of their
// class, else the default one — see `traject.dart`.
//
// Read once where it is needed, never polled on a student's laptop (as the
// class list for supervision, #219): the conductor reads it for every walk
// to the next subgoal and every recheck slot ([studentRootGoalsProvider],
// `TutorService`'s `getRootGoals`), and the Leerpad and the theory view once
// per visit ([studentTrajectProvider]). A teacher who gives a class another
// traject is followed from the next walk and the next visit on.
//
// A read that fails — no network, a timeout, a 403 — never stops the
// student: the goals may well have loaded, and the path is only how they are
// ordered. [StudentTrajectReader] falls back on what it read last, and
// without that on every root goal in `order`, the path as it was before
// trajecten; logged either way. A doc that is not there (404) is no failure:
// it is "no trajecten".
//
// The stand-alone app follows the default traject of its bundle: it has no
// classes.
//
// The milestones the conductor reads (#356, [studentMilestonesProvider])
// are those of the student's traject: a milestone of another traject is no
// deadline of theirs, even on a root goal both trajecten share.

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/core/cosmos_client.dart';
import 'package:ai_tutor_python/services/account/account_service.dart';
import 'package:ai_tutor_python/services/classes/classes_service.dart';
import 'package:ai_tutor_python/services/classes/school_class.dart';
import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:ai_tutor_python/services/goal/goals_service.dart';
import 'package:ai_tutor_python/services/grading/milestone.dart';
import 'package:ai_tutor_python/services/grading/milestone_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'traject.dart';
import 'trajecten_service.dart';

/// What a student follows: the school's [trajecten] — `null` when they
/// could not be read and none were read before — and the [traject] of their
/// class, `null` for every root goal in `order`.
typedef StudentTrajectReading = ({TrajectList? trajecten, Traject? traject});

/// Reads the traject a student follows, and keeps the last trajecten and
/// class list it read for when a read fails.
///
/// Both are the school's, the same for every student, so they are kept
/// across reads for whichever student is signed in; only the class name is
/// the student's.
class StudentTrajectReader {
  /// [config] defaults to `CosmosPaths.config()`, looked up at every read.
  StudentTrajectReader({CosmosContainer? config}) : _configOverride = config;

  final CosmosContainer? _configOverride;
  TrajectList? _lastTrajecten;
  ClassList? _lastClasses;

  /// The traject a student of class [className] follows: the traject of
  /// that class in `config/classes`, else the default traject — for a
  /// student without a class (`''`), a class that is not in the list, a
  /// class without `trajectId`, and a `trajectId` that is not in
  /// `config/trajecten` (logged). `null` is every root goal in `order`: no
  /// `config/trajecten` doc, as before #355.
  ///
  /// Never fails on the database. A read of `config/trajecten` that fails
  /// uses the trajecten read last, and without those it is every root goal
  /// in `order`; a read of the class list that fails uses the class list
  /// read last — the class's last known traject — and without one the
  /// default traject. Each fallback is logged. Not through `safeCosmos`: a
  /// 403 on this small doc is no reason to send the student to the
  /// recovery screen.
  ///
  /// The class list is read only when the doc exists and the student has a
  /// class.
  Future<Traject?> read({required String className}) async =>
      (await readFollowed(className: className)).traject;

  /// [read], with the trajecten it was decided on: what the student's
  /// milestones are told apart by ([milestonesFollowed]).
  Future<StudentTrajectReading> readFollowed({
    required String className,
  }) async {
    final trajecten = await _orLast(
      () => TrajectenService.readOnce(container: _configOverride),
      last: _lastTrajecten,
      keep: (v) => _lastTrajecten = v,
      what: 'config/trajecten',
      instead: 'every root goal in order',
    );
    if (trajecten == null || !trajecten.isStored) {
      return (trajecten: trajecten, traject: null);
    }
    final name = className.trim();
    if (name.isEmpty) {
      return (trajecten: trajecten, traject: trajecten.defaultTraject);
    }
    final classes = await _orLast(
      () => ClassesService.readOnce(container: _configOverride),
      last: _lastClasses,
      keep: (v) => _lastClasses = v,
      what: 'config/classes',
      instead: 'the default traject',
    );
    return (
      trajecten: trajecten,
      traject: trajecten.followedWith(classes?.byName(name)?.trajectId),
    );
  }

  /// [read] now, kept when it works; on a failure the value [last] read
  /// before — `null` when there is none — and a log line.
  static Future<T?> _orLast<T>(
    Future<T> Function() read, {
    required T? last,
    required void Function(T) keep,
    required String what,
    required String instead,
  }) async {
    try {
      final value = await read();
      keep(value);
      return value;
    } on Object catch (e) {
      debugPrint(
        'StudentTrajectReader: $what not read ($e); '
        '${last == null ? instead : 'the one read last'} instead',
      );
      return last;
    }
  }
}

/// Reads the traject the signed-in student follows, now: the class on their
/// account, no class in the stand-alone app.
typedef ReadStudentTraject = Future<Traject?> Function();

/// The one [StudentTrajectReader] of the app, for as long as it runs: the
/// trajecten and class list it read last are its fallback.
final _studentTrajectReaderInstance = Provider<StudentTrajectReader>(
  (ref) => StudentTrajectReader(),
);

/// The signed-in student's class; none in the stand-alone app.
String _studentClassName(Ref ref) => ref.read(appModeProvider) is StandaloneMode
    ? ''
    : ref.read(accountServiceProvider)?.className ?? '';

/// The app's [ReadStudentTraject], over one [StudentTrajectReader] for as
/// long as the app runs. Override it in tests that run the conductor or the
/// tutor without a database.
final studentTrajectReaderProvider = Provider<ReadStudentTraject>((ref) {
  final reader = ref.watch(_studentTrajectReaderInstance);
  return () => reader.read(className: _studentClassName(ref));
});

/// [studentTrajectReaderProvider] with the trajecten it was decided on
/// ([StudentTrajectReader.readFollowed]), over the same reader.
final studentTrajectReadingProvider =
    Provider<Future<StudentTrajectReading> Function()>((ref) {
      final reader = ref.watch(_studentTrajectReaderInstance);
      return () => reader.readFollowed(className: _studentClassName(ref));
    });

/// The milestones among [all] that belong to [traject] (#356): those that
/// name it, and for the default traject those that name none or a traject
/// that is not in [trajecten] (`TrajectList.followedIdOf`). Without
/// trajecten — none stored, not known, or a `null` traject (every root goal
/// in `order`) — every milestone, as before trajecten.
List<Milestone> milestonesFollowed(
  Iterable<Milestone> all, {
  required TrajectList? trajecten,
  required Traject? traject,
}) {
  if (trajecten == null || !trajecten.isStored || traject == null) {
    return all.toList();
  }
  return [
    for (final m in all)
      if (trajecten.followedIdOf(m.trajectId) == traject.id) m,
  ];
}

/// The milestones of the traject the signed-in student follows (#356): what
/// the conductor reads for the recheck slot's core LOs and order (#275). A
/// milestone of another traject is not the student's deadline, also not on
/// a subgoal both trajecten share. Read fresh at every call, as the
/// traject. A traject that cannot be read is logged and read as every
/// milestone, as before trajecten; a failed read of the milestones
/// themselves is the caller's (the conductor then works without them).
final studentMilestonesProvider = Provider<Future<List<Milestone>> Function()>(
  (ref) => () async {
    final all = await ref.read(milestoneServiceProvider).getAllOnce();
    StudentTrajectReading? reading;
    try {
      reading = await ref.read(studentTrajectReadingProvider)();
    } on Object catch (e) {
      debugPrint('studentMilestones: traject not read ($e); every milestone');
    }
    return milestonesFollowed(
      all,
      trajecten: reading?.trajecten,
      traject: reading?.traject,
    );
  },
);

/// The root goals of the traject the signed-in student follows, in its
/// order (#355): what the conductor walks to the next subgoal and looks
/// back over for a recheck, and what the instruction generator reads. Read
/// fresh at every call: the class may have changed traject since the last
/// walk. A traject that cannot be read never stops the walk: anything the
/// reader still throws is logged and read as every root goal in `order`.
final studentRootGoalsProvider = Provider<Future<List<Goal>> Function()>(
  (ref) => () async {
    Traject? traject;
    try {
      traject = await ref.read(studentTrajectReaderProvider)();
    } on Object catch (e) {
      debugPrint(
        'studentRootGoals: traject not read ($e); every root goal in order',
      );
    }
    return ref.read(goalsServiceProvider).getRootGoalsOnce(traject: traject);
  },
);

/// The traject the signed-in student follows, read once for as long as
/// something watches it — the Leerpad, the theory view — and again when the
/// class on their account changes. `null` (as data) is every root goal in
/// `order`. An error here is logged and passed on; the Leerpad and the
/// theory view read it as every root goal in `order`, never as an error.
final studentTrajectProvider = FutureProvider.autoDispose<Traject?>((
  ref,
) async {
  ref.watch(accountServiceProvider.select((a) => a?.className ?? ''));
  try {
    return await ref.watch(studentTrajectReaderProvider)();
  } on Object catch (e) {
    debugPrint('studentTrajectProvider: traject not read ($e)');
    rethrow;
  }
});
