// DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP
// Dev preview only (never loaded in game). Mimics Lua: the prompt page runs in an iframe of 1024x512, scaled by u/r
// and placed so that its anchor (DUI-CONTRACT §1) falls on a scene point, exactly like DrawSprite + SetDrawOrigin.
// Messages are the real contract messages (postMessage = SendDuiMessage). Far dots use the real sprites/dot_64.png.

const params = new URLSearchParams(location.search);
const capture = params.has('state');
if (capture) document.body.classList.add('is-capture');

const CONFIG = { action: 'config', accent: '#A78BFA', uppercase: true, lang: 'fr', texts: { goBack: 'Retour', close: 'Fermer', hold: 'Maintenir' } };
const KB = { action: 'glyph', id: 'kb:E' };

const opt = (label, icon, extra) => Object.assign({ label }, icon ? { icon } : {}, extra || {});
const BIN = [
  opt('Fouiller la benne', 'fas fa-dumpster'),
  opt('Ramasser les déchets', 'fa-solid fa-trash'),
  opt('Chercher un objet', 'fa-solid fa-hand'),
];
const GARAGE = [
  opt('Pneu avant gauche', 'fa-solid fa-circle-dot'),
  opt('Pneu avant droit', 'fa-solid fa-circle-dot'),
  opt('Pneu arrière gauche', 'fa-solid fa-circle-dot'),
  opt('Pneu arrière droit', 'fa-solid fa-circle-dot'),
  opt('Ouvrir le capot', 'fa-solid fa-car'),
  opt('Ouvrir le coffre', 'fa-solid fa-box-open'),
  opt('Stockage (0/6)', 'fa-solid fa-boxes-stacked'),
  opt('Réparer la carrosserie', 'fa-solid fa-screwdriver-wrench', { hold: 2000 }),
];
const LONG64 = 'Déposer les documents confidentiels dans le coffre-fort du bureau'.slice(0, 64);

