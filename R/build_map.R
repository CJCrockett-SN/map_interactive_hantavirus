# Build an interactive cruise-ship route map (MV Hondius practice map).
#
# Reads a route LineString, dated waypoint Points, and onward-travel features
# from data/, builds an interactive leaflet map with a timeline scrubber that
# animates the voyage chronologically, and exports a single self-contained
# .html file to output/ that you can iframe into a WordPress post.
#
# Run from the project root (set working directory to map_interactive_hantavirus/
# in RStudio first: Session > Set Working Directory > To Project Directory, or
# open the folder as a project).

# --- Packages ----------------------------------------------------------------
# If you haven't installed these yet, run once at the R console:
#   install.packages(c("leaflet", "sf", "htmlwidgets", "htmltools",
#                      "geosphere", "leaftime", "geojsonio"))
# leaftime is pinned at CRAN 0.2.0 (last upstream commit January 2020). If a
# future CRAN update breaks the build, install the pinned version with:
#   remotes::install_version("leaftime", version = "0.2.0")
library(leaflet)
library(sf)
library(htmlwidgets)
library(htmltools)
library(geosphere)  # great-circle interpolation between port coordinates
library(leaftime)   # timeline animation wrapper for Leaflet.timeline JS plugin
library(geojsonio)  # convert sf object to a GeoJSON string for addTimeline

# --- Load data ---------------------------------------------------------------
# Route + stops + onward travel for the real Atlantic Odyssey voyage (Ushuaia ->
# South Georgia -> Tristan da Cunha -> St. Helena -> Ascension -> Cape Verde ->
# Tenerife -> Rotterdam). To experiment with the original Antarctic Peninsula
# demo, swap filenames here back to *_DEMO.geojson (DEMO files are not dated
# and won't drive the timeline animation correctly without extra work).
ports <- st_read("data/hondius_route.geojson", quiet = TRUE)
stops <- st_read("data/hondius_stops.geojson", quiet = TRUE)
onward <- st_read("data/hondius_onward_travel.geojson", quiet = TRUE)

# --- Helpers -----------------------------------------------------------------
# Build the citation chip shown at the bottom of every popup. The pattern is
# shared between stops and onward-travel features so a future change to the
# vetted-source list happens in one place.
make_source_label <- function(url) {
  ifelse(
    grepl("oceanwide", url),
    "Oceanwide Expeditions press update",
    ifelse(
      grepl("who.int", url),
      paste0("WHO Disease Outbreak News (",
             sub(".*/(2026-DON\\d+).*", "\\1", url),
             ")"),
      "Wikipedia (citing WHO Disease Outbreak News)"
    )
  )
}
make_citation_html <- function(url) {
  paste0("<br><i>Source: <a href='", url,
         "' target='_blank' rel='noopener'>",
         make_source_label(url),
         "</a></i>")
}

# --- Route legs (dated) ------------------------------------------------------
# The route file has 14 coordinates: 8 named ports plus 6 English Channel
# navigational waypoints sandwiched between Tenerife and Rotterdam. For
# timeline animation we want 7 dated legs, one per consecutive port pair.
# Leg 7 (Tenerife -> Rotterdam) spans 7 segments through the nav waypoints and
# is concatenated into a single polyline so the great-circle interpolation
# stays in water through the English Channel.
port_coords_all <- st_coordinates(ports)[, 1:2]
# Port indices in the route coordinate list:
#   1 Ushuaia, 2 South Georgia, 3 Tristan da Cunha, 4 St Helena,
#   5 Ascension, 6 Cape Verde, 7 Tenerife, 14 Rotterdam
port_idx <- c(1, 2, 3, 4, 5, 6, 7, 14)

