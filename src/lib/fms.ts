// X-Plane 11/12 flight plan files (.fms, version 1100): plain text, loaded
// from X-Plane's "Output/FMS plans" folder.

export type FmsAirport = {
  ident: string;
  elevationFt: number;
  lat: number;
  lon: number;
};

/** The AIRAC navigation data cycle in force on a date, e.g. "2601": cycles
 * start every 28 days, numbered within the year they start in. */
export function airacCycle(date: Date) {
  const DAY = 86_400_000;
  const first = Date.UTC(2020, 0, 2); // cycle 2001
  const start = new Date(
    first + Math.floor((date.getTime() - first) / (28 * DAY)) * 28 * DAY,
  );
  const year = start.getUTCFullYear();
  const dayOfYear = (start.getTime() - Date.UTC(year, 0, 1)) / DAY;
  const number = Math.floor(dayOfYear / 28) + 1;
  return `${String(year % 100).padStart(2, "0")}${String(number).padStart(2, "0")}`;
}

/** A plan straight from one airport to the other, with no waypoints
 * between. */
export function fmsPlan(from: FmsAirport, to: FmsAirport, date: Date) {
  const line = (airport: FmsAirport, via: string) =>
    [
      1, // an airport
      airport.ident,
      via,
      airport.elevationFt.toFixed(6),
      airport.lat.toFixed(6),
      airport.lon.toFixed(6),
    ].join(" ");
  return (
    [
      "I",
      "1100 Version",
      `CYCLE ${airacCycle(date)}`,
      `ADEP ${from.ident}`,
      `ADES ${to.ident}`,
      "NUMENR 2",
      line(from, "ADEP"),
      line(to, "ADES"),
    ].join("\n") + "\n"
  );
}
