"use client";

import { useLayoutEffect, useRef } from "react";

const COUNT_UP_MS = 900;

/** Counts from the last value shown (0 at first) to `value`, by writing
 * straight to the DOM node, so it doesn't re-render every frame. The server
 * and first render already hold the final text, so without motion (or
 * JavaScript) the resting state is correct; the layout effect steps in
 * before the first paint, so the final value doesn't flash. */
export function CountUp({
  value,
  format,
}: {
  value: number;
  format: (n: number) => string;
}) {
  const ref = useRef<HTMLSpanElement>(null);
  const formatRef = useRef(format);
  const shown = useRef(0);

  useLayoutEffect(() => {
    formatRef.current = format;
  });
  useLayoutEffect(() => {
    const node = ref.current;
    if (!node) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;

    let frame = 0;
    const from = shown.current;
    const start = performance.now();
    const show = (n: number) => {
      shown.current = n;
      node.textContent = formatRef.current(n);
    };
    const tick = (now: number) => {
      const t = Math.min(1, Math.max(0, (now - start) / COUNT_UP_MS));
      show(t < 1 ? from + (value - from) * (1 - Math.pow(1 - t, 3)) : value);
      if (t < 1) frame = requestAnimationFrame(tick);
    };
    show(from);
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [value]);

  return <span ref={ref}>{format(value)}</span>;
}

// Server components can't pass a function in, so the usual formats by name.
const FORMATS = {
  whole: (n: number) => Math.round(n).toLocaleString("en-US"),
  hours: (n: number) =>
    `${n.toLocaleString("en-US", { maximumFractionDigits: 1 })} h`,
  nm: (n: number) => `${Math.round(n).toLocaleString("en-US")} nm`,
  tenths: (n: number) => n.toFixed(1),
} as const;

export const CountUpAs = ({
  value,
  as,
}: {
  value: number;
  as: keyof typeof FORMATS;
}) => <CountUp value={value} format={FORMATS[as]} />;
