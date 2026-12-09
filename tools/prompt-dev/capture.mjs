// DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP
// Dev tooling only: screenshots of every dev.html state over the 6 backgrounds, in Chromium 103 (FiveM CEF engine).
//   node tools/prompt-dev/capture.mjs [--out <dir>] [--states a,b] [--bgs 0,3] [--viewports 1920x1080,1280x720]
// Default output: tests/out/captures/ at the repository root (never committed).
import { mkdirSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { launch, repoRoot, serve } from './lib.mjs';

const argv = process.argv.slice(2);
const opt = (n, d) => {
  const i = argv.indexOf(n);
  return i >= 0 ? argv[i + 1] : d;
};
const out = resolve(opt('--out', join(repoRoot, 'tests', 'out', 'captures')));
const viewports = opt('--viewports', '1920x1080,1280x720').split(',');
const bgs = opt('--bgs', '0,1,2,3,4,5').split(',').map(Number);
// --zoom: 3x close-up around the anchor (detail review), instead of the full frame
const zoom = argv.includes('--zoom');
const scale = opt('--scale', '1');

const { server, base } = await serve();
const browser = await launch();
let count = 0;
const problems = [];
try {
  for (const vp of viewports) {
    const [width, height] = vp.split('x').map(Number);
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: zoom ? 3 : 1 });
    page.on('pageerror', (e) => problems.push(`${vp}: ${e.message}`));
    page.on('console', (m) => {
      if (m.type() === 'error') problems.push(`${vp}: console ${m.text()}`);
    });
    await page.goto(`${base}/dev.html?state=prompt&bg=0`);
    const all = await page.evaluate(() => window.__states);
    const states = opt('--states') ? opt('--states').split(',') : all;
    const dir = join(out, vp);
    mkdirSync(dir, { recursive: true });
    for (const state of states) {
      for (const bg of bgs) {
        await page.goto(`${base}/dev.html?state=${encodeURIComponent(state)}&bg=${bg}&scale=${scale}`);
        await page.waitForFunction(() => window.__devDone === true, null, { timeout: 15000 });
        const anchor = zoom ? await page.evaluate(() => window.__anchor) : null;
        const clip = anchor ? { x: Math.max(0, Math.min(anchor[0] - 200, width - 640)), y: Math.max(0, Math.min(anchor[1] - 110, height - 300)), width: 640, height: 300 } : undefined;
        writeFileSync(join(dir, `${state}__bg${bg}${zoom ? '__zoom' : ''}${scale !== '1' ? '__x' + scale : ''}.png`), await page.screenshot({ clip }));
        count++;
      }
    }
    await page.close();
  }
} finally {
  await browser.close();
  server.close();
}
for (const p of problems) process.stdout.write(`PROBLEM ${p}\n`);
process.stdout.write(`${count} capture(s) in ${out}, ${problems.length} problem(s)\n`);
process.exit(problems.length ? 1 : 0);
