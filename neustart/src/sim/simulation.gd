## Lässt alle Sim-Objekte laufen, aber nur im Live-Modus. Im Edit-Modus steht die Zeit still.
## Verbindet Gebäude und Bänder: Gebäude legen Ware auf das Band vor ihrem Ausgang,
## Bänder liefern am Ende in den Eingang eines Gebäudes.
## Misst ausserdem den Ist-Durchsatz jeder Maschine und jedes Ausgangs-Docks.
class_name Simulation
extends Node

var mode: ModeState
var buildings: BuildingGrid
var belts: BeltSystem
## Gebäude-id -> SimDock, SimMachine, SimUnpacker oder SimPalletizer (alles mit tick(dt))
var objects: Dictionary = {}
## Gleitendes Messfenster in Sekunden (aus data/stats.json).
var window_s: float = 30.0
## Vergangene Sim-Zeit in Sekunden (läuft nur im Live-Modus).
var time: float = 0.0
var _meters: Dictionary = {}  # Gebäude-id -> RateMeter
var _shares: Dictionary = {}  # Gebäude-id -> {Zustand: Zeitanteil 0..1} (gleitend über window_s)
## Geld: Verkauf am Ausgang, Einkauf am Eingang. Darf null sein (Tests ohne Geld).
var economy: Economy
var _profit_meter: RateMeter
## Gebäudetyp -> Unterhalt pro Minute (aus data/buildings.json).
var upkeep_per_min: Dictionary = {}
## Zeitsteuerung (Konzept: Pause + feste Stufen 1x, 2x, 4x).
const SPEEDS: Array[int] = [1, 2, 4]
var speed: int = 1
var paused: bool = false
## Staplerwege und Stapler (darf null sein, z. B. in Tests ohne Lager).
var forklifts: ForkliftSystem
## Unterhalt pro Stapler und Minute (aus data/forklifts.json).
var forklift_upkeep_per_min: float = 0.0
## Paletten-ids -> true (nur Paletten fahren auf Staplern).
var pallet_ids: Dictionary = {}
## Flüssigkeiten -> true: laufen nur durch Rohre, nie auf Bändern.
var liquid_ids: Dictionary = {}
## Rohrleitungen (darf null sein).
var pipes: PipeSystem
## Unterhalt pro Rohrzelle und Minute (aus data/pipes.json).
var pipe_upkeep_per_min: float = 0.0

signal time_changed(paused: bool, speed: int)


func _physics_process(delta: float) -> void:
	if mode.is_edit or paused:
		return
	# Schneller laufen = mehrere gleich grosse Schritte, damit die Rechnung genau bleibt
	for i in speed:
		step(delta)


## Setzt die Geschwindigkeit (nur 1, 2 oder 4). Gibt false zurück bei anderem Wert.
func set_speed(value: int) -> bool:
	if not SPEEDS.has(value):
		return false
	speed = value
	time_changed.emit(paused, speed)
	return true


func set_paused(value: bool) -> void:
	paused = value
	time_changed.emit(paused, speed)


## Ein Simulationsschritt (auch für Tests ohne Szene).
func step(delta: float) -> void:
	time += delta
	for o: Variant in objects.values():
		var d := o as SimDock
		var before: int = d.buffer if d != null and d.is_input else 0
		o.tick(delta)
		if economy != null and d != null and d.is_input:
			for i in d.buffer - before:
				economy.buy(d.product_id)
	_track_states(delta)
	belts.tick(delta, _sink)
	_push_outputs()
	if forklifts != null:
		forklifts.tick(delta, self)
	if pipes != null:
		pipes.tick(delta, self)
	_measure()
	if economy != null:
		economy.pay_upkeep(upkeep_total_per_min() * delta / 60.0)
		if _profit_meter == null:
			_profit_meter = RateMeter.new(economy.profit_window_s, time, economy.operating_total)
			_profit_meter.allow_negative = true
		_profit_meter.record(time, economy.operating_total)


## Summe aller laufenden Kosten pro Minute: Gebäude plus Bänder.
func upkeep_total_per_min() -> float:
	var total: float = 0.0
	for id: int in objects:
		total += float(upkeep_per_min.get(buildings.get_item(id).get("type", ""), 0.0))
	if economy != null:
		total += (belts.cells.size() + belts.bridges.size()) * economy.belt_upkeep_per_min
	if forklifts != null:
		total += forklifts.forklifts.size() * forklift_upkeep_per_min
	if pipes != null:
		total += pipes.cells.size() * pipe_upkeep_per_min
	return total


## Gewinn aus Verkauf minus Einkauf und Unterhalt pro Minute (ohne Baukosten).
func profit_per_min() -> float:
	return _profit_meter.per_min(time) if _profit_meter != null else 0.0


## Ist-Durchsatz eines Gebäudes in Stück pro Minute (Maschine: Ausstoss, Ausgangs-Dock: Annahme).
func rate_per_min(id: int) -> float:
	return (_meters[id] as RateMeter).per_min(time) if _meters.has(id) else 0.0


## Soll-Durchsatz in Stück pro Minute, wenn nie gewartet werden muss (nur Maschinen, sonst 0).
func target_per_min(id: int) -> float:
	var o: Variant = objects.get(id)
	if o is SimMachine:
		var m := o as SimMachine
		var total: float = 0.0
		for p: String in m.recipe_out:
			total += m.target_per_min(p)
		return total
	if o is SimUnpacker:
		return (o as SimUnpacker).target_per_min()
	if o is SimPalletizer:
		return (o as SimPalletizer).target_per_min()
	return 0.0


