## Reine Logik: welche Rasterzellen von welchem Grundstück belegt sind.
## Keine Darstellung, damit sie ohne Szene testbar ist.
class_name PlotGrid
extends RefCounted

## Erlaubter Bereich in Zellen (Testareal).
var area: Rect2i
## Platzierte Grundstücke: id -> Rect2i in Zellen.
var _plots: Dictionary = {}
var _next_id: int = 1


func _init(area_rect: Rect2i) -> void:
	area = area_rect


## true, wenn das Rechteck ganz im Testareal liegt und kein anderes Grundstück berührt.
func can_place(rect: Rect2i) -> bool:
	if not area.encloses(rect):
		return false
	for other: Rect2i in _plots.values():
		if other.intersects(rect):
			return false
	return true


## Rechteck (in Zellen), das zwei Eckzellen einschliesst, egal in welche Richtung gezogen wurde.
static func rect_from_cells(a: Vector2i, b: Vector2i) -> Rect2i:
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
	return Rect2i(lo, hi - lo + Vector2i.ONE)


## Platziert ein Grundstück und gibt seine id zurück, oder -1 wenn es nicht passt.
func place(rect: Rect2i) -> int:
	if not can_place(rect):
		return -1
	var id: int = _next_id
	_next_id += 1
	_plots[id] = rect
	return id


## id des Grundstücks auf dieser Zelle, oder -1.
func plot_at(cell: Vector2i) -> int:
	for id: int in _plots:
		if (_plots[id] as Rect2i).has_point(cell):
			return id
	return -1


## Entfernt ein Grundstück. Gibt false zurück, wenn es die id nicht gibt.
func remove(id: int) -> bool:
	return _plots.erase(id)


## Rechteck eines Grundstücks (leer, wenn es die id nicht gibt).
func get_rect(id: int) -> Rect2i:
	return _plots.get(id, Rect2i())


## ids aller Grundstücke.
func ids() -> Array:
	return _plots.keys()


## Anzahl platzierter Grundstücke.
func count() -> int:
	return _plots.size()
