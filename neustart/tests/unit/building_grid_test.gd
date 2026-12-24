## Tests für BuildingGrid.
extends RefCounted

const PLOT := Rect2i(0, 0, 10, 6)


func test_edge_inward_each_side() -> String:
	if BuildingGrid.edge_inward(Rect2i(4, 0, 2, 2), PLOT) != Vector2i(0, 1):
		return "Nordrand falsch"
	if BuildingGrid.edge_inward(Rect2i(4, 4, 2, 2), PLOT) != Vector2i(0, -1):
		return "Südrand falsch"
	if BuildingGrid.edge_inward(Rect2i(0, 2, 2, 2), PLOT) != Vector2i(1, 0):
		return "Westrand falsch"
	if BuildingGrid.edge_inward(Rect2i(8, 2, 2, 2), PLOT) != Vector2i(-1, 0):
		return "Ostrand falsch"
	return ""


func test_edge_inward_middle_is_zero() -> String:
	return "" if BuildingGrid.edge_inward(Rect2i(4, 2, 2, 2), PLOT) == Vector2i.ZERO else "Mitte gilt als Rand"


func test_overlap_rejected_and_remove() -> String:
	var g := BuildingGrid.new()
	var id: int = g.add("dock_in", Rect2i(0, 0, 2, 2), 1, Vector2i(0, 1))
	if g.can_place(Rect2i(1, 0, 2, 2), PLOT):
		return "Überlappung erlaubt"
	if not g.can_place(Rect2i(2, 0, 2, 2), PLOT):
		return "Nachbar abgelehnt"
	if g.building_at(Vector2i(1, 1)) != id or g.ids_on_plot(1) != [id]:
		return "Gebäude nicht gefunden"
	return "" if g.remove(id) and g.count() == 0 else "Abriss ging nicht"


func test_outside_plot_rejected() -> String:
	return "" if not BuildingGrid.new().can_place(Rect2i(9, 0, 2, 2), PLOT) else "Über den Rand erlaubt"


func test_rotation_helpers() -> String:
	if BuildingGrid.dir_from_rotation(0) != Vector2i(0, 1) or BuildingGrid.dir_from_rotation(5) != Vector2i(-1, 0):
		return "Richtung aus Drehung falsch"
	if BuildingGrid.rotated_size(Vector2i(3, 2), 1) != Vector2i(2, 3):
		return "Grösse bei Drehung nicht getauscht"
	return "" if BuildingGrid.rotated_size(Vector2i(3, 2), 2) == Vector2i(3, 2) else "Grösse bei 180° falsch"
