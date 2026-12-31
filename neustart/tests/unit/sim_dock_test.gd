## Tests für SimDock.
extends RefCounted

const RATE_PER_MIN: float = 30.0  # 1 Stück alle 2 Sekunden
const BUFFER: int = 10


func test_input_delivers_at_rate() -> String:
	var d := SimDock.new(true, "eisenerz", RATE_PER_MIN, BUFFER)
	for i in 100:
		d.tick(0.1)  # 10 Sekunden
	return "" if d.buffer == 5 else "nach 10 s erwartet 5, war %d" % d.buffer


func test_input_stops_when_full() -> String:
	var d := SimDock.new(true, "eisenerz", RATE_PER_MIN, BUFFER)
	for i in 1200:
		d.tick(0.1)  # 120 Sekunden
	return "" if d.buffer == BUFFER else "Puffer sollte bei %d stoppen, war %d" % [BUFFER, d.buffer]


func test_take_one_frees_space() -> String:
	var d := SimDock.new(true, "eisenerz", RATE_PER_MIN, BUFFER)
	if d.take_one():
		return "aus leerem Puffer genommen"
	d.tick(2.0)
	return "" if d.take_one() and d.buffer == 0 else "Stück nicht entnommen"


func test_output_counts_and_does_not_produce() -> String:
	var d := SimDock.new(false, "", 0.0, BUFFER)
	d.tick(60.0)
	if d.buffer != 0:
		return "Ausgang hat selbst produziert"
	d.accept_one()
	d.accept_one()
	return "" if d.delivered == 2 else "Ausgang zählt falsch"
