"""Erzeugt data/products.json und data/buildings.json aus der kanonischen Rezeptliste
(design/CONCEPT.md, "Vollständige Rezeptliste"). Mengen, Zeiten, Preise und Grössen sind
Platzhalter zum Ausprobieren. Bestehende Einträge mit Modellen/Werten werden übernommen.
Aufruf (im Projektordner): python3 tools/data/rezepte.py
"""
import json, re, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
DATA = os.path.join(ROOT, "data")

# Rohstoffe: (Name, Kategorie, flüssig, Einkaufspreis pro Stück)
RAW = [
    ("Eisenerz", "Bergbau", False, 2), ("Kupfererz", "Bergbau", False, 3), ("Bauxit", "Bergbau", False, 3),
    ("Lithium-Erz", "Bergbau", False, 5), ("Seltene-Erden-Erz", "Bergbau", False, 8),
    ("Golderz", "Bergbau", False, 12), ("Silbererz", "Bergbau", False, 8), ("Uran-Erz", "Bergbau", False, 15),
    ("Titan-Erz", "Bergbau", False, 10), ("Rohdiamanten", "Bergbau", False, 30), ("Kohle", "Bergbau", False, 1),
    ("Rohöl", "Energie", True, 3), ("Erdgas", "Energie", True, 2), ("Sand/Quarz", "Bergbau", False, 1),
    ("Kalkstein", "Bergbau", False, 1), ("Kalisalz", "Bergbau", False, 2), ("Schwefel", "Bergbau", False, 2),
    ("Ton", "Bergbau", False, 1), ("Rohwasser", "Energie", True, 1),
    ("Getreide", "Landwirtschaft", False, 1), ("Heilpflanzen", "Landwirtschaft", False, 4),
    ("Baumwolle", "Landwirtschaft", False, 2), ("Gemüse", "Landwirtschaft", False, 2),
    ("Naturkautschuk", "Landwirtschaft", False, 3), ("Kaffeebohnen", "Landwirtschaft", False, 4),
    ("Kakao", "Landwirtschaft", False, 4), ("Holz", "Forst", False, 2), ("Fisch", "Landwirtschaft", False, 3),
    ("Milch", "Landwirtschaft", True, 2), ("Wolle", "Landwirtschaft", False, 3), ("Trauben", "Landwirtschaft", False, 3),
    ("Zucker", "Landwirtschaft", False, 2),
]
LIQUID_EXTRA = {"Benzin/Diesel", "Ammoniak", "Schwefelsäure", "Trinkwasser"}

# (Stufe, Maschine, [Inputs], Output, Kategorie)
R = []
def add(stage, cat, lines):
    for line in lines.strip().splitlines():
        m, rest = [x.strip() for x in line.split("|")]
        ins, out = [x.strip() for x in rest.split("→")]
        R.append((stage, m, [i.strip() for i in ins.split(" + ")], out, cat))

