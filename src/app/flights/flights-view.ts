import type { GlobeArc, GlobePoint } from "./flight-globe";

// Where the user's flights are on the Earth, for opening the map on them.

const RAD = Math.PI / 180;

const vector = (lng: number, lat: number) => [
  Math.cos(lat * RAD) * Math.cos(lng * RAD),
  Math.cos(lat * RAD) * Math.sin(lng * RAD),
  Math.sin(lat * RAD),
];

/** Points along a route's great circle, as [lng, lat], with longitudes kept
 * continuous (past ±180° rather than jumping back) so a route crossing the
 * antimeridian bounds the short way round. */
export function greatCircle(arc: GlobeArc, steps: number): [number, number][] {
  const a = vector(arc.startLng, arc.startLat);
  const b = vector(arc.endLng, arc.endLat);
  const omega = Math.acos(
    Math.max(-1, Math.min(1, a[0] * b[0] + a[1] * b[1] + a[2] * b[2])),
  );
  const out: [number, number][] = [];
  for (let i = 0; i <= steps; i++) {
    const t = i / steps;
    const sa =
      omega < 1e-9 ? 1 - t : Math.sin((1 - t) * omega) / Math.sin(omega);
    const sb = omega < 1e-9 ? t : Math.sin(t * omega) / Math.sin(omega);
    const v = [0, 1, 2].map((k) => sa * a[k] + sb * b[k]);
    let lng = Math.atan2(v[1], v[0]) / RAD;
    const lat = Math.atan2(v[2], Math.hypot(v[0], v[1])) / RAD;
    const prev = out[out.length - 1]?.[0];
    if (prev !== undefined) {
      while (lng - prev > 180) lng -= 360;
      while (lng - prev < -180) lng += 360;
    }
    out.push([lng, lat]);
  }
  return out;
}

/** The point on the globe at the middle of a set of points (the normalised
 * sum of their unit vectors): for two, the midpoint of the great circle
 * between them. */
export function sphericalCentre(
  points: { lng: number; lat: number }[],
): [number, number] {
  let x = 0;
  let y = 0;
  let z = 0;
  for (const { lng, lat } of points) {
    const v = vector(lng, lat);
    x += v[0];
    y += v[1];
    z += v[2];
  }
  return [Math.atan2(y, x) / RAD, Math.atan2(z, Math.hypot(x, y)) / RAD];
}

// Flights spread wider than this, in degrees from their middle, are best
// seen on the whole globe.
const WIDE = 50;

/** The middle of all the flights (routes and airports), how far they reach
 * from it in degrees, and the box around them; null if they're spread too
 * wide across the world to be worth moving closer to. */
export function flightsArea(points: GlobePoint[], arcs: GlobeArc[]) {
  if (points.length === 0) return null;
  // Each airport and route once, however often it was flown, so the middle
  // isn't pulled towards the busiest.
  const routes = new Map(
    arcs.map((arc) => [[arc.fromCode, arc.toCode].sort().join(), arc]),
  );
  const all = [
    ...points.map(({ lng, lat }): [number, number] => [lng, lat]),
    ...[...routes.values()].flatMap((arc) => greatCircle(arc, 8)),
  ];
  const from = sphericalCentre(all.map(([lng, lat]) => ({ lng, lat })));
  let [west, east] = [from[0], from[0]];
  let [south, north] = [from[1], from[1]];
  for (const [lng, lat] of all) {
    // The short way round from their middle, so flights either side of the
    // antimeridian stay together.
    const near = from[0] + ((((lng - from[0] + 540) % 360) + 360) % 360) - 180;
    west = Math.min(west, near);
    east = Math.max(east, near);
    south = Math.min(south, lat);
    north = Math.max(north, lat);
  }
  // Halfway between the edges, so as much room is left on every side.
  const centre: [number, number] = [(west + east) / 2, (south + north) / 2];
  const middle = vector(...centre);
  let reach = 0;
  for (const [lng, lat] of all) {
    const v = vector(lng, lat);
    const dot = v[0] * middle[0] + v[1] * middle[1] + v[2] * middle[2];
    reach = Math.max(reach, Math.acos(Math.max(-1, Math.min(1, dot))) / RAD);
  }
  if (reach > WIDE) return null;
  return { centre, reach, west, east, south, north };
}
