"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { ViewTransition } from "react";
import { APP_LINKS } from "./app-links";

const isAt = (pathname: string, href: string) =>
  pathname === href || pathname.startsWith(`${href}/`);

// The header's links to the app's pages, once signed in, with the page
// you're on marked: the mark slides along to the next page as it opens.
export function HeaderLinks() {
  const pathname = usePathname();
  const here = APP_LINKS.findIndex((link) => isAt(pathname, link.href));
  return APP_LINKS.map((link, i) => {
    const current = i === here;
    return (
      <Link
        key={link.href}
        href={link.href}
        aria-current={current ? "page" : undefined}
        transitionTypes={
          here < 0 || current
            ? undefined
            : [i > here ? "nav-forward" : "nav-back"]
        }
        className={`relative py-1 ${
          current
            ? "font-medium text-black dark:text-zinc-50"
            : "text-zinc-600 hover:text-black dark:text-zinc-400 dark:hover:text-zinc-50"
        }`}
      >
        {/* "Flight Map" etc., shortened to "Map" on phones. */}
        <span className="hidden sm:inline">Flight </span>
        {link.label.replace(/^Flight /, "")}
        {current && (
          <ViewTransition name="nav-mark" share="nav-mark" default="none">
            <span
              aria-hidden="true"
              className="absolute inset-x-0 -bottom-0.5 h-0.5 rounded-full bg-amber-500 dark:bg-gold"
            />
          </ViewTransition>
        )}
      </Link>
    );
  });
}
