## Kleiner Hilfe-Text oben links mit der Kamera-Steuerung. H blendet ihn aus und ein.
class_name ControlsHelp
extends CanvasLayer

const HELP_TEXT: String = """Kamera
Mausrad: zoomen
Mitteltaste ziehen: drehen und neigen
Rechtsklick ziehen: verschieben
WASD / Pfeile: verschieben
Q / E: drehen
H: Hilfe aus/ein

Bauen (nur im Edit-Modus)
Tab: Edit / Live wechseln
Baumenü links unten: Kategorie wählen oder suchen, Kachel anklicken
1 Grundstück, 2 Förderband, 3 Verteiler, 4 Staplerweg, 5 Stapler,
6 Rohrleitung, 7 bis 0 zuletzt gebaute Gebäude
Grundstück: Linksklick halten und ziehen (Esc bricht ab)
Spawner (Rohstoff-Paletten) und Abgabe: Linksklick am Rand eines Grundstücks
Entpacker, Palettierer, Maschinen: Linksklick im Grundstück, R dreht
   Entpacker: Palette hinten rein, Ware vorne raus
   Palettierer: Ware hinten rein (10 gleiche = 1 Palette), Palette vorne raus
Förderband: ziehen = Gerade, am Bandende ansetzen = Kurve
   Quer über ein anderes Band ziehen = Bandbrücke (Rampe davor und danach braucht je eine freie Zelle)
   einzelner Klick baut ein Stück, R dreht es
Verteiler (Box mit Vorhängen): Klick auf ein Band, teilt nach vorne, links, rechts auf
Lager: Palettenregale (Baumenü "Lager") brauchen Staplerwege daneben.
   Staplerweg: ziehen wie ein Band, Stapler: Klick auf einen Weg.
   Stapler holen Paletten von Spawnern, Palettierern und Empfangs-Docks ab und
   bringen sie zu Entpackern, Abgabe oder Versand-Docks, sonst ins Regal.
Flüssigkeiten (Öl, Gas, Wasser, Milch ...) nur durch Rohre: Rohrleitung ziehen wie ein Band.
   Flüssig-Entpacker speist Paletten ins Rohr, Maschinen am Rohr nehmen und geben
   Flüssigkeit, Flüssig-Palettierer füllt Paletten. Ein Rohrnetz führt nur eine Flüssigkeit.
Blaupausen: B über einem Grundstück speichert die Fabrik, P zeigt alle Blaupausen.
   Platzieren: Linksklick baut eine unabhängige Kopie, Rechtsklick oder Esc bricht ab.
U über einer Maschine: eine Stufe aufrüsten (I, II, III = schneller)
Rechtsklick oder Entf: abreissen (Gebäude zuerst, dann Grundstück)

Geld
Bauen kostet Geld (Preise im Baumenü), Abreissen gibt es zurück
Spawner kaufen Paletten ein, die Abgabe verkauft alles (auch Paletten)
Gebäude und Bänder kosten Unterhalt pro Minute (nur im Live-Modus)
Rot = zu wenig Geld. Im Minus läuft alles weiter, nur bauen geht nicht

Infos
Live-Modus: Linksklick auf ein Gebäude = Maschinen-Panel, auf freien Boden = Fabrik-Panel
Edit-Modus: Taste I über dem Gebäude. Esc schliesst

Zeit (nur im Live-Modus)
Leertaste: Pause, + / -: schneller / langsamer (1x, 2x, 4x)

Debug-Konsole
F1 oder Taste links neben der 1: öffnen und schliessen, /help zeigt alle Befehle

Spielstand
Speichert automatisch und beim Schliessen
Strg+S: jetzt speichern
Strg+N: neue leere Karte (alter Stand wird gesichert)"""

var _label: Label


func _ready() -> void:
	_label = Label.new()
	_label.text = HELP_TEXT
	_label.position = Vector2(16, 12)
	_label.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	add_child(_label)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == KEY_H:
		_label.visible = not _label.visible
