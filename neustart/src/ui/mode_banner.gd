## Anzeige oben in der Mitte: welcher Modus aktiv ist. Unten das aktive Werkzeug und die Tasten
## (nur im Edit-Modus). Gebäude wählt man im Baumenü.
class_name ModeBanner
extends CanvasLayer

var mode: ModeState
var tools: ToolState
var _label: Label
var _tool_label: Label


func _ready() -> void:
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(-200, 12)
	_label.size = Vector2(400, 30)
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	add_child(_label)
	# Werkzeugleiste unten über die ganze Breite, damit auch lange Namen mit Preisen Platz haben
	_tool_label = Label.new()
	_tool_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_tool_label.offset_top = -58.0
	_tool_label.offset_bottom = -10.0
	_tool_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tool_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_tool_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tool_label.add_theme_font_size_override("font_size", 15)
	_tool_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	add_child(_tool_label)
	mode.changed.connect(_refresh)
	tools.changed.connect(func(_t: String) -> void: _refresh(mode.is_edit))
	_refresh(mode.is_edit)


func _refresh(is_edit: bool) -> void:
	if is_edit:
		_label.text = "EDIT-MODUS  (Zeit steht still)"
		_label.add_theme_color_override("font_color", Color(0.95, 0.8, 0.3))
	else:
		_label.text = "LIVE-MODUS  (Zeit läuft)"
		_label.add_theme_color_override("font_color", Color(0.35, 0.9, 0.55))
	_tool_label.visible = is_edit
	var short: Dictionary = {ToolState.PLOT: "Grundstück", ToolState.BELT: "Band", ToolState.SPLITTER: "Verteiler",
			ToolState.TRACK: "Staplerweg", ToolState.FORKLIFT: "Stapler", ToolState.PIPE: "Rohr"}
	var fixed: PackedStringArray = []
	for i in ToolState.FIXED.size():
		fixed.append("%d %s" % [i + 1, short.get(ToolState.FIXED[i], ToolState.FIXED[i])])
	var hint: String = "   ".join(fixed) + "   P Blaupausen"
	if not tools.recent.is_empty():
		var rec: PackedStringArray = []
		for i in tools.recent.size():
			rec.append("%s %s" % [OS.get_keycode_string(ToolState.RECENT_KEYS[i]), tools.names[tools.recent[i]]])
		hint += "   |   zuletzt: " + "   ".join(rec)
	_tool_label.text = "Werkzeug:  [ %s ]      %s" % [tools.names.get(tools.current, tools.current), hint]
