# MV Hondius interactive route map — practice project

A practice rebuild of the cruise-ship route map from the USA Today Andes hantavirus story, using R + leaflet, with output suitable for embedding on the Science News WordPress site. Full background is in `andes-hantavirus-map-handoff.md`. The implementation plan lives at `~/.claude/plans/i-m-interested-in-figuring-stateful-truffle.md`.

## What's here

```
map_interactive_hantavirus/
├── R/
│   └── build_map.R                  # main script — builds the map
├── data/
│   ├── hondius_route_DEMO.geojson   # placeholder route (NOT real AIS)
│   └── hondius_stops_DEMO.geojson   # placeholder dated waypoints
├── output/                          # script writes hondius_map.html here
├── andes-hantavirus-map-handoff.md  # background on the original map
└── README.md
```

The DEMO data files are hand-sketched placeholders so the pipeline runs end-to-end before real route data arrives. Replace them when you have an actual AIS track.

## One-time setup

Open R/RStudio and install the four packages the script needs:

```r
install.packages(c("leaflet", "sf", "htmlwidgets", "geosphere"))
```

`sf` can be slow to install on macOS because it pulls in GDAL/GEOS/PROJ. If you hit problems, the easiest fix is to install the system libraries first via Homebrew (`brew install gdal`), then retry.

## Running the script

1. In RStudio, open the `map_interactive_hantavirus` folder as a project (File > Open Project) or set the working directory to it (Session > Set Working Directory > Choose Directory).
2. Open `R/build_map.R` and run the whole script (Cmd-A then Cmd-Enter, or just `source("R/build_map.R")` at the console).
3. The script writes `output/hondius_map.html`. Open that file in a browser to preview.

You should see a muted basemap with a red route line looping from Ushuaia down through the Drake Passage and around the Antarctic Peninsula, plus seven dated circle markers. Click a marker to see its date and note.

## Swapping the demo data for a real route

When you have a real AIS track (from VesselFinder, MarineTraffic, or a digitized itinerary), export it as GeoJSON and replace the demo files. Two requirements:

- **Route file:** a single `LineString` feature. Update the filename at the top of `build_map.R` (the `st_read("data/hondius_route_DEMO.geojson", ...)` line).
- **Stops file:** `Point` features with two properties: `date_label` (string shown on the marker and in the popup) and `note` (longer text shown in the popup). If you use different property names, rename them in the GeoJSON or update the `label = ~...` and `popup = ~...` lines in the script.

You can also delete the stops file and remove the `addCircleMarkers()` block if you want just the route line.

## Embedding on WordPress

Once `output/hondius_map.html` looks right:

1. Upload it to wherever Science News hosts static interactives (ask whoever maintains the site — likely an S3 bucket, the CDN, or a folder on the web host).
2. In the WordPress post editor, add a **Custom HTML** block and paste:

   ```html
   <iframe src="https://your-host.example.com/hondius_map.html"
           width="100%" height="600"
           style="border:0;"
           loading="lazy"></iframe>
   ```

3. Preview the draft post. Adjust the `height` until the map looks right, especially on mobile.

If SN's WordPress allows direct `.html` uploads to the media library, you can skip step 1 and iframe the media-library URL directly. Worth asking — saves a step.

## Tweaking the look

Inside `build_map.R`:

- **Basemap** — `providers$CartoDB.Positron` is the muted look. Try `providers$Stamen.TonerLite` or plain `addTiles()` (vanilla OSM) for alternatives.
- **Color** — change the `accent` variable at the top to match a SN brand color.
- **Initial view** — `setView(lng = -62, lat = -60, zoom = 4)` controls where the map opens. Bump `zoom` higher to zoom in, lower to zoom out.
- **Line weight** — `weight = 3` in `addPolylines()` is the line thickness in pixels.
