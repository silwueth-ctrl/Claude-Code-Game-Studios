## Bauen, Drehen und Abreissen aller Gebäude (Werkzeug 2 und höher): Spawner, Abgabe,
## Entpacker, Palettierer und Maschinen.
## Docks müssen innen am Rand eines Grundstücks stehen und richten sich selbst aus.
## Maschinen stehen irgendwo im Grundstück und werden mit R gedreht.
## Pfeile zeigen, in welche Richtung die Ware fliesst.
class_name BuildingBuilder
extends Node3D

const CLICK_TOLERANCE_PX: float = 5.0

## Ein Gebäude wurde gebaut oder abgerissen (für Bänder, die daran anschliessen).
signal changed(rect: Rect2i)

var cell_size: float = 2.0
var data: DataRegistry
var plots: PlotGrid
var buildings: BuildingGrid
var belts: BeltSystem
var sim: Simulation
var camera_rig: CameraRig
var mode: ModeState
var tools: ToolState
## Ab dieser Auslastung grün, ab ok_ratio gelb, darunter rot (aus data/stats.json).
var good_ratio: float = 0.9
var ok_ratio: float = 0.5
var economy: Economy

var _ghost: Node3D
var _mats: Dictionary = {}
var _visuals: Dictionary = {}  # Gebäude-id -> Node3D
var _labels: Dictionary = {}  # Gebäude-id -> Label3D
var _anims: Dictionary = {}  # Gebäude-id -> AnimationPlayer des Modells (z.B. Entpacker-Wiege)
var _slots: Dictionary = {}  # Gebäude-id -> {"holder", "base", "enter", "size", "empty", "shown"}
## Leere Palette (aus data/belts.json) für Paletten-Waren ohne eigenes Modell.
var empty_pallet_model: String = ""
var _scenes: Dictionary = {}
## Ausbaustufen aus data/tiers.json: [{"name", "speed", "cost_factor"}]. Leer = keine Stufen.
var tiers: Array = []
## Debug (/debugstats): mehr Zahlen an jeder Maschine.
var debug_stats: bool = false
## Debug (/showbottlenecks): rote Ringe um Maschinen, die warten oder blockiert sind.
var show_bottlenecks: bool = false
var _marks: Dictionary = {}  # Gebäude-id -> MeshInstance3D (roter Ring)
## Gekoppelte Docks: Gebäude-id -> id des Gegenstücks (in beide Richtungen eingetragen).
var links: Dictionary = {}
## Staplerwege: dort darf kein Gebäude stehen (darf null sein).
var forklifts: ForkliftSystem
## Rohrleitungen: dort darf kein Gebäude stehen (darf null sein).
var pipes: PipeSystem
var _rack_loads: Dictionary = {}  # Regal-id -> Array[Node3D] (eine Palette pro Platz)
var _link_lines: Dictionary = {}  # Versand-id -> Node3D (Linie zum Empfang)
var _mark_mat: StandardMaterial3D  # Pfad -> PackedScene (Zwischenspeicher für Paletten-Modelle)
var _hover_cell: Vector2i
var _has_hover: bool = false
var _right_press_pos: Vector2
var _rotation: int = 0


func _ready() -> void:
	_mats["ok"] = _transparent(Color(0.2, 0.85, 0.5, 0.45))
	_mats["bad"] = _transparent(Color(0.95, 0.25, 0.25, 0.45))
	_mats["dock_in"] = _solid(Color(0.30, 0.52, 0.58))
	_mats["dock_out"] = _solid(Color(0.66, 0.48, 0.28))
	_mats["machine"] = _solid(Color(0.55, 0.56, 0.58))
	_mats["port_in"] = _solid(Color(0.25, 0.55, 0.85))
	_mats["port_out"] = _solid(Color(0.95, 0.6, 0.2))
	_mats["arrow"] = _solid(Color(0.92, 0.92, 0.88))
	_mats["wood"] = _solid(Color(0.78, 0.6, 0.38))
	_mats["accent"] = _solid(Color(0.95, 0.75, 0.2))
	_mats["belt_dark"] = _solid(Color(0.16, 0.17, 0.19))
	mode.changed.connect(func(_e: bool) -> void: _clear_ghost())
	tools.changed.connect(func(_t: String) -> void: _clear_ghost())


func _process(_delta: float) -> void:
	var cell: Variant = camera_rig.ground_cell_at(get_viewport().get_mouse_position(), cell_size)
	_has_hover = cell != null
	if _has_hover:
		_hover_cell = cell
	_update_ghost()
	_update_labels()
	_update_anims()
	_update_slots()
	_update_racks()
	_update_marks()


## Wird vom PlotBuilder gerufen, wenn ein Grundstück abgerissen wird: seine Gebäude verschwinden mit.
func remove_on_plot(plot_id: int) -> void:
	for id: int in buildings.ids_on_plot(plot_id):
		_remove(id)


func _unhandled_input(event: InputEvent) -> void:
	if not mode.is_edit:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and _is_building_tool() and _has_hover:
			_try_place()
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_right_press_pos = mb.position
			elif mb.position.distance_to(_right_press_pos) <= CLICK_TOLERANCE_PX and _remove_hovered():
				get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_U and _upgrade_hovered():
		get_viewport().set_input_as_handled()
		return
	if key.physical_keycode == KEY_DELETE and _remove_hovered():
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_R and _is_building_tool():
		_rotation = posmod(_rotation + 1, 4)


func _is_building_tool() -> bool:
	return data.buildings.has(tools.current)


func _def() -> Dictionary:
	return data.buildings[tools.current]


