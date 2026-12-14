# VHS Bootlegger of SPLORR!!: design record

## The user's decisions (December 11, 2026)

- "we are going to be making a game about copying vhs tapes in the same visual style as load the truck, drive
  the truck, boxes in boxes."
- Cardboard sleeves only: "we aren't going to do clamshell cases."
- A little box holds tapes "1 high, 2 wide, and 8 deep, to roughly give us a 8x8x8 inch little box" (16).
- "put the master tape into one side of the copier, a blank tape into the other side of the copier, and press
  the copy button. to start the copy. the master tape has to be rewound, which is a different button on the
  tape copier." Controlled like Load the Truck. "the copy itself should take some time, after which the
  copied tape needs to be rewound as well." Sleeves "come flat, and have to be folded into shape. once the
  tape is sleeved, it can be put into a little box, then put onto a conveyor belt to go elsewhere (i.e. to
  boxes-in-boxes)".
- "each tape has its own rewind button."
- Picked from offered choices: work while it copies; folding a sleeve takes several presses; little boxes
  come flat and are folded; endless (no rounds, no results card); a full box gets flaps closed and taped before
  the belt; little boxes are folded at their own table.
- "Start building."

## First playable (December 11, 2026; provisional choices, confirm with the user)

- "Copy the Tapes" is a working name.
- Load the Truck's controls: W/S or Up/Down walk, Q/E or Left/Right turn, A/D sidestep, Space/Enter/gamepad A
  uses whatever is faced. One thing carried at a time. Its renderer and palette, with the camera a little
  further back (0.7 of a cell) and pitched down 25 degrees so tables and the copier's front read.
- The room is 7 by 6 cells. North wall: the master's shelf, then the copier's three units (master deck, COPY,
  copy deck). West wall: blank tapes, flat sleeves, the sleeve table. East wall: flat boxes, the box table, the
  belt, which runs out through a hole in the wall.
- The master starts on its shelf, played to the end. A deck with a tape at its end rewinds when pressed (its
  own REWIND button, lit while it runs); a rewound tape comes out when pressed. A copy can only leave the deck
  rewound. Nothing in a deck moves while it copies.
- COPY needs the master in and rewound and a blank in the copy deck. A copy takes 30 seconds, a rewind 6;
  both decks can rewind at once.
- Sleeves fold in 3 presses at the sleeve table; a rewound copy goes into the folded sleeve there, and the
  sleeved copy is picked up. Little boxes fold in 3 presses at the box table, take 16 sleeved copies standing
  2 wide and 8 deep, then a press closes the flaps and a press tapes it. The taped box goes on the belt and
  rides out in 3 seconds. Folding and taping need empty hands.
- Every pile is endless and anything picked up can be put back where it came from, so nothing gets stuck.
- Colours: room green, copier and belt cyan, cardboard amber (as in the other box games), blanks and copies
  magenta, the master orange; the faced station white.
- HUD: tapes in the box, boxes shipped, time; the copier's state; what is held; the bottom line names the
  faced station and what pressing does, or the last message.
- Copies made and boxes shipped are kept in `localStorage`; the room itself starts fresh each visit.
- Sounds: step, bump, pick, drop, deck clunk, button, rewound, copied chime, fold, tape, belt.

## The user's findings

- December 11, 2026: "the outgoing conveyor belt looks jank". It was a flat sheet with no frame or legs, and
  through a hole the full width of its cell the belt could be seen carrying on into empty space. Fixed the
  same day: a framed conveyor on four legs with rollers, through a hole just big enough for it and a box,
  into a short dark tunnel with a strip curtain; the riding box is cut at the wall so each half is drawn in
  its own pass. Also fixed then: with the player's back to a wall the camera (0.7 of a cell back) stood
  outside the room and the wall blacked out the view; walls are now drawn only from inside the room.
