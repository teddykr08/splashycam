/**
 * A rep's Instagram story graphic: 1080×1920 PNG with their code and link,
 * made on the server. Behind the dashboard token like the dashboard itself.
 * Downloads as splashy-cam-<slug>.png.
 */
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { ImageResponse } from "next/og";
import type { NextRequest } from "next/server";
import { HOST_CODE_OFF_PERCENT } from "@/lib/attribution";
import { boxesLive } from "@/lib/flags";
import { findHostByToken } from "@/lib/host-data";
import { boxReady, UNIT_PRICE_CENTS } from "@/lib/rules";
import { priceText } from "@/lib/store";

const SKY = "#3bb4f2";
const ORANGE = "#ff8a1e";
const CREAM = "#fff5e1";
const INK = "#1d2b3a";

export async function GET(_req: NextRequest, { params }: RouteContext<"/h/[token]/story">) {
  const { token } = await params;
  const host = await findHostByToken(token);
  if (!host?.discount_code) return new Response("Not found", { status: 404 });
  const code = host.discount_code;
  const link = `splashycam.shop/${host.slug ?? ""}`;

  const box = boxesLive() && boxReady(host);

  const [font, logo, scope] = await Promise.all([
    readFile(join(process.cwd(), "assets/fredoka-700.woff")),
    readFile(join(process.cwd(), "public/logo.png"), "base64"),
    readFile(join(process.cwd(), "assets/story-scope.jpg"), "base64"),
  ]);
  // Long codes get a smaller size so they stay on one line (~800px inside the box; caps ≈ 0.62em wide).
  const codeSize = Math.min(130, Math.floor((800 - 4 * code.length) / (0.62 * code.length)));

  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          justifyContent: "center",
          gap: 38,
          padding: 80,
          background: SKY,
          color: INK,
          fontFamily: "Fredoka",
        }}
      >
        {/* eslint-disable-next-line @next/next/no-img-element -- satori renders <img>, not next/image */}
        <img src={`data:image/png;base64,${logo}`} width={210} height={210} alt="" />
        <div style={{ display: "flex", flexDirection: "column", alignItems: "center", fontSize: 108, lineHeight: 1.05 }}>
          <span>put a scope on</span>
          <span>your water gun</span>
        </div>
        <div style={{ display: "flex", border: `10px solid ${INK}`, borderRadius: 48, overflow: "hidden", background: "#f3f6f9" }}>
          {/* eslint-disable-next-line @next/next/no-img-element -- same */}
          <img src={`data:image/jpeg;base64,${scope}`} width={600} height={600} alt="" />
        </div>
        <div style={{ display: "flex", fontSize: 66 }}>{box ? `${priceText(UNIT_PRICE_CENTS.box)} with my code` : `${HOST_CODE_OFF_PERCENT}% off with my code`}</div>
        <div
          style={{
            display: "flex",
            maxWidth: 920,
            padding: "18px 56px",
            border: `10px dashed ${INK}`,
            borderRadius: 48,
            background: CREAM,
            fontSize: codeSize,
            letterSpacing: 4,
          }}
        >
          {code}
        </div>
        <div
          style={{
            display: "flex",
            padding: "22px 48px",
            border: `8px solid ${INK}`,
            borderRadius: 999,
            background: ORANGE,
            fontSize: link.length <= 26 ? 60 : 44,
          }}
        >
          {link}
        </div>
      </div>
    ),
    {
      width: 1080,
      height: 1920,
      fonts: [{ name: "Fredoka", data: font, weight: 700, style: "normal" }],
      headers: {
        "content-disposition": `attachment; filename="splashy-cam-${host.slug ?? "rep"}.png"`,
        "cache-control": "private, no-store",
        "x-robots-tag": "noindex",
      },
    },
  );
}
