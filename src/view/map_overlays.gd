class_name MapOverlays
extends Node3D
## Switchable map overlays (concept "Umschaltbare Karten-Overlays"), each on
## its own and combinable: Ressourcenfluss, Probleme, Landbesitz, Finanzen,
## Produktion, Nachfrage. They only show data, never suggestions. Rebuilt
## about once a second while any is on.

const LAYERS := {
	"fluss": "Ressourcenfluss",
	"probleme": "Probleme",
	"besitz": "Landbesitz",
	"finanzen": "Finanzen",
	"produktion": "Produktion",
	"nachfrage": "Nachfrage",
}
const Y := {"besitz": 0.10, "nachfrage": 0.12, "finanzen": 0.14, "produktion": 0.16, "probleme": 0.30, "fluss": 0.6}

var world: WorldSim
var problems: Problems
var on: Dictionary = {}          ## layer -> true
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


func _label(n: Node3D, p: Vector2i, span: int, text: String, col: Color, height: float = 30.0) -> void:
	var pm := _pm()
	var l := Label3D.new()
	l.text = text
	l.font_size = 40
	l.pixel_size = 0.0007
	l.fixed_size = true
	l.outline_size = 10
	l.modulate = col
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = Vector3((p.x + span * 0.5) * pm, height, (p.y + span * 0.5) * pm)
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
		_label(n, s["parcel"], s["span"], "%s%s/min" % ["+" if net >= 0.0 else "", WorldSim.format_money(net)], col, 18.0)
	if world.city:
		var cs: Array = world.region.city_site()
		var inc := world.economy.per_minute("stadt", world.time)
		tiles.append([cs[0], cs[1], Color(UiTheme.OK, 0.25)])
		_label(n, cs[0], cs[1], "Verkauf Stadt +%s/min" % WorldSim.format_money(inc), UiTheme.OK, 60.0)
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
		_label(n, s["parcel"], s["span"], text, UiTheme.TEAL if amount > 0.0 else UiTheme.TEXT_DIM, 22.0)
	_tiles(n, tiles, Y["produktion"])


func _nachfrage(n: Node3D) -> void:
	if world.city == null:
		return
	var c := world.city
	var open := 0.0
	var top: Array = []
	for prod: String in c.needs:
		var miss := maxf(0.0, 1.0 - c.coverage(prod, world.time))
		open += miss
		top.append([prod, miss * float(c.needs[prod]) * c.unit_price(prod)])
	var heat := open / maxf(1.0, float(c.needs.size()))
	var tiles: Array = []
	for y in world.region.size.y:
		for x in world.region.size.x:
			var p := Vector2i(x, y)
			var d := world.region.city_distance(p)
			if d == INF:
				continue
			var f := heat * clampf(1.0 - d / 7.0, 0.0, 1.0)
			if f > 0.02:
				tiles.append([p, 1, Color(UiTheme.WAIT.lerp(UiTheme.BAD, f), 0.12 + 0.45 * f)])
	_tiles(n, tiles, Y["nachfrage"])
	top.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	var lines: Array[String] = ["Offener Bedarf (Wert pro min)"]
	for t: Array in top.slice(0, 4):
		if float(t[1]) > 0.0:
			lines.append("%s %s" % [world.reg.display_name(t[0]), WorldSim.format_money(float(t[1]))])
	var cs: Array = world.region.city_site()
	_label(n, cs[0], cs[1], "\n".join(lines), UiTheme.WAIT, 80.0)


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
		_label(n, p, span, "! " + String(e["text"]).get_slice(" · ", 1 if String(e["text"]).contains(" · ") else 0), col, 40.0)
	_tiles(n, tiles, Y["probleme"])


func _fluss(n: Node3D) -> void:
	var pm := _pm()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for r: Dictionary in world.fleet.routes:
		var path: Array = r["path"]
		if path.size() < 2:
			continue
		var rate := world.stats.latest("route:%d:transport" % int(r["id"]))
		var w := 3.0 + clampf(rate, 0.0, 3.0) * 4.0
		var col := UiTheme.TEAL if rate > 0.05 else UiTheme.GREY
		st.set_color(Color(col, 0.85))
		for i in path.size() - 1:
			var a: Vector2i = path[i]
			var b: Vector2i = path[i + 1]
			var pa := Vector2(a) * pm
			var pb := Vector2(b) * pm
			var lo := Vector2(minf(pa.x, pb.x), minf(pa.y, pb.y)) - Vector2(w, w) * 0.5
			var hi := Vector2(maxf(pa.x, pb.x), maxf(pa.y, pb.y)) + Vector2(w, w) * 0.5
			st.set_normal(Vector3.UP)
			for v: Vector3 in [Vector3(lo.x, 0, lo.y), Vector3(hi.x, 0, lo.y), Vector3(hi.x, 0, hi.y), Vector3(lo.x, 0, lo.y), Vector3(hi.x, 0, hi.y), Vector3(lo.x, 0, hi.y)]:
				st.add_vertex(v)
			any = true
		var mid: Vector2i = path[path.size() / 2]
		var prod := world.fleet.route_product(r)
		var l := Label3D.new()
		l.text = "%s %.1f Pal./min" % [world.reg.display_name(prod) if not prod.is_empty() else "leer", rate]
		l.font_size = 34
		l.pixel_size = 0.0007
		l.fixed_size = true
		l.outline_size = 9
		l.modulate = col
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.position = Vector3(mid.x * pm, 12.0, mid.y * pm)
		n.add_child(l)
	if not any:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	mi.material_override = m
	mi.position.y = RegionView.GROUND_Y + Y["fluss"]
	n.add_child(mi)
