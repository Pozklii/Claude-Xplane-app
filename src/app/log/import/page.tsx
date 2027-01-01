import Link from "next/link";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { loadFlights } from "../../flights/flights-data";
import { SkyPage } from "../../app-sky";
import styles from "../../home.module.css";
import { ImportFlights } from "./import-flights";

export const metadata = { title: "Import flights · Flight World" };

// Adding flights to the log from a file: X-Plane's own logbook, or a CSV
// (such as the Flight Log's download, to restore it).
export default async function ImportPage() {
  const user = await getCurrentUser();
  if (!user) redirect("/login");
  const supabase = await createClient();

  const { data, error } = await loadFlights(supabase);

  return (
    <SkyPage>
      <section className={`${styles.page} ${styles.skyBand}`}>
        <div className="mx-auto flex w-full max-w-3xl flex-col gap-1 px-6 pt-12 pb-8">
          <h1
            className={`${styles.introHeading} m-rise text-3xl font-semibold`}
          >
            Import flights
          </h1>
          <p className={`${styles.featureText} text-sm`}>
            Bring in the flights X-Plane has already logged, or a CSV file. You
            choose what to add before anything is saved.
          </p>
          <Link
            href="/log"
            className={`${styles.featureText} mt-3 self-start text-sm underline-offset-4 hover:underline`}
          >
            &larr; Back to the Flight Log
          </Link>
        </div>
      </section>
      <div className="mx-auto flex w-full max-w-3xl flex-1 flex-col gap-6 px-6 pb-12">
        {error ? (
          <p className="text-sm text-red-600 dark:text-red-400">
            Couldn&apos;t load your log to compare with: {error.message}
          </p>
        ) : (
          <ImportFlights
            logged={(data ?? []).map((f) => ({
              flown_on: f.flown_on,
              departure: f.departure,
              arrival: f.arrival,
              hours: Number(f.hours),
            }))}
          />
        )}
      </div>
    </SkyPage>
  );
}
