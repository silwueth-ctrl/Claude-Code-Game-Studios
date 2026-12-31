## Tests für BeltSystem (Tempo 1.5 Zellen/s, Abstand 0.5 Zellen).
extends RefCounted

const SPEED: float = 1.5
const SPACING: float = 0.5


func _system() -> BeltSystem:
	var b := BeltSystem.new()
	b.speed = SPEED
	b.spacing = SPACING
	return b


func _line(b: BeltSystem, n: int) -> void:
	for x in n:
		b.set_belt(Vector2i(x, 0), Vector2i(1, 0))


func test_straight_cells_all_directions() -> String:
	var want_e: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)]
	if BeltSystem.straight_cells(Vector2i(0, 0), Vector2i(2, 1)) != want_e:
		return "Ost falsch (y-Abweichung muss ignoriert werden)"
	var want_n: Array[Vector2i] = [Vector2i(0, 0), Vector2i(0, -1), Vector2i(0, -2)]
	if BeltSystem.straight_cells(Vector2i(0, 0), Vector2i(1, -2)) != want_n:
		return "Nord falsch"
	var single: Array[Vector2i] = [Vector2i(5, 5)]
	if BeltSystem.straight_cells(Vector2i(5, 5), Vector2i(5, 5)) != single:
		return "Einzelzelle falsch"
	var d: Array[Vector2i] = BeltSystem.path_dirs(want_n, Vector2i(0, 1))
	return "" if d == [Vector2i(0, -1), Vector2i(0, -1), Vector2i(0, -1)] else "Richtungen falsch: %s" % [d]


func test_curve_detected_where_lines_meet() -> String:
	var b := _system()
	# Gerade nach Osten bis (2,0), dann ab (2,0) nach Süden: (2,0) wird zur Kurve
	for x in 3:
		b.set_belt(Vector2i(x, 0), Vector2i(1, 0))
	for y in 3:
		b.set_belt(Vector2i(2, y), Vector2i(0, 1))
	if b.incoming_dir(Vector2i(2, 0)) != Vector2i(1, 0):
		return "Kurve nicht erkannt"
	return "" if b.incoming_dir(Vector2i(2, 1)) == Vector2i(0, 1) else "Gerade nach Kurve falsch"


func test_item_goes_around_curve() -> String:
	var b := _system()
	for x in 3:
		b.set_belt(Vector2i(x, 0), Vector2i(1, 0))
	for y in 3:
		b.set_belt(Vector2i(2, y), Vector2i(0, 1))
	var got: Array = []
	var sink := func(cell: Vector2i, _d: Vector2i, _p: String) -> bool:
		got.append(cell)
		return true
	b.insert(Vector2i(0, 0), "a")
	for i in 60:
		b.tick(0.1, sink)
	return "" if got == [Vector2i(2, 3)] else "Stück nicht um die Kurve: %s" % [got]


func test_item_reaches_sink() -> String:
	var b := _system()
	_line(b, 3)
	var got: Array = []
	var sink := func(cell: Vector2i, _d: Vector2i, p: String) -> bool:
		got.append([cell, p])
		return true
	b.insert(Vector2i(0, 0), "eisenerz")
	for i in 30:  # 3 s, 3 Zellen brauchen 2 s
		b.tick(0.1, sink)
	return "" if got.size() == 1 and got[0][0] == Vector2i(3, 0) else "Stück kam nicht an: %s" % [got]


func test_spacing_blocks_insert() -> String:
	var b := _system()
	_line(b, 1)
	b.insert(Vector2i(0, 0), "a")
	if b.insert(Vector2i(0, 0), "b"):
		return "zu dicht eingefügt"
	b.tick(SPACING / SPEED + 0.01, Callable())
	return "" if b.insert(Vector2i(0, 0), "b") else "nach Abstand nicht einfügbar"


func test_jams_without_sink() -> String:
	var b := _system()
	_line(b, 2)
	var reject := func(_c: Vector2i, _d: Vector2i, _p: String) -> bool: return false
	for i in 200:
		b.insert(Vector2i(0, 0), "a")
		b.tick(0.1, reject)
	# Pro Zelle passen Stück bei t = 0, 0.5 und 1: höchstens 3 pro Zelle
	return "" if b.item_count() <= 6 and not b.can_insert(Vector2i(0, 0)) else "staut nicht: %d" % b.item_count()


func test_throughput_same_for_short_and_long() -> String:
	var rates: Array[int] = []
	for n in [2, 12]:
		var b := _system()
		_line(b, n)
		var count: Array[int] = [0]
		var sink := func(_c: Vector2i, _d: Vector2i, _p: String) -> bool:
			count[0] += 1
			return true
		for i in 1200:  # 120 s, Band immer voll beladen
			b.insert(Vector2i(0, 0), "a")
			b.tick(0.1, sink)
		rates.append(count[0])
	# Nach dem Anlaufen liefern beide gleich viel; der Unterschied ist nur die Anlaufzeit.
	var startup: int = int(12.0 / SPEED * SPEED / SPACING) + 2
	return "" if absi(rates[0] - rates[1]) <= startup else "Durchsatz hängt von Länge ab: %s" % [rates]


