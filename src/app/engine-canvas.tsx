"use client";

import { useEffect, useRef } from "react";
import { startEngineFx } from "./engine-fx";
import styles from "./home.module.css";

// The hero's turbofan (see engine-fx.ts), drawn in 3D on a canvas
// covering the hero. The engine itself sits on the hero's anchor element
// (marked data-engine-anchor), which the page lays out like any other box,
// so the engine's place and size stay in the layout and stylesheet.
export function EngineCanvas() {
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    const anchor = canvas?.parentElement?.querySelector<HTMLElement>(
      "[data-engine-anchor]",
    );
    if (!canvas || !anchor) return;
    // Without WebGL, a picture of the engine stands in, where the engine sits.
    return startEngineFx(canvas, anchor, () =>
      anchor.classList.add(styles.engineStill),
    );
  }, []);

  return (
    <canvas
      ref={canvasRef}
      className={styles.engineCanvas}
      aria-hidden="true"
    />
  );
}
