import type { Metadata } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import { Suspense } from "react";
import { SkyScript } from "./app-sky";
import { SiteHeader, SiteHeaderFallback } from "./site-header";
import "./globals.css";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
  // Only the share link's box uses it, so it's fetched there, not up front.
  preload: false,
});

export const metadata: Metadata = {
  title: "Flight World",
  description: "Log your flights and watch your own flight map take shape.",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html
      lang="en"
      className={`${geistSans.variable} ${geistMono.variable} h-full antialiased`}
      // SkyScript has set its sky by the time React looks.
      suppressHydrationWarning
    >
      <head>
        <SkyScript />
      </head>
      <body className="flex min-h-full flex-col">
        <Suspense fallback={<SiteHeaderFallback />}>
          <SiteHeader />
        </Suspense>
        {children}
      </body>
    </html>
  );
}
