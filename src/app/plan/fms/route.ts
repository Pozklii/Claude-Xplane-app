import { flightPlanAirport } from "@/lib/airport-details";
import { fmsPlan } from "@/lib/fms";

// GET /plan/fms?from=EGLL&to=KJFK: the route as an X-Plane flight plan file
// to put in X-Plane's "Output/FMS plans" folder.
export function GET(request: Request) {
  const { searchParams } = new URL(request.url);
  const from = flightPlanAirport(searchParams.get("from") ?? "");
  const to = flightPlanAirport(searchParams.get("to") ?? "");
  if (!from || !to) {
    return new Response("Both airports are needed for a flight plan.", {
      status: 400,
    });
  }
  const file = `${from.ident}${to.ident}`.replace(/[^A-Za-z0-9-]/g, "");
  return new Response(fmsPlan(from, to, new Date()), {
    headers: {
      "Content-Type": "application/octet-stream",
      "Content-Disposition": `attachment; filename="${file}.fms"`,
      "Cache-Control": "no-store",
    },
  });
}
