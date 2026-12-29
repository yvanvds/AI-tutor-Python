# Evaluatie buiten de app

Rekent het puntvoorstel voor een klas op een mijlpaal uit `turn_history`, met
diagnostiek die de app niet toont, en schrijft na bespreking afgetekende
voorstellen naar `grade_proposals`. De leerling ziet het resultaat in
"Mijn rapporten" zonder dat de app verandert.

Waarom hier en niet in de app: de eerste rapportronde (2026-09-23) keerde
de klas om, en elke oorzaak — verouderde clients, gewiste hoogste niveaus,
incidentele signalen, de kalibratieband tegenover de beheersingsgrens —
werd pas zichtbaar door de ruwe oefeningen te herspelen. Die herspeling, plus
de klasobservaties van de leerkracht, is wat een faire beoordeling nodig
heeft. De app blijft het onderwijs sturen; het punt komt van hier.

## Contract

- **Het getal is deterministisch.** `rules.py` is de regel, met een
  versienummer dat op elk voorstel komt (`formulaVersion`). Een leerling kan
  het narekenen; de AI kiest het getal niet (PUNTENFORMULE §3.3).
- **Diagnostiek raakt het getal niet.** Ze informeert de leerkracht. Een
  wijziging die alleen de diagnostiek raakt, krijgt dus geen nieuwe
  regelversie.
- **Een aanpassing is een beslissing van de leerkracht**, met een reden
  in `adjustmentNote`. Dat is het bestaande model van #99.
