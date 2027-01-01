"use client";

import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { ArcLayer, LineLayer, ScatterplotLayer } from "@deck.gl/layers";
import { MapboxOverlay } from "@deck.gl/mapbox";
import {
  LngLatBounds,
  Map as MapLibreMap,
  NavigationControl,
  type GeoJSONSource,
  type LngLatBoundsLike,
} from "maplibre-gl";
import "maplibre-gl/dist/maplibre-gl.css";
import { useSelection } from "./selection-context";
import { flightsArea, greatCircle, sphericalCentre } from "./flights-view";
import { DEFAULT_ARC_COLOR } from "./route-color";

export type GlobePoint = {
  code: string;
  name: string;
  city: string;
  lat: number;
  lng: number;
};

export type GlobeArc = {
  id: string;
  startLat: number;
  startLng: number;
  endLat: number;
  endLng: number;
  fromCode: string;
  toCode: string;
  label: string;
};

// A free, no-API-key vector style, kept for its airport names and 3D
// buildings (OpenStreetMap's), drawn over satellite imagery.
const STYLE_URL = "https://tiles.openfreemap.org/styles/liberty";
// Esri World Imagery: satellite and aerial imagery of the whole Earth, down
// to around half a metre per pixel at many airports (aircraft, markings,
// stands); credited in the caption below.
const SATELLITE_TILES =
  "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}";
const SATELLITE_MAX_ZOOM = 19;
const SATELLITE_CREDIT =
  "Esri, Maxar, Earthstar Geographics, and the GIS User Community";
const MAP_HEIGHT = 480;
const MAX_PIXEL_RATIO = 2;

// MapLibre needs WebGL2, and throws when it can't get it (some browsers
// and managed PCs have WebGL switched off), which would otherwise take the
// whole page down with it. Checked once, on the client; the server assumes
// it's there.
let webgl2Supported: boolean | undefined;
function supportsWebGL2() {
  if (webgl2Supported === undefined) {
    try {
      webgl2Supported = !!document.createElement("canvas").getContext("webgl2");
    } catch {
      webgl2Supported = false;
    }
  }
  return webgl2Supported;
}
const noopSubscribe = () => () => {};

// deck.gl color accessors take [r, g, b, a] (0-255), not CSS strings.
export { DEFAULT_ARC_COLOR };
// The airports' dots are MapLibre's own circles (a deck.gl disc on the
// globe's surface z-fights with it and flickers, especially zoomed in and
// pitched on a selected route). deck.gl's point layer is still drawn, fully
// transparent, so airports are clickable: its picking pass uses its own
// picking colors, not the fill alpha.
const MARKER_HIT_TARGET: [number, number, number, number] = [0, 0, 0, 0];

type Rgb = [number, number, number];

