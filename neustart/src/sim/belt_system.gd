## Reine Logik der Förderbänder. Jede Zelle hat eine Richtung und eine Liste von Stücken.
## Ein Stück hat eine Position t von 0 (Zelleingang) bis 1 (Zellausgang).
## Alle Bänder laufen gleich schnell, ein Band transportiert also immer gleich viel,
## egal wie lang es ist. Längere Bänder brauchen nur länger, bis das erste Stück ankommt.
class_name BeltSystem
extends RefCounted

## Zellen pro Sekunde.
var speed: float = 1.5
## Mindestabstand zwischen zwei Stück in Zellen.
var spacing: float = 0.5
## Zelle -> {"dir": Vector2i, "items": Array, "split": bool, "next": int}
## items: [{"p": Produkt-id, "t": float}], vorderstes zuerst.
## split = Verteiler: gibt Ware abwechselnd nach vorne, links und rechts weiter.
var cells: Dictionary = {}


## Liest Tempo und Abstand aus JSON-Text. Gibt false bei ungültigen Werten zurück.
func load_text(text: String) -> bool:
	var d: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not d is Dictionary:
		push_error("BeltSystem: data/belts.json fehlt oder ungültig")
		return false
	var s: float = float(d.get("speed_cells_per_s", 0.0))
	var g: float = float(d.get("spacing_cells", 0.0))
	if s <= 0.0 or g <= 0.0 or g > 1.0:
		push_error("BeltSystem: speed/spacing ungültig")
		return false
	speed = s
	spacing = g
	return true


## Höchster Durchsatz eines Bandes in Stück pro Minute.
func max_per_min() -> float:
	return speed / spacing * 60.0


