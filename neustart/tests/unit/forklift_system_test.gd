## Tests für Staplerwege, Stapler und Palettenregale.
extends RefCounted


## Kleine Welt: Spawner (Paletten) links, Weg in der Mitte, Abnehmer/Regal rechts.
func _world(with_sink: bool) -> Dictionary:
	var bg := BuildingGrid.new()
	var sim := Simulation.new()
	sim.buildings = bg
	sim.belts = BeltSystem.new()
	sim.pallet_ids = {"palette_eisenerz": true}
	var fs := ForkliftSystem.new()
	fs.speed = 2.0
	fs.handle_s = 0.5
	sim.forklifts = fs
	var src: int = bg.add("spawner", Rect2i(0, 0, 2, 2), 1, Vector2i(1, 0))
	sim.objects[src] = SimDock.new(true, "palette_eisenerz", 30.0, 5)
	var rack: int = bg.add("regal", Rect2i(4, 3, 3, 1), 1, Vector2i(1, 0))
	sim.objects[rack] = SimRack.new(8)
	var sink: int = -1
	if with_sink:
		sink = bg.add("abgabe", Rect2i(8, 0, 2, 2), 1, Vector2i(-1, 0))
		sim.objects[sink] = SimDock.new(false, "", 0.0, 10)
	for x in range(2, 8):
		fs.set_track(Vector2i(x, 1))
	fs.set_track(Vector2i(4, 2))
	return {"sim": sim, "fs": fs, "src": src, "rack": rack, "sink": sink}


func test_forklift_prefers_consumer_over_rack() -> String:
	var w: Dictionary = _world(true)
	var sim: Simulation = w["sim"]
	var fs: ForkliftSystem = w["fs"]
	fs.add_forklift(Vector2i(5, 1))
	for i in 600:  # 60 s
		sim.step(0.1)
	var sold: int = (sim.objects[w["sink"]] as SimDock).delivered
	var stored: int = (sim.objects[w["rack"]] as SimRack).slots.size()
	sim.free()
	if sold < 5:
		return "Abgabe hat nur %d Paletten bekommen" % sold
	return "" if stored == 0 else "Ins Regal darf nichts, solange ein Abnehmer da ist (%d)" % stored


func test_forklift_stores_in_rack_without_consumer() -> String:
	var w: Dictionary = _world(false)
	var sim: Simulation = w["sim"]
	var fs: ForkliftSystem = w["fs"]
	fs.add_forklift(Vector2i(3, 1))
	for i in 600:
		sim.step(0.1)
	var stored: int = (sim.objects[w["rack"]] as SimRack).slots.size()
	sim.free()
	return "" if stored >= 5 else "Nur %d Paletten im Regal" % stored


func test_two_forklifts_do_not_collide_or_deadlock() -> String:
	var w: Dictionary = _world(true)
	var sim: Simulation = w["sim"]
	var fs: ForkliftSystem = w["fs"]
	fs.add_forklift(Vector2i(2, 1))
	fs.add_forklift(Vector2i(7, 1))
	for i in 900:
		sim.step(0.1)
		for a in fs.forklifts.size():
			for b in range(a + 1, fs.forklifts.size()):
				var fa: Dictionary = fs.forklifts[a]
				var fb: Dictionary = fs.forklifts[b]
				if fa["cell"] == fb["cell"] or fa["next"] == fb["next"] or fa["cell"] == fb["next"] or fa["next"] == fb["cell"]:
					sim.free()
					return "Zwei Stapler auf derselben Zelle (Schritt %d)" % i
	var sold: int = (sim.objects[w["sink"]] as SimDock).delivered
	sim.free()
	return "" if sold >= 8 else "Stapler blockieren sich, nur %d geliefert" % sold


func test_path_and_state_roundtrip() -> String:
	var fs := ForkliftSystem.new()
	for x in 5:
		fs.set_track(Vector2i(x, 0))
	if fs.find_path(Vector2i(0, 0), Vector2i(4, 0)).size() != 4:
		return "Weg falsch"
	fs.add_forklift(Vector2i(1, 0), "palette_kohle")
	if fs.add_forklift(Vector2i(1, 0)):
		return "Zwei Stapler auf einer Zelle"
	var fs2 := ForkliftSystem.new()
	fs2.set_state(JSON.parse_string(JSON.stringify(fs.get_state())))
	if fs2.tracks.size() != 5 or fs2.forklifts.size() != 1 or fs2.forklifts[0]["cargo"] != "palette_kohle":
		return "Spielstand falsch"
	return "" if fs2.remove_track(Vector2i(1, 0)) == 1 else "Stapler auf entferntem Weg bleibt"
