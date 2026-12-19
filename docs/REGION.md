# Region (Phase 1 und 2): Karte, Land, Rohstoffe, Strassen, Lkw, Städte

Phase 1 setzt die Fabriken aus Phase 0 in eine kleine Karten-Region. Konzept:
`design/CONCEPT.md`, Abschnitt "Phase 1 – Weltkarte & Gesamt-Loop".

## Starten
- Spiel ohne Optionen starten → Startbildschirm: **Neues Spiel in der Region**,
  **Testareal (Phase 0)** oder **Spielstand laden**.
- Für Tests/Bilder: `godot --path . -- --region` (weitere Optionen oben in `src/main.gd`).

## Karte
- Die Region (`assets/data/region.json`, 30×20 Parzellen) besteht aus Parzellen (24×24 Zellen à 2×2 m).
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

## Gleise und Züge (Phase 2)
- **Gleis ziehen / abreissen:** wie Strassen von Ecke zu Ecke entlang der Parzellengrenzen
  (6'000 $ pro Abschnitt, Unterhalt 1 $/min), nicht an See oder Berg. Gleise sind ein
  eigenes Netz und liegen neben der Strasse (auf der anderen Seite als Stromleitungen).
- Förderanlage, Fabrik oder Stadt hat **Gleisanschluss**, wenn ein Gleis ihren Rand
  berührt. Das Infopanel zeigt es unter "Gleis".
- **Zugroute:** wie die Lkw-Route ("Neue Zugroute von hier" bei Förderanlage oder
  Ausgangs-Dock, Ziel anklicken), aber nur über Gleise. Ein Güterzug lädt 24 Paletten
  (Lkw 4), fährt 90 km/h (Lkw 50), kostet 90'000 $ (Lkw 12'000 $) plus 12 $/min Unterhalt
  und 2 Arbeiter. Er lohnt sich bei viel Fracht und langen Wegen. Mehr Züge mit "+ Zug".
- Eine Route hat entweder Lkw oder Züge (`mode` "lkw" oder "zug"); dieselbe Verbindung
  darf es einmal als Lkw- und einmal als Zugroute geben.
- Auf der Karte fährt der Zug sichtbar auf dem Gleis (Lok und drei Waggons), anklickbar
  wie ein Lkw. In "Vermögen" zählen Gleise und Züge als eigene Posten.
- Zahlen in `region.json` unter `rail` (Platzhalter). Ohne den Eintrag `rail.train`
  gibt es keine Züge.
- Noch nicht drin: Flugzeuge, Zugbahnhöfe als eigene Gebäude (jedes Gebäude am Gleis
  ist schon eine Haltestelle), Fahrpläne.

## Automatischer Routenplaner (Phase 2)
- Förderanlage oder Ausgangs-Dock wählen → **"Automatische Route …"**, dann Ziel anklicken
  (Fabrik + Eingangs-Dock oder Stadt). Es wird noch nichts gebaut.
- Das Spiel macht pro Fahrzeugart (Lkw, Zug) einen **Plan**: kürzester Weg (kürzeste Fahrzeit),
  bei gleicher Länge der mit den meisten vorhandenen Abschnitten. Es zeigt Fahrzeit, wie viele
  Strassen- bzw. Gleisabschnitte **fehlen** (grün auf der Karte) mit Preis, Fahrzeugzahl (nach der
  Rate der Quelle, höchstens `planner.max_vehicles`) und die Gesamtkosten. Der schnellste Plan steht oben.
- Anpassen vor dem Bestätigen: Plan wählen, Fahrzeuge mit − / +. "Bauen und kaufen" baut die
  fehlenden Abschnitte, kauft die Fahrzeuge und legt die Route an; zu wenig Geld = nichts passiert.
  Abbrechen mit "Abbrechen", Esc oder Rechtsklick.
- Code: `src/sim/route_planner.gd` (`plan_all`, `plan`, `apply`), Test `tests/unit/sim/route_planner_test.gd`.
- Umsteigen Lkw ↔ Zug: siehe nächster Abschnitt. Noch nicht: mehr als ein Umsteigen pro Route, Flugzeuge.

