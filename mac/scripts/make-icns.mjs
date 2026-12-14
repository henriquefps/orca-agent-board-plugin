// Builds resources/AppIcon.icns from resources/icon.svg (the black #0b0b0b tile + glyph, made by `designer icons resources/icon.designer.json`: its site/icon.svg).
// macOS icon grid: the tile is 824 of 1024 px, centred, with a soft shadow. Needs sharp:
//   SHARP_PATH=/tmp/hfps-sharp/node_modules/sharp node scripts/make-icns.mjs   (then iconutil, run by this script)
import { createRequire } from "node:module"; const sharp = createRequire(import.meta.url)(process.env.SHARP_PATH || "sharp"); import fs from "node:fs"; import { execFileSync } from "node:child_process";
const svg = fs.readFileSync(new URL("../resources/icon.svg", import.meta.url), "utf8")
  ;
const tile = await sharp(Buffer.from(svg), { density: 72 * 824 / 512 }).resize(824, 824).png().toBuffer();
const shadow = await sharp({ create: { width: 1024, height: 1024, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0 } } })
  .composite([{ input: await sharp({ create: { width: 824, height: 824, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0.35 } } })
    .composite([{ input: Buffer.from('<svg width="824" height="824"><rect width="824" height="824" rx="185"/></svg>'), blend: "dest-in" }]).png().toBuffer(), left: 100, top: 112 }])
  .blur(14).png().toBuffer();
const master = await sharp(shadow).composite([{ input: tile, left: 100, top: 100 }]).png().toBuffer();
const dir = new URL("../build/AppIcon.iconset/", import.meta.url).pathname; fs.rmSync(dir, { recursive: true, force: true }); fs.mkdirSync(dir, { recursive: true });
for (const s of [16, 32, 128, 256, 512]) for (const r of [1, 2]) {
  const px = s * r; await sharp(master).resize(px, px).png().toFile(`${dir}icon_${s}x${s}${r === 2 ? "@2x" : ""}.png`);
}
execFileSync("iconutil", ["-c", "icns", dir, "-o", new URL("../resources/AppIcon.icns", import.meta.url).pathname]);
await sharp(master).resize(512, 512).toFile(new URL("../build/AppIcon-preview.png", import.meta.url).pathname);
