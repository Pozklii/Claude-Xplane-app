"use client";

import { useEffect, useRef, useState } from "react";
import { startFlame } from "./flame-gl";
import { FLAME_PARAMS } from "./flame-params";
import styles from "./home.module.css";

// The live, morphing version of one of the hand-picked fractal flames
// (flame-gl.ts), faded in over its pre-rendered still once it has built up.
// Under prefers-reduced-motion, without WebGL2, or on a device too slow to
// keep it running, the still simply stays.
export function FlameLive({
  flame,
  sharp = false,
  lines = false,
}: {
  flame: keyof typeof FLAME_PARAMS;
  sharp?: boolean;
  /** The sharp, floating line style (see startFlame). */
  lines?: boolean;
}) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const [live, setLive] = useState(false);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    return startFlame(canvas, FLAME_PARAMS[flame], {
      onReady: () => setLive(true),
      onFail: () => setLive(false),
      sharp,
      lines,
    });
  }, [flame, sharp, lines]);

  return (
    <canvas
      ref={canvasRef}
      className={`${styles.flameLive} ${live ? styles.flameLiveOn : ""}`}
      aria-hidden="true"
    />
  );
}
