import { exactAirport, searchAirports } from "@/lib/airport-search";

// GET /api/airports?q=lond: airports to suggest as one is typed (by code,
// city or name), and `exact`, the airport if `q` is itself a code. Public
// reference data, the same for everyone, so it can be cached.
export function GET(request: Request) {
  const q = (new URL(request.url).searchParams.get("q") ?? "").slice(0, 60);
  return Response.json(
    { exact: exactAirport(q), airports: searchAirports(q) },
    {
      headers: {
        "Cache-Control":
          "public, max-age=86400, s-maxage=604800, stale-while-revalidate=604800",
      },
    },
  );
}
