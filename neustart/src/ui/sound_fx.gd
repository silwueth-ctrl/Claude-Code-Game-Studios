## Soundeffekte (data/sounds.json): Bauen und Abreissen hören auf die Economy-Signale,
## Alarm kommt, wenn das Konto ins Minus fällt oder eine Maschine lange "Ausgang voll" ist.
## Ein Alarm zeigt oben kurz, was los ist. Nur im Live-Modus, mit Mindestabstand.
class_name SoundFx
extends Node

var economy: Economy
var sim: Simulation
var mode: ModeState
var docks: BuildingBuilder
var blocked_alarm_s: float = 15.0
var alarm_cooldown_s: float = 45.0

var _players: Dictionary = {}  # Ereignis -> AudioStreamPlayer
var _blocked_for: Dictionary = {}  # Gebäude-id -> Sekunden ununterbrochen blockiert
var _cooldown: float = 0.0
var _check: float = 0.0
var _was_negative: bool = false
var _notice: Label
var _notice_left: float = 0.0
## Zuletzt ausgelöster Alarm (für Tests und die Anzeige).
var last_alarm: String = ""


func load_text(text: String) -> void:
	var d: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not d is Dictionary:
		return
	blocked_alarm_s = float(d.get("blocked_alarm_seconds", blocked_alarm_s))
	alarm_cooldown_s = float(d.get("alarm_cooldown_seconds", alarm_cooldown_s))
	for ev: String in ["build", "demolish", "alarm"]:
		var path: String = str(d.get(ev, ""))
		if path.is_empty() or not ResourceLoader.exists(path):
			continue
		var p := AudioStreamPlayer.new()
		p.stream = load(path)
		p.volume_db = float(d.get("volume_db", 0.0))
		add_child(p)
		_players[ev] = p


func _ready() -> void:
	if economy != null:
		economy.built.connect(func(_c: float) -> void: play("build"))
		economy.refunded.connect(func(_c: float) -> void: play("demolish"))
		_was_negative = economy.balance < 0.0
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	_notice = Label.new()
	_notice.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notice.position = Vector2(-320, 74)
	_notice.size = Vector2(640, 30)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.add_theme_font_size_override("font_size", 18)
	_notice.add_theme_color_override("font_color", Color(1.0, 0.62, 0.5))
	_notice.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_notice.modulate.a = 0.0
	layer.add_child(_notice)


func play(ev: String) -> void:
	if _players.has(ev):
		(_players[ev] as AudioStreamPlayer).play()


func _process(delta: float) -> void:
	if _notice_left > 0.0:
		_notice_left -= delta
		_notice.modulate.a = clampf(_notice_left, 0.0, 1.0)
	_cooldown -= delta
	_check -= delta
	if _check > 0.0:
		return
	var step: float = 1.0 - _check
	_check = 1.0
	if mode != null and mode.is_edit:
		return
	check(step)


## Prüft Alarmgründe für einen Zeitabschnitt dt. Gibt den Alarmtext zurück oder "".
func check(dt: float) -> String:
	var reason: String = ""
	if economy != null and not economy.infinite:
		var neg: bool = economy.balance < 0.0
		if neg and not _was_negative:
			reason = "Alarm: Konto im Minus, Bauen ist gesperrt"
		_was_negative = neg
	if sim != null:
		for id: int in sim.objects:
			var o: Variant = sim.objects[id]
			if o is SimMachine and (o as SimMachine).state() == SimMachine.STATE_BLOCKED:
				_blocked_for[id] = float(_blocked_for.get(id, 0.0)) + dt
				if reason.is_empty() and _blocked_for[id] >= blocked_alarm_s:
					var name: String = docks.display_name(id) if docks != null else "Maschine"
					reason = "Alarm: %s, Ausgang voll (Ware wird nicht abgeholt)" % name
			else:
				_blocked_for.erase(id)
	if reason.is_empty() or _cooldown > 0.0:
		return ""
	_cooldown = alarm_cooldown_s
	last_alarm = reason
	play("alarm")
	if _notice != null:
		_notice.text = reason
		_notice_left = 5.0
	return reason
