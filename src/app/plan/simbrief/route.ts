import { icaoType } from "@/lib/aircraft";
import { findAirline } from "@/lib/airlines";
import { flightPlanAirport } from "@/lib/airport-details";

// GET /plan/simbrief?from=EGLL&to=KJFK&airline=…&aircraft=…: on to
// SimBrief's new flight page with the plan filled in (SimBrief asks for its
// own sign-in).
export function GET(request: Request) {
  const { searchParams } = new URL(request.url);
  const from = flightPlanAirport(searchParams.get("from") ?? "");
  const to = flightPlanAirport(searchParams.get("to") ?? "");
  if (!from || !to) {
    return new Response("Both airports are needed for a flight plan.", {
      status: 400,
    });
  }
  const url = new URL("https://dispatch.simbrief.com/options/custom");
  url.searchParams.set("orig", from.ident);
  url.searchParams.set("dest", to.ident);
  const type = icaoType(searchParams.get("aircraft"));
  if (type) url.searchParams.set("type", type);
  const airline = findAirline(searchParams.get("airline"))?.icao;
  if (airline) url.searchParams.set("airline", airline);
  return new Response(null, {
    status: 302,
    headers: { Location: url.toString(), "Cache-Control": "no-store" },
  });
}
