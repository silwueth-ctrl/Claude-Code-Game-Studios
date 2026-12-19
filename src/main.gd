extends Node3D
## Wires data, simulation, 3D view, input and UI together. Owns the current
## tool, selection and the placement ghost. Two kinds of game: the Phase-0
## test area and the Phase-1 region (map of parcels, account, factories on
## own land). In the region the camera is either on the map (map_mode) or
## inside one factory, which then works exactly like in the test area.
##
## Command-line options after "--" (for tests and screenshots):
##   --demo[=name]     build an example (stahl, pc, oel, kette, lager, stockwerke, musterhalle) in the first plot;
##                     --demo=referenz:<produkt> builds a reference product's whole chain
##   --live            start all plots in live mode
##   --run=<seconds>   advance the simulation before the first frame
##   --select=<x,y>    select the entity at that plot cell
##   --category=<name> open a build-menu category
##   --bottlenecks     turn on /showbottlenecks
##   --debugstats      turn on /debugstats
##   --console         open the console
##   --keys            open the key help (H)
##   --noroof          hide roof trusses and lamps (U)
##   --card=<def_id>   show the build-menu card of a buildable (screenshots)
##   --tool=<def_id>   start with a build tool and show its ghost at the centre
##   --cmd=<line>      run a console command (repeatable, in order)
##   --focus=<x,y,d>   point the camera at plot cell x,y from distance d (metres)
##   --problems        open the notification list
##   --settings        open the settings menu
##   --trader          open the trader list (Händler)
##   --floor=<n>       show and edit floor n of the current plot (0 = EG)
##   --region          start a new game in the Phase-1 region (map)
##   --buy=<x,y>       region: buy parcel x,y (repeatable)
##   --factory=<x,y,size>  region: build a factory hall on own parcel x,y
##   --enter=<x,y>     region: go into the factory on parcel x,y
##   --scouts          region: keep deposits hidden until scouts find them (default with --region: all known)
##   --scout=<x,y>     region: buy a scout and send it to parcel x,y
##   --mine=<x,y>      region: build a Förderanlage on own deposit parcel x,y
##   --road=<x1,y1,x2,y2>  region: build a straight road between two parcel corners
##   --route=<a>><b>   region: truck route; a = mine:x,y or dock:px,py,cx,cy (factory parcel, dock cell), b = dock:... or city
##   --trucks=<n>      region: the last route gets n trucks
##   --rail=x1,y1,x2,y2  region: straight railway between two parcel corners · --routemode=zug|lkw for the following --route options
##   --power=ax,ay,bx,by region: power line between two corners · --plant=x,y[,type] power plant
##   --print       print account and bookings (headless balance checks)
##   --overlay=<a,b> region: switch on map overlays (fluss, probleme, besitz, finanzen, produktion, nachfrage, strom)
##   --bank=<a,b>   region: loan:<$>, bond:<$>, stock:<id>:<n>, ipo:<n>, insure:<id>, takeover:<id> (deals for screenshots) · --capital[=tab] open Bank & Börse
##   --stats=<Reiter> open the statistics menu on a tab (Übersicht, Produktion …)
##   --plotstats   open the statistics of the current factory
##   --sites       open the site list
##   --chain=<product> open the production chain overview
##   --rename=<key>:<name> rename a site (f3, mine:4_1)
##   --infotab=<0|1|2> open page Status / Verlauf / Technik of the info panel
##   --selecttruck=<id> region: select a truck on the map
##   --routefrom=<x,y> region: start planning a route at the mine on parcel x,y
##   --routes          region: open the route overview
##   --map             region: back to the map
##   --mapselect=<x,y> region: select parcel x,y on the map
##   --maptool=<tool>  region: map tool (buy, factory:mittel, ...); ghost at the selected parcel
##   --mapfocus=<x,y,d> region: camera on parcel x,y from distance d
##   --pitch=<deg>     camera pitch in degrees (screenshots)
##   --wheel=<n>       region: turn the mouse wheel n steps (negative = out), one per frame, at the screen centre
##   --finance         open the account panel ("Konto")
##   --startmenu       show the start screen even with other options

const CELL := VisualFactory.CELL

var world: WorldSim
var current_plot: FactoryPlot
var selection: Dictionary = {}
var tool_kind := "select"
var tool_def := ""
var rotation_idx := 0

var _reg: DataRegistry
var _rig: CameraRig
var _router: InputRouter
var _hud: Hud
var _console: ConsoleCommands
var _views: Dictionary = {}     ## plot id -> Array of PlotView, one per floor
var _ghost: Node3D
var _ghost_box: MeshInstance3D
var _ghost_arrow: Node3D
var _hover_world := Vector2i(-9999, -9999)
var _hover_valid := false
var _dragging := false
var _last_drag_cell := Vector2i(-9999, -9999)
var _drag_mode := ""
var _forced_hover := false
var _autosave_t := 0.0
var save_path := SaveGame.DEFAULT_PATH   ## tests point this elsewhere
var settings: GameSettings
var sound: SoundBoard
var ambience: FactoryAmbience
var problems := Problems.new()
var capital_panel: CapitalPanel   ## Bank & Börse window (region only)
var dash: Dashboards          ## statistics menu, site list, factory statistics, mini display
var skill_panel: SkillPanel   ## Skilltree screen
var chain_view: ChainView     ## full-screen production chain overview
var overlays: MapOverlays     ## switchable map overlays (region only)
var _sun: DirectionalLight3D
var _scan_t := 0.0
var _delivered_seen: Dictionary = {}   ## "plot|product" already delivered once
var _label_alpha := 1.0
var _wheel_left := 0                   ## --wheel: steps still to turn
var map_mode := false                  ## region: the map is shown, not a factory
var map_tool := "select"               ## "select", "buy", "factory:<size>", "bp:<name>", "mine", "hub", "road", "road_remove", "power", "power_remove", "plant:<type>"
var map_selection := Vector2i(-1, -1)  ## chosen parcel on the map
var _region_view: RegionView
var _map_hud: MapHud
var _ground: MeshInstance3D
var _last_click_ms := 0
var _last_click_parcel := Vector2i(-9, -9)
var _forced_map_hover := false
var _road_start := Vector2i(-1, -1)    ## corner where a road drag began (-1 = none)
var route_from: Dictionary = {}        ## start of a route being planned ({} = none)
var route_mode := "lkw"                ## "lkw" or "zug": what the route being planned uses
var route_plan: Dictionary = {}        ## automatic route being looked at: {"from", "to", "plans": Array[Dictionary], "sel": int}
var planner: RoutePlanner
var route_pick_plot := -1              ## factory clicked as target: choose its entry dock
var map_truck := -1                    ## selected truck on the map (-1 = none)


func _ready() -> void:
	_reg = DataRegistry.new()
	if not _reg.load_from_dir():
		push_error("Daten fehlerhaft: " + ", ".join(_reg.errors))
	world = WorldSim.new(_reg)
	world.blueprints = BlueprintStore.new()
	world.plots_changed.connect(_on_plots_changed)
	_console = ConsoleCommands.new(world)
	settings = GameSettings.new()
	sound = SoundBoard.new()
	add_child(sound)
	sound.setup(settings)
	_build_environment()
	_rig = CameraRig.new()
	add_child(_rig)
	ambience = FactoryAmbience.new()
	add_child(ambience)
	ambience.setup(world, _rig, sound)
	_router = InputRouter.new()
	add_child(_router)
	_build_ghost()
	current_plot = world.add_plot(_reg.start_plot)
	var links := LinkView.new()
	add_child(links)
	links.setup(world)
	_hud = Hud.new()
	add_child(_hud)
	_hud.setup(self)
	var dl := CanvasLayer.new()
	dl.layer = 5
	add_child(dl)
	dash = Dashboards.new()
	dl.add_child(dash)
	dash.setup(self)
	capital_panel = CapitalPanel.new()
	dl.add_child(capital_panel)
	capital_panel.setup(self)
	chain_view = ChainView.new()
	dl.add_child(chain_view)
	chain_view.setup(self)
	skill_panel = SkillPanel.new()
	dl.add_child(skill_panel)
	skill_panel.setup(self)
	_connect_input()
	_connect_hud()
	_focus_plot(current_plot)
	apply_settings()
	_apply_cmdline()
	var args := OS.get_cmdline_user_args()
	# Start screen only when the game itself starts (not inside a test script).
	if (args.is_empty() and get_tree().current_scene == self) or args.has("--startmenu"):
		var sm := StartMenu.new()
		add_child(sm)
		sm.setup(SaveGame.exists(save_path))
		sm.region_chosen.connect(start_region)
		sm.load_chosen.connect(func() -> void: _hud.toast(load_game()))