# Leg start dates are anchored on arrival dates in hondius_stops.geojson.
# Where the stops file gives a range ("April 4-7 - South Georgia"), departure
# is taken as the late end of the range; where it gives only one date, that
# date is used both for arrival at port A and departure on the following leg.
# `arrival` (the original "leg end") is kept for the popup text below — the
# timeline `end` is voyage_end so completed legs persist on screen as the
# voyage unfolds, rather than disappearing after they're sailed.
leg_dates <- data.frame(
  from    = c("Ushuaia", "South Georgia", "Tristan da Cunha", "Saint Helena",
              "Ascension Island", "Cape Verde", "Tenerife"),
  to      = c("South Georgia", "Tristan da Cunha", "Saint Helena",
              "Ascension Island", "Cape Verde", "Tenerife", "Rotterdam"),
  start   = c("2026-04-01", "2026-04-07", "2026-04-15", "2026-04-25",
              "2026-04-27", "2026-05-06", "2026-05-11"),
  arrival = c("2026-04-04", "2026-04-13", "2026-04-24", "2026-04-27",
              "2026-05-03", "2026-05-10", "2026-05-17"),
  stringsAsFactors = FALSE
)

build_leg_arc <- function(start_idx, end_idx) {
  arcs <- lapply(
    seq(start_idx, end_idx - 1),
    function(i) {
      gcIntermediate(
        port_coords_all[i, ],
        port_coords_all[i + 1, ],
        n = 50,
        addStartEnd = TRUE
      )
    }
  )
  do.call(rbind, arcs)
}

route_legs <- lapply(seq_len(nrow(leg_dates)), function(i) {
  st_linestring(build_leg_arc(port_idx[i], port_idx[i + 1]))
})

# --- Timestamp normalization -------------------------------------------------
# All timestamps are forced to character ISO-8601 UTC strings (e.g.
# "2026-04-01T12:00:00Z"). Two reasons:
#  1. sf::st_read() auto-parses GeoJSON fields named *_date as R Date objects.
#     If a Date column reaches geojsonio::geojson_json(), it's serialized as a
#     numeric days-since-epoch (e.g. 20544), which JS then parses as
#     milliseconds-since-epoch (1970), kicking the feature off the slider.
#  2. Using UTC noon ensures the date shown by toLocaleDateString matches the
#     calendar day in any reader's local timezone (midnight UTC + Eastern Time
#     subtracts 4-5 hours and shows the prior day, e.g. "March 31" for April 1).
as_iso <- function(x) format(as.Date(x), "%Y-%m-%dT12:00:00Z")
voyage_end <- as_iso("2026-05-18")

# --- Route legs sf -----------------------------------------------------------
# Each leg becomes visible on its departure date and persists through
# voyage_end so the rendered route builds up over time as the slider advances.
route_legs_sf <- st_sf(
  kind = "route",
  start = as_iso(leg_dates$start),
  end = voyage_end,
  label = paste(leg_dates$from, "→", leg_dates$to),
  popup = paste0(
    "<b>", leg_dates$from, " → ", leg_dates$to, "</b><br>",
    "Departed ", format(as.Date(leg_dates$start), "%B %e"),
    ", arrived ", format(as.Date(leg_dates$arrival), "%B %e"), "."
  ),
  event_type = NA_character_,
  seq = NA_integer_,
  geometry = st_sfc(route_legs, crs = 4326)
)

# --- Stops (dated, with popup HTML) ------------------------------------------
stops_sf <- st_sf(
  kind = "stop",
  start = as_iso(stops$start_date),
  end = voyage_end,
  label = stops$date_label,
  popup = paste0(
    "<b>", stops$date_label, "</b><br>",
    stops$note,
    make_citation_html(stops$source)
  ),
  event_type = stops$event_type,
  seq = seq_len(nrow(stops)),
  geometry = st_geometry(stops)
)

