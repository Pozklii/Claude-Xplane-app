import "server-only";
import { geoGraticule10, geoNaturalEarth1, geoPath } from "d3-geo";
import type { GlobeArc } from "../../flights/flight-globe";
import { landShapes } from "../../land-shapes";

const ROUTE = "#38d9ff";

/** The routes on a flat map of the world, as an SVG picture: turned to
 * centre on them (so a Pacific pilot's aren't split across the edges) and
 * zoomed in to fit. */
export function routeMapSvg(arcs: GlobeArc[], width: number, height: number) {
  // Each pair of airports once, however often it's flown.
  const routes = [
    ...new Map(
      arcs.map((arc) => [[arc.fromCode, arc.toCode].sort().join("-"), arc]),
    ).values(),
  ];
  const ends = routes.flatMap((arc): [number, number][] => [
    [arc.startLng, arc.startLat],
    [arc.endLng, arc.endLat],
  ]);
  const lines: GeoJSON.MultiLineString = {
    type: "MultiLineString",
    coordinates: routes.map((arc) => [
      [arc.startLng, arc.startLat],
      [arc.endLng, arc.endLat],
    ]),
  };

  const rad = Math.PI / 180;
  const middle =
    Math.atan2(
      ends.reduce((sum, [lng]) => sum + Math.sin(lng * rad), 0),
      ends.reduce((sum, [lng]) => sum + Math.cos(lng * rad), 0),
    ) / rad;
  const projection = geoNaturalEarth1().rotate([-middle, 0]);
  if (routes.length > 0) {
    // Room below for the words, and round the edges for the airports.
    projection.fitExtent(
      [
        [width * 0.08, height * 0.08],
        [width * 0.92, height * 0.68],
      ],
      lines,
    );
    // Not so far in that the coastlines turn to a few straight edges.
    const closest = width * 2.2;
    if (!(projection.scale() < closest)) {
      const xs = ends.map((end) => projection(end)!);
      const mean = (i: 0 | 1) =>
        xs.reduce((sum, point) => sum + point[i], 0) / xs.length;
      const centre = projection.invert!([mean(0), mean(1)])!;
      projection.scale(closest).translate([0, 0]);
      const [x, y] = projection(centre)!;
      projection.translate([width / 2 - x, height * 0.38 - y]);
    }
  } else {
    projection.fitSize([width, height], { type: "Sphere" });
  }
  // Only what's in the picture.
  projection.clipExtent([
    [-20, -20],
    [width + 20, height + 20],
  ]);
  const path = geoPath(projection).digits(1);
  const line = (stroke: string, strokeWidth: number, opacity: number) =>
    `<path d="${path(lines) ?? ""}" fill="none" stroke="${stroke}" stroke-width="${strokeWidth}" stroke-opacity="${opacity}" stroke-linecap="round"/>`;
  const dots = ends
    .map((end) => projection(end)!)
    .map(
      ([x, y]) =>
        `<circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="4" fill="#fff"/>`,
    );
  return [
    `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}">`,
    `<rect width="${width}" height="${height}" fill="#06121d"/>`,
    `<path d="${path(geoGraticule10()) ?? ""}" fill="none" stroke="#8fd0f5" stroke-opacity="0.09"/>`,
    `<path d="${path(landShapes()) ?? ""}" fill="#17384e" stroke="#3f7fb5" stroke-opacity="0.55"/>`,
    line(ROUTE, 9, 0.16),
    line(ROUTE, 2.5, 0.95),
    ...new Set(dots),
    "</svg>",
  ].join("");
}
