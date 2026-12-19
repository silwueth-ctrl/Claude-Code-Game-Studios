extends TestBase
## Visible people: the crew follows the worker numbers (capped), stands on
## free cells next to its machine, looks the same every time, and passers-by
## stay on the street grid of their city.


func _plot_world() -> Array:
	var w := WorldSim.new(real_registry())
	w.start_region()
	var sim := FactorySim.new(w.reg, Vector2i(16, 16))
	sim.place("hochofen", Vector2i(6, 6), 0)
	sim.place("hochofen", Vector2i(10, 6), 0)
	return [w, sim]


func test_crew_is_capped_and_stands_on_free_cells_next_to_the_machine() -> void:
	var a := _plot_world()
	var w: WorldSim = a[0]
	var sim: FactorySim = a[1]
	var taken: Dictionary = {}
	var cap := int(w.reg.bal("people", "max_per_machine", 4))
	for m: SimMachine in sim.machines.values():
		var real := w.economy.machine_workers(m.def_id)
		var n := PeopleLayout.shown_workers(real, w.reg)
		check(n <= cap and n <= real, "gezeigte Arbeiter <= Deckel und <= echte Zahl")
		var cells := PeopleLayout.station_cells(sim, m, n, 0, taken)
		check(cells.size() == n, "genug freie Zellen für %d Arbeiter (%d)" % [n, cells.size()])
		for c in cells:
			check(not sim.occupancy.has(c), "Zelle %s ist frei" % c)
			var dx := maxi(maxi(m.origin.x - c.x, c.x - (m.origin.x + m.size.x - 1)), 0)
			var dy := maxi(maxi(m.origin.y - c.y, c.y - (m.origin.y + m.size.y - 1)), 0)
			check(dx + dy == 1, "Zelle %s grenzt an die Maschine" % c)
	var seen: Dictionary = {}
	for c: Vector2i in taken:
		check(not seen.has(c), "keine Zelle doppelt")
		seen[c] = true


func test_crew_is_the_same_every_time() -> void:
	var a := _plot_world()
	var sim: FactorySim = a[1]
	var m: SimMachine = sim.machines.values()[0]
	var one := PeopleLayout.station_cells(sim, m, 3, 0, {})
	var two := PeopleLayout.station_cells(sim, m, 3, 0, {})
	check(one == two, "gleiche Belegschaft beim erneuten Reinzoomen")


func test_walkers_follow_the_city_population_and_stay_on_streets() -> void:
	var w := WorldSim.new(real_registry())
	w.start_region()
	var small := PeopleLayout.walker_count(1000, w.reg)
	var mid := PeopleLayout.walker_count(10000, w.reg)
	var big := PeopleLayout.walker_count(10000000, w.reg)
	check(small == int(w.reg.bal("people", "city_min", 8)), "kleine Stadt: Mindestzahl")
	check(mid > small and big == int(w.reg.bal("people", "city_max", 60)), "wächst mit Einwohnern, Deckel greift")
	var pm := w.region.parcel_cells * VisualFactory.CELL
	var lot := pm / 4.0
	var parcels: Array = w.region.cities[0]["parcels"]
	for i in 40:
		var seg := PeopleLayout.street_segment(parcels, pm, lot, i, 0)
		for t in [0.0, 3.0, 11.0, 27.5]:
			var p := PeopleLayout.walk_pos(seg, t, 1.4)
			var gx := fposmod(p.x, lot)
			var gy := fposmod(p.y, lot)
			var on_x := minf(gx, lot - gx) < 0.01
			var on_y := minf(gy, lot - gy) < 0.01
			check(on_x or on_y, "Passant %d auf einer Gasse (%.2f, %.2f)" % [i, p.x, p.y])


func test_people_nodes_are_built_for_factories_and_city() -> void:
	var a := _plot_world()
	var w: WorldSim = a[0]
	var sim: FactorySim = a[1]
	var crew := PeopleView.new()
	crew.build_crew(w, sim, 0, 5, VisualFactory.CELL)
	check(crew.count() > 0, "Belegschaft gezeichnet")
	var city := PeopleView.new()
	city.build_city(w, w.region.parcel_cells * VisualFactory.CELL, -0.06)
	check(city.count() >= 8 * w.cities.size(), "Passanten in jeder Stadt (%d)" % city.count())
	crew.free()
	city.free()
