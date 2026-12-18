class_name MapOverlays
extends Node3D
## Switchable map overlays (concept "Umschaltbare Karten-Overlays"), each on
## its own and combinable: Ressourcenfluss, Probleme, Landbesitz, Finanzen,
## Produktion, Nachfrage, Strom. They only show data, never suggestions.
## Rebuilt about once a second while any is on. Labels of different layers
## sit at the same height but are pushed apart on screen (LABEL_SLOT), so
## two layers on the same site don't cover each other or the site's own
## name label in the middle.

const LAYERS := {
	"fluss": "Ressourcenfluss",
	"probleme": "Probleme",
	"besitz": "Landbesitz",
	"finanzen": "Finanzen",
	"produktion": "Produktion",
	"nachfrage": "Nachfrage",
	"strom": "Strom",
}
const Y := {"besitz": 0.10, "nachfrage": 0.12, "finanzen": 0.14, "produktion": 0.16, "strom": 0.18, "probleme": 0.30, "fluss": 1.2}
## Screen slot of each layer's labels around the site: [vertical alignment, pixel offset].
## Bottom-aligned labels grow upwards from the anchor, top-aligned downwards.
const LABEL_SLOT := {
	"finanzen": [VERTICAL_ALIGNMENT_BOTTOM, Vector2(0, 28)],
	"probleme": [VERTICAL_ALIGNMENT_BOTTOM, Vector2(0, 74)],
	"produktion": [VERTICAL_ALIGNMENT_TOP, Vector2(0, -28)],
	"strom": [VERTICAL_ALIGNMENT_TOP, Vector2(0, -80)],
	"nachfrage": [VERTICAL_ALIGNMENT_TOP, Vector2(0, -28)],
}
const LABEL_H := 24.0

var world: WorldSim
var problems: Problems
var on: Dictionary = {}          ## layer -> true
var label_alpha := 1.0           ## see [method set_label_alpha]
var _nodes: Dictionary = {}      ## layer -> Node3D
var _t := 0.0


func setup(w: WorldSim, p: Problems) -> void:
	world = w
	problems = p
	for k: String in LAYERS:
		var n := Node3D.new()
		n.name = k
		add_child(n)
		_nodes[k] = n


func set_layer(layer: String, enabled: bool) -> void:
	if enabled:
		on[layer] = true
	else:
		on.erase(layer)
	_build(layer)


## Fades all labels (zoom level of detail): 1 = fully visible, 0 = hidden.
func set_label_alpha(a: float) -> void:
	label_alpha = a
	for n: Node3D in _nodes.values():
		for l: Node in n.get_children():
			if l is Label3D:
				_fade(l as Label3D)


func _fade(l: Label3D) -> void:
	l.modulate.a = label_alpha
	l.outline_modulate.a = label_alpha
	l.visible = label_alpha > 0.02


func is_on(layer: String) -> bool:
	return on.has(layer)


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or on.is_empty():
		return
	_t = 1.0
	for k: String in on:
		_build(k)


func _pm() -> float:
	return world.region.parcel_cells * VisualFactory.CELL


func _clear(layer: String) -> Node3D:
	var n: Node3D = _nodes[layer]
	for c in n.get_children():
		c.queue_free()
	return n


func _build(layer: String) -> void:
	var n := _clear(layer)
	if not on.has(layer) or world == null or world.region == null:
		return
	match layer:
		"besitz":
			_besitz(n)
		"finanzen":
			_finanzen(n)
		"produktion":
			_produktion(n)
		"nachfrage":
			_nachfrage(n)
		"probleme":
			_probleme(n)
		"fluss":
			_fluss(n)
		"strom":
			_strom(n)
	if label_alpha < 1.0:
		set_label_alpha(label_alpha)


## Coloured parcel tiles: [[parcel, span, Color]].
func _tiles(n: Node3D, tiles: Array, y: float) -> void:
	if tiles.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pm := _pm()
	var inset := 1.5
	for t: Array in tiles:
		var p: Vector2i = t[0]
		var span: int = t[1]
		var col: Color = t[2]
		var o := Vector2(p) * pm
		var s := pm * span
		var a := Vector3(o.x + inset, 0, o.y + inset)
		var b := Vector3(o.x + s - inset, 0, o.y + inset)
		var c := Vector3(o.x + s - inset, 0, o.y + s - inset)
		var d := Vector3(o.x + inset, 0, o.y + s - inset)
		st.set_color(col)
		st.set_normal(Vector3.UP)
		for v: Vector3 in [a, b, c, a, c, d]:
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.no_depth_test = false
	mi.material_override = m
	mi.position.y = RegionView.GROUND_Y + y
	n.add_child(mi)


