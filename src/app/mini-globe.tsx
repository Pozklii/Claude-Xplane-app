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
// Turning it by hand: how quickly it glides to a stop once let go, how
// quickly a zoomed-in one opens out to the whole world, how far a pointer
// moves before it counts as a drag, how far an arrow key turns it, and how
// near the poles it can be tipped.
const GLIDE_MS = 380;
const OPEN_MS = 220;
const DRAG_PX = 4;
const KEY_TURN = 12;
const MAX_TIP = 80;
// How much of the globe's width a zoomed-in route spans, and the furthest
// it zooms in: a view some 700 miles across, so even a hop of a few dozen
// miles has coasts and country around it to show where it is.
const ROUTE_SPAN = 0.55;
const MAX_ZOOM = 10;

// While the globe moves, its imagery is drawn at most this many pixels
// across and scaled up, as drawing it in full takes too long to keep up
// with the screen; once still, it fades to full detail. Tiles arriving
// then are drawn in together this often, not one by one.
const MOVING_SIZE = 240;
const SHARPEN_MS = 250;
const TILES_MS = 200;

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
// filling, under prefers-reduced-motion. Visitors can turn it themselves, by
// dragging it or with the arrow keys; onTurning says when they start and
// stop, so the tour can wait for them.
export function MiniGlobe({
  route,
  color,
  viewRef,
  onTurning,
}: {
  route: MiniGlobeRoute;
  color: string;
  viewRef: React.RefObject<MiniGlobeView>;
  /** Keep it the same function between renders. */
  onTurning?: (turning: boolean) => void;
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
    // The finished globe without its route: kept, and only drawn again when
    // the view moves or a tile arrives, as drawing the map is slow and the
    // route's animation runs all the time.
    const base = document.createElement("canvas");
    const baseCtx = base.getContext("2d");
    let baseKey = "";
    let drawnTiles = 0;
    let tilesAt = 0;
    // The last view drawn while moving, fading out over the sharp one.
    const soft = document.createElement("canvas");
    const softCtx = soft.getContext("2d");
    let wasMoving = false;
    let sharpAt = -Infinity;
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

    // Where the visitor has turned it to, once they have; it then stays
    // theirs until the next flight's globe.
    let hand: { lat: number; lon: number; zoom: number } | null = null;
    let drag: { id: number; x: number; y: number; at: number } | null = null;
    let dragging = false;
    // Degrees per millisecond, for the glide after letting go.
    let speed = { lat: 0, lon: 0 };
    let lastFrame = start;

    const turnBy = (lat: number, lon: number) => {
      hand ??= { ...(viewRef.current ?? { ...toLatLon(target), zoom: 1 }) };
      hand.lat = Math.max(-MAX_TIP, Math.min(MAX_TIP, hand.lat + lat));
      hand.lon = ((((hand.lon + lon + 180) % 360) + 360) % 360) - 180;
      if (still) hand.zoom = 1;
    };
    const glide = (now: number) => {
      const dt = Math.min(64, now - lastFrame);
      lastFrame = now;
      if (!hand) return;
      // A close-up opens out, so there's a whole world to turn.
      hand.zoom = Math.exp(Math.log(hand.zoom) * Math.exp(-dt / OPEN_MS));
      if (hand.zoom < 1.002) hand.zoom = 1;
      if (dragging) return;
      turnBy(speed.lat * dt, speed.lon * dt);
      const slow = Math.exp(-dt / GLIDE_MS);
      speed = { lat: speed.lat * slow, lon: speed.lon * slow };
      if (Math.hypot(speed.lat, speed.lon) < 0.002) speed = { lat: 0, lon: 0 };
    };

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
      glide(now);
      const turned = hand ? 1 : ease(elapsed / turnMs);
      const centre = hand
        ? { lat: hand.lat, lon: hand.lon }
        : toLatLon(slerp(from, target, turned));
      const zoom = hand ? hand.zoom : still ? targetZoom : zoomAt(turned);
      const moving =
        turned < 1 ||
        (hand !== null &&
          (dragging || hand.zoom > 1 || speed.lat !== 0 || speed.lon !== 0));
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
      if (moving || still || now - tilesAt > TILES_MS) {
        if (drawnTiles !== tileVersion) tilesAt = now;
        drawnTiles = tileVersion;
      }
      const key = `${w}|${centre.lat}|${centre.lon}|${zoom}|${drawnTiles}|${moving}`;
      if (baseCtx && imageryCtx && key !== baseKey) {
        baseKey = key;
        if (base.width !== w) {
          base.width = w;
          base.height = w;
        }
        if (wasMoving && !moving && softCtx) {
          soft.width = w;
          soft.height = w;
          softCtx.drawImage(base, 0, 0);
          sharpAt = now;
        }
        wasMoving = moving;
        // The satellite imagery, wherever it has arrived. Closer tiles are
        // only fetched once the globe has stopped turning (until then, the
        // nearest lower level's stand in), rather than at every zoom level
        // it passes through.
        const size = moving ? Math.min(w, MOVING_SIZE) : w;
        const scale = size / w;
        const level = imageryLevel(r * scale);
        if (imagery.width !== size || !pixels) {
          imagery.width = size;
          imagery.height = size;
          pixels = imageryCtx.createImageData(size, size);
        }
        const covered = renderImagery(
          pixels,
          {
            size,
            radius: r * scale,
            windowRadius: windowR * scale,
            lat: centre.lat,
            lon: centre.lon,
            level,
          },
          !moving || level <= 3,
        );
        imageryCtx.putImageData(pixels, 0, 0);

        // Under it, the sphere's seas; then, unless the imagery hides it
        // all, the land on them, clipped at the horizon.
        baseCtx.clearRect(0, 0, w, w);
        baseCtx.fillStyle = WATER;
        baseCtx.beginPath();
        baseCtx.arc(c, c, r, 0, Math.PI * 2);
        baseCtx.fill();
        if (!covered) {
          const projection = geoOrthographic()
            .rotate([-centre.lon, -centre.lat])
            .scale(r)
            .translate([c, c])
            .clipAngle(90);
          const shape = geoPath(projection, baseCtx);
          land ??= landShapes();
          baseCtx.fillStyle = LAND;
          baseCtx.beginPath();
          shape(land);
          baseCtx.fill();
          baseCtx.strokeStyle = COAST;
          baseCtx.lineWidth = 0.7 * dpr;
          baseCtx.stroke();
          const spacing = zoom > 5 ? 2 : zoom > 2 ? 5 : 15;
          baseCtx.strokeStyle = GRID;
          baseCtx.beginPath();
          shape(geoGraticule().step([spacing, spacing])());
          baseCtx.stroke();
        }
        baseCtx.drawImage(imagery, 0, 0, w, w);
      }
      ctx.drawImage(base, 0, 0);
      const softness = moving ? 0 : 1 - (now - sharpAt) / SHARPEN_MS;
      if (softness > 0) {
        ctx.globalAlpha = Math.min(1, softness);
        ctx.drawImage(soft, 0, 0);
        ctx.globalAlpha = 1;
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

    const onDown = (event: PointerEvent) => {
      if (drag || event.button !== 0) return;
      drag = {
        id: event.pointerId,
        x: event.clientX,
        y: event.clientY,
        at: event.timeStamp,
      };
      // Catches a gliding globe.
      speed = { lat: 0, lon: 0 };
    };
    const onMove = (event: PointerEvent) => {
      if (event.pointerId !== drag?.id) return;
      const dx = event.clientX - drag.x;
      const dy = event.clientY - drag.y;
      if (!dragging) {
        if (Math.hypot(dx, dy) < DRAG_PX) return;
        dragging = true;
        canvas.setPointerCapture(event.pointerId);
        canvas.dataset.dragging = "";
        onTurning?.(true);
      }
      // So that the surface keeps up with the pointer.
      const radius =
        (canvas.clientWidth / 2) * (hand ?? viewRef.current)!.zoom * RAD;
      const tip = (hand ?? viewRef.current)!.lat * RAD;
      const lat = dy / radius;
      const lon = -dx / radius / Math.max(0.4, Math.cos(tip));
      turnBy(lat, lon);
      const dt = Math.max(1, event.timeStamp - drag.at);
      speed = {
        lat: 0.6 * speed.lat + (0.4 * lat) / dt,
        lon: 0.6 * speed.lon + (0.4 * lon) / dt,
      };
      drag = { ...drag, x: event.clientX, y: event.clientY };
      drag.at = event.timeStamp;
      if (still) draw(performance.now());
    };
    const onUp = (event: PointerEvent) => {
      if (event.pointerId !== drag?.id) return;
      // Held still before letting go (or without animations): no glide.
      if (still || event.timeStamp - drag.at > 80) speed = { lat: 0, lon: 0 };
      drag = null;
      if (!dragging) return;
      dragging = false;
      delete canvas.dataset.dragging;
      onTurning?.(false);
      if (still) draw(performance.now());
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.altKey || event.ctrlKey || event.metaKey) return;
      const turn = {
        ArrowLeft: [0, -KEY_TURN],
        ArrowRight: [0, KEY_TURN],
        ArrowUp: [KEY_TURN, 0],
        ArrowDown: [-KEY_TURN, 0],
      }[event.key];
      if (!turn) return;
      // Rather than scrolling the page.
      event.preventDefault();
      onTurning?.(true);
      onTurning?.(false);
      if (still) {
        turnBy(turn[0], turn[1]);
        draw(performance.now());
      } else {
        // A push that glides about that far.
        turnBy(0, 0);
        speed = { lat: turn[0] / GLIDE_MS, lon: turn[1] / GLIDE_MS };
      }
    };
    canvas.addEventListener("pointerdown", onDown);
    canvas.addEventListener("pointermove", onMove);
    canvas.addEventListener("pointerup", onUp);
    canvas.addEventListener("pointercancel", onUp);
    canvas.addEventListener("keydown", onKey);
    const cleanUp = () => {
      unsubscribe();
      canvas.removeEventListener("pointerdown", onDown);
      canvas.removeEventListener("pointermove", onMove);
      canvas.removeEventListener("pointerup", onUp);
      canvas.removeEventListener("pointercancel", onUp);
      canvas.removeEventListener("keydown", onKey);
      if (dragging) onTurning?.(false);
    };

    if (still) {
      draw(performance.now());
      return cleanUp;
    }
    let frame = 0;
    const tick = (now: number) => {
      draw(now);
      frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => {
      cancelAnimationFrame(frame);
      cleanUp();
    };
  }, [route, color, viewRef, onTurning]);

  return (
    <div className="flex flex-col items-center gap-1">
      <canvas
        ref={canvasRef}
        className={styles.miniGlobe}
        tabIndex={0}
        role="img"
        aria-label="Globe showing the flight's route. Drag it, or use the arrow keys, to turn it."
      />
      <p className={styles.miniGlobeHint} aria-hidden="true">
        Drag to turn the globe
      </p>
      <p
        className={styles.miniGlobeCredit}
        title={`Imagery © ${SATELLITE_CREDIT}`}
      >
        Imagery &copy; Esri, Maxar, Earthstar Geographics
      </p>
    </div>
  );
}
