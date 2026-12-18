extends TestBase
## Phase 1, steps 3 and 4: truck routes assigned by hand and the city that
## buys at fixed prices.

const ORE := Vector2i(4, 1)     # eisenerz deposit
const FISH := Vector2i(18, 3)   # fisch deposit
const FAB := Vector2i(6, 2)


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	return w


func _run(w: WorldSim, seconds: float) -> void:
	for i in int(seconds / 0.05):
		w.advance(0.05)


## Ore mine at ORE, factory at FAB with an entry dock for iron ore, road between.
func _ore_setup(w: WorldSim) -> Array:
	w.buy_parcel(ORE)
	w.buy_parcel(FAB)
	w.build_mine(ORE)
	var err: Array[String] = []
	var plot := w.build_factory(FAB, "mittel", err)
	check(w.build(plot, "dock_eingang", Vector2i(0, 5), 0).is_empty(), "Eingangs-Dock bauen")
	var dock: SimDock = plot.ground().dock_at(Vector2i(0, 5))
	plot.ground().set_dock_product(dock.id, "eisenerz")
	return [plot, dock]


func test_route_needs_road_connection() -> void:
	var w := _world()
	var s := _ore_setup(w)
	var plot: FactoryPlot = s[0]
	var dock: SimDock = s[1]
	var from := {"kind": "mine", "parcel": ORE}
	var to := {"kind": "dock", "plot": plot.id, "dock": dock.id}
	check(w.fleet.route_error(from, to).contains("keine Strasse"), "ohne Strasse keine Route")
	w.build_road(Vector2i(4, 2), Vector2i(7, 2))
	check(w.fleet.route_error(from, to).is_empty(), "mit Strasse geht es: %s" % w.fleet.route_error(from, to))
	check(not w.fleet.route_error(to, from).is_empty(), "Eingangs-Dock ist kein Start")


func test_truck_brings_ore_from_mine_into_entry_dock() -> void:
	var w := _world()
	var s := _ore_setup(w)
	var plot: FactoryPlot = s[0]
	var dock: SimDock = s[1]
	w.build_road(Vector2i(4, 2), Vector2i(7, 2))
	var before := w.money
	var res: Array = w.fleet.add_route({"kind": "mine", "parcel": ORE}, {"kind": "dock", "plot": plot.id, "dock": dock.id})
	check(String(res[1]).is_empty(), "Route anlegen: %s" % res[1])
	check_near(before - w.money, 12000.0, 0.1, "ein Lkw gekauft")
	var r: Dictionary = res[0]
	check(not (r["path"] as Array).is_empty(), "Weg über die Strasse")
	check_near(float(r["length_m"]), 2 * 48.0, 0.1, "1 Abschnitt + Zufahrt = 96 m")
	check(dock.linked, "Eingangs-Dock bekommt nur noch Lkw-Ware")
	_run(w, 45.0)
	check(dock.inbox.size() > 0, "Erz ist am Dock angekommen (%d)" % dock.inbox.size())
	check(float(r["moved"]) >= 19.0, "mindestens eine Teilladung geliefert (%.0f)" % float(r["moved"]))
	var it: Dictionary = dock.inbox[0]["item"]
	check(String(it["p"]) == "eisenerz" and not bool(it["pal"]), "als Stückgut, wie das Dock eingestellt ist")


func test_region_entry_dock_without_truck_delivers_nothing() -> void:
	var w := _world()
	var s := _ore_setup(w)
	var plot: FactoryPlot = s[0]
	var dock: SimDock = s[1]
	check(w.build(plot, "foerderband", Vector2i(1, 5), 0).is_empty(), "Band ans Dock")
	plot.edit_mode = false
	_run(w, 20.0)
	check(dock.meter.total(plot.ground().time) == 0.0, "kein Erz aus dem Nichts in der Region")


