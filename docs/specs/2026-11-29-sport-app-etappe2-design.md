# Sport-App, Etappe 2: Spielseite komplett – Design

Stand: 29.11.2026 · Status: Entwurf zur Freigabe (Entwickler-Check eingearbeitet)
Baut auf: `2026-11-28-sport-spielseite-design.md` (Spielseite), `2026-11-29-sport-app-etappe1-design.md` (Rahmen)

## 1. Absicht
Die Spielseite soll alles zeigen, was Carl in Flashscore pro Spiel anschaut (Screenshots 28.11.: Spielinfo, H2H mit S/U/N-Kästchen, Tabelle mit Gesamt/Heim/Auswärts/Form). Wichtig ist neben Fußball nur ein Eishockey-Team: die **Selber Wölfe** (Oberliga Süd).

## 2. Ziele
1. **Reiter wie Flashscore:** Spielinfo · Aufstellung · Statistik · H2H · Tabelle (nur Reiter mit Daten). „Spielinfo“ = bisheriger Ticker + Stadion, Schiedsrichter.
2. **H2H** mit Umschalter **Gesamt · Heim · Auswärts**:
   - „Letzte Spiele: Team A“ und „Letzte Spiele: Team B“ (je 5, mit Datum, Gegner, Ergebnis, S/U/N-Kästchen; das eigene Spiel hervorgehoben),
   - „Direkte Duelle“ (letzte bis zu 5 Begegnungen, Sieger fett).
   - Heim = nur Heimspiele von Team A, Auswärts = nur Auswärtsspiele von Team B (wie Flashscore).
   - Tipp auf ein Spiel öffnet dessen Spielseite, wenn es noch im Feed ist.
3. **Tabelle** mit Umschalter **Gesamt · Heim · Auswärts · Form**, soweit die Quelle Heim/Auswärts liefert; „Form“ = Tabelle mit Form-Reihe als Hauptspalte.
4. **Eishockey (HockeyWeb), v. a. Selber Wölfe:** Tabelle aus `/<liga>/tabelle`, Form und H2H aus Spielplan/Ergebnissen der Saison, Wappen (schon da). Die Spielseite bekommt für HockeyWeb-Spiele die Reiter H2H und Tabelle.
5. **Tage weiter zurück:** Tagesleiste in „Alle Spiele“ von −7 bis +7 Tagen.

## 3. Nicht-Ziele
- Team- und Wettbewerbsseiten (Etappe 3), Aufstellung/Statistik für Eishockey (gibt HockeyWeb nicht her), Quoten, Push, News.
- Voraussichtliche Aufstellungen, Ratings, Marktwerte (keine freie Quelle).

## 4. Anti-Ziele
- **Falsche Tabelle:** Tabellen kommen von der Quelle. Heim/Auswärts-Tabellen gibt es nur, wenn die Quelle sie liefert – nicht selbst aus Spielen berechnet.
- Leere Reiter oder Bereiche; H2H, der Spiele vertauscht (Heim/Auswärts falsch zugeordnet).

## 5. Einschränkungen
- ESPN inoffiziell; HockeyWeb ist HTML (Aufbau kann sich ändern → bei Fehlern Reiter weglassen statt falsche Daten).
- Neue Server-Teile kommen in die kleine Funktion `spiel` (große Funktion `sport` nur, wenn nötig).
- App-Teil ab iOS 16; Claude kann nicht kompilieren.

## 6. Ansätze (Daten für H2H)
- A: **ESPN-Spielplan je Team und Saison** (`/teams/<id>/schedule?season=`), aktuelle + 2 vorige Saisons für direkte Duelle; HockeyWeb nur aktuelle Saison. Eine Quelle je Sportart, nur Zählen. **Gewählt (Claude).**
- B: ESPN-Spielzusammenfassung enthält teils einen Block „Head to Head“ – nicht für alle Ligen verlässlich, als alleinige Quelle verworfen; wird genutzt, wenn vorhanden und vollständiger.
- C: Eigene Datenbank mit allen gespielten Spielen – zu viel Aufwand für den Nutzen. Verworfen.

