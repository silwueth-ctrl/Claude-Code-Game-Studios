## Anzeige oben rechts: Kontostand und Gewinn pro Minute (Verkauf minus Einkauf, ohne Baukosten).
class_name MoneyHud
extends CanvasLayer

var economy: Economy
var sim: Simulation
var _balance: Label
var _profit: Label


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	box.position = Vector2(-320, 12)
	box.size = Vector2(300, 60)
	add_child(box)
	_balance = _make_label(22)
	_profit = _make_label(16)
	box.add_child(_balance)
	box.add_child(_profit)


func _process(_delta: float) -> void:
	_balance.text = "Konto: " + economy.format(economy.balance)
	_balance.add_theme_color_override("font_color",
			Color(1.0, 0.5, 0.45) if economy.balance < 0.0 else Color(0.95, 0.95, 0.9))
	var p: float = sim.profit_per_min()
	_profit.text = "Gewinn: %s%s pro Min" % ["+" if p >= 0.5 else "", economy.format(p)]
	_profit.add_theme_color_override("font_color",
			Color(0.45, 1.0, 0.55) if p >= 0.5 else (Color(1.0, 0.5, 0.45) if p <= -0.5 else Color(0.8, 0.8, 0.8)))


func _make_label(size: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(300, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	return l