func _build_environment() -> void:
	var sc: Dictionary = _reg.visuals.get("scene", {})
	var col := func(k: String, d: String) -> Color: return Color(String(sc.get(k, d)))
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = col.call("sky_top", "#7f93a6")
	sky_mat.sky_horizon_color = col.call("sky_horizon", "#c9d2da")
	sky_mat.ground_horizon_color = col.call("ground_horizon", "#8a9096")
	sky_mat.ground_bottom_color = col.call("ground_bottom", "#4a4f55")
	sky_mat.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = float(sc.get("ambient_energy", 0.75))
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = float(sc.get("exposure", 0.8))
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.rotation_degrees = Vector3(float(sc.get("sun_pitch", -52.0)), float(sc.get("sun_yaw", -35.0)), 0)
	sun.light_color = col.call("sun_color", "#fff3e2")
	sun.light_energy = float(sc.get("sun_energy", 1.25))
	sun.shadow_enabled = true
	sun.shadow_blur = float(sc.get("shadow_blur", 1.5))
	sun.directional_shadow_max_distance = 180.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2000, 2000)
	ground.mesh = pm
	ground.position.y = -0.4
	ground.material_override = VisualFactory.material(col.call("ground", "#5b6066"))
	add_child(ground)
	_ground = ground


func _build_ghost() -> void:
	_ghost = Node3D.new()
	_ghost_box = MeshInstance3D.new()
	_ghost_box.mesh = BoxMesh.new()
	_ghost.add_child(_ghost_box)
	add_child(_ghost)
	_ghost.visible = false


func _connect_input() -> void:
	_router.hover_moved.connect(_on_hover)
	_router.primary_pressed.connect(_on_primary_pressed)
	_router.primary_dragged.connect(_on_primary_dragged)
	_router.primary_released.connect(func(p: Vector2) -> void:
		_dragging = false
		if map_mode:
			_map_release(p))
	_router.secondary_clicked.connect(_on_secondary_clicked)
	_router.orbit_requested.connect(func(d: Vector2) -> void: _rig.orbit(d.x, d.y))
	_router.pan_requested.connect(func(d: Vector2) -> void: _rig.pan(d.x, d.y))
	_router.keyboard_pan.connect(func(v: Vector2) -> void: _rig.pan_world(v))
	_router.zoom_requested.connect(_on_zoom)
	_router.action.connect(_on_action)


## Mouse wheel: zoom towards the cursor; in the region, zooming far enough
## in over a factory enters it and zooming out of it returns to the map.
func _on_zoom(steps: float, at: Vector2 = Vector2(-1.0, -1.0)) -> void:
	var mouse := get_viewport().get_mouse_position() if at.x < 0.0 else at
	if _over_ui(mouse):
		return
	_rig.zoom_at(steps, mouse)
	if not world.is_region() or _rig.flying():
		return
	if map_mode and steps > 0.0:
		var gp: Variant = _rig.ground_point(mouse, 0.0)
		if gp == null:
			return
		var pl := ZoomLod.plot_at(world, gp, CELL)
		if pl != null and _rig.distance <= ZoomLod.enter_distance(ZoomLod.plot_view_distance(pl.sim.size.x, CELL)):
			enter_plot(pl, true)
	elif not map_mode and steps < 0.0 and current_plot != null:
		if _rig.distance >= ZoomLod.leave_distance(ZoomLod.plot_view_distance(current_plot.sim.size.x, CELL)):
			enter_map(true)


func _connect_hud() -> void:
	_hud.tool_chosen.connect(set_tool)
	_hud.mode_toggled.connect(toggle_mode)
	_hud.speed_chosen.connect(func(s: int) -> void:
		world.speed = s
		world.paused = false)
	_hud.pause_toggled.connect(func() -> void: world.paused = not world.paused)
	_hud.plot_chosen.connect(func(i: int) -> void:
		if world.is_region():
			enter_plot(world.plots[i])
			return
		current_plot = world.plots[i]
		selection = {}
		_focus_plot(current_plot))
	_hud.map_requested.connect(enter_map)
	_hud.skills_requested.connect(func() -> void: skill_panel.toggle())
	_hud.finance_toggled.connect(func(on: bool) -> void:
		if _map_hud:
			_map_hud.show_finance(on))
	_hud.plot_added.connect(func(sid: String) -> void:
		var p := world.add_plot(sid)
		current_plot = p
		_hud.rebuild_plot_list()
		_focus_plot(p))
	_hud.command_entered.connect(_run_command)
	_hud.upgrade_requested.connect(func(id: int) -> void:
		var err := world.upgrade(current_plot, id)
		if not err.is_empty():
			_hud.toast(err)
			sound.play("fehler")
		else:
			sound.play("upgrade")
		_hud.refresh())
	_hud.dock_product_chosen.connect(func(id: int, prod: String) -> void:
		current_plot.sim.set_dock_product(id, prod))
	_hud.dock_pallets_toggled.connect(func(id: int, on: bool) -> void:
		current_plot.sim.set_dock_pallets(id, on))
	_hud.link_requested.connect(func(exit_id: int, pid: int, entry_id: int) -> void:
		var err := world.link_docks(current_plot, exit_id, world.plot_by_id(pid), entry_id)
		_hud.toast(err if not err.is_empty() else "Docks gekoppelt"))
	_hud.unlink_requested.connect(func(id: int) -> void:
		world.unlink_dock(current_plot, id)
		_hud.toast("Kopplung gelöst"))
	_hud.forklift_job_chosen.connect(func(id: int, src: String, dst: String) -> void:
		var wh := current_plot.sim.warehouse
		for f: SimForklift in wh.forklifts:
			if f.id == id:
				var err := wh.set_job(f, src, dst)
				if not err.is_empty():
					_hud.toast(err)
		_hud.refresh())
	_hud.problem_clicked.connect(jump_to)
	dash.jump_requested.connect(jump_to)
	dash.chain_requested.connect(func(prod: String) -> void: chain_view.open(prod))
	chain_view.jump_requested.connect(jump_to)
	dash.rename_confirmed.connect(func(key: String, n: String) -> void:
		var e := world.rename_site(key, n)
		_hud.toast(e if not e.is_empty() else "Umbenannt in „%s“" % n.strip_edges())
		_hud.rebuild_plot_list()
		if _map_hud:
			_map_hud.refresh())
	_hud.sell_requested.connect(func(prod: String, count: int, fl: int, rack: int) -> void:
		_hud.toast(sell(prod, count, fl, rack)))
	_hud.settings_changed.connect(func() -> void:
		apply_settings()
		settings.save())
	_hud.save_requested.connect(func() -> void: _hud.toast(save_game()))
	_hud.load_requested.connect(func() -> void: _hud.toast(load_game()))
	_hud.floor_step_requested.connect(func(d: int) -> void: set_floor(current_plot.current_floor + d))
	_hud.floor_add_requested.connect(func(office: bool) -> void:
		var err := world.add_floor(current_plot, office)
		if not err.is_empty():
			_hud.toast(err)
			sound.play("fehler")
			return
		sound.play("stockwerk")
		set_floor(current_plot.floors.size() - 1)
		_hud.toast("%s gebaut%s" % [FactoryPlot.floor_name(current_plot.current_floor), " (Büro, eingerichtet)" if office else ""]))
	_hud.floor_remove_requested.connect(func() -> void:
		var err := world.remove_top_floor(current_plot)
		_hud.toast(err if not err.is_empty() else "Oberstes Stockwerk abgerissen")
		_on_plots_changed()
		set_floor(current_plot.current_floor)
		_focus_plot(current_plot))
	_hud.vertical_dir_chosen.connect(func(c: Vector2i, up: bool) -> void:
		var v := current_plot.vertical_at(current_plot.current_floor, c)
		if not v.is_empty():
			current_plot.set_vertical_up(v, up)
		_hud.refresh())
	_hud.blueprint_save_requested.connect(func(n: String) -> void:
		world.blueprints.put(world.capture_blueprint(current_plot, n))
		_hud.toast("Blueprint \"%s\" gespeichert. Platzieren über + Fabrik." % n))
	_hud.blueprint_place_requested.connect(func(n: String) -> void:
		var err: Array[String] = []
		var p := world.place_blueprint(world.blueprints.get_layout(n), err)
		if p == null:
			_hud.toast(err[0])
			return
		if not err.is_empty():
			_hud.toast(err[0])
		current_plot = p
		_hud.rebuild_plot_list()
		_focus_plot(p))
	_hud.flush_requested.connect(func(c: Vector2i) -> void:
		current_plot.sim.flush_net_at(c)
		_hud.toast("Rohrnetz geleert"))


func _on_plots_changed() -> void:
	for id: int in _views.keys():
		if world.plot_by_id(id) == null:
			for v: Node in _views[id]:
				v.queue_free()
			_views.erase(id)
	if _region_view:
		_region_view.refresh()
	for p: FactoryPlot in world.plots:
		var list: Array = _views.get(p.id, [])
		while list.size() > p.floors.size():
			(list.pop_back() as Node).queue_free()
		while list.size() < p.floors.size():
			var v := PlotView.new()
			add_child(v)
			v.setup(world, p, list.size())
			v.set_edit_tint(p.edit_mode)
			list.append(v)
		_views[p.id] = list
	_update_floor_views()
	if _hud:
		_hud.rebuild_plot_list()


## Shows each plot's floors up to the one being edited; the ones above
## are hidden so the current floor is fully visible.
func _update_floor_views() -> void:
	for p: FactoryPlot in world.plots:
		for v: PlotView in _views.get(p.id, []):
			v.visible = v.floor_idx <= p.current_floor


func _set_tint(p: FactoryPlot) -> void:
	for v: PlotView in _views.get(p.id, []):
		v.set_edit_tint(p.edit_mode)