## Wo das Gebäude unter der Maus stehen würde: Rechteck, Grundstück, Richtung, ob es passt.
func _placement() -> Dictionary:
	var def: Dictionary = _def()
	var is_dock: bool = def["edge"]
	var size: Vector2i = def["size"] if is_dock else BuildingGrid.rotated_size(def["size"], _rotation)
	var rect := Rect2i(_hover_cell - Vector2i(size.x / 2, size.y / 2), size)
	var plot_id: int = plots.plot_at(_hover_cell)
	var dir: Vector2i = Vector2i(0, 1) if is_dock else BuildingGrid.dir_from_rotation(_rotation)
	var ok: bool = false
	if plot_id >= 0:
		var plot_rect: Rect2i = plots.get_rect(plot_id)
		# Ins Grundstück schieben, falls es übersteht (Docks rasten so am Rand ein).
		rect.position = rect.position.clamp(plot_rect.position, plot_rect.end - size)
		ok = buildings.can_place(rect, plot_rect) and not _covers_belt(rect) and not _covers_track(rect) and not _covers_pipe(rect) \
				and (economy == null or economy.can_afford(float(def.get("cost", 0.0))))
		if is_dock:
			var inward: Vector2i = BuildingGrid.edge_inward(rect, plot_rect)
			ok = ok and inward != Vector2i.ZERO
			if inward != Vector2i.ZERO:
				dir = inward
	return {"rect": rect, "plot": plot_id, "dir": dir, "ok": ok}


func _covers_pipe(rect: Rect2i) -> bool:
	if pipes == null:
		return false
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			if pipes.has_pipe(Vector2i(x, y)):
				return true
	return false


func _covers_track(rect: Rect2i) -> bool:
	if forklifts == null:
		return false
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			if forklifts.has_track(Vector2i(x, y)):
				return true
	return false


func _covers_belt(rect: Rect2i) -> bool:
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			if belts.occupied(Vector2i(x, y)):
				return true
	return false


func _try_place() -> void:
	var p: Dictionary = _placement()
	if not p["ok"]:
		return
	if add_building(tools.current, p["rect"], p["plot"], p["dir"]) >= 0 and economy != null:
		economy.pay_build(float(_def().get("cost", 0.0)))


## Baut ein Gebäude samt Simulation, Modell und Anzeige (auch beim Laden). Gibt die id zurück.
func add_building(type_id: String, rect: Rect2i, plot_id: int, dir: Vector2i) -> int:
	if not data.buildings.has(type_id):
		return -1
	var def: Dictionary = data.buildings[type_id]
	var p: Dictionary = {"rect": rect, "dir": dir}
	var id: int = buildings.add(type_id, rect, plot_id, dir)
	changed.emit.call_deferred(rect)
	match def["kind"]:
		"dock_in", "dock_out":
			sim.objects[id] = SimDock.new(def["kind"] == "dock_in", str(def.get("product", "")),
					float(def.get("rate_per_min", 0.0)), int(def.get("buffer", 10)))
		"machine":
			var rec: Dictionary = def.get("recipe", {"in": {}, "out": {}, "seconds": 1.0})
			sim.objects[id] = SimMachine.new(rec["in"], rec["out"], rec["seconds"], int(def.get("buffer", 10)))
		"unpacker":
			sim.objects[id] = SimUnpacker.new(data.pallet_contents(1 if def.get("liquid", false) else 0),
					float(def.get("seconds", 2.0)),
					int(def.get("buffer", 2)))
		"palletizer":
			sim.objects[id] = SimPalletizer.new(data.pallet_targets(1 if def.get("liquid", false) else 0),
					float(def.get("seconds", 2.0)),
					int(def.get("buffer", 2)))
		"link_out", "link_in":
			sim.objects[id] = SimLink.new(def["kind"] == "link_out", int(def.get("buffer", 20)))
		"rack":
			sim.objects[id] = SimRack.new(int(def.get("places", 9)))
	var v: Node3D = _make_visual(def, p["rect"], p["dir"], null)
	add_child(v)
	_visuals[id] = v
	var anim_name: String = str(def.get("model_anim", ""))
	if not anim_name.is_empty():
		for n: Node in v.find_children("*", "AnimationPlayer", true, false):
			var ap := n as AnimationPlayer
			if ap.has_animation(anim_name):
				ap.assigned_animation = anim_name
				ap.pause()
				_anims[id] = ap
	_setup_slot(id, def, v)
	if sim.objects.get(id) is SimRack:
		_setup_rack(id, def, rect)
	if sim.objects.get(id) is SimLink:
		_autolink(id)
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true  # gleich gross, egal wie weit weg
	label.pixel_size = 0.0006
	label.font_size = 28
	label.outline_size = 8
	label.no_depth_test = true
	label.position = _rect_center(p["rect"], 6.0 if def["kind"] == "machine" or _has_model(def) else 4.5)
	add_child(label)
	_labels[id] = label
	return id


## Rüstet die Maschine unter der Maus eine Stufe auf (kostet die Differenz). false = geht nicht.
func _upgrade_hovered() -> bool:
	if not _has_hover:
		return false
	var id: int = buildings.building_at(_hover_cell)
	if id < 0 or not can_upgrade(id):
		return false
	var def: Dictionary = data.buildings[buildings.get_item(id)["type"]]
	var t: int = buildings.tier(id)
	var price: float = float(def.get("cost", 0.0)) * (tier_cost_factor(t + 1) - tier_cost_factor(t))
	if economy != null and not economy.pay_build(price):
		return false
	apply_tier(id, t + 1)
	return true


## Hat das Gebäude Stufen und ist es noch nicht auf der höchsten?
func can_upgrade(id: int) -> bool:
	var o: Variant = sim.objects.get(id)
	var tiered: bool = o is SimMachine or o is SimUnpacker or o is SimPalletizer
	return tiered and buildings.tier(id) < tiers.size()


## Setzt die Ausbaustufe und passt das Tempo der Simulation an.
func apply_tier(id: int, t: int) -> void:
	var o: Variant = sim.objects.get(id)
	if tiers.is_empty() or not (o is SimMachine or o is SimUnpacker or o is SimPalletizer):
		return
	t = clampi(t, 1, tiers.size())
	buildings.set_tier(id, t)
	var def: Dictionary = data.buildings[buildings.get_item(id)["type"]]
	var base: float = float(def["recipe"]["seconds"]) if def.has("recipe") else float(def.get("seconds", 2.0))
	o.seconds = maxf(base / float(tiers[t - 1].get("speed", 1.0)), 0.01)


