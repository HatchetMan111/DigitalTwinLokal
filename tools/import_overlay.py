#!/usr/bin/env python3
"""Overlay-Quellen (GeoJSON/Shapefile) → engine/godot/data/overlays/*.json

Unterstützte Eingaben:
  --geojson DATEI        GeoJSON (WGS84) – z. B. Flurstücke, Zoning
  --shapefile DATEI      .shp (beliebige CRS, via pyproj/GDAL falls installiert)
  --name NAME            Layername (Default aus Dateiname)
  --label TEXT           Anzeigename (Default: Name)
  --color #rrggbb        Farbe (Default je Layer-Typ)
  --alpha 0.0–1.0        Deckkraft (Default 0.35)
  --clip w,s,e,n         auf Dorf-Bbox zuschneiden (Pflicht für Performance)

Beispiele:
  python3 tools/import_overlay.py --geojson parcels.geojson --name parcels \\
      --label "Flurstücke" --color "#8d4a34"
  python3 tools/import_overlay.py --geojson zoning.geojson --name zoning \\
      --label "Zonierung" --color "#4a6b8d"
  python3 tools/import_overlay.py --geojson flood.geojson --name fema \\
      --label "FEMA-Überschwemmung" --color "#3f6f9f" --alpha 0.3

Hinweis: Shapefiles brauchen pyproj (pip install pyproj) oder vorher
`ogr2ogr -f GeoJSON out.geojson in.shp -t_srs EPSG:4326`.
"""
import argparse
import json
import os
import sys

DEFAULT_COLORS = {
    "parcels": "#8d4a34",
    "zoning": "#4a6b8d",
    "zoning_district": "#4a6b8d",
    "fema": "#3f6f9f",
    "flood": "#3f6f9f",
    "crash": "#b23b3b",
    "crashes": "#b23b3b",
}


def read_geojson(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def read_shapefile(path):
    try:
        import pyproj  # noqa: F401
    except ImportError:
        sys.exit("Shapefile: bitte 'pip install pyproj' oder vorher mit ogr2ogr "
                 "nach GeoJSON wandeln (siehe Doku im Script-Kopf).")
    try:
        from osgeo import ogr, osr  # type: ignore
    except ImportError:
        sys.exit("Shapefile: GDAL (osgeo) fehlt. Empfehlung: ogr2ogr -f GeoJSON "
                 "out.geojson in.shp -t_srs EPSG:4326")

    ds = ogr.Open(path)
    if ds is None:
        sys.exit("Shapefile nicht lesbar: " + path)
    layer = ds.GetLayer(0)
    src = layer.GetSpatialRef()
    dst = osr.SpatialReference()
    dst.ImportFromEPSG(4326)
    transform = None
    if src is not None:
        transform = osr.CoordinateTransformation(src, dst)

    feats = []
    for feat in layer:
        geom = feat.GetGeometryRef()
        if geom is None:
            continue
        if transform is not None:
            geom = geom.Clone()
            geom.Transform(transform)
        feats.append({
            "type": "Feature",
            "geometry": json.loads(geom.ExportToJson()),
            "properties": dict(feat.items()),
        })
    return {"type": "FeatureCollection", "features": feats}


def bbox_of(collection):
    xs, ys = [], []
    for f in collection.get("features", []):
        geom = f.get("geometry") or {}
        coords = geom.get("coordinates")
        if not coords:
            continue

        def walk(node):
            if isinstance(node, (list, tuple)):
                if len(node) == 2 and all(isinstance(v, (int, float)) for v in node):
                    xs.append(node[0])
                    ys.append(node[1])
                else:
                    for child in node:
                        walk(child)

        walk(coords)
    if not xs:
        return None
    return min(xs), min(ys), max(xs), max(ys)


def clip_features(collection, clip):
    """Einfacher Bbox-Filter auf Feature-Ebene (schnell, ohne Geometrie-Clipping)."""
    cw, cs, ce, cn = clip
    out = []
    for f in collection.get("features", []):
        bb = bbox_of({"features": [f]})
        if bb is None:
            continue
        w, s, e, n = bb
        if e < cw or w > ce or n < cs or s > cn:
            continue
        out.append(f)
    return {"type": "FeatureCollection", "features": out}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--geojson")
    ap.add_argument("--shapefile")
    ap.add_argument("--name", required=False)
    ap.add_argument("--label", default="")
    ap.add_argument("--color", default="")
    ap.add_argument("--alpha", type=float, default=0.35)
    ap.add_argument("--clip", help="w,s,e,n (Lon/Lat) – i. d. R. die Dorf-Bbox")
    ap.add_argument("--out", default="engine/godot/data/overlays")
    args = ap.parse_args()

    if bool(args.geojson) == bool(args.shapefile):
        sys.exit("Entweder --geojson oder --shapefile angeben (genau eines).")

    if args.geojson:
        collection = read_geojson(args.geojson)
        name = args.name or os.path.splitext(os.path.basename(args.geojson))[0]
    else:
        collection = read_shapefile(args.shapefile)
        name = args.name or os.path.splitext(os.path.basename(args.shapefile))[0]

    n_before = len(collection.get("features", []))
    if args.clip:
        w, s, e, n = [float(v) for v in args.clip.split(",")]
        collection = clip_features(collection, (w, s, e, n))

    color = args.color or DEFAULT_COLORS.get(name, "#8d4a34")
    payload = {
        "name": name,
        "label": args.label or name,
        "color": color,
        "alpha": args.alpha,
        "type": "FeatureCollection",
        "features": collection.get("features", []),
    }

    os.makedirs(args.out, exist_ok=True)
    out_path = os.path.join(args.out, name + ".json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))

    print("Overlay '%s' → %s" % (name, out_path))
    print("  Features: %d von %d (%s)" % (
        len(payload["features"]), n_before,
        "auf Bbox zugeschnitten" if args.clip else "ungefiltert"))


if __name__ == "__main__":
    main()
