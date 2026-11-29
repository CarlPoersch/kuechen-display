# Sport-App, Etappe 1: Gerüst und Spielliste – Design

Stand: 29.11.2026 · Status: freigegeben (29.11.), danach geändert nach erstem Test (siehe 11.)
Gesamtkonzept: Doc „Hubert Sport – Konzept: eigene Sport-App wie Flashscore“ (claude.ai/artifact/NcsaggHspE6JeDBpA1295w)

## 1. Absicht und Warum
Der Sport-Bucket wird eine eigene, interaktive Sport-App wie Flashscore. Carl findet die heutige Lösung (Liste + Detailseite) nicht gut: Man kann nicht weiterklicken. Etappe 1 baut das Gerüst, auf dem alle weiteren Etappen aufsetzen: echte App mit Leiste unten, Spielliste nach Tag, Sterne, Wappen, eine Favoriten-Liste. Maßstab: Carl öffnet am Wochenende Flashscore nicht mehr.

## 2. Ziele (Etappe 1)
1. **Sport-App im Vollbild** mit Apples echter Leiste unten: **Spiele · Live · Favoriten · Wettbewerbe**. Jeder Reiter hat seinen eigenen Verlauf (`NavigationStack`). Oben links „Schließen“ zurück zu Hubert, Wischen vom Rand = zurück. iPad (breite Ansicht): Liste links, Seite rechts (`NavigationSplitView`) je Reiter.
2. **Spiele:** Tagesleiste Gestern · Heute · Morgen … (wischbar), Spiele gruppiert nach Wettbewerb. Kopfzeile je Wettbewerb mit Flagge/Land, Name, Sportart-Symbol; Gruppen einklappbar. Spielzeile: Stern, zwei Zeilen Wappen + Team, rechts Uhrzeit bzw. Stand, Live-Minute rot, Sieger fett, „n. V.“/„n. E.“. Gezeigt werden nur gefolgte Wettbewerbe und Favoriten (Carl, 29.11.). Reihenfolge: Wettbewerbe mit Favoriten zuerst, dann deutsche, dann Rest.
3. **Live:** dieselbe Liste, nur laufende Spiele, ohne Tagesleiste.
4. **Favoriten:** eine einzige Liste wie in Flashscore (Carl, 29.11.). Oben Umschalter **Spiele · Teams**. „Spiele“ = alle Spiele mit Favoriten nach Tag (wie im Flashscore-Screenshot). „Teams“ = Liste der Favoriten (Teams, Spieler, Fahrer, Ligen) mit Minus rechts und „+“ zum Suchen (übernimmt die heutige Suche aus den Sport-Einstellungen).
5. **Wettbewerbe:** alle Wettbewerbe aus dem Katalog nach Sportart und Land, mit Suche und Stern. Ein Tipp öffnet vorerst eine einfache Liste der Spiele dieses Wettbewerbs (die richtige Wettbewerbsseite kommt in Etappe 3).
6. **Sterne:** am Spiel (merkt sich genau dieses Spiel, verschwindet 2 Tage nach dem Spiel), an Teams in der Spielseite und an Wettbewerben. Alles schreibt in **eine** Favoriten-Liste.
7. **Wappen** überall, wo Teams stehen (Liste, Spielseite, Tabelle). Ohne Wappen: Kreis mit Kürzel.
8. **Spielseite** = die vom 28.11. (`SportMatch.swift`), jetzt aus der Liste erreichbar; Wappen im Kopf.
9. **Startseite:** Sport-Karte bleibt; Tipp auf die Karte oder das App-Symbol öffnet die Sport-App, Tipp auf ein Spiel öffnet die App direkt auf dieser Spielseite.
10. Alles für iPhone und iPad.

## 3. Nicht-Ziele (Etappe 1)
- Team- und Wettbewerbsseiten, H2H, Heim/Auswärts-Tabellen (Etappe 2 und 3).
- Tage weiter zurück als gestern bzw. weiter vor als +7 Tage (kommt mit der neuen Abfrage `day` in Etappe 2).
- News, Push, Quoten, Werbung.
- Sport auf dem Küchen-iPad (iOS 15): bleibt wie heute.
- „Nächste Spiele vorne im Bucket“ bzw. Zusammenlegen mit Film & Serien – vorgemerkt, später.

## 4. Anti-Ziele
- Eine Sport-App, die sich wie ein nachgebauter Fremdkörper anfühlt (falsche Zurück-Logik, doppelte Leisten).
- Verlorene Favoriten beim Umstieg auf die eine Liste.
- Leere Bereiche („Keine Spiele“ als Dauerzustand) – leere Tage/Gruppen werden nicht gezeigt bzw. freundlich kurz.
- Ruckeln beim Wischen durch Tage oder beim Laden der Wappen.