## 7. Von Carl entschieden
- Wie Flashscore aufbauen; alles untereinander, keine Seitenleiste (29.11.).
- Selber Wölfe als einziges wichtiges Eishockey-Team; Reihenfolge der Etappen überlässt er Claude (29.11.).

## 8. Claudes Entscheidungen (korrigierbar)
- **Neue Abfragen in `spiel`:** `h2h?l=&a=&b=` (ESPN und HockeyWeb), `table?l=hw/<liga>` (HockeyWeb-Tabelle), `day?l=&d=` (Spiele eines beliebigen Tages, für −7 Tage).
- **HockeyWeb-Tabelle:** Beim ersten Abruf schreibt die Funktion einen Ausschnitt der Seite in die Logs; Claude passt das Auslesen daran an, bevor der Reiter in der App erscheint. Bis dahin bleibt der Reiter für Eishockey aus.
- **Heim/Auswärts in der Tabelle (strenge Auslegung des Anti-Ziels):** Der Umschalter erscheint nur, wenn die Quelle je Team Heim- bzw. Auswärts-Spiele, Tore **und Punkte** liefert. Sortiert wird dann nach diesen Punkten, bei Gleichstand nach Tordifferenz, und unter der Tabelle steht „Heim-/Auswärtstabelle nach Punkten und Tordifferenz“. Liefert die Quelle nur S-U-N-Bilanzen, gibt es nur Gesamt · Form.
- **H2H-Saisons:** direkte Duelle aus der laufenden und den 2 vorigen Saisons, nur im selben Wettbewerb (wie Form).
- **Zwischenspeicher:** H2H 1 h, vergangene Tage 24 h.
- **−7 Tage gilt für:** Fußball, NBA/WNBA, NHL, NFL, MLB (alle über die ESPN-Anzeigetafel, eine gemeinsame Aufbereitung in `spiel/day`) und HockeyWeb. Tennis und Formel 1 bleiben bei gestern bis +7 (Tennis: Turnierbaum folgt später; F1 zeigt ohnehin das letzte Rennen).
- **Oberliga:** Hat die HockeyWeb-Tabellenseite mehrere Staffeln (Nord, Süd), werden sie Gruppen wie in der Champions League; auf der Spielseite steht die Gruppe mit den beiden Teams, in „Tabellen“ die mit Favoriten zuerst. Nach der Hauptrunde zeigt Hubert, was HockeyWeb als Tabelle zeigt. Form und H2H zählen alle Spiele, die HockeyWeb für diese Liga listet (auch Playoffs).
- **H2H-Umschalter im Detail (wie Flashscore):** *Gesamt* = letzte Spiele A, letzte Spiele B, direkte Duelle. *Heim* = letzte **Heimspiele von A** und direkte Duelle mit **A zu Hause**. *Auswärts* = letzte **Auswärtsspiele von B** und direkte Duelle mit **B auswärts**. Jedes Spiel in der Antwort trägt Heim- und Gastteam, damit nichts vertauscht wird.
- **Reihenfolge der Arbeit:** zuerst Log-Ausschnitt der HockeyWeb-Tabelle holen und ESPN-Felder für Heim/Auswärts prüfen, dann bauen.

## 9. Dem Entwickler überlassen
- Feldnamen, Aufteilung in Dateien (Vorschlag `SportH2H.swift`), Darstellung im Rahmen von `hubert-apple-look` und den Flashscore-Screenshots.

## 10. Erfolg
- Bundesliga-Spiel: Reiter Spielinfo, Aufstellung, Statistik, H2H, Tabelle; H2H mit Gesamt/Heim/Auswärts und Kästchen.
- Spiel der Selber Wölfe: H2H und Oberliga-Tabelle mit Selb hervorgehoben, Wappen überall.
- „Alle Spiele“ geht bis zu 7 Tage zurück.
