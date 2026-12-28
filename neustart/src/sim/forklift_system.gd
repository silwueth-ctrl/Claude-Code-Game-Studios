## Stapler auf vom Spieler gezeichneten Staplerwegen (Konzept "Stapler-Kurse"):
## Der Spieler legt fest, WO gefahren werden darf (Wegnetz aus Zellen). Die Stapler suchen sich
## selbst Aufträge (Palette bei einer Quelle abholen, bei einem Abnehmer oder im Regal abstellen),
## fahren den kürzesten Weg im Netz, warten vor besetzten Zellen und suchen nach kurzer Wartezeit
## einen anderen Weg. Ein Stapler ohne Auftrag weicht aus, wenn er im Weg steht.
## Quellen: Palettierer, Paletten-Spawner, Empfangs-Docks, Regale.
## Abnehmer: Entpacker, Abgabe (verkauft), Versand-Docks, Regale (nur wenn sonst keiner will).
class_name ForkliftSystem
extends RefCounted

const IDLE: String = "wartet auf Auftrag"
const TO_SOURCE: String = "fährt zur Abholung"
const TO_TARGET: String = "bringt Palette"
const HANDLING: String = "lädt / setzt ab"
const BLOCKED: String = "wartet (Weg besetzt)"
const NO_TARGET: String = "findet keinen Abnehmer"
## Ohne Auftrag sucht ein Stapler nur alle RETRY_S Sekunden neu (spart Rechenzeit).
const RETRY_S: float = 0.25
## So lange bleibt ein Stapler an der Ausweichstelle stehen.
const AFTER_ASIDE_S: float = 1.5
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

## Staplerweg-Zellen: Zelle -> true
var tracks: Dictionary = {}
## Ein Eintrag pro Stapler (siehe add_forklift).
var forklifts: Array[Dictionary] = []
## Fahrgeschwindigkeit in Zellen pro Sekunde.
var speed: float = 1.5
## Sekunden für Aufnehmen oder Absetzen einer Palette.
var handle_s: float = 1.5
## So lange wartet ein Stapler vor einer besetzten Zelle, bevor er einen anderen Weg sucht.
var replan_after_s: float = 1.0
## Gleitendes Fenster für die Auslastung in Sekunden.
var window_s: float = 30.0
## Insgesamt abgelieferte Paletten.
var delivered: int = 0
## Gebäude-id -> Anzahl Paletten, die gerade dorthin unterwegs sind.
var _incoming: Dictionary = {}
## Gebäude-id -> Anzahl Paletten, die dort schon ein Stapler abholen will.
var _claimed: Dictionary = {}


func set_track(cell: Vector2i) -> void:
	tracks[cell] = true


## Entfernt eine Wegzelle. Ein Stapler darauf verschwindet mit (Rückgabe: Anzahl entfernter Stapler).
func remove_track(cell: Vector2i) -> int:
	if not tracks.erase(cell):
		return 0
	var n: int = 0
	while remove_forklift_at(cell):
		n += 1
	return n


func has_track(cell: Vector2i) -> bool:
	return tracks.has(cell)


## Setzt einen Stapler auf eine freie Wegzelle.
func add_forklift(cell: Vector2i, cargo: String = "") -> bool:
	if not tracks.has(cell) or forklift_at(cell) >= 0:
		return false
	forklifts.append({"cell": cell, "next": cell, "t": 0.0, "path": [] as Array[Vector2i], "cargo": cargo,
			"job": {}, "state": IDLE, "wait": 0.0, "handle": 0.0, "util": 0.0, "heading": Vector2i(1, 0)})
	return true


func remove_forklift_at(cell: Vector2i) -> bool:
	var i: int = forklift_at(cell)
	if i < 0:
		return false
	_release(forklifts[i])
	forklifts.remove_at(i)
	return true


## Index des Staplers, der die Zelle belegt (steht drauf oder fährt hinein), sonst -1.
func forklift_at(cell: Vector2i, except: int = -1) -> int:
	for i in forklifts.size():
		if i != except and (forklifts[i]["cell"] == cell or forklifts[i]["next"] == cell):
			return i
	return -1