## Muss nach dem Entfernen eines Gebäudes gerufen werden, damit seine Messung verschwindet.
func forget(id: int) -> void:
	_shares.erase(id)
	objects.erase(id)
	_meters.erase(id)


func _measure() -> void:
	for id: int in objects:
		var amount: float = _amount(objects[id])
		if amount < 0.0:
			continue
		if not _meters.has(id):
			_meters[id] = RateMeter.new(window_s, time, amount)
		(_meters[id] as RateMeter).record(time, amount)


## Zeitanteile der Zustände (arbeitet, wartet, Ausgang voll ...) pro Gebäude, gleitend über
## das Messfenster: so sieht man, warum eine Maschine nicht ihr Soll schafft.
func _track_states(delta: float) -> void:
	var a: float = clampf(delta / maxf(window_s, 0.001), 0.0, 1.0)
	for id: int in objects:
		var o: Variant = objects[id]
		if not o.has_method("state"):
			continue
		var st: String = o.state()
		if not _shares.has(id):
			_shares[id] = {st: 1.0}
		var sh: Dictionary = _shares[id]
		if not sh.has(st):
			sh[st] = 0.0
		for k: String in sh:
			sh[k] = sh[k] * (1.0 - a) + (a if k == st else 0.0)


## Zeitanteile der Zustände eines Gebäudes, z.B. {"arbeitet": 0.6, "wartet": 0.4}.
func state_shares(id: int) -> Dictionary:
	return _shares.get(id, {})


## Gesamtmenge, deren Zuwachs gemessen wird. -1 = nicht messen.
## Maschine: fertige Stück plus der Anteil des laufenden Durchgangs, damit die Menge gleichmässig wächst.
## Ausgangs-Dock: angenommene Stück.
func _amount(o: Variant) -> float:
	if o is SimMachine:
		var m := o as SimMachine
		var per_cycle: float = 0.0
		for p: String in m.recipe_out:
			per_cycle += float(m.recipe_out[p])
		return (m.cycles_done + m.progress_ratio()) * per_cycle
	if o is SimDock and not (o as SimDock).is_input:
		return float((o as SimDock).delivered)
	if o is SimUnpacker:
		return float((o as SimUnpacker).items_done)
	if o is SimLink and (o as SimLink).is_sender:
		return float((o as SimLink).sent)
	if o is SimPalletizer:
		var pz := o as SimPalletizer
		return float(pz.pallets_done) + pz.progress_ratio()
	return -1.0


## Nimmt ein Gebäude an Zelle `target` ein Stück an, das sich in Richtung `move_dir` bewegt?
## Maschine, Entpacker, Palettierer: nur von hinten (Band läuft in ihre Ausgangsrichtung).
## Abgabe (Ausgangs-Dock): nur von innen, nimmt alles an und verkauft es.
func _sink(target: Vector2i, move_dir: Vector2i, product: String) -> bool:
	var id: int = buildings.building_at(target)
	if id < 0 or not objects.has(id):
		return false
	var dir: Vector2i = buildings.get_item(id)["dir"]
	var o: Variant = objects[id]
	if o is SimMachine or o is SimUnpacker or o is SimPalletizer:
		return move_dir == dir and o.accept(product)
	if o is SimLink and (o as SimLink).is_sender:
		return move_dir == -dir and (o as SimLink).accept(product)
	if o is SimDock and not (o as SimDock).is_input:
		if move_dir == -dir and (o as SimDock).accept_one():
			if economy != null:
				economy.sell(product)
			return true
		return false
	return false


## Jedes Gebäude mit fertiger Ware legt höchstens ein Stück pro Schritt auf ein freies Band vor seinem Ausgang.
func _push_outputs() -> void:
	for id: int in objects:
		var o: Variant = objects[id]
		var product: String = _ready_product(o)
		if product.is_empty():
			continue
		var item: Dictionary = buildings.get_item(id)
		var front: Vector2i = item["dir"]
		for cell: Vector2i in BuildingGrid.side_cells(item["rect"], front):
			# Das Band muss vom Gebäude weg führen, nicht hinein.
			if belts.has_belt(cell) and belts.cells[cell]["dir"] != -front and belts.can_insert(cell):
				if _take(o, product):
					belts.insert(cell, product)
				break


## Ware, die ein Gebäude gerade abgeben kann (für Bänder und Stapler), sonst "".
func ready_product(o: Variant) -> String:
	return _ready_product(o)


## Nimmt eine fertige Ware aus einem Gebäude (Gegenstück zu ready_product).
func take_from(o: Variant, product: String) -> bool:
	return _take(o, product)


func _ready_product(o: Variant) -> String:
	# Flüssigkeiten gehen nur ins Rohr (PipeSystem), nie aufs Band.
	if o is SimDock:
		var d := o as SimDock
		return d.product_id if d.is_input and d.buffer > 0 and not liquid_ids.has(d.product_id) else ""
	if o is SimMachine:
		for p: String in (o as SimMachine).out_buffer:
			if (o as SimMachine).out_buffer[p] > 0 and not liquid_ids.has(p):
				return p
	if o is SimUnpacker or o is SimPalletizer or o is SimLink:
		var r: String = o.ready_product()
		return "" if liquid_ids.has(r) else r
	return ""


func _take(o: Variant, product: String) -> bool:
	if o is SimDock:
		return (o as SimDock).take_one()
	return o.take_output(product)