## Height of the floor being edited in the current plot (metres).
func floor_y() -> float:
	return current_plot.current_floor * PlotView.floor_height(_reg) if current_plot else 0.0


## Switches the current plot to floor [param f] (clamped).
func set_floor(f: int) -> void:
	if current_plot == null:
		return
	var nf := clampi(f, 0, current_plot.floors.size() - 1)
	if nf == current_plot.current_floor:
		return
	current_plot.current_floor = nf
	selection = {}
	_update_floor_views()
	_rig.focus(Vector3(_rig.position.x, floor_y(), _rig.position.z))
	_update_ghost()
	_hud.refresh()


func _focus_plot(p: FactoryPlot, animate: bool = false) -> void:
	var center := Vector3((p.origin.x + p.sim.size.x * 0.5) * CELL, p.current_floor * PlotView.floor_height(_reg), (p.origin.y + p.sim.size.y * 0.5) * CELL)
	var d := ZoomLod.plot_view_distance(p.sim.size.x, CELL)
	if animate:
		_rig.fly_to(center, d)
	else:
		_rig.focus(center, d)


func set_tool(kind: String, def_id: String) -> void:
	tool_kind = kind
	tool_def = def_id
	if kind == "build" and (current_plot == null or map_mode):
		tool_kind = "select"
		tool_def = ""
	elif kind == "build" and not current_plot.edit_mode:
		_hud.toast("Bauen nur im Edit-Modus (Tab)")
		tool_kind = "select"
		tool_def = ""
	_update_ghost()


func toggle_mode() -> void:
	if current_plot == null or map_mode:
		return
	current_plot.edit_mode = not current_plot.edit_mode
	_set_tint(current_plot)
	if not current_plot.edit_mode and tool_kind == "build":
		set_tool("select", "")
	_hud.refresh()


func _on_action(a: String) -> void:
	if _hud.console_open():
		pass
	elif a == "toggle_stats":
		dash.toggle("stats")
		return
	elif a == "toggle_capital":
		if world.is_region():
			capital_panel.toggle()
		return
	elif a == "toggle_sites":
		dash.toggle("sites")
		return
	elif a == "toggle_chain":
		if chain_view.visible:
			chain_view.close()
		else:
			chain_view.open("")
		return
	elif a == "toggle_plot_stats":
		if current_plot != null and not map_mode:
			dash.toggle("plot", current_plot.id)
		return
	elif a == "toggle_skills":
		if not _hud.console_open():
			skill_panel.toggle()
		return
	elif a == "tool_select" and (chain_view.visible or dash.is_open() or skill_panel.visible or capital_panel.is_open()):
		capital_panel.close_window()
		chain_view.close()
		skill_panel.close()
		dash.close_window()
		dash.rename.close()
		return
	if a == "toggle_map":
		if world.is_region() and not _hud.console_open():
			if map_mode and current_plot != null:
				enter_plot(current_plot, true)
			elif not map_mode:
				enter_map(true)
		return
	if a == "toggle_finance":
		if _map_hud and not _hud.console_open():
			_map_hud.show_finance(not _map_hud.finance_open())
			_hud.set_finance_pressed(_map_hud.finance_open())
		return
	if map_mode:
		match a:
			"tool_select":
				if not route_from.is_empty() or not route_plan.is_empty():
					_cancel_route()
				map_truck = -1
				set_map_tool("select")
			"toggle_pause":
				world.paused = not world.paused
			"toggle_console":
				_hud.toggle_console()
			"toggle_help":
				_hud.toggle_help()
			"speed_1", "speed_2", "speed_4":
				world.speed = int(a.split("_")[1])
				world.paused = false
		_router.enabled = not _hud.console_open()
		return
	match a:
		"rotate":
			rotation_idx = (rotation_idx + 1) % 4
			sound.play("drehen")
			_update_ghost()
		"toggle_mode":
			if not _hud.console_open():
				toggle_mode()
		"toggle_pause":
			world.paused = not world.paused
		"tool_demolish":
			set_tool("demolish", "")
		"tool_belt":
			set_tool("build", "foerderband")
		"tool_pipe":
			set_tool("build", "rohrleitung")
		"tool_track":
			set_tool("build", "staplerweg")
		"floor_up":
			set_floor(current_plot.current_floor + 1)
		"floor_down":
			set_floor(current_plot.current_floor - 1)
		"tool_select":
			set_tool("select", "")
			selection = {}
		"toggle_console":
			_hud.toggle_console()
		"toggle_help":
			_hud.toggle_help()
		"toggle_roof":
			_hud.toggle_roof()
		"speed_1", "speed_2", "speed_4":
			world.speed = int(a.split("_")[1])
			world.paused = false
	_router.enabled = not _hud.console_open()


func _run_command(line: String) -> void:
	var cmd := line.strip_edges().split(" ")[0].to_lower()
	if cmd == "/save" or cmd == "/load":
		var msg := save_game() if cmd == "/save" else load_game()
		_hud.log_line(msg)
		_hud.toast(msg)
		return
	if current_plot == null or map_mode:
		_hud.log_line("Dieser Befehl braucht eine Fabrik: erst eine betreten (Doppelklick auf der Karte).")
		return
	var local := current_plot.to_local(_hover_world) if _hover_valid else Vector2i(-1, -1)
	_console.focus_plot = null
	var out := _console.run(line, current_plot, local)
	_hud.log_line(out)
	_on_plots_changed()
	if _console.focus_plot != null:
		current_plot = _console.focus_plot
		selection = {}
		_hud.rebuild_plot_list()
		_focus_plot(current_plot)
		_hud.refresh()


## Machine under the mouse (for the tooltip), or null.
func hover_machine() -> SimMachine:
	if not _hover_valid or tool_kind == "build" or map_mode or current_plot == null:
		return null
	return current_plot.sim.machine_at(current_plot.to_local(_hover_world))


func _cell_at(screen: Vector2) -> Variant:
	var gp: Variant = _rig.ground_point(screen, floor_y())
	if gp == null:
		return null
	var p: Vector3 = gp
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


func _on_hover(screen: Vector2) -> void:
	if map_mode:
		_map_hover(screen)
		return
	if _forced_hover:
		return
	if _over_ui(screen):
		_hover_valid = false
		_update_ghost()
		return
	var c: Variant = _cell_at(screen)
	_hover_valid = false
	if c != null:
		_hover_world = c
		var p := world.plot_at(c)
		if p != null and world.is_region() and p != current_plot:
			p = null   # in the region only the factory you went into
		if p != null:
			if p != current_plot and not _dragging:
				current_plot = p
				_hud.rebuild_plot_list()
			_hover_valid = p == current_plot
	_update_ghost()


func _update_ghost() -> void:
	if tool_kind != "build" or not _hover_valid:
		_ghost.visible = false
		return
	var local := current_plot.to_local(_hover_world)
	var fp := _reg.footprint(tool_def, rotation_idx)
	var err := current_plot.vertical_error(tool_def, local, current_plot.current_floor) if _reg.logistics_kind(tool_def) == "vertical" else current_plot.sim.placement_error(tool_def, local, rotation_idx)
	var cost := world.cost_of(tool_def)
	if err.is_empty() and not (world.freebuild or world.infinite_money) and world.money < cost:
		err = "Geld"
	_ghost.visible = true
	_ghost.position = Vector3((_hover_world.x + fp.x * 0.5) * CELL, floor_y(), (_hover_world.y + fp.y * 0.5) * CELL)
	var bm := _ghost_box.mesh as BoxMesh
	var h := 0.3 if _reg.logistics_kind(tool_def) in ["belt", "crossing", "pipe", "track", "forklift"] else 1.6
	bm.size = Vector3(fp.x * CELL - 0.1, h, fp.y * CELL - 0.1)
	_ghost_box.position.y = h * 0.5
	_ghost_box.material_override = VisualFactory.material(Color(UiTheme.OK, 0.45) if err.is_empty() else Color(UiTheme.BAD, 0.45), true, true)
	if _ghost_arrow:
		_ghost_arrow.queue_free()
	_ghost_arrow = null
	var kind := _reg.logistics_kind(tool_def)
	if kind == "pipe":
		_ghost_box.position.y = 1.15
	if kind in ["", "belt"]:
		_ghost_arrow = VisualFactory.arrow(rotation_idx, Color(1, 1, 1, 0.9), 1.0 if fp == Vector2i.ONE else 1.6)
		_ghost_arrow.position.y = h + 0.05
		_ghost.add_child(_ghost_arrow)


func _on_primary_pressed(screen: Vector2) -> void:
	if map_mode:
		if not _over_ui(screen):
			_map_click(screen)
		return
	if _over_ui(screen) or not _hover_valid:
		return
	var local := current_plot.to_local(_hover_world)
	_dragging = true
	_last_drag_cell = local
	match tool_kind:
		"build":
			var kind := _reg.logistics_kind(tool_def)
			_drag_mode = kind if kind in ["belt", "pipe", "track"] else ""
			_try_build(local, rotation_idx)
		"demolish":
			_drag_mode = "demolish"
			_demolish(local)
		_:
			_drag_mode = ""
			_select(local)


