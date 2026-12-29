import "server-only";
import { cache } from "react";
import { createClient } from "@/lib/supabase/server";
import { NO_EXTRAS } from "@/lib/flight-fields";
import type { Flight } from "../../flights/flights-data";

type SharedMap = {
  display_name: string | null;
  flights: Omit<Flight, "notes">[];
};

/** A shared flight map by its link's id, or null if there's none. One
 * lookup per request, shared by the page and its metadata. */
export const loadShare = cache(async (shareId: string) => {
  if (!/^[A-Za-z0-9_-]{16,64}$/.test(shareId)) return null;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("shared_flight_map", {
    p_share_id: shareId,
  });
  if (error || !data) return null;
  const share = data as SharedMap;
  return {
    name: share.display_name,
    title: share.display_name
      ? `${share.display_name}'s Flight Map`
      : "Flight Map",
    flights: share.flights.map((flight): Flight => ({
      ...NO_EXTRAS,
      ...flight,
      hours: Number(flight.hours),
      notes: null,
    })),
  };
});
