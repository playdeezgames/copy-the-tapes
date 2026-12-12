# VHS Bootlegger of SPLORR!!

(Repo `copy-the-tapes`; the game was called Copy the Tapes until December 11, 2026.)

A copy room, a VHS copier, a master tape and a shelf of blanks. Rewind the master, copy it onto a
blank, rewind the copy, fold a sleeve, sleeve the copy, fold a little box, fill it with 16, close it, tape
it and put it on the belt. Then again. Boxes fill orders, orders pay, and the order desk sells supplies
(on account when a pile is out and the cash is short), cleaning tapes for dirty heads, new masters as the
old ones wear out, and upgrades: better-paying copies, a faster copier, more decks, a rewinder, helpers
and a back room. In first-person wireframe 3D, like Load the Truck.

`tools/qa-soak.sh` runs the soak tests that hunt for traps (random play with invariant checks).

A SPLORR!! game by TheGrumpyGameDev, made in Odin (`js_wasm32`, 2D canvas) by an AI agent (Claude Code) at
the author's direction. Font m5x7 by Daniel Linssen (CC0).

```bash
tools/test.sh
tools/build.sh
python3 -m http.server -d build/web 8065
```
