extends TestBase
## Phase 1, step 2: resource deposits with Förderanlagen and roads on the
## parcel borders.

const ORE := Vector2i(4, 1)        # eisenerz, 60 per minute (region.json)
const OIL := Vector2i(11, 11)      # rohoel, 1200 L per minute


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	return w


func _run(w: WorldSim, seconds: float) -> void:
	for i in int(seconds / 0.05):
		w.advance(0.05)


func test_deposit_parcel_costs_more() -> void:
	var w := _world()
	check(w.region.deposits.has(ORE), "Eisenerz-Vorkommen aus den Daten")
	check(String(w.region.deposits[ORE]["product"]) == "eisenerz", "Produkt Eisenerz")
	check(w.region.price(ORE) >= 15000.0, "Vorkommen-Parzelle mindestens 1,5 × Grundpreis (ist %.0f)" % w.region.price(ORE))


func test_mine_needs_deposit_and_own_land() -> void:
	var w := _world()
	check(w.build_mine(ORE) == "Erst das Land kaufen", "ohne Land keine Förderanlage")
	w.buy_parcel(ORE + Vector2i(1, 0))
	check(w.build_mine(ORE + Vector2i(1, 0)) == "Hier gibt es kein Vorkommen", "ohne Vorkommen keine Förderanlage")
	w.buy_parcel(ORE)
	var before := w.money
	check(w.build_mine(ORE).is_empty(), "Förderanlage bauen")
	check_near(before - w.money, float(w.economy._region_cfg["mine"]["cost"]), 0.1, "Preis der Förderanlage")
	var err: Array[String] = []
	check(w.build_factory(ORE, "mittel", err) == null, "keine Fabrik auf der Förderanlage")
	check(not w.sell_parcel(ORE).is_empty(), "bebautes Land nicht verkaufen")


func test_mine_produces_at_fixed_rate_until_stock_full() -> void:
	var w := _world()
	w.buy_parcel(ORE)
	w.build_mine(ORE)
	_run(w, 60.0)
	var m: SimMine = w.region.mines[ORE]
	check_near(m.stock, 60.0, 0.5, "60 Eisenerz in einer Minute")
	check_near(m.capacity, 12.0 * 50.0, 0.1, "Lager 12 Paletten à 50 Stück")
	_run(w, 600.0)
	check(m.full() and m.stock <= m.capacity + 0.001, "volles Lager stoppt")
	check_near(m.take(100.0), 100.0, 0.001, "Lkw nimmt 100 Stück")
	check_near(m.stock, 500.0, 0.01, "Lager um 100 kleiner")


func test_liquid_mine_counts_litres_and_liquid_pallets() -> void:
	var w := _world()
	w.buy_parcel(OIL)
	w.build_mine(OIL)
	var m: SimMine = w.region.mines[OIL]
	check(m.liquid, "Rohöl ist flüssig")
	check_near(m.capacity, 12.0 * 1000.0, 0.1, "Lager 12 Flüssig-Paletten à 1000 L")
	_run(w, 30.0)
	check_near(m.stock, 600.0, 1.0, "1200 L/min → 600 L in 30 s")


func test_mine_has_running_costs_and_refund() -> void:
	var w := _world()
	w.buy_parcel(ORE)
	w.build_mine(ORE)
	var rc := w.running_costs()
	var mine_cfg: Dictionary = w.economy._region_cfg["mine"]
	var wage := float(w.economy.cfg["wage_per_worker_min"])
	check_near(float(rc["lohn"]), float(mine_cfg["workers"]) * wage, 0.01, "Arbeiter × Lohn pro Minute")
	check_near(float(rc["unterhalt"]), float(mine_cfg["upkeep_per_min"]), 0.01, "Unterhalt der Förderanlage")
	var before := w.money
	check(w.remove_mine(ORE).is_empty(), "abreissen")
	check_near(w.money - before, float(mine_cfg["cost"]), 0.1, "voller Preis zurück")


func test_roads_run_on_parcel_borders_and_cost_per_segment() -> void:
	var w := _world()
	var before := w.money
	var r: Array = w.build_road(Vector2i(10, 8), Vector2i(14, 8))
	check(int(r[0]) == 4 and String(r[1]).is_empty(), "4 Abschnitte gebaut: %s" % [r])
	check_near(before - w.money, 4 * 2000.0, 0.1, "2000 $ pro Abschnitt")
	r = w.build_road(Vector2i(10, 8), Vector2i(12, 8))
	check(int(r[0]) == 0, "vorhandene Abschnitte nicht doppelt")
	r = w.build_road(Vector2i(10, 8), Vector2i(12, 10))
	check(not String(r[1]).is_empty(), "nur gerade Strassen")
	r = w.build_road(Vector2i(18, 0), Vector2i(18, 2))
	check(String(r[1]).contains("See"), "nicht am See: %s" % [r])
	check(w.remove_road(Vector3i(10, 8, RegionMap.EDGE_H)).is_empty(), "Abschnitt abreissen")
	check(not w.region.roads.has(Vector3i(10, 8, RegionMap.EDGE_H)), "Abschnitt weg")


func test_site_is_connected_when_a_border_has_road_and_path_is_found() -> void:
	var w := _world()
	var a := Vector2i(11, 8)
	var b := Vector2i(14, 9)
	check(not w.region.site_connected(a, 1), "ohne Strasse nicht angeschlossen")
	w.build_road(Vector2i(11, 9), Vector2i(14, 9))   # under parcel a, to b's top-left
	w.build_road(Vector2i(14, 9), Vector2i(14, 10))  # left side of b
	check(w.region.site_connected(a, 1), "Kante unten hat Strasse")
	check(w.region.site_connected(b, 1), "Kante links hat Strasse")
	var path := w.region.road_path(w.region.site_road_nodes(a, 1), w.region.site_road_nodes(b, 1))
	check(not path.is_empty(), "Weg gefunden")
	check(path[0] in w.region.site_road_nodes(a, 1) and path[-1] in w.region.site_road_nodes(b, 1), "Weg verbindet beide")
	var lone := Vector2i(2, 12)
	w.build_road(Vector2i(4, 13), Vector2i(4, 14))
	check(w.region.road_path(w.region.site_road_nodes(a, 1), w.region.site_road_nodes(Vector2i(4, 13), 1)).is_empty(), "getrennte Strassen: kein Weg")
	check(not w.region.site_connected(lone, 1), "Parzelle ohne Strasse")


func test_mines_and_roads_survive_save_and_load() -> void:
	var w := _world()
	w.buy_parcel(ORE)
	w.build_mine(ORE)
	_run(w, 30.0)
	w.build_road(Vector2i(4, 2), Vector2i(7, 2))
	var data := SaveGame.capture(w)
	var w2 := WorldSim.new(w.reg)
	check(SaveGame.apply(w2, JSON.parse_string(JSON.stringify(data))).is_empty(), "laden")
	check(w2.region.mines.has(ORE), "Förderanlage geladen")
	check_near((w2.region.mines[ORE] as SimMine).stock, 30.0, 0.5, "Lagerbestand geladen")
	check(w2.region.roads.size() == 3, "3 Strassenabschnitte geladen")
	check_near(w2.money, w.money, 0.01, "Geld gleich")
