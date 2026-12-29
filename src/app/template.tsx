import { ViewTransition } from "react";

// Every page, so that moving between them is animated (globals.css): links
// in the header say which way along it you're going ("nav-forward" or
// "nav-back"); any other move is a plain rise. Browsers without view
// transitions just change page.
const slide = {
  "nav-forward": "nav-forward",
  "nav-back": "nav-back",
  default: "page",
};

export default function Template({ children }: { children: React.ReactNode }) {
  return (
    <ViewTransition enter={slide} exit={slide} default="none">
      {children}
    </ViewTransition>
  );
}
