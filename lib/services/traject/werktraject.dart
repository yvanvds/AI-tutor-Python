// The teacher's werktraject (#356): which traject the teacher works on.
//
// With more than one traject the teacher's pages would list every root goal
// of every traject. The werktraject, chosen in the top bar, narrows Goals,
// Lesson content, Questions and Milestones to the root goals of one traject,
// in the traject's order. "Alle doelen" ([Werktraject.all]) shows every root
// goal by `order`, those in no traject included — the pages as they were
// before trajecten.
//
// The choice is the device's, like the Students table options (#95): kept in
// SharedPreferences, never on the account. A chosen traject that is not in
// the list (any more) — removed on another pc — reads as "Alle doelen"; the
// stored choice is left alone until the teacher picks again.
//
// A school without `config/trajecten` has one default traject with every
// root goal in `order` (`TrajectList.orDefault`): the picker offers it, and
// it shows what "Alle doelen" shows until the first write stores it.

import 'package:ai_tutor_python/services/goal/goal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'traject.dart';
import 'trajecten_service.dart';

/// SharedPreferences key of the chosen werktraject: a traject id; nothing
/// stored is "Alle doelen".
const String kWerktrajectPrefsKey = 'werktraject';

/// The werktraject chosen on this device: a traject id, or `null` for "Alle
/// doelen". Hydrated from SharedPreferences on first read.
class WerktrajectChoice extends Notifier<String?> {
  bool _chosen = false;

  @override
  String? build() {
    _hydrate();
    return null;
  }

  Future<void> _hydrate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // A choice made before the store answered is the newer one.
      if (!_chosen) state = prefs.getString(kWerktrajectPrefsKey);
    } on Object catch (e) {
      debugPrint('Werktraject: stored choice not read ($e)');
    }
  }

  /// Works on traject [id] from now on — `null`: "Alle doelen" — and keeps
  /// that for the next launch on this device.
  Future<void> choose(String? id) async {
    _chosen = true;
    state = id;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (id == null) {
        await prefs.remove(kWerktrajectPrefsKey);
      } else {
        await prefs.setString(kWerktrajectPrefsKey, id);
      }
    } on Object catch (e) {
      debugPrint('Werktraject: choice not stored ($e)');
    }
  }
}

final werktrajectChoiceProvider = NotifierProvider<WerktrajectChoice, String?>(
  WerktrajectChoice.new,
);

/// What the teacher's pages show: the root goals of [traject] in its order,
/// or — "Alle doelen" — every root goal by `order`.
@immutable
class Werktraject {
  const Werktraject._() : traject = null, everyRootInOrder = false;

  /// "Alle doelen": every root goal by `order`, those in no traject too.
  static const Werktraject all = Werktraject._();

  /// [traject] of a stored list, or — [everyRootInOrder] — the default
  /// traject of a school without the doc, which is every root goal in
  /// `order`.
  const Werktraject.of(Traject this.traject, {this.everyRootInOrder = false});

  /// The traject worked on; `null` is "Alle doelen".
  final Traject? traject;

  /// The default traject of a school without `config/trajecten`: it holds
  /// every root goal, in `order`, and has no list of its own yet.
  final bool everyRootInOrder;

  bool get isAll => traject == null;

  /// The root goals among [goals] these pages show, first to last.
  List<Goal> roots(Iterable<Goal> goals) =>
      trajectRoots(goals, everyRootInOrder ? null : traject);

  @override
  bool operator ==(Object other) =>
      other is Werktraject &&
      other.traject == traject &&
      other.everyRootInOrder == everyRootInOrder;

  @override
  int get hashCode => Object.hash(traject, everyRootInOrder);
}

/// The werktraject: the chosen one in the school's list of trajecten, else
/// "Alle doelen" — nothing chosen, the list not read yet, or a traject that
/// is not in it (any more).
final werktrajectProvider = Provider<Werktraject>((ref) {
  final id = ref.watch(werktrajectChoiceProvider);
  if (id == null) return Werktraject.all;
  final list = ref.watch(trajectenServiceProvider);
  if (list == null) return Werktraject.all;
  final traject = list.orDefault(const []).byId(id);
  if (traject == null) {
    debugPrint('Werktraject: "$id" is not a traject (any more); all goals');
    return Werktraject.all;
  }
  return Werktraject.of(traject, everyRootInOrder: !list.isStored);
});
