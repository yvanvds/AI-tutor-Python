# Puntenformule — hoe je rapportcijfer tot stand komt

**Versie 1.1.6** — formule 1.1.3, van kracht vanaf de eerste build na
v2.15.0; formule 1.1 sinds 9 november 2026 (v2.13.0+30).
Laatste wijziging: 2026-12-08.

Dit document legt exact uit hoe de AI-tutor jouw kennis meet en hoe daaruit
een **puntvoorstel** voor het rapport wordt berekend. Het is de
specificatie: voor de leerkracht, voor de app en voor wie het tot op de
komma wil weten. Wat hier staat, is wat de code doet. Voor leerlingen is er
een korte uitleg in gewone taal, in het Nederlands en het Engels
(`docs/puntenformule-leerlingen.nl.md` en `.en.md`); het tabblad
Puntenformule in de app toont die in de taal van de app, met onderaan de
weg naar dit document.

Drie afspraken vooraf:

1. **De formule is openbaar en geversioneerd.** Wijzigingen gaan alleen in
   bij het begin van een nieuwe rapportperiode, worden in de klas toegelicht
   met de reden, en gelden nooit met terugwerkende kracht (§5).
2. **Het voorstel is deterministisch.** Twee leerlingen met dezelfde data
   krijgen hetzelfde voorstel. Iedereen kan zijn eigen punt narekenen met
   dit document.
3. **De AI kiest nooit het punt.** De formule berekent het getal; de AI
   schrijft alleen de tekstuele verantwoording erbij; de leerkracht kan het
   voorstel aanpassen en zet de handtekening. Punten verschijnen pas op een
   rapportmoment, nooit live tijdens het werk: wanneer het punt op het
   rapport gaat, geeft de leerkracht het vrij en lees je in de app het
   afgetekende rapport met de verantwoording erbij (§2.9). Tussentijds zie
   je je voortgang, geen cijfer (§1.7).

---

## 1. Wat de tutor over je bijhoudt

### 1.1 Leerdoelen en overtuigingen

Het curriculum bestaat uit doelen → subdoelen → **leerdoelen** (LO's, van
*learning objectives*). Een leerdoel is één afgebakend ding dat je moet
kunnen, zoals "een for-lus schrijven" of "voorspellen wat een if/else
afdrukt".

Voor elk leerdoel houdt de app een **overtuiging** (belief) bij: hoe zeker
is het systeem dat jij dit beheerst? Die overtuiging is een
Beta-verdeling met twee tellers, **α** (alfa) en **β** (bèta):

- **α** telt het gewogen bewijs *vóór* beheersing (goede antwoorden).
- **β** telt het gewogen bewijs *tégen* beheersing (foute antwoorden).

Elk leerdoel start op **(α, β) = (1, 1)**: "geen idee, 50/50". Uit de twee
tellers volgen de twee getallen die overal in dit document terugkomen:

```
gemiddelde   μ = α / (α + β)        → hoe waarschijnlijk is beheersing?
bewijsmassa  n = α + β              → hoeveel bewijs ligt eronder?
```

Een leerdoel op (5, 1) heeft μ ≈ 0,83 met n = 6: waarschijnlijk beheerst,
redelijk wat bewijs. Een leerdoel op (1, 1) heeft ook een μ (0,5), maar
n = 2 zegt: dat gemiddelde betekent nog niets.

### 1.2 Wat één antwoord doet

Na elk antwoord beoordeelt het taalmodel (de "grader") welk leerdoel of
welke leerdoelen je antwoord raakte, en geeft per leerdoel een signaal:
**positief**, **negatief** of **neutraal**, met een sterkte **sterk**,
**matig** of **zwak**. Neutraal doet niets (het antwoord raakte het
leerdoel, maar bewees niets). Voor de rest geldt:

| sterkte | basisgewicht |
| --- | --- |
| sterk | 2,0 |
| matig | 1,0 |
| zwak | 0,5 |

Dat basisgewicht wordt vermenigvuldigd met de **moeilijkheidsfactor** van
de vraag — en die hangt sinds v1.0.14 af van het teken van het signaal:

| moeilijkheid | positief signaal | negatief signaal |
| --- | --- | --- |
| makkelijk | × 0,6 | × 1,4 |
| gemiddeld | × 1,0 | × 1,0 |
| moeilijk | × 1,4 | × 0,6 |

Het resultaat komt bij α (positief signaal) of bij β (negatief signaal).
Een sterk-positief antwoord op een moeilijke vraag telt dus voor
2,0 × 1,4 = 2,8 bij α; een sterk-negatief antwoord op diezelfde vraag
voor 2,0 × 0,6 = 1,2 bij β.

> **Belangrijk gevolg.** De moeilijkheidsfactor is *asymmetrisch*: een
> juist antwoord op een moeilijke vraag bewijst veel, een fout antwoord
> erop weinig — en op een makkelijke vraag is het net omgekeerd. Daardoor
> is je gemiddelde μ **niveaubewust**: dezelfde grens van 0,80 (§1.5)
> komt overeen met ongeveer 90% juist op makkelijke vragen, 80% op
> gemiddelde en ongeveer 63% op moeilijke. Wie op gemiddeld 76% haalt en
> daardoor naar moeilijk gepromoveerd wordt (§1.6), zakt daar naar
> ongeveer 60% juist — en μ blijft nagenoeg gelijk (≈ 0,78). Een promotie
> kan je dus niet meer uit je beheersing duwen, en een demotie naar
> makkelijk maakt beheersing niet goedkoper. Ook "vastgelopen" (§1.7)
> leest zo het niveau mee: op moeilijk ben je dat pas onder ongeveer 39%
> juist, op gemiddeld onder 60%. Tot v1.0.13 gold de factor symmetrisch
> (ook een fout op moeilijk woog × 1,4) en was μ gewoon je
> scorepercentage, op welk niveau je ook
> zat; omdat de kalibratie je bewust parkeert waar je 40–75% scoort,
> eindigde een goed gekalibreerde leerling die lang genoeg bevraagd werd
> per ontwerp onder de beheersingsgrens. Moeilijkheid telt daarnaast nog
> apart mee in de puntformule, via de ratel van §2.5.

Een **juist antwoord op een meerkeuzevraag** weegt sinds v1.1 de helft
(× 0,5): een aangeklikte optie bewijst minder dan een antwoord dat je zelf
schreef, want je kan ook gokken. Een sterk-positief signaal op een
meerkeuzevraag telt dus als een matig op een andere vraag. Dat geldt of de
app je keuze met de sleutel van de vragenbank beoordeelde of het
taalmodel, en voor elk positief signaal van die oefening, ook op een ander
leerdoel. Een fout antwoord op een meerkeuzevraag weegt zoals elk fout
antwoord, en een vervolgvraag erop zoals elke vervolgvraag: die
beantwoord je in je eigen woorden.

Antwoorden op **vervolgvragen** (de doorvraagjes na een gewoon antwoord)
tellen ook mee, maar afgetopt op sterkte *zwak* (0,5) en gerekend als
moeilijkheid *gemiddeld*. Ze zijn echt bewijs, maar de vraag was niet als
gekalibreerde meting ontworpen. Was je antwoord op de vraag zelf half
juist en beantwoord je de vervolgvraag juist, dan telt die vraag sinds
v1.1.3 wel als juist beantwoord voor voorwaarde 4 van §1.5; het gewicht
van de vervolgvraag blijft 0,5.

Een signaal op een **ander leerdoel van het subdoel waaraan je werkt**
telt mee met het gewicht van de vraag, maar toont dat leerdoel niet aan
(voorwaarde 3 van §1.5, en de ratel van §2.5): de moeilijkheid was
gekozen voor het leerdoel dat bevraagd werd. Daarvoor is een vraag over
dat leerdoel zelf nodig, en die stelt de tutor vanzelf zolang het niet
beheerst is (sinds v1.0.23).

De grader mag een antwoord ook laten meetellen voor een leerdoel uit een
**eerder subdoel** van hetzelfde hoofddoel. Wat daarmee gebeurt, hangt
af van het teken. Een **positief** signaal (het antwoord toont dat een
ouder leerdoel zit) telt gewoon mee voor dat oudere leerdoel, met de
sterkte die de grader opgeeft, maar gerekend als moeilijkheid
*gemiddeld*: de moeilijkheid van de vraag was gekozen voor het leerdoel
dat bevraagd werd, niet voor het oudere. De ratel van §2.5 beweegt er
niet door, en de voortgangsbalkjes van het oudere subdoel evenmin;
alleen de overtuiging (α, en sinds v1.1 door het vergeten van §1.4 ook
β) en de decay-klok (§1.3) veranderen. Een **negatief** signaal
(een `print()` die misgaat in een lus-oefening) is sinds v1.0.13 géén
bewijs maar een **aanleiding**: het is het minst betrouwbare oordeel dat
het systeem kent — afgeleid uit een antwoord over iets anders, zonder
dat de vraag daarvoor ontworpen was — en het treft per definitie
leerdoelen die je al achter je hebt en die de tutor niet meer
rechtstreeks bevraagt, zodat het nooit meer weersproken zou worden. Het
verandert dus niets aan α, β of de decay-klok van het oudere leerdoel.
In plaats daarvan onthoudt de app dat er iets te controleren valt, en
stelt de eerstvolgende sessie er een opfrisvraag over (§2.8); *die*
rechtstreekse meting telt, met volle sterkte.

### 1.3 Vergeten (decay)

Kennis die je niet gebruikt, zakt weg — en de overtuigingen doen dat ook,
met een **halveringstijd van 60 dagen**. Bij elke lezing van een
overtuiging wordt eerst dit toegepast:

```
d = 0,5 ^ (verstreken dagen / 60)
α_effectief = 1 + (α − 1) × d
β_effectief = 1 + (β − 1) × d
```

De vorm `1 + (… − 1) × d` zorgt dat een onaangeroerd leerdoel terugzakt
naar de startwaarde (1, 1) — "we weten het niet meer" — en niet naar nul.
Ter referentie:

| tijd zonder oefenen | d | effect |
| --- | --- | --- |
| 1 week | ≈ 0,92 | nauwelijks zichtbaar |
| 2 weken (kerst/paasvakantie) | ≈ 0,85 | kleine dip |
| 10 weken (zomer) | ≈ 0,31 | fors: een (10, 2) wordt (3,8, 1,3), μ zakt van 0,83 naar 0,74 |

Decay is eerlijk als *meting* (programmeren vraagt regelmatig oefenen),
maar zou oneerlijk zijn als *puntenmechanisme* voor wie vroeg klaar was.
Daarom bestaan de opfris- en transfermechanismen van §2.8: tegen het
rapportmoment zijn je overtuigingen vers.

### 1.4 Vergeten per antwoord, en het bewijsplafond

Bij elk nieuw antwoord krimpt het bewijs dat een leerdoel al heeft (boven
de startwaarde) eerst met een vaste factor **λ = 0,7**, en dan komt het
nieuwe bewijs erbij:

```
α ← 1 + (α − 1) × 0,7
β ← 1 + (β − 1) × 0,7
(α, β) + het nieuwe bewijs
```

Dat geldt voor juiste en foute antwoorden, en bij elk signaal dat gewicht
heeft: de vraag zelf, een vervolgvraag, een signaal van opzij en
transfer-krediet (§2.8). Een neutraal signaal verandert niets. Vergeten
in de tijd (§1.3) blijft daarnaast zoals het is: dat gaat per dag, dit
per antwoord.

Eén uitzondering (sinds versie 1.1.2): **een antwoord dat niet fout is,
maakt een beheerst leerdoel nooit onbeheerst.** Is een leerdoel op dat
moment beheerst (§1.5) en krijgt het een signaal dat niet negatief is,
dan rekent de app eerst met vergeten. Zou het leerdoel daardoor onder
μ 0,80 of onder bewijs 5,75 komen, dan komt het nieuwe bewijs erbij
zonder te vergeten. Een voorbeeld: drie juiste antwoorden op gemiddeld
geven (5,38; 1), beheerst. Een juiste vervolgvraag telt 0,5. Met vergeten
werd dat (4,07; 1) + 0,5, bewijs 5,57: niet meer beheerst, na een juist
antwoord. Nu wordt het (5,88; 1). Een fout antwoord vergeet zoals altijd,
en op de weg naar beheerst verandert er niets.

Waarom: μ was in wezen het gemiddelde van al je antwoorden, en dat
veronderstelt dat je al die tijd even goed was. Wie leert, verandert net.
Vijf fout en dan vier juist is niet "kan het voor 45%", maar "heeft het
nu door". Nu wegen je eerste antwoorden minder naarmate er meer volgen,
de goede en de foute. Sterke antwoorden op gemiddeld, thuis:

| reeks | tot v1.0.23 | sinds v1.1 |
| --- | --- | --- |
| nieuw leerdoel: juist, juist, juist | 0,88, beheerst na het 2e | 0,84, beheerst na het 3e |
| F F J F J J F J J J | 0,59 | 0,75 |
| 6 fout, dan 4 juist | 0,42 | 0,72 |
| 12 fout, dan 4 juist | 0,39 | 0,70 |
| 20 keer afwisselend juist en fout | 0,48 | 0,43 |
| 10 juist, dan 1 fout | 0,85 | 0,65 |

- **Een nieuw leerdoel vraagt thuis op gemiddeld drie juiste antwoorden**
  in plaats van twee (§1.5). Op moeilijk, of in de les, volstaan er nog
  altijd twee.
- **Na veel fouten blijft de weg naar beheerst kort**, hoe lang je
  geschiedenis ook is.
- **Afwisselend juist en fout blijft rond 0,45**: veel oefeningen alleen
  maken je niet beheerst.
- **μ beweegt meer**, ook naar beneden. Je stempel blijft staan (§2.2),
  maar de tutor vraagt het leerdoel dan opnieuw. Een klein positief
  signaal (zwak, of transfer-krediet) op een leerdoel met veel bewijs kan
  μ zelfs iets doen zakken: het oude bewijs krimpt meer dan het nieuwe
  erbij doet. Onder de grens van beheerst komt het daardoor niet (de
  uitzondering hierboven).

