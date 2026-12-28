## Anzeige oben rechts: Kontostand, Gewinn pro Minute (Verkauf minus Einkauf und Unterhalt,
## ohne Baukosten) und die laufenden Kosten.
## Der Gewinn wird nur alle paar Sekunden neu berechnet und gerundet, damit er nicht herumspringt.
class_name MoneyHud
extends CanvasLayer

var economy: Economy
var sim: Simulation
var _balance: Label
var _profit: Label
var _upkeep: Label
var _profit_value: float = 0.0
var _profit_timer: float = 0.0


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
	_upkeep = _make_label(14)
	_upkeep.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	box.add_child(_upkeep)


func _process(delta: float) -> void:
	_balance.text = "Konto: unbegrenzt" if economy.infinite else "Konto: " + economy.format(economy.balance)
	_balance.add_theme_color_override("font_color",
			Color(1.0, 0.5, 0.45) if economy.balance < 0.0 else Color(0.95, 0.95, 0.9))
	_profit_timer -= delta
	if _profit_timer <= 0.0:
		_profit_timer = economy.profit_display_s
		_profit_value = economy.round_profit(sim.profit_per_min())
	_upkeep.text = "Unterhalt: %s pro Min" % economy.format(sim.upkeep_total_per_min())
	var p: float = _profit_value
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
