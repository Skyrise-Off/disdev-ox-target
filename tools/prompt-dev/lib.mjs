// DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP
// Dev tooling only (never loaded in game): static server + Chromium 103 launcher for the prompt page.
// Uses the studio's pinned Playwright (outils/nui/cef103) and portable Chromium 103 (outils/bin/chromium-103) when
// present; set OXT_PLAYWRIGHT (path to playwright-core index.mjs) and OXT_CHROMIUM (chrome.exe) elsewhere.
import { createServer } from 'node:http';
import { existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, extname, join, normalize, resolve, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

// tools/prompt-dev/ (this folder) lives outside web/ so that files { 'web/**' } only ships runtime files
export const toolsDir = resolve(dirname(fileURLToPath(import.meta.url)));
export const repoRoot = resolve(toolsDir, '..', '..');
export const promptDir = join(repoRoot, 'web', 'prompt');
const studioRoot = resolve(repoRoot, '..', '..');

const TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.woff2': 'font/woff2',
  '.json': 'application/json',
};

/** Serves web/prompt/ on 127.0.0.1 (CSS masks need http, not file://); /dev.html and /dev/* come from tools/prompt-dev/. */
export function serve() {
  const server = createServer((req, res) => {
    const url = new URL(req.url, 'http://x');
    const path = decodeURIComponent(url.pathname);
    const isDev = path === '/dev.html' || path.startsWith('/dev/');
    const root = isDev ? toolsDir : promptDir;
    const file = normalize(join(root, isDev ? path.replace(/^\/dev\//, '/') : path));
    if (!file.startsWith(root + sep) || !existsSync(file) || !statSync(file).isFile()) {
      res.writeHead(404);
      res.end();
      return;
    }
    res.writeHead(200, { 'Content-Type': TYPES[extname(file)] ?? 'application/octet-stream', 'Cache-Control': 'no-store' });
    res.end(readFileSync(file));
  });
  return new Promise((ok) => server.listen(0, '127.0.0.1', () => ok({ server, base: `http://127.0.0.1:${server.address().port}` })));
}

export async function launch() {
  const pw = process.env.OXT_PLAYWRIGHT ?? join(studioRoot, 'outils', 'nui', 'cef103', 'node_modules', 'playwright-core', 'index.mjs');
  const exe = process.env.OXT_CHROMIUM ?? join(studioRoot, 'outils', 'bin', 'chromium-103', 'chrome.exe');
  if (!existsSync(pw)) throw new Error(`playwright-core not found: ${pw}`);
  if (!existsSync(exe)) throw new Error(`Chromium 103 not found: ${exe}`);
  const mod = await import(pathToFileURL(pw).href);
  const chromium = mod.chromium ?? mod.default.chromium;
  return chromium.launch({
    executablePath: exe,
    headless: true,
    args: ['--disable-gpu', '--force-color-profile=srgb', '--font-render-hinting=none', '--disable-lcd-text'],
  });
}