func tier_cost_factor(t: int) -> float:
	if tiers.is_empty():
		return 1.0
	return float(tiers[clampi(t, 1, tiers.size()) - 1].get("cost_factor", 1.0))


## Name mit Stufe, z.B. "Hochofen II" (Stufe I ohne Zusatz).
func display_name(id: int) -> String:
	var name: String = str(data.buildings[buildings.get_item(id)["type"]]["name"])
	var t: int = buildings.tier(id)
	if t > 1 and t <= tiers.size():
		name += " " + str(tiers[t - 1]["name"])
	return name


func _remove_hovered() -> bool:
	if not _has_hover:
		return false
	var id: int = buildings.building_at(_hover_cell)
	if id < 0:
		return false
	_remove(id)
	return true


func _remove(id: int) -> void:
	var type_id: String = str(buildings.get_item(id).get("type", ""))
	var old_rect: Variant = buildings.get_item(id).get("rect")
	if old_rect is Rect2i:
		changed.emit.call_deferred(old_rect)
	if economy != null and data.buildings.has(type_id):
		economy.refund_build(float(data.buildings[type_id].get("cost", 0.0)) * tier_cost_factor(buildings.tier(id)))
	buildings.remove(id)
	sim.forget(id)
	_anims.erase(id)
	_slots.erase(id)
	if _rack_loads.has(id):
		for n: Node3D in _rack_loads[id]:
			n.queue_free()
		_rack_loads.erase(id)
	var orphan: int = _unlink(id)
	if _marks.has(id):
		(_marks[id] as Node).queue_free()
		_marks.erase(id)
	for dict: Dictionary in [_visuals, _labels]:
		if dict.has(id):
			(dict[id] as Node).queue_free()
			dict.erase(id)
	if orphan >= 0:
		_autolink(orphan)


func _clear_ghost() -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null


func _update_ghost() -> void:
	if not (mode.is_edit and _is_building_tool() and _has_hover):
		_clear_ghost()
		return
	var p: Dictionary = _placement()
	var key: String = "%s|%s|%s|%s" % [tools.current, p["rect"], p["dir"], p["ok"]]
	if _ghost and _ghost.get_meta("key", "") == key:
		return
	_clear_ghost()
	_ghost = _make_visual(_def(), p["rect"], p["dir"], _mats["ok"] if p["ok"] else _mats["bad"])
	_ghost.set_meta("key", key)
	add_child(_ghost)


func _update_labels() -> void:
	for id: int in _labels:
		var l: Label3D = _labels[id]
		var o: Variant = sim.objects.get(id)
		l.modulate = Color.WHITE
		if o is SimDock:
			var d := o as SimDock
			if d.custom:
				l.text = "Test-Quelle: %s\n%s pro Min" % [data.product_name(d.product_id),
						"unbegrenzt" if d.rate_per_min >= DebugCommands.INFINITE_RATE else str(d.rate_per_min)]
			elif d.is_input:
				l.text = "Spawner: %s\n%d / %d bereit" % [data.product_name(d.product_id), d.buffer, d.capacity]
			else:
				l.text = "Abgabe\n%d abgegeben\n%.1f pro Min" % [d.delivered, sim.rate_per_min(id)]
		elif o is SimRack:
			var rk := o as SimRack
			l.text = "Regal\n%d / %d Paletten" % [rk.slots.size(), rk.capacity]
		elif o is SimLink:
			var lk := o as SimLink
			var partner_txt: String = "nicht verbunden (Gegenstück auf anderem Grundstück bauen)"
			if links.has(id):
				partner_txt = "verbunden mit Grundstück %d" % int(buildings.get_item(links[id])["plot"])
			if lk.is_sender:
				l.text = "Versand-Dock\n%s\n%d weitergegeben, %.1f pro Min" % [partner_txt, lk.sent, sim.rate_per_min(id)]
			else:
				l.text = "Empfangs-Dock\n%s\n%d / %d bereit" % [partner_txt, lk.queue.size(), lk.capacity]
			if not links.has(id):
				l.modulate = Color(1.0, 0.75, 0.4)
		elif o is SimUnpacker:
			var u := o as SimUnpacker
			var what: String = data.product_name(u.out_product) if not u.out_product.is_empty() else "Ware"
			var st: String = u.state()
			if st == SimUnpacker.STATE_WORKING:
				st += " %d %%" % int(u.progress_ratio() * 100.0)
			elif st == SimUnpacker.STATE_BLOCKED:
				st = "gibt aus: noch %d %s" % [u.out_count, what]
			l.text = display_name(id) + "\n%s %.1f pro Min\n%s\nPaletten im Eingang %d/%d" % [what,
					sim.rate_per_min(id), st, u.queue.size(), u.capacity]
		elif o is SimPalletizer:
			var pz := o as SimPalletizer
			var st2: String = pz.state()
			if st2 == SimPalletizer.STATE_WAITING:
				st2 = "sammelt %s %d/%d" % [data.product_name(pz.current), pz.collected, pz.needed()] \
						if not pz.current.is_empty() else "wartet auf Ware"
			elif st2 == SimPalletizer.STATE_WORKING:
				st2 += " %d %%" % int(pz.progress_ratio() * 100.0)
			l.text = display_name(id) + "\n%.1f Paletten pro Min\n%s\nfertig im Ausgang %d/%d" % [
					sim.rate_per_min(id), st2, pz.out.size(), pz.capacity]
		elif o is SimMachine:
			var m := o as SimMachine
			var name: String = display_name(id)
			var ist: float = sim.rate_per_min(id)
			var soll: float = sim.target_per_min(id)
			var ratio: float = ist / soll if soll > 0.0 else 0.0
			var product: String = data.product_name(m.recipe_out.keys()[0]) if not m.recipe_out.is_empty() else ""
			l.text = "%s\n%s %.1f / %.0f pro Min  (%d %%)\n%s\n%s" % [name, product, ist, soll,
					roundi(ratio * 100.0), _state_text(m), _inputs_text(m)]
			if debug_stats:
				var outs: PackedStringArray = []
				for k: String in m.out_buffer:
					outs.append("%s %d/%d" % [data.product_name(k), m.out_buffer[k], m.capacity])
				l.text += "\nAusgang %s · %d Durchgänge" % [" · ".join(outs), m.cycles_done]
			if not mode.is_edit or sim.time > 0.0:
				l.modulate = _ratio_color(ratio)


