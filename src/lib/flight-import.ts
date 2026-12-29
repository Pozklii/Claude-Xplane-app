// Reads flights from a file to add to the Flight Log: X-Plane's own logbook
// ("Output/logbooks/X-Plane Pilot.txt") or a spreadsheet's CSV (the Flight
// Log's own download, or one like it). Runs in the browser, for a preview,
// and the result is checked again on the server before it's saved.

import {
  CONDITIONS,
  normalizeTime,
  type Conditions,
  type FlightExtras,
} from "./flight-fields";

/** A flight ready to log. */
export type ImportedFlight = {
  flown_on: string;
  airline: string | null;
  aircraft: string;
  departure: string;
  arrival: string;
  hours: number;
  notes: string | null;
  rating: number | null;
} & FlightExtras;

export type ParsedFile = {
  kind: "xplane" | "csv";
  flights: ImportedFlight[];
  /** Lines that couldn't be used, and why. */
  problems: { line: number; reason: string }[];
  /** X-Plane sessions too short to count as a flight (under 0.1 h). */
  tooShort: number;
  /** How ambiguous dates (03/04/2025) were read, when there were any. */
  dates?: "day first" | "month first";
};

export const MAX_IMPORT = 10_000;
const AIRPORT_CODE = /^[A-Z0-9-]{2,8}$/;

const tenths = (hours: number) => Math.round(hours * 10) / 10;

/** Whether it's a real calendar date, "YYYY-MM-DD", in flying's lifetime. */
export function isDate(text: string) {
  const match = text.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!match || Number(match[1]) < 1903) return false;
  const date = new Date(`${text}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().startsWith(text);
}

export function parseFlightFile(text: string): ParsedFile {
  const clean = text.replace(/^﻿/, "");
  return isXPlaneLogbook(clean) ? parseXPlane(clean) : parseCsv(clean);
}

// ------------------------------------------------------- X-Plane's logbook

// Starts "I" (or "A"), then "1 Version"; each flight is then a line of
// columns: 2, date (YYMMDD), from, to, landings, hours, cross-country,
// instrument and night hours, tail number, aircraft; "99" ends it. The tail
// number can be missing.
const isXPlaneLogbook = (text: string) =>
  /^\s*[IA]\s*\r?\n\s*\d+\s+version/i.test(text) ||
  /^\s*2\s+\d{6}\s+\S+\s+\S+\s+\d+\s+[\d.]+\s/m.test(text);

function parseXPlane(text: string): ParsedFile {
  const result: ParsedFile = {
    kind: "xplane",
    flights: [],
    problems: [],
    tooShort: 0,
  };
  const lines = text.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const columns = lines[i].trim().split(/\s+/);
    if (columns[0] === "99" && columns.length === 1) break;
    if (columns[0] !== "2") continue;
    const problem = (reason: string) =>
      result.problems.push({ line: i + 1, reason });
    if (columns.length < 9) {
      problem("not a whole flight");
      continue;
    }

    const [, day, from, to, landings, time, , , night, ...rest] = columns;
    const flownOn = day.replace(/^(\d\d)(\d\d)(\d\d)$/, "20$1-$2-$3");
    const departure = from.toUpperCase();
    const arrival = to.toUpperCase();
    const hours = tenths(Number(time));
    if (!isDate(flownOn)) {
      problem(`no such date as ${day}`);
      continue;
    }
    if (!AIRPORT_CODE.test(departure) || !AIRPORT_CODE.test(arrival)) {
      problem("no airport codes");
      continue;
    }
    if (!Number.isFinite(hours)) {
      problem(`${time} isn't a number of hours`);
      continue;
    }
    if (hours < 0.1) {
      result.tooShort++;
      continue;
    }

    // With only one of the two, it's the aircraft.
    const tail = rest.length > 1 ? rest[0] : null;
    const aircraft = (rest.length > 1 ? rest.slice(1) : rest)
      .join(" ")
      .replace(/_/g, " ")
      .trim();
    const landed = Number(landings);
    const details = [
      tail?.replace(/_/g, " "),
      Number.isInteger(landed) && `${landed} landing${landed === 1 ? "" : "s"}`,
    ].filter(Boolean);
    result.flights.push({
      flown_on: flownOn,
      airline: null,
      aircraft: aircraft.slice(0, 80) || "Unknown aircraft",
      departure,
      arrival,
      hours,
      notes: `From X-Plane's logbook${details.length ? `: ${details.join(", ")}` : ""}.`,
      rating: null,
      takeoff_time: null,
      landing_time: null,
      landing_rate_fpm: null,
      // Mostly in the dark; anything else isn't recorded.
      conditions: Number(night) >= hours / 2 ? "night" : null,
      weather: null,
    });
  }
  return result;
}