## 5. Einschränkungen
- App-Mindestversion bleibt iOS 15 (Küchen-iPad). Die Sport-App ist `@available(iOS 16, *)`; auf iOS 15 bleibt die bisherige Sport-Ansicht. iOS-15-Regeln gelten nur noch für die Küche (Carl, 29.11.).
- Daten: ESPN (inoffiziell), HockeyWeb (HTML), Jolpica (F1). Spiele kommen weiter aus `sport/feed` (gestern bis +7 Tage).
- Claude kann nicht kompilieren; kleine, einzeln baubare Schritte.
- Edge Functions über die Supabase-Verbindung; große Dateien (z. B. `sport/index.ts`, ~38 000 Zeichen) möglichst nicht neu einspielen → Neues in die kleine Funktion `spiel`.

## 6. Ansätze (Rahmen der App)
- A: selbst gebaute Leiste in der bisherigen Hubert-Navigation – passt zu den anderen Buckets, aber kein eigener Verlauf je Reiter.
- B: Apples TabView innerhalb der Hubert-Navigation – verschachtelt sich schlecht (doppelte Titelleisten, unklare Zurück-Logik). Verworfen.
- **C: Vollbild mit echter Leiste und eigener Navigation je Reiter – gewählt (Carl, 29.11.).** Entspricht Flashscore; eigenständiger als andere Buckets, was zum Ziel passt.

## 7. Von Carl entschieden
- Rahmen C (29.11.).
- Eine Favoriten-Liste; „Spiele“ nur gefolgte Wettbewerbe; „Wettbewerbe“ zum Stöbern in allen; keine News (29.11.).
- Eishockey: nur die Selber Wölfe sind wichtig; Reihenfolge überlässt er Claude (29.11.).

## 8. Claudes Entscheidungen (korrigierbar)
- **Speicherort der Favoriten:** weiter in der Konfiguration der Sport-Karte (`follows`). Gibt es mehrere Sport-Karten, nutzen alle die Liste der ersten Sport-Karte; beim ersten Start der neuen App werden die Auswahlen aller Sport-Karten zusammengeführt (ohne Doppelte). Kein neues Datenbank-Feld.
- **Gemerkte Spiele:** neuer Favoriten-Typ `match` (Spiel-ID, Datum, Liga – damit es auch aus nicht gefolgten Wettbewerben geladen wird), automatisch entfernt 2 Tage nach dem Spiel.
- **Feineinstellungen bleiben:** Jeder Favorit behält `leagues` (in welchen Wettbewerben seine Spiele erscheinen) und `mode` („de“ = nur deutsche Vereine/Spieler). Ein Tipp auf einen Eintrag in Favoriten · Teams öffnet die bisherige `FollowEditView`. Ein Stern am Team (Spielseite) übernimmt die Wettbewerbe wie die heutige Suche; ein Stern an einem Wettbewerb nimmt die heutige Voreinstellung aus `BrowseLeagueView` (z. B. EL/ECL und ATP/WTA mit „de“). Bisherige Auswahlen wirken nach dem Umstieg unverändert.
- **Was ein „Favoriten-Spiel“ ist (wie Flashscore und wie heute `SportBucket.isFav`):** Spiele von Teams, Nationalteams, Spielern, Fahrern sowie gemerkte Spiele. Gefolgte **Ligen zählen nicht** – sie bestimmen nur, was im Reiter „Spiele“ erscheint. Favoriten · Spiele zeigt also nur die eigenen Teams; „Wettbewerbe mit Favoriten zuerst“ heißt: Wettbewerbe, in denen ein Favoriten-Spiel steckt.
- **Wappen:** neue Abfrage `spiel/teams?l=<liga>` liefert je Team-ID die Wappen-Adresse von ESPN (Zwischenspeicher 24 h); die App lädt die Bilder klein und speichert sie auf dem Gerät. HockeyWeb: im ersten Schritt prüfen, ob die Spielplan-Seiten Wappen enthalten; wenn ja, liefert `spiel/teams?l=hw/oberliga` sie ebenso.
- **HockeyWeb-Prüfung (für die Selber Wölfe):** im ersten Schritt eine Diagnose in `spiel`, die zeigt, was HockeyWeb zur Oberliga liefert (Tabelle, Tore, Wappen). Ergebnis entscheidet, was Etappe 2 für Eishockey mitnimmt.
- **Öffnen:** `BucketKind` bekommt ein Merkmal „öffnet als Vollbild-App“; Startseite und App-Symbol öffnen dann per Vollbild statt per Push. Auf iOS 15 wie bisher.
- **Live-Reiter:** zeigt laufende Spiele aus gefolgten Wettbewerben und von Favoriten.
- **Aktualisierung:** wie heute (`sport/feed`, live 30 s), Wappen einmal pro Liga und Tag.

