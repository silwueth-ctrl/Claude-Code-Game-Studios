class_name RegionView
extends Node3D
## Draws the Phase-1 map region: terrain per parcel, parcel grid, owned land,
## mountains, forest, lake and the city (placeholder houses). Factories are
## drawn by their PlotViews on top. Read-only on [RegionMap].

const CELL := VisualFactory.CELL
const GROUND_Y := -0.06

var world: WorldSim
var region: RegionMap
var _terrain: MeshInstance3D
var _people: PeopleView           ## passers-by in the cities (close zoom only)
var _owned: MeshInstance3D
var _hover: MeshInstance3D
var _select: MeshInstance3D
var _trees: MultiMeshInstance3D
var _trunks: MultiMeshInstance3D
var _sig := ""
var _roads: MeshInstance3D
var _rails: MeshInstance3D
var _road_preview: MeshInstance3D
var _plan_preview: MeshInstance3D   ## new segments of the route plan being looked at
var _sites: Node3D                ## deposits and Förderanlagen
var _piles: Dictionary = {}       ## mine parcel -> Node3D whose scale shows the stock
var _trucks: Dictionary = {}      ## truck id -> Node3D
var _truck_root: Node3D
var _route_lines: MeshInstance3D
var _route_sig := ""
var selected_truck := -1          ## truck id highlighted (or -1)
var _scout_root: Node3D           ## scout drones and their search rings
var _scouts: Dictionary = {}      ## scout id -> Node3D
var _scout_line: MeshInstance3D   ## flight path of the scouts that are out
var _hub_piles: Dictionary = {}   ## parcel -> stock heap node of a Umladestelle
var _power: Node3D                ## power lines, pylons, feed point, plants
var _rotors: Array[Node3D] = []   ## wind turbine rotors (turn in _process)

## Power lines run this far beside the parcel border, so they don't sit on a road.
const LINE_OFFSET := 5.5
const RAIL_OFFSET := -4.6             ## railway lies beside the road (the other side from power lines)
const RAIL_W := 3.4                   ## width of the ballast bed in metres
const PYLON_H := 13.0


func setup(w: WorldSim) -> void:
	world = w
	region = w.region
	_build_terrain()
	_build_mountains()
	_build_city()
	_people = PeopleView.new()
	_people.visible = false
	add_child(_people)
	_people.build_city(w, parcel_m(), GROUND_Y)
	_owned = MeshInstance3D.new()
	add_child(_owned)
	_roads = MeshInstance3D.new()
	_roads.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_roads)
	_rails = MeshInstance3D.new()
	_rails.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rails)
	_road_preview = MeshInstance3D.new()
	_road_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_road_preview.visible = false
	add_child(_road_preview)
	_sites = Node3D.new()
	add_child(_sites)
	_power = Node3D.new()
	add_child(_power)
	_truck_root = Node3D.new()
	add_child(_truck_root)
	_scout_root = Node3D.new()
	add_child(_scout_root)
	_plan_preview = MeshInstance3D.new()
	_plan_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_plan_preview.visible = false
	add_child(_plan_preview)
	_route_lines = MeshInstance3D.new()
	_route_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_route_lines)
	_hover = _frame_mesh(Color(1, 1, 1, 0.9))
	_select = _frame_mesh(Color(UiTheme.ACCENT, 1.0))
	_hover.visible = false
	_select.visible = false
	refresh()


## Shows the passers-by only when the camera is close (zoom/LOD).
func set_people_visible(on: bool) -> void:
	if _people != null and _people.visible != on:
		_people.visible = on


## Camera distance below which passers-by appear on the map.
func people_distance() -> float:
	return float(world.reg.bal("people", "show_distance_city", 110.0))


## Side of one parcel in metres.
func parcel_m() -> float:
	return region.parcel_cells * CELL


## Rebuilds what depends on ownership and sites (owned frames, forest).
func refresh() -> void:
	var sig := "%s|%s|%s|%s|%s|%s|%s|%d" % [region.owned.keys(), region.sites.keys(), region.mines.keys(), region.roads.size(), region.rails.size(), region.power_lines.keys(), region.plants.keys() + region.hubs.keys(), region.known.size()]
	if sig == _sig:
		return
	_sig = sig
	_build_owned()
	_build_forest()
	_build_roads()
	_build_rails()
	_build_sites()
	_build_power()


func _process(delta: float) -> void:
	_update_trucks()
	_update_scouts(delta)
	for r in _rotors:
		r.rotate_object_local(Vector3.FORWARD, delta * 1.6)
	for hp: Vector2i in _hub_piles:
		var hb: SimHub = region.hubs.get(hp)
		if hb != null:
			(_hub_piles[hp] as Node3D).scale = Vector3(1.0, 0.05 + 0.95 * clampf(hb.total_pallets() / maxf(hb.capacity_pallets, 1.0), 0.0, 1.0), 1.0)
	for p: Vector2i in _piles:
		var m: SimMine = region.mines.get(p)
		if m != null:
			var f := clampf(m.stock / maxf(m.capacity, 1.0), 0.0, 1.0)
			(_piles[p] as Node3D).scale = Vector3(1.0, 0.08 + 0.92 * f, 1.0) if m.liquid else Vector3.ONE * (0.25 + 0.75 * f)


## Truck scale on the map (the model is built small, for the dock).
const TRUCK_SCALE := 3.2
const LANE := 1.8

## Trucks drive on the right lane of the road; they are the playback of
## the route's pallet flow (no collisions).
func _update_trucks() -> void:
	var fleet: TruckFleet = world.fleet
	if fleet == null:
		return
	var seen := {}
	var sig := ""
	for r: Dictionary in fleet.routes:
		sig += "%d:%d;" % [int(r["id"]), (r["path"] as Array).size()]
		for t: Dictionary in r["trucks"]:
			var id := int(t["id"])
			seen[id] = true
			var train := TruckFleet.mode_of(r) == TruckFleet.MODE_TRAIN
			var n: Node3D = _trucks.get(id)
			if n == null:
				n = _train_node() if train else _truck_node()
				_truck_root.add_child(n)
				_trucks[id] = n
			var pose: Array = fleet.truck_pose(r, t)
			var pos: Vector3 = pose[0]
			var dir: Vector3 = pose[1]
			var right := Vector3(-dir.z, 0, dir.x)
			if train:
				n.position = pos + Vector3(RAIL_OFFSET, 0, RAIL_OFFSET) + Vector3(0, GROUND_Y + 0.35, 0)
			else:
				n.position = pos + right * LANE + Vector3(0, GROUND_Y + 0.15, 0)
			n.rotation.y = atan2(-dir.z, dir.x)
			var cargo: Node3D = n.get_node_or_null("Ladung")
			if cargo:
				cargo.visible = float(t["units"]) > 0.0
			var mark: Node3D = n.get_node_or_null("Auswahl")
			if mark:
				mark.visible = id == selected_truck
	for id: int in _trucks.keys():
		if not seen.has(id):
			(_trucks[id] as Node).queue_free()
			_trucks.erase(id)
	if sig != _route_sig:
		_route_sig = sig
		_build_route_lines()