Daardoor blijft de bewijsmassa vanzelf begrensd, onder 14. Het
**bewijsplafond van α + β ≤ 20** blijft als vangnet: zou nieuw bewijs daar
overheen gaan, dan krimpt het bestaande bewijs eerst evenredig. Met het
vergeten wordt het bijna niet meer bereikt; een leerdoel dat vóór v1.1
op het plafond stond, zakt bij het volgende antwoord eronder. Tot v1.1
was het plafond de enige krimp. Op het plafond bewoog μ nog maar weinig:
in de eerste drie mijlpalen stonden 47 van de 73 kernleerdoelen zonder
stempel met μ tussen 0,70 en 0,80 op α + β ≥ 18. Die waren in de
praktijk niet meer te halen, en de leerkracht telde ze met de hand mee.
De factor 0,7 koos de leerkracht op een herspeling van alle oefeningen
tot dan (#248): daarmee kwamen 55 van de 68 leerdoelen die hij met de
hand meetelde vanzelf uit, zonder de punten van de andere leerlingen op
te drijven.

### 1.5 Wanneer is een leerdoel "beheerst"?

Een leerdoel geldt als **beheerst** wanneer alle vier tegelijk waar zijn:

1. **μ ≥ 0,8** — het systeem is er redelijk zeker van;
2. **n = α + β ≥ 5,75** — die zekerheid steunt op minstens twee juiste
   antwoorden, niet op één gelukstreffer. Eén antwoord voegt hoogstens
   3,5 toe (sterk, moeilijk, in de les: 2,0 × 1,4 × 1,25), dus vanuit de
   start (1, 1) kom je met één antwoord op 5,5. Sinds v1.1 krimpt het
   eerste antwoord voor het tweede erbij komt (§1.4): op gemiddeld thuis
   geven twee juiste antwoorden 5,4 en drie 6,38, op moeilijk of in de
   les volstaan er twee. Tot v1.0.22 was de grens 4, en sinds v1.0.19
   volstond in de les zo één juist antwoord op moeilijk;
3. **je hebt dit leerdoel minstens één keer positief aangetoond op het
   moeilijkheidsniveau waarop je toen gekalibreerd stond, of hoger, in
   een vraag over dat leerdoel zelf;**
4. **je beantwoordde minstens twee vragen over dat leerdoel zelf juist,
   waarvan minstens één geen meerkeuzevraag** (sinds v1.1). Juist
   betekent: het antwoord was helemaal juist, niet half juist. Sinds
   v1.1.3 telt een half juist antwoord ook als juist wanneer je de
   vervolgvraag erop juist beantwoordt (één keer per vraag, ook als er
   twee vervolgvragen komen): dan heb je je antwoord afgemaakt. Een
   signaal van opzij, een vervolgvraag na een juist of fout antwoord en
   transfer-krediet tellen hier niet mee, al veranderen ze wel je
   overtuiging.

Voorwaarde 3 sluit het "makkelijke-vragen-farmen" af: wie alleen op
makkelijk juist antwoordt, haalt de beheersing niet, hoe hoog μ ook klimt.
Ze wordt bijgehouden als een **ratel** (ratchet): eenmaal aangetoond,
blijft aangetoond — een latere kalibratiedaling maakt dat niet ongedaan.

Voorwaarde 4 zorgt dat je een leerdoel zelf toont: twee keer een optie
aanklikken is geen behaald doel, en een leerdoel waar de tutor het alleen
van opzij zag, is niet aangetoond. Tot v1.1 kon dat wel: van 201
stempels sinds 21 oktober vielen er 71 na één vraag over het leerdoel
zelf, en 83 steunden, als vragen over het leerdoel zelf, alleen op
meerkeuzevragen. Heeft een leerdoel nog geen juiste vraag die geen
meerkeuzevraag was, dan stelt de tutor er een andere soort vraag over:
een vraag om in je eigen woorden te beantwoorden, of code om uit te
leggen. Op de herspeling van alle oefeningen kost dat 17 à 23% meer
oefeningen. Een leerdoel van vóór v1.1 telt zijn juiste vragen vanaf nul,
tenzij de app ze bij de invoering uit je oefeningen aanvult. Een stempel
die je al had, blijft staan.

Beheersing wordt bij elke update opnieuw gecontroleerd: door decay of
nieuwe fouten kan een leerdoel terugvallen naar "niet beheerst"
(voorwaarden 1 en 2); de ratel van voorwaarde 3 en de juiste vragen van
voorwaarde 4 blijven. Dat terugvallen stuurt wat de tutor doet —
vraagkeuze, opfrisvragen — niet je punt: de app onthoudt per leerdoel
wanneer de voorwaarden voor het eerst samen golden, en het is die stempel
die de formule van deel 2 leest (§2.2).

### 1.6 Jouw moeilijkheidsniveau (kalibratie)

Los van de leerdoelen houdt de app per leerling één globaal
moeilijkheidsniveau bij: **makkelijk / gemiddeld / moeilijk**. Iedereen
start op gemiddeld. Het systeem kijkt naar je laatste 10 antwoorden,
gefilterd op vragen die op je huidige niveau gesteld werden:

- **Promotie** (één trap omhoog): minstens 4 zulke antwoorden in het
  venster én minstens 75% volledig juist.
- **Demotie** (één trap omlaag): minstens 3 zulke antwoorden én minstens
  60% fout of half-juist. Demotie reageert bewust sneller dan promotie:
  te moeilijke vragen zijn frustrerend én vervuilen de metingen.

Daarnaast kan één specifiek leerdoel tijdelijk een trap lager bevraagd
worden als je er twee keer na elkaar sterk-fout op antwoordde — dat
verandert je globale niveau niet.

Dit kalibratieniveau stuurt welke vragen je krijgt. Het is *met opzet*
beweeglijk (één mindere week kan je een trap doen zakken) — en precies
daarom gaat het **niet** rechtstreeks in de puntformule (§2.5).

### 1.7 De voortgangsbalkjes

Het voortgangsbalkje van een subdoel toont de fractie van de
niet-optionele leerdoelen die beheerst zijn. Een leerdoel waarop je écht
bent vastgelopen blokkeert je doorstroming niet — het systeem laat je
verder — maar telt in het balkje eerlijk als niet-beheerst. Schuif je zo
met een vastgelopen leerdoel door naar het volgende subdoel, dan blijft
het balkje van het afgeronde subdoel dus
onder de 100% staan (bijvoorbeeld 4 van de 5); dat het subdoel afgerond
is, toont de app apart met een vinkje (sinds v1.0.15 een eigen stempel op
je voortgang, `advancedAt`), niet door het balkje vol te maken. Het
balkje van een hoofddoel is het gemiddelde van zijn subdoelen.

**Vastgelopen** betekent sinds v1.1: **minstens 6 eigen vragen en μ
onder 0,6**. Een eigen vraag is een vraag over dat leerdoel zelf, geen
vervolgvraag en geen signaal van opzij, wat het antwoord ook was. Waarom
6: na vier pogingen zonder juist antwoord vraagt de tutor een niveau
lager, en zo blijven er twee vragen op dat niveau. Tot v1.0.23 telde de
bewijsmassa (α + β ≥ 10, of ≥ 18 bij het plafond met μ onder 0,75), maar
die zegt met het vergeten van §1.4 niet meer hoe vaak je het probeerde,
en zo werd je soms vastgelopen genoemd terwijl je het net begon te
kunnen. Een leerdoel van vóór v1.1 telt zijn eigen vragen vanaf nul.
Vastgelopen betekent "nu niet", niet "nooit": sinds v1.1 komt zo'n
leerdoel later terug met een controlevraag, eerst een niveau lager
(§2.8).

**Tijdens het oefenen** (sinds v1.0.21) bestaat het balkje onder je
huidige subdoel uit één stuk per niet-optioneel leerdoel. Sinds v1.1.4
toont elk stuk **hoeveel juiste antwoorden je nog nodig hebt** om dat
leerdoel te beheersen (§1.5): het getal staat in het stuk. Geteld zoals
je ze zou krijgen: sterk juist, thuis, geen meerkeuzevraag, met het
vergeten van §1.4, op het niveau waarop de tutor het leerdoel nu vraagt
(een niveau lager als §1.6 dat zo beslist; dan moet er nog één juist
antwoord op jouw niveau bij). Een nieuw leerdoel vraagt er zo 2 op
moeilijk, 3 op gemiddeld en 8 op makkelijk. De vulling volgt het getal:
een nieuw leerdoel is leeg, elk juist antwoord vult een stap (op
gemiddeld een derde), en bij 0 is het stuk vol. Een leerdoel waarop je
vastliep, toont gewoon zijn getal; het is niet meer vol. Heb je het
leerdoel **aangetoond** (de stempel van §1.5), dan staat er een vinkje
in het stuk, en dat blijft staan als de vulling zakt. Het stuk van het
leerdoel van je huidige oefening heeft een kader. Het getal volgt je
overtuiging, ook naar beneden: na een fout of half juist antwoord op
dat leerdoel, na een fout die de tutor erop zag in een vraag over iets
anders, of als je vragen makkelijker worden, kan het stijgen, ook als
het stuk vol was. Zonder zo'n reden stijgt het niet: een antwoord dat
niet fout is, zet je nooit terug, ook al kan het vergeten van §1.4
een licht juist antwoord (een vervolgvraag, een zwak signaal) minder
laten toevoegen dan het wegneemt. Ga je met je muis over een stuk (of
tik je erop), dan zie je de "Je kan …"-zin van het leerdoel, het getal
in woorden, of het aangetoond is, en waarom het getal steeg; tussen de
stukken zie je het hele subdoel: "2 van 5 onderdelen beheerst, nog 6
juiste antwoorden". Steeg het door een **vervolgvraag** die niet juist
was, dan zegt de uitleg dat (sinds v1.1.5). Was je antwoord op de
oefening zelf juist, of telde het als juist doordat je het in een
vervolgvraag afmaakte (§1.5), dan staat er ook dat dat juiste antwoord
blijft meetellen: het blijft een juist beantwoorde vraag over het
leerdoel zelf, alleen je overtuiging zakte. Wanneer je een nieuwe sessie
begint, volgen de stukken weer je overtuigingen zoals ze dan zijn, ook
na het verval sinds je vorige sessie. Schuif je door met een vastgelopen leerdoel,
dan sluit het subdoel af met een stuk dat niet vol is, zonder melding;
het leerdoel komt terug met een controlevraag (§2.8). Het overzicht van
je leerkracht toont nog altijd het aandeel beheerste leerdoelen van
hierboven, het leerpad sinds v1.0.22 de aangetoonde (hieronder), en aan
het punt verandert dit niets.

**Op het leerpad** (sinds v1.0.22) telt elk balkje de leerdoelen die
je **aangetoond** hebt: die met de stempel van §1.5, dezelfde die het
punt leest (§2.2). Onder elk subdoel staat het in woorden, bijvoorbeeld
"3 van 4 aangetoond"; het balkje van een hoofddoel is het gemiddelde
van zijn subdoelen. Een afgerond hoofddoel toont dezelfde rij subdoelen
als het hoofddoel waaraan je werkt, zodat je ook daar ziet wat er nog
open staat. Tik je op een subdoel, dan zie je zijn leerdoelen als hun
"Je kan …"-zin, elk met **aangetoond** of **nog niet aangetoond**. Een
optioneel leerdoel staat er onderaan bij, met "optioneel", en telt niet
mee in het "3 van 4". Een aangetoond leerdoel blijft aangetoond, wat je
daarna ook doet. Het leerpad geeft geen oefenadvies per leerdoel en
heeft geen knop om er opnieuw aan te werken: de tutor kiest zelf je
oefeningen. Of een aangetoond leerdoel in je punt meetelt, en hoe
zwaar, hangt af van de mijlpaal en van het niveau waarop je het
aantoonde (§2.1, §2.5).

**De balkjes zijn geen punten.** Ze tonen live de stand van je
overtuigingen, op het leerpad die van je stempels; het rapportpunt komt
uit de formule van deel 2 en wordt alleen op rapportmomenten berekend.

---

## 2. Van meting naar puntvoorstel

### 2.1 Mijlpalen en de 50-lijn (Angoff)

Per rapportperiode legt de leerkracht een **mijlpaal** vast: de verzameling
leerdoelen die tegen dat rapport gekend hoort te zijn ("deze doelen
verwacht ik begin oktober"). Voor elke mijlpaal beantwoordt de leerkracht
vooraf, per leerdoel, de Angoff-vraag: *beheerst een leerling die nog nét
geslaagd is dit leerdoel?*

- Ja → **kernleerdoel** (set K);
- Nee → **uitbreidingsleerdoel** (set U).

Daarnaast legt de mijlpaal het **verwachte moeilijkheidsniveau** vast
(makkelijk / gemiddeld / moeilijk) waarop de kern aangetoond hoort te zijn.

Zo is de betekenis van de 50 vastgeklikt: **de volledige kern beheersen op
het verwachte niveau = 50/100.** Alles daarboven komt uit uitbreiding en
uit aantonen op hogere moeilijkheid.

### 2.2 Welke gegevens de formule gebruikt

Op het rapportmoment leest de formule per leerdoel van de mijlpaal:

- **beheerst?** — of dit leerdoel **ooit** aan de voorwaarden van
  §1.5 heeft voldaan. De app zet per leerdoel een eenmalige stempel op het
  moment dat ze voor het eerst samen gelden, en sinds v1.0.12 leest de
  formule die stempel — niet de overtuiging zoals ze nu staat. Een latere
  meting die tegenvalt, een signaal vanuit een ander subdoel (§1.2) of
  decay (§1.3) kan de stempel niet meer wegnemen; die sturen de tutor
  (§1.5, §2.8), niet je punt. Verder werken kan je punt dus nooit
  verlagen. En het punt rust daarmee niet op weinig oordelen: de stempel
  valt pas wanneer het *opgebouwde* bewijs — alle rechtstreekse metingen
  tot dan — de grens passeert, dus één verkeerd oordeel van de AI kan hem
  hoogstens uitstellen, nooit wegnemen;
- **hoogste aangetoonde moeilijkheid** — de drietraps-ratel van §2.5.

Daaruit volgen drie fracties:

```
k = beheerste fractie van de kernleerdoelen K,
    waarbij een kernleerdoel alleen meetelt als het beheerst is
    én de ratel ≥ het verwachte niveau van de mijlpaal staat
u = beheerste fractie van de uitbreidingsleerdoelen U
d = fractie van alle beheerste mijlpaal-leerdoelen (K ∪ U)
    waarvan de ratel op "moeilijk" staat
```

### 2.3 Beheersingsscore M

```
M = 50 · C(k)  +  50 · k · ( w_u · u + w_d · d )        (op 100)
```

- **C(k)** is een stijgende curve met C(0) = 0 en C(1) = 1: zij bepaalt
  hoe streng onvolledige kernbeheersing wordt afgerekend onder de 50. In
  v1 is C(k) = k (recht evenredig); de vorm is nog voorlopig (§4).
- Het deel boven de 50 is alleen te verdienen via **uitbreiding** (u) en
  **moeilijkheid** (d), met gewichten w_u + w_d = 1 (waarden: §4).
- De factor **k** vóór het boven-50-deel koppelt de top aan de kern: wie
  de kern maar half beheerst, kan met uitbreidingswerk niet alsnog naar
  een topscore. Een hardere afsluiting (bv. boven-50 pas vanaf een
  kerndrempel) is een open parameter (§4).

Volledige kern, volledige uitbreiding, alles op moeilijk aangetoond
→ M = 100.

### 2.4 Groeiscore G — vervallen sinds v1.0.16

Tot v1.0.15 telde naast de stand M ook een **groeiscore G** mee: welk deel
van je persoonlijke kloof naar de mijlpaal je in de periode had gedicht,
gemeten tegen een momentopname van je beheersing bij de periodestart. Die
term is geschrapt; het punt is sindsdien de beheersingsscore zelf (§2.6).

Waarom. De trage starter die G moest beschermen, is al beschermd door wat
M leest: de stempel van §2.2 zegt *of* je een leerdoel hebt aangetoond,
niet *wanneer*, dus een leerdoel dat je in de laatste week aantoonde telt
precies even zwaar als een uit de eerste week (§3.1). G voegde daar vooral
ruis aan toe — een getal dat afhing van het moment waarop de momentopname
toevallig genomen werd — en liet de app anders rekenen dan de evaluatie
buiten de app, die al P = M gebruikte. Hoe een mijlpaal met verwachtingen
per periode om moet gaan met wat je vóór die periode al kon, is een
latere herziening van deel 2 (§4).

### 2.5 De rol van moeilijkheid

Moeilijkheid verdient een eigen plek in het punt — maar via het juiste
signaal.

- **Niet alleen via μ:** sinds v1.0.14 leest μ het niveau mee (de
  asymmetrische factor van §1.2), maar μ zegt alleen *of* je de lat op
  jouw niveau haalt, niet *hoe hoog* die lat lag. Dat laatste onthoudt de
  ratel hieronder. Moeilijkheid telt zo voorlopig twee keer — een
  soepelere μ op moeilijk én de bonus via d — en dat blijft bewust zo tot
  de herziening van deel 2 (§4).
- **Niet via je globale kalibratieniveau (§1.6):** dat is bewust
  beweeglijk. Eén mindere week doet je zakken — maar de foute antwoorden
  van die week hebben je overtuigingen dan al verlaagd. Het niveau er
  bovenop laten meetellen zou dezelfde slechte week twee keer aanrekenen.
- **Wel via de drietraps-ratel per leerdoel:** de app onthoudt per
  leerdoel het **hoogste niveau (makkelijk / gemiddeld / moeilijk) waarop
  je ooit een positief signaal verdiende** — per trap éénrichting, net als
  de bestaande ratel van §1.5 (waarvan dit de uitbreiding is; voor ouder
  opgeslagen data zonder trapinformatie geldt de oude betekenis
  "aangetoond op niet-makkelijk" als "gemiddeld").

In de formule werkt dat uitsluitend **boven de 50-lijn**: de kern op het
verwachte niveau opent de 50 (via k), volgehouden aantonen op *moeilijk*
koopt de topband (via d). Moeilijkheid is een differentiator naar boven,
nooit een extra poort naar beneden.

### 2.6 Het puntvoorstel

```
P = M
```

Het puntvoorstel is de beheersingsscore van §2.3 op het moment van
berekenen — sinds v1.0.16 zonder groeiterm en zonder beginpunt van de
periode (§2.4). Het rapport certificeert beheersing van de leerstof, en
dat is wat M meet.

Het voorstel P wordt afgerond op een geheel punt en gaat, samen met de
verantwoording, naar de leerkracht. De verantwoording wordt door de AI
geschreven op basis van je statusrapporten en je voortgangshistoriek en
legt uit *waarom* de cijfers zijn wat ze zijn — ze bevat geen eigen
oordeel over het punt. De leerkracht kan het voorstel aanpassen voor
context die het systeem niet ziet, kan de verantwoording ook zelf
herschrijven — ook nog na het aftekenen, wanneer een gesprek met jou de
eerste formulering achterhaald heeft — en tekent af. Het getekende punt is
het rapportpunt; aan het getal verandert een herschreven tekst niets
(§3.3).

### 2.7 Herkomst van bewijs: klas en thuis

Niet al het bewijs is even hard. Werk in de les krijgt een **bescheiden
hoger bewijsgewicht** dan werk thuis: het gewicht van §1.2 wordt met een
factor **s ≥ 1** vermenigvuldigd voor antwoorden onder toezicht (waarde
van s: §4). Onder toezicht betekent: **binnen de lestijd van je klas**,
vanaf 10 minuten voor het begin van een les tot 10 minuten na het einde.
Je leerkracht houdt de lesuren van elke klas bij in de app. Er is geen
knop per antwoord; het tijdstip van je antwoord bepaalt het automatisch.
Waar je zit, speelt geen rol: oefen je ziek thuis op het lesuur, dan telt
dat ook als lestijd. Al het andere is thuiswerk: 's avonds, in het
weekend, of zolang je klas in de app geen lesuren heeft — behalve in een
klas zonder lesuren die alles als les laat tellen (hieronder).

**Een klas zonder lesuren** (sinds v1.1.6). Werk je altijd thuis omdat je
klas geen lesuren heeft, zoals wie zijn diploma via de middenjury haalt,
dan kan je leerkracht voor je klas instellen dat **al je oefeningen tellen
als werk in de les**. Elk antwoord is dan onder toezicht, op elk moment,
en weegt × s, in beide richtingen; een nieuw leerdoel vraagt zo op
gemiddeld twee juiste antwoorden in plaats van drie (§1.5). De lesuren die
voor je klas misschien nog in de app staan, tellen dan niet meer. De
telling op het voorstel en de evaluatie buiten de app lezen ook je
oefeningen van vóór die instelling zo; je overtuigingen zelf worden niet
vanzelf herschreven. Wat hieronder over thuiswerk staat — de bevestiging
door later werk in de les en de melding bij een verschil tussen thuis en
de les — valt voor zo'n klas weg: er is geen thuiswerk om te vergelijken.
Het voorstel en de verantwoording noemen daarom ook geen telling in de les
en thuis; bij het voorstel staat "klas zonder lesuren: alles telt als
les".

Thuiskrediet is daarbij **voorlopig in de goede zin**: het telt meteen
volledig mee (thuis doorwerken loont), maar het wordt bevestigd — of
tegengesproken — door je latere prestaties onder toezicht op dezelfde
leerdoelen. Wie thuis "briljant" presteert maar dat in de klas nooit kan
tonen, ziet die overtuigingen door de klasantwoorden vanzelf terugzakken.
Dit is geen geheim controlemechanisme maar open beleid: het maakt eerlijk
thuiswerk waardevol en oneerlijk thuiswerk zinloos.

**Wat je leerkracht daarvan ziet.** Antwoord je op één leerdoel thuis
vooral juist en in de les daarna vooral fout, dan krijgt je leerkracht
daar een melding van. De app kijkt daarvoor naar de vragen over dat
leerdoel in de laatste zes weken, en meldt het pas als het duidelijk is:
minstens drie antwoorden thuis en minstens drie in de les daarna, thuis
meer dan de helft juist, in de les minder dan de helft, en een flink
verschil tussen de twee. Lessen van vóór je thuiswerk tellen niet mee:
wie in de les nog fouten maakte en het daarna thuis onder de knie kreeg,
doet precies wat de bedoeling is. Er is erg weinig thuiswerk, dus de app
meldt dit zuinig; een melding is voor je leerkracht een reden om eens te
kijken, geen oordeel. Ze verandert niets aan je overtuigingen, aan het
gewicht van je antwoorden of aan je punt, en je ziet ze zelf niet in de
app.

### 2.8 Oude leerstof: opfrissen en transfer

**Decay telt niet mee in het punt (sinds v1.0.10).** Decay bestaat om je
terug naar oude leerstof te sturen — ze stuurt de opfrisvragen hieronder,
en daar hoort ze thuis. Een punt is een verslag van wat je hebt aangetoond,
geen schatting van wat je intussen misschien vergeten bent: een leerdoel
dat je in september aantoonde, héb je aangetoond, wat de rapportdatum ook
is. Ze toepassen op het punt strafte bovendien precies de verkeerde
leerling. De tutor stopt met doorvragen zodra beheersing vaststaat (§3.2),
dus een sterke leerling eindigt met **dunne** bewijsmassa — α ≈ 4 à 5, de
beheersingsdrempel zelf — en zo'n overtuiging zakt binnen één tot drie
weken onder gemiddelde 0,80, terwijl de vaak herhaalde overtuiging van een
worstelende leerling genoeg massa draagt om het uit te zingen. Dat keerde
§3.2 om in plaats van ze te eerbiedigen. Sinds v1.0.12 volgt dit vanzelf
uit §2.2: het punt leest de stempel, en aan een stempel valt niets te
vervallen.

De mechanismen hieronder houden je *overtuigingen* vers — zij bepalen
wanneer de tutor je opnieuw bevraagt:

- **Transfer-krediet.** Oudere leerdoelen zitten vaak impliciet in nieuw
  werk: wie in december een while-lus schrijft, gebruikt daarin nog
  steeds `print()` en variabelen. Wanneer de grader ziet dat je een
  eerder beheerst leerdoel uit een *ander* subdoel correct gebruikt in een
  werkende oplossing van een nieuwe oefening, krijgt dat oude leerdoel een
  klein positief signaal: de decay-klok wordt teruggezet. De overtuiging
  stijgt licht als er weinig bewijs ligt; ligt er veel, dan zakt μ sinds
  v1.1 zelfs iets, omdat ook hier eerst het oude bewijs krimpt (§1.4).
  Een leerdoel dat op dat moment beheerst is, blijft dat (§1.4).
  Je stempel (§2.2) blijft staan. Dit werkt alleen positief (een foute of half-juiste
  oplossing telt langs deze weg niet tegen het oude leerdoel — en levert
  het ook niets op; wijst de fout wél duidelijk op een gat in dat oude
  leerdoel, dan geeft de grader daar een gewoon negatief signaal op, zie
  §1.2), alleen voor leerdoelen die eerder door directe bevraging beheerst
  raakten (de app onthoudt per leerdoel wanneer dat voor het eerst
  gebeurde), en met klein gewicht — de Beta-wiskunde zorgt zelf voor
  afnemende meeropbrengst. De moeilijkheidsratel van §2.5 beweegt er
  niet door: de moeilijkheid van de oefening was voor het nieuwe
  leerdoel gekozen, niet voor het oude.
- **Opfrisvragen.** Leerdoelen die *niet* vanzelf in nieuwe leerstof
  terugkeren en lang niet bevraagd zijn, krijgen af en toe een korte
  opfrisvraag in de gewone oefenflow. Dat is meteen goede didactiek
  (ophaaloefening) én houdt de meting vers. Concreet: een sessie kan
  openen met **één** opfrisvraag (de app kondigt ze aan) over een eerder
  beheerst leerdoel uit een ander subdoel van hetzelfde hoofddoel waarvan
  de overtuiging al **30 dagen** niet meer geschreven is — het langst
  onaangeroerde leerdoel eerst. Omdat ook transfer-krediet een schrijving
  is, komen leerdoelen die je in nieuw werk blijft gebruiken hier
  vanzelf niet in terecht. Eén uitzondering op de 30 dagen: wees een
  latere oefening op een mogelijk gat in zo'n eerder beheerst leerdoel
  (een negatief signaal op een eerder subdoel, §1.2 — dat sinds v1.0.13
  de overtuiging zelf niet raakt), dan wordt het bij de eerstvolgende
  sessiestart opgefrist, ook al is het pas geschreven — de app onthoudt
  die vraag tot het leerdoel opnieuw rechtstreeks bevraagd is;
  transfer-krediet of een positief signaal van opzij heft ze niet op,
  want de vraag wordt beantwoord door ze te stellen. Zulke leerdoelen
  gaan voor op de gewoon-verouderde; een juist beantwoorde opfrisvraag
  zet het leerdoel daarna terug op de gewone klok van 30 dagen. Sinds
  v1.1 komt een leerdoel waarop je de opfrisvraag niet juist
  beantwoordde, in de volgende sessie terug, in plaats van na 30 dagen.
  Het antwoord telt als een gewone
  meting van
  dat leerdoel (§1.2, op je huidige moeilijkheidsniveau, met de
  herkomst van §2.7): een juist antwoord verhoogt de overtuiging en
  beweegt ook de ratel van §2.5, een fout antwoord verlaagt ze. De vraag
  telt niet mee voor je kalibratieniveau (§1.6) en verandert niets aan
  de voortgangsbalkjes.
- **Controlevragen (sinds v1.0.17).** Een subdoel kan doorschuiven terwijl
  één leerdoel erin nog niet aangetoond is: de andere zijn beheerst, of
  je liep er even op vast (§1.7). De gewone oefeningen gaan alleen over
  het subdoel waar je nu mee bezig bent, en de opfrisvraag hierboven
  alleen over leerdoelen die je al aantoonde — zo'n leerdoel kwam dus
  nooit meer aan de beurt, en omdat decay een overtuiging nooit óver de
  grens trekt, kon je de stempel van §2.2 er niet meer zelf voor
  verdienen. Daarom stelt de tutor af en toe, midden in het oefenen,
  **één controlevraag** (de app kondigt ze aan) over een leerdoel uit een
  eerder subdoel van hetzelfde hoofddoel dat je nog niet aantoonde,
  waarvan de overtuiging **net onder de grens** staat (μ vanaf 0,70 en
  onder 0,80) en dat al **minstens 7 dagen niet meer rechtstreeks
  bevraagd** is — een signaal van opzij (§1.2) telt daarbij niet als
  vraag. Alleen wanneer je recente werk op je niveau goed gaat: van je
  laatste tien antwoorden is het deel juist, gewogen zoals μ (een juist
  antwoord op moeilijk telt zwaarder, een fout op moeilijk lichter),
  minstens 0,75 — ongeveer 56% juist op moeilijk volstaat, op makkelijk
  is het ongeveer 88%. Wie het nu moeilijk heeft, wordt dus niet naar
  oude leerstof teruggestuurd. Tussen twee vragen over een ander subdoel
  (controle- of opfrisvraag) liggen minstens vijf gewone oefeningen; het
  leerdoel dat het langst niet meer rechtstreeks bevraagd is, komt eerst.
  Het antwoord telt als een gewone meting van dat leerdoel op je huidige
  niveau (§1.2, met de ratel van §2.5 en de herkomst van §2.7): een juist
  antwoord kan het leerdoel over de voorwaarden van §1.5 tillen, en
  dan krijgt het de stempel die het punt leest; een fout antwoord verlaagt
  de overtuiging. Goed of fout, daarna wacht dat leerdoel weer minstens
  een week. Zoals de opfrisvraag telt de controlevraag niet mee voor je
  kalibratieniveau (§1.6) en verandert ze niets aan de voortgangsbalkjes.

  **Sinds v1.0.18 ook boven de grens.** Signalen van opzij (§1.2) kunnen
  de overtuiging van een ouder leerdoel óver de grens tillen: wie in het
  volgende subdoel telkens scripts schrijft die invoer omzetten, toont
  dat hij het kan. Maar ze bewegen de ratel van voorwaarde 3 niet (§1.5).
  Een leerdoel met μ vanaf 0,80 en genoeg bewijs, waarop je nooit
  rechtstreeks een juist antwoord gaf op je niveau, kon je dus niet meer
  aantonen: de tutor vond het gekend en vroeg er niet meer naar. Zo'n
  leerdoel krijgt nu ook een controlevraag. Dezelfde klok geldt
  (minstens 7 dagen na de laatste rechtstreekse vraag, of meteen als het
  nooit rechtstreeks bevraagd werd), maar zonder voorwaarde op je recente
  werk: de overtuiging zegt al dat je het kan, de vraag laat je dat
  tonen. Hetzelfde geldt voor een leerdoel waarvan de app wel weet dat je
  het op je niveau aantoonde, maar niet op welk niveau (ouder opgeslagen
  data zonder trapinformatie, §2.5): het antwoord legt het niveau vast
  waarop het gevraagd werd, in plaats van de lezing "gemiddeld" voor oude
  data. Een juist antwoord vervult voorwaarde 3, en daarmee krijgt het
  leerdoel de stempel van §2.2 en het niveau in de ratel van §2.5; een
  fout antwoord verlaagt de overtuiging, en ook dan wacht het leerdoel
  weer een week. Staan er tegelijk een leerdoel net onder de grens en een
  onbevestigd leerdoel klaar, dan komt het eerste eerst.

  **Sinds v1.1 ook zonder genoeg eigen vragen.** Staat een leerdoel uit
  een eerder subdoel boven de grens, maar heb je er nog geen twee vragen
  over juist beantwoord, waarvan één geen meerkeuzevraag (voorwaarde 4
  van §1.5), dan krijgt het op dezelfde manier een controlevraag. Mist
  het de vraag die geen meerkeuzevraag is, dan is de controlevraag er een
  om in je eigen woorden te beantwoorden; dat geldt ook voor een leerdoel
  net onder de grens. Een stempel die er al is, blijft staan.

  **Sinds v1.1 komt er meer terug.** Tot v1.1 kwam een leerdoel alleen
  terug uit een eerder subdoel van het hoofddoel waar je nu in zit, en
  onder de grens alleen bij μ van 0,70 tot 0,80. Een leerdoel waarop je
  was vastgelopen (§1.7) kwam dus nooit meer terug, en zodra je naar een
  volgend hoofddoel ging, kwam er niets van het vorige terug. Nu:

  - **Open kernleerdoelen**, ook van eerdere hoofddoelen. Een
    kernleerdoel van een mijlpaal (§2.1) zonder stempel, onder de grens
    en niet vastgelopen, krijgt een controlevraag, wat μ ook is: met het
    vergeten van §1.4 kan μ weer bewegen. Voor een leerdoel dat geen
    mijlpaal als kern telt, blijft de band van 0,70 tot 0,80 gelden.
  - **Vastgelopen leerdoelen** (§1.7) zonder stempel. De eerste vraag komt
    een niveau lager dan je kalibratieniveau (op makkelijk blijft het
    makkelijk). Zo'n vraag telt zoals elke vraag een niveau lager: niet
    voor je kalibratieniveau, en niet voor voorwaarde 3 van §1.5. De
    vragen daarna komen weer op je niveau.
  - **Dun aangetoonde stempels van vóór v1.1**: een stempel op minder dan
    twee juist beantwoorde vragen over het leerdoel zelf. Zo'n leerdoel
    krijgt een week na de laatste rechtstreekse vraag één controlevraag.
    De stempel blijft staan, wat het antwoord ook is (§2.2). Weet de app
    nog niet hoeveel juiste vragen er achter een oude stempel zitten,
    dan geldt hij niet als dun: zo komen niet alle oude stempels
    tegelijk terug.

  Dezelfde klok en dezelfde rem als hierboven: minstens 7 dagen na de
  laatste rechtstreekse vraag, alleen als je recente werk goed gaat (niet
  voor een leerdoel boven de grens), en minstens vijf gewone oefeningen
  tussen twee vragen over een ander subdoel. Eerst komen de leerdoelen
  van een mijlpaal waarvan de deadline nog niet voorbij is (de dag van de
  deadline telt nog mee), daarna de rest: een stempel vóór de deadline
  telt mee voor dat rapport, een stempel daarna telt voor het leren, niet
  voor dat rapport (§5).

  **Na het antwoord.** Is het juist en is het leerdoel nog niet beheerst,
  dan volgt de volgende vraag erover in dezelfde sessie, zonder vijf
  oefeningen ertussen (de app kondigt hem aan). Zo kunnen de twee juiste
  vragen die de stempel vraagt (voorwaarde 4 van §1.5) in één sessie
  vallen. Is het niet juist, dan komt het leerdoel in de volgende sessie
  terug, in plaats van na 7 dagen. Voor de ene controlevraag over een
  dun aangetoonde stempel geldt dat niet: daar volgt niets op.

Samen betekenen ze: wie vroeg klaar was en gewoon is blijven werken,
staat er op het rapportmoment vers en terecht goed voor — en wie een
leerdoel net niet haalde maar intussen verder is gegroeid, of het in
later werk toonde zonder dat er rechtstreeks naar gevraagd werd, krijgt
de kans om dat zelf te tonen.

### 2.9 Je rapport in de app

Het afgetekende punt blijft niet bij de leerkracht liggen. Per mijlpaal
geeft de leerkracht de afgetekende rapporten in één keer vrij — op het
moment dat de punten op het rapport gaan, zodat niemand zijn punt dagen
vóór een klasgenoot te zien krijgt. Wat vrijgegeven is, staat in de app
onder **Mijn rapporten**: alleen je eigen rapporten, nieuwste eerst.

Bovenaan staat waar het om gaat: het punt en de verantwoording erbij, plus
de opmerking van de leerkracht als die er een schreef. Daaronder,
opgevouwen tot je ze opent, de cijfers om het na te rekenen — M, en k, u en d met de kern- en uitbreidingsaantallen en het
verwachte niveau van de mijlpaal. Dit document nodigt je uit om je eigen
punt na te rekenen, dus horen die cijfers erbij; maar een rapport opent met
een punt en een uitleg, niet met een formule.

Er staat ook **berekend op [datum]**. Dat is niet automatisch de datum van
de mijlpaal: de leerkracht kiest zelf wanneer de berekening loopt. Wie tot
dat moment is blijven doorwerken, zag dat werk nog meetellen — daarom
staat die datum erbij, zodat een verschil met een klasgenoot geen raadsel
is.

Twee dingen staan er bewust *niet* op: hoeveel beurten je in de klas dan
wel thuis maakte, en hoeveel mijlpaal-leerdoelen als verouderd of
nooit-bevraagd gemeld werden. Het eerste is een principe dat §2.7 al
openlijk uitlegt, het tweede is een betrouwbaarheidssignaal voor de
leerkracht (§3.2). Geen van beide gaat in het getal, en op je eigen
rapportpagina zouden ze lezen als een tellertje over jou in plaats van als
een punt met een uitleg. Wat wél vrijgegeven is, ligt vast: het wordt niet
herrekend wanneer je daarna verder werkt (§5). Herschrijft de leerkracht
achteraf nog de verantwoording, dan wordt die kopie met de nieuwe tekst
opnieuw vrijgegeven; het punt blijft wat het was.

---

## 3. Eerlijkheid en spelregels

### 3.1 Waarom een trage start je rapport niet blijft achtervolgen

Het klassieke probleem van permanente evaluatie: een laag punt in
september blijft in het voortschrijdend gemiddelde staan, ook al is de
achterstand in oktober ingehaald. Deze formule vangt dat drievoudig op:
het punt leest per leerdoel *of* je het aangetoond hebt, niet *wanneer*
(de stempel van §2.2) — wat je in de laatste week inhaalt, telt even zwaar
als wat je in de eerste week al kon, en een trage start laat in M geen
spoor na; de overtuigingen zelf zijn — anders dan een vastgezet cijfer —
altijd herzienbaar door nieuw bewijs; en de leerkracht bepaalt de
frequentie van de rapportpunten, zodat latere punten vroege punten
verdunnen.

### 3.2 Weinig vragen gekregen ≠ verdacht

De tutor stopt met doorvragen zodra beheersing vaststaat. Snelle, sterke
leerlingen hebben dus per leerdoel *weinig* metingen — dat is een gevolg
van goed presteren, geen gebrek aan bewijs tegen hen. Smalle bewijsmassa
is in deze formule daarom nooit een minpunt. De eerlijke
onzekerheidssignalen zijn andere: hoe *vers* het bewijs is (decay, §1.3,
opgevangen door §2.8) en *waar* het vandaan komt (toezicht, §2.7).

### 3.3 Wat niet werkt (en waarom)

- **Makkelijke vragen farmen.** Laag gewicht (× 0,6), voorwaarde 3 van
  §1.5, en de moeilijkheidsratel die op "makkelijk" blijft staan: je haalt
  er de 50 niet mee, laat staan de top.
- **Meerkeuzevragen aanklikken tot het lukt.** Een juiste keuze weegt de
  helft (§1.2), en zonder een juiste vraag die geen meerkeuzevraag is,
  krijg je geen stempel (voorwaarde 4 van §1.5).
- **Thuis laten voorzeggen (ChatGPT, klasgenoot).** Thuiskrediet is
  voorlopig; de eerstvolgende klassessie op dezelfde leerdoelen spreekt
  het tegen, en overtuigingen bewegen altijd mee met nieuw bewijs (§1.4).
  Een duidelijk verschil tussen thuis en de les ziet je leerkracht ook
  (§2.7).
- **De AI ompraten.** De verantwoordingstekst is geen input voor het
  getal: het punt komt uit de formule, en de leerkracht leest de
  verantwoording zelf na.
- **Stilvallen na een goede start.** Wat je aantoonde, blijft aangetoond
  (§2.2) — maar stilvallen brengt ook niets meer op: een volgende mijlpaal
  verwacht meer leerdoelen op een hoger niveau (§2.1, §2.5). Intussen
  blijven de opfrisvragen van §2.8 komen, want de tutor volgt wél de
  levende overtuiging.

---

## 4. Open parameters en de schaduwrun

De **structuur** hierboven ligt vast. De **getalwaarden** hieronder werden
geijkt met een schaduwrun: in periode 1 rekende de formule mee naast de
punten die de leerkracht op de klassieke manier gaf. Die schaduwrun is
voorbij.

Versie 1.1 (2026-11-08) legde daarop de eerste getallen vast: de leerkracht
zette de herspeling van alle oefeningen naast de punten die hij in drie
rapportrondes met de hand aanpaste (#248), en koos daarop het vergeten
per antwoord (§1.4), de regel voor vastgelopen (§1.7), het halve gewicht
van een juiste meerkeuzevraag (§1.2) en de vierde voorwaarde voor
beheerst (§1.5). Formule 1.1 is van kracht sinds 9 november 2026
(v2.13.0+30). Versie 1.1.3 laat daar ook een half juist antwoord met een
juiste vervolgvraag meetellen, op dezelfde manier gekozen op een
herspeling (§1.5, #326). De andere getallen in de tabel blijven
voorlopig: de app rekent ermee zoals ze hier staan, en wie er een wil
veranderen, volgt §5.

| parameter | betekenis | status |
| --- | --- | --- |
| C(k) | curve onder de 50 | voorlopig C(k) = k in de code; de vorm ligt nog niet vast |
| w_u, w_d | gewicht uitbreiding vs. moeilijkheid boven de 50 | voorlopig 0,6 / 0,4 in de code (de waarden van bijlage B); nog niet definitief (som = 1) |
| koppeling boven-50 | lineair met k, of hardere kerndrempel | voorlopig lineair met k in de code |
| s | gewichtsfactor bewijs onder toezicht | voorlopig s = 1,25 in de code; nog niet definitief (bescheiden, s ≥ 1) |
| λ | vergeten per antwoord (§1.4) | 0,7 sinds v1.1, gekozen op de herspeling (#248, #278) |
| meerkeuzefactor | gewicht van een juist antwoord op een meerkeuzevraag (§1.2) | × 0,5 sinds v1.1, gekozen op de herspeling (#248, #279) |
| eigen vragen juist | voorwaarde 4 van beheerst (§1.5) | 2, waarvan 1 geen meerkeuzevraag, sinds v1.1 (#279); sinds v1.1.3 telt een half juist antwoord met een juiste vervolgvraag mee, zonder beperking per leerdoel, gekozen op de herspeling (#326) |
| transfergewicht | grootte van het transfer-krediet (§2.8) | voorlopig het zwak-gewicht 0,5 (gerekend als gemiddeld) × s in de code; nog niet definitief (klein; ≤ 0,5) |
| opfrisdrempel | hoe lang een beheerst leerdoel onaangeroerd moet zijn voor een opfrisvraag (§2.8) | voorlopig 30 dagen (de halve halveringstijd) in de code; nog niet definitief |
| controlevraag | wanneer een nog niet aangetoond leerdoel uit een eerder subdoel een controlevraag krijgt (§2.8) | voorlopig 7 dagen zonder rechtstreekse vraag, μ van 0,70 tot 0,80, recent werk niveaugewogen ≥ 0,75, minstens 5 oefeningen ertussen in de code; boven de grens (sinds v1.0.18) dezelfde klok, of meteen als nooit rechtstreeks bevraagd, zonder voorwaarde op recent werk. Sinds v1.1 (#275) ook open kernleerdoelen van een mijlpaal (ook van eerdere hoofddoelen, zonder de band), vastgelopen leerdoelen (eerst een niveau lager) en dun aangetoonde stempels van vóór v1.1 (één keer); de mijlpaal met een deadline die nog niet voorbij is eerst; na een juist antwoord de volgende vraag in dezelfde sessie, na een fout antwoord terug in de volgende sessie. De rem bleef, de leerkracht koos ze op principe; te herbekijken na de volgende rapportronde |

Alle overige getallen in dit document (§1) zijn de vandaag werkende
waarden uit de app; bijlage A somt ze op met hun vindplaats in de code.

---

## 5. Versiebeheer

- Elke wijziging aan dit document krijgt een nieuw versienummer en een
  regel in de log hieronder.
- Wijzigingen gaan alleen in bij de start van een rapportperiode, worden
  vooraf in de klas toegelicht met de reden, en gelden nooit retroactief:
  punten die al op een rapport staan, worden nooit herrekend.
- Dit document en de formule hebben elk een versienummer. Verandert een
  versie wat de app rekent, het punt of de metingen eronder, dan krijgt
  ook de formule dat nummer: het staat op elk puntvoorstel en elk rapport
  (`formulaVersion`), en bovenaan dit document na "formule". Verandert een
  versie alleen de tekst, of alleen wat de app toont, dan houdt de formule
  haar nummer: versie 1.1.1 van dit document rekent nog altijd met
  formule 1.1.
- Verandert er iets dat een leerling merkt, dan wordt de korte uitleg voor
  leerlingen (`docs/puntenformule-leerlingen.nl.md` en `.en.md`) mee
  aangepast, in beide talen. Die noemt dezelfde versie van dit document en
  dezelfde formule als de kop hierboven; een test in de app bewaakt dat,
  zodat elke nieuwe versie een blik op de korte uitleg vraagt.

| versie | datum | wijziging |
| --- | --- | --- |
| 1.0 | 2026-09-02 | Eerste versie: structuur vastgelegd, parameters TBD tot na de schaduwrun. |
| 1.0.1 | 2026-09-02 | Geen structuurwijziging. §4 en bijlage A: de voorlopige codewaarde van s (1,25) vermeld en de stand van §2.7 in de code beschreven (#100). |
| 1.0.2 | 2026-09-02 | Geen structuurwijziging. Bijlage A: de drietraps-ratel van §2.5 staat nu in de code (`highestPositiveDifficulty` per leerdoel), met de oude-data-regel zoals §2.5 ze beschrijft (#103). |
| 1.0.3 | 2026-09-02 | Geen structuurwijziging. §2.8 transfer-krediet staat nu in de code: alleen bij een volledig juiste oplossing, alleen voor eerder beheerste leerdoelen uit een ander subdoel, gewicht voorlopig 0,5 × s (§4, bijlage A); de ratel van §2.5 beweegt er niet door (#101). |
| 1.0.4 | 2026-09-02 | Geen structuurwijziging. §2.8 opfrisvragen staan nu in de code: hoogstens één per sessie, bij het begin, over het langst onaangeroerde eerder beheerste leerdoel uit een ander subdoel (drempel voorlopig 30 dagen, §4); het antwoord telt als gewone meting van dat leerdoel, inclusief de ratel van §2.5, maar niet voor het kalibratieniveau (#102). |
| 1.0.5 | 2026-09-02 | Geen structuurwijziging. Deel 2 staat nu in de code (#99): mijlpalen met Angoff-splitsing en verwacht niveau (§2.1), het puntvoorstel P uit M en G met de voorlopige gewichten van bijlage B (§4), de verantwoording door de AI rond het vaste getal, en de aanpassing en aftekening door de leerkracht. Nieuw in §2.4: de regel waarmee M_start uit de opgeslagen historiek gelezen wordt (fractie per subdoel op de periodestart, toegekend aan elk leerdoel; d_start = 0). Bijlage A: de nieuwe constanten en hun vindplaats. |
| 1.0.6 | 2026-09-03 | Geen structuurwijziging. §1.2: signalen van de grader op een leerdoel uit een eerder subdoel tellen nu ook echt mee in de code (voorheen liet de tutor ze vallen): met de opgegeven sterkte, gerekend als gemiddeld, zonder de ratel van §2.5 of de voortgangsbalkjes te bewegen. §2.8 verduidelijkt dat een benoemd gat in oude leerstof via zo'n signaal loopt, niet via transfer-krediet (#108). |
| 1.0.7 | 2026-09-03 | Geen structuurwijziging. §2.4: M_start komt nu uit een exacte momentopname per leerdoel bij de periodestart (beheerst? en ratel, teruggerekend naar dat moment), geschreven door de app bij de eerste sessie na de periodestart, en volgt uit dezelfde formule als M_eind, verwacht niveau inbegrepen. De regel van v1.0.5 (fractie per subdoel uit de historiek, d_start = 0) blijft alleen als overgangsregel voor een periode zonder momentopname; het voorstel vermeldt welke van de twee gebruikt is (#110). |
| 1.0.8 | 2026-09-11 | Geen structuurwijziging. §2.8 en bijlage A: een opfrisvraag wacht niet langer altijd 30 dagen — een eerder beheerst leerdoel waarin een later signaal op een eerder subdoel (§1.2) een gat blootlegt, wordt bij de eerstvolgende sessiestart opgefrist (markering `regressedAt`, gewist door de eerstvolgende rechtstreekse meting of door een onrechtstreekse schrijving die de beheersing herstelt) en gaat voor op de gewoon-verouderde leerdoelen. Beschrijft gedrag dat sinds #112 in de code staat; de formule van deel 2 verandert niet (#113). |
| 1.0.9 | 2026-09-22 | Geen structuurwijziging. De app is nu ook het kanaal waarlangs je je rapport leest (#148–#151), dus afspraak 3 vooraan zegt "punten verschijnen pas op een rapportmoment, nooit live tijdens het werk" in plaats van "alleen op het rapport, nooit live in de app": de regel van #99 blijft dezelfde — een vrijgegeven, bevroren rapport *is* het rapportmoment — en §1.7 blijft onaangeroerd. Nieuw §2.9: wat je onder "Mijn rapporten" ziet (punt en verantwoording eerst, de berekening opgevouwen eronder, **berekend op [datum]** omdat de leerkracht zelf kiest wanneer gerekend wordt) en wat er bewust niet op staat (beurten klas/thuis, verouderde of nooit-bevraagde leerdoelen). §2.6: de leerkracht kan de verantwoording ook zelf herschrijven, ook na het aftekenen, zonder het getal te raken (#149). Bijlage A: de Rapporten-pagina en de berekening per klas, `justificationSource`, de container `reports` en de leerlingpagina. Omdat dit een afspraak herformuleert, gaat ze zoals §5 vraagt in bij het begin van een rapportperiode en wordt ze in de klas toegelicht (#152). |
| 1.0.10 | 2026-09-23 | Geen structuurwijziging aan M of P. §2.2 en §2.8: de decay van §1.3 telt niet langer mee in de puntberekening — "beheerst?" leest de overtuiging zoals ze opgeslagen staat. De conductor past decay nog steeds toe bij elke meting, dus wat wegvalt is alleen het verval tussen de laatste meting en het rapportmoment. Decay blijft onveranderd voor de opfrisvragen van §2.8. Reden: de tutor stopt met doorvragen zodra beheersing vaststaat, dus de sterkste leerling eindigt met de dunste bewijsmassa en verloor daardoor als eerste haar beheersing — het omgekeerde van wat §3.2 belooft. §2.4 zelf verandert niet, maar de momentopname leest om dezelfde reden de opgeslagen waarde in plaats van ze naar de periodestart terug te rekenen. |
| 1.0.11 | 2026-09-23 | Geen structuurwijziging. Bijlage A: een ouder opgeslagen leerdoel zonder trapinformatie (§2.5) leest de formule nog steeds als "gemiddeld" wanneer de ratel van §1.5 gezet was, maar de app schrijft die lezing niet meer weg als was ze gemeten — het veld blijft leeg tot een nieuw positief signaal het werkelijk gevraagde niveau vastlegt. Voordien versteende de gok bij de eerstvolgende beurt, en wie het leerdoel vóór v1.0.2 op moeilijk had aangetoond verloor dat blijvend, ten koste van d (#164). De formule van deel 2 en de punten veranderen niet; de getroffen data is eenmalig, buiten de app, uit de beurthistoriek hersteld. |
| 1.0.12 | 2026-09-23 | Geen structuurwijziging aan M of P. §2.2: "beheerst?" leest niet langer de overtuiging zoals ze nu staat, maar de eenmalige stempel die de app zet wanneer de drie voorwaarden van §1.5 voor het eerst samen gelden (`firstMasteredAt`, in de code sinds v1.0.3 als poort voor het transfer-krediet). De overtuiging zelf verandert niet en blijft de tutor sturen (vraagkeuze, vastgelopen-detectie, opfrisvragen); alleen het punt leest de stempel. Gevolg: een latere tegenvallende meting, een signaal op een eerder subdoel (§1.2) of decay kan een aangetoond leerdoel niet meer uit het punt halen — verder werken kan het punt nooit verlagen; §1.5, §2.4, §2.8 en §3.3 zeggen dat nu ook. Reden: de overtuiging is een voortschrijdend gemiddelde en hoort dat te zijn, maar omdat de tutor beheerste leerdoelen niet meer rechtstreeks bevraagt, bleef élk later negatief signaal onweersproken staan; de klasdata toonde leerlingen die vroeg fouten maakten en later niet meer, en toch onder de grens eindigden. Bijlage A: een leerdoel zonder stempel telt niet als beheerst; oudere opgeslagen leerdoelen krijgen hun stempel eenmalig, buiten de app, uit de beurthistoriek (#168). |
| 1.0.13 | 2026-09-23 | Geen structuurwijziging aan M of P; het punt verandert niet (het leest sinds v1.0.12 de stempel en de ratel, en geen van beide werd door deze signalen ooit geraakt). §1.2: een **negatief** signaal op een leerdoel uit een eerder subdoel is geen bewijs meer maar een aanleiding — het schrijft niets naar de overtuiging (geen β, geen decay-klok, geen nieuw document) en zet alleen de markering van §2.8 op een ooit beheerst leerdoel, zodat de eerstvolgende sessie er een opfrisvraag over stelt; die rechtstreekse meting telt met volle sterkte. Een positief signaal blijft wat het was. §2.8: de markering wordt alleen nog gewist door een rechtstreekse meting, niet meer door transfer-krediet of een positief signaal van opzij. Reden: zo'n negatief is het minst betrouwbare oordeel dat het systeem kent (afgeleid uit een antwoord over iets anders, zonder dat de vraag daarvoor ontworpen was) en treft per definitie leerdoelen die de tutor niet meer rechtstreeks bevraagt, dus het werd nooit meer getoetst; in de klasdata haalde het een zesmaal op rij aangetoond leerdoel een week later blijvend van 0,82 naar 0,65, en het stuurde zo de vraagkeuze, de vastgelopen-detectie en de voortgangsbalkjes op een nooit gecontroleerd oordeel (#167). Bijlage A zegt hoe de tutor het nu verwerkt; bestaande overtuigingen van leerlingen op de nieuwe build worden eenmalig, buiten de app, uit de beurthistoriek herspeeld zonder deze signalen. |
| 1.0.14 | 2026-09-23 | Geen structuurwijziging aan M of P, maar de metingen eronder veranderen: de moeilijkheidsfactor van §1.2 is niet langer symmetrisch. Een positief signaal weegt zoals voorheen (makkelijk × 0,6, gemiddeld × 1,0, moeilijk × 1,4); een negatief signaal krijgt het spiegelbeeld (makkelijk × 1,4, gemiddeld × 1,0, moeilijk × 0,6). Daardoor is μ niveaubewust: dezelfde grens van 0,80 is ongeveer 90% juist op makkelijk, 80% op gemiddeld en ongeveer 63% op moeilijk; een promotie op de kalibratieladder (§1.6) verandert μ nauwelijks meer en kan je dus niet meer uit je beheersing duwen, en "vastgelopen" (§1.7) leest het niveau vanzelf mee. De "belangrijk gevolg"-alinea van §1.2 keert daarmee om; §2.5 zegt dat moeilijkheid voorlopig twee keer telt (via μ en via de ratel), te herbekijken bij de herziening van deel 2. Reden: de kalibratie parkeert een leerling bewust waar hij 40–75% scoort, terwijl beheersing μ ≥ 0,80 vraagt en "vastgelopen" μ < 0,75 is — met een symmetrische factor was μ gewoon het scorepercentage, zodat een goed gekalibreerde leerling die lang genoeg bevraagd werd per ontwerp onder de grens eindigde (in de klasdata: 154 vragen op moeilijk, 65% juist, en toch "vastgelopen" en niet beheerst). De bestaande overtuigingen worden eenmalig, buiten de app, uit de beurthistoriek herspeeld met de nieuwe factor (alleen α, β en de stempel van §2.2), ná de verplichte client-update en vóór deze versie in gebruik gaat (#169). |
| 1.0.15 | 2026-09-23 | Geen structuurwijziging aan M of P. §1.7: het voortgangsbalkje van een subdoel blijft ook na het doorschuiven de echte fractie beheerste leerdoelen tonen. Voorheen zette de app de opgeslagen fractie hard op 1,0 zodra een subdoel doorschoof, ook wanneer dat met een vastgelopen leerdoel gebeurde: het balkje stond dan op 100% terwijl het punt, dat per leerdoel meet, het gat wél zag. "Afgerond" is nu een eigen stempel op het voortgangsdocument (`advancedAt`), waarop de tutor de keuze van het volgende subdoel en de app het vinkje baseren; de fractie zelf beweegt er niet door. Gevolg voor §2.4: de overgangsregel van v1.0.5 leest diezelfde fractie uit de voortgangshistoriek en kende zo aan élk leerdoel van een doorgeschoven subdoel 1,0 toe, het vastgelopen inbegrepen, waardoor M_start te hoog uitkwam en de groei G op 0 viel; vanaf nu staat in de historiek de echte fractie. Eerder opgeslagen historiek wordt niet herschreven (#161). |
| 1.0.16 | 2026-09-23 | **Structuurwijziging aan P.** §2.6: het puntvoorstel is de beheersingsscore, P = M; de groeiscore G (§2.4) vervalt, en daarmee M_start, de momentopname bij de periodestart (v1.0.7) en de overgangsregel uit de voortgangshistoriek (v1.0.5). §4: de open parameter w_M / w_G vervalt; bijlage A en B volgen. §2.9: "Mijn rapporten" toont M, k, u en d, geen beginscore of groei meer. §3.1 en §3.3 steunen niet langer op G: een trage start laat in M geen spoor na omdat de stempel van §2.2 niet vraagt wanneer je iets aantoonde. Reden: de app rekende 60/40 met G, terwijl de evaluatie buiten de app (regelset `1.0.10-eval1`, kader 4) al P = M schreef in dezelfde puntvoorstellen — wie in de app op "Opnieuw berekenen" drukte, kreeg een ander getal dan wat er stond; en G hing af van een momentopname die het ene keer exact en het andere keer een schatting was. De container `period_start_snapshots` wordt niet meer geschreven of gelezen; oude voorstellen en rapporten met `mStart` en `g` blijven leesbaar en worden niet herschreven (#191). |
| 1.0.17 | 2026-09-24 | Geen structuurwijziging aan M of P. §2.8: nieuw mechanisme, de **controlevraag**. Een leerdoel uit een eerder subdoel dat je nog niet aantoonde, dat net onder de grens staat (μ vanaf 0,70 en onder 0,80) en dat al een week niet meer rechtstreeks bevraagd is, krijgt af en toe één vraag midden in het oefenen, zolang je recente werk op je niveau goed gaat (niveaugewogen ≥ 0,75 over je laatste tien antwoorden), met minstens vijf gewone oefeningen tussen twee vragen over een ander subdoel. Het antwoord telt als gewone meting van dat leerdoel, dus een juist antwoord kan de stempel van §2.2 alsnog opleveren; het telt niet voor je kalibratieniveau en raakt de voortgangsbalkjes niet. Reden: in de eerste rapportronde paste de leerkracht tien van de vijftien rapporten aan voor precies zulke leerdoelen (μ 0,74–0,80, op moeilijk bevraagd, daarna 12 tot 19 dagen niet meer terwijl de leerling later werk goed deed); de tutor vroeg er nooit meer naar, en decay trekt een overtuiging nooit over de grens, dus de leerling kon de stempel niet meer zelf verdienen (#187). §4 en bijlage A: de voorlopige waarden en de klok `lastProbedAt`. |
| 1.0.18 | 2026-09-24 | Geen structuurwijziging aan M of P. §2.8: de controlevraag krijgt een tweede geval, **boven de grens**. Een leerdoel uit een eerder subdoel met μ vanaf 0,80 en genoeg bewijs, waarop je nooit rechtstreeks een juist antwoord gaf op je niveau (of waarvan oude data het niveau niet bijhield, §2.5), krijgt één controlevraag: minstens 7 dagen na de laatste rechtstreekse vraag, of meteen als het nooit rechtstreeks bevraagd werd, zonder voorwaarde op je recente werk. Een juist antwoord vervult voorwaarde 3 van §1.5 en geeft zo de stempel van §2.2 en het niveau in de ratel; een fout antwoord verlaagt de overtuiging. Reden: in de eerste rapportronde stond een leerdoel op μ 0,93 met bewijs op het plafond en toch niet aangetoond — de twee rechtstreekse vragen erover waren fout beantwoord, en de overtuiging kwam van 27 positieve signalen van opzij uit scripts in het volgende subdoel. Zulke signalen bewegen de ratel niet, en de tutor vroeg er niet meer naar, dus de leerling kon het niet meer zelf aantonen; de leerkracht moest het met de hand meetellen (#188). §4 en bijlage A: de voorlopige waarden. |
| 1.0.19 | 2026-10-04 | Geen structuurwijziging aan M of P, maar de metingen eronder veranderen: de toezichtfactor s van §2.7 (× 1,25) weegt nu echt mee. "Onder toezicht" kwam tot nu van de Anchor-klassenomgeving, die nooit gekoppeld werd, dus telde elk antwoord als thuis en veranderde s niets. Vanaf nu is een antwoord onder toezicht als het binnen de lestijd van je klas valt, 10 minuten voor en na de les inbegrepen; de lesuren staan per klas in de app. Waar je zit, speelt geen rol: wie ziek thuis op het lesuur oefent, telt ook. In de eerste maand viel 94 à 97% van de oefeningen binnen de lesuren, dus een antwoord in de les telt voortaan 25% zwaarder dan voorheen, in beide richtingen: een leerdoel raakt sneller beheerst en zakt ook sneller terug. Thuiswerk blijft × 1,0 en wordt nooit afgewaardeerd: de leerkracht verkoos dat boven de les op × 1,0 en thuis op × 0,8 te zetten. Bijlage A: de nieuwe bron. De telling onder toezicht/thuis op het voorstel en de evaluatie buiten de app lezen de beurten van vóór deze versie met hetzelfde lesrooster; de opgeslagen beurten zelf worden niet herschreven (#219). |
| 1.0.20 | 2026-10-04 | Geen wijziging aan M, P of de metingen eronder. §2.7: de bevestiging of tegenspraak van thuiswerk door het latere werk in de les wordt nu ook zichtbaar voor de leerkracht. Antwoord je op één leerdoel thuis vooral juist en in de les daarna vooral fout, dan krijgt je leerkracht een melding — pas met minstens drie antwoorden aan elke kant over de laatste zes weken, en alleen met lessen ná het thuiswerk. De melding verandert niets aan je overtuigingen, aan het gewicht van je antwoorden of aan je punt, en je ziet ze zelf niet. §3.3 en bijlage A volgen. Zuinig omdat er erg weinig thuiswerk is: in september zou ze niet één keer gegeven zijn (#107). |
| 1.0.21 | 2026-10-05 | Geen wijziging aan M, P of de metingen eronder. §1.7: het balkje onder je huidige subdoel bestaat tijdens het oefenen uit één stuk per niet-optioneel leerdoel, leeg, half of vol. Half betekent dat één goed antwoord op jouw niveau het leerdoel beheerst maakt; vol dat je het beheerst, ooit beheerste of erop vastliep. Een half stuk wordt alleen weer leeg na een antwoord dat niet juist is op een vraag over dat leerdoel zelf, een vol stuk blijft vol, en bij een nieuwe sessie volgen de stukken weer je overtuigingen. Reden: één goed antwoord op moeilijk brengt een leerdoel op μ 0,79, net onder de grens van 0,80, en de tutor vraagt eerst elk leerdoel één keer; het oude balkje bleef daardoor bij de start van een subdoel lang op 0 staan en sprong dan plots vooruit, wat leerlingen ontmoedigde. Het leerpad, het overzicht van de leerkracht en het rapport tonen nog altijd het aandeel beheerste leerdoelen (#230). |
| 1.0.22 | 2026-10-07 | Geen wijziging aan M, P of de metingen eronder. §1.7: het leerpad telt voortaan de stempel die het punt leest (§2.2). Onder elk subdoel staat hoeveel van zijn niet-optionele leerdoelen je aangetoond hebt ("3 van 4 aangetoond"), de balkjes van subdoel en hoofddoel tellen hetzelfde, en een afgerond hoofddoel toont dezelfde rij subdoelen als het hoofddoel waaraan je werkt. Tik je op een subdoel, dan zie je zijn leerdoelen als hun "Je kan …"-zin, elk met aangetoond of nog niet aangetoond; er staat geen oefenadvies bij en geen knop om het opnieuw te proberen, want de tutor kiest zelf de oefeningen. Het balkje in stukken tijdens het oefenen (v1.0.21) blijft zoals het is. Reden: leerlingen zagen "voltooid" naast een balkje dat niet vol stond, zonder te kunnen zien wat er ontbrak, en vroegen zich af hoe ze hun punt nog konden verbeteren. Dat was geen uitzondering: van de 7 leerlingen die *Testen en debuggen* afrondden, lieten er 6 minstens één leerdoel open. Het oude balkje toonde bovendien de fractie van het moment waarop je het subdoel verliet, en bij een subdoel dat vóór v1.0.15 afgerond werd stond het op 100%, ook met leerdoelen open (#243). |
| 1.0.23 | 2026-10-21 | Geen structuurwijziging aan M of P, maar de metingen eronder veranderen. §1.5: een leerdoel is pas beheerst na minstens twee juiste antwoorden. Sinds v1.0.19 telt een antwoord in de les 25% zwaarder, en daardoor was één juist antwoord op een moeilijke vraag in de les al genoeg: μ 0,82 met bewijs 5,5, terwijl hetzelfde antwoord thuis net onder de grens bleef (0,79). Zo was het niet bedoeld. Het bewijsminimum gaat van 4 naar 5,75: hoger dan wat één antwoord kan geven (5,5), lager dan twee juiste antwoorden op gemiddeld (6). Een juiste vervolgvraag telt als tweede antwoord. §1.2: een signaal op een ander leerdoel van het subdoel waaraan je werkt, telt nog mee met het gewicht van de vraag, maar toont dat leerdoel niet aan; daarvoor is een vraag over dat leerdoel zelf nodig. §1.7: vastgelopen vraagt bewijs 10 in plaats van 8, om dezelfde reden: ook een fout in de les weegt 25% zwaarder, en op moeilijk stond je zo al na vier fouten vast, nog voor de tutor de vraag een niveau lager kon stellen. Een stempel van vóór deze versie blijft staan (§2.2). De evaluatie buiten de app herspeelt elke oefening met de regels van de app die ze schreef (#276). |
| 1.1 | 2026-11-08 | Geen structuurwijziging aan M of P, maar de metingen eronder veranderen. §1.4: **vergeten per antwoord**. Bij elk antwoord krimpt het bewijs dat een leerdoel al heeft eerst met 0,7, en dan komt het nieuwe bewijs erbij, voor juiste en foute antwoorden. Je eerste antwoorden wegen zo minder naarmate er meer volgen: wie eerst fouten maakt en het dan doorheeft, staat ook zo in de overtuiging. Het plafond van 20 blijft als vangnet, maar wordt bijna niet meer bereikt. §1.5: thuis op gemiddeld vraagt een nieuw leerdoel daardoor drie juiste antwoorden in plaats van twee; op moeilijk of in de les blijven het er twee. §1.7: **vastgelopen** betekent minstens 6 eigen vragen en μ onder 0,6, in plaats van een bewijsmassa van 10 (of 18 bij het plafond). Reden: in drie rapportrondes paste de leerkracht 41 punten aan, allemaal naar boven, door leerdoelen mee te tellen die niet meer te halen waren. 47 van de 73 kernleerdoelen zonder stempel met μ tussen 0,70 en 0,80 stonden op het plafond, waar μ nog maar weinig bewoog. En de oude regel voor vastgelopen schoof leerlingen door terwijl hun laatste antwoorden juist waren (#245). Op de herspeling van alle oefeningen vond 0,7 er 55 van de 68 leerdoelen die de leerkracht met de hand meetelde, zonder de punten op te drijven die hij liet staan. §1.2: een **juist antwoord op een meerkeuzevraag weegt de helft**, of de sleutel van de vragenbank het beoordeelde of het taalmodel, en ook voor een signaal van opzij in die oefening; een fout antwoord weegt zoals voorheen. §1.5: een **vierde voorwaarde** voor beheerst: minstens twee vragen over het leerdoel zelf juist, waarvan minstens één geen meerkeuzevraag. Een signaal van opzij telt daar niet voor, en ontbreekt alleen nog de vraag die geen meerkeuzevraag is, dan stelt de tutor er zo een (§2.8 ook voor de controlevraag). Reden: van 201 stempels sinds 21 oktober vielen er 71 na één vraag over het leerdoel zelf, en 83 steunden daarvoor alleen op meerkeuzevragen; een aangeklikte optie woog even zwaar als een programma dat de leerling zelf schreef. Op de herspeling kost het minstens 17% meer oefeningen dan v1.0.23 als elke extra vraag juist is, eerder 23%; de leerlingen bij wie de leerkracht niets aanpaste, blijven gemiddeld op +0,5. Een leerdoel van vóór deze versie telt zijn juiste vragen vanaf nul, tenzij ze bij de invoering uit de oefeningen aangevuld worden. Een stempel van vóór deze versie blijft staan (§2.2). De evaluatie buiten de app herspeelt elke oefening met de regels van de app die ze schreef (#278, #279). §2.8: **er komt meer terug**. Vastgelopen leerdoelen krijgen een controlevraag, eerst een niveau lager; open kernleerdoelen van een mijlpaal ook, ook uit eerdere hoofddoelen en wat μ ook is; en een stempel van vóór deze versie op minder dan twee juiste vragen over het leerdoel zelf krijgt na een week één controlevraag, en de stempel blijft staan. Eerst de mijlpaal waarvan de deadline nog niet voorbij is. Na een juist antwoord op zo'n leerdoel volgt de volgende vraag erover in dezelfde sessie; na een antwoord dat niet juist is, ook op een opfrisvraag, komt het in de volgende sessie terug in plaats van na 7 of 30 dagen. De rem blijft: hoogstens één opfrisvraag bij de start van een sessie, en een controlevraag hoogstens om de 5 gewone oefeningen, alleen als je recente werk goed gaat. De deadline (§5) verandert niet. Reden: in de week van 13 tot 21 oktober stonden er bij 22 van de 60 afgeronde subdoelen 35 leerdoelen op vastgelopen, en zodra een leerling naar een volgend hoofddoel ging, kwam er niets van het vorige meer terug; op 23 september stonden er voor de mijlpaal van doel 1 nog 70 kernleerdoelen zonder stempel (#275, #247). |
| 1.1.1 | 2026-11-09 | Geen wijziging aan de formule of aan de metingen eronder: de app rekent nog altijd met formule 1.1, en voorstellen en rapporten dragen dat nummer. De kop zegt dat formule 1.1 van kracht is sinds 9 november 2026 (v2.13.0+30), en §4 dat de schaduwrun voorbij is; welke getallen nog voorlopig zijn, blijft in de tabel van §4 staan (§2.3 volgt). Dit document is de specificatie, voor de leerkracht, de app en wie het precies wil weten. Voor leerlingen is er een korte uitleg in gewone taal, in het Nederlands en het Engels (`docs/puntenformule-leerlingen.nl.md` en `.en.md`, met de formule van §2.3 en één rekenvoorbeeld); het tabblad Puntenformule toont die in de taal van de app, met onderaan de weg naar dit document. §5: dit document en de formule hebben elk een versienummer, en wat een leerling merkt, past ook de korte uitleg aan. Bijlage A noemt het nummer op een voorstel daarom het nummer van de formule. De log staat op volgorde (#301). |
| 1.1.2 | 2026-11-19 | Geen wijziging aan M of P, en geen stempel verandert: de formule houdt haar nummer 1.1. §1.4: **een antwoord dat niet fout is, maakt een beheerst leerdoel nooit onbeheerst.** Krijgt een leerdoel dat op dat moment beheerst is een signaal dat niet negatief is (de vraag zelf, een vervolgvraag, een signaal van opzij, transfer-krediet) en zou het door het vergeten van §1.4 onder μ 0,80 of onder bewijs 5,75 komen, dan komt het nieuwe bewijs erbij zonder te vergeten. Een fout antwoord vergeet zoals altijd, en op de weg naar beheerst verandert er niets. Reden: een juiste vervolgvraag telt 0,5, minder dan het vergeten wegneemt bij een leerdoel dat net beheerst is. Het leerdoel was dan na een juist antwoord niet meer beheerst, de voortgang zakte en de tutor vroeg het opnieuw. In de eerste week van formule 1.1 gebeurde dat 33 keer in de klas, het vaakst na transfer-krediet (20 keer) en na een vervolgvraag (6 keer). De leerkracht koos deze regel op 2026-11-18 op een herspeling van de klasdata: ze haalt alle 33 gevallen weg en verandert geen enkele stempel en dus geen punt, want ze werkt alleen op een leerdoel dat al beheerst is, en dat heeft zijn stempel al (§2.2). Wat wel verandert is de overtuiging van zo'n leerdoel (α, β en μ), en daardoor welke vraag de tutor stelt. De app past de regel toe vanaf de eerste build na v2.14.0; §2.8 en bijlage A volgen. De korte uitleg voor leerlingen noemt het nieuwe versienummer; aan haar tekst verandert niets (#311). |
| 1.1.3 | 2026-11-20 | Geen structuurwijziging aan M of P, maar de metingen eronder veranderen: formule 1.1.3. §1.5, voorwaarde 4: **een half juist antwoord met een juiste vervolgvraag erop telt als een juist beantwoorde vraag over het leerdoel zelf**, en als geen meerkeuzevraag als de vraag er geen was. Eén keer per vraag, ook als er twee vervolgvragen na elkaar komen; zonder beperking per leerdoel. Het gewicht van de vervolgvraag (0,5, §1.2), het vergeten van §1.4 en de bewaking van v1.1.2, een vervolgvraag na een juist of fout antwoord en de lat van twee juiste vragen waarvan één geen meerkeuzevraag veranderen niet. Reden: een vervolgvraag na "deels juist" is er net om je antwoord te laten afmaken, maar ze kon een leerdoel nooit opleveren, terwijl een foute vervolgvraag een leerdoel wel onder de grens kon duwen. In de klasdata van 10 tot 20 november kreeg 71% van de half juiste antwoorden een vervolgvraag, en daarvan was 79% juist. Op de herspeling van die oefeningen tellen 68 vervolgvragen mee; 17 stempels vallen vroeger, geen enkele later of niet meer. De leerkracht koos op 2026-11-20 de regel zonder beperking per leerdoel: met hoogstens één per leerdoel veranderde er niets, want de lat blijft twee en μ ≥ 0,80 blijft de rem. De regel geldt vanaf de build die hem brengt (de eerste na v2.15.0); bestaande tellingen worden niet herrekend, een stempel van vóór deze versie blijft staan (§2.2). De evaluatie buiten de app herspeelt elke oefening met de regels van de app die ze schreef. De korte uitleg voor leerlingen zegt het bij de voorwaarden voor aangetoond (#326). |
| 1.1.4 | 2026-11-20 | Geen wijziging aan M, P of de metingen eronder: de formule houdt haar nummer 1.1.3. §1.7: het balkje tijdens het oefenen toont per leerdoel **hoeveel juiste antwoorden je nog nodig hebt** om het te beheersen, als getal in het stuk, geteld op het niveau waarop de tutor het leerdoel vraagt; de vulling volgt dat getal (een nieuw leerdoel leeg, 0 vol). Een vastgelopen leerdoel is niet langer vol, een vol stuk blijft niet langer vol en een half stuk wordt niet langer vastgehouden: het getal volgt je overtuiging, en stijgt na een fout of half juist antwoord op het leerdoel, na een fout erop in een vraag over iets anders of bij makkelijkere vragen — nooit na een antwoord dat niet fout is. De stempel van §1.5 krijgt een eigen vinkje dat blijft als de vulling zakt, het leerdoel van je huidige oefening een kader, en elk stuk een uitleg met de "Je kan …"-zin, het getal in woorden en waarom het steeg. Doorschuiven met een vastgelopen leerdoel gebeurt nog altijd zonder melding. Reden: in de les van 20 november zag een leerling een bijna vol balkje dat niet meer bewoog terwijl hij juist antwoordde — een vastgelopen leerdoel stond vol, de tutor bleef het vragen (12 van de 26 oefeningen), en vol bleef vol. Juiste informatie frustreert minder dan een balkje dat niet klopt met de vragen; op het Leerpad zie je de stempels al (#325). |
| 1.1.5 | 2026-12-03 | Geen wijziging aan M, P of de metingen eronder: de formule houdt haar nummer 1.1.3. §1.7: stijgt het getal in een stuk door een **vervolgvraag** die niet juist was, dan zegt de uitleg bij dat stuk dat, in plaats van dezelfde tekst als voor een vraag over het leerdoel zelf. Was het antwoord op de oefening zelf juist, of telde het als juist doordat een vervolgvraag het afmaakte (§1.5), dan zegt de uitleg ook dat dat juiste antwoord blijft meetellen. Het getal zelf verandert niet: het volgt je overtuiging zoals sinds v1.1.4, en een vervolgvraag die niet juist is, kan het nog altijd terugzetten tot waar het vóór het juiste antwoord stond. Reden: in de les van 6EWI op 2 december maakte een leerling twee keer een kleine fout in de vervolgvraag na een juist antwoord; het getal ging terug naar waar het stond, met "Gestegen na een antwoord dat niet juist was", en hij las dat als: mijn juiste antwoord telt niet meer. Het telde wel: het bleef een juist beantwoorde vraag over het leerdoel zelf, alleen de overtuiging zakte. De leerkracht liet de regel op 3 december staan; alleen de uitleg verandert. De korte uitleg voor leerlingen noemt het nieuwe versienummer; aan haar tekst verandert niets (#361). |
| 1.1.6 | 2026-12-08 | Geen wijziging aan M, P of de metingen eronder: de formule houdt haar nummer 1.1.3. Alleen de bron van "onder toezicht" (§2.7) krijgt er een geval bij: **een klas zonder lesuren** kan van de leerkracht een vinkje krijgen, waarna al haar oefeningen tellen als werk in de les, op elk moment. Elk antwoord van die leerlingen weegt dan × s (× 1,25), in beide richtingen, zoals een antwoord in de les; een nieuw leerdoel vraagt zo op gemiddeld twee juiste antwoorden in plaats van drie (§1.5). De lesuren die voor die klas nog in de app staan, tellen dan niet meer. De telling op het voorstel en de evaluatie buiten de app lezen ook de oefeningen van vóór het vinkje zo; opgeslagen overtuigingen worden niet vanzelf herschreven. De bevestiging door later werk in de les en de melding bij een verschil tussen thuis en de les (§2.7) vallen voor zo'n klas weg: er is geen thuiswerk. Het voorstel, de rapporten en de verantwoording noemen geen telling in de les en thuis, maar zeggen "klas zonder lesuren: alles telt als les". Reden: de leerlingen die hun diploma via de middenjury halen (het traject van #355 en #356), hebben geen lesuren en werken altijd thuis. Met alleen thuiswerk wogen hun antwoorden × 1,0, vroeg een nieuw leerdoel gemiddeld drie juiste antwoorden, en konden ze nooit doen wat een leerling met lessen doet: in de les werken. De leerkracht wil dat hun werk thuis telt als werk in de les. Een vinkje per klas, niet per traject: de lesuren staan per klas, en een traject zegt alleen wat er geleerd wordt. De korte uitleg voor leerlingen zegt het bij werk in de les (#365). |

---

## Bijlage A — de werkende constanten uit de app

Voor wie het narekent of implementeert: de waarden van §1 zoals ze vandaag
in de code staan. Eén bronmodule bevat ze allemaal:
`lib/services/tutor/policy_constants.dart`; de bijhorende wiskunde staat in
`lib/services/tutor/belief_math.dart`, de opslag per leerdoel in
`lib/services/student_state/lo_belief.dart` en het ontwerp in
`docs/CONDUCTOR_POLICY.md` (§3–§5) en `docs/STUDENT_MODEL.md`.

| constante | waarde | betekenis (§) |
| --- | --- | --- |
| prior | (1, 1) | startovertuiging per leerdoel (§1.1) |
| gewicht sterk / matig / zwak | 2,0 / 1,0 / 0,5 | basisgewicht per signaal (§1.2) |
| moeilijkheidsfactor, positief signaal | 0,6 / 1,0 / 1,4 | makkelijk / gemiddeld / moeilijk (§1.2) |
| moeilijkheidsfactor, negatief signaal | 1,4 / 1,0 / 0,6 | makkelijk / gemiddeld / moeilijk — het spiegelbeeld, sinds v1.0.14 (§1.2) |
| vervolgvraag-cap | 0,5, als "gemiddeld" | maximumgewicht vervolgvragen (§1.2) |
| meerkeuzefactor | × 0,5 op een positief signaal (sinds v1.1) | een juist antwoord op een meerkeuzevraag, sleutel of taalmodel, ook van opzij; niet op een fout antwoord of een vervolgvraag (§1.2) |
| toezichtfactor s | × 1,25 (voorlopig, §4) | bewijs binnen de lestijd van de klas, 10 minuten marge, en elk bewijs in een klas zonder lesuren die alles als les laat tellen (sinds v1.1.6); thuis × 1,0 (§2.7) |
| verschil thuis/les | 42 dagen; ≥ 3 antwoorden thuis en ≥ 3 in de les daarna; thuis meer dan de helft juist, in de les minder; aandeel juist ≥ 0,4 uit elkaar — met ≥ 6 per kant en ≥ 0,6 uit elkaar ook een badge | melding voor de leerkracht, niets aan het getal (§2.7, sinds v1.0.20) |
| transfer-krediet | 0,5 (zwak, als gemiddeld) × s, op α na het vergeten van §1.4 (voorlopig, §4) | eerder beheerst leerdoel uit een ander subdoel, correct gebruikt in een juiste oplossing (§2.8) |
| opfrisdrempel | 30 dagen zonder schrijving (voorlopig, §4) | wanneer een eerder beheerst leerdoel uit een ander subdoel een opfrisvraag krijgt — een leerdoel dat voor controle gemarkeerd is (`regressedAt`, zie onder) komt eerder aan de beurt; hoogstens één per sessie (§2.8) |
| controlevraag: klok | 7 dagen zonder rechtstreekse vraag (`lastProbedAt`; voorlopig, §4) | wanneer een nog niet aangetoond leerdoel uit een eerder subdoel een controlevraag kan krijgen (§2.8) |
| controlevraag: band | 0,70 ≤ μ < 0,80 (voorlopig, §4) | "net onder de grens", met decay zoals de tutor ze leest (§2.8) |
| controlevraag: recent werk | ≥ 0,75, niveaugewogen over een vol kalibratievenster (voorlopig, §4) | juist × positieve factor, half/fout × negatieve factor van §1.2 (§2.8) |
| controlevraag: tussenruimte | ≥ 5 gewone oefeningen (voorlopig, §4) | tussen twee vragen over een ander subdoel, controle- of opfrisvraag (§2.8) |
| controlevraag: open kernleerdoel | kern van een mijlpaal, zonder stempel, onder de grens, niet vastgelopen, elke μ; klok en recent werk als hierboven, of meteen als nooit rechtstreeks bevraagd (sinds v1.1) | ook uit eerdere hoofddoelen; de band hierboven geldt alleen nog voor een leerdoel dat geen mijlpaal als kern telt (§2.8) |
| controlevraag: vastgelopen | vastgelopen (hieronder), zonder stempel; klok en recent werk als hierboven; eerste vraag een niveau lager (sinds v1.1) | §2.8; het beurtrecord zegt `notchDropRules: [stuckReturn]` |
| controlevraag: dunne stempel | stempel met minder dan 2 eigen vragen juist, tellingen aanwezig; 7 dagen na de laatste rechtstreekse vraag; één keer (`thinCheckedAt`) (sinds v1.1) | de stempel blijft staan (§2.8) |
| controlevraag: volgorde | mijlpaal waarvan de deadline nog niet voorbij is eerst (de dag zelf telt mee); dan wat in een vorige sessie fout ging; dan de regel, de oudste rechtstreekse vraag, de hoogste μ (sinds v1.1) | §2.8 |
| na een controle- of opfrisvraag | juist en nog niet beheerst: de volgende vraag in dezelfde sessie, zonder tussenruimte; niet juist: terug in de volgende sessie (`returnWrongAt`) (sinds v1.1) | niet na de ene vraag over een dunne stempel (§2.8) |
| controlevraag boven de grens | μ ≥ 0,8 en α + β ≥ 5,75 met decay, zonder positief op gekalibreerd niveau of zonder trapinformatie; klok als hierboven, of meteen als nooit rechtstreeks bevraagd; geen voorwaarde op recent werk (voorlopig, §4) | "gekend" volgens de overtuiging, maar niet rechtstreeks bevestigd (§2.8, sinds v1.0.18); na de controlevragen net onder de grens aan de beurt |
| halveringstijd decay | 60 dagen | vergeten, lazy bij lezing (§1.3) |
| vergeten per antwoord (λ) | 0,7 (sinds v1.1) | vóór elk signaal met gewicht krimpt het bewijs boven de start (§1.4) |
| bewaking van beheerst | sinds versie 1.1.2 | een signaal dat niet negatief is, vergeet niet waar een beheerst leerdoel daardoor onder de grens zou komen (§1.4) |
| bewijsplafond | α + β ≤ 20 | krimp-dan-toevoegen, sinds v1.1 een vangnet (§1.4) |
| beheersing: μ-drempel | 0,8 | voorwaarde 1 (§1.5) |
| beheersing: bewijsminimum | α + β ≥ 5,75 (tot v1.0.22: 4) | voorwaarde 2 (§1.5) |
| beheersing: eigen vragen juist | ≥ 2, waarvan ≥ 1 geen meerkeuzevraag (sinds v1.1); een half juiste eigen vraag met een juiste vervolgvraag erop telt als juist, één keer per vraag (sinds v1.1.3) | voorwaarde 4 (§1.5); per leerdoel op `lo_beliefs` (`ownQuestionsRight`, `ownQuestionsRightNonMcq`); de regel staat in `belief_math.countsAsRightOwnQuestion` |
| kalibratievenster | 10 antwoorden | §1.6 |
| promotie | ≥ 4 op niveau, ≥ 75% juist | §1.6 |
| demotie | ≥ 3 op niveau, ≥ 60% fout/half | §1.6 |
| per-LO trapverlaging | 2 sterk-fout op niveau, zonder tussentijds positief | §1.6 |
| vastgelopen | ≥ 6 eigen vragen én μ < 0,6 (sinds v1.1; tot v1.0.23: α + β ≥ 10 én μ < 0,6, of α + β ≥ 18 én μ < 0,75) | telt voor doorstroming, niet als beheerst (§1.7); de eigen vragen staan per leerdoel op `lo_beliefs` (`ownQuestions`) |
| C(k) | k | curve onder de 50 (§2.3; voorlopig, §4) |
| w_u / w_d | 0,6 / 0,4 | uitbreiding vs. moeilijkheid boven de 50 (§2.3; voorlopig, §4) |
| verouderd-drempel | 30 dagen (= opfrisdrempel) | wanneer een mijlpaal-leerdoel in het voorstel als "verouderd" gemeld wordt (§3.2) |

De constanten van deel 2 staan sinds v1.0.5 in
`lib/services/grading/grade_formula.dart` (`GradingConstants`), de
berekening zelf ook daar (sinds v1.0.16 P = M, `proposalScore`); het
lezen van de leerlingdata en de opslag in
`lib/services/grading/grade_proposal_service.dart`; de tekst van de verantwoording in `lib/services/grading/grade_justification.dart`.
Elk opgeslagen voorstel draagt het nummer van de formule waarmee het
berekend werd (`formulaVersion`, `GradingConstants.formulaVersion`: de
formule in de kop, §5); een afgetekend voorstel wordt nooit herrekend
(§5).

De drietraps-moeilijkheidsratel van §2.5 staat sinds v1.0.2 in de code:
per leerdoel bewaart de app `highestPositiveDifficulty` (makkelijk /
gemiddeld / moeilijk), gezet op de moeilijkheid die *werkelijk gevraagd*
werd bij elk positief signaal, alleen omhoog, nooit aangepast door een
kalibratiewijziging en niet door vervolgvragen (§1.2). Oudere opgeslagen
leerdoelen zonder dit veld leest de *formule* als "gemiddeld" wanneer de
ratel van §1.5 gezet was, anders als "nog niets aangetoond" — die lezing
gebeurt alleen bij het berekenen en wordt sinds v1.0.11 niet meer
weggeschreven: het veld blijft leeg tot een nieuw positief signaal het
werkelijk gevraagde niveau vastlegt (#164). Voordien schreef de app de
lezing "gemiddeld" bij de eerstvolgende beurt weg alsof ze gemeten was,
waardoor een leerdoel dat vóór v1.0.2 op moeilijk was aangetoond blijvend
op gemiddeld bleef staan; die data is eenmalig, buiten de app, uit de
beurthistoriek hersteld. De app zelf vult niets met terugwerkende kracht
in. De formule van deel 2 leest dit veld; de tutor zelf gebruikt het niet.
Van §2.8 staat sinds v1.0.3 het
**transfer-krediet** in de code: de grader noemt bij een juiste oplossing
de leerdoelen uit andere subdoelen die de code correct gebruikt
(`transferLOs`), en de tutor kent alleen aan leerdoelen die ooit beheerst
raakten (`firstMasteredAt` per leerdoel; oudere opgeslagen leerdoelen
zonder dat veld gelden als "beheerst bij de laatste rechtstreekse
meting" wanneer hun opgeslagen α, β en ratel aan §1.5 voldoen) een
zwak-positief signaal toe, gerekend als gemiddeld en gewogen met s; het
wordt op het beurtrecord vermeld. Sinds v1.0.12 leest ook de **formule
van deel 2** die stempel als "beheerst?" (§2.2; `LoGradeInput.fromBelief`
in `grade_formula.dart`, de enige lezer van de leerlingdata voor het punt,
): gezet, dan beheerst; niet gezet, dan
niet — ook wanneer de opgeslagen α, β en ratel vandaag aan §1.5 voldoen.
De oude-data-regel van daarnet is dus een regel voor de tutor (transfer,
opfrissen), niet voor het punt: ze is een lezing van de levende
overtuiging, en precies die mag het punt niet meer sturen. Leerdoelen die
vóór v1.0.3 of door een oudere client zonder het veld (#165) geschreven
zijn, krijgen hun stempel eenmalig, buiten de app, uit de beurthistoriek
(`loStatusAfter[].mastered` is letterlijk de beslissing van de tutor op
dat moment), vóór deze versie in gebruik gaat; de app zelf vult niets in
(#168). Sinds v1.0.6 verwerkt de tutor ook de
**signalen op een eerder subdoel** van §1.2 (voorheen liet hij ze
vallen), sinds v1.0.13 alleen nog de positieve als bewijs: met de sterkte
van de grader, gerekend als gemiddeld en gewogen met s, zonder ratel,
teller of voortgangsbalkje te bewegen. Een negatief signaal op een eerder
subdoel schrijft niets naar de overtuiging (ook geen nieuw document voor
een nooit bevraagd leerdoel) en zet alleen de markering `regressedAt` op
een ooit beheerst leerdoel (zie onder); elk verwerkt signaal staat met
zijn subdoel op het beurtrecord (`appliedSignals`), elk gemarkeerd
leerdoel onder `reviewFlags`. De **opfrisvragen** van §2.8 staan
sinds v1.0.4 in de code: bij het begin van een sessie kiest de tutor
hoogstens één eerder beheerst leerdoel (`firstMasteredAt`, met dezelfde
oude-data-regel als hierboven) uit een ander subdoel van het hoofddoel
waarvan `lastUpdatedAt` minstens 30 dagen oud is — het oudste eerst — en
stelt daarover de zachtste vraagvorm voor dat soort leerdoel op je
huidige niveau. Sinds v1.0.8 telt daarnaast een leerdoel met de markering
`regressedAt` als aan de beurt, ongeacht `lastUpdatedAt`: de tutor zet
die markering wanneer een negatief signaal op een eerder subdoel (§1.2)
een ooit beheerst leerdoel treft — sinds v1.0.13 ongeacht wat de
overtuiging doet, want het signaal raakt ze niet meer (voordien alleen
wanneer het ze onder de voorwaarden 1 en 2 van §1.5 liet zakken); een
reeds gezette markering blijft staan, zodat de oudste vraag eerst komt.
Ze wordt gewist bij elke rechtstreekse meting van dat leerdoel (de
opfrisvraag zelf, goed of fout, of een gewone vraag zodra het subdoel
weer actief is); transfer-krediet en een positief signaal van opzij laten
ze staan (tot v1.0.13 wisten die ze wanneer ze de overtuiging weer aan
die voorwaarden lieten voldoen). Gemarkeerde leerdoelen gaan voor op
verouderde (oudste markering eerst), daarna het oudste `lastUpdatedAt`,
bij gelijke stand de laagste μ; het beurtrecord vermeldt welke van de
twee regels het leerdoel koos. Het antwoord wordt verwerkt als een gewone meting van
dat leerdoel (gewicht van §1.2, herkomst van §2.7, ratel van §2.5), telt
niet mee voor het kalibratieniveau van §1.6, en het beurtrecord markeert
de beurt als opfrisvraag (`isWarmUp`). De **controlevragen** van §2.8
staan sinds v1.0.17 in de code (`Conductor._planRecheck`, de regels in
`_recheckRuleFor`): per leerdoel bewaart de app sindsdien
`lastProbedAt`, het moment van de laatste rechtstreekse meting — de
vraag over dat leerdoel, of een signaal erop terwijl zijn eigen subdoel
actief is; een vervolgvraag, een signaal van opzij of transfer-krediet
laten het staan. Een ouder opgeslagen leerdoel zonder dat veld leest
`lastUpdatedAt` wanneer het ooit zelf bevraagd werd (`lastQuestionType`
gezet), anders geldt het als nooit rechtstreeks bevraagd. Het antwoord
wordt verwerkt als een gewone meting van dat leerdoel, net als een
opfrisvraag, en het beurtrecord markeert de beurt als controlevraag
(`isRecheck`) en noemt het subdoel waar je op dat moment mee bezig was
(`activeSubgoalId`). Sinds v1.0.18 heeft die code een tweede regel
(`RecheckRule.unconfirmed`, #188): voldoen μ en bewijs met decay aan
voorwaarden 1 en 2 van §1.5, maar ontbreekt `lastPositiveAtCalibratedAt`
of `highestPositiveDifficulty`, dan is het leerdoel aan de beurt op
dezelfde klok, of meteen wanneer het nooit rechtstreeks bevraagd werd;
de regel voor net onder de grens (`RecheckRule.nearGoal`) gaat voor. De
reden in het beurtrecord zegt welke van de twee het leerdoel koos. Sinds
v1.1 (#275) zijn er drie regels bij — `RecheckRule.open`, `stuck` en
`thin` — en reikt de controlevraag ook tot de subdoelen van eerdere
hoofddoelen; de app leest daarvoor de mijlpalen (`coreLoKeys`, `dueAt`).
Het beurtrecord zegt waarom het leerdoel terugkwam (`recheckRule`), en
per leerdoel bewaart de app `returnWrongAt` (niet juist beantwoord: terug
in de volgende sessie) en `thinCheckedAt` (de ene vraag over een dunne
stempel is gesteld). Deel 2 staat sinds v1.0.5 in de
code: de leerkracht legt mijlpalen vast (subdoelen, per leerdoel kern of
uitbreiding, verwacht niveau, periode), berekent per leerling het voorstel —
per leerdoel de stempel van §2.2 en de ratel van §2.5, zoals ze op het
moment van berekenen opgeslagen staan — vraagt de
verantwoording aan de AI (die het getal als vaststaand feit meekrijgt,
samen met de statusrapporten uit de periode en het verloop per subdoel),
past aan en tekent af. Het voorstel meldt ook de eerlijke
onzekerheidssignalen van §3.2: hoeveel mijlpaal-leerdoelen al langer dan
30 dagen niet meer geschreven zijn (of nooit bevraagd), en hoeveel beurten
in de periode onder toezicht dan wel thuis gebeurden. Sinds v1.0.9 staat de
rest van de rapportketen erbij: de leerkracht rekent, verantwoordt, past aan
en tekent af op de Rapporten-pagina
(`lib/features/reports/reports_page.dart`, de berekening voor een hele klas
in `lib/services/grading/report_batch.dart`) — het "moment van berekenen"
is het moment waarop die pagina de berekening start, niet de vervaldatum van
de mijlpaal; de verantwoording is daar ook met de hand herschrijfbaar, vóór
en na het aftekenen (`justificationSource` = `ai` of `edited`: alleen
herkomst, nooit input voor het getal, §3.3); en het vrijgeven van een
mijlpaal schrijft per leerling een bevroren kopie in de container `reports`
(`lib/services/grading/published_report.dart` en
`published_report_service.dart`) met precies de velden van §2.9, dus zonder
`supervisedTurns`/`homeTurns` en zonder `staleLoCount`/`neverProbedCount`.
De leerling leest die kopie — en alleen de eigen kopie — in
`lib/features/my_reports/my_reports_page.dart`; een herschreven
verantwoording overschrijft ze (`updatedAt` beweegt, `publishedAt` niet)
zonder het punt te raken. Van §2.7 staat de weging in de code
(elke beurt krijgt een herkomst *thuis* of *onder toezicht*, en de factor
s weegt mee), en sinds v1.0.19 ook de bron: de lesuren per klas
(`config/classes`, de tab Klassen) en de klas op je account
(`ScheduleSupervisionSource` in
`lib/services/supervision/supervision_source.dart`). Tot dan telde elke
beurt als thuis en veranderde s niets; de telling *onder toezicht / thuis*
op het voorstel leest die oudere beurten met hetzelfde lesrooster. Sinds
v1.1.6 kan een klas in `config/classes` het veld `alwaysLesson: true`
dragen (het vinkje "Geen lesuren" op de tab Klassen): dan is elk moment
lestijd voor die klas (`SchoolClass.isDuringLesson`), haar opgeslagen
lessen buiten beschouwing, en is de bron voor haar niet *gekoppeld*
(`SupervisionSource.isWiredFor`), zodat de verantwoording en het
voorstel geen telling onder toezicht/thuis tonen; de evaluatie buiten de
app leest de vlag met `rules.always_lesson` en `rules.supervision_of`. De
melding aan de leerkracht van §2.7 staat sinds v1.0.20 in
`lib/services/supervision/provenance_gap.dart`: ze telt per leerdoel de
signalen op de vragen erover (de richting van elke wijziging aan de
overtuiging, niet de grootte), leest oudere oefeningen met hetzelfde
lesrooster, en schrijft een gebeurtenis `provenanceGap` in de
beurthistoriek die alleen de leerkracht te zien krijgt; de drempels staan
in de constantenmodule (`provenanceGap…`, de tabel hierboven).

## Bijlage B — rekenvoorbeeld

Mijlpaal: 8 kernleerdoelen, 3 uitbreidingsleerdoelen, verwacht niveau
*gemiddeld*. Ter illustratie met voorbeeldwaarden (géén vastgelegde
parameters): C(k) = k, w_u = 0,6, w_d = 0,4.

**Leerling A**, op het rapportmoment:
kern 8/8 beheerst op niveau (k = 1), uitbreiding 2/3 (u = 0,667), en 4 van
de 10 beheerste leerdoelen op *moeilijk* aangetoond (d = 0,4).

```
M = 50·1 + 50·1·(0,6·0,667 + 0,4·0,4) = 50 + 28,0 = 78,0
P = M = 78,0  →  voorstel 78
```

**Leerling B** kwam van ver. Op het rapportmoment: kern 7/8
(k = 0,875), uitbreiding 1/3 (u = 0,333), niets op moeilijk (d = 0).

```
M = 50·0,875 + 50·0,875·(0,6·0,333 + 0,4·0) = 43,75 + 8,75 = 52,5
P = M = 52,5  →  voorstel 53
```

B haalt ondanks de trage start een voldoende — niet uit medelijden, maar
omdat B de kern nagenoeg beheerst; waar B vandaan kwam, telt niet mee,
in de ene noch de andere richting (§3.1). A's hogere punt komt waar het
vandaan hoort te komen: meer beheersing, uitbreiding, en aantonen op
moeilijk.

---

*Voor de implementatie: dit document is de spec voor de issues #99
(puntvoorstel + verantwoording), #100 (bewijsherkomst; sinds #219 uit de lesuren), #101
(transfer-krediet), #102 (opfrisvragen) en #103 (drietraps-ratel). Bij
tegenspraak tussen code en dit document wordt de afwijking gemeld en
beslist de leerkracht welke kant aangepast wordt — stilzwijgend afwijken
mag niet.*
