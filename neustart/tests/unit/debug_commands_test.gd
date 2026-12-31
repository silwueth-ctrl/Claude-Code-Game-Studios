## Tests für die Befehle der Debug-Konsole (ohne Szene).
extends RefCounted


func _cmds() -> DebugCommands:
	var c := DebugCommands.new()
	c.economy = Economy.new()
	c.data = DataRegistry.new()
	c.data.load_products_text('{"products": [{"id": "eisenerz", "name": "Eisenerz"}, {"id": "sand_quarz", "name": "Sand/Quarz"}]}')
	c.sim = Simulation.new()
	return c


func test_money_sets_balance_and_infinite_toggles() -> String:
	var c := _cmds()
	c.execute("/money 1234")
	if c.economy.balance != 1234.0:
		return "Kontostand nicht gesetzt"
	c.execute("/money infinite")
	if not c.economy.infinite or not c.economy.can_afford(1e9):
		return "infinite wirkt nicht"
	c.sim.free()
	return ""


func test_speed_accepts_only_fixed_steps() -> String:
	var c := _cmds()
	c.execute("/speed 4")
	var ok: bool = c.sim.speed == 4
	c.execute("/speed 3")
	ok = ok and c.sim.speed == 4
	c.execute("/pause")
	ok = ok and c.sim.paused
	c.execute("/resume")
	ok = ok and not c.sim.paused
	c.sim.free()
	return "" if ok else "Geschwindigkeit oder Pause falsch"


func test_find_product_by_name_or_id() -> String:
	var c := _cmds()
	var ok: bool = c.find_product("EISENERZ") == "eisenerz" and c.find_product("sand/quarz") == "sand_quarz"
	ok = ok and c.find_product("gibtsnicht").is_empty()
	ok = ok and c.execute("/blabla").begins_with("Unbekannter Befehl")
	c.sim.free()
	return "" if ok else "Suche oder unbekannter Befehl falsch"


func test_god_enables_everything() -> String:
	var c := _cmds()
	c.execute("/god")
	c.sim.free()
	return "" if c.economy.infinite and c.economy.free_build else "God-Modus unvollständig"