## Scouts fly in a straight line (the drone model is built big enough to see
## from the map); a ring on the ground shows how far it finds deposits.
func _update_scouts(delta: float) -> void:
	var fleet: ScoutFleet = world.scouts
	if fleet == null:
		return
	var pm := parcel_m()
	var seen := {}
	for sc: Dictionary in fleet.scouts:
		var id := int(sc["id"])
		seen[id] = true
		var n: Node3D = _scouts.get(id)
		if n == null:
			n = _scout_node(fleet.radius() * pm)
			_scout_root.add_child(n)
			_scouts[id] = n
		var pos: Vector2 = sc["pos"]
		var out := String(sc["state"]) != "bereit"
		var goal: Vector2 = sc["target"] if String(sc["state"]) == "hin" else sc["home"]
		n.position = Vector3(pos.x * pm, GROUND_Y + 14.0, pos.y * pm)
		if out and pos.distance_to(goal) > 0.01:
			var d := (goal - pos).normalized()
			n.rotation.y = atan2(-d.y, d.x)
		(n.get_node("Ring") as Node3D).visible = out
		(n.get_node("Ring") as Node3D).position.y = -13.9
		(n.get_node("Rotor") as Node3D).rotate_y(delta * 18.0)
		n.visible = out or sc["state"] == "bereit"
	for id: int in _scouts.keys():
		if not seen.has(id):
			(_scouts[id] as Node).queue_free()
			_scouts.erase(id)


func _scout_node(ring_radius: float) -> Node3D:
	var n := Node3D.new()
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(15.0, 4.2, 7.2)
	body.mesh = bm
	body.material_override = VisualFactory.material(Color("#d9dde2"))
	n.add_child(body)
	var nose := MeshInstance3D.new()
	var nm := BoxMesh.new()
	nm.size = Vector3(4.2, 3.0, 4.8)
	nose.mesh = nm
	nose.position = Vector3(8.4, 0, 0)
	nose.material_override = VisualFactory.material(UiTheme.ACCENT)
	n.add_child(nose)
	var rotor := Node3D.new()
	rotor.name = "Rotor"
	rotor.position.y = 3.6
	var blade := MeshInstance3D.new()
	var blm := BoxMesh.new()
	blm.size = Vector3(27.0, 0.36, 2.1)
	blade.mesh = blm
	blade.material_override = VisualFactory.material(Color("#2c3138"))
	rotor.add_child(blade)
	var blade2 := blade.duplicate() as MeshInstance3D
	blade2.rotation.y = PI / 2.0
	rotor.add_child(blade2)
	n.add_child(rotor)
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var tm := TorusMesh.new()
	tm.inner_radius = ring_radius - 1.2
	tm.outer_radius = ring_radius
	tm.rings = 48
	tm.ring_segments = 4
	ring.mesh = tm
	ring.scale = Vector3(1, 0.05, 1)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.material_override = VisualFactory.material(Color(UiTheme.TEAL, 0.7), true, true)
	n.add_child(ring)
	return n


func _truck_node() -> Node3D:
	var n := Node3D.new()
	var model := ModelCatalog.instance("fahrzeug:sattelzug", Vector2(5, 2))
	if model == null:
		model = Node3D.new()
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(4.5, 1.6, 1.6)
		box.mesh = bm
		box.position.y = 0.8
		box.material_override = VisualFactory.material(Color("#d9dde2"))
		model.add_child(box)
	model.scale *= TRUCK_SCALE
	n.add_child(model)
	var cargo := MeshInstance3D.new()
	cargo.name = "Ladung"
	var cb := BoxMesh.new()
	cb.size = Vector3(7.0, 2.2, 4.0)
	cargo.mesh = cb
	cargo.material_override = VisualFactory.material(UiTheme.WAIT.darkened(0.25))
	cargo.position = Vector3(-1.2, 5.6, 0)
	n.add_child(cargo)
	var mark := MeshInstance3D.new()
	mark.name = "Auswahl"
	var cm := CylinderMesh.new()
	cm.top_radius = 9.0
	cm.bottom_radius = 9.0
	cm.height = 0.2
	mark.mesh = cm
	mark.material_override = VisualFactory.material(Color(UiTheme.ACCENT, 0.6), true, true)
	mark.visible = false
	n.add_child(mark)
	return n


## Freight train: a locomotive and three wagons in a row (the node points along +x).
func _train_node() -> Node3D:
	var n := Node3D.new()
	var body := VisualFactory.material(Color("#2f5d73"))
	var loco_mat := VisualFactory.material(Color("#c2582d"))
	var wagon_mat := VisualFactory.material(Color("#6b7378"))
	var load := Node3D.new()
	load.name = "Ladung"
	n.add_child(load)
	var lengths := [14.0, 12.0, 12.0, 12.0]
	var x := 0.0
	for i in lengths.size():
		var len: float = lengths[i]
		var car := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(len - 1.0, 3.4 if i == 0 else 2.0, 3.0)
		car.mesh = bm
		car.material_override = loco_mat if i == 0 else wagon_mat
		car.position = Vector3(x - len * 0.5, 1.2 + (1.7 if i == 0 else 1.0) * 0.5, 0)
		n.add_child(car)
		if i == 0:
			var cab := MeshInstance3D.new()
			var cm := BoxMesh.new()
			cm.size = Vector3(4.0, 1.4, 3.0)
			cab.mesh = cm
			cab.material_override = body
			cab.position = Vector3(x - 3.0, 4.6, 0)
			n.add_child(cab)
		else:
			var cargo := MeshInstance3D.new()
			var cb := BoxMesh.new()
			cb.size = Vector3(len - 3.0, 1.2, 2.4)
			cargo.mesh = cb
			cargo.material_override = VisualFactory.material(UiTheme.WAIT.darkened(0.25))
			cargo.position = Vector3(x - len * 0.5, 3.7, 0)
			load.add_child(cargo)
		x -= len
	var mark := MeshInstance3D.new()
	mark.name = "Auswahl"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 10.0
	cyl.bottom_radius = 10.0
	cyl.height = 0.2
	mark.mesh = cyl
	mark.position = Vector3(-20.0, 0, 0)
	mark.material_override = VisualFactory.material(Color(UiTheme.ACCENT, 0.6), true, true)
	mark.visible = false
	n.add_child(mark)
	return n


