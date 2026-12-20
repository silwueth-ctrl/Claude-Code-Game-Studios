#!/usr/bin/env python3
"""Stil-Check fuer fertige .glb-Modelle (ohne Blender, nur Standardbibliothek).

Misst, was sich messen laesst: Grundflaeche, Bodenkontakt, Dreiecke, Zahl der
Farben, Anteil dunkler und farbiger Flaechen, Texturen. Ob ein Modell schoen ist,
entscheidet der Bildvergleich (SKILL.md), nicht dieses Skript.

    python check_style.py [--root SPIELORDNER] datei.glb ...
"""
import colorsys, json, os, struct, sys

LIMITS = {                 # Startwerte, mit dem Musterstueck nachstellen
    "tris_max": 40000,
    "colors_min": 4, "colors_max": 12,
    "dark_max": 0.30,      # Flaechenanteil mit Helligkeit (V) unter 0.30
    "accent_min": 0.15,    # Flaechenanteil mit kraeftiger Farbe
}
COMP = {5121: ("B", 1), 5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}
WIDTH = {"SCALAR": 1, "VEC3": 3}


def srgb(c):
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def read_glb(path):
    data = open(path, "rb").read()
    n = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + n])
    return gltf, data[20 + n + 8:]


def accessor(g, blob, i):
    a = g["accessors"][i]
    v = g["bufferViews"][a["bufferView"]]
    code, size = COMP[a["componentType"]]
    w = WIDTH[a["type"]]
    step = v.get("byteStride", w * size)
    start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    return [struct.unpack_from("<" + code * w, blob, start + k * step) for k in range(a["count"])]


def matrix(node):
    if "matrix" in node:
        m = node["matrix"]
        return [[m[c * 4 + r] for c in range(4)] for r in range(4)]
    x, y, z, w = node.get("rotation", [0, 0, 0, 1])
    s = node.get("scale", [1, 1, 1])
    t = node.get("translation", [0, 0, 0])
    r = [[1 - 2 * (y*y + z*z), 2 * (x*y - z*w), 2 * (x*z + y*w)],
         [2 * (x*y + z*w), 1 - 2 * (x*x + z*z), 2 * (y*z - x*w)],
         [2 * (x*z - y*w), 2 * (y*z + x*w), 1 - 2 * (x*x + y*y)]]
    return [[r[i][j] * s[j] for j in range(3)] + [t[i]] for i in range(3)] + [[0, 0, 0, 1]]


def mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def measure(path):
    g, blob = read_glb(path)
    lo, hi = [1e9] * 3, [-1e9] * 3
    area, tris = {}, 0
    identity = [[int(i == j) for j in range(4)] for i in range(4)]
    stack = [(n, identity) for n in g["scenes"][g.get("scene", 0)]["nodes"]]
    while stack:
        i, parent = stack.pop()
        node = g["nodes"][i]
        m = mul(parent, matrix(node))
        stack += [(c, m) for c in node.get("children", [])]
        if "mesh" not in node:
            continue
        for p in g["meshes"][node["mesh"]]["primitives"]:
            pts = [tuple(sum(m[r][k] * v[k] for k in range(3)) + m[r][3] for r in range(3))
                   for v in accessor(g, blob, p["attributes"]["POSITION"])]
            for q in pts:
                for k in range(3):
                    lo[k], hi[k] = min(lo[k], q[k]), max(hi[k], q[k])
            idx = [v[0] for v in accessor(g, blob, p["indices"])] if "indices" in p else range(len(pts))
            total = 0.0
            for t in range(0, len(idx) - 2, 3):
                a, b, c = (pts[idx[t + k]] for k in range(3))
                u = [b[k] - a[k] for k in range(3)]
                v = [c[k] - a[k] for k in range(3)]
                cr = (u[1]*v[2] - u[2]*v[1], u[2]*v[0] - u[0]*v[2], u[0]*v[1] - u[1]*v[0])
                total += sum(x * x for x in cr) ** 0.5 / 2
                tris += 1
            mat = g["materials"][p["material"]] if "material" in p else {}
            pbr = mat.get("pbrMetallicRoughness", {})
            rgb = tuple(round(srgb(c), 2) for c in pbr.get("baseColorFactor", [1, 1, 1, 1])[:3])
            area[rgb] = area.get(rgb, 0) + total
    whole = sum(area.values()) or 1
    hsv = {c: colorsys.rgb_to_hsv(*c) for c in area}
    return {
        "lo": lo, "hi": hi, "tris": tris, "colors": len(area),
        "dark": sum(a for c, a in area.items() if hsv[c][2] < 0.30) / whole,
        "accent": sum(a for c, a in area.items() if hsv[c][1] > 0.50 and hsv[c][2] > 0.45) / whole,
        "textures": len(g.get("images", [])),
    }


def judge(name, m, sizes):
    bad = []
    if m["tris"] > LIMITS["tris_max"]:
        bad.append("zu viele Dreiecke")
    if not LIMITS["colors_min"] <= m["colors"] <= LIMITS["colors_max"]:
        bad.append("Farbenzahl")
    if m["dark"] > LIMITS["dark_max"]:
        bad.append("zu dunkel")
    if m["accent"] < LIMITS["accent_min"]:
        bad.append("zu wenig Farbe")
    if m["textures"]:
        bad.append("hat Texturen")
    if abs(m["lo"][1]) > 0.02:
        bad.append("steht nicht auf dem Boden")
    if name in sizes:   # glTF ist Y-oben; "size" zaehlt Zellen zu 2 m
        for axis, cells in zip((0, 2), sizes[name]):
            if max(-m["lo"][axis], m["hi"][axis]) > cells + 0.01:
                bad.append("ragt aus der Grundflaeche")
                break
    return bad


def main():
    args = sys.argv[1:]
    root = "."
    if args[:1] == ["--root"]:
        root, args = args[1], args[2:]
    sizes = {}
    data = os.path.join(root, "assets", "data", "factory_machines.json")
    if os.path.exists(data):
        with open(data, encoding="utf-8") as f:
            sizes = {x["id"]: x["size"] for x in json.load(f)["machines"]}
    failed = 0
    for path in args:
        name = os.path.splitext(os.path.basename(path))[0]
        m = measure(path)
        bad = judge(name, m, sizes)
        failed += bool(bad)
        print("%-32s %6d Dreiecke %2d Farben  dunkel %3.0f%%  Farbe %3.0f%%  %s" % (
            name, m["tris"], m["colors"], m["dark"] * 100, m["accent"] * 100, ", ".join(bad) or "ok"))
    print("%d von %d fallen durch" % (failed, len(args)))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
