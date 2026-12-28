## Tests für Rohrleitungen: Netze, eine Flüssigkeit pro Netz, Ein- und Ausspeisen.
extends RefCounted


func test_nets_join_split_and_keep_fluid() -> String:
	var ps := PipeSystem.new()
	for x in 5:
		ps.set_pipe(Vector2i(x, 0))
	var n: Dictionary = ps.net_at(Vector2i(0, 0))
	if (n["cells"] as Array).size() != 5:
		return "Netz nicht zusammenhängend"
	n["fluid"] = "rohoel"
	n["amount"] = 10.0
	ps.remove_pipe(Vector2i(2, 0))
	var a: Dictionary = ps.net_at(Vector2i(0, 0))
	var b: Dictionary = ps.net_at(Vector2i(4, 0))
	if a == b or a["fluid"] != "rohoel" or not is_equal_approx(float(a["amount"]) + float(b["amount"]), 8.0):
		return "Teilen verliert die Flüssigkeit falsch (%s / %s)" % [a, b]
	ps.set_pipe(Vector2i(0, 2))
	ps.net_at(Vector2i(0, 2))["fluid"] = "milch"
	ps.net_at(Vector2i(0, 2))["amount"] = 1.0
	return "" if ps.fluid_if_joined([Vector2i(0, 1)] as Array[Vector2i]) == "#gemischt" else "Mischen nicht erkannt"


## Flüssig-Entpacker -> Rohr -> Raffinerie -> Band: Öl kommt nie aufs Band, Benzin geht ins Rohr.
func test_liquid_chain_uses_pipes_not_belts() -> String:
	var bg := BuildingGrid.new()
	var sim := Simulation.new()
	sim.buildings = bg
	sim.belts = BeltSystem.new()
	sim.liquid_ids = {"rohoel": true, "benzin_diesel": true}
	var ps := PipeSystem.new()
	sim.pipes = ps
	var unp: int = bg.add("fl_entpacker", Rect2i(0, 0, 2, 2), 1, Vector2i(1, 0))
	var u := SimUnpacker.new({"palette_rohoel": {"of": "rohoel", "count": 10}}, 1.0, 2)
	sim.objects[unp] = u
	var raf: int = bg.add("raffinerie", Rect2i(5, 0, 2, 2), 1, Vector2i(1, 0))
	sim.objects[raf] = SimMachine.new({"rohoel": 1}, {"benzin_diesel": 1}, 1.0, 5)
	var out: int = bg.add("abgabe", Rect2i(10, 0, 2, 2), 1, Vector2i(-1, 0))
	sim.objects[out] = SimDock.new(false, "", 0.0, 10)
	for x in range(2, 5):
		ps.set_pipe(Vector2i(x, 0))  # Öl: Entpacker -> Raffinerie
	for x in range(7, 10):
		ps.set_pipe(Vector2i(x, 1))  # Benzin: Raffinerie -> Abgabe
	sim.belts.set_belt(Vector2i(2, 1), Vector2i(1, 0))  # Band vor dem Entpacker: darf leer bleiben
	u.accept("palette_rohoel")
	u.accept("palette_rohoel")
	for i in 400:
		sim.step(0.1)
	var sold: int = (sim.objects[out] as SimDock).delivered
	var on_belt: int = sim.belts.item_count()
	sim.free()
	if on_belt > 0:
		return "Flüssigkeit liegt auf dem Band"
	return "" if sold >= 15 else "Nur %d Benzin durchs Rohr verkauft" % sold
