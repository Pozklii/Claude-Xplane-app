"use client";

import { ViewTransition } from "react";
import { useJustAdded } from "./just-added";
import { useSelection } from "./selection-context";

// Rows glide to their new places when the list is filtered or sorted (see
// LogFilters), and stay put for anything else.
const move = { log: "row", default: "none" };

export function FlightRow({
  id,
  children,
}: {
  id: string;
  children: React.ReactNode;
}) {
  const { selectedFlightId, setSelectedFlightId } = useSelection();
  const selected = selectedFlightId === id;
  const added = useJustAdded() === id;

  return (
    <ViewTransition default={move}>
      <div
        data-flight-row
        onClick={() => setSelectedFlightId(selected ? null : id)}
        className={`flex cursor-pointer flex-col gap-3 rounded-2xl border p-4 transition-[background-color,border-color,box-shadow,translate] duration-200 hover:-translate-y-0.5 hover:shadow-lg hover:shadow-black/5 motion-reduce:hover:translate-y-0 dark:hover:shadow-black/40 ${added ? "m-new" : ""} ${
          selected
            ? "border-blue-400 bg-blue-50 dark:border-blue-500/60 dark:bg-blue-950/30"
            : "border-black/[.08] hover:border-black/20 dark:border-white/[.145] dark:hover:border-white/30"
        }`}
      >
        {children}
      </div>
    </ViewTransition>
  );
}
