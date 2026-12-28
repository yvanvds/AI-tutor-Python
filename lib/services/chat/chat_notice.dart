/// Locale-independent description of a system line the tutor flow wants to
/// show in chat (issue #23).
///
/// Services (`TutorService`, `Conductor`, `OpenaiConnector`, the response
/// parser) have no `BuildContext`, so they never produce user-facing text.
/// They emit a [ChatNotice]; `ChatService` stores it on the system message's
/// metadata and the chat widget resolves it against `AppLocalizations` at
/// render time — which also means a language switch re-renders the pills
/// already on screen.
enum ChatNoticeKind {
  /// "Something went wrong with the tutor: {cause}". [ChatNotice.cause]
  /// carries the underlying failure.
  tutorFailed,

  /// "The session could not start: {cause}".
  sessionStartFailed,

  /// Cosmos transient failure that outlived the client's retries.
  databaseUnavailable,

  /// OpenAI request timed out (connect or idle).
  tutorTimeout,

  /// Socket / HTTP failure reaching OpenAI.
  tutorUnreachable,

  /// Stream ended before the envelope closed.
  replyTruncated,

  /// The reply's prose carried a run of characters from an alphabet the
  /// tutor does not write in — a stray token out of a small model (#147).
  /// See `services/tutor/responses/script_guard.dart`.
  replyGarbled,

  /// An account on its own key has none stored, so the call was not made
  /// (#126). Points at Options → OpenAI API key.
  ownKeyMissing,

  /// OpenAI refused the key the user stored on this device (HTTP 401,
  /// #126). Points at Options → OpenAI API key.
  ownKeyRejected,

  /// OpenAI refused the school's key (HTTP 401, #126). Nothing the student
  /// can fix: points at the teacher.
  schoolKeyInvalid,

  /// The account is on the school's key, and the school has none: no
  /// `ApiKey` on `config/global` and no fallback (#337). The call was not
  /// made. Points at the teacher.
  schoolKeyMissing,

  /// Retry requested with nothing to retry.
  noPreviousRequest,

  /// Assistant returned no text at all.
  emptyResponse,

  /// Assistant text was neither an envelope nor legacy JSON. `args[0]` is
  /// the raw text.
  unparseableResponse,

  /// Envelope META carried a `type` no handler knows. `args[0]` is the type.
  unknownResponseType,

  /// A parsed response that no dispatch entry matched.
  unknownResponse,

  /// A `complete_code` exercise arrived with nothing removed — no blank for
  /// the student to fill in, so there is no exercise (#78).
  exerciseWithoutBlank,

  /// A `multiple_choice` question had options that look the same in a tile
  /// — the same text but for whitespace or empty lines at the end — and
  /// could not be asked: the key looked the same as a distractor, or too
  /// few options were left once they were merged (#254).
  optionsLookAlike,

  subgoalDeletedRedirect,
  noGoalsLeft,

  /// Nothing is open any more after the subgoal the student chose (#400,
  /// CONDUCTOR_POLICY §1.7), while an earlier one is: the student chooses
  /// where to go on. The chat draws it with a button to the Leerpad.
  chooseNextSubgoal,
  emptyObjectives,
  preparingExercise,
  feedbackDegraded,

  /// The app picked the subgoal the student practises next (at session
  /// start and after a finished subgoal). `args[0]` is its Dutch title,
  /// [ChatNotice.goalId] its id (#212).
  newGoalSelected,

  /// The session opens with one review question on an older subgoal
  /// (#102, CONDUCTOR_POLICY §1.5). `args[0]` is that subgoal's Dutch
  /// title, [ChatNotice.goalId] its id.
  warmUpReview,

  /// One check question on an earlier subgoal in the middle of practice
  /// (#187, CONDUCTOR_POLICY §2.6). `args[0]` is that subgoal's Dutch
  /// title, [ChatNotice.goalId] its id.
  recheck,