# --- Onward travel (arcs + destination markers) ------------------------------
onward_coords <- lapply(seq_len(nrow(onward)), function(i) {
  st_coordinates(onward$geometry[i])[, 1:2]
})
onward_arcs_geom <- st_sfc(
  lapply(onward_coords, function(coords) {
    st_linestring(gcIntermediate(coords[1, ], coords[2, ],
                                 n = 100, addStartEnd = TRUE))
  }),
  crs = 4326
)
onward_popup <- paste0(
  "<b>", onward$from, " &rarr; ", onward$to, "</b><br>",
  onward$date, " &middot; ", onward$mode,
  ifelse(is.na(onward$souls), "", paste0(" &middot; ", onward$souls, " people")),
  "<br>", onward$note,
  make_citation_html(onward$source)
)
onward_arcs_sf <- st_sf(
  kind = "flight",
  start = as_iso(onward$start_date),
  end = voyage_end,
  label = paste(onward$from, "→", onward$to),
  popup = onward_popup,
  event_type = NA_character_,
  seq = NA_integer_,
  geometry = onward_arcs_geom
)
onward_dest_geom <- st_sfc(
  lapply(onward_coords, function(coords) st_point(coords[2, ])),
  crs = 4326
)
onward_dest_sf <- st_sf(
  kind = "flight_dest",
  start = as_iso(onward$start_date),
  end = voyage_end,
  label = paste(onward$from, "→", onward$to),
  popup = onward_popup,
  event_type = NA_character_,
  seq = NA_integer_,
  geometry = onward_dest_geom
)

# --- Combine into one FeatureCollection for the timeline ---------------------
combined_sf <- rbind(route_legs_sf, stops_sf, onward_arcs_sf, onward_dest_sf)
combined_geojson <- geojsonio::geojson_json(combined_sf, pretty = FALSE)

# --- JS callbacks for per-feature styling ------------------------------------
# pointToLayer is called for every Point feature in the FeatureCollection.
# We branch on feature.properties.kind to build the right marker:
#   stop        -> numbered colored circle (Okabe-Ito-ish palette by event_type)
#   flight_dest -> Font Awesome plane glyph in a divIcon
point_to_layer_js <- htmlwidgets::JS(
  "function(feature, latlng) {",
  "  var p = feature.properties;",
  "  if (p.kind === 'stop') {",
  "    var palette = {",
  "      departure: '#0072B2',",
  "      port_call: '#56B4E9',",
  "      death: '#000000',",
  "      disembarkation: '#D55E00',",
  "      arrival: '#009E73'",
  "    };",
  "    var c = palette[p.event_type] || '#c0392b';",
  "    var html = '<div class=\"stop-marker\" style=\"background:' + c + ';\">' + p.seq + '</div>';",
  "    return L.marker(latlng, {",
  "      icon: L.divIcon({",
  "        html: html,",
  "        className: 'stop-icon-wrapper',",
  "        iconSize: [22, 22],",
  "        iconAnchor: [11, 11]",
  "      })",
  "    });",
  "  } else if (p.kind === 'flight_dest') {",
  "    return L.marker(latlng, {",
  "      icon: L.divIcon({",
  "        html: '<i class=\"fa fa-plane\" aria-hidden=\"true\"></i>',",
  "        className: 'plane-icon',",
  "        iconSize: [20, 20],",
  "        iconAnchor: [10, 10]",
  "      })",
  "    });",
  "  }",
  "  return L.circleMarker(latlng);",
  "}"
)

# style() is called for every LineString feature.
style_js <- htmlwidgets::JS(
  "function(feature) {",
  "  if (feature.properties.kind === 'route') {",
  "    return {color: '#c0392b', weight: 3, opacity: 0.9};",
  "  } else if (feature.properties.kind === 'flight') {",
  "    return {color: '#7f8c8d', weight: 2, opacity: 0.8, dashArray: '4, 8'};",
  "  }",
  "  return {};",
  "}"
)

# onEachFeature wires up popups and hover labels for every feature.
on_each_feature_js <- htmlwidgets::JS(
  "function(feature, layer) {",
  "  if (feature.properties.popup) layer.bindPopup(feature.properties.popup);",
  "  if (feature.properties.label) layer.bindTooltip(feature.properties.label);",
  "}"
)

