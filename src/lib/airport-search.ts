import "server-only";
import {
  airportCodes,
  allAirports,
  findAirport,
  type Airport,
} from "./airports";
import { airportSize } from "./airport-details";

/** An airport as the suggestions list shows it. */
export type AirportSuggestion = {
  /** The code to fill in: ICAO, or IATA where there's no ICAO. */
  code: string;
  /** Its other code, if it has one. */
  otherCode: string | null;
  name: string;
  city: string;
  country: string | null;
};

const fold = (text: string) =>
  text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

type Entry = {
  airport: Airport;
  codes: string[];
  city: string;
  name: string;
  words: string[];
  size: number;
};
let index: Entry[] | null = null;

function entries() {
  index ??= allAirports().map((airport) => {
    const city = fold(airport.city);
    const name = fold(airport.name);
    return {
      airport,
      codes: airportCodes(airport.code).map((code) => code.toLowerCase()),
      city,
      name,
      words: `${city} ${name}`.split(/[^a-z0-9]+/).filter(Boolean),
      size: airportSize(airport.ident),
    };
  });
  return index;
}

const suggestion = (airport: Airport): AirportSuggestion => {
  const codes = airportCodes(airport.code);
  return {
    code: codes[0],
    otherCode: codes[1] ?? null,
    name: airport.name,
    city: airport.city,
    country: airport.country,
  };
};

/** The airport a code belongs to, or null. */
export function exactAirport(code: string) {
  const airport = findAirport(code);
  return airport ? suggestion(airport) : null;
}

/** Airports matching what's been typed so far, by code, city or name: an
 * exact code first, then cities and codes starting with it, bigger
 * airports ahead of smaller ones. */
export function searchAirports(input: string, limit = 7) {
  const query = fold(input.trim());
  if (query.length < 2) return [];
  const words = query.split(/[^a-z0-9]+/).filter(Boolean);
  if (words.length === 0) return [];

  const found: { entry: Entry; score: number }[] = [];
  for (const entry of entries()) {
    let score = 0;
    if (entry.codes.includes(query)) score = 1000;
    else if (entry.city.startsWith(query)) score = 300;
    else if (entry.codes.some((code) => code.startsWith(query))) score = 280;
    else if (entry.name.startsWith(query)) score = 250;
    else if (words.every((w) => entry.words.some((each) => each.startsWith(w))))
      score = 150;
    if (score) found.push({ entry, score: score + entry.size });
  }
  return found
    .sort(
      (a, b) => b.score - a.score || a.entry.name.localeCompare(b.entry.name),
    )
    .slice(0, limit)
    .map(({ entry }) => suggestion(entry.airport));
}