  /// The next check question on the same LO, after a right answer on the
  /// one before (#275, CONDUCTOR_POLICY §2.6). `args[0]` and
  /// [ChatNotice.goalId] as for [recheck].
  recheckAgain,

  /// The oefeningen are on a subgoal the student picked back up from the
  /// Leerpad (#280, CONDUCTOR_POLICY §1.6), and "Verder" there goes back to
  /// the goal in progress. `args[0]` is the subgoal's Dutch title,
  /// [ChatNotice.goalId] its id.
  selfChosenSubgoal,

  /// `args[0]` / `args[1]` are `QuestionDifficulty` names (before / after).
  difficultyChanged,

  submitViaEditor,

  /// A message typed next to the theory page went out as a question about
  /// the page (#132) while a question the student answers in the chat
  /// waited (#324): it did not count as that answer. The chat draws it
  /// with a button that goes back to the question.
  pageQuestionNotAnAnswer,

  /// The student picked the answer key of a multiple-choice question, and
  /// the grader said that key is wrong (#374, CONDUCTOR_POLICY §3.8): the
  /// question had a mistake, and the pick does not count.
  disputedKeyPicked,

  /// The grader said the question itself is wrong, contradicts itself or
  /// leaves out what the answer depends on (#374, CONDUCTOR_POLICY §3.8):
  /// what was not right in the answer does not count against the student.
  questionFlawed,

  /// Verbatim text authored elsewhere (an LLM `error` reply, an unknown
  /// exception's `toString()`). `args[0]` is the text.
  raw,
}

class ChatNotice {
  const ChatNotice(this.kind, {this.args = const [], this.cause, this.goalId});

  /// Verbatim text that has no localized form.
  factory ChatNotice.raw(String text) =>
      ChatNotice(ChatNoticeKind.raw, args: [text]);

  final ChatNoticeKind kind;
  final List<String> args;
  final ChatNotice? cause;

  /// For a notice about a goal whose `args[0]` is that goal's Dutch title
  /// ([ChatNoticeKind.warmUpReview], [ChatNoticeKind.recheck],
  /// [ChatNoticeKind.recheckAgain], [ChatNoticeKind.newGoalSelected],
  /// [ChatNoticeKind.selfChosenSubgoal]): the goal's id, so the chat pill
  /// names it in the app language (#211, #212) — and in a new language
  /// after a switch, like the rest of the pill.
  final String? goalId;

  static const String metadataKey = 'notice';

  /// This notice with `args[0]` replaced by [title]: the goal [goalId]'s
  /// title in the language the pill is shown in.
  ChatNotice withGoalTitle(String title) => ChatNotice(
    kind,
    args: [title, ...args.skip(1)],
    cause: cause,
    goalId: goalId,
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (args.isNotEmpty) 'args': args,
    if (cause != null) 'cause': cause!.toJson(),
    if (goalId != null) 'goalId': goalId,
  };

  /// Inverse of [toJson]; `null` for anything that is not a notice map.
  static ChatNotice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kindName = raw['kind'];
    if (kindName is! String) return null;
    ChatNoticeKind? kind;
    for (final k in ChatNoticeKind.values) {
      if (k.name == kindName) {
        kind = k;
        break;
      }
    }
    if (kind == null) return null;
    final rawArgs = raw['args'];
    final args = rawArgs is List
        ? rawArgs.map((a) => a.toString()).toList(growable: false)
        : const <String>[];
    final goalId = raw['goalId'];
    return ChatNotice(
      kind,
      args: args,
      cause: fromJson(raw['cause']),
      goalId: goalId is String ? goalId : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChatNotice &&
      other.kind == kind &&
      other.cause == cause &&
      other.goalId == goalId &&
      _listEquals(other.args, args);

  @override
  int get hashCode => Object.hash(kind, cause, goalId, Object.hashAll(args));

  @override
  String toString() => 'ChatNotice(${toJson()})';

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
