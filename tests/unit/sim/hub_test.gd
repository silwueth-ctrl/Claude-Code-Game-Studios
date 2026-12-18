extends TestBase
## Phase 2: Umladestelle (change between lorry and train) and multi-modal routes.

const FISH := Vector2i(18, 3)   # fisch deposit
const HUB := Vector2i(22, 4)
const OSTHEIM := 1


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	w.buy_parcel(FISH)
	w.build_mine(FISH)
	return w


func _run(w: WorldSim, seconds: float) -> void:
	for i in int(seconds / 0.05):
		w.advance(0.05)


func _mine() -> Dictionary:
	return {"kind": "mine", "parcel": FISH}


func _hub() -> Dictionary:
	return {"kind": "hub", "parcel": HUB}


func _city() -> Dictionary:
	return {"kind": "city", "id": OSTHEIM}


## Road from the fish deposit around the lake to the bottom edge of the hub parcel.
func _road_to_hub(w: WorldSim) -> void:
	w.build_road(Vector2i(18, 4), Vector2i(19, 4))
	w.build_road(Vector2i(19, 4), Vector2i(19, 5))
	w.build_road(Vector2i(19, 5), Vector2i(23, 5))


func test_hub_needs_own_land_costs_money_and_refunds() -> void:
	var w := _world()
	check(w.build_hub(HUB) == "Erst das Land kaufen", "ohne Land geht es nicht")
	w.buy_parcel(HUB)
	var before := w.money
	check(w.build_hub(HUB) == "", "Umladestelle gebaut")
	check_near(before - w.money, w.hub_cost(), 0.01, "kostet den Preis aus den Daten")
	check(w.build_hub(HUB) != "", "nicht zweimal")
	check(w.region.sell_error(HUB) != "", "Land erst nach Abriss verkäuflich")
	check(float(w.asset_values()["umladestellen"]) == w.hub_cost(), "Wert Umladestellen")
	var up := float(w.running_costs()["unterhalt"])
	check(up > 0.0, "kostet Unterhalt")
	check(w.remove_hub(HUB) == "" and w.region.hubs.is_empty(), "abgerissen")
	check_near(w.money, before, 0.01, "Preis zurück")


func test_lorry_then_train_over_a_hub_sells_to_the_city() -> void:
	var w := _world()
	w.buy_parcel(HUB)
	w.build_hub(HUB)
	_road_to_hub(w)
	w.build_rail(Vector2i(22, 5), Vector2i(26, 5))
	w.build_rail(Vector2i(26, 5), Vector2i(26, 4))
	var r1: Array = w.fleet.add_route(_mine(), _hub(), TruckFleet.MODE_TRUCK)
	check(String(r1[1]) == "", "Lkw bis zur Umladestelle: %s" % r1[1])
	check(w.fleet.route_error(_hub(), _city(), TruckFleet.MODE_TRAIN) == "", "Zug ab Umladestelle: %s" % w.fleet.route_error(_hub(), _city(), TruckFleet.MODE_TRAIN))
	var r2: Array = w.fleet.add_route(_hub(), _city(), TruckFleet.MODE_TRAIN)
	check(String(r2[1]) == "", "Zugroute: %s" % r2[1])
	_run(w, 400.0)
	var h: SimHub = w.region.hubs[HUB]
	check(h.moved_in > 0.0, "Lkw haben in den Hof geliefert")
	check(h.moved_out > 0.0, "der Zug hat aufgeladen")
	check(float(w.cities[OSTHEIM].sold.get("fisch", 0.0)) > 0.0, "Ostheim hat den umgeladenen Fisch gekauft")
	check(h.total_pallets() <= h.capacity_pallets + 0.001, "Hof läuft nicht über")


func test_full_hub_blocks_the_delivering_vehicle() -> void:
	var w := _world()
	w.buy_parcel(HUB)
	w.build_hub(HUB)
	_road_to_hub(w)
	w.fleet.add_route(_mine(), _hub(), TruckFleet.MODE_TRUCK)
	var h: SimHub = w.region.hubs[HUB]
	h.capacity_pallets = 1.0
	_run(w, 300.0)
	check(h.total_pallets() <= 1.001, "nie mehr im Hof als Platz ist")
	check(h.full() or h.total_pallets() > 0.5, "Hof ist fast voll")


func test_hub_cannot_start_and_end_the_same_route() -> void:
	var w := _world()
	w.buy_parcel(HUB)
	w.build_hub(HUB)
	check(w.fleet.endpoint_error(_hub(), _hub(), TruckFleet.MODE_TRUCK) != "", "Start gleich Ziel geht nicht")
	check(w.fleet.endpoint_error(_city(), _hub(), TruckFleet.MODE_TRUCK) != "", "die Stadt ist kein Start")