## Thin petrol lines along the roads each route uses.
func _build_route_lines() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	var pm := parcel_m()
	for r: Dictionary in world.fleet.routes:
		var path: Array = r["path"]
		for i in path.size() - 1:
			var a: Vector2i = path[i]
			var b: Vector2i = path[i + 1]
			var shift := Vector2(RAIL_OFFSET, RAIL_OFFSET) if TruckFleet.mode_of(r) == TruckFleet.MODE_TRAIN else Vector2.ZERO
			var pa := Vector2(a) * pm + shift
			var pb := Vector2(b) * pm + shift
			var lo := Vector2(minf(pa.x, pb.x), minf(pa.y, pb.y))
			var hi := Vector2(maxf(pa.x, pb.x), maxf(pa.y, pb.y))
			_rect(st, Rect2(lo - Vector2(0.5, 0.5), hi - lo + Vector2(1.0, 1.0)))
			any = true
	_route_lines.mesh = st.commit() if any else null
	_route_lines.position.y = GROUND_Y + 0.16
	_route_lines.material_override = VisualFactory.material(Color(UiTheme.TEAL, 0.8), true, true)


## Truck id nearest to [param point] (metres) within [param radius], or -1.
func truck_near(point: Vector3, radius: float = 12.0) -> int:
	var best := -1
	var bd := radius
	for id: int in _trucks:
		var d := (_trucks[id] as Node3D).position.distance_to(Vector3(point.x, (_trucks[id] as Node3D).position.y, point.z))
		if d < bd:
			bd = d
			best = id
	return best


## World position of road corner node [param n] (metres).
func node_pos(n: Vector2i) -> Vector3:
	return Vector3(n.x * parcel_m(), GROUND_Y, n.y * parcel_m())


## Preview of a road (or, with [param power], a power line) from corner
## [param a] to [param b] (green or red).
func show_road_preview(a: Vector2i, b: Vector2i, ok: bool, kind: String = "road") -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var power := kind == "power"
	var w := 2.5 if power else (RAIL_W if kind == "rail" else float(region.cfg.get("road", {}).get("width_m", 7.0)))
	var off := Vector3(LINE_OFFSET, 0, LINE_OFFSET) if power else (Vector3(RAIL_OFFSET, 0, RAIL_OFFSET) if kind == "rail" else Vector3.ZERO)
	var pa := node_pos(a) + off
	var pb := node_pos(b) + off
	var r := Rect2(Vector2(minf(pa.x, pb.x), minf(pa.z, pb.z)) - Vector2(w, w) * 0.5, Vector2(absf(pb.x - pa.x), absf(pb.z - pa.z)) + Vector2(w, w))
	_rect(st, r)
	_road_preview.mesh = st.commit()
	_road_preview.position.y = GROUND_Y + 0.25
	_road_preview.material_override = VisualFactory.material(Color(UiTheme.OK, 0.55) if ok else Color(UiTheme.BAD, 0.55), true, true)
	_road_preview.visible = true


## Shows the segments a route plan would build ([param rail]: railway) in green;
## no segments hides it.
func show_plan_preview(segments: Array, rail: bool, rail_segments: Array = []) -> void:
	if segments.is_empty() and rail_segments.is_empty():
		_plan_preview.visible = false
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_preview_rects(st, segments, rail)
	_preview_rects(st, rail_segments, true)
	_plan_preview.mesh = st.commit()
	_plan_preview.position.y = GROUND_Y + 0.3
	_plan_preview.material_override = VisualFactory.material(Color(UiTheme.OK, 0.7), true, true)
	_plan_preview.visible = true


func _preview_rects(st: SurfaceTool, segments: Array, rail: bool) -> void:
	var w := RAIL_W if rail else float(region.cfg.get("road", {}).get("width_m", 7.0))
	var off := Vector3(RAIL_OFFSET, 0, RAIL_OFFSET) if rail else Vector3.ZERO
	for seg: Vector3i in segments:
		var ns := RegionMap.segment_nodes(seg)
		var pa := node_pos(ns[0]) + off
		var pb := node_pos(ns[1]) + off
		_rect(st, Rect2(Vector2(minf(pa.x, pb.x), minf(pa.z, pb.z)) - Vector2(w, w) * 0.5, Vector2(absf(pb.x - pa.x), absf(pb.z - pa.z)) + Vector2(w, w)))


func hide_road_preview() -> void:
	_road_preview.visible = false


func _build_roads() -> void:
	if region.roads.is_empty():
		_roads.mesh = null
		return
	var w := float(region.cfg.get("road", {}).get("width_m", 7.0))
	var pm := parcel_m()
	var asphalt := SurfaceTool.new()
	asphalt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var marks := SurfaceTool.new()
	marks.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nodes := {}
	for seg: Vector3i in region.roads:
		var ns := RegionMap.segment_nodes(seg)
		for n in ns:
			nodes[n] = true
		var a := Vector2(ns[0]) * pm
		if seg.z == RegionMap.EDGE_H:
			_rect(asphalt, Rect2(a.x, a.y - w * 0.5, pm, w))
			var x := a.x + w * 0.5 + 2.0
			while x + 4.0 < a.x + pm - w * 0.5:
				_rect(marks, Rect2(x, a.y - 0.15, 4.0, 0.3), 0.02)
				x += 8.0
		else:
			_rect(asphalt, Rect2(a.x - w * 0.5, a.y, w, pm))
			var y := a.y + w * 0.5 + 2.0
			while y + 4.0 < a.y + pm - w * 0.5:
				_rect(marks, Rect2(a.x - 0.15, y, 0.3, 4.0), 0.02)
				y += 8.0
	for n: Vector2i in nodes:
		var c := Vector2(n) * pm
		_rect(asphalt, Rect2(c.x - w * 0.5, c.y - w * 0.5, w, w), 0.005)
	var mesh := asphalt.commit()
	marks.commit(mesh)
	_roads.mesh = mesh
	_roads.position.y = GROUND_Y + 0.1
	_roads.set_surface_override_material(0, VisualFactory.material(Color("#3b3e42")))
	_roads.set_surface_override_material(1, VisualFactory.material(Color("#d9d6cc")))


