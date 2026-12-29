import type { SkyName } from "./sky-scenes";

const RAD = Math.PI / 180;

/** The Sun's height above the horizon in degrees, and whether it's still
 * climbing, at a time and place (good to about a degree). */
export function sunAt(time: Date, latitude: number, longitude: number) {
  const days = time.getTime() / 86_400_000 - 10_957.5; // since noon, 1 Jan 2000
  const anomaly = (357.529 + 0.98560028 * days) * RAD;
  const mean = 280.459 + 0.98564736 * days;
  const ecliptic =
    (mean + 1.915 * Math.sin(anomaly) + 0.02 * Math.sin(2 * anomaly)) * RAD;
  const tilt = 23.439 * RAD;
  const rightAscension = Math.atan2(
    Math.cos(tilt) * Math.sin(ecliptic),
    Math.cos(ecliptic),
  );
  const declination = Math.asin(Math.sin(tilt) * Math.sin(ecliptic));
  const sidereal = (280.46062 + 360.98564737 * days + longitude) * RAD;
  const hourAngle = sidereal - rightAscension;
  const height = Math.asin(
    Math.sin(latitude * RAD) * Math.sin(declination) +
      Math.cos(latitude * RAD) * Math.cos(declination) * Math.cos(hourAngle),
  );
  return { height: height / RAD, rising: Math.sin(hourAngle) < 0 };
}

/** The mountain sky that suits the Sun where the visitor is. Vercel adds
 * their rough position (from their network address) to each request; without
 * it, as when running locally, it goes by the Sun over western Europe. */
export function skyBySun(requestHeaders: Headers, time = new Date()): SkyName {
  const latitude = parseFloat(requestHeaders.get("x-vercel-ip-latitude") ?? "");
  const longitude = parseFloat(
    requestHeaders.get("x-vercel-ip-longitude") ?? "",
  );
  const known = Number.isFinite(latitude) && Number.isFinite(longitude);
  const { height, rising } = known
    ? sunAt(time, latitude, longitude)
    : sunAt(time, 50, 0);
  if (height < -5) return "night";
  if (height < 10) return rising ? "morning" : "sunset";
  return "day";
}
