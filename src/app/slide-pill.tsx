"use client";

import { useLayoutEffect, useRef } from "react";

/** The highlight behind the chosen button of a row of them, gliding from
 * one to the next. Goes inside the row (which must be `relative`), as its
 * first child; `active` is what's chosen, marked on its button by
 * aria-selected or aria-pressed. */
export function SlidePill({
  active,
  className,
}: {
  active: string;
  className: string;
}) {
  const ref = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    const pill = ref.current;
    const row = pill?.parentElement;
    if (!pill || !row) return;
    const place = () => {
      const chosen = row.querySelector<HTMLElement>(
        '[aria-selected="true"], [aria-pressed="true"]',
      );
      if (!chosen) return;
      pill.style.width = `${chosen.offsetWidth}px`;
      pill.style.height = `${chosen.offsetHeight}px`;
      pill.style.transform = `translate(${chosen.offsetLeft}px, ${chosen.offsetTop}px)`;
      pill.style.opacity = "1";
    };
    place();
    const observer = new ResizeObserver(place);
    observer.observe(row);
    return () => observer.disconnect();
  }, [active]);
  return (
    <span
      ref={ref}
      aria-hidden="true"
      className={`pointer-events-none absolute left-0 top-0 opacity-0 transition-[transform,width] duration-300 ease-[cubic-bezier(0.16,0.84,0.44,1)] motion-reduce:transition-none ${className}`}
    />
  );
}
