# Changelog

Based on [ox_target 1.18.1](https://github.com/overextended/ox_target/releases/tag/v1.18.1). Versions below are those of this fork.

## 1.2.0

- F for your scripts: an option with `secondary = true` goes on its own line, pressed with F; several of them open their own list.
- README: the F key, with a picture.

## 1.1.0

- Vehicle doors: F gets in on the seat behind the door you look at, shown as a second line under the prompt. Setting `ox_target:enterSeat` (on by default).
- Vehicle prompts: short labels (Door, Hood, Trunk) and matching icons, with a car door icon drawn for this fork.

## 1.0.1

- Faster: about half the client time with a list open (0.18 to 0.09 ms on our test server).
- Gamepad: the default button was refused by the game (D-pad right).
- A prompt no longer jumps to the bottom of the screen when its entity is deleted.

## 1.0.0

First release.

- Proximity prompts for every ox_target option: dot, prompt, list of choices, hold gauge.
- Keyboard and gamepad, with the key each player has bound.
- Colours of the prompts, applied without a restart.
- Classic ALT targeting available (`ox_target:mode`).