func _on_primary_dragged(screen: Vector2) -> void:
	if map_mode:
		if map_tool in ["road", "power", "rail"] and _road_start.x >= 0:
			var n: Variant = _node_at(screen)
			if n != null:
				var b := _straight(_road_start, n)
				_region_view.show_road_preview(_road_start, b, _road_ok(_road_start, b, map_tool), map_tool)
			return
		if map_tool == "buy" and not _over_ui(screen):
			var mp: Variant = _parcel_at(screen)
			if mp != null and not world.region.owned.has(mp) and world.region.buildable(mp):
				_map_apply_tool(mp, true)
		return
	if not _dragging or _drag_mode.is_empty() or not _hover_valid:
		return
	var local := current_plot.to_local(_hover_world)
	if local == _last_drag_cell:
		return
	if _drag_mode == "demolish":
		_demolish(local)
		_last_drag_cell = local
		return
	if _drag_mode == "pipe" or _drag_mode == "track":
		# Pipe/track drag: walk cell by cell, no direction.
		while _last_drag_cell != local:
			var diff := local - _last_drag_cell
			_last_drag_cell += Vector2i(signi(diff.x), 0) if absi(diff.x) >= absi(diff.y) else Vector2i(0, signi(diff.y))
			_try_build(_last_drag_cell, 0)
		_update_ghost()
		return
	# Belt drag: walk cell by cell, pointing each belt toward the next one.
	while _last_drag_cell != local:
		var diff := local - _last_drag_cell
		var step := Vector2i(signi(diff.x), 0) if absi(diff.x) >= absi(diff.y) else Vector2i(0, signi(diff.y))
		var dir := FactorySim.DIRS.find(step)
		_set_belt_dir(_last_drag_cell, dir)
		_last_drag_cell += step
		rotation_idx = dir
		_try_build(_last_drag_cell, dir)
	_update_ghost()


func _set_belt_dir(local: Vector2i, dir: int) -> void:
	var b: SimBelt = current_plot.sim.belts.get(local)
	if b and b.dir != dir:
		current_plot.sim.remove_at(local)
		current_plot.sim.place("foerderband", local, dir)


func _try_build(local: Vector2i, rot: int) -> void:
	if current_plot.sim.belts.has(local) and _reg.logistics_kind(tool_def) == "belt":
		_set_belt_dir(local, rot)
		return
	if current_plot.sim.belts.has(local) and _reg.logistics_kind(tool_def) == "crossing":
		world.demolish(current_plot, local)   # a crossing replaces the belt it goes on
	if current_plot.sim.pipes.has(local) and _reg.logistics_kind(tool_def) == "pipe":
		return
	if current_plot.sim.tracks.has(local) and _reg.logistics_kind(tool_def) == "track":
		return
	var err := world.build(current_plot, tool_def, local, rot)
	if err.is_empty():
		sound.play(build_sound(_reg.logistics_kind(tool_def)))
		_hud.note_built(tool_def)
	var quiet := (_drag_mode in ["belt", "pipe", "track"]) and not err.begins_with("Nicht genug") and not err.contains("mischen")
	if not err.is_empty() and not quiet:
		_hud.toast(err)
		sound.play("fehler")


## Sound for placing a buildable of logistics kind [param kind] ("" = machine).
static func build_sound(kind: String) -> String:
	match kind:
		"belt", "crossing", "track":
			return "band_legen"
		"pipe":
			return "rohr_legen"
	return "bauen"


func _demolish(local: Vector2i) -> void:
	if not current_plot.edit_mode:
		_hud.toast("Abreissen nur im Edit-Modus (Tab)")
		return
	if not world.demolish(current_plot, local).is_empty():
		sound.play("abreissen")
	selection = {}


func _on_secondary_clicked(screen: Vector2) -> void:
	if map_mode:
		if not route_from.is_empty() or not route_plan.is_empty():
			_cancel_route()
		set_map_tool("select")
		return
	if _over_ui(screen) or not _hover_valid:
		return
	if tool_kind == "build":
		set_tool("select", "")
		return
	_demolish(current_plot.to_local(_hover_world))


func _select(local: Vector2i) -> void:
	var occ: Dictionary = current_plot.sim.occupancy.get(local, {})
	var fl := current_plot.sim.warehouse.forklift_at(local)
	if fl != null:
		selection = {"kind": "forklift", "id": fl.id}
		_hud.refresh()
		return
	match occ.get("kind", ""):
		"machine", "dock", "converter", "rack":
			selection = {"kind": occ["kind"], "id": occ["id"]}
		"belt", "crossing", "track":
			selection = {"kind": occ["kind"], "cell": local}
		_:
			if current_plot.sim.pipes.has(local):
				selection = {"kind": "pipe", "cell": local}
			else:
				selection = {}
	_hud.refresh()


func _process(delta: float) -> void:
	if _wheel_left != 0:
		var st := signf(float(_wheel_left))
		_wheel_left -= int(st)
		_on_zoom(st, get_viewport().get_visible_rect().size * 0.5)
	_fade_labels()
	if _region_view != null:
		_region_view.set_people_visible(map_mode and _rig.distance <= _region_view.people_distance())
	world.tick(delta)
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 1.0
		_scan_problems()
	_autosave_t += delta
	if _autosave_t >= float(_reg.bal("save", "autosave_s", 300.0)):
		_autosave_t = 0.0
		var err := SaveGame.save_to(world, save_path)
		_hud.toast("Automatisch gespeichert" if err.is_empty() else err)


## Map labels fade out when the camera is very far away (zoom level of detail).
func _fade_labels() -> void:
	if overlays == null or not map_mode:
		return
	var a := ZoomLod.label_alpha(_rig.distance)
	if is_equal_approx(a, _label_alpha):
		return
	_label_alpha = a
	overlays.set_label_alpha(a)


## Applies volumes, window mode and shadows from [member settings].
func apply_settings() -> void:
	sound.apply_volumes()
	if _sun:
		_sun.shadow_enabled = settings.shadows
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want and (settings.fullscreen or DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN):
			DisplayServer.window_set_mode(want)


## Updates the notification list; new problems sound the alarm (unless
## muted), and a plot's first delivery of a product plays a chime.
func _scan_problems() -> void:
	var fresh := problems.scan(world, Time.get_ticks_msec() / 1000.0)
	for e: Dictionary in fresh:
		if int(e["sev"]) >= 2 and settings.alarm_on(String(e["kind"])):
			sound.play("alarm")
			break
	_hud.set_problems(problems.items)
	for p: FactoryPlot in world.plots:
		for d: SimDock in p.ground().docks.values():
			if d.is_input or d.vertical:
				continue
			for prod: String in d.delivered:
				var key := "%d|%s" % [p.id, prod]
				if not _delivered_seen.has(key):
					_delivered_seen[key] = true
					sound.play("lieferung")
					_hud.toast("Erste Lieferung: %s aus %s" % [_reg.display_name(prod), p.name])


## Goes to the place of a notification: plot, floor, selection, camera.
func jump_to(e: Dictionary) -> void:
	if world.is_region() and (e.has("parcel") or e.has("truck") or e.has("city")):
		enter_map()
		map_truck = -1
		_region_view.selected_truck = -1
		var target := Vector2i(-1, -1)
		if e.has("truck"):
			map_truck = int(e["truck"])
			_region_view.selected_truck = map_truck
			var r := world.fleet.route_of_truck(map_truck)
			if not r.is_empty() and not (r["path"] as Array).is_empty():
				var n: Vector2i = r["path"][0]
				target = n
		elif e.has("parcel"):
			target = e["parcel"]
		else:
			var cs: Array = world.region.city_site(int(e["city"]) if typeof(e["city"]) == TYPE_INT else 0)
			target = (cs[0] as Vector2i) + Vector2i(int(cs[1]) / 2, int(cs[1]) / 2)
		if target.x >= 0:
			if not e.has("truck"):
				map_selection = target
				_region_view.show_selection(target, _site_span(target))
			var pm := world.region.parcel_cells * CELL
			_rig.focus(Vector3((float(target.x) + 0.5) * pm, 0.0, (float(target.y) + 0.5) * pm), 260.0)
		_map_hud.refresh()
		return
	var p := world.plot_by_id(int(e.get("plot_id", -1)))
	if p == null:
		return
	if world.is_region():
		enter_plot(p)
	current_plot = p
	_hud.rebuild_plot_list()
	set_floor(int(e.get("floor", 0)))
	var c: Vector2i = e.get("cell", Vector2i.ZERO)
	if c.x < 0:
		selection = {}
		_focus_plot(p)
		_hud.refresh()
		return
	_select(c)
	_rig.focus(Vector3((p.origin.x + c.x + 0.5) * CELL, floor_y(), (p.origin.y + c.y + 0.5) * CELL), 30.0)


## Händler-Notausgang: sells pallets of [param prod] from the racks of the
## current plot. Returns the text for the toast.
func sell(prod: String, count: int = -1, fl: int = -1, rack: int = -1) -> String:
	if current_plot == null:
		return "Keine Fabrik gewählt"
	var r: Array = world.sell_pallets(current_plot, prod, count, fl, rack)
	if int(r[0]) == 0:
		sound.play("fehler")
		return "Keine freien Paletten %s im Lager" % _reg.display_name(prod)
	sound.play("verkauf")
	return "%d %s %s verkauft: +%s" % [int(r[0]), "Palette" if int(r[0]) == 1 else "Paletten", _reg.display_name(prod), WorldSim.format_money(float(r[1]))]