// Each state: messages after CONFIG + glyph; optional scene overrides; wait = ms before the capture.
const STATES = {
  dot: { msgs: [], dotsOnly: true },
  prompt: { msgs: [{ action: 'prompt', option: opt('Ouvrir la porte'), more: false }] },
  'prompt-enter': { msgs: [{ action: 'prompt', option: opt('Portière', 'dd:car-door'), more: false, enter: { glyph: 'kb:F', label: 'Monter', icon: 'fa-solid fa-right-to-bracket' } }] },
  'prompt-enter-more': { msgs: [{ action: 'prompt', option: opt('Portière', 'dd:car-door'), more: true, enter: { glyph: 'kb:F', label: 'Monter', icon: 'fa-solid fa-right-to-bracket' } }] },
  'prompt-enter-flip': { msgs: [{ action: 'prompt', option: opt('Portière', 'dd:car-door'), more: false, flipX: true, enter: { glyph: 'kb:F', label: 'Monter', icon: 'fa-solid fa-right-to-bracket' } }] },
  'prompt-secondary': { msgs: [{ action: 'prompt', option: opt('Ouvrir le coffre-fort', 'fa-solid fa-vault'), more: false, enter: { glyph: 'kb:F', label: 'Percer', icon: 'fa-solid fa-screwdriver' } }] },
  'prompt-secondary-menu': { msgs: [{ action: 'prompt', option: opt('Ouvrir le coffre-fort', 'fa-solid fa-vault'), more: false, enter: { glyph: 'kb:F', label: 'Percer', icon: 'fa-solid fa-screwdriver', more: true } }] },
  'list-secondary': { msgs: [{ action: 'prompt', option: opt('Ouvrir le coffre-fort', 'fa-solid fa-vault'), more: false, enter: { glyph: 'kb:F', label: 'Percer', more: true } }, { action: 'list', glyph: 'kb:F', options: [opt('Percer', 'fa-solid fa-screwdriver'), opt('Faire sauter', 'fa-solid fa-bomb'), opt('Pirater', 'fa-solid fa-laptop-code')], index: 0 }] },
  'prompt-enter-pad': { msgs: [{ action: 'prompt', option: opt('Portière', 'dd:car-door'), more: false, enter: { glyph: 'pad:face-north', label: 'Monter', icon: 'fa-solid fa-right-to-bracket' } }] },
  'prompt-icon': { msgs: [{ action: 'prompt', option: opt('Billets marqués', 'fa-solid fa-money-bill-wave'), more: false }] },
  'prompt-counter': { msgs: [{ action: 'prompt', option: opt('Stockage (0/6)', 'fa-solid fa-box'), more: true }] },
  inspect: { msgs: [{ action: 'prompt', option: opt('Examiner le lecteur', 'fa-solid fa-magnifying-glass'), more: false }], wait: 120 },
  'inspect-label': { msgs: [{ action: 'prompt', option: opt('Examiner le lecteur', null, { inspect: true }), more: false }], wait: 700 },
  more: { msgs: [{ action: 'prompt', option: BIN[0], more: true }] },
  'list-3': { msgs: [{ action: 'prompt', option: BIN[0], more: true }, { action: 'list', options: BIN, index: 0 }] },
  'list-3-sel-2': { msgs: [{ action: 'list', options: BIN, index: 0 }, { action: 'select', index: 2, delay: 300 }] },
  'list-8-scroll-top': { msgs: [{ action: 'list', options: GARAGE, index: 1 }] },
  'list-8-scroll-mid': { msgs: [{ action: 'list', options: GARAGE, index: 0 }, ...[1, 2, 3, 4].map((i) => ({ action: 'select', index: i, delay: 60 }))] },
  'list-8-scroll-end': { msgs: [{ action: 'list', options: GARAGE, index: 7 }] },
  'list-submenu': {
    msgs: [
      { action: 'list', options: BIN, index: 0 },
      { action: 'list', submenu: true, index: 1, delay: 300, options: [opt('Retour', null, { back: true }), ...GARAGE.slice(0, 4)] },
    ],
  },
  'hold-idle': { msgs: [{ action: 'prompt', option: opt("Poser l'explosif", 'fa-solid fa-bomb', { hold: 1500 }), more: false }] },
  'hold-50': {
    msgs: [
      { action: 'prompt', option: opt("Poser l'explosif", 'fa-solid fa-bomb', { hold: 1500 }), more: false },
      { action: 'holdStart', ms: 1000000, elapsed: 500000 },
    ],
  },
  'hold-list': { msgs: [{ action: 'list', options: GARAGE, index: 7 }, { action: 'holdStart', ms: 1000000, elapsed: 700000 }] },
  pressed: { msgs: [{ action: 'prompt', option: opt('Ouvrir la porte', 'fa-solid fa-door-open'), more: false }, { action: 'press' }] },
  unavailable: { msgs: [{ action: 'prompt', option: opt('Ouvrir la porte', 'fa-solid fa-door-open'), more: false, disabled: true }] },
  'flip-x': { anchor: [0.86, 0.42], msgs: [{ action: 'list', options: BIN, index: 1, flipX: true }] },
  'flip-y': { anchor: [0.4, 0.86], msgs: [{ action: 'list', options: BIN, index: 1, flipY: true }] },
  'flip-xy': { anchor: [0.86, 0.86], msgs: [{ action: 'list', options: GARAGE, index: 2, flipX: true, flipY: true }] },
  'pad-glyphs': { glyph: { action: 'glyph', id: 'pad:dpad-right' }, msgs: [{ action: 'prompt', option: BIN[0], more: true }] },
  'kb-pill-glyphs': { glyph: { action: 'glyph', id: 'kb:enter', text: 'ENTRÉE' }, msgs: [{ action: 'prompt', option: opt('Ouvrir la porte', 'fa-solid fa-door-open'), more: false }] },
  'long-label-64': { msgs: [{ action: 'prompt', option: opt(LONG64, 'fa-solid fa-file-shield'), more: true }] },
  'long-label-de': { msgs: [{ action: 'list', index: 0, options: [opt('Fahrzeugkennzeichen überprüfen (3/12)', 'fa-solid fa-id-card'), opt('Kofferraum durchsuchen', 'fa-solid fa-box-open'), opt('Straßenverkehrsamt benachrichtigen', 'fa-solid fa-phone')] }] },
  'icon-color': { msgs: [{ action: 'list', index: 0, options: [opt('Couleur lisible', 'fa-solid fa-heart', { iconColor: '#ff6b81' }), opt('Couleur trop sombre', 'fa-solid fa-heart', { iconColor: '#202020' })] }] },
  backdrop: { config: { backdrop: true }, msgs: [{ action: 'list', options: BIN, index: 0 }] },
  'reduced-motion': { config: { reducedMotion: true }, msgs: [{ action: 'list', options: BIN, index: 0 }] },
  'scale-1.5': { scale: 1.5, msgs: [{ action: 'list', options: BIN, index: 0 }] },
  'scale-0.75': { scale: 0.75, msgs: [{ action: 'prompt', option: BIN[0], more: true }] },
  'glyph-sheet': { sheet: true, msgs: [] },
  // finishing review (docs/FINITION.md): pill and pad keys with hold and in lists, disabled list, F10, long label
  'pill-hold-idle': { glyph: { action: 'glyph', id: 'kb:enter', text: 'ENTRÉE' }, msgs: [{ action: 'prompt', option: opt("Poser l'explosif", 'fa-solid fa-bomb', { hold: 1500 }), more: false }] },
  'pill-hold-50': {
    glyph: { action: 'glyph', id: 'kb:enter', text: 'ENTRÉE' },
    msgs: [{ action: 'prompt', option: opt("Poser l'explosif", 'fa-solid fa-bomb', { hold: 1500 }), more: false }, { action: 'holdStart', ms: 1000000, elapsed: 500000 }],
  },
  'pill-list': { glyph: { action: 'glyph', id: 'kb:backspace', text: 'RETOUR' }, msgs: [{ action: 'list', options: BIN, index: 1 }] },
  'pill-hold-list': {
    glyph: { action: 'glyph', id: 'kb:shift', text: 'MAJ' },
    msgs: [{ action: 'list', options: GARAGE, index: 7 }, { action: 'holdStart', ms: 1000000, elapsed: 300000 }],
  },
  'pad-hold-50': {
    glyph: { action: 'glyph', id: 'pad:dpad-right' },
    msgs: [{ action: 'prompt', option: opt("Poser l'explosif", 'fa-solid fa-bomb', { hold: 1500 }), more: false }, { action: 'holdStart', ms: 1000000, elapsed: 500000 }],
  },
  'pad-list': { glyph: { action: 'glyph', id: 'pad:dpad-right' }, msgs: [{ action: 'list', options: BIN, index: 2 }] },
  'pad-face': { glyph: { action: 'glyph', id: 'pad:face-east' }, msgs: [{ action: 'prompt', option: opt('Ouvrir la porte', 'fa-solid fa-door-open'), more: false }] },
  'mouse-right': { glyph: { action: 'glyph', id: 'mouse:right' }, msgs: [{ action: 'prompt', option: opt('Ouvrir la porte', 'fa-solid fa-door-open'), more: false }] },
  'unavailable-list': { msgs: [{ action: 'list', options: BIN, index: 1, disabled: true }] },
  'kb-f10': { glyph: { action: 'glyph', id: 'kb:F10' }, msgs: [{ action: 'prompt', option: opt('Ouvrir la porte', 'fa-solid fa-door-open'), more: true }] },
  'long-label-no-icon': { msgs: [{ action: 'prompt', option: opt(LONG64), more: false }] },
  'flip-y-open': {
    anchor: [0.4, 0.86],
    msgs: [{ action: 'prompt', option: BIN[0], more: true }, { action: 'list', options: BIN, index: 0, flipY: true, delay: 200 }],
  },
  'flip-y-scroll': { anchor: [0.4, 0.86], msgs: [{ action: 'list', options: GARAGE, index: 6, flipY: true }] },
};
const NAMES = Object.keys(STATES);
const SHEET = [
  ['kb:E'], ['kb:F'], ['kb:F10'], ['kb:enter', 'ENTRÉE'], ['kb:space', 'ESPACE'], ['kb:backspace', 'RETOUR'], ['kb:up'], ['kb:down'],
  ['kb:left'], ['kb:right'], ['mouse:left'], ['mouse:right'], ['mouse:middle'], ['mouse:wheel'], ['pad:dpad-up'], ['pad:dpad-down'],
  ['pad:dpad-left'], ['pad:dpad-right'], ['pad:face-south'], ['pad:face-east'], ['pad:face-west'], ['pad:face-north'], ['pad:bumper-l'],
  ['pad:bumper-r'], ['pad:trigger-l'], ['pad:trigger-r'], ['pad:stick-l'], ['pad:stick-r-press'], ['pad:menu'], ['pad:view'], ['raw:XYZ'],
];

