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


## Alle Richtungen, aus denen Ware in diese Zelle laufen kann: Bänder, die hierher zeigen,
## und Verteiler, die einen Ausgang hierher haben. Nie von vorne (gegen die eigene Richtung).
func feeders(cell: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not cells.has(cell):
		return out
	var own: Vector2i = cells[cell]["dir"]
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = cell - d
		if d == -own or not cells.has(n):
			continue
		if cells[n]["dir"] == d or (is_splitter(n) and splitter_outputs(n).has(d)):
			out.append(d)
	return out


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
			var before: float = float(it["t"])
			it["t"] = minf(before + step, maxf(limit, before))
			# Verteiler: in der Zellmitte entscheiden, wohin das Stück abbiegt
			if belt.get("split", false) and not it.has("o") and float(it["t"]) >= 0.5:
				it["o"] = _choose_output(cell, belt)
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
			it.erase("o")
			(cells[tr[1]]["items"] as Array).append(it)


## Verteiler, Stück am Zellende: zuerst den in der Mitte gewählten Ausgang versuchen.
## Ist der inzwischen voll, wird der nächste freie gesucht.
func _split_step(cell: Vector2i, belt: Dictionary, transfers: Array, sink: Callable) -> void:
	var front: Dictionary = belt["items"][0]
	var outs: Array[Vector2i] = splitter_outputs(cell)
	var first: int = outs.find(front.get("o", Vector2i.ZERO))
	if first < 0:
		first = int(belt["next"]) % outs.size()
	for k in outs.size():
		var o: Vector2i = outs[(first + k) % outs.size()]
		if _try_output(cell, o, front["p"], transfers, sink):
			front["o"] = o
			return


## Wählt für ein Stück in der Mitte den nächsten Ausgang der Reihe nach, der gerade Platz hat.
## Hat keiner Platz, nimmt es trotzdem den nächsten und wartet dort.
func _choose_output(cell: Vector2i, belt: Dictionary) -> Vector2i:
	var outs: Array[Vector2i] = splitter_outputs(cell)
	# Bänder, die vom Verteiler weg führen. Nur wenn es keine gibt, zählt die leere Seite
	# (dort könnte ein Gebäude die Ware annehmen).
	var usable: Array[Vector2i] = []
	for o: Vector2i in outs:
		var target: Vector2i = cell + o
		if cells.has(target) and cells[target]["dir"] != -o:
			usable.append(o)
	if usable.is_empty():
		for o: Vector2i in outs:
			if not cells.has(cell + o):
				usable.append(o)
	if usable.is_empty():
		return outs[0]
	for k in usable.size():
		var idx: int = (int(belt["next"]) + k) % usable.size()
		var target: Vector2i = cell + usable[idx]
		if not cells.has(target) or can_insert(target):
			belt["next"] = idx + 1
			return usable[idx]
	var fallback: Vector2i = usable[int(belt["next"]) % usable.size()]
	belt["next"] = int(belt["next"]) + 1
	return fallback


func _try_output(cell: Vector2i, o: Vector2i, product: String, transfers: Array, sink: Callable) -> bool:
	var target: Vector2i = cell + o
	if cells.has(target):
		if cells[target]["dir"] != -o and can_insert(target):
			transfers.append([cell, target])
			return true
		return false
	if sink.is_valid() and sink.call(target, o, product):
		(cells[cell]["items"] as Array).pop_front()
		return true
	return false
