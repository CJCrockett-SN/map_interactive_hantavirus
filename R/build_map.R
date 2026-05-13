# Build an interactive cruise-ship route map (MV Hondius practice map).
#
# Reads a route LineString and dated waypoint Points from data/, builds an
# interactive leaflet map with an OpenStreetMap-style basemap, and exports a
# single self-contained .html file to output/ that you can iframe into a
# WordPress post.
#
# Run from the project root (set working directory to map_interactive_hantavirus/
# in RStudio first: Session > Set Working Directory > To Project Directory, or
# open the folder as a project).

# --- Packages -----------------------------------------------------------------
# If you haven't installed these yet, run once at the R console:
#   install.packages(c("leaflet", "sf", "htmlwidgets", "geosphere"))
library(leaflet)
library(sf)
library(htmlwidgets)
library(geosphere)  # great-circle interpolation between port coordinates

# --- Load data ----------------------------------------------------------------
# Route + stops for the real Atlantic Odyssey voyage (Ushuaia -> South Georgia
# -> Tristan da Cunha -> St. Helena -> Ascension -> Cape Verde -> Tenerife ->
# Rotterdam). Reconstructed from Oceanwide itinerary + Wikipedia + the USA Today
# story. To experiment with the original Antarctic Peninsula demo, swap the
# filenames here back to *_DEMO.geojson.
ports <- st_read("data/hondius_route.geojson", quiet = TRUE)
stops <- st_read("data/hondius_stops.geojson", quiet = TRUE)

# --- Great-circle interpolation -----------------------------------------------
# The route file contains only the 8 named ports. Straight lines between them
# look wrong on a map of the whole Atlantic (they cut across hemispheres at
# unrealistic angles). geosphere::gcIntermediate() returns the great-circle
# path between two points — the shortest path on a sphere, and a much better
# approximation of how ships actually navigate over open ocean. We compute the
# great-circle arc for each consecutive port pair, then stitch them into one
# LineString for leaflet to draw.
port_coords <- st_coordinates(ports)[, 1:2]
gc_legs <- lapply(
  seq_len(nrow(port_coords) - 1),
  function(i) {
    gcIntermediate(
      port_coords[i, ],
      port_coords[i + 1, ],
      n = 100,             # 100 intermediate points per leg = smooth curve
      addStartEnd = TRUE   # keep the actual port coordinates as endpoints
    )
  }
)
route <- st_sfc(
  st_linestring(do.call(rbind, gc_legs)),
  crs = 4326
)

# --- Build the map ------------------------------------------------------------
accent <- "#c0392b"  # single accent color for the route + markers

m <- leaflet() |>
  # CartoDB.Positron is a muted basemap that looks closer to USA Today's
  # aesthetic than the default OpenStreetMap tiles. Swap to addTiles() for
  # vanilla OSM.
  addProviderTiles(providers$CartoDB.Positron) |>
  addPolylines(
    data = route,
    weight = 3,
    color = accent,
    opacity = 0.9
  ) |>
  addCircleMarkers(
    data = stops,
    radius = 5,
    color = accent,
    fillColor = accent,
    fillOpacity = 1,
    stroke = FALSE,
    label = ~date_label,
    popup = ~paste0("<b>", date_label, "</b><br>", note)
  ) |>
  # Frame the entire Atlantic Ocean — from Ushuaia in the south to Rotterdam
  # in the north — using fitBounds so the route fits regardless of viewport.
  fitBounds(lng1 = -75, lat1 = -60, lng2 = 15, lat2 = 55)

# --- Export -------------------------------------------------------------------
# selfcontained = TRUE bundles all JS/CSS into one ~1-2 MB HTML file. Easiest
# for upload. If file size gets unwieldy, switch to FALSE and upload the
# accompanying _files directory alongside.
saveWidget(
  m,
  file = "output/hondius_map.html",
  selfcontained = TRUE,
  title = "MV Hondius route map"
)

message("Wrote output/hondius_map.html — open it in a browser to preview.")
