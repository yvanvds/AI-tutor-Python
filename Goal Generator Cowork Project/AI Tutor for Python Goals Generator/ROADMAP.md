# Roadmap: doelen na "Lijsten en tuples"

Voorstel van 5 oktober 2026 voor de doelen die op doel 4 volgen. Dit
document is het naslagwerk bij het uitwerken van elk volgend doel: wat het
doel moet zijn, in welke volgorde, en welke afspraken onderweg gemaakt zijn.
Het is geen contract. Pas het aan wanneer een doel bij het uitwerken anders
uitvalt; `OVERVIEW.md` blijft de bron voor wat er effectief staat.

Bron van veel ideeën: de cursus van vorig schooljaar,
<https://yvanvds.github.io/CursusPython/main/intro.html>.

## Waar het om gaat

Het doel is niet leren software schrijven. Het gaat om algoritmisch denken,
om ontdekken hoe een wiskundig probleem met een computer anders aangepakt
wordt dan in de les wiskunde, en om zien hoe een beetje programmeren helpt
bij onderzoek in wetenschappen en economie.

Drie keuzes lopen door alle doelen:

- **Eerst simuleren of benaderen, dan vergelijken met de wiskundeles.**
  Leerlingen schatten een kans, een nulpunt of een oppervlakte met een lus
  en leggen die naast de formule.
- **Eerst zelf bouwen, dan de bibliotheek.** Een gemiddelde, een trendlijn
  of de trapeziumregel schrijven ze eerst zelf. Numpy komt daarom pas aan het einde van doel 7, na de eigen lus.
- **Elke context in twee smaken.** De teachingTips laten de AI afwisselen
  tussen economie en wetenschappen, zodat beide klassen zich herkennen.

## Kernpad

| # | Doel | Status |
|---|---|---|
| 5 | Functies (`functies`) | live sinds 5 oktober 2026 |
| 6 | Toeval en simulatie (`toeval-simulatie`) | live sinds 5 oktober 2026 |
| 7 | Grafieken maken (`grafieken`) | live sinds 16 november 2026 |
| 8 | Vergelijkingen oplossen door te zoeken (`vergelijkingen-oplossen`) | live sinds 18 november 2026 |
| 9 | De wereld in tijdstappen (`tijdstappen`) | live sinds 8 december 2026 |
| 10 | Dictionaries en gestructureerde data (`dictionaries`) | live sinds 8 december 2026 |
| 11 | Echte data onderzoeken (`echte-data`) | live sinds 9 december 2026 |
| 12 | Recursie, verdeel en heers en dynamisch programmeren (`algoritmische-technieken`) | live sinds 9 december 2026 |
| 13 | Tekst, sets en bestanden (`tekst-en-bestanden`) | live sinds 9 december 2026 |
| 14 | Examenklaar (`examenklaar`) | live sinds 14 december 2026, alleen in het traject Middenjury; Engelse teksten live; bewust niet op de site |

### 5. Functies

Uitgewerkt; zie `goals/05-functies.json` en `lessons/05-functies/`. Een
functie is "iets erin, iets eruit": parameters en `return` vanaf het eerste
voorbeeld, nooit `print` of `input` in een functie. Een functie die met
turtle tekent is de enige uitzondering.

### 6. Toeval en simulatie

`random`; een kans schatten door een experiment duizenden keren te
herhalen; een oppervlakte schatten met toevallige punten (pi met
dartpijlen); toevalswandelingen; een beschreven situatie vertalen naar een
simulatie (verjaardagsparadox, het driedeurenspel).

- **Link:** kansrekening, eerst simuleren en dan narekenen; diffusie en
  radioactief verval; een beurskoers of een gokker als toevalswandeling.
- **Proefdoel.** Dit is het eerste doel buiten een typische programmeerles,
  en dus de test of de AI er goede oefeningen voor maakt. Zie "Afbakening
  in de teachingTips" hieronder.
- **Na de eerste leerlingen:** de gegenereerde oefeningen uit de vragenbank
  nakijken op drie punten: constructies die nog niet gezien zijn, variatie
  in contexten, en oefeningen die kennis vragen die er niet bij staat.

