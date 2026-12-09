# Databestanden bij doel 13

De vaste set bestanden voor het doel *Tekst, sets en bestanden*
(`tekst-en-bestanden`). Elke oefening die een bestand leest, gebruikt één
van deze vijf: de AI brengt een uittreksel mee met de naam en de vorm
hieronder. De lessen gebruiken de volledige bestanden.

Elk bestand is alleen ASCII (geen accenten, zodat `open()` het onder elke
codering gelijk leest) en hoogstens 4 KB. Alle gegevens zijn verzonnen,
behalve de atoommassa's.

| Bestand | Wat | Vorm | Bron |
|---|---|---|---|
| `metingen.txt` | De temperatuur in °C doorheen een dag, één meting per regel: 24 regels waarvan 20 een geldig getal; met opzet enkele regels die geen getal zijn (`fout`, `n/a`, `19,9`, een lege regel) en spaties rond sommige getallen | één waarde per regel | Verzonnen |
| `waterkringloop.txt` | Een korte tekst van zes regels over de waterkringloop, om woorden en zinnen te tellen | gewone zinnen met hoofdletters, punten, komma's en dubbele punten | Eigen tekst |
| `elementen.txt` | Twaalf chemische elementen: symbool, naam en atoommassa, gescheiden door een puntkomma, zonder kopregel | `symbool;naam;atoommassa` | Atoommassa's van IUPAC, afgerond |
| `bezoekers.txt` | De woonplaats van dertig bezoekers van een museum, één per regel, slordig ingetikt: hoofdletters en kleine letters door elkaar, spaties voor of na de naam; tien verschillende steden | één naam per regel | Verzonnen |
| `verkoop.csv` | De verkoop van een schoolwinkel in één maand: product, aantal verkochte stuks en prijs per stuk in euro; tien producten | `product,aantal,prijs` | Verzonnen |

## Afspraken

- **Geen namen van personen.** De bestanden bevatten steden, producten en
  elementen.
- **De slordigheden zijn de leerstof.** De spaties, de hoofdletters en de
  regels zonder getal blijven in de uittreksels staan: daar dienen `strip`,
  `lower` en `try`/`except` voor.
- **Een oefening die een bestand schrijft, kiest zelf de naam** van het
  nieuwe bestand (`rapport.txt`, `totalen.csv`) en overschrijft nooit een
  van deze vijf.
- **De lijst is gesloten.** Een bestand erbij is een regel in deze tabel,
  een bestand in deze map en een regel in de teachingTips van het doel
  (`goals/13-tekst-en-bestanden.json`);
  `tooling/curriculum/tests/test_goal_data.py` houdt die drie gelijk.
