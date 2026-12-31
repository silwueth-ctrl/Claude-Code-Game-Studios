## Dunkler Boden mit Rasterlinien. Jede fünfte Linie ist etwas heller,
## damit man Abstände (10 m) auf einen Blick abzählen kann.
class_name GridFloor
extends Node3D

## Kantenlänge einer Zelle in Metern.
@export var cell_size: float = 2.0
## Zellen pro Seite; das Raster ist um (0, 0) zentriert.
@export var cells_per_side: int = 100
## Zellen in z-Richtung, falls das Raster nicht quadratisch ist (-1 = wie cells_per_side).
@export var cells_z: int = -1
## Farbe des Bodens.
@export var floor_color: Color = Color(0.20, 0.21, 0.23)
## Farbe der normalen Rasterlinien.
@export var line_color: Color = Color(0.30, 0.32, 0.35)
## Farbe jeder fünften Linie.
@export var major_line_color: Color = Color(0.42, 0.45, 0.50)
## Ob der Boden gezeichnet wird (false = nur Linien, z. B. auf einem Grundstück).
@export var show_floor: bool = true
## Höhe der Linien über dem Ursprung in Metern.
@export var line_height: float = 0.01


func _ready() -> void:
	var size_m: float = cell_size * cells_per_side
	if show_floor:
		_add_floor(size_m)

	var lines := MeshInstance3D.new()
	lines.mesh = build_line_mesh()
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lines)


func _add_floor(size_m: float) -> void:
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(size_m, size_m)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = floor_color
	floor_mat.roughness = 1.0
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	floor_node.material_override = floor_mat
	add_child(floor_node)


## Baut alle Rasterlinien als ein einziges Linien-Mesh (ein Draw-Call).
func build_line_mesh() -> ArrayMesh:
	var nx: int = cells_per_side
	var nz: int = cells_z if cells_z > 0 else cells_per_side
	var hx: float = cell_size * nx * 0.5
	var hz: float = cell_size * nz * 0.5
	var y: float = line_height  # knapp über der Fläche, damit die Linien nicht flackern
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	for i in range(nx + 1):
		var x: float = -hx + i * cell_size
		var c: Color = major_line_color if i % 5 == 0 else line_color
		verts.append_array([Vector3(x, y, -hz), Vector3(x, y, hz)])
		colors.append_array([c, c])
	for j in range(nz + 1):
		var z: float = -hz + j * cell_size
		var c: Color = major_line_color if j % 5 == 0 else line_color
		verts.append_array([Vector3(-hx, y, z), Vector3(hx, y, z)])
		colors.append_array([c, c])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mesh.surface_set_material(0, mat)
	return mesh
