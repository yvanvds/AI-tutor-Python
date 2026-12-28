// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Python Course';

  @override
  String get settings_language_label => 'Language';

  @override
  String get settings_language_system => 'System';

  @override
  String get settings_language_english => 'English';

  @override
  String get settings_language_dutch => 'Nederlands';

  @override
  String get sidebar_signOut_tooltip => 'Sign out';

  @override
  String get sidebar_teacherHeader => 'Teacher';

  @override
  String get sidebar_section_session => 'Session';

  @override
  String get sidebar_section_map => 'Learning path';

  @override
  String get sidebar_section_puntenformule => 'Grade formula';

  @override
  String get sidebar_section_myReports => 'My reports';

  @override
  String get sidebar_section_goals => 'Goals';

  @override
  String get sidebar_section_trajecten => 'Tracks';

  @override
  String get sidebar_section_lessonContent => 'Lesson content';

  @override
  String get sidebar_section_questions => 'Questions';

  @override
  String get sidebar_section_instructions => 'Instructions';

  @override
  String get sidebar_section_students => 'Students';

  @override
  String get sidebar_section_classes => 'Classes';

  @override
  String get sidebar_section_milestones => 'Milestones';

  @override
  String get sidebar_section_reports => 'Reports';

  @override
  String get sidebar_section_options => 'Options';

  @override
  String get puntenformule_header_note =>
      'How your grade comes about, in short. The full formula is at the bottom.';

  @override
  String get puntenformule_full_header_note =>
      'The full grade formula, in Dutch: public and versioned. This is the version this build of the app ships with.';

  @override
  String get puntenformule_showFull_lead =>
      'Want to check every rule, down to the decimal?';

  @override
  String get puntenformule_showFull => 'Read the full formula (in Dutch)';

  @override
  String get puntenformule_showShort => 'Back to the short explanation';

  @override
  String get puntenformule_loading => 'Loading the grade formula…';

  @override
  String puntenformule_loadError(String error) {
    return 'The grade formula could not be loaded: $error';
  }

  @override
  String get milestones_page_title => 'Milestones';

  @override
  String get milestones_page_subtitle =>
      'Which goals should be known by which report date, and which of them gate the pass mark.';

  @override
  String get milestones_list_empty => 'No milestones yet.';

  @override
  String get milestones_button_new => 'New milestone';

  @override
  String get milestones_button_save => 'Save';

  @override
  String get milestones_button_delete => 'Delete';

  @override
  String get milestones_placeholder =>
      'Pick a milestone on the left, or create a new one.';

  @override
  String get milestones_field_title => 'Title';

  @override
  String get milestones_field_periodStart => 'Period start (YYYY-MM-DD)';

  @override
  String get milestones_field_dueAt => 'Report date (YYYY-MM-DD)';

  @override
  String get milestones_field_pickDate => 'Pick a date';

  @override
  String get milestones_field_expectedDifficulty =>
      'Expected level for the core';

  @override
  String get milestones_difficulty_easy => 'easy';

  @override
  String get milestones_difficulty_medium => 'medium';

  @override
  String get milestones_difficulty_hard => 'hard';

  @override
  String get milestones_goals_heading => 'Goals in this milestone';

  @override
  String get milestones_goals_hint =>
      'Tick a subgoal to include its learning objectives. Then mark, per objective, whether a student who just passes masters it (core) or not (extension).';

  @override
  String get milestones_lo_core => 'core';

  @override
  String get milestones_lo_extension => 'extension';

  @override
  String get milestones_validation_title => 'Give the milestone a title.';

  @override
  String get milestones_validation_date => 'Use the form YYYY-MM-DD.';

  @override
  String get milestones_validation_order =>
      'The report date must come after the period start.';

  @override
  String get milestones_validation_goals => 'Include at least one subgoal.';

  @override
  String get milestones_saved => 'Milestone saved.';

  @override
  String get milestones_deleted => 'Milestone deleted.';

  @override
  String get milestones_delete_dialog_title => 'Delete milestone';

  @override
  String milestones_delete_dialog_message(String title) {
    return 'Delete \"$title\"? Grade proposals already computed against it stay as they are.';
  }

  @override
  String get milestones_delete_dialog_cancel => 'Cancel';

  @override
  String get milestones_delete_dialog_confirm => 'Delete';

  @override
  String get milestones_overdue_noReports =>
      'Report date passed — no reports generated yet.';

  @override
  String milestones_summary(int core, int extension) {
    return '$core core, $extension extension learning objectives';
  }

  @override
  String get reports_page_title => 'Reports';

  @override
  String get reports_page_subtitle =>
      'Generate and review the milestone reports of a whole class.';

  @override
  String get reports_class_label => 'Class';

  @override
  String get reports_generate => 'Generate reports';

  @override
  String reports_generating(int done, int total) {
    return 'Generating… $done / $total';
  }

  @override
  String get reports_noStudents => 'No students in this class.';

  @override
  String get reports_placeholder => 'Pick a student on the left.';

  @override
  String get reports_status_noData => 'no data';

  @override
  String get reports_status_computed => 'computed';

  @override
  String get reports_status_justified => 'justification';

  @override
  String get reports_status_signedOff => 'signed off';

  @override
  String reports_rowError(String error) {
    return 'Failed: $error';
  }

  @override
  String get reports_retry => 'Retry';

  @override
  String get reports_previous => 'Previous student';

  @override
  String get reports_next => 'Next student';

  @override
  String get reports_grade_title => 'Grade proposal';

  @override
  String get reports_grade_noMilestones =>
      'No milestones defined yet — create one under Milestones.';

  @override
  String get reports_grade_milestone_label => 'Milestone';

  @override
  String get reports_grade_button_compute => 'Compute proposal';

  @override
  String get reports_grade_button_recompute => 'Recompute';

  @override
  String get reports_grade_button_justify => 'Write justification';

  @override
  String get reports_grade_button_signOff => 'Sign off';

  @override
  String get reports_grade_button_busy => 'Working…';

  @override
  String reports_recompute_unchanged(int grade) {
    return 'The grade did not change: $grade/100.';
  }

  @override
  String reports_recompute_unchanged_rewritten(int grade) {
    return 'The grade did not change: $grade/100. The justification was rewritten.';
  }

  @override
  String reports_recompute_unchanged_kept(int grade) {
    return 'The grade did not change: $grade/100. Your own text stays as it is.';
  }

  @override
  String get reports_grade_proposal_label => 'Proposal';

  @override
  String reports_grade_masteryEnd(String value) {
    return 'Mastery now: $value';
  }

  @override
  String reports_grade_core(int counted, int total) {
    return 'Core at level: $counted / $total';
  }

  @override
  String reports_grade_extension(int counted, int total) {
    return 'Extension mastered: $counted / $total';
  }

  @override
  String reports_grade_hard(int counted, int total) {
    return 'Demonstrated at hard: $counted / $total mastered';
  }

  @override
  String reports_grade_reliability(
    int stale,
    int never,
    int supervised,
    int home,
  ) {
    return 'Stale: $stale LOs (never probed: $never). Exercises this period: $supervised supervised, $home at home.';
  }

  @override
  String reports_grade_reliability_unwired(int stale, int never) {
    return 'Stale: $stale LOs (never probed: $never).';
  }

  @override
  String reports_grade_reliability_alwaysLesson(int stale, int never) {
    return 'Stale: $stale LOs (never probed: $never). Class without lesson hours: everything counts as lesson.';
  }

  @override
  String reports_grade_formulaVersion(String version, String ts) {
    return 'Formula v$version, computed $ts';
  }

  @override
  String get reports_grade_justification_title => 'Justification';

  @override
  String reports_grade_justification_failed(String error) {
    return 'Could not write the justification: $error';
  }

  @override
  String get reports_grade_justification_edit => 'Rewrite';

  @override
  String get reports_grade_justification_save => 'Save text';

  @override
  String get reports_grade_justification_cancel => 'Cancel';

  @override
  String get reports_grade_justification_field_label =>
      'Justification for the student';

  @override
  String reports_grade_justification_edited(String ts) {
    return 'Rewritten by you on $ts';
  }

  @override
  String get reports_grade_justification_stale =>
      'The grade changed after you wrote this text — reread it before signing off.';

  @override
  String get reports_grade_adjusted_label => 'Grade for the report card';

  @override
  String get reports_grade_adjusted_invalid =>
      'Enter a whole number from 0 to 100.';

  @override
  String get reports_grade_note_label => 'Reason for adjustment (optional)';

  @override
  String reports_grade_signed(String ts, int grade) {
    return 'Signed off $ts: $grade/100';
  }

  @override
  String reports_grade_signed_note(String note) {
    return 'Note: $note';
  }

  @override
  String reports_grade_failed(String error) {
    return 'Could not compute the proposal: $error';
  }

  @override
  String get reports_release => 'Release';

  @override
  String reports_release_count(int count) {
    return '$count released';
  }

  @override
  String get reports_release_dialog_title => 'Release reports';

  @override
  String reports_release_dialog_message(int count) {
    return 'Publish the $count signed-off reports of this milestone? Those students can read their grade and its justification from that moment on. Do this when the grades go into the report card, so nobody reads theirs days before a classmate.';
  }

  @override
  String get reports_release_dialog_cancel => 'Cancel';

  @override
  String get reports_release_dialog_confirm => 'Release';

  @override
  String reports_release_failed(String error) {
    return 'Releasing failed: $error';
  }

  @override
  String reports_published_at(String ts) {
    return 'Released to the student $ts';
  }

  @override
  String reports_published_revised(String ts) {
    return 'Republished $ts with your rewritten justification.';
  }

  @override
  String get reports_published_tooltip => 'Released to the student';

  @override
  String get myReports_page_title => 'My reports';

  @override
  String get myReports_page_subtitle =>
      'The reports your teacher has released, newest first — your grade and why you got it.';

  @override
  String get myReports_empty =>
      'No report has been released to you yet. One shows up here at a report moment, together with the reasoning behind the grade.';

  @override
  String get myReports_grade_outOf => '/100';

  @override
  String myReports_computedAt(String ts) {
    return 'Computed on $ts';
  }

  @override
  String myReports_revised(String ts) {
    return 'Rewritten on $ts — this is the current text of your report.';
  }

  @override
  String myReports_note(String note) {
    return 'Note from your teacher: $note';
  }

  @override
  String get myReports_breakdown_title => 'How this grade was computed';

  @override
  String myReports_breakdown_mastery(String value) {
    return 'Mastery score M = $value (the proposed grade is M, rounded)';
  }

  @override
  String myReports_breakdown_fractions(String k, String u, String d) {
    return 'k = $k (core) · u = $u (extension) · d = $d (shown at hard)';
  }

  @override
  String myReports_breakdown_core(int counted, int total) {
    return 'Core at the expected level: $counted / $total';
  }

  @override
  String myReports_breakdown_extension(int counted, int total) {
    return 'Extension mastered: $counted / $total';
  }

  @override
  String myReports_breakdown_expectedLevel(String level) {
    return 'Expected level for the core: $level';
  }

  @override
  String myReports_breakdown_hint(String version) {
    return 'Recompute it yourself: the Grade formula tab shows how. This grade used formula v$version.';
  }

  @override
  String get options_page_title => 'Options';

  @override
  String get options_page_subtitle => 'Settings, maintenance and bug reports.';

  @override
  String get options_language_title => 'Language';

  @override
  String get options_language_subtitle =>
      'Applies immediately; \"System\" follows the operating system.';

  @override
  String get options_theme_title => 'Appearance';

  @override
  String get options_theme_subtitle =>
      'Light or dark, stored on this device. \"System\" follows the operating system.';

  @override
  String get options_theme_system => 'Follow the system';

  @override
  String get options_theme_light => 'Light';

  @override
  String get options_theme_dark => 'Dark';

  @override
  String get options_model_title => 'AI model';

  @override
  String get options_model_subtitle =>
      'Which OpenAI model the tutor asks. Applies to this device only; a bigger model is slower and costs more.';

  @override
  String options_model_followGlobal(String model) {
    return 'School default ($model)';
  }

  @override
  String options_model_followDefault(String model) {
    return 'Default ($model)';
  }

  @override
  String get options_globalModel_title => 'School-wide AI model';

  @override
  String get options_globalModel_subtitle =>
      'Which model every student\'s tutor asks. Teachers only. A device that picked its own model above keeps it; the rest follow within a few seconds.';

  @override
  String options_globalModel_saved(String model) {
    return 'The school now uses $model.';
  }

  @override
  String options_globalModel_saveFailed(String error) {
    return 'Could not change the school-wide model: $error';
  }

  @override
  String get options_model_override => 'Another model on this device';

  @override
  String options_model_saved(String model) {
    return 'This device now uses $model.';
  }

  @override
  String get options_modelField_label => 'Model id';

  @override
  String get options_modelField_hint => 'e.g. gpt-5-mini';

  @override
  String get options_modelField_helper =>
      'The exact id from platform.openai.com/docs/models, case-sensitive. Test it before saving.';

  @override
  String get options_modelField_invalid =>
      'Enter one model id, without spaces.';

  @override
  String get options_modelField_test_button => 'Test';

  @override
  String get options_modelField_save_button => 'Save';

  @override
  String options_modelField_testing(String model) {
    return 'Testing $model…';
  }

  @override
  String options_modelField_testPassed(String model, String seconds) {
    return '$model answered in $seconds s.';
  }

  @override
  String options_modelField_testFailed(String reason) {
    return 'Test failed: $reason';
  }

  @override
  String get options_progress_title => 'Progress';

  @override
  String get options_progress_subtitle =>
      'Clearing progress also clears the tutor\'s memory of what you know. It cannot be undone.';

  @override
  String get options_progress_resetAll_button => 'Reset all progress';

  @override
  String get options_progress_resetAll_dialog_title => 'Reset all progress?';

  @override
  String get options_progress_resetAll_dialog_message =>
      'This deletes all your progress, learning history, tutor beliefs, questions and answers, and resets the difficulty calibration to medium. This cannot be undone.';

  @override
  String get options_progress_resetAll_dialog_confirm => 'Reset everything';

  @override
  String get options_progress_resetAll_done => 'All progress has been reset.';

  @override
  String get options_progress_resetGoal_button => 'Reset one goal…';

  @override
  String get options_progress_resetGoal_dialog_title =>
      'Reset progress for a goal';

  @override
  String get options_progress_resetGoal_dialog_message =>
      'Pick a goal or subgoal. Resetting a goal resets all of its subgoals.';

  @override
  String get options_progress_resetGoal_dialog_empty =>
      'There are no goals yet.';

  @override
  String options_progress_resetGoal_dialog_loadError(String error) {
    return 'Could not load goals: $error';
  }

  @override
  String options_progress_resetGoal_confirm_title(String title) {
    return 'Reset \"$title\"?';
  }

  @override
  String get options_progress_resetGoal_confirm_message_subgoal =>
      'Your progress, learning history, tutor beliefs, questions and answers for this subgoal will be deleted. This cannot be undone.';

  @override
  String get options_progress_resetGoal_confirm_message_root =>
      'Your progress, learning history, tutor beliefs, questions and answers for every subgoal of this goal will be deleted. This cannot be undone.';

  @override
  String get options_progress_resetGoal_confirm_button => 'Reset';

  @override
  String options_progress_resetGoal_done(String title) {
    return 'Progress for \"$title\" has been reset.';
  }

  @override
  String options_progress_resetFailed(String error) {
    return 'Reset failed: $error';
  }

  @override
  String get options_dialog_cancel => 'Cancel';

  @override
  String get options_transfer_title => 'Export / import progress';

  @override
  String get options_transfer_subtitle =>
      'Save your learning history to a file, or load it into this account — useful when you switch to another account.';

  @override
  String get options_transfer_export_button => 'Export progress…';

  @override
  String get options_transfer_import_button => 'Import progress…';

  @override
  String options_transfer_exported(String path) {
    return 'Progress saved to $path';
  }

  @override
  String options_transfer_exportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get options_transfer_import_dialog_title => 'Replace your progress?';

  @override
  String options_transfer_import_dialog_message(String file) {
    return 'Importing \"$file\" deletes the progress, learning history and tutor beliefs this account has now and replaces them with the contents of the file. This cannot be undone.';
  }

  @override
  String get options_transfer_import_dialog_confirm => 'Import and replace';

  @override
  String options_transfer_imported(int goals, int samples, int beliefs) {
    return 'Imported $goals goals, $samples history entries and $beliefs skill estimates.';
  }

  @override
  String options_transfer_importFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get options_apiKey_title => 'OpenAI API key';

  @override
  String get options_apiKey_subtitle =>
      'Your own key, stored on this device. Removing it takes you back to the key screen.';

  @override
  String get options_apiKey_status_present => 'A key is stored on this device.';

  @override
  String get options_apiKey_status_missing => 'No key stored on this device.';

  @override
  String get options_apiKey_change_button => 'Change key';

  @override
  String get options_apiKey_remove_button => 'Remove key';

  @override
  String get options_apiKey_dialog_title => 'Change API key';

  @override
  String get options_apiKey_dialog_field => 'New API key';

  @override
  String get options_apiKey_dialog_save => 'Save';

  @override
  String get options_apiKey_saved => 'API key updated.';

  @override
  String get options_apiKey_remove_dialog_title => 'Remove API key?';

  @override
  String get options_apiKey_remove_dialog_message =>
      'The tutor cannot answer without a key. You will be asked for a new key right away.';

  @override
  String get options_apiKey_remove_dialog_confirm => 'Remove';

  @override
  String get options_apiKey_removed => 'API key removed.';

  @override
  String get options_bugReport_title => 'Bug reports';

  @override
  String get options_bugReport_subtitle =>
      'Save a report as a text file to send to your teacher, or post it on GitHub straight from the app — with the debug data of this session attached.';

  @override
  String get options_bugReport_subtitle_standalone =>
      'Save a report as a text file, or post it on GitHub straight from the app — with the debug data of this session attached.';

  @override
  String get options_bugReport_github_notConnected =>
      'Not connected to GitHub.';

  @override
  String options_bugReport_github_connectedAs(String login) {
    return 'Connected to GitHub as $login.';
  }

  @override
  String get options_bugReport_github_connect_button => 'Connect GitHub';

  @override
  String get options_bugReport_github_disconnect_button => 'Disconnect';

  @override
  String get options_bugReport_github_notConfigured =>
      'This build cannot sign in to GitHub: it was compiled without a GitHub OAuth client id. Reports can still be saved as a file.';

  @override
  String options_bugReport_github_device_explainer(String repo) {
    return 'Type this code on GitHub to let the app create issues on $repo. Nothing is stored until you approve it.';
  }

  @override
  String options_bugReport_github_device_instruction(String url) {
    return 'Enter the code at $url';
  }

  @override
  String get options_bugReport_github_device_waiting =>
      'Waiting for you to approve it on GitHub…';

  @override
  String get options_bugReport_github_device_openBrowser => 'Open GitHub';

  @override
  String get options_bugReport_github_device_copyCode => 'Copy code';

  @override
  String get options_bugReport_github_device_codeCopied =>
      'Code copied to the clipboard.';

  @override
  String get options_bugReport_github_device_cancel => 'Cancel';

  @override
  String options_bugReport_github_device_browserFailed(String url) {
    return 'Could not open a browser. Go to $url yourself.';
  }

  @override
  String get options_bugReport_github_device_expired =>
      'The code expired before it was approved. Try again.';

  @override
  String get options_bugReport_github_device_denied =>
      'The request was declined on GitHub, so nothing was connected.';

  @override
  String options_bugReport_github_connectFailed(String error) {
    return 'Could not connect: $error';
  }

  @override
  String get options_bugReport_report_button => 'Report a bug…';

  @override
  String get options_bugReport_dialog_title => 'Report a bug';

  @override
  String get options_bugReport_dialog_titleField => 'Title';

  @override
  String get options_bugReport_dialog_titleRequired => 'Please enter a title.';

  @override
  String get options_bugReport_dialog_descriptionField => 'What went wrong?';

  @override
  String get options_bugReport_dialog_turnField => 'Attach debug data';

  @override
  String options_bugReport_dialog_turnSession(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Whole session ($count exercises)',
      one: 'Whole session (1 exercise)',
    );
    return '$_temp0';
  }

  @override
  String get options_bugReport_dialog_turnNone => 'None';

  @override
  String options_bugReport_dialog_turnLabel(int id, String type) {
    return '#$id $type';
  }

  @override
  String get options_bugReport_dialog_submit => 'Post on GitHub';

  @override
  String get options_bugReport_dialog_saveFile => 'Save as file';

  @override
  String options_bugReport_posted(String url) {
    return 'Issue posted: $url';
  }

  @override
  String options_bugReport_postFailed(String error) {
    return 'Posting failed: $error';
  }

  @override
  String options_bugReport_saved(String path) {
    return 'Report saved as $path. Send this file to your teacher.';
  }

  @override
  String options_bugReport_saved_standalone(String path) {
    return 'Report saved as $path.';
  }

  @override
  String options_bugReport_saveFailed(String error) {
    return 'Saving failed: $error';
  }

  @override
  String get options_developer_title => 'Developer tools';

  @override
  String get options_developer_subtitle => 'Only visible in developer builds.';

  @override
  String get options_developer_levelUp_button => 'Show level-up overlay';

  @override
  String get options_developer_triggerQuestion_title => 'Trigger question';

  @override
  String get options_developer_difficulty_label => 'Difficulty:';

  @override
  String get options_developer_recentTurns_title => 'Recent turns';

  @override
  String get options_developer_recentTurns_copyAll => 'Copy all';

  @override
  String options_developer_recentTurns_copied(int count) {
    return 'Copied $count turns to clipboard.';
  }

  @override
  String get options_developer_recentTurns_empty => 'No turns recorded yet.';

  @override
  String options_developer_turnDetail_title(int id) {
    return 'Turn #$id';
  }

  @override
  String get options_developer_turnDetail_close => 'Close';

  @override
  String get options_answersKept_title => 'Your answers';

  @override
  String get options_answersKept_text =>
      'Your questions and answers are kept until the end of the school year, so your teacher can see where you get stuck.';

  @override
  String get options_about_title => 'About';

  @override
  String options_about_version(String version) {
    return 'Version $version';
  }

  @override
  String get options_about_whatsNew => 'What\'s new';

  @override
  String get options_about_whatsNew_loading => 'Loading…';

  @override
  String options_about_whatsNew_failed(String error) {
    return 'Could not load the release notes: $error';
  }

  @override
  String options_about_whatsNew_none(String version) {
    return 'No release notes for version $version.';
  }

  @override
  String get session_mode_explain => 'Explain';

  @override
  String get session_mode_practice => 'Practice';

  @override
  String get session_mode_playground => 'Playground';

  @override
  String topBar_greeting(String name) {
    return 'Hi $name,';
  }

  @override
  String get topBar_subline_default => 'let\'s get started';

  @override
  String topBar_subline_withTopic(String topic) {
    return 'let\'s get started with $topic';
  }

  @override
  String get topBar_streak_days => 'days';

  @override
  String topBar_xp_level(int level) {
    return 'Level $level';
  }

  @override
  String topBar_difficulty_exercise(String difficulty) {
    return 'This exercise: $difficulty';
  }

  @override
  String topBar_difficulty_notchDrop(String difficulty) {
    return 'This exercise: $difficulty, one level lower for this learning objective';
  }

  @override
  String topBar_difficulty_followUp(String difficulty) {
    return 'Follow-up question: $difficulty';
  }

  @override
  String topBar_difficulty_calibration(String difficulty) {
    return 'Your difficulty level: $difficulty';
  }

  @override
  String get auth_signIn_appBarTitle => 'Sign in';

  @override
  String get auth_signIn_prompt =>
      'Sign in with your school Microsoft account to continue.';

  @override
  String auth_signIn_errorPrefix(String error) {
    return 'Sign in failed: $error';
  }

  @override
  String get auth_signIn_button_idle => 'Sign in with school account';

  @override
  String get auth_signIn_button_busy => 'Signing in…';

  @override
  String get auth_localKey_appBarTitle => 'Provide Your API Key';

  @override
  String get auth_localKey_explainer =>
      'Your account is not yet approved to use the global key.\n\nYou can either wait until your account is approved, or provide your own OpenAI API key to continue immediately. Your key will be stored locally on this device and only used by this app.';

  @override
  String get auth_localKey_field_label => 'API Key';

  @override
  String get auth_localKey_field_helper =>
      'We\'ll store this key locally for this user on this device.';

  @override
  String get auth_localKey_tooltip_showKey => 'Show key';

  @override
  String get auth_localKey_tooltip_hideKey => 'Hide key';

  @override
  String get auth_localKey_tooltip_paste => 'Paste';

  @override
  String get auth_localKey_button_save => 'Save key';

  @override
  String get auth_localKey_validation_empty => 'Please enter an API key.';

  @override
  String get auth_localKey_saved => 'API key saved locally.';

  @override
  String auth_localKey_saveFailed(String error) {
    return 'Failed to save key: $error';
  }

  @override
  String get auth_localKey_footnote =>
      'Note: You can change or remove this key later in Settings.';

  @override
  String get crash_title => 'We hit a problem';

  @override
  String get crash_errorMessage =>
      'The app ran into an error. Go back and carry on. If it keeps happening, close the app and start it again.';

  @override
  String get crash_backButton => 'Back to the app';

  @override
  String get crash_resetButton => 'Reset app (fix permissions)';

  @override
  String get update_status_idle => 'No update check has run yet.';

  @override
  String get update_status_checking => 'Checking for updates…';

  @override
  String get update_status_upToDate => 'You have the newest version.';

  @override
  String update_status_available(String version) {
    return 'Version $version is available.';
  }

  @override
  String update_status_downloading(String version) {
    return 'Downloading version $version…';
  }

  @override
  String update_status_applying(String version) {
    return 'Starting the installer. The app closes itself and comes back as version $version.';
  }

  @override
  String update_status_failed(String reason) {
    return 'The update did not succeed: $reason';
  }

  @override
  String get update_notice_checkFailed =>
      'Checking for updates did not succeed — see Options → About.';

  @override
  String get update_notice_dismiss => 'Close';

  @override
  String get update_action_apply => 'Update';

  @override
  String update_action_applyVersion(String version) {
    return 'Update to $version';
  }

  @override
  String get update_action_later => 'Later';

  @override
  String get update_action_check => 'Check for updates';

  @override
  String get update_required_title => 'Update required';

  @override
  String update_required_message(String local, String minimum) {
    return 'This version of the app ($local) is older than the version the school requires ($minimum). Update to continue.';
  }

  @override
  String get session_explain_placeholder_noSubgoal =>
      'Pick a subgoal in the learning path to see the explanation.';

  @override
  String get session_explain_loading => 'Loading lesson…';

  @override
  String get session_explain_missingContent =>
      'No lesson content available for this subgoal yet.';

  @override
  String get session_explain_translationMissing =>
      'This lesson is not available in English yet, so it is shown in Dutch.';

  @override
  String get session_explain_defaultPillLabel => 'Concept';

  @override
  String get session_explain_prev_button => 'Previous';

  @override
  String get session_explain_next_button => 'Next';

  @override
  String session_explain_completeXp(int xp) {
    return '+$xp XP on completion';
  }

  @override
  String get session_explain_tryItYourself => 'Try it yourself';

  @override
  String get session_playground_pill => 'playground';

  @override
  String get session_playground_subtitle => 'No goal — just you and Python.';

  @override
  String get session_playground_open_button => 'Open';

  @override
  String get session_playground_open_tooltip => 'Open saved code';

  @override
  String get session_playground_save_button => 'Save';

  @override
  String get session_playground_save_tooltip => 'Save this code';

  @override
  String get session_playground_dialog_cancel => 'Cancel';

  @override
  String get session_playground_saveDialog_title => 'Save code';

  @override
  String get session_playground_saveDialog_nameLabel => 'File name';

  @override
  String get session_playground_saveDialog_invalidName =>
      'Use letters, digits, spaces, - or _ (max 60 characters).';

  @override
  String get session_playground_saveDialog_confirm => 'Save';

  @override
  String session_playground_overwriteDialog_title(String name) {
    return 'Overwrite \"$name\"?';
  }

  @override
  String get session_playground_overwriteDialog_message =>
      'A file with this name already exists.';

  @override
  String get session_playground_overwriteDialog_confirm => 'Overwrite';

  @override
  String get session_playground_openDialog_title => 'Open saved code';

  @override
  String get session_playground_openDialog_empty => 'No saved files yet.';

  @override
  String get session_playground_openDialog_delete_tooltip => 'Delete';

  @override
  String session_playground_openDialog_conflict(String names) {
    return 'Also changed on another computer. This computer\'s version was kept separately as: $names';
  }

  @override
  String session_playground_deleteDialog_title(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get session_playground_deleteDialog_message =>
      'This cannot be undone.';

  @override
  String get session_playground_deleteDialog_confirm => 'Delete';

  @override
  String get session_playground_discardDialog_title => 'Replace current code?';

  @override
  String get session_playground_discardDialog_message =>
      'Your unsaved changes will be lost.';

  @override
  String get session_playground_discardDialog_confirm => 'Replace';

  @override
  String session_playground_snack_saved(String name) {
    return 'Saved as \"$name\".';
  }

  @override
  String session_playground_snack_saveFailed(String error) {
    return 'Saving failed: $error';
  }

  @override
  String session_playground_snack_openFailed(String error) {
    return 'Opening failed: $error';
  }

  @override
  String session_playground_snack_tooLarge(int max) {
    return 'This code is too large to save (over $max KB).';
  }

  @override
  String session_playground_snack_tooManyFiles(int max) {
    return 'You already have $max saved files, which is the maximum. Delete one first.';
  }

  @override
  String get session_quiz_pill => 'Quiz question';

  @override
  String get session_questionId_tooltip =>
      'The ID of this question. Your teacher can use it to find the question.';

  @override
  String get session_questionId_tooltip_standalone =>
      'The ID of this question. Mention it when you report a mistake in the question.';

  @override
  String get questionId_copy_tooltip => 'Copy the ID';

  @override
  String get questionId_copied_tooltip => 'Copied';

  @override
  String get session_quiz_next_button => 'Next →';

  @override
  String get session_output_state_idle => 'No output';

  @override
  String get session_output_state_running => 'Running…';

  @override
  String get session_output_state_ok => 'Done';

  @override
  String session_output_state_error_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count errors',
      one: '1 error',
    );
    return '$_temp0';
  }

  @override
  String get session_output_header_label => 'Output';

  @override
  String get session_output_emptyState_runHint =>
      'Press Run to execute your code.';

  @override
  String get session_output_meta_turtleWindow =>
      'A turtle window is open. Close it, or press Stop, to finish the run.';

  @override
  String get session_output_meta_stopped => 'Stopped.';

  @override
  String get session_runControls_tooltip_resetOutput => 'Reset output';

  @override
  String get session_runControls_tooltip_askHint => 'Ask for a hint';

  @override
  String get session_runControls_tooltip_sendToTutor => 'Send to tutor';

  @override
  String get session_runControls_chatMessage_needHint => 'I need a hint.';

  @override
  String get session_runControls_chatMessage_hereIsCode => 'Here is my code.';

  @override
  String get session_runControls_button_run => 'Run';

  @override
  String get session_runControls_button_stop => 'Stop';

  @override
  String get reference_button_tooltip => 'Reference';

  @override
  String get reference_title => 'Reference';

  @override
  String get reference_close_tooltip => 'Close the reference';

  @override
  String get reference_search_hint => 'Search: a name or a word';

  @override
  String get reference_search_clear_tooltip => 'Clear the search';

  @override
  String reference_noResults(String query) {
    return 'Nothing found for \"$query\".';
  }

  @override
  String reference_lessonLink(String title) {
    return 'Lesson: $title';
  }

  @override
  String get reference_lesson_close_tooltip => 'Close the lesson';

  @override
  String get session_objectiveBanner_pill => 'Current goal';

  @override
  String get session_objectiveBanner_pillSelfChosen => 'Your choice';

  @override
  String session_objectiveBanner_summary(int mastered, int total) {
    return '$mastered of $total parts mastered';
  }

  @override
  String session_objectiveBanner_summaryToGo(
    int mastered,
    int total,
    int toGo,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      toGo,
      locale: localeName,
      other: '$toGo more right answers to go',
      one: '1 more right answer to go',
    );
    return '$mastered of $total parts mastered, $_temp0';
  }

  @override
  String session_lo_toGo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more right answers',
      one: '1 more right answer',
    );
    return '$_temp0';
  }

  @override
  String get session_lo_mastered => 'Mastered';

  @override
  String get session_lo_rose_notRight =>
      'Went up after an answer that was not right.';

  @override
  String get session_lo_rose_followUp =>
      'Went up after your answer to the follow-up question.';

  @override
  String get session_lo_rightStillCounts =>
      'Your right answer to the exercise itself still counts.';

  @override
  String get session_lo_rose_lowerLevel =>
      'Went up: your questions are easier now, and a right answer counts for less there.';

  @override
  String get session_lo_rose_otherQuestion =>
      'Went up after a mistake on this in a question about something else.';

  @override
  String get session_lo_current => 'Your current exercise is about this.';

  @override
  String get chat_tutorName => 'Tutor';

  @override
  String get chat_userName_you => 'You';

  @override
  String get chat_loading_thinking => 'Tutor is thinking…';

  @override
  String get chat_header_presence_online => 'online';

  @override
  String get chat_header_presence_helpsWith => ' · helping you with ';

  @override
  String get chat_header_restart_tooltip => 'Restart session';

  @override
  String get chat_header_collapse_tooltip => 'Hide chat';

  @override
  String get chat_panel_expand_tooltip => 'Show chat';

  @override
  String get pasteGuard_blockedNotice =>
      'Pasting from outside the app isn\'t possible here.';

  @override
  String get chat_composer_idle_hint => 'Type your question or answer…';

  @override
  String get chat_composer_idle_pageHint =>
      'Ask a question about this explanation…';

  @override
  String get chat_composer_idle_kbd_send => 'send';

  @override
  String get chat_composer_idle_kbd_newline => 'new line';

  @override
  String get chat_composer_idle_tip_prefix => 'tip: type ';

  @override
  String get chat_composer_idle_tip_suffix => ' for a hint';

  @override
  String get chat_composer_idle_hintMessage => 'I need a hint';

  @override
  String get chat_composer_thinking_label => 'Tutor is thinking…';

  @override
  String get chat_composer_continue_prompt => 'Ready for the next part?';

  @override
  String get chat_composer_continue_button => 'Continue';

  @override
  String get chat_composer_mcqDisabled_label => 'Tap an answer above';

  @override
  String get goals_header_title => 'Goals';

  @override
  String get goals_action_export => 'Export goals';

  @override
  String get goals_action_import => 'Import goals';

  @override
  String get goals_snack_noGoalsToExport => 'No goals to export';

  @override
  String goals_snack_exportedTo(String path) {
    return 'Exported to $path';
  }

  @override
  String goals_snack_exportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get goals_snack_fileEmpty => 'File contained no goals';

  @override
  String goals_snack_addAborted(int count, String sample) {
    return 'Add aborted: $count id(s) already exist (e.g. $sample). Use Replace, or remove the duplicates first.';
  }

  @override
  String goals_snack_imported(int count) {
    return 'Imported $count goal(s)';
  }

  @override
  String goals_snack_importedWithRemoved(int count, int removed) {
    return 'Imported $count goal(s) (removed $removed not in file)';
  }

  @override
  String goals_snack_importFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get goals_snack_couldNotRead => 'Could not read selected file';

  @override
  String get goals_snack_invalidFile => 'Invalid goals file';

  @override
  String get goals_import_dialog_title => 'Import goals';

  @override
  String goals_import_dialog_message(int rootCount, int total) {
    return 'The file contains $rootCount root goal(s) and $total total node(s).\n\n• Add: append using the ids from the file. Aborts if any id already exists.\n• Replace: update the matching set(s) by id (keeps existing lesson content links) and remove only goals under those sets that are not in the file. Other sets are left untouched.\n• Replace all: remove every goal not in the file, across all sets.';
  }

  @override
  String get goals_import_action_cancel => 'Cancel';

  @override
  String get goals_import_action_add => 'Add';

  @override
  String get goals_import_action_replace => 'Replace';

  @override
  String get goals_import_action_replaceAll => 'Replace all';

  @override
  String get goals_import_action_continue => 'Continue';

  @override
  String get goals_import_unmatched_title => 'No matching set';

  @override
  String goals_import_unmatched_message(String rootTitle) {
    return 'The set \"$rootTitle\" in the file does not match any existing set. Choose what to do with it.';
  }

  @override
  String get goals_import_unmatched_addAsNew => 'Add as a new set';

  @override
  String goals_import_unmatched_replaceOption(String rootTitle) {
    return 'Replace \"$rootTitle\"';
  }

  @override
  String get goals_import_preview_title => 'Confirm replace';

  @override
  String goals_import_preview_replaceLine(
    String rootTitle,
    int count,
    int removed,
  ) {
    return 'Replaces \"$rootTitle\" ($count goal(s) in file, $removed will be removed)';
  }

  @override
  String goals_import_preview_newSetLine(String rootTitle) {
    return 'Adds new set \"$rootTitle\"';
  }

  @override
  String get goals_import_previewAll_title => 'Replace all sets';

  @override
  String goals_import_previewAll_message(int removed) {
    return 'This removes every goal not in the file, across all sets: $removed goal(s) will be removed.';
  }

  @override
  String get goals_import_filePicker_title => 'Select goals JSON to import';

  @override
  String get goals_editor_title => 'Edit goal';

  @override
  String get goals_editor_tooltip_delete => 'Delete';

  @override
  String get goals_editor_tooltip_close => 'Close';

  @override
  String get goals_editor_field_title => 'Title';

  @override
  String get goals_editor_untitled => 'Untitled';

  @override
  String get goals_editor_field_description =>
      'Describe this goal for students.';

  @override
  String get goals_editor_switch_optional => 'Optional';

  @override
  String get goals_editor_switch_concept => 'Concept goal';

  @override
  String get goals_editor_switch_concept_subtitle =>
      'Mastering this subgoal triggers the level-up overlay.';

  @override
  String get goals_editor_teachingTips_label => 'Teaching tips';

  @override
  String get goals_editor_teachingTips_hint =>
      'Type a teaching tip and hit Enter';

  @override
  String get goals_editor_teachingTips_empty => 'No teaching tips yet.';

  @override
  String get goals_editor_teachingTips_add => 'Add';

  @override
  String get goals_editor_teachingTips_edit => 'Edit tip';

  @override
  String get goals_editor_teachingTips_delete => 'Delete tip';

  @override
  String get goals_editor_teachingTips_save => 'Save';

  @override
  String get goals_editor_teachingTips_cancel => 'Cancel';

  @override
  String get goals_editor_lesinhoud_label => 'Lesson content';

  @override
  String get goals_editor_lesinhoud_linked => 'Lesson content linked';

  @override
  String get goals_editor_lesinhoud_none => '(no lesson content)';

  @override
  String get goals_editor_lesinhoud_edit => 'Edit';

  @override
  String get goals_editor_lesinhoud_create => 'Create';

  @override
  String goals_editor_translation_none(String language) {
    return 'This goal has no $language translation yet. Students who use the app in $language see the Dutch title and description.';
  }

  @override
  String goals_editor_translation_stale(String language) {
    return 'Outdated: the Dutch title or description changed after this $language translation was made. Update it and save it again.';
  }

  @override
  String get goals_editor_translation_save => 'Save translation';

  @override
  String goals_editor_translation_saved(String language) {
    return '$language translation saved';
  }

  @override
  String goals_editor_language_discard_message(String language, String target) {
    return 'The $language title and description have changes that are not saved. Switching to $target discards them.';
  }

  @override
  String get goals_editor_switch_allowChains => 'Follow-up chains';

  @override
  String get goals_editor_switch_allowChains_subtitle =>
      'In this subgoal the tutor may ask a follow-up question on a follow-up question.';

  @override
  String get goals_editor_objectives_label => 'Learning objectives';

  @override
  String get goals_editor_objectives_empty =>
      'This subgoal has no learning objectives.';

  @override
  String get goals_editor_objectives_note =>
      'The id is fixed: student progress is stored under it. Add, remove or reorder learning objectives in the goal\'s JSON file.';

  @override
  String get goals_editor_objectives_save => 'Save learning objectives';

  @override
  String get goals_editor_objectives_saved =>
      'Learning objectives saved. Change the goal\'s JSON file too: a replace import overwrites what you changed here.';

  @override
  String goals_editor_objectives_translation_saved(String language) {
    return '$language learning objectives saved';
  }

  @override
  String get goals_editor_objective_statement => 'Text';

  @override
  String get goals_editor_objective_statement_empty =>
      'A learning objective needs a text.';

  @override
  String get goals_editor_objective_kind => 'Kind';

  @override
  String get goals_editor_objective_kind_recall => 'Recall';

  @override
  String get goals_editor_objective_kind_apply => 'Apply';

  @override
  String get goals_editor_objective_kind_predict => 'Predict';

  @override
  String get goals_editor_objective_kind_reason => 'Reason';

  @override
  String get goals_editor_objective_weight => 'Weight';

  @override
  String get goals_editor_objective_weight_invalid =>
      'The weight is a number above 0.';

  @override
  String goals_editor_objective_translation_none(String language) {
    return 'No $language translation yet.';
  }

  @override
  String goals_editor_objective_translation_stale(String statement) {
    return 'Outdated. The Dutch text is now: $statement';
  }

  @override
  String get goals_editor_objective_translation_confirm => 'Still correct';

  @override
  String goals_editor_language_discard_message_objectives(
    String language,
    String target,
  ) {
    return 'The $language texts, learning objectives included, have changes that are not saved. Switching to $target discards them.';
  }

  @override
  String get goals_editor_delete_dialog_title => 'Delete goal';

  @override
  String goals_editor_delete_dialog_message_single(String title) {
    return 'Delete \"$title\"?';
  }

  @override
  String goals_editor_delete_dialog_message_withDescendants(
    String title,
    int count,
  ) {
    return 'Delete \"$title\" and its $count descendant(s)?';
  }

  @override
  String get goals_editor_delete_action_cancel => 'Cancel';

  @override
  String get goals_editor_delete_action_confirm => 'Delete';

  @override
  String goals_editor_deleted_single(String title) {
    return 'Deleted \"$title\".';
  }

  @override
  String goals_editor_deleted_withDescendants(String title, int count) {
    return 'Deleted \"$title\" (+$count).';
  }

  @override
  String goals_pane_error(String error) {
    return 'Error: $error';
  }

  @override
  String get goals_pane_noData => 'No data';

  @override
  String goals_pane_reordered(String title) {
    return 'Reordered \"$title\".';
  }

  @override
  String get goals_childPane_empty_pickRoot =>
      'Select a root goal to see its children.';

  @override
  String get goals_childPane_addHint => 'Add child goal… (Enter)';

  @override
  String get goals_childPane_empty_addOne => 'No children yet. Add one above.';

  @override
  String get goals_rootPane_addHint => 'Add root goal… (Enter)';

  @override
  String get goals_rootPane_empty_addOne => 'No goals yet. Add one above.';

  @override
  String get goals_parentField_label => 'Parent';

  @override
  String get goals_parentField_noParent => '(no parent)';

  @override
  String goals_parentField_loadFailed(String error) {
    return 'Failed to load parents: $error';
  }

  @override
  String goals_editorPanel_loadError(String error) {
    return 'Error loading documents: $error';
  }

  @override
  String get goals_editorPanel_noGoalSelected => 'No goal selected.';

  @override
  String get lesson_toolbar_title => 'Lesson content';

  @override
  String get lesson_toolbar_upload => 'Upload .html';

  @override
  String get lesson_toolbar_save => 'Save';

  @override
  String get lesson_toolbar_save_dirty => 'Save *';

  @override
  String get lesson_snack_saved => 'Saved';

  @override
  String get lesson_snack_couldNotRead => 'Could not read file.';

  @override
  String lesson_loadError(String error) {
    return 'Load failed: $error';
  }

  @override
  String get lesson_unlink_dialog_title => 'Unlink lesson content?';

  @override
  String get lesson_unlink_dialog_message =>
      'The content document stays in place, but this subgoal will no longer point to it.';

  @override
  String get lesson_unlink_dialog_cancel => 'Cancel';

  @override
  String get lesson_unlink_dialog_confirm => 'Unlink';

  @override
  String get lesson_editor_empty_pickSubgoal =>
      'Pick a subgoal to edit its lesson content.';

  @override
  String get lesson_editor_field_title => 'Title';

  @override
  String get lesson_editor_button_unlink => 'Unlink';

  @override
  String get lesson_preview_empty =>
      'The preview appears here as soon as you add HTML.';

  @override
  String get lesson_subgoal_noContent => '(no lesson content)';

  @override
  String get lesson_orphans_header => 'Orphaned lesson content';

  @override
  String get lesson_orphans_hint =>
      'Not linked to any subgoal. Click to reassign.';

  @override
  String get lesson_reassign_dialog_title => 'Reassign lesson content';

  @override
  String lesson_reassign_dialog_message(String title) {
    return 'Pick the subgoal that \"$title\" belongs to.';
  }

  @override
  String get lesson_reassign_dialog_cancel => 'Cancel';

  @override
  String get lesson_reassign_dialog_noSubgoals =>
      'There are no subgoals to assign to.';

  @override
  String get lesson_reassign_overwrite_title =>
      'Replace existing lesson content?';

  @override
  String lesson_reassign_overwrite_message(String target, String title) {
    return '\"$target\" already has lesson content. It will be replaced by \"$title\".';
  }

  @override
  String get lesson_reassign_overwrite_cancel => 'Cancel';

  @override
  String get lesson_reassign_overwrite_confirm => 'Replace';

  @override
  String lesson_snack_reassigned(String target) {
    return 'Lesson content linked to \"$target\".';
  }

  @override
  String get lesson_run_output_label => 'Output';

  @override
  String get lesson_run_button => 'Run';

  @override
  String get lesson_run_running => 'Running…';

  @override
  String get lesson_run_unavailable =>
      'The example can only run inside the app.';

  @override
  String lesson_translation_none(String language) {
    return 'This lesson has no $language translation yet. Students who use the app in $language see the Dutch lesson.';
  }

  @override
  String lesson_translation_stale(String language) {
    return 'Outdated: the Dutch lesson changed after this $language translation was made. Update it and save it again.';
  }

  @override
  String get lesson_translation_needsSource =>
      'This subgoal has no Dutch lesson yet. Write and save the Dutch lesson first: translations are made from it.';

  @override
  String get lesson_translation_containerMissing =>
      'Translations cannot be saved yet: the Cosmos container `translations` does not exist. Create it with partition key `/language` (README, step 3).';

  @override
  String lesson_translation_writeFailed(String error) {
    return 'Could not write the translation: $error';
  }

  @override
  String get lesson_editor_button_deleteTranslation => 'Delete translation';

  @override
  String lesson_deleteTranslation_dialog_title(String language) {
    return 'Delete the $language translation?';
  }

  @override
  String lesson_deleteTranslation_dialog_message(String language) {
    return 'Only the $language translation is removed; the Dutch lesson stays as it is. Students who use the app in $language see the Dutch lesson until there is a new translation.';
  }

  @override
  String get lesson_deleteTranslation_dialog_cancel => 'Cancel';

  @override
  String get lesson_deleteTranslation_dialog_confirm => 'Delete';

  @override
  String lesson_snack_translationDeleted(String language) {
    return '$language translation deleted';
  }

  @override
  String get lesson_language_discard_title => 'Discard unsaved changes?';

  @override
  String lesson_language_discard_message(String language, String target) {
    return 'The $language lesson has changes that are not saved. Switching to $target discards them.';
  }

  @override
  String get lesson_language_discard_cancel => 'Keep editing';

  @override
  String get lesson_language_discard_confirm => 'Discard and switch';

  @override
  String get lesson_upload_langMismatch_title =>
      'This file is in another language';

  @override
  String lesson_upload_langMismatch_message(
    String fileLanguage,
    String code,
    String language,
  ) {
    return 'The file is marked as $fileLanguage (lang=\"$code\"), but you are editing the $language lesson. Put it in this lesson anyway?';
  }

  @override
  String get lesson_upload_langMismatch_cancel => 'Cancel';

  @override
  String get lesson_upload_langMismatch_confirm => 'Upload anyway';

  @override
  String translation_language_source(String language) {
    return '$language (source)';
  }

  @override
  String translation_status_current(String language) {
    return '$language translation: up to date';
  }

  @override
  String translation_status_stale(String language) {
    return '$language translation: outdated, the Dutch text changed after it was translated';
  }

  @override
  String get instructions_toolbar_title => 'Instructions';

  @override
  String get instructions_toolbar_tooltip_new => 'New document';

  @override
  String get instructions_toolbar_tooltip_delete => 'Delete document';

  @override
  String get instructions_toolbar_tooltip_export => 'Export all to Markdown';

  @override
  String get instructions_toolbar_tooltip_import => 'Import from Markdown';

  @override
  String get instructions_toolbar_save => 'Save';

  @override
  String get instructions_toolbar_save_dirty => 'Save *';

  @override
  String get instructions_dialog_common_cancel => 'Cancel';

  @override
  String get instructions_dialog_common_ok => 'OK';

  @override
  String get instructions_dialog_common_delete => 'Delete';

  @override
  String get instructions_dialog_common_add => 'Add';

  @override
  String get instructions_dialog_common_replace => 'Replace';

  @override
  String get instructions_dialog_newDoc_title => 'New document';

  @override
  String get instructions_dialog_newDoc_label =>
      'Document id (e.g. system_prompt)';

  @override
  String get instructions_dialog_renameDoc_title => 'Rename document';

  @override
  String get instructions_dialog_renameDoc_label => 'New document id';

  @override
  String get instructions_dialog_renameSection_title => 'Rename section';

  @override
  String get instructions_dialog_renameSection_label => 'New section key';

  @override
  String get instructions_dialog_addSection_title => 'Add section';

  @override
  String get instructions_dialog_addSection_label =>
      'Section key (e.g. current_context)';

  @override
  String instructions_confirm_deleteDoc_title(String id) {
    return 'Delete \"$id\"?';
  }

  @override
  String get instructions_confirm_deleteDoc_body =>
      'This will permanently delete the document.';

  @override
  String instructions_confirm_deleteSection_title(String key) {
    return 'Delete \"$key\"?';
  }

  @override
  String get instructions_confirm_deleteSection_body =>
      'This removes the section from the document.';

  @override
  String get instructions_import_dialog_title => 'Import instructions';

  @override
  String instructions_import_dialog_message(int docCount) {
    return 'The file contains $docCount document(s).\n\n• Add: only insert sections that don\'t already exist; keep current values.\n• Replace: overwrite each imported document\'s sections with the file\'s contents. Documents not in the file are left alone.';
  }

  @override
  String get instructions_filePicker_title => 'Select Markdown file to import';

  @override
  String get instructions_snack_documentDeleted => 'Document deleted';

  @override
  String get instructions_snack_saved => 'Saved';

  @override
  String instructions_snack_sectionExists(String key) {
    return 'Section \"$key\" already exists';
  }

  @override
  String instructions_snack_sectionExistsRename(String key) {
    return 'A section named \"$key\" already exists';
  }

  @override
  String instructions_snack_renamed(String target) {
    return 'Renamed to \"$target\"';
  }

  @override
  String get instructions_snack_noDocsToExport => 'No documents to export';

  @override
  String instructions_snack_exportedTo(String path) {
    return 'Exported to $path';
  }

  @override
  String instructions_snack_exportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get instructions_snack_noDocsInFile => 'No documents found in file';

  @override
  String instructions_snack_importFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get instructions_snack_couldNotRead => 'Could not read selected file';

  @override
  String get instructions_snack_replace_nothing =>
      'Nothing changed (file matched existing content)';

  @override
  String get instructions_snack_add_nothing =>
      'Nothing imported (all sections already exist)';

  @override
  String instructions_snack_imported_prefix(int count) {
    return 'Imported $count section(s)';
  }

  @override
  String instructions_snack_stats_newDocs(int count) {
    return '$count new doc(s)';
  }

  @override
  String instructions_snack_stats_updated(int count) {
    return '$count updated';
  }

  @override
  String instructions_snack_stats_replaced(int count) {
    return '$count replaced';
  }

  @override
  String instructions_snack_stats_addedSections(int count) {
    return '$count added section(s)';
  }

  @override
  String instructions_snack_stats_replacedSections(int count) {
    return '$count replaced section(s)';
  }

  @override
  String instructions_body_loadError(String error) {
    return 'Error loading documents: $error';
  }

  @override
  String get instructions_sectionsList_add => 'Add section';

  @override
  String get instructions_sectionsList_delete => 'Delete';

  @override
  String get instructions_docList_header => 'Documents';

  @override
  String get instructions_docHeader_noDoc => 'No document selected';

  @override
  String get instructions_docHeader_renameTooltip => 'Rename document';

  @override
  String get instructions_sectionHeader_noSection => 'No section selected';

  @override
  String get instructions_sectionHeader_renameTooltip => 'Rename section';

  @override
  String get accounts_page_title => 'Students';

  @override
  String get accounts_page_subtitle =>
      'Manage accounts and follow your students\' progress.';

  @override
  String accounts_loadError(String error) {
    return 'Error loading accounts:\n$error';
  }

  @override
  String get accounts_search_hint => 'Search by name or email…';

  @override
  String accounts_pageSize_label(int n) {
    return '$n / page';
  }

  @override
  String get accounts_classFilter_all => 'All classes';

  @override
  String get accounts_classFilter_none => 'No class';

  @override
  String get accounts_trajectFilter_all => 'All tracks';

  @override
  String get accounts_column_email => 'EMAIL';

  @override
  String get accounts_column_name => 'NAME';

  @override
  String get accounts_column_class => 'CLASS';

  @override
  String get accounts_column_traject => 'TRACK';

  @override
  String get accounts_column_streak => 'STREAK';

  @override
  String get accounts_column_currentGoal => 'CURRENT GOAL';

  @override
  String get accounts_column_progress => 'PROGRESS';

  @override
  String get accounts_column_status => 'STATUS';

  @override
  String get accounts_column_key => 'KEY';

  @override
  String get accounts_column_actions => 'ACTIONS';

  @override
  String accounts_email_lastActive(String ts) {
    return 'last active: $ts';
  }

  @override
  String get accounts_tooltip_deleteAccount => 'Delete account';

  @override
  String get accounts_tooltip_firstPage => 'First page';

  @override
  String get accounts_tooltip_previousPage => 'Previous page';

  @override
  String get accounts_tooltip_nextPage => 'Next page';

  @override
  String get accounts_tooltip_lastPage => 'Last page';

  @override
  String accounts_pagination_showing(int start, int end, int total) {
    return 'Showing $start–$end of $total';
  }

  @override
  String accounts_pagination_pageOf(int page, int total) {
    return 'Page $page / $total';
  }

  @override
  String get accounts_delete_dialog_title => 'Delete account';

  @override
  String accounts_delete_dialog_message(String email) {
    return 'This will delete the account profile for:\n\n$email\n\nThis does NOT remove the user from the school account directory. Continue?';
  }

  @override
  String get accounts_delete_dialog_cancel => 'Cancel';

  @override
  String get accounts_delete_dialog_confirm => 'Delete';

  @override
  String accounts_delete_success(String email) {
    return 'Deleted account: $email';
  }

  @override
  String accounts_delete_failed(String error) {
    return 'Delete failed: $error';
  }

  @override
  String get accounts_class_dialog_title => 'Assign class';

  @override
  String get accounts_class_choice_hint => 'Choose a class';

  @override
  String get accounts_class_choice_none => 'No class';

  @override
  String get accounts_class_choice_noClasses =>
      'There are no classes yet. Add them on the Classes page.';

  @override
  String get accounts_class_choice_unlisted => 'Not in the class list.';

  @override
  String get accounts_class_unlisted_tooltip =>
      'This class is not in the class list. Add it on the Classes page, or choose a class from the list.';

  @override
  String get accounts_class_dialog_cancel => 'Cancel';

  @override
  String get accounts_class_dialog_save => 'Save';

  @override
  String accounts_class_saveFailed(String error) {
    return 'Could not save class: $error';
  }

  @override
  String accounts_bulk_selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get accounts_bulk_assignClass => 'Assign class';

  @override
  String get accounts_bulk_clearSelection => 'Clear selection';

  @override
  String accounts_bulk_assignSuccess(int count) {
    return 'Class updated for $count students';
  }

  @override
  String get accounts_status_tooltip_active => 'Made progress recently.';

  @override
  String get accounts_status_tooltip_idle => 'No progress in the last 7 days.';

  @override
  String get accounts_badge_unackTooltip => 'Unacknowledged signal events';

  @override
  String get accounts_usage_title => 'Token usage per class';

  @override
  String accounts_usage_summary(String tokens) {
    return '$tokens tokens in the last 30 days';
  }

  @override
  String get accounts_usage_subtitle =>
      'What the tutor\'s calls to the AI model used for your students\' graded exercises. Input leaves out the tokens that came from the cache.';

  @override
  String get accounts_usage_last7 => 'Last 7 days';

  @override
  String get accounts_usage_last30 => 'Last 30 days';

  @override
  String get accounts_usage_class => 'CLASS';

  @override
  String get accounts_usage_input => 'INPUT';

  @override
  String get accounts_usage_cached => 'CACHED';

  @override
  String get accounts_usage_output => 'OUTPUT';

  @override
  String get accounts_usage_empty =>
      'No token usage recorded in the last 30 days.';

  @override
  String accounts_usage_loadError(String error) {
    return 'Could not load token usage: $error';
  }

  @override
  String get drawer_close_tooltip => 'Close';

  @override
  String get drawer_section_goals => 'Goals';

  @override
  String drawer_statusSummary_active_with_goal(String title) {
    return 'Recently active on \"$title\".';
  }

  @override
  String get drawer_statusSummary_active_noGoal => 'Recently active.';

  @override
  String get drawer_statusSummary_idle => 'No recent activity.';

  @override
  String get drawer_signals_title => 'Signal events';

  @override
  String get drawer_signals_button_busy => 'Working…';

  @override
  String drawer_signals_button_acknowledge(int count) {
    return 'Acknowledge ($count)';
  }

  @override
  String get drawer_signals_empty => 'No events';

  @override
  String drawer_signals_ackFailed(String error) {
    return 'Acknowledge failed: $error';
  }

  @override
  String get drawer_signals_kind_stuckLoAdvance => 'Stuck LO at transition';

  @override
  String get drawer_signals_kind_singleLoDeadlock => 'Single-LO impasse';

  @override
  String get drawer_signals_kind_repeatedDemotions => 'Repeated demotion';

  @override
  String get drawer_signals_kind_sustainedLlmFailure => 'Sustained LLM failure';

  @override
  String get drawer_signals_kind_cascadeHalt => 'Cascade halt (audit)';

  @override
  String get drawer_signals_kind_emptyObjectivesBlock =>
      'Subgoal without LOs (audit)';

  @override
  String get drawer_signals_kind_subgoalDeletedRedirect =>
      'Subgoal deleted (audit)';

  @override
  String get drawer_signals_kind_targetSignalLost =>
      'Grade on the asked LO lost';

  @override
  String drawer_signals_targetSignalLost_run_detail(int count, String lo) {
    return '$count questions in a row without a grade on the LO they asked about, the last on $lo';
  }

  @override
  String get drawer_signals_kind_noProgress => 'Stuck without progress';

  @override
  String drawer_signals_noProgress_detail(
    String subgoal,
    String since,
    int minutes,
    int notRight,
    int answers,
  ) {
    return '$subgoal since $since ($minutes min): $notRight of the last $answers answers not right';
  }

  @override
  String drawer_signals_noProgress_mostAsked(String lo, String mean) {
    return 'most asked: $lo (μ $mean)';
  }

  @override
  String get drawer_signals_kind_provenanceGap =>
      'Class work contradicts home work';

  @override
  String drawer_signals_provenanceGap_detail(
    String lo,
    int homePositive,
    int homeSignals,
    int supervisedPositive,
    int supervisedSignals,
    int days,
  ) {
    return '$lo: at home $homePositive of $homeSignals positive, in class afterwards $supervisedPositive of $supervisedSignals (last $days days)';
  }

  @override
  String get drawer_signals_kind_questionFlawed => 'Question with a mistake';

  @override
  String drawer_signals_questionFlawed_detail(String id) {
    return 'question $id: what was not right did not count';
  }

  @override
  String drawer_signals_questionFlawed_followUp_detail(String id) {
    return 'seen in a follow-up on question $id: that question counted, check it';
  }

  @override
  String get drawer_statusReports_title => 'Status reports';

  @override
  String get drawer_statusReports_loadError => 'Could not load status reports.';

  @override
  String get drawer_statusReports_empty => 'No status reports yet.';

  @override
  String get drawer_history_title => 'Progress over time';

  @override
  String get drawer_history_loadError => 'Could not load history.';

  @override
  String get drawer_history_empty => 'No history yet.';

  @override
  String get drawer_history_card_empty => 'No history yet';

  @override
  String get drawer_history_legend_average => 'average';

  @override
  String get progress_loadError => 'Could not load goals.';

  @override
  String get progress_empty => 'No goals available yet.';

  @override
  String get leerpad_header_title => 'Learning path';

  @override
  String get leerpad_header_subtitle_default => 'Python — beginner\'s journey';

  @override
  String get leerpad_card_completed => 'completed';

  @override
  String get leerpad_card_button_continue => 'Continue';

  @override
  String get leerpad_child_button_finish => 'Finish';

  @override
  String get leerpad_child_button_review => 'Review';

  @override
  String get leerpad_child_button_practise => 'Practise';

  @override
  String get leerpad_child_button_tooltip =>
      'Exercises on this subgoal. Continue takes you back to your current goal.';

  @override
  String get leerpad_child_practising => 'practising now';

  @override
  String get leerpad_child_button_start => 'Start here';

  @override
  String get leerpad_child_button_start_tooltip =>
      'Practise this subgoal now. Once it is done, you go on with the next one.';

  @override
  String get leerpad_card_button_showSubgoals => 'Show subgoals';

  @override
  String get leerpad_card_button_hideSubgoals => 'Hide subgoals';

  @override
  String get leerpad_choice_failed =>
      'Your choice was not saved. Check your internet connection and try again.';

  @override
  String leerpad_child_demonstrated(int demonstrated, int total) {
    return '$demonstrated of $total demonstrated';
  }

  @override
  String get leerpad_objective_demonstrated => 'demonstrated';

  @override
  String get leerpad_objective_notYetDemonstrated => 'not yet demonstrated';

  @override
  String get leerpad_objective_optional => 'optional';

  @override
  String get goalTile_button_faster => 'Go faster';

  @override
  String get goalTile_button_workOn => 'Work on this';

  @override
  String get common_undo => 'Undo';

  @override
  String get crash_permissionDenied => 'Permission denied while reading data.';

  @override
  String get auth_browser_signedIn_title => 'Signed in';

  @override
  String get auth_browser_signedIn_body =>
      'You can close this tab and return to the app.';

  @override
  String get auth_browser_failed_title => 'Sign-in failed';

  @override
  String get auth_browser_failed_noCode => 'No authorization code returned.';

  @override
  String get auth_browser_failed_stateMismatch =>
      'State mismatch — possible CSRF, please try again.';

  @override
  String levelUp_caption(int xp) {
    return '+$xp XP · CONCEPT UNLOCKED';
  }

  @override
  String levelUp_caption_oefening(int xp) {
    return '+$xp XP · EXERCISE DONE';
  }

  @override
  String levelUp_level(int level) {
    return 'Level $level';
  }

  @override
  String get levelUp_subtitle_generic => 'You\'ve mastered the next concept.';

  @override
  String levelUp_subtitle_concept(String concept) {
    return 'You\'ve mastered $concept.';
  }

  @override
  String levelUp_subtitle_oefeningen(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You\'ve done $count exercises so far.',
      one: 'You\'ve done 1 exercise so far.',
    );
    return '$_temp0';
  }

  @override
  String get levelUp_button_continue => 'Keep learning';

  @override
  String get splash_title => 'Goal reached!';

  @override
  String get splash_phrase_01 =>
      'LEGENDARY! Your code will be sung about for centuries!';

  @override
  String get splash_phrase_02 => 'Wow! Even your keyboard is applauding you!';

  @override
  String get splash_phrase_03 => 'Watch out, the AI is getting jealous of you!';

  @override
  String get splash_phrase_04 =>
      'You just moved the god of computer science to tears.';

  @override
  String get splash_phrase_05 => 'BAM! One more victory for the Hall of Fame!';

  @override
  String get splash_phrase_06 =>
      'Your keys are smoking — that\'s how fast you program!';

  @override
  String get splash_phrase_07 =>
      'Brilliant! Even Stack Overflow is speechless.';

  @override
  String get splash_phrase_08 => 'The bug police lost today!';

  @override
  String get splash_phrase_09 =>
      'What a masterpiece! Rembrandt, but in Python.';

  @override
  String get splash_phrase_10 =>
      'You just improved the internet. You\'re welcome!';

  @override
  String get splash_phrase_11 =>
      'The government is calling: they want to buy your algorithm.';

  @override
  String get splash_phrase_12 =>
      'Applause! The bits and bytes are giving you a standing ovation!';

  @override
  String get splash_phrase_13 =>
      'The compiler is smiling. That rarely happens.';

  @override
  String get splash_phrase_14 =>
      'Your code is so clean you can see right through it.';

  @override
  String get splash_phrase_15 =>
      'The matrix has noticed you… and nods approvingly.';

  @override
  String get splash_phrase_16 => 'The mouse whispers: \'I am not worthy\'.';

  @override
  String get splash_phrase_17 => 'Even your laptop wants your autograph now.';

  @override
  String get splash_phrase_18 => 'A new record! The pixels are cheering!';

  @override
  String get splash_phrase_19 =>
      'You have exceeded the limits of human understanding.';

  @override
  String get splash_phrase_20 => 'Mathematicians are weeping with emotion.';

  @override
  String get splash_phrase_21 =>
      'Python itself whispers: \'thank you, master\'.';

  @override
  String get splash_phrase_22 => 'This is no longer success. This is folklore.';

  @override
  String get splash_phrase_23 =>
      'NASA is calling: \'can you come debug for us?\'';

  @override
  String get splash_phrase_24 =>
      'The AI tutor has decided that you will tutor it from now on.';

  @override
  String get splash_phrase_25 =>
      'Stop! You\'re too good. Give the others a chance.';

  @override
  String get chat_role_explanation => 'explanation';

  @override
  String get chat_role_example => 'example';

  @override
  String get chat_role_question => 'think about it';

  @override
  String get chat_role_correct => 'correct';

  @override
  String get session_writeCode_template => '# Write your code here';

  @override
  String get session_questionFiles_label => 'Files';

  @override
  String session_questionFiles_tooltip_show(String name) {
    return 'Show $name';
  }

  @override
  String session_questionFiles_tooltip_hide(String name) {
    return 'Hide $name';
  }

  @override
  String get difficulty_easy => 'easy';

  @override
  String get difficulty_medium => 'medium';

  @override
  String get difficulty_hard => 'hard';

  @override
  String chat_notice_tutorFailed(String detail) {
    return 'Something went wrong with the tutor: $detail';
  }

  @override
  String chat_notice_sessionStartFailed(String detail) {
    return 'The session could not start: $detail';
  }

  @override
  String get chat_notice_databaseUnavailable =>
      'The connection to the database dropped for a moment. Try again shortly.';

  @override
  String get chat_notice_tutorTimeout => 'The tutor did not respond in time.';

  @override
  String get chat_notice_tutorUnreachable => 'No connection to the tutor.';

  @override
  String get chat_notice_replyTruncated => 'The tutor\'s reply was cut off.';

  @override
  String get chat_notice_replyGarbled =>
      'The tutor\'s reply came back garbled.';

  @override
  String get chat_notice_ownKeyMissing =>
      'No OpenAI API key is stored on this device. Add yours under Options → OpenAI API key.';

  @override
  String get chat_notice_ownKeyRejected =>
      'OpenAI rejected your API key. Check it under Options → OpenAI API key.';

  @override
  String get chat_notice_schoolKeyInvalid =>
      'The school\'s OpenAI API key is not working. Let your teacher know.';

  @override
  String get chat_notice_schoolKeyMissing =>
      'Your school has not set an OpenAI API key yet. Let your teacher know.';

  @override
  String get chat_notice_noPreviousRequest => 'No previous request to retry.';

  @override
  String get chat_notice_emptyResponse => 'Empty response from the tutor.';

  @override
  String chat_notice_unparseableResponse(String raw) {
    return 'Could not process the response: $raw';
  }

  @override
  String chat_notice_unknownResponseType(String type) {
    return 'Unknown response type: $type';
  }

  @override
  String get chat_notice_unknownResponse => 'Received an unknown response.';

  @override
  String get chat_notice_exerciseWithoutBlank =>
      'That exercise had nothing left to fill in. Fetching a new one.';

  @override
  String get chat_notice_optionsLookAlike =>
      'Two answers in that question looked the same. Fetching a new one.';

  @override
  String get chat_notice_subgoalDeletedRedirect =>
      'Your previous topic was removed by your teacher. Continuing with the next one.';

  @override
  String get chat_notice_subgoalDeletedRedirect_standalone =>
      'Your previous topic no longer exists. Continuing with the next one.';

  @override
  String get chat_notice_noGoalsLeft =>
      'There are no goals left to work on. Congratulations!';

  @override
  String get chat_notice_chooseNextSubgoal =>
      'Nothing is left to do after the subgoal you chose. Pick where you want to go on in the learning path.';

  @override
  String get chat_notice_emptyObjectives =>
      'This subgoal isn\'t quite finished yet — ask your teacher to complete it, or pick another subgoal.';

  @override
  String get chat_notice_emptyObjectives_standalone =>
      'This subgoal isn\'t quite finished yet. Pick another subgoal.';

  @override
  String get chat_notice_preparingExercise => 'Preparing your next exercise...';

  @override
  String get chat_notice_feedbackDegraded =>
      'Something is wrong with the feedback. Try again in a few minutes.';

  @override
  String chat_notice_newGoalSelected(String title) {
    return 'New goal selected: $title';
  }

  @override
  String chat_notice_warmUpReview(String title) {
    return 'Quick warm-up first: one review question on $title.';
  }

  @override
  String chat_notice_recheck(String title) {
    return 'In between: one check question on $title, so you can show you\'ve got it now.';
  }

  @override
  String chat_notice_recheckAgain(String title) {
    return 'One more check question on $title: you got the last one right.';
  }

  @override
  String chat_notice_selfChosenSubgoal(String title) {
    return 'You picked $title: the exercises are on it now. Done? Continue in the learning path takes you back to your current goal.';
  }

  @override
  String chat_notice_difficultyChanged(String from, String to) {
    return 'Difficulty adjusted: $from -> $to';
  }

  @override
  String get chat_notice_submitViaEditor =>
      'Adjust your code in the editor on the left and press Run to submit your solution.';

  @override
  String get chat_notice_pageQuestionNotAnAnswer =>
      'This was a question about the explanation, so it does not count as an answer to your exercise. Answer at the question itself.';

  @override
  String get chat_notice_disputedKeyPicked =>
      'This question had a mistake in it, so your answer does not count.';

  @override
  String get chat_notice_questionFlawed =>
      'This exercise had a mistake in it, so what was not right does not count against you.';

  @override
  String get chat_notice_toQuestion_button => 'Go to the question';

  @override
  String get chat_notice_toLearningPath_button => 'Go to the learning path';

  @override
  String get questions_page_title => 'Questions';

  @override
  String get questions_page_subtitle =>
      'A new question only lands here when the first student answers it correctly, and the app hides a question that is answered wrong too often by itself. Hide or delete what is still wrong or unclear: a hidden question is not asked again.';

  @override
  String get questions_refresh_tooltip => 'Refresh';

  @override
  String get questions_containerMissing_title =>
      'The question bank has not been set up yet';

  @override
  String get questions_containerMissing_body =>
      'The Cosmos container `questions` does not exist. Create it with partition key `/subgoalId` (README, step 3). Until then students practise as usual, but their questions are not stored.';

  @override
  String questions_loadError(String error) {
    return 'The question bank could not be loaded: $error';
  }

  @override
  String get questions_retry => 'Try again';

  @override
  String get questions_tree_empty =>
      'No questions stored yet. They appear here once a student answers a new question correctly.';

  @override
  String questions_tree_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count questions',
      one: '1 question',
    );
    return '$_temp0';
  }

  @override
  String questions_tree_hidden(int count) {
    return '$count hidden';
  }

  @override
  String questions_tree_unknownSubgoal(String id) {
    return 'Removed subgoal ($id)';
  }

  @override
  String get questions_tree_otherGroup => 'No longer in the curriculum';

  @override
  String get questions_placeholder => 'Pick a subgoal on the left.';

  @override
  String get questions_filter_hidden => 'Hidden only';

  @override
  String get questions_sort_newest => 'Newest';

  @override
  String get questions_sort_shareAsc => 'Share correct ↑';

  @override
  String get questions_sort_shareDesc => 'Share correct ↓';

  @override
  String get questions_sort_mostAsked => 'Most asked';

  @override
  String get questions_list_empty => 'No questions for this subgoal.';

  @override
  String get questions_list_noneHidden =>
      'No hidden questions for this subgoal.';

  @override
  String get questions_type_mcQuestion => 'Multiple choice';

  @override
  String get questions_type_completeCodeQuestion => 'Complete the code';

  @override
  String get questions_type_explainCodeQuestion => 'Explain the code';

  @override
  String get questions_type_writeCodeQuestion => 'Write code';

  @override
  String get questions_type_socraticQuestion => 'Open question';

  @override
  String questions_asked(int count) {
    return 'asked $count×';
  }

  @override
  String questions_shareCorrect(int percent, int correct, int answered) {
    return '$percent% correct ($correct/$answered)';
  }

  @override
  String get questions_notAnswered => 'no answers yet';

  @override
  String questions_targets(String ids) {
    return 'LO $ids';
  }

  @override
  String get questions_badge_hidden => 'Hidden';

  @override
  String get questions_badge_autoHidden => 'Hidden automatically';

  @override
  String questions_badge_autoHidden_tooltip(int count) {
    return 'Less than half correct on $count or more answers. Show it again and the app no longer hides it by itself.';
  }

  @override
  String get questions_keyDisagreement =>
      'The grading disagreed with the answer key at least once.';

  @override
  String questions_keyDisputed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The grading called the answer key wrong $count times.',
      one: 'The grading called the answer key wrong once.',
    );
    return '$_temp0';
  }

  @override
  String get questions_noKey =>
      'No answer key: the model did not name the correct option.';

  @override
  String questions_questionFlawed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'The grading called the question itself wrong or unclear $count times.',
      one: 'The grading called the question itself wrong or unclear once.',
    );
    return '$_temp0';
  }

  @override
  String get questions_answerKey_tooltip => 'Answer key';

  @override
  String get questions_action_hide => 'Hide';

  @override
  String get questions_action_unhide => 'Show again';

  @override
  String get questions_action_delete => 'Delete';

  @override
  String get questions_delete_dialog_title => 'Delete this question?';

  @override
  String get questions_delete_dialog_body =>
      'The question is removed from the question bank. If the tutor generates the same question later, it only comes back when the first student answers it correctly.';

  @override
  String get questions_delete_dialog_cancel => 'Cancel';

  @override
  String get questions_delete_dialog_confirm => 'Delete';

  @override
  String questions_actionFailed(String error) {
    return 'That did not work: $error';
  }

  @override
  String get questions_lookup_label => 'Find by ID';

  @override
  String get questions_lookup_hint => 'e.g. #3fa91c';

  @override
  String get questions_lookup_tooltip => 'Find';

  @override
  String get questions_lookup_clear_tooltip => 'Clear';

  @override
  String get questions_lookup_notFound =>
      'This question is not in the bank. Usually the first answer to it was not (fully) correct, and then a question is not kept. Or it was deleted.';

  @override
  String get questions_lookup_invalid =>
      'That is not a question ID. An ID looks like #3fa91c.';

  @override
  String questions_lookup_several(int count) {
    return '$count questions have this ID:';
  }

  @override
  String get questions_badge_found => 'Found';

  @override
  String get classes_page_title => 'Classes';

  @override
  String get classes_page_subtitle =>
      'Every class with its students and its lessons each week. A student\'s class is chosen on the Students page.';

  @override
  String get classes_button_new => 'New class';

  @override
  String get classes_list_empty => 'No classes yet.';

  @override
  String classes_studentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count students',
      one: '1 student',
      zero: 'no students',
    );
    return '$_temp0';
  }

  @override
  String get classes_unlisted_header => 'On accounts, not in the list';

  @override
  String get classes_unlisted_add => 'Add';

  @override
  String get classes_placeholder => 'Choose a class, or add one.';

  @override
  String get classes_rename_tooltip => 'Rename';

  @override
  String get classes_delete_tooltip => 'Delete';

  @override
  String get classes_delete_blocked_tooltip =>
      'Only a class without students can be deleted';

  @override
  String get classes_lessons_header => 'Lessons';

  @override
  String get classes_lessons_empty => 'No lessons yet.';

  @override
  String get classes_lesson_add => 'Add lesson';

  @override
  String get classes_lesson_weekday_tooltip => 'Day';

  @override
  String get classes_lesson_start_tooltip => 'Start';

  @override
  String get classes_lesson_end_tooltip => 'End';

  @override
  String get classes_lesson_delete_tooltip => 'Delete lesson';

  @override
  String get classes_lesson_endBeforeStart =>
      'A lesson has to end after it starts.';

  @override
  String get classes_alwaysLesson_label =>
      'No lesson hours: every exercise counts as work in the lesson';

  @override
  String get classes_alwaysLesson_note =>
      'Every exercise of this class counts as work in the lesson, at any moment.';

  @override
  String classes_alwaysLesson_kept(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The $count stored lessons count again once you untick this.',
      one: 'The stored lesson counts again once you untick this.',
    );
    return '$_temp0';
  }

  @override
  String get classes_freeChoice_label =>
      'Students choose their subgoal themselves';

  @override
  String get classes_freeChoice_note =>
      'In the learning path they can start any subgoal of the traject, forward and back, whenever they want.';

  @override
  String get classes_dialog_new_title => 'New class';

  @override
  String get classes_dialog_rename_title => 'Rename class';

  @override
  String get classes_dialog_name_label => 'Class name';

  @override
  String classes_dialog_rename_note(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The $count students in this class move along.',
      one: 'The student in this class moves along.',
      zero: 'There are no students in this class.',
    );
    return '$_temp0';
  }

  @override
  String get classes_dialog_cancel => 'Cancel';

  @override
  String get classes_dialog_save => 'Save';

  @override
  String get classes_validation_empty => 'Give the class a name.';

  @override
  String classes_validation_taken(String name) {
    return 'There already is a class $name.';
  }

  @override
  String classes_delete_dialog_title(String name) {
    return 'Delete $name?';
  }

  @override
  String get classes_delete_dialog_body =>
      'The class and its lessons are removed from the list.';

  @override
  String get classes_delete_dialog_cancel => 'Cancel';

  @override
  String get classes_delete_dialog_confirm => 'Delete';

  @override
  String classes_delete_hasStudents(String name) {
    return '$name still has students. Put them in another class first.';
  }

  @override
  String classes_actionFailed(String error) {
    return 'That did not work: $error';
  }

  @override
  String get classes_traject_header => 'Track';

  @override
  String get classes_traject_tooltip =>
      'The track the students of this class follow';

  @override
  String classes_traject_default(String name) {
    return '$name (default)';
  }

  @override
  String get werktraject_all => 'All goals';

  @override
  String get werktraject_tooltip =>
      'Goals, Lesson content, Questions and Milestones show the root goals of this track';

  @override
  String get trajecten_page_title => 'Tracks';

  @override
  String get trajecten_page_subtitle =>
      'A track is a series of root goals. Every class follows one track, and its students with it. A class gets its track on the Classes page.';

  @override
  String get trajecten_button_new => 'New track';

  @override
  String get trajecten_placeholder => 'Choose a track, or add one.';

  @override
  String trajecten_goalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count root goals',
      one: '1 root goal',
      zero: 'no root goals',
    );
    return '$_temp0';
  }

  @override
  String trajecten_classCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count classes',
      one: '1 class',
      zero: 'no classes',
    );
    return '$_temp0';
  }

  @override
  String get trajecten_default_badge => 'default';

  @override
  String get trajecten_default_note =>
      'The default track: every class without a track of its own and every student without a class follows it. It can be changed, not removed.';

  @override
  String get trajecten_classes_header => 'Classes';

  @override
  String get trajecten_classes_none => 'No class follows this track.';

  @override
  String get trajecten_goals_header => 'Root goals';

  @override
  String get trajecten_goals_hint =>
      'Drag to change the order. A root goal can be in several tracks: what you change in it applies in all of them.';

  @override
  String get trajecten_goals_empty => 'This track has no root goals yet.';

  @override
  String trajecten_goal_alsoIn(String names) {
    return 'Also in: $names';
  }

  @override
  String get trajecten_goal_remove_tooltip => 'Take out of this track';

  @override
  String get trajecten_add_goal => 'Add root goal';

  @override
  String get trajecten_add_goal_none => 'Every root goal is in this track';

  @override
  String get trajecten_rename_tooltip => 'Rename';

  @override
  String get trajecten_delete_tooltip => 'Remove';

  @override
  String get trajecten_delete_blocked_default =>
      'The default track cannot be removed';

  @override
  String get trajecten_delete_blocked_classes =>
      'Only a track no class follows can be removed';

  @override
  String trajecten_delete_dialog_title(String name) {
    return 'Remove $name?';
  }

  @override
  String get trajecten_delete_dialog_body =>
      'The root goals stay; they are only no longer in this track.';

  @override
  String get trajecten_delete_dialog_confirm => 'Remove';

  @override
  String trajecten_delete_hasClasses(String name) {
    return 'A class follows $name. Give it another track first.';
  }

  @override
  String get trajecten_dialog_new_title => 'New track';

  @override
  String get trajecten_dialog_rename_title => 'Rename track';

  @override
  String get trajecten_dialog_name_label => 'Name';

  @override
  String get trajecten_dialog_cancel => 'Cancel';

  @override
  String get trajecten_dialog_save => 'Save';

  @override
  String get trajecten_validation_empty => 'Give the track a name.';

  @override
  String trajecten_validation_taken(String name) {
    return 'There already is a track $name.';
  }

  @override
  String trajecten_actionFailed(String error) {
    return 'That did not work: $error';
  }

  @override
  String get sidebar_section_trophies => 'Trophy case';

  @override
  String get badges_page_title => 'Trophy case';

  @override
  String get badges_page_subtitle =>
      'Badges for what you\'ve done. They give no XP and don\'t count towards your grade.';

  @override
  String get badges_page_subtitle_standalone =>
      'Badges for what you\'ve done. They give no XP.';

  @override
  String badges_page_count(int earned, int total) {
    return '$earned of $total badges earned';
  }

  @override
  String get badges_page_loading => 'Counting your badges…';

  @override
  String get badges_page_noProgress =>
      'Your progress could not be loaded. You see the badges you already have.';

  @override
  String get badges_section_tiers => 'In tiers';

  @override
  String get badges_section_tiers_hint =>
      'Bronze, silver, gold, and a dot for every tier after that.';

  @override
  String get badges_section_experts => 'Experts';

  @override
  String get badges_section_experts_hint =>
      'One per main goal: every learning objective of it mastered.';

  @override
  String get badges_section_fun => 'Just for fun';

  @override
  String get badges_section_fun_hint =>
      'Most of them are secret. Find out yourself how to get them.';

  @override
  String badges_tile_tier(int tier, int max) {
    return 'Tier $tier of $max';
  }

  @override
  String get badges_tile_top => 'Top tier!';

  @override
  String get badges_tile_locked => 'Not earned yet';

  @override
  String get badges_tile_earned => 'Earned';

  @override
  String get badges_tile_noLessons =>
      'Your class has no lesson times yet, so this one waits.';

  @override
  String get badges_secret_name => 'Secret badge';

  @override
  String get badges_secret_description =>
      'Find out yourself how to get this one.';

  @override
  String get badges_credits_button => 'Icons: game-icons.net (CC BY 3.0)';

  @override
  String get badges_credits_title => 'Badge icons';

  @override
  String get badges_credits_intro =>
      'The badge icons come from game-icons.net, under the Creative Commons Attribution 3.0 licence (CC BY 3.0). Their background was left out and their colour adapted.';

  @override
  String badges_credits_line(String icon, String author) {
    return '$icon by $author';
  }

  @override
  String get badges_credits_close => 'Close';

  @override
  String get badges_toast_caption => 'NEW BADGE';

  @override
  String badges_toast_tier(int tier) {
    return 'Tier $tier';
  }

  @override
  String badges_toast_summary_first(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You\'ve already earned $count badges!',
      one: 'You\'ve already earned 1 badge!',
    );
    return '$_temp0';
  }

  @override
  String badges_toast_summary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new badges!',
      one: '1 new badge!',
    );
    return '$_temp0';
  }

  @override
  String get badges_toast_open => 'See your trophy case';

  @override
  String get badges_toast_close => 'Close';

  @override
  String get options_badges_title => 'Badges';

  @override
  String get options_badges_subtitle =>
      'The proof sheet: the badges in both themes, at 32, 64 and 128 pixels.';

  @override
  String get options_badges_open => 'Open the proof sheet';

  @override
  String get options_about_credits => 'Badge icon credits';

  @override
  String get badges_proof_title => 'Badge proof sheet';

  @override
  String get badges_proof_intro =>
      'The frame\'s shape, the tier colours and the glyph\'s size are set in one place: lib/theme/badge_style.dart.';

  @override
  String get badges_proof_dark => 'Dark theme';

  @override
  String get badges_proof_light => 'Light theme';

  @override
  String get badges_proof_states => 'Ten badges, each in another state';

  @override
  String get badges_proof_set => 'The whole set';

  @override
  String get badges_proof_previewCase => 'Trophy case preview';

  @override
  String get badges_proof_previewToast => 'Show a notice';

  @override
  String get badges_proof_previewSummary => 'Show a summary';

  @override
  String get badges_proof_state_locked => 'not earned';

  @override
  String badges_proof_state_tier(int tier, int max) {
    return 'tier $tier of $max';
  }

  @override
  String get badges_proof_state_secret => 'secret';

  @override
  String get badges_proof_state_found => 'secret, found';

  @override
  String get badges_proof_state_expert => 'expert';

  @override
  String get badges_proof_state_fun => 'single';

  @override
  String badge_expert_name(String goal) {
    return 'Expert in $goal';
  }

  @override
  String badge_expert_description(String goal) {
    return 'Every learning objective of $goal mastered.';
  }

  @override
  String get badge_effort_name => 'Effort';

  @override
  String get badge_effort_description => 'Exercises done, right or wrong.';

  @override
  String get badge_homeWork_name => 'Home worker';

  @override
  String get badge_homeWork_description => 'Exercises outside lesson time.';

  @override
  String get badge_lessonWeeks_name => 'Lesson weeks';

  @override
  String get badge_lessonWeeks_description =>
      'Weeks with at least one exercise in class.';

  @override
  String get badge_hardCorrect_name => 'Hard is my middle name';

  @override
  String get badge_hardCorrect_description =>
      'Right answers to hard questions.';

  @override
  String get badge_streak_name => 'On a roll';

  @override
  String get badge_streak_description =>
      'Right answers in a row, without a mistake in between.';

  @override
  String get badge_gapFiller_name => 'Gap filler';

  @override
  String get badge_gapFiller_description => 'Code completed correctly.';

  @override
  String get badge_fluentPython_name => 'Fluent in Python';

  @override
  String get badge_fluentPython_description => 'Code explained correctly.';

  @override
  String get badge_writer_name => 'Writer';

  @override
  String get badge_writer_description => 'Code written yourself, correctly.';

  @override
  String get badge_allRounder_name => 'All-rounder';

  @override
  String get badge_allRounder_description =>
      'Right on every kind of question: multiple choice, completing, explaining and writing code. Your weakest kind counts.';

  @override
  String get badge_knowledge_name => 'Knowledge';

  @override
  String get badge_knowledge_description =>
      'Learning objectives you have mastered.';

  @override
  String get badge_milestones_name => 'Milestones';

  @override
  String get badge_milestones_description => 'Topics you have finished.';

  @override
  String get badge_elephantMemory_name => 'Memory like an elephant';

  @override
  String get badge_elephantMemory_description =>
      'Warm-up questions answered right.';

  @override
  String get badge_stillSharp_name => 'Still sharp';

  @override
  String get badge_stillSharp_description =>
      'Check-up questions answered right.';

  @override
  String get badge_oldFriend_name => 'Old friend';

  @override
  String get badge_oldFriend_description =>
      'Times you used something from before correctly in new code.';

  @override
  String get badge_comeback_name => 'Comeback';

  @override
  String get badge_comeback_description =>
      'A right answer after three wrong ones in a row. Not giving up pays off!';

  @override
  String get badge_wrongToRight_name => 'From wrong to right';

  @override
  String get badge_wrongToRight_description =>
      'Follow-up questions answered right after a wrong answer.';

  @override
  String get badge_hintHit_name => 'Took the hint, hit the mark';

  @override
  String get badge_hintHit_description =>
      'Right after a hint in the same exercise.';

  @override
  String get badge_persevere_name => 'Persistent';

  @override
  String get badge_persevere_description =>
      'Learning objectives you were stuck on and mastered anyway.';

  @override
  String get badge_tough_name => 'Tough nut';

  @override
  String get badge_tough_description =>
      'The most exercises on one learning objective before you mastered it. Struggling is part of learning.';

  @override
  String get badge_helloWorld_name => 'Hello, World!';

  @override
  String get badge_helloWorld_description => 'Your first exercise.';

  @override
  String get badge_fortyTwo_name => '42';

  @override
  String get badge_fortyTwo_description =>
      'Your 42nd exercise: the answer to everything.';

  @override
  String get badge_offByOne_name => 'Off by one';

  @override
  String get badge_offByOne_description =>
      'Your 99th right answer. Just short of 100.';

  @override
  String get badge_earlyBird_name => 'Early bird';

  @override
  String get badge_earlyBird_description =>
      'An exercise before 8 in the morning.';

  @override
  String get badge_nightOwl_name => 'Night owl';

  @override
  String get badge_nightOwl_description => 'An exercise after 10 at night.';

  @override
  String get badge_weekendWarrior_name => 'Weekend warrior';

  @override
  String get badge_weekendWarrior_description =>
      'An exercise on a Saturday or a Sunday.';

  @override
  String get badge_fridayHero_name => 'Friday afternoon hero';

  @override
  String get badge_fridayHero_description =>
      'A right answer on a Friday after 3 pm.';

  @override
  String get badge_piHour_name => 'Pi hour';

  @override
  String get badge_piHour_description => 'An exercise at 15:14.';

  @override
  String get badge_piDay_name => 'Pi day';

  @override
  String get badge_piDay_description => 'An exercise on 14 March.';

  @override
  String get badge_spookyCode_name => 'Spooky code';

  @override
  String get badge_spookyCode_description => 'An exercise on 31 October.';

  @override
  String get badge_rubberDuck_name => 'Rubber duck';

  @override
  String get badge_rubberDuck_description =>
      'You asked the tutor a question yourself.';

  @override
  String get badge_ctrlZ_name => 'Ctrl+Z';

  @override
  String get badge_ctrlZ_description =>
      'You went back to a topic you had already finished.';

  @override
  String get badge_bugHunter_name => 'Bug hunter';

  @override
  String get badge_bugHunter_description =>
      'You were right, the computer wasn\'t.';

  @override
  String get badge_rome_name => 'Rome wasn\'t built in a day';

  @override
  String get badge_rome_description =>
      'Right after more than 5 minutes on one question.';

  @override
  String get badges_section_podium => 'Class podium';

  @override
  String get badges_section_podium_hint =>
      'The first three in your class to finish a topic get gold, silver or bronze for it. Only you see your medals.';

  @override
  String get badges_podium_none =>
      'No medal yet. Finish a topic as one of the first three in your class.';

  @override
  String get badges_podium_noClass =>
      'You\'re not in a class yet, so you don\'t take part yet.';

  @override
  String get badges_section_teacher => 'From your teacher';

  @override
  String get badges_section_teacher_hint =>
      'For things the app can\'t see. Your teacher can give you each of them more than once.';

  @override
  String badges_tile_count(int count) {
    return 'Received $count×';
  }

  @override
  String get badges_toast_fromTeacher => 'From your teacher';

  @override
  String badges_toast_fromTeacherCount(int count) {
    return 'From your teacher, $count× now';
  }

  @override
  String get badges_proof_state_podium => 'class podium';

  @override
  String get badges_proof_state_teacher => 'from the teacher';

  @override
  String badge_podium_name(String medal, String subgoal) {
    return '$medal: $subgoal';
  }

  @override
  String get badge_podium_gold => 'Gold';

  @override
  String get badge_podium_silver => 'Silver';

  @override
  String get badge_podium_bronze => 'Bronze';

  @override
  String get badge_podium_unknownSubgoal => 'a topic';

  @override
  String get badge_podium_first_description =>
      'You were the first in your class to finish this topic.';

  @override
  String get badge_podium_second_description =>
      'You were the second in your class to finish this topic.';

  @override
  String get badge_podium_third_description =>
      'You were the third in your class to finish this topic.';

  @override
  String get badge_faultFinder_name => 'Fault finder';

  @override
  String get badge_faultFinder_description =>
      'You reported a question that was wrong. Spot one? Tell your teacher the ID at the top of the exercise, like #3fa91c.';

  @override
  String get badge_helpingHand_name => 'Helping hand';

  @override
  String get badge_helpingHand_description => 'You helped a classmate.';

  @override
  String get badge_goodQuestion_name => 'Good question!';

  @override
  String get badge_goodQuestion_description =>
      'You asked a question in class that deserved it.';

  @override
  String get awardBadge_button => 'Award badge';

  @override
  String awardBadge_title(String name) {
    return 'Award a badge to $name';
  }

  @override
  String awardBadge_intro(String name) {
    return 'For things the app can\'t see. $name gets a notice the next time the app starts, or within seconds if it is open.';
  }

  @override
  String get awardBadge_faultFinder_hint =>
      'Reported a wrong question, by the ID at the top of the exercise.';

  @override
  String get awardBadge_helpingHand_hint => 'Helped a classmate.';

  @override
  String get awardBadge_goodQuestion_hint =>
      'Asked a question in class that deserved it.';

  @override
  String awardBadge_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Given $count× so far',
      zero: 'Not given yet',
    );
    return '$_temp0';
  }

  @override
  String get awardBadge_cancel => 'Cancel';

  @override
  String get awardBadge_confirm => 'Award';

  @override
  String awardBadge_done(String badge, int count) {
    return '$badge awarded ($count×).';
  }

  @override
  String get awardBadge_failed => 'The badge could not be awarded. Try again.';

  @override
  String get standalone_welcome_title => 'Welcome';

  @override
  String get standalone_welcome_intro =>
      'With this app you learn to program in Python. An AI tutor gives you exercises and helps you along.';

  @override
  String get standalone_welcome_firstName => 'First name';

  @override
  String get standalone_welcome_lastName => 'Last name (optional)';

  @override
  String get standalone_welcome_language => 'Language';

  @override
  String get standalone_welcome_start => 'Start';

  @override
  String get standalone_welcome_firstNameRequired => 'Enter your first name.';

  @override
  String standalone_welcome_failed(String error) {
    return 'That did not work: $error';
  }

  @override
  String get auth_localKey_standalone_explainer =>
      'The tutor uses OpenAI\'s AI. For that you need your own key.\n\nMake one at platform.openai.com/api-keys and paste it below. You pay OpenAI for what you use.\n\nThe key stays on this pc only.';

  @override
  String get options_profile_title => 'Your name';

  @override
  String get options_profile_subtitle => 'How the app addresses you.';

  @override
  String get options_profile_save => 'Save';

  @override
  String get options_profile_saved => 'Name saved.';

  @override
  String get firstStart_title => 'How do you want to use the app?';

  @override
  String get firstStart_intro =>
      'Using the app at school? Then your teacher gives you a school file.';

  @override
  String get firstStart_school => 'I have a file from my school';

  @override
  String get firstStart_schoolHint =>
      'Then you sign in with your school account.';

  @override
  String get firstStart_without => 'Continue without a school';

  @override
  String get firstStart_withoutHint =>
      'You practise on your own, with your own OpenAI key. Everything stays on this pc.';

  @override
  String get contentLoading_title => 'Loading the content…';

  @override
  String contentLoading_count(int written, int total) {
    return '$written of $total';
  }

  @override
  String get contentLoading_hint =>
      'The lessons and exercises are put on this pc.';

  @override
  String contentLoading_failed(String error) {
    return 'The app could not start: $error';
  }

  @override
  String get schoolFile_error_unreadable =>
      'The file could not be read. Nothing has changed.';

  @override
  String get schoolFile_error_notASchoolFile =>
      'This is not a school file. Nothing has changed.';

  @override
  String get schoolFile_error_newerFormat =>
      'This school file is for a newer version of the app. Update the app and try again. Nothing has changed.';

  @override
  String schoolFile_error_invalidField(String field) {
    return 'This school file is incomplete or invalid ($field). Ask your teacher for a new one. Nothing has changed.';
  }

  @override
  String schoolFile_error_containsSecret(String field) {
    return 'This file contains a key or password ($field). A school file must not. Nothing has changed.';
  }

  @override
  String get schoolFile_restart_title => 'Restart the app';

  @override
  String schoolFile_restart_imported(String school) {
    return 'The school file of $school is saved. Close the app and start it again to sign in.';
  }

  @override
  String get schoolFile_restart_left =>
      'You left the school. Close the app and start it again. Then you choose again: with a school file or without a school.';

  @override
  String get schoolFile_restart_ok => 'OK';

  @override
  String get options_school_title => 'School';

  @override
  String options_school_current(String school) {
    return 'You work with $school.';
  }

  @override
  String get options_school_currentBuild =>
      'You work with the school this installation came with.';

  @override
  String get options_school_importOther => 'Import another school file';

  @override
  String get options_school_leave => 'Leave the school';

  @override
  String get options_school_leave_title => 'Leave the school?';

  @override
  String get options_school_leave_text =>
      'Your data at the school stays with the school. To come back you need the school file.';

  @override
  String get options_school_leave_confirm => 'Leave';

  @override
  String get options_school_leave_cancel => 'Cancel';

  @override
  String get options_school_standalone =>
      'At a school? Import your school\'s file. What you did here stays on this pc.';

  @override
  String get options_school_import => 'Import school file';

  @override
  String get auth_localKey_schoolEscape =>
      'At a school? Import the school file your teacher gives you.';
}
