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
| **Visueller Feinschliff im Web-Build** | ✅ Terrain mit Luftbild, Gebäude mit Dächern, Straßen, Bäume sichtbar |
| **Start-Framing (randlos wie die Referenzkarte)** | ✅ Gebäudekern (8.–92. Perzentil) füllt die Bildhöhe (höhen-getrieben, Seiten angeschnitten); gemessen: Terrain 100 % × 100 % des Bildes |
| **Echte Satellitendaten als Boden** | ✅ Terrain nutzt `ortho.jpg` (Esri, ungestylized) statt des Aquarell-`ground.jpg`; gemessen an einem echten Testdorf (dessen Daten nicht im Repo landen): 95k Farben, Creme-Rand 1,1 % |

Der Web-Export ist **deutlich schwerer** als die Three.js-Variante (~39 MB WASM).
Für den Heimnetz-Betrieb okay, für Mobilfunk zu groß. Deshalb bleibt `web/`
(Three.js) der Default und Godot ist ein Opt-in.

## Framing (Startansicht)

Die Kamera fährt **nicht** auf die ganze Welt (2,5 km) heraus, sondern rahmenneutral
auf den **Gebäudekern**: `building_core_bounds()` nimmt das 8.–92. Perzentil der
Gebäude-Mittelpunkte (+ Puffer) und `IsoCamera.fit_bounds()` rechnet die projizierte
Fläche exakt gegen den Viewport (höhen-getrieben, randlos wie die Referenzkarte).
Manuelles Zoomen (Scroll) beendet das Auto-Framing; `reset()` ohne Fit nutzt die
Original-Formel aus `iso.js`.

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

## Behobene Web-Build-Fallen (wichtig für Nachbau)

Diese Punkte haben viel Zeit gekostet – wer den Build nachbaut, spart sie sich:

1. **`SHADING_MODE_UNSHADED` rendert im Godot-Web-Build WEISS** – Terrain,
   Gebäude und Overlays waren unsichtbar, weil alles weiß überstrahlte.
   Lösung: normales Lambert-Material (`roughness 1.0`, keine `shading_mode`).
2. **Lichtstärke**: Ambient 1.12 + Sonne 1.62 + ACES war ~2,7 → alles clippte.
   Funktioniert: Ambient **0.38**, Sonne **0.55**, Expo **0.62**.
3. **`Camera3D.size` bei Ortho ist die VOLLE Höhe** – `BASE_H` aus `iso.js` ist
   aber die halbe. Formel aus `iso.js` 1:1 übernehmen:
   `zoom = min(BASE_H*asp/(hw*1.35), BASE_H/(hd*1.35))`, dann `size = 2*BASE_H/zoom`.
4. **`MeshInstance3D` hat kein `frustum_culled`** – der Property-Fehler brach
   `_make_house()` mitten ab, Meshes landeten nie im Szenenbaum.
5. **`camera.current = true`** ist Pflicht, sonst schwarzer Screen.
6. **VRAM-Texturkompression aus** für Web (`vram_texture_compression/*=false`).
7. **Browser-Cache**: Godot speichert das `.pck` in IndexedDB (`/userfs`) **und**
   im HTTP-Cache. Bei Tests immer **neuen Port** oder `?v=<ts>` nehmen – sonst
   sieht man stundenlang den ersten Build.
8. **`set_visible()`** überschreibt `Node3D` nativ → `set_layer_visible` nennen.

## Noch offen

1. **LoD2**: `lod2.json` wird exportiert, aber im Godot-Builder noch nicht
   gerendert (nur OSM-typisierte Dächer).
2. **Tile-Streaming** lädt aktuell nur Verwaltungsdaten; echte Geometrie wird
   beim Start komplett gebaut (bei sehr großen Dörfern wäre Chunk-Meshing nötig).
3. **Overlays** rendern farbig, aber ohne Schraffur/Legende.

Der Three.js-Pfad ist von alldem **nicht** betroffen und bleibt der Default.
