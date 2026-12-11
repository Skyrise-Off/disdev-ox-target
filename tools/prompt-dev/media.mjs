// DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP
// Dev tooling only: pictures of the README (docs/media). node tools/prompt-dev/media.mjs [output folder]
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { crc32 } from 'node:zlib';
import { join, resolve } from 'node:path';
import { launch, repoRoot, serve } from './lib.mjs';

const out = resolve(process.argv[2] ?? join(repoRoot, 'docs', 'media'));
const frames = join(repoRoot, 'tests', 'out', 'frames');
mkdirSync(out, { recursive: true });
mkdirSync(frames, { recursive: true });

const { server, base } = await serve();
const browser = await launch();
const shoot = async (query, width, height, file) => {
  const page = await browser.newPage({ viewport: { width, height } });
  await page.goto(`${base}/dev/media.html?${query}`);
  await page.waitForFunction(() => document.title === 'done');
  await page.waitForTimeout(200);
  await page.screenshot({ path: file });
  await page.close();
};
await shoot('shot=banner', 1280, 480, join(out, 'banner.png'));
await shoot('shot=colors', 1080, 300, join(out, 'colors.png'));
await shoot('shot=second', 1080, 300, join(out, 'second-key.png'));
for (let n = 0; n <= 16; n++) await shoot(`shot=step&n=${n}`, 800, 300, join(frames, `${String(n).padStart(2, '0')}.png`));
await browser.close();
server.close();

// demo.png: an animated PNG made of the frames above (no encoder needed, every browser and GitHub play it)
const DELAYS = { 4: 900, 5: 500, 6: 500, 7: 900, 16: 900 }; // ms per frame, 120 by default
const pngs = Array.from({ length: 17 }, (_, n) => readFileSync(join(frames, `${String(n).padStart(2, '0')}.png`)));
const chunksOf = (png) => {
  const list = [];
  for (let at = 8; at < png.length; ) {
    const size = png.readUInt32BE(at);
    list.push({ type: png.toString('latin1', at + 4, at + 8), data: png.subarray(at + 8, at + 8 + size) });
    at += size + 12;
  }
  return list;
};
const chunk = (type, data) => {
  const body = Buffer.concat([Buffer.from(type, 'latin1'), data]);
  const size = Buffer.alloc(4);
  size.writeUInt32BE(data.length);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body) >>> 0);
  return Buffer.concat([size, body, crc]);
};
const ihdr = chunksOf(pngs[0])[0].data;
const actl = Buffer.alloc(8);
actl.writeUInt32BE(pngs.length); // the second field, 0 = loops for ever
let seq = 0;
const parts = [pngs[0].subarray(0, 8), chunk('IHDR', ihdr), chunk('acTL', actl)];
pngs.forEach((png, n) => {
  const control = Buffer.alloc(26);
  control.writeUInt32BE(seq++, 0);
  control.writeUInt32BE(ihdr.readUInt32BE(0), 4);
  control.writeUInt32BE(ihdr.readUInt32BE(4), 8);
  control.writeUInt16BE(DELAYS[n] ?? 120, 20);
  control.writeUInt16BE(1000, 22);
  parts.push(chunk('fcTL', control));
  for (const c of chunksOf(png).filter((x) => x.type === 'IDAT')) {
    const order = Buffer.alloc(4);
    if (n > 0) order.writeUInt32BE(seq++);
    parts.push(n > 0 ? chunk('fdAT', Buffer.concat([order, c.data])) : chunk('IDAT', c.data));
  }
});
parts.push(chunk('IEND', Buffer.alloc(0)));
writeFileSync(join(out, 'demo.png'), Buffer.concat(parts));
