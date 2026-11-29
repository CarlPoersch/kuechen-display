# Sport: Favoriten überarbeiten (wie Flashscore, alle Sportarten)

Stand: 29.11.2026 · freigegeben von Carl (Wettbewerbe wie Flashscore; „Deutschland im Tennis“ fällt weg)

## Problem (Ist-Stand)
- Teams zeigen nur Spiele in beim Folgen gespeicherten Wettbewerben (FC Bayern ohne DFB-Pokal).
- Wettbewerbe (WM, EM, Quali, Länderspiele …) stehen als eigene Favoriten und fluten die Liste.
- „Nur Spiele deutscher Vereine“ prüft eine Markierung, die die tageweise Abfrage (seit 29.11.) nicht liefert.
- Viele Sonderregeln je Sportart (Team, Spieler, Land, Liga mit Modus).

## Flashscore-Prinzip
Favoriten = Teilnehmer (Teams, Spieler). Ein Stern am Wettbewerb setzt ihn nur oben in die Spielliste.

## Ziele
1. **Favoriten sind nur Teilnehmer**, sportartübergreifend: Verein/Nationalteam (Fußball), Team (Eishockey,
   Basketball, NFL, MLB), Spieler (Tennis), Fahrer (Formel 1).
2. **Wettbewerbe automatisch:** Fußball über `soccer/all/teams/<id>/schedule` (alle Wettbewerbe inkl. Pokal,
   Europapokal, Testspiele). US-Sport: Liga des Teams. HockeyWeb: Ligen, in denen das Team steht. Keine Auswahl mehr.
3. **Wettbewerb mit Stern = „Meine Wettbewerbe“:** oben in „Alle Spiele“ und im Reiter Wettbewerbe, nicht in den Favoriten.
4. **Favoriten-Reiter: Spiele · Teams.** Spiele = alle Spiele der Favoriten, gestern bis +7, Tage untereinander.
   Teams = Liste mit letztem Ergebnis und nächstem Spiel, Tipp → Teamseite; „Hinzufügen“ → Suche.
5. **Sport-Kachel** nutzt dieselbe Quelle (Live · Deine Teams · Rest gestern bis morgen).

## Nicht-Ziele
Einzelne Spiele merken (Carl: Stern = Team). „Deutschland im Tennis“ (fällt weg). Spieler im Fußball.

## Daten
`GET spiel/favs?p=<sport>|<art>|<id>|<hinweis-ligen>&p=…` (höchstens 30) →
`{ matches: [Spiel gestern…+8 Tage], teams: [{ k, last, next }] }`.
Spielpläne 30 min gespeichert; Spiele rund um jetzt mit frischem Stand aus dem Tages-Scoreboard (45 s).
Tennis und Formel 1 weiter aus `sport/feed` (je ein Abruf pro Tour), gefiltert nach Spieler/Fahrer.

## Umstellung
Länder-Favoriten werden entfernt, Modus „nur deutsche“ entfällt, Teams behalten ihre ID.
