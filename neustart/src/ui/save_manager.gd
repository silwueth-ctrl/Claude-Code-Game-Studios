## Speichern und Laden (Aufbau, Ware auf Bändern, Inhalt der Maschinen und Docks):
## lädt beim Start den letzten Spielstand, speichert automatisch
## alle paar Sekunden und beim Schliessen. Strg+S speichert sofort, Strg+N fängt mit
## einer leeren Karte an (der alte Stand wird vorher als Sicherung abgelegt).
## Zeigt kurz eine Meldung unten in der Mitte.
class_name SaveManager
extends CanvasLayer

var plot_builder: PlotBuilder
var building_builder: BuildingBuilder
var belt_builder: BeltBuilder
var track_builder: TrackBuilder
var pipe_builder: PipeBuilder
var economy: Economy
var file: String = "user://spielstand.json"
var backup_file: String = "user://spielstand_vorher.json"
var autosave_s: float = 30.0

var _label: Label
var _since_save: float = 0.0
var _toast_left: float = 0.0


## Liest Speicherort und Intervall aus data/save.json.
func load_config(text: String) -> void:
	var d: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if d is Dictionary:
		file = str(d.get("file", file))
		backup_file = str(d.get("backup_file", backup_file))
		autosave_s = maxf(float(d.get("autosave_seconds", autosave_s)), 5.0)


func _ready() -> void:
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(-300, -80)
	_label.size = Vector2(600, 30)
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_label.modulate.a = 0.0
	add_child(_label)
	get_tree().set_auto_accept_quit(false)  # erst speichern, dann schliessen
	load_game.call_deferred()


func _process(delta: float) -> void:
	_since_save += delta
	if _since_save >= autosave_s:
		save_game(false)
	if _toast_left > 0.0:
		_toast_left -= delta
		_label.modulate.a = clampf(_toast_left, 0.0, 1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game(false)
		get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not key.ctrl_pressed:
		return
	if key.physical_keycode == KEY_S:
		save_game(true)
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_N:
		new_game()
		get_viewport().set_input_as_handled()


## Schreibt den Spielstand. show = Meldung anzeigen.
func save_game(show: bool) -> bool:
	_since_save = 0.0
	var d: Dictionary = SaveGame.to_dict(plot_builder.grid, building_builder.buildings, belt_builder.belts,
			building_builder.sim.objects, economy)
	if track_builder != null:
		d["forklifts"] = track_builder.forklifts.get_state()
	if pipe_builder != null:
		d["pipes"] = pipe_builder.pipes.get_state()
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f == null:
		_toast("Speichern fehlgeschlagen")
		return false
	f.store_string(JSON.stringify(d))
	f.close()
	if show:
		_toast("Gespeichert")
	return true


## Lädt den Spielstand, falls es einen gibt. Die aktuelle Karte wird vorher geleert.
func load_game() -> bool:
	if not FileAccess.file_exists(file):
		return false
	var s: Dictionary = SaveGame.parse(FileAccess.get_file_as_string(file))
	if s.is_empty():
		_toast("Spielstand ungültig, starte leer")
		return false
	_clear()
	for r: Rect2i in s["plots"]:
		plot_builder.place_plot(r)
	for b: Dictionary in s["buildings"]:
		var rect: Rect2i = b["rect"]
		var plot_id: int = plot_builder.grid.plot_at(rect.position)
		if plot_id >= 0 and building_builder.buildings.can_place(rect, plot_builder.grid.get_rect(plot_id)):
			var id: int = building_builder.add_building(b["type"], rect, plot_id, b["dir"])
			building_builder.apply_tier(id, int(b.get("tier", 1)))
			var o: Variant = building_builder.sim.objects.get(id)
			if o != null and not (b["state"] as Dictionary).is_empty():
				o.set_state(b["state"])
	var belts: Array = []
	for e: Dictionary in s["belts"]:
		if plot_builder.grid.plot_at(e["cell"]) >= 0 and building_builder.buildings.building_at(e["cell"]) < 0:
			belts.append(e)
	belt_builder.restore(belts)
	if track_builder != null:
		track_builder.restore(s.get("forklifts", {}))
	if pipe_builder != null:
		pipe_builder.restore(s.get("pipes", {}))
	if s.has("money"):
		economy.set_balance(s["money"])
		economy.operating_total = s["operating"]
	else:
		economy.reset()  # alter Spielstand ohne Geld: Startgeld
	_toast("Spielstand geladen")
	return true


## Leere Karte. Der bisherige Stand wird vorher als Sicherung gespeichert.
func new_game() -> void:
	if FileAccess.file_exists(file):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(file), ProjectSettings.globalize_path(backup_file))
	_clear()
	economy.reset()
	save_game(false)
	_toast("Neue Karte (alter Stand gesichert)")


func _clear() -> void:
	for id: int in plot_builder.grid.ids():
		plot_builder.remove_plot(id)


func _toast(text: String) -> void:
	_label.text = text
	_toast_left = 2.5