## Bewegte Teile folgen dem Arbeitsfortschritt: 0 % = Ruhelage, 100 % = Ende der Animation.
## So läuft die Animation genau so schnell wie die Simulation und steht still, wenn die Maschine wartet.
func _update_anims() -> void:
	for id: int in _anims:
		var ap: AnimationPlayer = _anims[id]
		var o: Variant = sim.objects.get(id)
		var ratio: float = 0.0
		if o is SimUnpacker:
			ratio = (o as SimUnpacker).progress_ratio()
		elif o is SimPalletizer:
			ratio = (o as SimPalletizer).progress_ratio()
		elif o is SimMachine:
			ratio = (o as SimMachine).progress_ratio()
		var anim: Animation = ap.get_animation(ap.assigned_animation)
		ap.seek(ratio * anim.length, true)


## Platz für eine Palette im Modell (model_slot in buildings.json): ein Halter am Knoten "node"
## (z.B. an der Wiege, damit die Palette mitkippt), Lage "pos" und Grösse "size" in Modell-Einheiten.
func _setup_slot(id: int, def: Dictionary, visual: Node3D) -> void:
	var slot: Variant = def.get("model_slot")
	if not (slot is Dictionary) or not visual.has_meta("model"):
		return
	var model: Node3D = visual.get_meta("model")
	var target: Node3D = model
	var node_name: String = str(slot.get("node", ""))
	if not node_name.is_empty():
		var found: Node = model.find_child(node_name, true, false)
		if found is Node3D:
			target = found
	var pos: Vector3 = _vec3(slot.get("pos", [0, 0, 0]))
	var rest: Transform3D = _transform_in(target, model) if target != model else Transform3D.IDENTITY
	var holder := Node3D.new()
	holder.position = rest.affine_inverse() * pos
	target.add_child(holder)
	_slots[id] = {"holder": holder, "base": holder.position,
			"enter": rest.basis.inverse() * _vec3(slot.get("enter", [0, 0, 0])),
			"size": float(slot.get("size", 0.5)), "empty": str(slot.get("empty", "")), "shown": ""}


## Zeigt in jedem Platz die passende Palette: Entpacker die Palette, die gerade ausgepackt wird
## (sie fährt am Anfang hinein), Palettierer eine leere oder die fertige Palette, Spawner die nächste.
func _update_slots() -> void:
	for id: int in _slots:
		var sl: Dictionary = _slots[id]
		var o: Variant = sim.objects.get(id)
		var want: String = ""
		var enter: float = 1.0
		if o is SimUnpacker:
			var u := o as SimUnpacker
			want = _model_of(u.current_pallet())
			enter = clampf(u.progress_ratio() / 0.2, 0.0, 1.0)
		elif o is SimPalletizer:
			var pz := o as SimPalletizer
			if pz.state() != SimPalletizer.STATE_WAITING and pz.targets.has(pz.current):
				want = _model_of(str(pz.targets[pz.current]["pallet"]))
			else:
				want = str(sl["empty"])
		elif o is SimDock:
			var d := o as SimDock
			if d.is_input and d.buffer > 0:
				want = _model_of(d.product_id)
		var holder: Node3D = sl["holder"]
		if want != sl["shown"]:
			for c: Node in holder.get_children():
				c.queue_free()
			var path: String = empty_pallet_model if want.begins_with("leer|") else want
			if not want.is_empty() and ResourceLoader.exists(path):
				if not _scenes.has(path):
					_scenes[path] = load(path)
				var inst: Node3D = (_scenes[path] as PackedScene).instantiate()
				inst.scale = Vector3.ONE * float(sl["size"])
				holder.add_child(inst)
				if want.begins_with("leer|"):
					var box := MeshInstance3D.new()
					var bm := BoxMesh.new()
					bm.size = Vector3(0.85, 0.5, 0.85)
					box.mesh = bm
					box.material_override = _product_mat(want.substr(5))
					box.position = Vector3(0, 0.5, 0)
					inst.add_child(box)
			sl["shown"] = want
		holder.position = (sl["base"] as Vector3) + (sl["enter"] as Vector3) * (1.0 - enter)


## Modell einer Ware. Paletten ohne eigenes Modell: "leer|<Ware>" = leere Palette mit farbiger Ladung.
func _model_of(product_id: String) -> String:
	var m: String = str(data.products.get(product_id, {}).get("model", ""))
	if m.is_empty() and data.is_pallet(product_id) and not empty_pallet_model.is_empty():
		return "leer|" + str(data.products[product_id]["pallet_of"])
	return m


func _vec3(v: Variant) -> Vector3:
	if v is Array and (v as Array).size() == 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO


## Legt für jeden Regalplatz eine (zunächst unsichtbare) Palette an: Fächer entlang der langen
## Seite, Ebenen aus buildings.json "slot_heights".
func _setup_rack(id: int, def: Dictionary, rect: Rect2i) -> void:
	var r := sim.objects[id] as SimRack
	var heights: Array = def.get("slot_heights", [0.15, 1.25, 2.35])
	var long_x: bool = rect.size.x >= rect.size.y
	var bays: int = maxi(rect.size.x if long_x else rect.size.y, 1)
	var per_level: int = maxi(ceili(float(r.capacity) / heights.size()), 1)
	var center: Vector3 = _rect_center(rect, 0.0)
	var length: float = bays * cell_size
	var nodes: Array[Node3D] = []
	for i in r.capacity:
		var level: int = i / per_level
		var bay: int = i % per_level
		var along: float = (float(bay) + 0.5) / per_level * length - length * 0.5
		var n := Node3D.new()
		n.position = center + (Vector3(along, 0, 0) if long_x else Vector3(0, 0, along)) \
				+ Vector3(0, float(heights[mini(level, heights.size() - 1)]), 0)
		n.visible = false
		add_child(n)
		nodes.append(n)
	_rack_loads[id] = nodes


