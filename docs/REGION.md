# Region (Phase 1) – Stand Schritt 1: Karte, Land, Konto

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

## Konto
- Laufende Kosten pro Minute oben neben dem Geld, Aufschlüsselung unter **Konto** (K).
- Löhne: Arbeiter je Maschine (Feld `workers`, sonst Zellen × 0,5) × Lohn.
- Unterhalt: Halle je Grösse + 0,2 % des Kaufpreises aller Einbauten pro Minute.
- Nur Fabriken im Live-Modus kosten (Edit-Modus = Zeit steht).
- Im Minus: Zins auf die Schulden, Fabriken laufen weiter, Kaufen erst wieder im Plus.
- Alle Zahlen sind Platzhalter in `region.json`.

## Noch nicht drin (folgende Schritte)
2. Rohstoffvorkommen mit Förderanlage, Strassen
3. Lkw-Routen von Hand (bis dahin liefern Eingangs-Docks wie im Testareal)
4. Stadt mit Grundbedarf, Lieferung = Verkauf
