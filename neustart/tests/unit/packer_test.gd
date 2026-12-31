## Entpacker und Palettierer einzeln und in einer Kette:
## Spawner (Erz-Paletten) -> Band -> Entpacker -> Band -> Palettierer -> Band -> Abgabe.
extends RefCounted

const ORE_PALLET: Dictionary = {"palette_eisenerz": {"of": "eisenerz", "count": 10}}
const ORE_TARGET: Dictionary = {"eisenerz": {"pallet": "palette_eisenerz", "count": 10}}


func test_unpacker_gives_pallet_contents() -> String:
	var u := SimUnpacker.new(ORE_PALLET, 2.0, 2)
	if u.accept("eisenerz"):
		return "lose Ware darf nicht angenommen werden"
	if not u.accept("palette_eisenerz") or not u.accept("palette_eisenerz"):
		return "zwei Paletten sollten Platz haben"
	if u.accept("palette_eisenerz"):
		return "dritte Palette hat keinen Platz"
	u.tick(1.9)
	if u.ready_product() != "":
		return "nach 1.9 s sollte noch nichts ausgepackt sein"
	u.tick(0.2)
	if u.ready_product() != "eisenerz" or u.out_count != 10:
		return "nach 2 s sollten 10 Eisenerz bereit sein, waren %d" % u.out_count
	for i in 10:
		u.take_output("eisenerz")
	u.tick(0.1)
	return "" if u.queue.is_empty() and u.state() == SimUnpacker.STATE_WORKING else "zweite Palette sollte jetzt offen sein"


func test_unpacker_waits_until_output_is_empty() -> String:
	var u := SimUnpacker.new(ORE_PALLET, 1.0, 2)
	u.accept("palette_eisenerz")
	u.accept("palette_eisenerz")
	u.tick(1.0)
	u.tick(5.0)
	return "" if u.out_count == 10 and u.queue.size() == 1 else "darf nicht zwei Paletten gleichzeitig auspacken"


func test_palletizer_packs_ten_into_one_pallet() -> String:
	var pz := SimPalletizer.new(ORE_TARGET, 2.0, 2)
	if pz.accept("kohle"):
		return "Kohle hat keine Palette in diesem Test"
	for i in 10:
		if not pz.accept("eisenerz"):
			return "Stück %d sollte angenommen werden" % (i + 1)
	if pz.accept("eisenerz"):
		return "elftes Stück passt nicht mehr"
	pz.tick(2.0)
	if pz.ready_product() != "palette_eisenerz":
		return "nach 2 s sollte eine Palette fertig sein"
	return "" if pz.take_output("palette_eisenerz") and pz.ready_product() == "" else "Palette sollte abholbar sein"


func test_palletizer_state_roundtrip() -> String:
	var pz := SimPalletizer.new(ORE_TARGET, 2.0, 2)
	for i in 4:
		pz.accept("eisenerz")
	var copy := SimPalletizer.new(ORE_TARGET, 2.0, 2)
	copy.set_state(pz.get_state())
	return "" if copy.current == "eisenerz" and copy.collected == 4 else "Zustand ging verloren"


func test_unpacker_state_roundtrip() -> String:
	var u := SimUnpacker.new(ORE_PALLET, 2.0, 2)
	u.accept("palette_eisenerz")
	u.accept("palette_eisenerz")
	u.tick(2.0)
	u.take_output("eisenerz")
	var copy := SimUnpacker.new(ORE_PALLET, 2.0, 2)
	copy.set_state(u.get_state())
	return "" if copy.out_count == 9 and copy.queue.size() == 1 else "Zustand ging verloren"


func test_pallet_chain_sells_pallets() -> String:
	var bg := BuildingGrid.new()
	var belts := BeltSystem.new()
	var sim := Simulation.new()
	sim.buildings = bg
	sim.belts = belts
	var e := Vector2i(1, 0)
	sim.objects[bg.add("dock_in", Rect2i(0, 2, 2, 2), 1, e)] = SimDock.new(true, "palette_eisenerz", 3.0, 3)
	var un: int = bg.add("entpacker", Rect2i(5, 2, 2, 2), 1, e)
	sim.objects[un] = SimUnpacker.new(ORE_PALLET, 2.0, 2)
	var pz: int = bg.add("palettierer", Rect2i(10, 2, 2, 2), 1, e)
	sim.objects[pz] = SimPalletizer.new(ORE_TARGET, 2.0, 2)
	var dout: int = bg.add("dock_out", Rect2i(18, 2, 2, 2), 1, Vector2i(-1, 0))
	sim.objects[dout] = SimDock.new(false, "", 0.0, 10)
	for x in [2, 3, 4, 7, 8, 9, 12, 13, 14, 15, 16, 17]:
		belts.set_belt(Vector2i(x, 2), e)
	for i in 1200:  # 120 s
		sim.step(0.1)
	var delivered: int = (sim.objects[dout] as SimDock).delivered
	var unpacked: int = (sim.objects[un] as SimUnpacker).items_done
	sim.free()
	# 3 Paletten/min während 2 min, minus Anlaufzeit: mindestens 4 Paletten müssen durch sein
	if unpacked < 40:
		return "Entpacker hat nur %d Stück ausgepackt" % unpacked
	return "" if delivered >= 4 else "nur %d Paletten an der Abgabe" % delivered