## Saves the test area. Returns the text for the toast.
func save_game() -> String:
	_autosave_t = 0.0
	var err := SaveGame.save_to(world, save_path)
	return "Spiel gespeichert" if err.is_empty() else err


## Loads the saved test area and rebuilds the views. Returns the toast text.
func load_game() -> String:
	if not SaveGame.exists(save_path):
		return "Noch kein Spielstand gespeichert"
	_clear_views()
	selection = {}
	set_tool("select", "")
	var err := SaveGame.load_from(world, save_path)
	_delivered_seen.clear()
	for p: FactoryPlot in world.plots:
		for d: SimDock in p.ground().docks.values():
			for prod: String in d.delivered:
				_delivered_seen["%d|%s" % [p.id, prod]] = true
	if world.is_region():
		current_plot = world.plots[0] if not world.plots.is_empty() else null
		_setup_region_ui()
		_on_plots_changed()
		enter_map()
		return "Spielstand geladen" if err.is_empty() else "Geladen, aber: " + err
	_teardown_region_ui()
	if world.plots.is_empty():
		current_plot = world.add_plot(_reg.start_plot)
	current_plot = world.plots[0]
	_on_plots_changed()
	_focus_plot(current_plot)
	_hud.refresh()
	return "Spielstand geladen" if err.is_empty() else "Geladen, aber: " + err


func _apply_cmdline() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--demo" or a.begins_with("--demo="):
			var which := a.split("=")[1] if a.contains("=") else "stahl"
			if which == "musterhalle" and current_plot.sim.size.x < 30:
				current_plot = world.add_plot("gross")
				_hud.rebuild_plot_list()
				_focus_plot(current_plot)
			world.freebuild = true
			_run_command("/demo " + which.replace(":", " "))
			world.freebuild = false
		elif a == "--region":
			start_region()
			if not args.has("--scouts"):
				world.region.reveal_all()   # pictures and tests: all deposits known unless the scouts are the topic
		elif a.begins_with("--scout="):
			var b := a.split("=")[1].split(",")   # --scout=x,y: buy a scout and send it there
			world.scouts.buy()
			world.scouts.send(Vector2i(int(b[0]), int(b[1])))
		elif a.begins_with("--buy="):
			var b := a.split("=")[1].split(",")
			var e := world.buy_parcel(Vector2i(int(b[0]), int(b[1])))
			if not e.is_empty():
				push_warning(e)
		elif a.begins_with("--factory="):
			var b := a.split("=")[1].split(",")
			var errs: Array[String] = []
			var fp := world.build_factory(Vector2i(int(b[0]), int(b[1])), b[2] if b.size() > 2 else "mittel", errs)
			if fp == null:
				push_warning(errs[0])
			else:
				current_plot = fp
				_on_plots_changed()
		elif a.begins_with("--enter="):
			var b := a.split("=")[1].split(",")
			var q := Vector2i(int(b[0]), int(b[1]))
			if world.region.sites.has(q):
				enter_plot(world.plot_by_id(int(world.region.sites[q])))
		elif a.begins_with("--mine="):
			var b := a.split("=")[1].split(",")
			var e := world.build_mine(Vector2i(int(b[0]), int(b[1])))
			if not e.is_empty():
				push_warning(e)
		elif a.begins_with("--road="):
			var b := a.split("=")[1].split(",")
			var r: Array = world.build_road(Vector2i(int(b[0]), int(b[1])), Vector2i(int(b[2]), int(b[3])))
			if not String(r[1]).is_empty():
				push_warning(String(r[1]))
		elif a.begins_with("--rail="):
			var rl := a.split("=")[1].split(",")
			var rres: Array = world.build_rail(Vector2i(int(rl[0]), int(rl[1])), Vector2i(int(rl[2]), int(rl[3])))
			if not String(rres[1]).is_empty():
				push_warning(String(rres[1]))
		elif a.begins_with("--routemode="):
			route_mode = a.split("=")[1]
		elif a.begins_with("--power="):
			var pw := a.split("=")[1].split(",")
			world.build_power_line(Vector2i(int(pw[0]), int(pw[1])), Vector2i(int(pw[2]), int(pw[3])))
		elif a.begins_with("--hub="):
			var hh := a.split("=")[1].split(",")
			var he := world.build_hub(Vector2i(int(hh[0]), int(hh[1])))
			if not he.is_empty():
				push_warning(he)
		elif a.begins_with("--plant="):
			var pp := a.split("=")[1].split(",")
			world.build_plant(Vector2i(int(pp[0]), int(pp[1])), pp[2] if pp.size() > 2 else "windpark")
		elif a.begins_with("--route="):
			# --route=mine:x,y>dock:x,y,dockcellx,dockcelly  or  >city[:id] ; optional :n trucks via --trucks
			var spec := a.split("=")[1]
			var parts := spec.split(">")
			var eps: Array[Dictionary] = []
			for part: String in parts:
				var kv := part.split(":")
				var nums := kv[1].split(",") if kv.size() > 1 else PackedStringArray()
				match kv[0]:
					"mine":
						eps.append({"kind": "mine", "parcel": Vector2i(int(nums[0]), int(nums[1]))})
					"city":
						eps.append({"kind": "city", "id": int(nums[0]) if not nums.is_empty() else 0})
					"hub":
						eps.append({"kind": "hub", "parcel": Vector2i(int(nums[0]), int(nums[1]))})
					"dock":
						var pl := world.plot_by_id(int(world.region.sites.get(Vector2i(int(nums[0]), int(nums[1])), -1)))
						var dk: SimDock = pl.ground().dock_at(Vector2i(int(nums[2]), int(nums[3]))) if pl else null
						eps.append({"kind": "dock", "plot": pl.id if pl else -1, "dock": dk.id if dk else -1})
			var res: Array = world.fleet.add_route(eps[0], eps[1], route_mode)
			if not String(res[1]).is_empty():
				push_warning(String(res[1]))
			elif a.contains("#"):
				pass
		elif a.begins_with("--trucks="):
			var n := int(a.split("=")[1])
			if not world.fleet.routes.is_empty():
				for i in n - 1:
					world.fleet.add_truck(world.fleet.routes[-1])
		elif a.begins_with("--selecttruck="):
			map_truck = int(a.split("=")[1])
			_region_view.selected_truck = map_truck
		elif a.begins_with("--plan="):
			# --plan=mine:x,y>city:id  : opens the route planner's proposal
			var pparts := a.split("=")[1].split(">")
			var pe: Array[Dictionary] = []
			for part: String in pparts:
				var kv := part.split(":")
				var nums := kv[1].split(",")
				if kv[0] == "mine" or kv[0] == "hub":
					pe.append({"kind": kv[0], "parcel": Vector2i(int(nums[0]), int(nums[1]))})
				else:
					pe.append({"kind": "city", "id": int(nums[0])})
			_make_plan(pe[0], pe[1])
		elif a.begins_with("--plansel="):
			_plan_select(int(a.split("=")[1]))
		elif a.begins_with("--routefrom="):
			var b := a.split("=")[1].split(",")
			route_from = {"kind": "mine", "parcel": Vector2i(int(b[0]), int(b[1]))}
		elif a.begins_with("--routes"):
			_map_hud._routes_btn.button_pressed = true
		elif a == "--map":
			enter_map()
		elif a.begins_with("--mapselect="):
			var b := a.split("=")[1].split(",")
			map_selection = Vector2i(int(b[0]), int(b[1]))
			_region_view.show_selection(map_selection, _site_span(map_selection))
		elif a.begins_with("--maptool="):
			set_map_tool(a.split("=")[1])
			_forced_map_hover = true
			_show_map_hover(map_selection)
		elif a.begins_with("--mapfocus="):
			var f := a.split("=")[1].split(",")
			var pm := world.region.parcel_cells * CELL
			_rig.focus(Vector3((float(f[0]) + 0.5) * pm, 0.0, (float(f[1]) + 0.5) * pm), float(f[2]) if f.size() > 2 else 200.0)
		elif a.begins_with("--pitch="):
			_rig.pitch = deg_to_rad(float(a.split("=")[1]))
		elif a.begins_with("--wheel="):
			_wheel_left = int(a.split("=")[1])
		elif a == "--finance":
			if _map_hud:
				_map_hud.show_finance(true)
				_hud.set_finance_pressed(true)
		elif a == "--live":
			for p: FactoryPlot in world.plots:
				p.edit_mode = false
				_set_tint(p)
			_hud.refresh()
			if tool_kind == "build":
				set_tool("select", "")
		elif a.begins_with("--run="):
			var secs := float(a.split("=")[1])
			var steps := int(secs / 0.05)
			for i in steps:
				world.advance(0.05)
		elif a == "--print":
			print("BILANZ t=%.0f s Konto=%.0f Vermoegen=%.0f" % [world.time, world.money, world.net_worth()])
			for c: String in world.economy.totals:
				print("  %-14s gesamt %9.0f  zuletzt %8.1f/min" % [c, float(world.economy.totals[c]), world.economy.per_minute(c, world.time)])
		elif a.begins_with("--overlay="):
			for layer: String in a.split("=")[1].split(","):
				_map_hud.set_overlay(layer, true)
		elif a.begins_with("--stats="):
			dash.open_tab(a.split("=")[1])
		elif a.begins_with("--bank="):
			for deal: String in a.split("=")[1].split(","):
				var q := deal.split(":")
				match q[0]:
					"loan":
						world.capital.take_loan(world, float(q[1]))
					"bond":
						world.capital.buy_bond(world, float(q[1]))
					"stock":
						world.capital.buy_stock(world, q[1], int(q[2]))
					"ipo":
						world.capital.sell_own_shares(world, int(q[1]))
					"insure":
						world.capital.insurance.subscribe(world, q[1])
					"takeover":
						world.capital.take_over(world, q[1])
		elif a.begins_with("--capital"):
			capital_panel.open(int(a.split("=")[1]) if "=" in a else 0)
		elif a == "--plotstats":
			dash.open("plot", current_plot.id)
		elif a == "--sites":
			dash.open("sites")
		elif a.begins_with("--skills"):
			# --skills (overview) or --skills=<branch> (detail); gives a few points and buys some ranks for the picture
			world.reg.skills.add_bonus_points(40)
			for id: String in ["hub:Metall", "m:hochofen", "hub:Elektronik", "hub:transport", "v:lkw", "v:stapler"]:
				world.unlock_skill(id)
			for st: String in ["speed", "speed", "capacity", "efficiency"]:
				world.buy_skill("m:hochofen", st)
			world.buy_skill("hub:Metall", "speed")
			world.buy_skill("v:lkw", "speed")
			skill_panel.open()
			if a.contains("="):
				skill_panel.focus_node(a.split("=")[1])
		elif a.begins_with("--chain="):
			chain_view.open(a.split("=")[1])
		elif a.begins_with("--rename="):
			var rp := a.split("=")[1].split(":", true, 1)
			world.rename_site(rp[0], rp[1])
		elif a.begins_with("--infotab="):
			_hud.set_info_page(int(a.split("=")[1]))
		elif a.begins_with("--select="):
			var xy := a.split("=")[1].split(",")
			_select(Vector2i(int(xy[0]), int(xy[1])))
		elif a.begins_with("--cmd="):
			_run_command(a.substr(6))
		elif a.begins_with("--focus="):
			var f := a.split("=")[1].split(",")
			var fc := current_plot.origin + Vector2i(int(f[0]), int(f[1]))
			_rig.focus(Vector3((fc.x + 0.5) * CELL, floor_y(), (fc.y + 0.5) * CELL), float(f[2]) if f.size() > 2 else 30.0)
		elif a.begins_with("--floor="):
			set_floor(int(a.split("=")[1]))
		elif a.begins_with("--category="):
			_hud.select_category(a.split("=")[1])
		elif a == "--problems":
			_scan_problems()
			_hud.open_problems()
		elif a == "--settings":
			_hud.open_settings()
		elif a == "--trader":
			_hud.open_trader()
		elif a == "--bottlenecks":
			world.show_bottlenecks = true
		elif a == "--debugstats":
			world.show_debugstats = true
		elif a == "--noroof":
			PlotView.show_roof = false
		elif a == "--keys":
			_hud.toggle_help.call_deferred()
		elif a.begins_with("--card="):
			_hud.show_card_for(a.split("=")[1])
		elif a == "--console":
			_hud.toggle_console()
			_hud.log_line(_console.run("/help", current_plot, Vector2i(-1, -1)))
		elif a.begins_with("--tool="):
			set_tool("build", a.split("=")[1])
			_forced_hover = true
			_hover_world = current_plot.origin + Vector2i(8, 12)
			_hover_valid = true
			_update_ghost()


