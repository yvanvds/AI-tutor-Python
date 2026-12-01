// Trajecten: several learning paths in one school database (#355).
//
// A traject is a name and an ordered list of root goals. Trajecten may share
// root goals: the question bank, the lessons, the translations, the
// `lo_beliefs` and the progress hang on the subgoal and stay shared, so a
// student who changes class keeps what they mastered — a shared goal is
// finished in the new traject at once.
//
// One doc, `trajecten`, in the `config` container (partition `/type`, next
// to `global` and `classes`):
//
//     {id: "trajecten", type: "config",
//      trajecten: [{id, name, rootGoalIds: [...]}], defaultTrajectId}
//
// A class in `config/classes` names the traject it follows (`trajectId`,
// `SchoolClass.trajectId`); a student follows the traject of their class.
// No class, a class without `trajectId`, or a `trajectId` that is not in the
// list: the default traject. No doc at all: one default traject with every
// root goal in `order` — the path as it was before trajecten, so nothing
// changes for a school that never made one. That last case is a `null`
// traject everywhere in the app ([trajectRoots], `CurriculumOrder`).
//
// The order of the subgoals within a root goal stays the goal's own `order`.

import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:flutter/foundation.dart';

/// The id of the default traject in a doc made from scratch: the one that
/// holds every root goal in `order` until the teacher changes it.
const String kDefaultTrajectId = 'standaard';

/// The name of that traject.
const String kDefaultTrajectName = 'Standaard';

/// The root goals among [goals] in the order the student follows them:
/// [traject]'s root goals in its order — an id that is not a root goal in
/// [goals] (deleted, or a subgoal by mistake) is skipped, and so is a second
/// mention of one — or, for a `null` traject, every root goal in `order`.
///
/// The one place that decides "the root goals of my traject, in order":
/// `GoalsService.getRootGoalsOnce` and `CurriculumOrder` both read it.
List<Goal> trajectRoots(Iterable<Goal> goals, Traject? traject) {
  final roots = goals.where((g) => g.parentId == null);
  if (traject == null) {
    return roots.toList()..sort((a, b) => a.order.compareTo(b.order));
  }
  final byId = {for (final g in roots) g.id: g};
  final seen = <String>{};
  return [
    for (final id in traject.rootGoalIds)
      if (seen.add(id) && byId[id] != null) byId[id]!,
  ];
}

/// One traject: a name and its root goals, first to last.
@immutable
class Traject {
  const Traject({
    required this.id,
    required this.name,
    this.rootGoalIds = const [],
    this.extra = const {},
  });

  /// The key a class names in `trajectId`. Never changes.
  final String id;

  /// What the teacher calls it.
  final String name;

  /// Its root goals, in the order the student follows them.
  final List<String> rootGoalIds;

  /// Fields on the stored entry this build does not know, written back as
  /// they were (as `SchoolClass.extra`).
  final Map<String, dynamic> extra;

  /// `null` for an entry without an id. A missing name reads as the id; an
  /// id in [rootGoalIds] that is not a string, or empty, is left out.
  static Traject? fromMap(Object? map) {
    if (map is! Map) return null;
    final id = map['id'];
    if (id is! String || id.trim().isEmpty) return null;
    final name = map['name'];
    final raw = map['rootGoalIds'];
    return Traject(
      id: id.trim(),
      name: name is String && name.trim().isNotEmpty ? name.trim() : id.trim(),
      rootGoalIds: List<String>.unmodifiable([
        if (raw is List)
          for (final r in raw)
            if (r is String && r.isNotEmpty) r,
      ]),
      extra: {
        for (final entry in map.entries)
          if (!const {'id', 'name', 'rootGoalIds'}.contains(entry.key))
            '${entry.key}': entry.value,
      },
    );
  }

  Map<String, dynamic> toMap() => {
    ...extra,
    'id': id,
    'name': name,
    'rootGoalIds': rootGoalIds,
  };

  /// Whether root goal [rootGoalId] is in this traject.
  bool contains(String rootGoalId) => rootGoalIds.contains(rootGoalId);

  /// The root goals of this traject among [goals], in its order
  /// ([trajectRoots]).
  List<Goal> rootsIn(Iterable<Goal> goals) => trajectRoots(goals, this);

  Traject copyWith({String? name, List<String>? rootGoalIds}) => Traject(
    id: id,
    name: name ?? this.name,
    rootGoalIds: rootGoalIds == null
        ? this.rootGoalIds
        : List<String>.unmodifiable(rootGoalIds),
    extra: extra,
  );

  @override
  bool operator ==(Object other) =>
      other is Traject &&
      other.id == id &&
      other.name == name &&
      listEquals(other.rootGoalIds, rootGoalIds) &&
      mapEquals(other.extra, extra);

