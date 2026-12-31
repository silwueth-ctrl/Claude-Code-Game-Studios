"""Maschine riggen: Teile in Gruppen sortieren, Drehpunkt setzen, Animation bauen, normiert exportieren.
Aufruf: python rig.py src.glb dst.glb cfg.json
cfg: delete_boxes/delete_names, groups {Name: {"names":[...], "boxes":[[minx,miny,minz,maxx,maxy,maxz]]}},
pivot {Name:[x,y,z]}, anim {"action": "...", "frames": 61, "tracks": [{"obj","path":"rotation_euler"|"location","axis",keys:[[f,v],...]}]}
Koordinaten in Blender (z oben). Der Rest wird zum Gehaeuse."""
import bpy, sys, json, math, mathutils
src, dst, cfg = sys.argv[-3], sys.argv[-2], json.loads(open(sys.argv[-1]).read())
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.scene.render.fps = 30
bpy.ops.import_scene.gltf(filepath=src)
def center(o):
    ws = [o.matrix_world @ mathutils.Vector(c) for c in o.bound_box]
    return sum(ws, mathutils.Vector()) / 8
def inside(p, b): return all(b[i] <= p[i] <= b[i + 3] for i in range(3))
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
grp = {k: [] for k in cfg.get("groups", {})}; body = []; gone = 0
for o in meshes:
    c = center(o)
    if o.name in cfg.get("delete_names", []) or any(inside(c, b) for b in cfg.get("delete_boxes", [])):
        bpy.data.objects.remove(o); gone += 1; continue
    for k, g in cfg.get("groups", {}).items():
        if o.name in g.get("names", []) or any(inside(c, b) for b in g.get("boxes", [])):
            grp[k].append(o); break
    else:
        body.append(o)
def join(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = o.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return o
out = {"Gehaeuse": join(body, "Gehaeuse")}
for k, objs in grp.items():
    if objs: out[k] = join(objs, k)
for o in list(bpy.data.objects):
    if o.type != 'MESH': bpy.data.objects.remove(o)
for k, p in cfg.get("pivot", {}).items():
    if k in out:
        bpy.context.scene.cursor.location = p
        bpy.ops.object.select_all(action='DESELECT'); out[k].select_set(True)
        bpy.context.view_layer.objects.active = out[k]
        bpy.ops.object.origin_set(type='ORIGIN_CURSOR')
a = cfg.get("anim")
if a:
    for tr in a["tracks"]:
        o = out[tr["obj"]]
        o.rotation_mode = "XYZ"
        base = list(getattr(o, tr["path"]))
        for f, v in tr["keys"]:
            val = list(base); val[tr["axis"]] = base[tr["axis"]] + (math.radians(v) if tr["path"] == "rotation_euler" else v)
            setattr(o, tr["path"], val); o.keyframe_insert(tr["path"], index=tr["axis"], frame=f)
        setattr(o, tr["path"], base)
        o.animation_data.action.name = a["action"]
    bpy.context.scene.frame_start, bpy.context.scene.frame_end = 1, a["frames"]
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', export_animations=bool(a), export_animation_mode='ACTIONS')
print("RIG", {k: len(v.data.polygons) for k, v in out.items()}, "geloescht", gone)
