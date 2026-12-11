# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

**VHS Bootlegger of SPLORR!!** (the user's title, December 11, 2026; formerly the working name Copy the Tapes, and the repo keeps that name) is a browser game: a first-person wireframe 3D copy room, facing only the
four cardinal directions (Load the Truck's renderer, look and controls), where the player copies a master VHS
tape onto blanks, rewinds, folds sleeves and little boxes, packs 16 sleeved copies a box and puts each box on
a belt, endlessly. Odin compiled to `js_wasm32`. Started December 11, 2026. Being made into an incremental game for the OpenGame Jam (closes December 18, 2026, 11:59 pm PT); the user adds the features. `DESIGN.md` separates the user's
decisions from provisional choices; record any new rule there with the date.

## Layout

- `game/`: all rules and state (room grid, stations, held item, copier timers, tables, belt, sound queue,
  the bottom-line description of the faced station). No JS, no `core:os`. `game_test.odin` is `#+build !js`
  and includes a scripted player that copies, boxes and ships 16 tapes with real commands.
- `src/web/main.odin` (`#+build js`): the wireframe renderer (from Load the Truck: camera, near-plane
  clipping, back-face culling, painter's order by cell), the stations and items, the HUD, input routing and
  saving; imports `ctt:game` through `-collection:ctt=.`.
- `web/index.html`: the canvas shim (`poly`, `line`, m5x7 text, Web Audio sounds in `SOUNDS`, ordered like
  `game.Sound`), `localStorage` counts (copies made, boxes shipped), key, pointer and gamepad input mapped to
  `game.Command`, footer back links. No LootLocker feedback link yet.

## Build and run

```bash
tools/test.sh
tools/build.sh      # --size for shipping
python3 -m http.server -d build/web 8065
```

OpenGame: `tools/opengame.sh` builds `build/opengame/`, which is the Pages build without the footer. OpenGame's
sandboxed frame can't follow links, and the credits are on the in-game About screen, I on the title (the user's
calls, December 11, 2026).
`opengame.json` points `build` at it. Deploying (`opengame deploy .`) needs the user's yes each time.

The browser pane throttles frames between tool calls; `memory.exports.qa_advance(secs)` steps the game and
draws, `memory.exports.press(cmd)` sends a command (0 forward, 1 back, 2/3 turn, 4/5 sidestep, 6 action), and
`memory.exports.qa_last_tape()` sets up a box one copy from full with the player holding it at the box table.

## External resources

- **Vault:** `/home/yermom/git/bok-of-splorr/splorr` (read `Home.md` first for the standing rules, then
  `Tech/Odin wasm recipe.md`, `Tech/Release standard.md`, `Gotchas.md`). This game's note is
  `Games/Copy the Tapes.md`.

## Release and safety rules (from the vault's `Home.md`)

- Never `git push` or ship unless the user says so ("push" means `git push`; "ship" means itch.io).
- GitHub Pages: the repo is public (https://github.com/playdeezgames/copy-the-tapes) and Pages serves `main`
  `/docs` at https://playdeezgames.github.io/copy-the-tapes/ (since December 11, 2026). To update it, run
  `tools/pages.sh`, commit `docs/`, and push only when the user says push.
- itch.io: no page and no release booked. `tools/ship.sh` (TARGET `thegrumpygamedev/copy-the-tapes:html`)
  and the `shippit.sh` wrapper push only with `--push`, only on the user's "ship", after `ship_today` in
  Coxswain.
