## Tests für PlotGrid. Jede test_-Methode gibt "" bei Erfolg zurück, sonst eine Fehlermeldung.
extends RefCounted

const AREA := Rect2i(-50, -50, 100, 100)
const SIZE := Vector2i(10, 10)


func test_place_in_empty_area() -> String:
	var g := PlotGrid.new(AREA)
	return "" if g.place(Rect2i(Vector2i.ZERO, SIZE)) >= 0 and g.count() == 1 else "Platzieren ging nicht"


func test_overlap_is_rejected() -> String:
	var g := PlotGrid.new(AREA)
	g.place(Rect2i(Vector2i.ZERO, SIZE))
	return "" if g.place(Rect2i(Vector2i(9, 9), SIZE)) == -1 else "Überlappung wurde erlaubt"


func test_touching_neighbours_are_allowed() -> String:
	var g := PlotGrid.new(AREA)
	g.place(Rect2i(Vector2i.ZERO, SIZE))
	return "" if g.place(Rect2i(Vector2i(10, 0), SIZE)) >= 0 else "Direkter Nachbar wurde abgelehnt"


func test_outside_area_is_rejected() -> String:
	var g := PlotGrid.new(AREA)
	return "" if g.place(Rect2i(Vector2i(45, 0), SIZE)) == -1 else "Grundstück über den Rand erlaubt"


func test_plot_at_and_remove() -> String:
	var g := PlotGrid.new(AREA)
	var id: int = g.place(Rect2i(Vector2i.ZERO, SIZE))
	if g.plot_at(Vector2i(9, 9)) != id:
		return "plot_at findet das Grundstück nicht"
	if g.plot_at(Vector2i(10, 10)) != -1:
		return "plot_at meldet eine freie Zelle als belegt"
	if not g.remove(id) or g.count() != 0:
		return "Abreissen ging nicht"
	return "" if g.place(Rect2i(Vector2i.ZERO, SIZE)) >= 0 else "Nach Abriss nicht wieder bebaubar"


func test_rect_from_cells_any_direction() -> String:
	var expected := Rect2i(Vector2i(2, 3), Vector2i(5, 4))
	if PlotGrid.rect_from_cells(Vector2i(2, 3), Vector2i(6, 6)) != expected:
		return "von oben links falsch"
	if PlotGrid.rect_from_cells(Vector2i(6, 6), Vector2i(2, 3)) != expected:
		return "von unten rechts falsch"
	if PlotGrid.rect_from_cells(Vector2i(1, 1), Vector2i(1, 1)) != Rect2i(1, 1, 1, 1):
		return "einzelne Zelle falsch"
	return ""
