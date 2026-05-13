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
onward <- st_read("data/hondius_onward_travel.geojson", quiet = TRUE)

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

# --- Great-circle interpolation for onward-travel legs ------------------------
# Each feature in onward_travel.geojson is a 2-point LineString (origin port ->
# destination city). Replace each geometry with a great-circle arc so the line
# follows a realistic flight path on a spherical earth instead of a straight
# Mercator line. Properties (from/to/mode/date/source/note) are preserved.
onward_coords <- lapply(seq_len(nrow(onward)), function(i) {
  st_coordinates(onward$geometry[i])[, 1:2]
})
onward$geometry <- st_sfc(
  lapply(onward_coords, function(coords) {
    arc <- gcIntermediate(
      coords[1, ],
      coords[2, ],
      n = 100,
      addStartEnd = TRUE
    )
    st_linestring(arc)
  }),
  crs = 4326
)

# Destination points for the plane icons — just the last coordinate of each
# original 2-point leg, carried over with its properties.
onward_dest <- onward
onward_dest$geometry <- st_sfc(
  lapply(onward_coords, function(coords) {
    st_point(coords[2, ])
  }),
  crs = 4326
)

# Popup text for both the arc and the destination marker. Source label is
# derived from the source URL so the citation reads naturally.
source_label <- ifelse(
  grepl("oceanwide", onward$source),
  "Oceanwide Expeditions press update",
  ifelse(
    grepl("who.int", onward$source),
    paste0("WHO Disease Outbreak News (",
           sub(".*/(2026-DON\\d+).*", "\\1", onward$source),
           ")"),
    "Wikipedia (citing WHO Disease Outbreak News)"
  )
)
onward_popup <- paste0(
  "<b>", onward$from, " &rarr; ", onward$to, "</b><br>",
  onward$date, " &middot; ", onward$mode,
  ifelse(is.na(onward$souls), "", paste0(" &middot; ", onward$souls, " people")),
  "<br>", onward$note,
  "<br><i>Source: <a href='", onward$source, "' target='_blank'>",
  source_label,
  "</a></i>"
)

# --- Build the map ------------------------------------------------------------
accent <- "#c0392b"  # single accent color for the route + markers
onward_color <- "#7f8c8d"  # muted gray for air-travel arcs — secondary hierarchy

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
  # Onward-travel arcs: dotted gray great-circle paths from each disembarkation
  # port to the documented destination city. Visual hierarchy is intentional —
  # thinner, dashed, and gray so the red ship route stays primary.
  addPolylines(
    data = onward,
    weight = 2,
    color = onward_color,
    opacity = 0.8,
    dashArray = "4, 8",
    popup = onward_popup
  ) |>
  addAwesomeMarkers(
    data = onward_dest,
    icon = awesomeIcons(
      icon = "plane",
      library = "fa",
      markerColor = "lightblue",
      iconColor = "black"
    ),
    popup = onward_popup,
    label = ~paste0(from, " → ", to)
  ) |>
  addControl(
    html = paste0(
      "<div style='background: rgba(255,255,255,0.85); padding: 6px 10px; ",
      "font: 11px/1.4 sans-serif; max-width: 320px;'>",
      "Dotted gray arcs show documented destinations of disembarked passengers. ",
      "Some passengers' destinations are not publicly recorded.",
      "</div>"
    ),
    position = "bottomleft"
  ) |>
  # Frame extends from Victoria, BC (lng -123) east to Bullsbrook, Western
  # Australia (lng +116) to fit every documented evacuation destination. This
  # is essentially a world view; the Atlantic ship route now sits in the
  # middle and reads smaller than it did when the frame was Atlantic-only.
  fitBounds(lng1 = -130, lat1 = -60, lng2 = 120, lat2 = 55)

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
