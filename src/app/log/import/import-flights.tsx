"use client";

import Link from "next/link";
import { useRef, useState } from "react";
import { formatDate } from "@/lib/dates";
import {
  findLogged,
  ImportError,
  MAX_IMPORT,
  parseFlightFile,
  type FlightTrace,
  type ImportedFlight,
  type ParsedFile,
} from "@/lib/flight-import";
import { checkAirports, importFlights } from "./actions";

const BATCH = 500;
/** How many flights the preview lists before "Show all". */
const LISTED = 100;

const primaryButton =
  "rounded-full bg-foreground px-5 py-2 text-sm font-medium text-background hover:bg-[#383838] disabled:opacity-60 dark:hover:bg-[#ccc]";
const secondaryButton =
  "rounded-full border border-black/[.08] px-4 py-2 text-sm font-medium text-zinc-700 hover:bg-black/[.04] disabled:opacity-60 dark:border-white/[.145] dark:text-zinc-300 dark:hover:bg-[#1a1a1a]";

type Row = {
  flight: ImportedFlight;
  logged: "same" | "similar" | null;
  /** Codes that aren't airports we know. */
  unknown: string[];
  chosen: boolean;
};
type Preview = { fileName: string; file: ParsedFile; rows: Row[] };

const flightsText = (n: number) =>
  `${n.toLocaleString("en-US")} flight${n === 1 ? "" : "s"}`;

