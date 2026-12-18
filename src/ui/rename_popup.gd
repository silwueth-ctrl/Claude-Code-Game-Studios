class_name RenamePopup
extends PanelContainer
## Small centred box to rename a factory or Förderanlage (concept
## "Fabriken als benannte Einheiten"). Emits [signal confirmed]; the game
## does the renaming.

signal confirmed(site_key: String, new_name: String)

var _key := ""
var _edit: LineEdit
var _title: Label


func _init() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(340, 0)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	UiTheme.decorate(self)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 16)
	v.add_child(_title)
	_edit = LineEdit.new()
	_edit.max_length = 32
	_edit.text_submitted.connect(func(_t: String) -> void: _ok())
	v.add_child(_edit)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(h)
	var cancel := Button.new()
	cancel.text = "Abbrechen"
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.pressed.connect(close)
	h.add_child(cancel)
	var ok := Button.new()
	ok.text = "Umbenennen"
	ok.focus_mode = Control.FOCUS_NONE
	ok.pressed.connect(_ok)
	h.add_child(ok)


## Opens the box for [param key] with [param current] as the start text.
func open(key: String, current: String) -> void:
	_key = key
	_title.text = "„%s“ umbenennen" % current
	_edit.text = current
	visible = true
	_edit.grab_focus()
	_edit.select_all()


func close() -> void:
	visible = false
	_edit.release_focus()


func is_open() -> bool:
	return visible


func _ok() -> void:
	confirmed.emit(_key, _edit.text)
	close()
