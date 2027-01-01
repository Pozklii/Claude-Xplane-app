"use client";

import dynamic from "next/dynamic";

// The moving parts of the landing page's earlier backgrounds (?bg=), loaded
// only when one of those is asked for.
export const SkyTraffic = dynamic(() =>
  import("./sky-traffic").then((module) => module.SkyTraffic),
);
export const FlameMotes = dynamic(() =>
  import("./flame-motes").then((module) => module.FlameMotes),
);