## Railway: ballast bed with sleepers and two steel rails on every segment.
func _build_rails() -> void:
	if region.rails.is_empty():
		_rails.mesh = null
		return
	var pm := parcel_m()
	var off := Vector2(RAIL_OFFSET, RAIL_OFFSET)
	var bed := SurfaceTool.new()
	bed.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ties := SurfaceTool.new()
	ties.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steel := SurfaceTool.new()
	steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nodes := {}
	for seg: Vector3i in region.rails:
		var ns := RegionMap.segment_nodes(seg)
		for n in ns:
			nodes[n] = true
		var a := Vector2(ns[0]) * pm + off
		if seg.z == RegionMap.EDGE_H:
			_rect(bed, Rect2(a.x, a.y - RAIL_W * 0.5, pm, RAIL_W))
			var x := a.x + 1.0
			while x < a.x + pm:
				_rect(ties, Rect2(x, a.y - RAIL_W * 0.5 - 0.2, 0.6, RAIL_W + 0.4), 0.02)
				x += 2.0
			_rect(steel, Rect2(a.x, a.y - 0.95, pm, 0.22), 0.04)
			_rect(steel, Rect2(a.x, a.y + 0.73, pm, 0.22), 0.04)
		else:
			_rect(bed, Rect2(a.x - RAIL_W * 0.5, a.y, RAIL_W, pm))
			var y := a.y + 1.0
			while y < a.y + pm:
				_rect(ties, Rect2(a.x - RAIL_W * 0.5 - 0.2, y, RAIL_W + 0.4, 0.6), 0.02)
				y += 2.0
			_rect(steel, Rect2(a.x - 0.95, a.y, 0.22, pm), 0.04)
			_rect(steel, Rect2(a.x + 0.73, a.y, 0.22, pm), 0.04)
	for n: Vector2i in nodes:
		var c := Vector2(n) * pm + off
		_rect(bed, Rect2(c.x - RAIL_W * 0.5, c.y - RAIL_W * 0.5, RAIL_W, RAIL_W), 0.005)
	var mesh := bed.commit()
	ties.commit(mesh)
	steel.commit(mesh)
	_rails.mesh = mesh
	_rails.position.y = GROUND_Y + 0.12
	_rails.set_surface_override_material(0, VisualFactory.material(Color("#7d7468")))
	_rails.set_surface_override_material(1, VisualFactory.material(Color("#4a3b2e")))
	_rails.set_surface_override_material(2, VisualFactory.material(Color("#b9c0c6")))


## Pylon base position of corner node [param n] (beside the border).
func pylon_pos(n: Vector2i) -> Vector3:
	return node_pos(n) + Vector3(LINE_OFFSET, 0, LINE_OFFSET)


## Power lines (pylons + cables), the feed point and the power plants.
func _build_power() -> void:
	for c in _power.get_children():
		c.queue_free()
	_rotors.clear()
	var grid := world.grid
	if grid == null:
		return
	var steel := VisualFactory.material(Color("#9aa3ab"))
	var cable := VisualFactory.material(Color("#2b2f33"))
	var nodes := {}
	var st_p := SurfaceTool.new()
	st_p.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_c := SurfaceTool.new()
	st_c.begin(Mesh.PRIMITIVE_TRIANGLES)
	for seg: Vector3i in region.power_lines:
		var ns := RegionMap.segment_nodes(seg)
		nodes[ns[0]] = true
		nodes[ns[1]] = true
		var a := pylon_pos(ns[0])
		var b := pylon_pos(ns[1])
		var mid := (a + b) * 0.5
		_pylon(st_p, mid)
		for side in [-1.6, 1.6]:
			var o := Vector3(0, 0, side) if seg.z == RegionMap.EDGE_H else Vector3(side, 0, 0)
			for half: Array in [[a, mid], [mid, b]]:
				_beam(st_c, (half[0] as Vector3) + o + Vector3(0, PYLON_H - 0.4, 0), (half[1] as Vector3) + o + Vector3(0, PYLON_H - 0.4, 0), 0.12)
	for n: Vector2i in nodes:
		_pylon(st_p, pylon_pos(n))
	if not nodes.is_empty():
		var mp := MeshInstance3D.new()
		mp.mesh = st_p.commit()
		mp.material_override = steel
		_power.add_child(mp)
		var mc := MeshInstance3D.new()
		mc.mesh = st_c.commit()
		mc.material_override = cable
		mc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_power.add_child(mc)
	_feed_node()
	for q: Vector2i in region.plants:
		_plant_node(q)


## Lattice pylon: four legs and a cross arm.
func _pylon(st: SurfaceTool, base: Vector3) -> void:
	for dx in [-0.9, 0.9]:
		for dz in [-0.9, 0.9]:
			_beam(st, base + Vector3(dx, 0, dz), base + Vector3(dx * 0.3, PYLON_H, dz * 0.3), 0.22)
	_beam(st, base + Vector3(-2.0, PYLON_H - 0.2, 0), base + Vector3(2.0, PYLON_H - 0.2, 0), 0.3)
	_beam(st, base + Vector3(0, PYLON_H - 0.2, -2.0), base + Vector3(0, PYLON_H - 0.2, 2.0), 0.3)


## Box of thickness [param t] from [param a] to [param b].
static func _beam(st: SurfaceTool, a: Vector3, b: Vector3, t: float) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.001:
		return
	var f := d / l
	var up := Vector3.UP if absf(f.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var r := f.cross(up).normalized() * t * 0.5
	var u := r.cross(f).normalized() * t * 0.5
	var c := [a - r - u, a + r - u, a + r + u, a - r + u, b - r - u, b + r - u, b + r + u, b - r + u]
	var faces := [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7], [3, 2, 1, 0], [4, 5, 6, 7]]
	for fc: Array in faces:
		var p0: Vector3 = c[fc[0]]
		var p1: Vector3 = c[fc[1]]
		var p2: Vector3 = c[fc[2]]
		var p3: Vector3 = c[fc[3]]
		var n := (p1 - p0).cross(p2 - p0).normalized()
		st.set_normal(-n)
		st.add_vertex(p0)
		st.add_vertex(p2)
		st.add_vertex(p1)
		st.add_vertex(p0)
		st.add_vertex(p3)
		st.add_vertex(p2)


