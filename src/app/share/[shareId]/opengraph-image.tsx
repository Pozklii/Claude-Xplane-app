import { ImageResponse } from "next/og";
import { flightStats } from "@/lib/flight-stats";
import { buildGlobeData } from "../../flights/flights-data";
import { loadShare } from "./load-share";
import { routeMapSvg } from "./route-map";

export const alt = "A map of the flights in this Flight World log";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

// The picture shown where a share link is posted: the shared routes on a
// map, with whose they are and the totals.
export default async function Image({
  params,
}: {
  params: Promise<{ shareId: string }>;
}) {
  const share = await loadShare((await params).shareId);
  const flights = share?.flights ?? [];
  const { arcs } = buildGlobeData(flights);
  const { totals } = flightStats(
    flights,
    new Date().toISOString().slice(0, 10),
  );
  const svg = routeMapSvg(arcs, size.width, size.height);
  const figures = share
    ? [
        [totals.flights.toLocaleString("en-US"), "flights"],
        [Math.round(totals.hours).toLocaleString("en-US"), "hours"],
        [Math.round(totals.nm).toLocaleString("en-US"), "nautical miles"],
        [totals.countries.toLocaleString("en-US"), "countries"],
      ]
    : [];

  return new ImageResponse(
    <div
      style={{
        display: "flex",
        width: "100%",
        height: "100%",
        position: "relative",
        color: "#f1f6fa",
      }}
    >
      {/* eslint-disable-next-line jsx-a11y/alt-text */}
      <img
        src={`data:image/svg+xml;base64,${Buffer.from(svg).toString("base64")}`}
        width={size.width}
        height={size.height}
        style={{ position: "absolute", left: 0, top: 0 }}
      />
      <div
        style={{
          position: "absolute",
          left: 0,
          right: 0,
          bottom: 0,
          display: "flex",
          flexDirection: "column",
          padding: "120px 64px 48px",
          backgroundImage:
            "linear-gradient(to bottom, rgba(2,6,10,0), rgba(2,6,10,0.92) 55%)",
        }}
      >
        <div style={{ fontSize: 64, lineHeight: 1.1, letterSpacing: -1 }}>
          {share?.title ?? "Flight World"}
        </div>
        <div
          style={{
            display: "flex",
            alignItems: "baseline",
            justifyContent: "space-between",
            marginTop: 20,
            fontSize: 28,
          }}
        >
          <div style={{ display: "flex", gap: 36 }}>
            {figures.map(([figure, label]) => (
              <div key={label} style={{ display: "flex", gap: 10 }}>
                <span>{figure}</span>
                <span style={{ color: "#93aec2" }}>{label}</span>
              </div>
            ))}
          </div>
          <span style={{ color: "#8fd0f5" }}>Flight World</span>
        </div>
      </div>
    </div>,
    size,
  );
}