## Gerades Band von a in Richtung b: nur entlang der Achse, auf der weiter gezogen wurde.
## Die andere Koordinate von b wird ignoriert, es gibt also nie eine Ecke im selben Zug.
static func straight_cells(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var d := b - a
	var step := Vector2i(signi(d.x), 0) if absi(d.x) >= absi(d.y) else Vector2i(0, signi(d.y))
	var n: int = maxi(absi(d.x), absi(d.y))
	var out: Array[Vector2i] = []
	for i in n + 1:
		out.append(a + step * i)
	return out


## Richtung jeder Zelle eines Pfads: zur nächsten Zelle; die letzte behält die vorige Richtung.
## Ein Pfad aus nur einer Zelle bekommt single_dir.
static func path_dirs(path: Array[Vector2i], single_dir: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in path.size():
		if i + 1 < path.size():
			out.append(path[i + 1] - path[i])
		elif i > 0:
			out.append(out[i - 1])
		else:
			out.append(single_dir)
	return out


## Richtung, aus der Ware in diese Zelle kommt: von einem Nachbarband, das hierher zeigt.
## Ein gerade dahinterliegendes Band hat Vorrang; ohne Zubringer ist es die eigene Richtung.
## Unterscheidet sie sich von der eigenen Richtung, ist die Zelle eine Kurve.
func incoming_dir(cell: Vector2i) -> Vector2i:
	var own: Vector2i = cells[cell]["dir"]
	if cells.has(cell - own) and cells[cell - own]["dir"] == own:
		return own
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if d != -own and cells.has(cell - d) and cells[cell - d]["dir"] == d:
			return d
	return own


## Setzt oder ersetzt ein Band. Ware darauf bleibt erhalten.
func set_belt(cell: Vector2i, dir: Vector2i) -> void:
	if cells.has(cell):
		cells[cell]["dir"] = dir
	else:
		cells[cell] = {"dir": dir, "items": []}


## Setzt einen Verteiler (oder macht ein bestehendes Band dazu). dir = Vorwärtsrichtung.
func set_splitter(cell: Vector2i, dir: Vector2i) -> void:
	set_belt(cell, dir)
	cells[cell]["split"] = true
	cells[cell]["next"] = 0


func is_splitter(cell: Vector2i) -> bool:
	return cells.has(cell) and bool(cells[cell].get("split", false))


## Mögliche Ausgänge eines Verteilers: vorne, links, rechts (nie zurück, woher die Ware kommt).
func splitter_outputs(cell: Vector2i) -> Array[Vector2i]:
	var d: Vector2i = cells[cell]["dir"]
	var back: Vector2i = -incoming_dir(cell)
	var out: Array[Vector2i] = []
	for o: Vector2i in [d, Vector2i(d.y, -d.x), Vector2i(-d.y, d.x)]:
		if o != back:
			out.append(o)
	return out


## Entfernt ein Band samt Ware.
func remove_belt(cell: Vector2i) -> bool:
	return cells.erase(cell)


func has_belt(cell: Vector2i) -> bool:
	return cells.has(cell)


## true, wenn am Anfang der Zelle Platz für ein neues Stück ist.
func can_insert(cell: Vector2i) -> bool:
	if not cells.has(cell):
		return false
	var items: Array = cells[cell]["items"]
	return items.is_empty() or (items[items.size() - 1] as Dictionary)["t"] >= spacing


## Legt ein Stück an den Anfang der Zelle. Gibt false zurück, wenn kein Platz ist.
func insert(cell: Vector2i, product: String) -> bool:
	if not can_insert(cell):
		return false
	(cells[cell]["items"] as Array).append({"p": product, "t": 0.0})
	return true


## Anzahl Stück auf allen Bändern.
func item_count() -> int:
	var n: int = 0
	for c: Dictionary in cells.values():
		n += (c["items"] as Array).size()
	return n


## Bewegt alle Stück um dt Sekunden. Am Ende eines Bandes wird sink(Zielzelle, Richtung, Produkt)
## gefragt, ob ein Gebäude das Stück annimmt; sonst bleibt es stehen und staut sich.
func tick(dt: float, sink: Callable) -> void:
	var step: float = speed * dt
	var transfers: Array = []  # [von-Zelle, nach-Zelle] — erst nach der Runde ausführen
	for cell: Vector2i in cells:
		var belt: Dictionary = cells[cell]
		var items: Array = belt["items"]
		for i in items.size():
			var it: Dictionary = items[i]
			var limit: float = 1.0 if i == 0 else (items[i - 1] as Dictionary)["t"] - spacing
			it["t"] = minf(float(it["t"]) + step, maxf(limit, float(it["t"])))
		if items.is_empty() or (items[0] as Dictionary)["t"] < 1.0:
			continue
		if belt.get("split", false):
			_split_step(cell, belt, transfers, sink)
			continue
		var target: Vector2i = cell + (belt["dir"] as Vector2i)
		if cells.has(target):
			transfers.append([cell, target])
		elif sink.is_valid() and sink.call(target, belt["dir"], (items[0] as Dictionary)["p"]):
			items.pop_front()
	for tr: Array in transfers:
		var from_items: Array = cells[tr[0]]["items"]
		if not from_items.is_empty() and can_insert(tr[1]):
			var it: Dictionary = from_items.pop_front()
			it["t"] = 0.0
			(cells[tr[1]]["items"] as Array).append(it)


## Verteiler: der Reihe nach den nächsten Ausgang versuchen, der gerade Platz hat.
## Ein Band zählt als Ausgang, wenn es nicht in den Verteiler zurück zeigt.
func _split_step(cell: Vector2i, belt: Dictionary, transfers: Array, sink: Callable) -> void:
	var outs: Array[Vector2i] = splitter_outputs(cell)
	var product: String = (belt["items"][0] as Dictionary)["p"]
	for k in outs.size():
		var idx: int = (int(belt["next"]) + k) % outs.size()
		var o: Vector2i = outs[idx]
		var target: Vector2i = cell + o
		var ok: bool = false
		if cells.has(target):
			if cells[target]["dir"] != -o and can_insert(target):
				transfers.append([cell, target])
				ok = true
		elif sink.is_valid() and sink.call(target, o, product):
			(belt["items"] as Array).pop_front()
			ok = true
		if ok:
			belt["next"] = (idx + 1) % outs.size()
			return