# --- Phase 1: region map ----------------------------------------------------

func _over_ui(screen: Vector2) -> bool:
	if dash.is_over_ui(screen) or capital_panel.is_over_ui(screen) or chain_view.visible or skill_panel.visible:
		return true
	return _hud.is_over_ui(screen) or (_map_hud != null and _map_hud.visible and _map_hud.is_over_ui(screen))


func _clear_views() -> void:
	for list: Array in _views.values():
		for v: Node in list:
			v.queue_free()
	_views.clear()


## Starts a new game in the Phase-1 region (replaces the test area).
## Accident message of the insurance business, shown as a toast.
func _on_incident(text: String) -> void:
	_hud.toast(text)


func start_region() -> void:
	_clear_views()
	world.start_region()
	current_plot = null
	selection = {}
	map_selection = Vector2i(-1, -1)
	_delivered_seen.clear()
	_setup_region_ui()
	_hud.rebuild_plot_list()
	enter_map()
	_hud.toast("Neues Spiel: Kaufe Land und baue darauf eine Fabrikhalle. Weitere Rohstoffe findest du mit Scouts.")


func _setup_region_ui() -> void:
	if world.capital != null and not world.capital.insurance.incident.is_connected(_on_incident):
		world.capital.insurance.incident.connect(_on_incident)
	if _region_view:
		_region_view.queue_free()
	_region_view = RegionView.new()
	add_child(_region_view)
	_region_view.setup(world)
	if not world.deposit_found.is_connected(_on_deposit_found):
		world.deposit_found.connect(_on_deposit_found)
	var keep: Dictionary = overlays.on.duplicate() if overlays else {}
	if overlays:
		overlays.queue_free()
	overlays = MapOverlays.new()
	_region_view.add_child(overlays)
	overlays.setup(world, problems)
	for k: String in keep:
		overlays.set_layer(k, true)
	if _map_hud == null:
		_map_hud = MapHud.new()
		add_child(_map_hud)
		_map_hud.setup(self)
		_map_hud.tool_chosen.connect(set_map_tool)
		_map_hud.scout_buy_requested.connect(func() -> void:
			_feedback(world.scouts.buy(), "Scout gekauft. Mit \"Scout losschicken\" ein Ziel anklicken.", "bauen"))
		_map_hud.scout_dismiss_requested.connect(func(id: int) -> void:
			_feedback(world.scouts.dismiss(id), "Scout verkauft", "verkauf"))
		_map_hud.buy_requested.connect(func(q: Vector2i) -> void: _map_apply_tool(q, false, "buy"))
		_map_hud.sell_requested.connect(func(q: Vector2i) -> void:
			var e := world.sell_parcel(q)
			_feedback(e, "Parzelle verkauft", "verkauf"))
		_map_hud.enter_requested.connect(func(id: int) -> void: enter_plot(world.plot_by_id(id)))
		_map_hud.remove_requested.connect(func(id: int) -> void:
			var pl := world.plot_by_id(id)
			var e := world.remove_factory(pl) if pl else "Keine Fabrik"
			if e.is_empty() and pl == current_plot:
				current_plot = world.plots[0] if not world.plots.is_empty() else null
			_feedback(e, "Fabrik abgerissen, Hallenpreis zurück", "abreissen"))
		_map_hud.mine_remove_requested.connect(func(q: Vector2i) -> void:
			_feedback(world.remove_mine(q), "Förderanlage abgerissen, Preis zurück", "abreissen"))
		_map_hud.hub_remove_requested.connect(func(q: Vector2i) -> void:
			_feedback(world.remove_hub(q), "Umladestelle abgerissen, Preis zurück", "abreissen"))
		_map_hud.plant_remove_requested.connect(func(q: Vector2i) -> void:
			_feedback(world.remove_plant(q), "Kraftwerk abgerissen, Preis zurück", "abreissen"))
		_map_hud.route_from_chosen.connect(func(ep: Dictionary, mode: String) -> void:
			route_from = ep
			route_mode = mode
			route_pick_plot = -1
			set_map_tool("select")
			_hud.toast("Ziel anklicken: Fabrik, Umladestelle oder Stadt"))
		_map_hud.route_to_chosen.connect(_finish_route)
		_map_hud.route_auto_chosen.connect(func(ep: Dictionary) -> void:
			route_from = ep
			route_mode = "auto"
			route_plan = {}
			_show_plan_preview()
			route_pick_plot = -1
			set_map_tool("select")
			_hud.toast("Ziel anklicken: Fabrik oder Stadt"))
		_map_hud.plan_selected.connect(_plan_select)
		_map_hud.plan_vehicles_changed.connect(_plan_vehicles)
		_map_hud.plan_confirmed.connect(_plan_confirm)
		_map_hud.plan_cancelled.connect(_plan_cancel)
		dash.add_buttons(_map_hud.overview_box, 0)
		capital_panel.add_button(_map_hud.overview_box, 0)
		_map_hud.overlay_toggled.connect(func(layer: String, on: bool) -> void: overlays.set_layer(layer, on))
		_map_hud.rename_requested.connect(func(key: String) -> void: dash.rename.open(key, world.site_name(key)))
		_map_hud.route_cancelled.connect(_cancel_route)
		_map_hud.route_trucks_changed.connect(func(id: int, d: int) -> void:
			var r := world.fleet.route_by_id(id)
			if r.is_empty():
				return
			if d > 0:
				_feedback(world.fleet.add_truck(r), "Lkw gekauft", "bauen")
			else:
				_feedback(world.fleet.remove_truck(r), "Lkw verkauft", "abreissen"))
		_map_hud.route_removed.connect(func(id: int) -> void:
			var r := world.fleet.route_by_id(id)
			if not r.is_empty():
				world.fleet.remove_route(r)
				map_truck = -1
				_feedback("", "Route gelöscht, Lkw zurückverkauft", "abreissen"))
		_map_hud.finance_closed.connect(func() -> void: _hud.set_finance_pressed(false))
	_map_hud.visible = true
	_rig.max_distance = 900.0
	var t: Dictionary = world.region.terrain_defs.get(".", {})
	_ground.material_override = VisualFactory.material(Color(String(t.get("color", "#8aa765"))).darkened(0.12))
	_ground.position.y = -1.5


