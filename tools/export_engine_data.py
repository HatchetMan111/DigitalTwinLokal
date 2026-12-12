#!/usr/bin/env python3
"""web/data/*.js  ->  engine/godot/data/*.json + Kachel-Index

Die Web-Variante lädt ihre Daten als JS-Assignments (window.BUILDINGS=…).
Godot/GDScript kann das nicht parsen – dieses Tool schreibt äquivalente
JSON-Dateien und zusätzlich einen Tile-Index, mit dem die Godot-Engine
Gebiete beim Fliegen in Chunks nachlädt (Tile-Streaming).

Ausgabe:
  data/village.json      Titel, Bbox, Attribution, Radius, Fokus
  data/buildings.json    GeoJSON FeatureCollection (lon/lat)
  data/roads.json        Liste {t, p:[[lat,lon],…]}
  data/places.json       Liste {name, kind, lat, lon}
  data/lod2.json         LoD2 (optional, sonst weggelassen)
  data/tiles.json        {tile_m, cols, rows, tiles:[{id, bbox, counts}]}

Aufruf:
  python3 tools/export_engine_data.py --web web --out engine/godot/data
"""
import argparse
import json
import math
import os
import sys


def read_js_assignment(path, var):
    """JSON aus einer Datei der Form `window.VAR = {...};` lesen."""
    with open(path, encoding="utf-8") as f:
        txt = f.read().strip()
    if var not in txt:
        raise SystemExit("Variable %s fehlt in %s" % (var, path))
    payload = txt[txt.index("=") + 1:].strip().rstrip(";").strip()
    try:
        return json.loads(payload)
    except json.JSONDecodeError as e:
        raise SystemExit("JSON-Fehler in %s: %s" % (path, e))


def read_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def centroid(feature):
    """Grobe Mitte eines Features (Mittel der äußeren Ringpunkte)."""
    geom = feature.get("geometry") or {}
    if geom.get("type") == "Polygon":
        ring = (geom.get("coordinates") or [[]])[0]
    elif geom.get("type") == "MultiPolygon":
        rings = geom.get("coordinates") or []
        ring = rings[0][0] if rings else []
    else:
        ring = []
    if not ring:
        return None
    lon = sum(p[0] for p in ring) / len(ring)
    lat = sum(p[1] for p in ring) / len(ring)
    return lon, lat


