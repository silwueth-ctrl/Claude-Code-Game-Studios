# Region (Phase 1): Karte, Land, Rohstoffe, Strassen, Lkw, Stadt

Phase 1 setzt die Fabriken aus Phase 0 in eine kleine Karten-Region. Konzept:
`design/CONCEPT.md`, Abschnitt "Phase 1 – Weltkarte & Gesamt-Loop".

## Starten
- Spiel ohne Optionen starten → Startbildschirm: **Neues Spiel in der Region**,
  **Testareal (Phase 0)** oder **Spielstand laden**.
- Für Tests/Bilder: `godot --path . -- --region` (weitere Optionen oben in `src/main.gd`).

## Karte
- Die Region (`assets/data/region.json`) besteht aus Parzellen (24×24 Zellen à 2×2 m).
  Gelände pro Parzelle als Zeichen in `map`: Wiese, Wald (teurer), See, Berg, Stadt.
- **Land kaufen:** Werkzeug "Land kaufen", Klick oder Ziehen über Parzellen.
  Preis = Grundpreis × Gelände × Nähe zur Stadt. Leere Parzellen lassen sich zum
  vollen Preis zurückverkaufen.
- **Fabrikhalle bauen:** Klein oder Mittel auf eine eigene Parzelle, Gross auf 2×2
  eigene Parzellen. Blueprints lassen sich ebenso direkt auf eigenes Land setzen.
- **Fabrik betreten:** Doppelklick auf die Fabrik oder "Fabrik betreten". Drinnen
  ist alles wie im Testareal. **M** oder "◂ Karte" geht zurück.

## Rohstoffe
- Auf der Karte liegen Vorkommen (Eisenerz, Kohle, Holz, Rohöl, Wasser, Fisch …,
  Liste `deposits` in `region.json`). Parzellen mit Vorkommen kosten mehr.
- **Förderanlage:** auf eine eigene Parzelle mit Vorkommen. Sie fördert immer mit
  fester Rate (z. B. 60 Stück/min) in einen Haufen neben der Halle, bis dieser voll
  ist (12 Paletten). Abholen tun nur Lkw.

## Strassen
- **Strasse ziehen:** von Ecke zu Ecke entlang der Parzellengrenzen (kein Landverbrauch,
  fremdes Land ist erlaubt, See und Berg nicht). Preis pro Abschnitt.
- Eine Förderanlage, Fabrik oder die Stadt ist angeschlossen, wenn eine Strasse
  an ihrem Rand vorbeiführt. **Strasse abreissen** gibt den Preis zurück.

## Lkw-Routen
- In der Region sind alle Docks im Erdgeschoss **Lkw-Docks**: Eingänge geben nur
  aus, was Lkw bringen; Ausgänge sammeln, bis ein Lkw abholt.
- Route anlegen: Förderanlage oder Fabrik wählen → "Neue Lkw-Route" bzw.
  "Lkw-Route ab Ausgang N" → Ziel anklicken (Fabrik + Eingangs-Dock, oder die Stadt).
  Jede Route kauft einen Lkw; mehr Lkw mit "+ Lkw".
- Ein Lkw lädt 4 Paletten, fährt mit 50 km/h über die Strassen (kürzester Weg),
  lädt ab und fährt leer zurück. Wartet höchstens 20 s auf Ladung.
- Fehlt die Strasse, bleibt der Lkw stehen ("keine Strasse").
- Übersicht aller Routen: "Lkw-Routen" links. Klick auf einen Lkw zeigt Ladung und Ziel.

## Stadt (Talstadt)
- Die Stadt hat einen Bedarf pro Minute (Brot, Stahl, Ziegel, Benzin …, je 1000
  Einwohner). Offener Bedarf wächst bis auf 10 Minuten.
- Lieferung per Lkw = Verkauf: die Stadt nimmt bis zum offenen Bedarf und zahlt
  den festen Preis (Händlerpreis × 3). Den Rest nimmt der Lkw wieder mit.
- Stadt anklicken zeigt Bedarf, Preis, wie viel gedeckt ist und die Routen dorthin.

## Strom
- Fabriken brauchen eine **Stromleitung**. Sie läuft wie eine Strasse auf den
  Parzellengrenzen (Werkzeug "Stromleitung ziehen", 600 $ pro Abschnitt), ist aber
  ein eigenes Netz und darf neben einer Strasse liegen. Eine Fabrik ist
  angeschlossen, wenn eine Leitung ihren Rand berührt.
- Ohne Leitung stehen alle Maschinen der Fabrik still (Meldung "Strom fehlt").
- **Umspannwerk Talstadt** (Ecke unten rechts an der Stadt): erreicht ein Netz das
  Umspannwerk, wird fehlender Strom automatisch zugekauft (10 $/kWh) und
  Überschuss verkauft (6 $/kWh). Nie ein Blackout, nur Kosten.
- **Windpark** (eigene Parzelle, 25'000 $, 300 kW): speist ins Netz. Ein Netz ohne
  Umspannwerk mit zu wenig Kraftwerksleistung drosselt alle Fabriken darin
  anteilig (z. B. 60 % Tempo).
- Förderanlagen brauchen keinen Strom.
- Anzeige: Infopanel der Fabrik ("Strom angeschlossen / gedrosselt / kein Anschluss"),
  Overlay "Strom", Statistik → Handel → Energiehandel.

## Balance (Stand Dezember 2026)
- Ziel: eine einfache Kette (Rohstoff → 1–2 Maschinen → Stadt) zahlt sich bei 1×
  in etwa 50–150 Spielminuten zurück, Stahl in etwa 75 min.
- Bericht: `godot --headless -s tools/balance/region_report.gd` rechnet für jeden
  Stadtbedarf Umsatz, laufende Kosten, Investition und Amortisation aus den Daten.
- Stellschrauben in `region.json`: `city.needs`, `city.price_factor`,
  `economy.wage_per_worker_min`, `mine.cost`, `start_money`, `power`.

## Konto
- Laufende Kosten pro Minute oben neben dem Geld, Aufschlüsselung unter **Konto** (K).
- Löhne: Arbeiter je Maschine (Feld `workers`, sonst Zellen × 0,5) × Lohn.
- Unterhalt: Halle je Grösse + 0,2 % des Kaufpreises aller Einbauten pro Minute.
- Nur Fabriken im Live-Modus kosten (Edit-Modus = Zeit steht). Förderanlagen,
  Strassen, Stromleitungen, Kraftwerke und Lkw kosten immer Unterhalt.
- Stromzukauf und Stromverkauf sind eigene Posten im Konto.
- Im Minus: Zins auf die Schulden, Fabriken laufen weiter, Kaufen erst wieder im Plus.
- Alle Zahlen sind Platzhalter in `region.json`.

## Noch nicht drin
- Konkurrenz, mehrere Städte, schwankende Preise, Kraftwerke aus dem Produkt
  Windkraftanlage. Alle Zahlen sind Platzhalter.