## Umspannwerk at the feed node: fenced yard with transformers and a label.
func _feed_node() -> void:
	var grid := world.grid
	if grid.feed_node.x < 0:
		return
	var node := Node3D.new()
	node.position = pylon_pos(grid.feed_node) + Vector3(5.0, 0, 5.0)
	_power.add_child(node)
	var pad := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(16, 0.3, 12)
	pad.mesh = pb
	pad.material_override = VisualFactory.material(Color("#8b8f94"))
	pad.position.y = 0.15
	node.add_child(pad)
	for i in 3:
		var tr := MeshInstance3D.new()
		var tb := BoxMesh.new()
		tb.size = Vector3(3.2, 4.0, 2.6)
		tr.mesh = tb
		tr.material_override = VisualFactory.material(Color("#5d6b5a"))
		tr.position = Vector3(-5.0 + i * 5.0, 2.3, -1.5)
		node.add_child(tr)
		var ins := MeshInstance3D.new()
		var ib := CylinderMesh.new()
		ib.top_radius = 0.35
		ib.bottom_radius = 0.35
		ib.height = 2.4
		ins.mesh = ib
		ins.material_override = VisualFactory.material(Color("#c9c3b5"))
		ins.position = tr.position + Vector3(0, 3.2, 0)
		node.add_child(ins)
	var house := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(6, 3.5, 3.5)
	house.mesh = hb
	house.material_override = VisualFactory.material(Color("#b9b2a2"))
	house.position = Vector3(3.0, 1.9, 3.6)
	node.add_child(house)
	var lbl := Label3D.new()
	lbl.text = grid.feed_name()
	lbl.font_size = 96
	lbl.pixel_size = 0.05
	lbl.outline_size = 18
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0, 14.0, 0)
	node.add_child(lbl)


## Power plant on parcel [param q]: three wind turbines with turning rotors.
func _plant_node(q: Vector2i) -> void:
	var pm := parcel_m()
	var node := Node3D.new()
	node.position = Vector3((q.x + 0.5) * pm, GROUND_Y, (q.y + 0.5) * pm)
	_power.add_child(node)
	var white := VisualFactory.material(Color("#e8e6e1"))
	var spots := [Vector3(-11, 0, -9), Vector3(10, 0, -4), Vector3(-3, 0, 11)]
	for sp: Vector3 in spots:
		var tower := MeshInstance3D.new()
		var tc := CylinderMesh.new()
		tc.top_radius = 0.6
		tc.bottom_radius = 1.2
		tc.height = 26.0
		tc.radial_segments = 10
		tower.mesh = tc
		tower.material_override = white
		tower.position = sp + Vector3(0, 13.0, 0)
		node.add_child(tower)
		var nac := MeshInstance3D.new()
		var nb := BoxMesh.new()
		nb.size = Vector3(1.6, 1.6, 4.0)
		nac.mesh = nb
		nac.material_override = white
		nac.position = sp + Vector3(0, 26.4, 0.6)
		node.add_child(nac)
		var rotor := Node3D.new()
		rotor.position = sp + Vector3(0, 26.4, -1.7)
		node.add_child(rotor)
		_rotors.append(rotor)
		for k in 3:
			var blade := MeshInstance3D.new()
			var bb := BoxMesh.new()
			bb.size = Vector3(0.8, 11.0, 0.25)
			blade.mesh = bb
			blade.material_override = white
			var arm := Node3D.new()
			arm.rotation.z = TAU * k / 3.0 + hash01(q.x, q.y, k)
			rotor.add_child(arm)
			blade.position = Vector3(0, 5.6, 0)
			arm.add_child(blade)
	var lbl := Label3D.new()
	lbl.text = "%s\n%d kW" % [String(region.plants[q]["name"]), int(world.grid.plant_def(String(region.plants[q]["type"])).get("kw", 0))]
	lbl.font_size = 96
	lbl.pixel_size = 0.05
	lbl.outline_size = 18
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0, 34.0, 0)
	node.add_child(lbl)


func _build_sites() -> void:
	for c in _sites.get_children():
		c.queue_free()
	_piles.clear()
	var reg := world.reg
	var pm := parcel_m()
	for p: Vector2i in region.deposits:
		if region.sites.has(p) or not region.is_known(p):
			continue
		var dep: Dictionary = region.deposits[p]
		var prod := String(dep["product"])
		var col := Color(String(reg.products.get(prod, {}).get("color", "#999999")))
		var centre := Vector3((p.x + 0.5) * pm, GROUND_Y, (p.y + 0.5) * pm)
		var node := Node3D.new()
		node.position = centre
		_sites.add_child(node)
		var unit := "L" if reg.is_liquid(prod) else "Stk"
		var lbl := Label3D.new()
		lbl.text = "%s\n%d %s/min" % [reg.display_name(prod), int(dep["rate_per_min"]), unit]
		lbl.font_size = 96
		lbl.pixel_size = 0.05
		lbl.outline_size = 18
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = false
		lbl.position = Vector3(0, 26.0, 0)
		lbl.modulate = Color(1, 1, 1, 0.95)
		node.add_child(lbl)
		if region.mines.has(p):
			_mine_node(node, region.mines[p], col)
		else:
			_deposit_node(node, p, col, reg.is_liquid(prod))
	_hub_piles.clear()
	for hp: Vector2i in region.hubs:
		_hub_node(hp)


