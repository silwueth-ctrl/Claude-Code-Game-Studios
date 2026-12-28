## Mini-Grafik für Tooltips: Grundriss des Gebäudes (Zellen, Pfeil zum Ausgang), daneben
## Eingänge als farbige Chips, Pfeil mit Dauer, Ausgänge als Chips. Flüssigkeiten sind rund,
## Paletten haben einen Holzsockel. Zeichnet nur, rechnet nichts.
class_name RecipeCard
extends Control

const CHIP: float = 26.0
const GAP: float = 5.0
const CELL_PX: float = 14.0
## Platzhalter für Gebäude ohne festes Rezept.
const ANY_PALLET: String = "#palette"
const ANY_ITEM: String = "#ware"
const ANY_LIQUID: String = "#fluessig"
const MONEY: String = "#geld"

var data: DataRegistry
var def: Dictionary = {}
## Farbe des Grundrisses (Kategorie).
var tint: Color = Color(0.45, 0.55, 0.62)
var _flow: Dictionary = {}


func setup(d: DataRegistry, building_def: Dictionary, color: Color) -> RecipeCard:
	data = d
	def = building_def
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	tint = color
	_flow = flow(def)
	var n_in: int = (_flow["in"] as Dictionary).size()
	var n_out: int = (_flow["out"] as Dictionary).size()
	var fp: Vector2 = _footprint_size()
	custom_minimum_size = Vector2(fp.x + 18.0 + (n_in + n_out) * (CHIP + GAP) + 44.0, maxf(fp.y, CHIP + 18.0) + 4.0)
	queue_redraw()
	return self


## Was ein Gebäude nimmt und gibt: {"in": {Ware: Anzahl}, "out": {...}, "seconds": float}.
static func flow(d: Dictionary) -> Dictionary:
	var liquid: bool = bool(d.get("liquid", false))
	var recipe: Variant = d.get("recipe")
	if recipe is Dictionary:
		return {"in": recipe["in"], "out": recipe["out"], "seconds": float(recipe.get("seconds", 0.0))}
	match str(d.get("kind", "")):
		"unpacker":
			return {"in": {ANY_PALLET: 1}, "out": {ANY_LIQUID if liquid else ANY_ITEM: 10}, "seconds": float(d.get("seconds", 0))}
		"palletizer":
			return {"in": {ANY_LIQUID if liquid else ANY_ITEM: 10}, "out": {ANY_PALLET: 1}, "seconds": float(d.get("seconds", 0))}
		"dock_in":
			return {"in": {}, "out": {str(d.get("product", ANY_ITEM)): 1}, "seconds": 0.0}
		"dock_out":
			return {"in": {ANY_ITEM: 1}, "out": {MONEY: 1}, "seconds": 0.0}
		"link_out":
			return {"in": {ANY_ITEM: 1}, "out": {}, "seconds": 0.0}
		"link_in":
			return {"in": {}, "out": {ANY_ITEM: 1}, "seconds": 0.0}
		"rack":
			return {"in": {ANY_PALLET: int(d.get("places", 0))}, "out": {}, "seconds": 0.0}
	return {"in": {}, "out": {}, "seconds": 0.0}


func _cells() -> Vector2i:
	var s: Variant = def.get("size", Vector2i.ONE)
	if s is Array and (s as Array).size() == 2:
		return Vector2i(int(s[0]), int(s[1]))
	return s if s is Vector2i else Vector2i.ONE


func _footprint_size() -> Vector2:
	var s: Vector2i = _cells()
	var k: float = minf(CELL_PX, 56.0 / float(maxi(s.x, s.y)))
	return Vector2(s.x * k, s.y * k)


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var fp: Vector2 = _footprint_size()
	var y0: float = (size.y - fp.y) * 0.5
	var s: Vector2i = _cells()
	var k: float = fp.x / float(s.x)
	draw_rect(Rect2(Vector2(0, y0), fp), tint.darkened(0.25))
	for x in s.x + 1:
		draw_line(Vector2(x * k, y0), Vector2(x * k, y0 + fp.y), Color(1, 1, 1, 0.18))
	for y in s.y + 1:
		draw_line(Vector2(0, y0 + y * k), Vector2(fp.x, y0 + y * k), Color(1, 1, 1, 0.18))
	# Ausgang zeigt in der Vorschau immer nach rechts
	var mid := Vector2(fp.x, y0 + fp.y * 0.5)
	draw_colored_polygon(PackedVector2Array([mid + Vector2(2, -5), mid + Vector2(9, 0), mid + Vector2(2, 5)]),
			Color(0.95, 0.82, 0.35))
	var x: float = fp.x + 18.0
	var cy: float = size.y * 0.5 - 6.0
	for p: String in _flow["in"]:
		_chip(Vector2(x, cy - CHIP * 0.5), p, int(_flow["in"][p]), font)
		x += CHIP + GAP
	# Pfeil mit Dauer
	var a := Vector2(x + 2, cy)
	draw_line(a, a + Vector2(26, 0), Color(0.85, 0.88, 0.9), 2.0)
	draw_colored_polygon(PackedVector2Array([a + Vector2(26, -5), a + Vector2(34, 0), a + Vector2(26, 5)]),
			Color(0.85, 0.88, 0.9))
	if float(_flow["seconds"]) > 0.0:
		draw_string(font, a + Vector2(2, 16), "%s s" % str(snappedf(float(_flow["seconds"]), 0.1)),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.7, 0.75, 0.8))
	x += 44.0
	for p: String in _flow["out"]:
		_chip(Vector2(x, cy - CHIP * 0.5), p, int(_flow["out"][p]), font)
		x += CHIP + GAP


func _chip(pos: Vector2, pid: String, n: int, font: Font) -> void:
	var col := Color(0.6, 0.62, 0.65)
	var liquid: bool = pid == ANY_LIQUID
	var pallet: bool = pid == ANY_PALLET
	var label: String = "×%d" % n if n > 1 else ""
	if pid == MONEY:
		col = Color(0.95, 0.78, 0.3)
		label = "Fr."
	elif data != null and data.products.has(pid):
		var prod: Dictionary = data.products[pid]
		col = prod.get("color", col)
		liquid = data.is_liquid(pid)
		pallet = data.is_pallet(pid)
		if pallet and data.products.has(str(prod.get("pallet_of", ""))):
			col = data.products[str(prod["pallet_of"])].get("color", col)
	elif pid == ANY_LIQUID:
		col = Color(0.35, 0.6, 0.85)
	var r := Rect2(pos, Vector2(CHIP, CHIP))
	if liquid:
		draw_circle(r.get_center(), CHIP * 0.5, col)
	elif pallet:
		draw_rect(Rect2(pos + Vector2(0, CHIP - 5), Vector2(CHIP, 5)), Color(0.72, 0.55, 0.34))
		draw_rect(Rect2(pos + Vector2(2, 0), Vector2(CHIP - 4, CHIP - 6)), col)
	else:
		draw_rect(r, col)
	draw_rect(r, Color(0, 0, 0, 0.35), false, 1.0)
	if not label.is_empty():
		draw_string(font, pos + Vector2(0, CHIP + 12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.88, 0.9))


## Fertiger Tooltip: Glaskarte mit Mini-Grafik und Text darunter.
static func tooltip(text: String, d: DataRegistry, building_def: Dictionary, color: Color) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.glass())
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	box.add_child(RecipeCard.new().setup(d, building_def, color))
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	box.add_child(l)
	return panel
