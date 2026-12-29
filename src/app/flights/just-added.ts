"use client";

import { useSyncExternalStore } from "react";

// The flight just logged with the form above the list, so its row can
// arrive with a glow.
let id: string | null = null;
const listeners = new Set<() => void>();

export function setJustAdded(next: string) {
  id = next;
  for (const listener of listeners) listener();
}

export const useJustAdded = () =>
  useSyncExternalStore(
    (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    () => id,
    () => null,
  );
