# Godot-Engine (optional)

Alternative 3D-Engine zu `web/` (Three.js) – **gleiche Daten, mehr Leistung**:

- **Tile-Streaming**: Die Welt wird in Kacheln (Default 400 m) geteilt; beim
  Fliegen werden Kacheln nachgeladen, entfernte freigegeben.
- **Rotation**: Q/E drehen die Ansicht um 90° (in `iso.js` bewusst nicht vorhanden).
- **Overlays**: Flurstücke/Zoning/FEMA/Crash-Daten als zusätzliche Ebenen.

## Status

| Baustein | Stand |
|---|---|
| Projekt, Szenen, Kamera, Tile-Manager | ✅ läuft (Selbsttest grün) |
| Datenbrücke `tools/export_engine_data.py` | ✅ (177 Gebäude, 49 Kacheln getestet) |
| Overlays `tools/import_overlay.py` | ✅ (GeoJSON/Shapefile → JSON, 36 Dreiecke gerendert) |
| Web-Export (Godot 4.7.2) | ✅ baut (`index.wasm` + `index.pck`) |
| **Visueller Feinschliff im Web-Build** | ⚠️ Terrain/Straßen rendern, Gebäude-Sichtbarkeit und Kamera-Perspektive noch nicht final |

Der Web-Export ist **deutlich schwerer** als die Three.js-Variante (~39 MB WASM).
Für den Heimnetz-Betrieb okay, für Mobilfunk zu groß. Deshalb bleibt `web/`
(Three.js) der Default und Godot ist ein Opt-in.

## Schnellstart (lokal)

```bash
# 1) Godot 4.7.2 laden (einmalig)
curl -LO https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip
unzip Godot_v4.7.2-stable_linux.x86_64.zip

# 2) Export-Templates installieren (für Web-Export)
curl -LO https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz
unzip Godot_v4.7.2-stable_export_templates.tpz -d /tmp/tpl
mkdir -p ~/.local/share/godot/export_templates/4.7.2.stable
cp /tmp/tpl/templates/* ~/.local/share/godot/export_templates/4.7.2.stable/

# 3) Daten aus einem gebauten Dorf übernehmen
python3 ../tools/export_engine_data.py --web ../web --out data
cp ../web/data/scene/height.json ../web/data/scene/ground.jpg data/

# 4) Selbsttest (headless, ohne Grafik)
./Godot_v4.7.2-stable_linux.x86_64 --headless --path . --script res://scripts/selftest.gd

# 5) Web-Build
./Godot_v4.7.2-stable_linux.x86_64 --headless --path . --export-release "Web" build/web/index.html
python3 ../tools/serve.py --dir build/web --port 8040
```

`tools/serve.py` setzt die **COOP/COEP-Header**, ohne die Godot-Web-Builds nicht
starten (SharedArrayBuffer).

## Overlays importieren

```bash
# Flurstücke (GeoJSON, WGS84)
python3 ../tools/import_overlay.py --geojson parcels.geojson \
  --name parcels --label "Flurstücke" --color "#8d4a34" \
  --clip 11.498,48.098,11.532,48.122

# Shapefile (beliebige CRS, braucht GDAL/pyproj) – oder vorher:
# ogr2ogr -f GeoJSON parcels.geojson parcels.shp -t_srs EPSG:4326
python3 ../tools/import_overlay.py --shapefile parcels.shp --name parcels
```

Layers liegen danach in `data/overlays/*.json` und werden beim Start automatisch
geladen (Log: `Overlay 'parcels': 36 Dreiecke`).

## Steuerung

| Taste | Wirkung |
|---|---|
| Ziehen (Linksklick) | verschieben |
| Scrollrad | zoomen |
| WASD / Pfeile | fliegen (Shift = schneller) |
| Q / E | um 90° drehen |
| Esc | beenden |

## Bekannte Baustellen

1. **Gebäude-Sichtbarkeit im Web-Build**: Die Meshes existieren (177 Stück,
   AABB korrekt bei Terrainhöhe), sind aber im Web-Render nicht sichtbar.
   Vermutlich Kamera-/Frustum-Zusammenspiel mit dem Ortho-Projektions-Reset.
2. **Kamera-Perspektive**: Elevation/Abstand müssen für kleine Dörfer feiner
   justiert werden (Hügel verdecken sonst die Sicht).
3. **Terrain-Textur in der Ferne**: Außerhalb der Bodenbild-Bbox wird das
   Terrain weiß statt beige (Fallback-Farbe greift nicht überall).
4. **LoD2**: `lod2.json` wird exportiert, aber im Godot-Builder noch nicht
   gerendert (nur OSM-typisierte Dächer).

Diese Punkte sind die nächsten Schritte, wenn die Godot-Variante Produktionsreife
bekommen soll. Der Three.js-Pfad ist davon **nicht** betroffen und bleibt stabil.
