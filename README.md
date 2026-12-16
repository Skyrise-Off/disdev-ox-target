<div align="center">

<img src="docs/media/banner.png" alt="disdev-ox-target: walk up, press E, no more ALT" width="100%">

<br>

[![Release](https://img.shields.io/github/v/release/Skyrise-Off/disdev-ox-target?style=for-the-badge&color=7C3AED&label=release)](https://github.com/Skyrise-Off/disdev-ox-target/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Skyrise-Off/disdev-ox-target/total?style=for-the-badge&color=7C3AED)](https://github.com/Skyrise-Off/disdev-ox-target/releases)
[![License](https://img.shields.io/badge/license-MIT-7C3AED?style=for-the-badge)](LICENSE)
[![Discord](https://img.shields.io/badge/Discord-join%20us-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/DrSNm7w7tP)
[![Patreon](https://img.shields.io/badge/Patreon-support-F96854?style=for-the-badge&logo=patreon&logoColor=white)](https://www.patreon.com/disdevoff)

**Proximity prompts for ox_target. Walk up, press E, done.**

[Download](https://github.com/Skyrise-Off/disdev-ox-target/releases/latest) · [Install](#install) · [Settings](#settings) · [Discord](https://discord.gg/DrSNm7w7tP) · [Français](README.fr.md)

</div>

> [!NOTE]
> Unofficial fork of [ox_target](https://github.com/overextended/ox_target) by Overextended (MIT). Please report problems here, not to Overextended.

## What it does

ox_target asks players to hold ALT and aim at things. This version shows what they can do as they walk up: a small dot from a distance, then the key and the action up close.

<div align="center">
<img src="docs/media/demo.png" alt="A dot, then a prompt, a list of choices and a hold gauge" width="720">
<br><sub>Preview of the interface</sub>
</div>

- **Drop-in replacement.** Same resource name, exports, options and events. Your scripts keep working without a single change, qtarget ones included.
- **Every target type.** Doors, vehicles, peds, players, objects and zones.
- **Several choices, one key.** A clean list opens with E; scroll to choose.
- **A second key: F.** At a car door, F gets in on that seat. Your scripts can put any action on F too.
- **Your colours.** Four settings, applied live.
- **Keyboard and gamepad.** The prompt shows the key each player has bound.
- **Light.** Nothing is drawn when there is nothing around.
- **ALT when you want it.** One setting brings the classic eye back.

<div align="center">
<img src="docs/media/second-key.png" alt="E opens the door, F gets in. E opens the safe, F drills it" width="720">
<br><sub>E for the main action, F for a second one</sub>
</div>

## Install

1. [Download `ox_target.zip`](https://github.com/Skyrise-Off/disdev-ox-target/releases/latest).
2. Stop your server and replace your `ox_target` folder. **The folder must be named `ox_target`.**
3. Start your server.

Requires [ox_lib](https://github.com/overextended/ox_lib) 3.30.0 or newer, like the original. Keep a copy of your old folder if you want to switch back.

## Settings

Everything works out of the box. To change something, add a line to `server.cfg`, before `ensure ox_target`:

```cfg
setr ox_target:mode "both"
setr ox_target:color "#FF8A00"
```

### Colours

<div align="center">
<img src="docs/media/colors.png" alt="The same prompt in four colours" width="720">
</div>

| Setting | Default | Changes |
|---|---|---|
| `ox_target:color` | `#FFFFFF` | The dots and the edge of the key |
| `ox_target:accent` | `#A78BFA` | The selected choice and the hold gauge |
| `ox_target:textColor` | `#FFFFFF` | Texts and icons |
| `ox_target:backgroundColor` | `#0C0C12` | The background of the key |

Using DisDev scripts? Pick the colours in game: `/disdev` > Interactions.

### Behaviour

| Setting | Default | Changes |
|---|---|---|
| `ox_target:mode` | `proximity` | `proximity`: prompts only. `both`: prompts and ALT. `classic`: original ox_target |
| `ox_target:interactKey` | `E` | Default key (players can rebind it) |
| `ox_target:interactPad` | `LRIGHT_INDEX` | Default gamepad button (D-pad right) |
| `ox_target:promptDistance` | `2.0` | Distance at which the prompt opens, 1 to 5 m |
| `ox_target:dotDistance` | `6.0` | Distance at which dots appear, 0 to 15 m (`0` = none) |
| `ox_target:maxDots` | `8` | Dots on screen, 0 to 16 |
| `ox_target:enterSeat` | `1` | At a car door, F gets in on that seat. `0` = the game's usual F |

<details>
<summary><b>Display and accessibility</b></summary>

| Setting | Default | Changes |
|---|---|---|
| `ox_target:scale` | `1.0` | Size, 0.75 to 1.5 |
| `ox_target:backdrop` | `0` | `1` = dark plate behind texts |
| `ox_target:uppercase` | `1` | `0` = labels as written |
| `ox_target:alwaysLabel` | `0` | `1` = label shown on inspect prompts |
| `ox_target:holdAsPress` | `0` | `1` = a press replaces every hold |
| `ox_target:reducedMotion` | `0` | `1` = fades only |

</details>

## For developers

Use ox_target as usual: [official documentation](https://overextended.dev/ox_target). Three optional fields are added; the original ox_target ignores them.

```lua
exports.ox_target:addModel(`prop_atm_01`, {
    {
        label = 'Plant the charge',
        icon = 'fa-solid fa-bomb',
        hold = 1500, -- ms the key must be held (true = 800)
        onSelect = function(data) print(data.entity) end,
    },
    {
        label = 'Inspect',
        inspect = true, -- shown as a magnifier
        onSelect = function() end,
    },
})
```

### The F key

Add `secondary = true` to an option and it moves to its own line, pressed with F. With several of them, F opens their list.

```lua
exports.ox_target:addModel(`prop_ld_int_safe_01`, {
    { label = 'Open the safe', icon = 'fa-solid fa-vault', onSelect = openSafe },
    { label = 'Drill', icon = 'fa-solid fa-screwdriver', secondary = true, onSelect = drillSafe },
    { label = 'Blow it up', icon = 'fa-solid fa-bomb', secondary = true, onSelect = blowSafe },
})
```

- F is the player's "Enter vehicle" key (Y on a gamepad), shown with the key they have bound.
- An F option is a simple press: `hold` is ignored on it. Put a progress bar in `onSelect` if the action takes time.
- Only F options on a target? They stay normal E options.
- F options also take the place of "Get in" at a car door.
- With ALT, F options are listed with the others.

<details>
<summary><b>One difference to know</b></summary>

With a prompt, `canInteract(entity, distance, coords, name, bone)` receives the position of the interaction (handle, bone, closest point of a zone) instead of the point the camera looks at, and `distance` is measured from the player to it. With ALT, nothing changes.

</details>

`groups`, `items`, `distance` and `canInteract` only filter what is shown. As with the original, **always check money, items, permissions and position on the server**.

## Help

- **Question or setup help:** open a ticket on our [Discord](https://discord.gg/DrSNm7w7tP).
- **Bug or idea:** [open an issue](https://github.com/Skyrise-Off/disdev-ox-target/issues/new/choose).
- **Want to contribute:** read [CONTRIBUTING.md](CONTRIBUTING.md).

If it is useful to you, a star helps others find it. You can also support our free scripts on [Patreon](https://www.patreon.com/disdevoff): it is optional, and the script stays free for everyone.

## More from DisDev

Free and open source projects from the same team:

- [DisDev IPL](https://github.com/Skyrise-Off/disdev-ipl): every GTA V and GTA Online interior and map state in one free FiveM resource (MIT).
- [DisDev GTA Docs](https://github.com/Skyrise-Off/disdev-gta-docs): documentation for FiveM developers: GTA V game data and FiveM essentials, in 14 languages (CC0).
- [DisDev Item Images](https://github.com/Skyrise-Off/disdev-item-images): free item icons for FiveM inventories (CC0).
- [DisDev GTA5 Minigames](https://github.com/Skyrise-Off/disdev-gta5-minigames): the GTA V minigames (hacking, drilling, safe cracking) for FiveM developers (MIT).

## Credits

- [ox_target](https://github.com/overextended/ox_target) © 2022 Overextended, MIT.
- Proximity prompts © 2026 [DisDev](https://discord.gg/DrSNm7w7tP), MIT.
- Fonts and icons: see [NOTICE.md](NOTICE.md).

<div align="center">
<sub>Not affiliated with or endorsed by Overextended, Rockstar Games or Take-Two Interactive.</sub>
</div>
