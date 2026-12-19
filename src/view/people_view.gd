class_name PeopleView
extends Node3D
## Draws people: factory workers standing at their machines and passers-by
## in the city streets. Only a picture of the numbers (concept: zoom/LOD);
## nothing here feeds back into the simulation.

const WORK_COLORS: Array[String] = ["#e0902f", "#d9d34a", "#e0e0e0", "#5aa6d6"]   ## hi-vis vests
const CITY_COLORS: Array[String] = ["#b5523b", "#3b6fb5", "#6a8f4e", "#8a6ab5", "#c9a24a", "#4a4f57"]

var _workers: Array[Dictionary] = []   ## {"node", "machine": SimMachine, "bob": float}
var _walkers: Array[Dictionary] = []   ## {"node", "seg", "last": Vector2}
var _t := 0.0
var _height := 1.8
var _speed := 1.4
var _ground := 0.0


## One person of [param height] metres: legs, torso in [param color], head.
## Origin at the feet.
static func figure(color: Color, height: float = 1.8) -> Node3D:
	var n := Node3D.new()
	var k := height / 1.8
	var legs := MeshInstance3D.new()
	var lm := CapsuleMesh.new()
	lm.radius = 0.13 * k
	lm.height = 0.85 * k
	lm.radial_segments = 8
	lm.rings = 2
	legs.mesh = lm
	legs.position.y = 0.425 * k
	legs.material_override = VisualFactory.material(Color("#2c3138"))
	n.add_child(legs)
	var body := MeshInstance3D.new()
	var bm := CapsuleMesh.new()
	bm.radius = 0.2 * k
	bm.height = 0.8 * k
	bm.radial_segments = 8
	bm.rings = 2
	body.mesh = bm
	body.position.y = 1.15 * k
	body.material_override = VisualFactory.material(color)
	n.add_child(body)
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.12 * k
	hm.height = 0.24 * k
	hm.radial_segments = 8
	hm.rings = 4
	head.mesh = hm
	head.position.y = 1.64 * k
	head.material_override = VisualFactory.material(Color("#d9b08c"))
	n.add_child(head)
	return n


## Crew of one floor: [param origin] is the floor's world position, [param cell]
## the cell size. Rebuilds from scratch (call when the layout changes).
func build_crew(world: WorldSim, sim: FactorySim, floor_idx: int, plot_seed: int, cell: float) -> void:
	_clear()
	_height = float(world.reg.bal("people", "figure_height", 1.8))
	var taken: Dictionary = {}
	var budget := int(world.reg.bal("people", "max_per_plot", 60))
	var ids: Array = sim.machines.keys()
	ids.sort()
	for id: int in ids:
		var m: SimMachine = sim.machines[id]
		var real := world.economy.machine_workers(m.def_id) if world.economy != null else 1
		var n := mini(PeopleLayout.shown_workers(real, world.reg), budget)
		for c: Vector2i in PeopleLayout.station_cells(sim, m, n, floor_idx + plot_seed, taken):
			budget -= 1
			var col := Color(WORK_COLORS[int(PeopleLayout.hash01(c.x, c.y, plot_seed) * WORK_COLORS.size()) % WORK_COLORS.size()])
			var node := figure(col, _height)
			var pos := Vector3((c.x + 0.5) * cell, 0.0, (c.y + 0.5) * cell)
			var mc := Vector3((m.origin.x + m.size.x * 0.5) * cell, 0.0, (m.origin.y + m.size.y * 0.5) * cell)
			node.position = pos
			node.rotation.y = atan2(mc.x - pos.x, mc.z - pos.z)
			add_child(node)
			_workers.append({"node": node, "machine": m, "bob": PeopleLayout.hash01(c.x, c.y, 3) * TAU})


## Passers-by of every city on the map.
func build_city(world: WorldSim, pm: float, ground_y: float) -> void:
	_clear()
	_ground = ground_y
	_height = float(world.reg.bal("people", "figure_height", 1.8))
	_speed = float(world.reg.bal("people", "walk_speed", 1.4))
	var lot := pm / 4.0
	for ci in world.cities.size():
		var city: SimCity = world.cities[ci]
		var parcels: Array = world.region.cities[ci]["parcels"]
		for i in PeopleLayout.walker_count(city.population, world.reg):
			var seg := PeopleLayout.street_segment(parcels, pm, lot, i, ci)
			if seg.is_empty():
				continue
			var col := Color(CITY_COLORS[int(PeopleLayout.hash01(i, ci, 21) * CITY_COLORS.size()) % CITY_COLORS.size()])
			var node := figure(col, _height)
			add_child(node)
			_walkers.append({"node": node, "seg": seg, "last": Vector2.ZERO})
	_move_walkers()


func count() -> int:
	return _workers.size() + _walkers.size()


func _clear() -> void:
	for c in get_children():
		c.queue_free()
	_workers.clear()
	_walkers.clear()


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	for w: Dictionary in _workers:
		var m: SimMachine = w["machine"]
		var node: Node3D = w["node"]
		# Working crews sway a little; waiting ones stand still.
		var amp := 0.05 if m.state == SimMachine.State.WORKING else 0.0
		node.position.y = absf(sin(_t * 5.0 + float(w["bob"]))) * amp
	_move_walkers()


func _move_walkers() -> void:
	for w: Dictionary in _walkers:
		var node: Node3D = w["node"]
		var p := PeopleLayout.walk_pos(w["seg"], _t, _speed)
		var last: Vector2 = w["last"]
		if last != Vector2.ZERO and p.distance_to(last) > 0.001:
			node.rotation.y = atan2(p.x - last.x, p.y - last.y)
		w["last"] = p
		node.position = Vector3(p.x, _ground + absf(sin(_t * 8.0)) * 0.04, p.y)