## Verteiler: Ware wird abwechselnd auf beide angeschlossenen Bänder verteilt.
func test_splitter_alternates_outputs() -> String:
	var b := BeltSystem.new()
	b.set_belt(Vector2i(-1, 0), Vector2i(1, 0))  # Zubringer
	b.set_splitter(Vector2i(0, 0), Vector2i(1, 0))
	b.set_belt(Vector2i(1, 0), Vector2i(1, 0))  # vorne
	b.set_belt(Vector2i(0, -1), Vector2i(0, -1))  # links (Norden)
	var counts: Dictionary = {}
	var sink := func(target: Vector2i, _d: Vector2i, _p: String) -> bool:
		counts[target] = int(counts.get(target, 0)) + 1
		return true
	for i in 600:  # 60 s
		b.insert(Vector2i(-1, 0), "kohle")
		b.tick(0.1, sink)
	var front: int = int(counts.get(Vector2i(2, 0), 0))
	var left: int = int(counts.get(Vector2i(0, -2), 0))
	if front < 10 or left < 10:
		return "beide Ausgänge sollten Ware bekommen (vorne %d, links %d)" % [front, left]
	return "" if absi(front - left) <= 1 else "ungleich verteilt: vorne %d, links %d" % [front, left]


func test_splitter_uses_free_output_when_other_is_blocked() -> String:
	var b := BeltSystem.new()
	b.set_belt(Vector2i(-1, 0), Vector2i(1, 0))
	b.set_splitter(Vector2i(0, 0), Vector2i(1, 0))
	b.set_belt(Vector2i(1, 0), Vector2i(1, 0))  # vorne: Ende nimmt nichts an -> staut
	b.set_belt(Vector2i(0, 1), Vector2i(0, 1))  # rechts (Süden): nimmt an
	var to_right: Array[int] = [0]
	var sink := func(target: Vector2i, _d: Vector2i, _p: String) -> bool:
		if target == Vector2i(0, 2):
			to_right[0] += 1
			return true
		return false
	for i in 600:
		b.insert(Vector2i(-1, 0), "kohle")
		b.tick(0.1, sink)
	# Ohne Stau-Umgehung kämen höchstens ein paar Stück rechts an.
	return "" if to_right[0] > 50 else "nur %d Stück rechts trotz Stau vorne" % to_right[0]


func test_splitter_never_sends_back() -> String:
	var b := BeltSystem.new()
	b.set_belt(Vector2i(-1, 0), Vector2i(1, 0))
	b.set_splitter(Vector2i(0, 0), Vector2i(1, 0))
	for o: Vector2i in b.splitter_outputs(Vector2i(0, 0)):
		if o == Vector2i(-1, 0):
			return "Verteiler gibt nach hinten aus"
	return "" if b.splitter_outputs(Vector2i(0, 0)).size() == 3 else "sollte 3 Ausgänge haben"


func test_splitter_decides_in_the_middle() -> String:
	var b := BeltSystem.new()
	b.set_splitter(Vector2i(0, 0), Vector2i(1, 0))
	b.set_belt(Vector2i(0, -1), Vector2i(0, -1))  # nur links ein Band
	b.insert(Vector2i(0, 0), "kohle")
	for i in 4:  # 0.4 s bei 1.5 Zellen/s -> t = 0.6
		b.tick(0.1, Callable())
	var it: Dictionary = b.cells[Vector2i(0, 0)]["items"][0]
	if not it.has("o"):
		return "nach der Mitte sollte der Ausgang feststehen"
	return "" if it["o"] == Vector2i(0, -1) else "sollte zum freien Band links abbiegen, war %s" % it["o"]


func test_feeders_lists_side_belts_and_splitter_outputs() -> String:
	var b := _system()
	_line(b, 3)  # (0,0) -> (2,0) nach Osten
	b.set_belt(Vector2i(1, 1), Vector2i(0, -1))  # mündet von unten in (1,0)
	var f: Array[Vector2i] = b.feeders(Vector2i(1, 0))
	if f.size() != 2 or not f.has(Vector2i(1, 0)) or not f.has(Vector2i(0, -1)):
		return "Zubringer von hinten und von der Seite erwartet: %s" % [f]
	b.set_splitter(Vector2i(5, 0), Vector2i(1, 0))
	b.set_belt(Vector2i(5, 1), Vector2i(0, 1))  # Seitenausgang nach unten
	if b.feeders(Vector2i(5, 1)) != [Vector2i(0, 1)]:
		return "Verteiler-Seitenausgang nicht als Zubringer erkannt"
	return "" if b.feeders(Vector2i(0, 0)).is_empty() else "Bandanfang hat keinen Zubringer"
