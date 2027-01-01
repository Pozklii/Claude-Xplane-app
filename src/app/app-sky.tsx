/* The sky behind the log, plan and stats pages: a photographed one for the
   visitor's own time of day, a different one of four each day (1 to 4, made
   by scripts/skies/app.py). ?sky=e4 shows a particular one.

   Only the browser knows the visitor's clock, so this runs from the top of
   the page, before anything is drawn, and again each minute or on coming
   back to the tab. It only names the pictures: globals.css shows them, on
   the pages with a SkyPage, so no other page fetches one. */
function setSky() {
  const asked = /[?&]sky=([mden][1-4])(?:&|$)/.exec(location.search)?.[1];
  let shown = "";
  const set = () => {
    const now = new Date();
    const hour = now.getHours();
    const time =
      hour < 5 || hour >= 21 ? "n" : hour < 10 ? "m" : hour < 17 ? "d" : "e";
    // Days change at 5am here, so that a night keeps its sky past midnight.
    const day = Math.floor(
      (now.getTime() / 60000 - now.getTimezoneOffset() - 300) / 1440,
    );
    const sky = asked ?? time + ((day % 4) + 1);
    if (sky === shown) return;
    shown = sky;
    const { style } = document.documentElement;
    style.setProperty("--sky", `url(/sky/app/${sky}.webp)`);
    style.setProperty("--sky-tall", `url(/sky/app/${sky}-tall.webp)`);
  };
  set();
  setInterval(set, 60000);
  document.addEventListener("visibilitychange", set);
}

export function SkyScript() {
  return (
    <script dangerouslySetInnerHTML={{ __html: `(${setSky.toString()})()` }} />
  );
}

/** A page over the sky. Always in the dark colours, which suit it, whatever
 * the visitor's preference; what's on it goes on `sky-card`s. */
export function SkyPage({ children }: { children: React.ReactNode }) {
  return (
    <div data-sky-page className="flex flex-1 flex-col">
      {children}
    </div>
  );
}