add(1, "Metall", """
Hochofen | Eisenerz + Kohle → Eisen
Kupferschmelze | Kupfererz → Kupfer
Aluminiumhütte | Bauxit → Aluminium
Goldschmelze | Golderz → Gold
Silberschmelze | Silbererz → Silber""")
add(1, "Chemie", """
Lithium-Raffinerie | Lithium-Erz → Lithium
Seltene-Erden-Raffinerie | Seltene-Erden-Erz → Seltene Erden
Uran-Anreicherungsanlage | Uran-Erz → Angereichertes Uran
Raffinerie (Kraftstoff) | Rohöl → Benzin/Diesel
Raffinerie (Kunststoff) | Rohöl → Kunststoff-Granulat
Chemiewerk (Ammoniak) | Erdgas → Ammoniak
Chemiewerk (Schwefelsäure) | Schwefel → Schwefelsäure
Pflanzenextrakt-Fabrik | Heilpflanzen → Pflanzenextrakt
Wasseraufbereitungsanlage | Rohwasser → Trinkwasser""")
add(1, "Elektronik", "Silizium-Reiniger | Sand/Quarz → Silizium")
add(1, "Bau", """
Zementwerk | Kalkstein → Zement
Ziegelei | Ton → Ziegel
Fliesenfabrik | Ton → Fliesen""")
add(1, "Holz & Textil", """
Sägewerk-Verarbeitung | Holz → Schnittholz/Bretter
Zellstofffabrik | Holz → Zellstoff
Spinnerei | Baumwolle + Wolle → Garn""")
add(1, "Lebensmittel", """
Röstanlage | Kaffeebohnen → Geröstete Kaffeebohnen
Kakaopresse | Kakao → Kakaomasse
Mühle | Getreide → Mehl
Käserei | Milch → Käse""")
add(1, "Chemie", "Kautschuk-Vulkanisierer | Naturkautschuk → Gummi")
add(2, "Metall", """
Stahlwerk | Eisen + Kohle → Stahl
Kabelzieherei | Kupfer → Kupferkabel
Aluminiumwalzwerk | Aluminium → Aluminiumbleche
Feinkontakt-Fertiger | Gold → Feinkontakte
Schraubenpresse | Stahl → Schrauben
Blechwalzwerk | Stahl → Stahlbleche
Rohrwerk | Stahl → Stahlrohre
Werkzeugstahl-Härterei | Stahl → Werkzeugstahl
Diamantschleiferei | Rohdiamanten → Geschliffene Diamanten""")
add(2, "Elektronik", """
Lithium-Zellen-Fertiger | Lithium → Lithium-Zellen
Silizium-Veredler | Silizium → Gereinigtes Silizium
Display-/Sensor-Fertiger | Seltene Erden → Spezialkomponenten""")
add(2, "Bau", """
Glaswerk | Sand/Quarz → Glas
Betonmischer | Zement → Beton
Linsenschleiferei | Glas → Linsen""")
add(2, "Chemie", """
Düngerfabrik | Ammoniak + Schwefelsäure + Kalisalz → Kunstdünger
Pharma-Labor | Pflanzenextrakt + Ammoniak + Schwefelsäure → Pharmazeutische Wirkstoffe
Lackfabrik | Schwefelsäure → Schutzlack
Kunststoff-Spritzguss | Kunststoff-Granulat → Kunststoffteile
Glasfaser-Weberei | Sand/Quarz + Kunststoff-Granulat → Glasfaser
Dämmstoff-Fabrik | Kunststoff-Granulat → Isoliermaterial
Kunststoffverpackung-Presse | Kunststoff-Granulat → Kunststoffverpackung""")
add(2, "Holz & Textil", """
Weberei | Garn → Stoff
Papierfabrik | Zellstoff → Papier
Kartonfabrik | Papier → Kartonverpackung""")
add(2, "Lebensmittel", "Bäckerei | Mehl → Brot")
add(3, "Elektronik", """
Wafer-Schneider | Gereinigtes Silizium → Wafer
Akkupack-Montage | Lithium-Zellen → Akkupack
RAM-Fertiger | Wafer + Kupfer → RAM-Speicher
Netzteil-Fertiger | Kupferkabel + Kunststoffteile → Netzteil
Gehäusefertigung | Aluminiumbleche + Kunststoffteile → Gehäuse
Kamerafabrik | Linsen + Computerchip + Kunststoffteile → Kamera
Brillenmanufaktur | Linsen + Kunststoffteile → Brille""")
add(3, "Fahrzeuge", """
Reifenpresse | Gummi + Stahl → Reifen
Motorenwerk | Stahl + Aluminiumbleche + Kupferkabel → Motor
Getriebefabrik | Stahl + Aluminiumbleche → Getriebe
Elektromotorenwerk | Kupferkabel + Seltene Erden + Stahl → Elektromotor""")
add(3, "Energie", "Verbundwerkstoff-Presse | Glasfaser → Rotorblätter")
add(3, "Chemie", "Medikamenten-Fabrik | Pharmazeutische Wirkstoffe → Medikamente")
add(3, "Holz & Textil", """
Möbelfabrik | Schnittholz/Bretter + Stoff → Möbel
Konfektionsfabrik | Stoff → Kleidung""")
add(3, "Metall", "Schmuckmanufaktur | Gold + Silber + Geschliffene Diamanten → Schmuck")
add(3, "Lebensmittel", """
Fischverarbeitung | Fisch → Verarbeitete Meeresfrüchte
Kaffeerösterei | Geröstete Kaffeebohnen → Kaffee
Schokoladenfabrik | Kakaomasse → Schokolade""")
add(3, "Bau", "Fertighaus-Montage | Ziegel + Stahl + Isoliermaterial + Fliesen + Glas → Fertighaus-Modul")
add(4, "Elektronik", """
Chip-Fertigungsanlage | Wafer + Kupfer → Computerchip
Platinenbestücker | Computerchip → Platine""")
add(5, "Montage", """
Montageband (Auto) | Stahl + Motor + Getriebe + Kunststoffteile + Glas + Reifen → Auto
Montageband (Elektroauto) | Stahl + Aluminiumbleche + Glas + Reifen + Platine + Elektromotor + Akkupack + Kunststoffteile → Elektroauto
Montageband (Smartphone) | Computerchip + RAM-Speicher + Netzteil + Gehäuse + Spezialkomponenten + Akkupack + Glas → Smartphone
Montageband (PC) | Computerchip + RAM-Speicher + Netzteil + Gehäuse + Platine → PC
Montageband (Windkraftanlage) | Stahl + Beton + Rotorblätter + Kupferkabel + Spezialkomponenten → Windkraftanlage
Montageband (Flugzeug) | Aluminiumbleche + Stahl + Platine + Kupferkabel + Glas + Stoff + Kunststoffteile + Benzin/Diesel → Flugzeug
Montageband (Frachtschiff) | Stahl + Schutzlack + Benzin/Diesel + Platine + Kupferkabel + Glas → Frachtschiff
Kraftwerk-Montage (Kernkraftwerk) | Angereichertes Uran + Stahl + Beton → Kernkraftwerk
Kraftwerk-Montage (Gaskraftwerk) | Erdgas + Stahl → Gaskraftwerk""")

