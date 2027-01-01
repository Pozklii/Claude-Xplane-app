import "server-only";
import type { createClient } from "@/lib/supabase/server";
import { findAirline } from "@/lib/airlines";
import { canonicalCode, findAirport } from "@/lib/airports";
import { distanceNm } from "@/lib/geo";
import { formatDate } from "@/lib/dates";
import {
  conditionsLabel,
  EXTRA_COLUMNS,
  NO_EXTRAS,
  timeMinutes,
  type FlightExtras,
} from "@/lib/flight-fields";
import type { GlobeArc, GlobePoint } from "./flight-globe";
import type { FlightDetails } from "./selected-flight-card";
import { listFolder } from "./storage-files";
import { thumbnailFolder } from "./thumbnail-path";
import type { MediaItem } from "./flight-media";

// Loading a signed-in user's flights, shared by the Flight Map (/flights)
// and Flight Log (/log) pages: the flights themselves, each one's uploaded
// media and chosen thumbnail, the summary card's details, and the globe's
// points and routes.

export type Flight = {
  id: string;
  flown_on: string;
  airline: string | null;
  aircraft: string;
  departure: string;
  arrival: string;
  hours: number;
  notes: string | null;
  rating: number | null;
} & FlightExtras;

export type Preferences = {
  favourite_airline: string | null;
  favourite_aircraft: string | null;
};

const VIDEO_EXTENSIONS = new Set(["mp4", "mov", "webm", "m4v"]);
const IMAGE_EXTENSIONS = new Set(["png", "jpg", "jpeg", "gif", "webp", "heic"]);

function kindForFilename(name: string): MediaItem["kind"] {
  const ext = name.split(".").pop()?.toLowerCase() ?? "";
  if (IMAGE_EXTENSIONS.has(ext)) return "image";
  if (VIDEO_EXTENSIONS.has(ext)) return "video";
  return "other";
}

type Thumbnail = { path: string; url: string };
type Client = Awaited<ReturnType<typeof createClient>>;

/** Every file the user has uploaded, as full storage paths: one request
 * per thousand files, however many flights there are. */
async function listUserFiles(supabase: Client, userId: string) {
  const bucket = supabase.storage.from("flight-media");
  const paths: string[] = [];
  let cursor: string | undefined;
  do {
    const { data, error } = await bucket.listV2({
      prefix: `${userId}/`,
      limit: 1000,
      cursor,
    });
    if (error || !data) return listFolders(supabase, userId);
    paths.push(...data.objects.map((file) => file.key ?? file.name));
    cursor = data.hasNext ? data.nextCursor : undefined;
  } while (cursor);
  return paths;
}

// The same by walking the folders, for storage without the flat listing:
// only the flights that have files are looked into.
async function listFolders(supabase: Client, userId: string) {
  const list = (folder: string) => listFolder(supabase, folder);
  const [flightFolders, thumbnailFolders] = await Promise.all([
    list(userId),
    list(`${userId}/thumbnails`),
  ]);
  const folders = [
    ...flightFolders
      .filter((name) => name !== "thumbnails")
      .map((name) => `${userId}/${name}`),
    ...thumbnailFolders.map((name) => thumbnailFolder(userId, name)),
  ];
  const files = await Promise.all(
    folders.map(async (folder) =>
      (await list(folder)).map((name) => `${folder}/${name}`),
    ),
  );
  return files.flat();
}

const SIGNED_AT_ONCE = 500;

/** The media and chosen thumbnails among these files, by flight, with links
 * to show them that last an hour; only for the flights asked for, if given
 * (each link is a few hundred characters on the page). */
