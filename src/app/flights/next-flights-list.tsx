"use client";

import { formatDuration } from "@/lib/dates";
import { AirlineLogo } from "./airline-logo";
import type { NextFlight } from "./next-flights";
import { usePlanner } from "./planner-context";

/** A few flights to pick from straight away; picking one fills in the
 * route panel. */
export function NextFlightsList({ flights }: { flights: NextFlight[] }) {
  const { loadPlan, plan } = usePlanner();
  if (flights.length === 0) return null;
  return (
    <section aria-labelledby="next-flights" className="flex flex-col gap-2">
      <h3
        id="next-flights"
        className="text-sm font-semibold text-black dark:text-zinc-50"
      >
        Suggested for you
      </h3>
      <ul className="grid gap-3 sm:grid-cols-3">
        {flights.map((flight, i) => {
          const chosen =
            plan.from === flight.from.code && plan.to === flight.to.code;
          return (
            <li
              key={flight.key}
              style={{ "--i": i } as React.CSSProperties}
              className="m-rise flex"
            >
              <button
                type="button"
                aria-pressed={chosen}
                onClick={() =>
                  loadPlan({
                    from: flight.from.code,
                    to: flight.to.code,
                    airline: flight.airline ?? "",
                    aircraft: flight.aircraft,
                  })
                }
                className={`flex w-full min-w-0 flex-col gap-1 rounded-xl border p-3 text-left transition-colors ${
                  chosen
                    ? "border-amber-500 bg-amber-50 dark:border-gold/60 dark:bg-gold/10"
                    : "border-black/[.08] hover:bg-black/[.04] dark:border-white/[.145] dark:hover:bg-white/10"
                }`}
              >
                <span className="text-xs text-amber-800 dark:text-gold">
                  {flight.why}
                </span>
                <span className="text-lg font-semibold text-black dark:text-zinc-50">
                  {flight.from.code} &rarr; {flight.to.code}
                </span>
                <span className="text-sm text-zinc-600 dark:text-zinc-400">
                  {flight.from.city} to {flight.to.city}
                </span>
                <span className="mt-auto flex flex-wrap items-center gap-2 pt-1 text-xs text-zinc-600 dark:text-zinc-400">
                  {flight.airline && (
                    <AirlineLogo
                      name={flight.airline}
                      iata={flight.airlineIata}
                    />
                  )}
                  <span className="tabular-nums">
                    {flight.aircraft} &middot; about{" "}
                    {formatDuration(flight.hours)}
                  </span>
                </span>
              </button>
            </li>
          );
        })}
      </ul>
    </section>
  );
}