CAT_COLOR = {"Bergbau": "#8c8e92", "Metall": "#7f8a96", "Chemie": "#d8c35a", "Elektronik": "#5d8fc9",
             "Bau": "#c9b59a", "Holz & Textil": "#a98a6a", "Lebensmittel": "#7fb36a", "Fahrzeuge": "#c96a5d",
             "Energie": "#6ab3b0", "Montage": "#b07fc9", "Landwirtschaft": "#8fb35a", "Forst": "#6a8a4a"}
STAGE = {1: (3, [2, 2], 1500, 20), 2: (4, [2, 2], 2500, 30), 3: (6, [3, 3], 4000, 45), 4: (8, [3, 3], 6000, 60),
         5: (12, [4, 3], 10000, 100)}
# Mengen, die vom Standard (1) abweichen (bestehende, von Silu abgenommene Werte)
AMOUNTS = {("Hochofen", "Eisenerz"): 2}
KEEP_IDS = {"Hochofen": "hochofen", "Stahlwerk": "stahlwerk"}
UML = str.maketrans({"ä": "ae", "ö": "oe", "ü": "ue", "Ä": "ae", "Ö": "oe", "Ü": "ue", "ß": "ss"})


def _price(r, price, meta):
    stage, m, ins, out, cat = r
    cost = sum(price[i] * AMOUNTS.get((m, i), 1) for i in ins)
    price[out] = round(cost * 1.6 + stage * 2, 1)
    meta[out] = (slug(out), cat, out in LIQUID_EXTRA, stage)


def slug(name):
    s = name.translate(UML).lower()
    s = re.sub(r"[^a-z0-9]+", "_", s).strip("_")
    return s


def color_for(name):
    h = 0
    for ch in name:
        h = (h * 131 + ord(ch)) % 360
    import colorsys
    r, g, b = colorsys.hsv_to_rgb(h / 360.0, 0.45, 0.78)
    return "#%02x%02x%02x" % (int(r * 255), int(g * 255), int(b * 255))


