/** Where to go after signing in, from a link's `next`: only ever a page of
 * this site, whatever the link says. */
export function safeNext(next: unknown, fallback = "/flights") {
  if (typeof next !== "string" || !next.startsWith("/")) return fallback;
  const base = "http://site.invalid";
  try {
    const url = new URL(next, base);
    if (url.origin !== base) return fallback;
    return `${url.pathname}${url.search}`;
  } catch {
    return fallback;
  }
}
