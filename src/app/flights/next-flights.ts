import "server-only";
import { estimateHours, matchAircraft } from "@/lib/aircraft";
import { canonicalCode, findAirport } from "@/lib/airports";
import { shortCity } from "@/lib/short-city";
import { getSuggestionRoutes, type PlannerAirport } from "./planner-data";

export type NextFlight = {
  key: string;
  from: PlannerAirport;
  to: PlannerAirport;
  airline: string | null;
  airlineIata: string | null;
  aircraft: string;
  distanceNm: number;
  hours: number;
  /** Why it's suggested, e.g. "Carries on from Warsaw". */
  why: string;
};

/** A few real-world flights to fly next: carrying on from where the last
 * one landed if an airline flies from there, in the user's usual aircraft
 * and with their favourite airline where possible, and somewhere new. */
export function suggestNextFlights(
  {
    lastArrival,
    knownAirports,
    flownPairs,
    aircraft,
    favouriteAirline,
  }: {
    lastArrival: string | null;
    knownAirports: string[];
    flownPairs: string[];
    aircraft: string;
    favouriteAirline: { name: string; iata: string | null } | null;
  },
  count = 3,
): NextFlight[] {
  const last = lastArrival ? findAirport(lastArrival) : null;
  const lastCode = lastArrival && last ? canonicalCode(lastArrival) : null;
  const known = new Set(knownAirports);
  const flown = new Set(flownPairs);
  // The aircraft itself, then its close relatives (an A320neo for an A320).
  const matches = matchAircraft(aircraft);
  const exact = new Set<string>(
    matches.filter((match) => match.exact).map((match) => match.name),
  );
  const family = new Set<string>(matches.map((match) => match.name));

  const ranked = getSuggestionRoutes()
    .flatMap((route) =>
      // Either way round, to leave from the right end.
      [
        [route.from, route.to],
        [route.to, route.from],
      ].map(([from, to]) => {
        const code = canonicalCode(from.code);
        const carriesOn = code === lastCode;
        const own = route.aircraft.find((name) => exact.has(name));
        const type = own ?? route.aircraft.find((name) => family.has(name));
        const favourite =
          favouriteAirline !== null &&
          (favouriteAirline.iata !== null
            ? route.airlineIata === favouriteAirline.iata
            : route.airline === favouriteAirline.name);
        return {
          route,
          from,
          to,
          type: type ?? route.aircraft[0],
          why: carriesOn
            ? `Carries on from ${shortCity(last?.city ?? from.city)}`
            : known.has(code)
              ? `From ${from.city}, where you've flown`
              : favourite && route.airline
                ? `With ${route.airline}`
                : type
                  ? `For your ${type}`
                  : "Somewhere new",
          score:
            (carriesOn ? 5 : known.has(code) ? 1 : 0) +
            (own ? 5 : type ? 3 : 0) +
            (favourite ? 2 : 0) +
            (flown.has(route.pairKey) ? -4 : 0),
        };
      }),
    )
    .filter(({ type }) => type)
    .sort(
      (a, b) => b.score - a.score || a.route.distanceNm - b.route.distanceNm,
    );

  // No two to the same place.
  const picked: NextFlight[] = [];
  const places = new Set<string>(lastCode ? [lastCode] : []);
  const pairs = new Set<string>();
  for (const { route, from, to, type, why } of ranked) {
    const place = canonicalCode(to.code);
    if (places.has(place) || pairs.has(route.pairKey)) continue;
    places.add(place);
    pairs.add(route.pairKey);
    picked.push({
      key: route.key,
      // As flights are usually logged: by ICAO code.
      from: { ...from, code: canonicalCode(from.code) },
      to: { ...to, code: place },
      airline: route.airline,
      airlineIata: route.airlineIata,
      aircraft: type,
      distanceNm: route.distanceNm,
      hours: estimateHours(
        type as Parameters<typeof estimateHours>[0],
        route.distanceNm,
      ),
      why,
    });
    if (picked.length === count) break;
  }
  return picked;
}