- December 11, 2026: "the folding of the sleeves and the folding of the box both look jank". The stages were
  loose outlines that jumped from one picture to the next, and at 320 by 200 a sleeve on its table was a few
  pixels tall. Fixed the same day:
  - Folds are hinged panels whose angles ease a quarter second a press, drawn far to near.
  - A sleeve folds from a flat blank (front, spine, back, glue flap, an end flap): fold 1 lifts the glue
    flap on the near edge, fold 2 stands the spine and front up at the back, fold 3 lays the front over the
    top and lifts the end flap.
  - A little box comes knocked down (two walls' width by wall height plus top flaps): fold 1 stands it on
    its edge, fold 2 squares it into a tube with its bottom flaps tucked under, fold 3 opens the top flaps
    out. Closing folds the end flaps in, then the long flaps over them; the pile of flat boxes matches.
  - Facing the sleeve table or the box table the camera leans in over it (eased, a quarter second): for
    the sleeve forward past the cell centre and looking down 37 degrees, for the taller box a gentler lean.

## OpenGame Jam polish (December 11, 2026)

- The user asked to get the game finished and polished for the OpenGame Jam, which closes December 18, 2026
  at 11:59 pm PT. The plan is in the vault note.
- Title card, the jam plan's first step: a goal line ("Fill a box with 16 copies, tape it, put it on the
  belt.") and a mouse line (click the sides to turn, the top to walk, the bottom to use). Any key, click or
  button now starts the game, without also counting as a move; before, only the action key did. Provisional.
- The user's answers, December 11, 2026:
  - Title: "VHS Bootlegger of SPLORR!!", replacing the working name.
  - LICENSE: "None for now".
  - Depth: "we will be adding things over the next few days to make it an incremental game". The user directs
    what is added.
  - Audio: "Simple music loop". Built the same day in `web/index.html`: 8 bars of Am F C G Am F G E at
    112 bpm, with triangle bass, a quiet square arpeggio, a triangle lead and a noise hat, scheduled ahead in
    Web Audio. M turns it on and off, and the setting is saved under `copy-the-tapes-music`. The tune and the
    mix are provisional.
- The title card now reads VHS BOOTLEGGER OF SPLORR!! and lists "M: music on/off". The localStorage keys keep
  their `copy-the-tapes-` names so saved counts carry over.

- Footer: an opengame.io link to the user's profile (https://opengame.io/@thegrumpygamedev), between itch.io and more games (the user, December 11, 2026).
- OpenGame releases leave out the footer's links line (itch.io, opengame.io, more games). The user said
  "lets take out the footer links for opengame releases" (December 11, 2026). `tools/opengame.sh` makes that
  build; the credits and the AI-agent line stay. Pages keeps the links.
- About screen (the user: "the other text outside of the game seems like a good candidate for an about
  screen", December 11, 2026). Open it from the title with I, or by clicking the title's bottom strip
  ("About: press I or click here"). It shows the title, author, the AI-agent line, the font credit, a Web Audio
  note and the saved counts; Space, a click or any game key goes back to the title. The remote has no button
  for it. The OpenGame build (`tools/opengame.sh`) now drops the whole footer; Pages keeps it, because of the
  back-links rule.


## Incremental game (December 11, 2026)

The user: "vhs bootlegger needs work to turn it into an incremental game". Answers picked from offered choices:

- Currency: "Orders to fill". Buyers place orders (N boxes of a title); filling one pays out and unlocks the
  next tier.
- First upgrades: faster copier, more copy decks, a rewinder machine, hired helpers (all four offered).
- Automation: "Automate gradually". Upgrades take chores off the player one by one until the shop runs itself.
- Room: "Room grows". Buying more space knocks out a wall and adds cells for new stations.

The agent's proposed build is in the vault note (Games/Copy the Tapes.md), not approved yet.

### Built (December 11, 2026; the user said "Yes, build it"; numbers provisional)

- **Layout.** The copier moved one cell west to make room for four decks: master's shelf in the north-west
  corner (reached from the cell south of it), master deck, COPY, copy decks 1 to 4. West wall: blanks, flat
  sleeves, sleeve table, the order desk. East wall: flat boxes, box table, belt, the rewinder once bought.
- **Orders.** One at a time. Order k (from 1) wants 1 + (k - 1) / 3 boxes and pays 100 + 50 (k - 1) a box
  (superseded December 12, 2026: a box pays $100 plus what Better copies adds; see Money sinks).
  Every box off the belt counts; a filled order pays, with a chime. Endless, as before.
- **The order desk.** Pressing opens the catalogue: Up/Down choose, Space buys (or Leave), turning or
  sidestepping leaves. Locked lines say how many orders unlock them; a level is listed once the one before it
  is owned.
- **Catalogue** (price, orders filled to unlock): Faster copier I $60 (0), Second copy deck $90 (0),
  Rewinder $120 (2), Sleeve folder $150 (2), Faster copier II $200 (2), Third copy deck $300 (4), Box folder
  $300 (4), Rewinder 2 tapes $250 (4), Packer $500 (6), Faster copier III $600 (6), Fourth copy deck $600 (6),
  Sleever $900 (8), Rewinder 4 tapes $700 (8), The back room $1200 (8), Copier operator $1500 (10).
  Copier levels: copy 30, 24, 18, 12 s; rewind 6, 4, 3, 2 s.
- **Decks.** One COPY records every deck holding a blank. Decks with copies sit it out.
- **Rewinder.** With room in it, pressing a deck whose copy is at its end takes the copy out unrewound, and
  the deck is free at once; the rewinder rewinds it and hands back a rewound copy. When it is full, the deck
  rewinds the copy in place as before.
- **Helpers** (a hollow lilac figure each, beside its station; one action every 0.75 s; never touch what the
  player holds): sleeve folder (keeps a folded sleeve on the table), box folder (keeps an open box), packer
  (closes, tapes and belts a full box), sleever (takes a rewound copy from a deck or the rewinder, sleeves it,
  puts it in the box), copier operator (clears wound copies to the rewinder or rewinds them, loads blanks,
  rewinds the master, presses COPY once no deck is empty; works both copiers).
- **The back room.** The south wall is knocked out and four rows added. A second copier stands on the new
  south wall facing north, with its own master (it stays in its deck), and a second blanks shelf.
- **Saving.** The whole shop (the Game struct's bytes) in localStorage under `copy-the-tapes-shop`, every
  second of play and on the remote's Back; `SAVE_VERSION` guards against an old layout. The title says
  "continue" when there is a shop to go back to. Back on a remote now returns to the title without resetting.
- HUD: the box, the order (shipped of wanted, and its pay), cash, the copier's state, what is held.
- Picked by the agent, to check with the user: one title (no master swapping); nothing happens while the page
  is closed.

### Supplies and the sleeve stack (December 11, 2026; the user's numbers)
- The shop starts with 24 blank tapes, 20 flat sleeves and 10 flat boxes. Taking one from a pile uses it up;
  putting one back returns it. An empty pile says to buy more at the order desk.
- The catalogue's first three lines restock, always available: 12 blank tapes $6, 20 flat sleeves $5, 10 flat
  boxes $5. The blurb line shows how many you have.
- The sleeve table holds a stack of folded sleeves (up to 8, the agent's pick) beside one working spot. Sleeves
  are folded one at a time in the working spot; each one finished joins the stack. A rewound copy brought to the
  table goes into a sleeve off the stack, in the working spot, to be picked up.
- Helpers use the same supplies: the operator loads blanks, the folders take flat sleeves and boxes, and they
  stop when a pile is out. The sleever sleeves copies off the stack straight into the box.
- `SAVE_VERSION` 3: the supply fields are appended to `Game`, so a version 2 save reads into the front of it
  (a folded sleeve in it becomes one on the stack) and gets the starting supplies.

### Carrying several tapes; the sleeved stack (December 11, 2026; the user's request)
- Blank tapes, copies, unrewound copies and sleeved copies stack in the hands, one kind at a time, up to 4 (the
  agent's pick: one for each copy deck). Everything else is carried one at a time. The HUD shows the count.
- Blanks: no more than there are copy decks, across both copiers, so one deck means one blank (the user,
  December 11, 2026: "it does not make sense to pick up more blank tapes than i have copiers"); still 4 at most.
- Each press moves one tape, except picking up: at a pile (or the sleeved stack), empty hands take as many as
  they can carry, and holding that kind, each press puts one back (the user's pick, December 11, 2026; the first
  rule, take another while there is room, left the user holding blanks with no way to put them down).
- The sleeve table has three places: folded sleeves (up to 8) and sleeved copies (up to 8) stacked at the back,
  and the working spot in front where a flat sleeve is folded. A copy brought to the table goes into a folded
  sleeve and onto the sleeved stack, as long as a folded sleeve is there.
- `SAVE_VERSION` 4 appends `held_n` and `sleeved_n`; version 2 and 3 saves carry over (a sleeved copy in the
  working spot joins the sleeved stack).

### Money sinks (December 12, 2026; the user's three ideas, the agent's numbers)
- The user: "i think we need to pay to get a better payout for a box ... i like the head cleaning idea ... the
  master tape will wear out after a particular number of times copied. new master tapes should cost an
  accelerating amount." Their picks: pay goes up only when bought; a dirty deck refuses to copy; a master wears
  per COPY press; a new master arrives on the shelf and the player swaps it.
- **Pay.** A box pays a flat $100, whatever the order. **Better copies** at the order desk, repeatable, adds $25
  a box per level; it costs $150, then 8/5 of the last each time ($240, $384, $614 ...).
- **Dirty heads.** A copy deck records 24 copies, then its heads are dirty: a red lamp lights by its window,
  it takes no blank, and COPY leaves it out ("The heads are dirty. Run a cleaning tape."). **Cleaning tapes**
  are a supply, 3 for $6, none to start, on a shelf on the south wall at (2, 5), by the order desk
  (free-standing once the back room opens). Every wall cell is taken, and (0, 1) and (6, 1) are the only ways to
  the master's shelf and the fourth copy deck; the soak test found the shelf walling in each in turn. One loaded into a dirty deck runs 5 s and is used up; a clean deck refuses
  one. The copier operator does not clean and loads no blank into a dirty deck: cleaning stays the player's.
- **Master wear.** A master lasts 40 COPY presses, however many decks record; then COPY refuses ("The master is
  worn out. Buy a new one at the order desk.") and the master deck's lamp lights. **New master tape** costs $50,
  then 3/2 of the last ($75, $112, $168 ...), and goes on the master's shelf, so it can't be bought while one
  waits there, nor while the player holds a master (the soak test: the held one then had nowhere to go). A worn master taken to the shelf is thrown out, and the new one comes into the hands. The back
  room's master, which otherwise stays in its deck, comes out when worn.
- `SAVE_VERSION` 5 appends the new fields; a version 4 save carries over with clean decks, unworn masters and
  Better copies at 0 (and its pay drops to $100 a box).

### Soak test (December 12, 2026; the user asked for an automated QA pass for traps and soft locks)
- `tools/qa-soak.sh` runs `game/qa_soak_test.odin` (skipped by `tools/test.sh`): random play through real
  commands (walk to a random station and press, shop a random catalogue line, wait), half the runs starting
  rich and well along to reach the upgrades. After every step it checks invariants, and now and then whether
  the hands can still be emptied, setting things down a little at a time; a trap that empties only in a
  helper's timing window is counted apart. It also checks the first purchases after order 1 against the
  supplies order 2 needs, and what each new master costs against what it earns.
- Fixed from it: buying a master while holding one; the cleaning shelf walling in the master's shelf and then
  the fourth copy deck.
- Fixed after the jam-readiness critique (December 12, 2026; the user: "Yes, start" on the second-deck trap,
  "and fix the operator trap"):
  - **On account.** When a supply pile is out, the hands hold none of it and the cash won't cover a restock,
    the order desk sells it anyway and the cash goes below zero (the HUD shows OWE in red); orders pay it off.
    A new master goes on account the same way when no master that can still copy is anywhere. Upgrades and
    Better copies still need the cash in hand. This closes the trap where buying the second copy deck after
    order 1 left $10, short of order 2's sleeves, and any other broke-and-out dead end.
  - **Helpers yield.** While the player carries copies (rewound or not), the operator loads no empty deck and
    puts no copy in the rewinder; while the player carries sleeved copies, the sleever parks none on the
    sleeved stack. So the spots the player took them from stay free.
  - **The rewinder takes a rewound copy back** into a free slot, one a press; empty hands take every rewound
    copy they can carry from it (the piles' rule).
  - Soak with the operator in every run (`-define:SOAK_OPERATOR=true`): 400 runs, 0 traps; with the operator's
    yield switched off, 336.
- Still open, for the user: masters at 3/2 each eventually cost more than they earn (from the 11th, with 4 decks
  and Better copies 5); with credit the run no longer stops, but the debt then grows.

## Page art (December 12, 2026)

`tools/make_art.sh` makes the OpenGame page art in `assets/opengame/`: `banner.png` (1920x1080) and eight
gallery shots (`shot-1` to `shot-8`, 1920x1080, the game at 5x on the page's background). It builds the
OpenGame build, injects `tools/art.js` into a copy under `build/art` (never shipped), and has headless Chrome
draw each scene, staged through the QA exports (`qa_own`, `qa_tables` and `qa_hold` were added for it).
`tools/make_art.py` frames the shots and sets the banner's title and tagline in m5x7. The scenes: carrying
copies past the west wall's tables, the copier at work, folding at the sleeve table, the last tape into a box,
the helpers at the east wall, dirty heads with a cleaning tape in hand, the order desk's catalogue, the title.
The banner is the east wall without helpers, cut below the HUD. Nothing is uploaded without the user's yes.

## OpenGame preview checks (December 12, 2026)

Played the private preview in Chrome. It runs, and mouse walk, turn and use work. Two findings:

- **Dead margins (fixed).** OpenGame's frame is 1144x644 on a wide window; the canvas is a whole-number zoom
  (3x, 960x600), so 92 pixels a side were margin of the game's own colour where clicks did nothing. A player
  clicking "the sides" to turn hit them. The page now listens for clicks everywhere (links, buttons and the
  footer excepted) and counts a margin as the canvas's nearest edge.
- **Saves in the preview.** The private preview runs on a new `p-` origin each load, so localStorage cannot
  carry a save across reloads there. The published game has one origin; check saves after publishing.

OpenGame's 3440x1440 size could not be tried on this screen; the frame is the site's own (1144x644 at 2560
wide), so the game sees the same frame at every wide size.

## Master economy QA (December 13, 2026)

The user asked for a QA round on whether master prices outgrow earnings. `soak_master_economy` in
`game/qa_soak_test.odin` (run by `tools/qa-soak.sh`) plays the money forward one master's life at a time with
the game's own prices: 40 COPY presses on every deck of a line become boxes at `box_pay`; supplies and
cleaning tapes are paid at catalogue prices; after each life the player buys every unlocked upgrade the
cash covers, then Better copies while the next master's price stays covered, then the new master.

Findings, numbers unchanged:
- **Prices outgrow earnings at the 8th master.** A life earns about $600 to $700 on three decks ($860 at most
  on four, before Better copies); the 8th master costs $850 and each next one 3/2 of that (1,275, 1,912,
  2,868, ...). From there every master costs more than its life earns, about 2 hours of machine time in
  (walking not counted). Better copies cannot catch up: it adds $25 a box a level while its price grows 8/5.
- **No hard trap:** a worn master is sold on account, so copying never stops, but the debt then grows without
  end and no upgrade or Better copies can be bought again.
- **32-bit overflow on the web build:** `int` is 32 bits on `js_wasm32`. In the model the debt passes
  -2.1 billion near the 41st master and `master_price`'s `p * 3 / 2` wraps negative near the 42nd. Far off
  (10+ hours of machine time), but any cap on the master price removes it.
- Leaderboard and achievements: skipped for now (the user, December 13, 2026).

**Fix (the user, December 13, 2026, "Yes, cap at $400"):** `MASTER_PRICE_MAX :: 400`; `master_price` climbs by
3/2 and stops there (50, 75, 112, 168, 252, 378, then 400 for good), so it never overflows. Test
`master_price_capped`. Rerun: no master in 60 lives costs more than its life earns; Better copies reaches 13
and a life earns about $4,100 by the 59th.

## Playthrough (December 14, 2026)

At the user's request ("do a good playthrough for me ... make some notes"), standing in for their own play
to about order 5. Two parts:

**A scripted player** (`soak_playthrough` in `game/qa_play_test.odin`, run by `tools/qa-play.sh`): every move
a real command at a human pace (`-define:PLAY_PACE_MS`, 300 brisk, 600 relaxed), picking its next job from
what it sees: keep the copier fed, fold sleeves and boxes while it copies, buy upgrades in a sensible order
(second deck, faster copier, rewinder, sleeve folder, ...), restock, clean heads, replace worn masters.
Better copies only once the upgrade list is exhausted, so it never bought any.

| Order | Brisk: reached at | took | Relaxed: reached at | took |
|---|---|---|---|---|
| 1 | 12:55 | 12:55 | 16:01 | 16:01 |
| 2 | 21:39 | 8:43 | 28:11 | 12:09 |
| 3 | 28:12 | 6:33 | 39:23 | 11:11 |
| 4 | 42:19 | 14:07 | 61:18 | 21:55 |
| 5 | 58:00 | 15:40 | 82:58 | 21:39 |
| 8 | 1:57:57 | 22:02 | 2:47:07 | 30:18 |
| 10 | 2:35:26 | 21:11 | | |
| 13 | 3:40:29 | 25:27 | | |
| 16 | 5:03:04 | 31:44 | | |
| 20 | 7:08:11 | 31:20 | | |

- No stuck state and not one refusal in either run (about 67,000 presses brisk to order 20).
- Order 1 is the slowest box by far (deliberate). Each order after costs more time as orders want more
  boxes (every three orders) while a box pays the same; an order took 15 minutes around order 5 and 30 by
  order 16.
- Waiting on the copier: 25% of the brisk player's time to order 10, falling to 19% by order 20; the relaxed
  player waited 7%, so the player, not the copier, sets the pace once there are two decks.
- Money: the cash stayed between about $100 and $850 all the way. Masters at the $400 cap came every 35
  minutes or so from order 14; from order 13 to 20 (3.5 hours) it bought two upgrades (Faster copier III,
  Fourth copy deck) and six masters ($2,400). The back room ($1,200) and the operator ($1,500) were not
  reached by order 20.
- Upgrades bought, brisk: second deck (after order 1), faster copier I (2), rewinder (4), sleeve folder (5),
  faster copier II (6), third deck (8), box folder (9), rewinder 2 (10), packer (13), faster copier III (17),
  fourth deck (19).

**By hand in the browser** (the current build, keyboard only, one full tape from master to box, then the
catalogue at order 5's cash): the facing line explains every station ("Master's shelf: the master, 40 copies
left in it.", "Copy deck: empty. Clean for 23 more."); refusals say what to do ("The master is still
rewinding."); the catalogue shows prices, locked items as "after N orders", and a one-line blurb ("A box pays
$125, not $100."). Notes:
- Wording: "Sleeve table: 1 sleeves ready, 0 sleeved copies." (plural with 1).
- The box table's facing line sits across the table's bottom edge, a little hard to read.
- The cleaning tapes' shelf stands in the south walkway, so the walk from the box side to the order desk goes
  round it (on purpose: the only free wall cell, December 12, 2026).
- The first screen shows the copier; nothing says to start at the master's shelf, but the title's
  "Copy the master. Rewind. ..." and the facing lines get a player there.

**Nits fixed (the user, December 14, 2026, "fix the nits"):** counts take the singular with one (`counted` in
`game/game.odin`: "1 sleeve ready, 1 sleeved copy", "1 copy left in it", "0 of 1 box", the rewinder's "1
slot", and the catalogue's "Order 1: 0 of 1 box shipped"; test `counts_take_the_singular`), and the play
view's bottom line (messages and facing lines) is drawn on a dark backing (`backed_line` in
`src/web/main.odin`), so the box table's edge no longer runs through it. Checked in the browser.

## Sleeve table draw order (December 14, 2026)

The user, at the COPY button looking south: the sleeved copies were drawn over the folded sleeves. Cells are
painted far to near, but the sleeve table's three groups (folded sleeves to the north, sleeved copies to the
south, the working spot at the front) were painted in a fixed order, so from the north the farther sleeved
stack covered the nearer folded one. They are now sorted by distance from the camera each frame
(`draw_cell`, `.Sleeve_Table`, in `src/web/main.odin`). Checked in the browser from the COPY button (north)
and from the south end: the nearer stack is drawn in front from both. No other station holds groups side by
side.
