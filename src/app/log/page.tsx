import Link from "next/link";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { KNOWN_AIRCRAFT } from "@/lib/aircraft";
import { findAirline } from "@/lib/airlines";
import { airportCodes, canonicalCode, findAirport } from "@/lib/airports";
import { shortCity } from "@/lib/short-city";
import { countryName } from "@/lib/countries";
import { formatDate } from "@/lib/dates";
import { EXAMPLE_ROUTES } from "@/lib/example-flights/routes";
import { conditionsLabel, shortTime } from "@/lib/flight-fields";
import {
  applyLogQuery,
  logFilterOptions,
  parseLogQuery,
} from "@/lib/log-query";
import { AirlineLogo } from "../flights/airline-logo";
import { DeleteFlight } from "../flights/delete-flight";
import { FavouritesForm } from "../flights/favourites-form";
import { Flag } from "../flights/flag";
import { EditableFlight } from "../flights/editable-flight";
import { FlyAgainLinks } from "../flights/fly-again-links";
import { FlightMedia } from "../flights/flight-media";
import { FlightRow } from "../flights/flight-row";
import { FlightsHeader } from "../flights/flights-header";
import {
  flightTotals,
  loadFlightLog,
  type Preferences,
} from "../flights/flights-data";
import { summarizeFlying } from "../flights/flying-summary";
import { LogFilters } from "../flights/log-filters";
import { LogSummary } from "../flights/log-summary";
import { NewFlightForm } from "../flights/new-flight-form";
import { RatingControl } from "../flights/rating-control";
import { SelectionProvider } from "../flights/selection-context";
import { StopPropagation } from "../flights/stop-propagation";
import { SkyPage } from "../app-sky";
import styles from "../home.module.css";

export const metadata = { title: "Flight Log · Flight World" };

// How many flights to list at first, and to add with each "Show more".
const PAGE_SIZE = 50;
// How many flights it takes before the search and filters are worth showing.
const FILTERS_FROM = 10;

// Every airline in the route table, offered as a favourite.
const routeAirlines = [
  ...new Set(
    EXAMPLE_ROUTES.flatMap((route) => (route.airline ? [route.airline] : [])),
  ),
];

// An airport as the filter lists it: one entry however it was typed.
function airportOption(code: string) {
  const airport = findAirport(code);
  return {
    value: canonicalCode(code),
    label: airport
      ? `${airportCodes(code).join(" / ")} · ${airport.city || airport.name}`
      : code,
  };
}

