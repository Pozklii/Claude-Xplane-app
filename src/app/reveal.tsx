"use client";

import { useLayoutEffect, useRef } from "react";

/** Plays the animations inside it (globals.css's m-… classes) when it comes
 * into view rather than unseen below the screen. On screen already, they
 * just play; without JavaScript or motion, everything simply shows. */
export function Reveal({
  as: Tag = "div",
  className = "",
  index = 0,
  children,
  ...rest
}: {
  as?: "div" | "section" | "li";
  className?: string;
  /** Its place among siblings arriving together. */
  index?: number;
  children: React.ReactNode;
} & React.AriaAttributes) {
  const ref = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    const element = ref.current;
    if (!element) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    if (element.getBoundingClientRect().top < window.innerHeight) return;
    element.dataset.waiting = "";
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return;
        delete element.dataset.waiting;
        observer.disconnect();
      },
      { rootMargin: "0px 0px -8% 0px" },
    );
    observer.observe(element);
    return () => {
      observer.disconnect();
      delete element.dataset.waiting;
    };
  }, []);
  return (
    <Tag
      ref={ref as React.Ref<never>}
      className={`m-rise ${className}`}
      style={{ "--i": index } as React.CSSProperties}
      {...rest}
    >
      {children}
    </Tag>
  );
}