## Umladestelle: concrete yard, a gantry crane, a heap of crates that grows with the stock.
func _hub_node(hp: Vector2i) -> void:
	var pm := parcel_m()
	var node := Node3D.new()
	node.position = Vector3((hp.x + 0.5) * pm, GROUND_Y, (hp.y + 0.5) * pm)
	_sites.add_child(node)
	var concrete := VisualFactory.material(Color("#7d8288"))
	var steel := VisualFactory.material(Color("#4c5560"))
	var accent := VisualFactory.material(UiTheme.ACCENT)
	var slab := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(pm * 0.8, 0.5, pm * 0.8)
	slab.mesh = sb
	slab.material_override = concrete
	slab.position.y = 0.25
	node.add_child(slab)
	for sx: float in [-12.0, 12.0]:
		for sz: float in [-6.0, 6.0]:
			var leg := MeshInstance3D.new()
			var lb := BoxMesh.new()
			lb.size = Vector3(1.0, 14.0, 1.0)
			leg.mesh = lb
			leg.material_override = steel
			leg.position = Vector3(sx, 7.5, sz)
			node.add_child(leg)
	for sz: float in [-6.0, 6.0]:
		var beam := MeshInstance3D.new()
		var bb := BoxMesh.new()
		bb.size = Vector3(25.0, 1.2, 1.2)
		beam.mesh = bb
		beam.material_override = accent
		beam.position = Vector3(0, 14.5, sz)
		node.add_child(beam)
	var heap := Node3D.new()
	heap.position = Vector3(0, 0.5, 0)
	node.add_child(heap)
	for i in 6:
		var crate := MeshInstance3D.new()
		var cb := BoxMesh.new()
		cb.size = Vector3(5.0, 3.0, 5.0)
		crate.mesh = cb
		crate.material_override = VisualFactory.material(Color.from_hsv(0.08 + 0.1 * float(i % 3), 0.35, 0.72))
		crate.position = Vector3(-7.0 + float(i % 3) * 7.0, 1.5 + (3.0 if i >= 3 else 0.0), 0.0)
		heap.add_child(crate)
	_hub_piles[hp] = heap
	var lbl := Label3D.new()
	lbl.text = region.hubs[hp].name
	lbl.font_size = 96
	lbl.pixel_size = 0.05
	lbl.outline_size = 18
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0, 24.0, 0)
	node.add_child(lbl)


## Unmined deposit: a few heaps (or a dark pool for a liquid) in the product colour.
func _deposit_node(node: Node3D, p: Vector2i, col: Color, liquid: bool) -> void:
	if liquid:
		var pool := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 7.0
		cm.bottom_radius = 7.0
		cm.height = 0.2
		cm.radial_segments = 10
		pool.mesh = cm
		pool.material_override = VisualFactory.material(col.darkened(0.45))
		pool.position.y = 0.12
		node.add_child(pool)
		return
	for i in 4:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 2.2 + 1.4 * hash01(p.x, p.y, 40 + i)
		cone.height = 2.0 + 1.6 * hash01(p.x, p.y, 50 + i)
		cone.radial_segments = 6
		cone.rings = 1
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.material_override = VisualFactory.material(col.darkened(0.2))
		mi.position = Vector3((hash01(p.x, p.y, 60 + i) - 0.5) * 14.0, cone.height * 0.5, (hash01(p.x, p.y, 70 + i) - 0.5) * 14.0)
		node.add_child(mi)


## Förderanlage: hall, headframe or pump, and a heap or tank that grows with the stock.
func _mine_node(node: Node3D, m: SimMine, col: Color) -> void:
	var concrete := VisualFactory.material(Color("#8b8f94"))
	var steel := VisualFactory.material(Color("#4c5560"))
	var accent := VisualFactory.material(UiTheme.ACCENT.darkened(0.35))
	var pad := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(34, 0.3, 34)
	pad.mesh = pb
	pad.material_override = VisualFactory.material(Color("#6f7378"))
	pad.position.y = 0.15
	node.add_child(pad)
	var hall := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(14, 7, 10)
	hall.mesh = hb
	hall.material_override = concrete
	hall.position = Vector3(-8, 3.8, -8)
	node.add_child(hall)
	var roof := MeshInstance3D.new()
	var rb := BoxMesh.new()
	rb.size = Vector3(14.6, 0.6, 10.6)
	roof.mesh = rb
	roof.material_override = accent
	roof.position = Vector3(-8, 7.5, -8)
	node.add_child(roof)
	if m.liquid:
		# Pump jack and a tank that fills up.
		var tank_base := Node3D.new()
		tank_base.position = Vector3(8, 0.3, 6)
		node.add_child(tank_base)
		var shell := MeshInstance3D.new()
		var sc := CylinderMesh.new()
		sc.top_radius = 5.0
		sc.bottom_radius = 5.0
		sc.height = 9.0
		sc.radial_segments = 16
		shell.mesh = sc
		shell.material_override = VisualFactory.material(Color(0.85, 0.87, 0.9, 0.35), true)
		shell.position.y = 4.5
		tank_base.add_child(shell)
		var fill := MeshInstance3D.new()
		var fc := CylinderMesh.new()
		fc.top_radius = 4.8
		fc.bottom_radius = 4.8
		fc.height = 8.8
		fc.radial_segments = 16
		fill.mesh = fc
		fill.material_override = VisualFactory.material(col)
		fill.position.y = 4.4
		var pivot := Node3D.new()
		pivot.add_child(fill)
		tank_base.add_child(pivot)
		_piles[m.parcel] = pivot
		var beam := MeshInstance3D.new()
		var bb := BoxMesh.new()
		bb.size = Vector3(9, 0.8, 0.8)
		beam.mesh = bb
		beam.material_override = steel
		beam.position = Vector3(8, 6.0, -8)
		beam.rotation.z = 0.25
		node.add_child(beam)
		var post := MeshInstance3D.new()
		var pbx := BoxMesh.new()
		pbx.size = Vector3(1.2, 5.6, 1.2)
		post.mesh = pbx
		post.material_override = steel
		post.position = Vector3(8, 3.1, -8)
		node.add_child(post)
	else:
		# Headframe with wheel, and the heap of what was mined.
		for sx: float in [-2.2, 2.2]:
			for sz: float in [-2.2, 2.2]:
				var leg := MeshInstance3D.new()
				var lb := BoxMesh.new()
				lb.size = Vector3(1.1, 16, 1.1)
				leg.mesh = lb
				leg.material_override = steel
				leg.position = Vector3(8 + sx, 8.0, -8 + sz)
				node.add_child(leg)
		for hy: float in [5.0, 10.0, 15.0]:
			var ring := MeshInstance3D.new()
			var rbx := BoxMesh.new()
			rbx.size = Vector3(5.5, 0.6, 5.5)
			ring.mesh = rbx
			ring.material_override = steel
			ring.position = Vector3(8, hy, -8)
			node.add_child(ring)
		var wheel := MeshInstance3D.new()
		var wc := CylinderMesh.new()
		wc.top_radius = 3.2
		wc.bottom_radius = 3.2
		wc.height = 0.8
		wc.radial_segments = 14
		wheel.mesh = wc
		wheel.material_override = accent
		wheel.rotation.x = PI * 0.5
		wheel.position = Vector3(8, 18.5, -8)
		node.add_child(wheel)
		var heap := Node3D.new()
		heap.position = Vector3(5, 0.3, 7)
		node.add_child(heap)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 7.0
		cone.height = 6.0
		cone.radial_segments = 9
		cone.rings = 1
		var hm := MeshInstance3D.new()
		hm.mesh = cone
		hm.material_override = VisualFactory.material(col.darkened(0.15))
		hm.position.y = 3.0
		heap.add_child(hm)
		_piles[m.parcel] = heap