## Zeigt in jedem Regalplatz die eingelagerte Palette (Holzpalette mit Ladung in der Warenfarbe).
func _update_racks() -> void:
	for id: int in _rack_loads:
		var r := sim.objects.get(id) as SimRack
		if r == null:
			continue
		var nodes: Array = _rack_loads[id]
		for i in nodes.size():
			var n: Node3D = nodes[i]
			var p: String = r.slots[i] if i < r.slots.size() else ""
			if str(n.get_meta("p", "")) != p:
				n.set_meta("p", p)
				for c: Node in n.get_children():
					c.queue_free()
				if not p.is_empty():
					_add_pallet_box(n, p)
			n.visible = not p.is_empty()


## Holzpalette mit farbiger Ladung (Inhalt der Palette), unten auf Höhe 0 des Knotens.
func _add_pallet_box(parent: Node3D, pallet_id: String) -> void:
	var shown: String = str(data.products[pallet_id].get("pallet_of", "")) if data.products.has(pallet_id) else ""
	_add_box(parent, Vector3(1.2, 0.12, 1.0), Vector3(0, 0.06, 0), _mats["wood"])
	_add_box(parent, Vector3(1.05, 0.5, 0.9), Vector3(0, 0.37, 0),
			_product_mat(shown if data.products.has(shown) else pallet_id))


## Koppelt ein Versand- oder Empfangs-Dock mit dem nächsten freien Gegenstück auf einem
## anderen Grundstück (höchstens link_max_cells Zellen entfernt).
func _autolink(id: int) -> void:
	var me := sim.objects.get(id) as SimLink
	if me == null or links.has(id):
		return
	var it: Dictionary = buildings.get_item(id)
	var max_d: float = float(data.buildings[it["type"]].get("link_max_cells", 40))
	var best: int = -1
	var best_d: float = INF
	for other: int in buildings.ids():
		var o := sim.objects.get(other) as SimLink
		if o == null or o.is_sender == me.is_sender or links.has(other):
			continue
		var oi: Dictionary = buildings.get_item(other)
		if oi["plot"] == it["plot"]:
			continue
		var d: float = Vector2((oi["rect"] as Rect2i).get_center() - (it["rect"] as Rect2i).get_center()).length()
		if d <= max_d and d < best_d:
			best = other
			best_d = d
	if best < 0:
		return
	var other_link := sim.objects[best] as SimLink
	me.partner = other_link
	other_link.partner = me
	links[id] = best
	links[best] = id
	var sender: int = id if me.is_sender else best
	var receiver: int = best if me.is_sender else id
	_link_lines[sender] = _make_link_line(buildings.get_item(sender)["rect"], buildings.get_item(receiver)["rect"])
	add_child(_link_lines[sender])


## Löst eine Kopplung. Gibt die id des Gegenstücks zurück (oder -1).
func _unlink(id: int) -> int:
	if not links.has(id):
		return -1
	var other: int = links[id]
	links.erase(id)
	links.erase(other)
	for k: int in [id, other]:
		var o := sim.objects.get(k) as SimLink
		if o != null:
			o.partner = null
		if _link_lines.has(k):
			(_link_lines[k] as Node).queue_free()
			_link_lines.erase(k)
	return other


## Gestrichelte Linie zwischen zwei gekoppelten Docks, knapp über dem Boden.
func _make_link_line(a: Rect2i, b: Rect2i) -> Node3D:
	var root := Node3D.new()
	var pa: Vector3 = _rect_center(a, 0.15)
	var pb: Vector3 = _rect_center(b, 0.15)
	var d: Vector3 = pb - pa
	var n: int = maxi(int(d.length() / 1.2), 1)
	var mat := _solid(Color(0.35, 0.75, 0.85))
	for i in n:
		if i % 2 == 1:
			continue
		var seg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.25, 0.08, d.length() / n)
		seg.mesh = bm
		seg.material_override = mat
		seg.position = pa + d * ((i + 0.5) / n)
		seg.rotation.y = atan2(d.x, d.z)
		root.add_child(seg)
	return root


## Setzt eine Test-Quelle (/spawnbox) auf die Zelle: liefert product mit rate pro Minute.
## Zeigt zu einem Nachbarband, das nicht in die Zelle hineinläuft, sonst nach +x.
## Gibt die Antwort für die Konsole zurück.
func place_spawnbox(cell: Vector2i, product: String, rate: float) -> String:
	var plot_id: int = plots.plot_at(cell)
	if plot_id < 0:
		return "Die Maus muss auf einem Grundstück stehen."
	var rect := Rect2i(cell, Vector2i.ONE)
	if not buildings.can_place(rect, plots.get_rect(plot_id)) or belts.has_belt(cell):
		return "Die Zelle ist schon belegt."
	var dir := Vector2i(1, 0)
	for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
		if belts.has_belt(cell + d) and belts.cells[cell + d]["dir"] != -d:
			dir = d
			break
	var id: int = add_building("spawnbox", rect, plot_id, dir)
	var dock := sim.objects.get(id) as SimDock
	if dock == null:
		return "Test-Quelle fehlt in data/buildings.json."
	dock.custom = true
	dock.product_id = product
	dock.rate_per_min = rate
	return "Test-Quelle für %s gesetzt." % data.product_name(product)


