"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { canonicalCode, findAirport } from "@/lib/airports";
import { CONDITIONS, normalizeTime } from "@/lib/flight-fields";
import { isDate, type ImportedFlight } from "@/lib/flight-import";
import { createClient } from "@/lib/supabase/server";

/** For each code in a file: the one code its airport goes by, and whether
 * it's an airport we know. */
export async function checkAirports(codes: string[]) {
  if (!Array.isArray(codes)) return {};
  return Object.fromEntries(
    codes
      .slice(0, 20_000)
      .filter((code) => typeof code === "string" && code.length <= 8)
      .map((code) => [
        code,
        { code: canonicalCode(code), known: findAirport(code) !== null },
      ]),
  );
}

const words = (value: unknown, max: number) =>
  typeof value === "string" ? value.trim().slice(0, max) || null : null;
const whole = (value: unknown, min: number, max: number) =>
  Number.isInteger(value) && Number(value) >= min && Number(value) <= max
    ? Number(value)
    : null;

// The preview was made in the browser, so everything is checked afresh.
function checked(flight: ImportedFlight) {
  if (!flight || typeof flight !== "object") return null;
  const code = (value: unknown) =>
    typeof value === "string" && /^[A-Z0-9-]{2,8}$/.test(value) ? value : null;
  const departure = code(flight.departure);
  const arrival = code(flight.arrival);
  const aircraft = words(flight.aircraft, 80);
  const hours = Math.round(Number(flight.hours) * 10) / 10;
  if (
    !departure ||
    !arrival ||
    !aircraft ||
    typeof flight.flown_on !== "string" ||
    !isDate(flight.flown_on) ||
    !(hours >= 0.1 && hours <= 999)
  ) {
    return null;
  }
  return {
    flown_on: flight.flown_on,
    airline: words(flight.airline, 80),
    aircraft,
    departure,
    arrival,
    hours,
    notes: words(flight.notes, 5000),
    rating: whole(flight.rating, 1, 10),
    takeoff_time: normalizeTime(words(flight.takeoff_time, 8) ?? "") ?? null,
    landing_time: normalizeTime(words(flight.landing_time, 8) ?? "") ?? null,
    landing_rate_fpm: whole(flight.landing_rate_fpm, 0, 5000),
    conditions: CONDITIONS.some(([id]) => id === flight.conditions)
      ? flight.conditions
      : null,
    weather: words(flight.weather, 100),
  };
}

/** Adds a batch of flights (at most 500) to the log: all of them, or, on
 * an error, none. */
export async function importFlights(
  flights: ImportedFlight[],
): Promise<{ added: number } | { error: string }> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  if (!Array.isArray(flights) || flights.length === 0 || flights.length > 500) {
    return { error: "Import between 1 and 500 flights at a time." };
  }
  const rows = flights.map(checked);
  if (rows.some((row) => row === null)) {
    return { error: "Some of these flights are missing details." };
  }

  const { error } = await supabase
    .from("flights")
    .insert(rows.map((row) => ({ user_id: user.id, ...row })));
  if (error) return { error: error.message };

  for (const path of ["/flights", "/log", "/plan", "/stats"]) {
    revalidatePath(path);
  }
  return { added: rows.length };
}
