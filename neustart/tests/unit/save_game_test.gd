## Tests für SaveGame: Spielstand hin und zurück.
extends RefCounted


func _sample() -> Dictionary:
	var plots := PlotGrid.new(Rect2i(-50, -50, 100, 100))
	plots.place(Rect2i(0, 0, 10, 6))
	var bg := BuildingGrid.new()
	bg.add("hochofen", Rect2i(3, 1, 3, 3), 1, Vector2i(1, 0))
	var belts := BeltSystem.new()
	belts.set_belt(Vector2i(2, 2), Vector2i(1, 0))
	belts.set_splitter(Vector2i(7, 2), Vector2i(1, 0))
	belts.insert(Vector2i(2, 2), "kohle")  # Ware unterwegs wird nicht gespeichert
	return SaveGame.to_dict(plots, bg, belts)


func test_round_trip_keeps_layout() -> String:
	var s: Dictionary = SaveGame.parse(JSON.stringify(_sample()))
	if s.is_empty():
		return "Spielstand liess sich nicht lesen"
	if s["plots"] != [Rect2i(0, 0, 10, 6)]:
		return "Grundstück falsch: %s" % [s["plots"]]
	var b: Dictionary = s["buildings"][0]
	if b["type"] != "hochofen" or b["rect"] != Rect2i(3, 1, 3, 3) or b["dir"] != Vector2i(1, 0):
		return "Gebäude falsch: %s" % b
	var splits: int = 0
	for e: Dictionary in s["belts"]:
		if e["split"]:
			splits += 1
			if e["cell"] != Vector2i(7, 2):
				return "Verteiler an falscher Stelle"
	return "" if s["belts"].size() == 2 and splits == 1 else "Bänder falsch: %s" % [s["belts"]]


func test_rejects_garbage() -> String:
	if not SaveGame.parse("").is_empty() or not SaveGame.parse("kein json").is_empty():
		return "Unsinn sollte abgelehnt werden"
	return "" if SaveGame.parse('{"version": 99}').is_empty() else "falsche Version sollte abgelehnt werden"


func test_skips_broken_entries() -> String:
	var s: Dictionary = SaveGame.parse('{"version":1,"plots":[[0,0,5,5],[1,2]],"buildings":[{"type":"x"}],"belts":[{"cell":[1,1],"dir":[1,0]}]}')
	if s["plots"].size() != 1 or not s["buildings"].is_empty():
		return "kaputte Einträge nicht übersprungen"
	return "" if s["belts"].size() == 1 and s["belts"][0]["split"] == false else "Band ohne split falsch"


func test_round_trip_keeps_items_and_contents() -> String:
	var plots := PlotGrid.new(Rect2i(-50, -50, 100, 100))
	plots.place(Rect2i(0, 0, 10, 6))
	var bg := BuildingGrid.new()
	var oven: int = bg.add("hochofen", Rect2i(3, 1, 3, 3), 1, Vector2i(1, 0))
	var dock: int = bg.add("dock_in", Rect2i(0, 0, 2, 2), 1, Vector2i(1, 0))
	var m := SimMachine.new({"eisenerz": 2, "kohle": 1}, {"eisen": 1}, 4.0, 10)
	m.accept("eisenerz"); m.accept("eisenerz"); m.accept("kohle"); m.accept("kohle")
	m.tick(1.5)  # läuft: 1 Kohle übrig, Fortschritt 1.5 s
	var d := SimDock.new(true, "eisenerz", 30.0, 10)
	d.tick(9.0)  # 4 Stück im Puffer, halbes in Arbeit
	var belts := BeltSystem.new()
	belts.set_belt(Vector2i(2, 2), Vector2i(1, 0))
	belts.insert(Vector2i(2, 2), "kohle")
	belts.tick(0.2, Callable())
	var text: String = JSON.stringify(SaveGame.to_dict(plots, bg, belts, {oven: m, dock: d}))
	var s: Dictionary = SaveGame.parse(text)
	var m2 := SimMachine.new({"eisenerz": 2, "kohle": 1}, {"eisen": 1}, 4.0, 10)
	var d2 := SimDock.new(true, "eisenerz", 30.0, 10)
	for b: Dictionary in s["buildings"]:
		if b["type"] == "hochofen":
			m2.set_state(b["state"])
		else:
			d2.set_state(b["state"])
	if m2.in_buffer["kohle"] != 1 or m2.state() != SimMachine.STATE_WORKING or not is_equal_approx(m2.progress_ratio(), 1.5 / 4.0):
		return "Maschine nicht gleich: %s" % [m2.get_state()]
	if d2.buffer != d.buffer:
		return "Dock-Puffer %d statt %d" % [d2.buffer, d.buffer]
	var items: Array = s["belts"][0]["items"]
	if items.size() != 1 or items[0]["p"] != "kohle" or not is_equal_approx(float(items[0]["t"]), 0.3):
		return "Ware auf Band falsch: %s" % [items]
	return ""