- **Niets wordt geschreven zonder bespreking.** `draft`, `validate` en
  `what-if` lezen alleen. `apply` maakt eerst een back-up, weigert zonder
  verantwoording, en gebruikt `If-Match`. Het mag tijdens de les: de
  leerlingen-app opent `grade_proposals` nooit, dus een leerling die
  oefent, raakt het voorstel niet.
  `replay-beliefs` leest alleen, behalve met `--apply`: dan eerst een
  back-up, niet in de lestijd, met `If-Match`, en alleen de velden van
  `lo_beliefs` die de herspeling herstelt (`BELIEF_FIELDS`, #242, #281,
  #328), of met `--uitgesloten` verlaagt (#342), met de balk per subdoel
  in `progress` erbij (#352). `markeer` leest alleen,
  behalve met `--apply`: dan eerst een back-up, en `If-Match`; alleen het
  veld `excluded` op `turn_history` verandert.
- **Geen leerlingdata in de repo.** Concepten en back-ups staan buiten de
  repo (`~/ai-tutor-evaluaties`, `~/ai-tutor-backups`). De repo is publiek:
  ook een issue, PR of commit noemt geen echte leerling (#190).

## Gebruik

```
python tooling/evaluation/evaluate.py draft    --klas 6WEWI            # concept + sidecar
python tooling/evaluation/evaluate.py validate --klas 6WEWI [--regels 1.1]   # replay vs. opslag
python tooling/evaluation/evaluate.py backup   --klas 6WEWI            # volledige dump
python tooling/evaluation/evaluate.py apply    ~/ai-tutor-evaluaties/<...>.json
python tooling/evaluation/evaluate.py what-if  --klas 6WEWI --leerling <naam> --tel lo_a,lo_b   # punt als die doelen meetellen
python tooling/evaluation/evaluate.py trace    --leerling <naam> --dag 2026-10-02 [--subdoel <id>]   # een dag, oefening per oefening
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI [--leerling <naam>] [--regels 1.1] [--apply]   # lo_beliefs herstellen uit de herspeling
python tooling/evaluation/evaluate.py markeer ~/ai-tutor-evaluaties/<...>.json [--wis] [--apply]   # oefeningen die niet meetellen
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI --uitgesloten [--apply]   # verlagen wat die oefeningen gaven
```

`trace` (#228) toont de oefeningen van één leerling op één dag (Belgische
tijd), in volgorde: per oefening de tijd, het leerdoel, het type, het
niveau en de beoordeling uit `turn_history`, en uit `turn_content` de vraag
zoals de leerling ze zag, het antwoord, de feedback en de signalen van de
grader — wat telde en wat werd weggegooid, met de reden (buiten de scope,
gevraagd leerdoel buiten de scope, onbekend leerdoel, later subdoel,
negatief of neutraal van opzij). Een oefening van vóór #228 heeft geen
inhoud; dat staat erbij. Kwam een codevraag met databestanden (#357), dan
staan die onder de vraag ("bestand punten.csv:" en de inhoud), en de
bestanden die de runs achterlieten en met de code naar de grader gingen
onder het antwoord ("weggeschreven …", #359); een oefening van vóór #359
heeft ze niet. Werd er op een oefening geplakt van buiten de app
(#334), dan staat er "plakken geblokkeerd: N keer, M tekens"; de geplakte
tekst zelf bewaart de app niet. Is een oefening gemarkeerd als niet
meetellend (#342, `markeer`), dan staat er "telt niet" met de reden: de
signalen eronder tellen dan niet mee. `--klas` zoekt de leerling in één klas, zonder
zoekt hij in alle. Alleen lezen, alleen naar de terminal: er komt geen
bestand, want het zijn antwoorden van leerlingen.

Alleen standaardbibliotheek; leest `COSMOS_ENDPOINT`/`COSMOS_KEY` uit `.env`.
De `az` CLI kan geen documenten lezen of schrijven, vandaar de REST-client.

De skill `/evalueer` (in `.claude/skills/evalueer/`) voert de stappen in
volgorde uit: concept en `validate`, de observaties en beslissingen van de
leerkracht, een vaste consistentiestap die zijn maat over de hele klas
naloopt (met `what-if`, hieronder), de rapportteksten op de aangepaste
tellingen, en pas na een "go" `apply`.

## Bestanden

| | |
|---|---|
| `cosmos.py` | REST-client: query met continuation, read, upsert met etag, create zonder overschrijven, delete met etag (ook gebruikt door `tooling/translations`, `tooling/question_bank` en `tooling/xp`); de inhoud van de oefeningen van een leerling (`turn_contents`, #228); de balk per doel (`progress`, #352) |
| `rules.py` | de regel: replay van `turn_history`, stempel, hoogste niveau, M en P; toezicht uit de lestijd van de klas (`by_timetable`), of uit het vinkje van een klas zonder lesuren (`always_lesson`, #365); oefeningen die niet meetellen (`is_excluded`, #342); signalen die wegvallen door een fout in de vraag (`fault_drops`, #374); de signalen die mee op het voorstel gaan; het punt met doelen meegeteld (`score_counting`) |
| `diagnostics.py` | tijdlijn, lessen zonder oefeningen, bijna-lijst met herkomst en laatste vragen, profiel, fossielen, weggegooide signalen, oefeningen die niet telden voor hun leerdoel, oefeningen met geblokkeerd plakken van buiten de app (#334; een record zonder de velden is onbekend, nooit 0), oefeningen met een fout in de vraag (#374), het verloop van een dag (`trace`, #228) |
| `evaluate.py` | de acht commando's; rendert concept, sidecar en `trace` |
| `tests/` | de commando's tegen een nep-Cosmos met verzonnen leerlingen: `python -m unittest discover -s tooling/evaluation/tests` |

## Mee op het voorstel

Naast het getal zet `apply` de betrouwbaarheidssignalen van PUNTENFORMULE
§3.2 op het voorstel, zoals de app ze telt; `draft` rekent ze uit en toont
ze in concept en sidecar, dus de leerkracht ziet ze voor het "go":

- **verouderd** (`staleLoCount`): leerdoelen van de mijlpaal waarop de
  herspeling langer dan 30 dagen vóór het concept niets meer schreef, plus
  de nooit bevraagde. Zoals in de app telt elke schrijving, ook een
  rechtstreeks neutraal signaal: dat verzet de klok zonder bewijs toe te
  voegen (#202). Een neutraal signaal van opzij schrijft niets en verzet
  dus niets (#204). Dezelfde drempel als de app
  (`PolicyConstants.warmUpStaleAfter`), een andere vraag dan de fossielen;
- **nooit bevraagd** (`neverProbedCount`): leerdoelen zonder document in de
  app. Een rechtstreeks neutraal signaal maakt er een, op de prior; een
  neutraal signaal van opzij niet;
- **oefeningen deze periode** (`supervisedTurns`, `homeTurns`): de
  beoordeelde oefeningen sinds `periodStart` van de mijlpaal, onder toezicht
  of thuis, met de regel van de app sinds #219 (`rules.by_timetable`): onder
  toezicht is wat de app zo bewaarde, of wat binnen de lestijd van de klas
  viel (hieronder). Zonder veld en buiten de lestijd telt een oefening als
  thuis, zoals in de app.

Bij een sidecar van vóór deze tellingen laat `apply` `staleLoCount`,
`supervisedTurns` en `homeTurns` weg in plaats van ze op 0 te zetten: een
ontbrekend veld is eerlijker dan een verzonnen nul.

## Regelversie `1.1.3-eval13`

PUNTENFORMULE v1.1.3, herspeeld uit `turn_history`. `eval13` (#374) volgt
de app als **de vraag zelf fout** was, vanaf de build die het bracht
(3.2.0, `rules.QUESTION_FAULT_FROM`, op de `clientVersion` van de
oefening):

- koos de leerling bij een meerkeuzevraag de sleutel die de grader fout
  noemde (`keyPicked` en `keyDisputed` op het record), dan telt geen enkel
  signaal van die keuze: de leerling koos wat de vraag bedoelde;
- noemde de grader de vraag zelf fout, tegenstrijdig of onvolledig
  (`questionFlawed`), dan telt geen negatief signaal ervan; een positief
  telt wel.

Een weggevallen signaal op het gevraagde leerdoel is geen eigen vraag: het
verzet geen telling van juiste eigen vragen, en een vervolgvraag maakt er
niets mee af (#326). Op een vervolgvraag vallen alleen de negatieven van de
vervolgvraag weg; de vraag die de keten begon, telde zoals ze was
(`rules.fault_drops`). Een oefening van een oudere build telt zoals die
build ze schreef: geen ervan draagt de velden.

Het concept noemt per leerling de oefeningen met een fout in de vraag
(*Fout in de vraag*, en in het overzicht), elk met het id om aan `markeer`
te geven als de vraag niet mag tellen: de oefening zelf, of bij een
vervolgvraag de vraag die de keten begon (`chainStartId` op de gebeurtenis
`questionFlawed`, anders de laatste oefening ervoor die geen vervolgvraag
is; `diagnostics.flawed_oefeningen`). `trace` noemt de weggevallen signalen
met hun reden: "de sleutel gekozen die fout is", "fout in de vraag".

`eval12` (2026-11-26,
#342) slaat een **oefening over die niet meetelt**: een antwoord dat de
leerling niet zelf schreef, maar uit een chatbot plakte (opmaak die niemand
in het antwoordvak typt, een chatbot die de lezer aanspreekt, tekst die
sneller binnenkomt dan iemand typt). De leerkracht beslist dat, en
`markeer` (hieronder) zet het op het document in `turn_history`: het veld
`excluded`, met de reden, de kenmerken en de datum van de beslissing,
bijvoorbeeld `{"reason": "chatbot", "signs": ["vet", "snel"],
"decidedAt": "2026-11-25"}` (`rules.is_excluded`).

De oefening blijft in het logboek, maar geeft geen signalen en geen
transfer-krediet. Ze verhoogt μ niet, geeft geen stempel en geen hoogste
niveau, en telt niet als eigen vraag. Ook een fout antwoord en een
neutraal oordeel erop tellen niet. Ze is wel een oefening op zich: ze
beëindigt de keten van vervolgvragen van de vraag ervoor, zoals elke vraag.
Een vervolgvraag op een gemarkeerde oefening laat haar dus niet als juist
tellen (#326). Een vervolgvraag die zelf niet gemarkeerd is, telt wel, als
vervolgvraag: dat is het eigen antwoord van de leerling. Een gemarkeerde
vervolgvraag telt niet, en maakt ook geen half juiste eigen vraag af; een
volgende vervolgvraag in dezelfde keten kan dat nog wel.

`draft`, `what-if`, `validate` en `replay-beliefs` lezen het allemaal zo:
`rules.replay` slaat ze standaard over. `rules.replay(skip_excluded=
False)` leest ze zoals de app ze las, en noteert per leerdoel de eerste
gemarkeerde oefening die erop schreef (`LoState.first_excluded_at`): dat is
de herspeling *met*, waarmee `replay-beliefs --uitgesloten` vergelijkt.
Zonder markering verandert er niets: geen stempel, geen punt.

Wat erbij komt in de uitvoer:

- het concept noemt per leerling hoeveel oefeningen niet meetellen, per
  reden (*Telt niet mee*, en in het overzicht). Ze blijven in de tijdlijn,
  het profiel en de fossielen, en in *oefeningen deze periode* op het
  voorstel: de leerling maakte ze, zoals de app ze telt;
- `validate` noemt de leerlingen met gemarkeerde oefeningen. De app kent de
  markering niet: een document waar zo'n oefening bewijs gaf, wijkt af tot
  `replay-beliefs --uitgesloten` het verlaagt;
- `trace` zet "telt niet" bij zo'n oefening.

De app leest het veld nergens. Badges en XP blijven staan, en een
gepubliceerd rapport verandert niet vanzelf: een nieuw concept, en daarna
`apply` en Vrijgeven, wel.

`eval11` (2026-11-21,
#327) laat de **bewaking van beheerst** (`eval9`, hieronder) de stempel
van het document lezen, zoals de app: `isMastered` leest
`everMasteredBelief`, de stempel op het document. `validate` en
`replay-beliefs` geven die stempels mee aan de herspeling
(`rules.replay(stamps=...)`, `evaluate.doc_stamps`). Een stempel telt
vanaf het moment erna: de app stempelt een seconde of zo na `turnAt`.

Tot `eval10` keek de bewaking alleen naar de stempel van de herspeling.
Met `--regels 1.1` heeft die geen dunne stempel van vóór 1.1 (minder dan
twee juiste eigen vragen): 1.1 geeft hem niet, het document houdt hem
(#168). Op build 2.15.0 bewaakte de app zo'n leerdoel en vergat de
herspeling: vier documenten in 6WEWI weken af in μ (2026-11-20). Met de
stempels van de documenten toont `validate --regels 1.1` geen afwijking
in μ meer, in 6EWI (579 documenten) noch in 6WEWI (1658). Geen stempel
en geen punt verschuift, en `lo_beliefs` hoeft niet herschreven te
worden: de documenten zijn wat de app rekende. De droge run van
`replay-beliefs --regels 1.1` wil op 21-11 nog 13 documenten herschrijven
(3 in 6EWI, 10 in 6WEWI), alleen α/β en met |Δμ| < 0,01. Dat komt niet
van de bewaking: de herschrijving van 09-11 liet `lastUpdatedAt` staan,
en de app liet daarna vervallen vanaf een andere klok dan de herspeling
(#328; *De klok van α en β*, onder `replay-beliefs`).

`draft` en `what-if` geven geen stempels mee: het concept herspeelt per
build, alleen uit de log. Ook die herspeling mist stempels die op het
document staan (55 documenten in 6WEWI, 24 in 6EWI op 20-11). Op 52 en 24
daarvan zijn het stempels van 1.1: `replay-beliefs --regels 1.1` schreef
ze op 09-11 (*stempel erbij*, *stempel vroeger*), of de app zette ze
sindsdien op documenten die van die herschrijving afstammen. De
herspeling met 1.1 geeft elk ervan op hetzelfde moment. De andere drie
in 6WEWI zijn stempels van september van een build zonder
`clientVersion`, met de oude rekenregels (`replay(asymmetric=False,
drop_incidental_negatives=False)` geeft ze op hetzelfde moment). Het
concept telt zulke stempels niet (*stempel erbij met --regels 1.1*,
hieronder). De stempels van de documenten in de bewaking van het concept
veranderden op 21-11 geen stempel en geen μ.

`eval10` (2026-11-20,
#326) telt een **juiste vervolgvraag na een half juist antwoord** zoals de
app vanaf de build die het bracht (2.16.0, `rules.FOLLOW_UP_RIGHT_FROM`,
`rules.follow_up_counts`): was het antwoord op een eigen vraag `partial`,
en is een vervolgvraag erop `correct` met als eerste signaal op dat
leerdoel een positief, dan telt die eigen vraag als juist
(`LoState.own_right` + 1, en `own_right_open` + 1 als ze geen
meerkeuzevraag was). Eén keer per eigen vraag, ook in een keten van twee
vervolgvragen; zonder beperking per leerdoel. Het gewicht van de
vervolgvraag verandert niet. De leerkracht koos op 2026-11-20 dat de
regel alleen vooruit geldt: een oefening van een oudere build herspeelt
zonder, ook met `--regels 1.1`, dus `lo_beliefs` hoeft niet herschreven
te worden. `Variant(follow_up_after_partial=True)` zet de regel op elke
beurt aan, `False` op geen enkele. Op de klasdata van builds ≥ 2.13.0
(stand 20-11 's avonds) telt hij 69 vervolgvragen mee en vallen 17
stempels vroeger, geen enkele later; `validate` geeft hetzelfde als met
`eval9`, want er is nog geen oefening van 2.16.0.

`eval9` (2026-11-19,
#311) volgt de **bewaking van beheerst** van de app vanaf de build die ze
bracht (2.15.0, `rules.MASTERY_GUARD_FROM`, `rules.mastery_guard`): krijgt
een leerdoel dat op dat moment beheerst is een signaal dat niet negatief
is (de vraag zelf, een vervolgvraag, een signaal van opzij,
transfer-krediet), dan rekent de herspeling eerst met vergeten; zou het
leerdoel daardoor onder μ 0,80 of onder bewijs 5,75 komen, dan komt het
bewijs erbij zonder te vergeten (CONDUCTOR_POLICY §3.4). Een negatief
signaal vergeet zoals voorheen. De regel werkt alleen op een leerdoel dat
al beheerst is, en dat heeft zijn stempel al: geen stempel verschuift, dus
M en P veranderen niet. Wat wel verandert is (α, β) van zo'n leerdoel, en
dat vergelijkt `validate`. Een oefening van een oudere build herspeelt
zonder de bewaking, ook met `--regels 1.1`: de documenten die
`replay-beliefs --regels 1.1` bij de release van 1.1 schreef, en de builds
2.13 en 2.14, hadden ze niet. `lo_beliefs` hoeft dus niet herschreven te
worden. Het is variant "C breed" van de herspeling bij #311, de keuze van
de leerkracht op 2026-11-18.

`eval8` (2026-11-08,
#278) volgt het **vergeten per antwoord** van de app vanaf de build die het
bracht (2.13.0, `rules.RULES_11_FROM`): vóór nieuw bewijs krimpt wat een
leerdoel boven de prior heeft met λ = 0,7 (`rules.FORGET`), bij elk signaal
dat gewicht heeft. Dat is de vraag zelf, een vervolgvraag, een signaal van
opzij en transfer-krediet; een neutraal signaal krimpt niets. Het plafond
van 20 blijft als vangnet, maar wordt bijna niet meer bereikt: het bewijs
blijft onder 14. Het is de variant `forget=0.7` van de herspeling (#248),
die de leerkracht op 2026-11-08 koos: ze vond 55 van de 68 leerdoelen die
hij met de hand meetelde, zonder de controlegroep op te drijven.

Wat dat doet met μ: de eerste antwoorden wegen minder naarmate er meer
volgen, juist en fout. Vijf fout en dan vier juist is "heeft het nu door",
niet "kan het voor 45%". Een nieuw leerdoel vraagt thuis op gemiddeld
drie juiste antwoorden voor de stempel in plaats van twee, op moeilijk of
in de les nog altijd twee.

Zoals bij `eval7` hangt de regel af van de build die de oefening schreef
(`clientVersion`, `rules.rules_11`): een oefening van een oudere build
herspeelt zoals die build rekende, dus elke stempel van vóór de release
blijft staan, en `validate` vergelijkt met wat de app schreef.
`Variant(as_11=True)` herspeelt elke oefening met 1.1, ook die van
vroeger: wat 1.1 met dezelfde antwoorden gemaakt zou hebben.

Ook de regel voor **vastgelopen** veranderde (CONDUCTOR_POLICY §4.4):
minstens 6 eigen vragen en μ < 0,6, in plaats van α + β ≥ 10 of de
verzadigde tak bij het plafond. Vastgelopen raakt M en P niet, dus de
herspeling rekent het niet. Ze telt wel de eigen vragen per leerdoel
(`LoState.own_questions`), zoals de app ze bewaart (`ownQuestions` op
`lo_beliefs`): een rechtstreekse vraag met het leerdoel als doel, geen
vervolgvraag, één per vraag, welke kant het antwoord ook uitging.
`replay-beliefs` vult die telling aan, en herspeelt met `--regels 1.1`
ook de oefeningen van vóór 1.1 met vergeten (#281, hieronder).

Dezelfde build brengt **#279**, in dezelfde regelversie:

- **Een juiste meerkeuzevraag weegt ×0,5** (`rules.MCQ_POSITIVE`): elk
  positief signaal van een beurt met `questionType` `mcQuestion`, of de
  sleutel van de vragenbank het gaf of de grader, op het doel-LO en van
  opzij. Een negatief signaal weegt zoals voorheen, en een vervolgvraag op
  een meerkeuzevraag ook: dat antwoord is vrije tekst. Transfer-krediet is
  geen signaal van de beurt en verandert niet.
- **Een vierde voorwaarde voor de stempel**: minstens 2 eigen vragen juist
  (`rules.STAMP_OWN_RIGHT_MIN`), waarvan minstens 1 geen meerkeuzevraag
  (`rules.STAMP_OWN_RIGHT_NON_MCQ_MIN`). *Juist* is `correct` met een
  positief signaal op het leerdoel, één per vraag; een signaal van opzij
  telt niet mee. Een stempel die er al is, blijft staan.

De herspeling telt de juiste eigen vragen over het hele logboek, elke build
(`LoState.own_right`, `LoState.own_right_open`), zoals de app ze bewaart
(`ownQuestionsRight`, `ownQuestionsRightNonMcq` op `lo_beliefs`). De app
begint haar telling bij de release: een document zonder de tellingen leest
ze als 0, en een document met een stempel maar zonder tellingen houdt ze
weg, zodat #275 een stempel van vóór 1.1 niet voor een dunne aanziet. Tot
`replay-beliefs` ze aanvult (#281, hieronder), kan `validate` op een oefening van 1.1
een stempel vroeger herspelen dan de app hem zette: de herspeling kent de
juiste eigen vragen van vóór de release, de app niet. Met de rest van 1.1
is het de variant `min_own_right=2, min_open_right=1, mcq_positive=0.5` van
de herspeling (#248).

En **#275**, ook in dezelfde regelversie, verandert welke vragen de app
stelt, niet wat een antwoord met een overtuiging doet: vastgelopen
leerdoelen, open kernleerdoelen (ook van eerdere hoofddoelen) en dunne
stempels van vóór 1.1 komen terug als controlevraag, een vastgelopen
leerdoel eerst een niveau lager. Elke herspeelde beurt zegt al wat er
gevraagd werd (`difficulty`, `calibrationBefore`, `subgoalId`,
`activeSubgoalId`), dus de herspeling heeft er geen eigen regel voor. Een
controlevraag over een ander hoofddoel leest ze zoals de app: het doel-LO
rechtstreeks, de andere signalen van dat hoofddoel vallen weg
(`TurnScope.reading`). Wat erbij komt:

- `DirectAnswer.recheck_rule`: waarom de controlevraag het leerdoel
  terugbracht (`recheckRule` op de beurt: `open`, `nearGoal`,
  `unconfirmed`, `stuck` of `thin`; leeg voor een andere vraag en voor een
  controlevraag van vóór het veld).
- `rules.is_stuck(lo, now=None)`: de regel van de app voor vastgelopen
  (`rules.STUCK_OWN_QUESTIONS_MIN` eigen vragen en μ onder
  `rules.STUCK_MEAN`, met decay tot `now` als je dat meegeeft).
- `rules.is_thin_stamp(lo)`: een stempel op minder dan
  `rules.STAMP_OWN_RIGHT_MIN` juiste eigen vragen. In de herspeling zijn
  de tellingen altijd bekend; in de app is een document zonder tellingen
  geen dunne stempel, tot `replay-beliefs` ze aanvult (#281). De droge run
  van `replay-beliefs` telt met dezelfde regels hoeveel leerdoelen
  vastgelopen of dun aangetoond worden (hieronder).

## Regelversie `1.0.23-eval7`

PUNTENFORMULE v1.0.23, herspeeld uit `turn_history`. `eval7`
(2026-10-21, #276) volgt de stempel van de app vanaf de build die hem
herstelde (2.12.0, `rules.STAMP_RULES_276_FROM`): een leerdoel is
aangetoond vanaf **bewijs 5,75** in plaats van 4, dus na twee juiste
antwoorden in plaats van één, en een signaal op een **ander leerdoel van
het actieve subdoel** dan het doel van de vraag beweegt geen ratchet meer
(voorwaarde 3 en het hoogste niveau). Het gewicht van zo'n signaal blijft.
Sinds `eval6` weegt een oefening in de les ×1,25, en daarmee gaf één
sterk juist antwoord op moeilijk al μ 0,82 en bewijs 5,5: een stempel op
één vraag. Herspeeld op 21-10 viel 57% van de stempels sinds 05-10 op het
eerste signaal, tegen 13% ervoor.

Welke regel geldt, hangt af van de build die de oefening schreef
(`clientVersion`, `rules.stamp_rules_276`), niet van de datum: een
oefening van een oudere build, of zonder `clientVersion`, herspeelt zoals
die build stempelde. Zo blijft elke stempel van vóór de release staan,
zoals in de app (#168), en `validate` vergelijkt met wat de app schreef.
M en P kunnen voor nieuwe oefeningen lager uitvallen: een leerdoel met
één juist antwoord telt niet meer.

## Regelversie `1.0.19-eval6`

PUNTENFORMULE v1.0.19, herspeeld uit `turn_history`. `eval6`
(2026-10-04, #219) weegt een **oefening onder toezicht ×1,25**, zoals de
app (`PolicyConstants.supervisedWeightFactor`): elk signaal van die
oefening en haar transfer-krediet, juist en fout. Een oefening thuis weegt
×1,0. De leerkracht besliste op 2026-10-04 om de factor te houden zoals hij
was, in plaats van de les op ×1,0 en thuis op ×0,8 te zetten: thuiswerk
wordt nooit afgewaardeerd.

Onder toezicht betekent sinds #219: **binnen de lestijd van de klas**. De
lessen staan per klas in het doc `classes` in de container `config`
(#218, de tab Klassen); een oefening telt vanaf 10 minuten voor het begin
van een les tot 10 minuten na het einde. Waar de leerling zat, speelt geen
rol: wie ziek thuis op het lesuur oefent, telt ook. Tot #219 wachtte de app
op Anchor, en stond elke oefening op `home`. De herspeling leest die oudere
oefeningen met dezelfde regel (`rules.by_timetable`): `turnAt` in Belgische
tijd tegen de lessen van de klas zoals het doc ze nu heeft. Een oefening
die de app als `supervised` bewaarde, blijft onder toezicht, ook als haar
les sindsdien verschoof. Zo zijn de weging en de telling op het voorstel
hetzelfde over het hele jaar, zonder `turn_history` te herschrijven. M en P
kunnen bewegen: een antwoord in de les weegt zwaarder, in beide
richtingen.

Een klas zonder lesuren kan sinds #365 alles als les laten tellen:
`alwaysLesson: true` op haar entry in het doc (het vinkje op de tab
Klassen, de klas van de middenjury). Dan is elke oefening onder toezicht,
ook die van vóór het vinkje, en tellen haar opgeslagen lessen niet meer
(`rules.always_lesson`; `rules.supervision_of` geeft `draft` en `what-if`
de regel met de lessen en de vlag samen). Het concept zegt dan bovenaan
dat het een klas zonder lesuren is, en de lijn *Mee op het voorstel* telt
de oefeningen deze periode zonder 'onder toezicht' en 'thuis', zoals de
app. Het weigeren van `replay-beliefs --apply` in de lestijd leest de
opgeslagen lessen, niet de vlag: een klas zonder lesuren heeft geen uur
om af te wachten, en een leerling die net werkt, houdt het nog altijd
tegen. `replay-beliefs` en `validate` herspelen zelf met de bewaarde
herkomst, zoals de app de documenten schreef.

De Belgische tijd komt uit de standaardbibliotheek
(`rules.belgian_time`): UTC+1, en UTC+2 van de laatste zondag van maart tot
de laatste zondag van oktober, telkens om 01:00 UTC. `zoneinfo` zou het
ook kunnen, maar heeft op Windows geen tijdzonegegevens zonder het pakket
`tzdata`. Een test vergelijkt de twee waar die gegevens er wel zijn.

`validate` weegt anders dan `draft`: een oefening telt daar alleen als
onder toezicht als de app ze zo bewaarde. Dat woog de app toen ze het
document in `lo_beliefs` schreef, en dat vergelijkt `validate`.

`eval5`
(2026-10-04, #204) slaat een **neutraal signaal van opzij** over: een
signaal op een leerdoel van een eerder subdoel (CONDUCTOR_POLICY §2.4)
dat niets zegt. Niemand vroeg naar dat leerdoel en de grader zag niets,
dus de app schrijft het sinds #204 niet meer: geen document op de prior,
geen klok, alleen een regel in het log. `eval4` schreef het, zoals de app
toen: een leerdoel dat alleen zo'n signaal kreeg, telde als bevraagd, en
een oud leerdoel als niet verouderd. M en P veranderen niet: een neutraal
signaal weegt niets, en verval na verval is exact hetzelfde verval. Wel
kunnen *verouderd* en *nooit bevraagd* op het voorstel veranderen. Een
telling op de live data (alleen lezen, 2026-09-24): 12 zulke signalen in
6EWI en 6WEWI samen, en geen leerdoel kreeg er een document door dat het
anders niet had.

`eval4` (2026-09-24, #202) herspeelt een rechtstreeks **neutraal
signaal** zoals de app het schrijft (CONDUCTOR_POLICY §3.1). Het weegt
niets, maar het is wel een schrijving: μ en het bewijs vervallen tot dat
moment, de klok verspringt, en een leerdoel zonder document krijgt er
een op de prior. Een rechtstreeks neutraal signaal verzet ook de klok
van de controlevraag (`lastProbedAt`) en wist de markering voor een
opfrisvraag (`regressedAt`), welke kant het antwoord ook uitging. `eval3` sloeg
neutrale signalen over. Het gaf dan een te vroege klok als de laatste
schrijving neutraal was. Een leerdoel dat alleen neutrale signalen
kreeg, stond als nooit bevraagd en verouderd, terwijl de app er een
document voor heeft. M en P veranderen niet: een neutraal signaal weegt
niets, en verval na verval is exact hetzelfde verval. Wel kunnen
*verouderd* en *nooit bevraagd* op het voorstel veranderen, en in de
diagnostiek het aantal vragen en de datum van de laatste vraag. Een
getrouwheidscorrectie, geen regelwijziging.

v1.0.17 en v1.0.18
(#187, #188) veranderen niets aan M of P; ze voegen de **controlevraag**
toe: een rechtstreekse vraag over een leerdoel van een eerder subdoel,
midden in het werk aan een ander. `eval3` (2026-09-24, #195) leest die
oefeningen, en de **opfrisvragen** die op dezelfde manier werken, zoals de
app ze verwerkt (`rules.turn_scope`): de vraag telt rechtstreeks voor haar
eigen leerdoel, en elk ander signaal van die oefening telt tegenover het
subdoel waar de leerling mee bezig was (`activeSubgoalId`). `eval2` nam
het oude subdoel (`subgoalId`) voor het actieve: een ander leerdoel van
dat oude subdoel telde als rechtstreekse vraag (op het gevraagde niveau,
met hoogste niveau en stempel), en een leerdoel van het subdoel dat echt
actief was, viel weg als verwijzing vooruit. Ook de diagnostiek leest zo
(*weggegooide signalen*, *onderdelen afgerond*). Een
getrouwheidscorrectie, geen regelwijziging.

`eval2` (2026-09-23) veranderde evenmin iets aan de formule: de
herspeling past sindsdien ook het transfer-krediet toe dat de app logde
(`transferCredits`, CONDUCTOR_POLICY
§3.7) en dat `eval1` oversloeg — een getrouwheidscorrectie op de
herspeling, geen regelwijziging. Voor het overige rekent ze exact wat
`1.0.10-eval1` rekende: dat was v1.0.10 met drie afwijkingen (beslist
2026-09-23, zie #167, #168, #169) en één kader, en de formule heeft ze
intussen alle vier overgenomen (v1.0.12–v1.0.14 en v1.0.16):

1. **Asymmetrische moeilijkheidsfactor.** Fout op `hard` ×0,6, op `easy`
   ×1,4; juist ongewijzigd. μ wordt niveaubewust: 0,80 = ~63% op hard, 80%
   op medium, ~90% op easy. De kalibratieladder (die je tussen 40% en 75%
   parkeert) kan je zo niet meer uit je beheersing duwen.
2. **Eenrichtingsstempel.** Aangetoond = ooit aan de drie voorwaarden
   voldaan (μ ≥ 0,80, bewijs ≥ 4, positief op kalibratie). Latere daling
   telt niet voor het punt; ze stuurt de opfrisvragen.
3. **Incidentele negatieven zijn geen bewijs.** Een opmerking van de grader
   over een leerdoel uit een eerder subdoel, terwijl een ander antwoord
   beoordeeld werd, schrijft niets naar β. Positieven blijven (transfer).
4. **P = M.** Het punt is de beheersingsscore op de stempels. In
   `1.0.10-eval1` was dat een kader (M_start = 0 voor een eerste rapport,
   dus G = M/100 en het 60/40-mengsel viel samen tot M); sinds v1.0.16
   (#191) is het de regel: de groeiterm G en M_start zijn uit de formule,
   in de app net zo.

Verder identiek aan de app: prior (1,1), vergeten per antwoord met λ = 0,7
voor een oefening van 1.1 (sinds `eval8`), de bewaking van beheerst vanaf
build 2.15.0 (sinds `eval9`; in `validate` en `replay-beliefs` ook op de
stempel van het document, sinds `eval11`), een juiste vervolgvraag na een half juiste
eigen vraag als juiste eigen vraag vanaf build 2.16.0 (sinds `eval10`),
plafond 20 met krimp-dan-optel,
de toezichtfactor ×1,25 binnen de lestijd van de klas (sinds `eval6`),
decay bij elke schrijving (halveringstijd 60 d), vervolgvragen afgetopt op
zwak en gerekend als gemiddeld, incidentele signalen alleen binnen hetzelfde
doel en alleen naar een eerder subdoel, transfer-krediet zoals gelogd (een
zwak positief op gemiddeld), opfris- en controlevragen als rechtstreekse
meting van hun leerdoel (sinds `eval3`), een rechtstreeks neutraal
signaal als schrijving zonder gewicht (sinds `eval4`) en een neutraal
signaal van opzij als niets (sinds `eval5`), kern telt alleen met hoogste
niveau ≥ verwacht niveau, `M = 50·k + 50·k·(0,6·u + 0,4·d)`.

## Wat de diagnostiek kan dat de app niet kan

- **per lesdag**: oefeningen, % juist, kalibratie, afgeronde subdoelen — een
  leerling die van 60% naar 84% ging, zie je hier en nergens anders;
- **lessen zonder oefeningen** (#396): dagen waarop de klas werkte (minstens
  de helft, en minstens twee leerlingen) en deze leerling geen oefening
  maakte. Het concept noemt ze "geen oefeningen in de les van <datum>",
  niet *afwezig*: een leerling in de klas met een laptop die niet werkte,
  geeft in de data hetzelfde beeld als een leerling die thuis bleef;
- **verwacht niveau** (#189): in de kop van het concept en als
  `expectedDifficulty` in de sidecar, met wat het betekent: een aangetoond
  kerndoel telt pas als kern vanaf dat hoogste niveau;
- **bijna-lijst**: welke leerdoelen op 0,70–0,80 staan en hoeveel
  kernstempels nog nodig zijn om te slagen; doelen met te weinig vragen
  om ooit aangetoond te kunnen worden staan gemarkeerd — een laag punt
  door dun bevraagde extra doelen is iets anders dan een laag punt door
  gemiste kerndoelen. Per leerdoel drie regels (#189):
  - *herkomst*: waar μ vandaan komt, geteld door de herspeling zelf.
    Eerst de *eigen vragen* over het leerdoel, hoeveel daarvan juist en
    hoeveel van die juiste *open* (geen meerkeuze): `LoState.own_questions`,
    `own_right` en `own_right_open`, de tellingen die de stempel van
    formule 1.1 leest (minstens 2 juist, waarvan minstens 1 open, #279),
    bv. "4 eigen vragen (3 juist, waarvan 1 open)". Een juiste
    vervolgvraag die een deels juiste eigen vraag afmaakt, telt daar als
    juist (#326). Dan apart wat de grader over het leerdoel zei *bij
    vragen over een ander doel* (`n_other_pos`, `n_other_neg`): een
    rechtstreeks signaal bij een vraag over een ander leerdoel van
    hetzelfde subdoel, of bij een opfris- of controlevraag van het subdoel
    waar de leerling mee bezig was. Het beweegt μ, maar is geen eigen
    vraag. Tot #396 telde de herkomst die signalen mee als vragen
    (`n_direct`), zodat ze meer vragen over het doel zelf toonde dan er
    waren; op 14-12 moesten de juiste eigen vragen voor de bijna-doelen
    met de hand uit `LoState` komen. Dan vervolgvragen, incidentele
    signalen (na de filter van de app: hetzelfde doel, een eerder
    subdoel; een incidentele fout weegt niet, #167) en transfer-krediet.
    "μ 0,93, 2 vragen" las op 23-09 als twee juiste antwoorden; het waren
    twee foute en 27 incidentele juiste (#188). Alleen een eigen vraag
    geeft een hoogste niveau en kan een leerdoel aangetoond maken (#276;
    vóór 2.12.0 ook een vraag over een ander doel van het subdoel);
  - *hoogste niveau*, of "nog geen rechtstreeks juist antwoord";
  - *laatste vragen*: de laatste vijf uit `direct_signals`, per dag (ook
    een oordeel bij een vraag over een ander doel staat erin):
    ✓ juist, ✗ fout, ○ neutraal, met het niveau (e/m/h), `c` voor een
    controlevraag, `o` voor een opfrisvraag en `s` als de sleutel van de
    vragenbank besliste (`gradedByKey`). Staan er aan het eind meer
    juiste op rij dan er getoond worden, dan staat dat erbij ("de laatste
    8 juist").

  De ver-lijst toont de herkomst op één regel;
- **profiel**: denktijd, deels-juist-aandeel, score per vraagtype en per
  soort leerdoel (`recall` / `predict` / `write` / `fix`) — "leest code
  maar schrijft ze niet" staat hier in cijfers;
- **fossielen**: leerdoelen die niet aangetoond zijn en al een week niet
  bevraagd, terwijl recent werk op zijn niveau goed is (niveaugewogen
  zoals μ onder #169: 63% juist op hard telt als 0,80) — de 30-dagenregel
  voor opfrisvragen is daar te traag voor. Sinds PUNTENFORMULE v1.0.17
  (#187) stelt de app zelf een controlevraag over zo'n leerdoel wanneer μ
  op 0,70–0,80 staat (CONDUCTOR_POLICY §2.6), en sinds v1.0.18 (#188)
  ook wanneer μ boven 0,80 staat zonder rechtstreeks juist antwoord op
  niveau (of zonder ratel); een fossiel dat hier nog opduikt, lag
  daarbuiten of kreeg die vraag nog niet;
- **weggegooide signalen**: oordelen van de grader over de leerdoelen van
  deze mijlpaal terwijl de leerling in een ander doel werkte; de app laat
  ze vallen. Let op: hun frequentie verschilt sterk per sessie (vraagtype?
  grader-versie?) — informatief, geen bewijs;
- **oefeningen die niet telden voor hun leerdoel** (#225): rechtstreekse
  vragen zonder signaal op het eigen leerdoel (`targetLOIds` onder
  `subgoalId`) in `loSignals`. Rechtstreeks: geen vervolgvraag, geen
  opfris- of controlevraag, geen auditrecord. Per leerdoel: hoeveel,
  hoeveel juist, op welke dagen, en of het een leerdoel van de mijlpaal
  is; in het overzicht als signaal. De oorzaak is de app of de grader:
  tot #225 bleef na *Verder* en het laatste subdoel van een doel het
  oude doel actief, en gooide de app elk oordeel op het nieuwe subdoel
  weg (sinds #225 staat dat ook als `targetSignalLost` op de oefening);
  een grader kan het gevraagde leerdoel ook gewoon overslaan. Wat weg
  is, komt niet terug: de oefening bewaart alleen `overallQuality` en
  de signalen die bleven. Viel elk signaal weg, dan landde het zwakke
  terugvalsignaal op het eigen leerdoel, en staat de oefening er niet
  bij. De herspeling verandert niet (geen nieuwe regelversie): wat de
  leerkracht met zo'n reeks doet, is een aanpassing met een reden.

## `what-if`: wat een aanpassing oplevert

Telt de leerkracht een doel mee dat de regel niet telt, dan geeft
`what-if` het getal: `rules.score` op dezelfde herspeling als `draft`,
met de genoemde leerdoelen als aangetoond geteld en hun hoogste niveau
opgetrokken tot het verwachte als het lager of leeg is
(`rules.score_counting`, #189). Zo komt ook het getal van een aanpassing
uit `rules.py`, en forceert niemand zelf een toestand.

```
python tooling/evaluation/evaluate.py what-if --klas 6WEWI --leerling <naam> --tel write_simple_script,sg-id/lo_id
```

`--leerling` is de volledige naam, een deel ervan of de uid; `--tel` een
of meer leerdoelen van de mijlpaal, als `lo_id` of `subdoel/lo_id`. Het
commando toont kern, uitbreiding, moeilijk, M en punt, nu en met die
doelen meegeteld, en per doel de herkomst en wat er geteld werd. Het
leest alleen; de aanpassing zelf gaat, met haar reden, als
`adjustedGrade` en `adjustmentNote` in de sidecar.

De skill gebruikt het ook na de beslissingen van de leerkracht (#190):
voldoet een doel bij een andere leerling aan dezelfde maat (μ, hoogste
niveau, aantal vragen, laatste vragen, signalen van elders), dan noemt ze
het met het punt van `what-if`. Geef in `--tel` alle doelen die bij die
leerling meetellen samen; het punt is geen som van losse doelen. De rij
*meegeteld* is ook wat de verantwoording noemt ("18 van de 19"): de
leerling ziet `adjustedGrade` met de verantwoording en de reden. Het
voorstel zelf houdt de tellingen van de regel (`computed` in de sidecar),
en die toont het rapport dichtgeklapt onder *Hoe dit punt berekend is*;
de reden zegt welke doelen meetellen en waarom.

## Woorden

De leerkracht leest het concept, dus de app-woorden zijn daar vertaald.
Een turn uit `turn_history` is een **oefening**, behalve een
**auditrecord**: wat de app schrijft bij lege leerdoelen of een
doorverwijzing na een verwijderd subdoel (CONDUCTOR_POLICY §8.1). Er werd
geen vraag gesteld (`questionType` is leeg), en zijn `wrong` en `medium`
zijn opvulling. De app telt het nergens mee, en het concept laat het
overal weg (`rules.is_audit`, #201): niet in de tijdlijn, het profiel of
de fossielen, niet als lesdag of aanwezigheid, niet als niveau, niet in
de tellingen op het voorstel. Een directe vraag over
een leerdoel is een **vraag**. Het hoogste niveau waarop een leerdoel
juist beantwoord werd (`highestPositiveDifficulty`; PUNTENFORMULE §2.5
noemt dat "ratel", een vertaling van *ratchet* die niemand herkent) is
het **hoogste niveau**.

## `lastProbedAt` aanvullen na de release

Sinds #187 bewaart de app per leerdoel `lastProbedAt`: de laatste
rechtstreekse vraag, de klok van de controlevraag. Een ouder document
heeft dat veld niet. De app leest dan `lastUpdatedAt` wanneer het
leerdoel ooit zelf bevraagd werd, dus komt een controlevraag hoogstens
te laat, nooit te vroeg. `LoState.last_direct_at` is dezelfde klok,
herspeeld uit `turn_history`.

Het aanvullen hoort bij de eenmalige herspeling van `lo_beliefs` na de
release, die de gebruiker zelf draait (#195). Sinds #275 doet
`replay-beliefs` (hieronder) het mee: de controlevraag reikt nu ook tot
eerdere hoofddoelen, waar de documenten zonder het veld liggen (bij 6 van
de 8 gevallen van #247). Daarbij geldt:

- kies de weging van de oefeningen van vóór #219. `rules.replay` weegt
  standaard zoals de app ze bewaarde (alles thuis, ×1,0), zoals
  `validate`. Met `supervised=rules.by_timetable(...)` weegt het ze
  volgens het lesrooster, zoals het concept. Dan leest de tutor dezelfde
  overtuigingen als de evaluatie, maar `validate` toont die documenten
  daarna als afwijking;
- herspeel met `eval4` of later. `eval2` gaf de andere leerdoelen van
  het subdoel van een opfris- of controlevraag een te late klok, en een
  leerdoel van het actieve subdoel een te vroege of geen klok. `eval3`
  sloeg neutrale signalen over, die de app wel als rechtstreekse vraag
  telt (#202). Was de laatste rechtstreekse vraag neutraal, dan gaf het
  een te vroege klok: hoogstens één controlevraag te vroeg. Een leerdoel
  met alleen neutrale rechtstreekse vragen kreeg geen klok;
- schrijf het veld alleen op documenten die het nog niet hebben. Wat de
  app zelf schreef, gaat voor;
- laat het weg als `last_direct_at` leeg is. Dan werd het leerdoel nooit
  rechtstreeks bevraagd, en zo leest de app het al;
- zoals bij de vorige herspeling: eerst `backup`, dan `If-Match`, en
  buiten de lesuren.

## `validate`: de herspeling tegenover de opslag

`validate` herspeelt elke leerling met dezelfde `rules.replay` als
`draft`, en telt per leerling de documenten in `lo_beliefs` waarvan μ
meer dan 0,01 afwijkt of het hoogste niveau anders is. Tot #203
herspeelde het met de rekenregels van vóór #167 en #169 (symmetrische
factor, incidentele negatieven als bewijs). Dan telde elk document met
een fout op `easy` of `hard`, of met een incidenteel negatief, als
afwijking, ook bij een leerling op de huidige build. Tot `eval4` (#202)
sloeg de herspeling neutrale signalen over. Een document dat de app het
laatst op een neutraal signaal schreef, week dan af: de app liet μ tot
dat moment vervallen, de herspeling niet. En een document dat alleen
neutrale signalen kreeg, werd niet vergeleken. Sinds `eval5` (#204) geldt
dat weer voor een neutraal signaal **van opzij**, dat een build van vóór
#204 nog schreef: een document dat alleen zo'n signaal kreeg, staat op de
prior en wordt niet vergeleken, en een document dat er laatst op
geschreven werd, kan licht afwijken.

De kolom **laatste build** is de `clientVersion` op de laatste oefening
(#165). Elke build die dat veld schrijft (vanaf 2.6.0) rekent met #167 en
#169. `oud` is een build zonder dat veld, die nog met de oude regels
rekent; `geen` betekent geen oefeningen.

**Waarom niet elke oefening met de regels van haar eigen build.** De
eenmalige herschrijving van `lo_beliefs` op 2026-09-23 rekende de
documenten van elke leerling op een client sinds #108 opnieuw uit, uit de
hele log en met de regels van #167 en #169. Wat er nog van de oude regels
in de opslag staat, schreef een oude build daarna, of het staat op een
document dat de herschrijving oversloeg. Dat moet `validate` tonen. Wie
de oefeningen zonder `clientVersion` met de oude regels herspeelt, ziet
elk herschreven document als afwijking.

Een afwijking betekent dus:

- een oude build schreef het document na de herschrijving (laatste build
  `oud`), of een client van vóór #108, die nog niet herschreven is
  (Grenzen; `replay-beliefs` herschrijft het, hieronder);
- het document werd met een oudere herspeling herschreven. De
  herschrijving van 2026-09-23 gebruikte `eval2`, dat een opfrisvraag
  anders las dan `eval3` (#195) en neutrale signalen oversloeg (#202).
  Zulke documenten kunnen afwijken tot de herspeling na de release, met
  `eval4` of later (hierboven);
- een document waarvan `lastUpdatedAt` niet bij α en β past: de
  herschrijving van 09-11 liet de klok van de app staan bij de getallen
  van de herspeling (#328, *De klok van α en β* hieronder);
- iets wat de log niet draagt: een signaal meer of minder dan gelogd;
- een oefening die niet meetelt (#342): de app telde ze mee, de herspeling
  niet, tot `replay-beliefs --uitgesloten` het document verlaagt.

**`--regels 1.1`** (#281) herspeelt elke oefening met de regels van 1.1,
ook die van een build van vóór 2.13.0 (`rules.Variant(as_11=True)`): de
herspeling die `replay-beliefs --regels 1.1` schrijft. Na zo'n
herschrijving bij de release is dat de vergelijking die past. Zonder de
vlag leest elk herschreven document als afwijking, want dan herspeelt een
oefening van vóór 2.13.0 zonder vergeten. Het concept herspeelt altijd
per build; de vlag bestaat alleen op `validate` en `replay-beliefs`.
Het hoogste niveau vergelijkt `validate` dan met het hoogste van de
herspeling met 1.1 en die per build: een build van vóór #276 hief het op
elk rechtstreeks signaal, 1.1 alleen op het doel van de vraag, en
`replay-beliefs` verlaagt het nooit (`--uitgesloten` alleen tot dat
hoogste van de twee zonder de gemarkeerde oefeningen, #351). Op 6EWI en
6WEWI (2026-11-08) gaf een herschrijving in het geheugen zo geen enkele
afwijking in μ, en in het hoogste niveau dezelfde twee als per build.

**Op één klok** (sinds #328, `evaluate.mean_deviation`). `validate`
vergelijkt μ van het document en van de herspeling, elk vervallen tot de
laatste van de twee klokken: `lastUpdatedAt` van het document en de
laatste schrijving van de herspeling (`LoState.last_at`). Daar begint de
volgende schrijving van de app, en daar zet `replay-beliefs` α en β
(hieronder). Tot #328 vergeleek het de getallen zoals ze opgeslagen
waren, alsof de twee klokken samenvielen.

## `replay-beliefs`: `lo_beliefs` herstellen uit de herspeling

Een build van vóór #108 schreef leerdoelen zonder `firstMasteredAt` en
`highestPositiveDifficulty`, en rekende met de oude regels (symmetrische
factor, incidentele negatieven als bewijs). De eenmalige herschrijving van
2026-09-23 sloeg de leerlingen op zo'n build over, en haar script stond in
een scratchpad dat niet meer bestaat. `replay-beliefs` (#242) doet die
herschrijving opnieuw, als commando:

```
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI                        # droog: wat zou veranderen
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI --leerling <naam> ...  # een of meer leerlingen
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI --regels 1.1           # droog, elke oefening met 1.1
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI --apply               # schrijven, buiten de lesuren
```

Het herspeelt met dezelfde `rules.replay` als `validate`, met dezelfde
`--regels`: een oefening weegt alleen als onder toezicht als de app ze zo
bewaarde. Zo toont `validate` daarna geen afwijking meer op die
documenten. Op elk document in `lo_beliefs` dat de herspeling bereikt,
schrijft het deze velden (`BELIEF_FIELDS`), en niets anders:

- `alpha` en `beta`: die van de herspeling, op de klok van het document
  (sinds #328, *De klok van α en β* hieronder). Liggen ze daar binnen
  1e-4 van de opgeslagen, dan blijven die staan: het zijn dezelfde
  getallen, twee keer berekend (Dart en Python ronden anders af in de
  laatste cijfers). Op 6EWI bleef dat onder 1e-5, en lag elke echte
  afwijking boven 1e-2;
- `lastUpdatedAt` (sinds #328): alleen met nieuwe α en β, en alleen waar
  de herspeling het leerdoel later schreef dan de app;
- `firstMasteredAt`: de vroegste van de opgeslagen en de herspeelde
  stempel, per oefening. De herspeling stempelt op `turnAt`, de app
  wanneer ze schrijft: op dezelfde oefening blijft de stempel van de app.
  Nooit leeg: een stempel die de herspeling niet haalt, blijft staan. Een
  oud document zonder het veld dat de app als aangetoond leest
  (`belief_math.everMasteredBelief`), krijgt bij haar volgende schrijving
  de stempel op `lastUpdatedAt`. Zouden de tellingen hieronder of de
  nieuwe α en β die lezing beëindigen, of een latere `lastUpdatedAt` die
  stempel verschuiven, dan schrijft `replay-beliefs` hem zelf, zoals de
  app (*stempel vastgelegd* in de uitvoer);
- `highestPositiveDifficulty`: het hoogste van opgeslagen en herspeeld,
  nooit lager;
- `lastProbedAt` (sinds #275): de laatste rechtstreekse vraag van de
  herspeling (`LoState.last_direct_at`), alleen op een document zonder
  het veld, en niet als de herspeling er geen heeft (zie hierboven);
- `ownQuestions`, `ownQuestionsRight` en `ownQuestionsRightNonMcq` (sinds
  #281, de tellingen van 1.1): elk de grootste van de opgeslagen en de
  herspeelde telling (`LoState.own_questions`, `own_right`,
  `own_right_open`). De herspeling telt elke oefening in `turn_history`,
  ook die de app al telde. De twee juiste tellingen gaan samen, ook als 0
  op een document zonder: voor de app is een ontbrekende telling geen 0
  (#279). Een ontbrekend `ownQuestions` leest de app als 0, dus een 0
  blijft daar weg.

Stempel, hoogste niveau en tellingen zijn ook in de app eenrichting
(#168, #279): dit vult aan wat een oude build nooit schreef, en neemt niets
weg. Alle andere velden blijven zoals de app ze schreef, ook
`lastUpdatedAt` waar de app het leerdoel het laatst schreef, een
`lastProbedAt` dat er al stond, en `returnWrongAt` en
`thinCheckedAt` (#275): wat de app met een controlevraag deed, geen
overtuiging die een herspeling uitrekent. Een document dat de herspeling niet bereikt (een neutraal
signaal van opzij, geschreven door een build van vóór #204) blijft staan;
een herspeeld leerdoel zonder document krijgt er geen, dat maakt de app
bij de volgende schrijving.

**De klok van α en β** (#328). Bij haar volgende schrijving laat de app α
en β vervallen vanaf `lastUpdatedAt`; de herspeling vanaf haar eigen
laatste schrijving. Die twee klokken verschillen waar een build iets
schreef wat de herspeling niet schrijft (een incidenteel negatief van een
build zonder `clientVersion`, #167), of iets liet vallen wat de
herspeling wel leest. Tot #328 schreef `replay-beliefs` α en β van de
herspeling op haar eigen klok en liet `lastUpdatedAt` staan: de app liet
daarna over te weinig of te veel dagen vervallen. Nu:

- is de klok van het document later, dan schrijft het α en β van de
  herspeling vervallen tot die klok, en blijft `lastUpdatedAt` staan;
- is ze vroeger (of ontbreekt ze), dan schrijft het α en β van de
  herspeling met haar klok als `lastUpdatedAt`: de schrijving die de app
  gedaan zou hebben (in de uitvoer onder *α/β anders*; *klok erbij* is
  `lastProbedAt`). Een stempel die de app op een oud document op de
  oude klok zou zetten, schrijft het dan zelf (*stempel vastgelegd*).

Vervallen is samenstelbaar: wat tot een moment vervalt en van daar
verder, komt uit waar het in één keer vervalt. Zo komt de volgende
schrijving van de app uit waar de herspeling uitkomt, en vergelijkt
`validate` op diezelfde klok (hierboven).

Op de klasdata van 21-11 (`--regels 1.1`, droog) wil `replay-beliefs`
daarom 50 documenten herschrijven in 6EWI en 38 in 6WEWI, alleen α/β
(waarvan 40 met de klok in 6EWI), zonder stempel, niveau, tellingen,
plafond, vastgelopen of dun:

- 13 (3 in 6EWI, 10 in 6WEWI) schreef de app na de herschrijving van
  09-11 op build 2.14.0, vervallend vanaf de klok die die herschrijving
  liet staan. Hun klok klopt nu; een herschrijving zet ze op de waarden
  van de herspeling (|Δα| tot 0,1, |Δμ| < 0,01);
- 75 (47 in 6EWI, 28 in 6WEWI) schreef de app sinds die herschrijving
  niet meer: α en β van de herspeling, met een klok die tot 14 dagen
  vroeger of later ligt. Bij de volgende schrijving van de app worden het
  documenten als de 13 hierboven. Op 8 ervan (5 in 6EWI, 3 in 6WEWI) is
  het verschil op één klok groter dan 0,01 (tot 0,016): die toont
  `validate --regels 1.1` nu als afwijking in μ.

Geen stempel verschuift: elke stempel die de app na de herschrijving van
09-11 zette (83 in 6EWI, 336 in 6WEWI), valt op dezelfde oefening als die
van de herspeling, en de herschrijving zelf zet er geen bij of vroeger.
Een herschrijving is dus niet nodig. Wie `validate --regels 1.1` weer op
0 wil, herschrijft buiten de lesuren met `replay-beliefs --klas <klas>
--regels 1.1 --apply`.

De droge run toont per leerling de documenten, hoeveel de herspeling er
bereikt en hoeveel er zouden veranderen: stempel erbij, stempel vroeger,
hoogste niveau hoger, α/β anders, klok erbij, tellingen, met de laatste
build zoals in `validate`. Werkt een leerling nog op een build zonder
`clientVersion`, dan staat dat erbij: die build schrijft weer met de oude
regels. Drie kolommen zeggen wat de app daarna anders leest
(`evaluate.belief_effects`):

- **van plafond**: α + β stond op 18 of meer, het oude plafond waarboven
  een leerdoel niet meer gevraagd werd, en komt eronder (#278). Dat
  gebeurt met `--regels 1.1`: zonder herspeelt een oefening van vóór 1.1
  zonder vergeten;
- **vastgelopen**: geen stempel, minstens 6 eigen vragen en μ onder 0,6
  (`rules.is_stuck`, met decay tot nu). Het leerdoel komt terug als
  controlevraag, eerst een niveau lager (#275). Een document zonder
  `ownQuestions` leest 0 eigen vragen en loopt pas na zes nieuwe vast;
- **dun**: een stempel op minder dan 2 juiste eigen vragen
  (`rules.is_thin_stamp`). Het krijgt één controlevraag, een week na de
  laatste rechtstreekse vraag; de stempel blijft (#275).

**De herschrijving beslist wie dun is.** In de app is een stempel op een
document zonder de tellingen van 1.1 nooit dun: de app laat de tellingen
weg op een document met een stempel, zodat de oude stempels niet allemaal
tegelijk terugkomen (CONDUCTOR_POLICY §2.6). Vult `replay-beliefs` ze aan,
met of zonder `--regels`, dan zijn de stempels van vóór 1.1 op minder dan
twee juiste eigen vragen in de hele log dun, en de kolom *dun* telt ze.
Zonder herschrijving krijgt geen enkele zo'n controlevraag.

`--apply` weigert in de lestijd van de klas (het lesrooster, 10 minuten
marge) en als een leerling de laatste 10 minuten actief was; `--force`
schrijft toch. Anders dan `apply`: de app schrijft `lo_beliefs` terwijl
een leerling oefent. Het maakt eerst een back-up van alle
`lo_beliefs` en `grade_proposals` van de leerlingen waarvoor het schrijft
(`~/ai-tutor-backups`), en schrijft elk document met `If-Match` op de
etag waarmee het gepland werd. Schreef de app intussen, dan blijft dat
document staan en noemt de uitvoer het: draai het dan opnieuw. Daarna
`validate --klas`.

### `--regels 1.1`: herschrijven met 1.1 bij de release

Zonder vlag herspeelt `replay-beliefs` elke oefening met de regels van de
build die ze schreef, zoals het concept en `validate`. Met `--regels 1.1`
(#281) herspeelt het elke oefening met 1.1 (`rules.Variant(as_11=True)`),
ook die van vóór 2.13.0: vergeten per antwoord, een meerkeuzevraag die de
helft weegt, en de vierde voorwaarde voor de stempel. Dat haalt de
leerdoelen van het plafond, zodat ze meteen weer bewegen (#278). Wat de
leerkracht daarbij afweegt:

- *stempel erbij* telt dan ook stempels die alleen 1.1 op de oude
  antwoorden geeft. De app leest die leerdoelen daarna als aangetoond; het
  concept herspeelt per build en telt zo'n stempel niet;
- een stempel die 1.1 niet zou geven, blijft staan (#168);
- controleer daarna met `validate --regels 1.1`.

Bij de release, buiten de lestijd, per klas: eerst droog, dan schrijven,
dan controleren.

```
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI --regels 1.1
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI --regels 1.1 --apply
python tooling/evaluation/evaluate.py validate --klas 6EWI --regels 1.1
```

## `markeer`: oefeningen die niet meetellen (#342)

Een antwoord uit een chatbot telt in de app gewoon mee: het verhoogt de
overtuiging, kan een leerdoel aangetoond maken en heft het hoogste niveau
op. #334 blokkeert het plakken vanaf nu; `markeer` is er voor de antwoorden
die er al zijn. De leerkracht beslist welke oefeningen het zijn (de
diagnostiek en `trace` helpen, de beslissing is de zijne), en `markeer`
schrijft die beslissing op het document in `turn_history`.

```
python tooling/evaluation/evaluate.py markeer ~/ai-tutor-evaluaties/markeer-2026-11-25.json            # droog
python tooling/evaluation/evaluate.py markeer ~/ai-tutor-evaluaties/markeer-2026-11-25.json --apply    # schrijven
python tooling/evaluation/evaluate.py markeer ~/ai-tutor-evaluaties/markeer-2026-11-25.json --wis      # markering weghalen, droog
```

Het bestand noemt per leerling (uid) de ids van de oefeningen (de id van
hun document in `turn_history`, zoals `trace` en de diagnostiek ze vinden).
Het zijn leerlingdata, dus het staat buiten de repo: een bestand in de repo
weigert het commando.

```json
{
  "reason": "chatbot",
  "decidedAt": "2026-11-25",
  "students": {
    "<uid>": [
      {"id": "<turn_history-id>", "signs": ["vet", "snel"]},
      {"id": "<turn_history-id>", "signs": ["aanspreking"], "reason": "geplakt"},
      "<turn_history-id>"
    ]
  }
}
```

- `reason` geldt voor elke oefening, tenzij een oefening er een eigen
  heeft; zonder reden stopt het commando. `signs` zijn de kenmerken, vrij
  te kiezen woorden (leeg mag). `decidedAt` is de dag van de beslissing,
  zonder: vandaag (Belgische tijd).
- Op het document komt `excluded`: `{"reason", "signs", "decidedAt"}`.
  Een oefening die er al zo staat, blijft staan (*al zo*). Een andere
  markering wordt vervangen.
- Een id die niet in `turn_history` staat, of een auditrecord, wordt
  genoemd en niet geschreven. Een onbekende uid stopt het commando.
- `--wis` haalt het veld weg; reden en kenmerken zijn dan niet nodig.

Eerst een droge run: per leerling hoeveel oefeningen het bestand noemt,
gevonden, te markeren (of te wissen), al zo, niet gevonden en geen
oefening. Met `--apply` maakt het eerst een back-up van de documenten die
het schrijft (`~/ai-tutor-backups/backup_markeer_*.json`), en schrijft het
elk document met `If-Match` op de etag waarmee het gelezen werd. Schreef
iets het intussen, dan blijft dat document staan en noemt de uitvoer het.

Het mag in de lestijd. De app maakt documenten in `turn_history` alleen
aan (`create`, nooit over een bestaand), en schrijft er een opnieuw op één
plaats: als de leerkracht de signalen van een leerling afhandelt
(`TurnHistoryService.acknowledgeAllFor`). Daar leest ze het hele document
en schrijft ze het terug met `acknowledgedAt` erbij, dus een extra veld
blijft staan (een test in `turn_history_service_test.dart` houdt dat zo).
Die schrijving gebruikt geen `If-Match`: handelt de leerkracht de signalen
van dezelfde leerling af terwijl `markeer` schrijft, draai dan de droge
run opnieuw. Staat er *te markeren*, dan ging de markering verloren.

De markering verandert `lo_beliefs` niet: de app kent ze niet en leest de
overtuigingen zoals ze ze schreef. Dat doet `replay-beliefs --uitgesloten`.

### Daarna: `replay-beliefs --uitgesloten`

`replay-beliefs` herstelt in één richting (#168, #281): een stempel blijft,
het hoogste niveau en de tellingen dalen nooit. `--uitgesloten` mag
verlagen, maar alleen wat de gemarkeerde oefeningen gaven.

```
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI --uitgesloten            # droog
python tooling/evaluation/evaluate.py replay-beliefs --klas 6EWI --uitgesloten --apply    # schrijven, buiten de lesuren
python tooling/evaluation/evaluate.py validate --klas 6EWI
```

Het herspeelt elke leerling met de gemarkeerde oefeningen, zoals de app ze
las, en zonder. Met `--regels` gebeurt dat twee keer, met de regels van
`--regels` en met die per build (#351): zo leest `validate` het hoogste
niveau (`_kept_level`), en een build van vóór #276 hief het op elk
rechtstreeks signaal, ook op een ander leerdoel van het actieve subdoel,
waar 1.1 het alleen op het doel van de vraag heft. Een niveau of stempel
die een oude build gaf, ziet de herspeling met 1.1 dus niet. Zonder
`--regels` zijn de twee regelsets dezelfde, en zijn het twee herspelingen.
Alleen een leerdoel waarop met en zonder verschillen, bij een van de twee
regelsets (`evaluate.marking_differs`: α en β op één klok, de stempel, het
hoogste niveau, het positief op kalibratie of de tellingen), wordt
herschreven (`evaluate.lowered_belief`):

- α en β: die van de herspeling zonder, met de regels van `--regels`, op
  de klok van het document (#328);
- `firstMasteredAt`, waar de gemarkeerde oefeningen een herspeling haar
  stempel gaven (zonder hen valt hij later of niet), en de stempel op het
  document niet vroeger valt dan de eerste gemarkeerde oefening op dat
  leerdoel. Geeft een van de herspelingen zonder hen een stempel op of vóór
  die van het document, dan blijft hij: wat zonder gemarkeerd antwoord
  verdiend werd, blijft (#168). Geven ze alleen een latere, dan komt hij op
  de vroegste daarvan; geven ze er geen, dan gaat hij weg. Een stempel van
  vóór de eerste gemarkeerde oefening blijft. Het is de stempel die de app
  leest (`app_stamp`): op een oud document zonder het veld de lezing ervan;
- `lastPositiveAtCalibratedAt` (voorwaarde 3 van de stempel), waar een
  gemarkeerde oefening het laatste positief op kalibratie was in de
  herspeling met `--regels`, en het op het document niet vroeger valt dan
  de eerste gemarkeerde: dat van de herspeling zonder, of weg. Anders leest
  de app een document zonder stempel dat nog boven de lat staat als
  aangetoond (`everMasteredBelief`) en zet ze de stempel bij haar volgende
  schrijving terug;
- `highestPositiveDifficulty`: omlaag naar het niveau dat `validate`
  zonder de gemarkeerde oefeningen houdt, het hoogste van de twee
  herspelingen zonder (`_kept_level`), als het document hoger staat. Nooit
  omhoog, en alleen tot waar de herspelingen met hen komen: een niveau dat
  geen van beide met de gemarkeerde oefeningen haalt, komt niet van hen en
  blijft;
- `ownQuestions`, `ownQuestionsRight` en `ownQuestionsRightNonMcq`, waar de
  gemarkeerde oefeningen eraan bijdroegen: tot de telling van de herspeling
  zonder (`--regels`), als het document er meer heeft. Het document telt
  zoals de herspeling met hen (de app telt elke eigen vraag zoals de
  herspeling, en de herschrijving van 09-11 vulde de tellingen uit het hele
  logboek, #281), dus dat is wat ze bijdroegen, en nooit onder 0. Niet "het
  document min wat ze bijdroegen": dat zou een tweede run, of een latere
  markering op hetzelfde leerdoel, er nog eens aftrekken. Een telling die
  het document niet heeft, blijft weg.

Een leerdoel waarop de markering niets verandert, blijft onaangeroerd, ook
als een gemarkeerde oefening erop schreef (een neutrale vervolgvraag
verzet alleen de klok). Zo raakt de herschrijving geen stempel die de
herspeling om een andere reden niet terugvindt (een oude build, de
herschrijving van 09-11). Alle andere velden blijven zoals de app ze
schreef, ook `lastProbedAt` en `regressedAt`.

**De stempels van de bewaking (#327, #351).** De bewaking van beheerst
leest de stempel op het document. De herspeling *met* de gemarkeerde
oefeningen is de app zoals ze ze las, dus ze leest de stempels die de app
toen las (`evaluate.marked_stamps`): die op de documenten, en waar een
document de stempel die deze herspeling zelf geeft niet meer heeft (een
vorige run haalde hem weg of zette hem later, of de leerkracht deed dat),
die stempel. De herspeling *zonder* leest de stempels zoals deze
herschrijving ze op de documenten laat, zoals `validate` ze daarna leest:
eerst die van de documenten, en waar de herschrijving een stempel weghaalt
of verzet, opnieuw met wat ze laat (`evaluate.lowering_plan`), tot dat
niet meer verandert. Een stempel die de gemarkeerde oefeningen gaven,
bewaakt de herspeling zonder hen dus niet. Zo leest `validate` de nieuwe α
en β als zijn herspeling, en heeft een tweede run niets te schrijven: elke
regel komt uit waar de herspelingen zonder uitkomen, op dezelfde stempels.
Na `LOWERING_ROUNDS` (4) herspelingen stopt het: een leerdoel waarvan de
stempel dan nog verschuift, wordt niet herschreven en de droge run noemt
het (*let op*); de andere leerdoelen worden wel herschreven.

**De balk per subdoel (#352).** Het leerlingoverzicht van de leerkracht en
het Leerpad van de leerling lezen niet `lo_beliefs`, maar `progress`: de
balk die de app per subdoel bijhoudt (het aandeel aangetoonde kerndoelen,
#161) en per hoofddoel (het gemiddelde van zijn subdoelen). De app schrijft
die alleen terwijl de leerling in het subdoel oefent, en bij een subdoel
dat al af is alleen hoger (#280). Een stempel die hier weggaat, haalt ze
dus nooit uit de balk. Daarom verlaagt `--uitgesloten` ook de balk van elk
subdoel waarin het een stempel weghaalt (`evaluate.lowered_bars`):

- het subdoel naar het aandeel kerndoelen dat de app na de schrijving als
  aangetoond leest (`evaluate.mastered_share`); facultatieve leerdoelen
  tellen niet;
- zijn hoofddoel naar het gemiddelde van al zijn subdoelen, een subdoel
  zonder balk telt 0, zoals de app het rekent;
- alleen lager: een balk die al lager staat, blijft. Een subdoel waarin
  geen stempel weggaat, blijft onaangeroerd, ook als zijn balk boven de
  stempels staat (een balk van vóór #161, toen een afgewerkt subdoel altijd
  1,0 bewaarde);
- `advancedAt` blijft: de leerling werkt verder waar hij zit, en wat zijn
  stempel verloor, komt terug als controlevraag. `updatedAt` en
  `lastSessionAt` blijven ook: de leerling deed niets. `progress_history`
  verandert niet.

De droge run toont per leerling de documenten, de gemarkeerde oefeningen,
de leerdoelen waarop met en zonder verschillen (*anders*), en wat
zou veranderen: stempel weg, stempel later, niveau lager, α/β anders,
kalibratie, tellingen lager; daaronder hoeveel balken zakken. De andere
regels blijven gelden: met `--apply` eerst een back-up van alle
`lo_beliefs`, `grade_proposals` en `progress` van de leerlingen waarvoor
het schrijft, `If-Match`, en niet in de lestijd of terwijl een leerling
werkt (`--force` schrijft toch). Eerst de overtuigingen, dan de balken. Kon
een document in `lo_beliefs` niet geschreven worden (de app schreef
intussen), dan wachten de balk van dat subdoel en die van zijn hoofddoel
op een volgende run. Daarna toont `validate` geen afwijking meer op die
documenten.

Zonder `--uitgesloten` herspeelt `replay-beliefs` ook zonder de gemarkeerde
oefeningen, maar het neemt niets weg: het schrijft alleen α en β van die
herspeling, en houdt elke stempel, elk niveau en elke telling.

In de app daarna: een leerdoel dat zijn stempel verliest, staat in de balk
van de sessie weer open (#325). De app stelt er een controlevraag over, ook
bij een eerder hoofddoel (#275), dus de leerling kan het opnieuw aantonen.
Badges en XP blijven staan; een gepubliceerd rapport verandert niet
vanzelf.

## Varianten voor 1.1 (#248)

`rules.replay(..., variant=rules.Variant(...))` herspeelt dezelfde
antwoorden met een kandidaat-regel voor formule 1.1 (#249). Een variant is
geen regelversie. `Variant()` is de regel van nu, per oefening die van de
build die ze schreef. De gekozen kandidaten, `forget=0.7` (#278) en
`min_own_right=2, min_open_right=1, mcq_positive=0.5` (#279), zijn sinds
`eval8` die regel voor de oefeningen van een build met 1.1 (hierboven).

- `as_276`: elke beurt met de stempel van #276, welke build ze ook schreef;
  wat de kandidaat met deze antwoorden gedaan zou hebben, niet wat de app
  deed.
- `as_11`: elke beurt met de regels van 1.1 (`rules.rules_11`), de stempel
  van #276 inbegrepen, welke build ze ook schreef. De bewaking van #311
  zet het niet aan.
- `mastery_guard` (#311): de bewaking van beheerst bij elke beurt (`True`)
  of bij geen enkele (`False`), welke build ze ook schreef; zonder waarde
  per build (`rules.mastery_guard`).
- `follow_up_after_partial` (#326): een juiste vervolgvraag na een half
  juiste eigen vraag telt die eigen vraag als juist, bij elke beurt
  (`True`) of bij geen enkele (`False`); zonder waarde per build
  (`rules.follow_up_counts`). `as_11` zet het niet aan.
- `forget` (λ, #278): vóór nieuw bewijs krimpt wat een leerdoel boven de
  prior heeft met die factor, bij elke beurt; met `forget_own_only` alleen
  bij een eigen vraag. Zonder `forget` vergeet een beurt van 1.1 met
  `rules.FORGET`.
- `streak` (#246): zoveel eigen vragen juist op rij geven de stempel,
  vanaf `streak_level`, meerkeuzevragen niet (tenzij `streak_counts_mcq`).
- `min_own_right`, `min_open_right` en `mcq_positive` (#279): geen stempel
  vóór zoveel juiste eigen vragen, waarvan zoveel geen meerkeuzevraag, en
  het gewicht van een positief signaal op een meerkeuzevraag (niet op een
  vervolgvraag erop). Gezet gelden ze voor elke beurt; zonder vraagt een
  beurt van 1.1 er 2 en 1, en weegt ze ×0,5.

Een *eigen vraag* is een rechtstreekse vraag met het leerdoel als doel,
geen vervolgvraag; ze is *juist* bij `correct` met een positief signaal,
en vanaf build 2.16.0 ook bij `partial` met een juiste vervolgvraag erop
(#326).
De vergelijking zelf draaide één keer, buiten de repo
(`~/ai-tutor-evaluaties/analyse-2026-11-08`): een herspeling voegt geen
vragen toe, dus een strengere regel toont daar alleen wat ze tegenhoudt, en
de vragen die de conductor nog gesteld zou hebben, zijn een schatting.

## Grenzen

- De replay leest `loSignals` en `transferCredits` (sinds `eval2`; `eval1`
  sloeg het transfer-krediet over en las elk doc dat er kreeg te laag).
  Wat buiten haar bereik blijft, zijn oefeningen van clients van vóór #108,
  die een andere set signalen toepasten dan de conductor nu; `validate`
  toont hoe groot dat is.
- Een opfrisvraag van een build van vóór #187 heeft geen
  `activeSubgoalId`. De herspeling leidt het actieve subdoel dan af uit
  `loStatusAfter`, waar de app de leerdoelen van het actieve subdoel
  opsomt: het is het enige andere subdoel van hetzelfde doel dat ze
  allemaal bevat. Lukt dat niet (geen status, of het doel is sindsdien
  aangepast), dan geldt het bevraagde subdoel als actief, zoals in
  `eval2`. Controlevragen hebben het veld altijd.
- De regel vraagt geen vast aantal vragen per leerdoel: wie vroeg goed
  antwoordt, wordt niet meer bevraagd. De stempel is daar de eerlijkste
  maat voor, niet een perfecte. Zie de discussie bij #169.
- Eén persoon in de lus per rapport. Dat is de bedoeling, geen gebrek.
