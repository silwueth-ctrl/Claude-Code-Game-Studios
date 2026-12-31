## Tests für SimMachine mit dem Hochofen-Rezept (2 Erz -> 1 Eisen in 4 s).
extends RefCounted

const SECONDS: float = 4.0
const BUFFER: int = 10


func _furnace() -> SimMachine:
	return SimMachine.new({"eisenerz": 2}, {"eisen": 1}, SECONDS, BUFFER)


func _run(m: SimMachine, secs: float) -> void:
	for i in int(secs * 10.0):
		m.tick(0.1)


func test_waits_without_input() -> String:
	var m := _furnace()
	_run(m, 10.0)
	if m.state() != SimMachine.STATE_WAITING or m.missing_input() != "eisenerz":
		return "sollte auf Eisenerz warten"
	return "" if m.cycles_done == 0 else "hat ohne Erz produziert"


func test_one_cycle() -> String:
	var m := _furnace()
	m.accept("eisenerz")
	m.accept("eisenerz")
	_run(m, 2.0)
	if m.state() != SimMachine.STATE_WORKING:
		return "sollte arbeiten"
	_run(m, 2.5)
	return "" if m.out_buffer["eisen"] == 1 and m.in_buffer["eisenerz"] == 0 else "Durchgang falsch"


func test_rejects_wrong_product_and_full_buffer() -> String:
	var m := _furnace()
	if m.accept("kohle"):
		return "falsches Produkt angenommen"
	for i in BUFFER:
		m.accept("eisenerz")
	return "" if not m.accept("eisenerz") else "über Puffergrösse angenommen"


func test_blocks_when_output_full() -> String:
	var m := _furnace()
	for i in BUFFER:
		m.accept("eisenerz")
	m.out_buffer["eisen"] = BUFFER
	_run(m, 10.0)
	return "" if m.state() == SimMachine.STATE_BLOCKED and m.cycles_done == 0 else "sollte blockieren"


func test_target_rate() -> String:
	return "" if is_equal_approx(_furnace().target_per_min("eisen"), 15.0) else "Soll-Rate falsch"


func test_exact_rate_with_frame_steps() -> String:
	# Mit 60 Bildern pro Sekunde und immer genug Erz muss genau alle 4 s ein Eisen fertig werden.
	var m := _furnace()
	var dt: float = 1.0 / 60.0
	for i in 602 * 60:  # 602 s (2 s Puffer gegen Rundung am Rand)
		while m.accept("eisenerz"):
			pass
		while m.take_output("eisen"):
			pass
		m.tick(dt)
	return "" if m.cycles_done == 150 else "in 602 s erwartet 150 Durchgänge, waren %d" % m.cycles_done