func test_capacity_and_more_trucks() -> void:
	var w := _world()
	var s := _ore_setup(w)
	w.build_road(Vector2i(4, 2), Vector2i(7, 2))
	var r: Dictionary = w.fleet.add_route({"kind": "mine", "parcel": ORE}, {"kind": "dock", "plot": (s[0] as FactoryPlot).id, "dock": (s[1] as SimDock).id})[0]
	var cyc := 8.0 + 8.0 + 2.0 * 96.0 / (50.0 / 3.6)
	check_near(w.fleet.cycle_s(r), cyc, 0.01, "Umlauf = Laden + Entladen + 2 × Fahrt")
	check_near(w.fleet.capacity_per_min(r), 4.0 / cyc * 60.0, 0.01, "4 Paletten pro Umlauf")
	check_near(w.fleet.source_per_min(r), 60.0 / 50.0, 0.01, "Mine: 1,2 Paletten pro Minute")
	check(w.fleet.add_truck(r).is_empty(), "zweiter Lkw")
	check_near(w.fleet.capacity_per_min(r), 2 * 4.0 / cyc * 60.0, 0.01, "doppelte Kapazität")
	var rc := w.running_costs()
	check(float(rc["lohn"]) >= 2 * 4.0, "Fahrer kosten Lohn")
	check(w.fleet.remove_truck(r).is_empty(), "einen Lkw verkaufen")
	check(not w.fleet.remove_truck(r).is_empty(), "letzten Lkw nicht einzeln")
	var before := w.money
	w.fleet.remove_route(r)
	check_near(w.money - before, 12000.0, 0.1, "Route weg, Lkw zurückverkauft")


func test_city_buys_fish_at_fixed_price() -> void:
	var w := _world()
	check(not w.cities.is_empty() and w.cities[0].wants("fisch"), "Stadt will Fisch")
	w.buy_parcel(FISH)
	w.build_mine(FISH)
	w.build_road(Vector2i(7, 4), Vector2i(19, 4))
	var res: Array = w.fleet.add_route({"kind": "mine", "parcel": FISH}, {"kind": "city", "id": 0})
	check(String(res[1]).is_empty(), "Route zur Stadt: %s" % res[1])
	var price := w.cities[0].unit_price("fisch")
	check(price > 0.0, "fester Fischpreis")
	_run(w, 150.0)
	var sold := float(w.cities[0].sold.get("fisch", 0.0))
	check(sold > 0.0, "Stadt hat Fisch gekauft")
	check_near(float(w.economy.totals.get("stadt", 0.0)), sold * price, 0.5, "Einnahme = Menge × fester Preis")


func test_city_demand_caps_what_it_buys() -> void:
	var w := _world()
	var need := float(w.cities[0].needs["brot"])
	check(need > 1.0, "Brot-Bedarf pro Minute aus den Daten")
	var r: Array = w.cities[0].deliver("brot", 10000.0, 0.0)
	check_near(float(r[0]), floorf(need), 0.01, "am Anfang nur eine Minute Bedarf offen")
	check_near(float(w.cities[0].deliver("brot", 10.0, 0.0)[0]), 0.0, 0.01, "danach nichts mehr offen")
	w.cities[0].step(600.0)
	check_near(float(w.cities[0].open["brot"]), need * 10.0, 0.01, "offener Bedarf höchstens 10 Minuten")
	check_near(float(w.cities[0].deliver("eisenerz", 5.0, 0.0)[0]), 0.0, 0.01, "Eisenerz braucht die Stadt nicht")


func test_routes_and_city_survive_save_and_load() -> void:
	var w := _world()
	var s := _ore_setup(w)
	w.build_road(Vector2i(4, 2), Vector2i(7, 2))
	var r: Dictionary = w.fleet.add_route({"kind": "mine", "parcel": ORE}, {"kind": "dock", "plot": (s[0] as FactoryPlot).id, "dock": (s[1] as SimDock).id})[0]
	w.fleet.add_truck(r)
	w.cities[0].deliver("brot", 5.0, 0.0)
	var data := SaveGame.capture(w)
	var w2 := WorldSim.new(w.reg)
	check(SaveGame.apply(w2, JSON.parse_string(JSON.stringify(data))).is_empty(), "laden")
	check(w2.fleet.routes.size() == 1, "Route geladen")
	var r2: Dictionary = w2.fleet.routes[0]
	check((r2["trucks"] as Array).size() == 2, "2 Lkw geladen")
	check(int(r2["to"]["dock"]) >= 0 and w2.fleet.route_error(r2["from"], {"kind": "dock", "plot": int(r2["to"]["plot"]), "dock": int(r2["to"]["dock"])}).begins_with("Diese Route"), "Ziel-Dock wiedergefunden")
	check(not (r2["path"] as Array).is_empty(), "Weg neu berechnet")
	check_near(float(w2.cities[0].sold.get("brot", 0.0)), 5.0, 0.01, "Stadt-Verkäufe geladen")
	check_near(w2.money, w.money, 0.01, "Geld gleich")
