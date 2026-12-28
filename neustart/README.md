# Wirtschaftsspiel – Neustart

Neuer, sauberer Godot-4.7.2-Projektordner für den Neustart. Das Konzept bleibt `design/CONCEPT.md`. Der alte Code im Repo bleibt als Archiv.

## Öffnen und testen

- In Godot 4.7.2 „Importieren“ und `neustart/project.godot` wählen, dann F5.
- Tests: `godot --headless --path neustart -s res://tests/run_tests.gd`

## Warum `.gdignore`?

Die Datei sorgt dafür, dass das alte Projekt im Repo-Wurzelordner diesen Ordner ignoriert (sonst kollidieren Klassennamen). Öffnet man `neustart/` selbst als Projekt, funktioniert alles normal.

## Stand (Grey-Box-Kern)

1. Kamera und Raster
2. Grundstücke frei als Rechteck aufziehen (4 bis 30 Zellen pro Seite)
3. Docks (Eingang/Ausgang) am Grundstücksrand
4. Hochofen (Eisenerz → Eisen)
5. Förderbänder als Geraden, automatische Kurven
6. Soll/Ist-Anzeige mit Ampel

## Kette mit Kohle und mehr

7. Hochofen braucht Eisenerz und Kohle, eigenes Kohle-Dock
8. Stahlwerk (Eisen + Kohle -> Stahl)
9. Verteiler (teilt ein Band auf, entscheidet in der Zellmitte)
10. Speichern und Laden (Aufbau, Ware, Inhalt der Gebäude)
11. Geld (Baukosten, Einkauf am Eingang, Verkauf am Ausgang, Kontostand)
12. Unterhalt pro Gebäude und Band
13. Paletten: Spawner für Erz- und Kohle-Paletten, Entpacker, Palettierer, Abgabe;
    Verteiler als Box mit Streifenvorhang; Taste 0 für das zehnte Werkzeug
14. Bandteile im Mass-Raster: Oberkante 0.7 m, Band 1.2 m, Gestell 1.6 m, Stützbeine, 90°-Kurven
15. Entpacker als 3D-Modell (Tripo), `model` in buildings.json
16. Entpacker-Animation: Tripo zerlegt das Modell in Teile, `tools/blender/rig_entpacker.py`
    macht daraus Gehäuse + Wiege mit Animation "kippen"; die Wiege folgt dem Arbeitsfortschritt
    (`model_anim` in buildings.json). Tripo-GLB vorher mit `npx gltf-transform dequantize` entpacken.
17. Alle Assets aus Tripo (Text zu 3D, texturiert): Spawner, Entpacker, Palettierer, Hochofen, Stahlwerk,
    Abgabe, Verteiler, Waren und Paletten (`assets/models/waren/`). Maschinen enthalten keine Paletten:
    Paletten sind eigene Modelle und fahren über `model_slot` in die Maschinen (Entpacker: hinein und
    mitkippen, Palettierer: leere oder fertige Palette, Spawner: nächste Palette an der Rampe).
    Animationen mit `tools/blender/rig.py <ein.glb> <aus.glb> tools/blender/rigs/<name>.json`
    (Entpacker kippen, Palettierer schieben, Hochofen beschicken, Stahlwerk kippen), Waren mit
    `tools/blender/normalize.py`. Ware auf Bändern als Modell (`model` in products.json),
    Verteiler-Modell über `splitter_model` in belts.json.
18. Bänder schön verbunden: jede Zellseite ist offen oder hat eine Wange. Seitliche Einmündungen
    (T-Stück) und Verteiler-Ausgänge öffnen die Wange, Bänder laufen ein Stück in Gebäude und
    Verteiler hinein, offene Enden bekommen eine Umlenkrolle.

19. Alle Produkte und Maschinen aus der kanonischen Rezeptliste (Konzept) als Daten: 115 Waren
    plus Paletten, 119 Gebäude (Spawner für jeden Rohstoff, alle Maschinen Stufe 1 bis Endmontage).
    Erzeugt mit `python3 tools/data/rezepte.py` (Mengen, Zeiten, Preise sind Platzhalter).
    Ein Test prüft, dass alle 7 Referenz-Endprodukte von den Rohstoffen aus baubar sind.
20. Baumenü links unten (Kategorien, Suche, Kacheln mit Preis, Tooltip mit Rezept), Glas-Stil.
    Tasten: 1 Grundstück, 2 Förderband, 3 Verteiler, 4 bis 9 zuletzt gebaute Gebäude.
21. Debug-Konsole (F1 oder Taste links neben der 1) mit allen Befehlen aus dem Konzept:
    /spawnbox, /money, /freebuild, /clearfactory, /unlockall, /speed, /pause, /resume,
    /debugstats, /showbottlenecks, /god, /help. Zeitsteuerung oben: Pause, 1x, 2x, 4x
    (Leertaste, + und -).
