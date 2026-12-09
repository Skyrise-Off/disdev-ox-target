// DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP
// Dev tooling only: renders the runtime-texture PNGs loaded by Lua (DUI-CONTRACT §6) with a transparent background.
//   node tools/prompt-dev/gen-sprites.mjs
// sprites/dot_64.png        far dot: ring Ø36 (= Ø10 at 1080p, stroke 2 -> 7.2) centred in 64x64, halo baked in
// sprites/keycap_fallback.png  native fallback key cap: ring Ø52, stroke 4, dark fill, halo baked in
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { launch, promptDir } from './lib.mjs';

const K = 3.6; // 64 px image for a 10 px dot: 1 logical px = 3.6 image px (ring Ø36)

const dot = `
<div style="position:absolute;left:14px;top:14px;width:36px;height:36px;box-sizing:border-box;border-radius:50%;
  border:${2 * K}px solid #fff;
  box-shadow:0 0 0 ${K}px rgba(0,0,0,.55), inset 0 0 0 ${K * 0.6}px rgba(0,0,0,.30),
             0 0 ${2 * K}px ${K}px rgba(0,0,0,.35)"></div>`;

const keycap = `
<div style="position:absolute;left:6px;top:6px;width:52px;height:52px;box-sizing:border-box;border-radius:50%;
  border:4px solid #fff;background:rgba(12,12,18,.62);
  box-shadow:0 0 0 2px rgba(0,0,0,.6), inset 0 0 0 2px rgba(0,0,0,.45), 0 0 4px 2px rgba(0,0,0,.35)"></div>`;

const browser = await launch();
try {
  const page = await browser.newPage({ viewport: { width: 64, height: 64 }, deviceScaleFactor: 1 });
  mkdirSync(join(promptDir, 'sprites'), { recursive: true });
  for (const [name, body] of [
    ['dot_64.png', dot],
    ['keycap_fallback.png', keycap],
  ]) {
    await page.setContent(`<!doctype html><html><body style="margin:0;background:transparent">${body}</body></html>`);
    const png = await page.screenshot({ omitBackground: true, clip: { x: 0, y: 0, width: 64, height: 64 } });
    writeFileSync(join(promptDir, 'sprites', name), png);
    process.stdout.write(`sprites/${name} (${png.length} bytes)\n`);
  }
} finally {
  await browser.close();
}