async function signMedia(
  supabase: Client,
  files: string[],
  flightIds?: Set<string>,
) {
  const media = new Map<string, MediaItem[]>();
  const thumbnails = new Map<string, Thumbnail>();
  // By name, which starts with the upload time: oldest first, so the last
  // thumbnail is the newest (in case a replace was interrupted before the
  // old one was removed).
  const paths = files
    .filter((path) => {
      if (path.endsWith("/.emptyFolderPlaceholder")) return false;
      const [, folder, name] = path.split("/");
      return flightIds?.has(folder === "thumbnails" ? name : folder) ?? true;
    })
    .sort();
  const batches = Array.from(
    { length: Math.ceil(paths.length / SIGNED_AT_ONCE) },
    (_, i) => paths.slice(i * SIGNED_AT_ONCE, (i + 1) * SIGNED_AT_ONCE),
  );
  const signed = await Promise.all(
    batches.map((batch) =>
      supabase.storage.from("flight-media").createSignedUrls(batch, 3600),
    ),
  );
  batches.forEach((batch, b) => {
    batch.forEach((path, i) => {
      const url = signed[b].data?.[i]?.signedUrl;
      if (!url) return;
      const [, folder, ...rest] = path.split("/");
      if (folder === "thumbnails" && rest.length === 2) {
        thumbnails.set(rest[0], { path, url });
      } else if (rest.length === 1) {
        const items = media.get(folder) ?? [];
        items.push({
          path,
          name: rest[0],
          url,
          kind: kindForFilename(rest[0]),
        });
        media.set(folder, items);
      }
    });
  });
  return { media, thumbnails };
}

export function buildFlightDetails(
  flights: Flight[],
  mediaByFlight: Map<string, MediaItem[]>,
  thumbnailByFlight: Map<string, Thumbnail>,
) {
  const details: Record<string, FlightDetails> = {};
  for (const flight of flights) {
    const from = findAirport(flight.departure);
    const to = findAirport(flight.arrival);
    // Only flights drawn on the globe can be selected there.
    if (!from || !to) continue;
    const images = (mediaByFlight.get(flight.id) ?? []).filter(
      (item) => item.kind === "image",
    );
    const custom = thumbnailByFlight.get(flight.id) ?? null;
    details[flight.id] = {
      date: flight.flown_on,
      airline: flight.airline,
      airlineIata: findAirline(flight.airline)?.iata ?? null,
      aircraft: flight.aircraft,
      from: { code: from.code, city: from.city, country: from.country },
      to: { code: to.code, city: to.city, country: to.country },
      rating: flight.rating,
      hours: Number(flight.hours),
      distanceNm: distanceNm(from, to),
      notes: flight.notes,
      times:
        flight.takeoff_time || flight.landing_time
          ? {
              takeoff: timeMinutes(flight.takeoff_time) ?? undefined,
              landing: timeMinutes(flight.landing_time) ?? undefined,
            }
          : undefined,
      landingRateFpm: flight.landing_rate_fpm,
      conditions: conditionsLabel(flight.conditions),
      weather: flight.weather,
      thumbnailUrl: custom?.url ?? images[0]?.url ?? null,
      customThumbnailPath: custom?.path ?? null,
      images: images.map(({ path, name, url }) => ({ path, name, url })),
    };
  }
  return details;
}

export function buildGlobeData(flights: Flight[]) {
  const pointsByCode = new Map<string, GlobePoint>();
  const arcs: GlobeArc[] = [];
  const unresolvedCodes = new Set<string>();
  // One point per airport, by the code it was first logged with, whether
  // later flights said LHR or EGLL.
  const pointCodes = new Map<string, string>();
  const pointCode = (code: string) => {
    const key = canonicalCode(code);
    if (!pointCodes.has(key)) pointCodes.set(key, code);
    return pointCodes.get(key)!;
  };

  for (const flight of flights) {
    const from = findAirport(flight.departure);
    const to = findAirport(flight.arrival);

    if (from) {
      const code = pointCode(from.code);
      pointsByCode.set(code, {
        code,
        name: from.name,
        city: from.city,
        lat: from.lat,
        lng: from.lon,
      });
    } else {
      unresolvedCodes.add(flight.departure);
    }

    if (to) {
      const code = pointCode(to.code);
      pointsByCode.set(code, {
        code,
        name: to.name,
        city: to.city,
        lat: to.lat,
        lng: to.lon,
      });
    } else {
      unresolvedCodes.add(flight.arrival);
    }

    if (from && to) {
      arcs.push({
        id: flight.id,
        startLat: from.lat,
        startLng: from.lon,
        endLat: to.lat,
        endLng: to.lon,
        fromCode: pointCode(from.code),
        toCode: pointCode(to.code),
        label: `${flight.aircraft} · ${from.code} → ${to.code} · ${formatDate(flight.flown_on)}`,
      });
    }
  }

  return {
    points: Array.from(pointsByCode.values()),
    arcs,
    unresolvedCodes: Array.from(unresolvedCodes),
  };
}

