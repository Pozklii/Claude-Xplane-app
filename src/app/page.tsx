import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { AppButtons } from "./app-links";
import { buildExampleShowcase } from "./example-flights";
import { EngineCanvas } from "./engine-canvas";
import { FlameMotes } from "./flame-motes";
import { FLAME_LIBRARY } from "./flame-library";
import { LandingShowcase } from "./landing-showcase";
import { SKY_SCENES, type SkyName } from "./sky-scenes";
import { SkyTraffic } from "./sky-traffic";
import styles from "./home.module.css";

const features = [
  {
    title: "Log every flight",
    description:
      "Capture aircraft, route, times, and notes for each flight as soon as you land.",
  },
  {
    title: "See your history",
    description:
      "Browse past flights, filter by aircraft or route, and track hours over time.",
  },
  {
    title: "Your data, backed up",
    description:
      "Flights are stored in Supabase and tied to your account, accessible from anywhere.",
  },
];

// The page's backgrounds: on each visit, one picked at random from a library
// of fractal flames, each grown from a random seed (no picture involved) and
// rendered ahead of time in fine detail (flame-library.ts, made by
// scripts/flames/render.py), slowly drifting under motes in its colours.
// ?bg=<number> shows a particular one, ?bg=golden the golden-hour sky, and
// ?bg=<a name in sky-scenes.ts> a photorealistic mountain sky with live air
// traffic, stars and planets in place of the engine (sky-traffic.tsx); those
// are being tried out, so they aren't in the random pick yet.

// A different background on each visit: this page renders per request (it
// reads the visitor's session), on the server, so the pick is made once
// per page view and the browser gets the same one it was rendered with.
function randomBackground() {
  return FLAME_LIBRARY[Math.floor(Math.random() * FLAME_LIBRARY.length)];
}

export default async function Home(props: PageProps<"/">) {
  const { bg } = await props.searchParams;
  const scene =
    typeof bg === "string" && Object.hasOwn(SKY_SCENES, bg)
      ? (bg as SkyName)
      : null;
  const still =
    scene || bg === "golden"
      ? null
      : (FLAME_LIBRARY.find(({ id }) => String(id) === bg) ??
        randomBackground());
  const { airports, initial } = buildExampleShowcase();
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  return (
    <div
      className={`${styles.page} ${styles.landing} flex flex-1 flex-col font-sans`}
      style={
        scene
          ? { background: "#10131f" }
          : still
            ? { background: `rgb(${still.ground})` }
            : undefined
      }
    >
      {scene ? (
        // Kept to one screenful that stays put as the page scrolls.
        <div className={styles.sceneSky} aria-hidden="true">
          <div className={styles.sceneView}>
            <div
              className={styles.scenePicture}
              style={{ backgroundImage: `url("/sky/scenes/${scene}.webp")` }}
            >
              <SkyTraffic scene={scene} />
            </div>
          </div>
        </div>
      ) : still ? (
        // One of the library's flames, dimmed a little so the text stays
        // readable. Its number lets a favourite be found again (?bg=).
        <div className={styles.flameSky} aria-hidden="true">
          <div
            className={styles.flameBase}
            style={{
              backgroundImage: `url("/sky/random/${still.id}.webp")`,
            }}
          />
          <FlameMotes colors={still.motes} />
          <p className={styles.flameLabel}>Background no. {still.id}</p>
        </div>
      ) : (
        <>
          {/* The golden-hour sky, and its light shafts (pre-rendered; see
              .sky in home.module.css). */}
          <div className={styles.sky} aria-hidden="true" />
          <div className={styles.skyRays} aria-hidden="true" />
        </>
      )}
      <main className={styles.hero}>
        {!scene && <EngineCanvas />}

        <div
          className={`${styles.content} mx-auto w-full max-w-[1400px] px-6 py-8 min-[1100px]:py-4`}
        >
          <LandingShowcase
            airports={airports}
            initial={initial}
            header={
              <div className={styles.heroIntro}>
                <h1
                  className={`${styles.introHeading} text-4xl font-bold tracking-tight sm:text-5xl min-[1100px]:text-4xl 2xl:text-5xl`}
                >
                  Create your Flight World
                </h1>
                {!user && (
                  <Link
                    href="/login"
                    className={`${styles.cta} rounded-md px-5 py-2.5 text-sm font-semibold transition-colors`}
                  >
                    Sign in
                  </Link>
                )}
                <AppButtons signedIn={Boolean(user)} />
              </div>
            }
            features={
              <div className="grid w-full grid-cols-1 gap-6 text-left sm:grid-cols-3">
                {features.map((feature) => (
                  <div key={feature.title} className="flex flex-col gap-1.5">
                    <h2 className={`${styles.introHeading} font-semibold`}>
                      {feature.title}
                    </h2>
                    <p className={`${styles.featureText} text-sm leading-6`}>
                      {feature.description}
                    </p>
                  </div>
                ))}
              </div>
            }
            engine={
              // Where the engine animation sits; it's drawn on the canvas
              // above, which covers the whole hero so its exhaust can
              // stream across. With a mountain sky, a clear view instead.
              <div
                className={`${styles.engineBox} ${scene ? styles.openView : ""}`}
                data-engine-anchor
                aria-hidden="true"
              />
            }
          />
        </div>
      </main>
    </div>
  );
}
