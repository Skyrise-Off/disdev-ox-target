# ox_target — proximity prompts (DisDev fork)

> **Unofficial fork** of [ox_target](https://github.com/overextended/ox_target) by Overextended (MIT), maintained by DisDev in `disdev-ox-target`. Not supported by Overextended: please report bugs **here**, not to them.

> **Beta.** Still being tested in game: keep a copy of your official `ox_target` folder before switching.

**No more ALT.** A small discreet dot sits on the handle, the trunk or the counter; walk closer and it opens into `[E] OPEN`. Press, done. Inspired by recent open-world games.

### Drop-in replacement: nothing to change in your scripts
Same resource name (`ox_target`), same exports, options, events and convars. Resources calling `exports.ox_target` or `exports.qtarget` keep working as is. The classic ALT targeting is still there (mode `both`, default).

### Install
1. Stop the server, delete your `ox_target` folder.
2. Put this release in its place. **The folder must be named `ox_target`.**
3. Start the server. Nothing else to do.

### Convars (client side: use `setr`)
| Convar | Default | Effect |
|---|---|---|
| `ox_target:mode` | `both` | `classic` = upstream ox_target only; `proximity` = prompts only, no ALT key; `both` = prompts, and holding ALT opens the classic targeting. |
| `ox_target:interactKey` | `E` | Default interact key for new players (they can change it in Settings > Key Bindings > FiveM). |
| `ox_target:interactPad` | `LRIGHT_INDEX` | Default gamepad button (D-pad right). |
| `ox_target:promptDistance` | `2.0` | Distance (1–5 m) at which a dot opens into a prompt. |
| `ox_target:dotDistance` | `6.0` | Distance (0–15 m) at which dots appear. `0` = no dots. |
| `ox_target:maxDots` | `8` | Dots per frame (0–16). `ox_target:drawSprite` also caps them. |
| `ox_target:scale` | `1.0` | Size of prompts, lists and dots (0.75–1.5). |
| `ox_target:holdAsPress` | `0` | `1` turns every hold into a simple press (accessibility). |
| `ox_target:alwaysLabel` | `0` | `1` shows the label on « inspect » prompts too. |
| `ox_target:backdrop` | `0` | `1` adds a soft dark plate behind texts (bright scenes). |
| `ox_target:uppercase` | `1` | `0` keeps the original case of labels. |
| `ox_target:accent` | — | Accent colour `#RRGGBB` (selected row, hold gauge). |
| `ox_target:reducedMotion` | `0` | `1` = fades only, no movement. |

Example: `setr ox_target:mode "both"`. Out of range values are clamped (one console warning).

### Optional option fields (ignored safely by the official ox_target)
- `hold = true` (800 ms) or a number of ms (250–3000): the key must be held, a gauge fills the double ring.
- `inspect = true`: magnifier prompt without label (the label stays in the list).

### The only change of meaning
In proximity, `canInteract(entity, distance, coords, name, bone)` receives `coords` = the **anchor** of the interaction (bone, offset, closest point of the zone or of the entity) instead of the point hit by the camera ray, and `distance` = player → anchor. Bone and offset filters are satisfied by construction. With ALT, nothing changes.

### Keys
E (or D-pad right) interacts. With several options the prompt shows `⋮`: press E to open the list, mouse wheel / arrows / D-pad up-down to choose, E to confirm, Backspace / right click / pad « back » to close. While a prompt is focused the fork disables controls 38/51 (E) so scripts listening to E near their markers do not fire twice; elsewhere nothing is disabled. A target zone placed exactly on a marker script: only the ox_target prompt fires.

### Security reminder
`groups`, `items`, `distance` and `canInteract` are **client-side display filters**. Every script must check money, items, permissions and position **on the server**. This fork changes nothing about that.

### Development (not needed to run the resource)
- `tools/prompt-dev/`: preview of the prompt page (`dev.html`), screenshots in Chromium 103 (`node tools/prompt-dev/capture.mjs`) and sprite generation (`node tools/prompt-dev/gen-sprites.mjs`). It lives outside `web/`, so it is never sent to players; `tools/` can be left out of a release.

### Credits and legal
- ox_target © 2022 Overextended, MIT (see `LICENSE`). Proximity modifications © 2026 DisDev, MIT. Details in `NOTICE.md`.
- Not affiliated with or endorsed by Rockstar Games or Take-Two Interactive.
- DisDev — Discord: https://discord.gg/HdTVHwM38r

---

## Français

> **Fork non officiel** d'ox_target (Overextended, MIT), maintenu par DisDev (`disdev-ox-target`). Non supporté par Overextended : signalez les bugs **ici**, pas chez eux.

> **Bêta.** Encore en test en jeu : gardez une copie de votre dossier `ox_target` officiel avant de changer.

**Fini le ALT.** Un petit point discret se pose sur la poignée, le coffre ou le comptoir ; en s'approchant, il s'ouvre en `[E] OUVRIR`. On appuie, c'est fait. Inspiré des jeux en monde ouvert récents.

- **Remplacement direct** : même nom de ressource (`ox_target`), mêmes exports, options, événements et convars. Rien à changer dans vos scripts. Le ciblage ALT reste disponible (mode `both` par défaut).
- **Installation** : serveur arrêté, remplacer le dossier `ox_target` par celui de la release ; **le dossier doit s'appeler `ox_target`**.
- **Convars** : voir le tableau ci-dessus, toujours avec `setr` (lus côté client).
- **Champs facultatifs** `hold` (maintien, 250–3000 ms) et `inspect` (loupe) : ignorés sans risque par l'ox_target officiel.
- **Seul écart de sens** : en proximité, `canInteract` reçoit `coords` = l'ancre de l'interaction (os, décalage, point le plus proche de la zone ou de l'entité) et `distance` = joueur → ancre.
- **Sécurité** : `groups`, `items`, `distance` et `canInteract` ne filtrent que l'affichage côté client ; chaque script vérifie tout côté serveur.
- Fork non officiel, non affilié à Rockstar Games ni à Take-Two Interactive. Crédits : Overextended (ox_target, MIT), DisDev (modifications, MIT) — https://discord.gg/HdTVHwM38r

---

<!-- Upstream README below (unchanged) -->

# ox_target

![](https://img.shields.io/github/downloads/overextended/ox_target/total?logo=github)
![](https://img.shields.io/github/downloads/overextended/ox_target/latest/total?logo=github)
![](https://img.shields.io/github/contributors/overextended/ox_target?logo=github)
![](https://img.shields.io/github/v/release/overextended/ox_target?logo=github) 


A performant and flexible standalone "third-eye" targeting resource, with additional functionality for supported frameworks.

ox_target is the successor to qtarget, which was a mostly-compatible fork of bt-target.
To improve many design flaws, ox_target has been written from scratch and drops support for bt-target/qtarget standards, though partial compatibility is being implemented where possible.


## 📚 Documentation

https://overextended.dev/ox_target

## 💾 Download

https://github.com/overextended/ox_target/releases/latest/download/ox_target.zip

## ✨ Features

- Improved entity and world collision than its predecessor.
- Improved error handling when running external code.
- Menus for nested target options.
- Partial compatibility for qtarget (the thing qb-target is based on, I made the original idiots).
- Registering options no longer overrides existing options.
- Groups and items checking for supported frameworks.
