# DUI contract — proximity prompt page

> DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP
> Contract between `client/proximity/dui.lua` (Lua) and `web/prompt/` (DUI page). Visual rules: `docs/UI.md`. Any change here is announced to both sides.

## 1. Page, canvas, anchor

| Item | Value |
|---|---|
| URL | `nui://ox_target/web/prompt/index.html` (served by `files { 'web/**' }`) |
| DUI size (physical pixels) | **1024 × 512**, fixed for the life of the resource. Never recreated on resolution change. |
| Density `r` | Sent in `config.density`: `1`, `1.5` or `2` (UI.md §5.2: `r = min(ceil(u*2)/2, 2)`). The page sets `html { font-size: 16px * r }`; every size in the page is in `rem`, so one logical px at u = 1 equals `r` physical DUI pixels. |
| Background | Fully transparent. Nothing is painted outside the composition. |
| **Anchor point** (physical DUI pixels, independent of `r`) | Key cap centre (or the list node that is at the anchor, see §4): **(64, 64)** normal · **(960, 64)** `flipX` · **(64, 448)** `flipY` · **(960, 448)** both. |

### Lua sprite maths

```
u      = clamp(screenH / 1080, 0.8, 2.0) * scaleConvar
r      = math.min(math.ceil(u * 2) / 2, 2)               -- send once via config.density (and again if it changes)
pxW    = 1024 * u / r                                    -- sprite size in screen pixels
pxH    = 512  * u / r
w, h   = pxW / screenW, pxH / screenH                    -- DrawSprite width/height (normalised)
ax, ay = 64, 64   -- or 960 / 448 when flipped           -- anchor, physical DUI pixels
dx     = (512 - ax) * u / r / screenW                    -- sprite centre offset from the anchor
dy     = (256 - ay) * u / r / screenH
SetDrawOrigin(anchor.x, anchor.y, anchor.z)
DrawSprite(txd, txn, dx, dy, w, h, 0.0, 255, 255, 255, alpha)
```
Large zones (fixed prompt bottom centre, SPEC §5.1): same maths without `SetDrawOrigin`, anchor screen point = `(0.5 - textHalfWidth, 0.86)`; simplest is anchor at screen `(0.5 - 0.08, 0.86)`.

The page reserves room so that the largest composition (key pill + `⋮` + icon badge + 304 px label, or a 5-row list with chevrons and halo) stays inside the canvas at `r = 2` (logical canvas 512 × 256). At `r = 1` and `1.5` there is extra free room.

Enter / exit fades and the 0.92 → 1 open scale (UI.md §9) are done by Lua on the sprite (alpha / size around the anchor). The page only animates *inside* the composition (selection slide, hold gauge, press, list open, submenu cross-fade).

## 2. Lua → page (`SendDuiMessage(dui, json.encode(msg))`)

Every message is one JSON object `{ "action": "<name>", ... }`. Unknown actions and unknown fields are ignored. Strings are already translated (no locale key ever reaches the page). Labels are cut by Lua to 64 characters with `utf8` before sending.

### Shared types

```ts
type Option = {
  label: string;          // option.label, raw (CSS uppercases it unless config.uppercase = false)
  icon?: string;          // option.icon as given by the script: 'fa-solid fa-car', 'fas fa-car', 'fa-car'; 'dd:car-door' = icon drawn by DisDev (web/prompt/glyphs)
  iconColor?: string;     // option.iconColor (any CSS colour). Ignored by the page if contrast < 3:1 on the badge.
  hold?: number;          // ms (already clamped 250–3000 by Lua; omitted/0 = simple press; 0 when holdAsPress)
  inspect?: boolean;      // option.inspect === true (the page also detects magnifying-glass icons itself)
  back?: boolean;         // true for the builtin:goback row (page draws the back arrow, label = config.texts.goBack)
};
type GlyphId = string;    // see §3
```

### Messages

