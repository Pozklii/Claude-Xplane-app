"use client";

import dynamic from "next/dynamic";
import Link from "next/link";
import {
  useEffect,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import { preconnect } from "react-dom";
import { SlidePill } from "../slide-pill";
import type { GlobeArc, GlobePoint } from "./flight-globe";
import { FlightList } from "./flight-list";
import { flightsArea } from "./flights-view";
import { usePlanner } from "./planner-context";
import { ROUTE_COLORS, useRouteColor } from "./route-color";
import { useSelection } from "./selection-context";
import { SelectedFlightCard, type FlightDetails } from "./selected-flight-card";

// The map libraries are most of this page's code, so they load beside the
// page rather than before it: the header, figures and buttons work straight
// away. Asked for as soon as this file runs, not once the page has drawn.
const loadGlobe = () =>
  import("./flight-globe").then((module) => module.FlightGlobe);
if (typeof window !== "undefined") void loadGlobe().catch(() => {});
const FlightGlobe = dynamic(loadGlobe, {
  ssr: false,
  loading: () => (
    <div
      role="status"
      className="absolute inset-0 flex items-center justify-center text-sm text-white/50 lg:pl-[33.75rem]"
    >
      <span className="m-fade">Loading the map…</span>
    </div>
  ),
});

const VIEW_STORAGE_KEY = "flightworld:map-view";

type MapView = "globe" | "map";

function noopSubscribe() {
  return () => {};
}

function getPersistedView() {
  return window.localStorage.getItem(VIEW_STORAGE_KEY);
}

function getServerValue() {
  return null;
}

// The Flight Map page: the globe (or 2D map) filling the page, with its
// header and the selected flight's details card over it — all here
// because the card and the map share the user's chosen route colour.
export function CustomizableGlobe({
  points,
  arcs,
  details,
  header,
  userId,
  flat = false,
}: {
  points: GlobePoint[];
  arcs: GlobeArc[];
  details: Record<string, FlightDetails>;
  header: React.ReactNode;
  /** The signed-in owner (thumbnail editing); none on a shared map. */
  userId?: string;
  /** Start on the flat 2D map rather than the globe (?map=2d). */
  flat?: boolean;
}) {
  const [arcColor, handleChange] = useRouteColor();
  // A head start on reaching the map's two tile servers.
  preconnect("https://tiles.openfreemap.org", { crossOrigin: "anonymous" });
  preconnect("https://server.arcgisonline.com", { crossOrigin: "anonymous" });
  // Globe or flat 2D map (straight route lines), remembered likewise.
  const persistedView = useSyncExternalStore(
    noopSubscribe,
    getPersistedView,
    getServerValue,
  );
  const [viewThisSession, setViewThisSession] = useState<MapView | null>(null);
  const view: MapView =
    viewThisSession ??
    (flat ? "map" : persistedView === "map" ? "map" : "globe");
  const { airportCode, openAirport } = usePlanner();
  const { selectedFlightId, setSelectedFlightId } = useSelection();
  const selected = selectedFlightId !== null && selectedFlightId in details;
  // The map opens on the part of the world the flights are in; if they're
  // all over it, that's the whole globe already.
  const [world, setWorld] = useState(false);
  const closer = useMemo(
    () => flightsArea(points, arcs) !== null,
    [points, arcs],
  );
  const hasFlights = Object.keys(details).length > 0;

  // How far the header/card column reaches over the map (none once it
  // stacks above it, on narrow screens), so the globe centres beside it.
  const stageRef = useRef<HTMLDivElement>(null);
  const columnRef = useRef<HTMLDivElement>(null);
  const [insetLeft, setInsetLeft] = useState(0);
  useEffect(() => {
    const stage = stageRef.current;
    const column = columnRef.current;
    if (!stage || !column) return;
    const measure = () => {
      const s = stage.getBoundingClientRect();
      const c = column.getBoundingClientRect();
      const overlaps = c.top < s.bottom && c.bottom > s.top;
      setInsetLeft(overlaps ? Math.max(0, Math.round(c.right - s.left)) : 0);
    };
    // Also runs once straight away, on observing.
    const observer = new ResizeObserver(measure);
    observer.observe(stage);
    observer.observe(column);
    return () => observer.disconnect();
  }, []);

  const handleView = (next: MapView) => {
    setViewThisSession(next);
    window.localStorage.setItem(VIEW_STORAGE_KEY, next);
  };

  return (
    <div className="relative flex flex-1 flex-col lg:flex-row">
      {/* The map fills the whole page under the header, edge to edge, so
          zooming in never runs into a frame. On a wide screen the header
          and card sit over its left side (the globe centres in the space
          beside them); on a narrow one they stack above it, and the list
          of flights below. */}
      <div
        ref={stageRef}
        className="relative order-4 h-[72svh] min-h-[420px] lg:absolute lg:inset-0 lg:h-auto lg:min-h-0"
      >
        <FlightGlobe
          // Remounted to switch: the map's projection is set up once.
          key={view}
          points={points}
          arcs={arcs}
          arcColor={arcColor}
          bare
          fill
          insetLeft={insetLeft}
          // Selecting a flight zooms to fit its route.
          wholeGlobe
          world={world}
          flat={view === "map"}
          onAirportClick={(code) => openAirport(code, { scroll: false })}
        />
      </div>

      {/* Fades the map out behind the text, so it stays readable when
          zoomed in; clicks between the panels reach the map. */}
      <div
        ref={columnRef}
        className="contents lg:pointer-events-none lg:relative lg:z-10 lg:flex lg:flex-col lg:gap-6 lg:px-6 lg:pt-10 lg:w-[33.75rem] lg:bg-[linear-gradient(to_right,rgb(10_18_38/0.94),rgb(10_18_38/0.8)_50%,transparent)] lg:pb-16 lg:pr-20"
      >
        {/* Own wrapper: see LandingShowcase. */}
        <div className="relative z-10 order-1 max-w-md px-6 pb-6 pt-10 lg:pointer-events-auto lg:p-0">
          {header}
        </div>
        <div className="relative z-10 order-2 w-full max-w-md px-6 pb-6 empty:hidden lg:pointer-events-auto lg:p-0">
          {selected && (
            <button
              type="button"
              onClick={() => setSelectedFlightId(null)}
              className="mb-3 hidden text-sm text-white/70 underline-offset-4 hover:text-white hover:underline lg:block"
            >
              &larr; All flights
            </button>
          )}
          <SelectedFlightCard
            details={details}
            arcColor={arcColor}
            userId={userId}
            prominent
            emptyHint={
              hasFlights
                ? `Pick a flight from the list, or its route on the ${view === "map" ? "map" : "globe"}, to see its details.`
                : null
            }
          />
        </div>
        {/* On a wide screen the picked flight's card takes the list's
            place. */}
        <FlightList
          details={details}
          arcColor={arcColor}
          className={`order-5 mx-6 mb-10 mt-6 lg:pointer-events-auto lg:m-0 lg:max-w-md ${selected ? "lg:hidden!" : ""}`}
        />
      </div>

      <div className="relative z-10 order-3 flex flex-wrap items-center justify-between gap-3 px-6 pb-3 lg:absolute lg:right-6 lg:top-6 lg:justify-end lg:p-0">
        {airportCode && userId && (
          <Link
            href={`/plan?airport=${encodeURIComponent(airportCode)}`}
            className="m-pop rounded-full border border-white/20 bg-black/40 px-3 py-1 text-xs text-white/80 backdrop-blur transition-colors hover:bg-white/10"
          >
            {airportCode}: airport info &amp; METAR &rarr;
          </Link>
        )}
        {closer && (
          <button
            type="button"
            onClick={() => {
              setWorld(!world || selected);
              setSelectedFlightId(null);
            }}
            className="rounded-full border border-white/15 bg-black/60 px-3 py-1.5 text-xs text-white/80 transition-colors hover:bg-white/15 hover:text-white"
          >
            {world && !selected ? "Back to my flights" : "See the whole world"}
          </button>
        )}
        <div
          role="group"
          aria-label="Map style"
          className="relative flex rounded-full border border-white/15 bg-black/40 p-0.5 backdrop-blur"
        >
          <SlidePill active={view} className="rounded-full bg-white/15" />
          {(
            [
              ["globe", "Globe"],
              ["map", "2D map"],
            ] as const
          ).map(([id, label]) => (
            <button
              key={id}
              type="button"
              aria-pressed={view === id}
              onClick={() => handleView(id)}
              className={`relative rounded-full px-3 py-1 text-xs transition-colors ${
                view === id ? "text-white" : "text-white/60 hover:text-white"
              }`}
            >
              {label}
            </button>
          ))}
        </div>
        <div
          role="group"
          aria-label="Route colour"
          className="flex items-center gap-1.5 rounded-full bg-black/40 px-2 py-1 backdrop-blur"
        >
          {ROUTE_COLORS.map(({ name, hex }) => {
            const chosen = arcColor.toLowerCase() === hex.toLowerCase();
            return (
              <button
                key={hex}
                type="button"
                title={name}
                aria-label={`${name} routes`}
                aria-pressed={chosen}
                onClick={() => handleChange(hex)}
                className={`h-5 w-5 rounded-full border transition-transform hover:scale-110 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white ${
                  chosen
                    ? "border-white ring-2 ring-white/40"
                    : "border-white/25"
                }`}
                style={{ background: hex }}
              />
            );
          })}
        </div>
      </div>
    </div>
  );
}
