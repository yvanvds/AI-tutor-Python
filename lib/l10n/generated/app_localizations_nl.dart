// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Dutch Flemish (`nl`).
class AppLocalizationsNl extends AppLocalizations {
  AppLocalizationsNl([String locale = 'nl']) : super(locale);

  @override
  String get appTitle => 'Python Cursus';

  @override
  String get settings_language_label => 'Taal';

  @override
  String get settings_language_system => 'Systeem';

  @override
  String get settings_language_english => 'English';

  @override
  String get settings_language_dutch => 'Nederlands';

  @override
  String get sidebar_signOut_tooltip => 'Afmelden';

  @override
  String get sidebar_teacherHeader => 'Docent';

  @override
  String get sidebar_section_session => 'Sessie';

  @override
  String get sidebar_section_map => 'Leerpad';

  @override
  String get sidebar_section_puntenformule => 'Puntenformule';

  @override
  String get sidebar_section_myReports => 'Mijn rapporten';

  @override
  String get sidebar_section_goals => 'Doelen';

  @override
  String get sidebar_section_trajecten => 'Trajecten';

  @override
  String get sidebar_section_lessonContent => 'Lesinhoud';

  @override
  String get sidebar_section_questions => 'Vragen';

  @override
  String get sidebar_section_instructions => 'Instructies';

  @override
  String get sidebar_section_students => 'Studenten';

  @override
  String get sidebar_section_classes => 'Klassen';

  @override
  String get sidebar_section_milestones => 'Mijlpalen';

  @override
  String get sidebar_section_reports => 'Rapporten';

  @override
  String get sidebar_section_options => 'Opties';

  @override
  String get puntenformule_header_note =>
      'Hoe je punt tot stand komt, kort uitgelegd. Onderaan vind je de volledige formule.';

  @override
  String get puntenformule_full_header_note =>
      'De volledige puntenformule: openbaar en geversioneerd. Dit is de versie die deze build van de app meebrengt.';

  @override
  String get puntenformule_showFull_lead =>
      'Wil je elke regel tot op de komma narekenen?';

  @override
  String get puntenformule_showFull => 'Lees de volledige formule';

  @override
  String get puntenformule_showShort => 'Terug naar de korte uitleg';

  @override
  String get puntenformule_loading => 'Puntenformule laden…';

  @override
  String puntenformule_loadError(String error) {
    return 'De puntenformule kon niet geladen worden: $error';
  }

  @override
  String get milestones_page_title => 'Mijlpalen';

  @override
  String get milestones_page_subtitle =>
      'Welke doelen tegen welk rapportmoment gekend horen te zijn, en welke daarvan de 50 openen.';

  @override
  String get milestones_list_empty => 'Nog geen mijlpalen.';

  @override
  String get milestones_button_new => 'Nieuwe mijlpaal';

  @override
  String get milestones_button_save => 'Opslaan';

  @override
  String get milestones_button_delete => 'Verwijderen';

  @override
  String get milestones_placeholder =>
      'Kies links een mijlpaal, of maak een nieuwe.';

  @override
  String get milestones_field_title => 'Titel';

  @override
  String get milestones_field_periodStart =>
      'Start van de periode (JJJJ-MM-DD)';

  @override
  String get milestones_field_dueAt => 'Rapportdatum (JJJJ-MM-DD)';

  @override
  String get milestones_field_pickDate => 'Kies een datum';

  @override
  String get milestones_field_expectedDifficulty =>
      'Verwacht niveau voor de kern';

  @override
  String get milestones_difficulty_easy => 'makkelijk';

  @override
  String get milestones_difficulty_medium => 'gemiddeld';

  @override
  String get milestones_difficulty_hard => 'moeilijk';

  @override
  String get milestones_goals_heading => 'Doelen in deze mijlpaal';

  @override
  String get milestones_goals_hint =>
      'Vink een subdoel aan om zijn leerdoelen op te nemen. Duid dan per leerdoel aan of een nét geslaagde leerling het beheerst (kern) of niet (uitbreiding).';

  @override
  String get milestones_lo_core => 'kern';

  @override
  String get milestones_lo_extension => 'uitbreiding';

  @override
  String get milestones_validation_title => 'Geef de mijlpaal een titel.';

  @override
  String get milestones_validation_date => 'Gebruik de vorm JJJJ-MM-DD.';

  @override
  String get milestones_validation_order =>
      'De rapportdatum moet na de start van de periode liggen.';

  @override
  String get milestones_validation_goals => 'Neem minstens één subdoel op.';

  @override
  String get milestones_saved => 'Mijlpaal opgeslagen.';

  @override
  String get milestones_deleted => 'Mijlpaal verwijderd.';

  @override
  String get milestones_delete_dialog_title => 'Mijlpaal verwijderen';

  @override
  String milestones_delete_dialog_message(String title) {
    return '\"$title\" verwijderen? Puntvoorstellen die er al tegen berekend zijn, blijven staan.';
  }

  @override
  String get milestones_delete_dialog_cancel => 'Annuleren';

  @override
  String get milestones_delete_dialog_confirm => 'Verwijderen';

  @override
  String get milestones_overdue_noReports =>
      'Rapportdatum voorbij — nog geen rapporten gegenereerd.';

  @override
  String milestones_summary(int core, int extension) {
    return '$core kern-, $extension uitbreidingsleerdoelen';
  }

  @override
  String get reports_page_title => 'Rapporten';

  @override
  String get reports_page_subtitle =>
      'Genereer en overloop de mijlpaalrapporten van een hele klas.';

  @override
  String get reports_class_label => 'Klas';

  @override
  String get reports_generate => 'Genereer rapporten';

  @override
  String reports_generating(int done, int total) {
    return 'Bezig… $done / $total';
  }

  @override
  String get reports_noStudents => 'Geen leerlingen in deze klas.';

  @override
  String get reports_placeholder => 'Kies links een leerling.';

  @override
  String get reports_status_noData => 'geen data';

  @override
  String get reports_status_computed => 'berekend';

  @override
  String get reports_status_justified => 'verantwoording';

  @override
  String get reports_status_signedOff => 'afgetekend';

  @override
  String reports_rowError(String error) {
    return 'Mislukt: $error';
  }

  @override
  String get reports_retry => 'Opnieuw';

  @override
  String get reports_previous => 'Vorige leerling';

  @override
  String get reports_next => 'Volgende leerling';

  @override
  String get reports_grade_title => 'Puntvoorstel';

  @override
  String get reports_grade_noMilestones =>
      'Nog geen mijlpalen — maak er een onder Mijlpalen.';

  @override
  String get reports_grade_milestone_label => 'Mijlpaal';

  @override
  String get reports_grade_button_compute => 'Voorstel berekenen';

  @override
  String get reports_grade_button_recompute => 'Opnieuw berekenen';

  @override
  String get reports_grade_button_justify => 'Verantwoording schrijven';

  @override
  String get reports_grade_button_signOff => 'Aftekenen';

  @override
  String get reports_grade_button_busy => 'Bezig…';

  @override
  String reports_recompute_unchanged(int grade) {
    return 'Het punt is niet veranderd: $grade/100.';
  }

  @override
  String reports_recompute_unchanged_rewritten(int grade) {
    return 'Het punt is niet veranderd: $grade/100. De verantwoording is opnieuw geschreven.';
  }

  @override
  String reports_recompute_unchanged_kept(int grade) {
    return 'Het punt is niet veranderd: $grade/100. Je eigen tekst blijft staan.';
  }

  @override
  String get reports_grade_proposal_label => 'Voorstel';

  @override
  String reports_grade_masteryEnd(String value) {
    return 'Beheersing nu: $value';
  }

  @override
  String reports_grade_core(int counted, int total) {
    return 'Kern op niveau: $counted / $total';
  }

  @override
  String reports_grade_extension(int counted, int total) {
    return 'Uitbreiding beheerst: $counted / $total';
  }

  @override
  String reports_grade_hard(int counted, int total) {
    return 'Aangetoond op moeilijk: $counted / $total beheerst';
  }

  @override
  String reports_grade_reliability(
    int stale,
    int never,
    int supervised,
    int home,
  ) {
    return 'Verouderd: $stale leerdoelen (nooit bevraagd: $never). Oefeningen deze periode: $supervised onder toezicht, $home thuis.';
  }

  @override
  String reports_grade_reliability_unwired(int stale, int never) {
    return 'Verouderd: $stale leerdoelen (nooit bevraagd: $never).';
  }

  @override
  String reports_grade_reliability_alwaysLesson(int stale, int never) {
    return 'Verouderd: $stale leerdoelen (nooit bevraagd: $never). Klas zonder lesuren: alles telt als les.';
  }

  @override
  String reports_grade_formulaVersion(String version, String ts) {
    return 'Formule v$version, berekend $ts';
  }

  @override
  String get reports_grade_justification_title => 'Verantwoording';

  @override
  String reports_grade_justification_failed(String error) {
    return 'De verantwoording kon niet geschreven worden: $error';
  }

  @override
  String get reports_grade_justification_edit => 'Herschrijven';

  @override
  String get reports_grade_justification_save => 'Tekst bewaren';

  @override
  String get reports_grade_justification_cancel => 'Annuleren';

  @override
  String get reports_grade_justification_field_label =>
      'Verantwoording voor de leerling';

  @override
  String reports_grade_justification_edited(String ts) {
    return 'Door jou herschreven op $ts';
  }

  @override
  String get reports_grade_justification_stale =>
      'Het punt is veranderd nadat je deze tekst schreef — lees ze na voor je aftekent.';

  @override
  String get reports_grade_adjusted_label => 'Punt voor het rapport';

  @override
  String get reports_grade_adjusted_invalid =>
      'Geef een geheel getal van 0 tot 100.';

  @override
  String get reports_grade_note_label => 'Reden voor aanpassing (optioneel)';

  @override
  String reports_grade_signed(String ts, int grade) {
    return 'Afgetekend $ts: $grade/100';
  }

  @override
  String reports_grade_signed_note(String note) {
    return 'Opmerking: $note';
  }

  @override
  String reports_grade_failed(String error) {
    return 'Het voorstel kon niet berekend worden: $error';
  }

  @override
  String get reports_release => 'Vrijgeven';

  @override
  String reports_release_count(int count) {
    return '$count vrijgegeven';
  }

  @override
  String get reports_release_dialog_title => 'Rapporten vrijgeven';

  @override
  String reports_release_dialog_message(int count) {
    return 'De $count afgetekende rapporten van deze mijlpaal vrijgeven? Die leerlingen kunnen hun punt en de verantwoording vanaf dat moment lezen. Doe dit wanneer de punten op het rapport gaan, zodat niemand het zijne dagen vóór een klasgenoot leest.';
  }

  @override
  String get reports_release_dialog_cancel => 'Annuleren';

  @override
  String get reports_release_dialog_confirm => 'Vrijgeven';

  @override
  String reports_release_failed(String error) {
    return 'Vrijgeven mislukt: $error';
  }

  @override
  String reports_published_at(String ts) {
    return 'Vrijgegeven aan de leerling $ts';
  }

  @override
  String reports_published_revised(String ts) {
    return 'Opnieuw vrijgegeven $ts met je herschreven verantwoording.';
  }

  @override
  String get reports_published_tooltip => 'Vrijgegeven aan de leerling';

  @override
  String get myReports_page_title => 'Mijn rapporten';

  @override
  String get myReports_page_subtitle =>
      'De rapporten die je leraar vrijgegeven heeft, nieuwste eerst — je punt en waarom je het kreeg.';

  @override
  String get myReports_empty =>
      'Er is nog geen rapport voor je vrijgegeven. Op een rapportmoment verschijnt het hier, samen met de verantwoording bij het punt.';

  @override
  String get myReports_grade_outOf => '/100';

  @override
  String myReports_computedAt(String ts) {
    return 'Berekend op $ts';
  }

  @override
  String myReports_revised(String ts) {
    return 'Herschreven op $ts — dit is de huidige tekst van je rapport.';
  }

  @override
  String myReports_note(String note) {
    return 'Opmerking van je leraar: $note';
  }

  @override
  String get myReports_breakdown_title => 'Hoe dit punt berekend is';

  @override
  String myReports_breakdown_mastery(String value) {
    return 'Beheersingsscore M = $value (het puntvoorstel is M, afgerond)';
  }

  @override
  String myReports_breakdown_fractions(String k, String u, String d) {
    return 'k = $k (kern) · u = $u (uitbreiding) · d = $d (op moeilijk aangetoond)';
  }

  @override
  String myReports_breakdown_core(int counted, int total) {
    return 'Kern op het verwachte niveau: $counted / $total';
  }

  @override
  String myReports_breakdown_extension(int counted, int total) {
    return 'Uitbreiding beheerst: $counted / $total';
  }

  @override
  String myReports_breakdown_expectedLevel(String level) {
    return 'Verwacht niveau voor de kern: $level';
  }

  @override
  String myReports_breakdown_hint(String version) {
    return 'Reken het zelf na: het tabblad Puntenformule legt uit hoe. Dit punt gebruikte formule v$version.';
  }

  @override
  String get options_page_title => 'Opties';

  @override
  String get options_page_subtitle =>
      'Instellingen, onderhoud en bugmeldingen.';

  @override
  String get options_language_title => 'Taal';

  @override
  String get options_language_subtitle =>
      'Wordt meteen toegepast; \"Systeem\" volgt het besturingssysteem.';

  @override
  String get options_theme_title => 'Weergave';

  @override
  String get options_theme_subtitle =>
      'Licht of donker, opgeslagen op dit toestel. \"Systeem\" volgt het besturingssysteem.';

  @override
  String get options_theme_system => 'Systeem volgen';

  @override
  String get options_theme_light => 'Licht';

  @override
  String get options_theme_dark => 'Donker';

  @override
  String get options_model_title => 'AI-model';

  @override
  String get options_model_subtitle =>
      'Welk OpenAI-model de tutor bevraagt. Geldt alleen voor dit toestel; een groter model is trager en duurder.';

  @override
  String options_model_followGlobal(String model) {
    return 'Standaard van de school ($model)';
  }

  @override
  String options_model_followDefault(String model) {
    return 'Standaard ($model)';
  }

  @override
  String get options_globalModel_title => 'AI-model voor de hele school';

  @override
  String get options_globalModel_subtitle =>
      'Welk model de tutor van elke leerling bevraagt. Alleen voor leerkrachten. Een toestel dat hierboven zelf een model koos, behoudt dat; de rest volgt binnen enkele seconden.';

  @override
  String options_globalModel_saved(String model) {
    return 'De school gebruikt nu $model.';
  }

