## Tests für Bandbrücken: Ware kreuzt ein anderes Band, ohne sich zu vermischen.
extends RefCounted


## Band A läuft von (0,2) nach +x über eine Brücke (Rampe 1, oben 2, Rampe 3) bis (5,2).
## Band B läuft bei x=2 von (2,0) nach +y bis (2,4) darunter durch.
func _crossing() -> BeltSystem:
	var b := BeltSystem.new()
	for y in 5:
		b.set_belt(Vector2i(2, y), Vector2i(0, 1))
	for x in [0, 4, 5]:
		b.set_belt(Vector2i(x, 2), Vector2i(1, 0))
	for x in [1, 2, 3]:
		b.set_bridge(Vector2i(x, 2), Vector2i(1, 0))
	return b


func test_items_cross_without_mixing() -> String:
	var b := _crossing()
	var got: Dictionary = {}  # Ziel-Zelle -> Produkte
	var sink := func(cell: Vector2i, _d: Vector2i, p: String) -> bool:
		var k: String = str(cell)
		got[k] = got.get(k, []) + [p]
		return true
	b.insert(Vector2i(0, 2), "erz")
	b.insert(Vector2i(2, 0), "kohle")
	for i in 400:
		b.tick(0.02, sink)
	if got.get(str(Vector2i(6, 2)), []) != ["erz"]:
		return "Erz kommt nicht über die Brücke: %s" % [got]
	if got.get(str(Vector2i(2, 5)), []) != ["kohle"]:
		return "Kohle kommt nicht unten durch: %s" % [got]
	return ""


func test_slopes_and_run() -> String:
	var b := _crossing()
	if b.bridge_slope(Vector2i(1, 2)) != 1 or b.bridge_slope(Vector2i(2, 2)) != 0 or b.bridge_slope(Vector2i(3, 2)) != -1:
		return "Rampen falsch erkannt"
	if b.bridge_run(Vector2i(3, 2)).size() != 3:
		return "Brücke nicht als Ganzes gefunden"
	if b.feeders(Vector2i(2, 2)).has(Vector2i(1, 0)):
		return "Die Brücke darf nicht als seitlicher Zubringer gelten"
	return ""