## 9. Dem Entwickler überlassen
- Dateiaufteilung (Vorschlag: `SportApp.swift` Rahmen/Leiste, `SportList.swift` Spielliste + Tagesleiste, `SportFavorites.swift`, `SportCompetitions.swift`, `SportLogos.swift` Wappen-Speicher).
- Wie die Tagesleiste genau wischt (Seiten-TabView oder Kapseln), Abstände, Animationen im Rahmen von `hubert-apple-look`.
- Umsetzung des Vollbild-Merkmals in `HomeView`.

## 10. Erfolg
- Auf iPhone und iPad: Sport-App öffnet im Vollbild, vier Reiter, jeder behält seinen Verlauf.
- Heute/Morgen/Gestern zeigen Carls Wettbewerbe mit Wappen, gruppiert wie in Flashscore; Stern an einem Spiel landet in Favoriten.
- Selber Wölfe stehen in Favoriten → ihr Spiel erscheint unter Favoriten · Spiele.
- Die bisherigen Favoriten sind nach dem Update vollständig da.

## 11. Änderung nach dem ersten Test (Carl, 29.11.)
- **Keine Seitenleiste:** auch auf dem iPad alles untereinander, ein Tipp öffnet die Seite darüber (kein `NavigationSplitView`).
- **Reiter „Alle Spiele“ statt „Spiele“:** wie Flashscore oben ein Filter nach Sportart; gezeigt werden **alle** Wettbewerbe dieser Sportart (nicht nur gefolgte), ein Tag nach dem anderen über die Tagesleiste, gruppiert nach Wettbewerb. Favoriten-Wettbewerbe stehen oben.
- **Live:** laufende Spiele aller Wettbewerbe der gewählten Sportart.
- **Favoriten:** nur Favoriten – Teams, **Wettbewerbe** und gemerkte Spiele –, alle Tage untereinander nach Datum und Uhrzeit, je Tag nach Wettbewerb gruppiert. Damit zählen gefolgte Wettbewerbe hier mit (ersetzt die frühere Entscheidung in 8.). Umschalter „Spiele · Verwalten“.

## 12. Zweite Änderung nach Test (Carl, 29.11. nachmittags)
- **Stern = Mannschaft**, nicht einzelnes Spiel: Der Stern in der Spielzeile öffnet ein Menü „Folgen: Team A / Team B“. Gemerkte Einzelspiele (Typ `match`) werden beim Start entfernt.
- **Alle Spiele:** Filter „Alle“ (Standard) plus je Sportart.
- **Tage untereinander** statt Tagesleiste: gestern bis +7 Tage als Liste mit Tages-Überschriften, beim Öffnen springt die Liste zu „Heute“; oben „Frühere Spiele anzeigen“ lädt je Tipp einen Tag mehr (bis 7 Tage zurück, nur Mannschaftssport). Gilt für Alle Spiele, Live und Favoriten gleich.

## 13. Festgelegt nach Flashscore-Vorbild (Carl, 29.11., ersetzt 12. für „Alle Spiele“ und „Live“)
- **Alle Spiele:** Sportart per Dropdown im Titel (Standard: Sportart des ersten Favoriten; kein „Alle Sportarten“). Darunter eine wischbare Tageszeile GESTERN · HEUTE · MORGEN · Wochentag+Datum bis +7, Standard heute. Darunter erst die **Wettbewerbe** des Tages mit Anzahl (live rot / gesamt): Zeile „Alle Spiele“, dann „Meine Wettbewerbe“ und „Weitere Wettbewerbe“. Tipp öffnet die Spiele des Tages (eines Wettbewerbs bzw. alle).
- **Live:** Dropdown, keine Tageszeile, laufende Spiele direkt nach Wettbewerb.
- **Favoriten:** ohne Dropdown und Tageszeile, Tage untereinander, nur Favoriten.
- Entfallen: Sportart-Kapseln, „Alle Tage“, „Frühere Spiele anzeigen“; ältere Tage als gestern vorerst nicht (Carl: gestern bis +7).
