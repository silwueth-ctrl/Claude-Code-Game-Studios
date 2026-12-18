class_name ZoomLod
extends RefCounted
## Zoom levels of the region (concept: zoom/LOD system). Zoom is one
## continuous value; the map and a factory's inside are the two ends and
## the game switches between them by zooming, not by a button. Pure
## functions, so they can be tested without a scene.

## Camera distance of the whole-map view (metres).
const MAP_DISTANCE := 420.0
## Zooming in below this share of the factory view distance enters the factory.
const ENTER_FACTOR := 1.7
## Zooming out above this share of the factory view distance leaves it.
const LEAVE_FACTOR := 2.4
## Labels on the map fade out between these camera distances.
const LABEL_FADE_FAR := 700.0
const LABEL_FADE_NEAR := 1100.0


## Distance the camera has when a factory fills the view.
static func plot_view_distance(plot_size_cells: int, cell: float) -> float:
	return float(plot_size_cells) * cell * 1.35


## Distance below which zooming in over a factory enters it. Stays below the
## map distance so the map itself never flips straight into a factory.
static func enter_distance(view_dist: float) -> float:
	return minf(view_dist * ENTER_FACTOR, MAP_DISTANCE * 0.6)


## Distance above which zooming out of a factory returns to the map.
static func leave_distance(view_dist: float) -> float:
	return maxf(view_dist * LEAVE_FACTOR, enter_distance(view_dist) * 1.2)


## 0 = whole map, 1 = standing in the factory, for a camera [param dist].
static func level(dist: float, view_dist: float) -> float:
	var far := log(MAP_DISTANCE)
	var near := log(maxf(view_dist, 1.0))
	if far <= near:
		return 1.0
	return clampf((far - log(maxf(dist, 1.0))) / (far - near), 0.0, 1.0)


## Opacity of map labels: 1 while close, fades to 0 when far away.
static func label_alpha(dist: float) -> float:
	return clampf(1.0 - (dist - LABEL_FADE_FAR) / (LABEL_FADE_NEAR - LABEL_FADE_FAR), 0.0, 1.0)


## The plot whose floor cells contain world point [param p], or null.
static func plot_at(world: WorldSim, p: Vector3, cell: float) -> FactoryPlot:
	var c := Vector2i(floori(p.x / cell), floori(p.z / cell))
	for pl: FactoryPlot in world.plots:
		var r := Rect2i(pl.origin, pl.ground().size)
		if r.has_point(c):
			return pl
	return null
