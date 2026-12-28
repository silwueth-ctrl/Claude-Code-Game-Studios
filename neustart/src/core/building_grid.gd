## Reine Logik: wo Gebäude auf den Grundstücken stehen.
class_name BuildingGrid
extends RefCounted

## id -> {"type": String, "rect": Rect2i, "plot": int, "dir": Vector2i}
## dir: bei Docks die Richtung ins Grundstück, bei Maschinen die Ausgangsseite.
var _items: Dictionary = {}
var _next_id: int = 1


## Richtung ins Grundstück hinein, wenn das Rechteck an einem Rand des Grundstücks liegt,
## sonst Vector2i.ZERO. Reihenfolge bei Ecken: Nord, Süd, West, Ost.
static func edge_inward(rect: Rect2i, plot: Rect2i) -> Vector2i:
	if not plot.encloses(rect):
		return Vector2i.ZERO
	if rect.position.y == plot.position.y:
		return Vector2i(0, 1)
	if rect.end.y == plot.end.y:
		return Vector2i(0, -1)
	if rect.position.x == plot.position.x:
		return Vector2i(1, 0)
	if rect.end.x == plot.end.x:
		return Vector2i(-1, 0)
	return Vector2i.ZERO


## Drehung 0..3 im Uhrzeigersinn als Richtung: 0 = Süd (+z), 1 = West, 2 = Nord, 3 = Ost.
static func dir_from_rotation(rotation: int) -> Vector2i:
	return [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0)][posmod(rotation, 4)]


## Grösse nach Drehung: bei Ost/West werden Breite und Tiefe getauscht.
static func rotated_size(size: Vector2i, rotation: int) -> Vector2i:
	return Vector2i(size.y, size.x) if posmod(rotation, 2) == 1 else size


## Zellen direkt ausserhalb des Rechtecks auf der Seite in Richtung dir (dort liegen Anschluss-Bänder).
static func side_cells(rect: Rect2i, dir: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if dir.y != 0:
		var y: int = rect.end.y if dir.y > 0 else rect.position.y - 1
		for x in range(rect.position.x, rect.end.x):
			out.append(Vector2i(x, y))
	else:
		var x: int = rect.end.x if dir.x > 0 else rect.position.x - 1
		for y in range(rect.position.y, rect.end.y):
			out.append(Vector2i(x, y))
	return out


## Alle Gebäude-ids.
func ids() -> Array:
	return _items.keys()


## true, wenn das Rechteck ganz im Grundstück liegt und kein anderes Gebäude berührt.
func can_place(rect: Rect2i, plot: Rect2i) -> bool:
	if not plot.encloses(rect):
		return false
	for it: Dictionary in _items.values():
		if (it["rect"] as Rect2i).intersects(rect):
			return false
	return true


## Fügt ein Gebäude hinzu und gibt seine id zurück.
func add(type_id: String, rect: Rect2i, plot_id: int, dir: Vector2i) -> int:
	var id: int = _next_id
	_next_id += 1
	_items[id] = {"type": type_id, "rect": rect, "plot": plot_id, "dir": dir, "tier": 1}
	return id


## Ausbaustufe eines Gebäudes (1 = Stufe I).
func tier(id: int) -> int:
	return int(_items.get(id, {}).get("tier", 1))


func set_tier(id: int, value: int) -> void:
	if _items.has(id):
		_items[id]["tier"] = maxi(value, 1)


## id des Gebäudes auf dieser Zelle, oder -1.
func building_at(cell: Vector2i) -> int:
	for id: int in _items:
		if (_items[id]["rect"] as Rect2i).has_point(cell):
			return id
	return -1


## Alle Gebäude-ids auf einem Grundstück.
func ids_on_plot(plot_id: int) -> Array[int]:
	var out: Array[int] = []
	for id: int in _items:
		if _items[id]["plot"] == plot_id:
			out.append(id)
	return out


## Daten eines Gebäudes (leeres Dictionary, wenn es die id nicht gibt).
func get_item(id: int) -> Dictionary:
	return _items.get(id, {})


## Entfernt ein Gebäude.
func remove(id: int) -> bool:
	return _items.erase(id)


## Anzahl Gebäude.
func count() -> int:
	return _items.size()