func _teardown_region_ui() -> void:
	map_mode = false
	if _region_view:
		_region_view.queue_free()
		_region_view = null
	if _map_hud:
		_map_hud.visible = false
		_map_hud.show_finance(false)
	_rig.max_distance = 160.0
	_ground.position.y = -0.4
	_ground.material_override = VisualFactory.material(Color(String(_reg.visuals.get("scene", {}).get("ground", "#5b6066"))))
	_hud.set_map_mode(false)


## Shows the region map; the factory you were in stays as it is.
func enter_map(animate: bool = false) -> void:
	if not world.is_region():
		return
	map_mode = true
	set_tool("select", "")
	selection = {}
	_ghost.visible = false
	_hover_valid = false
	_hud.set_map_mode(true)
	_map_hud.set_map_visible(true)
	if _sun:
		_sun.directional_shadow_max_distance = 900.0
	var pm := world.region.parcel_cells * CELL
	var c := Vector2(world.region.size) * 0.5 * pm
	if current_plot != null:
		c = Vector2(current_plot.origin + current_plot.ground().size / 2) * CELL
	if animate:
		_rig.fly_to(Vector3(c.x, 0.0, c.y), ZoomLod.MAP_DISTANCE)
	else:
		_rig.focus(Vector3(c.x, 0.0, c.y), ZoomLod.MAP_DISTANCE)


## Goes into factory [param p] (region): its floor grid, build menu and info panel.
func enter_plot(p: FactoryPlot, animate: bool = false) -> void:
	if p == null:
		return
	map_mode = false
	set_map_tool("select")
	current_plot = p
	selection = {}
	_hud.set_map_mode(false)
	if _map_hud:
		_map_hud.set_map_visible(false)
	if _region_view:
		_region_view.hide_hover()
	if _sun:
		_sun.directional_shadow_max_distance = 180.0
	_hud.rebuild_plot_list()
	_focus_plot(p, animate)
	_hud.refresh()


func set_map_tool(tool: String) -> void:
	map_tool = tool
	_road_start = Vector2i(-1, -1)
	if _region_view:
		_region_view.hide_road_preview()
	if _region_view and map_mode:
		_show_map_hover(_last_click_parcel if _forced_map_hover else Vector2i(-99, -99))
	if _map_hud:
		_map_hud.refresh()


func _parcel_at(screen: Vector2) -> Variant:
	var gp: Variant = _rig.ground_point(screen, 0.0)
	if gp == null:
		return null
	var p: Vector3 = gp
	var q := world.region.parcel_of_cell(Vector2i(floori(p.x / CELL), floori(p.z / CELL)))
	return q if world.region.in_bounds(q) else null


## Parcels across of the site on [param p] (1 if none).
func _site_span(p: Vector2i) -> int:
	if not world.region.sites.has(p):
		return 1
	var pl := world.plot_by_id(int(world.region.sites[p]))
	return world.economy.hall_span(pl.size_id) if pl else 1


func _tool_span() -> int:
	if map_tool.begins_with("factory:"):
		return world.economy.hall_span(map_tool.substr(8))
	if map_tool.begins_with("bp:"):
		return world.economy.hall_span(String(world.blueprints.get_layout(map_tool.substr(3)).get("size_id", "")))
	return 1


## Why the current map tool cannot act on [param p], or "".
func _tool_error(p: Vector2i) -> String:
	match map_tool:
		"buy":
			return world.region.buy_error(p)
		"select":
			return ""
		"mine":
			return world.region.mine_error(p)
		"scout":
			return world.scouts.send_error(p)
	if map_tool == "hub":
		return world.region.hub_error(p)
	if map_tool.begins_with("plant:"):
		return world.region.plant_error(p)
	var size_id := map_tool.substr(8) if map_tool.begins_with("factory:") else String(world.blueprints.get_layout(map_tool.substr(3)).get("size_id", ""))
	return world.factory_error(p, size_id)


## Nearest road corner node to the mouse, or null.
func _node_at(screen: Vector2) -> Variant:
	var gp: Variant = _rig.ground_point(screen, 0.0)
	if gp == null:
		return null
	var pm := world.region.parcel_cells * CELL
	var v: Vector3 = gp
	var n := Vector2i(roundi(v.x / pm), roundi(v.z / pm))
	return n if world.region.node_in_bounds(n) else null


## Segment of a road, power line ([param kind] "power") or railway ("rail") nearest to the mouse (z = -1 if none).
func _segment_at(screen: Vector2, kind: String = "road") -> Vector3i:
	var gp: Variant = _rig.ground_point(screen, 0.0)
	if gp == null:
		return Vector3i(0, 0, -1)
	var pm := world.region.parcel_cells * CELL
	var v: Vector3 = gp
	if kind == "power":
		v -= Vector3(RegionView.LINE_OFFSET, 0, RegionView.LINE_OFFSET)
	elif kind == "rail":
		v -= Vector3(RegionView.RAIL_OFFSET, 0, RegionView.RAIL_OFFSET)
	var fx := v.x / pm
	var fy := v.z / pm
	var h := Vector3i(floori(fx), roundi(fy), RegionMap.EDGE_H)
	var vv := Vector3i(roundi(fx), floori(fy), RegionMap.EDGE_V)
	return h if absf(fy - roundf(fy)) <= absf(fx - roundf(fx)) else vv


## [param b] moved onto the row or column of [param a] (roads are straight).
static func _straight(a: Vector2i, b: Vector2i) -> Vector2i:
	return Vector2i(b.x, a.y) if absi(b.x - a.x) >= absi(b.y - a.y) else Vector2i(a.x, b.y)


func _road_ok(a: Vector2i, b: Vector2i, kind: String = "road") -> bool:
	if a == b:
		return false
	var step := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var n := a
	var cost := 0.0
	var built: Dictionary = world.region.power_lines if kind == "power" else (world.region.rails if kind == "rail" else world.region.roads)
	while n != b:
		var seg := RegionMap.segment_between(n, n + step)
		n += step
		if built.has(seg):
			continue
		var err := world.region.power_line_error(seg) if kind == "power" else (world.region.rail_error(seg) if kind == "rail" else world.region.road_error(seg))
		if not err.is_empty():
			return false
		cost += world.grid.line_cost() if kind == "power" else (world.rail_cost() if kind == "rail" else world.road_cost())
	return world.freebuild or world.infinite_money or world.money >= cost


func _map_release(screen: Vector2) -> void:
	if map_tool not in ["road", "power", "rail"] or _road_start.x < 0:
		return
	var n: Variant = _node_at(screen)
	var a := _road_start
	_road_start = Vector2i(-1, -1)
	_region_view.hide_road_preview()
	if n == null:
		return
	var b := _straight(a, n)
	if a == b:
		return
	if map_tool == "power":
		var rp: Array = world.build_power_line(a, b)
		var bp := int(rp[0])
		if bp > 0:
			_feedback(String(rp[1]), "Stromleitung gebaut: %d %s · %s" % [bp, "Abschnitt" if bp == 1 else "Abschnitte", WorldSim.format_money(bp * world.grid.line_cost())], "band_legen")
		else:
			_feedback(String(rp[1]) if not String(rp[1]).is_empty() else "Hier ist schon eine Stromleitung", "", "")
		return
	if map_tool == "rail":
		var rr: Array = world.build_rail(a, b)
		var br := int(rr[0])
		if br > 0:
			_feedback(String(rr[1]), "Gleis gebaut: %d %s · %s" % [br, "Abschnitt" if br == 1 else "Abschnitte", WorldSim.format_money(br * world.rail_cost())], "band_legen")
		else:
			_feedback(String(rr[1]) if not String(rr[1]).is_empty() else "Hier ist schon ein Gleis", "", "")
		return
	var r: Array = world.build_road(a, b)
	var built := int(r[0])
	if built > 0:
		_feedback(String(r[1]), "Strasse gebaut: %d %s · %s" % [built, "Abschnitt" if built == 1 else "Abschnitte", WorldSim.format_money(built * world.road_cost())], "band_legen")
	else:
		_feedback(String(r[1]) if not String(r[1]).is_empty() else "Hier ist schon eine Strasse", "", "")


func _show_map_hover(p: Vector2i) -> void:
	if map_tool in ["road", "road_remove", "power", "power_remove", "rail", "rail_remove"]:
		_region_view.hide_hover()
		return
	if not world.region.in_bounds(p):
		_region_view.hide_hover()
		return
	if map_tool == "select":
		var site := world.region.sites.has(p)
		var top := world.region.site_parcel(int(world.region.sites[p])) if site else p
		_region_view.show_hover(top, _site_span(p), true)
	else:
		_region_view.show_hover(p, _tool_span(), _tool_error(p).is_empty())


