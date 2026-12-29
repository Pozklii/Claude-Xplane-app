import "server-only";
import data from "./data/airports.json";

export type Airport = {
  code: string;
  name: string;
  city: string;
  lat: number;
  lon: number;
  /** ISO 3166-1 alpha-2 country code. */
  country: string | null;
  /** OurAirports ident, the key into airport-details.json. */
  ident: string | null;
};

const airports = data as Record<string, Omit<Airport, "code">>;

/**
 * Looks up an airport by ICAO or IATA code. The bundled dataset is derived
 * from OurAirports (ourairports.com/data, public domain) — ~19k airports
 * with a usable ICAO and/or IATA code, closed airports excluded — keyed by
 * both codes, uppercased.
 */
export function findAirport(code: string): Airport | null {
  const key = code.trim().toUpperCase();
  const airport = airports[key];
  return airport ? { ...airport, code: key } : null;
}

// Each airport's codes together (both spellings lead to one OurAirports
// ident), built on first use.
let codesByIdent: Map<string, string[]> | null = null;

/** An airport's codes, ICAO first: "LHR" and "EGLL" both give
 * ["EGLL", "LHR"]. An unknown code gives just itself. */
export function airportCodes(code: string): string[] {
  const key = code.trim().toUpperCase();
  const ident = airports[key]?.ident;
  if (!ident) return [key];
  if (!codesByIdent) {
    codesByIdent = new Map();
    for (const [each, airport] of Object.entries(airports)) {
      if (!airport.ident) continue;
      const codes = codesByIdent.get(airport.ident);
      if (codes) codes.push(each);
      else codesByIdent.set(airport.ident, [each]);
    }
    for (const codes of codesByIdent.values()) {
      codes.sort((a, b) => b.length - a.length || a.localeCompare(b));
    }
  }
  return codesByIdent.get(ident) ?? [key];
}

/** The one code an airport goes by, however it was typed (LHR → EGLL), so
 * the same airport is never counted as two. */
export const canonicalCode = (code: string) => airportCodes(code)[0];

/** Every airport once, by its canonical code. */
export function allAirports(): Airport[] {
  return Object.entries(airports).flatMap(([code, airport]) =>
    canonicalCode(code) === code ? [{ ...airport, code }] : [],
  );
}