const FLIGHT_COLUMNS =
  "id, flown_on, airline, aircraft, departure, arrival, hours, notes";

// 42703 (Postgres) / PGRST204 (PostgREST): no such column — a migration
// not yet run on this database.
const missingColumn = (code: string | undefined) =>
  code === "42703" || code === "PGRST204";

/** Every row of a query. Supabase returns at most 1,000 at a time, so this
 * asks again from where the last answer stopped until it has them all. */
export async function allRows<Row>(
  page: (
    from: number,
    to: number,
  ) => PromiseLike<{
    data: Row[] | null;
    count: number | null;
    error: { message: string; code?: string } | null;
  }>,
) {
  const rows: Row[] = [];
  for (;;) {
    const { data, count, error } = await page(rows.length, rows.length + 999);
    if (error) return { data: null, error };
    rows.push(...(data ?? []));
    if (!data?.length || rows.length >= (count ?? 0)) {
      return { data: rows, error: null };
    }
  }
}

/** Loads the whole log, still working (without the extra details, and then
 * without ratings) on a database the newer migrations haven't been run on
 * yet. */
export async function loadFlights(supabase: Client) {
  const query = (columns: string) =>
    allRows<Partial<Flight>>((from, to) =>
      supabase
        .from("flights")
        .select(columns, { count: "exact" })
        .order("flown_on", { ascending: false })
        // A fixed order within a day, so no flight is missed or repeated
        // between pages.
        .order("created_at", { ascending: false })
        .order("id")
        .range(from, to)
        .returns<Partial<Flight>[]>(),
    );
  let result = await query(`${FLIGHT_COLUMNS}, rating, ${EXTRA_COLUMNS}`);
  if (missingColumn(result.error?.code)) {
    result = await query(`${FLIGHT_COLUMNS}, rating`);
  }
  if (missingColumn(result.error?.code)) {
    result = await query(FLIGHT_COLUMNS);
  }
  return {
    data:
      result.data?.map(
        (flight) => ({ rating: null, ...NO_EXTRAS, ...flight }) as Flight,
      ) ?? null,
    error: result.error,
  };
}

/** The user's flights, and a way to get everything the pages show about the
 * ones they're showing: all of them on the map, a part at a time in the
 * log. */
export async function loadFlightLog(supabase: Client, userId: string) {
  const [{ data, error }, files] = await Promise.all([
    loadFlights(supabase),
    listUserFiles(supabase, userId),
  ]);
  const flights = data ?? [];
  const detail = async (shown: Flight[]) => {
    const { media, thumbnails } = await signMedia(
      supabase,
      files,
      shown.length < flights.length
        ? new Set(shown.map((flight) => flight.id))
        : undefined,
    );
    return {
      mediaByFlight: media,
      details: buildFlightDetails(shown, media, thumbnails),
    };
  };
  return { flights, error, detail };
}

/** Totals for the pages' headers. */
export function flightTotals(flights: Flight[]) {
  const rated = flights.filter((flight) => flight.rating !== null);
  return {
    count: flights.length,
    totalHours: flights.reduce((sum, flight) => sum + Number(flight.hours), 0),
    averageRating:
      rated.length > 0
        ? rated.reduce((sum, flight) => sum + (flight.rating ?? 0), 0) /
          rated.length
        : null,
  };
}