// --------------------------------------------------------------------- CSV

/** The rows of a CSV file, with quoted cells (which can hold commas, line
 * breaks and doubled quotes), and the line each starts on. */
function csvRows(text: string, separator: string) {
  const rows: { line: number; cells: string[] }[] = [];
  let cells: string[] = [];
  let cell = "";
  let quoted = false;
  let line = 1;
  let start = 1;
  const endRow = () => {
    cells.push(cell);
    if (cells.some((each) => each.trim())) rows.push({ line: start, cells });
    cells = [];
    cell = "";
  };
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (c === "\n") line++;
    if (quoted) {
      if (c !== '"') cell += c;
      else if (text[i + 1] === '"') {
        cell += '"';
        i++;
      } else quoted = false;
    } else if (c === '"' && cell === "") quoted = true;
    else if (c === separator) {
      cells.push(cell);
      cell = "";
    } else if (c === "\n") {
      endRow();
      start = line;
    } else if (c !== "\r") cell += c;
  }
  endRow();
  return rows;
}

type Column =
  | "date"
  | "from"
  | "to"
  | "airline"
  | "aircraft"
  | "hours"
  | "takeoff"
  | "landing"
  | "rate"
  | "conditions"
  | "weather"
  | "rating"
  | "notes";

// Headings each column goes by (letters only, lower case): the Flight
// Log's own first, then others in use.
const HEADINGS: Record<Column, string[]> = {
  date: ["date", "flownon", "flightdate"],
  from: ["from", "departure", "origin", "dep", "departureairport"],
  to: ["to", "arrival", "destination", "arr", "arrivalairport"],
  airline: ["airline", "operator"],
  aircraft: ["aircraft", "aircrafttype", "type", "plane"],
  hours: ["hours", "flighttime", "duration", "totaltime", "time"],
  takeoff: ["takeoff", "takeofftime"],
  landing: ["landing", "landingtime"],
  rate: ["landingratefpm", "landingrate"],
  conditions: ["conditions"],
  weather: ["weather"],
  rating: ["flightrating", "rating"],
  notes: ["notes", "remarks", "comments"],
};
const REQUIRED: [Column, string][] = [
  ["date", "Date"],
  ["from", "From"],
  ["to", "To"],
  ["aircraft", "Aircraft"],
  ["hours", "Hours"],
];

/** A CSV file that isn't one of flights, in words to show. */
export class ImportError extends Error {}

function parseCsv(text: string): ParsedFile {
  const heading = text.slice(0, text.search(/\r?\n|$/));
  const separator = [",", ";", "\t"].reduce((best, each) =>
    heading.split(each).length > heading.split(best).length ? each : best,
  );
  const [header, ...rows] = csvRows(text, separator);
  const names = (header?.cells ?? []).map((name) =>
    name.toLowerCase().replace(/[^a-z]/g, ""),
  );
  const at = Object.fromEntries(
    Object.entries(HEADINGS).map(([column, headings]) => [
      column,
      headings.map((each) => names.indexOf(each)).find((i) => i >= 0) ?? -1,
    ]),
  ) as Record<Column, number>;
  const missing = REQUIRED.filter(([column]) => at[column] < 0);
  if (missing.length > 0) {
    throw new ImportError(
      missing.length === REQUIRED.length
        ? "This doesn't look like a list of flights. Choose X-Plane's logbook (X-Plane Pilot.txt) or a CSV file with a heading row."
        : `The heading row has no ${missing.map(([, name]) => name).join(", ")} column.`,
    );
  }

  const value = (cells: string[], column: Column) => {
    const text = at[column] < 0 ? "" : (cells[at[column]] ?? "").trim();
    // The download puts ' before a leading = + - @, so a spreadsheet
    // doesn't run it as a formula.
    return text.replace(/^'(?=[=+\-@])/, "");
  };

  // A spreadsheet may have rewritten the dates its own way. Where they're
  // like 03/04/2025, one with a number over 12 settles which part is the
  // day; if none does, day first, as this app shows dates.
  const slashed = rows.flatMap(({ cells }) => {
    const match = value(cells, "date").match(
      /^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2}|\d{4})$/,
    );
    return match ? [[Number(match[1]), Number(match[2])]] : [];
  });
  const monthFirst =
    slashed.some(([, b]) => b > 12) && !slashed.some(([a]) => a > 12);

  const result: ParsedFile = {
    kind: "csv",
    flights: [],
    problems: [],
    tooShort: 0,
    ...(slashed.length > 0
      ? {
          dates: monthFirst ? ("month first" as const) : ("day first" as const),
        }
      : {}),
  };
  for (const { line, cells } of rows) {
    const flight = readRow((column) => value(cells, column), monthFirst);
    if ("problem" in flight) {
      result.problems.push({ line, reason: flight.problem });
    } else result.flights.push(flight);
  }
  return result;
}