def build_tile_index(buildings, roads, places, bbox, tile_m):
    w, s, e, n = bbox
    # Grad → Meter grob (equirektangular); Tile-Raster in Metern
    mid_lat = math.radians((s + n) / 2)
    m_per_deg_lat = 110_574.0
    m_per_deg_lon = 111_320.0 * math.cos(mid_lat)
    width_m = (e - w) * m_per_deg_lon
    height_m = (n - s) * m_per_deg_lat
    cols = max(1, int(math.ceil(width_m / tile_m)))
    rows = max(1, int(math.ceil(height_m / tile_m)))

    buckets = {}
    for i in range(cols * rows):
        buckets[i] = {"buildings": 0, "roads": 0, "places": 0}

    def cell_of(lon, lat):
        col = int((lon - w) / (e - w) * cols) if e > w else 0
        row = int((n - lat) / (n - s) * rows) if n > s else 0
        col = min(max(col, 0), cols - 1)
        row = min(max(row, 0), rows - 1)
        return row * cols + col

    for f in buildings:
        c = centroid(f)
        if c:
            buckets[cell_of(*c)]["buildings"] += 1
    for rd in roads:
        pts = rd.get("p") or []
        if pts:
            mid = pts[len(pts) // 2]
            buckets[cell_of(mid[1], mid[0])]["roads"] += 1
    for pl in places:
        buckets[cell_of(pl["lon"], pl["lat"])]["places"] += 1

    tiles = []
    for idx in range(cols * rows):
        row, col = divmod(idx, cols)
        tw = w + (e - w) * col / cols
        te = w + (e - w) * (col + 1) / cols
        tn = n - (n - s) * row / rows
        ts = n - (n - s) * (row + 1) / rows
        tiles.append({
            "id": idx,
            "row": row, "col": col,
            "bbox": [tw, ts, te, tn],
            "counts": buckets[idx],
        })
    return {"tile_m": tile_m, "cols": cols, "rows": rows, "tiles": tiles}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--web", default="web", help="Verzeichnis mit data/ (Web-Variante)")
    ap.add_argument("--out", default="engine/godot/data")
    ap.add_argument("--tile-m", type=float, default=400.0,
                    help="Kachelgröße in Metern für den Streaming-Index (Default: 400)")
    args = ap.parse_args()

    src = os.path.join(args.web, "data")
    meta = read_json(os.path.join(src, "scene", "meta.json"))
    bbox = [meta["w"], meta["s"], meta["e"], meta["n"]]

    buildings = read_js_assignment(os.path.join(src, "buildings.js"), "BUILDINGS")
    roads = read_js_assignment(os.path.join(src, "roads.js"), "ROADS")
    places = read_js_assignment(os.path.join(src, "places.js"), "PLACES")

    feats = buildings.get("features", []) if isinstance(buildings, dict) else []
    roads = roads if isinstance(roads, list) else []
    places = places if isinstance(places, list) else []

    os.makedirs(args.out, exist_ok=True)

    village = {
        "title": meta.get("title", ""),
        "subtitle": meta.get("subtitle", ""),
        "eyebrow": meta.get("eyebrow", ""),
        "attribution": meta.get("attribution", ""),
        "bbox": bbox,
        "img": meta.get("img"),
        "focus": meta.get("focus"),
        "grid": meta.get("grid", 192),
    }
    with open(os.path.join(args.out, "village.json"), "w", encoding="utf-8") as f:
        json.dump(village, f, ensure_ascii=False, indent=1)

    with open(os.path.join(args.out, "buildings.json"), "w", encoding="utf-8") as f:
        json.dump(buildings, f, ensure_ascii=False, separators=(",", ":"))

    with open(os.path.join(args.out, "roads.json"), "w", encoding="utf-8") as f:
        json.dump(roads, f, ensure_ascii=False, separators=(",", ":"))

    with open(os.path.join(args.out, "places.json"), "w", encoding="utf-8") as f:
        json.dump(places, f, ensure_ascii=False, separators=(",", ":"))

    lod2_path = os.path.join(src, "lod2.js")
    if os.path.exists(lod2_path):
        try:
            lod2 = read_js_assignment(lod2_path, "LOD2")
            if lod2.get("b"):
                with open(os.path.join(args.out, "lod2.json"), "w", encoding="utf-8") as f:
                    json.dump(lod2, f, ensure_ascii=False, separators=(",", ":"))
            else:
                print("LoD2 ist ein leerer Stub – keine lod2.json geschrieben")
        except SystemExit as e:
            print("WARNUNG: LoD2 nicht lesbar: %s" % e)

    tiles = build_tile_index(feats, roads, places, bbox, args.tile_m)
    with open(os.path.join(args.out, "tiles.json"), "w", encoding="utf-8") as f:
        json.dump(tiles, f, ensure_ascii=False, indent=1)

    # Szene-Assets 1:1 mitkopieren: echte Satellitendaten (ortho.jpg, bevorzugt),
    # gemaltes ground.jpg (Fallback) und das Höhenraster height.json.
    import shutil
    scene_src = os.path.join(src, "scene")
    for asset in ("ortho.jpg", "ground.jpg", "height.json"):
        p = os.path.join(scene_src, asset)
        if os.path.exists(p):
            shutil.copy2(p, os.path.join(args.out, asset))
            print("  Asset kopiert: %s" % asset)

    print("Engine-Daten geschrieben nach %s" % args.out)
    print("  Gebäude: %d | Straßen: %d | Orte: %d" % (len(feats), len(roads), len(places)))
    print("  Tile-Index: %d × %d = %d Kacheln à %.0f m"
          % (tiles["cols"], tiles["rows"], len(tiles["tiles"]), args.tile_m))


if __name__ == "__main__":
    main()
