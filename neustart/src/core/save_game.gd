## Reine Logik für den Spielstand: wandelt Grundstücke, Gebäude und Bänder in ein
## JSON-taugliches Dictionary und liest es wieder ein. Gespeichert wird der Aufbau,
## nicht die Ware, die gerade unterwegs ist.
class_name SaveGame
extends RefCounted

const VERSION: int = 1


## Spielstand als Dictionary (Zahlenlisten statt Vector2i, damit JSON es versteht).
static func to_dict(plots: PlotGrid, buildings: BuildingGrid, belts: BeltSystem) -> Dictionary:
	var p: Array = []
	for id: int in plots.ids():
		p.append(_rect_arr(plots.get_rect(id)))
	var b: Array = []
	for id: int in buildings.ids():
		var it: Dictionary = buildings.get_item(id)
		b.append({"type": it["type"], "rect": _rect_arr(it["rect"]), "dir": _vec_arr(it["dir"])})
	var c: Array = []
	for cell: Vector2i in belts.cells:
		c.append({"cell": _vec_arr(cell), "dir": _vec_arr(belts.cells[cell]["dir"]),
				"split": belts.is_splitter(cell)})
	return {"version": VERSION, "plots": p, "buildings": b, "belts": c}


## Liest JSON-Text. Gibt {"plots": Array[Rect2i], "buildings": [{type, rect, dir}],
## "belts": [{cell, dir, split}]} zurück, oder {} wenn der Text kein gültiger Spielstand ist.
## Kaputte Einträge werden übersprungen.
static func parse(text: String) -> Dictionary:
	var d: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not d is Dictionary or int(d.get("version", 0)) != VERSION:
		return {}
	var plots: Array[Rect2i] = []
	for e: Variant in _arr(d, "plots"):
		var r: Variant = _to_rect(e)
		if r != null:
			plots.append(r)
	var buildings: Array = []
	for e: Variant in _arr(d, "buildings"):
		if e is Dictionary and e.get("type") is String:
			var r: Variant = _to_rect(e.get("rect"))
			var dir: Variant = _to_vec(e.get("dir"))
			if r != null and dir != null:
				buildings.append({"type": e["type"], "rect": r, "dir": dir})
	var belts: Array = []
	for e: Variant in _arr(d, "belts"):
		if e is Dictionary:
			var cell: Variant = _to_vec(e.get("cell"))
			var dir: Variant = _to_vec(e.get("dir"))
			if cell != null and dir != null:
				belts.append({"cell": cell, "dir": dir, "split": bool(e.get("split", false))})
	return {"plots": plots, "buildings": buildings, "belts": belts}


static func _rect_arr(r: Rect2i) -> Array:
	return [r.position.x, r.position.y, r.size.x, r.size.y]


static func _vec_arr(v: Vector2i) -> Array:
	return [v.x, v.y]


static func _arr(d: Dictionary, key: String) -> Array:
	return d[key] if d.get(key) is Array else []


static func _to_rect(v: Variant) -> Variant:
	if v is Array and (v as Array).size() == 4:
		return Rect2i(int(v[0]), int(v[1]), int(v[2]), int(v[3]))
	return null


static func _to_vec(v: Variant) -> Variant:
	if v is Array and (v as Array).size() == 2:
		return Vector2i(int(v[0]), int(v[1]))
	return null
