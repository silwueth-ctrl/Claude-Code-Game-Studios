## Rohrleitungen für Flüssigkeiten (Konzept: Flüssigkeiten laufen in der Fabrik durch Rohre,
## nicht auf Bändern). Zusammenhängende Rohrzellen bilden ein Netz mit genau einer Flüssigkeit
## und einem gemeinsamen Füllstand. Gebäude, die an ein Netz grenzen, speisen ein (Ausgang einer
## Maschine, Flüssig-Entpacker) oder entnehmen (Zutat einer Maschine, Flüssig-Palettierer, Abgabe).
## Jedes Netz schafft höchstens max_per_min Einheiten pro Minute (wie ein Band).
class_name PipeSystem
extends RefCounted

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

## Rohrzellen: Zelle -> true
var cells: Dictionary = {}
## Einheiten, die eine Rohrzelle fasst.
var cap_per_cell: float = 4.0
## Durchsatz eines Netzes in Einheiten pro Minute.
var max_per_min: float = 180.0
## Netze: {"cells": Array[Vector2i], "fluid": String, "amount": float, "budget": float, "moved": int}
var nets: Array[Dictionary] = []
var _net_of: Dictionary = {}  # Zelle -> Index in nets
var _dirty: bool = true


func set_pipe(c: Vector2i) -> void:
	if not cells.has(c):
		_store_shares()
		cells[c] = true
		_dirty = true


func remove_pipe(c: Vector2i) -> bool:
	if not cells.has(c):
		return false
	_store_shares()
	cells.erase(c)
	_dirty = true
	return true


func has_pipe(c: Vector2i) -> bool:
	return cells.has(c)


## Netz einer Rohrzelle oder {}.
func net_at(c: Vector2i) -> Dictionary:
	_ensure()
	return nets[_net_of[c]] if _net_of.has(c) else {}


## Flüssigkeit, die ein neues Rohr an diesen Zellen sähe: alle angrenzenden Netze zusammen.
## "" = leer, "#gemischt" = zwei verschiedene Flüssigkeiten würden verbunden (nicht erlaubt).
func fluid_if_joined(new_cells: Array[Vector2i]) -> String:
	_ensure()
	var fluid: String = ""
	for c: Vector2i in new_cells:
		for d: Vector2i in [Vector2i.ZERO] + DIRS:
			var n: Dictionary = net_at(c + d) if cells.has(c + d) else {}
			var f: String = str(n.get("fluid", ""))
			if f.is_empty():
				continue
			if fluid.is_empty():
				fluid = f
			elif fluid != f:
				return "#gemischt"
	return fluid


func capacity(net: Dictionary) -> float:
	return (net["cells"] as Array).size() * cap_per_cell


## Netze, die an ein Gebäude grenzen (jede Seite zählt).
func nets_around(rect: Rect2i) -> Array[Dictionary]:
	_ensure()
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for d: Vector2i in DIRS:
		for c: Vector2i in BuildingGrid.side_cells(rect, d):
			if _net_of.has(c) and not seen.has(_net_of[c]):
				seen[_net_of[c]] = true
				out.append(nets[_net_of[c]])
	return out


## Ein Zeitschritt: Gebäude entnehmen und speisen ein.
func tick(dt: float, sim: Simulation) -> void:
	_ensure()
	if nets.is_empty():
		return
	var per_tick: float = max_per_min * dt / 60.0
	for n: Dictionary in nets:
		n["budget"] = minf(float(n["budget"]) + per_tick, maxf(2.0, per_tick * 2.0))
	for id: int in sim.objects:
		var around: Array[Dictionary] = nets_around(sim.buildings.get_item(id)["rect"])
		if around.is_empty():
			continue
		var o: Variant = sim.objects[id]
		for n: Dictionary in around:
			_pull(n, o, sim)
		for p: String in _liquid_outputs(o, sim):
			for n: Dictionary in around:
				if _push(n, o, p, sim):
					break


func _pull(n: Dictionary, o: Variant, sim: Simulation) -> void:
	var p: String = n["fluid"]
	if p.is_empty() or float(n["amount"]) < 1.0 or float(n["budget"]) < 1.0:
		return
	var ok: bool = false
	if o is SimMachine or o is SimPalletizer:
		ok = o.accept(p)
	elif o is SimDock and not (o as SimDock).is_input:
		ok = (o as SimDock).accept_one()
		if ok and sim.economy != null:
			sim.economy.sell(p)
	if ok:
		n["amount"] = float(n["amount"]) - 1.0
		n["budget"] = float(n["budget"]) - 1.0
		n["moved"] = int(n["moved"]) + 1
		if float(n["amount"]) < 0.999:
			n["amount"] = 0.0
			n["fluid"] = ""