function hexToRgb(hex: string): Rgb {
  const n = parseInt(hex.replace("#", ""), 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

function mixToward(rgb: Rgb, target: Rgb, amount: number): Rgb {
  return [
    Math.round(rgb[0] + (target[0] - rgb[0]) * amount),
    Math.round(rgb[1] + (target[1] - rgb[1]) * amount),
    Math.round(rgb[2] + (target[2] - rgb[2]) * amount),
  ];
}

// One flat color along the whole arc (same at both ends, no gradient),
// with the selected and glow states derived from it.
function resolveArcColors(arcColor: string) {
  const rgb = hexToRgb(arcColor);
  const base: [number, number, number, number] = [...rgb, 210];
  const selected: [number, number, number, number] = [
    ...mixToward(rgb, [255, 255, 255], 0.55),
    255,
  ];
  const glow: [number, number, number, number] = [...rgb, 55];
  const glowSelected: [number, number, number, number] = [
    ...mixToward(rgb, [255, 255, 255], 0.3),
    110,
  ];
  // The other routes while one is selected, faded back so it stands out.
  const dimmed: [number, number, number, number] = [...rgb, 70];
  const glowDimmed: [number, number, number, number] = [...rgb, 16];
  return { base, selected, glow, glowSelected, dimmed, glowDimmed };
}

// Selecting a flight zooms and tilts the camera in on its two airports,
// giving a pitched view of the route (the flat map zooms without tilting). Deselecting eases back out to the
// full overview.
const SELECTION_PITCH = 55;
const SELECTION_PADDING = 90;
const SELECTION_MAX_ZOOM = 9;
const SELECTION_FLY_DURATION = 1500;
// Room around a selected route fitted to the view (on top of any space
// kept for the content laid over the map).
const ROUTE_FIT_PADDING = 140;
const SELECTION_PULSE_MS = 1800;
const OVERVIEW_FLY_DURATION = 1200;
// Default cap for the initial fit and the post-deselect overview — can be
// overridden per instance (see the overviewMaxZoom prop) for containers
// too small for this to keep the whole globe in view.
const OVERVIEW_MAX_ZOOM = 4;
// The bare (circular, frameless) globe is sized around a ~380px-wide
// container; at zoom 1 the whole sphere fits inside its circular clip.
const BARE_OVERVIEW_MAX_ZOOM = 1;

// With wholeGlobe, how much of the (oversized) map container's width the
// sphere fills, and how far the container reaches past its parent.
const WHOLE_GLOBE_OVERHANG = 0.2;
const WHOLE_GLOBE_FILL = 0.92 / (1 + 2 * WHOLE_GLOBE_OVERHANG);
// An interactive whole globe's container isn't oversized (see the
// wholeGlobe prop), so the sphere leaves a margin inside it instead.
// Seen from as near as the camera is, it looks a fifth smaller than this.
const WHOLE_GLOBE_FILL_INTERACTIVE = 1.06;

// A camera looking straight down at [lng, lat], zoomed so the whole sphere
// fills `fill` of a container `width` pixels across. MapLibre scales the
// globe up by 1/cos(latitude) of the map's centre (to keep zoom levels
// consistent with the flat map), so the zoom has to allow for that.
function wholeGlobeCamera(
  lng: number,
  lat: number,
  width: number,
  fill: number,
) {
  const cosLat = Math.max(0.05, Math.cos((lat * Math.PI) / 180));
  return {
    center: [lng, lat] as [number, number],
    zoom: Math.log2((fill * width * Math.PI * cosLat) / 512),
    pitch: 0,
    bearing: 0,
  };
}

// The bare flat map's edge fade (see the flat prop): two gradients, one
// across and one down, intersected.
const FLAT_EDGE_FADE =
  "linear-gradient(to right, transparent, #000 10%, #000 90%, transparent), " +
  "linear-gradient(to bottom, transparent, #000 12%, #000 88%, transparent)";

// Clicking an individual airport flies in close enough, at a steep enough
// pitch, for MapLibre's native 3D buildings (real OpenStreetMap building
// footprints, extruded by height) to render — an actual, if only as
// detailed as OSM's own coverage of that airport, 3D view of its
// buildings, rather than a generic marker standing in for one. Lowered
// from 16: the building layer's own zoom range is widened to 0-24 below,
// so it's the underlying vector tile data's own resolution — not this
// value — that ultimately decides how much detail is visible at a given
// distance; this just means less of a fly-in is needed to reach it.
const AIRPORT_ZOOM = 15;
const AIRPORT_PITCH = 60;
const AIRPORT_FLY_DURATION = 1800;

// Idle auto-rotation, paused during any drag/rotate/pitch gesture and once
// zoomed in past the overview (selecting a flight or an airport both push
// zoom well above this, so it also naturally stays off while either is
// active, and resumes once the camera eases back out to the overview).
const SPIN_DEGREES_PER_SECOND = 4;
// Comfortably above the fitBounds zoom for most flight-log spans (even a
// fairly tight regional cluster lands around 3-4), so idle spin actually
// engages for realistic data rather than only for globe-spanning ones.
const SPIN_MAX_ZOOM = 5;

// Opening on the user's flights: how much of the space they fill, and how
// close that may bring a single short hop.
const FLIGHTS_FILL = 0.74;
const FLIGHTS_MAX_ZOOM = 6;
// How far past the whole globe's zoom still counts as looking at all of it.
const WHOLE_GLOBE_SLACK = 0.4;

// Under the dots and names, so each route ends at its airport's dot.
const UNDER_AIRPORTS = { beforeId: "airport-dots" } as object;

// "Paris (Roissy-en-France, Val-d'Oise)" → "Paris".
const shortCity = (city: string) =>
  city.replace(/\s*\(.*\)$/, "").split(",")[0];

export function FlightGlobe({
  points,
  arcs,
  bare = false,
  overviewMaxZoom = bare ? BARE_OVERVIEW_MAX_ZOOM : OVERVIEW_MAX_ZOOM,
  height = MAP_HEIGHT,
  arcColor = DEFAULT_ARC_COLOR,
  interactive = true,
  flat = false,
  wholeGlobe = false,
  fill = false,
  insetLeft = 0,
  world = false,
  onAirportClick,
}: {
  points: GlobePoint[];
  arcs: GlobeArc[];
  /** Skip the bordered/rounded card wrapper and caption styling meant for
   * a standalone card, for use where the globe should sit directly on its
   * own background instead of looking like a boxed widget. In bare mode
   * the map container is also a square (aspect-ratio: 1, tracking
   * whatever width its parent gives it) clipped to a circle, so it always
   * reads as a floating globe rather than a rectangular map, whatever the
   * zoom level — the navigation control is skipped too, since it would
   * otherwise sit in a corner the circular clip cuts off. */
  bare?: boolean;
  /** Caps how far the initial fit (and the post-deselect overview) zooms
   * in. Defaults to a cap that keeps the whole sphere inside the bare
   * globe's circle, or a closer one for the boxed map; a different
   * container size may need its own value. */
  overviewMaxZoom?: number;
  /** Pixel height of the map container outside bare mode (which sizes
   * itself via aspect-ratio instead). Defaults to the /flights layout. */
  height?: number;
  /** CSS hex color (e.g. "#38d9ff") for every flight route, applied flat
   * along the whole arc; selected and glow variants are derived from it. */
  arcColor?: string;
  /** When false, the globe is display-only: it still spins, draws its
   * routes and flies to whatever the selection context selects (e.g. the
   * landing page's example-flight tour), but ignores the pointer entirely
   * — no dragging, zooming or clicking — and scrolling over it scrolls the
   * page. Fixed for an instance's lifetime. */
  interactive?: boolean;
  /** Draw a flat (Web Mercator) map instead of the globe: no idle spin,
   * and in bare mode a wide rectangle whose edges fade into the page
   * rather than a circle. Fixed for an instance's lifetime. */
  flat?: boolean;
  /** Keep the whole sphere in view, never cut off, at the overview:
   * selecting a flight zooms (top-down, no tilt) to fit its route, or,
   * for one too long to show any closer, turns the whole globe to face it.
   * In bare mode this replaces the usual circular clip. Display-only (the
   * landing page's tour), the map container also reaches past its parent
   * on every side (with negative margins, so the layout still sees a
   * parent-sized square), leaving room for high arcs to rise off the
   * sphere. Interactive (the flights page), it stays parent-sized, since
   * overhanging would cover nearby controls, with the sphere leaving a
   * margin inside it; there the round clip only returns while the visitor
   * has zoomed in (or flown into an airport) closer than the whole globe.
   * Fixed for an instance's lifetime. */
  wholeGlobe?: boolean;
  /** Fill the parent (which must be positioned and sized) edge to edge,
   * with nothing clipped: no round frame or faded edges, so zooming in
   * just fills more of it. The caption sits over the bottom-right corner.
   * Fixed for an instance's lifetime. */
  fill?: boolean;
  /** With fill, the width in pixels covered by content laid over the
   * map's left side: the globe (and every fit) centres in the space to
   * its right. */
  insetLeft?: number;
  /** With wholeGlobe: show the whole world, rather than moving in on the
   * part of it the flights are in. */
  world?: boolean;
  /** Called with an airport's code when it's clicked (after flying in). */
  onAirportClick?: (code: string) => void;
}) {
  const { selectedFlightId: selectedId, setSelectedFlightId: onSelectId } =
    useSelection();
  const containerRef = useRef<HTMLDivElement>(null);
  const mapRef = useRef<MapLibreMap | null>(null);
  const canDraw = useSyncExternalStore(
    noopSubscribe,
    supportsWebGL2,
    () => true,
  );
  const overlayRef = useRef<MapboxOverlay | null>(null);
  const onSelectIdRef = useRef(onSelectId);
  const selectedIdRef = useRef(selectedId);
  // bare doesn't change over an instance's lifetime; captured in a ref
  // purely so the mount-once effect below can read it without needing to
  // be in that effect's dependency array.
  const bareRef = useRef(bare);
  const interactiveRef = useRef(interactive);
  const flatRef = useRef(flat);
  const wholeGlobeRef = useRef(wholeGlobe);
  const fillRef = useRef(fill);
  const insetLeftRef = useRef(insetLeft);
  // An interactive whole globe zoomed in past the point where the sphere
  // fills its container, which brings the round clip back.
  const [zoomedIn, setZoomedIn] = useState(false);
  // Set around every programmatic flyTo so the idle-spin loop below doesn't
  // fight it by nudging the center mid-animation.
  const cameraAnimatingRef = useRef(false);
  const flyToTracked = (
    map: MapLibreMap,
    options: Parameters<MapLibreMap["flyTo"]>[0],
  ) => {
    cameraAnimatingRef.current = true;
    map.once("moveend", () => {
      cameraAnimatingRef.current = false;
    });
    map.flyTo(options);
  };

  const onAirportClickRef = useRef(onAirportClick);
  useEffect(() => {
    onSelectIdRef.current = onSelectId;
    selectedIdRef.current = selectedId;
    onAirportClickRef.current = onAirportClick;
    insetLeftRef.current = insetLeft;
  });

  // Keep the view centred in the space beside any overlaid content.
  useEffect(() => {
    mapRef.current?.setPadding({
      left: fill ? insetLeft : 0,
      right: 0,
      top: 0,
      bottom: 0,
    });
  }, [fill, insetLeft]);

  // Create the map (and its deck.gl overlay) once. Data (arcs/points) and
  // selection are pushed into it imperatively via the effect below rather
  // than by recreating the map, so panning/zoom state isn't lost on every
  // flight-log change.
  useEffect(() => {
    const container = containerRef.current;
    if (!container || !canDraw) return;

    let map: MapLibreMap;
    try {
      map = new MapLibreMap({
        container,
        style: STYLE_URL,
        center: [0, 20],
        zoom: 0.5,
        // A flat map zoomed out past a single world width would just show
        // repeated copies of it side by side.
        minZoom: flatRef.current ? 0 : undefined,
        // MapLibre's own attribution control (a white bar/button over the
        // map) is off; the same credits the style requires — OpenFreeMap,
        // OpenMapTiles and OpenStreetMap — are given in the caption below
        // instead, styled to sit on the page rather than over the globe.
        attributionControl: false,
        // A phone's three pixels to the point look no sharper here than
        // two, and are more than twice as many to draw every frame.
        pixelRatio: Math.min(window.devicePixelRatio, MAX_PIXEL_RATIO),
        interactive: interactiveRef.current,
      });
    } catch {
      // Not fatal: the rest of the page carries on without the globe.
      return;
    }
    mapRef.current = map;
    if (fillRef.current) {
      map.setPadding({
        left: insetLeftRef.current,
        right: 0,
        top: 0,
        bottom: 0,
      });
    }
    // Skipped in bare mode: its container is clipped to a circle (see the
    // render below), and this control sits in a screen corner that a
    // circular clip would cut off.
    if (!bareRef.current) {
      map.addControl(new NavigationControl(), "top-right");
    }

    // Slowly spin the globe on its axis (moving the center longitude, not
    // the bearing, so it reads as the Earth turning rather than the camera
    // orbiting) whenever it's idle at the overview zoom — paused for the
    // duration of any user gesture, and skipped entirely for
    // prefers-reduced-motion.
    const prefersReducedMotion = window.matchMedia(
      "(prefers-reduced-motion: reduce)",
    ).matches;
    let userInteracting = false;
    // Scrolled off the screen (a shared map's stats are below it), it
    // rests.
    let onScreen = true;
    const visibility = new IntersectionObserver(([entry]) => {
      onScreen = entry.isIntersecting;
    });
    visibility.observe(container);
    let spinFrame = 0;
    let lastFrameTime = 0;
    // Turning only as a whole globe: moved in on the flights, it would
    // carry them out of view.
    const spinMaxZoom = () =>
      fillRef.current && wholeGlobeRef.current
        ? wholeGlobeCamera(
            0,
            map.getCenter().lat,
            Math.min(
              container.clientWidth - insetLeftRef.current,
              container.clientHeight,
            ),
            WHOLE_GLOBE_FILL_INTERACTIVE,
          ).zoom + WHOLE_GLOBE_SLACK
        : SPIN_MAX_ZOOM;
    const spinGlobe = (time: number) => {
      const deltaSeconds = lastFrameTime ? (time - lastFrameTime) / 1000 : 0;
      lastFrameTime = time;
      if (
        !userInteracting &&
        !cameraAnimatingRef.current &&
        !selectedIdRef.current &&
        !document.hidden &&
        onScreen &&
        map.getZoom() < spinMaxZoom()
      ) {
        const center = map.getCenter();
        center.lng -= SPIN_DEGREES_PER_SECOND * deltaSeconds;
        map.setCenter(center);
      }
      spinFrame = requestAnimationFrame(spinGlobe);
    };
    if (!prefersReducedMotion && !flatRef.current) {
      spinFrame = requestAnimationFrame(spinGlobe);
      const startInteracting = () => (userInteracting = true);
      const stopInteracting = () => (userInteracting = false);
      // MapLibre only fires dragstart/rotatestart/pitchstart once it has
      // recognized real gesture movement past its own threshold — in the
      // gap between the initial mousedown/touchstart and that recognition,
      // spin's per-frame setCenter() was still running, and could shift
      // the center out from under the drag handler's own reference point
      // for "how far has the pointer moved," making the drag it was about
      // to start feel like it didn't register. Pausing on the raw
      // press/release closes that gap; the gesture-specific events stay as
      // a fallback (e.g. a drag released outside the canvas).
      map.on("mousedown", startInteracting);
      map.on("touchstart", startInteracting);
      map.on("mouseup", stopInteracting);
      map.on("touchend", stopInteracting);
      map.on("dragstart", startInteracting);
      map.on("rotatestart", startInteracting);
      map.on("pitchstart", startInteracting);
      map.on("dragend", stopInteracting);
      map.on("rotateend", stopInteracting);
      map.on("pitchend", stopInteracting);
      // Scroll-wheel and pinch zooming go through MapLibre's own eased
      // zoomTo, not a drag — without pausing spin for it too, the spin
      // loop's per-frame setCenter() fights that animation every frame,
      // which is what made zooming feel broken/stuck. And like
      // dragstart, zoomstart only fires once MapLibre has recognized the
      // gesture (accumulated a few wheel ticks) — pause on the raw wheel
      // event too so a spin frame can't land in that gap and throw off
      // the "zoom around the point under the cursor" reference, the same
      // class of race fixed above for drag.
      map.on("wheel", startInteracting);
      map.on("zoomstart", startInteracting);
      map.on("zoomend", stopInteracting);
    }

    // Runs on "styledata" (fired as soon as the style JSON itself is
    // parsed — its layer list is available even though sources/tiles
    // haven't necessarily loaded yet) rather than "load" (fired only once
    // the map has actually painted its first frame): reacting on "load"
    // meant the browser had already drawn one or more frames of the
    // upstream style at full detail — every layer, all its labels and
    // terrain-style texture — before this code ran and hid most of it,
    // which showed up as a visible flash of the "wrong" map right before
    // it switched to the simplified one. Applying the same changes here
    // instead means nothing gets painted until after they're already in
    // effect.
    map.once("styledata", () => {
      map.setProjection({ type: flatRef.current ? "mercator" : "globe" });

      // The style's own 3D building layer(s) are typically gated behind a
      // minzoom tuned for street-level browsing; clear that so they're
      // free to render as soon as we fly in close on an airport, whatever
      // the upstream style's default turns out to be.
      for (const layer of map.getStyle()?.layers ?? []) {
        if (layer.type === "fill-extrusion") {
          try {
            map.setLayerZoomRange(layer.id, 0, 24);
          } catch {
            // Not fatal — worst case the layer keeps its own zoom range.
          }
        }
      }

      // Strip the basemap down to what the satellite imagery (added below)
      // doesn't already show: airports' names and the 3D buildings widened
      // above (an airport's terminals, in 3D). The imagery itself shows
      // the land, sea and each airport's physical layout (runways,
      // taxiways, stands), so the style's flat fills for those go, along
      // with everything else (landcover, roads, boundaries, place and POI
      // labels). OpenMapTiles-schema styles (which OpenFreeMap's
      // "liberty" style is one of) name the relevant vector source-layers
      // consistently: "aeroway" for the physical layout, "aerodrome_label"
      // for the airport's name.
      for (const layer of map.getStyle()?.layers ?? []) {
        const sourceLayer = (layer as { "source-layer"?: string })[
          "source-layer"
        ];
        const isAirportName =
          layer.type === "symbol" &&
          (sourceLayer === "aeroway" ||
            sourceLayer === "aerodrome_label" ||
            layer.id.includes("aeroway") ||
            layer.id.includes("aerodrome") ||
            layer.id.includes("airport"));
        const isKept =
          layer.type === "background" || layer.type === "fill-extrusion";
        if (isAirportName || isKept) continue;
        try {
          map.setLayoutProperty(layer.id, "visibility", "none");
        } catch {
          // Not fatal — worst case that layer stays visible.
        }
      }

      // The satellite imagery, under everything but the background (space,
      // made clear in bare mode below).
      const firstLayer = map
        .getStyle()
        ?.layers?.find((layer) => layer.type !== "background")?.id;
      try {
        map.addSource("satellite", {
          type: "raster",
          tiles: [SATELLITE_TILES],
          tileSize: 256,
          maxzoom: SATELLITE_MAX_ZOOM,
          attribution: SATELLITE_CREDIT,
        });
        map.addLayer(
          { id: "satellite", type: "raster", source: "satellite" },
          firstLayer,
        );
      } catch {
        // Not fatal — worst case the map shows without imagery.
      }

      // The style's own airport name label (aerodrome_label) is normally
      // tuned to only appear once reasonably zoomed in — sensible for a
      // full-detail basemap where it'd otherwise compete with everything
      // else, but since this map shows nothing else, the airport's name
      // is the one thing worth being able to read from much further out.
      // Widen it the same way as the fill-extrusion buildings above.
      for (const layer of map.getStyle()?.layers ?? []) {
        const sourceLayer = (layer as { "source-layer"?: string })[
          "source-layer"
        ];
        const isAirportLabel =
          sourceLayer === "aerodrome_label" ||
          layer.id.includes("aerodrome") ||
          layer.id.includes("airport");
        if (!isAirportLabel) continue;
        try {
          map.setLayerZoomRange(layer.id, 0, 24);
        } catch {
          // Not fatal — worst case the label keeps its own zoom range.
        }
      }

      // The "aeroway" layer(s) kept above draw the physical layout
      // (runways, taxiways, aprons, terminal footprints) but — being
      // fill/line geometry, not symbol layers — carry no text of their
      // own. Label whichever of those features actually have a name (most
      // named ones are terminals) or a ref (most stands/gates use this
      // instead of a name), sourced from that exact same vector source/
      // source-layer rather than guessing the source id, so it stays
      // correct even if OpenFreeMap changes which style/source backs it.
      const aerowayLayer = map
        .getStyle()
        ?.layers?.find(
          (layer) =>
            (layer as { "source-layer"?: string })["source-layer"] ===
            "aeroway",
        ) as { source?: string } | undefined;
      if (aerowayLayer?.source) {
        try {
          map.addLayer({
            id: "aeroway-detail-label",
            type: "symbol",
            source: aerowayLayer.source,
            "source-layer": "aeroway",
            minzoom: 12,
            filter: ["any", ["has", "name"], ["has", "ref"]],
            layout: {
              "text-field": ["coalesce", ["get", "name"], ["get", "ref"]],
              "text-size": 11,
              "text-font": ["Noto Sans Regular"],
              "symbol-placement": "point",
            },
            paint: {
              "text-color": "#dcedf7",
              "text-halo-color": "#0a1622",
              "text-halo-width": 1.2,
            },
          });
        } catch {
          // Not fatal — worst case the physical layout stays unlabeled.
        }
      }

      // In bare mode the globe sits directly on the page's own background
      // rather than a card, so the style's "space" fill (the background
      // layer, painted across the whole canvas rectangle behind the
      // sphere) would otherwise show up as a visible box around the
      // circular globe. Make it transparent so only the sphere itself —
      // real map content — is visible, at any zoom.
      if (bareRef.current) {
        for (const layer of map.getStyle()?.layers ?? []) {
          if (layer.type === "background") {
            try {
              map.setPaintProperty(layer.id, "background-opacity", 0);
            } catch {
              // Not fatal — worst case that layer keeps its own fill.
            }
          }
        }
      }
    });

    map.on("load", () => {
      // A dot for every airport flown to or from, and its name where
      // there's room (the busiest first).
      map.addSource("airports", {
        type: "geojson",
        data: { type: "FeatureCollection", features: [] },
      });
      map.addLayer({
        id: "airport-dots",
        type: "circle",
        source: "airports",
        paint: {
          "circle-radius": ["case", ["get", "dimmed"], 3, 4.5],
          "circle-color": "#ffffff",
          "circle-opacity": ["case", ["get", "dimmed"], 0.5, 1],
          "circle-stroke-width": 1.5,
          "circle-stroke-color": "#0a1622",
          "circle-stroke-opacity": ["case", ["get", "dimmed"], 0.4, 1],
        },
      });
      map.addLayer({
        id: "airport-names",
        type: "symbol",
        source: "airports",
        filter: ["!", ["get", "dimmed"]],
        layout: {
          "text-field": ["get", "label"],
          "text-size": 13,
          "text-font": ["Noto Sans Bold"],
          // Beside the dot if there's room, on the side towards the middle
          // of the flights, so names don't run off the edge of the view.
          "text-variable-anchor-offset": [
            "case",
            ["get", "east"],
            [
              "literal",
              [
                "right",
                [-0.8, 0],
                "left",
                [0.8, 0],
                "top",
                [0, 0.8],
                "bottom",
                [0, -0.8],
              ],
            ],
            [
              "literal",
              [
                "left",
                [0.8, 0],
                "right",
                [-0.8, 0],
                "top",
                [0, 0.8],
                "bottom",
                [0, -0.8],
              ],
            ],
          ],
          "text-justify": "auto",
          "symbol-sort-key": ["get", "order"],
        },
        paint: {
          "text-color": "#ffffff",
          "text-halo-color": "rgba(4, 12, 20, 0.85)",
          "text-halo-width": 1.8,
        },
      });

      // The two airports of the selected flight, always named.
      map.addSource("flight-point-labels", {
        type: "geojson",
        data: { type: "FeatureCollection", features: [] },
      });
      map.addLayer({
        id: "flight-point-labels",
        type: "symbol",
        source: "flight-point-labels",
        layout: {
          "text-field": ["get", "label"],
          "text-size": 14,
          "text-font": ["Noto Sans Bold"],
          "text-allow-overlap": true,
          // Each label sits on the side facing the route's other airport
          // (see "anchor" below), keeping both inside the view — always
          // placing them to the right pushed the eastern one off the edge,
          // clipped outright by the bare globe's circle.
          "text-offset": [
            "case",
            ["==", ["get", "anchor"], "right"],
            ["literal", [-0.8, 0]],
            ["literal", [0.8, 0]],
          ],
          "text-anchor": ["get", "anchor"],
        },
        paint: {
          "text-color": "#ffffff",
          "text-halo-color": "rgba(4, 12, 20, 0.85)",
          "text-halo-width": 1.8,
        },
      });

      const overlay = new MapboxOverlay({ interleaved: true, layers: [] });
      map.addControl(overlay);
      overlayRef.current = overlay;

      // deck.gl 9.4 notes the canvas's height once and, as the map resizes
      // the canvas itself, never again: after any change of size (a card
      // opening, a phone turned on its side) every route is drawn that much
      // too high or low. Put right here, from the canvas.
      map.on("resize", () => {
        const { width, height } = map.getCanvas();
        (
          overlay as unknown as {
            _deck?: {
              device?: {
                canvasContext?: {
                  _framebuffer?: { resize(size: [number, number]): void };
                };
              };
            };
          }
        )._deck?.device?.canvasContext?._framebuffer?.resize([width, height]);
      });

      // MapboxOverlay's own camera sync (for its interleaved picking
      // viewport, as opposed to the separately-and-correctly-synced
      // rendering path) only takes effect once its underlying Deck
      // instance finishes its own async init, which can land after our
      // initial fitBounds below — leaving pickObject() permanently
      // testing against the *construction-time* camera (here, the
      // placeholder center/zoom passed to `new MapLibreMap` above) rather
      // than wherever the map actually ends up, so a click would never
      // find anything under the cursor. Keeping it in sync ourselves on
      // every "move" closes that gap.
      // viewState is deliberately excluded from MapboxOverlayProps (the
      // library expects to own it via that same internal sync), so this
      // needs a narrow cast to set it directly.
      const setOverlayViewState = overlay.setProps.bind(overlay) as (props: {
        viewState: {
          longitude: number;
          latitude: number;
          zoom: number;
          bearing: number;
          pitch: number;
        };
      }) => void;
      const syncOverlayViewState = () => {
        const center = map.getCenter();
        setOverlayViewState({
          viewState: {
            longitude: ((center.lng + 540) % 360) - 180,
            latitude: center.lat,
            zoom: map.getZoom(),
            bearing: map.getBearing(),
            pitch: map.getPitch(),
          },
        });
      };
      map.on("move", syncOverlayViewState);
      syncOverlayViewState();

      if (
        wholeGlobeRef.current &&
        interactiveRef.current &&
        !flatRef.current &&
        !fillRef.current
      ) {
        // Clip to a circle only once the sphere has grown to the edge of
        // its container, so the switch doesn't show.
        const updateClip = () => {
          const center = map.getCenter();
          const filled = wholeGlobeCamera(
            center.lng,
            center.lat,
            container.clientWidth,
            1,
          ).zoom;
          setZoomedIn(map.getZoom() > filled);
        };
        map.on("move", updateClip);
        updateClip();
      }

      // deck.gl's own onClick prop on a layer doesn't reliably fire from
      // real MapLibre-driven clicks in interleaved mode (interaction
      // handling is delegated to MapLibre, which only forwards a subset of
      // events) — pick manually from MapLibre's click event instead, which
      // is proven reliable.
      map.on("click", (event) => {
        if (!interactiveRef.current) return;
        const hit = overlay.pickObject({
          x: event.point.x,
          y: event.point.y,
          // Easy to hit, with a fingertip too.
          radius: 10,
          layerIds: ["flight-arcs", "flight-arcs-selected", "flight-points"],
        });

        if (hit?.layer?.id === "flight-points") {
          const point = hit.object as GlobePoint | undefined;
          if (point) {
            flyToTracked(map, {
              center: [point.lng, point.lat],
              zoom: AIRPORT_ZOOM,
              pitch: AIRPORT_PITCH,
              duration: AIRPORT_FLY_DURATION,
            });
            onAirportClickRef.current?.(point.code);
          }
          return;
        }

        const hitId = (hit?.object as GlobeArc | undefined)?.id ?? null;
        onSelectIdRef.current(
          hitId && selectedIdRef.current !== hitId ? hitId : null,
        );
      });
    });

    // A flat map filling the page never zooms out so far that the world
    // stops filling it (leaving empty space, or copies side by side).
    const fitFlatMinZoom = () => {
      if (!fillRef.current || !flatRef.current) return;
      const size = Math.max(container.clientWidth, container.clientHeight);
      map.setMinZoom(Math.max(0, Math.log2(size / 512)));
    };
    fitFlatMinZoom();
    const resizeObserver = new ResizeObserver(() => {
      map.resize();
      fitFlatMinZoom();
    });
    resizeObserver.observe(container);

    return () => {
      cancelAnimationFrame(spinFrame);
      resizeObserver.disconnect();
      visibility.disconnect();
      map.remove();
      mapRef.current = null;
      overlayRef.current = null;
    };
    // Intentionally created once; see the effect below for how
    // points/arcs/selection stay in sync afterward.
  }, [canDraw]);

  // Push arcs/points into the deck.gl overlay and the label source whenever
  // the flight data or selection changes, and fit the view to them the
  // first time they arrive.
  const hasFitRef = useRef(false);
  // The selection the camera was last moved for, so a change that isn't a
  // selection change (e.g. picking a new route color) redraws the layers
  // without also flying the camera anywhere.
  const cameraSelectionRef = useRef<string | null>(null);
  const cameraWorldRef = useRef(world);
  const pulseFrameRef = useRef(0);
  useEffect(() => () => cancelAnimationFrame(pulseFrameRef.current), []);
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;

    const apply = () => {
      if (!overlayRef.current) return;

      const selectedArc = arcs.find((arc) => arc.id === selectedId) ?? null;
      const highlightedCodes = selectedArc
        ? new Set([selectedArc.fromCode, selectedArc.toCode])
        : new Set<string>();
      const arcColors = resolveArcColors(arcColor);
      // deck.gl has no native bloom/glow — approximated here with a wide,
      // low-opacity layer under a thin, bright one, purely via alpha
      // blending. The glow sits at the exact same ground position as its
      // core counterpart, so under the globe's real depth testing they'd
      // tie on depth and flicker (whichever fragment happened to win
      // varying frame to frame, worse once the camera is continuously
      // moving during idle spin) — depthWriteEnabled: false keeps the glow
      // from contesting that tie while still letting it be occluded by
      // real geometry like the globe itself.
      //
      // The selected route gets its own pair of layers rather than a
      // per-arc accessor function: deck.gl only re-runs accessor functions
      // when the data or an updateTriggers entry changes, so a function
      // would silently keep drawing the old color/selection. Constant
      // values (like these) are compared directly and always apply.
      // On the flat map, routes are straight lines rather than arcs, each
      // taking the shorter way round: one crossing the Pacific ends past
      // ±180° (on the map's next copy of the world) rather than cutting
      // back across the whole map.
      const lineEnd = (d: GlobeArc): [number, number] => {
        const delta = d.endLng - d.startLng;
        return [
          d.endLng - (delta > 180 ? 360 : delta < -180 ? -360 : 0),
          d.endLat,
        ];
      };
      const buildArcLayers = (
        id: string,
        data: GlobeArc[],
        coreColor: [number, number, number, number],
        glowColor: [number, number, number, number],
        coreWidth: number,
        glowWidth: number,
      ): (ArcLayer<GlobeArc> | LineLayer<GlobeArc>)[] =>
        flatRef.current
          ? [
              new LineLayer<GlobeArc>({
                id: `${id}-glow`,
                ...UNDER_AIRPORTS,
                data,
                pickable: false,
                parameters: { depthWriteEnabled: false },
                getSourcePosition: (d) => [d.startLng, d.startLat],
                getTargetPosition: lineEnd,
                getColor: glowColor,
                getWidth: glowWidth,
                widthUnits: "pixels",
              }),
              new LineLayer<GlobeArc>({
                id,
                ...UNDER_AIRPORTS,
                data,
                pickable: true,
                getSourcePosition: (d) => [d.startLng, d.startLat],
                getTargetPosition: lineEnd,
                getColor: coreColor,
                getWidth: coreWidth,
                widthUnits: "pixels",
              }),
            ]
          : [
              new ArcLayer<GlobeArc>({
                id: `${id}-glow`,
                ...UNDER_AIRPORTS,
                data,
                pickable: false,
                greatCircle: true,
                // GlobeView back-face-culls by default, which hides an arc's
                // tube geometry from most angles unless culling is disabled.
                parameters: { cullMode: "none", depthWriteEnabled: false },
                getSourcePosition: (d) => [d.startLng, d.startLat],
                getTargetPosition: (d) => [d.endLng, d.endLat],
                getSourceColor: glowColor,
                getTargetColor: glowColor,
                getWidth: glowWidth,
                getHeight: 0.35,
                widthUnits: "pixels",
              }),
              new ArcLayer<GlobeArc>({
                id,
                ...UNDER_AIRPORTS,
                data,
                pickable: true,
                greatCircle: true,
                parameters: { cullMode: "none" },
                getSourcePosition: (d) => [d.startLng, d.startLat],
                getTargetPosition: (d) => [d.endLng, d.endLat],
                getSourceColor: coreColor,
                getTargetColor: coreColor,
                getWidth: coreWidth,
                getHeight: 0.35,
                widthUnits: "pixels",
              }),
            ];
      const pointLayer = new ScatterplotLayer<GlobePoint>({
        id: "flight-points",
        data: points,
        pickable: true,
        parameters: { cullMode: "none", depthWriteEnabled: false },
        getPosition: (d) => [d.lng, d.lat],
        getFillColor: MARKER_HIT_TARGET,
        getRadius: 6,
        radiusUnits: "pixels",
      });

      // pulse (0-1) swells the selected route's glow; see the selection
      // pulse below.
      // Made once, so the pulse below doesn't have every other route drawn
      // up afresh each frame.
      // Each route once, by its latest flight, however often it was flown:
      // laid over each other, their glows would add up to one thick band.
      const routeKey = (arc: GlobeArc) =>
        [arc.fromCode, arc.toCode].sort().join();
      const byRoute = new Map<string, GlobeArc>();
      for (const arc of arcs) {
        if (!byRoute.has(routeKey(arc))) byRoute.set(routeKey(arc), arc);
      }
      if (selectedArc) byRoute.delete(routeKey(selectedArc));
      const otherArcs = [...byRoute.values()];
      const selectedArcs = selectedArc ? [selectedArc] : [];
      const renderLayers = (pulse: number) => {
        const [r, g, b, a] = arcColors.glowSelected;
        overlayRef.current?.setProps({
          layers: [
            ...buildArcLayers(
              "flight-arcs",
              otherArcs,
              selectedArc ? arcColors.dimmed : arcColors.base,
              selectedArc ? arcColors.glowDimmed : arcColors.glow,
              2.2,
              8,
            ),
            ...buildArcLayers(
              "flight-arcs-selected",
              selectedArcs,
              arcColors.selected,
              [r, g, b, Math.round(a + (230 - a) * pulse)],
              3.5 + 1.5 * pulse,
              12 + 16 * pulse,
            ),
            pointLayer,
          ],
        });
      };
      cancelAnimationFrame(pulseFrameRef.current);
      renderLayers(0);

      const labelSource = map.getSource("flight-point-labels") as
        GeoJSONSource | undefined;
      if (labelSource) {
        labelSource.setData({
          type: "FeatureCollection",
          features: points
            .filter((point) => highlightedCodes.has(point.code))
            .map((point) => ({
              type: "Feature",
              properties: {
                label: `${shortCity(point.city)} (${point.code})`,
                // The western airport's label reads rightward (toward the
                // eastern one), and vice versa.
                anchor:
                  selectedArc &&
                  point.lng > Math.min(selectedArc.startLng, selectedArc.endLng)
                    ? "right"
                    : "left",
              },
              geometry: { type: "Point", coordinates: [point.lng, point.lat] },
            })),
        });
      }

      const [middleLng] = flightsArea(points, arcs)?.centre ?? [0];
      const visits = new Map<string, number>();
      for (const { fromCode, toCode } of arcs) {
        visits.set(fromCode, (visits.get(fromCode) ?? 0) + 1);
        visits.set(toCode, (visits.get(toCode) ?? 0) + 1);
      }
      (map.getSource("airports") as GeoJSONSource | undefined)?.setData({
        type: "FeatureCollection",
        features: points.map((point) => ({
          type: "Feature",
          properties: {
            label: `${shortCity(point.city)} (${point.code})`,
            east: ((point.lng - middleLng + 540) % 360) - 180 > 0,
            order: -(visits.get(point.code) ?? 0),
            // While a flight is selected, the others stand back; its own
            // two are named by the layer above.
            dimmed: selectedArc !== null && !highlightedCodes.has(point.code),
          },
          geometry: { type: "Point", coordinates: [point.lng, point.lat] },
        })),
      });
      if (map.getLayer("airport-names")) {
        map.setLayoutProperty(
          "airport-names",
          "visibility",
          selectedArc ? "none" : "visible",
        );
      }

      const container = containerRef.current;
      // Filling the page, the sphere fits the open space beside the
      // overlaid content (and the page's height).
      const globeSpace = container
        ? fillRef.current
          ? Math.min(
              container.clientWidth - insetLeftRef.current,
              container.clientHeight,
            )
          : container.clientWidth
        : 380;
      const wholeCamera = (pts: { lng: number; lat: number }[]) =>
        wholeGlobeCamera(
          ...sphericalCentre(pts),
          globeSpace,
          interactiveRef.current
            ? WHOLE_GLOBE_FILL_INTERACTIVE
            : WHOLE_GLOBE_FILL,
        );

      // The camera fitting a selected route: its whole great circle
      // (sampled, so an arc bowing towards a pole stays in view), padded,
      // looking straight down. A route too long to show any closer than
      // the whole globe gets the whole globe, turned to face it.
      const routeCamera = (arc: GlobeArc) => {
        const whole = wholeCamera([
          { lng: arc.startLng, lat: arc.startLat },
          { lng: arc.endLng, lat: arc.endLat },
        ]);
        const samples = greatCircle(arc, 16);
        const lngs = samples.map(([lng]) => lng);
        const lats = samples.map(([, lat]) => lat);
        const fit = map.cameraForBounds(
          new LngLatBounds(
            [Math.min(...lngs), Math.min(...lats)],
            [Math.max(...lngs), Math.max(...lats)],
          ),
          { padding: ROUTE_FIT_PADDING, maxZoom: SELECTION_MAX_ZOOM },
        );
        if (!fit?.center || fit.zoom === undefined) return whole;
        if (!flatRef.current && fit.zoom <= whole.zoom) return whole;
        return { center: fit.center, zoom: fit.zoom, bearing: 0, pitch: 0 };
      };

      // With nothing selected: the part of the world the flights are in,
      // or all of it if asked for, or if that's where they are.
      const overviewCamera = () => {
        const whole = wholeCamera(points);
        const area = world ? null : flightsArea(points, arcs);
        if (!area) return whole;
        if (flatRef.current) {
          const fit = map.cameraForBounds(
            new LngLatBounds([area.west, area.south], [area.east, area.north]),
            { padding: ROUTE_FIT_PADDING, maxZoom: FLIGHTS_MAX_ZOOM },
          );
          return fit?.center && fit.zoom !== undefined
            ? { center: fit.center, zoom: fit.zoom, bearing: 0, pitch: 0 }
            : whole;
        }
        // Seen from straight above, something this far from the middle
        // reaches the sine of that angle towards the sphere's edge.
        const camera = wholeGlobeCamera(...area.centre, globeSpace, 1);
        const reach = Math.sin((Math.max(area.reach, 0.5) * Math.PI) / 180);
        return {
          ...camera,
          zoom: Math.max(
            whole.zoom,
            Math.min(
              FLIGHTS_MAX_ZOOM,
              camera.zoom + Math.log2(FLIGHTS_FILL / reach),
            ),
          ),
        };
      };

      // The first view: all the flights, or straight onto the one already
      // selected when the page opens with one (from a Flight Log link).
      if (!hasFitRef.current && points.length > 0 && wholeGlobeRef.current) {
        hasFitRef.current = true;
        map.jumpTo(selectedArc ? routeCamera(selectedArc) : overviewCamera());
        cameraSelectionRef.current = selectedId;
        cameraWorldRef.current = world;
        return;
      }
      if (!hasFitRef.current && points.length > 0) {
        hasFitRef.current = true;
        const lngs = points.map((p) => p.lng);
        const lats = points.map((p) => p.lat);
        const bounds: LngLatBoundsLike = [
          [Math.min(...lngs), Math.min(...lats)],
          [Math.max(...lngs), Math.max(...lats)],
        ];
        map.fitBounds(bounds, {
          padding: 60,
          duration: 0,
          maxZoom: overviewMaxZoom,
        });
        // With a flight already selected, carry on to fly in on it.
        if (!selectedArc) {
          cameraSelectionRef.current = selectedId;
          return;
        }
      }

      if (
        selectedId === cameraSelectionRef.current &&
        world === cameraWorldRef.current
      ) {
        return;
      }
      cameraSelectionRef.current = selectedId;
      cameraWorldRef.current = world;

      // Newly selected: pulse the route's glow a couple of times while the
      // camera flies to it, fading out as it arrives.
      if (
        selectedArc &&
        !window.matchMedia("(prefers-reduced-motion: reduce)").matches
      ) {
        const pulseStart = performance.now();
        const tick = (now: number) => {
          const t = Math.min(1, (now - pulseStart) / SELECTION_PULSE_MS);
          renderLayers(Math.sin(Math.PI * 2 * t) ** 2 * (1 - t));
          if (t < 1) pulseFrameRef.current = requestAnimationFrame(tick);
        };
        pulseFrameRef.current = requestAnimationFrame(tick);
      }

      if (wholeGlobeRef.current) {
        // Zoom to fit the selected route, or back out to all of them.
        if (points.length === 0) return;
        const camera = selectedArc
          ? routeCamera(selectedArc)
          : overviewCamera();
        flyToTracked(map, {
          ...camera,
          duration: selectedArc
            ? SELECTION_FLY_DURATION
            : OVERVIEW_FLY_DURATION,
        });
      } else if (selectedArc) {
        const lngs = [selectedArc.startLng, selectedArc.endLng];
        const lats = [selectedArc.startLat, selectedArc.endLat];
        const bounds = new LngLatBounds([
          Math.min(...lngs),
          Math.min(...lats),
          Math.max(...lngs),
          Math.max(...lats),
        ]);
        const camera = map.cameraForBounds(bounds, {
          padding: SELECTION_PADDING,
          pitch: flatRef.current ? 0 : SELECTION_PITCH,
          maxZoom: SELECTION_MAX_ZOOM,
        });
        flyToTracked(map, {
          center: camera?.center ?? [
            (selectedArc.startLng + selectedArc.endLng) / 2,
            (selectedArc.startLat + selectedArc.endLat) / 2,
          ],
          zoom: camera?.zoom ?? SELECTION_MAX_ZOOM,
          bearing: camera?.bearing ?? 0,
          pitch: flatRef.current ? 0 : SELECTION_PITCH,
          duration: SELECTION_FLY_DURATION,
        });
      } else if (points.length > 0) {
        const lngs = points.map((p) => p.lng);
        const lats = points.map((p) => p.lat);
        const overviewBounds: LngLatBoundsLike = [
          [Math.min(...lngs), Math.min(...lats)],
          [Math.max(...lngs), Math.max(...lats)],
        ];
        const camera = map.cameraForBounds(overviewBounds, {
          padding: 60,
          maxZoom: overviewMaxZoom,
        });
        if (camera) {
          flyToTracked(map, {
            ...camera,
            pitch: 0,
            duration: OVERVIEW_FLY_DURATION,
          });
        }
      }
    };

    // The overlay only exists once the map's "load" handler above has run.
    // Not map.isStyleLoaded(): that stays false while any tiles are still
    // loading (nearly always, mid-spin), and "load" has long since fired
    // by then, so an update deferred to it would silently never apply.
    if (overlayRef.current) apply();
    else map.once("load", apply);
  }, [arcs, points, selectedId, overviewMaxZoom, arcColor, world]);

  return (
    <div
      className={
        fill
          ? "absolute inset-0"
          : bare
            ? ""
            : "overflow-hidden rounded-2xl border border-black/[.08] dark:border-white/[.145]"
      }
    >
      <div
        ref={containerRef}
        style={
          fill
            ? { width: "100%", height: "100%" }
            : bare && wholeGlobe && !flat && interactive
              ? {
                  aspectRatio: "1",
                  borderRadius: zoomedIn ? "50%" : undefined,
                  overflow: zoomedIn ? "hidden" : undefined,
                }
              : bare && wholeGlobe && !flat
                ? {
                    aspectRatio: "1",
                    width: `${100 * (1 + 2 * WHOLE_GLOBE_OVERHANG)}%`,
                    margin: `${-100 * WHOLE_GLOBE_OVERHANG}%`,
                    pointerEvents: interactive ? undefined : "none",
                  }
                : bare && flat
                  ? {
                      aspectRatio: "16 / 10",
                      overflow: "hidden",
                      // Fades out towards every edge, so the map's rectangle
                      // melts into the page rather than reading as a box.
                      maskImage: FLAT_EDGE_FADE,
                      WebkitMaskImage: FLAT_EDGE_FADE,
                      maskComposite: "intersect",
                      WebkitMaskComposite: "source-in",
                      pointerEvents: interactive ? undefined : "none",
                    }
                  : bare
                    ? {
                        aspectRatio: "1",
                        borderRadius: "50%",
                        overflow: "hidden",
                        pointerEvents: interactive ? undefined : "none",
                      }
                    : {
                        height,
                        pointerEvents: interactive ? undefined : "none",
                      }
        }
      >
        {!canDraw && (
          <p className="flex h-full items-center justify-center p-8 text-center text-xs text-white/50">
            The globe needs WebGL, which is switched off in this browser.
          </p>
        )}
      </div>
      <p
        className={
          fill
            ? "pointer-events-auto absolute bottom-0 right-0 max-w-xl px-6 py-2 text-right text-[11px] text-white/40"
            : bare
              ? "px-1 py-1.5 text-[11px] text-white/40"
              : "px-3 py-1.5 text-[11px] text-zinc-600"
        }
      >
        {interactive &&
          `Drag to ${flat ? "move" : "rotate"}, scroll to zoom, click a flight for its route, click an airport to fly into its real 3D buildings${onAirportClick ? " and look it up below" : ""}. `}
        Imagery &copy; {SATELLITE_CREDIT}. Map data &copy;{" "}
        <a
          href="https://www.openstreetmap.org/copyright"
          className="underline"
          target="_blank"
          rel="noopener noreferrer"
        >
          OpenStreetMap
        </a>{" "}
        contributors,{" "}
        <a
          href="https://www.openmaptiles.org/"
          className="underline"
          target="_blank"
          rel="noopener noreferrer"
        >
          &copy; OpenMapTiles
        </a>
        , tiles via{" "}
        <a
          href="https://openfreemap.org/"
          className="underline"
          target="_blank"
          rel="noopener noreferrer"
        >
          OpenFreeMap
        </a>
        .
      </p>
    </div>
  );
}
