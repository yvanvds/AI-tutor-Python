# Traject Middenjury

Voor leerlingen die het examen "wiskunde gevorderd 3" (3de graad doorstroom)
afleggen bij de Examencommissie secundair onderwijs. De vakfiche is geldig
van 1 januari tot en met 31 december 2027. Alleen het onderdeel
**Programmeren** (p. 13–14) gaat over Python, en dat telt voor 20 % van
het examen. Algebra (42 %) en ruimtemeetkunde (38 %) vallen buiten de app.

## Het traject

- Opgeslagen in `config/trajecten` op 14-12-2026, met de id `middenjury` en
  de naam "Middenjury".
- Het bevat **doelen 1 tot en met 13, in de gewone volgorde**. De reden:
  - Elk doel bevat examenstof (zie de tabel hieronder).
  - De "Python:"-tip van elk doel gaat uit van alle doelen ervoor
    ("goals 1 to 11"). Als je een doel weglaat of de volgorde verandert,
    gebruikt de vraaggenerator leerstof die de leerling nog niet zag.
    Doel 13 rekent bijvoorbeeld op `csv.DictReader` uit doel 11.
- Tegelijk werd het standaardtraject opgeslagen, met dezelfde dertien
  doelen. Voor de andere klassen verandert er dus niets.
- Nu het doc bestaat, ziet geen enkele klas een hoofddoel dat in geen enkel
  traject staat. `push_goal.py push` zet een nieuw doel achteraan in het
  standaardtraject. Een doel voor deze leerlingen zet je live met
  `--traject middenjury`. Een doel voor beide trajecten zet je daarna in de
  app in het tweede traject.
