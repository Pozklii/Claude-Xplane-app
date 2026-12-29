/** A link that opens the Flight Plan page with a flight filled in. */
export function planHref(flight: {
  from: string;
  to: string;
  airline?: string | null;
  aircraft: string;
}) {
  const params = new URLSearchParams({ from: flight.from, to: flight.to });
  if (flight.airline) params.set("airline", flight.airline);
  params.set("aircraft", flight.aircraft);
  return `/plan?${params}`;
}
