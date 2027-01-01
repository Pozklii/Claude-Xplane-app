"use client";

import {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import { DEFAULT_ARC_COLOR } from "./flights/route-color";
import { MiniGlobe, type MiniGlobeView } from "./mini-globe";
import { SelectedFlightCard } from "./flights/selected-flight-card";
import { SelectionProvider, useSelection } from "./flights/selection-context";
import {
  EXAMPLE_HISTORY_SIZE,
  exampleFlightDate,
  generateExampleFlight,
  usableRoutes,
  type ExampleAirport,
  type ExampleFlight,
} from "@/lib/example-flights/generate";
import { preconnect } from "react-dom";
import { localToday } from "@/lib/dates";
import styles from "./home.module.css";

// How long each example flight stays up, and how long to wait before the
// first one.
const DWELL_MS = 7000;
const FIRST_DELAY_MS = 1500;
// How long after a visitor lets go of the globe the tour carries on.
const HOLD_MS = 3000;

const noopSubscribe = () => () => {};

// The landing page hero's layout and example-flight tour: the heading
// (with signing in and the app's sections) and the feature blurbs on the
// left, and the tour, a summary card for the current example flight, on its
// own on the right; on a narrow screen, stacked as heading, tour, blurbs.
// Every few seconds the tour generates a new example flight (see
// generateExampleFlight: endless, from real airline routes) and shows it on
// the card, until the visitor pauses it.
export function LandingShowcase(props: {
  header: React.ReactNode;
  features: React.ReactNode;
  airports: Record<string, ExampleAirport>;
  initial: ExampleFlight[];
}) {
  return (
    <SelectionProvider>
      <Showcase {...props} />
    </SelectionProvider>
  );
}

function Showcase({
  header,
  features,
  airports,
  initial,
}: {
  header: React.ReactNode;
  features: React.ReactNode;
  airports: Record<string, ExampleAirport>;
  initial: ExampleFlight[];
}) {
  const { selectedFlightId, setSelectedFlightId } = useSelection();
  // The mini globe's imagery: a head start on reaching its server.
  preconnect("https://server.arcgisonline.com", { crossOrigin: "anonymous" });
  const [paused, setPaused] = useState(false);
  // Waiting while a visitor turns the globe, so it isn't swapped for the
  // next flight's under their hand.
  const [held, setHeld] = useState(false);
  const holdTimer = useRef(0);
  const holdTour = useCallback((turning: boolean) => {
    window.clearTimeout(holdTimer.current);
    if (turning) setHeld(true);
    else {
      holdTimer.current = window.setTimeout(() => setHeld(false), HOLD_MS);
    }
  }, []);
  // Seeded by the server (so the first render matches it), then extended
  // one generated flight at a time from timer callbacks, never during
  // render.
  const [flights, setFlights] = useState(initial);
  const [generatedCount, setGeneratedCount] = useState(initial.length);
  const started = generatedCount > initial.length;

  // The viewer's own today (null during the server render and hydration,
  // before any card is showing), which every example flight's date counts
  // back from — so the newest can be today wherever and whenever they are.
  const today = useSyncExternalStore(noopSubscribe, localToday, () => null);

  const routes = useMemo(() => usableRoutes(airports), [airports]);
  // The current flight's route for the card's mini globe, and where the
  // globe last faced, so each new card's globe turns on from there.
  const selectedArc = flights.find(
    (flight) => flight.id === selectedFlightId,
  )?.arc;
  const globeView = useRef<MiniGlobeView>(null);
  const details = useMemo(
    () =>
      Object.fromEntries(
        flights.map((flight) => [
          flight.id,
          today
            ? {
                ...flight.details,
                date: exampleFlightDate(today, flight.daysAgo),
              }
            : flight.details,
        ]),
      ),
    [flights, today],
  );

  const delay = started ? DWELL_MS : FIRST_DELAY_MS;

  useEffect(() => {
    if (paused || held) return;
    const timer = window.setTimeout(() => {
      const next = generateExampleFlight({
        id: `example-${generatedCount}`,
        airports,
        routes,
        recentRouteKeys: flights.map((flight) => flight.routeKey),
        today: localToday(),
      });
      setFlights([...flights.slice(-(EXAMPLE_HISTORY_SIZE - 1)), next]);
      setGeneratedCount(generatedCount + 1);
      setSelectedFlightId(next.id);
    }, delay);
    return () => window.clearTimeout(timer);
  }, [
    paused,
    held,
    delay,
    flights,
    generatedCount,
    airports,
    routes,
    setSelectedFlightId,
  ]);

  return (
    <div className={styles.heroGrid}>
      {/* Each passed-in element gets its own wrapper: one from a server
          component sitting beside siblings here otherwise trips React's
          missing-"key" warning. */}
      <div className={styles.heroHeader}>{header}</div>

      <div className={`${styles.heroTour} flex flex-col gap-3`}>
        <div className="flex items-center justify-between gap-3">
          <p className={`${styles.showcaseLabel} tabular-nums`}>
            {selectedFlightId ? "Example flight" : "Example flights"}
          </p>
          <button
            type="button"
            onClick={() => setPaused((p) => !p)}
            aria-pressed={paused}
            className={`${styles.showcaseToggle} text-xs`}
          >
            {paused ? "Play tour" : "Pause tour"}
          </button>
        </div>
        <div className={styles.showcaseTrack} aria-hidden="true">
          {!paused && !held && (
            // Restarted (by key) for every step, and sized to that
            // step's own delay, so it shows when the next flight lands.
            <div
              key={`${selectedFlightId}-${delay}`}
              className={styles.showcaseProgress}
              style={{ animationDuration: `${delay}ms` }}
            />
          )}
        </div>
        {/* A fixed minimum height so the layout doesn't shift as cards
            with different amounts of text swap in. */}
        <div className={`${styles.showcaseCardSlot} min-h-[320px]`}>
          <SelectedFlightCard
            details={details}
            arcColor={DEFAULT_ARC_COLOR}
            showThumbnail={false}
            closable={false}
            showNotes={false}
            aside={
              selectedArc && (
                <MiniGlobe
                  route={selectedArc}
                  color={DEFAULT_ARC_COLOR}
                  viewRef={globeView}
                  onTurning={holdTour}
                />
              )
            }
            emptyHint="Example flights will appear here in a moment."
          />
        </div>
      </div>

      <div className={styles.heroFeatures}>{features}</div>
    </div>
  );
}
