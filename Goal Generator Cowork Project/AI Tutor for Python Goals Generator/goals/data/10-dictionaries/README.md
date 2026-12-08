# Databestanden bij doel 10

De vaste set bronnen voor het subdoel *JSON: data uit een bestand en van het
web* (`json`). Elke oefening over JSON gebruikt één van deze zes: de AI
brengt een klein databestand mee met de naam en de vorm hieronder, en een
oefening over `requests` noemt het webadres ernaast. De lessen gebruiken
dezelfde bestanden.

De bestanden hier zijn echte antwoorden van 8 december 2026, ingekort tot
enkele records en hoogstens 4 KB (de grens voor een databestand bij een
oefening). De nesting is die van de bron; bij `bevingen.json`, `weer.json`
en `bbp.json` zijn sleutels weggelaten die de oefeningen niet gebruiken.

| Bestand | Wat | Webadres | Vorm |
|---|---|---|---|
| `bevingen.json` | Aardbevingen van de voorbije dag (magnitude 4,5 of meer) | <https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_day.geojson> | Dictionary met `metadata` en een lijst `features`; elke beving heeft `properties` (`mag`, `place`, `time`) en `geometry.coordinates` (lengte, breedte, diepte in km) |
| `iss.json` | Waar het ruimtestation nu is | <http://api.open-notify.org/iss-now.json> | Dictionary met `iss_position` (`latitude` en `longitude`, als tekst) en `timestamp` |
| `astronauten.json` | Wie er nu in de ruimte is | <http://api.open-notify.org/astros.json> | Dictionary met een lijst `people` (`craft`, `name`) en `number` |
| `wisselkoersen.json` | Wat één euro waard is in andere munten | <https://api.frankfurter.dev/v1/latest?base=EUR> | Dictionary met `base`, `date` en een dictionary `rates` (munt naar koers) |
| `weer.json` | De temperatuur per uur in Brussel, vandaag | <https://api.open-meteo.com/v1/forecast?latitude=50.85&longitude=4.35&hourly=temperature_2m&forecast_days=1> | Dictionary met `hourly_units` en `hourly`: twee even lange lijsten `time` en `temperature_2m` |
| `bbp.json` | Het inkomen per inwoner van België, per jaar | <https://api.worldbank.org/v2/country/BE/indicator/NY.GDP.PCAP.CD?format=json> | Lijst van twee elementen: een dictionary over de pagina, en een lijst van jaren (`date` als tekst, `value`, `country`) |

## Afspraken

- **Geen oefening hangt af van de waarden van vandaag.** De adressen geven
  elke minuut of elke dag iets anders; een oefening vraagt de code die de
  data ophaalt en verwerkt, nooit een uitkomst die alleen live te kennen is.
- **De AI wisselt af** tussen de wetenschappelijke bronnen (bevingen, ISS,
  astronauten, weer) en de economische (wisselkoersen, bbp).
- **De lijst is gesloten.** Een bron erbij is een regel in deze tabel, een
  bestand in deze map en een stuk in de teachingTips van het subdoel `json`
  (`goals/10-dictionaries.json`); de test
  `tooling/curriculum/tests/test_goal_data.py` houdt die drie gelijk.
- De adressen zijn gratis en vragen geen sleutel. Verdwijnt er een, dan
  blijven de oefeningen met het bestand werken; alleen het leerdoel over
  `requests` verliest die bron.