func _map_hover(screen: Vector2) -> void:
	if _forced_map_hover:
		return
	if _over_ui(screen):
		_region_view.hide_hover()
		_map_hud.hide_hover()
		return
	var q: Variant = _parcel_at(screen)
	if q == null:
		_region_view.hide_hover()
		_map_hud.hide_hover()
		return
	_show_map_hover(q)
	_map_hud.show_hover(q, screen)


func _map_click(screen: Vector2) -> void:
	if map_tool in ["road", "power", "rail"]:
		var n: Variant = _node_at(screen)
		if n != null:
			_road_start = n
			_region_view.show_road_preview(n, n, false, map_tool)
		return
	if map_tool == "rail_remove":
		var rs := _segment_at(screen, "rail")
		if rs.z >= 0:
			_feedback(world.remove_rail(rs), "Gleisabschnitt abgerissen", "abreissen")
		return
	if map_tool == "power_remove":
		var ps := _segment_at(screen, "power")
		if ps.z >= 0:
			_feedback(world.remove_power_line(ps), "Stromleitung abgerissen", "abreissen")
		return
	if map_tool == "road_remove":
		var seg := _segment_at(screen)
		if seg.z >= 0:
			_feedback(world.remove_road(seg), "Strassenabschnitt abgerissen", "abreissen")
		return
	var q: Variant = _parcel_at(screen)
	if q == null:
		return
	var p: Vector2i = q
	var now := Time.get_ticks_msec()
	var double := p == _last_click_parcel and now - _last_click_ms < 450
	_last_click_ms = now
	_last_click_parcel = p
	if map_tool == "select":
		var gp: Variant = _rig.ground_point(screen, 0.0)
		var tid := _region_view.truck_near(gp) if gp != null else -1
		map_truck = tid
		_region_view.selected_truck = tid
		if tid >= 0:
			_map_hud.refresh()
			return
		if not route_from.is_empty():
			if world.region.sites.has(p):
				route_pick_plot = int(world.region.sites[p])
			elif p in world.region.city_parcels:
				_finish_route({"kind": "city", "id": world.region.city_at(p)})
				return
			elif world.region.hubs.has(p):
				_finish_route({"kind": "hub", "parcel": p})
				return
	if map_tool == "select" or (map_tool == "mine" and world.region.mines.has(p)) or (map_tool == "hub" and world.region.hubs.has(p)) or (map_tool.begins_with("plant:") and world.region.plants.has(p)):
		map_selection = world.region.site_parcel(int(world.region.sites[p])) if world.region.sites.has(p) else p
		_region_view.show_selection(map_selection, _site_span(p))
		_map_hud.refresh()
		if double and world.region.sites.has(p) and route_from.is_empty():
			enter_plot(world.plot_by_id(int(world.region.sites[p])))
		return
	_map_apply_tool(p, false)


## Applies the map tool (or [param tool]) to parcel [param p].
func _map_apply_tool(p: Vector2i, quiet: bool, tool: String = "") -> void:
	var t := tool if not tool.is_empty() else map_tool
	var err := ""
	if t == "buy":
		var price := world.region.price(p)
		err = world.buy_parcel(p)
		if err.is_empty():
			map_selection = p
			_region_view.show_selection(p)
			_feedback("", "Parzelle gekauft: %s" % WorldSim.format_money(price), "bauen")
			return
	elif t == "scout":
		err = world.scouts.send(p)
		if err.is_empty():
			_feedback("", "Scout fliegt nach Parzelle %d·%d" % [p.x + 1, p.y + 1], "bauen")
			return
	elif t == "mine":
		err = world.build_mine(p)
		if err.is_empty():
			map_selection = p
			_region_view.show_selection(p)
			_feedback("", "Förderanlage gebaut: %s" % _reg.display_name(world.region.mines[p].product), "bauen")
			return
	elif t == "hub":
		err = world.build_hub(p)
		if err.is_empty():
			map_selection = p
			_region_view.show_selection(p)
			_feedback("", "%s gebaut. Mit Strasse und Gleis anschliessen." % world.region.hubs[p].name, "bauen")
			return
	elif t.begins_with("plant:"):
		err = world.build_plant(p, t.substr(6))
		if err.is_empty():
			map_selection = p
			_region_view.show_selection(p)
			_feedback("", "%s gebaut. Mit einer Stromleitung anschliessen." % String(world.region.plants[p]["name"]), "bauen")
			return
	elif t.begins_with("factory:") or t.begins_with("bp:"):
		var errs: Array[String] = []
		var plot: FactoryPlot
		if t.begins_with("factory:"):
			plot = world.build_factory(p, t.substr(8), errs)
		else:
			plot = world.place_blueprint_at(p, world.blueprints.get_layout(t.substr(3)), errs)
		if plot != null:
			_on_plots_changed()
			map_selection = p
			_region_view.show_selection(p, _site_span(p))
			set_map_tool("select")
			_feedback("", "%s gebaut. Doppelklick geht hinein." % plot.name, "bauen")
			return
		err = errs[0] if not errs.is_empty() else "Geht hier nicht"
	if not quiet:
		_feedback(err, "", "")


func _on_deposit_found(p: Vector2i) -> void:
	var dep: Dictionary = world.region.deposits[p]
	_hud.toast("Scout fand %s auf Parzelle %d·%d" % [_reg.display_name(String(dep["product"])), p.x + 1, p.y + 1])
	sound.play("bauen")


func _feedback(err: String, ok_text: String, ok_sound: String) -> void:
	if err.is_empty():
		if not ok_text.is_empty():
			_hud.toast(ok_text)
		if not ok_sound.is_empty():
			sound.play(ok_sound)
	else:
		_hud.toast(err)
		sound.play("fehler")
	if _map_hud:
		_map_hud.refresh()
	_hud.refresh()


func _finish_route(to: Dictionary) -> void:
	if route_mode == "auto":
		_make_plan(route_from, to)
		return
	var res: Array = world.fleet.add_route(route_from, to, route_mode)
	if String(res[1]).is_empty():
		_feedback("", "%s angelegt: %s → %s" % [("Zugroute" if route_mode == "zug" else "Lkw-Route"), world.fleet.endpoint_name(route_from), world.fleet.endpoint_name(to)], "bauen")
		route_from = {}
		route_mode = "lkw"
		route_pick_plot = -1
	else:
		_feedback(String(res[1]), "", "")


## Plans the way between two endpoints and shows the proposal (nothing is built yet).
func _make_plan(from: Dictionary, to: Dictionary) -> void:
	if planner == null or planner.world != world:
		planner = RoutePlanner.new(world)
	var plans := planner.plan_all(from, to)
	route_from = {}
	route_mode = "lkw"
	route_pick_plot = -1
	var possible := plans.filter(func(p: Dictionary) -> bool: return String(p["error"]).is_empty())
	if possible.is_empty():
		_feedback(String(plans[0]["error"]), "", "")
		return
	route_plan = {"from": from, "to": to, "plans": plans, "sel": 0}
	_show_plan_preview()
	if _map_hud:
		_map_hud.refresh()


func _show_plan_preview() -> void:
	if route_plan.is_empty():
		_region_view.show_plan_preview([], false)
		return
	var p: Dictionary = (route_plan["plans"] as Array)[int(route_plan["sel"])]
	_region_view.show_plan_preview(p["segments"], p["mode"] == TruckFleet.MODE_TRAIN, p.get("rail_segments", []))


func _plan_select(i: int) -> void:
	if route_plan.is_empty():
		return
	route_plan["sel"] = clampi(i, 0, (route_plan["plans"] as Array).size() - 1)
	_show_plan_preview()
	_map_hud.refresh()


func _plan_vehicles(delta: int) -> void:
	if route_plan.is_empty():
		return
	var p: Dictionary = (route_plan["plans"] as Array)[int(route_plan["sel"])]
	planner.set_vehicles(p, int(p["vehicles"]) + delta)
	_map_hud.refresh()


func _plan_confirm() -> void:
	if route_plan.is_empty():
		return
	var p: Dictionary = (route_plan["plans"] as Array)[int(route_plan["sel"])]
	var res := planner.apply(p, route_plan["from"], route_plan["to"])
	if String(res[1]).is_empty():
		_feedback("", "%s gebaut: %s → %s" % [("Umsteige-Route" if p["mode"] == RoutePlanner.MODE_MULTI else ("Zugroute" if p["mode"] == "zug" else "Lkw-Route")), world.fleet.endpoint_name(route_plan["from"]), world.fleet.endpoint_name(route_plan["to"])], "bauen")
		route_plan = {}
		_show_plan_preview()
	else:
		_feedback(String(res[1]), "", "")


func _plan_cancel() -> void:
	route_plan = {}
	_show_plan_preview()
	if _map_hud:
		_map_hud.refresh()


func _cancel_route() -> void:
	route_plan = {}
	_show_plan_preview()
	route_from = {}
	route_mode = "lkw"
	route_pick_plot = -1
	if _map_hud:
		_map_hud.refresh()