const scene = document.getElementById('scene');
const hud = document.getElementById('hud');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const frames = (n) => new Promise((r) => { const f = () => (n-- <= 0 ? r() : requestAnimationFrame(f)); f(); });

function metrics(scale) {
  const u = Math.min(Math.max(innerHeight / 1080, 0.8), 2.0) * scale;
  const r = Math.min(Math.ceil(u * 2) / 2, 2);
  return { u, r };
}

/** One DUI: iframe scaled u/r with its anchor on (x, y) screen px. */
function dui(x, y, m, flipX, flipY) {
  const f = document.createElement('iframe');
  f.src = 'index.html';
  const ax = flipX ? 960 : 64;
  const ay = flipY ? 448 : 64;
  const k = m.u / m.r;
  f.style.left = `${x - ax * k}px`;
  f.style.top = `${y - ay * k}px`;
  f.style.transform = `scale(${k})`;
  scene.appendChild(f);
  return new Promise((resolve) => {
    const onMsg = (e) => {
      if (e.source === f.contentWindow && e.data && e.data.oxtPrompt === 'proximityReady') {
        removeEventListener('message', onMsg);
        resolve(f);
      }
    };
    addEventListener('message', onMsg);
    f.addEventListener('load', () => f.contentWindow.postMessage(Object.assign({}, CONFIG, { density: m.r }), '*'));
  });
}