  @override
  String options_globalModel_saveFailed(String error) {
    return 'Het model voor de hele school wijzigen is mislukt: $error';
  }

  @override
  String get options_model_override => 'Een ander model op dit toestel';

  @override
  String options_model_saved(String model) {
    return 'Dit toestel gebruikt nu $model.';
  }

  @override
  String get options_modelField_label => 'Model-id';

  @override
  String get options_modelField_hint => 'bv. gpt-5-mini';

  @override
  String get options_modelField_helper =>
      'De exacte id van platform.openai.com/docs/models, hoofdlettergevoelig. Test het voor je opslaat.';

  @override
  String get options_modelField_invalid =>
      'Geef één model-id op, zonder spaties.';

  @override
  String get options_modelField_test_button => 'Testen';

  @override
  String get options_modelField_save_button => 'Opslaan';

  @override
  String options_modelField_testing(String model) {
    return '$model wordt getest…';
  }

  @override
  String options_modelField_testPassed(String model, String seconds) {
    return '$model antwoordde in $seconds s.';
  }

  @override
  String options_modelField_testFailed(String reason) {
    return 'Test mislukt: $reason';
  }

  @override
  String get options_progress_title => 'Voortgang';

  @override
  String get options_progress_subtitle =>
      'Voortgang wissen wist ook wat de tutor over je kennis weet. Dit kan niet ongedaan gemaakt worden.';

  @override
  String get options_progress_resetAll_button => 'Alle voortgang wissen';

  @override
  String get options_progress_resetAll_dialog_title => 'Alle voortgang wissen?';

  @override
  String get options_progress_resetAll_dialog_message =>
      'Dit verwijdert al je voortgang, leergeschiedenis, tutorinschattingen, vragen en antwoorden en zet de moeilijkheidsgraad terug op gemiddeld. Dit kan niet ongedaan gemaakt worden.';

  @override
  String get options_progress_resetAll_dialog_confirm => 'Alles wissen';

  @override
  String get options_progress_resetAll_done => 'Alle voortgang is gewist.';

  @override
  String get options_progress_resetGoal_button => 'Eén doel wissen…';

  @override
  String get options_progress_resetGoal_dialog_title =>
      'Voortgang van een doel wissen';

  @override
  String get options_progress_resetGoal_dialog_message =>
      'Kies een doel of subdoel. Een doel wissen wist al zijn subdoelen.';

  @override
  String get options_progress_resetGoal_dialog_empty =>
      'Er zijn nog geen doelen.';

  @override
  String options_progress_resetGoal_dialog_loadError(String error) {
    return 'Doelen laden mislukt: $error';
  }

  @override
  String options_progress_resetGoal_confirm_title(String title) {
    return '\"$title\" wissen?';
  }

  @override
  String get options_progress_resetGoal_confirm_message_subgoal =>
      'Je voortgang, leergeschiedenis, tutorinschattingen, vragen en antwoorden voor dit subdoel worden verwijderd. Dit kan niet ongedaan gemaakt worden.';

  @override
  String get options_progress_resetGoal_confirm_message_root =>
      'Je voortgang, leergeschiedenis, tutorinschattingen, vragen en antwoorden voor elk subdoel van dit doel worden verwijderd. Dit kan niet ongedaan gemaakt worden.';

  @override
  String get options_progress_resetGoal_confirm_button => 'Wissen';

  @override
  String options_progress_resetGoal_done(String title) {
    return 'Voortgang van \"$title\" is gewist.';
  }

  @override
  String options_progress_resetFailed(String error) {
    return 'Wissen mislukt: $error';
  }

  @override
  String get options_dialog_cancel => 'Annuleren';

  @override
  String get options_transfer_title => 'Voortgang exporteren / importeren';

  @override
  String get options_transfer_subtitle =>
      'Bewaar je leergeschiedenis in een bestand, of laad ze in dit account — handig als je naar een ander account overstapt.';

  @override
  String get options_transfer_export_button => 'Voortgang exporteren…';

  @override
  String get options_transfer_import_button => 'Voortgang importeren…';

  @override
  String options_transfer_exported(String path) {
    return 'Voortgang opgeslagen in $path';
  }

  @override
  String options_transfer_exportFailed(String error) {
    return 'Exporteren mislukt: $error';
  }

  @override
  String get options_transfer_import_dialog_title => 'Je voortgang vervangen?';

  @override
  String options_transfer_import_dialog_message(String file) {
    return '\"$file\" importeren verwijdert de voortgang, leergeschiedenis en tutorinschattingen die dit account nu heeft en vervangt ze door de inhoud van het bestand. Dit kan niet ongedaan gemaakt worden.';
  }

  @override
  String get options_transfer_import_dialog_confirm =>
      'Importeren en vervangen';

  @override
  String options_transfer_imported(int goals, int samples, int beliefs) {
    return '$goals doelen, $samples geschiedenisitems en $beliefs kennisinschattingen geïmporteerd.';
  }

  @override
  String options_transfer_importFailed(String error) {
    return 'Importeren mislukt: $error';
  }

  @override
  String get options_apiKey_title => 'OpenAI API-sleutel';

  @override
  String get options_apiKey_subtitle =>
      'Je eigen sleutel, opgeslagen op dit toestel. Als je ze verwijdert, kom je terug op het sleutelscherm.';

  @override
  String get options_apiKey_status_present =>
      'Er is een sleutel opgeslagen op dit toestel.';

  @override
  String get options_apiKey_status_missing =>
      'Geen sleutel opgeslagen op dit toestel.';

  @override
  String get options_apiKey_change_button => 'Sleutel wijzigen';

  @override
  String get options_apiKey_remove_button => 'Sleutel verwijderen';

  @override
  String get options_apiKey_dialog_title => 'API-sleutel wijzigen';

  @override
  String get options_apiKey_dialog_field => 'Nieuwe API-sleutel';

  @override
  String get options_apiKey_dialog_save => 'Opslaan';

  @override
  String get options_apiKey_saved => 'API-sleutel bijgewerkt.';

  @override
  String get options_apiKey_remove_dialog_title => 'API-sleutel verwijderen?';

  @override
  String get options_apiKey_remove_dialog_message =>
      'Zonder sleutel kan de tutor niet antwoorden. Je wordt meteen om een nieuwe sleutel gevraagd.';

  @override
  String get options_apiKey_remove_dialog_confirm => 'Verwijderen';

  @override
  String get options_apiKey_removed => 'API-sleutel verwijderd.';

  @override
  String get options_bugReport_title => 'Bugmeldingen';

  @override
  String get options_bugReport_subtitle =>
      'Bewaar een melding als tekstbestand om naar je leerkracht te sturen, of plaats ze rechtstreeks vanuit de app op GitHub — met de debuggegevens van deze sessie erbij.';

  @override
  String get options_bugReport_subtitle_standalone =>
      'Bewaar een melding als tekstbestand, of plaats ze rechtstreeks vanuit de app op GitHub — met de debuggegevens van deze sessie erbij.';

  @override
  String get options_bugReport_github_notConnected =>
      'Niet verbonden met GitHub.';

  @override
  String options_bugReport_github_connectedAs(String login) {
    return 'Verbonden met GitHub als $login.';
  }

  @override
  String get options_bugReport_github_connect_button => 'GitHub verbinden';

  @override
  String get options_bugReport_github_disconnect_button =>
      'Verbinding verbreken';

  @override
  String get options_bugReport_github_notConfigured =>
      'Deze build kan niet aanmelden bij GitHub: ze is gebouwd zonder GitHub OAuth-client-id. Een melding als bestand bewaren kan wel.';

  @override
  String options_bugReport_github_device_explainer(String repo) {
    return 'Typ deze code op GitHub zodat de app issues mag aanmaken op $repo. Er wordt niets bewaard tot je het goedkeurt.';
  }

  @override
  String options_bugReport_github_device_instruction(String url) {
    return 'Geef de code in op $url';
  }

  @override
  String get options_bugReport_github_device_waiting =>
      'Wachten tot je het goedkeurt op GitHub…';

  @override
  String get options_bugReport_github_device_openBrowser => 'GitHub openen';

  @override
  String get options_bugReport_github_device_copyCode => 'Code kopiëren';

  @override
  String get options_bugReport_github_device_codeCopied =>
      'Code naar het klembord gekopieerd.';

  @override
  String get options_bugReport_github_device_cancel => 'Annuleren';

  @override
  String options_bugReport_github_device_browserFailed(String url) {
    return 'Kon geen browser openen. Ga zelf naar $url.';
  }

  @override
  String get options_bugReport_github_device_expired =>
      'De code verliep voor ze werd goedgekeurd. Probeer opnieuw.';

  @override
  String get options_bugReport_github_device_denied =>
      'De aanvraag werd geweigerd op GitHub, er is niets verbonden.';

  @override
  String options_bugReport_github_connectFailed(String error) {
    return 'Verbinden mislukt: $error';
  }

  @override
  String get options_bugReport_report_button => 'Bug melden…';

  @override
  String get options_bugReport_dialog_title => 'Bug melden';

  @override
  String get options_bugReport_dialog_titleField => 'Titel';

  @override
  String get options_bugReport_dialog_titleRequired => 'Geef een titel op.';

  @override
  String get options_bugReport_dialog_descriptionField => 'Wat ging er mis?';

  @override
  String get options_bugReport_dialog_turnField => 'Debuggegevens bijvoegen';

