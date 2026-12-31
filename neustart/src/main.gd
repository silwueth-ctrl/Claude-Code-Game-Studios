## Einstieg der Grey-Box: baut Licht, Boden-Raster, Kamera, Bauen und Anzeigen auf.
## Schritt 17: Alle Gebäude, Paletten und Waren als 3D-Modelle (Tripo), animiert nach Sim-Zustand.
extends Node3D

## Kantenlänge einer Rasterzelle in Metern (Konzept: 2 x 2 m).
const CELL_SIZE_M: float = 2.0
## Anzahl Zellen pro Seite des sichtbaren Testareals.
const AREA_CELLS: int = 100


func _ready() -> void:
	_add_environment()
	_add_sun()

	var grid := GridFloor.new()
	grid.cell_size = CELL_SIZE_M
	grid.cells_per_side = AREA_CELLS
	add_child(grid)

	var rig := CameraRig.new()
	var half: float = CELL_SIZE_M * AREA_CELLS * 0.5
	rig.bounds_min = Vector2(-half, -half)
	rig.bounds_max = Vector2(half, half)
	add_child(rig)

	var catalog := PlotCatalog.new()
	catalog.load_file()
	var data := DataRegistry.new()
	data.load_default()
	var mode := ModeState.new()
	add_child(mode)
	var economy := Economy.new()
	economy.setup(FileAccess.get_file_as_string("res://data/economy.json"), data)
	var tools := ToolState.new()
	tools.setup(data)
	# Preise der festen Werkzeuge anzeigen (Gebäudepreise stehen im Baumenü)
	tools.names[ToolState.BELT] += " (%s)" % economy.format(economy.belt_cost)
	tools.names[ToolState.SPLITTER] += " (%s)" % economy.format(economy.splitter_cost)
	var fl_prices: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/forklifts.json"))
	if fl_prices is Dictionary:
		tools.names[ToolState.TRACK] += " (%s)" % economy.format(float(fl_prices.get("track_cost", 4)))
		tools.names[ToolState.FORKLIFT] += " (%s)" % economy.format(float(fl_prices.get("forklift_cost", 800)))
	add_child(tools)
	var belts := BeltSystem.new()
	belts.load_text(FileAccess.get_file_as_string("res://data/belts.json"))
	var building_grid := BuildingGrid.new()
	var stats: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/stats.json"))
	var stats_d: Dictionary = stats if stats is Dictionary else {}
	var sim := Simulation.new()
	sim.window_s = float(stats_d.get("window_seconds", 30.0))
	sim.mode = mode
	sim.buildings = building_grid
	sim.belts = belts
	sim.economy = economy
	for id: String in data.buildings:
		sim.upkeep_per_min[id] = data.buildings[id]["upkeep_per_min"]
	for pid: String in data.products:
		if data.is_pallet(pid):
			sim.pallet_ids[pid] = true
	var fl_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/forklifts.json"))
	var fl_d: Dictionary = fl_cfg if fl_cfg is Dictionary else {}
	var forklifts := ForkliftSystem.new()
	forklifts.speed = float(fl_d.get("speed", 1.5))
	forklifts.handle_s = float(fl_d.get("handle_seconds", 1.5))
	forklifts.replan_after_s = float(fl_d.get("replan_seconds", 1.0))
	forklifts.window_s = sim.window_s
	sim.forklifts = forklifts
	sim.forklift_upkeep_per_min = float(fl_d.get("upkeep_per_min", 8.0))
	for pid: String in data.products:
		if data.is_liquid(pid):
			sim.liquid_ids[pid] = true
	var pipe_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/pipes.json"))
	var pipe_d: Dictionary = pipe_cfg if pipe_cfg is Dictionary else {}
	var pipes := PipeSystem.new()
	pipes.cap_per_cell = float(pipe_d.get("cap_per_cell", 4.0))
	pipes.max_per_min = float(pipe_d.get("max_per_min", 180.0))
	sim.pipes = pipes
	sim.pipe_upkeep_per_min = float(pipe_d.get("upkeep_per_min", 0.1))
	tools.names[ToolState.PIPE] += " (%s)" % economy.format(float(pipe_d.get("pipe_cost", 12.0)))
	add_child(sim)

	var builder := PlotBuilder.new()
	builder.cell_size = CELL_SIZE_M
	builder.grid = PlotGrid.new(Rect2i(-AREA_CELLS / 2, -AREA_CELLS / 2, AREA_CELLS, AREA_CELLS))
	builder.camera_rig = rig
	builder.mode = mode
	builder.catalog = catalog
	builder.tools = tools
	builder.economy = economy
	add_child(builder)

	# Nach dem PlotBuilder eingefügt, damit es Klicks zuerst bekommt (Gebäude vor Grundstück abreissen).
	var docks := BuildingBuilder.new()
	docks.cell_size = CELL_SIZE_M
	docks.data = data
	docks.plots = builder.grid
	docks.buildings = building_grid
	docks.belts = belts
	docks.sim = sim
	docks.camera_rig = rig
	docks.mode = mode
	docks.tools = tools
	docks.good_ratio = float(stats_d.get("good_ratio", 0.9))
	docks.ok_ratio = float(stats_d.get("ok_ratio", 0.5))
	docks.economy = economy
	docks.forklifts = forklifts
	docks.pipes = pipes
	add_child(docks)

	var tracks := TrackBuilder.new()
	tracks.cell_size = CELL_SIZE_M
	tracks.plots = builder.grid
	tracks.buildings = building_grid
	tracks.belts = belts
	tracks.forklifts = forklifts
	tracks.pipes = pipes
	tracks.camera_rig = rig
	tracks.mode = mode
	tracks.tools = tools
	tracks.economy = economy
	tracks.data = data
	tracks.track_cost = float(fl_d.get("track_cost", 4.0))
	tracks.forklift_cost = float(fl_d.get("forklift_cost", 800.0))
	tracks.forklift_model = str(fl_d.get("model", tracks.forklift_model))
	tracks.forklift_front = str(fl_d.get("model_front", tracks.forklift_front))
	tracks.forklift_scale = float(fl_d.get("model_scale", 1.0))
	add_child(tracks)

	var pipe_builder := PipeBuilder.new()
	pipe_builder.cell_size = CELL_SIZE_M
	pipe_builder.plots = builder.grid
	pipe_builder.buildings = building_grid
	pipe_builder.belts = belts
	pipe_builder.forklifts = forklifts
	pipe_builder.pipes = pipes
	pipe_builder.camera_rig = rig
	pipe_builder.mode = mode
	pipe_builder.tools = tools
	pipe_builder.economy = economy
	pipe_builder.data = data
	pipe_builder.pipe_cost = float(pipe_d.get("pipe_cost", 12.0))
	add_child(pipe_builder)

	var belt_builder := BeltBuilder.new()
	belt_builder.cell_size = CELL_SIZE_M
	belt_builder.data = data
	belt_builder.plots = builder.grid
	belt_builder.buildings = building_grid
	belt_builder.belts = belts
	belt_builder.camera_rig = rig
	belt_builder.mode = mode
	belt_builder.tools = tools
	belt_builder.economy = economy
	belt_builder.forklifts = forklifts
	belt_builder.pipes = pipes
	var belt_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/belts.json"))
	if belt_cfg is Dictionary:
		belt_builder.splitter_model = str((belt_cfg as Dictionary).get("splitter_model", ""))
		belt_builder.empty_pallet_model = str((belt_cfg as Dictionary).get("empty_pallet_model", ""))
		belt_builder.bridge_height = float((belt_cfg as Dictionary).get("bridge_height", belt_builder.bridge_height))
		docks.empty_pallet_model = belt_builder.empty_pallet_model
	docks.changed.connect(belt_builder.refresh_rect)
	var tier_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/tiers.json"))
	if tier_cfg is Dictionary and (tier_cfg as Dictionary).get("tiers") is Array:
		docks.tiers = (tier_cfg as Dictionary)["tiers"]
	add_child(belt_builder)

	builder.on_plot_removed = func(plot_id: int) -> void:
		docks.remove_on_plot(plot_id)
		belt_builder.remove_in_rect(builder.grid.get_rect(plot_id))
		tracks.remove_in_rect(builder.grid.get_rect(plot_id))
		pipe_builder.remove_in_rect(builder.grid.get_rect(plot_id))

	var blueprints := BlueprintTool.new()
	blueprints.cell_size = CELL_SIZE_M
	blueprints.plot_builder = builder
	blueprints.docks = docks
	blueprints.belt_builder = belt_builder
	blueprints.track_builder = tracks
	blueprints.pipe_builder = pipe_builder
	blueprints.camera_rig = rig
	blueprints.mode = mode
	blueprints.tools = tools
	blueprints.economy = economy
	blueprints.data = data
	add_child(blueprints)

	var saver := SaveManager.new()
	saver.load_config(FileAccess.get_file_as_string("res://data/save.json"))
	saver.plot_builder = builder
	saver.building_builder = docks
	saver.belt_builder = belt_builder
	saver.track_builder = tracks
	saver.pipe_builder = pipe_builder
	saver.economy = economy
	add_child(saver)

	var money := MoneyHud.new()
	money.economy = economy
	money.sim = sim
	add_child(money)

	var banner := ModeBanner.new()
	banner.mode = mode
	banner.tools = tools
	add_child(banner)
	add_child(ControlsHelp.new())
	var menu := BuildMenu.new()
	menu.data = data
	menu.tools = tools
	menu.mode = mode
	menu.economy = economy
	for id: String in data.buildings:
		var cat: String = str(data.buildings[id].get("category", "Sonstiges"))
		if not menu.category_colors.has(cat) and data.buildings[id].has("color"):
			menu.category_colors[cat] = Color.from_string(str(data.buildings[id]["color"]), Color.GRAY)
	add_child(menu)
	var sfx := SoundFx.new()
	sfx.economy = economy
	sfx.sim = sim
	sfx.mode = mode
	sfx.docks = docks
	sfx.load_text(FileAccess.get_file_as_string("res://data/sounds.json"))
	add_child(sfx)
	var hover := HoverTooltip.new()
	hover.cell_size = CELL_SIZE_M
	hover.camera_rig = rig
	hover.docks = docks
	hover.sim = sim
	hover.data = data
	hover.category_colors = menu.category_colors
	add_child(hover)
	var time_hud := TimeHud.new()
	time_hud.sim = sim
	time_hud.mode = mode
	add_child(time_hud)
	var cmds := DebugCommands.new()
	cmds.economy = economy
	cmds.sim = sim
	cmds.data = data
	var mouse_cell := func() -> Variant:
		return rig.ground_cell_at(get_viewport().get_mouse_position(), CELL_SIZE_M)
	cmds.spawnbox = func(pid: String, rate: float) -> String:
		var c: Variant = mouse_cell.call()
		return docks.place_spawnbox(c, pid, rate) if c != null else "Die Maus zeigt nicht auf den Boden."
	cmds.clear_factory = func() -> String:
		var c: Variant = mouse_cell.call()
		var plot_id: int = builder.grid.plot_at(c) if c != null else -1
		if plot_id < 0:
			return "Die Maus muss auf einem Grundstück stehen."
		docks.remove_on_plot(plot_id)
		belt_builder.remove_in_rect(builder.grid.get_rect(plot_id))
		tracks.remove_in_rect(builder.grid.get_rect(plot_id))
		pipe_builder.remove_in_rect(builder.grid.get_rect(plot_id))
		return "Grundstück geleert."
	cmds.set_debug_stats = func(on: bool) -> void: docks.debug_stats = on
	cmds.set_bottlenecks = func(on: bool) -> void: docks.show_bottlenecks = on
	var info := InfoPanel.new()
	info.sim = sim
	info.data = data
	info.buildings = building_grid
	info.plots = builder.grid
	info.docks = docks
	info.rig = rig
	info.mode = mode
	info.economy = economy
	info.forklifts = forklifts
	info.pipes = pipes
	info.cell_size = CELL_SIZE_M
	info.good_ratio = docks.good_ratio
	info.ok_ratio = docks.ok_ratio
	add_child(info)
	var console := DebugConsole.new()
	console.commands = cmds
	add_child(console)


func _add_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.11, 0.12, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.82)
	env.ambient_light_energy = 0.6
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)


func _add_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	add_child(sun)
