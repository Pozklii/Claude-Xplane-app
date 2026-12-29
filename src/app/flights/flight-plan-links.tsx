/** Taking a planned route into the sim: an X-Plane flight plan file, and
 * SimBrief with the flight filled in. */
export function FlightPlanLinks({
  from,
  to,
  airline,
  aircraft,
}: {
  from: string;
  to: string;
  airline: string;
  aircraft: string;
}) {
  const route = new URLSearchParams({ from, to });
  const brief = new URLSearchParams({ from, to, airline, aircraft });
  const link =
    "inline-flex items-center gap-1.5 rounded-full border border-black/[.08] px-3 py-1.5 text-xs font-medium text-zinc-700 hover:bg-black/[.04] dark:border-white/[.145] dark:text-zinc-300 dark:hover:bg-[#1a1a1a]";
  return (
    <div className="flex flex-col gap-1.5">
      <div className="flex flex-wrap gap-2">
        <a href={`/plan/fms?${route}`} download className={link}>
          <svg
            viewBox="0 0 16 16"
            width="13"
            height="13"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.5"
            strokeLinecap="round"
            strokeLinejoin="round"
            aria-hidden="true"
          >
            <path d="M8 2.5v8M4.5 7.5 8 11l3.5-3.5M3 13.5h10" />
          </svg>
          X-Plane flight plan (.fms)
        </a>
        <a
          href={`/plan/simbrief?${brief}`}
          target="_blank"
          rel="noopener noreferrer"
          className={link}
        >
          Open in SimBrief &#8599;
        </a>
      </div>
      <p className="text-xs text-zinc-500 dark:text-zinc-400">
        The file flies direct, with no waypoints: put it in X-Plane&apos;s
        Output/FMS plans folder and load it in the FMC or GPS. For airways and
        fuel, use SimBrief.
      </p>
    </div>
  );
}
