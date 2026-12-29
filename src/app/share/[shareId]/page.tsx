import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { flightStats } from "@/lib/flight-stats";
import { CustomizableGlobe } from "../../flights/customizable-globe";
import { FlightsHeader } from "../../flights/flights-header";
import {
  buildFlightDetails,
  buildGlobeData,
  flightTotals,
} from "../../flights/flights-data";
import { PlannerProvider } from "../../flights/planner-context";
import { SelectionProvider } from "../../flights/selection-context";
import styles from "../../home.module.css";
import { StatsView } from "../../stats/stats-view";
import { loadShare } from "./load-share";

/** Today's date, UTC, "YYYY-MM-DD" (ending the months chart). */
const todayUtc = () => new Date().toISOString().slice(0, 10);

export async function generateMetadata(
  props: PageProps<"/share/[shareId]">,
): Promise<Metadata> {
  const { shareId } = await props.params;
  const share = await loadShare(shareId);
  if (!share) return { title: "Flight World" };
  const { count, totalHours } = flightTotals(share.flights);
  const description = `${count.toLocaleString("en-US")} flight${count === 1 ? "" : "s"} and ${totalHours.toFixed(1)} hours, on a globe you can explore.`;
  return {
    title: `${share.title} · Flight World`,
    description,
    // The preview where the link is posted; its picture is
    // opengraph-image.tsx.
    openGraph: { title: share.title, description, siteName: "Flight World" },
    twitter: { card: "summary_large_image", title: share.title, description },
    // Shared by link, not for search engines.
    robots: { index: false, follow: false },
  };
}

// A user's flight map and stats, shared by a public link (see the Flight
// Stats page): their globe, routes and achievements, without notes,
// photos or any account details. Read through the shared_flight_map
// database function, so visitors need no access to the flights table.
export default async function SharedMapPage(
  props: PageProps<"/share/[shareId]">,
) {
  const { shareId } = await props.params;
  const share = await loadShare(shareId);
  if (!share) notFound();

  const { flights } = share;
  const { points, arcs } = buildGlobeData(flights);
  const details = buildFlightDetails(flights, new Map(), new Map());
  const totals = flightTotals(flights);
  const stats = flightStats(flights, todayUtc());
  const owner = share.name ?? "This pilot";

  return (
    <SelectionProvider>
      <PlannerProvider>
        <section className={`${styles.page} flex min-h-[85vh] flex-1 flex-col`}>
          <CustomizableGlobe
            points={points}
            arcs={arcs}
            details={details}
            header={
              <FlightsHeader
                title={share.title}
                count={totals.count}
                totalHours={totals.totalHours}
                countries={stats.totals.countries}
                averageRating={totals.averageRating}
              >
                <p className={`${styles.featureText} mt-3 text-sm`}>
                  Shared from Flight World. Scroll down for{" "}
                  {owner === "This pilot" ? "their" : `${owner}'s`} stats and
                  achievements.
                </p>
              </FlightsHeader>
            }
          />
        </section>
        <div className="mx-auto flex w-full max-w-5xl flex-col gap-10 px-6 py-12">
          <StatsView stats={stats} owner={owner} />
        </div>
      </PlannerProvider>
    </SelectionProvider>
  );
}
