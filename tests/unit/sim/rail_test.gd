extends TestBase
## Phase 2: railway and train routes next to roads and trucks.

const FISH := Vector2i(18, 3)   # fisch deposit
const OSTHEIM := Vector2i(26, 4)


## Rails from the fish deposit around the lake to Ostheim (west edge of the town).
func _lay_rails(w: WorldSim) -> void:
	w.build_rail(Vector2i(18, 4), Vector2i(19, 4))
	w.build_rail(Vector2i(19, 4), Vector2i(19, 5))
	w.build_rail(Vector2i(19, 5), Vector2i(26, 5))
	w.build_rail(Vector2i(26, 5), Vector2i(26, 4))


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	return w


func test_rail_is_its_own_network_and_not_at_lake_or_mountain() -> void:
	var w := _world()
	var r: Array = w.build_rail(Vector2i(4, 2), Vector2i(7, 2))
	check(int(r[0]) == 3 and String(r[1]) == "", "3 Abschnitte Gleis")
	check(w.region.rails.size() == 3 and w.region.roads.is_empty(), "Gleis ist kein Strassennetz")
	check(w.build_road(Vector2i(4, 2), Vector2i(7, 2))[0] == 3, "Strasse darf neben dem Gleis liegen")
	check(w.build_rail(Vector2i(4, 2), Vector2i(5, 3))[1] != "", "nur gerade")
	var lake: Array = w.build_rail(Vector2i(0, 8), Vector2i(2, 8))
	check(int(lake[0]) == 0 and String(lake[1]).begins_with("Kein Gleis"), "kein Gleis am See")
	check(w.remove_rail(Vector3i(4, 2, 0)) == "" and w.region.rails.size() == 2, "Abschnitt abreissen")


func test_rail_costs_money_and_upkeep() -> void:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	var before := w.money
	var r: Array = w.build_rail(Vector2i(4, 2), Vector2i(6, 2))
	check_near(before - w.money, 2.0 * w.rail_cost(), 0.01, "zwei Abschnitte kosten")
	check(float(w.asset_values()["gleise"]) == 2.0 * w.rail_cost(), "Wert Gleise")
	var up := float(w.running_costs()["unterhalt"])
	w.build_rail(Vector2i(6, 2), Vector2i(8, 2))
	check(float(w.running_costs()["unterhalt"]) > up, "mehr Gleis, mehr Unterhalt")


func test_train_route_needs_rails_and_carries_more() -> void:
	var w := _world()
	var city := {"kind": "city", "id": 1}
	var mine := {"kind": "mine", "parcel": FISH}
	w.buy_parcel(FISH)
	w.build_mine(FISH)
	w.build_road(Vector2i(7, 4), Vector2i(19, 4))
	check(w.fleet.route_error(mine, city, TruckFleet.MODE_TRAIN) != "", "ohne Gleis keine Zugroute")
	check(w.fleet.route_error(mine, city, TruckFleet.MODE_TRUCK).contains("Stadt") or w.fleet.route_error(mine, city).contains("Ostheim"), "Lkw: Strasse fehlt am Ziel (Ostheim)")
	w.build_rail(Vector2i(18, 4), Vector2i(19, 4))
	check(w.fleet.route_error(mine, city, TruckFleet.MODE_TRAIN).contains("kein Gleis"), "Gleis muss auch ans Ziel")
	_lay_rails(w)
	var res: Array = w.fleet.add_route(mine, city, TruckFleet.MODE_TRAIN)
	check(String(res[1]) == "", "Zugroute (%s)" % res[1])
	var tr: Dictionary = res[0]
	check(TruckFleet.mode_of(tr) == "zug" and not (tr["path"] as Array).is_empty(), "Weg über die Gleise")
	check(w.fleet.pallets_per_truck(tr) == 24.0 and w.fleet.pallets_per_truck() == 4.0, "Zug 24 Paletten, Lkw 4")
	check(w.fleet.speed_mps(tr) > w.fleet.speed_mps(), "Zug schneller")
	check(w.fleet.truck_cost(tr) > w.fleet.truck_cost(), "Zug teurer")
	check(w.fleet.capacity_per_min(tr) > 0.0, "Kapazität positiv")
	check(w.fleet.route_error(mine, city, TruckFleet.MODE_TRAIN).begins_with("Diese Route"), "Zugroute gibt es schon")
	check(w.fleet.vehicle_count("zug") == 1 and w.fleet.vehicle_count("lkw") == 0, "Fahrzeuge zählen je Art")
	check(float(w.asset_values()["zuege"]) == w.fleet.truck_cost(tr), "Wert Züge")


func test_train_delivers_to_the_town() -> void:
	var w := _world()
	var city := {"kind": "city", "id": 1}
	var mine := {"kind": "mine", "parcel": FISH}
	w.buy_parcel(FISH)
	w.build_mine(FISH)
	_lay_rails(w)
	var tr: Dictionary = w.fleet.add_route(mine, city, TruckFleet.MODE_TRAIN)[0]
	check(not tr.is_empty(), "Zugroute")
	for i in int(900.0 / 0.1):
		w.advance(0.1)
	check(float(w.cities[1].sold.get("fisch", 0.0)) > 0.0, "Zug hat Fisch nach Ostheim gebracht")
	check(float(tr["moved"]) > 0.0, "Route hat geliefert")


func test_routes_and_rails_survive_save_and_load() -> void:
	var w := _world()
	w.buy_parcel(FISH)
	w.build_mine(FISH)
	_lay_rails(w)
	w.fleet.add_route({"kind": "mine", "parcel": FISH}, {"kind": "city", "id": 1}, TruckFleet.MODE_TRAIN)
	var w2 := WorldSim.new(w.reg)
	check(SaveGame.apply(w2, JSON.parse_string(JSON.stringify(SaveGame.capture(w)))).is_empty(), "laden")
	check(w2.region.rails.size() == w.region.rails.size(), "Gleise geladen")
	check(w2.fleet.routes.size() == 1 and TruckFleet.mode_of(w2.fleet.routes[0]) == "zug", "Zugroute geladen")
	check(int(w2.fleet.routes[0]["to"]["id"]) == 1, "Ziel Ostheim geladen")
	check(not (w2.fleet.routes[0]["path"] as Array).is_empty(), "Weg neu berechnet")
