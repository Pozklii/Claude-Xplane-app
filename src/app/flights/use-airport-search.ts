"use client";

import { useEffect, useState } from "react";
import type { AirportSuggestion } from "@/lib/airport-search";

type Answer = {
  exact: AirportSuggestion | null;
  airports: AirportSuggestion[];
};
type Found = { q: string } & Answer;

const answers = new Map<string, Answer>();

/** Airports for what's been typed: suggestions, and the airport it's the
 * code of, if it is one. Null until known. */
export function useAirportSearch(text: string): Found | null {
  const q = text.trim().toUpperCase();
  const [found, setFound] = useState<Found | null>(null);

  useEffect(() => {
    if (q.length < 2) return;
    const known = answers.get(q);
    const controller = new AbortController();
    // Once typing pauses, unless already known.
    const timer = window.setTimeout(
      async () => {
        try {
          let answer = known;
          if (!answer) {
            const response = await fetch(
              `/api/airports?q=${encodeURIComponent(q)}`,
              { signal: controller.signal },
            );
            if (!response.ok) return;
            answer = (await response.json()) as Answer;
            answers.set(q, answer);
          }
          setFound({ q, ...answer });
        } catch {
          // Typed on, or offline: the code can still be typed in full.
        }
      },
      known ? 0 : 140,
    );
    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [q]);

  return found?.q === q ? found : null;
}
