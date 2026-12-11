/*
 * DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP
 * Proximity prompt / list DUI page. Displays what Lua sends and nothing else: no game logic, no timers at rest.
 * Contract: docs/DUI-CONTRACT.md (messages, anchor, glyph ids). Visual spec: docs/UI.md.
 * Vanilla JS for Chromium 103 (FiveM CEF), no build step, no innerHTML.
 */
(function () {
  'use strict';

  var CONTRACT = 1;
  var VISIBLE_ROWS = 5;
  var HOLD_FULL = 100; // pathLength of the hold track / gauge
  var HOLD_EMPTY = 101; // slightly past the end: no round-cap dot at rest
  var INSPECT_DELAY = 400;
  var READY_TIMEOUT = 2000;
  var BADGE_RGB = [12, 12, 18];
  var NAMED_KEYS = { enter: 'ENTER', space: 'SPACE', backspace: 'BACKSPACE', shift: 'SHIFT', ctrl: 'CTRL', alt: 'ALT', tab: 'TAB' };
  var ARROWS = { up: 'kb-arrow-up', down: 'kb-arrow-down', left: 'kb-arrow-left', right: 'kb-arrow-right' };
  var PAD_LETTER = {
    'bumper-l': 'L', 'bumper-r': 'R', 'trigger-l': 'L', 'trigger-r': 'R',
    'stick-l': 'L', 'stick-r': 'R', 'stick-l-press': 'L', 'stick-r-press': 'R',
  };
  var PAD_GLYPHS = [
    'dpad-up', 'dpad-down', 'dpad-left', 'dpad-right', 'face-south', 'face-east', 'face-west', 'face-north',
    'bumper-l', 'bumper-r', 'trigger-l', 'trigger-r', 'stick-l', 'stick-r', 'stick-l-press', 'stick-r-press', 'menu', 'view',
  ];
  var MOUSE_GLYPHS = ['left', 'right', 'middle', 'wheel'];
  var DD_GLYPHS = ['car-door'];
  var FA_STYLES = /^(fa|fas|far|fab|fa-solid|fa-regular|fa-brands|fa-classic)$/;
  var INSPECT_ICON = /(^|\s)fa-(magnifying-glass|magnifying-glass-plus|search|search-plus)(\s|$)/;
  var COUNTER = /^(.*\S)\s*(\([^()]{1,12}\))$/;

  var $ = function (id) {
    return document.getElementById(id);
  };
  var root = document.documentElement;
  var comp = $('comp');
  var origin = $('origin');
  var ghost = $('ghost');
  var scroller = $('scroller');
  var rowsEl = $('rows');
  var moreUp = $('more-up');
  var moreDown = $('more-down');
  var cap = $('cap');
  var sub = $('sub');
  var key = $('key');
  var keyText = $('key-text');
  var keyGlyph = $('key-glyph');
  var gauge = $('hold-gauge');

  var cfg = {
    density: 1,
    accent: '#A78BFA',
    color: '#FFFFFF',
    textColor: '#FFFFFF',
    backgroundColor: '#0C0C12',
    reducedMotion: false,
    uppercase: true,
    backdrop: false,
    alwaysLabel: false,
    lang: 'en',
    texts: { goBack: 'Back', close: 'Close', hold: 'Hold' },
    ack: false,
  };
  var view = { mode: null, options: [], index: 0, start: 0, flipX: false, flipY: false };
  var glyph = { id: 'kb:E', text: null };
  var inspectTimer = 0;
  var capHalf = 13; // logical px
  var lastWidth = 0;
  var warned = {};
  var gotTexts = false;

  /** One console warning per problem (shown in F8): a missing translation must never go unnoticed. */
  function warnOnce(key, msg) {
    if (warned[key]) return;
    warned[key] = true;
    console.warn('[ox_target prompt] ' + msg);
  }
  var holdSvg = cap.querySelector('.hold');
  var gotConfig = false;
  var assetsReady = false;
  var readySent = false;
  var fontsLoaded = true;
  var mediaReduced = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : null;

  root.dataset.contract = String(CONTRACT);

  // ------------------------------------------------------------------ helpers

  function reduced() {
    return cfg.reducedMotion || (mediaReduced !== null && mediaReduced.matches);
  }

  function el(tag, cls) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    return e;
  }

  function hexToRgb(hex) {
    var m = /^#?([0-9a-f]{6})$/i.exec(String(hex || ''));
    if (!m) return null;
    var n = parseInt(m[1], 16);
    return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
  }

  function luminance(rgb) {
    var c = rgb.map(function (v) {
      v /= 255;
      return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    });
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
  }

  var colorProbe = el('span');
  colorProbe.style.display = 'none';
  document.body.appendChild(colorProbe);

  /** option.iconColor only if it is a valid colour with >= 3:1 contrast on the badge (UI.md §2.3). */
  function safeIconColor(color) {
    if (typeof color !== 'string' || !color) return null;
    colorProbe.style.color = '';
    colorProbe.style.color = color;
    if (!colorProbe.style.color) return null;
    var m = /rgba?\(\s*(\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?/.exec(getComputedStyle(colorProbe).color);
    if (!m || (m[4] !== undefined && parseFloat(m[4]) < 0.9)) return null;
    var a = luminance([+m[1], +m[2], +m[3]]);
    var b = luminance(BADGE_RGB);
    var ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
    return ratio >= 3 ? colorProbe.style.color : null;
  }

  /** option.icon -> Font Awesome class list (letters, digits and dashes only; default style solid). */
  function iconClasses(icon) {
    if (typeof icon !== 'string') return null;
    var tokens = icon.split(/\s+/).filter(function (t) {
      return /^[a-z0-9-]+$/i.test(t) && t.indexOf('fa') === 0;
    });
    var hasIcon = tokens.some(function (t) {
      return !FA_STYLES.test(t) && t !== 'fa-fw';
    });
    if (!hasIcon) return null;
    var hasStyle = tokens.some(function (t) {
      return FA_STYLES.test(t);
    });
    if (!hasStyle) tokens.unshift('fa-solid');
    return tokens.join(' ');
  }

  /** Icon badge: a DisDev glyph ('dd:<name>', drawn by us) or Font Awesome classes. Null without a valid icon. */
  function iconBadge(icon, color) {
    if (typeof icon === 'string' && icon.indexOf('dd:') === 0) {
      var name = icon.slice(3);
      if (DD_GLYPHS.indexOf(name) < 0) return null;
      var db = el('span', 'badge');
      db.appendChild(el('span', 'badge-glyph g-dd-' + name));
      return db;
    }
    var cls = iconClasses(icon);
    if (!cls) return null;
    var ib = el('span', 'badge');
    var i = el('i', cls);
    var safe = safeIconColor(color);
    if (safe) i.style.color = safe;
    ib.appendChild(i);
    return ib;
  }

  function isInspect(opt) {
    return opt.inspect === true || (typeof opt.icon === 'string' && INSPECT_ICON.test(opt.icon));
  }

  function holdMs(opt) {
    var n = Number(opt && opt.hold);
    return isFinite(n) && n > 0 ? n : 0;
  }

  function normOption(o) {
    if (!o || typeof o !== 'object') o = {};
    return {
      label: typeof o.label === 'string' ? o.label : '',
      icon: o.icon,
      iconColor: o.iconColor,
      hold: holdMs(o),
      inspect: o.inspect === true,
      back: o.back === true,
    };
  }

  // ------------------------------------------------------------------ page -> Lua (optional, DUI-CONTRACT §5)

  function resourceName() {
    var host = location.host || '';
    if (location.protocol === 'nui:') return host;
    if (host.indexOf('cfx-nui-') === 0) return host.slice(8);
    return null;
  }

  function notify(name, payload) {
    var res = resourceName();
    if (res) {
      try {
        fetch('https://' + res + '/' + name, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json; charset=UTF-8' },
          body: JSON.stringify(payload),
        }).catch(function () {});
      } catch (e) {
        /* blocked: Lua falls back to fixed waits */
      }
    } else if (window.parent !== window) {
      window.parent.postMessage({ oxtPrompt: name, payload: payload }, '*');
    }
  }

  function maybeReady() {
    if (readySent || !gotConfig || !assetsReady) return;
    readySent = true;
    document.body.dataset.ready = '1';
    notify('proximityReady', { fonts: fontsLoaded });
  }

  function ackPaint(seq) {
    if (!cfg.ack || typeof seq !== 'number') return;
    requestAnimationFrame(function () {
      requestAnimationFrame(function () {
        notify('proximityPainted', { seq: seq });
      });
    });
  }

  // ------------------------------------------------------------------ config and glyphs

  function applyConfig(msg) {
    if (msg.density === 1 || msg.density === 1.5 || msg.density === 2) cfg.density = msg.density;
    ['accent', 'color', 'textColor', 'backgroundColor'].forEach(function (k) {
      if (hexToRgb(msg[k])) cfg[k] = msg[k];
    });
    ['reducedMotion', 'uppercase', 'backdrop', 'alwaysLabel', 'ack'].forEach(function (k) {
      if (typeof msg[k] === 'boolean') cfg[k] = msg[k];
    });
    if (typeof msg.lang === 'string' && /^[a-z]{2,3}([-_][a-z0-9]{2,8})?$/i.test(msg.lang)) cfg.lang = msg.lang.replace('_', '-');
    if (msg.texts && typeof msg.texts === 'object') {
      ['goBack', 'close', 'hold'].forEach(function (k) {
        if (typeof msg.texts[k] === 'string' && msg.texts[k]) {
          cfg.texts[k] = msg.texts[k];
          if (k === 'goBack') gotTexts = true;
        }
      });
    }
    var set = function (name, hex, alpha) {
      root.style.setProperty(name, alpha ? 'rgba(' + hexToRgb(hex).join(', ') + ', ' + alpha + ')' : hex);
    };
    root.style.fontSize = 16 * cfg.density + 'px';
    set('--pt-accent', cfg.accent);
    set('--pt-accent-fill', cfg.accent, 0.55);
    set('--pt-main', cfg.color);
    set('--pt-rail', cfg.color, 0.55);
    set('--pt-track', cfg.color, 0.6);
    set('--pt-text', cfg.textColor);
    set('--pt-text-dim', cfg.textColor, 0.88);
    set('--pt-cap-fill', cfg.backgroundColor, 0.62);
    set('--pt-badge-fill', cfg.backgroundColor, 0.72);
    root.lang = cfg.lang;
    syncClasses();
    if (view.mode) layoutCap();
    gotConfig = true;
    maybeReady();
  }

  function syncClasses() {
    comp.classList.toggle('is-reduced', reduced());
    comp.classList.toggle('is-upper', cfg.uppercase);
    comp.classList.toggle('is-backdrop', cfg.backdrop);
    comp.classList.toggle('is-flip-x', view.flipX);
    comp.classList.toggle('is-flip-y', view.flipY);
  }

  /** Glyph id (DUI-CONTRACT §3) -> { mask, text, pill }. Never returns an empty cap. */
  function resolveGlyph(id, text) {
    id = typeof id === 'string' ? id : '';
    var sep = id.indexOf(':');
    var kind = sep > 0 ? id.slice(0, sep) : '';
    var name = sep > 0 ? id.slice(sep + 1) : id;
    var t = typeof text === 'string' && text ? text : null;
    if (kind === 'kb') {
      if (ARROWS[name]) return { mask: ARROWS[name], text: '', pill: false };
      if (NAMED_KEYS[name]) {
        if (!t) warnOnce('glyph-' + name, 'no translated text for key ' + id + ', English fallback shown');
        return { mask: null, text: t || NAMED_KEYS[name], pill: true };
      }
      var label = t || name;
      if (label) return { mask: null, text: label, pill: Array.from(label).length > 1 };
    } else if (kind === 'mouse' && MOUSE_GLYPHS.indexOf(name) >= 0) {
      return { mask: 'mouse-' + name, text: '', pill: false };
    } else if (kind === 'pad' && PAD_GLYPHS.indexOf(name) >= 0) {
      var letter = PAD_LETTER[name] || '';
      return { mask: 'pad-' + name, text: letter, pill: letter !== '' };
    }
    var raw = t || (kind === 'raw' ? name : '') || '?';
    return { mask: null, text: raw, pill: Array.from(raw).length > 1 };
  }

  function renderGlyph() {
    var g = resolveGlyph(glyph.id, glyph.text);
    keyGlyph.className = 'key-glyph' + (g.mask ? ' is-on g-' + g.mask : '');
    keyText.textContent = g.text;
    key.classList.toggle('is-pill', g.pill);
  }

  /** Sets --cap-half from the real cap width (or the hold ring), in rem. Only on content / glyph changes. */
  function layoutCap() {
    if (comp.hidden) return;
    var keyW = key.offsetWidth / cfg.density;
    var hold = cap.classList.contains('is-hold') || anyHold();
    var width = hold ? Math.max(keyW + 8, 34) : Math.max(keyW, 26);
    capHalf = width / 2;
    root.style.setProperty('--cap-half', capHalf / 16 + 'rem');
    layoutHold(keyW);
    placeSegments();
    reportWidth();
  }

  /**
   * Hold track + gauge follow the key shape (UI.md §2.7): a circle around a round key, a stadium 2 px around a pill.
   * One path drawn from 12 o'clock clockwise, pathLength = 100.
   */
  var holdShapes = [$('hold-rim'), $('hold-track'), gauge];
  function layoutHold(keyW) {
    var w = Math.max(keyW + 8, 34);
    var h = 34;
    var r = 16;
    var x0 = 1;
    var x1 = w - 1;
    var d =
      'M' + w / 2 + ' 1H' + (x1 - r) + 'A' + r + ' ' + r + ' 0 0 1 ' + (x1 - r) + ' ' + (h - 1) +
      'H' + (x0 + r) + 'A' + r + ' ' + r + ' 0 0 1 ' + (x0 + r) + ' 1Z';
    holdSvg.setAttribute('viewBox', '0 0 ' + w + ' ' + h);
    holdSvg.style.width = w / 16 + 'rem';
    holdSvg.style.left = -w / 32 + 'rem';
    for (var i = 0; i < holdShapes.length; i++) holdShapes[i].setAttribute('d', d);
  }

  /** Space kept above / below the key cap on the rail: half its HEIGHT (13 px, 17 px with the hold ring). */
  function capRadius() {
    return cap.classList.contains('is-hold') ? 17 : 13;
  }

  /** Rail segments stop 2 px before each node, or before the key cap on the selected row (UI.md §2.6). */
  function placeSegments() {
    var rows = rowsEl.children;
    var sel = view.mode === 'list' ? view.index : 0;
    var radius = function (j) {
      if (j === sel) return capRadius();
      return view.options[j] && view.options[j].hold ? 7 : 5;
    };
    for (var i = 1; i < rows.length; i++) {
      var seg = rows[i].firstChild;
      var near = radius(i) + 2; // this row's end
      var far = radius(i - 1) + 2; // previous row's end
      // the previous row is above (normal) or below (flipY: reversed order, first option on the anchor)
      seg.style.top = view.flipY ? 'calc(50% + ' + near / 16 + 'rem)' : 'auto';
      seg.style.bottom = view.flipY ? 'auto' : 'calc(50% + ' + near / 16 + 'rem)';
      seg.style.height = 'calc(var(--pt-pitch) - ' + (near + far) / 16 + 'rem)';
    }
  }

  /** Optional: real width of the composition right of the anchor (logical px), for Lua's flipX threshold. */
  function reportWidth() {
    var right = 0;
    var rows = rowsEl.children;
    for (var i = 0; i < rows.length; i++) right = Math.max(right, rows[i].offsetWidth); // margin + content
    if (sub.firstChild) right = Math.max(right, sub.firstChild.offsetWidth);
    var width = Math.ceil(right / cfg.density) + 4; // + halo
    if (width !== lastWidth) {
      lastWidth = width;
      notify('proximityLayout', { width: width });
    }
  }

  function anyHold() {
    if (view.mode !== 'list') return false;
    for (var i = 0; i < view.options.length; i++) if (view.options[i].hold) return true;
    return false;
  }

  // ------------------------------------------------------------------ rows

  function buildContent(opt, mode, more) {
    var content = el('div', 'content');
    if (more) {
      var mb = el('span', 'badge badge-more');
      mb.appendChild(el('span', 'badge-glyph'));
      content.appendChild(mb);
    }
    var inspect = !opt.back && isInspect(opt);
    if (opt.back) {
      var bb = el('span', 'badge badge-back');
      bb.appendChild(el('span', 'badge-glyph'));
      content.appendChild(bb);
    } else if (inspect) {
      content.appendChild(el('span', 'inspect'));
    } else {
      var badge = iconBadge(opt.icon, opt.iconColor);
      if (badge) content.appendChild(badge);
    }
    if (!content.firstChild) content.classList.add('is-bare');

    var label = el('span', 'label');
    var raw = opt.label;
    if (opt.back && !raw) {
      if (!gotTexts) warnOnce('goBack', 'no translated "go back" text, English fallback shown');
      raw = cfg.texts.goBack;
    }
    var m = COUNTER.exec(raw);
    var textEl = el('span', 'text');
    if (m && m[2].length <= 14) {
      textEl.textContent = m[1];
      var count = el('span', 'count');
      count.textContent = m[2];
      label.appendChild(textEl);
      label.appendChild(count);
    } else {
      textEl.textContent = raw;
      label.appendChild(textEl);
    }
    content.appendChild(label);
    return { content: content, inspect: inspect };
  }

  function buildRow(opt, i, mode, more) {
    var row = el('div', 'row');
    var built = buildContent(opt, mode, more);
    row.appendChild(el('span', 'seg'));
    row.appendChild(el('span', 'node' + (opt.hold ? ' is-hold' : '')));
    row.appendChild(built.content);
    row.dataset.inspect = built.inspect ? '1' : '';
    return row;
  }

  /** Second line under a prompt: its own small key and a dimmed label, e.g. [F] Get in (vehicle doors). */
  function buildSub(enter) {
    while (sub.firstChild) sub.removeChild(sub.firstChild);
    if (!enter || typeof enter.label !== 'string' || !enter.label) return;
    var g = resolveGlyph(enter.glyph, enter.glyphText);
    var row = el('div', 'row is-sel');
    var k = el('span', 'key sub-key' + (g.pill ? ' is-pill' : ''));
    var kg = el('span', 'key-glyph' + (g.mask ? ' is-on g-' + g.mask : ''));
    var kt = el('span', 'key-text');
    kt.textContent = g.text;
    k.appendChild(kg);
    k.appendChild(kt);
    var content = el('div', 'content');
    if (enter.more === true) {
      var mb = el('span', 'badge badge-more');
      mb.appendChild(el('span', 'badge-glyph'));
      content.appendChild(mb);
    }
    var badge = iconBadge(enter.icon);
    if (badge) content.appendChild(badge);
    if (!content.firstChild) content.classList.add('is-bare');
    var label = el('span', 'label');
    var text = el('span', 'text');
    text.textContent = enter.label;
    label.appendChild(text);
    content.appendChild(label);
    row.appendChild(k);
    row.appendChild(content);
    sub.appendChild(row);
  }

  function windowStart(sel, n, prev) {
    if (n <= VISIBLE_ROWS) return 0;
    var start = Math.min(Math.max(prev, 0), n - VISIBLE_ROWS);
    if (sel - start < 1) start = sel - 1;
    if (sel - start > VISIBLE_ROWS - 2) start = sel - (VISIBLE_ROWS - 2);
    return Math.min(Math.max(start, 0), n - VISIBLE_ROWS);
  }

  /** Positions scroller, cap, chevrons and row classes for view.index (no rebuild). */
  function place() {
    var n = view.options.length;
    var sel = view.mode === 'list' ? view.index : 0;
    var vis = Math.min(n, VISIBLE_ROWS);
    var start = view.mode === 'list' ? windowStart(sel, n, view.start) : 0;
    view.start = start;
    // flipY (list above the anchor): reversed order, the first visible row stays on the anchor and the list goes up,
    // so the key cap never jumps when the list opens (Lua inverts the meaning of up / down, input.moveVisual)
    var dir = view.flipY ? -1 : 1;
    scroller.style.transform = 'translateY(calc(var(--pt-pitch) * ' + -dir * start + '))';
    cap.style.setProperty('--cap-y', 'calc(var(--pt-pitch) * ' + dir * (sel - start) + ')');

    var rows = rowsEl.children;
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      r.style.top = 'calc(var(--pt-pitch) * ' + dir * i + ')';
      r.classList.toggle('is-sel', i === sel);
      r.classList.toggle('is-out', i < start || i >= start + vis);
      r.classList.toggle('is-first', i === start);
    }
    var opt = view.options[sel];
    cap.classList.toggle('is-hold', !!(opt && opt.hold));
    cap.classList.toggle('is-accent', view.mode === 'list');

    // options before the window sit on the anchor side, options after it on the far side
    var before = view.mode === 'list' && start > 0;
    var after = view.mode === 'list' && start + vis < n;
    var farEnd = dir * (vis - 1);
    moreUp.classList.toggle('is-on', view.flipY ? after : before);
    moreDown.classList.toggle('is-on', view.flipY ? before : after);
    moreUp.style.top = 'calc(var(--pt-pitch) * ' + (view.flipY ? farEnd : 0) + ')';
    moreDown.style.top = 'calc(var(--pt-pitch) * ' + (view.flipY ? 0 : farEnd) + ')';
    placeSegments();
  }

  function clearInspectTimer() {
    if (inspectTimer) {
      clearTimeout(inspectTimer);
      inspectTimer = 0;
    }
  }

  function resetHold() {
    gauge.style.transition = 'none';
    gauge.style.strokeDashoffset = String(HOLD_EMPTY);
    void gauge.getBoundingClientRect();
    gauge.style.transition = '';
  }

  function resetTransient() {
    clearInspectTimer();
    cap.classList.remove('is-pressed');
    resetHold();
  }

  function applyCommon(msg) {
    // prompt / list carry the full state: a missing flag means false (Lua sends `flag or nil`)
    view.flipX = msg.flipX === true;
    view.flipY = msg.flipY === true;
    if (typeof msg.glyph === 'string') {
      glyph.id = msg.glyph;
      glyph.text = typeof msg.glyphText === 'string' ? msg.glyphText : null;
      renderGlyph();
    }
    comp.classList.toggle('is-disabled', msg.disabled === true);
    syncClasses();
  }

  /** Keeps a fading copy of the old rows (submenu cross-fade, UI.md §2.6). */
  function crossFade() {
    while (ghost.firstChild) ghost.removeChild(ghost.firstChild);
    var copy = scroller.cloneNode(true);
    copy.removeAttribute('id');
    var inner = copy.querySelector('#rows');
    if (inner) inner.removeAttribute('id');
    ghost.appendChild(copy);
    ghost.classList.remove('is-out');
    void ghost.offsetWidth;
    ghost.classList.add('is-out');
  }

  function clearGhost() {
    ghost.classList.remove('is-out');
    while (ghost.firstChild) ghost.removeChild(ghost.firstChild);
  }

  // ------------------------------------------------------------------ actions

  function showPrompt(msg) {
    resetTransient();
    clearGhost();
    var opt = normOption(msg.option);
    view.mode = 'prompt';
    view.options = [opt];
    view.index = 0;
    view.start = 0;
    applyCommon(msg);
    comp.classList.add('is-prompt');
    comp.classList.remove('is-list', 'is-opening');
    rowsEl.classList.remove('is-in');
    while (rowsEl.firstChild) rowsEl.removeChild(rowsEl.firstChild);
    var row = buildRow(opt, 0, 'prompt', msg.more === true);
    rowsEl.appendChild(row);
    buildSub(msg.enter);
    comp.hidden = false;
    place();
    layoutCap();
    if (row.dataset.inspect && !cfg.alwaysLabel && !reduced()) {
      row.classList.add('is-label-hidden');
      inspectTimer = setTimeout(function () {
        inspectTimer = 0;
        row.classList.remove('is-label-hidden');
      }, INSPECT_DELAY);
    }
    ackPaint(msg.seq);
  }

  function showList(msg) {
    resetTransient();
    var options = Array.isArray(msg.options) ? msg.options.map(normOption) : [];
    if (!options.length) return hide();
    var fromPrompt = view.mode === 'prompt' && !comp.hidden;
    buildSub(null);
    var submenu = msg.submenu === true && view.mode === 'list' && !comp.hidden;
    if (submenu) crossFade();
    else clearGhost();

    view.mode = 'list';
    view.options = options;
    view.index = Math.min(Math.max(Math.floor(Number(msg.index) || 0), 0), options.length - 1);
    view.start = 0;
    applyCommon(msg);
    comp.classList.remove('is-prompt', 'is-opening');
    comp.classList.add('is-list');
    rowsEl.classList.remove('is-in');
    while (rowsEl.firstChild) rowsEl.removeChild(rowsEl.firstChild);
    for (var i = 0; i < options.length; i++) rowsEl.appendChild(buildRow(options[i], i, 'list', false));

    comp.hidden = false;
    place();
    layoutCap();

    if (submenu) {
      void rowsEl.offsetWidth;
      rowsEl.classList.add('is-in');
    } else if (fromPrompt || msg.submenu !== true) {
      // Opening: rows after the first unroll from the anchor, 30 ms apart (UI.md §9).
      var rows = rowsEl.children;
      var k = 0;
      for (var j = 0; j < rows.length; j++) {
        if (j === view.start || rows[j].classList.contains('is-out')) continue;
        rows[j].classList.add('is-new');
        rows[j].style.animationDelay = 30 * k++ + 'ms';
      }
      void rowsEl.offsetWidth;
      comp.classList.add('is-opening');
    }
    ackPaint(msg.seq);
  }

  function select(msg) {
    if (view.mode !== 'list') return;
    var n = view.options.length;
    var idx = Math.min(Math.max(Math.floor(Number(msg.index) || 0), 0), n - 1);
    if (idx === view.index) return;
    resetTransient();
    view.index = idx;
    place();
  }

  function holdStart(msg) {
    var ms = Number(msg.ms);
    if (!isFinite(ms) || ms <= 0) return;
    var elapsed = Math.min(Math.max(Number(msg.elapsed) || 0, 0), ms);
    gauge.style.transition = 'none';
    gauge.style.strokeDashoffset = String(HOLD_FULL * (1 - elapsed / ms));
    void gauge.getBoundingClientRect();
    gauge.style.transition = 'stroke-dashoffset ' + (ms - elapsed) + 'ms linear';
    gauge.style.strokeDashoffset = '0';
  }

  function holdStop(msg) {
    if (msg.complete === true) {
      gauge.style.transition = 'none';
      gauge.style.strokeDashoffset = '0';
      return;
    }
    var current = getComputedStyle(gauge).strokeDashoffset;
    gauge.style.transition = 'none';
    gauge.style.strokeDashoffset = current;
    void gauge.getBoundingClientRect();
    gauge.style.transition = 'stroke-dashoffset 150ms ease-out';
    gauge.style.strokeDashoffset = String(HOLD_EMPTY);
  }

  function press() {
    cap.classList.add('is-pressed');
  }

  function setDisabled(msg) {
    comp.classList.toggle('is-disabled', msg.value === true);
  }

  function flip(msg) {
    view.flipX = msg.x === true;
    view.flipY = msg.y === true;
    syncClasses();
    if (view.mode) place();
    ackPaint(msg.seq);
  }

  function hide(msg) {
    resetTransient();
    clearGhost();
    view.mode = null;
    view.options = [];
    comp.hidden = true;
    buildSub(null);
    comp.classList.remove('is-prompt', 'is-list', 'is-opening', 'is-disabled');
    while (rowsEl.firstChild) rowsEl.removeChild(rowsEl.firstChild);
    ackPaint(msg && msg.seq);
  }

  function setGlyph(msg) {
    if (typeof msg.id !== 'string') return;
    glyph.id = msg.id;
    glyph.text = typeof msg.text === 'string' ? msg.text : null;
    renderGlyph();
    layoutCap();
    ackPaint(msg.seq);
  }

  var handlers = {
    config: applyConfig,
    glyph: setGlyph,
    prompt: showPrompt,
    list: showList,
    select: select,
    holdStart: holdStart,
    holdStop: holdStop,
    press: press,
    disabled: setDisabled,
    flip: flip,
    hide: hide,
  };

  window.addEventListener('message', function (event) {
    var msg = event.data;
    if (typeof msg === 'string') {
      try {
        msg = JSON.parse(msg);
      } catch (e) {
        return;
      }
    }
    if (!msg || typeof msg !== 'object' || typeof msg.action !== 'string') return;
    var fn = handlers[msg.action];
    if (fn) fn(msg);
  });

  if (mediaReduced && mediaReduced.addEventListener) {
    mediaReduced.addEventListener('change', syncClasses);
  }

  // ------------------------------------------------------------------ preload (fonts + glyph masks), then ready

  function preloadGlyphs() {
    var names = ['node', 'node-hold', 'more', 'inspect', 'back', 'chevron-up', 'chevron-down'];
    Object.keys(ARROWS).forEach(function (k) {
      names.push(ARROWS[k]);
    });
    MOUSE_GLYPHS.forEach(function (k) {
      names.push('mouse-' + k);
    });
    PAD_GLYPHS.forEach(function (k) {
      names.push('pad-' + k);
    });
    DD_GLYPHS.forEach(function (k) {
      names.push(k);
    });
    return Promise.all(
      names.map(function (n) {
        return new Promise(function (resolve) {
          var img = new Image();
          img.onload = img.onerror = function () {
            resolve();
          };
          img.src = 'glyphs/' + n + '.svg';
        });
      })
    );
  }

  function preloadFonts() {
    if (!document.fonts || !document.fonts.load) return Promise.resolve(true);
    return Promise.all([
      document.fonts.load('700 18px Rajdhani', 'AÉ'),
      document.fonts.load('600 16px Rajdhani', 'AÉ'),
      document.fonts.load('700 18px Rajdhani', 'Ł'),
      document.fonts.load('600 16px Rajdhani', 'Ł'),
      document.fonts.load('900 12px "Font Awesome 7 Free"', ''),
      document.fonts.load('400 12px "Font Awesome 7 Free"', ''),
    ]).then(
      function () {
        return true;
      },
      function () {
        return false;
      }
    );
  }

  var settled = false;
  function settle(fontsOk) {
    if (settled) return;
    settled = true;
    assetsReady = true;
    fontsLoaded = fontsOk === true;
    maybeReady();
  }
  Promise.all([preloadFonts(), preloadGlyphs()]).then(function (r) {
    settle(r[0]);
  });
  setTimeout(function () {
    settle(false);
  }, READY_TIMEOUT);

  renderGlyph();
})();
