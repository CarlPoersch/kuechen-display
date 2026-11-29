# Sport-App Etappe 3: Team- und Wettbewerbsseiten

Stand: 29.11.2026 · freigegeben von Carl (Kader ja, Spielplan Variante A = ganze Saison)

## Absicht
Wie bei Flashscore: Von jedem Team und jedem Wettbewerb kommt man auf eine eigene Seite mit Ergebnissen,
Spielplan, Tabelle (und beim Team dem Kader). Besonders wichtig: Selber Wölfe (Oberliga Süd).

## Ziele
- **Teamseite:** Kopf mit Wappen, Name, Stern (folgen), Tabellenplatz und Form.
  Reiter **Ergebnisse** (ganze Saison, neueste oben) · **Spielplan** (alle kommenden Spiele) · **Tabelle** · **Kader**.
  Mehrere Wettbewerbe (Liga, Pokal, Europapokal) in einer Liste, mit Filter-Chips je Wettbewerb.
- **Wettbewerbsseite:** Reiter **Spiele** (nach Datum, ab heute; frühere und spätere Spieltermine per Knopf nachladen) · **Tabelle**.
- **Einstiege:** Wappen/Name auf der Spielseite, Tabellenzeile, Wettbewerbsname auf der Spielseite,
  bestehende Wege zu Wettbewerben (Reiter Wettbewerbe, Gruppen-Kopf, ⓘ).

## Nicht-Ziele
News, Transfers, Spielerstatistiken, Spielerseiten. Kein Kader für HockeyWeb-Ligen (Quelle hat keinen).
Spieltagsnummern (ESPN liefert keine) – gruppiert wird nach Datum.

## Anti-Ziele
Keine neue ESPN-Sperre: Seiten laden nur, was sie zeigen; alles mit Zwischenspeicher, höchstens 2 Abrufe
gleichzeitig je Teamseite; Wettbewerbe laden Spieltermine in Fünferblöcken.

## Daten (Edge Function `spiel`)
- `GET spiel/team?l=<wettbewerbe>&t=<team>` → `{ team: {n, logo}, matches: [Spiel], squad: [Spieler] }`
  - ESPN je Wettbewerb: `teams/<t>/schedule` (Ergebnisse) + `?fixture=true` (kommende), je 30 min gespeichert.
  - Kader: `teams/<t>/roster` des ersten Wettbewerbs, 24 h. Gruppen Tor/Abwehr/Mittelfeld/Angriff (Fußball),
    Torhüter/Verteidigung/Sturm (Eishockey), sonst Position von ESPN.
  - HockeyWeb: Spiele der Saison aus Spielplan + Ergebnissen (Team-ID = Name).
- `GET spiel/cal?l=<wettbewerb>` → `{ days: ["YYYYMMDD", …] }` Spieltermine der Saison (ESPN-Kalender, HockeyWeb aus dem Spielplan), 6 h.
- Spiele eines Termins weiterhin über `spiel/days`.

## App
- `SportRoute.team(league, id, name)`; Navigation über `\.sportOpen` (Umgebung, von `SportColumn` gesetzt),
  damit Links in Listenzeilen nicht die ganze Zeile übernehmen.
- Neue Datei `Buckets/SportTeam.swift` (`SportTeamView`), `SportLeagueView` neu (Spiele/Tabelle).
- Wettbewerbe ohne Kalender (Tennis, Formel 1) bleiben wie bisher (gestern bis +7 Tage).

## Dem Entwickler überlassen
Aufteilung der Ansichten, Ladeintervalle im Rahmen oben, Darstellung der Kaderzeilen.
