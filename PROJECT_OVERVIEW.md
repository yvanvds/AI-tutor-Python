<!-- META
last_updated_commit: 6a5f1676de7a5e77e7593f35f8f57a59523dd076
last_updated_at: 2026-05-09
-->

# PROJECT_OVERVIEW

## 1. High-level summary

`ai_tutor_python` is a Flutter desktop application that acts as a personalised Python tutor for students. A "study lamp" shell — dark by default, with a light palette and a follow-the-system option in Options (#32) — hosts a sidebar of sections (session, leerpad, options, plus teacher-only goals / lesson content / instructions / students) and a top-bar mode switcher (`SessionMode.explain | practice | playground`) that swaps between three workspace modes: a markdown-rendered explanation canvas tied to teacher-authored lesson content, a Python editor + runner with optional chat panel, and a free-coding playground. Multiple-choice quizzes are not a separate mode — they take over the workspace whenever an `ActiveMcq` is in flight. Behind the UI, a probabilistic LLM-backed tutor maintains a per-student Beta-distribution belief over each Learning Objective (LO) inside every subgoal, calibrates question difficulty per student, persists every graded turn for audit, and lets teachers edit the prompts and lesson content that shape its behaviour. Identity is tied to the school's Microsoft Entra tenant. Built and used by a Python teacher (Yvan) for his own classroom; the UI is localized, with English as the base language and Dutch as the shipped translation (#23).

## 2. Tech stack

- **Flutter SDK constraint:** Dart `^3.13.1` in both [pubspec.yaml](pubspec.yaml) and [packages/py_runner/pubspec.yaml](packages/py_runner/pubspec.yaml) (#61). CI pins the toolchain that carries it — `FLUTTER_VERSION: 3.47.1` in [.github/workflows/build.yml](.github/workflows/build.yml) (#60) — so the `dart format` gate there is reproducible locally.
- **Target platforms:** Windows desktop only. `distribute_options.yaml` packages a Windows `.exe` installer; an in-app updater reads the **GitHub Releases API** ([core/github_release.dart](lib/core/github_release.dart)), offers the update in a dismissible bar, and installs it per-user with a relaunch. See "Update channel" in §8.

### Key packages (from [pubspec.yaml](pubspec.yaml))

**State / DI**
- `flutter_riverpod` — DI and reactivity; services are declared as `Provider` / `NotifierProvider` / `StateProvider` singletons and consumed via `ref.watch` / `ref.read` in `ConsumerWidget` / `ConsumerState`.
- `provider` — used only inside `flutter_chat_ui`'s custom-composer contract; not project-wide.

**Backend**
- `http` + `crypto` — used by the hand-rolled [core/cosmos_client.dart](lib/core/cosmos_client.dart) to talk to Azure Cosmos DB's REST API (no third-party Cosmos SDK).
- `url_launcher` — opens the system browser for the Microsoft Entra OAuth flow.
- `shared_preferences` — persists the Entra token bundle, the per-user OpenAI key, the language, the theme choice and the per-device AI model override (#32), and the GitHub token from the device flow (#57).

**AI / LLM**
- `dart_openai` — pinned to a fork at `https://github.com/yvanvds/openai.git`. The connector uses `chat.completions` (`OpenAI.instance.chat.create` / `createStream`) plus a hand-rolled `<TEXT>...</TEXT><META>{...}</META>` envelope (see [services/tutor/responses/envelope_assembler.dart](lib/services/tutor/responses/envelope_assembler.dart)).
- `envied` (+ `envied_generator`) — obfuscates `OPEN_AI_API_KEY` and `COSMOS_KEY` from `.env` into [services/tutor/env.g.dart](lib/services/tutor/env.g.dart) and [services/config/azure_config.g.dart](lib/services/config/azure_config.g.dart). The same generator reads the *public* `GITHUB_OAUTH_CLIENT_ID` into [services/github/github_oauth_config.g.dart](lib/services/github/github_oauth_config.g.dart) — deliberately not obfuscated, since the device flow has no secret (#57).

**Code execution**
- `py_runner` — local Flutter package at [packages/py_runner/](packages/py_runner/) wrapping a long-lived `host.py` subprocess via `InstallerPyHostLocator`.

**Editor / UI**
- `flutter_code_editor`, `flutter_highlight`, `highlight` — the Python editor and its theming. Custom syntax map in [theme/code_theme.dart](lib/theme/code_theme.dart) replaces the default `monokai-sublime`.
- `flutter_chat_ui`, `flutter_chat_core`, `flyer_chat_text_message`, `flyer_chat_system_message`, `flyer_chat_text_stream_message` — the chat panel; the stream-message variant renders the in-flight tutor reply while it's still arriving.
- `gpt_markdown` — backs the new [widgets/tutor_markdown.dart](lib/widgets/tutor_markdown.dart) widget used for tutor-authored copy in chat bubbles, MCQ prompts, and MCQ feedback.
- `fl_chart` — line charts in the teacher's per-student detail drawer.
- `multi_split_view` — resizable editor / output split inside `PracticeView`.
- `lottie`, `loading_animation_widget`, `audioplayers` — confetti splash, spinner, sound effects.
- `flutter_svg` (#220) — the badge glyphs, game-icons.net SVGs under `assets/badges/` (CC BY 3.0), tinted by the frame.
- `google_fonts` (Inter Tight + JetBrains Mono per [theme/app_theme.dart](lib/theme/app_theme.dart)), `file_picker`. A bundled `monospace` family (`assets/fonts/SVBasicManual*.ttf`) is also declared.

**Misc**
- `path`, `path_provider`, `pub_semver`, `uuid`, `collection`.

**Dev**
- `flutter_test`, `integration_test`, `mocktail`, `fake_async`, `flutter_lints`, `build_runner`.

### Python execution approach

Python runs via `py_runner`, a local Flutter package at [packages/py_runner/](packages/py_runner/). `PyRunner` (configured with `InstallerPyHostLocator`) manages a long-lived Python host subprocess (`host.py`). `OutputService.run(code)` ([services/output/output_service.dart](lib/services/output/output_service.dart)) starts the host if needed, submits the code string, and streams `stdout`/`stderr` lines into `lines` (`ValueNotifier<List<OutputLine>>`). `OutputService.stop()` cancels the run handle; `OutputService.clear()` resets the visible log without touching an in-flight run. Interactive `input()` calls surface as `InputRequest` objects on `pendingInputRequest` and are rendered as an inline text field in [features/session/widgets/output_panel.dart](lib/features/session/widgets/output_panel.dart). There is no sandboxing — student code runs in a child process with full filesystem/network access.

### AI provider

OpenAI's chat.completions API, called via `dart_openai` (forked) in [services/tutor/openai_connector.dart](lib/services/tutor/openai_connector.dart). Both a non-streaming `sendRequest` and a streaming `sendRequestStream` (emitting `StreamTextDelta` / `StreamCompleted` / `StreamFailed` chunks) are exposed; the tutor service prefers streaming for student-facing question turns and uses non-streaming for grader and status calls. The connector also carries an opt-in `reasoning_effort` (currently hard-coded to `'low'`) for gpt-5 / o-series models. The model name comes from the Cosmos `config/global` doc (field `Model`), defaulting to `gpt-4o`. The API key is the build-time obfuscated `Env.apiKey`; per-user override via locally-stored OpenAI key is *saved* but not actually wired into `OpenaiConnector` (see TODOs).

History is managed client-side with three parallel logs capped at 50 entries each: `_allHistory` (across sessions), `_sessionHistory` and `_exerciseHistory` (the current question chain; both restart on a `newSession` call). Each `sendRequest` chooses one of `includeAll | includeSession | exercise | newSession` (#184): question generation goes out on `newSession` with a `recent_questions` block (the last 12 questions, kept by `RecentQuestions` in the tutor service), grading/hint/dialogue calls on `exercise`, the status report on `includeAll`. `instructions` is passed as a system message on every call; the user-turn content is a JSON string built by `QuestionFormatter`.

The model is required to wrap every reply in a `<TEXT>...</TEXT><META>{...}</META>` envelope. [EnvelopeAssembler](lib/services/tutor/responses/envelope_assembler.dart) parses this incrementally so the streaming path can flush visible text before `<META>` arrives. The legacy JSON-only output path is still supported as a fallback (handled in [ai_response_parser.dart](lib/services/tutor/responses/ai_response_parser.dart)).

## 3. Project structure

```
lib/
├── main.dart                    # App entry; silent token refresh, auth + key gate, mounts AppShell
├── crash_recovery_screen.dart   # Shown on FlutterError or Cosmos auth failure
├── create_text_theme.dart       # Google Fonts text-theme helper (legacy; new theme is in theme/)
├── version.dart                 # const String kAppVersion
│
├── l10n/                        # NEW (#23) — app_en.arb / app_nl.arb, generated/ AppLocalizations,
│                                #   chat_notice_text.dart (runtime notices → translated strings)
│
├── theme/                       # Design tokens and theme
│   ├── app_theme.dart                # buildAppTheme([AppPalette]) + AppMono (mono/tnum text styles)
│   ├── tokens.dart                   # AppPalette (dark + light) behind the flat AppColors accessors (#32);
│   │                                 #   AppSpacing / AppRadius / AppDurations / AppCurves
│   ├── badge_style.dart              # NEW (#220) — a badge's frame shape, tier colours (muted metals from the
│   │                                 #   palette) and glyph size, in one place for the teacher's review
│   └── code_theme.dart               # Syntax highlighting map for the Python editor
│
├── core/
│   ├── chat_request_type.dart   # enum of every request kind sent to the AI
│   ├── chat_response_type.dart  # parallel enum (declared but lightly used)
│   ├── question_difficulty.dart # easy | medium | hard
│   ├── answer_quality.dart      # wrong | partial | correct
│   ├── cosmos_client.dart       # Hand-rolled Cosmos REST client + BatchOperation
│   ├── cosmos_paths.dart        # Single source of truth for container handles + CosmosPartitions
│   │                            #   + kStudentAccess (#306): per container, read and write / read / none
│   │                            #   for students with the user's own sign-in (README role table)
│   ├── cosmos_doc_id.dart       # Composite id conventions (incl. turnHistory)
│   ├── cosmos_safety.dart       # safeCosmos / safeCosmosStream / pollingStream
│   ├── github_release.dart      # NEW (#50) — reads the GitHub Releases API + the .sha256 asset
│   ├── update_controller.dart   # NEW (#47) — UpdatePhase/UpdateState + check/apply/dismiss; no IO
│   ├── update_bootstrap.dart    # NEW (#47) — the only update file that touches network/disk/process
│   ├── update_info.dart         # UpdateInfo, isNewer, downloadToTemp (progress), verifySha256, runInstallerAndExit
│   ├── keep_until.dart          # NEW (#228) — KeepUntil: a day of the year (MM-DD) at midnight Belgian
│   │                            #   time, `after(turnAt)` and the `ttl` in seconds for a write now
│   ├── debounce.dart            # Generic debounce util
│   └── date_format.dart         # formatTs(DateTime) — yyyy-MM-dd HH:mm
│
├── services/                    # All declared as Riverpod providers
│   ├── auth/auth_service.dart   # Entra OAuth (PKCE + loopback) + token cache; authServiceProvider + isTeacherProvider
│   ├── account/                 # Account model (now embeds StudentCalibration) + AccountService
│   ├── chat/chat_service.dart   # Wraps flutter_chat InMemoryChatController; stream + MCQ helpers
│   ├── code/code_service.dart   # Wraps flutter_code_editor CodeController
│   ├── clipboard/               # NEW (#334) — in_app_clipboard.dart (what the student copied inside the app, memory only), paste_policy.dart (blockedPasteLedgerProvider, the BlockExternalPaste switch)
│   ├── config/                  # GlobalConfigService, AzureConfig (envied), LocalApiKeyStorage,
│   │                            #   LocaleService (#23), ThemeService + resolveAppPalette (#32),
│   │                            #   ModelPreference — per-device model override (#32)
│   ├── classes/                 # NEW (#218) — SchoolClass / LessonSlot / ClassList (the config/classes
│   │                            #   doc), ClassesService + classesServiceProvider, classLessonsProvider;
│   │                            #   SchoolClass.trajectId + ClassesService.setTrajectId (#355)
│   ├── traject/                 # NEW (#355) — several learning paths in one database (the config/trajecten doc):
│   │                            #   traject.dart: Traject / TrajectList / trajectRoots (the one place for "the root
│   │                            #   goals of a traject, in order"); trajecten_service.dart: TrajectenService +
│   │                            #   trajectenServiceProvider (polled for the teacher, read-modify-write writes);
│   │                            #   student_traject.dart: StudentTrajectReader (falls back on what it read last),
│   │                            #   studentTrajectReaderProvider, studentRootGoalsProvider (the conductor's root goals),
│   │                            #   studentTrajectProvider (once per Leerpad / theory-view visit),
│   │                            #   studentMilestonesProvider (#356: the conductor's milestones — those of the
│   │                            #   student's traject, milestonesFollowed);
│   │                            #   werktraject.dart (#356): the teacher's werktraject — WerktrajectChoice /
│   │                            #   werktrajectChoiceProvider (per device, SharedPreferences) and werktrajectProvider
│   │                            #   (Werktraject.roots: the traject's root goals, or "Alle doelen")
│   ├── supervision/             # SupervisionSource (#100): supervised = in the lesson time of the
│   │                            #   student's class, 10 min margin (ScheduleSupervisionSource, #219);
│   │                            #   provenance_gap.dart: the teacher-only home-vs-class check (#107); no_progress.dart: the in-lesson "stuck" alert (#229)
│   ├── github/                  # NEW (#57) — GitHubDeviceFlow (OAuth device flow, scope public_repo),
│   │                            #   GitHubIssueService, GitHubOAuthConfig (envied GITHUB_OAUTH_CLIENT_ID)
│   ├── playground/              # NEW — PlaygroundFileStore (#19) + PlaygroundFilesService and
│   │                            #   PlaygroundSyncService over the per-uid `playground_files` container (#31)
│   ├── debug/debug_session_recorder.dart  # Circular buffer (200 turns) of TurnRecord events; mirrors persisted turn_history doc and any follow-up the grader emitted
│   │
│   ├── content/                 # NEW — authored explanation blocks linked from goals
│   │   ├── content.dart                  # Content model (id mirrors subgoal id)
│   │   └── content_service.dart          # cachedAll / watchAll / watchById / upsert / delete; reassign moves the lesson's translations too (#206); upsert patches the cache (#208)
│   │
│   ├── translation/             # NEW (#206) — translations of lessons and goal texts, `translations` container
│   │   ├── translation.dart              # Translation model (content_/goal_/objective_ doc ids), kSourceLanguage 'nl', kTranslationLanguages / kContentLanguages, sourceHash helpers, TranslationStatus (missing / current / stale, #208)
│   │   ├── translation_service.dart      # watchLanguage / listLanguage (tolerant) + upsert / delete / moveContent (throw)
│   │   ├── translations_provider.dart    # translationsProvider: LanguageTranslations of appLocaleProvider (contentFor / goalFor / objectiveFor); languageTranslationsProvider(language) for the teacher's editors, with put / remove, and contentTranslationStatuses (#208) / goalTranslationStatuses (#210)
│   │   └── localized_text.dart           # localizedContent / localizedGoal → text + isFallback / isStale; localizedContentProvider(contentId) — the theory page and its content question (#207); localizedGoalOf(goal) — what the student-facing goal widgets watch (#210); localizedGoalByIdOf(goalId, title, description) — for a notice that kept only the goal's id and Dutch text: the goal-reached splash, the level-up subtitle, the warm-up / recheck chat pills (#211), the "new goal selected" pill (#212)
│   │
│   ├── goal/
│   │   ├── goal.dart                     # Unified root + subgoal type; new subgoal-only fields: teachingTips, allowChains, objectives[LO], contentId (`moduleId` is gone since #356)
│   │   ├── learning_objective.dart       # NEW — embedded LO: id, statement, kind (recall|apply|predict|reason), weight, optional
│   │   ├── goals_service.dart            # CRUD + reparent + DnD + import/export (v2 envelope; Add vs Replace; preserves contentId across re-imports); getRootGoalsOnce(traject:) (#355); createRoot returns the new id (#356)
│   │   ├── curriculum_order.dart         # CurriculumOrder(goals, traject:) — the Leerpad's order: the traject's root goals in its order (#355), subgoals by `order`; also the theory view's paging (#272)
│   │   ├── goal_selection_notifier.dart  # GoalSelectionState + GoalSelectionNotifier
│   │   └── subtree_backup.dart           # Subtree backup/restore for delete-undo
│   │
│   ├── student_state/           # NEW — per-student probabilistic mastery state
│   │   ├── lo_belief.dart                # Beta(α, β) per (uid, subgoalId, loId) + lastQuestionType + lastPositiveAtCalibratedAt + recentNegativesAtCalibrated
│   │   ├── lo_beliefs_service.dart       # Cosmos `lo_beliefs` container; get/upsert/deleteAllForCurrentUser
│   │   ├── mastery_stamps.dart           # NEW (#243) — MasteryStamps (LOs with `firstMasteredAt`), DemonstratedCount per subgoal; masteryStampsProvider, read once per Leerpad visit
│   │   ├── student_calibration.dart      # StudentCalibration + CalibrationAnswer (embedded on Account doc)
│   │   ├── turn_record.dart              # PersistedTurnRecord, TurnLoSignal, TurnAppliedSignal, TurnLoStatus, TurnSignalEvent (kind + severity)
│   │   ├── turn_history_service.dart     # Append-only `turn_history`; watchStrongUnacknowledgedFor; listEventsFor; acknowledgeAllFor; listSubgoalSince (#107)
│   │   ├── turn_content.dart             # NEW (#228) — TurnContent: question, answer, feedback, raw + dropped signals, context, hints
│   │   └── turn_content_service.dart     # NEW (#228) — best-effort, queued writes to `turn_content` with a per-doc `ttl`
│   │
│   ├── instructions/            # Instruction (sections map) + InstructionsService
│   ├── output/                  # OutputService + OutputController (binds widget); codeImportsTurtle()
│   │                            #   narrates a turtle run and Stop into the output panel (#51)
│   ├── progress/                # Progress model (now derived cache) + ProgressService + teacher_signals
│   │   ├── progress.dart                 # Reduced to {goalID, progress, updatedAt, lastSessionAt}; recentAnswers/difficulty/concept-attribution fields removed
│   │   ├── progress_service.dart         # Reads/writes `progress`; best-effort `progress_history` sample on change
│   │   ├── progress_sample.dart          # One row of `progress_history` (time series)
│   │   └── teacher_signals.dart          # StudentStatus enum (active|idle), kRecentActivityWindow (7 days), computeStudentStatus, mostRecentlyActive, averageProgress
│   ├── progression/level_up_controller.dart   # NotifierProvider<LevelUpController, LevelUpEvent?> — overlay trigger: armed concept masteries and counted oefeningen, fired on a real level crossing (#116, #217)
│   ├── badges/                  # NEW (#220) — badges: no XP, never a grade
│   │   ├── badge_catalog.dart           # Every badge: id, tiers, secret, glyph + its author (BadgeIcon); the
│   │   │                                #   "Kenner van {hoofddoel}" ones per root goal
│   │   ├── badge_facts.dart             # Pure: the counts the badges read, from turn_history + goals + lesson time
│   │   ├── earned_badges.dart           # The account doc's `badges` map; mergeBadgeTiers never lowers a tier;
│   │   │                                #   addTeacherAward / withTeacherBadgesSeen for the teacher's badges (#221)
│   │   ├── class_podium.dart            # NEW (#221) — ClassPodium: claim a place (create, 409 → next), a student's
│   │   │                                #   places; isFirstAdvance; PodiumPlace ↔ the `podium` docs in `config`
│   │   └── badge_service.dart           # Counts at start (one partition query) and after each graded turn,
│   │                                    #   claims podium places, announces the teacher's badges (#221),
│   │                                    #   stores, announces (BadgeAnnouncer); badgeBoardProvider for the page
│   ├── sound/sound_service.dart # Plays goal_reached/note/question/chime mp3s
│   ├── splash/splash_service.dart # Goal-reached overlay state
│   ├── status_report/           # StatusReport model + ReportService
│   └── tutor/
│       ├── tutor_service.dart           # Public API + plan→generate→request→parse→dispatch→grade→integrate cycle; mid-session curriculum watcher
│       ├── conductor.dart               # ~1400 lines: LO-belief mastery model, calibration, notch-drop, follow-up chains, signal events, degraded mode
│       ├── policy_constants.dart        # NEW — every numeric knob (mastery thresholds, evidence cap, decay half-life, calibration windows, signal weights, follow-up depths)
│       ├── belief_math.dart             # NEW — applyDecay, signalDeltas, applyEvidence (forget, then cap), forgetBeforeEvidence, meetsMasteryMeanAndEvidence, isStuck, isThinStamp (#275)
│       ├── lo_display.dart              # (#230, #325) the student's subgoal bar per LO: rightAnswersToGo (the countdown), loSegmentFill,
│       │                                #   nextLoDisplayReading (why a count rose: LoDisplayRise), LoDisplayEntry (+ stamp tick), SubgoalLoDisplay
│       │                                #   (+ currentLoId marker), subgoalLoDisplayProvider (the conductor publishes) + activeSubgoalLoDisplayProvider
│       ├── active_mcq.dart              # NEW — StateProvider<ActiveMcq?>; transient in-flight MCQ state (prompt + code + options + selected + feedback)
│       ├── shown_question.dart          # StateProvider<String?> — bank id of the question on screen, for its short ID in the exercise header (#216)
│       ├── exercise_difficulty.dart     # (#256) ExerciseDifficulty + DifficultySource; shownQuestionDifficultyProvider (the tutor writes: plan level, notch-drop, follow-up),
│       │                                #   calibrationDifficultyProvider, exerciseDifficultyProvider (what the top bar's difficulty chip shows)
│       ├── openai_connector.dart        # chat.completions client (sync + streaming) + history
│       ├── instruction_generator.dart   # Assembles system prompt + envelope contract; new tags: {targetLOs}, {goalScopeLOs}, {teachingTips} (alias of legacy {suggestions}); {known concepts} now expands to empty for backward compat
│       ├── question_formatter.dart      # JSON-encodes user-turn payloads; question fns take targetLOs; grading fns take targetLOs + goalScopeLOs; new followUpAnswer + status helpers
│       ├── env.dart / env.g.dart        # Envied-obfuscated OPEN_AI_API_KEY
│       └── responses/
│           ├── chat_response.dart                  # Sealed parent for parsed AI replies
│           ├── ai_response_parser.dart             # Envelope + legacy-JSON parser
│           ├── envelope_assembler.dart             # Streaming <TEXT>/<META> assembler
│           ├── grader_payload.dart                 # NEW — typed signals coming back from grader (subgoalId, loId, signal, strength)
│           ├── graded_answer_builder.dart          # NEW — validates grader signals against scope; synthesises a fallback weak signal if all out-of-scope; sets hadFallback; hands on every drop with its reason (#228)
│           ├── multiple_choice.dart, socratic_question.dart, complete_code.dart, explain_code.dart, write_code.dart   # Question response types
│           ├── code_feedback.dart, mcq_feedback.dart, explain_feedback.dart, socratic_feedback.dart                   # Grading response types (each carries a `GraderPayload` block)
│           ├── answer.dart, hint.dart, status_summary.dart, error_summary.dart                                        # Other response types
│           └── response_handlers.dart              # 13 *Handler classes + dispatchResponse(parsed, ctx); MultipleChoiceHandler shuffles options
│
├── features/
│   ├── badges/                  # NEW (#220) — prijzenkast_page.dart (the student's trophy case),
│   │                            #   badge_proof_sheet.dart (teacher/developer review page), badge_text.dart
│   │                            #   (names + rules, nl/en), badge_credits.dart (icon authors, CC BY 3.0)
│   ├── shell/                   # Outer chrome
│   │   ├── app_shell.dart              # Top-level Scaffold: Sidebar + TopBar + body + overlays; switches lessonContent → LessonContentPage
│   │   ├── shell_state.dart            # Section enum {session, map, goals, lessonContent, instructions, students, options}; SessionMode {explain, practice, playground}; developerToolsProvider (kDebugMode); Profile, profileProvider, modeProvider, sectionProvider, ambientProgressProvider, xpStateProvider
│   │   ├── sidebar.dart                # 72px icon rail; student vs teacher sections; debug + sign-out; teacher group includes new "Lesinhoud"
│   │   └── top_bar.dart                # Greeting / ModeSwitcher / StatStrip + 2px AmbientProgress
│   │
│   ├── session/                 # Workspace shown when Section.session is active
│   │   ├── session_view.dart           # Mode-driven left panel + animated chat panel (460px, at most half the session area in a narrow window, #259); an open MCQ hides nothing (#271); the folded strip shows the TutorAvatar
│   │   ├── modes/
│   │   │   ├── explain_view.dart       # ~670 lines: full markdown renderer for authored Content (fenced code, callouts, headings, paragraphs); subgoal header pill + idx/total + "Vorige" + "Probeer het zelf" → practice mode
│   │   │   ├── practice_view.dart      # ObjectiveBanner + RunControls + Editor + OutputPanel (vertical split); when activeMcqProvider is non-null, mounts QuizView in place of editor/output
│   │   │   ├── quiz_view.dart          # Full MCQ surface: header pill + TutorMarkdown prompt + optional code card + 2-column option grid (badges A–F) + colored feedback panel + "Volgende"
│   │   │   └── playground_view.dart    # Playground header + file browser + reused PracticeView (no objective)
│   │   └── widgets/
│   │       ├── objective_banner.dart   # "Huidig doel" pill + title from goalSelectionProvider, in the app language (#210); the subgoal bar under it
│   │       ├── subgoal_progress_bar.dart  # (#230, #325) SubgoalProgressBar: one LoSegment per non-optional LO — right answers to go, fill,
│   │       │                              #   tick, frame, popup ("Je kan …", state, why it rose) — plus the bar's tooltip/semantics label; the plain
│   │       │                              #   cached-share bar until the conductor published the active subgoal's segments
│   │       ├── run_controls.dart       # Run/Stop/Reset/Hint/Send-to-tutor strip
│   │       └── output_panel.dart       # py_runner-backed runner + log view + interactive input
│   │
│   ├── lesson_content/                  # NEW — teacher-only "Lesinhoud" feature
│   │   └── lesson_content_page.dart    # Two-pane: read-only tree of the werktraject's root goals (#356) + markdown editor; loads/saves Content doc keyed by subgoal id
│   │
│   ├── progress/
│   │   ├── leerpad_page.dart           # Student "Leerpad" — vertical stack of root-goal cards, those of the student's traject in its order (#355)
│   │   ├── widgets/leerpad_card.dart   # Single root card (active and completed show child chips; active adds "Verder"; with free choice the other cards open on "Toon subdoelen", #400)
│   │   ├── widgets/leerpad_child_chip.dart  # Per-child chip: bar + "x of y demonstrated" (#243); tap opens its LOs; "Afmaken" / "Herhalen" picks an advanced subgoal back up (#280); "Hier starten" where students choose (#400)
│   │   ├── widgets/leerpad_objectives_panel.dart  # NEW (#243) — a subgoal's LO statements, demonstrated or not yet
│   │   ├── student_progress_list.dart  # Older list view; still used in teacher's read-only drawer
│   │   └── goal_tile.dart              # Optional `readOnly`; carries Progress? for teacher view
│   │
│   ├── chat/
│   │   ├── chat_widget.dart            # ChatHeader + flutter_chat_ui Chat; composer swap by TutorState / mcqPending
│   │   ├── mcq_options_widget.dart     # Inline MCQ options (single-column) used inside chat for socratic-flow MCQs; the full QuizView handles 2-col layout
│   │   └── widgets/
│   │       ├── chat_header.dart, tutor_avatar.dart, role_chip.dart, _chat_time.dart
│   │       ├── tutor_bubble.dart            # Now renders body via TutorMarkdown (markdown + syntax-highlighted fences)
│   │       ├── student_bubble.dart, chat_system_pill.dart
│   │       ├── composer_chrome.dart, composer_idle.dart, composer_thinking.dart,
│   │       └── composer_continue.dart, composer_mcq_disabled.dart
│   │
│   ├── auth/
│   │   ├── sign_in_page.dart, local_key_gate_screen.dart
│   │
│   ├── dashboard/                       # Retired down to one file
│   │   └── editor.dart                 # CodeField bound to CodeService.controller
│   │
│   ├── options/                         # NEW (#25, #32) — Section.options, one scrollable page
│   │   └── options_page.dart           # Language; appearance light/dark/system (#32); AI model on
│   │                                   #   own-key + developer builds (#32); progress reset; progress
│   │                                   #   export/import to JSON (#32); own OpenAI key; bug reports via
│   │                                   #   the GitHub device flow (#57); developer tools (the former
│   │                                   #   DebugDialog, behind developerToolsProvider); About + the
│   │                                   #   manual update check (#48); one sentence on how long the
│   │                                   #   questions and answers are kept (#228)
│   │
│   ├── goals/                          # Teacher: goal-tree CRUD + reparent + DnD; new export/import buttons (v2 JSON envelope; Add vs Replace; preserves contentId); goal_form has inline _LesinhoudRow that opens Lesinhoud, and a language picker for title + description (#210)
│   ├── instructions/                   # Teacher: doc/section editor over instructions/{id}.sections{}
│   ├── classes/classes_page.dart       # NEW (#218) — Teacher "Klassen": class list with student counts, one-click add for names on accounts, rename (moves the students), delete when empty, weekly lessons (weekday + time picker), the traject the class follows (#356)
│   ├── trajecten/                      # NEW (#356) — trajecten_page.dart: Teacher "Trajecten" — make / rename / remove a traject (not the default, not while a class follows it), its root goals added and dragged into order, the classes that follow it, "also in" for a shared root goal; werktraject_picker.dart: the werktraject in the top bar
│   └── account/
│       ├── accounts_page.dart          # Teacher: paginated DataTable; status dot + unacknowledged signal-event badge per student; helpers _activeRootTitle / _overallRootProgress
│       ├── class_choice_dialog.dart    # NEW (#218) — a student's class from the class list, plus "geen klas" (row cell and bulk assignment)
│       └── detail/                     # Right-hand peek drawer for one student
│           ├── student_detail_drawer.dart       # Hosts the four sections below; "Badge toekennen" in its header (#221)
│           ├── award_badge_dialog.dart          # NEW (#221) — the teacher gives Foutenjager / Helpende hand / Goede vraag!
│           ├── student_status_summary.dart      # One-line "Recent actief op X" / "Geen recente activiteit"
│           ├── signal_events_section.dart       # NEW — strong + audit signal events from turn_history; "Bevestigen (n)" clears strong-event acks
│           ├── status_reports_section.dart      # Per-subgoal AI status reports
│           └── progress_history_charts.dart     # 30 days of progress_history line charts
│
└── widgets/                            # Reusable building blocks
    ├── tutor_markdown.dart                 # NEW — GptMarkdown wrapper with custom inline-code pill + fenced-code highlighting; used in chat, MCQ prompt, MCQ feedback
    ├── level_up_overlay.dart               # Full-screen level-up celebration; listens to levelUpControllerProvider; concept card or oefeningen card (#217)
    ├── badges/badge_frame.dart             # NEW (#220) — one badge: the hexagon frame drawn in code + its SVG glyph
    ├── badges/badge_toast_overlay.dart     # NEW (#220) — the notice for a badge earned (or a summary), confetti; over the chat's messages in the session, top right elsewhere, waits in the playground (#283)
    ├── goal_splash_overlay.dart            # Subgoal/goal-completion confetti splash
    ├── undo_snackbar.dart                  # Generic undo snackbar helper
    ├── paste_guard.dart                    # NEW (#334) — PasteGuard: a paste from outside the app does not reach the editor (Practice, Playground) or the chat composer — Ctrl+V, Shift+Insert, the right-click menu (inAppContextMenu; the editor's is shown by the guard) — with a neutral notice; copies in the app are remembered (RememberCopies, InAppSelectionArea)
    ├── update_status.dart                  # NEW (#48) — updateStatusText() + UpdateOfferBar (Update / Later),
    │                                       #   the strip of shell chrome that offers an update instead of
    │                                       #   announcing it; the same state is re-rendered in Options → About
    ├── lesson_document.dart, lesson_html_view.dart   # Embedded HTML lesson blocks (#13, #14)
    ├── content_language.dart               # NEW (#208) — ContentLanguagePicker (Nederlands (source) | English) and TranslationStatusBadges (EN, stale marked) for the teacher's editors
    ├── add_input.dart, text_list_editor.dart, inline_title.dart

packages/py_runner/                    # Local Flutter package — PyRunner, InstallerPyHostLocator, RunHandle, InputRequest
test/                                  # mocktail-based unit + widget tests; helpers/in_memory_cosmos.dart is the shared Cosmos fake
integration_test/                      # End-to-end flows on Windows desktop (#28)
├── app_test.dart                      # Single entrypoint running every flow in one app process
├── flows/                             # One file per user-visible flow: lesson, language switch, playground
│                                      #   files, options panel, turtle run notice, bug-report OAuth (#57),
│                                      #   and five update flows (prompt / install / failure / manual check /
│                                      #   dev build) (#47, #48, #50)
└── harness/                           # AppHarness: GoalsApp over InMemoryCosmosClient + signed-in AuthService
                                       #   + seed data; fake_release_server.dart and fake_github_server.dart
                                       #   are loopback stand-ins for the Releases API and GitHub's OAuth/issues
public/                                # Landing page deployed to GitHub Pages by .github/workflows/static.yml
distribute_options.yaml                # flutter_distributor windows-exe job
windows/                               # Windows runner + packaging/Inno Setup config
docs/                                  # CONDUCTOR_POLICY.md, STUDENT_MODEL.md, LLM_CONTRACT.md (load-bearing for the conductor redesign)
tooling/build_release.ps1              # Version stamp + build + installer + release assets (incl. the .sha256)
tooling/badges/podium_backfill.py      # NEW (#221) — the class podium from turn_history, for the subgoals finished
                                       #   before #221 (dry run: counts only; --apply creates after a backup)
tooling/school/check_signin_access.py  # NEW (#306) — tries create/read/query/replace (If-Match)/batch/delete
                                       #   with a token from the teacher's own sign-in on a test container
                                       #   (refuses the app's containers; prints status codes only)
.github/workflows/                     # build.yml (format gate, analyze, unit tests, integration job) + static.yml
```

## 4. Data model

All Cosmos container handles funnel through [core/cosmos_paths.dart](lib/core/cosmos_paths.dart). The database is `python-tutor`. Composite doc ids are minted in [core/cosmos_doc_id.dart](lib/core/cosmos_doc_id.dart).

The LO-belief redesign added four new containers (`content`, `modules` — unused since #356 —, `lo_beliefs`, `turn_history`) and substantially changed two existing ones (`goals` gained five fields; `progress` was reduced to a derived cache).

### Containers (per-user partition: `/uid`)

**`accounts/{uid}`** — student or teacher profile. Doc id == partition key == Entra Object ID. Model: [services/account/account.dart](lib/services/account/account.dart).
- `id: string`, `uid: string`
- `email: string`
- `firstName: string`, `lastName: string`
- `targetGoal: string` (a goal id; written but not currently read by selection logic)
- `mayUseGlobalKey: bool`
- `className: string` (#86) — the student's class, `''` for none. Since #218 chosen from the class list (`config/classes`) instead of typed; the name itself stays the key, so the Students and Reports filters and `tooling/evaluation` still look classes up by this text.
- `createdAt: string` (ISO 8601), `updatedAt: string` (ISO 8601)
- **`calibration: object`** — embedded `StudentCalibration` (STUDENT_MODEL §"Account doc"):
  - `difficulty: 'easy' | 'medium' | 'hard'` — current difficulty notch (defaults to `medium`)
  - `recentAnswers: CalibrationAnswer[]` — rolling at-calibrated answer window (capped at `PolicyConstants.calibrationWindow` = 10), each `{quality, difficulty, at}`
  - `recentQuestionTypes: string[]` — cross-LO ring buffer for variety rotation (capped at `PolicyConstants.recentQuestionTypesWindow` = 5)
- `oefeningCount: int` (#217) — oefeningen made: +1 in the conductor's calibration write (`AccountService.setCalibration(countOefening:)`) at the first graded answer to a question, whatever the grade, never for a follow-up. Only goes up — a progress reset or archive import leaves it, and `upsertAccount` keeps every field it does not set. Worth `kXpPerOefening` (20) each in the XP. `tooling/xp/backfill.py` fills it in from `turn_history` for the oefeningen made before #217 (by hand: a dry run per class first, `--apply` writes only that field after a backup)
- `chosenSubgoalId: string?` *(new, #400)* — the subgoal the student chose in a class with `freeChoice`; the next-subgoal walk starts there. Written by `AccountService.setChosenSubgoal` (the Leerpad's "Hier starten"), cleared by `clearChosenSubgoal` in `ProgressReset.resetAll`; every other write keeps it.
- `badges: map` (#220) — per badge id `{tier, earnedAt}`. Absent until the app first counted the student's badges; written by `AccountService.awardBadges`, merged so a tier never goes down (`mergeBadgeTiers`). The account's read-modify-writes are queued (`_patchWith`), so the badge write after a graded answer cannot write back the `oefeningCount` the calibration write just raised. No XP, no grade reads it. Since #221 two more kinds of entry, each with `awardedBy`: `podium:{subgoalId}` — a medal of the class podium, `awardedBy: "podium"`, tier 3/2/1 for gold/silver/bronze, `place`, `className`, `earnedAt` when the subgoal was finished; written by the student's own app in the same `awardBadges` write (`granted:`) from the podium docs — and `teacher:{faultFinder|helpingHand|goodQuestion}` — a badge the teacher gave, `awardedBy: "teacher"`, `count` (+1 per award, `AccountService.awardTeacherBadge` from the teacher's app), `earnedAt` the last award, and `seen` (the count the student's app announced, `markTeacherBadgesSeen`). A map holding only such entries still counts as "never counted" for the summary of the first look.

**`progress`** — *derived cache* of subgoal completion. Doc id `${uid}_${goalId}`, partition key `uid`. Model: [services/progress/progress.dart](lib/services/progress/progress.dart). The previous `recentAnswers`, `difficulty`, and `recentConceptAttributions` fields are **gone** — answer history now lives on `account.calibration` and per-LO beliefs; concept attributions are subsumed by per-LO `TurnSignalEvent`s on `turn_history`.
- `id: string`, `uid: string`, `goalId: string`
- `progress: double` (0.0–1.0) — aggregated from per-LO beliefs
- `advancedAt: ISO8601?` — set when the conductor moved the student past this subgoal (#161), on full mastery or a stuck-advance. The next-subgoal walk and the leerpad's finished marks read this (`Progress.isAdvanced`), not `progress == 1.0`; the fraction stays the honest mastered share, so a stuck-advanced subgoal sits below 1.0 for good. Absent on root docs and on docs from before #161 (where 1.0 still counts as finished).
- `updatedAt: string`, `lastSessionAt: string`

**`progress_history`** — append-only time series. Doc id = ISO timestamp + random suffix from [CosmosDocId.progressHistory](lib/core/cosmos_doc_id.dart); partition key `uid`. Model: [services/progress/progress_sample.dart](lib/services/progress/progress_sample.dart). Drives the per-root-goal line charts in the teacher detail drawer.
- `id: string`, `uid: string`, `goalId: string`
- `progress: double`, `difficulty: string`
- `quality: string?` (optional `wrong | partial | correct`)
- `isWarmUp: bool` (legacy field; the new conductor doesn't have a warm-up phase but writes `false` for compatibility), `at: string`

**`status_reports`** — Doc id `${uid}_${goalId}`, partition key `uid`. Model: [services/status_report/status_report.dart](lib/services/status_report/status_report.dart).
- `id: string`, `uid: string`, `goalID: string`
- `statusReport: string`
- `updatedAt: string`

**`lo_beliefs`** *(new)* — one doc per `(uid, subgoalId, loId)`. Doc id `${uid}_${subgoalId}_${loId}`, partition key `uid`. Source of truth for student mastery state. Model: [services/student_state/lo_belief.dart](lib/services/student_state/lo_belief.dart).
- `id: string`, `type: 'lo_belief'`, `uid: string`, `subgoalId: string`, `loId: string`
- `alpha: double`, `beta: double` — Beta-distribution hyperparameters; mean = α/(α+β), evidence = α+β
- `lastUpdatedAt: string`
- `lastQuestionType: string?` — last `ChatRequestType.name` that probed this LO (used by conductor §2.2 type rotation)
- `lastPositiveAtCalibratedAt: string?` — set when a positive signal arrives at-or-above the student's calibration at the time of the answer; one-way ratchet (never reset by calibration shifts) and required for mastery condition 3 (CONDUCTOR_POLICY §4.1/4.3)
- `recentNegativesAtCalibrated: int` — consecutive negatives at calibration, resets on any positive at any difficulty (CONDUCTOR_POLICY §2.3 notch-drop rule)

**`turn_history`** *(new)* — append-only audit trail; one doc per graded turn (CONDUCTOR_POLICY §8.1). Doc id = ISO timestamp + random suffix; partition key `uid`. Model: [services/student_state/turn_record.dart](lib/services/student_state/turn_record.dart). Consumed by the debug dialog and the teacher drawer's Signal Events section. Each doc captures: targets (`subgoalId`, `targetLoIds`, `selectionReason`), question (`type`, `difficulty`), result (`quality`, `signals[]` of `TurnLoSignal`, `appliedDeltas[]` of `TurnAppliedSignal`, `loStatus[]` of `TurnLoStatus`), calibration before/after, subgoal progress before/after, plus `events[]` of `TurnSignalEvent`. Each event has a `kind` (one of `stuckLoAdvance`, `singleLoDeadlock`, `repeatedDemotions`, `sustainedLlmFailure`, `cascadeHalt`, `emptyObjectivesBlock`, `subgoalDeletedRedirect`, `targetSignalLost` — #225, the grader's signal on the asked LO fell outside the grading scope; strong on the third direct question in a row (#229), `provenanceGap` — #107, audit or strong per event, `noProgress` — #229, strong: long on the active subgoal without progress, mostly not right) and `severity` (`strong` drives the dashboard badge until `acknowledged: true`; `audit` is visible-only). Since #220 a doc also carries `askedAt` (when the question went up; the follow-up's own moment for a follow-up) and `keyDisputed: true` when the grader called the answer key wrong (#198) — both for the badges, omitted when unknown / false. Since #334 a doc carries `blockedPastes` and `blockedPasteChars`: the pastes from outside the app that were blocked since the previous record, and their characters (never the text) — 0 and 0 when none, omitted while `BlockExternalPaste` is off and on docs from older builds (unknown, never 0). Since #165 every doc also carries `clientVersion` — the `kAppVersion` of the build that wrote it — so a laptop that has fallen behind, and whose `toMap`s therefore drop the newer fields on every write, is visible from the audit trail rather than inferred from the shape of its belief docs.

**`turn_content`** *(new, #228)* — what the student saw, answered and was told on each graded turn (follow-ups included): one doc per `turn_history` doc, with its id; partition key `uid`. Model: [services/student_state/turn_content.dart](lib/services/student_state/turn_content.dart); service: [turn_content_service.dart](lib/services/student_state/turn_content_service.dart). Fields: `turnAt`, `subgoalId`, `questionType`, `isFollowUp`; `question` (`text`, `code`, `options` in the order on screen, `correctOption`, `questionId` — the follow-up question for a follow-up); `answer` (`code` | `picked` | `text`); `feedback` (the grade's `<TEXT>`); `rawSignals` (the grader's own, before the scope check) and `droppedSignals` (every signal that did not count, with its `reason`: `outOfScope`, `targetOutOfScope`, `unknownLo` from `GradedAnswerBuilder`, then `laterSubgoal`, `outsideActiveRoot`, `incidentalNeutral`, `incidentalNegative` from the conductor — `TurnOutcome.droppedSignals`); `context` (active root and subgoal at grading, `selected*`, `preferred*`, `sessionStart`: `startup` / `continueLearningPath` / `workOnGoal` / `restart`, set through `TutorService.startSession`); `hintCount`; `clientVersion`; `keepUntil` and `ttl`. Kept until the end of the school year: the container has `defaultTtl: -1` and every write sets `ttl` to the seconds until midnight Belgian time on `config/global`'s `TurnContentKeepUntil` (`MM-DD`, default `07-01`) after the turn ([core/keep_until.dart](lib/core/keep_until.dart)). Written best-effort by `TutorService` after the turn record, unawaited and queued, like the question bank: a missing container is logged and left alone for 10 minutes. A progress reset (all, or per goal / subgoal) deletes it along with `turn_history`, last and best-effort (`TurnContentService.deleteAllForCurrentUser` / `deleteAllForSubgoal`, #232); an archive import keeps both; the question bank is never touched. Read only by the teacher's tooling (`evaluate.py trace`); the student is told in Options that their questions and answers are kept until the end of the school year.

**`questions`** *(new, #185; partition `/subgoalId`)* — the question bank: one doc per question the tutor generated, doc id `${subgoalId}_${contentHash}` (a hash of type, code and options — plus the prompt when there are no options — so an identical generation lands on the same doc). Model: [services/question_bank/bank_question.dart](lib/services/question_bank/bank_question.dart); service: [question_bank_service.dart](lib/services/question_bank/question_bank_service.dart). Fields: `subgoalId`, `rootGoalId`, `targetLOIds`, `questionType` (`ChatRequestType` name), `difficulty`, `language`, `payload` (the META as the UI renders it, TEXT as `prompt`, MCQ `correct` as option text), `model`, `createdAt`, `createdByUid`, `askedCount` / `answeredCount` / `correctCount`, `lastAskedAt`, `optionFeedback[]` (`{option, text, quality}`, the first grader feedback per picked option), `keyDisputedCount` / `keyDisputedAt` (gradings that called the answer key wrong, #198 — with a grade against the key, what `graderDisagreesWithKey` flags), `status` (`active` | `hidden`), `hiddenBy` (`teacher` | `auto`) / `hiddenAt`, `keptByTeacher` (#215). Written best-effort and unawaited by `TutorService`: a generated question only at its first graded answer and only when that answer is correct, never a socratic one (#215); every answer to a bank question is counted, and one that leaves at least `PolicyConstants.bankAutoHideMinAnswers` (10) answers under `bankAutoHideMaxShare` (half) correct hides it (`hiddenBy: auto`) unless the teacher kept it; `turn_history` docs carry `questionId` either way. A missing container is logged and left alone for 10 minutes. The teacher hides, shows again or deletes questions; there is no review stamp or note any more, and `tooling/question_bank/cleanup.py` brings the questions stored before #215 in line (run by hand: a dry run first, `--apply` writes after a backup). Read by the teacher's Questions page (`Section.questions`), and by the tutor to serve questions from the bank (#186, CONDUCTOR_POLICY §2.7): before a planned question is generated, `BankChoice` ([services/tutor/bank_choice.dart](lib/services/tutor/bank_choice.dart)) may take a fitting, active, unseen one instead — at least `QuestionBankMinimum` (8) of them and then with chance `QuestionBankShare` (0.5), both in `config/global`; a warm-up or recheck whenever one fits. A multiple-choice pick on a bank question is graded from its key (fixed signal on the target LO, feedback text from `optionFeedback`, one `mcqAnswer` call only when that text is missing); turn records carry `fromBank` / `gradedByKey`. The first six characters of the content hash are the question's short ID (#216, `BankQuestion.shortIdOf`, shown as `#3fa91c`): `TutorService` puts the bank id of the question on screen — generated or served — in `shownQuestionIdProvider` ([services/tutor/shown_question.dart](lib/services/tutor/shown_question.dart)), the quiz header and the practice `RunControls` show it (`QuestionIdTag`, not for a socratic question), and the Questions page shows it on every card and finds a question by it ("Zoek op ID": over the `listSummaries` ids, then `get`; the subgoal selected, the card on top and marked).

**`translations`** *(new, #206; partition `/language`)* — translations of lesson content and goal texts, one doc per translated doc per language: doc id `content_${contentId}` (`title`, `body`) or `goal_${goalId}` (`title`, `description`), plus `language`, `kind` (`content` | `goal`), `refId`, `sourceHash` and `updatedAt`. Dutch is the source language and never has a doc here — it stays in `content` and `goals`, which translation code never writes. A translation is stale when its `sourceHash` differs from the hash of the current Dutch text (`translationSourceHash`: SHA-256 of `title + " " + text`, line endings normalised — reproducible in Python for #209); a hash, not a timestamp, because `goals` has no `updatedAt` and `Content.toMap` renews it on every save. Model: [services/translation/translation.dart](lib/services/translation/translation.dart); service: [translation_service.dart](lib/services/translation/translation_service.dart). A student fetches one partition — the app language's, polled like the other services — and nothing for Dutch (`translationsProvider`); `localizedContent` / `localizedGoal` give the text to show, the Dutch source when there is no translation (`isFallback`). A missing container is logged and left alone for 10 minutes, and everything shows in Dutch. `ContentService.reassign` moves `content_${old}` to `content_${new}` in every language (the one cross-partition query). Orphans (translations of a lesson or goal that no longer exists) are harmless and not cleaned up yet.

**`playground_files`** *(new, #31)* — one doc per saved playground file. Doc id `${uid}_${name}`, partition key `uid`. Fields: `name`, `code`, `updatedAt` (ISO, the sync stamp), `deleted` (a delete leaves a tombstone so it propagates instead of the file returning on the next sync). Written by [services/playground/playground_files_service.dart](lib/services/playground/playground_files_service.dart); reconciled with the local `<app support>/playground/<uid>/` directory (`<app support>/standalone/playground/<uid>/` in stand-alone mode; before #344 it was `<documents>/AI Tutor Python/playground/<uid>/`, which Windows' Controlled folder access protects — a student's files there are copied over once, Documents is only read) by [services/playground/playground_sync_service.dart](lib/services/playground/playground_sync_service.dart), which keeps a `_sync.json` sidecar per machine (content hash + last agreed `updatedAt`) so a file changed on two machines produces a `<name> conflict` copy instead of losing either version. Local-first: the playground still works offline and every remote step is best-effort.

### Containers (single-partition: `/type`)

**`goals`** — flat collection forming a tree via `parentId`. `type: "goal"`. Model: [services/goal/goal.dart](lib/services/goal/goal.dart). Subgoal-only fields are present on the type for every doc but only meaningful on subgoals.
- `id: string`, `type: "goal"`
- `title: string`, `description: string?`
- `parentId: string?` — null for roots
- `order: int` — manual ordering, spaced by 1000 (rewritten transactionally on reorder)
- `optional: bool`
- **`teachingTips: string[]`** *(new — was `suggestions`)* — free-form prose hints to the LLM, surfaced in prompts as `{teachingTips}` (legacy `{suggestions}` still works as alias)
- **`allowChains: bool`** *(new)* — when `true`, the conductor allows follow-up chain depth 2 inside this subgoal (default `false`)
- **`objectives: LearningObjective[]`** *(new)* — ordered list of LOs `{id, statement, kind, weight, optional}`. `kind ∈ {recall, apply, predict, reason}` gates which question types the conductor may pick (CONDUCTOR_POLICY §2.2)
- **`contentId: string?`** *(new)* — optional reference to a `content` doc holding the authored explanation block (id mirrors the subgoal id when set)
- `moduleId` — no longer written or read since #356 (older docs still carry it): the trajecten took the place of the modules

**`content`** *(new)* — authored markdown explanation blocks rendered by `ExplainView`. `type: "content"`. Model: [services/content/content.dart](lib/services/content/content.dart).
- `id: string` — mirrors the subgoal id so re-imports of the goal tree can't orphan content
- `title: string`, `body: string` (markdown), `updatedAt: string`

**`modules`** — unused since #356: it grouped root goals under one `python-basics` doc; the trajecten (`config/trajecten`) took its place. Nothing reads it, students have no role on it, and the stand-alone bundle no longer ships it. An older database still has the container.

**`instructions`** — teacher-edited prompt fragments. `type: "instruction"`. Model: [services/instructions/instruction.dart](lib/services/instructions/instruction.dart).
- `id: string` (matches a `ChatRequestType` enum name plus a special `alwaysInclude`)
- `sections: map<string, string>`
- `updatedAt: string`

**`config`** — three docs, `type: "config"`: `global`, since #218 `classes` and since #355 `trajecten`; and since #221 a second partition, `type: "podium"` (see `podium` below). Model of `global`: [services/config/global_config.dart](lib/services/config/global_config.dart).
- `Model: string` (OpenAI model id, e.g. `gpt-4o`)
- `ApiKey: string` (parsed but not used by `OpenaiConnector`)
- `TurnContentKeepUntil: string?` *(new, #228)* — `MM-DD`, the day the content of an oefening (`turn_content`) is kept until, at midnight Belgian time; absent or not a day means `07-01`. Read at every write.
- `BlockExternalPaste: bool?` *(new, #334)* — `false` lets a paste from outside the app into the answer, the chat and the Playground go through; absent, `true` or anything that is not a bool keeps it blocked. Read at every paste (`PasteGuard`) and at every turn record.
- `MinimumVersion: string?` *(new, #165)* — the oldest build allowed to run (`2.6.0`, or `2.6.0+23` to name a build), set from the Cosmos portal like `ApiKey`. Read by [core/update_required.dart](lib/core/update_required.dart): a build below it gets `UpdateRequiredScreen` instead of the shell. Absent or blank means no minimum; a value that does not parse is logged and ignored.

`config/classes` *(new, #218)* — the school's classes. Model: [services/classes/school_class.dart](lib/services/classes/school_class.dart); service: [classes_service.dart](lib/services/classes/classes_service.dart).
- `classes: [{name, lessons: [{weekday, start, end}], trajectId?}]` — `trajectId` *(new, #355)*: the traject the class follows, an id in `config/trajecten`; absent, empty or not in that list (logged) is the default traject (`ClassesService.setTrajectId`, read-modify-write like the rest). `freeChoice: true` *(new, #400)*: the students of the class can start any subgoal of their traject from the Leerpad (`ClassesService.setFreeChoice`, a tick on Klassen; the field is absent when off, and an app from before it keeps it as an unknown field). `weekday` ISO (1 = Monday … 7), `start` / `end` `"HH:MM"` in **local wall-clock time**, never UTC (a lesson must not move by an hour when the clock changes). Sorted by name; lessons in week order; an entry that cannot be a lesson is skipped on read.
- Written only by the teacher's Klassen page (`Section.classes`), always read-modify-write of the stored doc (unknown fields kept, `global` untouched); created on the first write. Names are unique up to case. Renaming a class first moves its students (one `AccountService.setClassName` per account, like the bulk assignment of #91), then the list entry; deleting is offered only for a class without students.
- Read through `classesServiceProvider` (`ClassList?`, polled; `null` until the first read, `ClassList.empty` without the doc) and `classLessonsProvider(className)`; `ClassList.isDuringLesson(className, at, margin:)` / `LessonSlot.contains` answer whether a moment, compared in local time, falls in a lesson — for supervision from the timetable (#219) and the lesson badges (#220).

`config/trajecten` *(new, #355)* — several learning paths in one school database. Model: [services/traject/traject.dart](lib/services/traject/traject.dart); service: [trajecten_service.dart](lib/services/traject/trajecten_service.dart); the student's: [student_traject.dart](lib/services/traject/student_traject.dart).
- `trajecten: [{id, name, rootGoalIds}]` — a traject is a name and an ordered list of root goals; trajecten may share root goals. `defaultTrajectId` — the traject of a class without one, of a student without a class and of the stand-alone app (`standaard` when absent). The order of the subgoals within a root goal stays the goal's own `order`. The question bank, lessons, translations, `lo_beliefs` and `progress` hang on the subgoal, so they stay shared: a student who changes class keeps what they mastered, and a shared goal is finished in the new traject at once.
- No doc: one default traject with every root goal in `order` — the path as it was, so nothing changes for students until a teacher makes one. In the app that is a `null` traject (`trajectRoots`, `CurriculumOrder`). A `defaultTrajectId` that is not in the list is logged and read the same way.
- A student follows the traject of their class (`config/classes` `trajectId`, `TrajectList.followedWith`): `StudentTrajectReader.read` reads the doc and, when it exists and the student has a class, the class list — once, never polled on a student's laptop. A read that fails (no network, a timeout, a 403; a missing doc is no failure) never stops the student: it falls back on the trajecten and class list read last — the class's last known traject — and without those on every root goal in `order` (trajecten unknown) or the default traject (class list unknown), logged; it does not go through `safeCosmos`, so a 403 on this doc sends nobody to the recovery screen. The Leerpad and the theory view read an error from `studentTrajectProvider` as the traject read before, else every root goal in `order` — never an error screen. The one place for "the root goals of my traject, in order" is `trajectRoots`, read by `GoalsService.getRootGoalsOnce(traject:)` — the conductor's next-subgoal walk and the recheck of earlier root goals (#275), and the instruction generator, through `studentRootGoalsProvider`, which logs anything the reader still throws and reads it as every root goal in `order`, so a walk never stops on the traject — and by `CurriculumOrder(goals, traject:)` — the Leerpad and the theory view's paging (#272), through `studentTrajectProvider`, read once per visit. An active root goal outside the traject (after a change of class) is left at the next walk for the first open root goal of the traject.
- Written by the teacher's app through `TrajectenService` (#356): `addTraject` / `renameTraject` / `setRootGoalIds` / `appendRootGoal` / `removeTraject` (never the default; whether a class still follows it is the caller's to check), always read-modify-write of the stored doc (unknown fields kept, `global` and `classes` untouched); the first write to a school without the doc stores the default traject with every root goal in `order` first (`TrajectList.orDefault`).
- The teacher's pages (#356): **Trajecten** (`Section.trajecten`) makes and orders them; **Klassen** gives a class its traject (the default one is stored as no `trajectId`); **Studenten** shows each student's traject through the class, as a column and a filter. The **werktraject**, picked in the top bar and kept per device, narrows Doelen, Lesinhoud, Vragen and Mijlpalen to its root goals in its order ("Alle doelen": every root goal by `order`, also those in no traject); a root goal made under a werktraject goes at the end of it, and Doelen's drag reorders the traject instead of `order`. A milestone belongs to a traject (`Milestone.trajectId` in `milestones`; none, or one that is gone, is the default traject), and the conductor's recheck slot (#275) reads only the milestones of the student's traject (`studentMilestonesProvider`): another traject's deadline is not theirs, also on a shared root goal. `tooling/curriculum/push_goal.py push --traject <id>` puts a new root goal at the end of a traject (the default one without the option) when it is in none; without the doc it writes nothing.
- Rollout: an app from before #355 does not know trajecten and shows the whole path. After the release: first raise `MinimumVersion`, only then give a class another traject.
- The stand-alone bundle (#265) carries it (`tooling/curriculum/export_bundle.py`, only `id`, `name`, `rootGoalIds` per traject and `defaultTrajectId`; a database without it exports none), the install owns it like `global` (`kBundleConfigIds`), and the stand-alone app follows its default traject whatever is on the local account.

`config` partition `podium` *(new, #221)* — the class podium, the one badge that looks across students. Per class and subgoal at most three docs, id `podium_{className}_{subgoalId}_{1|2|3}` (`CosmosDocId.podium`: class trimmed, `/ \ ? #` and white space as `-`), fields `type: "podium"`, `className`, `subgoalId`, `place`, `uid`, `awardedAt` (when the student finished the subgoal) — the uid and nothing else about the student. Model and service: [services/badges/class_podium.dart](lib/services/badges/class_podium.dart). A student's app claims a place on the graded turn that moves them past a subgoal for the first time in their history (`subgoalAdvanced`, the subgoal they were on): `create` on place 1, on a 409 the next; a `create` never overwrites, so two students never share a place, and a place already the student's is found again instead of a second taken. No class, no claim. At start the app reads every place with its uid (one query on the partition) and puts the medals on the account doc. `tooling/badges/podium_backfill.py` hands out the places for subgoals finished before #221 the same way (first advance per student, first three per class; only creates; dry run prints counts only, `--apply` after a backup of `config`). Nothing lists the podium: only the winner sees their own medal.
- Supervision (#219): [services/supervision/supervision_source.dart](lib/services/supervision/supervision_source.dart) `ScheduleSupervisionSource` is the `supervisionSourceProvider` binding. A graded answer is `supervised` (signals × `PolicyConstants.supervisedWeightFactor` 1.25) when it falls in a lesson of the class on the student's account, 10 minutes before and after included; else `home` (also: no class, a class without lessons, a read failure). It reads the class list once per graded answer (`ClassesService.readOnce`, no poll on a student's laptop). `isWiredFor(className)` — a class with lessons — gates the supervised/home tally in the justification prompt and the Reports pane (#160, #173); `GradeProposalService.compute` tallies the turns from before #219 (all `home` on the record) by the timetable too, as `tooling/evaluation` does.
- Provenance gap (#107, CONDUCTOR_POLICY §8.2): [services/supervision/provenance_gap.dart](lib/services/supervision/provenance_gap.dart). After every graded turn `TutorService` runs `ProvenanceGapService.checkAfter` unawaited (silent on failure): per target LO, the direct signals of the student's records on that subgoal over the last 42 days (`TurnHistoryService.listSubgoalSince`), each by the sign of its belief delta, split home/supervised (recorded supervised or in lesson time, as the grade tally reads it). Home signals with class work after them against the class signals after the first of those; ≥ 3 a side, home share > ½ > class share, ≥ 0.4 apart → an audit `provenanceGap` event; ≥ 6 a side and ≥ 0.6 apart → strong (badge). Written as an audit stub on the LO's subgoal, once per LO per window per severity; thresholds in `PolicyConstants.provenanceGap*`. Teacher-only: the drawer names the LO and the two counts; nothing changes beliefs, weights or grades.
- No progress (#229, CONDUCTOR_POLICY §8.2): [services/supervision/no_progress.dart](lib/services/supervision/no_progress.dart). After every graded turn `TutorService` runs `NoProgressService.checkAfter` unawaited (silent on failure), next to the provenance-gap check: the student's records of the last 4 hours on every subgoal (`TurnHistoryService.listSince`), warm-ups, rechecks and audit stubs left out. The clock starts on the first answer on a subgoal, after a pause > 30 min, and on progress (a subgoal advance, an LO newly mastered per `loStatusAfter`); ≥ 25 min since and ≥ half of the last answers since (≤ 10, ≥ 6, follow-ups included) not right → a strong `noProgress` event as an audit stub on the subgoal — the badge on the Students page — once per session and subgoal (by the alert's own `since`). Thresholds in `PolicyConstants.noProgress*`. The drawer names the subgoal, since when, x of the last y not right and the most-asked LO with its μ.

### Identity & roles

There is no `roles/{uid}` container. The teacher flag rides on the Entra access token's `roles` app-role claim and is decoded once in [auth_service.dart](lib/services/auth/auth_service.dart); a thin `isTeacherProvider` wraps the bool for widget consumption.

### Local persistence

- **`shared_preferences` key `azure_auth_tokens_v1`** — JSON bundle of `{access_token, refresh_token, id_token, access_token_expiry}` written by [auth_service.dart](lib/services/auth/auth_service.dart). Per the school's "students tampering is OK" stance, no OS keychain.
- **`shared_preferences` key `local_api_key`** — per-device OpenAI key set via [LocalKeyGateScreen](lib/features/auth/local_key_gate_screen.dart).

## 5. Core features & their entry points

### Authentication (Microsoft Entra ID, OAuth 2.0 + PKCE)

Identity is hand-rolled against Entra because the Microsoft-supplied Flutter packages wrap `webview_flutter`, which has no Windows desktop platform implementation. See [services/auth/auth_service.dart](lib/services/auth/auth_service.dart):

1. `AuthService.signIn()` generates a PKCE verifier/challenge and a random `state`, binds a `dart:io` `HttpServer` on a random localhost port, opens the Entra `/authorize` endpoint via `url_launcher`.
2. Entra redirects to `http://localhost:<port>/?code=…&state=…`. The local server captures the request, returns a small "you can close this tab" page, surfaces the code.
3. POST to `/token` with the code + verifier → `{access_token, refresh_token, id_token, expires_in}`.
4. Persist the bundle in `shared_preferences`, decode the id_token JWT to populate `currentUser` (Notifier state of type `AccountIdentity?`) with `oid`, name, email, given/family name, and an `isTeacher` flag from the `roles` claim.
5. On startup, [main.dart](lib/main.dart) calls `tryAcquireTokenSilent()` *before the first frame*. Silent refresh uses the stored refresh_token; on failure the cache is cleared and the user goes back to sign-in.

The Entra app registration must declare `http://localhost` (no port) under "Mobile and desktop applications".

### App shell (Sidebar + TopBar + body)

[features/shell/app_shell.dart](lib/features/shell/app_shell.dart) is the top-level Scaffold. It composes:

- A 72px [Sidebar](lib/features/shell/sidebar.dart) with the student sections (`Sessie`, `Leerpad`, `Prijzenkast` (#220, student-only), `Puntenformule`, `Mijn rapporten` (student-only)) and, for teachers only, a `Docent` group (`Doelen`, `Trajecten` (#356), `Lesinhoud`, `Vragen`, `Instructies`, `Studenten`, `Klassen` (#218), `Mijlpalen`, `Rapporten`). An options button at the foot opens `Section.options`, which is where language, appearance, progress export/import, bug reports and — behind `developerToolsProvider` — the former debug tools now live (#25, #26, #32).
- A [TopBar](lib/features/shell/top_bar.dart) with three slots: a `Hoi {name}` greeting + subline on the left, a centred `ModeSwitcher` pill (only in `Section.session`; on Doelen, Lesinhoud, Vragen and Mijlpalen the werktraject picker takes that place (#356, `Section.followsWerktraject`); elsewhere it fades out and gives its place back), and a `StatStrip` with a difficulty chip, a streak chip and an XP/level pill on the right (fed by `exerciseDifficultyProvider`, `xpStateProvider` and `Account.streakDays`). The difficulty chip (#256) shows one to three bars and the word (`difficulty_easy/medium/hard`) for the level of the exercise on screen — the level its plan set, so after a notch-drop (CONDUCTOR_POLICY §2.3) one below the calibration, and `medium` for a follow-up (§6) — and its tooltip says which; `TutorService` sets it when the question comes in and clears it with the question's ID (#216). Without an exercise on screen (Explain, Playground, another page, before the first question) it shows the account's calibration, dimmed. A 2px gradient `AmbientProgress` line sits along the very top edge. The bar never runs past a narrow window (#258): the switcher keeps its natural width, the strip gets its side of a centred switcher (or, without one, what the greeting does not need) and shows the richest `StatStripDensity` that fits — through [FirstThatFits](lib/widgets/first_that_fits.dart), dropping the word "dagen" first, then the difficulty chip's word and then the XP count, all kept in a tooltip — and when even its narrowest form needs more, the switcher moves left; the greeting gets the rest and ellipsizes. A new chip in the strip adds itself to every density, with its own compact form in the later ones.
- The active body, switched on `sectionProvider`: `SessionView`, `LeerpadPage`, `GoalsPage`, `LessonContentPage`, `InstructionsEditorPage`, `AccountsPage`, or `OptionsPage`. [UpdateOfferBar](lib/widgets/update_status.dart) is inserted above the body while `UpdateState.isOffering` (#48). If a teacher-only section is selected and the user is not a teacher, the shell bounces back to `Section.session`.
- Stacked overlays: [GoalSplashOverlay](lib/widgets/goal_splash_overlay.dart), [LevelUpOverlay](lib/widgets/level_up_overlay.dart) and [BadgeToastOverlay](lib/widgets/badges/badge_toast_overlay.dart) (#220, waits while either of the other two is up). The first two get the goal's id with its Dutch text and name the goal in the app language when they render (#211), as do the warm-up, recheck and "new goal selected" (#212) pills in chat (`ChatNotice.goalId`).

[shell_state.dart](lib/features/shell/shell_state.dart) defines `Section` (`session, map, trophies, puntenformule, myReports, goals, trajecten, lessonContent, questions, instructions, students, classes, milestones, reports, options`) and `SessionMode` (`explain, practice, playground`). MCQs are not a separate `SessionMode` — they take over the practice surface whenever `activeMcqProvider` is non-null.

### Session view (mode-driven workspace)

[features/session/session_view.dart](lib/features/session/session_view.dart) renders the body for `Section.session`. It watches `modeProvider` and shows one of three mode views in the left panel, with an animated 460px chat panel on the right that hides in `playground` mode only — an open MCQ no longer hides it (#271): next to the quiz a message is a question about it, never its answer, and in the theory view the folded strip (the tutor's avatar, #271) stays. In a window too narrow for it (under ~990 px) the full panel takes half the session area instead, and it is never wider than that even mid-slide, so the lesson or the exercise next to it always keeps the other half (#259):

- **Uitleg** ([explain_view.dart](lib/features/session/modes/explain_view.dart), ~670 lines) — full markdown-rendered explanation canvas. Parses fenced ` ```python ` blocks, callouts (`> [!info]`), headings, paragraphs and renders them as styled cards (code with syntax highlighting, colored callouts with icons, sized headings). Renders subgoal header pill with root concept and `idx / total` counter; footer has "Vorige" ghost button and "Probeer het zelf" accent button (→ practice mode); "Vorige"/"Volgende" page view-locally through the lessons already seen — earlier non-optional sibling subgoals with a `contentId`, and before them those of every earlier goal in the Leerpad's order — the student's traject (#355) — (#115, #272, [curriculum_order.dart](lib/services/goal/curriculum_order.dart)), the header pill and counter following the page on screen; in a narrow lesson column it shows the richest form that fits (`FirstThatFits`, #259): first the XP caption goes, then the button labels, each kept in a tooltip, and a long goal title in the header pill ellipsizes. Source is the authored `Content` doc linked from `Goal.contentId`; falls back to a placeholder when no content has been authored yet. Shown in the app language (#207, `localizedContentProvider`): the lesson's translation when there is one, else the Dutch text under a short notice; the WebView document's `lang` is the language shown.
- **Oefenen** ([practice_view.dart](lib/features/session/modes/practice_view.dart)) — `ObjectiveBanner` + `RunControls` + `Editor` + `OutputPanel` with `multi_split_view`. When `activeMcqProvider != null`, it mounts [QuizView](lib/features/session/modes/quiz_view.dart) in place of the editor/output split.
- **Quiz (sub-mode of Oefenen)** ([quiz_view.dart](lib/features/session/modes/quiz_view.dart)) — full MCQ surface: header pill + `TutorMarkdown` prompt + optional code card (syntax highlighted) + 2-column option grid (badges A–F) + colored feedback panel (green/red, rendered via `TutorMarkdown`) + "Volgende" advance button. Reads/writes `activeMcqProvider`. An option tile (`OptionLabel`, #254) is monospace — output or code — unless the option has code between backticks: then it is a sentence in the app font with the code as inline code (`TutorInlineCode`, the chip `TutorMarkdown` draws a code span with).
- **Playground** ([playground_view.dart](lib/features/session/modes/playground_view.dart)) — header strip with the file browser (save / open / delete, #19) over a re-used `PracticeView(showObjective: false)`. Saved files mirror to the student's `playground_files` container so they follow them between classroom machines (#31).

[ObjectiveBanner](lib/features/session/widgets/objective_banner.dart) reads the active goal from `goalSelectionProvider` and shows its title and description in the app language (#210). Under a subgoal it mounts [SubgoalProgressBar](lib/features/session/widgets/subgoal_progress_bar.dart) (#230): one segment per non-optional LO (#325) counting down the right answers it still needs at the level the app asks it, filled along with that count (a new LO empty), a tick for the mastery stamp that stays when the fill drops, a frame on the LO of the exercise on screen, and a popup with the "Je kan …" sentence, the state and why the count rose (a not-right answer, a negative from another question, a lower level — never without one). Stuck is no longer full and nothing is held (CONDUCTOR_POLICY §4.4, §4.5). The conductor publishes the segments in `subgoalLoDisplayProvider` next to the cached share; the 2px `AmbientProgress` line follows the same share (`ambientProgressProvider`), while the Leerpad, the teacher's views and the report keep the cached `progress`. [RunControls](lib/features/session/widgets/run_controls.dart) renders Run/Stop as a pill button, plus ghost icon buttons for Reset, Hint (`tutorService.requestHint(code)`), and Send-to-tutor (`tutorService.submitCode(code)`). In Practice it also carries the short ID of the code question in the editor (#216).

### Python code panel (editor + execution)

- Editor: [features/dashboard/editor.dart](lib/features/dashboard/editor.dart) renders `CodeField` bound to the singleton `CodeService.controller`, themed via `tutorCodeTheme`. `CodeService.setText(...)` is how the tutor pushes new starter code.
- Runner: [features/session/widgets/output_panel.dart](lib/features/session/widgets/output_panel.dart) reads `outputServiceProvider` and renders an animated header (idle/running/ok/error pill), the line list with stdout/stderr styling, and an inline input row whenever `pendingInputRequest` is non-null.

### AI chat panel

- [features/chat/chat_widget.dart](lib/features/chat/chat_widget.dart) hosts `flutter_chat_ui`'s `Chat`, bound to `ChatService.controller`. A `ChatHeader` strip sits above the list. Composer swaps based on tutor state and MCQ flag (`composer_thinking`, `composer_continue`, `composer_mcq_disabled`, `composer_idle`).
- Bubbles: [tutor_bubble.dart](lib/features/chat/widgets/tutor_bubble.dart) (now renders body via `TutorMarkdown` for markdown + syntax-highlighted fences) with optional [RoleChip](lib/features/chat/widgets/role_chip.dart) (`uitleg | voorbeeld | denkvraag | goed`); [student_bubble.dart](lib/features/chat/widgets/student_bubble.dart); system messages as a centred [chat_system_pill.dart](lib/features/chat/widgets/chat_system_pill.dart).
- Streaming render: in-flight tutor replies use a `TextStreamMessage` placeholder. `ChatService.startStream/updateStream/completeStream/failStream` drive a `StreamState` exposed via `streamStateProvider`. `ChatService.addMcqOptions(...)` inserts a custom message that flips `mcqPendingProvider` true.

### Lesson content authoring (teacher)

[features/lesson_content/lesson_content_page.dart](lib/features/lesson_content/lesson_content_page.dart) is a teacher-only "Lesinhoud" page with a two-pane layout: a read-only goal tree on the left (the werktraject's name → its root goals in its order → subgoals, #356; before, the root goals were grouped per module), a markdown editor on the right. Selecting a subgoal loads its linked `Content` doc (or creates a blank one keyed by the subgoal id). Save upserts the `Content` doc and sets `Goal.contentId` if needed; a "Disconnect" action clears `Goal.contentId` while preserving the content doc. The subgoal editor in [features/goals/editor/goal_form.dart](lib/features/goals/editor/goal_form.dart) embeds an inline `_LesinhoudRow` showing whether content exists, with a one-click "Bewerk"/"Maak" handoff. The toolbar picks the language the title, editor, preview and Upload work on (#208): Nederlands, the source, saves the `content` doc as before; English saves the lesson's `content_${id}` doc in `translations` with the hash of the Dutch lesson as stored, and never touches `content`. Upload reads `<html lang>` and warns when it is not the language picked; switching language with unsaved changes asks first; "Delete translation" removes only the translation. The tree rows and `_LesinhoudRow` show an EN badge per translation, marked when it is stale (`sourceHash` no longer matches the Dutch text). The goal editor itself has the same language picker for a goal's title and description (#210): Nederlands writes `goals` as before; English fills the fields from the goal's `goal_${id}` translation and "Save translation" writes only that doc, with the hash of the Dutch goal as stored (an empty title falls back on the Dutch one). Next to the picker an EN badge says whether the goal has a translation and whether it is stale; a notice above the fields says when there is none or it is stale; switching language with unsaved translation edits asks first.

### Student progression / mastery (LO-belief model)

This is the heart of the redesign — the previous three-phase (guiding/warm-up/practice) conductor and 5-answer streak are gone, replaced by Bayesian belief tracking documented in `docs/CONDUCTOR_POLICY.md` and `docs/STUDENT_MODEL.md`. Numeric constants live in [services/tutor/policy_constants.dart](lib/services/tutor/policy_constants.dart); arithmetic in [services/tutor/belief_math.dart](lib/services/tutor/belief_math.dart).

**LO belief.** Each `(uid, subgoalId, loId)` carries a Beta(α, β) belief in `lo_beliefs`. Mean α/(α+β) is the posterior probability of correct answers; α+β is evidence strength. Beliefs are read with lazy exponential decay (half-life `PolicyConstants.decayHalfLife` = 60 days) so untouched LOs drift back toward the (1, 1) prior. `applyEvidence()` first forgets (#278, formula 1.1): the evidence above the prior shrinks by `PolicyConstants.forgetFactor` (λ = 0.7) on every write that carries weight, so the mean follows the recent answers and the evidence stays under 14; the evidence cap (20, cap-then-shrink) stays as a backstop.

**Mastery (CONDUCTOR_POLICY §4.1).** An LO is mastered when **all four** hold: (1) mean ≥ 0.8, (2) evidence ≥ 5.75 (#276), (3) `lastPositiveAtCalibratedAt` is set (i.e. at least one positive signal at the student's calibration *at the time of that answer* — never reset by calibration shifts), (4) at least two own questions answered right, one of them no multiple choice (#279, `LoBelief.ownQuestionsRight` / `ownQuestionsRightNonMcq`; missing on docs from before 1.1, read as 0). A stamped LO (`firstMasteredAt`) needs only 1–3 again after a dip (`belief_math.isMastered`). A right multiple-choice answer weighs ×0.5 (`PolicyConstants.multipleChoicePositiveFactor`). There is no streak counter.

**Subgoal progression.** A subgoal advances when every non-optional LO is either mastered or stuck (at least 6 own questions — `LoBelief.ownQuestions`, #278 — AND mean < 0.6), and at least one is mastered. On advance, a cascade auto-skips already-mastered subgoals up to a depth cap; exceeding it halts and surfaces the student on that subgoal as a `cascadeHalt` event.

**A subgoal the student picks back up (CONDUCTOR_POLICY §1.6, #280).** "Afmaken" / "Herhalen" on the Leerpad tile of a subgoal the student was moved past makes it and its root the preference (`GoalSelectionNotifier.chooseSubgoal`, `GoalSelectionState.isSelfChosen`) while the selection keeps the goal in progress for "Verder". `Conductor._planSelfChosen` asks the non-optional LOs without a stamp first, then the stamped ones, weakest first, on a tie the one asked longest ago; no warm-up or recheck interrupts. The answers stay out of the calibration window, the subgoal never advances, its cache only rises (`advancedAt` kept), and the turn record says `selfChosen`.

**A subgoal the student chooses freely (CONDUCTOR_POLICY §1.7, #400).** In a class with `freeChoice`, "Hier starten" on the tile of any unfinished subgoal of the traject stores `chosenSubgoalId` on the account and makes that subgoal the goal in progress: ordinary practice, with calibration and advancement. `Conductor._setTargetGoal` then starts its walk at that subgoal instead of at the first open one, and goes on after it, never back; nothing open after it but something before is `QuestionPlan.chooseNext`, a chat notice with a button to the Leerpad. `chosenSubgoalProvider` ([student_traject.dart](lib/services/traject/student_traject.dart)) gives the choice while the class has the setting, `studentFreeChoiceProvider` tells the Leerpad, once per visit. A choice that is deleted or outside the traject falls back to the ordinary walk.

**What comes back (CONDUCTOR_POLICY §1.5, §2.6).** Once per session a warm-up review asks a stale or flagged once-mastered LO of another subgoal of the active root; every `recheckSpacing` (5) ordinary questions the recheck slot asks an LO left behind without a stamp-worthy answer. Since #275 (formula 1.1) the slot reaches every LO before the active subgoal, earlier root goals included (the plan carries the root, `QuestionPlan.offRoot`, and that one subgoal joins the grader's scope), with the rules `open` (a core LO of a milestone without a stamp, at any mean), `nearGoal`, `unconfirmed`, `stuck` (a notch lower first, `NotchDropRule.stuckReturn`) and `thin` (a stamp from before 1.1 on fewer than two right own questions, `belief_math.isThinStamp`, checked once: `LoBelief.thinCheckedAt`). A milestone whose `dueAt` has not passed goes first (the conductor reads `milestones` through `ConductorDeps.getMilestones`). A right answer on a returned LO brings the next question on it in the same session (`Recheck.chained`, the `recheckAgain` pill); one that is not right brings it back at the next session (`LoBelief.returnWrongAt`). The turn records why (`recheckRule`).

**Question selection (CONDUCTOR_POLICY §1–2).** The conductor picks the lowest-mean open LO — not mastered, not stuck — with weight as tiebreaker and a recency guard against immediate re-probing. Since #399 a stuck LO only gets a turn when every unmastered LO is stuck, and an open LO goes first before it would wait longer than `openLoMaxWait` (6) questions on the subgoal's other LOs; the wait is counted from `turn_history` (`listAskedLoIds`, once per session and subgoal) and goes on in memory. Question type is gated by LO `kind` (`recall` → MCQ/Socratic, `apply` → code completion/write, `predict` → MCQ/explain/Socratic, `reason` → explain/Socratic) and rotated against `account.calibration.recentQuestionTypes` for cross-LO variety. Since #279 an unmastered LO with a right own answer gets no MCQ when a pick can no longer bring it to its stamp (`belief_math.needsNonMcqQuestion`: the right non-pick missing, picks unable to reach the bar on easy/medium, or the deciding answer). When all LOs are mastered, top-up picks the lowest-mean LO; since #278 there is no saturation filter or `saturated` plan.

**Calibration (STUDENT_MODEL "Account doc").** A per-student notch (`easy | medium | hard`) maintained on `account.calibration`. Promoted when 4+ recent at-calibration answers reach ≥75% correct; demoted when 3+ recent reach ≥60% wrong/partial. Three consecutive demotions emits a `repeatedDemotions` strong event (once).

**Notch-drop (CONDUCTOR_POLICY §2.3).** Two consecutive negatives at the student's calibration on the *same LO* (without a positive in between) drops that LO's question difficulty by one notch for the next probe. The override lifts on the next positive at calibration. Tracked via `LoBelief.recentNegativesAtCalibrated`. A second rule (#227) drops the same notch after `PolicyConstants.notchDropAfterAttempts` (4) attempts on the LO in the session — the question or a follow-up on it — without a `correct`, until a correct answer; the count is in-flight conductor state, reset per session. The turn record names the rule (`selectionReason.notchDropRules`).

**Follow-up chains (CONDUCTOR_POLICY §6).** When the grader emits a follow-up question, the tutor presents it and grades the student's reply via `ChatRequestType.followUpAnswer`. Follow-up signals are capped to `weak` strength and the difficulty multiplier is forced to `medium`, regardless of the original probe's settings. Default depth cap is 1; subgoals with `allowChains: true` allow depth 2.

**Degraded mode (CONDUCTOR_POLICY §7.3).** The grader-fallback rate is tracked in a rolling window. When the threshold is exceeded (e.g. ≥3 fallbacks in the last 5 grading calls), the conductor enters degraded mode: `planNext()` returns a `degraded` plan, `TutorService` surfaces a Dutch system message ("Er is iets mis met de feedback…"), and a `sustainedLlmFailure` strong event is emitted. New questions halt until the session resets.

**Mid-session curriculum watch (CONDUCTOR_POLICY §7.4).** `TutorService` subscribes to the active root's children stream. If the active subgoal is deleted, the student is redirected to the next unmastered subgoal (`subgoalDeletedRedirect` audit event). If a new LO is added, the cached `progress` value is recomputed so a previously 1.0 subgoal flips back below.

**Persistence model.** `LoBeliefsService` reads/writes `lo_beliefs` (one upsert per affected LO per turn). `AccountService.setCalibration()` writes the embedded calibration substructure. `ProgressService.upsert` writes the derived `progress` cache and a best-effort `progress_history` sample. `TurnHistoryService.append()` writes a full `PersistedTurnRecord` to `turn_history` (best-effort — Cosmos blips don't dead-end the student flow).

**Student-facing surfaces.**
- [features/progress/leerpad_page.dart](lib/features/progress/leerpad_page.dart) — stack of [LeerpadCard](lib/features/progress/widgets/leerpad_card.dart)s, one per root goal; active card expands to show child chips ([leerpad_child_chip.dart](lib/features/progress/widgets/leerpad_child_chip.dart)) and a "Verder" CTA. The chips wrap onto the next line instead of scrolling sideways, so every one is in view in a narrow window (#252). Goal titles and descriptions here, in the objective banner, in the theory page's header pill, in the student's own `GoalTile` and in the Options goal picker are in the app language (#210, `localizedGoalOf`): the goal's translation when there is one, else the Dutch text without a notice. Teacher pages (goals, questions, milestones, reports, the student drawer) show the Dutch source; prompts get the Dutch text.
- [features/progress/student_progress_list.dart](lib/features/progress/student_progress_list.dart) + [goal_tile.dart](lib/features/progress/goal_tile.dart) — older list view, still used inside the teacher detail drawer.

### Level-up overlay

[services/progression/level_up_controller.dart](lib/services/progression/level_up_controller.dart) holds a nullable `LevelUpEvent`; [LevelUpOverlay](lib/widgets/level_up_overlay.dart) listens and fades in a celebration card. XP ([shell_state.dart](lib/features/shell/shell_state.dart), `xpStateProvider`) = `oefeningCount` × `kXpPerOefening` (20, #217) + mastery XP (`masteryXpProvider`: Σ `progress` × `kXpPerSubgoal` (100) over the non-optional subgoals); every level is `kXpPerLevel` (500) wide (#116). `TutorService` arms the controller — `armOefening()` before every first graded answer, `armConceptMastered` when the conductor reports a mastered concept goal — and feeds it both XP parts from `xpStateProvider`; only a level above the one seen when something was armed pushes an overlay, throttled to one per 10 minutes. The concept's card ("Je hebt {concept} onder de knie.") when a concept is armed and the mastery XP itself crossed; otherwise the oefeningen card ("Je hebt al {count} oefeningen gemaakt.", `LevelUpEvent.oefeningen`).

### Badges (#220)

A second motivator next to XP, for moments worth marking: a badge gives **no XP** and never touches a grade. [services/badges/](lib/services/badges/):

- **The set** ([badge_catalog.dart](lib/services/badges/badge_catalog.dart)): 19 badges in tiers (Inzet, Thuiswerker, Lesweken, Moeilijk is mijn tweede naam, Op dreef, Gatenvuller, Vloeiend Python, Schrijver, Allrounder, Kennis, Mijlpalen, Olifantengeheugen, Nog altijd paraat, Oude bekende, Comeback, Van fout naar juist, Hint genomen raak geschoten, Doorzetter, Taaie — thresholds set on the September numbers), a "Kenner van {hoofddoel}" per root goal (all its non-optional LOs mastered), and 14 single ones, all secret but "Hello, World!". Ids are what the account stores; never change one.
- **The rules** ([badge_facts.dart](lib/services/badges/badge_facts.dart)): pure functions over the student's `turn_history`, plus the goals and the lesson time of the class (#219's rule, 10 minutes either side; an old `home` record in lesson time counts as lesson). An oefening is #217's: graded, not a follow-up, with a subgoal. Hints and "Rubber duck" come from the record's `usage`, "Bugjager" from `keyDisputed`, "Rome" from `askedAt`. Times of day are local. Without lesson times for the class, Thuiswerker and Lesweken are unknown and never awarded.
- **When** ([badge_service.dart](lib/services/badges/badge_service.dart)): the shell reads `badgeServiceProvider` after its first frame; for a student (never a teacher) it reads the history once (`TurnHistoryService.listForBadges`, one partition query), and `TutorService` hands it every graded record once the record is built — after the feedback is on screen. Earned tiers go to the account doc (`AccountService.awardBadges`); what that write raised is announced: one summary for the first look ("Je hebt al 14 badges verdiend!") or from three at once, else a notice per badge. A failed read shows the stored badges without progress and is retried after the next graded turn.
- **Look** ([theme/badge_style.dart](lib/theme/badge_style.dart), [widgets/badges/badge_frame.dart](lib/widgets/badges/badge_frame.dart)): a rounded hexagon drawn in code from the palette (both themes), glyph at half the frame, bronze / silver / gold then dots per tier, grey when not earned, "?" for a secret. Glyphs from game-icons.net (Delapouite, two by Lorc; CC BY 3.0, author per icon in the catalog) under `assets/badges/`, background and fill stripped so the frame tints them.
- **Pages**: the student's trophy case ([features/badges/prijzenkast_page.dart](lib/features/badges/prijzenkast_page.dart), `Section.trophies`) — tier, "37/50", secrets as "?"; the notice ([badge_toast_overlay.dart](lib/widgets/badges/badge_toast_overlay.dart)) over the chat's messages in the session, never over the exercise (#283), top right on the other pages, with the `Confetti.json` Lottie; the proof sheet ([badge_proof_sheet.dart](lib/features/badges/badge_proof_sheet.dart)) under Options for a teacher or a developer build — ten states at 32/64/128 px on both palettes, the whole set, the notice and an example case; the icon credits under Options → About.
- **Class podium** (#221, [class_podium.dart](lib/services/badges/class_podium.dart)): gold, silver and bronze for the first three of a class to finish a subgoal, per subgoal, three places also in a small class; finishing again does not count, no class means no podium. The places are docs in the `podium` partition of `config` (see Data model); the medal goes on the account doc with the other badges and is announced like them ("Goud: {onderwerp}"). Only the winner sees it: the trophy case's "Klaspodium" shows the student's own medals, no ranking and no other names. Glyph: Delapouite's sport-medal, in the metal of the place.
- **The teacher's badges** (#221): "Badge toekennen" in the header of the student drawer ([award_badge_dialog.dart](lib/features/account/detail/award_badge_dialog.dart)) gives Foutenjager (reported a wrong question — by the question ID of #216), Helpende hand or Goede vraag!, each as often as the teacher likes; the dialog shows how often each was given. The student's app announces a new one at its next account poll or start and marks it `seen` on the doc, so another laptop does not announce it again; the trophy case's "Van je leerkracht" shows all three with "3× gekregen". Glyphs by Delapouite (sherlock-holmes, life-buoy, think); a muted plum of their own (`BadgeTone.teacher`).

### Teacher dashboard

- **Goal authoring:** [features/goals/goals_page.dart](lib/features/goals/goals_page.dart) — three-pane layout (roots / children / editor) with drag-and-drop reparent and reorder. Subtree backup/restore lives in [goals_service.dart](lib/services/goal/goals_service.dart). Reorder and subtree-delete use a Cosmos transactional batch since every doc shares the `/type = "goal"` partition. New **Export goals** / **Import goals** actions serialize to a v2 JSON envelope (`{version: 2, exportedAt, goals: [{goal, subgoals}, …]}`) including `moduleId`, `teachingTips`, `allowChains`, `objectives[]`, and `contentId`. Import offers two modes: **Add** (strict — aborts on any id collision) and **Replace** (upserts by id while preserving each existing `contentId` link, then deletes any goals not in the imported file). The subgoal editor surfaces an inline `_LesinhoudRow` showing whether authored content exists with a one-click handoff to the Lesinhoud page. It also lists the subgoal's learning objectives ([objectives_editor.dart](lib/features/goals/editor/objectives_editor.dart), #313): the id read-only, the text, kind, weight and optional flag saved together through `GoalsService.updateObjectives`, which matches on the id, never adds, drops or reorders an objective and leaves every other field of the doc; in English the block edits each text's `objective_${subgoal}.${lo}` translation. `allowChains` has a switch.
- **Lesinhoud:** [features/lesson_content/lesson_content_page.dart](lib/features/lesson_content/lesson_content_page.dart) — see "Lesson content authoring" above.
- **AI-instruction authoring:** [features/instructions/instructions_editor_page.dart](lib/features/instructions/instructions_editor_page.dart) — left pane lists instruction docs, middle lists named sections, right is a markdown `CodeField` editor. Save persists the whole `sections` map back to Cosmos. Supports importing/exporting Markdown via `file_picker`.
- **Account admin:** [features/account/accounts_page.dart](lib/features/account/accounts_page.dart) — paginated `DataTable` with columns EMAIL (with "last active" subtext), NAAM, STREAK (placeholder em-dash), HUIDIG DOEL (computed via `_activeRootTitle`), VOORTGANG (bar + % via `_overallRootProgress`), STATUS (active/idle dot + red badge with unacknowledged-strong-event count from `TurnHistoryService.watchStrongUnacknowledgedFor(uid)`), SLEUTEL (global-key switch), ACTIES (delete). The KLAS cell and the bulk "Klas toewijzen" (#91) open `ClassChoiceDialog`: a class from the class list or "geen klas" (#218); a class on an account that is not in the list is shown as it is, with a warning. Tapping a row opens [features/account/detail/student_detail_drawer.dart](lib/features/account/detail/student_detail_drawer.dart), which composes:
  - [student_status_summary.dart](lib/features/account/detail/student_status_summary.dart) — one-line "Recent actief op X" / "Geen recente activiteit" header.
  - [signal_events_section.dart](lib/features/account/detail/signal_events_section.dart) *(new)* — strong + audit events from `turn_history`, newest-first; severity dot + Dutch label per `TurnSignalEventKind`; a `provenanceGap` (#107) names its LO by statement (the drawer passes the goals) with the home and class counts; a `noProgress` (#229) its subgoal by title, since when, x of the last y not right and the most-asked LO with its μ; a strong `targetSignalLost` (#229) the run and its LO; "Bevestigen (n)" button calls `acknowledgeAllFor(uid)`.
  - The read-only goal/progress list (older `GoalTile` view).
  - [status_reports_section.dart](lib/features/account/detail/status_reports_section.dart) — per-subgoal AI status reports.
  - [progress_history_charts.dart](lib/features/account/detail/progress_history_charts.dart) — 30 days of progress-history line charts.
- **Badge proof sheet** (#220): a card in Options for a teacher or a developer build opens the proof sheet (see Badges).
- **Developer tools:** the former `DebugDialog`, now a section of [features/options/options_page.dart](lib/features/options/options_page.dart) behind `developerToolsProvider` (`kDebugMode`). "Wipe all progress" deletes `progress`, `progress_history`, `lo_beliefs`, `turn_history` for the current uid and resets calibration. "Show level-up overlay" tests the overlay. Difficulty picker + 5 question-type buttons trigger probes manually. A recent-turns list shows each turn's request type, quality, selection reason, follow-up depth, target LOs, calibration before/after, fallback flag, follow-up question, and signal events; tapping a turn pops a dialog with the full `PersistedTurnRecord` JSON.

### Crash recovery

[crash_recovery_screen.dart](lib/crash_recovery_screen.dart) is pushed onto the navigator by `safeCosmos` on Cosmos 401/403, and by `FlutterError.onError` for unhandled errors. Single button calls `resetAuthAndCacheAndExit()` ([core/cosmos_safety.dart](lib/core/cosmos_safety.dart)).

## 6. State management & data flow

### Pattern

`flutter_riverpod` for both DI and reactivity. Services are declared as `Provider<T>` (immutable), `NotifierProvider<N, S>` (mutable state machine), or `StateProvider<T>` (simple mutable value) and consumed via `ref.watch` / `ref.read` in `ConsumerWidget` / `ConsumerState`.

`ValueNotifier` + `ValueListenableBuilder` is still used for leaf state inside services where Riverpod granularity would be overkill (`OutputService.lines`, `OutputService.isRunning`, `OutputService.pendingInputRequest`).

Notable Riverpod providers:
- **Identity / account:** `authServiceProvider`, `isTeacherProvider`, `accountServiceProvider`, `localApiKeyStorageProvider`
- **Curriculum / content:** `goalsServiceProvider`, `goalSelectionProvider`, `globalConfigServiceProvider`, `instructionsServiceProvider`, `contentServiceProvider` *(new)*, `trajectenServiceProvider` / `werktrajectProvider` *(#355, #356)*
- **Tutor / mastery:** `tutorServiceProvider`, `chatServiceProvider`, `loBeliefsServiceProvider` *(new)*, `turnHistoryServiceProvider` *(new)*, `splashServiceProvider`, `outputServiceProvider`, `subgoalLoDisplayProvider` *(#230 — the segments of the student's subgoal bar, published by the conductor)*
- **Shell / UI:** `sectionProvider`, `modeProvider`, `ambientProgressProvider`, `profileProvider`
- **Chat-flow state:** `streamStateProvider`, `mcqPendingProvider`, `activeMcqProvider` *(new — non-null while an MCQ is in flight; takes over the practice surface)*
- **Progression:** `levelUpControllerProvider`, `xpStateProvider`
- **Options / appearance:** `localeServiceProvider`, `themeServiceProvider` + `systemBrightnessProvider` + `appPaletteProvider` *(#32)*, `modelPreferenceProvider` *(#32)*, `developerToolsProvider`
- **Updater:** `updateControllerProvider` *(#47)*, with `updateServicesProvider` / `updateFeedUrlProvider` / `updateAutoCheckProvider` / `installerLauncherProvider` as the seams a test overrides
- **Playground:** `playgroundFilesServiceProvider`, `playgroundSyncServiceProvider` *(#31)*
- **Bug reports:** `gitHubDeviceFlowProvider`, `githubIssueServiceProvider`, `githubTokenStorageProvider` *(#57)*

### Cosmos REST + polling

[core/cosmos_client.dart](lib/core/cosmos_client.dart) is a hand-rolled REST client (~420 lines) that signs requests with HMAC-SHA256 over the canonical Cosmos auth payload (`MasterKeyAuth`). It supports `read`, `query` (with continuation-token pagination), `create`, `upsert`, `replace`, `delete`, and atomic `executeBatch` for multi-doc transactions within a single partition. 429s are retried internally up to 3 times honouring `x-ms-retry-after-ms`, capped at 5 s; 401/403 surface as `CosmosException` with `isAuthError == true`.

Reactivity is built on **polling**: [`pollingStream`](lib/core/cosmos_safety.dart) emits an immediate first fetch on subscribe, then ticks on `kCosmosPollInterval` (5 s) without overlapping requests. `safeCosmos` wraps one-shots and pushes `CrashRecoveryScreen` on auth errors; `safeCosmosStream` logs auth/throttle errors flowing through a stream without swallowing them.

### Boot flow

1. `WidgetsFlutterBinding.ensureInitialized()` and `FlutterError.onError` wired to the recovery screen.
2. A `ProviderContainer` is created manually; `authServiceProvider.notifier.tryAcquireTokenSilent()` is awaited *before* `runApp`. The container is handed to `UncontrolledProviderScope`.
3. `GoalsApp` (`ConsumerWidget`) watches `authServiceProvider`, `accountServiceProvider`, and `localApiKeyStorageProvider`:
   - `identity == null` → `SignInPage`.
   - account doc still loading → spinner.
   - the config's first answer still pending → the same spinner; `config/global`'s `MinimumVersion` above this build → `UpdateRequiredScreen` (#165), with no shell and no session behind it.
   - `!mayUseGlobalKey && !hasLocalKey` → `LocalKeyGateScreen`.
   - else → `AppShell`.
4. `AppShell` fires `updateControllerProvider.notifier.start()` once after the first frame. It returns without a request unless `autoCheck` is on (`kReleaseMode`, #47), and it never installs anything by itself: a successful check only flips `UpdateState.isOffering`, which mounts `UpdateOfferBar` (#48).
5. `AccountService` listens to the auth identity. On a new identity it calls `_ensureProfile`, subscribes to `watchAccount(uid)`, and on the first non-null emission calls `TutorService.initializeSession(force: true)` once per uid.

### One graded turn (UI → grader → beliefs → audit)

1. Student answers via the chat composer (or picks an MCQ option in `QuizView` / `mcq_options_widget`).
2. `ChatWidget.onMessageSend` (or the MCQ click handler) → `TutorService.handleStudentMessage(text)` routes to a `ChatRequestType` based on the in-flight plan (`explainAnswer`, `socraticFeedback`, `followUpAnswer`, else `studentQuestion`; a theory page on screen → `contentQuestion`, #132). A quiz is answered only by its pick (`submitMcqAnswer` → `mcqAnswer`): text typed while it waits is a `studentQuestion` carrying `open_quiz` (#271).
3. `TutorService.queryTutor(...)` builds an `input` JSON via `QuestionFormatter` (grading payloads now carry `target_los` *and* `goal_scope_los` so the grader can validate signals against the active root's full LO set). `InstructionGenerator.generateInstructions(type)` assembles the system prompt as `envelopeContract + alwaysInclude + typeSpecific`, with `{targetLOs}`, `{goalScopeLOs}`, `{teachingTips}` (alias `{suggestions}`), `{goal}`, `{subgoal}` substituted; legacy `{known concepts}` expands to empty. Streamable types call `OpenaiConnector.sendRequestStream`; grader and `status` calls go through non-streaming `sendRequest`.
4. The response is parsed by `AIResponseParser.parse(...)` (envelope-first, legacy-JSON fallback) into a `ChatResponse` subtype and dispatched via `dispatchResponse(parsed, ctx)` in [response_handlers.dart](lib/services/tutor/responses/response_handlers.dart) to one of 13 `*Handler` classes. Each handler receives a `TutorContext` of small callbacks so the strategy code stays free of cross-service knowledge.
5. **Question handlers** (`SocraticQuestion`, `MultipleChoice`, `CompleteCode`, `ExplainCode`, `WriteCode`) set the in-flight exercise type, push starter code into `CodeService` if relevant, and play a sound. `MultipleChoiceHandler` shuffles the option list with `Random()` before passing it to `setActiveMcq()` to defeat positional bias in the LLM's option ordering — the grader only sees the option *text* the student picked, so round-trip integrity is preserved. Before that, `ChatResponseFactory` merges options that look the same in a tile (`MultipleChoice.withLookAlikesMerged`, #254: compared without whitespace at line ends and empty lines at the end); a question whose key looks the same as a distractor, or that merging leaves with fewer than three options, becomes an `ErrorResponse` (`optionsLookAlike`) and the retry fetches a new one, as for a blank-less `complete_code` (#78).
6. **Grading handlers** (`CodeFeedback`, `McqFeedback`, `ExplainFeedback`, `SocraticFeedback`) call `TutorService.integrateGradedAnswer(...)`:
   - [graded_answer_builder.dart](lib/services/tutor/responses/graded_answer_builder.dart) validates each `GraderPayload` signal against the `scopeSubgoals` (the active root's children). If every signal is out-of-scope or malformed, it synthesises a single weak signal on the originally-targeted LO (positive/neutral/negative from the grader's overall quality) and sets `hadFallback = true` for degraded-mode tracking.
   - `Conductor.integrateAnswer(...)` reads the affected `LoBelief`s (with decay), maps each signal through `belief_math.signalDeltas(kind, strength, askedDifficulty)` to (αDelta, βDelta), applies them via `applyEvidence` (cap-then-shrink at 20), updates `lastPositiveAtCalibratedAt` / `recentNegativesAtCalibrated`, and persists each affected belief. It then updates `account.calibration` (window append, possible promote/demote), recomputes the cached subgoal `progress` value, and detects subgoal advancement.
   - On advancement, the cascade fires (auto-skipping already-mastered subgoals up to the cap), surfaces sounds + splash, and arms the next exercise; on cap-overflow it emits `cascadeHalt`.
   - Strong/audit events are appended to the in-flight `PersistedTurnRecord` (e.g. `stuckLoAdvance`, `singleLoDeadlock`, `repeatedDemotions`, `sustainedLlmFailure`, `cascadeHalt`, `emptyObjectivesBlock`, `subgoalDeletedRedirect`).
   - `TurnHistoryService.append(record)` writes the full audit doc, and `TurnContentService.record` the question, answer, feedback, raw and dropped signals and context next to it in `turn_content` (#228) — both unawaited.
   - The handler returns one of `IntegrateOutcome.advancing | followUpPresented | continuing`. If a follow-up was emitted by the grader and the conditions in `_shouldPresentFollowUp()` pass (the answer was not `correct`, #372; depth ≤ cap; LO not stuck; allowChains for depth 2), the tutor stores it and asks the chained question; otherwise the handler chains into `requestExercise()`.
7. **Status / hint / answer handlers** apply their effects and don't update beliefs. `StatusSummary` routes through `ReportService.updateForCurrentChildGoal(...)` and persists to `status_reports`. `Hint` calls `Conductor.hintProvided()` (no-op under the new model; kept for compatibility). `Answer` is a generic non-graded reply.

### Teacher-authored AI instructions → runtime prompt

1. Teacher edits `instructions/{docId}.sections{key: text}` in [InstructionsEditorPage](lib/features/instructions/instructions_editor_page.dart). Each `docId` is named after a `ChatRequestType`; a special `alwaysInclude` doc holds shared instructions.
2. On every tutor request, [InstructionGenerator.generateInstructions(type)](lib/services/tutor/instruction_generator.dart) reads instruction docs from `InstructionsService.cachedAll`, finds the doc whose id matches the `ChatRequestType` name, concatenates its sections, then assembles the prompt as `envelopeContract + alwaysInclude + typeSpecific` (deliberate order for prompt-cache prefix stability), then — on an `mcqAnswer` call only — the fixed `answerKeyDirective` (how to treat the `correct_option` a pick's grading input carries, #197), then — on every grading call whose reply can carry a `followUp` (`submitCode`, `mcqAnswer`, `explainAnswer`, `socraticFeedback`, `followUpAnswer`) — the fixed `followUpDirective` (no follow-up after a right answer, never what the feedback just said, never only one more call, #372; the TutorService also presents none after a `correct` grade), then — on the graders of an answer the student wrote (`submitCode`, `explainAnswer`, `socraticFeedback`, `followUpAnswer`, not a pick) — the fixed `rightAnswerFeedbackDirective` (on a right answer: what is good and why, and stop; no remarks on style or wording, no tip or extra question, nothing called missing that the answer already says, #373), then — on a `studentQuestion`, `contentQuestion` or `requestHint` while a quiz is open — the fixed `openQuizDirective` (do not give the quiz's answer away, #271), then — on a `studentQuestion` or `contentQuestion` while a `write_code` / `complete_code` exercise is in flight — the fixed `openCodeExerciseDirective` (do not hand over its solution, #273), then — on a `contentQuestion` while an `explain_code` / socratic exercise or a follow-up waits for its answer in the chat — the fixed `openChatQuestionDirective` (do not give that answer away; the chat adds a "Naar de vraag" notice under the reply, #324), and last the output-language directive (#117).
3. Each section is run through `_replaceTags(...)` which substitutes `{goal}`, `{subgoal}`, `{teachingTips}` (alias `{suggestions}`), `{targetLOs}`, `{goalScopeLOs}` (case-insensitive, whitespace-tolerant). `{known concepts}` is silently expanded to empty for backward compatibility with old instruction docs.
4. The assembled string is sent to `OpenaiConnector` as the system message. The user-turn payload is a JSON object built by [QuestionFormatter](lib/services/tutor/question_formatter.dart). Question helpers take `targetLOs: List<LearningObjective>`; grading helpers take `targetLOs` + `goalScopeLOs`; new `followUpAnswer()` carries the follow-up question, student answer, optional rationale, and chain depth.
5. The connector keeps three history lists capped at 50 entries each, and includes one of them per call based on `PreviousInputs.includeAll | includeSession | exercise | newSession` (see "Conversation history" in `docs/LLM_CONTRACT.md`). The streaming path only records the user turn into history once the stream finalises successfully and the parsed response isn't an `ErrorResponse`.

## 7. Known limitations / TODOs / rough edges

Open work is tracked as GitHub issues on `yvanvds/AI-tutor-Python`; there is no in-tree planning doc. The load-bearing design docs are `docs/CONDUCTOR_POLICY.md`, `docs/STUDENT_MODEL.md`, and `docs/LLM_CONTRACT.md`. Notable rough edges visible in the code itself:

- **Lesson content is half-wired.** The Lesinhoud authoring page works end-to-end, but only some subgoals have authored `Content`. `ExplainView` falls back to a placeholder where no content exists, and the markdown renderer is the canvas's only content source — there's no curriculum tree of "lessons" yet.
- **Cosmos auth is master-key.** [cosmos_client.dart](lib/core/cosmos_client.dart) has an `AadTokenAuth` stub for the eventual swap to per-user AAD RBAC; until then every authenticated student holds the database master key.
- **No realtime listeners.** All cross-device updates rely on a 5 s `pollingStream` tick.
- **Local API key not used.** `LocalApiKeyStorage.saveKey(...)` writes to `SharedPreferences`, the gate screen requires it, but `OpenaiConnector._apiKey = Env.apiKey` always uses the build-time obfuscated key.
- **`config/global` ApiKey field unused.** Only `GlobalConfig.model` is consumed by `OpenaiConnector`.
- **Tokens stored unencrypted.** The Entra token bundle lives in `shared_preferences`. Per the school's "I don't care if students tamper" stance.
- **`crash_recovery_screen.dart` has an unreachable `exit(0)`** after `resetAuthAndCacheAndExit()`.
- **No sandboxing of student code.** The script runs in a child process via `py_runner` with full filesystem/network access.
- **`dart_openai` is pinned to a personal fork** (`https://github.com/yvanvds/openai.git`).
- **Windows-only.** No iOS/Android/macOS/Linux/Web target.
- **UI text goes through `AppLocalizations`** (#23): English is the base language and Dutch the translation, both under [lib/l10n/](lib/l10n/), with the language picked in the Options panel. Teacher-authored data — goal titles, lesson content, AI instructions — is not part of the ARB files and stays in whatever language it was written in; lessons and goal titles/descriptions can have translations of their own in `translations` (#206–#210).
- **Goal import "Replace" mode preserves contentId but not authored Content docs themselves.** A re-imported tree keeps the link, but if the imported tree omits a subgoal, the link is dropped and the orphaned `Content` doc is left in the container.
- **`isWarmUp` is a vestigial field** on `progress_history` samples — the new conductor has no warm-up phase but writes `false` for backward compatibility with the existing time-series.

## 8. Build & run

### Required config files

- **`.env`** at the repo root (gitignored). Required entries:
  ```
  OPEN_AI_API_KEY=sk-...
  COSMOS_ENDPOINT=https://<account>.documents.azure.com:443/
  COSMOS_KEY=<primary-master-key>
  ENTRA_TENANT_ID=<tenant-guid>
  ENTRA_CLIENT_ID=<app-registration-client-id>
  ENTRA_REDIRECT_URI=http://localhost
  ```
  `OPEN_AI_API_KEY` and `COSMOS_KEY` are obfuscated at build time via `envied`; the others are not secrets.

  One **optional** entry sits beside them (#57):
  ```
  GITHUB_OAUTH_CLIENT_ID=Ov23li...
  ```
  It is the public client id of the GitHub OAuth app the in-app bug reporter signs in with. The device flow has no client secret, so this is not obfuscated. It defaults to the empty string, and a build without it still compiles — `GitHubDeviceFlow.isConfigured` is then false and the Options panel says it cannot sign in to GitHub. README "Step 8" registers the app (the one setting that matters there is **Enable Device Flow**).

- **Entra app registration prerequisites** (Azure Portal → App registrations → your app):
  - "Authentication" → add `http://localhost` as a redirect URI under "Mobile and desktop applications".
  - "App roles" → define a `Teacher` role and assign it to teacher accounts.
  - "API permissions" → `openid`, `profile`, `email`, `offline_access` (delegated, Microsoft Graph).

- **Cosmos DB** account with database `python-tutor` and containers:
  - per-user (partition `/uid`): `accounts`, `progress`, `progress_history`, `status_reports`, `lo_beliefs`, `turn_history`, `playground_files`, `turn_content` (#228, with Time to Live on, no default: `defaultTtl: -1`)
  - per-subgoal (partition `/subgoalId`): `questions` (#185)
  - per-language (partition `/language`): `translations` (#206)
  - single-partition (partition `/type`): `goals`, `instructions`, `config`, `content`, `milestones`, `podium`

### Commands

```powershell
# Get dependencies
flutter pub get

# Generate envied + any other build-runner outputs (run after editing .env)
dart run build_runner build --delete-conflicting-outputs

# Run on Windows desktop (only supported platform)
flutter run -d windows

# Static analysis
flutter analyze

# Tests (mocktail-based unit + widget tests under test/)
flutter test

# End-to-end flows on the Windows desktop (integration_test/, issue #28):
# real app root + shell + services, in-memory Cosmos, bypassed sign-in.
# All flows run from one entrypoint (app_test.dart) in one app process;
# a single flow: flutter test integration_test/flows/<flow>.dart -d windows
flutter test integration_test -d windows

# Build a release Windows executable
flutter build windows --release

# Package as an installer (.exe via Inno Setup) — see distribute_options.yaml + windows/packaging/
flutter pub global activate flutter_distributor
flutter_distributor release --name=windows
```

### Update channel

The release *is* the manifest (#50). `tooling/build_release.ps1` publishes a GitHub release whose tag carries the version and whose assets are `python_teacher_install.exe` and `python_teacher_install.exe.sha256`; there is no `version.json` on GitHub Pages any more, and nothing left to keep in lockstep with the release it describes (that lockstep is what broke in #45).

The flow, split across three files (#47):

- [core/github_release.dart](lib/core/github_release.dart) — GETs `api.github.com/repos/yvanvds/AI-tutor-Python/releases/latest` unauthenticated (the repo is public, so no token ships to a student), reads the tag as the version, picks the installer asset, and fetches the `.sha256` beside it. `/releases/latest` already excludes drafts and pre-releases. A missing checksum asset is a failure, not an offer. Requests time out (10 s) and a spent rate limit is reported as such (#46).
- [core/update_controller.dart](lib/core/update_controller.dart) — `UpdatePhase` (`idle → checking → upToDate | available → downloading → applying | failed`) with every side effect behind a `UpdateServices` seam, so the whole flow is testable with no network. `check()` never throws; `apply()` is only ever reached from a button a person pressed.
- [core/update_bootstrap.dart](lib/core/update_bootstrap.dart) — the production wiring, and the only file here that touches the network, the disk or a process. `updateAutoCheckProvider` is `kReleaseMode`, so a `flutter run` checkout and every integration-test boot stay offline; `updateFeedUrlProvider` is what the harness overrides.

On screen, an available update shows as [UpdateOfferBar](lib/widgets/update_status.dart) — a strip of shell chrome with **Update** and **Later**, plus download progress — rather than the old blocking dialog (#48). The same state, and a manual **Check for updates**, are in Options → About. Accepting downloads the installer to `%TEMP%`, verifies its SHA-256 (streamed, never buffered), deletes it on a mismatch, and otherwise runs it `/SILENT /NOCANCEL /NORESTART /RELAUNCH=1` before `exit(0)`. The install is **per-user** (`%LOCALAPPDATA%`), so it needs no UAC prompt, and `/RELAUNCH=1` is the custom switch `installer.iss` reads to start the app again afterwards (#49, #55).

A **minimum version** (#165) closes the gap **Later** leaves open: a student who declines every update keeps writing with a build whose `toMap`s do not know the fields later builds added, and since Cosmos treats an upsert as a whole-document replacement, every such write erases them again (`highestPositiveDifficulty` vanished from restored belief docs within two minutes, written by a laptop still on a pre-#103 build). `config/global` may therefore carry `MinimumVersion`; [core/update_required.dart](lib/core/update_required.dart) evaluates it against `appVersionProvider` — unknown until the config's first answer, then re-evaluated on every poll — and `GoalsApp` mounts [UpdateRequiredScreen](lib/widgets/update_status.dart) instead of the shell for a build below it: the same check, download and checksum wiring, **Update** or **Check for updates**, and nothing to dismiss. A minimum raised during a lesson takes effect on every open app within one poll; one lowered again lets them back in. A blank or unparseable minimum is ignored (logged), so a typo cannot lock the school out. For detection, every `turn_history` doc carries `clientVersion` since #165.
