# Andes hantavirus / Hondius cruise ship map — project handoff

Handoff notes so this work can be picked up in a fresh project folder. Save this file into the new folder's root; everything below is self-contained.

## The question

How was the interactive map in the middle of this USA Today story built, and are there enough clues in the page source to figure it out?

Article URL:
`https://www.usatoday.com/story/graphics/2026/05/06/tracking-andes-hantavirus-outbreak-cruise-ship/89963079007/`

The map of interest is the "Overview map" embed — a route map showing the MV Hondius cruise ship's path through the Antarctic Peninsula region, positioned between the "April 6" and surrounding date-by-date narrative paragraphs.

## What the page source revealed

The article has five Infogram embeds total (identified by their `aria-label`s). The relevant one is the route map:

| aria-label | Infogram ID | Width | Notes |
|---|---|---|---|
| MV Hondius passengers chart | `qlqEh9jWoqWdpKtKXcZE` | 660 | bar/column chart |
| US Hantavirus passenger-states | `qxX1VuidBdnCZTnun3fo` | 660 | US state map |
| USAT-GRAPHICS-Hantavirus-transmission | `5Cgfi7obUjAX824k7wAp` | 980 | explainer graphic |
| **Overview map** | **`YnGGD9oaU4CNuRgO0t6q`** | **980** | **the ship route map — this one** |
| Floor plan | `PULCMawi4rkelRxjscMh` | 660 | ship floor plan |

Direct embed URL for the route map:
`https://infogram.com/_/YnGGD9oaU4CNuRgO0t6q`

### Technical clues found in the source

- The embeds are loaded via a Gannett wrapper using `data-gl-method=loadInfogram`, which swaps a placeholder `<aside>` for the Infogram iframe at runtime.
- Infogram's map tile CDN appears in the embed JSON: `"mapsCDN":"https://maps.jifo.co"`
- The embed JSON references an `"osm": "OSM tile source"` / `"osm": "Tile layer"` — Infogram's interactive maps use **OpenStreetMap** tiles as the basemap.
- Infogram supports user-uploaded **GeoJSON / KML / TopoJSON** custom layers (10MB max) — almost certainly how the ship's route line was added on top of OSM.
- The graphic's own byline/source block, baked into the Infogram project as a text element, reads verbatim:

  > `SOURCE Oceanwide Expeditions; VesselFinder; GRAPHIC Janet Loehrke/USA TODAY`

## Conclusion — the recipe

Highly confident reconstruction of how it was built:

1. **Tool:** Infogram (drag-and-drop, no coding). USA Today uses Infogram across its graphics desk; Janet Loehrke's other bylines turn up similar Infogram-built maps.
2. **Basemap:** OpenStreetMap tiles via Infogram's built-in OSM layer.
3. **Route line:** the MV Hondius's GPS/AIS track sourced from **VesselFinder** (public AIS vessel tracker) and the cruise operator **Oceanwide Expeditions**. Almost certainly exported as GeoJSON or KML and uploaded to Infogram as a custom layer.
4. **Author:** Janet Loehrke, USA Today graphics journalist.

## If rebuilding something similar yourself

### In R (preferred per global preferences)

```r
library(leaflet)   # OSM tiles, interactive web map
library(sf)        # read GeoJSON / KML route file
library(htmlwidgets) # export self-contained HTML

route <- sf::st_read("hondius_route.geojson")

leaflet(route) |>
  addTiles() |>                   # OSM tiles, same basemap Infogram uses
  addPolylines(weight = 3) |>
  addCircleMarkers(               # optional: date stops
    data = stops, radius = 5,
    label = ~date_label
  ) |>
  htmlwidgets::saveWidget("hondius_map.html", selfcontained = TRUE)
```

### Alternative tools (if not R)

- **Datawrapper** — closest free alternative to Infogram, also OSM-based, GeoJSON uploads, slightly more newsroom-friendly defaults.
- **Flourish** — similar drag-and-drop, stronger storytelling/scrollytelling features.
- **Mapbox Studio + Mapbox GL JS** — full control, requires JS; overkill for a single static-ish route map.

## Suggested next steps for the new project folder

1. Decide goal: replicate the map for practice? Or do an analytical follow-up (e.g., overlay other hantavirus cases, port itineraries, Antarctic tourism routes)?
2. Get the route data:
   - VesselFinder has historical AIS tracks for MV Hondius — free tier is limited; paid export available.
   - Oceanwide Expeditions publishes itinerary KMLs/PDFs for some trips.
   - As a free fallback, scrape AIS positions from MarineTraffic or use the open `aisstream.io` API going forward.
3. Pick a tool — Leaflet/R if you want code-driven and reproducible; Datawrapper if you want a quick newsroom-style embed.
4. Match Infogram's aesthetic if mimicking USA Today's look: muted basemap, single accent color for the route, dated waypoint markers.

## Open questions / things I didn't verify

- Whether the route line in the Infogram is a true AIS track or a stylized/simplified path drawn by the graphics artist. (Worth opening the Infogram embed in a browser and inspecting the GeoJSON layer via DevTools if you want certainty.)
- Whether Janet Loehrke used a different mapping tool first (QGIS, Mapbox) to clean the track before importing into Infogram.

## Reference: useful URLs

- Article: https://www.usatoday.com/story/graphics/2026/05/06/tracking-andes-hantavirus-outbreak-cruise-ship/89963079007/
- Map embed: https://infogram.com/_/YnGGD9oaU4CNuRgO0t6q
- Infogram (tool): https://infogram.com/
- VesselFinder MV Hondius: search "MV Hondius" at https://www.vesselfinder.com/
- Oceanwide Expeditions: https://oceanwide-expeditions.com/
- Leaflet for R: https://rstudio.github.io/leaflet/