function dot(x, y, m, alpha) {
  const img = document.createElement('img');
  img.src = 'sprites/dot_64.png';
  img.className = 'dot';
  const size = (10 * m.u * 64) / 36;
  img.style.width = img.style.height = `${size}px`;
  img.style.left = `${x - size / 2}px`;
  img.style.top = `${y - size / 2}px`;
  img.style.opacity = String(alpha);
  scene.appendChild(img);
}

function prop(x, y, w, h) {
  const p = document.createElement('div');
  p.className = 'prop';
  Object.assign(p.style, { left: `${x}px`, top: `${y}px`, width: `${w}px`, height: `${h}px` });
  scene.appendChild(p);
}

async function render(name, bg) {
  const st = STATES[name];
  scene.textContent = '';
  scene.className = `scene bg-${bg}`;
  const W = innerWidth;
  const H = innerHeight;
  const m = metrics(st.scale ?? Number(params.get('scale') ?? 1));
  hud.textContent = `${name}  ·  bg ${bg}  ·  u ${m.u.toFixed(2)} r ${m.r}  ·  ←/→ state, ↑/↓ background`;

  window.__anchor = null;
  if (st.sheet) {
    const cols = 4;
    const frames0 = await Promise.all(
      SHEET.map(([id], i) => dui(W * (0.04 + (i % cols) * 0.24), H * (0.08 + Math.floor(i / cols) * 0.11), m, false, false))
    );
    frames0.forEach((f, i) => {
      const [id, text] = SHEET[i];
      f.contentWindow.postMessage({ action: 'glyph', id, text }, '*');
      f.contentWindow.postMessage({ action: 'prompt', option: { label: id }, more: false }, '*');
    });
    await frames(3);
    await sleep(200);
    return;
  }

  const [axr, ayr] = st.anchor ?? [0.42, 0.42];
  const ax = W * axr;
  const ay = H * ayr;
  window.__anchor = [ax, ay];
  prop(ax - 160 * m.u, ay - 90 * m.u, 150 * m.u, 260 * m.u);
  // other anchors stay dots (UI.md §8)
  dot(W * 0.2, H * 0.62, m, 0.85);
  dot(W * 0.66, H * 0.3, m, 0.6);
  dot(W * 0.74, H * 0.7, m, 0.35);
  if (st.dotsOnly) {
    dot(ax, ay, m, 0.85);
    await sleep(100);
    return;
  }
  // like Lua, the sprite uses the anchor of the final flip state (DUI-CONTRACT §1)
  const f = await dui(ax, ay, m, st.msgs.some((x) => x.flipX), st.msgs.some((x) => x.flipY));
  const post = (msg) => f.contentWindow.postMessage(msg, '*');
  if (st.config) post(Object.assign({ action: 'config' }, st.config));
  post(st.glyph ?? KB);
  for (const msg of st.msgs) {
    if (msg.delay) await sleep(msg.delay);
    const copy = Object.assign({}, msg);
    delete copy.delay;
    post(copy);
  }
  await frames(2);
  await sleep(st.wait ?? 450);
}

let si = Math.max(0, NAMES.indexOf(params.get('state') ?? 'prompt'));
let bi = Number(params.get('bg') ?? 3) % 6;
async function run() {
  window.__devDone = false;
  await render(NAMES[si], bi);
  window.__devDone = true;
}
window.__states = NAMES;
run();

if (!capture) {
  addEventListener('keydown', (e) => {
    if (e.key === 'ArrowRight') si = (si + 1) % NAMES.length;
    else if (e.key === 'ArrowLeft') si = (si + NAMES.length - 1) % NAMES.length;
    else if (e.key === 'ArrowDown') bi = (bi + 1) % 6;
    else if (e.key === 'ArrowUp') bi = (bi + 5) % 6;
    else return;
    run();
  });
}