## Rote Ringe um Engpässe: Maschinen, die auf eine Zutat warten oder deren Ausgang voll ist,
## und Entpacker/Palettierer, die nicht ausgeben können.
func _update_marks() -> void:
	for id: int in sim.objects:
		var o: Variant = sim.objects[id]
		var bad: bool = false
		if show_bottlenecks and sim.time > 0.0:
			if o is SimMachine:
				bad = (o as SimMachine).state() != SimMachine.STATE_WORKING
			elif o is SimUnpacker:
				bad = (o as SimUnpacker).state() == SimUnpacker.STATE_BLOCKED
			elif o is SimPalletizer:
				bad = (o as SimPalletizer).state() == SimPalletizer.STATE_BLOCKED
		if bad and not _marks.has(id):
			_marks[id] = _make_mark(buildings.get_item(id)["rect"])
			add_child(_marks[id])
		if _marks.has(id):
			(_marks[id] as Node3D).visible = bad


func _make_mark(rect: Rect2i) -> MeshInstance3D:
	if _mark_mat == null:
		_mark_mat = _solid(Color(1.0, 0.2, 0.2))
		_mark_mat.emission_enabled = true
		_mark_mat.emission = Color(1.0, 0.1, 0.1)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	var r: float = maxf(rect.size.x, rect.size.y) * cell_size * 0.62
	torus.inner_radius = r - 0.18
	torus.outer_radius = r
	ring.mesh = torus
	ring.material_override = _mark_mat
	ring.position = _rect_center(rect, 0.12)
	return ring


## Zustand in Worten: arbeitet, wartet auf welche Zutat, oder Ausgang voll.
func _state_text(m: SimMachine) -> String:
	match m.state():
		SimMachine.STATE_WAITING:
			return "wartet auf %s" % data.product_name(m.missing_input())
		SimMachine.STATE_WORKING:
			return "arbeitet %d %%" % int(m.progress_ratio() * 100.0)
		_:
			return "Ausgang voll"


## Füllstand der Eingangspuffer, z.B. "Eisenerz 4/10 · Kohle 2/10".
func _inputs_text(m: SimMachine) -> String:
	var parts: PackedStringArray = []
	for id: String in m.recipe_in:
		parts.append("%s %d/%d" % [data.product_name(id), m.in_buffer[id], m.capacity])
	return " · ".join(parts)


## Ampelfarbe zur Auslastung.
func _ratio_color(ratio: float) -> Color:
	if ratio >= good_ratio:
		return Color(0.45, 1.0, 0.55)
	if ratio >= ok_ratio:
		return Color(1.0, 0.85, 0.35)
	return Color(1.0, 0.45, 0.4)


## Baut das Grey-Box-Modell eines Gebäudes. ghost_mat != null: durchsichtige Vorschau.
func _make_visual(def: Dictionary, rect: Rect2i, dir: Vector2i, ghost_mat: StandardMaterial3D) -> Node3D:
	var root := Node3D.new()
	root.position = _rect_center(rect, 0.0)
	var sx: float = rect.size.x * cell_size
	var sz: float = rect.size.y * cell_size
	var kind: String = def["kind"]
	var m := func(key: String) -> StandardMaterial3D: return ghost_mat if ghost_mat else _mats[key]

	if kind == "machine" and not _has_model(def):
		var body: StandardMaterial3D = ghost_mat if ghost_mat else _machine_mat(def)
		_add_box(root, Vector3(sx * 0.9, 3.0, sz * 0.9), Vector3(0, 1.5, 0), body)
		# Kamine aus den Daten, damit man die Maschinen auseinanderhält (Hochofen 1, Stahlwerk 2)
		var count: int = int(def.get("chimneys", 1))
		var back := Vector3(-dir.x, 0, -dir.y) * minf(sx, sz) * 0.2
		var side := Vector3(dir.y, 0, -dir.x) * minf(sx, sz) * 0.22
		for i in count:
			var chimney := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.5 if count == 1 else 0.35
			cyl.bottom_radius = 0.7 if count == 1 else 0.5
			cyl.height = 2.5
			chimney.mesh = cyl
			chimney.material_override = body
			var offset: float = 0.0 if count == 1 else (float(i) / float(count - 1) * 2.0 - 1.0)
			chimney.position = back + side * offset + Vector3(0, 4.2, 0)
			root.add_child(chimney)
		# Anschlüsse: blau hinten = Eingang, orange vorne = Ausgang
		var depth: float = (sx if dir.x != 0 else sz) * 0.45
		var fwd := Vector3(dir.x, 0, dir.y)
		var plate := Vector3(1.2, 1.2, 0.3) if dir.x == 0 else Vector3(0.3, 1.2, 1.2)
		_add_box(root, plate, fwd * depth + Vector3(0, 0.7, 0), m.call("port_out"))
		_add_box(root, plate, -fwd * depth + Vector3(0, 0.7, 0), m.call("port_in"))
		_add_arrow(root, Vector2(dir), 3.15, m.call("arrow"))
	elif kind == "rack":
		_make_rack(root, def, sx, sz, ghost_mat)
	elif _has_model(def):
		_add_model(root, def, dir, sx, sz, ghost_mat)
	elif kind == "unpacker" or kind == "palletizer":
		_make_packer(root, def, dir, sx, sz, ghost_mat)
	else:
		var is_input: bool = kind == "dock_in"
		_add_box(root, Vector3(sx * 0.9, 1.6, sz * 0.9), Vector3(0, 0.8, 0),
				m.call("dock_in" if is_input else "dock_out"))
		_add_arrow(root, Vector2(dir) if is_input else -Vector2(dir), 1.7, m.call("arrow"))
		# Würfel in der Farbe der Ware, damit man Erz- und Kohle-Dock unterscheiden kann
		if is_input and data.products.has(str(def.get("product", ""))):
			var pid: String = str(def["product"])
			var shown: String = str(data.products[pid].get("pallet_of", "")) if data.is_pallet(pid) else pid
			var pm: StandardMaterial3D = ghost_mat if ghost_mat else _product_mat(shown if data.products.has(shown) else pid)
			var top := Vector3(-dir.x, 0, -dir.y) * 0.9 + Vector3(0, 1.6, 0)
			if data.is_pallet(pid):
				_add_box(root, Vector3(1.2, 0.15, 1.2), top + Vector3(0, 0.075, 0), m.call("wood"))
				_add_box(root, Vector3(1.0, 0.6, 1.0), top + Vector3(0, 0.45, 0), pm)
			else:
				_add_box(root, Vector3(0.9, 0.9, 0.9), top + Vector3(0, 0.45, 0), pm)
	return root