  @override
  String options_bugReport_dialog_turnSession(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hele sessie ($count oefeningen)',
      one: 'Hele sessie (1 oefening)',
    );
    return '$_temp0';
  }

  @override
  String get options_bugReport_dialog_turnNone => 'Geen';

  @override
  String options_bugReport_dialog_turnLabel(int id, String type) {
    return '#$id $type';
  }

  @override
  String get options_bugReport_dialog_submit => 'Op GitHub plaatsen';

  @override
  String get options_bugReport_dialog_saveFile => 'Als bestand bewaren';

  @override
  String options_bugReport_posted(String url) {
    return 'Issue geplaatst: $url';
  }

  @override
  String options_bugReport_postFailed(String error) {
    return 'Plaatsen mislukt: $error';
  }

  @override
  String options_bugReport_saved(String path) {
    return 'Melding bewaard als $path. Stuur dit bestand naar je leerkracht.';
  }

  @override
  String options_bugReport_saved_standalone(String path) {
    return 'Melding bewaard als $path.';
  }

  @override
  String options_bugReport_saveFailed(String error) {
    return 'Bewaren mislukt: $error';
  }

  @override
  String get options_developer_title => 'Ontwikkelaarstools';

  @override
  String get options_developer_subtitle =>
      'Enkel zichtbaar in ontwikkelaarsbuilds.';

  @override
  String get options_developer_levelUp_button => 'Level-up-overlay tonen';

  @override
  String get options_developer_triggerQuestion_title => 'Vraag starten';

  @override
  String get options_developer_difficulty_label => 'Moeilijkheid:';

  @override
  String get options_developer_recentTurns_title => 'Recente beurten';

  @override
  String get options_developer_recentTurns_copyAll => 'Alles kopiëren';

  @override
  String options_developer_recentTurns_copied(int count) {
    return '$count beurten naar het klembord gekopieerd.';
  }

  @override
  String get options_developer_recentTurns_empty =>
      'Nog geen beurten opgenomen.';

  @override
  String options_developer_turnDetail_title(int id) {
    return 'Beurt #$id';
  }

  @override
  String get options_developer_turnDetail_close => 'Sluiten';

  @override
  String get options_answersKept_title => 'Je antwoorden';

  @override
  String get options_answersKept_text =>
      'Je vragen en antwoorden worden bewaard tot het einde van het schooljaar, zodat je leerkracht kan zien waar het vastloopt.';

  @override
  String get options_about_title => 'Over';

  @override
  String options_about_version(String version) {
    return 'Versie $version';
  }

  @override
  String get options_about_whatsNew => 'Wat is er nieuw';

  @override
  String get options_about_whatsNew_loading => 'Laden…';

  @override
  String options_about_whatsNew_failed(String error) {
    return 'De releasenotes konden niet geladen worden: $error';
  }

  @override
  String options_about_whatsNew_none(String version) {
    return 'Geen releasenotes voor versie $version.';
  }

  @override
  String get session_mode_explain => 'Uitleg';

  @override
  String get session_mode_practice => 'Oefenen';

  @override
  String get session_mode_playground => 'Playground';

  @override
  String topBar_greeting(String name) {
    return 'Hoi $name,';
  }

  @override
  String get topBar_subline_default => 'aan de slag';

  @override
  String topBar_subline_withTopic(String topic) {
    return 'aan de slag met $topic';
  }

  @override
  String get topBar_streak_days => 'dagen';

  @override
  String topBar_xp_level(int level) {
    return 'Level $level';
  }

  @override
  String topBar_difficulty_exercise(String difficulty) {
    return 'Deze oefening: $difficulty';
  }

  @override
  String topBar_difficulty_notchDrop(String difficulty) {
    return 'Deze oefening: $difficulty, een niveau lager voor dit leerdoel';
  }

  @override
  String topBar_difficulty_followUp(String difficulty) {
    return 'Vervolgvraag: $difficulty';
  }

  @override
  String topBar_difficulty_calibration(String difficulty) {
    return 'Je niveau: $difficulty';
  }

  @override
  String get auth_signIn_appBarTitle => 'Aanmelden';

  @override
  String get auth_signIn_prompt =>
      'Meld je aan met je school-Microsoft-account om verder te gaan.';

  @override
  String auth_signIn_errorPrefix(String error) {
    return 'Aanmelden mislukt: $error';
  }

  @override
  String get auth_signIn_button_idle => 'Aanmelden met schoolaccount';

  @override
  String get auth_signIn_button_busy => 'Bezig met aanmelden…';

  @override
  String get auth_localKey_appBarTitle => 'Geef je API-sleutel op';

  @override
  String get auth_localKey_explainer =>
      'Je account is nog niet goedgekeurd voor gebruik van de globale sleutel.\n\nJe kunt wachten tot je account is goedgekeurd, of je eigen OpenAI-API-sleutel opgeven om meteen verder te kunnen. Je sleutel wordt lokaal op dit toestel opgeslagen en alleen door deze app gebruikt.';

  @override
  String get auth_localKey_field_label => 'API-sleutel';

  @override
  String get auth_localKey_field_helper =>
      'We bewaren deze sleutel lokaal voor deze gebruiker op dit toestel.';

  @override
  String get auth_localKey_tooltip_showKey => 'Sleutel tonen';

  @override
  String get auth_localKey_tooltip_hideKey => 'Sleutel verbergen';

  @override
  String get auth_localKey_tooltip_paste => 'Plakken';

  @override
  String get auth_localKey_button_save => 'Sleutel opslaan';

  @override
  String get auth_localKey_validation_empty => 'Geef een API-sleutel op.';

  @override
  String get auth_localKey_saved => 'API-sleutel lokaal opgeslagen.';

  @override
  String auth_localKey_saveFailed(String error) {
    return 'Opslaan mislukt: $error';
  }

  @override
  String get auth_localKey_footnote =>
      'Opmerking: je kunt deze sleutel later wijzigen of verwijderen in Instellingen.';

  @override
  String get crash_title => 'Er ging iets mis';

  @override
  String get crash_errorMessage =>
      'De app liep tegen een fout aan. Ga terug en werk verder. Blijft het misgaan, sluit de app dan en start hem opnieuw.';

  @override
  String get crash_backButton => 'Terug naar de app';

  @override
  String get crash_resetButton => 'App resetten (rechten herstellen)';

  @override
  String get update_status_idle => 'Er is nog niet gecontroleerd op updates.';

  @override
  String get update_status_checking => 'Er wordt gecontroleerd op updates…';

  @override
  String get update_status_upToDate => 'Je hebt de nieuwste versie.';

  @override
  String update_status_available(String version) {
    return 'Versie $version is beschikbaar.';
  }

  @override
  String update_status_downloading(String version) {
    return 'Versie $version wordt gedownload…';
  }

  @override
  String update_status_applying(String version) {
    return 'Het installatieprogramma start. De app sluit zichzelf en komt terug als versie $version.';
  }

  @override
  String update_status_failed(String reason) {
    return 'De update is niet gelukt: $reason';
  }

  @override
  String get update_notice_checkFailed =>
      'Controleren op updates is mislukt — zie Opties → Over.';

  @override
  String get update_notice_dismiss => 'Sluiten';

  @override
  String get update_action_apply => 'Bijwerken';

  @override
  String update_action_applyVersion(String version) {
    return 'Bijwerken naar $version';
  }

  @override
  String get update_action_later => 'Later';

  @override
  String get update_action_check => 'Controleren op updates';

  @override
  String get update_required_title => 'Update vereist';

  @override
  String update_required_message(String local, String minimum) {
    return 'Deze versie van de app ($local) is ouder dan de versie die de school vereist ($minimum). Werk bij om verder te gaan.';
  }

  @override
  String get session_explain_placeholder_noSubgoal =>
      'Kies een subdoel in Leerpad om de uitleg te bekijken.';

  @override
  String get session_explain_loading => 'Lesinhoud laden…';

  @override
  String get session_explain_missingContent =>
      'Nog geen lesinhoud beschikbaar voor dit subdoel.';

  @override
  String get session_explain_translationMissing =>
      'Deze les is nog niet vertaald, dus je ziet de Nederlandse tekst.';

  @override
  String get session_explain_defaultPillLabel => 'Concept';

  @override
  String get session_explain_prev_button => 'Vorige';

  @override
  String get session_explain_next_button => 'Volgende';

  @override
  String session_explain_completeXp(int xp) {
    return '+$xp XP bij voltooien';
  }

  @override
  String get session_explain_tryItYourself => 'Probeer het zelf';

  @override
  String get session_playground_pill => 'playground';

  @override
  String get session_playground_subtitle => 'Geen doel — alleen jij en Python.';

  @override
  String get session_playground_open_button => 'Openen';

  @override
  String get session_playground_open_tooltip => 'Opgeslagen code openen';

  @override
  String get session_playground_save_button => 'Opslaan';

  @override
  String get session_playground_save_tooltip => 'Deze code opslaan';

  @override
  String get session_playground_dialog_cancel => 'Annuleren';

  @override
  String get session_playground_saveDialog_title => 'Code opslaan';

  @override
  String get session_playground_saveDialog_nameLabel => 'Bestandsnaam';

  @override
  String get session_playground_saveDialog_invalidName =>
      'Gebruik letters, cijfers, spaties, - of _ (max. 60 tekens).';

  @override
  String get session_playground_saveDialog_confirm => 'Opslaan';

  @override
  String session_playground_overwriteDialog_title(String name) {
    return '\"$name\" overschrijven?';
  }

  @override
  String get session_playground_overwriteDialog_message =>
      'Er bestaat al een bestand met deze naam.';

  @override
  String get session_playground_overwriteDialog_confirm => 'Overschrijven';

  @override
  String get session_playground_openDialog_title => 'Opgeslagen code openen';

  @override
  String get session_playground_openDialog_empty =>
      'Nog geen opgeslagen bestanden.';

  @override
  String get session_playground_openDialog_delete_tooltip => 'Verwijderen';

  @override
  String session_playground_openDialog_conflict(String names) {
    return 'Ook op een andere computer gewijzigd. De versie van deze computer is apart bewaard als: $names';
  }

  @override
  String session_playground_deleteDialog_title(String name) {
    return '\"$name\" verwijderen?';
  }

  @override
  String get session_playground_deleteDialog_message =>
      'Dit kan niet ongedaan gemaakt worden.';

  @override
  String get session_playground_deleteDialog_confirm => 'Verwijderen';

  @override
  String get session_playground_discardDialog_title =>
      'Huidige code vervangen?';

  @override
  String get session_playground_discardDialog_message =>
      'Je niet-opgeslagen wijzigingen gaan verloren.';

  @override
  String get session_playground_discardDialog_confirm => 'Vervangen';

  @override
  String session_playground_snack_saved(String name) {
    return 'Opgeslagen als \"$name\".';
  }

  @override
  String session_playground_snack_saveFailed(String error) {
    return 'Opslaan mislukt: $error';
  }

  @override
  String session_playground_snack_openFailed(String error) {
    return 'Openen mislukt: $error';
  }

  @override
  String session_playground_snack_tooLarge(int max) {
    return 'Deze code is te groot om op te slaan (meer dan $max KB).';
  }

  @override
  String session_playground_snack_tooManyFiles(int max) {
    return 'Je hebt al $max opgeslagen bestanden, dat is het maximum. Verwijder er eerst een.';
  }

  @override
  String get session_quiz_pill => 'Quizvraag';

  @override
  String get session_questionId_tooltip =>
      'De ID van deze vraag. Je leerkracht kan de vraag ermee terugvinden.';

  @override
  String get session_questionId_tooltip_standalone =>
      'De ID van deze vraag. Noem hem als je een fout in de vraag meldt.';

  @override
  String get questionId_copy_tooltip => 'Kopieer de ID';

  @override
  String get questionId_copied_tooltip => 'Gekopieerd';

  @override
  String get session_quiz_next_button => 'Volgende →';

  @override
  String get session_output_state_idle => 'Geen output';

  @override
  String get session_output_state_running => 'Aan het uitvoeren…';

  @override
  String get session_output_state_ok => 'Klaar';

  @override
  String session_output_state_error_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fouten',
      one: '1 fout',
    );
    return '$_temp0';
  }

  @override
  String get session_output_header_label => 'Output';

  @override
  String get session_output_emptyState_runHint =>
      'Druk op Run om je code uit te voeren.';

  @override
  String get session_output_meta_turtleWindow =>
      'Er staat een turtle-venster open. Sluit het, of druk op Stop, om de uitvoering te beëindigen.';

  @override
  String get session_output_meta_stopped => 'Gestopt.';

  @override
  String get session_runControls_tooltip_resetOutput => 'Output resetten';

  @override
  String get session_runControls_tooltip_askHint => 'Vraag een hint';

  @override
  String get session_runControls_tooltip_sendToTutor => 'Stuur naar tutor';

  @override
  String get session_runControls_chatMessage_needHint =>
      'Ik heb een hint nodig.';

  @override
  String get session_runControls_chatMessage_hereIsCode => 'Hier is mijn code.';

  @override
  String get session_runControls_button_run => 'Run';

  @override
  String get session_runControls_button_stop => 'Stop';

  @override
  String get reference_button_tooltip => 'Naslag';

  @override
  String get reference_title => 'Naslag';

  @override
  String get reference_close_tooltip => 'Naslag sluiten';

  @override
  String get reference_search_hint => 'Zoek: een naam of een woord';

  @override
  String get reference_search_clear_tooltip => 'Zoekopdracht wissen';

  @override
  String reference_noResults(String query) {
    return 'Niets gevonden voor \"$query\".';
  }

  @override
  String reference_lessonLink(String title) {
    return 'Les: $title';
  }

  @override
  String get reference_lesson_close_tooltip => 'Les sluiten';

  @override
  String get session_objectiveBanner_pill => 'Huidig doel';

  @override
  String get session_objectiveBanner_pillSelfChosen => 'Zelf gekozen';

  @override
  String session_objectiveBanner_summary(int mastered, int total) {
    return '$mastered van $total onderdelen beheerst';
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
      other: '$toGo juiste antwoorden',
      one: '1 juist antwoord',
    );
    return '$mastered van $total onderdelen beheerst, nog $_temp0';
  }

  @override
  String session_lo_toGo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Nog $count juiste antwoorden',
      one: 'Nog 1 juist antwoord',
    );
    return '$_temp0';
  }

  @override
  String get session_lo_mastered => 'Beheerst';

  @override
  String get session_lo_rose_notRight =>
      'Gestegen na een antwoord dat niet juist was.';

  @override
  String get session_lo_rose_followUp =>
      'Gestegen na je antwoord op de vervolgvraag.';

  @override
  String get session_lo_rightStillCounts =>
      'Je juiste antwoord op de oefening zelf blijft meetellen.';

  @override
  String get session_lo_rose_lowerLevel =>
      'Gestegen: je vragen zijn nu makkelijker, en daar telt een juist antwoord minder.';

  @override
  String get session_lo_rose_otherQuestion =>
      'Gestegen na een fout hierop in een vraag over iets anders.';

  @override
  String get session_lo_current => 'Je huidige oefening gaat hierover.';

  @override
  String get chat_tutorName => 'Tutor';

  @override
  String get chat_userName_you => 'Jij';

  @override
  String get chat_loading_thinking => 'Tutor denkt na…';

  @override
  String get chat_header_presence_online => 'online';

  @override
  String get chat_header_presence_helpsWith => ' · helpt je met ';

  @override
  String get chat_header_restart_tooltip => 'Sessie herstarten';

  @override
  String get chat_header_collapse_tooltip => 'Verberg chat';

  @override
  String get chat_panel_expand_tooltip => 'Toon chat';

  @override
  String get pasteGuard_blockedNotice =>
      'Plakken van buiten de app kan hier niet.';

  @override
  String get chat_composer_idle_hint => 'Typ je vraag of antwoord…';

  @override
  String get chat_composer_idle_pageHint => 'Stel een vraag over deze uitleg…';

  @override
  String get chat_composer_idle_kbd_send => 'verstuur';

  @override
  String get chat_composer_idle_kbd_newline => 'nieuwe regel';

  @override
  String get chat_composer_idle_tip_prefix => 'tip: typ ';

  @override
  String get chat_composer_idle_tip_suffix => ' om een hint te vragen';

  @override
  String get chat_composer_idle_hintMessage => 'Ik heb een hint nodig';

  @override
  String get chat_composer_thinking_label => 'Tutor denkt na…';

  @override
  String get chat_composer_continue_prompt => 'Klaar voor het volgende stuk?';

  @override
  String get chat_composer_continue_button => 'Ga verder';

  @override
  String get chat_composer_mcqDisabled_label =>
      'Klik op een antwoord hierboven';

  @override
  String get goals_header_title => 'Doelen';

  @override
  String get goals_action_export => 'Doelen exporteren';

  @override
  String get goals_action_import => 'Doelen importeren';

  @override
  String get goals_snack_noGoalsToExport => 'Geen doelen om te exporteren';

  @override
  String goals_snack_exportedTo(String path) {
    return 'Geëxporteerd naar $path';
  }

  @override
  String goals_snack_exportFailed(String error) {
    return 'Exporteren mislukt: $error';
  }

  @override
  String get goals_snack_fileEmpty => 'Bestand bevatte geen doelen';

  @override
  String goals_snack_addAborted(int count, String sample) {
    return 'Toevoegen afgebroken: $count id(\'s) bestaan al (bv. $sample). Gebruik Vervangen of verwijder eerst de duplicaten.';
  }

  @override
  String goals_snack_imported(int count) {
    return '$count doel(en) geïmporteerd';
  }

  @override
  String goals_snack_importedWithRemoved(int count, int removed) {
    return '$count doel(en) geïmporteerd ($removed verwijderd die niet in het bestand stonden)';
  }

  @override
  String goals_snack_importFailed(String error) {
    return 'Importeren mislukt: $error';
  }

  @override
  String get goals_snack_couldNotRead =>
      'Kon het geselecteerde bestand niet lezen';

  @override
  String get goals_snack_invalidFile => 'Ongeldig doelenbestand';

  @override
  String get goals_import_dialog_title => 'Doelen importeren';

  @override
  String goals_import_dialog_message(int rootCount, int total) {
    return 'Het bestand bevat $rootCount hoofd­doel(en) en $total node(s) in totaal.\n\n• Toevoegen: voeg toe met de id\'s uit het bestand. Stopt als er een id al bestaat.\n• Vervangen: werkt de overeenkomstige set(s) bij per id (bestaande lesinhoud-koppelingen blijven) en verwijdert enkel doelen binnen die sets die niet in het bestand staan. Andere sets blijven onaangeroerd.\n• Alles vervangen: verwijdert elk doel dat niet in het bestand staat, over alle sets heen.';
  }

  @override
  String get goals_import_action_cancel => 'Annuleer';

  @override
  String get goals_import_action_add => 'Toevoegen';

  @override
  String get goals_import_action_replace => 'Vervangen';

  @override
  String get goals_import_action_replaceAll => 'Alles vervangen';

  @override
  String get goals_import_action_continue => 'Ga verder';

  @override
  String get goals_import_unmatched_title => 'Geen overeenkomstige set';

  @override
  String goals_import_unmatched_message(String rootTitle) {
    return 'De set \"$rootTitle\" uit het bestand komt met geen enkele bestaande set overeen. Kies wat ermee moet gebeuren.';
  }

  @override
  String get goals_import_unmatched_addAsNew => 'Toevoegen als nieuwe set';

  @override
  String goals_import_unmatched_replaceOption(String rootTitle) {
    return 'Vervang \"$rootTitle\"';
  }

  @override
  String get goals_import_preview_title => 'Vervangen bevestigen';

  @override
  String goals_import_preview_replaceLine(
    String rootTitle,
    int count,
    int removed,
  ) {
    return 'Vervangt \"$rootTitle\" ($count doel(en) in bestand, $removed worden verwijderd)';
  }

  @override
  String goals_import_preview_newSetLine(String rootTitle) {
    return 'Voegt nieuwe set \"$rootTitle\" toe';
  }

  @override
  String get goals_import_previewAll_title => 'Alle sets vervangen';

  @override
  String goals_import_previewAll_message(int removed) {
    return 'Dit verwijdert elk doel dat niet in het bestand staat, over alle sets heen: $removed doel(en) worden verwijderd.';
  }

  @override
  String get goals_import_filePicker_title =>
      'Kies doelen-JSON om te importeren';

  @override
  String get goals_editor_title => 'Doel bewerken';

  @override
  String get goals_editor_tooltip_delete => 'Verwijderen';

  @override
  String get goals_editor_tooltip_close => 'Sluiten';

  @override
  String get goals_editor_field_title => 'Titel';

  @override
  String get goals_editor_untitled => 'Naamloos';

  @override
  String get goals_editor_field_description =>
      'Beschrijf dit doel voor de leerlingen.';

  @override
  String get goals_editor_switch_optional => 'Optioneel';

  @override
  String get goals_editor_switch_concept => 'Concept-doel';

  @override
  String get goals_editor_switch_concept_subtitle =>
      'Dit subdoel beheersen triggert de level-up-overlay.';

  @override
  String get goals_editor_teachingTips_label => 'Lestips';

  @override
  String get goals_editor_teachingTips_hint =>
      'Typ een lestip en druk op Enter';

  @override
  String get goals_editor_teachingTips_empty => 'Nog geen lestips.';

  @override
  String get goals_editor_teachingTips_add => 'Toevoegen';

  @override
  String get goals_editor_teachingTips_edit => 'Tip bewerken';

  @override
  String get goals_editor_teachingTips_delete => 'Tip verwijderen';

  @override
  String get goals_editor_teachingTips_save => 'Opslaan';

  @override
  String get goals_editor_teachingTips_cancel => 'Annuleer';

  @override
  String get goals_editor_lesinhoud_label => 'Lesinhoud';

  @override
  String get goals_editor_lesinhoud_linked => 'Lesinhoud gekoppeld';

  @override
  String get goals_editor_lesinhoud_none => '(geen lesinhoud)';

  @override
  String get goals_editor_lesinhoud_edit => 'Bewerken';

  @override
  String get goals_editor_lesinhoud_create => 'Maken';

  @override
  String goals_editor_translation_none(String language) {
    return 'Dit doel heeft nog geen vertaling ($language). Wie de app in die taal gebruikt, ziet de Nederlandse titel en beschrijving.';
  }

  @override
  String goals_editor_translation_stale(String language) {
    return 'Verouderd: de Nederlandse titel of beschrijving is gewijzigd nadat deze vertaling ($language) gemaakt werd. Werk ze bij en sla ze opnieuw op.';
  }

  @override
  String get goals_editor_translation_save => 'Vertaling opslaan';

  @override
  String goals_editor_translation_saved(String language) {
    return 'Vertaling ($language) opgeslagen';
  }

  @override
  String goals_editor_language_discard_message(String language, String target) {
    return 'De titel en beschrijving ($language) hebben wijzigingen die nog niet opgeslagen zijn. Wisselen naar $target gooit ze weg.';
  }

  @override
  String get goals_editor_switch_allowChains => 'Kettingvragen';

  @override
  String get goals_editor_switch_allowChains_subtitle =>
      'In dit subdoel mag de tutor een vervolgvraag op een vervolgvraag stellen.';

  @override
  String get goals_editor_objectives_label => 'Leerdoelen';

  @override
  String get goals_editor_objectives_empty =>
      'Dit subdoel heeft geen leerdoelen.';

  @override
  String get goals_editor_objectives_note =>
      'De id ligt vast: de voortgang van leerlingen hangt eraan. Leerdoelen toevoegen, verwijderen of herschikken doe je in de JSON van het doel.';

  @override
  String get goals_editor_objectives_save => 'Leerdoelen opslaan';

  @override
  String get goals_editor_objectives_saved =>
      'Leerdoelen opgeslagen. Pas ook de JSON van het doel aan: een vervang-import overschrijft wat je hier wijzigde.';

  @override
  String goals_editor_objectives_translation_saved(String language) {
    return 'Leerdoelen ($language) opgeslagen';
  }

  @override
  String get goals_editor_objective_statement => 'Tekst';

  @override
  String get goals_editor_objective_statement_empty =>
      'Een leerdoel heeft een tekst nodig.';

  @override
  String get goals_editor_objective_kind => 'Soort';

  @override
  String get goals_editor_objective_kind_recall => 'Kennen';

  @override
  String get goals_editor_objective_kind_apply => 'Toepassen';

  @override
  String get goals_editor_objective_kind_predict => 'Voorspellen';

  @override
  String get goals_editor_objective_kind_reason => 'Redeneren';

  @override
  String get goals_editor_objective_weight => 'Gewicht';

  @override
  String get goals_editor_objective_weight_invalid =>
      'Het gewicht is een getal boven 0.';

  @override
  String goals_editor_objective_translation_none(String language) {
    return 'Nog geen vertaling ($language).';
  }

  @override
  String goals_editor_objective_translation_stale(String statement) {
    return 'Verouderd. De Nederlandse tekst is nu: $statement';
  }

  @override
  String get goals_editor_objective_translation_confirm => 'Klopt nog';

  @override
  String goals_editor_language_discard_message_objectives(
    String language,
    String target,
  ) {
    return 'De teksten ($language), ook die van de leerdoelen, hebben wijzigingen die nog niet opgeslagen zijn. Wisselen naar $target gooit ze weg.';
  }

  @override
  String get goals_editor_delete_dialog_title => 'Doel verwijderen';

  @override
  String goals_editor_delete_dialog_message_single(String title) {
    return '\"$title\" verwijderen?';
  }

  @override
  String goals_editor_delete_dialog_message_withDescendants(
    String title,
    int count,
  ) {
    return '\"$title\" en zijn $count subdoel(en) verwijderen?';
  }

  @override
  String get goals_editor_delete_action_cancel => 'Annuleer';

  @override
  String get goals_editor_delete_action_confirm => 'Verwijderen';

  @override
  String goals_editor_deleted_single(String title) {
    return '\"$title\" verwijderd.';
  }

  @override
  String goals_editor_deleted_withDescendants(String title, int count) {
    return '\"$title\" verwijderd (+$count).';
  }

  @override
  String goals_pane_error(String error) {
    return 'Fout: $error';
  }

  @override
  String get goals_pane_noData => 'Geen gegevens';

  @override
  String goals_pane_reordered(String title) {
    return 'Volgorde van \"$title\" gewijzigd.';
  }

  @override
  String get goals_childPane_empty_pickRoot =>
      'Kies een hoofddoel om de subdoelen te zien.';

  @override
  String get goals_childPane_addHint => 'Subdoel toevoegen… (Enter)';

  @override
  String get goals_childPane_empty_addOne =>
      'Nog geen subdoelen. Voeg er hierboven een toe.';

  @override
  String get goals_rootPane_addHint => 'Hoofddoel toevoegen… (Enter)';

  @override
  String get goals_rootPane_empty_addOne =>
      'Nog geen doelen. Voeg er hierboven een toe.';

  @override
  String get goals_parentField_label => 'Bovenliggend doel';

  @override
  String get goals_parentField_noParent => '(geen bovenliggend doel)';

  @override
  String goals_parentField_loadFailed(String error) {
    return 'Bovenliggende doelen laden mislukt: $error';
  }

  @override
  String goals_editorPanel_loadError(String error) {
    return 'Documenten laden mislukt: $error';
  }

  @override
  String get goals_editorPanel_noGoalSelected => 'Geen doel geselecteerd.';

  @override
  String get lesson_toolbar_title => 'Lesinhoud';

  @override
  String get lesson_toolbar_upload => 'Upload .html';

  @override
  String get lesson_toolbar_save => 'Opslaan';

  @override
  String get lesson_toolbar_save_dirty => 'Opslaan *';

  @override
  String get lesson_snack_saved => 'Opgeslagen';

  @override
  String get lesson_snack_couldNotRead => 'Kon bestand niet lezen.';

  @override
  String lesson_loadError(String error) {
    return 'Fout bij laden: $error';
  }

  @override
  String get lesson_unlink_dialog_title => 'Lesinhoud loskoppelen?';

  @override
  String get lesson_unlink_dialog_message =>
      'Het content-document blijft bestaan, maar dit subdoel verwijst er niet meer naar.';

  @override
  String get lesson_unlink_dialog_cancel => 'Annuleren';

  @override
  String get lesson_unlink_dialog_confirm => 'Loskoppelen';

  @override
  String get lesson_editor_empty_pickSubgoal =>
      'Kies een subdoel om de lesinhoud te bewerken.';

  @override
  String get lesson_editor_field_title => 'Titel';

  @override
  String get lesson_editor_button_unlink => 'Loskoppelen';

  @override
  String get lesson_preview_empty =>
      'Voorbeeld verschijnt hier zodra je HTML toevoegt.';

  @override
  String get lesson_subgoal_noContent => '(geen lesinhoud)';

  @override
  String get lesson_orphans_header => 'Verweesde lesinhoud';

  @override
  String get lesson_orphans_hint =>
      'Aan geen enkel subdoel gekoppeld. Klik om opnieuw te koppelen.';

  @override
  String get lesson_reassign_dialog_title => 'Lesinhoud opnieuw koppelen';

  @override
  String lesson_reassign_dialog_message(String title) {
    return 'Kies het subdoel waar \"$title\" bij hoort.';
  }

  @override
  String get lesson_reassign_dialog_cancel => 'Annuleren';

  @override
  String get lesson_reassign_dialog_noSubgoals =>
      'Er zijn geen subdoelen om aan te koppelen.';

  @override
  String get lesson_reassign_overwrite_title =>
      'Bestaande lesinhoud vervangen?';

  @override
  String lesson_reassign_overwrite_message(String target, String title) {
    return '\"$target\" heeft al lesinhoud. Die wordt vervangen door \"$title\".';
  }

  @override
  String get lesson_reassign_overwrite_cancel => 'Annuleren';

  @override
  String get lesson_reassign_overwrite_confirm => 'Vervangen';

  @override
  String lesson_snack_reassigned(String target) {
    return 'Lesinhoud gekoppeld aan \"$target\".';
  }

  @override
  String get lesson_run_output_label => 'Uitvoer';

  @override
  String get lesson_run_button => 'Uitvoeren';

  @override
  String get lesson_run_running => 'Aan het uitvoeren…';

  @override
  String get lesson_run_unavailable =>
      'Het voorbeeld kan alleen in de app worden uitgevoerd.';

  @override
  String lesson_translation_none(String language) {
    return 'Deze les heeft nog geen vertaling ($language). Wie de app in die taal gebruikt, ziet de Nederlandse les.';
  }

  @override
  String lesson_translation_stale(String language) {
    return 'Verouderd: de Nederlandse les is gewijzigd nadat deze vertaling ($language) gemaakt werd. Werk ze bij en sla ze opnieuw op.';
  }

  @override
  String get lesson_translation_needsSource =>
      'Dit subdoel heeft nog geen Nederlandse les. Schrijf de Nederlandse les en sla ze eerst op: vertalingen worden daarvan gemaakt.';

  @override
  String get lesson_translation_containerMissing =>
      'Vertalingen kunnen nog niet opgeslagen worden: de Cosmos-container `translations` bestaat niet. Maak hem aan met partitiesleutel `/language` (README, stap 3).';

  @override
  String lesson_translation_writeFailed(String error) {
    return 'De vertaling kon niet weggeschreven worden: $error';
  }

  @override
  String get lesson_editor_button_deleteTranslation => 'Vertaling verwijderen';

  @override
  String lesson_deleteTranslation_dialog_title(String language) {
    return 'Vertaling ($language) verwijderen?';
  }

  @override
  String lesson_deleteTranslation_dialog_message(String language) {
    return 'Alleen de vertaling ($language) wordt verwijderd; de Nederlandse les blijft zoals ze is. Wie de app in die taal gebruikt, ziet de Nederlandse les tot er een nieuwe vertaling is.';
  }

  @override
  String get lesson_deleteTranslation_dialog_cancel => 'Annuleren';

  @override
  String get lesson_deleteTranslation_dialog_confirm => 'Verwijderen';

  @override
  String lesson_snack_translationDeleted(String language) {
    return 'Vertaling ($language) verwijderd';
  }

  @override
  String get lesson_language_discard_title =>
      'Niet-opgeslagen wijzigingen weggooien?';

  @override
  String lesson_language_discard_message(String language, String target) {
    return 'De les ($language) heeft wijzigingen die nog niet opgeslagen zijn. Wisselen naar $target gooit ze weg.';
  }

  @override
  String get lesson_language_discard_cancel => 'Verder bewerken';

  @override
  String get lesson_language_discard_confirm => 'Weggooien en wisselen';

  @override
  String get lesson_upload_langMismatch_title =>
      'Dit bestand is in een andere taal';

  @override
  String lesson_upload_langMismatch_message(
    String fileLanguage,
    String code,
    String language,
  ) {
    return 'Het bestand is gemarkeerd als $fileLanguage (lang=\"$code\"), maar je bewerkt nu de les voor $language. Toch in deze les zetten?';
  }

  @override
  String get lesson_upload_langMismatch_cancel => 'Annuleren';

  @override
  String get lesson_upload_langMismatch_confirm => 'Toch uploaden';

  @override
  String translation_language_source(String language) {
    return '$language (brontaal)';
  }

  @override
  String translation_status_current(String language) {
    return 'Vertaling $language: bijgewerkt';
  }

  @override
  String translation_status_stale(String language) {
    return 'Vertaling $language: verouderd, de Nederlandse tekst is gewijzigd na de vertaling';
  }

  @override
  String get instructions_toolbar_title => 'Instructies';

  @override
  String get instructions_toolbar_tooltip_new => 'Nieuw document';

  @override
  String get instructions_toolbar_tooltip_delete => 'Document verwijderen';

  @override
  String get instructions_toolbar_tooltip_export =>
      'Alles exporteren naar Markdown';

  @override
  String get instructions_toolbar_tooltip_import => 'Importeren uit Markdown';

  @override
  String get instructions_toolbar_save => 'Opslaan';

  @override
  String get instructions_toolbar_save_dirty => 'Opslaan *';

  @override
  String get instructions_dialog_common_cancel => 'Annuleer';

  @override
  String get instructions_dialog_common_ok => 'OK';

  @override
  String get instructions_dialog_common_delete => 'Verwijderen';

  @override
  String get instructions_dialog_common_add => 'Toevoegen';

  @override
  String get instructions_dialog_common_replace => 'Vervangen';

  @override
  String get instructions_dialog_newDoc_title => 'Nieuw document';

  @override
  String get instructions_dialog_newDoc_label =>
      'Document-id (bv. system_prompt)';

  @override
  String get instructions_dialog_renameDoc_title => 'Document hernoemen';

  @override
  String get instructions_dialog_renameDoc_label => 'Nieuwe document-id';

  @override
  String get instructions_dialog_renameSection_title => 'Sectie hernoemen';

  @override
  String get instructions_dialog_renameSection_label => 'Nieuwe sectie-sleutel';

  @override
  String get instructions_dialog_addSection_title => 'Sectie toevoegen';

  @override
  String get instructions_dialog_addSection_label =>
      'Sectie-sleutel (bv. current_context)';

  @override
  String instructions_confirm_deleteDoc_title(String id) {
    return '\"$id\" verwijderen?';
  }

  @override
  String get instructions_confirm_deleteDoc_body =>
      'Dit verwijdert het document definitief.';

  @override
  String instructions_confirm_deleteSection_title(String key) {
    return '\"$key\" verwijderen?';
  }

  @override
  String get instructions_confirm_deleteSection_body =>
      'Dit verwijdert de sectie uit het document.';

  @override
  String get instructions_import_dialog_title => 'Instructies importeren';

  @override
  String instructions_import_dialog_message(int docCount) {
    return 'Het bestand bevat $docCount document(en).\n\n• Toevoegen: voegt alleen secties toe die nog niet bestaan; bestaande waarden blijven.\n• Vervangen: overschrijft secties van elk geïmporteerd document met de inhoud uit het bestand. Documenten die niet in het bestand staan, blijven ongewijzigd.';
  }

  @override
  String get instructions_filePicker_title =>
      'Kies Markdown-bestand om te importeren';

  @override
  String get instructions_snack_documentDeleted => 'Document verwijderd';

  @override
  String get instructions_snack_saved => 'Opgeslagen';

  @override
  String instructions_snack_sectionExists(String key) {
    return 'Sectie \"$key\" bestaat al';
  }

  @override
  String instructions_snack_sectionExistsRename(String key) {
    return 'Er bestaat al een sectie met de naam \"$key\"';
  }

  @override
  String instructions_snack_renamed(String target) {
    return 'Hernoemd naar \"$target\"';
  }

  @override
  String get instructions_snack_noDocsToExport =>
      'Geen documenten om te exporteren';

  @override
  String instructions_snack_exportedTo(String path) {
    return 'Geëxporteerd naar $path';
  }

  @override
  String instructions_snack_exportFailed(String error) {
    return 'Exporteren mislukt: $error';
  }

  @override
  String get instructions_snack_noDocsInFile =>
      'Geen documenten gevonden in het bestand';

  @override
  String instructions_snack_importFailed(String error) {
    return 'Importeren mislukt: $error';
  }

  @override
  String get instructions_snack_couldNotRead =>
      'Kon het geselecteerde bestand niet lezen';

  @override
  String get instructions_snack_replace_nothing =>
      'Niets gewijzigd (bestand kwam overeen met bestaande inhoud)';

  @override
  String get instructions_snack_add_nothing =>
      'Niets geïmporteerd (alle secties bestonden al)';

  @override
  String instructions_snack_imported_prefix(int count) {
    return '$count sectie(s) geïmporteerd';
  }

  @override
  String instructions_snack_stats_newDocs(int count) {
    return '$count nieuwe document(en)';
  }

  @override
  String instructions_snack_stats_updated(int count) {
    return '$count bijgewerkt';
  }

  @override
  String instructions_snack_stats_replaced(int count) {
    return '$count vervangen';
  }

  @override
  String instructions_snack_stats_addedSections(int count) {
    return '$count toegevoegde sectie(s)';
  }

  @override
  String instructions_snack_stats_replacedSections(int count) {
    return '$count vervangen sectie(s)';
  }

  @override
  String instructions_body_loadError(String error) {
    return 'Documenten laden mislukt: $error';
  }

  @override
  String get instructions_sectionsList_add => 'Sectie toevoegen';

  @override
  String get instructions_sectionsList_delete => 'Verwijderen';

  @override
  String get instructions_docList_header => 'Documenten';

  @override
  String get instructions_docHeader_noDoc => 'Geen document geselecteerd';

  @override
  String get instructions_docHeader_renameTooltip => 'Document hernoemen';

  @override
  String get instructions_sectionHeader_noSection => 'Geen sectie geselecteerd';

  @override
  String get instructions_sectionHeader_renameTooltip => 'Sectie hernoemen';

  @override
  String get accounts_page_title => 'Studenten';

  @override
  String get accounts_page_subtitle =>
      'Beheer accounts en volg de voortgang van je studenten.';

  @override
  String accounts_loadError(String error) {
    return 'Accounts laden mislukt:\n$error';
  }

  @override
  String get accounts_search_hint => 'Zoek op naam of e-mail…';

  @override
  String accounts_pageSize_label(int n) {
    return '$n per pagina';
  }

  @override
  String get accounts_classFilter_all => 'Alle klassen';

  @override
  String get accounts_classFilter_none => 'Geen klas';

  @override
  String get accounts_trajectFilter_all => 'Alle trajecten';

  @override
  String get accounts_column_email => 'E-MAIL';

  @override
  String get accounts_column_name => 'NAAM';

  @override
  String get accounts_column_class => 'KLAS';

  @override
  String get accounts_column_traject => 'TRAJECT';

  @override
  String get accounts_column_streak => 'STREAK';

  @override
  String get accounts_column_currentGoal => 'HUIDIG DOEL';

  @override
  String get accounts_column_progress => 'VOORTGANG';

  @override
  String get accounts_column_status => 'STATUS';

  @override
  String get accounts_column_key => 'SLEUTEL';

  @override
  String get accounts_column_actions => 'ACTIES';

  @override
  String accounts_email_lastActive(String ts) {
    return 'laatst actief: $ts';
  }

  @override
  String get accounts_tooltip_deleteAccount => 'Account verwijderen';

  @override
  String get accounts_tooltip_firstPage => 'Eerste pagina';

  @override
  String get accounts_tooltip_previousPage => 'Vorige pagina';

  @override
  String get accounts_tooltip_nextPage => 'Volgende pagina';

  @override
  String get accounts_tooltip_lastPage => 'Laatste pagina';

  @override
  String accounts_pagination_showing(int start, int end, int total) {
    return '$start–$end van $total weergegeven';
  }

  @override
  String accounts_pagination_pageOf(int page, int total) {
    return 'Pagina $page / $total';
  }

  @override
  String get accounts_delete_dialog_title => 'Account verwijderen';

  @override
  String accounts_delete_dialog_message(String email) {
    return 'Dit verwijdert het accountprofiel voor:\n\n$email\n\nDit verwijdert de gebruiker NIET uit de schoolaccount-directory. Doorgaan?';
  }

  @override
  String get accounts_delete_dialog_cancel => 'Annuleer';

  @override
  String get accounts_delete_dialog_confirm => 'Verwijderen';

  @override
  String accounts_delete_success(String email) {
    return 'Account verwijderd: $email';
  }

  @override
  String accounts_delete_failed(String error) {
    return 'Verwijderen mislukt: $error';
  }

  @override
  String get accounts_class_dialog_title => 'Klas toewijzen';

  @override
  String get accounts_class_choice_hint => 'Kies een klas';

  @override
  String get accounts_class_choice_none => 'Geen klas';

  @override
  String get accounts_class_choice_noClasses =>
      'Er zijn nog geen klassen. Voeg ze toe bij Klassen.';

  @override
  String get accounts_class_choice_unlisted =>
      'Staat niet in de lijst met klassen.';

  @override
  String get accounts_class_unlisted_tooltip =>
      'Deze klas staat niet in de lijst met klassen. Voeg ze toe bij Klassen, of kies een klas uit de lijst.';

  @override
  String get accounts_class_dialog_cancel => 'Annuleer';

  @override
  String get accounts_class_dialog_save => 'Opslaan';

  @override
  String accounts_class_saveFailed(String error) {
    return 'Klas opslaan mislukt: $error';
  }

  @override
  String accounts_bulk_selectedCount(int count) {
    return '$count geselecteerd';
  }

  @override
  String get accounts_bulk_assignClass => 'Klas toewijzen';

  @override
  String get accounts_bulk_clearSelection => 'Selectie wissen';

  @override
  String accounts_bulk_assignSuccess(int count) {
    return 'Klas bijgewerkt voor $count leerlingen';
  }

  @override
  String get accounts_status_tooltip_active => 'Recent vooruitgang geboekt.';

  @override
  String get accounts_status_tooltip_idle =>
      'Geen vooruitgang in de laatste 7 dagen.';

  @override
  String get accounts_badge_unackTooltip => 'Onbevestigde signaaleventjes';

  @override
  String get accounts_usage_title => 'Tokengebruik per klas';

  @override
  String accounts_usage_summary(String tokens) {
    return '$tokens tokens in de laatste 30 dagen';
  }

  @override
  String get accounts_usage_subtitle =>
      'Wat de oproepen van de tutor naar het AI-model verbruikten voor de beoordeelde oefeningen van je leerlingen. Invoer telt de tokens uit de cache niet mee.';

  @override
  String get accounts_usage_last7 => 'Laatste 7 dagen';

  @override
  String get accounts_usage_last30 => 'Laatste 30 dagen';

  @override
  String get accounts_usage_class => 'KLAS';

  @override
  String get accounts_usage_input => 'INVOER';

  @override
  String get accounts_usage_cached => 'GECACHET';

  @override
  String get accounts_usage_output => 'UITVOER';

  @override
  String get accounts_usage_empty =>
      'Geen tokengebruik in de laatste 30 dagen.';

  @override
  String accounts_usage_loadError(String error) {
    return 'Tokengebruik kon niet geladen worden: $error';
  }

  @override
  String get drawer_close_tooltip => 'Sluiten';

  @override
  String get drawer_section_goals => 'Doelen';

  @override
  String drawer_statusSummary_active_with_goal(String title) {
    return 'Recent actief op \"$title\".';
  }

  @override
  String get drawer_statusSummary_active_noGoal => 'Recent actief.';

  @override
  String get drawer_statusSummary_idle => 'Geen recente activiteit.';

  @override
  String get drawer_signals_title => 'Signaaleventjes';

  @override
  String get drawer_signals_button_busy => 'Bezig…';

  @override
  String drawer_signals_button_acknowledge(int count) {
    return 'Bevestigen ($count)';
  }

  @override
  String get drawer_signals_empty => 'Geen events';

  @override
  String drawer_signals_ackFailed(String error) {
    return 'Bevestigen faalde: $error';
  }

  @override
  String get drawer_signals_kind_stuckLoAdvance =>
      'Vastgelopen LO bij overgang';

  @override
  String get drawer_signals_kind_singleLoDeadlock => 'Single-LO impasse';

  @override
  String get drawer_signals_kind_repeatedDemotions => 'Herhaalde demotion';

  @override
  String get drawer_signals_kind_sustainedLlmFailure => 'Aanhoudende LLM-fout';

  @override
  String get drawer_signals_kind_cascadeHalt => 'Cascade-halt (audit)';

  @override
  String get drawer_signals_kind_emptyObjectivesBlock =>
      'Subdoel zonder LO\'s (audit)';

  @override
  String get drawer_signals_kind_subgoalDeletedRedirect =>
      'Subdoel verwijderd (audit)';

  @override
  String get drawer_signals_kind_targetSignalLost =>
      'Oordeel op het gevraagde leerdoel verloren';

  @override
  String drawer_signals_targetSignalLost_run_detail(int count, String lo) {
    return '$count vragen op rij zonder oordeel op het leerdoel dat ze vroegen, de laatste op $lo';
  }

  @override
  String get drawer_signals_kind_noProgress => 'Loopt vast';

  @override
  String drawer_signals_noProgress_detail(
    String subgoal,
    String since,
    int minutes,
    int notRight,
    int answers,
  ) {
    return '$subgoal sinds $since ($minutes min): $notRight van de laatste $answers antwoorden niet juist';
  }

  @override
  String drawer_signals_noProgress_mostAsked(String lo, String mean) {
    return 'meest gevraagd: $lo (μ $mean)';
  }

  @override
  String get drawer_signals_kind_provenanceGap =>
      'De les spreekt het thuiswerk tegen';

  @override
  String drawer_signals_provenanceGap_detail(
    String lo,
    int homePositive,
    int homeSignals,
    int supervisedPositive,
    int supervisedSignals,
    int days,
  ) {
    return '$lo: thuis $homePositive van $homeSignals positief, in de les daarna $supervisedPositive van $supervisedSignals (laatste $days dagen)';
  }

  @override
  String get drawer_signals_kind_questionFlawed => 'Vraag met een fout';

  @override
  String drawer_signals_questionFlawed_detail(String id) {
    return 'vraag $id: wat niet juist was, telde niet';
  }

  @override
  String drawer_signals_questionFlawed_followUp_detail(String id) {
    return 'gezien in een vervolgvraag op vraag $id: die vraag telde wel, kijk ze na';
  }

  @override
  String get drawer_statusReports_title => 'Statusrapporten';

  @override
  String get drawer_statusReports_loadError =>
      'Kon de statusrapporten niet laden.';

  @override
  String get drawer_statusReports_empty => 'Nog geen statusrapporten.';

  @override
  String get drawer_history_title => 'Voortgang in de tijd';

  @override
  String get drawer_history_loadError => 'Kon de geschiedenis niet laden.';

  @override
  String get drawer_history_empty => 'Nog geen geschiedenis.';

  @override
  String get drawer_history_card_empty => 'Nog geen geschiedenis';

  @override
  String get drawer_history_legend_average => 'gemiddelde';

  @override
  String get progress_loadError => 'Kon de doelen niet laden.';

  @override
  String get progress_empty => 'Er zijn nog geen doelen beschikbaar.';

  @override
  String get leerpad_header_title => 'Leerpad';

  @override
  String get leerpad_header_subtitle_default => 'Python — beginnersreis';

  @override
  String get leerpad_card_completed => 'voltooid';

  @override
  String get leerpad_card_button_continue => 'Verder';

  @override
  String get leerpad_child_button_finish => 'Afmaken';

  @override
  String get leerpad_child_button_review => 'Herhalen';

  @override
  String get leerpad_child_button_practise => 'Oefenen';

  @override
  String get leerpad_child_button_tooltip =>
      'Oefeningen over dit subdoel. Met Verder ga je terug naar je huidige doel.';

  @override
  String get leerpad_child_practising => 'nu bezig';

  @override
  String get leerpad_child_button_start => 'Hier starten';

  @override
  String get leerpad_child_button_start_tooltip =>
      'Oefen nu op dit subdoel. Is het klaar, dan ga je verder met het volgende.';

  @override
  String get leerpad_card_button_showSubgoals => 'Toon subdoelen';

  @override
  String get leerpad_card_button_hideSubgoals => 'Verberg subdoelen';

  @override
  String get leerpad_choice_failed =>
      'Je keuze is niet bewaard. Kijk je internet na en probeer het opnieuw.';

  @override
  String leerpad_child_demonstrated(int demonstrated, int total) {
    return '$demonstrated van $total aangetoond';
  }

  @override
  String get leerpad_objective_demonstrated => 'aangetoond';

  @override
  String get leerpad_objective_notYetDemonstrated => 'nog niet aangetoond';

  @override
  String get leerpad_objective_optional => 'optioneel';

  @override
  String get goalTile_button_faster => 'Ga sneller';

  @override
  String get goalTile_button_workOn => 'Werk hieraan';

  @override
  String get common_undo => 'Ongedaan maken';

  @override
  String get crash_permissionDenied =>
      'Geen toegang bij het lezen van gegevens.';

  @override
  String get auth_browser_signedIn_title => 'Aangemeld';

  @override
  String get auth_browser_signedIn_body =>
      'Je kunt dit tabblad sluiten en teruggaan naar de app.';

  @override
  String get auth_browser_failed_title => 'Aanmelden mislukt';

  @override
  String get auth_browser_failed_noCode => 'Geen autorisatiecode ontvangen.';

  @override
  String get auth_browser_failed_stateMismatch =>
      'State komt niet overeen — mogelijk CSRF, probeer het opnieuw.';

  @override
  String levelUp_caption(int xp) {
    return '+$xp XP · CONCEPT ONTGRENDELD';
  }

  @override
  String levelUp_caption_oefening(int xp) {
    return '+$xp XP · OEFENING GEMAAKT';
  }

  @override
  String levelUp_level(int level) {
    return 'Level $level';
  }

  @override
  String get levelUp_subtitle_generic =>
      'Je hebt het volgende concept onder de knie.';

  @override
  String levelUp_subtitle_concept(String concept) {
    return 'Je hebt $concept onder de knie.';
  }

  @override
  String levelUp_subtitle_oefeningen(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Je hebt al $count oefeningen gemaakt.',
      one: 'Je hebt al 1 oefening gemaakt.',
    );
    return '$_temp0';
  }

  @override
  String get levelUp_button_continue => 'Verder leren';

  @override
  String get splash_title => 'Doel bereikt!';

  @override
  String get splash_phrase_01 =>
      'LEGENDARISCH! Je code zal eeuwenlang worden bezongen!';

  @override
  String get splash_phrase_02 => 'Wauw! Zelfs je toetsenbord klapt voor je!';

  @override
  String get splash_phrase_03 => 'Kijk uit, de AI wordt jaloers op je!';

  @override
  String get splash_phrase_04 => 'Je hebt zojuist de informaticagod ontroerd.';

  @override
  String get splash_phrase_05 =>
      'BAM! Nog één overwinning voor de Hall of Fame!';

  @override
  String get splash_phrase_06 =>
      'Je toetsen maken rook — zo snel programmeer jij!';

  @override
  String get splash_phrase_07 =>
      'Briljant! Zelfs Stack Overflow heeft geen woorden.';

  @override
  String get splash_phrase_08 => 'De bugpolitie heeft vandaag verloren!';

  @override
  String get splash_phrase_09 =>
      'Wat een meesterwerk! Rembrandt, maar dan in Python.';

  @override
  String get splash_phrase_10 =>
      'Je hebt net het internet verbeterd. Graag gedaan!';

  @override
  String get splash_phrase_11 =>
      'Overheid belt: ze willen je algoritme aankopen.';

  @override
  String get splash_phrase_12 =>
      'Applaus! De bits en bytes staan recht voor je!';

  @override
  String get splash_phrase_13 => 'De compiler glimlacht. Dat gebeurt zelden.';

  @override
  String get splash_phrase_14 =>
      'Je code is zo zuiver dat je er door kan kijken.';

  @override
  String get splash_phrase_15 =>
      'De matrix heeft je opgemerkt… en knikt goedkeurend.';

  @override
  String get splash_phrase_16 => 'De muis fluistert: \'ik ben niet waardig\'.';

  @override
  String get splash_phrase_17 =>
      'Zelfs je laptop wil nu een handtekening van je.';

  @override
  String get splash_phrase_18 => 'Een nieuw record! De pixels juichen!';

  @override
  String get splash_phrase_19 =>
      'Je hebt de grenzen van menselijk begrip overschreden.';

  @override
  String get splash_phrase_20 => 'Wiskundigen huilen van ontroering.';

  @override
  String get splash_phrase_21 =>
      'Python zelf fluistert: \'thank you, master\'.';

  @override
  String get splash_phrase_22 => 'Dit is geen succes meer. Dit is folklore.';

  @override
  String get splash_phrase_23 =>
      'NASA belt: \'kun je bij ons komen debuggen?\'';

  @override
  String get splash_phrase_24 =>
      'De AI-tutor heeft besloten jou voortaan te tutoren.';

  @override
  String get splash_phrase_25 =>
      'Stop! Je bent te goed. Geef de rest een kans.';

  @override
  String get chat_role_explanation => 'uitleg';

  @override
  String get chat_role_example => 'voorbeeld';

  @override
  String get chat_role_question => 'denkvraag';

  @override
  String get chat_role_correct => 'goed';

  @override
  String get session_writeCode_template => '# Schrijf hier je code';

  @override
  String get session_questionFiles_label => 'Bestanden';

  @override
  String session_questionFiles_tooltip_show(String name) {
    return 'Toon $name';
  }

  @override
  String session_questionFiles_tooltip_hide(String name) {
    return 'Verberg $name';
  }

  @override
  String get difficulty_easy => 'makkelijk';

  @override
  String get difficulty_medium => 'gemiddeld';

  @override
  String get difficulty_hard => 'moeilijk';

  @override
  String chat_notice_tutorFailed(String detail) {
    return 'Er ging iets mis bij de tutor: $detail';
  }

  @override
  String chat_notice_sessionStartFailed(String detail) {
    return 'De sessie kon niet starten: $detail';
  }

  @override
  String get chat_notice_databaseUnavailable =>
      'De verbinding met de database is even weg. Probeer het zo opnieuw.';

  @override
  String get chat_notice_tutorTimeout => 'De tutor reageerde niet op tijd.';

  @override
  String get chat_notice_tutorUnreachable => 'Geen verbinding met de tutor.';

  @override
  String get chat_notice_replyTruncated =>
      'Het antwoord van de tutor werd afgebroken.';

  @override
  String get chat_notice_replyGarbled =>
      'Het antwoord van de tutor kwam verminkt terug.';

  @override
  String get chat_notice_ownKeyMissing =>
      'Er is geen OpenAI API-sleutel opgeslagen op dit toestel. Voeg de jouwe toe via Opties → OpenAI API-sleutel.';

  @override
  String get chat_notice_ownKeyRejected =>
      'OpenAI heeft je API-sleutel geweigerd. Controleer ze via Opties → OpenAI API-sleutel.';

  @override
  String get chat_notice_schoolKeyInvalid =>
      'De OpenAI API-sleutel van de school werkt niet. Laat het je leerkracht weten.';

  @override
  String get chat_notice_schoolKeyMissing =>
      'Je school heeft nog geen OpenAI API-sleutel ingesteld. Laat het je leerkracht weten.';

  @override
  String get chat_notice_noPreviousRequest =>
      'Geen vorige aanvraag om opnieuw te proberen.';

  @override
  String get chat_notice_emptyResponse => 'Lege respons van de tutor.';

  @override
  String chat_notice_unparseableResponse(String raw) {
    return 'Kon respons niet verwerken: $raw';
  }

  @override
  String chat_notice_unknownResponseType(String type) {
    return 'Onbekend antwoordtype: $type';
  }

  @override
  String get chat_notice_unknownResponse => 'Onbekend antwoord ontvangen.';

  @override
  String get chat_notice_exerciseWithoutBlank =>
      'In die oefening viel niets meer in te vullen. Ik haal een nieuwe op.';

  @override
  String get chat_notice_optionsLookAlike =>
      'Twee antwoorden in die vraag zagen er hetzelfde uit. Ik haal een nieuwe op.';

  @override
  String get chat_notice_subgoalDeletedRedirect =>
      'Je vorige onderwerp is verwijderd door je leerkracht. Ga verder met het volgende.';

  @override
  String get chat_notice_subgoalDeletedRedirect_standalone =>
      'Je vorige onderwerp bestaat niet meer. Je gaat verder met het volgende.';

  @override
  String get chat_notice_noGoalsLeft =>
      'Er zijn geen doelen meer om aan te werken. Gefeliciteerd!';

  @override
  String get chat_notice_chooseNextSubgoal =>
      'Na het subdoel dat je koos, staat er niets meer open. Kies in het Leerpad waar je verder wil werken.';

  @override
  String get chat_notice_emptyObjectives =>
      'Dit subdoel is nog niet helemaal klaar — vraag je leerkracht om het af te ronden, of kies een ander subdoel.';

  @override
  String get chat_notice_emptyObjectives_standalone =>
      'Dit subdoel is nog niet helemaal klaar. Kies een ander subdoel.';

  @override
  String get chat_notice_preparingExercise =>
      'Je volgende oefening wordt voorbereid...';

  @override
  String get chat_notice_feedbackDegraded =>
      'Er is iets mis met de feedback. Probeer het over een paar minuten opnieuw.';

  @override
  String chat_notice_newGoalSelected(String title) {
    return 'Nieuw doel geselecteerd: $title';
  }

  @override
  String chat_notice_warmUpReview(String title) {
    return 'Eerst even opwarmen: één opfrisvraag over $title.';
  }

  @override
  String chat_notice_recheck(String title) {
    return 'Tussendoor: één controlevraag over $title, om te tonen dat je het nu kan.';
  }

  @override
  String chat_notice_recheckAgain(String title) {
    return 'Nog een controlevraag over $title: de vorige was juist.';
  }

  @override
  String chat_notice_selfChosenSubgoal(String title) {
    return 'Je koos zelf $title: de oefeningen gaan nu daarover. Klaar? Met Verder in het Leerpad ga je terug naar je huidige doel.';
  }

  @override
  String chat_notice_difficultyChanged(String from, String to) {
    return 'Moeilijkheid aangepast: $from -> $to';
  }

  @override
  String get chat_notice_submitViaEditor =>
      'Pas je code aan in de editor links en druk op Run om je oplossing in te sturen.';

  @override
  String get chat_notice_pageQuestionNotAnAnswer =>
      'Dit was een vraag over de uitleg, dus het telt niet als antwoord op je oefening. Antwoord bij de vraag zelf.';

  @override
  String get chat_notice_disputedKeyPicked =>
      'Er zat een fout in deze vraag, dus je antwoord telt niet mee.';

  @override
  String get chat_notice_questionFlawed =>
      'Er zat een fout in deze opdracht, dus wat niet juist was, telt niet tegen je.';

  @override
  String get chat_notice_toQuestion_button => 'Naar de vraag';

  @override
  String get chat_notice_toLearningPath_button => 'Naar het Leerpad';

  @override
  String get questions_page_title => 'Vragen';

  @override
  String get questions_page_subtitle =>
      'Een nieuwe vraag komt hier pas in als de eerste leerling ze juist beantwoordt, en een vraag die te vaak fout beantwoord wordt, verbergt de app vanzelf. Verberg of verwijder wat nog fout of onduidelijk is: een verborgen vraag wordt niet opnieuw gesteld.';

  @override
  String get questions_refresh_tooltip => 'Vernieuwen';

  @override
  String get questions_containerMissing_title =>
      'De vragenbank is nog niet aangemaakt';

  @override
  String get questions_containerMissing_body =>
      'De Cosmos-container `questions` bestaat niet. Maak hem aan met partitiesleutel `/subgoalId` (README, stap 3). Tot dan oefenen leerlingen gewoon verder, maar hun vragen worden niet bewaard.';

  @override
  String questions_loadError(String error) {
    return 'De vragenbank kon niet geladen worden: $error';
  }

  @override
  String get questions_retry => 'Opnieuw proberen';

  @override
  String get questions_tree_empty =>
      'Nog geen vragen bewaard. Ze verschijnen hier zodra een leerling een nieuwe vraag juist beantwoordt.';

  @override
  String questions_tree_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count vragen',
      one: '1 vraag',
    );
    return '$_temp0';
  }

  @override
  String questions_tree_hidden(int count) {
    return '$count verborgen';
  }

  @override
  String questions_tree_unknownSubgoal(String id) {
    return 'Verwijderd subdoel ($id)';
  }

  @override
  String get questions_tree_otherGroup => 'Niet meer in het leerpad';

  @override
  String get questions_placeholder => 'Kies links een subdoel.';

  @override
  String get questions_filter_hidden => 'Alleen verborgen';

  @override
  String get questions_sort_newest => 'Nieuwste';

  @override
  String get questions_sort_shareAsc => 'Aandeel juist ↑';

  @override
  String get questions_sort_shareDesc => 'Aandeel juist ↓';

  @override
  String get questions_sort_mostAsked => 'Meest gesteld';

  @override
  String get questions_list_empty => 'Geen vragen voor dit subdoel.';

  @override
  String get questions_list_noneHidden =>
      'Geen verborgen vragen bij dit subdoel.';

  @override
  String get questions_type_mcQuestion => 'Meerkeuze';

  @override
  String get questions_type_completeCodeQuestion => 'Code aanvullen';

  @override
  String get questions_type_explainCodeQuestion => 'Code uitleggen';

  @override
  String get questions_type_writeCodeQuestion => 'Code schrijven';

  @override
  String get questions_type_socraticQuestion => 'Open vraag';

  @override
  String questions_asked(int count) {
    return '$count× gesteld';
  }

  @override
  String questions_shareCorrect(int percent, int correct, int answered) {
    return '$percent% juist ($correct/$answered)';
  }

  @override
  String get questions_notAnswered => 'nog geen antwoorden';

  @override
  String questions_targets(String ids) {
    return 'Doel-LO $ids';
  }

  @override
  String get questions_badge_hidden => 'Verborgen';

  @override
  String get questions_badge_autoHidden => 'Automatisch verborgen';

  @override
  String questions_badge_autoHidden_tooltip(int count) {
    return 'Minder dan de helft juist op $count of meer antwoorden. Toon je ze opnieuw, dan verbergt de app ze niet meer vanzelf.';
  }

  @override
  String get questions_keyDisagreement =>
      'De beoordeling sprak de antwoordsleutel minstens één keer tegen.';

  @override
  String questions_keyDisputed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'De beoordeling vond de antwoordsleutel $count keer fout.',
      one: 'De beoordeling vond de antwoordsleutel één keer fout.',
    );
    return '$_temp0';
  }

  @override
  String get questions_noKey =>
      'Geen antwoordsleutel: het model noemde de juiste optie niet.';

  @override
  String questions_questionFlawed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'De beoordeling vond de vraag zelf $count keer fout of onduidelijk.',
      one: 'De beoordeling vond de vraag zelf één keer fout of onduidelijk.',
    );
    return '$_temp0';
  }

  @override
  String get questions_answerKey_tooltip => 'Antwoordsleutel';

  @override
  String get questions_action_hide => 'Verberg';

  @override
  String get questions_action_unhide => 'Toon opnieuw';

  @override
  String get questions_action_delete => 'Verwijder';

  @override
  String get questions_delete_dialog_title => 'Deze vraag verwijderen?';

  @override
  String get questions_delete_dialog_body =>
      'De vraag verdwijnt uit de vragenbank. Maakt de tutor later dezelfde vraag, dan komt ze er pas opnieuw in als de eerste leerling ze juist beantwoordt.';

  @override
  String get questions_delete_dialog_cancel => 'Annuleren';

  @override
  String get questions_delete_dialog_confirm => 'Verwijder';

  @override
  String questions_actionFailed(String error) {
    return 'Dat lukte niet: $error';
  }

  @override
  String get questions_lookup_label => 'Zoek op ID';

  @override
  String get questions_lookup_hint => 'bv. #3fa91c';

  @override
  String get questions_lookup_tooltip => 'Zoeken';

  @override
  String get questions_lookup_clear_tooltip => 'Wissen';

  @override
  String get questions_lookup_notFound =>
      'Deze vraag zit niet in de bank. Meestal was het eerste antwoord erop niet (helemaal) juist, en dan wordt een vraag niet bewaard. Of ze werd verwijderd.';

  @override
  String get questions_lookup_invalid =>
      'Dat is geen vraag-ID. Een ID ziet eruit als #3fa91c.';

  @override
  String questions_lookup_several(int count) {
    return '$count vragen hebben deze ID:';
  }

  @override
  String get questions_badge_found => 'Gevonden';

  @override
  String get classes_page_title => 'Klassen';

  @override
  String get classes_page_subtitle =>
      'Elke klas met haar leerlingen en haar lessen per week. De klas van een leerling kies je bij Studenten.';

  @override
  String get classes_button_new => 'Nieuwe klas';

  @override
  String get classes_list_empty => 'Nog geen klassen.';

  @override
  String classes_studentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count leerlingen',
      one: '1 leerling',
      zero: 'geen leerlingen',
    );
    return '$_temp0';
  }

  @override
  String get classes_unlisted_header => 'Op accounts, nog niet in de lijst';

  @override
  String get classes_unlisted_add => 'Toevoegen';

  @override
  String get classes_placeholder => 'Kies een klas, of voeg er een toe.';

  @override
  String get classes_rename_tooltip => 'Hernoemen';

  @override
  String get classes_delete_tooltip => 'Verwijderen';

  @override
  String get classes_delete_blocked_tooltip =>
      'Alleen een klas zonder leerlingen kan verwijderd worden';

  @override
  String get classes_lessons_header => 'Lessen';

  @override
  String get classes_lessons_empty => 'Nog geen lessen.';

  @override
  String get classes_lesson_add => 'Les toevoegen';

  @override
  String get classes_lesson_weekday_tooltip => 'Dag';

  @override
  String get classes_lesson_start_tooltip => 'Begin';

  @override
  String get classes_lesson_end_tooltip => 'Einde';

  @override
  String get classes_lesson_delete_tooltip => 'Les verwijderen';

  @override
  String get classes_lesson_endBeforeStart =>
      'Een les moet eindigen na haar begin.';

  @override
  String get classes_alwaysLesson_label =>
      'Geen lesuren: alle oefeningen tellen als werk in de les';

  @override
  String get classes_alwaysLesson_note =>
      'Elke oefening van deze klas telt als werk in de les, op elk moment.';

  @override
  String classes_alwaysLesson_kept(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'De $count bewaarde lessen tellen weer als je het vinkje weghaalt.',
      one: 'De bewaarde les telt weer als je het vinkje weghaalt.',
    );
    return '$_temp0';
  }

  @override
  String get classes_freeChoice_label => 'Leerlingen kiezen zelf hun subdoel';

  @override
  String get classes_freeChoice_note =>
      'In het Leerpad kunnen ze elk subdoel van het traject starten, vooruit en terug, wanneer ze willen.';

  @override
  String get classes_dialog_new_title => 'Nieuwe klas';

  @override
  String get classes_dialog_rename_title => 'Klas hernoemen';

  @override
  String get classes_dialog_name_label => 'Klasnaam';

  @override
  String classes_dialog_rename_note(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'De $count leerlingen van deze klas verhuizen mee.',
      one: 'De leerling van deze klas verhuist mee.',
      zero: 'Er zitten geen leerlingen in deze klas.',
    );
    return '$_temp0';
  }

  @override
  String get classes_dialog_cancel => 'Annuleer';

  @override
  String get classes_dialog_save => 'Opslaan';

  @override
  String get classes_validation_empty => 'Geef de klas een naam.';

  @override
  String classes_validation_taken(String name) {
    return 'Er is al een klas $name.';
  }

  @override
  String classes_delete_dialog_title(String name) {
    return '$name verwijderen?';
  }

  @override
  String get classes_delete_dialog_body =>
      'De klas en haar lessen verdwijnen uit de lijst.';

  @override
  String get classes_delete_dialog_cancel => 'Annuleer';

  @override
  String get classes_delete_dialog_confirm => 'Verwijderen';

  @override
  String classes_delete_hasStudents(String name) {
    return 'In $name zitten nog leerlingen. Zet ze eerst in een andere klas.';
  }

  @override
  String classes_actionFailed(String error) {
    return 'Dat lukte niet: $error';
  }

  @override
  String get classes_traject_header => 'Traject';

  @override
  String get classes_traject_tooltip =>
      'Het traject dat de leerlingen van deze klas volgen';

  @override
  String classes_traject_default(String name) {
    return '$name (standaard)';
  }

  @override
  String get werktraject_all => 'Alle doelen';

  @override
  String get werktraject_tooltip =>
      'Doelen, Lesinhoud, Vragen en Mijlpalen tonen de hoofddoelen van dit traject';

  @override
  String get trajecten_page_title => 'Trajecten';

  @override
  String get trajecten_page_subtitle =>
      'Een traject is een reeks hoofddoelen. Elke klas volgt één traject, en haar leerlingen volgen het mee. Een klas krijgt haar traject bij Klassen.';

  @override
  String get trajecten_button_new => 'Nieuw traject';

  @override
  String get trajecten_placeholder => 'Kies een traject, of voeg er een toe.';

  @override
  String trajecten_goalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hoofddoelen',
      one: '1 hoofddoel',
      zero: 'geen hoofddoelen',
    );
    return '$_temp0';
  }

  @override
  String trajecten_classCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count klassen',
      one: '1 klas',
      zero: 'geen klassen',
    );
    return '$_temp0';
  }

  @override
  String get trajecten_default_badge => 'standaard';

  @override
  String get trajecten_default_note =>
      'Het standaardtraject: elke klas zonder eigen traject en elke leerling zonder klas volgt het. Je kunt het aanpassen, niet verwijderen.';

  @override
  String get trajecten_classes_header => 'Klassen';

  @override
  String get trajecten_classes_none => 'Geen klas volgt dit traject.';

  @override
  String get trajecten_goals_header => 'Hoofddoelen';

  @override
  String get trajecten_goals_hint =>
      'Sleep om de volgorde te veranderen. Een hoofddoel kan in meerdere trajecten zitten: wat je eraan verandert, geldt in alle.';

  @override
  String get trajecten_goals_empty => 'Dit traject heeft nog geen hoofddoelen.';

  @override
  String trajecten_goal_alsoIn(String names) {
    return 'Ook in: $names';
  }

  @override
  String get trajecten_goal_remove_tooltip => 'Uit dit traject halen';

  @override
  String get trajecten_add_goal => 'Hoofddoel toevoegen';

  @override
  String get trajecten_add_goal_none =>
      'Alle hoofddoelen zitten al in dit traject';

  @override
  String get trajecten_rename_tooltip => 'Hernoemen';

  @override
  String get trajecten_delete_tooltip => 'Verwijderen';

  @override
  String get trajecten_delete_blocked_default =>
      'Het standaardtraject kan niet weg';

  @override
  String get trajecten_delete_blocked_classes =>
      'Alleen een traject dat geen klas volgt, kan weg';

  @override
  String trajecten_delete_dialog_title(String name) {
    return '$name verwijderen?';
  }

  @override
  String get trajecten_delete_dialog_body =>
      'De hoofddoelen blijven bestaan; ze zitten alleen niet meer in dit traject.';

  @override
  String get trajecten_delete_dialog_confirm => 'Verwijderen';

  @override
  String trajecten_delete_hasClasses(String name) {
    return 'Een klas volgt $name. Geef die klas eerst een ander traject.';
  }

  @override
  String get trajecten_dialog_new_title => 'Nieuw traject';

  @override
  String get trajecten_dialog_rename_title => 'Traject hernoemen';

  @override
  String get trajecten_dialog_name_label => 'Naam';

  @override
  String get trajecten_dialog_cancel => 'Annuleer';

  @override
  String get trajecten_dialog_save => 'Opslaan';

  @override
  String get trajecten_validation_empty => 'Geef het traject een naam.';

  @override
  String trajecten_validation_taken(String name) {
    return 'Er is al een traject $name.';
  }

  @override
  String trajecten_actionFailed(String error) {
    return 'Dat lukte niet: $error';
  }

  @override
  String get sidebar_section_trophies => 'Prijzenkast';

  @override
  String get badges_page_title => 'Prijzenkast';

  @override
  String get badges_page_subtitle =>
      'Badges voor wat je gedaan hebt. Ze leveren geen XP op en tellen niet mee voor je punten.';

  @override
  String get badges_page_subtitle_standalone =>
      'Badges voor wat je gedaan hebt. Ze leveren geen XP op.';

  @override
  String badges_page_count(int earned, int total) {
    return '$earned van de $total badges verdiend';
  }

  @override
  String get badges_page_loading => 'Je badges worden geteld…';

  @override
  String get badges_page_noProgress =>
      'Je voortgang kon niet geladen worden. Je ziet de badges die je al hebt.';

  @override
  String get badges_section_tiers => 'In trappen';

  @override
  String get badges_section_tiers_hint =>
      'Brons, zilver, goud, en daarna een bolletje per trap.';

  @override
  String get badges_section_experts => 'Kenners';

  @override
  String get badges_section_experts_hint =>
      'Eén per hoofddoel: alle leerdoelen ervan beheerst.';

  @override
  String get badges_section_fun => 'Losse badges';

  @override
  String get badges_section_fun_hint =>
      'De meeste zijn geheim. Ontdek zelf hoe je ze haalt.';

  @override
  String badges_tile_tier(int tier, int max) {
    return 'Trap $tier van $max';
  }

  @override
  String get badges_tile_top => 'Hoogste trap!';

  @override
  String get badges_tile_locked => 'Nog niet behaald';

  @override
  String get badges_tile_earned => 'Behaald';

  @override
  String get badges_tile_noLessons =>
      'Je klas heeft nog geen lestijden, dus deze wacht nog even.';

  @override
  String get badges_secret_name => 'Geheime badge';

  @override
  String get badges_secret_description => 'Ontdek zelf hoe je deze haalt.';

  @override
  String get badges_credits_button => 'Iconen: game-icons.net (CC BY 3.0)';

  @override
  String get badges_credits_title => 'Iconen van de badges';

  @override
  String get badges_credits_intro =>
      'De iconen van de badges komen van game-icons.net, onder de licentie Creative Commons Naamsvermelding 3.0 (CC BY 3.0). Hun achtergrond is weggelaten en hun kleur aangepast.';

  @override
  String badges_credits_line(String icon, String author) {
    return '$icon door $author';
  }

  @override
  String get badges_credits_close => 'Sluiten';

  @override
  String get badges_toast_caption => 'NIEUWE BADGE';

  @override
  String badges_toast_tier(int tier) {
    return 'Trap $tier';
  }

  @override
  String badges_toast_summary_first(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Je hebt al $count badges verdiend!',
      one: 'Je hebt al 1 badge verdiend!',
    );
    return '$_temp0';
  }

  @override
  String badges_toast_summary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count nieuwe badges!',
      one: '1 nieuwe badge!',
    );
    return '$_temp0';
  }

  @override
  String get badges_toast_open => 'Bekijk je prijzenkast';

  @override
  String get badges_toast_close => 'Sluiten';

  @override
  String get options_badges_title => 'Badges';

  @override
  String get options_badges_subtitle =>
      'Het proefblad: de badges in beide thema\'s, op 32, 64 en 128 pixels.';

  @override
  String get options_badges_open => 'Proefblad openen';

  @override
  String get options_about_credits => 'Credits van de badge-iconen';

  @override
  String get badges_proof_title => 'Proefblad badges';

  @override
  String get badges_proof_intro =>
      'De vorm van het kader, de kleuren van de trappen en de grootte van het symbool staan op één plek: lib/theme/badge_style.dart.';

  @override
  String get badges_proof_dark => 'Donker thema';

  @override
  String get badges_proof_light => 'Licht thema';

  @override
  String get badges_proof_states => 'Tien badges, elk in een andere toestand';

  @override
  String get badges_proof_set => 'De hele set';

  @override
  String get badges_proof_previewCase => 'Voorbeeld van de prijzenkast';

  @override
  String get badges_proof_previewToast => 'Melding tonen';

  @override
  String get badges_proof_previewSummary => 'Samenvatting tonen';

  @override
  String get badges_proof_state_locked => 'niet behaald';

  @override
  String badges_proof_state_tier(int tier, int max) {
    return 'trap $tier van $max';
  }

  @override
  String get badges_proof_state_secret => 'geheim';

  @override
  String get badges_proof_state_found => 'geheim, gevonden';

  @override
  String get badges_proof_state_expert => 'kenner';

  @override
  String get badges_proof_state_fun => 'los';

  @override
  String badge_expert_name(String goal) {
    return 'Kenner van $goal';
  }

  @override
  String badge_expert_description(String goal) {
    return 'Alle leerdoelen van $goal beheerst.';
  }

  @override
  String get badge_effort_name => 'Inzet';

  @override
  String get badge_effort_description => 'Oefeningen gemaakt, juist of fout.';

  @override
  String get badge_homeWork_name => 'Thuiswerker';

  @override
  String get badge_homeWork_description => 'Oefeningen buiten de lestijd.';

  @override
  String get badge_lessonWeeks_name => 'Lesweken';

  @override
  String get badge_lessonWeeks_description =>
      'Weken met minstens één oefening in de les.';

  @override
  String get badge_hardCorrect_name => 'Moeilijk is mijn tweede naam';

  @override
  String get badge_hardCorrect_description =>
      'Juiste antwoorden op moeilijke vragen.';

  @override
  String get badge_streak_name => 'Op dreef';

  @override
  String get badge_streak_description =>
      'Juiste antwoorden na elkaar, zonder fout ertussen.';

  @override
  String get badge_gapFiller_name => 'Gatenvuller';

  @override
  String get badge_gapFiller_description => 'Code juist aangevuld.';

  @override
  String get badge_fluentPython_name => 'Vloeiend Python';

  @override
  String get badge_fluentPython_description => 'Code juist uitgelegd.';

  @override
  String get badge_writer_name => 'Schrijver';

  @override
  String get badge_writer_description => 'Code zelf juist geschreven.';

  @override
  String get badge_allRounder_name => 'Allrounder';

  @override
  String get badge_allRounder_description =>
      'Juist op elk soort vraag: meerkeuze, code aanvullen, uitleggen en schrijven. Je zwakste soort telt.';

  @override
  String get badge_knowledge_name => 'Kennis';

  @override
  String get badge_knowledge_description => 'Leerdoelen die je beheerst.';

  @override
  String get badge_milestones_name => 'Mijlpalen';

  @override
  String get badge_milestones_description =>
      'Onderwerpen die je afgerond hebt.';

  @override
  String get badge_elephantMemory_name => 'Olifantengeheugen';

  @override
  String get badge_elephantMemory_description =>
      'Opfrisvragen juist beantwoord.';

  @override
  String get badge_stillSharp_name => 'Nog altijd paraat';

  @override
  String get badge_stillSharp_description => 'Controlevragen juist beantwoord.';

  @override
  String get badge_oldFriend_name => 'Oude bekende';

  @override
  String get badge_oldFriend_description =>
      'Keren dat je iets van vroeger juist gebruikte in nieuwe code.';

  @override
  String get badge_comeback_name => 'Comeback';

  @override
  String get badge_comeback_description =>
      'Een juist antwoord na drie foute op rij. Niet opgeven loont!';

  @override
  String get badge_wrongToRight_name => 'Van fout naar juist';

  @override
  String get badge_wrongToRight_description =>
      'Vervolgvragen juist beantwoord na een fout antwoord.';

  @override
  String get badge_hintHit_name => 'Hint genomen, raak geschoten';

  @override
  String get badge_hintHit_description =>
      'Juist na een hint in dezelfde oefening.';

  @override
  String get badge_persevere_name => 'Doorzetter';

  @override
  String get badge_persevere_description =>
      'Leerdoelen waar je vastzat en die je toch onder de knie kreeg.';

  @override
  String get badge_tough_name => 'Taaie';

  @override
  String get badge_tough_description =>
      'De meeste oefeningen op één leerdoel voor je het beheerste. Worstelen hoort erbij.';

  @override
  String get badge_helloWorld_name => 'Hello, World!';

  @override
  String get badge_helloWorld_description => 'Je eerste oefening.';

  @override
  String get badge_fortyTwo_name => '42';

  @override
  String get badge_fortyTwo_description =>
      'Je 42e oefening: het antwoord op alles.';

  @override
  String get badge_offByOne_name => 'Off by one';

  @override
  String get badge_offByOne_description =>
      'Je 99e juiste antwoord. Net geen 100.';

  @override
  String get badge_earlyBird_name => 'Vroege vogel';

  @override
  String get badge_earlyBird_description =>
      'Een oefening voor 8 uur \'s ochtends.';

  @override
  String get badge_nightOwl_name => 'Nachtuil';

  @override
  String get badge_nightOwl_description => 'Een oefening na 22 uur.';

  @override
  String get badge_weekendWarrior_name => 'Weekendkrijger';

  @override
  String get badge_weekendWarrior_description =>
      'Een oefening op zaterdag of zondag.';

  @override
  String get badge_fridayHero_name => 'Vrijdagmiddagheld';

  @override
  String get badge_fridayHero_description =>
      'Een juist antwoord op vrijdag na 15 uur.';

  @override
  String get badge_piHour_name => 'Pi-uur';

  @override
  String get badge_piHour_description => 'Een oefening om 15:14.';

  @override
  String get badge_piDay_name => 'Pi-dag';

  @override
  String get badge_piDay_description => 'Een oefening op 14 maart.';

  @override
  String get badge_spookyCode_name => 'Spookcode';

  @override
  String get badge_spookyCode_description => 'Een oefening op 31 oktober.';

  @override
  String get badge_rubberDuck_name => 'Rubber duck';

  @override
  String get badge_rubberDuck_description =>
      'Je stelde de tutor zelf een vraag.';

  @override
  String get badge_ctrlZ_name => 'Ctrl+Z';

  @override
  String get badge_ctrlZ_description =>
      'Je ging zelf terug naar een onderwerp dat al af was.';

  @override
  String get badge_bugHunter_name => 'Bugjager';

  @override
  String get badge_bugHunter_description => 'Jij had gelijk, de computer niet.';

  @override
  String get badge_rome_name => 'Rome is ook niet op één dag gebouwd';

  @override
  String get badge_rome_description =>
      'Juist na meer dan 5 minuten op één vraag.';

  @override
  String get badges_section_podium => 'Klaspodium';

  @override
  String get badges_section_podium_hint =>
      'De eerste drie van je klas die een onderwerp afronden, krijgen er goud, zilver of brons voor. Alleen jij ziet je medailles.';

  @override
  String get badges_podium_none =>
      'Nog geen medaille. Rond een onderwerp af als een van de eerste drie van je klas.';

  @override
  String get badges_podium_noClass =>
      'Je zit nog niet in een klas, dus je doet nog niet mee.';

  @override
  String get badges_section_teacher => 'Van je leerkracht';

  @override
  String get badges_section_teacher_hint =>
      'Voor wat de app niet ziet. Je leerkracht kan je elke badge meer dan eens geven.';

  @override
  String badges_tile_count(int count) {
    return '$count× gekregen';
  }

  @override
  String get badges_toast_fromTeacher => 'Van je leerkracht';

  @override
  String badges_toast_fromTeacherCount(int count) {
    return 'Van je leerkracht, nu $count×';
  }

  @override
  String get badges_proof_state_podium => 'klaspodium';

  @override
  String get badges_proof_state_teacher => 'van de leerkracht';

  @override
  String badge_podium_name(String medal, String subgoal) {
    return '$medal: $subgoal';
  }

  @override
  String get badge_podium_gold => 'Goud';

  @override
  String get badge_podium_silver => 'Zilver';

  @override
  String get badge_podium_bronze => 'Brons';

  @override
  String get badge_podium_unknownSubgoal => 'een onderwerp';

  @override
  String get badge_podium_first_description =>
      'Je rondde dit onderwerp als eerste van je klas af.';

  @override
  String get badge_podium_second_description =>
      'Je rondde dit onderwerp als tweede van je klas af.';

  @override
  String get badge_podium_third_description =>
      'Je rondde dit onderwerp als derde van je klas af.';

  @override
  String get badge_faultFinder_name => 'Foutenjager';

  @override
  String get badge_faultFinder_description =>
      'Je meldde een vraag die niet klopte. Zie je er een? Geef je leerkracht de ID bovenaan de oefening, zoals #3fa91c.';

  @override
  String get badge_helpingHand_name => 'Helpende hand';

  @override
  String get badge_helpingHand_description => 'Je hielp een klasgenoot.';

  @override
  String get badge_goodQuestion_name => 'Goede vraag!';

  @override
  String get badge_goodQuestion_description =>
      'Je stelde in de les een vraag die het verdiende.';

  @override
  String get awardBadge_button => 'Badge toekennen';

  @override
  String awardBadge_title(String name) {
    return 'Badge toekennen aan $name';
  }

  @override
  String awardBadge_intro(String name) {
    return 'Voor wat de app niet ziet. $name krijgt een melding bij de volgende start, of binnen enkele seconden als de app openstaat.';
  }

  @override
  String get awardBadge_faultFinder_hint =>
      'Meldde een foute vraag, met de ID bovenaan de oefening.';

  @override
  String get awardBadge_helpingHand_hint => 'Hielp een klasgenoot.';

  @override
  String get awardBadge_goodQuestion_hint =>
      'Stelde in de les een vraag die het verdiende.';

  @override
  String awardBadge_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Al $count× gekregen',
      zero: 'Nog niet gekregen',
    );
    return '$_temp0';
  }

  @override
  String get awardBadge_cancel => 'Annuleren';

  @override
  String get awardBadge_confirm => 'Toekennen';

  @override
  String awardBadge_done(String badge, int count) {
    return '$badge toegekend ($count×).';
  }

  @override
  String get awardBadge_failed =>
      'De badge kon niet toegekend worden. Probeer het opnieuw.';

  @override
  String get standalone_welcome_title => 'Welkom';

  @override
  String get standalone_welcome_intro =>
      'Met deze app leer je programmeren in Python. Een AI-tutor geeft je oefeningen en helpt je verder.';

  @override
  String get standalone_welcome_firstName => 'Voornaam';

  @override
  String get standalone_welcome_lastName => 'Achternaam (mag leeg)';

  @override
  String get standalone_welcome_language => 'Taal';

  @override
  String get standalone_welcome_start => 'Beginnen';

  @override
  String get standalone_welcome_firstNameRequired => 'Vul je voornaam in.';

  @override
  String standalone_welcome_failed(String error) {
    return 'Dat lukte niet: $error';
  }

  @override
  String get auth_localKey_standalone_explainer =>
      'De tutor gebruikt de AI van OpenAI. Daarvoor heb je een eigen sleutel nodig.\n\nMaak er een op platform.openai.com/api-keys en plak hem hieronder. Je betaalt het gebruik zelf aan OpenAI.\n\nDe sleutel blijft alleen op deze pc.';

  @override
  String get options_profile_title => 'Je naam';

  @override
  String get options_profile_subtitle => 'Zo spreekt de app je aan.';

  @override
  String get options_profile_save => 'Opslaan';

  @override
  String get options_profile_saved => 'Naam opgeslagen.';

  @override
  String get firstStart_title => 'Hoe wil je de app gebruiken?';

  @override
  String get firstStart_intro =>
      'Gebruik je de app op school? Dan geeft je leerkracht je een schoolbestand.';

  @override
  String get firstStart_school => 'Ik heb een bestand van mijn school';

  @override
  String get firstStart_schoolHint =>
      'Daarna meld je je aan met je schoolaccount.';

  @override
  String get firstStart_without => 'Zonder school verder';

  @override
  String get firstStart_withoutHint =>
      'Je oefent alleen, met je eigen OpenAI-sleutel. Alles blijft op deze pc.';

  @override
  String get contentLoading_title => 'De inhoud wordt geladen…';

  @override
  String contentLoading_count(int written, int total) {
    return '$written van $total';
  }

  @override
  String get contentLoading_hint =>
      'De lessen en oefeningen worden op deze pc gezet.';

  @override
  String contentLoading_failed(String error) {
    return 'De app kon niet starten: $error';
  }

  @override
  String get schoolFile_error_unreadable =>
      'Het bestand kon niet gelezen worden. Er is niets veranderd.';

  @override
  String get schoolFile_error_notASchoolFile =>
      'Dit is geen schoolbestand. Er is niets veranderd.';

  @override
  String get schoolFile_error_newerFormat =>
      'Dit schoolbestand is voor een nieuwere versie van de app. Werk de app bij en probeer opnieuw. Er is niets veranderd.';

  @override
  String schoolFile_error_invalidField(String field) {
    return 'Dit schoolbestand is onvolledig of ongeldig ($field). Vraag je leerkracht om een nieuw. Er is niets veranderd.';
  }

  @override
  String schoolFile_error_containsSecret(String field) {
    return 'Dit bestand bevat een sleutel of wachtwoord ($field). Dat mag niet in een schoolbestand. Er is niets veranderd.';
  }

  @override
  String get schoolFile_restart_title => 'Start de app opnieuw';

  @override
  String schoolFile_restart_imported(String school) {
    return 'Het schoolbestand van $school is bewaard. Sluit de app en start ze opnieuw om je aan te melden.';
  }

  @override
  String get schoolFile_restart_left =>
      'Je hebt de school verlaten. Sluit de app en start ze opnieuw. Dan kies je opnieuw: met een schoolbestand of zonder school.';

  @override
  String get schoolFile_restart_ok => 'OK';

  @override
  String get options_school_title => 'School';

  @override
  String options_school_current(String school) {
    return 'Je werkt met $school.';
  }

  @override
  String get options_school_currentBuild =>
      'Je werkt met de school die bij deze installatie hoort.';

  @override
  String get options_school_importOther => 'Ander schoolbestand importeren';

  @override
  String get options_school_leave => 'School verlaten';

  @override
  String get options_school_leave_title => 'School verlaten?';

  @override
  String get options_school_leave_text =>
      'Je gegevens bij de school blijven bij de school. Om terug te keren heb je het schoolbestand nodig.';

  @override
  String get options_school_leave_confirm => 'Verlaten';

  @override
  String get options_school_leave_cancel => 'Annuleren';

  @override
  String get options_school_standalone =>
      'Zit je op een school? Importeer het bestand van je school. Wat je hier deed, blijft op deze pc.';

  @override
  String get options_school_import => 'Schoolbestand importeren';

  @override
  String get auth_localKey_schoolEscape =>
      'Zit je op een school? Importeer het schoolbestand dat je van je leerkracht krijgt.';
}
