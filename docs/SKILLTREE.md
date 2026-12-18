# Skilltree

Konzept: "Skilltree: Maschinen verbessern". Taste **O** oder Knopf "Skills" oben.
Alle Zahlen sind Platzhalter in `assets/data/skills.json`.

**Ein grosser zusammenhängender Baum** (Ziehen = verschieben, Mausrad = zoomen, "Alles zeigen"):

- Mitte → ein Knoten pro Maschinen-Kategorie (8) und ein Knoten "Transport" → darunter alle 84 Maschinen, nach Produktionsstufe verzweigt (Eltern: eine Maschine niedrigerer Stufe, deren Ausgabe sie braucht, sonst die mit den wenigsten Kindern) → Transport: Lkw, Güterzug, Stapler.
- Um jeden Knoten sitzen kleine Kreise: Geschwindigkeit, Kapazität (Puffer), Effizienz (Strom), Baukosten. Fahrzeuge: Tempo, Ladekapazität, Ladezeit, Preis. Stapler: Tempo, Hubzeit. Jeder Kreis hat 3 Stufen.
- **Freischalten**: Ein Knoten kostet 1 Punkt und geht nur neben einem schon freigeschalteten Knoten. Danach kostet jede Stufe eines Kreises 1 Punkt.
- Kategorie-Kreise wirken auf alle Maschinen der Kategorie, Maschinen-Kreise nur auf diese Maschine. Beides wirkt zusammen (malgenommen).
- **Level** kommt aus dem Gesamtumsatz (Verkauf Stadt, Händler, Strom; im Testareal der Händlererlös): Level 2 ab 15'000 $, jede Stufe ×1,18, höchstens Level 60, ein Punkt pro Level. Bonuspunkte: Konsole `/skillpunkte <n>`.
- **Zurücksetzen** kostet 2000 $ pro ausgegebenem Punkt.
- Die Boni wirken sofort auch auf schon gebaute Maschinen, Lkw, Züge und Stapler; das Infopanel zeigt sie ("Skilltree"-Zeile, Takt, Puffer, Strom).
- Technik: `SkillTree` (`src/sim/skill_tree.gd`, baut Baum und Kreis-Layout aus den Maschinendaten) hängt an `DataRegistry.skills`; die Simulation fragt `mult(knoten, stat)` bzw. `machine_mult(maschine, stat)`. Speicherstand: Schlüssel `skills`. Oberfläche: `src/ui/skill_panel.gd`.
- Nicht gebaut: Meilenstein-Bonuspunkte, Regalplätze, Stufen-Voraussetzungen zwischen den Kreisen (der Baum selbst sperrt).
- Test: `tests/unit/sim/skill_tree_test.gd`. Bilder: `production/qa/evidence/skilltree/`.
