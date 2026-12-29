"use client";

import { geoGraticule, geoOrthographic, geoPath } from "d3-geo";
import { useEffect, useRef } from "react";
import { landShapes } from "./land-shapes";
import {
  imageryLevel,
  onTileLoad,
  prefetchView,
  prefetchWorld,
  renderImagery,
  SATELLITE_CREDIT,
} from "./satellite-tiles";
import styles from "./home.module.css";

export type MiniGlobeRoute = {
  startLat: number;
  startLng: number;
  endLat: number;
  endLng: number;
};

/** Where the globe last faced, and how far it was zoomed in, kept by the
 * caller so a new globe (the tour card is rebuilt for every flight) turns
 * on from there. */
export type MiniGlobeView = { lat: number; lon: number; zoom: number } | null;

const TURN_MS = 1100;
const DRAW_MS = 900;
const FLIGHT_MS = 3600;
const RAD = Math.PI / 180;
// How much of the globe's width a zoomed-in route spans, and the furthest
// it zooms in: a view some 700 miles across, so even a hop of a few dozen
// miles has coasts and country around it to show where it is.
const ROUTE_SPAN = 0.55;
const MAX_ZOOM = 10;

// Under the satellite imagery, until its tiles arrive (or if they can't):
// a plain map in natural colours, with lines of latitude and longitude so
// that it reads as a globe even with no coast in view.
const WATER = "#2f5d86";
const LAND = "#6f8159";
const COAST = "rgba(236, 240, 220, 0.55)";
const GRID = "rgba(255, 255, 255, 0.16)";

let land: GeoJSON.MultiPolygon | null = null;

type Vec = [number, number, number];
const toVec = (lat: number, lon: number): Vec => [
  Math.cos(lat * RAD) * Math.cos(lon * RAD),
  Math.cos(lat * RAD) * Math.sin(lon * RAD),
  Math.sin(lat * RAD),
];
const toLatLon = ([x, y, z]: Vec) => ({
  lat: Math.atan2(z, Math.hypot(x, y)) / RAD,
  lon: Math.atan2(y, x) / RAD,
});
// Spherical interpolation between two unit vectors.
function slerp(a: Vec, b: Vec, t: number): Vec {
  const dot = Math.max(
    -1,
    Math.min(1, a[0] * b[0] + a[1] * b[1] + a[2] * b[2]),
  );
  const omega = Math.acos(dot);
  if (omega < 1e-6) return a;
  const sa = Math.sin((1 - t) * omega) / Math.sin(omega);
  const sb = Math.sin(t * omega) / Math.sin(omega);
  return [sa * a[0] + sb * b[0], sa * a[1] + sb * b[1], sa * a[2] + sb * b[2]];
}
const ease = (t: number) => 1 - Math.pow(1 - Math.min(1, Math.max(0, t)), 3);

