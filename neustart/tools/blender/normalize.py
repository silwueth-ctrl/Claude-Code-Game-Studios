"""Ware oder Palette normieren: Mitte unten im Ursprung, Grundfläche auf FOOT m (längste Seite)."""
import bpy, sys, mathutils
src, dst, foot = sys.argv[-3], sys.argv[-2], float(sys.argv[-1])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
bpy.ops.object.select_all(action='DESELECT')
for o in meshes: o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
if len(meshes) > 1: bpy.ops.object.join()
o = bpy.context.view_layer.objects.active
for x in list(bpy.data.objects):
    if x != o: bpy.data.objects.remove(x)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
vs = [v.co for v in o.data.vertices]
mn = mathutils.Vector([min(v[i] for v in vs) for i in range(3)])
mx = mathutils.Vector([max(v[i] for v in vs) for i in range(3)])
s = foot / max(mx.x - mn.x, mx.y - mn.y)
c = mathutils.Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
for v in o.data.vertices: v.co = (v.co - c) * s
o.name = o.data.name = bpy.path.basename(dst).split('.')[0]
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB')
print("OK", o.name, round((mx.x-mn.x)*s,2), round((mx.y-mn.y)*s,2), round((mx.z-mn.z)*s,2))