## Label of [param layer] over the site at [param p] (screen slot from LABEL_SLOT).
func _label(n: Node3D, p: Vector2i, span: int, text: String, col: Color, layer: String) -> void:
	var pm := _pm()
	var l := Label3D.new()
	var slot: Array = LABEL_SLOT.get(layer, [VERTICAL_ALIGNMENT_CENTER, Vector2.ZERO])
	l.vertical_alignment = slot[0]
	l.offset = slot[1]
	l.text = text
	l.font_size = 40
	l.pixel_size = 0.0007
	l.fixed_size = true
	l.outline_size = 10
	l.modulate = col
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = Vector3((p.x + span * 0.5) * pm, LABEL_H, (p.y + span * 0.5) * pm)
	n.add_child(l)


## Sites with their parcel and span: [{"key", "parcel", "span"}].
func _sites() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pl: FactoryPlot in world.plots:
		var p := world.region.site_parcel(pl.id)
		if p.x >= 0:
			out.append({"key": "f%d" % pl.id, "parcel": p, "span": world.economy.hall_span(pl.size_id), "plot": pl})
	for c: Vector2i in world.region.mines:
		out.append({"key": "mine:%d_%d" % [c.x, c.y], "parcel": c, "span": 1, "mine": world.region.mines[c]})
	return out


func _besitz(n: Node3D) -> void:
	var tiles: Array = []
	var lo := INF
	var hi := 0.0
	for y in world.region.size.y:
		for x in world.region.size.x:
			var p := Vector2i(x, y)
			if world.region.buildable(p) and not world.region.owned.has(p):
				var pr := world.region.price(p)
				lo = minf(lo, pr)
				hi = maxf(hi, pr)
	for y in world.region.size.y:
		for x in world.region.size.x:
			var p := Vector2i(x, y)
			if world.region.owned.has(p):
				tiles.append([p, 1, Color(UiTheme.TEAL, 0.55)])
			elif world.region.buildable(p):
				var f := (world.region.price(p) - lo) / maxf(1.0, hi - lo)
				tiles.append([p, 1, Color(UiTheme.OK.lerp(UiTheme.BAD, f), 0.22)])
	_tiles(n, tiles, Y["besitz"])


func _finanzen(n: Node3D) -> void:
	var tiles: Array = []
	var scale := 1.0
	var nets := {}
	for s: Dictionary in _sites():
		var net := world.site_income_per_min(s["key"]) - world.site_costs_per_min(s["key"])
		nets[s["key"]] = net
		scale = maxf(scale, absf(net))
	for s: Dictionary in _sites():
		var net := float(nets[s["key"]])
		var col := UiTheme.OK if net >= 0.0 else UiTheme.BAD
		tiles.append([s["parcel"], s["span"], Color(col, 0.2 + 0.5 * absf(net) / scale)])
		_label(n, s["parcel"], s["span"], "%s%s/min" % ["+" if net >= 0.0 else "", WorldSim.format_money(net)], col, "finanzen")
	for c in world.cities:
		var cs: Array = world.region.city_site(c.id)
		var inc := 0.0
		for prod: String in c.needs:
			inc += c.delivered_per_min(prod, world.time) * c.unit_price(prod)
		tiles.append([cs[0], cs[1], Color(UiTheme.OK, 0.25)])
		_label(n, cs[0], cs[1], "Verkauf %s +%s/min" % [c.name, WorldSim.format_money(inc)], UiTheme.OK, "finanzen")
	_tiles(n, tiles, Y["finanzen"])


func _produktion(n: Node3D) -> void:
	var tiles: Array = []
	for s: Dictionary in _sites():
		var text := ""
		var amount := 0.0
		if s.has("plot"):
			var pl: FactoryPlot = s["plot"]
			var parts: Array[String] = []
			for f: FactorySim in pl.floors:
				var d := f.delivered_per_minute()
				for prod: String in d:
					parts.append("%s %.0f/min" % [world.reg.display_name(prod), float(d[prod])])
					amount += float(d[prod])
			text = "\n".join(parts) if not parts.is_empty() else "nichts raus"
		else:
			var m: SimMine = s["mine"]
			amount = m.meter.per_minute(world.time)
			text = "%s %.0f/min" % [world.reg.display_name(m.product), amount]
		tiles.append([s["parcel"], s["span"], Color(UiTheme.ACCENT_HOVER, 0.25 + (0.4 if amount > 0.0 else 0.0))])
		_label(n, s["parcel"], s["span"], text, UiTheme.TEAL if amount > 0.0 else UiTheme.TEXT_DIM, "produktion")
	_tiles(n, tiles, Y["produktion"])


