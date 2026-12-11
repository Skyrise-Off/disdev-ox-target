# NOTICE

Unofficial fork of **ox_target** by Overextended (MIT License, Copyright (c) 2022 Overextended, see `LICENSE`).
Not supported by Overextended: report issues to this fork, not upstream.

Modifications and additions: Copyright (c) 2026 DisDev, MIT License (https://discord.gg/DrSNm7w7tP).

## Files added by the fork

| Path | Content |
|---|---|
| `web/prompt/index.html`, `web/prompt/prompt.css`, `web/prompt/prompt.js` | DUI page of the proximity prompt and list (DisDev, MIT) |
| `web/prompt/glyphs/*.svg` | Key, mouse and neutral gamepad glyphs drawn by DisDev (MIT). No console manufacturer shape, letter or logo. |
| `web/prompt/sprites/dot_64.png`, `web/prompt/sprites/keycap_fallback.png` | Runtime textures rendered from DisDev drawings (MIT), `tools/prompt-dev/gen-sprites.mjs` |
| `tools/prompt-dev/*` | Developer preview (`dev.html`) and capture tooling, outside `web/` so it is never sent to players (DisDev, MIT) |
| `docs/DUI-CONTRACT.md` | Lua ↔ DUI page contract |
| `client/proximity/main.lua` | Entry point: convars, gates (vehicle, death, aiming, pause, NUI, progress, ALT, `disableTargeting`), scan thread (DisDev, MIT) |
| `client/proximity/settings.lua` | Named tuning constants and convar parsing with clamping (DisDev, MIT) |
| `client/proximity/anchors.lua` | Anchors (bones, offsets, closest point of an entity or zone) and their geometry (DisDev, MIT) |
| `client/proximity/focus.lua` | Cone, score, hysteresis and asynchronous line-of-sight probes (DisDev, MIT) |
| `client/proximity/scan.lua` | Nearby zones and entities, option filters with a `canInteract` budget, per-anchor weak cache (DisDev, MIT) |
| `client/proximity/input.lua` | `ox_target_interact` key, list navigation, hold, re-check before execution, anti double press (DisDev, MIT) |
| `client/proximity/draw.lua` | Draw thread: dots, DUI sprite, fades, controls (DisDev, MIT) |
| `client/proximity/dui.lua` | DUI lifecycle and messages, dot texture, glyph ids, native text fallback (DisDev, MIT) |
| `server/center.lua`, `admin/module.json` | Colours in the DisDev Admin Center, inactive without it (DisDev, MIT) |

## Upstream files modified by the fork

| Path | Change |
|---|---|
| `client/main.lua` | Body of the NUI `select` callback moved into `executeOption(option, zone)` (same order and effects), new `resetMenu()`, ALT key not registered in mode `proximity`, proximity started at the end of the file unless mode `classic` |
| `fxmanifest.lua` | `client/proximity/*.lua` added to `files`, new key `ox_target_proximity_version` (`version` unchanged), `server/center.lua` and `disdev_admin` |
| `locales/en.json`, `locales/fr.json` | New keys appended (interact key, accessibility texts, named key caps) |
| `README.md` | Rewritten for this fork; the original is in the upstream repository |

## Third-party components

| Component | Version | Where | License |
|---|---|---|---|
| **Rajdhani** by Indian Type Foundry, packaged by Fontsource (`@fontsource/rajdhani`) | 5.3.0 | `web/prompt/fonts/*.woff2` (600 and 700, latin + latin-ext) | SIL Open Font License 1.1 — `web/prompt/fonts/OFL.txt` |
| **Font Awesome Free** by Fonticons, Inc. (`@fortawesome/fontawesome-free`) | 7.3.1 | `web/prompt/vendor/fontawesome/` (`css/all.min.css`, `webfonts/*.woff2`) | Icons: CC BY 4.0 · Fonts: SIL OFL 1.1 · Code: MIT — `web/prompt/vendor/fontawesome/LICENSE.txt` |

Font Awesome attribution: icons by Font Awesome (https://fontawesome.com), licensed under CC BY 4.0. The CSS file keeps its original license header.

## Trademarks

Not affiliated with or endorsed by Rockstar Games, Take-Two Interactive, Overextended or Fonticons, Inc.