## Shows the hover frame on parcel [param p] (span parcels), or hides it.
func show_hover(p: Vector2i, span: int = 1, ok: bool = true) -> void:
	_hover.visible = region.in_bounds(p)
	_place_frame(_hover, p, span)
	(_hover.material_override as StandardMaterial3D).albedo_color = Color(1, 1, 1, 0.9) if ok else Color(UiTheme.BAD, 0.95)


func hide_hover() -> void:
	_hover.visible = false


## Marks the selected parcel(s), or hides the mark for (-1, -1).
func show_selection(p: Vector2i, span: int = 1) -> void:
	_select.visible = region.in_bounds(p)
	_place_frame(_select, p, span)


func _place_frame(mi: MeshInstance3D, p: Vector2i, span: int) -> void:
	var pm := parcel_m()
	mi.position = Vector3(p.x * pm, GROUND_Y + 0.08, p.y * pm)
	mi.scale = Vector3(span, 1.0, span)


func _frame_mesh(color: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pm := parcel_m()
	var w := 0.9
	_rect(st, Rect2(0, 0, pm, w))
	_rect(st, Rect2(0, pm - w, pm, w))
	_rect(st, Rect2(0, w, w, pm - 2 * w))
	_rect(st, Rect2(pm - w, w, w, pm - 2 * w))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = VisualFactory.material(color, true, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


static func _rect(st: SurfaceTool, r: Rect2, y: float = 0.0) -> void:
	var a := Vector3(r.position.x, y, r.position.y)
	var b := Vector3(r.end.x, y, r.position.y)
	var c := Vector3(r.end.x, y, r.end.y)
	var d := Vector3(r.position.x, y, r.end.y)
	st.set_normal(Vector3.UP)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)


## Deterministic 0..1 noise per parcel (colour variation, tree places).
static func hash01(x: int, y: int, salt: int = 0) -> float:
	var h := (x * 73856093) ^ (y * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float(absi(h) % 10007) / 10007.0


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pm := parcel_m()
	var line := 0.35
	for y in region.size.y:
		for x in region.size.x:
			var p := Vector2i(x, y)
			var t := region.terrain(p)
			var col := Color(String(t.get("color", "#8aa765")))
			col = col.lightened(0.025 * hash01(x, y)) if hash01(x, y, 1) > 0.5 else col.darkened(0.035 * hash01(x, y))
			var depth := -0.9 if region.terrain_id(p) == "wasser" else 0.0
			st.set_color(col)
			_rect(st, Rect2(x * pm + line, y * pm + line, pm - 2 * line, pm - 2 * line), depth)
			# Parcel border: a slightly darker seam (none on water).
			st.set_color(col.darkened(0.18) if depth == 0.0 else col)
			_rect(st, Rect2(x * pm, y * pm, pm, line), depth)
			_rect(st, Rect2(x * pm, y * pm + pm - line, pm, line), depth)
			_rect(st, Rect2(x * pm, y * pm + line, line, pm - 2 * line), depth)
			_rect(st, Rect2(x * pm + pm - line, y * pm + line, line, pm - 2 * line), depth)
	_terrain = MeshInstance3D.new()
	_terrain.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	_terrain.material_override = mat
	_terrain.position.y = GROUND_Y
	add_child(_terrain)
	# Lake shore: water parcels sit lower, a sandy rim around them.
	var shore := SurfaceTool.new()
	shore.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in region.size.y:
		for x in region.size.x:
			if region.terrain_id(Vector2i(x, y)) != "wasser":
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if region.in_bounds(q) and region.terrain_id(q) != "wasser":
					_wall(shore, Vector2(x, y) * pm, d, pm, -0.9, GROUND_Y)
	var shore_mi := MeshInstance3D.new()
	shore_mi.mesh = shore.commit()
	shore_mi.material_override = VisualFactory.material(Color("#8f8466"))
	add_child(shore_mi)


## Vertical strip on the side [param d] of the parcel at [param o].
static func _wall(st: SurfaceTool, o: Vector2, d: Vector2i, pm: float, y0: float, y1: float) -> void:
	var a: Vector2
	var b: Vector2
	match d:
		Vector2i(1, 0):
			a = o + Vector2(pm, 0)
			b = o + Vector2(pm, pm)
		Vector2i(-1, 0):
			a = o + Vector2(0, pm)
			b = o
		Vector2i(0, 1):
			a = o + Vector2(pm, pm)
			b = o + Vector2(0, pm)
		_:
			a = o
			b = o + Vector2(pm, 0)
	var n := Vector3(-d.x, 0, -d.y)
	st.set_normal(n)
	st.add_vertex(Vector3(a.x, y0, a.y))
	st.add_vertex(Vector3(b.x, y0, b.y))
	st.add_vertex(Vector3(b.x, y1, b.y))
	st.add_vertex(Vector3(a.x, y0, a.y))
	st.add_vertex(Vector3(b.x, y1, b.y))
	st.add_vertex(Vector3(a.x, y1, a.y))


func _build_mountains() -> void:
	var pm := parcel_m()
	var rock := VisualFactory.material(Color("#4d4a45"))
	var dark := VisualFactory.material(Color("#403d39"))
	var snow := VisualFactory.material(Color("#c9ccd0"))
	for y in region.size.y:
		for x in region.size.x:
			if region.terrain_id(Vector2i(x, y)) != "berg":
				continue
			# Inner mountain parcels (with mountain neighbours) are higher.
			var n := 0
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if region.terrain_id(Vector2i(x, y) + d) == "berg" or not region.in_bounds(Vector2i(x, y) + d):
					n += 1
			for i in 2:
				var h := (14.0 + 26.0 * hash01(x, y, 3 + i)) * (0.6 + 0.15 * n)
				var r := pm * (0.42 + 0.14 * hash01(x, y, 7 + i))
				var cone := CylinderMesh.new()
				cone.top_radius = 0.0
				cone.bottom_radius = r
				cone.height = h
				cone.radial_segments = 6 + i
				cone.rings = 1
				var mi := MeshInstance3D.new()
				mi.mesh = cone
				mi.material_override = rock if i == 0 else dark
				var off := Vector2(hash01(x, y, 11 + i) - 0.5, hash01(x, y, 13 + i) - 0.5) * pm * 0.4
				mi.position = Vector3((x + 0.5) * pm + off.x, GROUND_Y + h * 0.5, (y + 0.5) * pm + off.y)
				mi.rotation.y = hash01(x, y, 17 + i) * TAU
				add_child(mi)
				if h > 26.0:
					var cap := CylinderMesh.new()
					cap.top_radius = 0.0
					cap.bottom_radius = r * 0.22
					cap.height = h * 0.22
					cap.radial_segments = cone.radial_segments
					cap.rings = 1
					var ci := MeshInstance3D.new()
					ci.mesh = cap
					ci.material_override = snow
					ci.position = Vector3(0, h * 0.5 - h * 0.11 + 0.05, 0)
					mi.add_child(ci)


func _build_forest() -> void:
	if _trees:
		_trees.queue_free()
		_trunks.queue_free()
	var pm := parcel_m()
	var spots: Array[Transform3D] = []
	for y in region.size.y:
		for x in region.size.x:
			var p := Vector2i(x, y)
			if region.terrain_id(p) != "wald" or region.sites.has(p) or region.is_known(p):
				continue
			for i in 22:
				var s := 0.8 + 0.6 * hash01(x, y, 100 + i)
				var pos := Vector3((x + 0.06 + 0.88 * hash01(x, y, 200 + i)) * pm, GROUND_Y, (y + 0.06 + 0.88 * hash01(x, y, 300 + i)) * pm)
				spots.append(Transform3D(Basis().scaled(Vector3(s, s, s)), pos))
	var crown := CylinderMesh.new()
	crown.top_radius = 0.0
	crown.bottom_radius = 2.6
	crown.height = 8.0
	crown.radial_segments = 7
	crown.rings = 1
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.35
	trunk.bottom_radius = 0.45
	trunk.height = 2.0
	trunk.radial_segments = 5
	trunk.rings = 1
	_trees = _multi(crown, spots, Vector3(0, 6.0, 0), Color("#2f5230"))
	_trunks = _multi(trunk, spots, Vector3(0, 1.0, 0), Color("#5b4636"))


func _multi(mesh: Mesh, spots: Array[Transform3D], lift: Vector3, color: Color) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = spots.size()
	for i in spots.size():
		var t := spots[i]
		mm.set_instance_transform(i, Transform3D(t.basis, t.origin + t.basis * lift))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = VisualFactory.material(color)
	add_child(mi)
	return mi


## Placeholder city: blocks of houses on the city parcels with streets
## between them (step 4 gives the city its demand).
func _build_city() -> void:
	var pm := parcel_m()
	var spots: Array[Transform3D] = []
	var roofs: Array[Transform3D] = []
	var block := 4
	var lot := pm / block
	for p in region.city_parcels:
		for by in block:
			for bx in block:
				var h := 4.0 + 18.0 * pow(hash01(p.x * 4 + bx, p.y * 4 + by, 400), 2.0)
				var near := 1.0 - clampf(region.city_distance(p) / 2.5, 0.0, 1.0)
				h *= 0.7 + 0.9 * near
				var w := lot * (0.55 + 0.2 * hash01(p.x * 4 + bx, p.y * 4 + by, 500))
				var c := Vector3(p.x * pm + (bx + 0.5) * lot, GROUND_Y, p.y * pm + (by + 0.5) * lot)
				spots.append(Transform3D(Basis().scaled(Vector3(w, h, w)), c + Vector3(0, h * 0.5, 0)))
				roofs.append(Transform3D(Basis().scaled(Vector3(w * 1.04, 0.5, w * 1.04)), c + Vector3(0, h + 0.25, 0)))
	var box := BoxMesh.new()
	var houses := _multi(box, spots, Vector3.ZERO, Color("#8f897e"))
	houses.name = "Haeuser"
	_multi(box, roofs, Vector3.ZERO, Color("#7a4a3c"))
	for c in region.cities.size():
		var lbl := Label3D.new()
		lbl.text = region.city_name(c)
		lbl.font_size = 220
		lbl.pixel_size = 0.04
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.outline_size = 24
		lbl.position = Vector3(region.city_center(c).x * pm, 46.0, region.city_center(c).y * pm)
		add_child(lbl)


func _build_owned() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pm := parcel_m()
	var w := 0.7
	var fill := SurfaceTool.new()
	fill.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Vector2i in region.owned:
		var o := Vector2(p) * pm
		# Frame only on sides not shared with another own parcel.
		if not region.owned.has(p + Vector2i(0, -1)):
			_rect(st, Rect2(o.x, o.y, pm, w))
		if not region.owned.has(p + Vector2i(0, 1)):
			_rect(st, Rect2(o.x, o.y + pm - w, pm, w))
		if not region.owned.has(p + Vector2i(-1, 0)):
			_rect(st, Rect2(o.x, o.y, w, pm))
		if not region.owned.has(p + Vector2i(1, 0)):
			_rect(st, Rect2(o.x + pm - w, o.y, w, pm))
		fill.set_color(Color(UiTheme.ACCENT, 0.14))
		_rect(fill, Rect2(o.x, o.y, pm, pm), -0.01)
	if region.owned.is_empty():
		_owned.mesh = null
		return
	var mesh := st.commit()
	fill.commit(mesh)
	_owned.mesh = mesh
	_owned.position.y = GROUND_Y + 0.04
	_owned.set_surface_override_material(0, VisualFactory.material(Color(UiTheme.ACCENT, 0.9), true, true))
	var fm := VisualFactory.material(Color(1, 1, 1, 1), true, true)
	fm.vertex_color_use_as_albedo = true
	fm.vertex_color_is_srgb = true
	_owned.set_surface_override_material(1, fm)
	_owned.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
