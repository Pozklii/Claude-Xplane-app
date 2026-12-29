import { headers } from "next/headers";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { AppButtons } from "./app-links";
import { buildExampleShowcase } from "./example-flights";
import { EngineCanvas } from "./engine-canvas";
import { FlameMotes } from "./flame-motes";
import { FLAME_LIBRARY } from "./flame-library";
import { LandingShowcase } from "./landing-showcase";
import { skyBySun } from "./sky-by-sun";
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

// The page's background: a photorealistic mountain sky (simulated, no
// photograph involved; scripts/skies) with live air traffic, stars and
// planets (sky-traffic.tsx), chosen by where the Sun is for the visitor
// (sky-by-sun.ts). ?bg=<a name in sky-scenes.ts> shows a particular one.
// The earlier backgrounds, with the 3D engine in front, are still there to
// see: ?bg=<number> for a fractal flame (flame-library.ts), ?bg=golden for
// the golden-hour sky.

export default async function Home(props: PageProps<"/">) {
  const { bg } = await props.searchParams;
  const still = FLAME_LIBRARY.find(({ id }) => String(id) === bg);
  const scene =
    typeof bg === "string" && Object.hasOwn(SKY_SCENES, bg)
      ? (bg as SkyName)
      : still || bg === "golden"
        ? null
        : skyBySun(await headers());
  const { airports, initial } = buildExampleShowcase();
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  return (
    <div
      className={`${styles.page} ${styles.landing} ${scene ? styles.onScene : ""} flex flex-1 flex-col font-sans`}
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
                  className={`${styles.introHeading} m-rise text-4xl font-bold tracking-tight sm:text-5xl min-[1100px]:text-4xl 2xl:text-5xl`}
                >
                  Create your Flight World
                </h1>
                {!user && (
                  <Link
                    href="/login"
                    style={{ "--i": 1 } as React.CSSProperties}
                    className={`${styles.cta} m-rise rounded-md px-5 py-2.5 text-sm font-semibold transition-colors`}
                  >
                    Sign in
                  </Link>
                )}
                <AppButtons signedIn={Boolean(user)} />
              </div>
            }
            features={
              <div className="grid w-full grid-cols-1 gap-6 text-left sm:grid-cols-3">
                {features.map((feature, i) => (
                  <div
                    key={feature.title}
                    style={{ "--i": i + 3 } as React.CSSProperties}
                    className="m-rise flex flex-col gap-1.5"
                  >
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