### 7. Grafieken maken

Matplotlib met gewone lijsten: lijn, punten, histogram, assen en legende;
de grafiek van een functie uit een zelfgemaakte waardetabel. Een kort doel
dat de volgende doelen zichtbaar maakt.

- **Link:** het histogram van de simulaties uit doel 6 (de som van twee
  dobbelstenen, de eindposities van toevalswandelingen); de waardetabellen
  uit doel 5.
- **Uit de oude cursus:** module 3, "Functies verkennen en visualiseren",
  maar eerst met een eigen lus; numpy (`linspace`, rekenen op een hele array) is het laatste subdoel.
- **Let op:** de beoordelaar ziet de grafiek niet. De LO's gaan over code
  schrijven en voorspellen wat er getekend wordt.

### 8. Vergelijkingen oplossen door te zoeken

Bisectie ("warm, koud, warmer"), de wortelmethode van Heron, Newton, een
stopcriterium met een tolerantie, en waarom `0.1 + 0.2 != 0.3`.

- **Link:** vergelijkingen zonder oplossingsformule, zoals x³ - x - 1 = 0;
  in de economie het break-evenpunt en de interne opbrengstvoet, waarvoor
  geen formule bestaat; in de wetenschappen het tijdstip waarop een model
  een waarde bereikt.
- **Aansluiting:** de tekenwissel in een waardetabel uit doel 5 is de eerste
  stap van bisectie.
- **Nieuw in Python:** een functie doorgeven als argument, zodat
  `bisectie(f, a, b)` voor elke functie werkt.
- **Met matplotlib:** de grafiek toont waar het nulpunt ongeveer ligt, de
  middens van de bisectie komen als punten op de grafiek, en de gevonden
  oplossing wordt erop gemarkeerd. De zoekmethodes zelf blijven lussen op
  gewone getallen, zonder numpy of scipy.
- **Met figuren in de les:** een bisectiestap, het halverende interval, een
  Newton-stap en de afkoelende koffie. Zie "Figuren in de lessen".
- **Uit de oude cursus:** module 3, "Bisectie en Newton-Raphson".

### 9. De wereld in tijdstappen

Eén idee: de nieuwe toestand is de oude plus de verandering maal de
tijdstap. Daarmee een spaarplan en een lening aflossen, exponentiële en
logistische groei, afkoeling, een val met luchtweerstand, een epidemie, en
prooi en roofdier. De oppervlakte onder een grafiek als som van kleine
stukjes hoort hier ook.

- **Link:** differentiaalvergelijkingen en integralen zonder analyse. De
  link met de wiskundeles wordt benoemd (afgeleide, differentiaalvergelijking,
  methode van Euler, bepaalde integraal), maar het antwoord hangt er nooit
  van af; drie leerdoelen vragen de leerling het verband uit te leggen.
- **Uitgewerkt met vier subdoelen** (toestand en verandering, de tijdstap,
  gekoppelde grootheden, oppervlakte als som), 23 leerdoelen. In elk subdoel
  tekent de leerling wat hij simuleert: het verloop, grote tegenover kleine
  tijdstap, meerdere grootheden, de rechthoeken onder de kromme.
- **Bewust weggelaten** om het doel haalbaar te houden: afgeremde
  (logistische) groei als leerdoel (ze blijft een context), en een
  slotsubdoel "van situatie naar model" (een grootheid variëren, een
  grootheid zoeken met bisectie zoals de afbetaling van een lening, benoemen
  wat een model weglaat). Dat laatste kan later een keuzedoel worden.
- **Uit de oude cursus:** module 3, "Rekenen met integralen"
  (rechthoeken, trapeziumregel); de rest is nieuw.

### 10. Dictionaries en gestructureerde data

De dictionary, lijsten van dictionaries, tellen met een dictionary
(frequentietabel), geneste structuren lezen, JSON, en live data ophalen
(de positie van het ISS, aardbevingen).