// A small globe for the landing page's example-flight tour, in the Flight
// Map's satellite imagery, the current flight's route as a
// glowing great-circle arc between its two airports, drawn in as each
// flight arrives, then filling in brightly from the departure airport over
// and over, like the flight's progress. The globe turns (and zooms) to face
// each new route. Canvas 2D; holds still, without the turning or the
// filling, under prefers-reduced-motion.
export function MiniGlobe({
  route,
  color,
  viewRef,
}: {
  route: MiniGlobeRoute;
  color: string;
  viewRef: React.RefObject<MiniGlobeView>;
}) {
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    const ctx = canvas?.getContext("2d");
    if (!canvas || !ctx) return;
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    const a = toVec(route.startLat, route.startLng);
    const b = toVec(route.endLat, route.endLng);
    // Zoomed in until the route spans a good part of the globe, so a short
    // hop is still clearly visible; a long one keeps the whole globe.
    const halfAngle =
      Math.acos(
        Math.max(-1, Math.min(1, a[0] * b[0] + a[1] * b[1] + a[2] * b[2])),
      ) / 2;
    const targetZoom = Math.min(
      MAX_ZOOM,
      Math.max(1, ROUTE_SPAN / Math.max(1e-4, Math.sin(halfAngle))),
    );
    // Face the middle of the route (zoomed out, tipped a little towards
    // the equator, which reads better than looking straight down on a
    // pole; zoomed in, straight at it).
    const mid = toLatLon(slerp(a, b, 0.5));
    const target = toVec(mid.lat * (1 - 0.2 / targetZoom), mid.lon);
    const from = viewRef.current
      ? toVec(viewRef.current.lat, viewRef.current.lon)
      : target;
    const fromZoom = viewRef.current?.zoom ?? targetZoom;
    // Between two zoomed-in views far apart, zoom out on the way, like a
    // flight leaving one airport for the other, rather than racing across
    // the surface (in log terms, more the further apart they are).
    const travel = Math.acos(
      Math.max(
        -1,
        Math.min(
          1,
          from[0] * target[0] + from[1] * target[1] + from[2] * target[2],
        ),
      ),
    );
    const dip = Math.min(
      Math.log(Math.min(fromZoom, targetZoom)),
      2.5 * travel,
    );
    // Zooming out and back in takes a little longer than just turning.
    const turnMs = TURN_MS * (1 + 0.25 * dip);
    const zoomAt = (t: number) =>
      Math.max(
        1,
        Math.exp(
          (1 - t) * Math.log(fromZoom) +
            t * Math.log(targetZoom) -
            dip * Math.sin(Math.PI * t),
        ),
      );
    const path = Array.from({ length: 65 }, (_, i) => slerp(a, b, i / 64));
    const start = performance.now();

    // Esri World Imagery, as in the Flight Map (satellite-tiles.ts), drawn
    // into its own canvas, redrawn only when the view moves or another
    // tile arrives.
    const imagery = document.createElement("canvas");
    const imageryCtx = imagery.getContext("2d");
    let pixels: ImageData | null = null;
    let tileVersion = 0;
    let imageryKey = "";
    prefetchWorld();
    {
      // The tiles the route's view will need, while the globe turns to it.
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      const w = Math.round(canvas.clientWidth * dpr);
      const windowR = w / 2 - 2 * dpr;
      if (w >= 16) {
        const target0 = toLatLon(target);
        prefetchView({
          size: w,
          radius: windowR * targetZoom,
          windowRadius: windowR,
          lat: target0.lat,
          lon: target0.lon,
          level: imageryLevel(windowR * targetZoom),
        });
      }
    }

    const draw = (now: number) => {
      const size = canvas.clientWidth;
      // Not laid out yet (or hidden): nothing to draw.
      if (size < 16) return;
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      if (canvas.width !== Math.round(size * dpr)) {
        canvas.width = Math.round(size * dpr);
        canvas.height = Math.round(size * dpr);
      }
      const elapsed = still ? Infinity : now - start;
      const turned = ease(elapsed / turnMs);
      const centre = toLatLon(slerp(from, target, turned));
      const zoom = still ? targetZoom : zoomAt(turned);
      viewRef.current = { ...centre, zoom };
      const lat0 = centre.lat * RAD;
      const lon0 = centre.lon * RAD;
      const sin0 = Math.sin(lat0);
      const cos0 = Math.cos(lat0);
      const w = canvas.width;
      // The window the globe is seen through, and the sphere's radius
      // (larger than the window once zoomed in).
      const windowR = w / 2 - 2 * dpr;
      const r = windowR * zoom;
      const c = w / 2;
      // Orthographic projection; z > 0 is the facing hemisphere.
      const project = (lat: number, lon: number) => {
        const cl = Math.cos(lat);
        const dl = lon - lon0;
        return {
          x: c + r * cl * Math.sin(dl),
          y: c - r * (cos0 * Math.sin(lat) - sin0 * cl * Math.cos(dl)),
          z: sin0 * Math.sin(lat) + cos0 * cl * Math.cos(dl),
        };
      };

      ctx.clearRect(0, 0, w, w);
      // Everything inside the round window.
      ctx.save();
      ctx.beginPath();
      ctx.arc(c, c, windowR, 0, Math.PI * 2);
      ctx.clip();
      // The sphere's seas, then the land on them, clipped at the horizon.
      const projection = geoOrthographic()
        .rotate([-centre.lon, -centre.lat])
        .scale(r)
        .translate([c, c])
        .clipAngle(90);
      const shape = geoPath(projection, ctx);
      ctx.fillStyle = WATER;
      ctx.beginPath();
      shape({ type: "Sphere" });
      ctx.fill();
      land ??= landShapes();
      ctx.fillStyle = LAND;
      ctx.beginPath();
      shape(land);
      ctx.fill();
      ctx.strokeStyle = COAST;
      ctx.lineWidth = 0.7 * dpr;
      ctx.stroke();
      const spacing = zoom > 5 ? 2 : zoom > 2 ? 5 : 15;
      ctx.strokeStyle = GRID;
      ctx.beginPath();
      shape(geoGraticule().step([spacing, spacing])());
      ctx.stroke();
      // The imagery over them, wherever it has arrived. Closer tiles are
      // only fetched once the globe has finished turning (until then, the
      // nearest lower level's stand in), rather than at every zoom level
      // it passes through.
      if (imageryCtx) {
        const level = imageryLevel(r);
        const key = `${w}|${centre.lat}|${centre.lon}|${zoom}|${tileVersion}`;
        if (key !== imageryKey) {
          imageryKey = key;
          if (imagery.width !== w) {
            imagery.width = w;
            imagery.height = w;
            pixels = null;
          }
          pixels ??= imageryCtx.createImageData(w, w);
          renderImagery(
            pixels,
            {
              size: w,
              radius: r,
              windowRadius: windowR,
              lat: centre.lat,
              lon: centre.lon,
              level,
            },
            turned >= 1 || level <= 3,
          );
          imageryCtx.putImageData(pixels, 0, 0);
        }
        ctx.drawImage(imagery, 0, 0);
      }

      // The route, drawn in from the departure airport, the far side hidden.
      const drawn = ease((elapsed - turnMs * 0.5) / DRAW_MS);
      const upto = Math.round(drawn * (path.length - 1));
      const pts = path.map((v) => {
        const { lat, lon } = toLatLon(v);
        return project(lat * RAD, lon * RAD);
      });
      const stroke = (width: number, alpha: number, to = upto) => {
        ctx.strokeStyle = color;
        ctx.globalAlpha = alpha;
        ctx.lineWidth = width * dpr;
        ctx.lineCap = "round";
        ctx.beginPath();
        let pen = false;
        for (let i = 0; i <= to; i++) {
          const p = pts[i];
          if (p.z <= 0) {
            pen = false;
            continue;
          }
          if (pen) ctx.lineTo(p.x, p.y);
          else ctx.moveTo(p.x, p.y);
          pen = true;
        }
        ctx.stroke();
      };
      const last = pts.length - 1;
      if (upto > 0) {
        stroke(5, 0.22);
        if (!still && drawn >= 1) {
          // Once drawn, the flight fills the route in from the departure
          // airport, over and over: faint, then bright up to how far it
          // has got, holding a moment at the end of each run.
          const along =
            ((elapsed - turnMs * 0.5 - DRAW_MS) % FLIGHT_MS) / FLIGHT_MS;
          stroke(1.6, 0.35);
          stroke(2, 1, Math.round(Math.min(1, along / 0.8) * last));
        } else {
          stroke(1.6, 1);
        }
      }
      ctx.globalAlpha = 1;
      for (const p of [pts[0], pts[pts.length - 1]]) {
        if (p.z <= 0) continue;
        ctx.fillStyle = color;
        ctx.beginPath();
        ctx.arc(p.x, p.y, 2.6 * dpr, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = "white";
        ctx.beginPath();
        ctx.arc(p.x, p.y, 1.1 * dpr, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.restore();
      // Zoomed in, a faint rim keeps the window reading as a lens on the
      // globe rather than a flat disc.
      if (zoom > 1.05) {
        ctx.strokeStyle = "rgba(255, 255, 255, 0.35)";
        ctx.globalAlpha = Math.min(1, zoom - 1);
        ctx.lineWidth = dpr;
        ctx.beginPath();
        ctx.arc(c, c, windowR, 0, Math.PI * 2);
        ctx.stroke();
        ctx.globalAlpha = 1;
      }
    };

    const unsubscribe = onTileLoad(() => {
      tileVersion++;
      // Held still, nothing else redraws it.
      if (still) draw(performance.now());
    });
    if (still) {
      draw(performance.now());
      return unsubscribe;
    }
    let frame = 0;
    const tick = (now: number) => {
      draw(now);
      frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => {
      cancelAnimationFrame(frame);
      unsubscribe();
    };
  }, [route, color, viewRef]);

  return (
    <div className="flex flex-col items-center gap-1">
      <canvas ref={canvasRef} className={styles.miniGlobe} aria-hidden="true" />
      <p
        className={styles.miniGlobeCredit}
        title={`Imagery © ${SATELLITE_CREDIT}`}
      >
        Imagery &copy; Esri, Maxar, Earthstar Geographics
      </p>
    </div>
  );
}