function readDate(text: string, monthFirst: boolean) {
  const iso = text.match(/^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[T ].*)?$/);
  const other = text.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2}|\d{4})$/);
  const parts = iso
    ? [iso[1], iso[2], iso[3]]
    : other
      ? [
          other[3].length === 2 ? `20${other[3]}` : other[3],
          other[monthFirst ? 1 : 2],
          other[monthFirst ? 2 : 1],
        ]
      : null;
  const date = parts?.map((part) => part.padStart(2, "0")).join("-");
  return date && isDate(date) ? date : null;
}

/** "1.5", "1,5" or "1:30" as hours. */
function readHours(text: string) {
  const clock = text.match(/^(\d+):([0-5]\d)(?::\d\d)?$/);
  const hours = clock
    ? Number(clock[1]) + Number(clock[2]) / 60
    : text
      ? Number(text.replace(",", ".").replace(/\s*h$/i, ""))
      : NaN;
  return Number.isFinite(hours) ? tenths(hours) : null;
}

function readRow(
  value: (column: Column) => string,
  monthFirst: boolean,
): ImportedFlight | { problem: string } {
  const flownOn = readDate(value("date"), monthFirst);
  if (!flownOn) {
    return {
      problem: value("date")
        ? `"${value("date")}" isn't a date we can read`
        : "no date",
    };
  }
  const departure = value("from").toUpperCase();
  const arrival = value("to").toUpperCase();
  if (!AIRPORT_CODE.test(departure) || !AIRPORT_CODE.test(arrival)) {
    return { problem: "needs an airport code for both From and To" };
  }
  const aircraft = value("aircraft").slice(0, 80);
  if (!aircraft) return { problem: "no aircraft" };
  const hours = readHours(value("hours"));
  if (hours === null || hours < 0.1 || hours > 999) {
    return { problem: `"${value("hours")}" isn't a number of hours` };
  }

  // The rest is optional: anything unreadable is left out.
  const rating = Number(value("rating"));
  const rate = Math.abs(Number(value("rate").replace(/,/g, "") || NaN));
  const conditionsText = value("conditions").toLowerCase();
  const conditions: Conditions | null =
    CONDITIONS.find(
      ([id, label]) =>
        id === conditionsText || label.toLowerCase() === conditionsText,
    )?.[0] ?? null;
  return {
    flown_on: flownOn,
    airline: value("airline").slice(0, 80) || null,
    aircraft,
    departure,
    arrival,
    hours,
    notes: value("notes").slice(0, 5000) || null,
    rating:
      Number.isInteger(rating) && rating >= 1 && rating <= 10 ? rating : null,
    takeoff_time: normalizeTime(value("takeoff")) ?? null,
    landing_time: normalizeTime(value("landing")) ?? null,
    landing_rate_fpm: Number.isInteger(rate) && rate <= 5000 ? rate : null,
    conditions,
    weather: value("weather").slice(0, 100) || null,
  };
}

// -------------------------------------------------------------- Duplicates

/** What's needed of a flight to spot it again. */
export type FlightTrace = {
  flown_on: string;
  departure: string;
  arrival: string;
  hours: number;
};

/** For each flight in a file, whether the log has it already: "same" (day,
 * route and hours), or "similar" (day and route, but not the hours). Two
 * alike in the file need two alike in the log, so real repeats, such as an
 * hour of circuits, aren't taken for copies. */
export function findLogged(
  file: FlightTrace[],
  log: FlightTrace[],
  canonical: (code: string) => string,
): ("same" | "similar" | null)[] {
  const route = (f: FlightTrace) =>
    [f.flown_on, canonical(f.departure), canonical(f.arrival)].join("|");
  const exact = (f: FlightTrace) => `${route(f)}|${Number(f.hours).toFixed(1)}`;
  const left = new Map<string, number>();
  const routes = new Map<string, number>();
  const add = (map: Map<string, number>, key: string, n: number) =>
    map.set(key, (map.get(key) ?? 0) + n);
  for (const flight of log) {
    add(left, exact(flight), 1);
    add(routes, route(flight), 1);
  }
  const status = file.map((flight): "same" | null => {
    if (!left.get(exact(flight))) return null;
    add(left, exact(flight), -1);
    add(routes, route(flight), -1);
    return "same";
  });
  return file.map((flight, i) => {
    if (status[i] || !routes.get(route(flight))) return status[i];
    add(routes, route(flight), -1);
    return "similar";
  });
}
