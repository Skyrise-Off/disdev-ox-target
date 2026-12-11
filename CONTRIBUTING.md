# Contributing

Thanks for helping. Small and focused changes are the easiest to accept.

- **Bug:** open an issue with the steps, your server build and your ox_lib version.
- **Feature:** open an issue first, so we can agree on it before you write code.
- **Question:** our [Discord](https://discord.gg/DrSNm7w7tP) is faster.

## Rules for a pull request

1. Stay compatible: exports, options, events and settings of ox_target must not change.
2. The code of this fork lives in `client/proximity`, `server/center.lua` and `web/prompt`. Touch the original files as little as possible.
3. Nothing heavy every frame: no scan, no message to the page.
4. The interface runs in Chromium 103, the version FiveM uses.
5. Say what you tested in game, and how.

Bugs that also happen with the original ox_target belong [upstream](https://github.com/overextended/ox_target).