# onchange fires every time the slider's time changes (drag, prev, next, or
# any setTime). When the new time exactly matches a stop's start_date, open
# that stop's popup and fly the map to it. Other layers and non-stop times
# are silently ignored, so onward-travel arcs/markers stay click-to-open.
on_change_js <- htmlwidgets::JS(
  "function(e) {",
  "  var timeline = e.target;",
  "  var map = timeline._map;",
  "  var current = timeline.time;",
  "  if (!map) return;",
  "  var matched = null;",
  "  timeline.eachLayer(function(layer) {",
  "    var p = layer.feature && layer.feature.properties;",
  "    if (p && p.kind === 'stop') {",
  "      if (new Date(p.start).getTime() === current) matched = layer;",
  "    }",
  "  });",
  "  if (matched) {",
  "    if (matched.getLatLng) {",
  "      map.flyTo(matched.getLatLng(), 4, {duration: 1.2});",
  "    }",
  "    matched.openPopup();",
  "  }",
  "}"
)

# After the widget renders, monkey-patch the slider control's nearest-event
# lookup so prev/next only steps between the 11 stop dates instead of all 40+
# feature start/end times. Also fires the first stop's popup so the map
# starts on a narrative beat instead of a blank Ushuaia view.
slideshow_setup_js <- htmlwidgets::JS(
  "function(el, x) {",
  "  var map = this;",
  "  var attempts = 0;",
  "  function setup() {",
  "    attempts++;",
  "    var grp = map && map.layerManager &&",
  "              map.layerManager._byCategory &&",
  "              map.layerManager._byCategory.timeline;",
  "    if (!grp) {",
  "      if (attempts > 50) return;",
  "      setTimeout(setup, 100); return;",
  "    }",
  "    var members = grp.getLayers();",
  "    var control = null, timeline = null;",
  "    members.forEach(function(layer) {",
  "      if (layer && typeof layer.next === 'function') control = layer;",
  "      else if (layer && typeof layer.eachLayer === 'function') timeline = layer;",
  "    });",
  "    if (!control) control = members[0];",
  "    if (!timeline) timeline = members[1];",
  "    // Walk the timeline's internal interval tree to find ALL stop features,",
  "    // not just the ones currently active. timeline.eachLayer only iterates",
  "    // visible layers; at init only stop 1 is active so the override would",
  "    // get a 1-element array and prev/next would be stuck on April 1.",
  "    var stopTimes = [];",
  "    function walkRanges(node) {",
  "      if (!node) return;",
  "      var feat = node.data;",
  "      if (feat && feat.properties && feat.properties.kind === 'stop') {",
  "        stopTimes.push(new Date(feat.properties.start).getTime());",
  "      }",
  "      walkRanges(node.left);",
  "      walkRanges(node.right);",
  "    }",
  "    if (timeline.ranges && timeline.ranges._root) {",
  "      walkRanges(timeline.ranges._root);",
  "    }",
  "    stopTimes.sort(function(a, b) { return a - b; });",
  "    // The first stop's LAYER is needed to call openPopup() on it. Only stop",
  "    // 1 is visible at init, so eachLayer finds it.",
  "    var firstStop = null;",
  "    timeline.eachLayer(function(layer) {",
  "      var p = layer.feature && layer.feature.properties;",
  "      if (p && p.kind === 'stop' && p.seq === 1) firstStop = layer;",
  "    });",
  "    control._nearestEventTime = function(currentTime, direction) {",
  "      var dir = direction || 0;",
  "      for (var i = 0; i < stopTimes.length; i++) {",
  "        if (dir < 0 && stopTimes[i] >= currentTime) {",
  "          return stopTimes[Math.max(0, i - 1)];",
  "        }",
  "        if (dir >= 0 && stopTimes[i] > currentTime) {",
  "          return stopTimes[i];",
  "        }",
  "      }",
  "      return stopTimes[stopTimes.length - 1];",
  "    };",
  "    if (firstStop) {",
  "      if (firstStop.getLatLng) map.setView(firstStop.getLatLng(), 4);",
  "      firstStop.openPopup();",
  "    }",
  "  }",
  "  setTimeout(setup, 200);",
  "}"
)