def main():
    old_p = {p["id"]: p for p in json.load(open(os.path.join(DATA, "products.json"), encoding="utf-8"))["products"]}
    old_b = {b["id"]: b for b in json.load(open(os.path.join(DATA, "buildings.json"), encoding="utf-8"))["buildings"]}
    products, buildings = [], []
    price = {}
    meta = {}
    for name, cat, liquid, buy in RAW:
        pid = slug(name)
        price[name] = buy * 0.5
        meta[name] = (pid, cat, liquid, 0)
    todo = list(R)
    while todo:
        ready = [r for r in todo if all(i in price for i in r[2])]
        if not ready:
            sys.exit("Unbekannte Zutaten: %s" % [(r[1], [i for i in r[2] if i not in price]) for r in todo])
        for r in ready:
            todo.remove(r)
            _price(r, price, meta)

    def prod_entry(name):
        pid, cat, liquid, stage = meta[name]
        e = {"id": pid, "name": name, "color": color_for(name), "price": price[name], "category": cat,
             "stage": stage}
        if stage == 0:
            e["buy"] = [b for n, c, l, b in RAW if n == name][0]
        if liquid:
            e["liquid"] = True
        if pid in old_p:
            for k in ("color", "price", "buy", "model"):
                if k in old_p[pid]:
                    e[k] = old_p[pid][k]
        return e

    names = list(meta.keys())
    for n in names:
        products.append(prod_entry(n))
    for n in names:
        pid = meta[n][0]
        e = {"id": "palette_" + pid, "name": n + "-Palette", "color": products[names.index(n)]["color"],
             "price": round(price[n] * 10, 1), "category": "Paletten", "pallet": {"of": pid, "count": 10}}
        if meta[n][3] == 0:
            e["buy"] = products[names.index(n)].get("buy", 1) * 10
        old = old_p.get(e["id"])
        if old:
            for k in ("name", "color", "price", "buy", "model"):
                if k in old:
                    e[k] = old[k]
        products.append(e)

    # Logistik-Gebäude zuerst (bestehende Werte übernehmen)
    for bid in ("entpacker", "palettierer", "dock_out"):
        b = dict(old_b[bid])
        b["category"] = "Logistik"
        buildings.append(b)
    buildings.append({"id": "spawnbox", "name": "Test-Quelle", "kind": "dock_in", "category": "Debug",
                      "debug": True, "size": [1, 1], "product": "eisenerz", "rate_per_min": 60, "buffer": 10,
                      "cost": 0, "upkeep_per_min": 0, "color": "#c95ad0"})
    buildings.append({"id": "versand", "name": "Versand-Dock", "kind": "link_out", "category": "Logistik",
                      "size": [2, 2], "edge": True, "buffer": 20, "cost": 400, "upkeep_per_min": 5,
                      "link_max_cells": 40, "model": "res://assets/models/abgabe.glb", "model_front": "-x",
                      "model_fill": 0.9})
    buildings.append({"id": "empfang", "name": "Empfangs-Dock", "kind": "link_in", "category": "Logistik",
                      "size": [2, 2], "edge": True, "buffer": 20, "cost": 400, "upkeep_per_min": 5,
                      "link_max_cells": 40, "model": "res://assets/models/spawner.glb", "model_front": "+x",
                      "model_fill": 0.9})
    buildings.append({"id": "fl_entpacker", "name": "Flüssig-Entpacker", "kind": "unpacker", "liquid": True,
                      "category": "Flüssigkeiten", "cost": 900, "upkeep_per_min": 10, "size": [2, 2], "seconds": 2,
                      "buffer": 2, "color": "#5f8fc4", "model": "res://assets/models/fl_entpacker.glb",
                      "model_front": "-z", "model_fill": 0.9})
    buildings.append({"id": "fl_palettierer", "name": "Flüssig-Palettierer", "kind": "palletizer", "liquid": True,
                      "category": "Flüssigkeiten", "cost": 900, "upkeep_per_min": 10, "size": [2, 2], "seconds": 2,
                      "buffer": 2, "color": "#7fb0d8", "model": "res://assets/models/fl_palettierer.glb",
                      "model_front": "+x", "model_fill": 0.9})
    buildings.append({"id": "regal", "name": "Palettenregal", "kind": "rack", "category": "Lager",
                      "size": [3, 1], "places": 12, "slot_heights": [0.12, 1.22, 2.32, 3.42], "cost": 300, "upkeep_per_min": 1,
                      "color": "#3f6fb0"})
    spawn_tpl = old_b["dock_in"]
    for name, cat, liquid, buy in RAW:
        pid = slug(name)
        bid = {"eisenerz": "dock_in", "kohle": "dock_in_kohle"}.get(pid, "spawner_" + pid)
        b = dict(old_b.get(bid, spawn_tpl))
        b.update({"id": bid, "name": "Spawner " + name, "kind": "dock_in", "product": "palette_" + pid,
                  "category": "Rohstoffe"})
        buildings.append(b)
    for stage, m, ins, out, cat in R:
        secs, size, cost, upkeep = STAGE[stage]
        bid = KEEP_IDS.get(m, slug(m))
        b = {"id": bid, "name": m, "kind": "machine", "category": cat, "stage": stage, "cost": cost,
             "upkeep_per_min": upkeep, "size": size,
             "recipe": {"in": {meta[i][0]: AMOUNTS.get((m, i), 1) for i in ins}, "out": {meta[out][0]: 1},
                        "seconds": secs},
             "buffer": 10, "color": CAT_COLOR[cat], "chimneys": 1 if stage < 3 else 2}
        if bid in old_b:
            old = old_b[bid]
            for k in ("cost", "upkeep_per_min", "size", "recipe", "buffer", "color", "chimneys", "model",
                      "model_front", "model_anim", "model_fill", "model_slot"):
                if k in old:
                    b[k] = old[k]
        buildings.append(b)

    pinfo = json.load(open(os.path.join(DATA, "products.json"), encoding="utf-8"))["_info"]
    binfo = json.load(open(os.path.join(DATA, "buildings.json"), encoding="utf-8"))["_info"]
    if "category =" not in pinfo:
        pinfo += " category = Gruppe im Baumenü/Übersicht, stage = Verarbeitungsstufe (0 = Rohstoff, 5 = Endprodukt), liquid = Flüssigkeit (später über Rohrleitungen). Erzeugt mit tools/data/rezepte.py."
    if "category =" not in binfo:
        binfo += " link_out/link_in = Versand-/Empfangs-Dock: koppelt zwei Fabriken direkt (nächstes freies Gegenstück auf einem anderen Grundstück bis link_max_cells Zellen). category = Gruppe im Baumenü, stage = Verarbeitungsstufe. Erzeugt mit tools/data/rezepte.py aus der Rezeptliste im Konzept."
    if "liquid = true" not in binfo:
        binfo += " liquid = true bei unpacker/palletizer: nur Flüssigkeits-Paletten, Flüssigkeit kommt aus dem bzw. geht ins Rohr (an jeder Seite)."
    if "rack =" not in binfo:
        binfo += " rack = Palettenregal: places Palettenplätze, beliebig gemischt, nur Stapler stellen ein und holen ab."
    if "link_out/" not in binfo:
        binfo += " link_out/link_in = Versand-/Empfangs-Dock: koppelt zwei Fabriken direkt (nächstes freies Gegenstück auf einem anderen Grundstück bis link_max_cells Zellen)."
    write(os.path.join(DATA, "products.json"), "products", pinfo, products)
    write(os.path.join(DATA, "buildings.json"), "buildings", binfo, buildings)
    print("Produkte:", len(products), "Gebäude:", len(buildings))


def write(path, key, info, items):
    lines = ["{", '\t"_info": %s,' % json.dumps(info, ensure_ascii=False), '\t"%s": [' % key]
    for i, it in enumerate(items):
        lines.append("\t\t" + json.dumps(it, ensure_ascii=False) + ("," if i + 1 < len(items) else ""))
    lines += ["\t]", "}", ""]
    open(path, "w", encoding="utf-8").write("\n".join(lines))


if __name__ == "__main__":
    main()
