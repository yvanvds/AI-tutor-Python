// Composite doc-id conventions for Cosmos containers that combine multiple
// keys into a single id. Keep in one place so reads and writes can't drift.

import 'dart:math';

class CosmosDocId {
  /// Doc id for the `progress` container.
  static String progress(String uid, String goalId) => '${uid}_$goalId';

  /// Doc id for the `status_reports` container.
  static String statusReport(String uid, String goalId) => '${uid}_$goalId';

  /// Doc id for the `progress_history` container. ISO timestamp prefix
  /// keeps ids monotonically sortable; the random suffix avoids collisions
  /// for samples written within the same millisecond.
  static String progressHistory(DateTime at, {Random? random}) {
    final r = random ?? _random;
    final suffix = r.nextInt(1 << 32).toRadixString(36).padLeft(7, '0');
    return '${at.toUtc().toIso8601String()}_$suffix';
  }

  /// Doc id for the `turn_history` container. Same shape as
  /// `progressHistory` — sortable timestamp prefix + random suffix.
  static String turnHistory(DateTime at, {Random? random}) {
    final r = random ?? _random;
    final suffix = r.nextInt(1 << 32).toRadixString(36).padLeft(7, '0');
    return '${at.toUtc().toIso8601String()}_$suffix';
  }

  /// Doc id for the `playground_files` container. The name is already
  /// restricted by `PlaygroundFileStore.normalizeName` to letters, digits,
  /// spaces, `-` and `_`, so it can never contain a character Cosmos rejects
  /// in an id (`/`, `\`, `?`, `#`) or a leading/trailing space.
  static String playgroundFile(String uid, String name) => '${uid}_$name';

  /// Doc id for the `grade_proposals` container (#99): one proposal per
  /// student per milestone.
  static String gradeProposal(String uid, String milestoneId) =>
      '${uid}_$milestoneId';

  /// Doc id for the `reports` container (#150): one published report per
  /// student per milestone. Same shape as the proposal it is published
  /// from, in its own container.
  static String publishedReport(String uid, String milestoneId) =>
      '${uid}_$milestoneId';

  /// Single global config doc.
  static const String globalConfig = 'global';

  /// The school's classes and their lessons (#218), next to [globalConfig]
  /// in the `config` container.
  static const String classes = 'classes';

  /// The school's trajecten (#355): which root goals each learning path
  /// holds, in its order. In the `config` container, next to [classes].
  static const String trajecten = 'trajecten';

  /// Doc id of [place] (1, 2 or 3) on the class podium of [className] for
  /// [subgoalId] (#221), in the `podium` container (#338):
  /// `podium_6EWI_<subgoal>_1`. The class name is trimmed, and a
  /// character Cosmos refuses in an id (`/`, `\`, `?`, `#`) or white space
  /// becomes `-`. `tooling/badges/podium_backfill.py` builds the same id.
  static String podium(String className, String subgoalId, int place) =>
      'podium_${_idSafe(className.trim())}_${_idSafe(subgoalId)}_$place';

  static String _idSafe(String part) =>
      part.replaceAll(RegExp(r'[/\\?#\s]'), '-');

  static final Random _random = Random();
}