# --- Static "full map" overlay -----------------------------------------------
# Reader fallback for those who don't want to press play. Built from the same
# geometry so it always matches what the timeline finishes on.
accent <- "#c0392b"
onward_color <- "#7f8c8d"
stitched_route <- st_sfc(
  st_linestring(do.call(rbind, route_legs)),
  crs = 4326
)

# --- Build the map -----------------------------------------------------------
m <- leaflet() |>
  addProviderTiles(providers$CartoDB.Positron) |>
  # Timeline animation layer (default base group) ---------------------------
  # timelineOpts is passed straight through to L.timeline() on the JS side
  # (leaftime-binding.js wraps it raw). L.timeline extends L.GeoJSON, so we
  # can pass pointToLayer + style + onEachFeature directly as L.GeoJSON
  # options, even though the R-side timelineOptions() helper only exposes a
  # subset of these.
  addTimeline(
    data = combined_geojson,
    timelineOpts = list(
      pointToLayer = point_to_layer_js,
      style = style_js,
      onEachFeature = on_each_feature_js
    ),
    sliderOpts = sliderOptions(
      enablePlayback = TRUE,
      enableKeyboardControls = TRUE,
      duration = 14000,    # ~14 seconds for the full April 1 - May 18 voyage
      showTicks = TRUE,
      formatOutput = htmlwidgets::JS(
        "function(d) {",
        "  return new Date(d).toLocaleDateString('en-US',",
        "    {month: 'long', day: 'numeric', timeZone: 'UTC'});",
        "}"
      )
    ),
    group = "Timeline animation",
    onchange = on_change_js
  ) |>
  # Static full-map overlay (hidden by default; baseGroup toggle reveals) ---
  addPolylines(
    data = stitched_route,
    weight = 3,
    color = accent,
    opacity = 0.9,
    group = "Static full map"
  ) |>
  addCircleMarkers(
    data = stops,
    radius = 6,
    color = "#fff",
    weight = 2,
    fillColor = accent,
    fillOpacity = 1,
    label = ~date_label,
    popup = ~paste0("<b>", date_label, "</b><br>", note,
                    make_citation_html(source)),
    group = "Static full map"
  ) |>
  addPolylines(
    data = onward_arcs_geom,
    weight = 2,
    color = onward_color,
    opacity = 0.8,
    dashArray = "4, 8",
    popup = onward_popup,
    group = "Static full map"
  ) |>
  addAwesomeMarkers(
    data = st_sf(geometry = onward_dest_geom),
    icon = awesomeIcons(
      icon = "plane",
      library = "fa",
      markerColor = "lightblue",
      iconColor = "black"
    ),
    popup = onward_popup,
    label = paste(onward$from, "→", onward$to),
    group = "Static full map"
  ) |>
  addLayersControl(
    baseGroups = c("Timeline animation", "Static full map"),
    options = layersControlOptions(collapsed = FALSE),
    position = "topright"
  ) |>
  addControl(
    html = paste0(
      "<div style='background: rgba(255,255,255,0.85); padding: 6px 10px; ",
      "font: 11px/1.4 sans-serif; max-width: 320px;'>",
      "The red ship route is approximate, drawn between known port stops, ",
      "not the vessel's actual track. ",
      "Dotted gray arcs show documented destinations of disembarked passengers. ",
      "Some passengers' destinations are not publicly recorded.",
      "</div>"
    ),
    position = "bottomleft"
  ) |>
  fitBounds(lng1 = -130, lat1 = -60, lng2 = 120, lat2 = 55)

