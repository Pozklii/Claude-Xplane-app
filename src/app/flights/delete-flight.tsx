"use client";

import { useState } from "react";
import { deleteFlight } from "./actions";

const button =
  "rounded-full border border-black/[.08] px-3 py-1 text-xs font-medium text-zinc-600 transition-colors hover:bg-black/[.04] disabled:opacity-60 dark:border-white/[.145] dark:text-zinc-400 dark:hover:bg-[#1a1a1a]";

/** A flight's Delete button, which asks first: deleting takes its photos
 * with it and can't be undone. */
export function DeleteFlight({
  id,
  name,
  files,
}: {
  id: string;
  /** e.g. "EGLL to KJFK", for screen readers. */
  name: string;
  /** How many photos and videos go with it. */
  files: number;
}) {
  const [asking, setAsking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const remove = async (button: HTMLElement) => {
    setBusy(true);
    setError(null);
    // The row folds away while it's being deleted, and comes back if it
    // couldn't be.
    const row = button.closest<HTMLElement>("[data-flight-row]");
    const folding =
      row &&
      !window.matchMedia("(prefers-reduced-motion: reduce)").matches &&
      row.animate(
        [
          { height: `${row.offsetHeight}px`, opacity: 1, overflow: "clip" },
          { opacity: 0, offset: 0.5, overflow: "clip" },
          {
            height: "0px",
            paddingTop: "0px",
            paddingBottom: "0px",
            marginBottom: "-12px",
            opacity: 0,
            overflow: "clip",
          },
        ],
        {
          duration: 380,
          easing: "cubic-bezier(0.16, 0.84, 0.44, 1)",
          fill: "forwards",
        },
      );
    let failed: string | null;
    try {
      failed = (await deleteFlight(id))?.error ?? null;
    } catch {
      failed = "Check your connection and try again.";
    }
    if (failed) {
      if (folding) folding.cancel();
      setError(failed);
      setBusy(false);
    }
  };

  if (!asking) {
    return (
      <button
        type="button"
        aria-label={`Delete ${name}`}
        onClick={() => setAsking(true)}
        className={button}
      >
        Delete
      </button>
    );
  }
  return (
    <div
      role="group"
      aria-label={`Delete ${name}?`}
      className="m-pop flex flex-wrap items-center gap-2"
    >
      <span className="text-xs text-zinc-700 dark:text-zinc-300">
        {files > 0
          ? `Delete this flight and its ${files === 1 ? "photo or video" : `${files} photos and videos`} for good?`
          : "Delete this flight for good?"}
      </span>
      <button
        type="button"
        disabled={busy}
        onClick={(event) => remove(event.currentTarget)}
        className="rounded-full bg-red-600 px-3 py-1 text-xs font-medium text-white hover:bg-red-700 disabled:opacity-60"
      >
        {busy ? "Deleting…" : "Delete"}
      </button>
      <button
        type="button"
        autoFocus
        disabled={busy}
        onClick={() => {
          setAsking(false);
          setError(null);
        }}
        className={button}
      >
        Keep it
      </button>
      {error && (
        <p
          role="alert"
          className="m-shake w-full text-xs text-red-600 dark:text-red-400"
        >
          Couldn&apos;t delete it: {error}
        </p>
      )}
    </div>
  );
}