## Mittlere Auslastung aller Stapler (0..1): Anteil der Zeit mit Auftrag.
func utilization() -> float:
	if forklifts.is_empty():
		return 0.0
	var s: float = 0.0
	for f: Dictionary in forklifts:
		s += float(f["util"])
	return s / forklifts.size()


## Wegzellen direkt neben einem Gebäude (dort halten Stapler zum Laden).
func station_cells(rect: Rect2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d: Vector2i in DIRS:
		for c: Vector2i in BuildingGrid.side_cells(rect, d):
			if tracks.has(c):
				out.append(c)
	return out


## Kürzester Weg im Netz (ohne Startzelle, mit Ziel). blocked: Zellen, die gemieden werden.
## Leer, wenn es keinen Weg gibt oder Start = Ziel.
func find_path(from: Vector2i, to: Vector2i, blocked: Dictionary = {}) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if from == to or not tracks.has(to):
		return out
	var prev: Dictionary = {from: from}
	var queue: Array[Vector2i] = [from]
	var head: int = 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		if c == to:
			break
		for d: Vector2i in DIRS:
			var n: Vector2i = c + d
			if tracks.has(n) and not prev.has(n) and (not blocked.has(n) or n == to):
				prev[n] = c
				queue.append(n)
	if not prev.has(to):
		return out
	var c: Vector2i = to
	while c != from:
		out.push_front(c)
		c = prev[c]
	return out


## Entfernungen (in Zellen) von einer Zelle zu allen erreichbaren Wegzellen.
func distances(from: Vector2i) -> Dictionary:
	var dist: Dictionary = {from: 0}
	var queue: Array[Vector2i] = [from]
	var head: int = 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		for d: Vector2i in DIRS:
			var n: Vector2i = c + d
			if tracks.has(n) and not dist.has(n):
				dist[n] = int(dist[c]) + 1
				queue.append(n)
	return dist


## Ein Zeitschritt. sim liefert Gebäude (buildings, objects), Paletten-ids und Geld.
func tick(dt: float, sim: Simulation) -> void:
	var a: float = clampf(dt / maxf(window_s, 0.001), 0.0, 1.0)
	for i in forklifts.size():
		var f: Dictionary = forklifts[i]
		if float(f["handle"]) > 0.0:
			f["handle"] = float(f["handle"]) - dt
			f["state"] = HANDLING
			if float(f["handle"]) <= 0.0:
				_finish_handle(f, sim)
		else:
			if (f["job"] as Dictionary).is_empty() and f["next"] == f["cell"]:
				f["retry"] = float(f.get("retry", 0.0)) - dt
				if float(f["retry"]) <= 0.0:
					f["retry"] = RETRY_S
					_assign(f, sim)
			if not (f["job"] as Dictionary).is_empty() or f["next"] != f["cell"]:
				_move(f, i, dt)
			elif f["cargo"] == "":
				f["state"] = IDLE
		var working: float = 0.0 if f["state"] == IDLE or f["state"] == NO_TARGET else 1.0
		f["util"] = lerpf(float(f["util"]), working, a)


## Fahrzeuge bewegen sich in Zellschritten; die Zielzelle ist während der Fahrt reserviert.
func _move(f: Dictionary, i: int, dt: float) -> void:
	if f["next"] != f["cell"]:
		f["t"] = float(f["t"]) + dt * speed
		if float(f["t"]) >= 1.0:
			f["cell"] = f["next"]
			f["t"] = 0.0
		return
	if float(f.get("hold", 0.0)) > 0.0:
		f["hold"] = float(f["hold"]) - dt
		f["state"] = BLOCKED
		return
	var path: Array[Vector2i] = f["path"]
	if path.is_empty():
		var job: Dictionary = f["job"]
		if f.has("aside"):
			# Ausweichstelle erreicht: kurz warten, bis der andere vorbei ist, dann weiter.
			f.erase("aside")
			f["hold"] = AFTER_ASIDE_S
			if job.get("kind") == "aside":
				f["job"] = {}
			elif not job.is_empty():
				f["path"] = find_path(f["cell"], job["cell"])
		elif job.get("kind") == "aside":
			f["job"] = {}
		elif not job.is_empty():
			if f["cell"] == job["cell"]:
				f["handle"] = handle_s
				f["state"] = HANDLING
			else:
				f["path"] = find_path(f["cell"], job["cell"])
		return
	var nxt: Vector2i = path[0]
	var other: int = forklift_at(nxt, i)
	if other >= 0:
		f["wait"] = float(f["wait"]) + dt
		f["state"] = BLOCKED
		if (forklifts[other]["job"] as Dictionary).is_empty() and forklifts[other]["cargo"] == "":
			_step_aside(other, f)
		if float(f["wait"]) >= replan_after_s:
			f["wait"] = 0.0
			_replan(f, i)
		return
	f["wait"] = 0.0
	f["heading"] = nxt - (f["cell"] as Vector2i)
	f["next"] = nxt
	path.pop_front()
	f["state"] = TO_TARGET if f["cargo"] != "" else TO_SOURCE


## Neuer Weg ohne die Zellen, auf denen gerade andere Stapler stehen. Gibt es keinen,
## weicht einer der beiden aus: wer leer fährt, macht Platz für den, der eine Palette trägt.
func _replan(f: Dictionary, i: int) -> void:
	var goal: Vector2i = (f["job"] as Dictionary).get("cell", f["cell"])
	var blocked: Dictionary = {}
	for j in forklifts.size():
		if j != i:
			blocked[forklifts[j]["cell"]] = true
			blocked[forklifts[j]["next"]] = true
	var alt: Array[Vector2i] = find_path(f["cell"], goal, blocked)
	if not alt.is_empty():
		f["path"] = alt
		return
	var path: Array[Vector2i] = f["path"]
	if path.is_empty():
		return
	var other: int = forklift_at(path[0], i)
	if other < 0:
		return
	var o: Dictionary = forklifts[other]
	var same_load: bool = (f["cargo"] == "") == (o["cargo"] == "")
	var f_yields: bool = (f["cargo"] == "" and o["cargo"] != "") or (same_load and i > other)
	if not f_yields and float(o["handle"]) > 0.0:
		f_yields = true  # der andere lädt gerade und kann nicht weg
	# Findet der eine keine Ausweichstelle, versucht es der andere.
	if f_yields:
		if not _step_aside(i, o):
			_step_aside(other, f)
	elif not _step_aside(other, f):
		_step_aside(i, o)


## Zellen, die ein Stapler für seinen Auftrag noch braucht (Weg und, beim Abholen, Weg zum Ziel).
func _needed_cells(f: Dictionary) -> Dictionary:
	var out: Dictionary = {f["cell"]: true, f["next"]: true}
	for c: Vector2i in f["path"]:
		out[c] = true
	var job: Dictionary = f["job"]
	if job.get("kind") == "pick" and job.has("dst_cell"):
		for c: Vector2i in find_path(job["cell"], job["dst_cell"]):
			out[c] = true
	return out


## Stapler idx fährt zur nächsten freien Zelle, die der andere nicht braucht, und wartet dort kurz.
func _step_aside(idx: int, for_whom: Dictionary) -> bool:
	var f: Dictionary = forklifts[idx]
	if f["next"] != f["cell"] or float(f["handle"]) > 0.0 or f.has("aside"):
		return false
	var avoid: Dictionary = _needed_cells(for_whom)
	var others: Dictionary = {}
	for j in forklifts.size():
		if j != idx:
			others[forklifts[j]["cell"]] = true
			others[forklifts[j]["next"]] = true
	# Breitensuche über freie Zellen bis zur ersten, die nicht im Weg liegt.
	var prev: Dictionary = {f["cell"]: f["cell"]}
	var queue: Array[Vector2i] = [f["cell"]]
	var head: int = 0
	var found: Variant = null
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		if c != f["cell"] and not avoid.has(c):
			found = c
			break
		for d: Vector2i in DIRS:
			var n: Vector2i = c + d
			if tracks.has(n) and not prev.has(n) and not others.has(n):
				prev[n] = c
				queue.append(n)
	if found == null:
		return false
	var p: Array[Vector2i] = []
	var c2: Vector2i = found
	while c2 != f["cell"]:
		p.push_front(c2)
		c2 = prev[c2]
	f["path"] = p
	f["aside"] = found
	f["wait"] = 0.0
	if (f["job"] as Dictionary).is_empty():
		f["job"] = {"kind": "aside", "cell": found}
	return true


## Sucht den nächsten Auftrag: Palette mit Ladung zuerst abliefern, sonst nächste Quelle.
func _assign(f: Dictionary, sim: Simulation) -> void:
	var dist: Dictionary = distances(f["cell"])
	if f["cargo"] != "":
		var t: Dictionary = _best_target(str(f["cargo"]), -1, true, dist, sim)
		if t.is_empty():
			f["state"] = NO_TARGET
			return
		_reserve_target(t["id"], sim)
		f["job"] = {"kind": "drop", "dst": t["id"], "cell": t["cell"], "product": f["cargo"]}
		f["path"] = find_path(f["cell"], t["cell"])
		return
	var best: Dictionary = {}
	for id: int in sim.objects:
		var offers: Dictionary = _offers(id, sim)
		if offers.is_empty():
			continue
		var src_cell: Variant = _nearest_station(id, dist, sim)
		if src_cell == null:
			continue
		var is_rack: bool = sim.objects[id] is SimRack
		for p: String in offers:
			if int(offers[p]) - int(_claimed.get(id, 0)) <= 0:
				continue
			var t: Dictionary = _best_target(p, id, not is_rack, dist, sim)
			if t.is_empty():
				continue
			# Direkt an einen Abnehmer ist besser als ins Regal, Regal ins Regal gibt es nicht.
			var score: float = float(dist[src_cell]) + (50.0 if t["rack"] else 0.0)
			if best.is_empty() or score < float(best["score"]):
				best = {"score": score, "src": id, "cell": src_cell, "product": p, "dst": t["id"], "dst_cell": t["cell"]}
	if best.is_empty():
		return
	_claimed[best["src"]] = int(_claimed.get(best["src"], 0)) + 1
	_reserve_target(best["dst"], sim)
	f["job"] = {"kind": "pick", "src": best["src"], "cell": best["cell"], "product": best["product"],
			"dst": best["dst"], "dst_cell": best["dst_cell"]}
	f["path"] = find_path(f["cell"], best["cell"])


## Abnehmer für eine Palette: erst Entpacker, Abgabe, Versand; ein Regal nur, wenn allow_rack.
func _best_target(p: String, exclude: int, allow_rack: bool, dist: Dictionary, sim: Simulation) -> Dictionary:
	var best: Dictionary = {}
	for id: int in sim.objects:
		if id == exclude:
			continue
		var o: Variant = sim.objects[id]
		var rack: bool = o is SimRack
		if (rack and not allow_rack) or not _can_accept(id, p, sim):
			continue
		var c: Variant = _nearest_station(id, dist, sim)
		if c == null:
			continue
		var score: float = float(dist[c]) + (1000.0 if rack else 0.0)
		if best.is_empty() or score < float(best["score"]):
			best = {"score": score, "id": id, "cell": c, "rack": rack}
	return best


func _nearest_station(id: int, dist: Dictionary, sim: Simulation) -> Variant:
	var best: Variant = null
	for c: Vector2i in station_cells(sim.buildings.get_item(id)["rect"]):
		if dist.has(c) and (best == null or int(dist[c]) < int(dist[best])):
			best = c
	return best


func _finish_handle(f: Dictionary, sim: Simulation) -> void:
	var job: Dictionary = f["job"]
	f["handle"] = 0.0
	match str(job.get("kind", "")):
		"pick":
			_claimed[job["src"]] = maxi(int(_claimed.get(job["src"], 0)) - 1, 0)
			if sim.objects.has(job["src"]) and _take(job["src"], job["product"], sim):
				f["cargo"] = job["product"]
				f["job"] = {"kind": "drop", "dst": job["dst"], "cell": job["dst_cell"], "product": job["product"]}
				f["path"] = find_path(f["cell"], job["dst_cell"])
			else:
				_unreserve_target(job["dst"], sim)
				f["job"] = {}
		"drop":
			_unreserve_target(job["dst"], sim)
			if sim.objects.has(job["dst"]) and _give(job["dst"], job["product"], sim):
				f["cargo"] = ""
				delivered += 1
			f["job"] = {}  # nicht angenommen: beim nächsten Schritt neuen Abnehmer suchen
		_:
			f["job"] = {}


## Gibt Reservierungen frei (Stapler entfernt).
func _release(f: Dictionary) -> void:
	var job: Dictionary = f["job"]
	if job.get("kind") == "pick":
		_claimed[job["src"]] = maxi(int(_claimed.get(job["src"], 0)) - 1, 0)
	if job.has("dst"):
		_incoming[job["dst"]] = maxi(int(_incoming.get(job["dst"], 0)) - 1, 0)
	f["job"] = {}


func _reserve_target(id: int, sim: Simulation) -> void:
	_incoming[id] = int(_incoming.get(id, 0)) + 1


func _unreserve_target(id: int, _sim: Simulation) -> void:
	_incoming[id] = maxi(int(_incoming.get(id, 0)) - 1, 0)


## Paletten, die ein Gebäude abgeben kann: Ware -> Anzahl.
func _offers(id: int, sim: Simulation) -> Dictionary:
	var o: Variant = sim.objects[id]
	var out: Dictionary = {}
	if o is SimRack:
		for p: String in (o as SimRack).slots:
			out[p] = int(out.get(p, 0)) + 1
		return out
	var p: String = sim.ready_product(o)
	if p.is_empty() or not sim.pallet_ids.has(p):
		return out
	out[p] = (o as SimDock).buffer if o is SimDock else 1
	return out


func _can_accept(id: int, p: String, sim: Simulation) -> bool:
	var o: Variant = sim.objects[id]
	var incoming: int = int(_incoming.get(id, 0))
	if o is SimRack:
		return (o as SimRack).capacity - (o as SimRack).slots.size() - incoming > 0
	if o is SimUnpacker:
		var u := o as SimUnpacker
		return u.contents.has(p) and u.queue.size() + incoming < u.capacity
	if o is SimDock:
		return not (o as SimDock).is_input
	if o is SimLink:
		var l := o as SimLink
		return l.is_sender and l.partner != null and l.partner.queue.size() + incoming < l.partner.capacity
	return false


func _take(id: int, p: String, sim: Simulation) -> bool:
	var o: Variant = sim.objects[id]
	if o is SimRack:
		return (o as SimRack).take(p)
	return sim.ready_product(o) == p and sim.take_from(o, p)


func _give(id: int, p: String, sim: Simulation) -> bool:
	var o: Variant = sim.objects[id]
	if o is SimRack:
		return (o as SimRack).store(p)
	if o is SimDock:
		if not (o as SimDock).accept_one():
			return false
		if sim.economy != null:
			sim.economy.sell(p)
		return true
	return o.accept(p)


## Anzahl Paletten in allen Regalen eines Grundstücks: {"used", "total"}.
static func rack_usage(sim: Simulation, plot_id: int) -> Dictionary:
	var used: int = 0
	var total: int = 0
	for id: int in sim.objects:
		var r := sim.objects[id] as SimRack
		if r != null and int(sim.buildings.get_item(id)["plot"]) == plot_id:
			used += r.slots.size()
			total += r.capacity
	return {"used": used, "total": total}


## Für den Spielstand: Wege und Stapler (Position und Ladung; Aufträge werden neu gesucht).
func get_state() -> Dictionary:
	var t: Array = []
	for c: Vector2i in tracks:
		t.append([c.x, c.y])
	var fl: Array = []
	for f: Dictionary in forklifts:
		fl.append({"cell": [f["cell"].x, f["cell"].y], "cargo": f["cargo"]})
	return {"tracks": t, "forklifts": fl}


func set_state(d: Dictionary) -> void:
	tracks.clear()
	forklifts.clear()
	_incoming.clear()
	_claimed.clear()
	var tl: Array = d["tracks"] if d.get("tracks") is Array else []
	var fl: Array = d["forklifts"] if d.get("forklifts") is Array else []
	for e: Variant in tl:
		if e is Array and (e as Array).size() == 2:
			tracks[Vector2i(int(e[0]), int(e[1]))] = true
	for e: Variant in fl:
		if e is Dictionary and e.get("cell") is Array and (e["cell"] as Array).size() == 2:
			add_forklift(Vector2i(int(e["cell"][0]), int(e["cell"][1])), str(e.get("cargo", "")))