func _push(n: Dictionary, o: Variant, p: String, sim: Simulation) -> bool:
	var f: String = n["fluid"]
	if (not f.is_empty() and f != p) or float(n["amount"]) + 1.0 > capacity(n) or float(n["budget"]) < 1.0:
		return false
	if not sim.take_from(o, p):
		return false
	n["fluid"] = p
	n["amount"] = float(n["amount"]) + 1.0
	n["budget"] = float(n["budget"]) - 1.0
	n["moved"] = int(n["moved"]) + 1
	return true


## Flüssigkeiten, die ein Gebäude gerade abgeben kann.
func _liquid_outputs(o: Variant, sim: Simulation) -> Array[String]:
	var out: Array[String] = []
	if o is SimMachine:
		for p: String in (o as SimMachine).out_buffer:
			if sim.liquid_ids.has(p) and int((o as SimMachine).out_buffer[p]) > 0:
				out.append(p)
	elif o is SimUnpacker:
		var p: String = (o as SimUnpacker).ready_product()
		if sim.liquid_ids.has(p):
			out.append(p)
	elif o is SimDock and (o as SimDock).is_input:
		var d := o as SimDock
		if sim.liquid_ids.has(d.product_id) and d.buffer > 0:
			out.append(d.product_id)
	return out


func _ensure() -> void:
	if _dirty:
		_rebuild()


## Merkt sich vor einer Änderung den Inhalt pro Zelle, damit er beim Neuaufbau erhalten bleibt.
var _shares: Dictionary = {}  # Zelle -> [Flüssigkeit, Menge]


func _store_shares() -> void:
	if _dirty:
		return  # schon gemerkt, Netz noch nicht neu gebaut
	_shares.clear()
	for n: Dictionary in nets:
		var cl: Array = n["cells"]
		var share: float = float(n["amount"]) / maxf(cl.size(), 1.0)
		for c: Vector2i in cl:
			_shares[c] = [n["fluid"], share]


func _rebuild() -> void:
	_dirty = false
	nets.clear()
	_net_of.clear()
	for start: Vector2i in cells:
		if _net_of.has(start):
			continue
		var idx: int = nets.size()
		var list: Array[Vector2i] = [start]
		_net_of[start] = idx
		var head: int = 0
		while head < list.size():
			var c: Vector2i = list[head]
			head += 1
			for d: Vector2i in DIRS:
				var n: Vector2i = c + d
				if cells.has(n) and not _net_of.has(n):
					_net_of[n] = idx
					list.append(n)
		# Inhalt aus den alten Zellen übernehmen (bei zwei Flüssigkeiten gewinnt die grössere Menge)
		var by_fluid: Dictionary = {}
		for c: Vector2i in list:
			if _shares.has(c) and not str(_shares[c][0]).is_empty():
				by_fluid[_shares[c][0]] = float(by_fluid.get(_shares[c][0], 0.0)) + float(_shares[c][1])
		var fluid: String = ""
		var amount: float = 0.0
		for f: String in by_fluid:
			if float(by_fluid[f]) > amount:
				fluid = f
				amount = by_fluid[f]
		nets.append({"cells": list, "fluid": fluid, "amount": minf(amount, list.size() * cap_per_cell),
				"budget": 0.0, "moved": 0})
	_shares.clear()


## Für den Spielstand: Rohrzellen und pro Netz Flüssigkeit und Menge (an einer Zelle des Netzes).
func get_state() -> Dictionary:
	_ensure()
	var c: Array = []
	for cell: Vector2i in cells:
		c.append([cell.x, cell.y])
	var fill: Array = []
	for n: Dictionary in nets:
		if not str(n["fluid"]).is_empty():
			var first: Vector2i = n["cells"][0]
			fill.append({"cell": [first.x, first.y], "fluid": n["fluid"], "amount": n["amount"]})
	return {"cells": c, "fill": fill}


func set_state(d: Dictionary) -> void:
	cells.clear()
	_shares.clear()
	var cl: Array = d["cells"] if d.get("cells") is Array else []
	for e: Variant in cl:
		if e is Array and (e as Array).size() == 2:
			cells[Vector2i(int(e[0]), int(e[1]))] = true
	_rebuild()
	var fl: Array = d["fill"] if d.get("fill") is Array else []
	for e: Variant in fl:
		if e is Dictionary and e.get("cell") is Array and (e["cell"] as Array).size() == 2:
			var n: Dictionary = net_at(Vector2i(int(e["cell"][0]), int(e["cell"][1])))
			if not n.is_empty():
				n["fluid"] = str(e.get("fluid", ""))
				n["amount"] = clampf(float(e.get("amount", 0.0)), 0.0, capacity(n))
