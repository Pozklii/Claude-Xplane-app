"use client";

import { useEffect, useRef, useState } from "react";
import styles from "./home.module.css";

// The landing page's background: a real timelapse of clouds on a seamless
// loop (from Mixkit, under its Stock Video Free License; made by
// scripts/skies/timelapse.sh). Its first frame shows straight away as a
// picture; the video loads once the rest of the page has, and fades in
// over it when it starts. It stays a picture under prefers-reduced-motion,
// for visitors saving data, and wherever the browser won't play it.
export function CloudSky() {
  const videoRef = useRef<HTMLVideoElement>(null);
  const [name, setName] = useState<string | null>(null);
  const [started, setStarted] = useState(false);
  const [paused, setPaused] = useState(false);

  useEffect(() => {
    const still = window.matchMedia("(prefers-reduced-motion: reduce)");
    const { connection } = navigator as Navigator & {
      connection?: { saveData?: boolean };
    };
    if (still.matches || connection?.saveData) return;
    const load = () =>
      setName(
        window.matchMedia("(max-aspect-ratio: 1/1)").matches
          ? "clouds-tall"
          : "clouds",
      );
    if (document.readyState === "complete") {
      const timer = window.setTimeout(load, 0);
      return () => window.clearTimeout(timer);
    }
    window.addEventListener("load", load, { once: true });
    return () => window.removeEventListener("load", load);
  }, []);

  const toggle = () => {
    const video = videoRef.current;
    if (!video) return;
    if (paused) void video.play().catch(() => {});
    else video.pause();
    setPaused(!paused);
  };

  return (
    <>
      {/* Kept to one screenful that stays put as the page scrolls. */}
      <div className={styles.sceneSky} aria-hidden="true">
        <div
          className={`${styles.sceneView} ${styles.photoView} ${styles.cloudView}`}
        >
          <div className={`${styles.photo} ${styles.cloudStill}`} />
          {name && (
            <video
              ref={videoRef}
              className={`${styles.cloudVideo} ${started ? styles.cloudVideoOn : ""}`}
              autoPlay
              muted
              loop
              playsInline
              disablePictureInPicture
              tabIndex={-1}
              onPlaying={() => setStarted(true)}
            >
              <source src={`/sky/video/${name}.mp4`} type="video/mp4" />
              <source src={`/sky/video/${name}.webm`} type="video/webm" />
            </video>
          )}
        </div>
      </div>
      {started && (
        <button type="button" onClick={toggle} className={styles.cloudToggle}>
          {paused ? "Play clouds" : "Pause clouds"}
        </button>
      )}
    </>
  );
}