| action | Fields | When | Page effect |
|---|---|---|---|
| `config` | `density?: 1\|1.5\|2`, `accent?, color?, textColor?, backgroundColor?: string` (`#RRGGBB`), `reducedMotion?: boolean`, `uppercase?: boolean`, `backdrop?: boolean`, `alwaysLabel?: boolean`, `lang?: string` (ox_lib locale, e.g. `fr`), `texts?: { goBack: string, close: string, hold: string }`, `ack?: boolean` | Once after `IsDuiAvailable`, then only when a value changes. Partial: missing fields keep their value. | Updates root CSS vars / classes. No visible change if nothing is shown. |
| `glyph` | `id: GlyphId`, `text?: string` (raw text for unknown keys) | On creation and when the device or binding actually changes (keep last sent). | Replaces the glyph inside the key cap (no animation). Also used for list rows. |
| `prompt` | `option: Option`, `more: boolean`, `disabled?: boolean`, `flipX?: boolean`, `flipY?: boolean`, `glyph?: GlyphId`, `glyphText?: string`, `enter?: { glyph: GlyphId, glyphText?: string, label: string, icon?: string, more?: boolean }` (F line under the prompt: secondary options or « get in » at a car door) | Focus gained, focused option changed, list closed back to prompt. Full state of the composition. | Shows the prompt row: key cap (double ring if `option.hold`), `⋮` badge if `more`, icon badge, label (+ counter). Inspect: magnifier without label, label appears after 400 ms of stable focus (immediately with `alwaysLabel` or reduced motion). |
| `list` | `options: Option[]` (1..n, already filtered, `back` row first in submenus), `index: number` (0-based selection), `glyph?: GlyphId`, `glyphText?: string` (F on the key cap for a list opened with F), `submenu?: boolean` (true when the content replaces a previous list: cross-fade instead of unroll), `disabled?: boolean`, `flipX?: boolean`, `flipY?: boolean` | List opened, submenu entered/left, options of the open list changed. | Shows rail + rows. Opening animation (rows staggered 30 ms, rail unrolls) unless `submenu` or reduced motion. Max 5 visible rows, sliding window, chevrons. |
| `select` | `index: number` (0-based) | Wheel / arrows / D-pad in an open list. | Key cap slides along the rail (120 ms), window scrolls if needed. Ignored if no list. Out-of-range index is clamped. |
| `holdStart` | `ms: number` | Interact key pressed on a `hold` option (prompt or selected list row). | Outer ring gauge fills linearly over `ms`. Lua's timer is authoritative. |
| `holdStop` | `complete?: boolean` | Key released before the end (`complete` false → gauge returns to 0 in 150 ms) or gauge full (`complete` true → followed by `press`). | — |
| `press` | — | In the same frame as the accepted press / completed hold. | Key cap pressed state: `scale(0.92)` + accent fill, 90 ms. Lua then fades the sprite out (120 ms). |
| `disabled` | `value: boolean` | Player becomes busy / free while a prompt or list is shown (UI.md §2.8). | Whole composition at 40 % opacity, 120 ms fade. |
| `flip` | `x: boolean`, `y: boolean` | Composition would leave the safe zone (UI.md §5.3, with hysteresis). | Mirrors the layout; the anchor moves to the matching corner (§1). Lua must use the new anchor from the next frame where the page has painted (same 2-frame rule as content changes). |
| `hide` | — | After Lua has faded the sprite to alpha 0. | Clears the composition and stops every page timer (inspect delay, hold). Page is idle. |

`prompt` and `list` carry the **full state** of the composition: a missing `flipX`, `flipY` or `disabled` means `false` (Lua may send `flag or nil`). `config` is the only partial message.

Back row (`back = true`): the page shows `option.label` (upstream `go_back` locale, already translated); if it is empty it uses `config.texts.goBack`.

### Repaint rule (no stale content)
After any message that changes content (`prompt`, `list`, `flip`, `hide`, `glyph`), Lua keeps the sprite at alpha 0 (or keeps the old alpha fade running) for **2 frames** before raising alpha. `select`, `holdStart`, `holdStop`, `press`, `disabled` are animations of what is already on screen and need no wait.

## 3. Glyph ids

| id | Rendering |
|---|---|
| `kb:<TEXT>` | Text cap. 1 character (`kb:E`, `kb:7`) → round cap; 2+ characters (`kb:F10`, `kb:ALT`) → pill. |
| `kb:enter`, `kb:space`, `kb:backspace`, `kb:shift`, `kb:ctrl`, `kb:alt`, `kb:tab` | Pill; the text is `glyphText` / `text` sent by Lua (translated: `ENTRÉE`, `ESPACE`…). If no text is sent, the page shows the short English name. |
| `kb:up`, `kb:down`, `kb:left`, `kb:right` | Arrow glyph in a round cap. |
| `mouse:left`, `mouse:right`, `mouse:middle`, `mouse:wheel` | Mouse glyph in a round cap. |
| `pad:dpad-up`, `pad:dpad-down`, `pad:dpad-left`, `pad:dpad-right` | Neutral D-pad (active branch filled). Default interact = `pad:dpad-right`. |
| `pad:face-south`, `pad:face-east`, `pad:face-west`, `pad:face-north` | Neutral 4-dot diamond (active dot filled and larger). |
| `pad:bumper-l`, `pad:bumper-r`, `pad:trigger-l`, `pad:trigger-r` | Neutral shoulder shapes with L / R. |
| `pad:stick-l`, `pad:stick-r`, `pad:stick-l-press`, `pad:stick-r-press` | Circle with L / R (press = filled centre dot). |
| `pad:menu`, `pad:view` | Three lines / two offset rectangles. |
| `raw:<text>` or any unknown id | Pill with the given text (never empty: falls back to `?`). |