func _nachfrage(n: Node3D) -> void:
	if world.cities.is_empty():
		return
	var heats: Array[float] = []
	var tops: Array = []
	for c in world.cities:
		var open := 0.0
		var top: Array = []
		for prod: String in c.needs:
			var miss := maxf(0.0, 1.0 - c.coverage(prod, world.time))
			open += miss
			top.append([prod, miss * float(c.needs[prod]) * c.unit_price(prod)])
		heats.append(open / maxf(1.0, float(c.needs.size())))
		tops.append(top)
	var tiles: Array = []
	for y in world.region.size.y:
		for x in world.region.size.x:
			var p := Vector2i(x, y)
			var f := 0.0
			for c in world.cities:
				var d := (Vector2(p) + Vector2(0.5, 0.5)).distance_to(world.region.city_center(c.id))
				f = maxf(f, heats[c.id] * clampf(1.0 - d / 7.0, 0.0, 1.0))
			if f > 0.02:
				tiles.append([p, 1, Color(UiTheme.WAIT.lerp(UiTheme.BAD, f), 0.12 + 0.45 * f)])
	_tiles(n, tiles, Y["nachfrage"])
	for c in world.cities:
		var top: Array = tops[c.id]
		top.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
		var lines: Array[String] = ["%s: offener Bedarf (Wert pro min)" % c.name]
		for t: Array in top.slice(0, 4):
			if float(t[1]) > 0.0:
				lines.append("%s %s" % [world.reg.display_name(t[0]), WorldSim.format_money(float(t[1]))])
		var cs: Array = world.region.city_site(c.id)
		_label(n, cs[0], cs[1], "\n".join(lines), UiTheme.WAIT, "nachfrage")


func _probleme(n: Node3D) -> void:
	var tiles: Array = []
	var seen := {}
	for e: Dictionary in problems.items:
		var p := Vector2i(-1, -1)
		var span := 1
		if e.has("parcel"):
			p = e["parcel"]
		elif e.has("plot_id"):
			p = world.region.site_parcel(int(e["plot_id"]))
			var pl := world.plot_by_id(int(e["plot_id"]))
			span = world.economy.hall_span(pl.size_id) if pl else 1
		if p.x < 0 or seen.has(p):
			continue
		seen[p] = true
		var col := UiTheme.BAD if int(e["sev"]) >= 3 else UiTheme.WAIT
		tiles.append([p, span, Color(col, 0.45)])
		_label(n, p, span, "! " + String(e["text"]).get_slice(" · ", 1 if String(e["text"]).contains(" · ") else 0), col, "probleme")
	_tiles(n, tiles, Y["probleme"])


func _fluss(n: Node3D) -> void:
	var pm := _pm()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	var seg_count := {}     ## segment -> routes already drawn on it (side by side)
	var label_at := {}      ## label node -> labels already there (stacked)
	for r: Dictionary in world.fleet.routes:
		var path: Array = r["path"]
		if path.size() < 2:
			continue
		var rate := world.stats.latest("route:%d:transport" % int(r["id"]))
		var w := 2.5 + clampf(rate, 0.0, 3.0) * 2.5
		var col := Color(UiTheme.TEAL.lightened(0.25), 0.95) if rate > 0.05 else Color(UiTheme.GREY, 0.8)
		for i in path.size() - 1:
			var a: Vector2i = path[i]
			var b: Vector2i = path[i + 1]
			var seg := RegionMap.segment_between(a, b)
			var k := int(seg_count.get(seg, 0))
			seg_count[seg] = k + 1
			var dir := Vector2(b - a).normalized()
			var side := Vector2(-dir.y, dir.x) * (4.0 + k * 6.0)   # right of travel, next route further out
			var pa := Vector2(a) * pm + side
			var pb := Vector2(b) * pm + side
			_ribbon(st, pa, pb, w, col)
			# Chevrons every 24 m point the way the goods go.
			var l := pa.distance_to(pb)
			var d := 12.0
			while d < l - 6.0:
				_chevron(st, pa + dir * d, dir, w * 0.5 + 2.2, Color(col.lightened(0.5), 1.0))
				d += 24.0
			any = true
		# Label in the middle of the middle segment (corners are where sites sit).
		var i0 := (path.size() - 1) / 2
		var a0: Vector2i = path[i0]
		var b0: Vector2i = path[i0 + 1]
		var key := RegionMap.segment_between(a0, b0)
		var stack := int(label_at.get(key, 0))
		label_at[key] = stack + 1
		var mid := (Vector2(a0) + Vector2(b0)) * 0.5
		var prod := world.fleet.route_product(r)
		var lbl := Label3D.new()
		lbl.text = "%s %.1f Pal./min" % [world.reg.display_name(prod) if not prod.is_empty() else "leer", rate]
		lbl.font_size = 34
		lbl.pixel_size = 0.0007
		lbl.fixed_size = true
		lbl.outline_size = 9
		lbl.modulate = col
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		lbl.offset = Vector2(0, 4 + stack * 40)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.position = Vector3(mid.x * pm, 10.0, mid.y * pm)
		n.add_child(lbl)
	if any:
		n.add_child(_mesh(st.commit(), Y["fluss"]))


