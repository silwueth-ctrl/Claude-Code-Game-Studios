---
name: modell-bauen
description: Eigene 3D-Modelle fuer das Spiel bauen oder ueberarbeiten (Maschinen, Fahrzeuge, Gebaeudeteile, Deko) mit Stilregeln, Selbstpruefung und Freigabe. Immer benutzen, bevor ein .glb in tools/blender/ entsteht oder geaendert wird.
---

# Modell bauen

Ziel: Modelle, die wie die Stil-Referenzen aussehen (Projektdateien
`wirtschaftsspiel/stil-referenz/`) und zueinander passen. Die Referenzen sind nur
Vorbild fuer den Stil, nie Vorlage zum Nachbauen einzelner Modelle.

Gebaut wird mit `tools/blender/kit.py` und `build_factory_models.py`.

## Stilregeln

1. **Silhouette zuerst.** Jede Maschine ist als schwarzer Umriss erkennbar. Ein
   grosses Hauptteil (mind. die halbe Hoehe), 2 bis 4 Nebenteile, dann Details.
2. **3 Merkmale.** Vor dem Bauen aufschreiben, woran man die echte Maschine
   erkennt (Hochofen: bauchiger Schacht, schraege Beschickung, Abstich mit Glut).
3. **Hell und klar.** Pro Maschine eine Hauptfarbe (kraeftig), zwei neutrale
   helle Toene, ein Akzent. Dunkel nur fuer Raeder, Oeffnungen, kleine Teile.
4. **Dick statt fein.** Nichts Sichtbares duenner als 8 cm. Gelaender, Rohre und
   Leitern kraeftig, lieber wenige als viele.
5. **Von oben schoen.** Das Spiel schaut schraeg von oben: Dach und Oberseiten
   brauchen eigene Formen (Deckel, Luefter, Stutzen), keine leeren Flaechen.
6. **Fasen ueberall,** flache Farben, keine Texturen.
7. **Massstab.** Arbeiter 1.8 m, eine Zelle 2 m. Tueren, Gelaender, Pulte passen
   zum Arbeiter.

## Ablauf je Modell

1. **Steckbrief:** 3 Merkmale, Grundflaeche, Hoehe, Ein- und Ausgang, Farben.
2. **Grobform** nur aus grossen Teilen. Rendern, Umriss pruefen.
3. **Details** nach den Stilregeln.
4. **Technik pruefen:**
   `blender --background --factory-startup --python tools/blender/check_models.py -- <name>`
   (schwebende, durchstossende, versteckte Teile, Grundflaeche).
5. **Stil messen:**
   `python .claude/skills/modell-bauen/check_style.py --root . assets/models/maschinen/<name>.glb`
6. **Pruefbild** (Blender, immer gleich): Spielkamera schraeg von oben, weiches
   Licht mit Umgebungsschatten, ein 1.8-m-Arbeiter daneben. Vier Felder: gross,
   in Spielgroesse (ca. 150 Pixel hoch), neben zwei fertigen Nachbarmaschinen,
   neben der alten Version.
7. **Fremde Augen:** Ein neuer Subagent bekommt nur das Pruefbild, passende
   Referenzbilder und die Bewertung unten, nicht den Code und nicht die eigene
   Meinung. Er nennt Noten und die drei groessten Maengel.
8. Nachbessern und ab 4 wiederholen, hoechstens 3 Runden. Reicht es dann nicht,
   dem Nutzer Bild und offene Maengel zeigen statt weiterzubasteln.
9. **Im Spiel ansehen:** Screenshot aus Godot. Er zaehlt, nicht das Blender-Bild.

## Bewertung (1 bis 5, bestanden ab 4 in jedem Punkt)

| Punkt | Frage |
|---|---|
| Erkennbar | Weiss man in Spielgroesse, was es ist? |
| Form | Klare Silhouette, gute Proportionen, keine langweiligen Kisten? |
| Farbe | Hell, klar, wenige Farben, Blick geht aufs Wichtige? |
| Details | Genug, aber in Spielgroesse kein Flimmern? |
| Passt dazu | Gleiche Familie wie Nachbarn und Referenzen? |

## Freigaben

- **Zuerst ein Musterstueck** (Hochofen). Der Nutzer entscheidet, ob es schoen
  ist. Erst sein Ja macht es zum Massstab fuer alle anderen; Regeln und
  Grenzwerte werden danach angepasst.
- Dann in Gruppen von 5 bis 8, je Gruppe ein Vergleichsbild zeigen.
- Alte Modelle erst ersetzen, wenn die Gruppe freigegeben ist.
