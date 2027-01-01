import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { findAirline } from "@/lib/airlines";
import type { SavedConfirmedFlight } from "../flights/confirmed-flight-actions";
import type { ConfirmedFlight } from "../flights/confirmed-flight-store";
import { FlightPlanner } from "../flights/flight-planner";
import { allRows } from "../flights/flights-data";
import { summarizeFlying } from "../flights/flying-summary";
import { suggestNextFlights } from "../flights/next-flights";
import { PlannerProvider, type RoutePlan } from "../flights/planner-context";
import { getChallenges, getSuggestionRoutes } from "../flights/planner-data";
import { SkyPage } from "../app-sky";
import styles from "../home.module.css";

export const metadata: Metadata = { title: "Flight Plan · Flight World" };

type LoggedFlight = {
  airline: string | null;
  aircraft: string;
  departure: string;
  arrival: string;
};

// The flight planner, on its own page: look up any airport (details and
// live METAR), browse real-world routes to fly next, or take on a
// challenging one. It's personalised from the flight log — your most-used
// airports as quick picks, your favourite (or most-flown) aircraft, and
// which routes you've already flown. `?airport=CODE` opens with that
// airport shown (the flights page's globe links here), and `?from=…&to=…`
// (with `airline` and `aircraft`) with that flight in the route panel (a
// logged flight's "Fly it again" and "Plan the return").
export default async function PlanPage(props: PageProps<"/plan">) {
  const user = await getCurrentUser();

  if (!user) {
    redirect("/login");
  }
  const supabase = await createClient();

  const [{ data: flights }, { data: preferences }, searchParams, confirmed] =
    await Promise.all([
      allRows<LoggedFlight>((from, to) =>
        supabase
          .from("flights")
          .select("airline, aircraft, departure, arrival", { count: "exact" })
          // Newest first, as in the log.
          .order("flown_on", { ascending: false })
          .order("created_at", { ascending: false })
          .order("id")
          .range(from, to)
          .returns<LoggedFlight[]>(),
      ),
      // Errors (e.g. the table not created yet) just mean no favourites.
      supabase
        .from("user_preferences")
        .select("favourite_airline, favourite_aircraft")
        .maybeSingle<{
          favourite_airline: string | null;
          favourite_aircraft: string | null;
        }>(),
      props.searchParams,
      // The flight confirmed on any of the user's devices (see
      // ConfirmedFlightPanel).
      supabase
        .from("confirmed_flights")
        .select("flight, updated_at")
        .maybeSingle<{
          flight: ConfirmedFlight | null;
          updated_at: string;
        }>(),
    ]);
  // undefined: the account can't hold one yet (table not created).
  const savedConfirmedFlight: SavedConfirmedFlight = confirmed.error
    ? undefined
    : confirmed.data
      ? { flight: confirmed.data.flight, updatedAt: confirmed.data.updated_at }
      : null;

  const flying = summarizeFlying(flights ?? []);
  const favouriteAirline = preferences?.favourite_airline ?? null;
  const favouriteAircraft = preferences?.favourite_aircraft ?? null;
  const aircraft = favouriteAircraft ?? flying.topAircraft ?? "A320";
  const favourite = favouriteAirline
    ? {
        name: favouriteAirline,
        iata: findAirline(favouriteAirline)?.iata ?? null,
      }
    : null;
  const text = (value: string | string[] | undefined) =>
    typeof value === "string" ? value.trim().slice(0, 80) : "";
  const code = (value: string | string[] | undefined) =>
    /^[A-Za-z0-9]{3,4}$/.test(text(value)) ? text(value).toUpperCase() : "";
  const initialAirport = code(searchParams.airport) || null;
  const from = code(searchParams.from);
  const to = code(searchParams.to);
  const initialPlan: RoutePlan | undefined =
    from || to
      ? {
          from,
          to,
          airline: text(searchParams.airline),
          aircraft: text(searchParams.aircraft),
        }
      : undefined;

  return (
    <PlannerProvider
      // A different flight in the address is a fresh start.
      key={JSON.stringify([initialAirport, initialPlan])}
      initialAirport={initialAirport}
      initialPlan={initialPlan}
    >
      <SkyPage>
        <section className={`${styles.page} ${styles.skyBand}`}>
          <div className="mx-auto flex w-full max-w-3xl flex-col gap-1 px-6 pt-12 pb-8">
            <h1 className={`${styles.introHeading} text-3xl font-semibold`}>
              Flight Plan
            </h1>
            <p className={`${styles.featureText} text-sm`}>
              Look up an airport and its live weather, find a real-world route
              to fly next, or take on a challenging one.
            </p>
          </div>
        </section>

        <div className="mx-auto flex w-full max-w-3xl flex-1 flex-col gap-10 px-6 pb-12">
          <FlightPlanner
            quickCodes={flying.topAirports}
            routes={getSuggestionRoutes()}
            challenges={getChallenges()}
            defaultAircraft={aircraft}
            favouriteAirline={favourite}
            nextFlights={suggestNextFlights({
              lastArrival: flights?.[0]?.arrival ?? null,
              knownAirports: flying.topAirports,
              flownPairs: flying.flownPairs,
              aircraft,
              favouriteAirline: favourite,
            })}
            flownRouteKeys={flying.flownPairs}
            savedConfirmedFlight={savedConfirmedFlight}
          />
        </div>
      </SkyPage>
    </PlannerProvider>
  );
}
