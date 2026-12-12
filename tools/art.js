// Scripted scenes for tools/make_art.sh (December 12, 2026). Injected into a copy of the OpenGame build
// (build/art), never shipped. The scene is the page's hash. Each scene is staged through the game's QA
// exports, drawn once, and the canvas is written into <pre id="art"> as a PNG data URL for --dump-dom.
//  1 title   2 the copier at work   3 the west wall, carrying copies   4 the helpers at the east wall
//  5 the order desk's catalogue   6 folding at the sleeve table   7 the last tape into a box
//  8 dirty heads and a worn master   9 the banner's scene: the east wall, no helpers, a box filling
(async () => {
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  while (!(memory.exports && memory.exports.qa_advance && fontAdvance.length)) await wait(20);
  const e = memory.exports;
  const scene = parseInt(location.hash.slice(1), 10) || 1;
  const FWD = 0, BACK = 1, LEFT = 2, RIGHT = 3, SLEFT = 4, ACT = 6;
  // Upgrade bits (Upgrade order): everything, and everything but the five helpers.
  const ALL = 0x7fff, NO_HELPERS = ALL & ~((1 << 3) | (1 << 6) | (1 << 8) | (1 << 11) | (1 << 14));
  const COPY = 3, CLEANER = 9; // game.Held
  const press = (...cmds) => { for (const c of cmds) e.press(c); };
  const play = () => { e.qa_reset(); press(ACT); };
  // A shop well along, every upgrade bought and the helpers at work for a while; the player at (3, 3)
  // facing north.
  const busy = (secs) => {
    play();
    e.qa_all();
    e.qa_supplies(180, 160, 30, 9);
    e.qa_cash(2740, 14);
    e.qa_wear(5, 12);
    e.qa_advance(secs);
    press(BACK, BACK);
  };
  // Hand-run: every machine bought but no helpers, the tables staged; the player at (3, 3) facing north.
  const handRun = (ready, sleeved, boxTapes) => {
    play();
    e.qa_own(NO_HELPERS);
    e.qa_supplies(140, 120, 24, 6);
    e.qa_cash(1265, 9);
    e.qa_wear(5, 12);
    e.qa_tables(ready, sleeved, boxTapes);
    e.qa_advance(0.1);
    press(BACK, BACK);
  };
  switch (scene) {
    case 1: e.qa_reset(); break;
    case 2: busy(83); break;
    case 3: handRun(5, 6, -1); e.qa_hold(COPY, 3); press(LEFT); break;
    case 4: busy(90); press(RIGHT); break;
    case 5: play(); e.qa_cash(415, 4); e.qa_fold(0, 3, 0); press(SLEFT, ACT, BACK, BACK, BACK, BACK); break;
    case 6: play(); e.qa_own(NO_HELPERS); e.qa_tables(4, 3, -1); e.qa_fold(0, 1, 0); break;
    case 7: play(); e.qa_fold(1, 3, 15); e.qa_last_tape(); break;
    case 8: handRun(0, 0, -1); e.qa_wear(24, 40); e.qa_hold(CLEANER, 2); break;
    case 9: handRun(5, 6, 12); press(RIGHT); break;
  }
  e.qa_advance(0.05);
  const pre = document.createElement("pre");
  pre.id = "art";
  pre.textContent = cv.toDataURL("image/png");
  document.body.appendChild(pre);
})();
