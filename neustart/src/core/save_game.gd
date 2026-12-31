## Reine Logik für den Spielstand: wandelt Grundstücke, Gebäude und Bänder in ein
## JSON-taugliches Dictionary und liest es wieder ein. Gespeichert werden der Aufbau,
## die Ware auf den Bändern und der Inhalt von Maschinen und Docks.
## Ab Version 3 auch der Kontostand. Ältere Versionen werden weiterhin gelesen.
class_name SaveGame
extends RefCounted

const VERSION: int = 3


## Spielstand als Dictionary (Zahlenlisten statt Vector2i, damit JSON es versteht).
## objects: Gebäude-id -> SimDock/SimMachine (für den Inhalt), darf leer sein.
static func to_dict(plots: PlotGrid, buildings: BuildingGrid, belts: BeltSystem,
		objects: Dictionary = {}, economy: Economy = null) -> Dictionary:
	var p: Array = []
	for id: int in plots.ids():
		p.append(_rect_arr(plots.get_rect(id)))
	var b: Array = []
	for id: int in buildings.ids():
		var it: Dictionary = buildings.get_item(id)
		var entry: Dictionary = {"type": it["type"], "rect": _rect_arr(it["rect"]), "dir": _vec_arr(it["dir"])}
		if int(it.get("tier", 1)) > 1:
			entry["tier"] = int(it["tier"])
		if objects.has(id) and objects[id].has_method("get_state"):
			entry["state"] = objects[id].get_state()
		b.append(entry)
	var c: Array = []
	for cell: Vector2i in belts.cells:
		var items: Array = []
		for it: Dictionary in belts.cells[cell]["items"]:
			var e: Dictionary = {"p": it["p"], "t": it["t"]}
			if it.has("o"):
				e["o"] = _vec_arr(it["o"])
			items.append(e)
		c.append({"cell": _vec_arr(cell), "dir": _vec_arr(belts.cells[cell]["dir"]),
				"split": belts.is_splitter(cell), "items": items})
	for cell: Vector2i in belts.bridges:
		var items: Array = []
		for it: Dictionary in belts.bridges[cell]["items"]:
			items.append({"p": it["p"], "t": it["t"]})
		c.append({"cell": _vec_arr(cell), "dir": _vec_arr(belts.bridges[cell]["dir"]),
				"split": false, "bridge": true, "items": items})
	var out: Dictionary = {"version": VERSION, "plots": p, "buildings": b, "belts": c}
	if economy != null:
		out["money"] = economy.balance
		out["operating"] = economy.operating_total
	return out


## Liest JSON-Text. Gibt {"plots": Array[Rect2i], "buildings": [{type, rect, dir, state}],
## "belts": [{cell, dir, split, items}], "money"?, "operating"?} zurück, oder {} wenn der Text kein gültiger Spielstand ist.
## Kaputte Einträge werden übersprungen.
static func parse(text: String) -> Dictionary:
	var d: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not d is Dictionary or int(d.get("version", 0)) < 1 or int(d.get("version", 0)) > VERSION:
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
				var state: Dictionary = e["state"] if e.get("state") is Dictionary else {}
				buildings.append({"type": e["type"], "rect": r, "dir": dir, "state": state,
						"tier": maxi(int(e.get("tier", 1)), 1)})
	var belts: Array = []
	for e: Variant in _arr(d, "belts"):
		if e is Dictionary:
			var cell: Variant = _to_vec(e.get("cell"))
			var dir: Variant = _to_vec(e.get("dir"))
			if cell != null and dir != null:
				belts.append({"cell": cell, "dir": dir, "split": bool(e.get("split", false)),
						"bridge": bool(e.get("bridge", false)), "items": _items(e.get("items"))})
	var out: Dictionary = {"plots": plots, "buildings": buildings, "belts": belts}
	if d.get("forklifts") is Dictionary:
		out["forklifts"] = d["forklifts"]
	if d.get("pipes") is Dictionary:
		out["pipes"] = d["pipes"]
	if d.get("money") is float or d.get("money") is int:
		out["money"] = float(d["money"])
		out["operating"] = float(d.get("operating", 0.0))
	return out


## Ware auf einem Band: vorderstes zuerst, t zwischen 0 und 1, Abstand bleibt wie gespeichert.
static func _items(v: Variant) -> Array:
	var out: Array = []
	if not v is Array:
		return out
	for e: Variant in v:
		if e is Dictionary and e.get("p") is String:
			var it: Dictionary = {"p": e["p"], "t": clampf(float(e.get("t", 0.0)), 0.0, 1.0)}
			var o: Variant = _to_vec(e.get("o"))
			if o != null:
				it["o"] = o
			out.append(it)
	return out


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