- **Nog te doen in de app:**
  - Koppel de klas `jury` aan dit traject (Klassen).
  - Die klas heeft het vinkje "geen lesuren" (#365) nog niet.

## Wat de vakfiche vraagt, en waar het zit

| Vakfiche | Doelen | Stand |
|---|---|---|
| Algoritme. Bouwstenen: expressies, variabelen, functies, condities, iteraties | 1, 2, 3, 5 | ✔ (constanten: zie hieronder) |
| Datastructuren: strings, tuples, lists, dictionaries, sets | 4, 10, 13 | ✔ |
| Recursie, verdeel-en-heers, dynamisch programmeren | 12 | ✔ |
| Invoer uit en uitvoer naar externe bronnen | 10 (JSON), 11 (CSV lezen), 13 (tekst, CSV schrijven) | ✔ |
| matplotlib, numpy, random | 6, 7 (en ze komen terug in 8, 9, 11) | ✔ |
| Probleem analyseren, algoritme ontwerpen, programmeren, testen en debuggen | 3 (`testen-debuggen`, `probleem-naar-programma`), 5 (`functies-combineren`), 6 (`situatie-simuleren`) | ✔ |
| Gegevens uit CSV- en tekstbestanden importeren | 11 (`csv-inlezen`), 13 (`tekstbestanden`) | ✔ |
| Exporteren naar CSV- en tekstbestanden | 13 (`tekstbestanden`, `csv-schrijven`) | ✔ |
| De meest geschikte datastructuur kiezen | 4, 10, 13 (`reason_choose_structure`) | ✔ |
| Wiskundige problemen met numerieke methodes: Pythagoras, extrema, afgeleiden, bepaalde integralen | 5 (`wiskundige-functies`), 6 (oppervlakte schatten), 8 (bisectie, Newton, numerieke helling), 9 (tijdstap = afgeleide, som van stukjes = integraal) | bijna: een extremum benaderen heeft geen eigen leerdoel, alleen "de kleinste waarde in een waardetabel" (5) |
| Oplossingen vergelijken op snelheid, geheugengebruik en hoeveelheid gegevens | 12 (stappen tellen, memoization), 8 (bisectie tegenover Newton) | deels: geheugengebruik en de snelheid van datastructuren (`in` op een lijst tegenover een set of dictionary) ontbreken |
| De correctheid en de eindigheid van een algoritme beargumenteren | 3 (`predict_infinite_loop`), 12 (`predict_missing_base_case`), 8 (`reason_sign_change_required`) | deels: geen leerdoel vraagt de redenering zelf (wat wordt bij elke stap kleiner, waarom klopt het resultaat) |
| Aangereikte code debuggen, wijzigen en vervolledigen, ook bij gewijzigde randvoorwaarden | `fix_*` in 1, 3, 5; het vraagtype completeCode | deels: "pas dit werkende programma aan voor een andere randvoorwaarde" is geen leerdoel |
| Logische en zinvolle namen voor variabelen, **constanten** en functies | 1 (`recall_naming_rules`: alleen geldige namen) | ✘ |
| Zinvolle commentaar toevoegen | nergens, alleen in twee tips van doel 5 | ✘ |

## Wat uit de cursus nog ontbreekt

Volgens de vakfiche zijn de hoofdstukken 2 tot en met 17 van "De
programmeursleerling" leerstof. Dit staat in die hoofdstukken maar in geen
enkel doel.

**Komt waarschijnlijk in examencode voor:**

- `break`, `continue` en `else` na een lus (7.3), en de lus met
  `while True` die halverwege stopt (7.5).
- `range` met een stap, ook aftellen, zoals `range(5, -1, -1)` (7.2).
- List comprehensions (12.8).
- `sort(key=...)` en `lambda` (12.4, 8.6). `sorted` zonder `key` staat in
  doel 10.
- Een kopie van een lijst maken met `copy` of `deepcopy` (12.5). Aliasing
  zelf staat in doel 4.
- Constanten en commentaar (4.6). Zie ook de tabel.

**Minder waarschijnlijk:**

- `match`/`case` (6.4).
- Speciale tekens zoals `\t`, strings over meerdere regels, `ord`/`chr` en
  tekencodering (10.2–10.7). `\n` staat in doel 13.
- `try` met `else` of `finally`, en `raise` (17). Doel 13 houdt dat bewust
  smal.
- De modules `os` en `os.path`: `exists`, `join`, `listdir` (15, 16.5).
- `isinstance` (4.4). `type(x)` staat in doel 10.
- `.format()` (5.2). Doel 13 leert f-strings, en dat volstaat waarschijnlijk.
- `global` (8.3): bewust niet, want functies geven hun resultaat terug.

## Wat het traject meer vraagt dan het examen

Een traject kiest hele hoofddoelen. Subdoelen weglaten kan niet. Daarom
oefenen deze leerlingen ook:

- **turtle:** subdoel `tekenen-turtle` (doel 2), `write_turtle_polygon`
  (doel 3), `write_recursive_drawing` (doel 12) en enkele optionele
  leerdoelen in de doelen 4, 5 en 6. Turtle mag niet op het examen.
- **requests:** `write_request_json` (doel 10).
- **pandas:** subdoel `pandas` (doel 11).

Op het examen mogen alleen matplotlib, numpy en random, "tenzij we het
expliciet vermelden". Doel 13 gaat ervan uit dat de standaardbibliotheek
(`csv`, `math`) ook mag. Dat staat niet letterlijk in de vakfiche. Als een
opgave de module `csv` niet toelaat, dan lees je een CSV-bestand met
`split`. Dat staat in doel 13, maar niet als eigen leerdoel.

## Voorstel

Uitgewerkt op 14-12-2026 in `goals/14-examenklaar.json` (issue #395), met
zes subdoelen en 32 leerdoelen. Het subdoel "sorteren op een kenmerk"
kwam erbij, los van de list comprehensions. Het doel wacht op de review van
de leerkracht. Het oorspronkelijke voorstel:

Maak een **doel 14 "Examenklaar"** dat alleen in dit traject staat, met
deze subdoelen:

1. **Meer controle over lussen:** `break`, `continue`, `range` met een stap
   en `while True`.
2. **Korter met lijsten:** list comprehensions, sorteren met `key=` en
   `lambda`, een lijst kopiëren.
3. **Leesbare code:** zinvolle namen, constanten in hoofdletters en
   commentaar, en een werkend programma aanpassen aan een andere
   randvoorwaarde.
4. **Algoritmes beoordelen:**
   - eindigheid en correctheid beargumenteren;
   - stappen tellen voor `in` op een lijst, een set en een dictionary;
   - geheugen vergelijken: een tabel, memoization of een lus.
5. **Een extremum benaderen:** de waardetabel verfijnen rond de kleinste
   waarde, of met bisectie het nulpunt van de numerieke helling zoeken.

Zet het live met `push_goal.py push 14-... --traject middenjury`. Als het
goed werkt, kan het later ook in het standaardtraject.