func test_reads_old_version_1() -> String:
	var s: Dictionary = SaveGame.parse('{"version":1,"plots":[[0,0,5,5]],"buildings":[],"belts":[{"cell":[1,1],"dir":[1,0],"split":false}]}')
	return "" if not s.is_empty() and s["belts"][0]["items"].is_empty() else "alter Spielstand nicht lesbar"


func test_tier_is_saved_and_old_saves_default_to_one() -> String:
	var plots := PlotGrid.new(Rect2i(-50, -50, 100, 100))
	plots.place(Rect2i(0, 0, 10, 6))
	var bg := BuildingGrid.new()
	var id: int = bg.add("hochofen", Rect2i(3, 1, 3, 3), 1, Vector2i(1, 0))
	bg.set_tier(id, 3)
	bg.add("stahlwerk", Rect2i(6, 1, 3, 3), 1, Vector2i(1, 0))
	var s: Dictionary = SaveGame.parse(JSON.stringify(SaveGame.to_dict(plots, bg, BeltSystem.new())))
	var tiers: Array = [s["buildings"][0]["tier"], s["buildings"][1]["tier"]]
	return "" if tiers == [3, 1] else "Stufen falsch: %s" % [tiers]


func test_forklift_state_survives_parse() -> String:
	var fs := ForkliftSystem.new()
	fs.set_track(Vector2i(3, 4))
	fs.set_track(Vector2i(4, 4))
	fs.add_forklift(Vector2i(4, 4), "palette_eisen")
	var d: Dictionary = SaveGame.to_dict(PlotGrid.new(Rect2i(0, 0, 10, 10)), BuildingGrid.new(), BeltSystem.new())
	d["forklifts"] = fs.get_state()
	var s: Dictionary = SaveGame.parse(JSON.stringify(d))
	var fs2 := ForkliftSystem.new()
	fs2.set_state(s.get("forklifts", {}))
	return "" if fs2.tracks.size() == 2 and fs2.forklifts.size() == 1 else "Stapler gehen beim Speichern verloren"


func test_bridge_survives_round_trip() -> String:
	var plots := PlotGrid.new(Rect2i(-50, -50, 100, 100))
	plots.place(Rect2i(0, 0, 10, 6))
	var belts := BeltSystem.new()
	belts.set_belt(Vector2i(2, 2), Vector2i(0, 1))
	belts.set_bridge(Vector2i(2, 2), Vector2i(1, 0))
	belts.bridges[Vector2i(2, 2)]["items"].append({"p": "erz", "t": 0.4})
	var s: Dictionary = SaveGame.parse(JSON.stringify(SaveGame.to_dict(plots, BuildingGrid.new(), belts)))
	var bridges: int = 0
	for e: Dictionary in s["belts"]:
		if e["bridge"]:
			bridges += 1
			if e["dir"] != Vector2i(1, 0) or (e["items"] as Array).size() != 1:
				return "Brücke falsch gelesen: %s" % [e]
	return "" if bridges == 1 and s["belts"].size() == 2 else "Brücke fehlt: %s" % [s["belts"]]
