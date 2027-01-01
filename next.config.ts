import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // The background pictures and videos rarely change: kept for a week, and
  // then shown from the browser's copy while it checks for a newer one.
  headers: async () => [
    {
      source: "/sky/:path*",
      headers: [
        {
          key: "Cache-Control",
          value: "public, max-age=604800, stale-while-revalidate=2592000",
        },
      ],
    },
  ],
};

export default nextConfig;
