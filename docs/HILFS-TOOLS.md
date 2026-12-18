# Hilfs-Tools (Überblick behalten)

Umsetzung des Konzept-Abschnitts „Hilfs-Tools (Überblick behalten)“. Alles zeigt
nur Daten und Probleme, nie einen Bau-Vorschlag.

## Klick-Überwachung und Infopanels mit Reitern
- Anklickbar: Maschinen, Docks, Palettierer/Entpacker, Rohre, Regale, Stapler,
  **neu** Förderbänder, Band-Kreuzungen, Stapler-Strecken; auf der Karte Förderanlagen,
  Fabriken, Lkw und die Stadt.
- Jedes Infopanel hat drei Reiter: **Status** (wie bisher), **Verlauf** (Liniendiagramme
  mit Hover: genauer Wert und Zeit, Zeitraum 5 min / 30 min / 2 h / Alles) und
  **Technik** (Kapazität, Takt, Puffer, Strom, nächste Stufe, Bau- und Unterhaltskosten,
  Arbeiter; Skilltree-Boni folgen mit dem Skilltree).
- Personen und Stromleitungen gibt es noch nicht, darum auch kein Panel dafür.

## Benannte Standorte
- Fabriken heissen „Fabrik N“, Förderanlagen „Förderanlage Eisenerz“ (bei gleichen
  Namen mit Nummer). Umbenennen mit ✎ (Karte, Standort-Liste, Fabrik-Statistik).
- **Standorte** (Taste L): alle Fabriken, Förderanlagen und die Stadt mit Status-Lampe
  (grün läuft, gelb beobachten, rot Engpass/Stopp, grau Edit-Modus), Kennzahl, „Hin“.

## Mini-Anzeige und Sprung-Knöpfe
- In einer Fabrik oben links: Name, Durchsatz, Auslastung, Kosten pro min und die
  wichtigste Warnung, dazu Knöpfe Statistik / Übersicht / Standorte / Kette.
- In Statistik, Standorten, Meldungen und Produktionskette springt „Hin“ bzw. „Zur Fabrik“
  direkt an die Stelle (Fabrik, Maschine, Förderanlage, Lkw, Stadt).

## Fabrik-Statistik (Taste I)
Durchsatz und Produktion über Zeit, Auslastung über Zeit, Kosten und Einnahmen der
Fabrik, Auslastung je Maschine (Kapazitätsbalken, Klick springt hin), Ausstoss pro
Produkt und die **Engpass-Historie** (von – bis, Text, Hin).

## Statistik-Menü (Taste G)
Reiter: Übersicht (Vermögen, Geld, Cashflow, Schulden, Geld-/Vermögenskurve, Netto-
Gewinn, Ringe Einnahmen/Ausgaben mit Drill-down, Warnhinweise), Produktion (Gewinn je
Standort, Fabriktabelle, Ausstoss pro Produkt → Kette, Umsatz pro Produkt), Vermögen,
Kredite, Versicherungen (noch keine), Handel (Preise Händler/Stadt), Transport
(Auslastung je Route), Stadt (Bedarf gedeckt je Ware). Im Testareal nur Übersicht,
Produktion, Handel.

## Diagramm-Prinzip
Geld und Verläufe immer als Linie, Auslastung als segmentierter Kapazitätsbalken,
Anteile als Ring, Vergleiche als Balken. Farben aus `src/ui/ui_theme.gd`
(Petrol/Türkis für Linien, Grün/Gelb/Rot für Zustand, Violett Sonderfall, Grau inaktiv).

## Meldungsliste
Neu dazu: Konto im Minus, Transport (volle Förderanlage ohne Lkw, Lkw ohne Strasse),
Stadt unversorgt (eine früher gelieferte Ware kommt 5 min nicht mehr). Sortiert nach
Schwere, Klick springt hin, Alarm je Art in den Einstellungen stummschaltbar.

## Produktionskette (Taste J)
Vollbild: Endprodukt wählen (mit Suche), ganze Rezeptkette von den Rohstoffen links bis
zum Produkt rechts. Jede Kachel: Maschine, Ist-Menge pro min, Menge je 1 Endprodukt/min,
wo es gemacht wird; Farbe grün/gelb/rot/grau. Klick springt hin.

## Karten-Overlays
Unten links auf der Karte, kombinierbar: Ressourcenfluss (Lkw-Routen mit Pfeilen in
Fahrtrichtung, Routen auf derselben Strasse nebeneinander), Probleme, Landbesitz,
Finanzen, Produktion, Nachfrage, Strom (Fabriken grün/gelb/rot nach Stromversorgung,
Leitungen gelb). Beschriftungen verschiedener Overlays sitzen ober- bzw. unterhalb
des Standorts, damit sie sich nicht verdecken.

## Technik
- `StatsHistory` (`src/sim/stats_history.gd`): Zeitreihen in drei Auflösungen
  (5 s, 1 min, 10 min). `StatsRecorder` nimmt alle 5 s Spielzeit auf
  (`factory_balance.json` → `stats`). Gespeichert werden die Summen-Reihen
  (Geld, Fabriken, Förderanlagen, Routen, Stadt, Produkte).
- Startoptionen für Bilder/Tests: `--stats=<Reiter>`, `--plotstats`, `--sites`,
  `--chain=<produkt>`, `--overlay=a,b`, `--infotab=0|1|2`, `--rename=<key>:<name>`.