## Palettenregal massgenau aus Teilen (wie die Bänder): blaue Ständer, orange Traversen,
## graue Fachböden auf den Höhen aus "slot_heights", ein Fach pro Zelle der langen Seite.
func _make_rack(root: Node3D, def: Dictionary, sx: float, sz: float, ghost_mat: StandardMaterial3D) -> void:
	if not _mats.has("rack_upright"):
		_mats["rack_upright"] = _solid(Color(0.22, 0.42, 0.72))
		_mats["rack_beam"] = _solid(Color(0.95, 0.55, 0.18))
		_mats["rack_deck"] = _solid(Color(0.72, 0.75, 0.78))
	var up: StandardMaterial3D = ghost_mat if ghost_mat else _mats["rack_upright"]
	var beam: StandardMaterial3D = ghost_mat if ghost_mat else _mats["rack_beam"]
	var deck: StandardMaterial3D = ghost_mat if ghost_mat else _mats["rack_deck"]
	var heights: Array = def.get("slot_heights", [0.12, 1.22, 2.32, 3.42])
	var long_x: bool = sx >= sz
	var length: float = maxf(sx, sz) - 0.2
	var depth: float = minf(sx, sz) - 0.5
	var bays: int = maxi(roundi(maxf(sx, sz) / cell_size), 1)
	var top: float = float(heights[heights.size() - 1]) + 1.0
	var along := func(a: float, b: float) -> Vector3: return Vector3(a, 0, b) if long_x else Vector3(b, 0, a)
	var size3 := func(a: float, h: float, b: float) -> Vector3: return Vector3(a, h, b) if long_x else Vector3(b, h, a)
	# Ständer an jeder Fachgrenze, vorne und hinten, mit Querstreben in der Tiefe
	for i in bays + 1:
		var a: float = -length * 0.5 + length * float(i) / bays
		for side: float in [-0.5, 0.5]:
			_add_box(root, size3.call(0.1, top, 0.1), along.call(a, side * depth) + Vector3(0, top * 0.5, 0), up)
		for h: float in [0.5, top * 0.5, top - 0.3]:
			_add_box(root, size3.call(0.06, 0.06, depth), along.call(a, 0.0) + Vector3(0, h, 0), up)
	# Traversen und Böden pro Ebene (die unterste Ebene steht auf dem Boden)
	for li in heights.size():
		var y: float = float(heights[li])
		if li > 0:
			for side: float in [-0.5, 0.5]:
				_add_box(root, size3.call(length, 0.14, 0.08), along.call(0.0, side * depth) + Vector3(0, y - 0.09, 0), beam)
			_add_box(root, size3.call(length, 0.04, depth), along.call(0.0, 0.0) + Vector3(0, y - 0.02, 0), deck)
	for side: float in [-0.5, 0.5]:
		_add_box(root, size3.call(length, 0.12, 0.08), along.call(0.0, side * depth) + Vector3(0, top - 0.06, 0), beam)


## Gibt es für dieses Gebäude ein 3D-Modell, das sich laden lässt?
func _has_model(def: Dictionary) -> bool:
	var path: String = str(def.get("model", ""))
	return not path.is_empty() and ResourceLoader.exists(path)


## Setzt das 3D-Modell eines Gebäudes ein: steht auf dem Boden, füllt model_fill der Grundfläche,
## sein Ausgang (model_front) zeigt in Flussrichtung. Darüber der Flusspfeil.
## ghost_mat != null: alle Teile durchsichtig als Vorschau.
func _add_model(root: Node3D, def: Dictionary, dir: Vector2i, sx: float, sz: float,
		ghost_mat: StandardMaterial3D) -> void:
	var scene := load(str(def["model"])) as PackedScene
	var model: Node3D = scene.instantiate()
	var meshes: Array[Node] = model.find_children("*", "MeshInstance3D", true, false)
	var box := AABB()
	for i in meshes.size():
		var mi := meshes[i] as MeshInstance3D
		var a: AABB = _transform_in(mi, model) * mi.get_aabb()
		box = a if i == 0 else box.merge(a)
		if ghost_mat:
			mi.material_override = ghost_mat
	# Ausgang des Modells auf die lokale +x-Achse drehen
	var front: String = str(def.get("model_front", "+x"))
	var turn: float = {"+x": 0.0, "-z": -PI / 2.0, "-x": PI, "+z": PI / 2.0}.get(front, 0.0)
	var holder := Node3D.new()
	holder.rotation.y = atan2(-float(dir.y), float(dir.x))
	var inner := Node3D.new()
	inner.rotation.y = turn
	var fill: float = float(def.get("model_fill", 0.9))
	# Lange Seite des Modells auf die lange Seite des Gebäudes (Regal 3 x 1), sonst wie bisher.
	var long_b: float = maxf(maxf(box.size.x, box.size.z), 0.001)
	var short_b: float = maxf(minf(box.size.x, box.size.z), 0.001)
	var s: float = minf(maxf(sx, sz) / long_b, minf(sx, sz) / short_b) * fill
	inner.scale = Vector3.ONE * s
	var c: Vector3 = box.get_center()
	model.position = Vector3(-c.x, -box.position.y, -c.z)
	inner.add_child(model)
	holder.add_child(inner)
	root.add_child(holder)
	root.set_meta("model", model)
	root.set_meta("model_scale", s)
	if def["kind"] == "rack":
		return  # ein Regal hat kein vorne und hinten
	_add_arrow(root, Vector2(dir), box.size.y * s + 0.6, ghost_mat if ghost_mat else _mats["arrow"])


