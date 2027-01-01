"use client";

import { useState } from "react";
import { formatDate } from "@/lib/dates";
import { useSelection } from "./selection-context";
import type { FlightDetails } from "./selected-flight-card";
import styles from "./selected-flight.module.css";

const PAGE_SIZE = 50;

// "Paris (Roissy-en-France, Val-d'Oise)" → "Paris".
const shortCity = (city: string) =>
  city.replace(/\s*\(.*\)$/, "").split(",")[0];

/** The flights on the map, newest first: pick one to fly to it, rather than
 * having to find its line. */
export function FlightList({
  details,
  arcColor,
  className = "",
}: {
  details: Record<string, FlightDetails>;
  arcColor: string;
  className?: string;
}) {
  const { selectedFlightId, setSelectedFlightId } = useSelection();
  const [shown, setShown] = useState(PAGE_SIZE);
  const flights = Object.entries(details);
  if (flights.length === 0) return null;

  return (
    <section
      aria-label="Flights on the map"
      className={`${styles.list} ${className}`}
      style={{ "--arc-color": arcColor } as React.CSSProperties}
    >
      <ul className={styles.listRows}>
        {flights.slice(0, shown).map(([id, flight]) => (
          <li key={id}>
            <button
              type="button"
              aria-pressed={id === selectedFlightId}
              onClick={() =>
                setSelectedFlightId(id === selectedFlightId ? null : id)
              }
              className={styles.listRow}
            >
              <span className={`${styles.route} font-semibold`}>
                {flight.from.code} &rarr; {flight.to.code}
              </span>
              <span className={`${styles.soft} text-xs tabular-nums`}>
                {formatDate(flight.date)}
              </span>
              <span className={`${styles.soft} truncate text-xs`}>
                {shortCity(flight.from.city)} to {shortCity(flight.to.city)}
              </span>
              <span className={`${styles.soft} truncate text-right text-xs`}>
                {flight.aircraft}
              </span>
            </button>
          </li>
        ))}
      </ul>
      {flights.length > shown && (
        <button
          type="button"
          onClick={() => setShown(shown + PAGE_SIZE)}
          className={`${styles.textButton} p-3 text-xs`}
        >
          Show more of {flights.length}
        </button>
      )}
    </section>
  );
}
