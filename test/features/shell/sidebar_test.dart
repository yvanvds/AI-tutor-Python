// Issue #26 — the instructions editor (tutor system-prompt editor) is a
// developer tool and must not be reachable from the regular teacher UI. It is
// gated behind [developerToolsProvider] (kDebugMode in the shipping app).
//
// Issue #25 — the sidebar's bottom strip is an Options entry (a real section,
// routed like the others) plus sign-out. The former Settings popup and Debug
// icon buttons are gone: language moved into the Options page and the debug
// tools live in its developer-gated section.
//
// Issue #129 — the grade formula document is a section of its own, in the
// student group, so every signed-in user (a teacher included) can open it.
//
// Issue #151 — "My reports" is a second student-group section, next to the
// formula. Unlike the formula it is student-only: it lists the signed-in
// user's own published reports, and a teacher is never graded, so they get
// the class-wide "Reports" of #148 instead.
//
// Issue #156 — the rail has to fit. It grew a section per feature until it
// was 25 px short of the 720 px window the Windows runner creates, and the
// tenth entry overflowed it by 21 px — which only the end-to-end run found,
// because nothing here said "the rail must fit". The two height tests below
// are that missing statement: at 720 px every entry is reachable *without*
// scrolling (the flows tap `find.byTooltip('Reports')` with no
// `ensureVisible`) with a whole entry of slack left over, and on anything
// shorter the destinations scroll instead of overflowing while Options and
// sign-out stay pinned. An eleventh entry now fails here, cheaply, instead
// of in a Windows integration run.
//
// Issue #185 — that eleventh entry: the teacher's Questions page (the
// question bank). It took the entry of slack, and the rail was tightened to
// buy it back (44 px entries, trimmed logo gaps), as the height test below
// demands.
//
// Issue #218 — the twelfth: the teacher's Classes page, right after
// Students. It took the slack again, and 40 px entries buy it back.
//
// Issue #356 — the thirteenth: the teacher's Tracks page, right after Goals.
// It took the slack once more, and 38 px entries buy it back.
//
// This mounts the real Sidebar over the real providers, overriding only the
// derived profile and the developer-tools flag, so the assertions are about
// what a signed-in user actually sees in the navigation rail.
//
// Not driven through the full app: boot requires an Entra sign-in and a live
// Cosmos endpoint, and there is no integration_test harness in the repo (#28).

import 'package:ai_tutor_python/core/app_mode.dart';
import 'package:ai_tutor_python/features/shell/shell_state.dart';
import 'package:ai_tutor_python/features/shell/sidebar.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/localization.dart';
import '../../helpers/test_app_mode.dart';

const _teacher = Profile(
  name: 'Yvan',
  topic: 'Python',
  level: 1,
  xp: 0,
  xpNext: 500,
  streak: 0,
  role: Role.teacher,
);

const _student = Profile(
  name: 'Sam',
  topic: 'Python',
  level: 1,
  xp: 0,
  xpNext: 500,
  streak: 0,
  role: Role.student,
);