// The Flight Log: logging new flights, the user's favourites and flying
// summary, and the list of flights logged, with the picked flight's summary
// card at the top (and a link to it on the Flight Map, which has the globe).
export default async function LogPage(props: PageProps<"/log">) {
  const user = await getCurrentUser();

  if (!user) {
    redirect("/login");
  }
  const supabase = await createClient();

  const [{ flights, error, detail }, { data: preferences }, searchParams] =
    await Promise.all([
      loadFlightLog(supabase, user.id),
      // Errors (e.g. the table not created yet) just mean no favourites.
      supabase
        .from("user_preferences")
        .select("favourite_airline, favourite_aircraft")
        .maybeSingle<Preferences>(),
      props.searchParams,
    ]);

  // The search, filters and sort (see LogFilters), from the address.
  const query = parseLogQuery(searchParams);
  const matching = applyLogQuery(
    flights,
    query,
    (flight) =>
      [flight.departure, flight.arrival].flatMap((code) => {
        const airport = findAirport(code);
        return airport
          ? [airport.city, airport.name, ...airportCodes(code)]
          : [];
      }),
    canonicalCode,
  );
  if (query.airport) query.airport = canonicalCode(query.airport);
  const filtered = Object.keys(parseLogQuery({})).some(
    (key) =>
      query[key as keyof typeof query] !==
      parseLogQuery({})[key as keyof typeof query],
  );
  // A long log is listed a part at a time (?show=100…).
  const show = Math.max(PAGE_SIZE, Math.floor(Number(searchParams.show)) || 0);
  const shownFlights = matching.slice(0, show);
  const { mediaByFlight, details: flightDetails } = await detail(shownFlights);
  const moreParams = new URLSearchParams(
    Object.entries(searchParams).flatMap(([key, value]) =>
      typeof value === "string" ? [[key, value]] : [],
    ),
  );
  moreParams.set("show", String(show + PAGE_SIZE));

  const flying = summarizeFlying(flights);
  const totals = flightTotals(flights);
  const favouriteAirline = preferences?.favourite_airline ?? null;
  const favouriteAircraft = preferences?.favourite_aircraft ?? null;
  const favouriteAirlineIata = findAirline(favouriteAirline)?.iata ?? null;

  return (
    <SelectionProvider>
      <SkyPage>
        <section className={`${styles.page} ${styles.skyBand}`}>
          <div className="mx-auto flex w-full max-w-3xl flex-col gap-8 px-6 pt-12 pb-8">
            <FlightsHeader
              title="Flight Log"
              count={totals.count}
              totalHours={totals.totalHours}
              countries={flying.countries.length}
              averageRating={totals.averageRating}
            >
              <div className="mt-3 flex flex-wrap items-center gap-x-5 gap-y-1 text-sm">
                <Link
                  href="/flights"
                  className={`${styles.featureText} underline-offset-4 hover:underline`}
                >
                  See your flights on the Flight Map &rarr;
                </Link>
                {flights.length > 0 && (
                  <a
                    href="/log/export"
                    download
                    className={`${styles.featureText} inline-flex items-center gap-1.5 underline-offset-4 hover:underline`}
                  >
                    <svg
                      viewBox="0 0 16 16"
                      width="14"
                      height="14"
                      fill="none"
                      stroke="currentColor"
                      strokeWidth="1.5"
                      strokeLinecap="round"
                      strokeLinejoin="round"
                      aria-hidden="true"
                    >
                      <path d="M8 2.5v8M4.5 7.5 8 11l3.5-3.5M3 13.5h10" />
                    </svg>
                    Download your log (CSV)
                  </a>
                )}
                <Link
                  href="/log/import"
                  className={`${styles.featureText} inline-flex items-center gap-1.5 underline-offset-4 hover:underline`}
                >
                  <svg
                    viewBox="0 0 16 16"
                    width="14"
                    height="14"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="1.5"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                    aria-hidden="true"
                  >
                    <path d="M8 11V3M4.5 6 8 2.5 11.5 6M3 13.5h10" />
                  </svg>
                  Import flights (X-Plane or CSV)
                </Link>
              </div>
            </FlightsHeader>
            {/* The picked flight's summary, centred under the heading (nothing
              until one is picked). */}
            <div className="w-full max-w-md empty:hidden">
              <LogSummary details={flightDetails} userId={user.id} />
            </div>
          </div>
        </section>

        <div className="mx-auto flex w-full max-w-3xl flex-1 flex-col gap-10 px-6 pb-12">
          <NewFlightForm startOpen={!error && flights.length === 0} />

          {error && (
            <p className="text-sm text-red-600 dark:text-red-400">
              Could not load flights: {error.message}
            </p>
          )}

          <div className="flex flex-col gap-3">
            {!error && flights.length === 0 && (
              <p className="text-sm text-zinc-500 dark:text-zinc-500">
                No flights logged yet. Add your first one with the form above.
              </p>
            )}

            {/* A handful of flights needs no searching. */}
            {(flights.length >= FILTERS_FROM || filtered) && (
              <LogFilters
                query={query}
                options={logFilterOptions(flights, airportOption)}
                shown={matching.length}
                total={flights.length}
              />
            )}
            {shownFlights.length > 0 && (
              <p className="text-xs text-zinc-500 dark:text-zinc-500">
                Pick a flight to see its summary at the top of the page.
              </p>
            )}
            {flights.length > 0 && shownFlights.length === 0 && (
              <p className="text-sm text-zinc-500 dark:text-zinc-500">
                No flights match these filters.
              </p>
            )}

            {shownFlights.map((flight) => {
              const details = flightDetails[flight.id];
              const fromCountry =
                details?.from.country ?? findAirport(flight.departure)?.country;
              const toCountry =
                details?.to.country ?? findAirport(flight.arrival)?.country;
              const extras = [
                flight.takeoff_time &&
                  `Takeoff ${shortTime(flight.takeoff_time)}`,
                flight.landing_time &&
                  `Landing ${shortTime(flight.landing_time)}`,
                flight.landing_rate_fpm != null &&
                  `${flight.landing_rate_fpm.toLocaleString("en-US")} fpm`,
                conditionsLabel(flight.conditions),
                flight.weather,
              ].filter(Boolean) as string[];
              return (
                <FlightRow key={flight.id} id={flight.id}>
                  <EditableFlight
                    flight={flight}
                    actions={
                      <DeleteFlight
                        id={flight.id}
                        name={`${flight.departure} to ${flight.arrival}`}
                        files={mediaByFlight.get(flight.id)?.length ?? 0}
                      />
                    }
                  >
                    <div className="flex min-w-0 flex-1 flex-col gap-1.5">
                      <div className="flex flex-col">
                        <h3 className="flex flex-wrap items-center gap-2 text-xl font-semibold text-black dark:text-zinc-50">
                          <Flag
                            country={fromCountry}
                            label={countryName(fromCountry)}
                          />
                          {flight.departure}
                          <span className="text-zinc-400">&rarr;</span>
                          <Flag
                            country={toCountry}
                            label={countryName(toCountry)}
                          />
                          {flight.arrival}
                        </h3>
                        {details?.from.city && details.to.city && (
                          <p className="text-sm text-zinc-600 dark:text-zinc-400">
                            {shortCity(details.from.city)} to{" "}
                            {shortCity(details.to.city)}
                          </p>
                        )}
                      </div>
                      <div className="flex flex-wrap items-center gap-2 text-sm text-zinc-700 dark:text-zinc-300">
                        <span className="tabular-nums">
                          {formatDate(flight.flown_on)}
                        </span>
                        <span className="text-zinc-400">&middot;</span>
                        <span className="tabular-nums">
                          {Number(flight.hours).toFixed(1)}h
                        </span>
                        <span className="text-zinc-400">&middot;</span>
                        <span>{flight.aircraft}</span>
                        {flight.airline && (
                          <>
                            <span className="text-zinc-400">&middot;</span>
                            <span className="inline-flex items-center gap-2">
                              <AirlineLogo
                                name={flight.airline}
                                iata={findAirline(flight.airline)?.iata ?? null}
                              />
                              {flight.airline}
                            </span>
                          </>
                        )}
                      </div>
                      {extras.length > 0 && (
                        <p className="flex flex-wrap gap-x-3 gap-y-0.5 text-xs tabular-nums text-zinc-600 dark:text-zinc-400">
                          {extras.map((item) => (
                            <span key={item}>{item}</span>
                          ))}
                        </p>
                      )}
                      {flight.notes && (
                        <p className="text-sm text-zinc-600 dark:text-zinc-400">
                          {flight.notes}
                        </p>
                      )}
                      <StopPropagation>
                        <RatingControl
                          flightId={flight.id}
                          rating={flight.rating}
                        />
                      </StopPropagation>
                    </div>
                  </EditableFlight>

                  <StopPropagation>
                    <FlightMedia
                      flightId={flight.id}
                      userId={user.id}
                      items={mediaByFlight.get(flight.id) ?? []}
                    >
                      <FlyAgainLinks
                        from={flight.departure}
                        to={flight.arrival}
                        airline={flight.airline}
                        aircraft={flight.aircraft}
                      />
                    </FlightMedia>
                  </StopPropagation>
                </FlightRow>
              );
            })}
            {matching.length > shownFlights.length && (
              <Link
                href={`/log?${moreParams}`}
                scroll={false}
                replace
                className="self-center rounded-full border border-black/[.08] px-4 py-2 text-sm font-medium text-zinc-700 hover:bg-black/[.04] dark:border-white/[.3] dark:bg-[#0a1226]/80 dark:text-zinc-200 dark:hover:bg-[#1a2747]"
              >
                Show{" "}
                {Math.min(PAGE_SIZE, matching.length - shownFlights.length)}{" "}
                more of {matching.length}
              </Link>
            )}
          </div>

          <section
            className="m-rise flex flex-col gap-4 sky-card rounded-2xl border border-black/[.08] p-4 dark:border-white/[.145]"
            style={{ "--i": 2 } as React.CSSProperties}
          >
            <h2 className="text-lg font-semibold text-black dark:text-zinc-50">
              Your flying
            </h2>
            <div className="flex flex-col gap-2">
              <h3 className="text-sm font-semibold text-black dark:text-zinc-50">
                Favourites
              </h3>
              {(favouriteAirline || favouriteAircraft) && (
                <p className="flex flex-wrap items-center gap-2 text-sm text-zinc-700 dark:text-zinc-300">
                  {favouriteAirline && (
                    <>
                      <AirlineLogo
                        name={favouriteAirline}
                        iata={favouriteAirlineIata}
                        size="md"
                      />
                      <span>{favouriteAirline}</span>
                    </>
                  )}
                  {favouriteAirline && favouriteAircraft && (
                    <span className="text-zinc-400">&middot;</span>
                  )}
                  {favouriteAircraft && <span>{favouriteAircraft}</span>}
                </p>
              )}
              <FavouritesForm
                favouriteAirline={favouriteAirline}
                favouriteAircraft={favouriteAircraft}
                airlineOptions={[
                  ...new Set([
                    ...flying.airlines.map((airline) => airline.name),
                    ...routeAirlines,
                  ]),
                ]}
                aircraftOptions={[
                  ...new Set([
                    ...flights.map((flight) => flight.aircraft),
                    ...KNOWN_AIRCRAFT,
                  ]),
                ]}
              />
            </div>

            {flying.airlines.length > 0 && (
              <div className="flex flex-col gap-2">
                <h3 className="text-sm font-semibold text-black dark:text-zinc-50">
                  Airlines you fly
                </h3>
                <ul className="flex flex-wrap gap-2">
                  {flying.airlines.map((airline) => (
                    <li
                      key={airline.name}
                      className="flex items-center gap-2 rounded-full border border-black/[.08] py-1 pl-1 pr-3 text-xs text-zinc-700 dark:border-white/[.145] dark:text-zinc-300"
                    >
                      <AirlineLogo name={airline.name} iata={airline.iata} />
                      {airline.name}
                      <span className="tabular-nums text-zinc-500">
                        &times;{airline.count}
                      </span>
                      {favouriteAirline &&
                        (airline.iata
                          ? airline.iata === favouriteAirlineIata
                          : airline.name === favouriteAirline) && (
                          <span className="text-amber-500" title="Favourite">
                            &#9733;
                          </span>
                        )}
                    </li>
                  ))}
                </ul>
              </div>
            )}

            {flying.countries.length > 0 && (
              <div className="flex flex-col gap-2">
                <h3 className="text-sm font-semibold text-black dark:text-zinc-50">
                  Countries you&apos;ve flown to or from
                </h3>
                <ul className="flex flex-wrap gap-2">
                  {flying.countries.map((country) => (
                    <li
                      key={country.code}
                      className="flex items-center gap-1.5 rounded-full border border-black/[.08] px-2.5 py-1 text-xs text-zinc-700 dark:border-white/[.145] dark:text-zinc-300"
                    >
                      <Flag country={country.code} label={country.name} />
                      {country.name}
                    </li>
                  ))}
                </ul>
              </div>
            )}
          </section>
        </div>
      </SkyPage>
    </SelectionProvider>
  );
}