## Flat strip from [param a] to [param b] (map metres, x/z) of width [param w].
static func _ribbon(st: SurfaceTool, a: Vector2, b: Vector2, w: float, col: Color) -> void:
	var dir := (b - a).normalized()
	var o := Vector2(-dir.y, dir.x) * w * 0.5
	var q := [a + o, b + o, b - o, a - o]
	st.set_color(col)
	st.set_normal(Vector3.UP)
	for i: int in [0, 2, 1, 0, 3, 2]:
		var v: Vector2 = q[i]
		st.add_vertex(Vector3(v.x, 0, v.y))


## Arrow head at [param at] pointing along [param dir].
static func _chevron(st: SurfaceTool, at: Vector2, dir: Vector2, half: float, col: Color) -> void:
	var o := Vector2(-dir.y, dir.x)
	var tip := at + dir * half * 0.9
	var back := at - dir * half * 0.5
	st.set_color(col)
	st.set_normal(Vector3.UP)
	for tri: Array in [[tip, back - o * half, at - dir * half * 0.05], [tip, at - dir * half * 0.05, back + o * half]]:
		for v: Vector2 in tri:
			st.add_vertex(Vector3(v.x, 0.05, v.y))


## Unshaded vertex-coloured mesh at overlay height [param y].
func _mesh(mesh: Mesh, y: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.position.y = RegionView.GROUND_Y + y
	return mi


## Power: factories by how much power they get, plants, lines and the feed point.
func _strom(n: Node3D) -> void:
	var grid := world.grid
	if grid == null:
		return
	var tiles: Array = []
	for pl: FactoryPlot in world.plots:
		var p := world.region.site_parcel(pl.id)
		if p.x < 0:
			continue
		var span := world.economy.hall_span(pl.size_id)
		var kw := world.plot_power_kw(pl)
		var f := grid.factor_of(pl.id)
		var col := UiTheme.OK
		var text := "%d kW · voll" % roundi(kw.y)
		if grid.net_of_plot(pl.id) < 0:
			col = UiTheme.BAD
			text = "kein Strom"
		elif f < 0.999:
			col = UiTheme.WAIT
			text = "%d kW · %d %%" % [roundi(kw.y), roundi(f * 100.0)]
		tiles.append([p, span, Color(col, 0.45)])
		_label(n, p, span, text, col, "strom")
	for q: Vector2i in world.region.plants:
		tiles.append([q, 1, Color(UiTheme.OK, 0.3)])
		_label(n, q, 1, "+%d kW" % int(grid.plant_def(String(world.region.plants[q]["type"])).get("kw", 0)), UiTheme.OK, "strom")
	_tiles(n, tiles, Y["strom"])
	if world.region.power_lines.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var off := Vector2(RegionView.LINE_OFFSET, RegionView.LINE_OFFSET)
	var pm := _pm()
	for seg: Vector3i in world.region.power_lines:
		var ns := RegionMap.segment_nodes(seg)
		_ribbon(st, Vector2(ns[0]) * pm + off, Vector2(ns[1]) * pm + off, 3.0, Color(UiTheme.WAIT, 0.9))
	n.add_child(_mesh(st.commit(), 0.9))