  @override
  int get hashCode => Object.hash(id, name, Object.hashAll(rootGoalIds));

  @override
  String toString() => 'Traject($id: ${rootGoalIds.join(', ')})';
}

/// Every traject the school has: the `trajecten` doc in `config`.
@immutable
class TrajectList {
  const TrajectList({
    this.trajecten = const [],
    this.defaultTrajectId = kDefaultTrajectId,
    this.isStored = true,
  });

  /// No doc: one default traject with every root goal in `order`, which the
  /// app reads as a `null` traject. What [TrajectList.fromDoc] makes of a
  /// missing doc.
  static const TrajectList none = TrajectList(isStored: false);

  /// The doc as stored; `null` (no doc) is [none]. An entry without an id is
  /// left out, and an id that is there twice is kept once (the first). A
  /// missing or empty `defaultTrajectId` is [kDefaultTrajectId].
  factory TrajectList.fromDoc(Map<String, dynamic>? doc) {
    if (doc == null) return none;
    final raw = doc['trajecten'];
    final byId = <String, Traject>{};
    if (raw is List) {
      for (final entry in raw) {
        final traject = Traject.fromMap(entry);
        if (traject != null) byId.putIfAbsent(traject.id, () => traject);
      }
    }
    final defaultId = doc['defaultTrajectId'];
    return TrajectList(
      trajecten: List<Traject>.unmodifiable(byId.values),
      defaultTrajectId: defaultId is String && defaultId.trim().isNotEmpty
          ? defaultId.trim()
          : kDefaultTrajectId,
    );
  }

  /// The list as a teacher meets it before the doc exists: one default
  /// traject holding [rootGoalIds] — every root goal, in `order` — so the
  /// first edit stores what students already followed. A stored list stays
  /// as it is.
  TrajectList orDefault(List<String> rootGoalIds) => isStored
      ? this
      : TrajectList(
          trajecten: [
            Traject(
              id: kDefaultTrajectId,
              name: kDefaultTrajectName,
              rootGoalIds: List<String>.unmodifiable(rootGoalIds),
            ),
          ],
        );

  /// The trajecten, in the order the teacher put them.
  final List<Traject> trajecten;

  /// The traject of every class without one of its own, of every student
  /// without a class, and of the stand-alone app.
  final String defaultTrajectId;

  /// Whether the doc exists. Without it there is one default traject with
  /// every root goal in `order`, and nothing is stored about it.
  final bool isStored;

  /// The `trajecten` field of the doc.
  List<Map<String, dynamic>> toMaps() => [for (final t in trajecten) t.toMap()];

  /// The traject with id [id], `null` for one that is not in the list.
  Traject? byId(String id) {
    for (final t in trajecten) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// The default traject; `null` when it is every root goal in `order`: no
  /// doc, or a `defaultTrajectId` that is not in the list (logged).
  Traject? get defaultTraject {
    if (!isStored) return null;
    final found = byId(defaultTrajectId);
    if (found == null) {
      debugPrint(
        'Trajecten: default traject "$defaultTrajectId" is not in the list; '
        'every root goal in order instead',
      );
    }
    return found;
  }

  /// The traject a class with [trajectId] follows: that traject when it is
  /// in the list, else the default ([defaultTraject]) — for a class without
  /// one (`null` or empty), and for an id that is not in the list (logged).
  /// `null` is every root goal in `order`.
  Traject? followedWith(String? trajectId) {
    final id = trajectId?.trim() ?? '';
    if (id.isEmpty || !isStored) return defaultTraject;
    final found = byId(id);
    if (found == null) {
      debugPrint(
        'Trajecten: traject "$id" is not in the list; the default traject '
        'instead',
      );
      return defaultTraject;
    }
    return found;
  }

  /// The id of the traject a class with [trajectId] follows, as
  /// [followedWith] decides it but without the log and by id: [trajectId]
  /// when it is in the list, else [defaultTrajectId]. What the teacher's
  /// pages show next to a class (#356).
  String followedIdOf(String? trajectId) {
    final id = trajectId?.trim() ?? '';
    return id.isNotEmpty && byId(id) != null ? id : defaultTrajectId;
  }

  /// The traject whose name is [name] up to case, leaving out [except] (the
  /// traject being renamed): what a new or renamed traject may not be
  /// called.
  Traject? clashWith(String name, {String? except}) {
    final key = name.trim().toLowerCase();
    for (final t in trajecten) {
      if (t.id == except) continue;
      if (t.name.toLowerCase() == key) return t;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is TrajectList &&
      other.isStored == isStored &&
      other.defaultTrajectId == defaultTrajectId &&
      listEquals(other.trajecten, trajecten);

  @override
  int get hashCode =>
      Object.hash(isStored, defaultTrajectId, Object.hashAll(trajecten));
}