## Umladestelle: Umsteigen zwischen Lkw und Zug (Phase 2)
- **Bauen:** Werkzeug "Umladestelle" (40'000 $, 3 Arbeiter, 10 $/min) auf eine eigene freie Parzelle.
  Sie braucht Strasse **und** Gleis an ihrem Rand (Infopanel zeigt beides). Abreissen gibt den Preis
  zurück, Routen dorthin werden mit entfernt. Zahlen: `region.json` → `hub`.
- **Hof:** Fahrzeuge laden hier ab, die nächste Route lädt wieder auf. Platz 40 Paletten; ist er voll,
  wartet das anliefernde Fahrzeug. Die Umladestelle erzeugt nichts und kauft nichts.
- **Von Hand:** Route Förderanlage/Dock → Umladestelle (Lkw oder Zug), dann Umladestelle → Fabrik/Stadt
  mit der anderen Fahrzeugart ("Neue Lkw-Route von hier" im Infopanel der Umladestelle).
  Die Quellrate der zweiten Route ist, was die ersten anliefern.
- **Automatisch:** Der Routenplaner zeigt zusätzlich bis zu zwei **Umsteigepläne** (Lkw → Zug oder
  Zug → Lkw) über jede vorhandene Umladestelle und über eine neue auf der eigenen freien Parzelle mit dem
  kleinsten Umweg (Kosten der Umladestelle sind im Plan). Fahrzeit = beide Abschnitte plus Ab- und Aufladen.
  Existiert ein Abschnitt als Route schon, kauft der Plan dafür keine Fahrzeuge. Fahrzeugzahl pro
  Abschnitt nach der Quellrate; − / + gibt es für Umsteigepläne noch nicht. Ohne eigenes freies Land und
  ohne Umladestelle gibt es keinen Umsteigeplan.
- Code: `src/sim/sim_hub.gd`, Endpunkt `{"kind": "hub", "parcel"}` in `truck_fleet.gd`,
  `RoutePlanner.plan_multi`, Test `tests/unit/sim/hub_test.gd`. Bilder: `production/qa/evidence/phase2-umsteigen/`.

## Scouts und Ressourcenfindung (Phase 2)
- Vorkommen sind **unbekannt**, bis ein Scout daran vorbeifliegt: nicht sichtbar, kein Preisaufschlag,
  keine Förderanlage möglich. Nur Vorkommen nahe der ersten Stadt (`scout.start_known_radius_parcels`)
  sind von Anfang an bekannt. Die Zahl der gefundenen steht unter "Erkundung" links.
- **Scout kaufen** (20'000 $, höchstens 4), dann Werkzeug **Scout losschicken** und eine Parzelle anklicken
  (1'500 $ pro Einsatz). Der Scout fliegt gerade (über jedes Gelände, 150 km/h) hin und zur ersten Stadt
  zurück und findet alles im Umkreis von 1,5 Parzellen um seinen Weg (türkiser Ring auf der Karte).
  Meldung "Scout fand …" bei jedem Fund. Ein Scout im Einsatz lässt sich nicht umleiten. ✕ verkauft ihn (halber Preis).
- Lohn und Unterhalt laufen wie bei Fahrzeugen. Zahlen in `region.json` unter `scout`; fehlt der Eintrag,
  sind alle Vorkommen bekannt. Alte Spielstände ohne Scouts: alles bekannt.
- Code: `src/sim/scout_fleet.gd`, `RegionMap.known` / `is_known` / `reveal*`, Test `tests/unit/sim/scout_test.gd`.
  Tests und `--region` auf der Kommandozeile machen alle Vorkommen bekannt (`reveal_all`); `--scouts` lässt sie
  verborgen, `--scout=x,y` kauft einen Scout und schickt ihn.
- Noch nicht: Scouts mit Gebiet statt Punkt, Autopatrouille, Qualität/Menge der Vorkommen erst beim Fund sichtbar.

## Städte (Phase 2)
- Die Karte (30×20 Parzellen) hat drei Städte: **Talstadt** (12'000 Einwohner),
  **Ostheim** (8'000, will viel Fisch, Benzin, Glas, Zement) und **Bergheim**
  (5'000, will Stahl und Stahlbleche, zahlt mehr). Eine Stadt sind zusammenhängende
  Parzellen mit dem Zeichen `S`, Reihenfolge der Städte = Lesereihenfolge auf der Karte.
- Jede Stadt hat einen Bedarf pro Minute (je 1000 Einwohner). Offener Bedarf wächst
  bis auf 10 Minuten.
- Lieferung per Lkw = Verkauf: die Stadt nimmt bis zum offenen Bedarf und zahlt
  den festen Preis (Händlerpreis × Preisfaktor der Stadt). Den Rest nimmt der Lkw wieder mit.
- **Wachstum:** sind mindestens die Hälfte der Waren zur Hälfte gedeckt (letzte
  5 Minuten), wächst die Stadt um 1 % pro Minute, höchstens auf das 3-fache der Start-
  bevölkerung. Der Bedarf wächst mit. Schrumpfen gibt es noch nicht.
- **Sonderaufträge:** etwa alle 25 Minuten wünscht sich eine Stadt 20 Minuten Bedarf
  einer Ware auf einmal, Bonus ×1,5 auf den Preis, 30 Minuten Zeit. Lieferungen
  gehen zuerst in den Auftrag, der Rest in den normalen Bedarf. Verpasst: kein Bonus,
  keine Strafe.
- Stadt anklicken zeigt Bedarf, Preis, Wachstum, Sonderauftrag und die Routen dorthin.
  Statistik → Stadt zeigt alle Städte, Karten-Overlays "Nachfrage" und "Finanzen"
  zeigen sie einzeln. Routen enden bei einer bestimmten Stadt (`{"kind": "city", "id"}`).
- Alle Zahlen in `region.json`: `city` ist die Vorgabe für alle, `cities` überschreibt
  pro Stadt (Name, Bevölkerung, Preisfaktor, Bedarf); `city.growth`, `city.orders`.

## Kapitalmarkt (Phase 2): Bank & Börse
- Fenster **Bank & Börse** (Taste **N** oder Knopf unten links), fünf Reiter. Code `src/sim/capital_market.gd`,
  Fenster `src/ui/capital_panel.gd`, Zahlen in `region.json` unter `capital` (Platzhalter), Test `tests/unit/sim/capital_market_test.gd`.
- **Kredite:** Rahmen = 50 % von allem, was man besitzt (mindestens 100'000, höchstens 2 Mio.). Zins pro Minute
  0,03 % plus bis 0,03 % je nach genutztem Rahmen, fest beim Aufnehmen. Rückzahlung in gleichen Raten über 120 Minuten,
  früher tilgen (ganz oder 10'000) kostet nichts. Reicht das Geld nicht, rutscht das Konto ins Minus (Überziehungszins, kein Bankrott).
- **Staatsanleihen:** Geld parken, 0,02 % pro Minute, kein Kursrisiko, zum Nennwert jederzeit verkäuflich.
- **Aktien:** sechs NPC-Firmen. Kurs = Grundkurs mit Wachstum × Leistung der Firma (langsam schwankend) × Marktstimmung
  (alle Firmen, je nach Beta). Gleicher Seed = gleiche Kurse. Dividende alle 10 Minuten, wächst mit der Leistung.
  1 % Gebühr pro Kauf und Verkauf, höchstens 40 % einer Firma. Kurse und Bestände werden gespeichert.
- Vermögen zählt Anleihen und Aktien dazu und zieht Kredite ab. Konto zeigt Kreditzinsen, Erträge und Gebühren,
  Statistik → Kredite und Vermögen haben Verlauf.
- Für Bilder: `--bank=loan:100000,bond:50000,stock:nordstahl:200,ipo:2000,insure:feuer,takeover:<id>` und `--capital=0..4`.
- **Börsengang** (Reiter): ab 300'000 Vermögen die eigene Firma (10'000 Aktien) teilweise verkaufen, höchstens 75 %.
  Kurs = Vermögen geteilt durch Aktien, mit Marktstimmung. 3 % Gebühr beim Verkauf, 1 % beim Rückkauf. Aktionäre bekommen
  0,04 % des Werts ihrer Aktien pro Minute (Konto: "Dividenden an Aktionäre"). Hältst du unter 50 %, schrumpft der
  Kreditrahmen auf 70 % (Kontrollverlust). Keine feindliche Übernahme, Rückkauf geht immer.
- **Beteiligung und Übernahme** (im Reiter Aktien): ab 20 % einer NPC-Firma Dividende ×1,25. Mit Beteiligung kann man
  alle übrigen Aktien kaufen (Kurs plus 30 %, 2 % Gebühr): die Firma wird Tochter, zahlt den vollen Gewinn (Dividende ×4),
  zählt zum Vermögen und wird nicht mehr gehandelt. Eigene Fabriken kommen dadurch nicht dazu, nur Gewinn.
- **Versicherungen** (Reiter, `src/sim/insurance.gd`): Brand (Hallen, Anlagen, Förderanlagen), Lieferkette (Lkw, Züge, Strassen,
  Gleise, Umladestellen), Sturm (Strom). Schäden treffen zufällig (alle 70 bis 120 Minuten im Schnitt, nach 10 ruhigen
  Minuten), 3 bis 12 % des Werts, höchstens 150'000 $, nie die ganze Firma. Police zahlt den Schaden minus Selbstbehalt
  (10 bis 15 %), Prämie pro Minute auf den versicherten Wert. Meldung als Toast, Liste der Schadensfälle im Reiter.
  Konto: "Versicherungsprämien", "Schäden", "Versicherungsleistung". Alle Zahlen Platzhalter in `region.json` `capital`.
- Noch nicht: Beteiligung an einzelnen Fabriken/Minen, Rohstoff-Terminmarkt, Immobilien-Investments, Kursmeldungen.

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
- Konkurrenz, schwankende Warenpreise, Schrumpfen von Städten, Umspannwerk nur bei Talstadt, Kraftwerke aus dem Produkt
  Windkraftanlage. Alle Zahlen sind Platzhalter.

## Zoom und Detailstufen

- Mausrad zoomt zum Mauszeiger hin (der Punkt unter dem Zeiger bleibt dort).
- Auf der Karte über einer eigenen Fabrik weit genug hineinzoomen: die Kamera fliegt weich in die Fabrik. Aus der Fabrik herauszoomen: zurück auf die Karte. Die Schwellen liegen mit Abstand auseinander (`ZoomLod.ENTER_FACTOR` 1,7, `LEAVE_FACTOR` 2,4), damit es nicht hin- und herspringt. Taste M fliegt jetzt auch statt zu springen.
- Karten-Beschriftungen blenden aus, wenn die Kamera sehr weit weg ist (`ZoomLod.label_alpha`).
- Logik: `src/view/zoom_lod.gd`, Kamerafahrt `CameraRig.fly_to`, Test `tests/unit/view/zoom_lod_test.gd`. Bildoption: `--wheel=<n>`.
- Noch offen: eine eigene Planetenebene (Ebene 1) und Personen beim Hineinzoomen.

## Personen beim Hineinzoomen

Nur Darstellung der Zahlen (Konzept: Zoom/LOD), keine eigene Simulation. Werte in `factory_balance.json` unter `people`.

- **Fabrik:** pro Maschine werden so viele Arbeiter gezeigt wie `Economy.machine_workers` sagt, höchstens `max_per_machine` (Deckel, echte Zahl steht im Infopanel). Sie stehen auf freien Zellen neben der Maschine und schauen zu ihr; bei laufender Maschine wippen sie leicht. Die Plätze sind per Seed fest (`PeopleLayout.station_cells`), die Belegschaft sieht beim erneuten Reinzoomen gleich aus. Sichtbar ab Kamera-Abstand `show_distance_plot` bzw. dem Fabrik-Ansichtsabstand.
- **Stadt:** Passanten (`city_per_1000` je 1000 Einwohner, min/max) gehen auf den Gassen zwischen den Häusern hin und her. Sichtbar auf der Karte ab Abstand `show_distance_city`.
- Code: `src/sim/people_layout.gd` (rein), `src/view/people_view.gd`, Test `tests/unit/view/people_test.gd`. Bildoption `--pitch=<grad>`.
