## Blaupausen (Konzept "Blueprint-System"): eine fertige Fabrik als Vorlage speichern und beliebig
## oft neu platzieren. Gespeichert wird nur der Aufbau (Grundstücksgrösse, Gebäude mit Stufe,
## Bänder, Verteiler, Staplerwege, Stapler, Rohre), relativ zur linken oberen Ecke. Kein Inhalt.
## Platzierte Kopien sind danach unabhängig (keine Verknüpfung zur Vorlage).
class_name Blueprint
extends RefCounted


## Nimmt den Aufbau eines Grundstücks auf.
static func capture(name: String, plot_rect: Rect2i, buildings: BuildingGrid, plot_id: int,
		belts: BeltSystem, forklifts: ForkliftSystem, pipes: PipeSystem) -> Dictionary:
	var o: Vector2i = plot_rect.position
	var b: Array = []
	for id: int in buildings.ids_on_plot(plot_id):
		var it: Dictionary = buildings.get_item(id)
		var r: Rect2i = it["rect"]
		b.append({"type": it["type"], "rect": [r.position.x - o.x, r.position.y - o.y, r.size.x, r.size.y],
				"dir": [it["dir"].x, it["dir"].y], "tier": int(it.get("tier", 1))})
	var bl: Array = []
	for c: Vector2i in belts.cells:
		if plot_rect.has_point(c):
			var d: Vector2i = belts.cells[c]["dir"]
			bl.append({"cell": [c.x - o.x, c.y - o.y], "dir": [d.x, d.y], "split": belts.is_splitter(c)})
	for c: Vector2i in belts.bridges:
		if plot_rect.has_point(c):
			var d: Vector2i = belts.bridges[c]["dir"]
			bl.append({"cell": [c.x - o.x, c.y - o.y], "dir": [d.x, d.y], "split": false, "bridge": true})
	var tr: Array = []
	var fl: Array = []
	if forklifts != null:
		for c: Vector2i in forklifts.tracks:
			if plot_rect.has_point(c):
				tr.append([c.x - o.x, c.y - o.y])
		for f: Dictionary in forklifts.forklifts:
			if plot_rect.has_point(f["cell"]):
				fl.append([f["cell"].x - o.x, f["cell"].y - o.y])
	var pp: Array = []
	if pipes != null:
		for c: Vector2i in pipes.cells:
			if plot_rect.has_point(c):
				pp.append([c.x - o.x, c.y - o.y])
	return {"name": name, "size": [plot_rect.size.x, plot_rect.size.y], "buildings": b, "belts": bl,
			"tracks": tr, "forklifts": fl, "pipes": pp}


## Grundstück der Blaupause mit linker oberer Ecke bei origin.
static func plot_rect(bp: Dictionary, origin: Vector2i) -> Rect2i:
	var s: Array = bp.get("size", [4, 4])
	return Rect2i(origin, Vector2i(int(s[0]), int(s[1])))


## Alles in Weltkoordinaten bei origin: {"plot", "buildings": [{type, rect, dir, tier}],
## "belts": [{cell, dir, split, items}], "tracks": [Vector2i], "forklifts": [Vector2i], "pipes": [Vector2i]}.
static func at(bp: Dictionary, origin: Vector2i) -> Dictionary:
	var b: Array = []
	for e: Variant in bp.get("buildings", []):
		if e is Dictionary and e.get("rect") is Array and e.get("dir") is Array:
			var r: Array = e["rect"]
			b.append({"type": str(e.get("type", "")), "rect": Rect2i(origin.x + int(r[0]), origin.y + int(r[1]),
					int(r[2]), int(r[3])), "dir": Vector2i(int(e["dir"][0]), int(e["dir"][1])),
					"tier": maxi(int(e.get("tier", 1)), 1)})
	var bl: Array = []
	for e: Variant in bp.get("belts", []):
		if e is Dictionary and e.get("cell") is Array and e.get("dir") is Array:
			bl.append({"cell": origin + Vector2i(int(e["cell"][0]), int(e["cell"][1])),
					"dir": Vector2i(int(e["dir"][0]), int(e["dir"][1])), "split": bool(e.get("split", false)),
					"bridge": bool(e.get("bridge", false)), "items": []})
	return {"plot": plot_rect(bp, origin), "buildings": b, "belts": bl,
			"tracks": _cells(bp.get("tracks", []), origin), "forklifts": _cells(bp.get("forklifts", []), origin),
			"pipes": _cells(bp.get("pipes", []), origin)}


## Gesamtpreis einer Kopie: Land, Gebäude (mit Stufe), Bänder, Verteiler, Wege, Stapler, Rohre.
static func cost(bp: Dictionary, data: DataRegistry, economy: Economy, tier_factor: Callable,
		track_cost: float, forklift_cost: float, pipe_cost: float) -> float:
	if economy == null:
		return 0.0
	var w: Dictionary = at(bp, Vector2i.ZERO)
	var total: float = economy.plot_cost(w["plot"])
	for e: Dictionary in w["buildings"]:
		if data.buildings.has(e["type"]):
			total += float(data.buildings[e["type"]].get("cost", 0.0)) * float(tier_factor.call(e["tier"]))
	for e: Dictionary in w["belts"]:
		if e["bridge"]:
			total += economy.bridge_cost
		else:
			total += economy.splitter_cost if e["split"] else economy.belt_cost
	total += (w["tracks"] as Array).size() * track_cost
	total += (w["forklifts"] as Array).size() * forklift_cost
	total += (w["pipes"] as Array).size() * pipe_cost
	return total


static func _cells(list: Variant, origin: Vector2i) -> Array:
	var out: Array = []
	if list is Array:
		for e: Variant in list:
			if e is Array and (e as Array).size() == 2:
				out.append(origin + Vector2i(int(e[0]), int(e[1])))
	return out
