/** The planned route as a line in the air: drawn from one airport to the
 * other, with a plane flying it once as the route is set. */
export function RouteLine({ from, to }: { from: string; to: string }) {
  const path = "M12 40 Q150 -8 288 40";
  return (
    <svg
      viewBox="0 0 300 52"
      className="h-auto w-full max-w-xs text-sky-500"
      role="img"
      aria-label={`${from} to ${to}`}
    >
      <path
        d={path}
        fill="none"
        stroke="currentColor"
        strokeOpacity="0.25"
        strokeWidth="1.5"
        strokeDasharray="3 4"
      />
      <path
        d={path}
        pathLength={1}
        fill="none"
        stroke="currentColor"
        strokeWidth="1.75"
        strokeLinecap="round"
        className="m-draw"
        style={{ animationDuration: "1.9s", animationDelay: "150ms" }}
      />
      <circle cx="12" cy="40" r="3.5" fill="currentColor" />
      <circle cx="288" cy="40" r="3.5" fill="currentColor" />
      <g className="m-fly" style={{ offsetPath: `path("${path}")` }}>
        {/* A small airliner from above, nose to the right. */}
        <path
          d="M10 0C10 .9 8.6 1.4 7 1.4H2.4L-2 8h-1.9L-1.6 1.4H-6L-7.6 3.4H-9L-8 0-9-3.4h1.4L-6-1.4h4.4L-3.9-8H-2L2.4-1.4H7C8.6-1.4 10-.9 10 0Z"
          className="fill-zinc-900 dark:fill-white"
        />
      </g>
    </svg>
  );
}