void main() {
  Widget buildApp({
    required Profile profile,
    required bool devTools,
    AppMode? mode,
  }) => ProviderScope(
    overrides: [
      appModeProvider.overrideWithValue(mode ?? kTestSchoolMode),
      profileProvider.overrideWithValue(profile),
      developerToolsProvider.overrideWithValue(devTools),
    ],
    child: localizedTestApp(const Scaffold(body: Row(children: [Sidebar()]))),
  );

  Future<void> mount(
    WidgetTester tester, {
    required Profile profile,
    required bool devTools,
    AppMode? mode,
    Size window = const Size(1400, 900),
  }) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildApp(profile: profile, devTools: devTools, mode: mode),
    );
    await tester.pump();
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Sidebar)));

  testWidgets('teacher without developer tools does not see the instructions '
      'entry but keeps the other teacher sections', (tester) async {
    await mount(tester, profile: _teacher, devTools: false);

    expect(find.byTooltip('Instructions'), findsNothing);
    expect(find.byTooltip('Goals'), findsOneWidget);
    expect(find.byTooltip('Lesson content'), findsOneWidget);
    expect(find.byTooltip('Questions'), findsOneWidget);
    expect(find.byTooltip('Students'), findsOneWidget);
    expect(find.byTooltip('Debug'), findsNothing);
  });

  testWidgets('a teacher gets the Questions entry right after Lesson content, '
      'and tapping it routes to the question bank (#185)', (tester) async {
    await mount(tester, profile: _teacher, devTools: false);

    final entry = find.byTooltip('Questions');
    expect(entry, findsOneWidget);
    expect(
      tester.getTopLeft(entry).dy,
      greaterThan(tester.getTopLeft(find.byTooltip('Lesson content')).dy),
    );
    expect(
      tester.getTopLeft(entry).dy,
      lessThan(tester.getTopLeft(find.byTooltip('Students')).dy),
    );

    await tester.tap(entry);
    await tester.pump();
    expect(containerOf(tester).read(sectionProvider), Section.questions);
  });

  testWidgets('a teacher gets the Classes entry right after Students, and '
      'tapping it routes to the class list (#218)', (tester) async {
    await mount(tester, profile: _teacher, devTools: false);

    final entry = find.byTooltip('Classes');
    expect(entry, findsOneWidget);
    expect(
      tester.getTopLeft(entry).dy,
      greaterThan(tester.getTopLeft(find.byTooltip('Students')).dy),
    );
    expect(
      tester.getTopLeft(entry).dy,
      lessThan(tester.getTopLeft(find.byTooltip('Milestones')).dy),
    );

    await tester.tap(entry);
    await tester.pump();
    expect(containerOf(tester).read(sectionProvider), Section.classes);
  });

  testWidgets('a teacher gets the Tracks entry right after Goals, and '
      'tapping it routes to the trajecten (#356)', (tester) async {
    await mount(tester, profile: _teacher, devTools: false);

    final entry = find.byTooltip('Tracks');
    expect(entry, findsOneWidget);
    expect(
      tester.getTopLeft(entry).dy,
      greaterThan(tester.getTopLeft(find.byTooltip('Goals')).dy),
    );
    expect(
      tester.getTopLeft(entry).dy,
      lessThan(tester.getTopLeft(find.byTooltip('Lesson content')).dy),
    );

    await tester.tap(entry);
    await tester.pump();
    expect(containerOf(tester).read(sectionProvider), Section.trajecten);
  });

  testWidgets('teacher with developer tools sees the instructions entry', (
    tester,
  ) async {
    await mount(tester, profile: _teacher, devTools: true);

    expect(find.byTooltip('Instructions'), findsOneWidget);
  });

  testWidgets('student never sees the instructions entry, even with developer '
      'tools', (tester) async {
    await mount(tester, profile: _student, devTools: true);

    expect(find.byTooltip('Instructions'), findsNothing);
    expect(find.byTooltip('Goals'), findsNothing);
    expect(find.byTooltip('Questions'), findsNothing);
    expect(find.byTooltip('Classes'), findsNothing);
    expect(find.byTooltip('Tracks'), findsNothing);
  });

  testWidgets('bottom strip is Options + sign out for a student; the old '
      'Settings and Debug buttons are gone', (tester) async {
    await mount(tester, profile: _student, devTools: true);

    expect(find.byTooltip('Options'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsNothing);
    expect(find.byTooltip('Debug'), findsNothing);
  });

  testWidgets('stand-alone has no sign out (#264)', (tester) async {
    await mount(
      tester,
      profile: _student,
      devTools: false,
      mode: const StandaloneMode(),
    );

    expect(find.byTooltip('Options'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsNothing);
  });

  // The student's rail, top to bottom, in each mode (#267): the school
  // keeps every entry it has today; stand-alone leaves out what needs one.
  const schoolStudentEntries = [
    'Session',
    'Learning path',
    'Trophy case',
    'Grade formula',
    'My reports',
  ];
  const standaloneEntries = ['Session', 'Learning path', 'Trophy case'];

  List<String> railOrder(WidgetTester tester, List<String> candidates) {
    final shown = [
      for (final t in candidates)
        if (find.byTooltip(t).evaluate().isNotEmpty) t,
    ];
    shown.sort(
      (a, b) => tester
          .getTopLeft(find.byTooltip(a))
          .dy
          .compareTo(tester.getTopLeft(find.byTooltip(b)).dy),
    );
    return shown;
  }

  testWidgets('school mode: a student keeps every entry, the grade formula '
      'and My reports included (#267)', (tester) async {
    await mount(tester, profile: _student, devTools: false);

    expect(railOrder(tester, schoolStudentEntries), schoolStudentEntries);
  });

  testWidgets('stand-alone: no grade formula, no My reports (#267)', (
    tester,
  ) async {
    await mount(
      tester,
      profile: _student,
      devTools: true,
      mode: const StandaloneMode(),
    );

    expect(railOrder(tester, schoolStudentEntries), standaloneEntries);
    expect(find.byTooltip('Grade formula'), findsNothing);
    expect(find.byTooltip('My reports'), findsNothing);
    expect(find.byTooltip('Options'), findsOneWidget);
  });

  testWidgets('stand-alone: no Teacher group, even for a teacher profile '
      '(#267)', (tester) async {
    await mount(
      tester,
      profile: _teacher,
      devTools: true,
      mode: const StandaloneMode(),
    );

    expect(find.text('TEACHER'), findsNothing);
    for (final entry in [
      'Goals',
      'Tracks',
      'Lesson content',
      'Questions',
      'Instructions',
      'Students',
      'Classes',
      'Milestones',
      'Reports',
      'Grade formula',
    ]) {
      expect(find.byTooltip(entry), findsNothing, reason: entry);
    }
  });

  test('the sections that need a school (#267)', () {
    expect(Section.values.where((s) => s.isSchoolOnly).toSet(), {
      Section.puntenformule,
      Section.myReports,
      ...Section.values.where((s) => s.isTeacherOnly),
    });
    expect(Section.session.isSchoolOnly, isFalse);
    expect(Section.map.isSchoolOnly, isFalse);
    expect(Section.trophies.isSchoolOnly, isFalse);
    expect(Section.options.isSchoolOnly, isFalse);
  });

  testWidgets('teacher also gets the Options entry', (tester) async {
    await mount(tester, profile: _teacher, devTools: false);

    expect(find.byTooltip('Options'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsNothing);
  });

  testWidgets('tapping Options routes to the options section and highlights '
      'it', (tester) async {
    await mount(tester, profile: _student, devTools: false);
    final container = containerOf(tester);
    expect(container.read(sectionProvider), Section.session);

    await tester.tap(find.byTooltip('Options'));
    await tester.pump();

    expect(container.read(sectionProvider), Section.options);
    // The active indicator is the accent bar; only one item carries it.
    final activeIcons = tester
        .widgetList<Icon>(find.byType(Icon))
        .where((i) => i.icon == Icons.settings_outlined)
        .toList();
    expect(activeIcons, hasLength(1));
    expect(activeIcons.single.color, isNot(equals(Colors.transparent)));

    await tester.tap(find.byTooltip('Session'));
    await tester.pump();
    expect(container.read(sectionProvider), Section.session);
  });

  testWidgets('student sees the grade formula entry and tapping it routes '
      'to the section', (tester) async {
    await mount(tester, profile: _student, devTools: false);
    final container = containerOf(tester);

    expect(find.byTooltip('Grade formula'), findsOneWidget);

    await tester.tap(find.byTooltip('Grade formula'));
    await tester.pump();

    expect(container.read(sectionProvider), Section.puntenformule);
    final icons = tester
        .widgetList<Icon>(find.byType(Icon))
        .where((i) => i.icon == Icons.calculate_outlined)
        .toList();
    expect(icons, hasLength(1));
    expect(icons.single.color, isNot(equals(Colors.transparent)));
  });

  testWidgets('teacher gets the grade formula entry in the student group, '
      'above the teacher header', (tester) async {
    await mount(tester, profile: _teacher, devTools: false);

    final entry = find.byTooltip('Grade formula');
    expect(entry, findsOneWidget);
    expect(
      tester.getTopLeft(entry).dy,
      lessThan(tester.getTopLeft(find.text('TEACHER')).dy),
    );
  });

  testWidgets('student sees the My reports entry and tapping it routes to '
      'the section', (tester) async {
    await mount(tester, profile: _student, devTools: false);
    final container = containerOf(tester);

    expect(find.byTooltip('My reports'), findsOneWidget);
    // The teacher's class-wide run is a different section, and a student has
    // no entry for it.
    expect(find.byTooltip('Reports'), findsNothing);

    await tester.tap(find.byTooltip('My reports'));
    await tester.pump();

    expect(container.read(sectionProvider), Section.myReports);
  });

  testWidgets('a student has the trophy case right under the learning path, '
      'and tapping it routes to the section (#220)', (tester) async {
    await mount(tester, profile: _student, devTools: false);

    final entry = find.byTooltip('Trophy case');
    expect(entry, findsOneWidget);
    expect(
      tester.getTopLeft(entry).dy,
      greaterThan(tester.getTopLeft(find.byTooltip('Learning path')).dy),
    );
    expect(
      tester.getTopLeft(entry).dy,
      lessThan(tester.getTopLeft(find.byTooltip('Grade formula')).dy),
    );

    await tester.tap(entry);
    await tester.pump();
    expect(containerOf(tester).read(sectionProvider), Section.trophies);
  });

  testWidgets('a teacher has no trophy case entry: no badges, and the rail '
      'keeps its slack (#220)', (tester) async {
    await mount(tester, profile: _teacher, devTools: true);

    expect(find.byTooltip('Trophy case'), findsNothing);
  });

  testWidgets('a teacher gets the class-wide Reports and not My reports', (
    tester,
  ) async {
    await mount(tester, profile: _teacher, devTools: false);

    expect(find.byTooltip('My reports'), findsNothing);
    final classWide = find.byTooltip('Reports');
    expect(classWide, findsOneWidget);
    expect(
      tester.getTopLeft(classWide).dy,
      greaterThan(tester.getTopLeft(find.text('TEACHER')).dy),
    );
  });

  /// The scrolling half of the rail — the destinations, without the pinned
  /// Options + sign-out strip below it (#156).
  Finder destinations() => find.byKey(const Key('sidebar-destinations'));

  ScrollPosition railScroll(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: destinations(), matching: find.byType(Scrollable)),
      )
      .position;

  /// The room left under the last destination before the pinned strip — how
  /// many more entries the rail could take at this window height.
  double slackUnder(WidgetTester tester, Finder lastEntry) =>
      tester.getRect(destinations()).bottom - tester.getRect(lastEntry).bottom;

  // A teacher with developer tools is the tallest the rail ever gets: every
  // student section they are shown, every teacher section including the
  // developer-gated instructions editor.
  const teacherEntries = [
    'Session',
    'Learning path',
    'Grade formula',
    'Goals',
    'Tracks',
    'Lesson content',
    'Questions',
    'Instructions',
    'Students',
    'Classes',
    'Milestones',
    'Reports',
  ];

  testWidgets('the tallest rail fits the runner window with every entry '
      'reachable without scrolling and an entry of slack to spare', (
    tester,
  ) async {
    await mount(
      tester,
      profile: _teacher,
      devTools: true,
      window: const Size(1280, 720),
    );

    for (final entry in teacherEntries) {
      expect(find.byTooltip(entry), findsOneWidget, reason: entry);
    }
    // Nothing to scroll: every entry is on screen, which is what the
    // end-to-end flows that tap an entry straight away depend on.
    expect(
      railScroll(tester).maxScrollExtent,
      0,
      reason:
          'the rail does not fit a 720 px window — it is '
          '${railScroll(tester).maxScrollExtent} px too tall, so an entry is '
          'only reachable by scrolling',
    );
    // ... and with room for the next feature that wants one, so the entry
    // after this does not land on the edge again.
    expect(
      slackUnder(tester, find.byTooltip('Reports')),
      greaterThanOrEqualTo(sidebarItemExtent),
      reason:
          'the rail has less than one entry of room left at 720 px; tighten '
          'it before adding another section',
    );

    // The pinned strip is on screen too, at the bottom of the rail.
    final rail = tester.getRect(find.byType(Sidebar));
    for (final entry in ['Options', 'Sign out']) {
      final rect = tester.getRect(find.byTooltip(entry));
      expect(rect.bottom, lessThanOrEqualTo(rail.bottom), reason: entry);
      expect(rect.top, greaterThan(tester.getRect(destinations()).top));
    }
    expect(
      tester.getRect(find.byTooltip('Sign out')).bottom,
      closeTo(rail.bottom - AppSpacing.m, 0.01),
    );

    // No `ensureVisible` — a flow taps the last entry as it is.
    await tester.tap(find.byTooltip('Reports'));
    await tester.pump();
    expect(containerOf(tester).read(sectionProvider), Section.reports);
  });

  for (final height in [600.0, 480.0]) {
    testWidgets('at ${height.toInt()} px the destinations scroll instead of '
        'overflowing, Options and sign-out stay pinned, and every entry is '
        'still reachable', (tester) async {
      await mount(
        tester,
        profile: _teacher,
        devTools: true,
        window: Size(1280, height),
      );

      // A RenderFlex overflow is an exception, so getting this far is half
      // the assertion; say it out loud for the failure message.
      expect(
        tester.takeException(),
        isNull,
        reason: 'the rail overflowed a ${height.toInt()} px window',
      );
      expect(railScroll(tester).maxScrollExtent, greaterThan(0));

      // The bottom strip never scrolls away: it is outside the scroll view.
      final rail = tester.getRect(find.byType(Sidebar));
      expect(
        tester.getRect(find.byTooltip('Sign out')).bottom,
        closeTo(rail.bottom - AppSpacing.m, 0.01),
      );
      await tester.tap(find.byTooltip('Options'));
      await tester.pump();
      expect(containerOf(tester).read(sectionProvider), Section.options);

      // And every destination can still be reached, the last one included.
      for (final entry in teacherEntries) {
        await tester.ensureVisible(find.byTooltip(entry));
        await tester.pump();
      }
      await tester.tap(find.byTooltip('Reports'));
      await tester.pump();
      expect(containerOf(tester).read(sectionProvider), Section.reports);
      expect(tester.takeException(), isNull);
    });
  }

  test('the student-only sections are My reports and the trophy case '
      '(#151, #220)', () {
    expect(Section.values.where((s) => s.isStudentOnly), [
      Section.trophies,
      Section.myReports,
    ]);
    expect(Section.trophies.isTeacherOnly, isFalse);
    expect(Section.trophies.isDeveloperOnly, isFalse);
    expect(Section.myReports.isTeacherOnly, isFalse);
    expect(Section.myReports.isDeveloperOnly, isFalse);
    expect(Section.reports.isTeacherOnly, isTrue);
    expect(Section.reports.isStudentOnly, isFalse);
  });

  test('Section.puntenformule is reachable by students', () {
    expect(Section.puntenformule.isTeacherOnly, isFalse);
    expect(Section.puntenformule.isDeveloperOnly, isFalse);
  });

  test('Section.instructions is the only developer-only section', () {
    expect(Section.values.where((s) => s.isDeveloperOnly), [
      Section.instructions,
    ]);
    expect(Section.instructions.isTeacherOnly, isTrue);
  });

  test('Section.questions is teacher-only, not developer-only (#185)', () {
    expect(Section.questions.isTeacherOnly, isTrue);
    expect(Section.questions.isDeveloperOnly, isFalse);
    expect(Section.questions.isStudentOnly, isFalse);
  });

  test('Section.classes is teacher-only, not developer-only (#218)', () {
    expect(Section.classes.isTeacherOnly, isTrue);
    expect(Section.classes.isDeveloperOnly, isFalse);
    expect(Section.classes.isStudentOnly, isFalse);
  });

  test('Section.trajecten is teacher-only, not developer-only (#356)', () {
    expect(Section.trajecten.isTeacherOnly, isTrue);
    expect(Section.trajecten.isDeveloperOnly, isFalse);
    expect(Section.trajecten.isStudentOnly, isFalse);
  });

  test('the werktraject applies to Goals, Lesson content, Questions and '
      'Milestones only (#356)', () {
    expect(Section.values.where((s) => s.followsWerktraject).toSet(), {
      Section.goals,
      Section.lessonContent,
      Section.questions,
      Section.milestones,
    });
  });

  test('Section.options is reachable by students', () {
    expect(Section.options.isTeacherOnly, isFalse);
    expect(Section.options.isDeveloperOnly, isFalse);
  });
}
