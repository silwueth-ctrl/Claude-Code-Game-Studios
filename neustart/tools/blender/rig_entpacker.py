"""Entpacker: Wiege (Teile 3,4,5) lösen und Animation 'kippen' bauen."""
import bpy, sys, math
src, dst = sys.argv[-2], sys.argv[-1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
scene = bpy.context.scene
scene.render.fps = 30
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
cradle_names = {"tripo_part_3", "tripo_part_4", "tripo_part_5"}
def join(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name; o.data.name = name
    return o
body_parts = [o for o in meshes if o.name not in cradle_names]
cradle_parts = [o for o in meshes if o.name in cradle_names]
body = join(body_parts, "Gehaeuse")
cradle = join(cradle_parts, "Wiege")
# leere Hilfsknoten entfernen
for o in list(bpy.data.objects):
    if o.type != 'MESH': bpy.data.objects.remove(o)
# Drehpunkt an die vordere Unterkante der Wiege
hinge = (0.35, 0.0, -0.19)
scene.cursor.location = hinge
bpy.ops.object.select_all(action='DESELECT')
cradle.select_set(True); bpy.context.view_layer.objects.active = cradle
bpy.ops.object.origin_set(type='ORIGIN_CURSOR')
for o in (body, cradle):
    bpy.ops.object.select_all(action='DESELECT'); o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
# Animation: 0 s gerade, 0.7 s gekippt, 1.3 s halten, 2.0 s zurück
cradle.rotation_mode = 'XYZ'
cradle.animation_data_create()
act = bpy.data.actions.new("kippen")
cradle.animation_data.action = act
for frame, deg in ((1, 0), (21, 35), (40, 35), (61, 0)):
    cradle.rotation_euler = (0, math.radians(deg), 0)
    cradle.keyframe_insert("rotation_euler", frame=frame)
scene.frame_start, scene.frame_end = 1, 61
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', export_animations=True,
    export_animation_mode='ACTIONS', export_yup=True)
print("OK", body.name, len(body.data.polygons), cradle.name, len(cradle.data.polygons))
