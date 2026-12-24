import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  /* config options here */
  // Short links for bios, stories and DMs. Reps can't take these names (lib/reps.ts).
  async rewrites() {
    return [
      { source: "/game", destination: "/play/scope-game.html" },
      { source: "/how", destination: "/play/how-it-works.html" },
    ];
  },
  cacheComponents: true,
  partialPrefetching: true,
  reactCompiler: true,
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
