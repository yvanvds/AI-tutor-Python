# Databestanden bij doel 11

De vaste set bronnen voor het doel *Echte data onderzoeken* (`echte-data`).
Elke oefening die een bestand leest, gebruikt één van deze zes: de AI brengt
een uittreksel van 8 tot 30 rijen mee met de naam en de kolommen hieronder,
en een oefening over `pd.read_csv` met een webadres noemt het adres ernaast.
De lessen gebruiken de volledige bestanden.

Elk bestand is een CSV met een kopregel, een komma tussen de waarden en een
punt als decimaalteken, alleen ASCII, en hoogstens 4 KB (de grens voor een
databestand bij een oefening). De kolomnamen zijn Nederlands; de waarden
zijn die van de bron, opgehaald op 8 december 2026.

| Bestand | Wat | Webadres | Kolommen | Bron |
|---|---|---|---|---|
| `temperatuur.csv` | De gemiddelde temperatuur van de wereld per jaar, als verschil in °C met het gemiddelde van 1951–1980; 1880 tot 2025 | <https://yvanvds.github.io/AI-tutor-Python/data/temperatuur.csv> | `jaar,afwijking` | NASA GISTEMP v4, kolom J-D van `GLB.Ts+dSST.csv` |
| `co2.csv` | CO2 in de lucht op Mauna Loa, jaargemiddelde in ppm; 1959 tot 2025 | <https://yvanvds.github.io/AI-tutor-Python/data/co2.csv> | `jaar,ppm` | NOAA Global Monitoring Laboratory, `co2_annmean_mlo.csv` |
| `zeespiegel.csv` | Het zeeniveau in mm boven dat van 1880, uit peilmeters (1880–2013) en van satellieten (vanaf 1993); een lege cel waar niet gemeten is | <https://yvanvds.github.io/AI-tutor-Python/data/zeespiegel.csv> | `jaar,peilmeters,satelliet` | CSIRO en NOAA, via de reeks van EPA (`datasets/sea-level-rise`), omgerekend van inch naar mm |
| `inflatie.csv` | De stijging van de consumptieprijzen per jaar in %, voor België, Nederland, Duitsland en Frankrijk; 1996 tot 2025 | <https://yvanvds.github.io/AI-tutor-Python/data/inflatie.csv> | `land,jaar,inflatie` (`BE`, `NL`, `DE`, `FR`) | Wereldbank, indicator `FP.CPI.TOTL.ZG` |
| `bbp.csv` | Het inkomen per inwoner van België per jaar, in dollars van constante waarde (2015); 1990 tot 2025 | <https://yvanvds.github.io/AI-tutor-Python/data/bbp.csv> | `jaar,bbp` | Wereldbank, indicator `NY.GDP.PCAP.KD` |
| `veer.csv` | Labometingen op een veer: de massa in g en de uitrekking in cm; 12 metingen | <https://yvanvds.github.io/AI-tutor-Python/data/veer.csv> | `massa,uitrekking` | **Verzonnen**, tot er echte metingen uit een les fysica zijn |

## Afspraken

- **De webadressen wijzen naar de eigen site, niet naar de bron.** De
  bronnen zelf geven geen CSV die een leerling in één regel kan inlezen: de
  NASA-tabel heeft een titelregel en negentien kolommen, die van NOAA begint
  met veertig regels commentaar, Our World in Data weigert `pd.read_csv`
  (403), en de Wereldbank geeft CSV alleen als zip. De bestanden staan
  daarom in `public/data/` van de site, met de inhoud van deze map. Wie hier
  een bestand wijzigt, kopieert het daarheen; een test houdt de twee gelijk.
- **Geen oefening hangt af van een waarde die alleen met de volledige data
  te kennen is.** Het bestand bij een oefening is een uittreksel dat de AI
  maakt; de waarden hebben de grootte van de echte.
- **De AI wisselt af** tussen de wetenschappelijke bronnen (temperatuur,
  CO2, zeespiegel, veer) en de economische (inflatie, bbp).
- **De lijst is gesloten.** Een bron erbij is een regel in deze tabel, een
  bestand in deze map en een regel in de teachingTips van het doel
  (`goals/11-echte-data.json`); `tooling/curriculum/tests/test_goal_data.py`
  houdt die drie gelijk.
- **Een nieuw jaar erbij** is de bestanden opnieuw maken uit de bronnen en
  de jaartallen in de teachingTips en de lessen nalopen.
