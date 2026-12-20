## Tests für SaveGame: Spielstand hin und zurück.
extends RefCounted


func _sample() -> Dictionary:
	var plots := PlotGrid.new(Rect2i(-50, -50, 100, 100))
	plots.place(Rect2i(0, 0, 10, 6))
	var bg := BuildingGrid.new()
	bg.add("hochofen", Rect2i(3, 1, 3, 3), 1, Vector2i(1, 0))
	var belts := BeltSystem.new()
	belts.set_belt(Vector2i(2, 2), Vector2i(1, 0))
	belts.set_splitter(Vector2i(7, 2), Vector2i(1, 0))
	belts.insert(Vector2i(2, 2), "kohle")  # Ware unterwegs wird nicht gespeichert
	return SaveGame.to_dict(plots, bg, belts)


func test_round_trip_keeps_layout() -> String:
	var s: Dictionary = SaveGame.parse(JSON.stringify(_sample()))
	if s.is_empty():
		return "Spielstand liess sich nicht lesen"
	if s["plots"] != [Rect2i(0, 0, 10, 6)]:
		return "Grundstück falsch: %s" % [s["plots"]]
	var b: Dictionary = s["buildings"][0]
	if b["type"] != "hochofen" or b["rect"] != Rect2i(3, 1, 3, 3) or b["dir"] != Vector2i(1, 0):
		return "Gebäude falsch: %s" % b
	var splits: int = 0
	for e: Dictionary in s["belts"]:
		if e["split"]:
			splits += 1
			if e["cell"] != Vector2i(7, 2):
				return "Verteiler an falscher Stelle"
	return "" if s["belts"].size() == 2 and splits == 1 else "Bänder falsch: %s" % [s["belts"]]


func test_rejects_garbage() -> String:
	if not SaveGame.parse("").is_empty() or not SaveGame.parse("kein json").is_empty():
		return "Unsinn sollte abgelehnt werden"
	return "" if SaveGame.parse('{"version": 99}').is_empty() else "falsche Version sollte abgelehnt werden"


func test_skips_broken_entries() -> String:
	var s: Dictionary = SaveGame.parse('{"version":1,"plots":[[0,0,5,5],[1,2]],"buildings":[{"type":"x"}],"belts":[{"cell":[1,1],"dir":[1,0]}]}')
	if s["plots"].size() != 1 or not s["buildings"].is_empty():
		return "kaputte Einträge nicht übersprungen"
	return "" if s["belts"].size() == 1 and s["belts"][0]["split"] == false else "Band ohne split falsch"
