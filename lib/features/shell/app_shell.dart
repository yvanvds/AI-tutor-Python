import 'dart:async';

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/core/update_controller.dart';
import 'package:ai_tutor_python/core/whats_new_controller.dart';
import 'package:ai_tutor_python/features/account/accounts_page.dart';
import 'package:ai_tutor_python/features/badges/prijzenkast_page.dart';
import 'package:ai_tutor_python/features/classes/classes_page.dart';
import 'package:ai_tutor_python/features/goals/goals_page.dart';
import 'package:ai_tutor_python/features/instructions/instructions_editor_page.dart';
import 'package:ai_tutor_python/features/lesson_content/lesson_content_page.dart';
import 'package:ai_tutor_python/features/milestones/milestones_page.dart';
import 'package:ai_tutor_python/features/my_reports/my_reports_page.dart';
import 'package:ai_tutor_python/features/options/options_page.dart';
import 'package:ai_tutor_python/features/progress/leerpad_page.dart';
import 'package:ai_tutor_python/features/puntenformule/puntenformule_page.dart';
import 'package:ai_tutor_python/features/questions/questions_page.dart';
import 'package:ai_tutor_python/features/reports/reports_page.dart';
import 'package:ai_tutor_python/features/session/session_view.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/features/shell/sidebar.dart';
import 'package:ai_tutor_python/features/shell/top_bar.dart';
import 'package:ai_tutor_python/features/trajecten/trajecten_page.dart';
import 'package:ai_tutor_python/services/badges/badge_service.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:ai_tutor_python/widgets/badges/badge_toast_overlay.dart';
import 'package:ai_tutor_python/widgets/goal_splash_overlay.dart';
import 'package:ai_tutor_python/widgets/level_up_overlay.dart';
import 'package:ai_tutor_python/widgets/update_status.dart';
import 'package:ai_tutor_python/widgets/whats_new_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  @override
  void initState() {
    super.initState();
    // Fire and forget: `start()` handles every failure itself and returns
    // immediately on a build that does not check by itself (#47), so the
    // first frame never waits on the network.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ref.read(updateControllerProvider.notifier).start());
      // The other end of the same flow (#119): whatever the *previous* build
      // stashed on its way into the installer. Also fire-and-forget — it only
      // reads a preference, and a launch never waits on it.
      unawaited(ref.read(whatsNewControllerProvider.notifier).load());
      // The badges (#220): counted once from the student's history now, and
      // after every graded answer from here on. Reading the service starts
      // it; it reads, writes and announces by itself, off the first frame.
      ref.read(badgeServiceProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The only place an update is offered — as a strip of chrome that waits,
    // not a modal that announces (#48). Everything else about the flow —
    // deciding, downloading, hashing, launching — lives in the controller,
    // and `apply()` is reachable only from the bar's own button.
    final offering = ref.watch(
      updateControllerProvider.select((s) => s.isOffering),
    );
    // The same strip, for a launch check that did not complete (#124). The
    // two never hold at once — a failed check has no release to offer — but
    // the offer wins on paper so a release is never hidden behind a notice.
    final checkFailed = ref.watch(
      updateControllerProvider.select((s) => s.checkFailed),
    );

    final profile = ref.watch(profileProvider);
    final section = ref.watch(sectionProvider);
    final devTools = ref.watch(developerToolsProvider);
    final standalone = ref.watch(appModeProvider) is StandaloneMode;

    // If a teacher-only section is active but the user is not a teacher, a
    // student-only one while they are (#151: sign-out and back in as the
    // other role keeps `sectionProvider`), or a developer-only section
    // without developer tools, bounce back to the default section. Schedule
    // the state mutation for after this build to keep Riverpod happy.
    if ((section.isTeacherOnly && !profile.isTeacher) ||
        (section.isStudentOnly && profile.isTeacher) ||
        (section.isDeveloperOnly && !devTools) ||
        // Stand-alone (#267): no section that needs a school.
        (section.isSchoolOnly && standalone)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(sectionProvider.notifier).state = Section.session;
      });
    }

    return Scaffold(
      backgroundColor: AppColors.ink0,
      body: Column(
        children: [
          // Above the sidebar as well as the content: this is the app telling
          // the student something, not one page's business.
          if (offering)
            const UpdateOfferBar()
          else if (checkFailed)
            const UpdateCheckFailedNotice(),
          Expanded(
            child: Stack(
              children: [
                Row(
                  children: [
                    const Sidebar(),
                    Expanded(
                      child: Column(
                        children: [
                          const TopBar(),
                          Expanded(child: _bodyFor(section)),
                        ],
                      ),
                    ),
                  ],
                ),
                const GoalSplashOverlay(),
                const LevelUpOverlay(),
                // Above the content, under nothing it should wait for: it
                // holds itself back while a celebration above is up (#220).
                const BadgeToastOverlay(),
                // Last, so a launch that has news to tell puts it in front of
                // anything else that happens to be up (#119).
                const WhatsNewOverlay(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bodyFor(Section section) {
    switch (section) {
      case Section.session:
        return const SessionView();
      case Section.map:
        return const LeerpadPage();
      case Section.trophies:
        return const PrijzenkastPage();
      case Section.puntenformule:
        return const PuntenformulePage();
      case Section.myReports:
        return const MyReportsPage();
      case Section.goals:
        return const GoalsPage();
      case Section.trajecten:
        return const TrajectenPage();
      case Section.lessonContent:
        return const LessonContentPage();
      case Section.questions:
        return const QuestionsPage();
      case Section.instructions:
        return const InstructionsEditorPage();
      case Section.students:
        return const AccountsPage();
      case Section.classes:
        return const ClassesPage();
      case Section.milestones:
        return const MilestonesPage();
      case Section.reports:
        return const ReportsPage();
      case Section.options:
        return const OptionsPage();
    }
  }
}