Lua mapping hint: `GetControlInstructionalButton(0, hash, true)` returns `t_<TEXT>` (→ `kb:<TEXT>`) or `b_<code>` (→ table of named keys / mouse / pad ids; unknown → `raw:` with the best text available).

## 4. Layout facts Lua relies on

- **Prompt**: key cap centre = anchor.
- **List, normal**: the node of the **first visible row** sits on the anchor; rows go down, 32 px pitch (logical, ×`r` physical). The key cap slides to the selected row.
- **List, `flipY`**: **reversed order**: the node of the **first visible row** sits on the anchor and the list goes **up** (option i at `-(i - start) × 32 px`), so the key cap never jumps when the list opens above the anchor. Lua inverts up / down while `flipY` is set (`input.moveVisual`): screen-down moves towards the first option.
- **`flipX`**: label and badges are on the left of the rail/key, right-aligned.
- Visible rows: max 5; the window keeps one row of context above / below the selection (UI.md §2.6).
- The page never moves the anchor for any other reason. Composition extents for "points under the composition" dimming (UI.md §8) can be approximated by Lua as: prompt = `[anchor.x - 20, anchor.x + 430] × [anchor.y - 20, anchor.y + 20]`, list = same width × `rows*32 + 24` (logical px × u, mirrored when flipped).

## 5. Page → Lua (optional, nothing depends on it)

The page never needs to talk back: Lua works with fixed waits only. Two **optional** notifications exist, sent with `fetch('https://ox_target/<name>', { method: 'POST', body: JSON })` (resource name taken from the page URL host). Whether a DUI page may call a NUI callback under `nui_callback_strict_mode 'true'` is **[à vérifier en jeu]**; if the fetch is blocked or fails, the page ignores it silently.

| Callback | Payload | When | Lua use |
|---|---|---|---|
| `proximityReady` | `{ fonts: boolean }` | Once: fonts + glyph masks loaded (or 2 s fallback timer elapsed, `fonts: false`) **and** first `config` received. | If it arrives, enable prompts. Otherwise Lua enables prompts 1500 ms after `IsDuiAvailable` returns true (UI.md §2.10: never a prompt without its font; 5 s without availability → native fallback). |
| `proximityLayout` | `{ width: number }` | When the measured width of the composition right of the anchor changes (logical px, halo included). | flipX threshold: `dui.layoutWidth`, reset on each `prompt` / `list` / `glyph`; until it arrives Lua uses the estimate `draw.compositionWidth` (capped at 450). |
| `proximityPainted` | `{ seq: number }` | Only when `config.ack === true`: after 2 `requestAnimationFrame` following a content message that carried `seq`. | Raise alpha as soon as the ack arrives instead of the fixed 2 frames. Lua sets `seq` (integer) on content messages when it uses acks; otherwise omit both. |

Lua must answer each callback with `cb(1)` (or `cb({})`).

## 6. Assets Lua loads directly

| Asset | Path (inside the resource) | How |
|---|---|---|
| Far dot | `web/prompt/sprites/dot_64.png` (64 × 64, halo baked in, centre = pixel 32,32) | `local txd = CreateRuntimeTxd('ox_target_prox')` ; `CreateRuntimeTextureFromImage(txd, 'dot', 'web/prompt/sprites/dot_64.png')` ; `DrawSprite('ox_target_prox', 'dot', 0, 0, 10*u*k/screenW, 10*u*k/screenH, ...)` where `k = 64/36` because the visible ring (Ø 10 at 1080p) occupies the centre 36 px of the 64 px image (rest = halo + transparent margin). |
| List node look-alike | same dot | — |
| Native fallback key cap | `web/prompt/sprites/keycap_fallback.png` (64 × 64, empty round cap, ring Ø 52 inside, centred) | Same `CreateRuntimeTextureFromImage`; the key text is drawn with native text (UI.md §2.10). |

## 7. Versioning
Contract version **1**. The page exposes it as `document.documentElement.dataset.contract = "1"`.