22. Ausbaustufen I, II, III für alle Maschinen, Entpacker und Palettierer (data/tiers.json):
    im Edit-Modus Maus über die Maschine, Taste U. Schneller pro Stufe, kostet die Differenz,
    wird im Spielstand gespeichert.
23. Infopanel rechts: im Live-Modus Linksklick auf ein Gebäude (Ist/Soll, Auslastung, Zeitanteile
    arbeitet/wartet/Ausgang voll, Puffer, Engpass-Hinweis) oder auf freien Boden (ganze Fabrik,
    Maschinen nach Auslastung mit Ursache). Im Edit-Modus Taste I.
24. Fabriken koppeln (Logistik): Versand-Dock und Empfangs-Dock. Ein Versand-Dock koppelt sich
    selbst mit dem nächsten freien Empfangs-Dock auf einem anderen Grundstück (bis 40 Zellen),
    gestrichelte Linie zeigt die Kopplung. Ware geht ohne Fahrzeug direkt hinüber.
25. Lager: Palettenregale (Baumenü "Lager", 3 × 1 Zellen, 12 Plätze, beliebig gemischt). Ein Regal
    braucht einen Staplerweg daneben. Fabrik-Panel zeigt "X von Y Regalplätzen belegt", wartende
    Paletten, Stapler-Auslastung und den Engpass. Notausgang: "Lager an Händler verkaufen" (70 %).
26. Staplerwege (Taste 4, ziehen wie ein Band) und Stapler (Taste 5, Klick auf einen Weg). Stapler
    suchen sich selbst Aufträge: Paletten von Spawnern, Palettierern und Empfangs-Docks zu Entpackern,
    Abgabe oder Versand-Docks, sonst ins Regal, und aus dem Regal wieder zu Abnehmern. Kürzester Weg
    im Netz, warten vor besetzten Zellen, weichen aus. Werte in `data/forklifts.json`.
27. Rohrleitungen (Taste 6, ziehen wie ein Band, Achse auf 0.7 m). Flüssigkeiten (Öl, Gas, Wasser,
    Milch, Benzin, Ammoniak, Schwefelsäure, Trinkwasser) laufen nur durch Rohre, nie auf Bändern.
    Zusammenhängende Rohre bilden ein Netz mit genau einer Flüssigkeit; zwei Flüssigkeiten verbinden
    geht nicht (Vorschau rot). Neu: Flüssig-Entpacker (Palette rein, Flüssigkeit ins Rohr) und
    Flüssig-Palettierer (Rohr rein, Palette raus), beide als Tripo-Modell. Maschinen und die Abgabe
    nehmen Flüssigkeit an jeder Seite aus dem Rohr. Werte in `data/pipes.json`.
28. Blaupausen: im Edit-Modus Maus über ein Grundstück, Taste B, Namen eingeben, Enter. Taste P
    zeigt alle Blaupausen mit Grösse und Preis. "Platzieren" zeigt eine Vorschau an der Maus
    (grün passt, rot nicht), Linksklick baut eine unabhängige Kopie mit Gebäuden, Stufen, Bändern,
    Staplerwegen, Staplern und Rohren. Gespeichert in user://blaupausen.json.
29. Bandbrücken, Tooltips, Töne. Ein Band, das quer über ein anderes Band gezogen wird, wird dort
    automatisch zur Brücke (Rampe hoch, Überführung, Rampe runter; je eine freie Zelle vor und nach
    der Kreuzung). Ware unten und oben vermischt sich nicht. Höhe in `data/belts.json`, Preis
    `bridge_cost` in `data/economy.json`. Tooltips mit Mini-Grafik (Grundriss, Eingänge, Dauer,
    Ausgänge) im Baumenü und beim Verweilen der Maus über einem Gebäude. Töne für Bauen, Abreissen
    und Alarm (Konto im Minus, Maschine lange "Ausgang voll"), Werte in `data/sounds.json`,
    WAV-Dateien aus `tools/audio/sfx.py`.
30. Gesamtprüfung Phase 0: `tests/integration/end_products_test.gd` prüft, dass alle sieben
    Endprodukte (Elektroauto, Auto, Smartphone, PC, Windkraftanlage, Flugzeug, Frachtschiff) aus den
    Spawnern herstellbar sind, und lässt jede Kette mit echten Simulations-Maschinen laufen, bis das
    Endprodukt fertig ist. Konsole: `/kette <ware> [pro Min]` zeigt alle nötigen Maschinen und
    Rohstoffe, z.B. `/kette pc 1`.

Nachweise (Screenshots): `production/qa/evidence/`
