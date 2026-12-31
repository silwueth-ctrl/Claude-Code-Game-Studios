## Tests für Blaupausen: aufnehmen, verschieben, Preis.
extends RefCounted


func test_capture_and_place_shifted() -> String:
	var bg := BuildingGrid.new()
	var belts := BeltSystem.new()
	var fs := ForkliftSystem.new()
	var ps := PipeSystem.new()
	var plot := Rect2i(10, 20, 12, 8)
	var id: int = bg.add("hochofen", Rect2i(14, 22, 3, 3), 1, Vector2i(1, 0))
	bg.set_tier(id, 2)
	bg.add("hochofen", Rect2i(40, 40, 3, 3), 2, Vector2i(1, 0))  # anderes Grundstück: nicht dabei
	belts.set_belt(Vector2i(17, 22), Vector2i(1, 0))
	belts.set_splitter(Vector2i(18, 22), Vector2i(1, 0))
	fs.set_track(Vector2i(11, 27))
	fs.add_forklift(Vector2i(11, 27))
	ps.set_pipe(Vector2i(13, 21))
	var bp: Dictionary = Blueprint.capture("Test", plot, bg, 1, belts, fs, ps)
	bp = JSON.parse_string(JSON.stringify(bp))  # wie aus der Datei
	var w: Dictionary = Blueprint.at(bp, Vector2i(-5, 0))
	if w["plot"] != Rect2i(-5, 0, 12, 8) or (w["buildings"] as Array).size() != 1:
		return "Grundstück oder Gebäude falsch"
	var b: Dictionary = w["buildings"][0]
	if b["rect"] != Rect2i(-1, 2, 3, 3) or b["tier"] != 2 or b["dir"] != Vector2i(1, 0):
		return "Gebäude falsch verschoben: %s" % b
	if (w["belts"] as Array).size() != 2 or not (w["belts"][1]["split"] or w["belts"][0]["split"]):
		return "Bänder oder Verteiler fehlen"
	if w["tracks"] != [Vector2i(-4, 7)] or w["forklifts"] != [Vector2i(-4, 7)] or w["pipes"] != [Vector2i(-2, 1)]:
		return "Wege, Stapler oder Rohre falsch"
	return ""


func test_cost_counts_everything() -> String:
	var data := DataRegistry.new()
	data.buildings = {"ofen": {"cost": 100.0}}
	var eco := Economy.new()
	eco.setup('{"plot_cost_per_cell": 1, "belt_cost": 10, "splitter_cost": 50}', null)
	var bp: Dictionary = {"size": [4, 5], "buildings": [{"type": "ofen", "rect": [0, 0, 2, 2], "dir": [1, 0], "tier": 2}],
			"belts": [{"cell": [3, 0], "dir": [1, 0], "split": false}, {"cell": [3, 1], "dir": [1, 0], "split": true}],
			"tracks": [[0, 4]], "forklifts": [[0, 4]], "pipes": [[1, 4], [2, 4]]}
	var c: float = Blueprint.cost(bp, data, eco, func(t: int) -> float: return 1.5 if t == 2 else 1.0, 4.0, 800.0, 12.0)
	# Land 20 + Ofen 150 + Band 10 + Verteiler 50 + Weg 4 + Stapler 800 + Rohre 24
	return "" if is_equal_approx(c, 1058.0) else "Preis falsch: %s" % c