# --- Inject CSS for stop-marker numbers + mobile responsiveness --------------
# prependContent inlines a <style> block before the htmlwidget div. The CSS
# controls (1) the numbered circle markers built by point_to_layer_js,
# (2) the Font Awesome plane glyphs, and (3) breakpoint adjustments for
# mobile viewports where the embed iframe is narrow.
m <- htmlwidgets::prependContent(
  m,
  htmltools::tags$style(htmltools::HTML(
    paste(
      ".stop-icon-wrapper { background: transparent; border: none; }",
      ".stop-marker {",
      "  width: 22px; height: 22px; border-radius: 50%;",
      "  color: #fff; font: bold 12px/22px sans-serif;",
      "  text-align: center; border: 2px solid #fff;",
      "  box-shadow: 0 1px 3px rgba(0,0,0,0.3);",
      "}",
      ".plane-icon {",
      "  background: transparent; border: none;",
      "  color: #2c3e50; font-size: 18px;",
      "  text-align: center; line-height: 20px;",
      "}",
      "/* Slideshow controls: hide play/pause; emphasize prev/next and the",
      "   timeline slider as the primary step-through navigation. */",
      ".leaflet-timeline-control {",
      "  min-width: 480px;",
      "  padding: 8px 12px;",
      "  background: #fff;",
      "  border: 1px solid rgba(0,0,0,0.15);",
      "  box-shadow: 0 2px 8px rgba(0,0,0,0.18);",
      "  border-radius: 6px;",
      "}",
      ".leaflet-timeline-control .button-container {",
      "  margin-bottom: 6px;",
      "}",
      ".leaflet-timeline-control .button-container button.play,",
      ".leaflet-timeline-control .button-container button.pause {",
      "  display: none !important;",
      "}",
      ".leaflet-timeline-control .button-container button.prev,",
      ".leaflet-timeline-control .button-container button.next {",
      "  width: 45%;",
      "  height: 36px;",
      "  font-size: 18px;",
      "  font-weight: 600;",
      "  background: #f4f4f4;",
      "  border: 1px solid #bbb;",
      "  border-radius: 4px;",
      "  cursor: pointer;",
      "}",
      ".leaflet-timeline-control .button-container button.prev:hover,",
      ".leaflet-timeline-control .button-container button.next:hover {",
      "  background: #e4e4e4;",
      "}",
      ".leaflet-timeline-control .sldr-ctrl-container input[type=range] {",
      "  height: 8px;",
      "}",
      ".leaflet-timeline-control output {",
      "  font-size: 14px;",
      "  font-weight: 600;",
      "}",
      "@media (max-width: 768px) {",
      "  .leaflet-popup-content { max-width: 60vw !important; }",
      "}",
      "@media (max-width: 480px) {",
      "  .leaflet-popup-content { max-width: 85vw !important; }",
      "  .stop-marker {",
      "    width: 28px; height: 28px; font-size: 14px; line-height: 28px;",
      "  }",
      "  .leaflet-timeline-control {",
      "    width: 95vw !important; max-width: 95vw !important;",
      "  }",
      "  /* Push the bottom-left legend above the timeline slider */",
      "  .leaflet-bottom.leaflet-left { bottom: 80px; }",
      "}",
      sep = "\n"
    )
  ))
)

# --- Slideshow setup after render --------------------------------------------
# onRender runs after the widget initializes. We use it to (1) override the
# slider control's nearest-event lookup so prev/next only steps between stops,
# and (2) open the first stop's popup so the map starts on a narrative beat.
m <- htmlwidgets::onRender(m, slideshow_setup_js)

# --- Export ------------------------------------------------------------------
# selfcontained = TRUE bundles all JS/CSS (including leaftime + Leaflet.timeline)
# into one self-contained HTML file. Confirmed to work with leaftime per the
# package's bundled htmlwidget dependencies.
saveWidget(
  m,
  file = "output/hondius_map.html",
  selfcontained = TRUE,
  title = "MV Hondius route map"
)

message("Wrote output/hondius_map.html - open it in a browser to preview.")