## Transformation eines Knotens relativ zu einem Vorfahren (ohne Szenenbaum).
func _transform_in(node: Node3D, ancestor: Node3D) -> Transform3D:
	var t: Transform3D = Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != ancestor:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## Grey-Box für Entpacker (Kasten mit Greifarm) und Palettierer (Portal mit Schlitten über einer Palette).
## Eingang blau hinten, Ausgang orange vorne, beide auf Anschlusshöhe 0.7 m.
func _make_packer(root: Node3D, def: Dictionary, dir: Vector2i, sx: float, sz: float,
		ghost_mat: StandardMaterial3D) -> void:
	var m := func(key: String) -> StandardMaterial3D: return ghost_mat if ghost_mat else _mats[key]
	var body: StandardMaterial3D = ghost_mat if ghost_mat else _machine_mat(def)
	var fwd := Vector3(dir.x, 0, dir.y)
	var side := Vector3(dir.y, 0, -dir.x)
	var depth: float = (sx if dir.x != 0 else sz) * 0.45
	var along := func(f: float, s: float, w: float) -> Vector3:
		# Grösse eines Kastens: f entlang der Flussrichtung, s quer dazu, w = Höhe
		return Vector3(absf(fwd.x) * f + absf(side.x) * s, w, absf(fwd.z) * f + absf(side.z) * s)
	if def["kind"] == "unpacker":
		# Tunnel-Kasten, darauf ein Greifarm, hinten eine wartende Palette
		_add_box(root, along.call(sx * 0.55, sz * 0.8, 1.8), Vector3(0, 0.9, 0), body)
		_add_box(root, along.call(sx * 0.4, sz * 0.5, 0.15), Vector3(0, 0.7, 0), m.call("belt_dark"))
		_add_box(root, Vector3(0.5, 1.2, 0.5), side * 0.7 + Vector3(0, 2.4, 0), body)
		var arm := MeshInstance3D.new()
		var am := BoxMesh.new()
		am.size = Vector3(0.35, 0.35, 1.8)
		arm.mesh = am
		arm.material_override = body
		var holder := Node3D.new()
		holder.position = side * 0.7 + Vector3(0, 3.0, 0)
		holder.rotation.y = atan2(-fwd.x, -fwd.z)
		arm.position = Vector3(0, -0.2, 0.7)
		arm.rotation.x = 0.5
		holder.add_child(arm)
		root.add_child(holder)
		_add_box(root, Vector3(0.3, 0.6, 0.3), side * 0.7 - fwd * 1.3 + Vector3(0, 2.2, 0), m.call("accent"))
		_add_box(root, Vector3(1.2, 0.15, 1.2), -fwd * (depth - 0.4) + Vector3(0, 0.6, 0), m.call("wood"))
	else:
		# Portal aus vier Pfosten, oben ein gelber Schlitten, unten eine Palette mit Stapel
		var h: float = 3.0
		for a: float in [-1.0, 1.0]:
			for b: float in [-1.0, 1.0]:
				_add_box(root, Vector3(0.3, h, 0.3), fwd * a * sx * 0.32 + side * b * sz * 0.32 + Vector3(0, h * 0.5, 0), body)
		for b: float in [-1.0, 1.0]:
			_add_box(root, along.call(sx * 0.7, 0.3, 0.3), side * b * sz * 0.32 + Vector3(0, h, 0), body)
		_add_box(root, along.call(0.8, sz * 0.7, 0.35), Vector3(0, h, 0), m.call("accent"))
		_add_box(root, Vector3(0.25, 1.2, 0.25), Vector3(0, h - 0.7, 0), m.call("accent"))
		_add_box(root, Vector3(1.2, 0.15, 1.2), Vector3(0, 0.6, 0), m.call("wood"))
		_add_box(root, Vector3(1.0, 0.4, 1.0), Vector3(0, 0.88, 0), m.call("port_in"))
		_add_box(root, Vector3(0.6, 1.2, 0.5), side * sz * 0.38 - fwd * 0.6 + Vector3(0, 0.6, 0), body)
	var plate := Vector3(1.2, 1.2, 0.3) if dir.x == 0 else Vector3(0.3, 1.2, 1.2)
	_add_box(root, plate, fwd * depth + Vector3(0, 0.7, 0), m.call("port_out"))
	_add_box(root, plate, -fwd * depth + Vector3(0, 0.7, 0), m.call("port_in"))
	_add_arrow(root, Vector2(dir), 3.6, m.call("arrow"))


func _machine_mat(def: Dictionary) -> StandardMaterial3D:
	var key: String = "m_" + str(def["id"])
	if not _mats.has(key):
		_mats[key] = _solid(Color.from_string(str(def.get("color", "")), (_mats["machine"] as StandardMaterial3D).albedo_color))
	return _mats[key]


func _product_mat(product_id: String) -> StandardMaterial3D:
	var key: String = "p_" + product_id
	if not _mats.has(key):
		_mats[key] = _solid(data.products[product_id]["color"])
	return _mats[key]


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


## Flacher Pfeil (vierseitiger Kegel) in Flussrichtung, auf Höhe y.
func _add_arrow(parent: Node3D, flow: Vector2, y: float, mat: StandardMaterial3D) -> void:
	var arrow := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.9
	cone.height = 1.8
	cone.radial_segments = 4
	arrow.mesh = cone
	arrow.material_override = mat
	arrow.position.y = y
	arrow.rotation = Vector3(PI / 2.0, 0.0, 0.0)  # liegt flach, Spitze nach +z
	arrow.scale = Vector3(1.0, 1.0, 0.12)  # flacher Pfeil statt dicker Pyramide
	var holder := Node3D.new()
	holder.rotation.y = atan2(flow.x, flow.y)
	holder.add_child(arrow)
	parent.add_child(holder)


func _rect_center(rect: Rect2i, y: float) -> Vector3:
	var c := Vector2(rect.position) + Vector2(rect.size) * 0.5
	return Vector3(c.x * cell_size, y, c.y * cell_size)


func _transparent(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


func _solid(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	return mat
