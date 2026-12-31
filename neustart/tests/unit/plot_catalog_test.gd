## Tests für PlotCatalog.
extends RefCounted


func test_reads_limits() -> String:
	var c := PlotCatalog.new()
	var ok: bool = c.load_text('{"min_cells":4,"max_cells":30}')
	return "" if ok and c.min_cells == 4 and c.max_cells == 30 else "Grenzen nicht gelesen"


func test_rejects_wrong_limits() -> String:
	var c := PlotCatalog.new()
	return "" if not c.load_text('{"min_cells":10,"max_cells":5}') else "min > max akzeptiert"


func test_size_ok_boundaries() -> String:
	var c := PlotCatalog.new()
	c.load_text('{"min_cells":4,"max_cells":30}')
	if not c.size_ok(Rect2i(0, 0, 4, 30)):
		return "4 x 30 sollte erlaubt sein"
	if c.size_ok(Rect2i(0, 0, 3, 10)):
		return "3 breit sollte zu klein sein"
	if c.size_ok(Rect2i(0, 0, 10, 31)):
		return "31 lang sollte zu gross sein"
	return ""


func test_real_data_file_loads() -> String:
	var c := PlotCatalog.new()
	return "" if c.load_file() else "data/plots.json lädt nicht"