func test_planner_changes_at_an_existing_hub() -> void:
	var w := _world()
	w.buy_parcel(HUB)
	w.build_hub(HUB)
	var pl := RoutePlanner.new(w)
	var multi := pl.plan_multi(_mine(), _city())
	check(not multi.is_empty(), "Umsteigeplan gefunden")
	var p: Dictionary = multi[0]
	check(p["mode"] == RoutePlanner.MODE_MULTI and (p["legs"] as Array).size() == 2, "zwei Abschnitte")
	check(not bool(p["new_hub"]) and float(p["hub_cost"]) == 0.0, "vorhandene Umladestelle kostet nichts extra")
	var l1: Dictionary = p["legs"][0]
	var l2: Dictionary = p["legs"][1]
	check(l1["mode"] != l2["mode"], "Lkw und Zug wechseln sich ab")
	check_near(float(p["total_cost"]), float(p["infra_cost"]) + float(p["vehicle_cost"]), 0.01, "Summe")
	check(float(p["travel_s"]) > float(l1["travel_s"]) + float(l2["travel_s"]), "Umladen kostet Zeit")
	var all := pl.plan_all(_mine(), _city())
	check(all.any(func(x: Dictionary) -> bool: return x["mode"] == RoutePlanner.MODE_MULTI), "plan_all zeigt den Umsteigeplan")
	var before := w.money
	var res := pl.apply(p, _mine(), _city())
	check(String(res[1]) == "", "gebaut: %s" % res[1])
	check_near(before - w.money, float(p["total_cost"]), 1.0, "Geld = Plan")
	check(w.fleet.routes.size() == 2, "zwei Routen")
	var first := w.fleet.routes[0]
	check(first["to"] == _hub() or first["from"] == _hub(), "eine Route endet an der Umladestelle")
	_run(w, 500.0)
	check(float(w.cities[OSTHEIM].sold.get("fisch", 0.0)) > 0.0, "Fisch kommt über die Umladestelle in der Stadt an")


func test_planner_offers_a_new_hub_on_free_own_land() -> void:
	var w := _world()
	w.buy_parcel(HUB)
	var pl := RoutePlanner.new(w)
	var multi := pl.plan_multi(_mine(), _city())
	check(not multi.is_empty(), "Plan mit neuer Umladestelle")
	check(w.region.hubs.is_empty(), "beim Planen wird nichts gebaut")
	var p: Dictionary = multi[0]
	check(bool(p["new_hub"]) and float(p["hub_cost"]) == w.hub_cost(), "neue Umladestelle im Preis")
	var res := pl.apply(p, _mine(), _city())
	check(String(res[1]) == "", "gebaut: %s" % res[1])
	check(w.region.hubs.has(HUB), "Umladestelle steht")


func test_planner_without_land_or_hub_gives_no_multi_plan() -> void:
	var w := _world()
	var pl := RoutePlanner.new(w)
	check(pl.plan_multi(_mine(), _city()).is_empty(), "ohne eigene freie Parzelle kein Umsteigen")
	check(pl.plan_all(_mine(), _city()).size() == 2, "nur Lkw- und Zugplan")


func test_hub_and_its_routes_survive_save_and_load() -> void:
	var w := _world()
	w.buy_parcel(HUB)
	w.build_hub(HUB)
	_road_to_hub(w)
	w.fleet.add_route(_mine(), _hub(), TruckFleet.MODE_TRUCK)
	_run(w, 120.0)
	var h: SimHub = w.region.hubs[HUB]
	h.name = "Hafen Ost"
	var stock := h.total_pallets()
	var data := SaveGame.capture(w)
	var w2 := WorldSim.new(w.reg)
	check(SaveGame.apply(w2, JSON.parse_string(JSON.stringify(data))).is_empty(), "laden")
	check(w2.region.hubs.has(HUB), "Umladestelle geladen")
	var h2: SimHub = w2.region.hubs[HUB]
	check(h2.name == "Hafen Ost", "Name geladen")
	check_near(h2.total_pallets(), stock, 0.01, "Hofbestand geladen")
	check(w2.fleet.routes.size() == 1 and w2.fleet.routes[0]["to"] == _hub(), "Route zur Umladestelle geladen")
	check(not (w2.fleet.routes[0]["path"] as Array).is_empty(), "Weg gefunden")


func test_removing_a_hub_removes_its_routes() -> void:
	var w := _world()
	w.buy_parcel(HUB)
	w.build_hub(HUB)
	_road_to_hub(w)
	w.fleet.add_route(_mine(), _hub(), TruckFleet.MODE_TRUCK)
	check(w.remove_hub(HUB) == "", "abgerissen")
	check(w.fleet.routes.is_empty(), "Route weg")