- **Uit de oude cursus:** module 4, "Werken met JSON".
- **JSON uit bestanden en van het web.** Sinds een oefening databestanden
  kan meebrengen (#357) leest de leerling echte JSON in. Het subdoel over
  JSON werkt met een vaste set van zes bronnen, elk met een bestandsnaam,
  een webadres en een vorm: aardbevingen, de positie van het ISS, wie er in
  de ruimte is, wisselkoersen, het weer in Brussel en het inkomen per
  inwoner. Ze staan in `goals/data/10-dictionaries/` (met een README) en in
  de teachingTips van het subdoel; een test houdt die gelijk.
- **Let op:** geen oefening hangt af van de waarden van vandaag. Een
  oefening over `requests` vraagt de code die de data ophaalt en verwerkt,
  nooit een uitkomst die alleen live te kennen is.
- **Uitgewerkt met vier subdoelen** (de dictionary, doorlopen en tellen,
  lijsten van dictionaries en geneste data, JSON), 22 leerdoelen. Geen
  stringmethodes: woorden tellen in een tekst komt hier niet voor.

### 11. Echte data onderzoeken

Een CSV-bestand inlezen, filteren, een voortschrijdend gemiddelde en een
trendlijn eerst zelf schrijven en dan met pandas; de weg van vraag over
datacontrole en grafiek naar conclusie.

- **Link:** klimaatdata, een rechte door labometingen, inflatie.
- **Uit de oude cursus:** module 4, "Klimaatdata begrijpen en verkennen".
- **Uitgewerkt met vier subdoelen** (een CSV-bestand inlezen en
  controleren, het voortschrijdend gemiddelde, de trendlijn, pandas), 22
  leerdoelen. Eerst zelf: inlezen met `csv.DictReader`, dat de lijst van
  dictionaries uit doel 10 geeft, en het gemiddelde en de trendlijn als
  eigen functie. Pandas komt pas in het laatste subdoel, met een korte
  lijst van wat mag.
- **Wiskunde bij naam:** lineaire regressie en kleinste kwadraten. Elke
  oefening die rekent, geeft de twee formules zelf.
- **Een vaste set van zes CSV-bestanden** in `goals/data/11-echte-data/`
  (met een README): wereldtemperatuur, CO2, zeespiegel, inflatie in vier
  landen, inkomen per inwoner, en labometingen op een veer. De lijst staat
  in de teachingTips van elk subdoel, want alle vier lezen ze bestanden.
  De veer is verzonnen tot er echte metingen zijn.
- **De webadressen wijzen naar de eigen site** (`public/data/`), niet naar
  de bronnen: geen van de bronnen geeft een CSV die een leerling in één
  regel inleest. De bestanden moeten op de site staan voor het doel live
  gaat; de les over pandas leest er één van.

### 12. Recursie, verdeel en heers en dynamisch programmeren

Toegevoegd op 9 december 2026, na het kernpad: de drie algoritmische
technieken uit het leerstofoverzicht van het middenjury-examen, die in geen
enkel doel zaten.

- **Vijf subdoelen**, 28 leerdoelen: een functie die zichzelf aanroept;
  recursie die vertakt (Fibonacci, de torens van Hanoi, een fractaalboom met
  turtle); verdeel en heers (binair zoeken, merge sort, stappen tellen);
  onthouden in een dictionary; een tabel van klein naar groot (trap, minste
  munten, routes in een rooster, de knapzak).
- **Link:** recursief gedefinieerde rijen, de logaritme met grondtal 2, de
  meetkundige rij bij het aantal aanroepen, de driehoek van Pascal; een
  budget en wisselgeld als economische context.
- **Functies geven terug, ook hier.** Hanoi geeft de lijst van zetten terug
  in plaats van ze af te drukken. Alleen de fractaal tekent in de functie.
- **Het geheugen is een parameter:** `fib(n, memo)`, aangeroepen als
  `fib(40, {})`. Geen `global`, geen dictionary als standaardwaarde, geen
  `lru_cache`.
- **Geen databestanden:** alles staat letterlijk in de vraag, klein genoeg
  om met de hand te volgen.
- **Neemt drie keuzedoelen grotendeels over:** "Recursie en fractalen",
  "Zoeken, sorteren en efficiëntie" (zonder bubble en insertion sort) en de
  knapzak uit "Het beste zoeken".
- **Wat het examen verder vraagt en nog nergens zit:** stringmethodes en
  f-strings, sets, tekstbestanden lezen en schrijven, exporteren naar CSV,
  en `try`/`except`. Voorgesteld als een volgend doel. Op het examen mogen
  alleen matplotlib, numpy en random: geen pandas, geen requests.

### 13. Tekst, sets en bestanden

Toegevoegd op 9 december 2026: wat het leerstofoverzicht van het
middenjury-examen verder vraagt en in geen enkel doel zat.

- **Zes subdoelen**, 27 leerdoelen: stringmethodes; uitvoer opmaken met
  f-strings; sets en de geschikte datastructuur kiezen; tekstbestanden lezen
  en schrijven; exporteren naar CSV; fouten opvangen met `try` en `except`.
- **Link:** de verzameling uit de wiskunde met doorsnede, unie en verschil
  (venndiagram, de ggd als grootste gemeenschappelijke deler); meetgegevens
  en elementen als wetenschappelijke context, een schoolwinkel als
  economische.
- **Vijf vaste databestanden** in `goals/data/13-tekst-en-bestanden/`, met
  opzet slordig (spaties, hoofdletters, regels zonder getal). Geen
  webadressen, dus niets op de site.
- **Een les die een bestand schrijft**, wordt door de vertaalcontrole
  uitgevoerd in een kopie van de datamap die daarna weggegooid wordt
  (`WRITING_FOLDERS` in `check_lessons.py`).
- **Smal gehouden:** `csv.writer` met `writerow`, geen `DictWriter`;
  `try` met één of twee `except Naam:`, geen `finally`, `raise` of `as e`.
- **Nog altijd nergens:** `break`, `continue`, `range` met een stap en list
  comprehensions. Ze staan wel in de hoofdstukken van de cursus die het
  examen noemt.

### 14. Examenklaar

Toegevoegd op 14 december 2026, alleen voor het traject Middenjury
(`config/trajecten`, id `middenjury`; issue #395). Het vult aan wat de
vakfiche "wiskunde gevorderd 3" (2027) en de hoofdstukken 2 tot en met 17
van "De programmeursleerling" vragen en in doel 1 tot en met 13 ontbrak.
Het overzicht staat in `MIDDENJURY.md`.

- **Zes subdoelen**, 32 leerdoelen: meer controle over lussen (`range` met
  een stap, `break`, `continue`, `while True`); nieuwe lijsten (list
  comprehensions, een kopie van een lijst); sorteren en kiezen op een
  kenmerk (`key=`, `reverse=True`, `lambda`); leesbare code (namen,
  constanten, commentaar, een programma aanpassen aan een gewijzigde
  opdracht); algoritmes beoordelen (eindigheid, correctheid, een
  tegenvoorbeeld, groei van het aantal stappen, geheugen); een extremum
  numeriek benaderen (waardetabel verfijnen, nulpunt van de numerieke
  helling met bisectie).
- **Link:** de stelling van Pythagoras en optimaliseringsvraagstukken, het
  tekenschema van de afgeleide, de logaritme met grondtal 2, het
  tegenvoorbeeld uit "Wiskundig denken" van de vakfiche.
- **Examenstijl:** liefst een kort gegeven programma om te lezen, aan te
  vullen of aan te passen. Geen databestanden. Naast de standaardbibliotheek
  alleen matplotlib, numpy en random: geen turtle, pandas of requests.
- **Smal gehouden:** comprehensions zonder `else` en zonder twee `for`'s,
  geen dictionary- of set-comprehensions; `lambda` alleen als korte `key`
  (of rond de helling bij bisectie); geen `functools`, geen `time`: stappen
  worden geteld.
- **Bewust niet:** `match`, `else` na een lus, `else` of `finally` bij
  `try`, `raise`, `os` en `os.path`, `ord` en `chr`, `global`.
- **Lessen:** zes, in het Nederlands en het Engels. De les over het extremum
  heeft twee figuren (`verfijnen`, `twee-toppen`); de vertaalcontrole kent de
  invoer van de `while True`-lus en de beweringen uit de tekst.
- **Live zetten** met `push_goal.py push 14-examenklaar --traject middenjury`,
  zodat het standaardtraject het niet krijgt.
- **Niet op de site** (beslist op 14 december 2026): de lijst "Wat leer je?"
  toont geen trajecten, en zou de meeste leerlingen een doel beloven dat ze
  niet krijgen. Het doel staat in `OFF_SITE` van `tooling/site/curriculum.py`,
  zodat `--check-live` het niet als ontbrekend meldt. Daardoor hoeven
  `list.copy` en `str()` ook niet in de naslag.

## Keuzedoelen

Nog niet geplaatst in de volgorde. Elk kan als `optional` doel na het doel
waarop het steunt.

| Doel | Wat leerlingen doen | Link | Steunt op |
|---|---|---|---|
| Geheimschrift en controlegetallen | Stringmethodes, `ord` en `chr`, modulo; Caesar kraken met letterfrequenties; IBAN en rijksregisternummer (mod 97) | Modulorekenen; bankwezen | doel 5 |
| Zoeken, sorteren en efficiëntie | Lineair en binair zoeken, bubble en insertion sort, stappen tellen, n² tegenover n·log n | Zelfde idee als bisectie; logaritmen | doel 5 |
| Recursie en fractalen | Faculteit, ggd van Euclides, trage Fibonacci, torens van Hanoi, fractaalboom en Koch met turtle | Recursieve rijen; zelfgelijkenis | doel 5 |
| Het beste zoeken | Alle mogelijkheden aflopen, de prijs met maximale winst zonder afgeleide, knapzak met budget, "geblinddoekt bergaf" | Extremumvraagstukken; hoe AI leert | doel 5, liefst doel 8 |
| Simpele regels, complex gedrag | Game of Life, bosbrand, het segregatiemodel van Schelling, een toernooi van het gevangenendilemma | Emergentie in biologie en economie | doel 6 |
| Golven en geluid | Sampling, sinus, boventonen, klankkleur, envelopes | Fysica; goniometrie | doel 5, zie hieronder |

**Golven en geluid** (module 5 van de oude cursus) heeft geluidsuitvoer
nodig. De Python-bundel van de app bevat numpy, pandas, matplotlib en
requests, maar geen sounddevice. Dat vraagt een nieuwe release, of een
omweg via `wave` en `winsound` uit de standaardbibliotheek, die nog niet
getest is.

## Geschrapt

**Code controleren die je niet zelf schreef** (AI als code-assistent, module
4 van de oude cursus). Zo werkt niemand: je gebruikt de software en maakt
een issue aan als iets niet klopt. Wat overblijft, merken dat een resultaat
niet kan kloppen en precies zeggen wat er mis is, zit in de andere doelen:
een simulatie naast de formule leggen, een resultaat op grootteorde
beoordelen, een functie testen met een geval waarvan je het antwoord kent.

## Randvoorwaarden van de app

- **De beoordelaar ziet alleen de code of de tekst van de leerling.** Geen
  uitvoer, geen grafiek, geen geluid. Bij toeval, grafieken en live data
  gaan de LO's dus over schrijven en voorspellen, zoals bij turtle.
- **De AI krijgt bij het maken van een oefening alleen** de titel van het
  doel, de titel van het subdoel, de LO's waarop de oefening mikt en de
  teachingTips. Geen lijst van wat leerlingen al kennen, en geen lesinhoud.
- **Beschikbaar in de app:** de standaardbibliotheek (`turtle`, `random`,
  `math`), numpy, pandas, matplotlib en requests.

## Afspraken bij het uitwerken

### Afbakening in de teachingTips

Omdat de AI geen lijst van voorkennis krijgt, staat in de teachingTips van
elk subdoel wat mag en wat nog niet gezien is. Vanaf doel 6 zijn dat twee
vaste alinea's per subdoel (doel 1 tot 4 kregen de Python-alinea achteraf,
als laatste tip die met "Python:" begint, nadat *Testen en debuggen*
oefeningen met functies en lijsten gaf, #241):

- **Python:** welke nieuwe functies mogen, en wat niet (zie de lijst
  hieronder). Altijd ook: functies geven hun resultaat terug en bevatten
  geen `print` of `input`.
- **Vakkennis en vraagvorm:** elke oefening geeft zelf alle spelregels en
  formules; de leerling heeft geen theorie nodig om te antwoorden. Bij
  toeval vraagt een oefening nooit naar "de uitvoer", maar naar wat
  mogelijk is, rond welke waarde een schatting ligt, of wat er gebeurt bij
  gegeven toevalswaarden.

Als die alinea's in elk subdoel als een lap tekst terugkomen en de
oefeningen toch buiten de lijntjes gaan, is dat het signaal dat de app zelf
een voorkennislijst moet meesturen. Dat wordt pas gebouwd als de proef met
doel 6 erom vraagt.

### Een tip over één leerdoel noemt dat leerdoel (#253)

De AI krijgt bij een oefening alle teachingTips van het subdoel, en moet
alleen de tips gebruiken die bij het leerdoel van de oefening horen. Een tip
die een valkuil van één leerdoel beschrijft, begint daarom met de id van dat
leerdoel: "For `predict_index_error`: Lean on …". De twee vaste alinea's
(Python, vakkennis en vraagvorm) en andere algemene tips krijgen geen
voorvoegsel. Een tip vraagt nooit om de valkuilen van twee leerdoelen in één
oefening te combineren. Zonder die afspraak stapelde de AI alle valkuilen
van een subdoel in één vraag, ook op easy. Zie LO_AUTHORING_RUBRIC.md
(checklist punt 16).

### Nog niet gezien na doel 13

`break`, `continue`, `range` met een stap, `global`, `lambda`,
list comprehensions en scipy.

Wel gezien, naast doel 1 tot 4 (daarin ook `+=` en `-=`, sinds de les over
`for` in doel 3): `def` en `return`, standaardwaarden,
`import math` (`math.sqrt`, `math.pi`, `math.sin`, `math.cos`), `round`,
`abs`, en uit `random` alleen `randint`, `random`, `choice` en `uniform`.
Uit doel 7: benoemde argumenten bij een aanroep (`label=`, `color=`,
`bins=`); uit matplotlib alleen `plt.plot`, `plt.scatter`, `plt.bar`,
`plt.hist`, `plt.title`, `plt.xlabel`, `plt.ylabel`, `plt.legend`,
`plt.grid` en `plt.show`; uit numpy alleen `np.linspace`, `np.array`,
rekenen op een hele array, `np.sin`, `np.cos`, `np.sqrt` en `np.pi`.

Uit doel 8: een functie als argument (`bisectie(f, a, b, tolerantie)`),
vergelijken met een tolerantie (`abs(a - b) < tolerantie`), en een functie
die twee waarden teruggeeft en in het hoofdscript uitgepakt wordt.
Uit doel 9: de benoemde argumenten `width=` en `align="edge"` van `plt.bar`;
verder niets nieuws in de taal. `math.exp` en `math.log` zijn nog niet
gezien.
Uit doel 10: dictionaries (`d[sleutel]`, `in`, `len`, `.get`, `.keys()`,
`.values()`, `.items()`), `list(...)`, `sorted(x)` zonder `key=`, `type(x)`,
`import json` met `json.loads` en `json.load`, `with open(naam) as bestand:`
om te lezen, en `requests.get(url).json()`.
Uit doel 11: `import csv` met `csv.DictReader(bestand)` en `list(...)`
eromheen; en uit pandas alleen `pd.read_csv` (bestand of webadres),
`df.head()`, `len(df)`, `df.describe()`, `df.dropna()`, een kolom
`df["naam"]` met `.mean()`, `.min()`, `.max()`, `.sum()`, een filter
`df[df["naam"] >= waarde]`, `.rolling(n).mean()`, rekenen op een hele kolom,
en `np.polyfit(x, y, 1)`. Geen `groupby`, `loc`, `df.plot` of voorwaarden met
`&`.
Uit doel 12: een functie die zichzelf aanroept, en een tuple als sleutel van
een dictionary. Verder niets nieuws in de taal; geen `functools`, geen
`sys.setrecursionlimit`.
Uit doel 13: de stringmethodes `upper`, `lower`, `strip`, `replace`,
`count`, `find`, `startswith`, `endswith`, `isdigit`, `split` en `join`;
f-strings met `:.2f`, een breedte en `<` of `>`; sets (`set()`, `add`,
`remove`, `in`, `&`, `|`, `-`); een lus over de regels van een bestand,
`bestand.read()`, de modi `"w"` en `"a"`, `bestand.write` en `\n`;
`csv.writer` met `writerow` en `newline=""`; `try` met `except Naam:`,
zes soorten fouten, en `None` met `is None`.

Een les die een databestand of een webadres gebruikt, wordt door de
vertaalcontrole uitgevoerd in de map met de databestanden van haar doel
(`goals/data/<doel>/`), en `requests.get` geeft daar het bestand dat bij het
adres hoort: geen les wordt tegen het echte web gecontroleerd. In de app
kan een les zelf nog geen databestand meebrengen, dus zulke voorbeelden
staan er als gewone codeblokken met hun uitvoer.

Een les kan figuren bevatten (zie "Figuren in de lessen"). De
vertaalcontrole draait hun code op een nagebootste `matplotlib.pyplot` die
bijhoudt wat er getekend wordt; de les over numpy wordt alleen uitgevoerd
met de Python-bundel van de app
(`build/python_bundle/python/python.exe tooling/translations/check_lessons.py`).

### Figuren in de lessen

Een les kan geen afbeeldingsbestand tonen (er is geen opslag voor), maar de
lesweergave toont de HTML zoals ze is. Een tekening kan dus deel zijn van
de lestekst zelf: een `<svg>`-element zonder script en zonder
`style`-attribuut, gekleurd met de variabelen van de les-stylesheet, zodat
ze meeschaalt en de kleuren van de app volgt.

- De figuren komen uit `tooling/curriculum/figures.py`: één functie per
  figuur, met de taal als argument omdat de labels tekst zijn.
  `python tooling/curriculum/figures.py preview` schrijft een pagina met
  alle figuren in beide talen.
- De Nederlandse en de Engelse figuur hebben dezelfde elementen in dezelfde
  volgorde; alleen de tekst verschilt. De beschrijving staat in een
  `<title>` in de figuur, niet in een attribuut, zodat de vertaalcontrole
  dezelfde structuur ziet.
- Een figuur toont één idee en krijgt uitleg in de alinea ervoor of erna.
  Ze vervangt geen uitvoer van code: wat een script tekent, beschrijft de
  les nog altijd in woorden.
- Wanneer een leerling een vraag stelt over de les, krijgt de AI de les als
  platte tekst: de beschrijving en de labels van een figuur gaan mee, de
  tekening niet.
- De regels voor een figuur staan in de lesrichtlijn
  (`docs/LESSON_AUTHORING_SKILL.md`, "Figures"); de tests in
  `tooling/curriculum/tests/test_figures.py` houden elke figuur eraan.
- De lessen van doel 7 en doel 8 hebben figuren (#364). Oudere lessen
  krijgen er een wanneer een tekening iets toont wat de tekst moeilijk zegt.
- Een les die al live staat en een figuur krijgt, werk je bij met
  `python tooling/curriculum/update_lessons.py plan NN-<doel-id>`, dan
  `push`. Het script schrijft alleen een les waarvan de live tekst gelijk
  is aan het bestand zonder de figuren, en neemt de Engelse vertaling mee.
  Een les die in de app aangepast is, laat het staan en meldt het.
- Nog niet nagekeken in de app zelf (alleen in een browser met dezelfde
  stylesheet).

### Woordgebruik

- **Aanroepen**, niet oproepen: zo staat het in doel 1 tot 4.
- De vertaling van elke term staat in `lessons/glossary-en.md`; nieuwe
  termen en namen uit de code komen daar bij.

### Van doelbestand tot live

1. Doelbestand in `goals/`, daarna `OVERVIEW.md` opnieuw maken.
2. Lessen in `lessons/NN-<doel-id>/`, met de Engelse versie in `en/` in
   dezelfde beurt: `python tooling/translations/check_lessons.py` faalt
   zolang een Nederlandse les geen Engelse tegenhanger met dezelfde
   HTML-structuur heeft.
3. De Engelse titels en beschrijvingen in `goals/en/goal-texts.json`.
4. Live zetten: `python tooling/curriculum/push_goal.py plan NN-<doel-id>`,
   dan `push`. Het script maakt alleen aan en overschrijft niets. Een klas
   ziet de hoofddoelen van haar traject (#355, #356): `push` zet een nieuw
   hoofddoel achteraan in het standaardtraject, of met
   `--traject <id>` in een ander traject. `plan` zegt in welk. Een doel dat
   al in een traject zit, blijft waar het staat; zonder `config/trajecten`
   volgt elk hoofddoel in `order` en schrijft het script daar niets. Een
   doel voor nog een traject zet je erbij op de pagina Trajecten.
5. De Engelse teksten: `python tooling/translations/translations.py push`.
6. De site bijwerken: zet `NN-<doel-id>` in `LIVE_GOALS` van
   `tooling/site/curriculum.py`, kijk met
   `python tooling/site/curriculum.py --check-live` of de lijst klopt met
   wat live staat (alleen lezen), en schrijf de lijst "Wat leer je?" op
   beide startpagina's met `python tooling/site/curriculum.py`: de
   Nederlandse in `public/index.html`, de Engelse in `public/en/index.html`
   (#294). Het script schrijft niets zolang een Engelse tekst uit stap 3
   ontbreekt. Commit en push: dat raakt alleen `public/` en `tooling/`, dus
   rechtstreeks op main. Een doel van één traject dat niet op de site hoort
   (zoals doel 14), zet je in `OFF_SITE` in plaats van `LIVE_GOALS`; de
   stappen 6 en 7 vallen dan weg.
7. De naslag (#323): hetzelfde script schrijft ook "Naslag" op beide
   startpagina's, uit `assets/reference/python_reference.json`, het bestand
   dat het naslagpaneel en de keuzelijst na een punt in de app lezen. Het
   leest eerst de code van de Nederlandse lessen van elk live doel en
   schrijft niets zolang de naslag iets mist: een functie, methode of
   module die een les gebruikt, een uitleg in het Nederlands of het Engels,
   een voorbeeld, of een les bij een item dat een live les gebruikt (het
   script stelt de eerste les voor die het gebruikt). Alleen de controle:
   `python tooling/site/curriculum.py --check-reference`. Vul wat ontbreekt
   aan in het naslagbestand: per item één of twee zinnen per taal, een kort
   voorbeeld (een functie in een voorbeeld geeft haar resultaat terug), en
   de id van het subdoel waarvan de les het uitlegt. De tests
   (`python -m unittest discover -s tooling/site/tests`) voeren elk
   voorbeeld uit. Het naslagbestand zit in de app: die wijziging gaat via
   een PR en bereikt de leerlingen met de volgende release, de site meteen.

Een doel dat al live staat wijzig je via de import in de app. De id's van
subdoelen en LO's dragen de voortgang van de leerlingen. Zijn alleen lestips
(of prompts in `instructions-export.md`) herschreven, dan zet
`python tooling/curriculum/update_texts.py --base <commit>` juist die
teksten over: eerst als proef met de oude en de nieuwe tekst, met
`--apply` echt. `<commit>` is de laatste commit van voor de wijziging.