export function ImportFlights({ logged }: { logged: FlightTrace[] }) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [preview, setPreview] = useState<Preview | null>(null);
  const [reading, setReading] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [showAll, setShowAll] = useState(false);
  const [error, setError] = useState<string | null>(null);
  /** Flights saved so far, while importing. */
  const [progress, setProgress] = useState<number | null>(null);
  const [done, setDone] = useState<number | null>(null);

  const read = async (file: File | undefined) => {
    if (!file) return;
    setError(null);
    setReading(true);
    try {
      if (file.size > 10_000_000) {
        throw new ImportError("That file is too big to be a flight log.");
      }
      const parsed = parseFlightFile(await file.text());
      if (parsed.flights.length === 0) {
        throw new ImportError(
          parsed.problems.length > 0
            ? `None of its lines could be read as a flight. Line ${parsed.problems[0].line}: ${parsed.problems[0].reason}.`
            : "There are no flights in that file.",
        );
      }
      if (parsed.flights.length > MAX_IMPORT) {
        throw new ImportError(
          `That's over ${MAX_IMPORT.toLocaleString("en-US")} flights: split the file and import it in parts.`,
        );
      }
      const airports = await checkAirports([
        ...new Set(
          [...parsed.flights, ...logged].flatMap((f) => [
            f.departure,
            f.arrival,
          ]),
        ),
      ]);
      const already = findLogged(
        parsed.flights,
        logged,
        (code) => airports[code]?.code ?? code,
      );
      setShowAll(false);
      setPreview({
        fileName: file.name,
        file: parsed,
        rows: parsed.flights.map((flight, i) => ({
          flight,
          logged: already[i],
          unknown: [...new Set([flight.departure, flight.arrival])].filter(
            (code) => !airports[code]?.known,
          ),
          chosen: already[i] === null,
        })),
      });
    } catch (problem) {
      setPreview(null);
      setError(
        problem instanceof ImportError
          ? problem.message
          : "That file couldn't be read. Check your connection and try again.",
      );
    } finally {
      setReading(false);
    }
  };

  const choose = (choice: (row: Row, i: number) => boolean) =>
    setPreview(
      (current) =>
        current && {
          ...current,
          rows: current.rows.map((row, i) => ({
            ...row,
            chosen: choice(row, i),
          })),
        },
    );

  const save = async () => {
    if (!preview) return;
    const chosen = preview.rows.filter((row) => row.chosen);
    setError(null);
    setProgress(0);
    let added = 0;
    let failed: string | null = null;
    while (added < chosen.length && !failed) {
      try {
        const result = await importFlights(
          chosen.slice(added, added + BATCH).map((row) => row.flight),
        );
        if ("error" in result) failed = result.error;
        else {
          added += result.added;
          setProgress(added);
        }
      } catch {
        failed =
          "The connection dropped, so check your Flight Log before trying again.";
      }
    }
    setProgress(null);
    if (failed) {
      // What was saved is out of the list, so trying again can't add it
      // twice.
      const saved = new Set(chosen.slice(0, added));
      setPreview({
        ...preview,
        rows: preview.rows.filter((row) => !saved.has(row)),
      });
      setError(
        added > 0
          ? `${flightsText(added)} added, then it stopped: ${failed}`
          : `Nothing was added: ${failed}`,
      );
      return;
    }
    setPreview(null);
    setDone(added);
  };

  if (done !== null) {
    return (
      <div
        role="status"
        className="m-pop flex flex-col gap-4 rounded-2xl border border-emerald-600/25 bg-emerald-50/70 p-6 dark:border-emerald-400/25 dark:bg-emerald-950/30"
      >
        <p className="text-lg font-semibold text-black dark:text-zinc-50">
          {flightsText(done)} added to your log.
        </p>
        <div className="flex flex-wrap gap-2">
          <Link href="/log" className={primaryButton}>
            Open Flight Log
          </Link>
          <Link href="/flights" className={secondaryButton}>
            See them on the map
          </Link>
        </div>
      </div>
    );
  }

  const chosen = preview?.rows.filter((row) => row.chosen).length ?? 0;
  const count = (test: (row: Row) => boolean) =>
    preview?.rows.filter(test).length ?? 0;
  const same = count((row) => row.logged === "same");
  const similar = count((row) => row.logged === "similar");
  const unknown = count((row) => row.unknown.length > 0);
  const listed = showAll ? preview?.rows : preview?.rows.slice(0, LISTED);

  return (
    <>
      <div
        onDragOver={(event) => {
          event.preventDefault();
          setDragging(true);
        }}
        onDragLeave={() => setDragging(false)}
        onDrop={(event) => {
          event.preventDefault();
          setDragging(false);
          if (progress === null) read(event.dataTransfer.files[0]);
        }}
        className={`m-rise flex flex-col items-center gap-3 rounded-2xl border-2 border-dashed p-8 text-center transition-[background-color,border-color,scale] duration-200 ${
          dragging
            ? "scale-[1.01] border-sky-500 bg-sky-50 dark:bg-sky-950/30"
            : "border-black/[.14] dark:border-white/[.2]"
        }`}
      >
        <button
          type="button"
          disabled={reading || progress !== null}
          onClick={() => inputRef.current?.click()}
          className={preview ? secondaryButton : primaryButton}
        >
          {reading
            ? "Reading…"
            : preview
              ? "Choose another file"
              : "Choose a file"}
        </button>
        <p className="text-sm text-zinc-600 dark:text-zinc-400">
          or drop it here
        </p>
        <input
          ref={inputRef}
          type="file"
          accept=".txt,.csv,text/plain,text/csv"
          hidden
          onChange={(event) => {
            const file = event.target.files?.[0];
            event.target.value = "";
            read(file);
          }}
        />
      </div>

      {error && (
        <p
          key={error}
          role="alert"
          className="m-shake text-sm text-red-600 dark:text-red-400"
        >
          {error}
        </p>
      )}

      {!preview && (
        <dl
          className="m-rise grid gap-4 text-sm sm:grid-cols-2"
          style={{ "--i": 1 } as React.CSSProperties}
        >
          <div className="flex flex-col gap-1">
            <dt className="font-semibold text-black dark:text-zinc-50">
              X-Plane&apos;s logbook
            </dt>
            <dd className="text-zinc-600 dark:text-zinc-400">
              In your X-Plane folder, under{" "}
              <code className="text-xs">Output/logbooks</code>, the file called{" "}
              <code className="text-xs">X-Plane Pilot.txt</code>. It has the
              date, airports, hours and aircraft of every flight.
            </dd>
          </div>
          <div className="flex flex-col gap-1">
            <dt className="font-semibold text-black dark:text-zinc-50">
              A CSV file
            </dt>
            <dd className="text-zinc-600 dark:text-zinc-400">
              The one downloaded from your Flight Log, to restore it (photos
              aren&apos;t in it), or any with Date, From, To, Aircraft and Hours
              columns.
            </dd>
          </div>
        </dl>
      )}

      {preview && (
        <section
          key={preview.fileName}
          aria-label="Flights in the file"
          className="m-rise flex flex-col gap-4"
        >
          <div className="flex flex-col gap-1">
            <h2 className="text-lg font-semibold text-black dark:text-zinc-50">
              {flightsText(preview.rows.length)} in {preview.fileName}
            </h2>
            <ul className="flex flex-col gap-0.5 text-sm text-zinc-600 dark:text-zinc-400">
              {same > 0 && (
                <li>
                  {flightsText(same)} already in your log, so left unticked.
                </li>
              )}
              {similar > 0 && (
                <li>
                  {flightsText(similar)} on a day and route you&apos;ve logged,
                  but with different hours. Tick any that are separate flights.
                </li>
              )}
              {unknown > 0 && (
                <li>
                  {flightsText(unknown)} with an airport we don&apos;t know.{" "}
                  {unknown === 1 ? "It" : "They"} can be added, but won&apos;t
                  show on the map.
                </li>
              )}
              {preview.file.dates && (
                <li>
                  Dates were read {preview.file.dates}. Check a few below.
                </li>
              )}
              {preview.file.tooShort > 0 && (
                <li>
                  {preview.file.tooShort.toLocaleString("en-US")} under 0.1
                  hours left out.
                </li>
              )}
              {preview.file.problems.length > 0 && (
                <li>
                  <details>
                    <summary className="cursor-pointer">
                      {preview.file.problems.length.toLocaleString("en-US")}{" "}
                      line
                      {preview.file.problems.length === 1 ? "" : "s"}{" "}
                      couldn&apos;t be read
                    </summary>
                    <ul className="ml-4 mt-1 list-disc text-xs">
                      {preview.file.problems.slice(0, 50).map((problem) => (
                        <li key={problem.line}>
                          Line {problem.line}: {problem.reason}
                        </li>
                      ))}
                    </ul>
                  </details>
                </li>
              )}
            </ul>
          </div>

          <div className="flex flex-wrap items-center gap-3">
            <button
              type="button"
              disabled={chosen === 0 || progress !== null}
              onClick={save}
              className={primaryButton}
            >
              {progress !== null
                ? `Adding… ${progress.toLocaleString("en-US")} of ${chosen.toLocaleString("en-US")}`
                : `Add ${flightsText(chosen)}`}
            </button>
            <button
              type="button"
              disabled={progress !== null}
              onClick={() => choose((row) => row.logged === null)}
              className={secondaryButton}
            >
              Tick new ones
            </button>
            <button
              type="button"
              disabled={progress !== null}
              onClick={() => choose(() => false)}
              className={secondaryButton}
            >
              Untick all
            </button>
          </div>
          {progress !== null && (
            <div className="h-1.5 overflow-hidden rounded-full bg-zinc-200 dark:bg-zinc-800">
              <div
                className="h-full rounded-full bg-sky-500 transition-[width] duration-500"
                style={{ width: `${(progress / chosen) * 100}%` }}
              />
            </div>
          )}

          <div className="overflow-x-auto rounded-2xl border border-black/[.08] dark:border-white/[.145]">
            <table className="w-full text-left text-sm">
              <thead className="text-xs uppercase tracking-wide text-zinc-500">
                <tr>
                  <th className="p-3 font-medium">
                    <span className="sr-only">Add</span>
                  </th>
                  <th className="p-3 font-medium">Date</th>
                  <th className="p-3 font-medium">Route</th>
                  <th className="p-3 font-medium">Aircraft</th>
                  <th className="p-3 text-right font-medium">Hours</th>
                  <th className="p-3 font-medium">
                    <span className="sr-only">Notes</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {listed?.map((row, i) => {
                  const { flight } = row;
                  return (
                    <tr
                      key={i}
                      className={`border-t border-black/[.06] transition-opacity dark:border-white/[.08] ${row.chosen ? "" : "opacity-55"}`}
                    >
                      <td className="p-3">
                        <input
                          type="checkbox"
                          checked={row.chosen}
                          disabled={progress !== null}
                          onChange={(event) => {
                            const { checked } = event.target;
                            choose((each, at) =>
                              at === i ? checked : each.chosen,
                            );
                          }}
                          aria-label={`Add ${flight.departure} to ${flight.arrival}, ${formatDate(flight.flown_on)}`}
                          className="h-4 w-4 accent-sky-600"
                        />
                      </td>
                      <td className="whitespace-nowrap p-3 tabular-nums">
                        {formatDate(flight.flown_on)}
                      </td>
                      <td className="whitespace-nowrap p-3 font-medium text-black dark:text-zinc-50">
                        {flight.departure} &rarr; {flight.arrival}
                      </td>
                      <td className="p-3">{flight.aircraft}</td>
                      <td className="p-3 text-right tabular-nums">
                        {flight.hours.toFixed(1)}
                      </td>
                      <td className="whitespace-nowrap p-3 text-xs">
                        {row.logged === "same" ? (
                          <span className="text-zinc-500">In your log</span>
                        ) : row.logged === "similar" ? (
                          <span className="text-amber-700 dark:text-amber-400">
                            In your log?
                          </span>
                        ) : row.unknown.length > 0 ? (
                          <span className="text-amber-700 dark:text-amber-400">
                            {row.unknown.join(", ")} not known
                          </span>
                        ) : null}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
          {!showAll && preview.rows.length > LISTED && (
            <button
              type="button"
              onClick={() => setShowAll(true)}
              className={`${secondaryButton} self-center`}
            >
              Show all {preview.rows.length.toLocaleString("en-US")}
            </button>
          )}
        </section>
      )}
    </>
  );
}
