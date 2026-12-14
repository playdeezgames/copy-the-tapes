// Rules and state for VHS Bootlegger of SPLORR!! (repo copy-the-tapes). No browser imports: tested natively.
package game

import "core:fmt"

// The copy room is a grid of cells seen from above; x runs east, z runs south. Stations (the copier's
// units, shelves, tables, the belt, the order desk) stand in cells along the walls and block walking. The
// player faces a station and presses the action button; what it does depends on what is in their hands.
GRID_W :: 7
GRID_D :: 6 // the front room
BACK_D :: 4 // rows the back room adds when its wall is knocked out
MAX_D :: GRID_D + BACK_D

START_X :: 3
START_Z :: 3

// Provisional timings (December 11, 2026). The copier upgrades shorten copy and rewind.
COPY_SECONDS :: 30
REWIND_SECONDS :: 6
BELT_SECONDS :: 3

SLEEVE_FOLDS :: 3 // presses to fold a flat sleeve
BOX_FOLDS :: 3 // presses to fold a flat little box
BOX_TAPES :: 16 // 1 high, 2 wide, 8 deep (the user, December 11, 2026)

MAX_DECKS :: 4 // copy decks a copier line can have
LINES :: 2 // the front copier and, with the back room, a second one
MAX_REWIND :: 4 // rewinder slots at most

HELPER_STEP :: 0.75 // seconds a helper takes for one action

// Supplies run out and are bought at the order desk (the user, December 11, 2026): start with 24 blank
// tapes, 20 flat sleeves and 10 flat boxes; restock 12 blanks for $6, 20 sleeves for $5, 10 boxes for $5.
START_BLANKS :: 24
START_SLEEVES :: 20
START_BOXES :: 10
SLEEVES_READY_MAX :: 8 // folded sleeves the sleeve table holds (provisional)
SLEEVED_MAX :: 8 // sleeved copies stacked on the sleeve table (provisional)
// Tapes carry several at a time, one kind at once (the user, December 11, 2026); CARRY_MAX is the agent's
// pick, one for each copy deck.
CARRY_MAX :: 4

// Money sinks (the user, December 12, 2026): pay a box is bought, not earned by order count; copy decks get
// dirty and refuse to copy until a cleaning tape runs through them; a master wears out after so many COPY
// presses and each new one costs more than the last. The numbers are the agent's provisional picks.
BOX_PAY :: 100 // a box pays this before Better copies
QUALITY_PAY :: 25 // each level of Better copies adds this a box
QUALITY_PRICE :: 150 // the first level; each next costs 8/5 of the last
HEAD_COPIES :: 24 // copies a deck records before its heads are dirty
CLEAN_SECONDS :: 5 // a cleaning tape's run
MASTER_PASSES :: 40 // COPY presses a master lasts
MASTER_PRICE :: 50 // the first new master; each next costs 3/2 of the last
// ... up to this (the user, December 13, 2026, after QA found uncapped prices outgrew what a master earns
// at the 8th master and overflowed 32-bit ints near the 42nd).
MASTER_PRICE_MAX :: 400
START_CLEANERS :: 0

Station :: enum u8 {
	None,
	Master_Shelf,
	Master_Deck,
	Copy_Button,
	Copy_Deck,
	Blanks,
	Sleeves,
	Sleeve_Table,
	Flat_Boxes,
	Box_Table,
	Belt,
	Order_Desk, // orders and the catalogue (incremental, December 11, 2026)
	Rewinder,
	Cleaners, // the cleaning tapes' shelf (December 12, 2026)
}

// A station in a cell, with the copier line and deck it belongs to where that matters.
Spot :: struct {
	st:   Station,
	line: int,
	deck: int,
}

Dir :: enum u8 {
	North,
	East,
	South,
	West,
}

DIR_DX := [Dir]int {
	.North = 0,
	.East  = 1,
	.South = 0,
	.West  = -1,
}
DIR_DZ := [Dir]int {
	.North = -1,
	.East  = 0,
	.South = 1,
	.West  = 0,
}

Phase :: enum u8 {
	Title,
	Play,
	About, // credits, opened from the title (the user's idea, December 11, 2026)
}

Command :: enum u8 {
	Forward,
	Back,
	Turn_Left,
	Turn_Right,
	Strafe_Left,
	Strafe_Right,
	Action,
	About, // opens the About screen from the title; nothing in play
}

// What the player carries; one thing at a time.
Held :: enum u8 {
	None,
	Master,
	Blank,
	Copy, // a recorded copy, rewound
	Flat_Sleeve,
	Sleeved, // a copy in its sleeve
	Flat_Box,
	Full_Box, // 16 tapes, flaps closed, taped
	Wound, // a copy at its end, taken out for the rewinder
	Cleaner, // a cleaning tape (December 12, 2026)
}

Deck_Tape :: enum u8 {
	Empty,
	Blank,
	Copy,
	Cleaner, // cleaning the heads; the deck's rewind counts the run down
}

// The sleeve table's working spot. Folded sleeves go onto its stack (sleeves_ready) as they are finished.
Sleeve_State :: enum u8 {
	Empty,
	Flat, // sleeve_folds of SLEEVE_FOLDS done
	Folded, // only in version 2 saves; read back as one ready sleeve
	Sleeved,
}

Box_State :: enum u8 {
	Empty,
	Flat, // box_folds of BOX_FOLDS done
	Open, // box_tapes of BOX_TAPES in
	Closed, // flaps closed
	Taped,
}

// Order matches SOUNDS in web/index.html.
Sound :: enum u8 {
	Step,
	Bump,
	Pick,
	Drop,
	Clunk, // a tape into or out of a deck
	Button,
	Rewound,
	Copied,
	Fold,
	Tape,
	Belt,
	Paid, // an order filled
	Buy, // something bought from the catalogue
}

Deck :: struct {
	tape:      Deck_Tape,
	at_end:    bool,
	rewind:    f32, // seconds left; > 0 while rewinding
	recording: bool, // taking part in the copy that is running
}

// One copier: a master deck, a COPY button and up to MAX_DECKS copy decks.
Line :: struct {
	master_in:     bool,
	master_at_end: bool,
	master_rewind: f32,
	copying:       f32, // seconds left; > 0 while copying
	copy_len:      f32, // how long the running copy takes in all
	decks:         [MAX_DECKS]Deck,
}

Rewind_Slot :: struct {
	full: bool,
	t:    f32, // seconds left; 0 when the tape in it is rewound
}

// What the catalogue at the order desk sells (the user's picks, December 11, 2026: faster copier, more
// copy decks, a rewinder, helpers, a bigger room). Order here is the order they are listed in.
Upgrade :: enum u8 {
	Copier_1,
	Deck_2,
	Rewinder_1,
	Sleeve_Folder,
	Copier_2,
	Deck_3,
	Box_Folder,
	Rewinder_2,
	Packer,
	Copier_3,
	Deck_4,
	Sleever,
	Rewinder_4,
	Back_Room,
	Operator,
}

Catalogue_Entry :: struct {
	name:     string,
	blurb:    string,
	price:    int,
	orders:   int, // orders filled before it can be bought
	prev:     Upgrade, // must be owned first, when has_prev
	has_prev: bool,
}

// Provisional prices and unlocks (December 11, 2026); a tier opens every two orders.
CATALOGUE := [Upgrade]Catalogue_Entry {
	.Copier_1      = {"Faster copier I", "Copy 24 s, rewind 4 s.", 60, 0, {}, false},
	.Deck_2        = {"Second copy deck", "One COPY records two tapes.", 90, 0, {}, false},
	.Rewinder_1    = {"Rewinder", "Rewinds a copy off the deck.", 120, 2, {}, false},
	.Sleeve_Folder = {"Sleeve folder", "A helper folds the sleeves.", 150, 2, {}, false},
	.Copier_2      = {"Faster copier II", "Copy 18 s, rewind 3 s.", 200, 2, .Copier_1, true},
	.Deck_3        = {"Third copy deck", "One COPY records three.", 300, 4, .Deck_2, true},
	.Box_Folder    = {"Box folder", "A helper folds the boxes.", 300, 4, {}, false},
	.Rewinder_2    = {"Rewinder, 2 tapes", "Rewinds two at once.", 250, 4, .Rewinder_1, true},
	.Packer        = {"Packer", "Closes, tapes and belts full boxes.", 500, 6, {}, false},
	.Copier_3      = {"Faster copier III", "Copy 12 s, rewind 2 s.", 600, 6, .Copier_2, true},
	.Deck_4        = {"Fourth copy deck", "One COPY records four.", 600, 6, .Deck_3, true},
	.Sleever       = {"Sleever", "Sleeves rewound copies into the box.", 900, 8, .Sleeve_Folder, true},
	.Rewinder_4    = {"Rewinder, 4 tapes", "Rewinds four at once.", 700, 8, .Rewinder_2, true},
	.Back_Room     = {"The back room", "Knock out the south wall: a 2nd copier.", 1200, 8, {}, false},
	.Operator      = {"Copier operator", "A helper runs the copiers.", 1500, 10, {}, false},
}

// What the catalogue restocks, listed above the upgrades.
Supply :: enum u8 {
	Blanks,
	Sleeves,
	Boxes,
	Cleaners,
}

Supply_Entry :: struct {
	name:  string,
	count: int,
	price: int,
}

SUPPLIES := [Supply]Supply_Entry {
	.Blanks   = {"12 blank tapes", 12, 6},
	.Sleeves  = {"20 flat sleeves", 20, 5},
	.Boxes    = {"10 flat boxes", 10, 5},
	.Cleaners = {"3 cleaning tapes", 3, 6},
}

Shop_Kind :: enum u8 {
	Upgrade,
	Supply,
	Quality, // the next level of Better copies
	Master, // a new master tape
}

// One line of the catalogue: a supply, a repeatable purchase or an upgrade.
Shop_Item :: struct {
	kind:    Shop_Kind,
	supply:  Supply,
	upgrade: Upgrade,
}

Helper :: enum u8 {
	Sleeve_Folder,
	Box_Folder,
	Packer,
	Sleever,
	Operator,
}

HELPER_UPGRADE := [Helper]Upgrade {
	.Sleeve_Folder = .Sleeve_Folder,
	.Box_Folder    = .Box_Folder,
	.Packer        = .Packer,
	.Sleever       = .Sleever,
	.Operator      = .Operator,
}

// SAVE_VERSION changes whenever Game's layout does, so an old save is not read into a new layout.
SAVE_VERSION :: 5

Game :: struct {
	version:         int,
	px, pz:          int,
	facing:          Dir,
	held:            Held,
	phase:           Phase,
	// The copiers. lines[1] stands in the back room.
	master_on_shelf: bool,
	lines:           [LINES]Line,
	rewinder:        [MAX_REWIND]Rewind_Slot,
	// The tables and the belt.
	sleeve:          Sleeve_State,
	sleeve_folds:    int,
	box:             Box_State,
	box_folds:       int,
	box_tapes:       int,
	belt:            f32, // seconds left; > 0 while a box rides out
	// The business.
	cash:            int,
	orders_filled:   int,
	order_shipped:   int, // boxes shipped toward the current order
	owned:           bit_set[Upgrade],
	helper_t:        [Helper]f32,
	shop:            bool, // the catalogue is open
	shop_sel:        int,
	// Counts, kept between visits.
	copies:          int,
	shipped:         int,
	time:            f32,
	message:         string,
	message_t:       f32,
	msg_buf:         [64]u8,
	desc_buf:        [96]u8,
	sounds:          [8]Sound,
	sound_count:     int,
	// Version 3 (December 11, 2026), appended so a version 2 save reads into the front of it.
	blanks:          int, // on the shelf
	flat_sleeves:    int,
	flat_boxes:      int,
	sleeves_ready:   int, // folded sleeves stacked on the sleeve table
	// Version 4 (December 11, 2026).
	held_n:          int, // how many of held are carried
	sleeved_n:       int, // sleeved copies stacked on the sleeve table
	// Version 5 (December 12, 2026): the money sinks. Zero is a fresh start for all of them.
	quality:         int, // levels of Better copies bought
	masters_bought:  int,
	master_passes:   [LINES]int, // COPY presses the master in each line's deck has played
	shelf_passes:    int, // the same for the master on the shelf
	held_passes:     int, // and for the master in the hands
	deck_dirt:       [LINES][MAX_DECKS]int, // copies each deck has recorded since its heads were cleaned
	cleaners:        int, // cleaning tapes on their shelf
}

// How many bytes older saves hold: everything before the fields their next version added.
V2_SIZE :: int(offset_of(Game, blanks))
V3_SIZE :: int(offset_of(Game, held_n))
V4_SIZE :: int(offset_of(Game, quality))

// Tapes stack in the hands; everything else is carried one at a time.
stacks :: proc(h: Held) -> bool {return h == .Blank || h == .Copy || h == .Wound || h == .Sleeved || h == .Cleaner}

// How many of kind the hands carry at most. Blanks no more than there are copy decks to load (the user,
// December 11, 2026).
carry_max :: proc(g: ^Game, kind: Held) -> int {
	if !stacks(kind) {return 1}
	if kind == .Blank || kind == .Cleaner {return min(CARRY_MAX, deck_count(g) * line_count(g))}
	return CARRY_MAX
}

// Whether one more of kind can be picked up.
can_take :: proc(g: ^Game, kind: Held) -> bool {
	return g.held == .None || (g.held == kind && g.held_n < carry_max(g, kind))
}

// Picks up one of kind (the caller has checked can_take).
hold :: proc(g: ^Game, kind: Held) {
	g.held = kind
	g.held_n += 1
}

// Puts down one of what is held.
drop_one :: proc(g: ^Game) {
	g.held_n -= 1
	if g.held_n <= 0 {g.held, g.held_n = .None, 0}
}

stock :: proc(g: ^Game, s: Supply) -> ^int {
	switch s {
	case .Blanks:
		return &g.blanks
	case .Sleeves:
		return &g.flat_sleeves
	case .Boxes:
		return &g.flat_boxes
	case .Cleaners:
		return &g.cleaners
	}
	return nil
}

has :: proc(g: ^Game, u: Upgrade) -> bool {return u in g.owned}

depth :: proc(g: ^Game) -> int {return MAX_D if has(g, .Back_Room) else GRID_D}

line_count :: proc(g: ^Game) -> int {return 2 if has(g, .Back_Room) else 1}

deck_count :: proc(g: ^Game) -> int {
	switch {
	case has(g, .Deck_4):
		return 4
	case has(g, .Deck_3):
		return 3
	case has(g, .Deck_2):
		return 2
	}
	return 1
}

rewinder_slots :: proc(g: ^Game) -> int {
	switch {
	case has(g, .Rewinder_4):
		return 4
	case has(g, .Rewinder_2):
		return 2
	case has(g, .Rewinder_1):
		return 1
	}
	return 0
}

copy_seconds :: proc(g: ^Game) -> f32 {
	switch {
	case has(g, .Copier_3):
		return 12
	case has(g, .Copier_2):
		return 18
	case has(g, .Copier_1):
		return 24
	}
	return COPY_SECONDS
}

rewind_seconds :: proc(g: ^Game) -> f32 {
	switch {
	case has(g, .Copier_3):
		return 2
	case has(g, .Copier_2):
		return 3
	case has(g, .Copier_1):
		return 4
	}
	return REWIND_SECONDS
}

// Orders, provisional (December 11, 2026): the k-th order (from 1) wants 1 + (k - 1) / 3 boxes. Since
// December 12, 2026 a box pays BOX_PAY plus what Better copies adds, not more with every order.
order_boxes :: proc(g: ^Game) -> int {return 1 + g.orders_filled / 3}
box_pay :: proc(g: ^Game) -> int {return BOX_PAY + QUALITY_PAY * g.quality}
order_pay :: proc(g: ^Game) -> int {return order_boxes(g) * box_pay(g)}

// What the next level of Better copies and the next new master cost: each more than the last.
quality_price :: proc(g: ^Game) -> int {
	p := QUALITY_PRICE
	for _ in 0 ..< g.quality {p = p * 8 / 5}
	return p
}

master_price :: proc(g: ^Game) -> int {
	p := MASTER_PRICE
	for _ in 0 ..< g.masters_bought {
		p = p * 3 / 2
		if p >= MASTER_PRICE_MAX {return MASTER_PRICE_MAX}
	}
	return p
}

worn :: proc(passes: int) -> bool {return passes >= MASTER_PASSES}

dirty :: proc(g: ^Game, l, d: int) -> bool {return g.deck_dirt[l][d] >= HEAD_COPIES}

// The copier's row for a line: the front room's north wall, or the back room's south wall.
line_z :: proc(line: int) -> int {return 0 if line == 0 else MAX_D - 1}

spot_at :: proc(g: ^Game, x, z: int) -> Spot {
	for l in 0 ..< line_count(g) {
		if z != line_z(l) {continue}
		switch {
		case x == 1:
			return {.Master_Deck, l, 0}
		case x == 2:
			return {.Copy_Button, l, 0}
		case x >= 3 && x - 3 < deck_count(g):
			return {.Copy_Deck, l, x - 3}
		}
	}
	switch {
	case z == 0 && x == 0:
		return {st = .Master_Shelf}
	case x == 0 && z == 2:
		return {st = .Blanks}
	case x == 0 && z == 3:
		return {st = .Sleeves}
	case x == 0 && z == 4:
		return {st = .Sleeve_Table}
	case x == 0 && z == 5:
		return {st = .Order_Desk}
	case x == 2 && z == GRID_D - 1:
		// On the south wall by the order desk (free-standing once the back room opens). Every wall cell
		// is taken, and (0, 1) and (GRID_W - 1, 1) are the only ways to the master's shelf and the fourth
		// copy deck (both walled in by earlier spots, December 12, 2026).
		return {st = .Cleaners}
	case x == GRID_W - 1 && z == 2:
		return {st = .Flat_Boxes}
	case x == GRID_W - 1 && z == 3:
		return {st = .Box_Table}
	case x == GRID_W - 1 && z == 4:
		return {st = .Belt}
	case x == GRID_W - 1 && z == 5 && has(g, .Rewinder_1):
		return {st = .Rewinder}
	case x == 0 && z == MAX_D - 2 && has(g, .Back_Room):
		return {st = .Blanks} // a second shelf of blanks by the back copier
	}
	return {}
}

station_at :: proc(g: ^Game, x, z: int) -> Station {return spot_at(g, x, z).st}

in_room :: proc(g: ^Game, x, z: int) -> bool {return x >= 0 && x < GRID_W && z >= 0 && z < depth(g)}

walkable :: proc(g: ^Game, x, z: int) -> bool {return in_room(g, x, z) && station_at(g, x, z) == .None}

new_game :: proc() -> Game {
	g: Game
	g.version = SAVE_VERSION
	g.blanks, g.flat_sleeves, g.flat_boxes = START_BLANKS, START_SLEEVES, START_BOXES
	g.cleaners = START_CLEANERS
	reset_room(&g)
	g.phase = .Title
	return g
}

// A fresh shop: the master on its shelf, played to the end (someone did not rewind it); everything
// else empty. Counts are kept.
reset_room :: proc(g: ^Game) {
	g.px, g.pz = START_X, START_Z
	g.facing = .North
	g.held, g.held_n = .None, 0
	g.master_on_shelf = true
	g.lines = {}
	g.lines[0].master_at_end = true
	g.rewinder = {}
	g.sleeve, g.sleeve_folds, g.sleeves_ready = .Empty, 0, 0
	g.box, g.box_folds, g.box_tapes = .Empty, 0, 0
	g.belt = 0
	g.time = 0
	g.message = ""
	g.phase = .Play
}

faced :: proc(g: ^Game) -> (x, z: int) {
	return g.px + DIR_DX[g.facing], g.pz + DIR_DZ[g.facing]
}

faced_spot :: proc(g: ^Game) -> Spot {
	x, z := faced(g)
	return spot_at(g, x, z)
}

faced_station :: proc(g: ^Game) -> Station {return faced_spot(g).st}

// "1 copy", "2 copies": a count with its noun (December 14, 2026, after the playthrough found "1 sleeves
// ready").
counted :: proc(b: []u8, n: int, one, many: string) -> string {return fmt.bprintf(b, "%d %s", n, one if n == 1 else many)}

say :: proc(g: ^Game, text: string) {
	g.message = text
	g.message_t = 2.5
}

sayf :: proc(g: ^Game, format: string, args: ..any) {
	say(g, fmt.bprintf(g.msg_buf[:], format, ..args))
}

play :: proc(g: ^Game, s: Sound) {
	if g.sound_count < len(g.sounds) {
		g.sounds[g.sound_count] = s
		g.sound_count += 1
	}
}

refuse :: proc(g: ^Game, text: string) {
	play(g, .Bump)
	say(g, text)
}

STATION_NAMES := [Station]string {
	.None         = "",
	.Master_Shelf = "The master's shelf.",
	.Master_Deck  = "The master deck.",
	.Copy_Button  = "The copier.",
	.Copy_Deck    = "The copy deck.",
	.Blanks       = "The blank tapes.",
	.Sleeves      = "The flat sleeves.",
	.Sleeve_Table = "The sleeve table.",
	.Flat_Boxes   = "The flat boxes.",
	.Box_Table    = "The box table.",
	.Belt         = "The belt.",
	.Order_Desk   = "The order desk.",
	.Rewinder     = "The rewinder.",
	.Cleaners     = "The cleaning tapes.",
}

HELD_NAMES := [Held]string {
	.None        = "nothing",
	.Master      = "the master",
	.Blank       = "a blank tape",
	.Copy        = "a copy",
	.Flat_Sleeve = "a flat sleeve",
	.Sleeved     = "a sleeved copy",
	.Flat_Box    = "a flat box",
	.Full_Box    = "a full box",
	.Wound       = "an unrewound copy",
	.Cleaner     = "a cleaning tape",
}

HELD_PLURAL := #partial [Held]string {
	.Blank   = "blank tapes",
	.Copy    = "copies",
	.Sleeved = "sleeved copies",
	.Wound   = "unrewound copies",
	.Cleaner = "cleaning tapes",
}

// What the hands carry, for the HUD: "a copy" or "3 copies".
held_text :: proc(g: ^Game, buf: []u8) -> string {
	if g.held_n > 1 {return fmt.bprintf(buf, "%d %s", g.held_n, HELD_PLURAL[g.held])}
	return HELD_NAMES[g.held]
}

step_toward :: proc(g: ^Game, d: Dir) {
	nx, nz := g.px + DIR_DX[d], g.pz + DIR_DZ[d]
	if walkable(g, nx, nz) {
		g.px, g.pz = nx, nz
		play(g, .Step)
		return
	}
	if in_room(g, nx, nz) {refuse(g, STATION_NAMES[station_at(g, nx, nz)])} else {refuse(g, "A wall.")}
}

turn :: proc(d: Dir, by: int) -> Dir {
	return Dir((int(d) + by + 4) % 4)
}

press :: proc(g: ^Game, cmd: Command) {
	switch g.phase {
	case .Title:
		// About opens the credits; any other key, click or button starts, so a first-time player isn't
		// stuck guessing which one.
		g.phase = .About if cmd == .About else .Play
		return
	case .About:
		g.phase = .Title // anything goes back
		return
	case .Play:
	}
	if g.shop {
		shop_press(g, cmd)
		return
	}
	switch cmd {
	case .Forward:
		step_toward(g, g.facing)
	case .Back:
		step_toward(g, turn(g.facing, 2))
	case .Turn_Left:
		g.facing = turn(g.facing, -1)
	case .Turn_Right:
		g.facing = turn(g.facing, 1)
	case .Strafe_Left:
		step_toward(g, turn(g.facing, -1))
	case .Strafe_Right:
		step_toward(g, turn(g.facing, 1))
	case .Action:
		action(g)
	case .About:
	}
}

// Whether a line's master is ready for a copy.
master_ready :: proc(g: ^Game, l: int) -> bool {
	ln := &g.lines[l]
	return ln.master_in && !ln.master_at_end && ln.master_rewind == 0
}

action :: proc(g: ^Game) {
	sp := faced_spot(g)
	switch sp.st {
	case .None:
		x, z := faced(g)
		if in_room(g, x, z) {refuse(g, "Nothing there.")} else {refuse(g, "A wall.")}
	case .Master_Shelf:
		master_shelf(g)
	case .Master_Deck:
		master_deck(g, sp.line)
	case .Copy_Button:
		copy_button(g, sp.line)
	case .Copy_Deck:
		copy_deck(g, sp.line, sp.deck)
	case .Blanks:
		supply(g, .Blank, &g.blanks, "Only blank tapes go back on this shelf.", "Out of blank tapes. Buy more at the order desk.")
	case .Sleeves:
		supply(g, .Flat_Sleeve, &g.flat_sleeves, "Only flat sleeves go back on this pile.", "Out of flat sleeves. Buy more at the order desk.")
	case .Flat_Boxes:
		supply(g, .Flat_Box, &g.flat_boxes, "Only flat boxes go back on this pile.", "Out of flat boxes. Buy more at the order desk.")
	case .Sleeve_Table:
		sleeve_table(g)
	case .Box_Table:
		box_table(g)
	case .Belt:
		belt(g)
	case .Order_Desk:
		g.shop, g.shop_sel = true, 0
		play(g, .Button)
	case .Rewinder:
		rewinder(g)
	case .Cleaners:
		supply(g, .Cleaner, &g.cleaners, "Only cleaning tapes go back on this shelf.", "Out of cleaning tapes. Buy more at the order desk.")
	}
}

// A pile of count: take one with empty hands, put one back.
supply :: proc(g: ^Game, item: Held, count: ^int, wrong, out: string) {
	// Empty hands take as many as they can carry; holding the pile's kind, each press puts one back (the
	// user's pick, December 11, 2026, after taking-one-more left no way to empty the hands).
	switch {
	case g.held == item:
		count^ += 1
		drop_one(g)
		play(g, .Drop)
	case g.held != .None:
		refuse(g, wrong)
	case count^ <= 0:
		refuse(g, out)
	case:
		n := min(count^, carry_max(g, item))
		count^ -= n
		g.held, g.held_n = item, n
		play(g, .Pick)
	}
}

master_shelf :: proc(g: ^Game) {
	if g.held == .Master && worn(g.held_passes) {
		// A worn master goes in the bin; a new one waiting on the shelf comes into the hands.
		drop_one(g)
		if g.master_on_shelf {
			g.master_on_shelf = false
			hold(g, .Master)
			g.held_passes = g.shelf_passes
			say(g, "Threw out the worn master. Took the new one.")
		} else {
			say(g, "Threw out the worn master.")
		}
		play(g, .Drop)
	} else if g.held == .Master && g.master_on_shelf {
		refuse(g, "A new master is on the shelf already.")
	} else if g.held == .Master {
		g.master_on_shelf = true
		g.shelf_passes = g.held_passes
		drop_one(g)
		play(g, .Drop)
	} else if g.held != .None {
		refuse(g, "That shelf is for the master.")
	} else if g.master_on_shelf {
		g.master_on_shelf = false
		hold(g, .Master)
		g.held_passes = g.shelf_passes
		play(g, .Pick)
	} else {
		refuse(g, "The master is not on its shelf.")
	}
}

master_deck :: proc(g: ^Game, l: int) {
	ln := &g.lines[l]
	if !ln.master_in {
		#partial switch g.held {
		case .Master:
			ln.master_in = true
			g.master_passes[l] = g.held_passes
			drop_one(g)
			play(g, .Clunk)
		case .None:
			refuse(g, "The master deck is empty.")
		case .Blank, .Copy, .Wound:
			refuse(g, "That goes in a copy deck.")
		case:
			refuse(g, "Only the master goes in this deck.")
		}
		return
	}
	switch {
	case ln.copying > 0:
		refuse(g, "It is copying.")
	case ln.master_rewind > 0:
		refuse(g, "It is rewinding.")
	case ln.master_at_end:
		ln.master_rewind = rewind_seconds(g)
		play(g, .Button)
	case l != 0 && !worn(g.master_passes[l]):
		refuse(g, "This master stays in its deck.")
	case g.held != .None:
		refuse(g, "The master is in. Your hands are full.")
	case:
		ln.master_in = false
		hold(g, .Master)
		g.held_passes = g.master_passes[l]
		play(g, .Clunk)
	}
}

rewinder_free :: proc(g: ^Game) -> int {
	for i in 0 ..< rewinder_slots(g) {if !g.rewinder[i].full {return i}}
	return -1
}

copy_deck :: proc(g: ^Game, l, d: int) {
	dk := &g.lines[l].decks[d]
	if dk.tape == .Empty {
		#partial switch g.held {
		case .Blank:
			if dirty(g, l, d) {
				refuse(g, "The heads are dirty. Run a cleaning tape.")
				return
			}
			dk.tape = .Blank
			drop_one(g)
			play(g, .Clunk)
		case .Cleaner:
			if !dirty(g, l, d) {
				refuse(g, "The heads are clean.")
				return
			}
			dk.tape, dk.at_end = .Cleaner, false
			dk.rewind = CLEAN_SECONDS
			drop_one(g)
			play(g, .Clunk)
		case .Copy, .Wound:
			dk.tape = .Copy
			dk.at_end = g.held == .Wound
			drop_one(g)
			play(g, .Clunk)
		case .None:
			refuse(g, "The copy deck is empty.")
		case .Master:
			refuse(g, "The master goes in the master deck.")
		case:
			refuse(g, "Only tapes go in the deck.")
		}
		return
	}
	switch {
	case dk.recording:
		refuse(g, "It is recording.")
	case dk.tape == .Cleaner:
		refuse(g, "It is cleaning.")
	case dk.rewind > 0:
		refuse(g, "It is rewinding.")
	case dk.tape == .Copy && dk.at_end && rewinder_free(g) >= 0 && can_take(g, .Wound):
		// With room in the rewinder the copy comes out as it is, and the deck is free at once.
		dk.tape, dk.at_end = .Empty, false
		hold(g, .Wound)
		play(g, .Clunk)
	case dk.tape == .Copy && dk.at_end:
		dk.rewind = rewind_seconds(g)
		play(g, .Button)
	case can_take(g, .Blank if dk.tape == .Blank else .Copy):
		hold(g, .Blank if dk.tape == .Blank else .Copy)
		dk.tape = .Empty
		play(g, .Clunk)
	case:
		refuse(g, "The deck is full. Your hands are full.")
	}
}

// Starts a copy on line l if it can; the reason it can't otherwise.
start_copy :: proc(g: ^Game, l: int) -> (ok: bool, why: string) {
	ln := &g.lines[l]
	switch {
	case ln.copying > 0:
		return false, "It is already copying."
	case !ln.master_in:
		return false, "Put the master in the master deck."
	case ln.master_rewind > 0:
		return false, "The master is still rewinding."
	case ln.master_at_end:
		return false, "Rewind the master first."
	case worn(g.master_passes[l]):
		return false, "The master is worn out. Buy a new one at the order desk."
	}
	n := 0
	for d in 0 ..< deck_count(g) {
		dk := &ln.decks[d]
		dk.recording = dk.tape == .Blank && dk.rewind == 0 && !dirty(g, l, d)
		if dk.recording {n += 1}
	}
	if n == 0 {
		any_copy, any_dirty := false, false
		for d in 0 ..< deck_count(g) {
			if ln.decks[d].tape == .Copy {any_copy = true}
			if dirty(g, l, d) {any_dirty = true}
		}
		switch {
		case any_dirty:
			return false, "The heads are dirty. Run a cleaning tape."
		case any_copy:
			return false, "Those tapes are copies already."
		}
		return false, "Put a blank tape in a copy deck."
	}
	g.master_passes[l] += 1
	ln.copy_len = copy_seconds(g)
	ln.copying = ln.copy_len
	return true, ""
}

copy_button :: proc(g: ^Game, l: int) {
	if ok, why := start_copy(g, l); ok {play(g, .Button)} else {refuse(g, why)}
}

rewinder :: proc(g: ^Game) {
	n := rewinder_slots(g)
	if g.held == .Wound {
		i := rewinder_free(g)
		if i < 0 {
			refuse(g, "The rewinder is full.")
			return
		}
		g.rewinder[i] = {true, rewind_seconds(g)}
		drop_one(g)
		play(g, .Clunk)
		return
	}
	if g.held == .Copy {
		// A rewound copy goes back in a free slot, one a press, as at the piles (December 12, 2026).
		i := rewinder_free(g)
		if i < 0 {
			refuse(g, "The rewinder is full.")
			return
		}
		g.rewinder[i] = {true, 0}
		drop_one(g)
		play(g, .Clunk)
		return
	}
	if g.held != .None {
		refuse(g, "Only copies go in the rewinder.")
		return
	}
	// Empty hands take every rewound copy they can carry.
	busy := false
	for i in 0 ..< n {
		s := &g.rewinder[i]
		if s.full && s.t == 0 && can_take(g, .Copy) {
			s.full = false
			hold(g, .Copy)
		} else if s.full && s.t > 0 {
			busy = true
		}
	}
	if g.held == .Copy {
		play(g, .Clunk)
		return
	}
	refuse(g, "It is rewinding." if busy else "The rewinder is empty.")
}

// The sleeve table: a stack of folded sleeves, a stack of sleeved copies, and one working spot where a
// flat sleeve is folded. Sleeves are folded one at a time; each one finished joins the folded stack. A
// rewound copy brought to the table goes into a folded sleeve and onto the sleeved stack (the user,
// December 11, 2026).
sleeve_table :: proc(g: ^Game) {
	#partial switch g.sleeve {
	case .Folded: // version 2 saves
		g.sleeve, g.sleeves_ready = .Empty, g.sleeves_ready + 1
	case .Sleeved: // version 2 and 3 saves
		g.sleeve, g.sleeved_n = .Empty, g.sleeved_n + 1
	}
	#partial switch g.held {
	case .None:
		switch {
		case g.sleeve == .Flat:
			fold_sleeve(g)
			play(g, .Fold)
		case g.sleeved_n > 0:
			n := min(g.sleeved_n, CARRY_MAX)
			g.sleeved_n -= n
			g.held, g.held_n = .Sleeved, n
			play(g, .Pick)
		case g.sleeves_ready > 0:
			refuse(g, "The sleeves are ready. Bring a rewound copy.")
		case:
			refuse(g, "Bring a flat sleeve.")
		}
	case .Flat_Sleeve:
		switch {
		case g.sleeve == .Flat:
			refuse(g, "Finish folding this one first.")
		case g.sleeves_ready >= SLEEVES_READY_MAX:
			refuse(g, "No room for another sleeve.")
		case:
			g.sleeve, g.sleeve_folds = .Flat, 0
			drop_one(g)
			play(g, .Drop)
		}
	case .Copy:
		switch {
		case g.sleeves_ready == 0:
			refuse(g, "Fold a sleeve for it first.")
		case g.sleeved_n >= SLEEVED_MAX:
			refuse(g, "No room for another sleeved copy.")
		case:
			g.sleeves_ready -= 1
			g.sleeved_n += 1
			drop_one(g)
			play(g, .Drop)
		}
	case .Sleeved:
		// Each press puts one back, as at the supply piles.
		switch {
		case g.sleeved_n < SLEEVED_MAX:
			g.sleeved_n += 1
			drop_one(g)
			play(g, .Drop)
		case:
			refuse(g, "No room for another sleeved copy.")
		}
	case .Wound:
		refuse(g, "Rewind it first." if g.sleeves_ready > 0 else "Fold a sleeve for it first.")
	case .Blank:
		refuse(g, "That tape is blank. Copy it first.")
	case:
		refuse(g, "That does not go on the sleeve table.")
	}
}

// One fold of the sleeve on the table; the last one puts it on the stack.
fold_sleeve :: proc(g: ^Game) {
	g.sleeve_folds += 1
	if g.sleeve_folds >= SLEEVE_FOLDS {
		g.sleeve, g.sleeve_folds = .Empty, 0
		g.sleeves_ready += 1
	}
}

box_table :: proc(g: ^Game) {
	switch g.box {
	case .Empty:
		#partial switch g.held {
		case .Flat_Box:
			g.box, g.box_folds, g.box_tapes = .Flat, 0, 0
			drop_one(g)
			play(g, .Drop)
		case .Full_Box:
			g.box = .Taped
			g.box_tapes = BOX_TAPES
			drop_one(g)
			play(g, .Drop)
		case .None:
			refuse(g, "Bring a flat box.")
		case .Sleeved:
			refuse(g, "Fold a box for it first.")
		case:
			refuse(g, "That does not go on the box table.")
		}
	case .Flat:
		if g.held != .None {
			refuse(g, "Your hands are full. Folding takes both.")
			return
		}
		g.box_folds += 1
		if g.box_folds >= BOX_FOLDS {g.box = .Open}
		play(g, .Fold)
	case .Open:
		if g.box_tapes >= BOX_TAPES {
			if g.held != .None {
				refuse(g, "The box is full. Close the flaps.")
				return
			}
			g.box = .Closed
			play(g, .Fold)
			return
		}
		#partial switch g.held {
		case .Sleeved:
			g.box_tapes += 1
			drop_one(g)
			play(g, .Drop)
		case .Copy, .Wound:
			refuse(g, "Sleeve it first.")
		case .None:
			sayf(g, "%d more to fill it.", BOX_TAPES - g.box_tapes)
		case:
			refuse(g, "Only sleeved copies go in the box.")
		}
	case .Closed:
		if g.held != .None {
			refuse(g, "Your hands are full. Taping takes both.")
			return
		}
		g.box = .Taped
		play(g, .Tape)
	case .Taped:
		if g.held != .None {
			refuse(g, "Your hands are full.")
			return
		}
		g.box, g.box_tapes = .Empty, 0
		hold(g, .Full_Box)
		play(g, .Pick)
	}
}

belt :: proc(g: ^Game) {
	switch {
	case g.belt > 0:
		refuse(g, "The belt is busy.")
	case g.held == .Full_Box:
		drop_one(g)
		g.belt = BELT_SECONDS
		play(g, .Belt)
	case g.held == .None:
		refuse(g, "Taped boxes go on the belt.")
	case:
		refuse(g, "Only taped boxes go on the belt.")
	}
}

// A box has gone out: it counts toward the order, and a filled order pays.
ship :: proc(g: ^Game) {
	g.shipped += 1
	g.order_shipped += 1
	if g.order_shipped >= order_boxes(g) {
		pay := order_pay(g)
		g.cash += pay
		g.orders_filled += 1
		g.order_shipped = 0
		sayf(g, "Order filled: $%d paid.", pay)
		play(g, .Paid)
	}
}

// --- The catalogue ----------------------------------------------------------------------------

// Whether an upgrade is listed at all: not owned, and what it builds on is owned.
listed :: proc(g: ^Game, u: Upgrade) -> bool {
	e := CATALOGUE[u]
	return !has(g, u) && (!e.has_prev || has(g, e.prev))
}

unlocked :: proc(g: ^Game, u: Upgrade) -> bool {return g.orders_filled >= CATALOGUE[u].orders}

// The catalogue's lines in order: the supplies, then the upgrades; the line after the last is "Leave".
SHOP_MAX :: len(Supply) + 2 + len(Upgrade)

shop_items :: proc(g: ^Game, out: []Shop_Item) -> int {
	n := 0
	for sp in Supply {
		if n < len(out) {
			out[n] = {kind = .Supply, supply = sp}
			n += 1
		}
	}
	for k in ([]Shop_Kind{.Quality, .Master}) {
		if n < len(out) {
			out[n] = {kind = k}
			n += 1
		}
	}
	for u in Upgrade {
		if listed(g, u) && n < len(out) {
			out[n] = {upgrade = u}
			n += 1
		}
	}
	return n
}

shop_press :: proc(g: ^Game, cmd: Command) {
	items: [SHOP_MAX]Shop_Item
	n := shop_items(g, items[:])
	#partial switch cmd {
	case .Forward:
		g.shop_sel = (g.shop_sel + n) % (n + 1)
		play(g, .Step)
	case .Back:
		g.shop_sel = (g.shop_sel + 1) % (n + 1)
		play(g, .Step)
	case .Action:
		if g.shop_sel >= n {
			g.shop = false
			return
		}
		it := items[g.shop_sel]
		switch it.kind {
		case .Supply:
			restock(g, it.supply)
		case .Quality:
			buy_quality(g)
		case .Master:
			buy_master(g)
		case .Upgrade:
			buy(g, it.upgrade)
		}
		g.shop_sel = min(g.shop_sel, shop_items(g, items[:]))
	case:
		g.shop = false // turning or stepping aside leaves the desk
	}
}

// On account (December 12, 2026, after the QA pass found buying the second copy deck after the first
// order left too little for order 2's sleeves): when a pile is out, the hands hold none of it and the cash
// won't cover it, the desk sells it anyway and the cash goes below zero; orders pay the debt off. Upgrades
// still need the cash in hand.
SUPPLY_HELD := [Supply]Held {
	.Blanks   = .Blank,
	.Sleeves  = .Flat_Sleeve,
	.Boxes    = .Flat_Box,
	.Cleaners = .Cleaner,
}

on_account :: proc(g: ^Game, sp: Supply) -> bool {
	return g.cash < SUPPLIES[sp].price && stock(g, sp)^ == 0 && g.held != SUPPLY_HELD[sp]
}

// Whether a master that can still copy is anywhere: in a deck, on the shelf or in the hands.
has_good_master :: proc(g: ^Game) -> bool {
	if g.master_on_shelf && !worn(g.shelf_passes) {return true}
	if g.held == .Master && !worn(g.held_passes) {return true}
	for l in 0 ..< line_count(g) {
		if g.lines[l].master_in && !worn(g.master_passes[l]) {return true}
	}
	return false
}

master_on_account :: proc(g: ^Game) -> bool {return g.cash < master_price(g) && !has_good_master(g)}

restock :: proc(g: ^Game, sp: Supply) {
	e := SUPPLIES[sp]
	credit := on_account(g, sp)
	if g.cash < e.price && !credit {
		refuse(g, "Not enough cash.")
		return
	}
	g.cash -= e.price
	stock(g, sp)^ += e.count
	if credit {
		sayf(g, "On account: %s. Owed $%d.", e.name, -g.cash)
		g.message_t = 3
	} else {
		sayf(g, "Bought: %s.", e.name)
	}
	play(g, .Buy)
}

buy_quality :: proc(g: ^Game) {
	p := quality_price(g)
	if g.cash < p {
		refuse(g, "Not enough cash.")
		return
	}
	g.cash -= p
	g.quality += 1
	sayf(g, "Better copies: a box pays $%d.", box_pay(g))
	play(g, .Buy)
}

// A new master goes on the master's shelf, so only when the shelf is empty.
buy_master :: proc(g: ^Game) {
	p := master_price(g)
	switch {
	case g.master_on_shelf:
		refuse(g, "A master is on the shelf already.")
	case g.held == .Master:
		// Found by the soak test (December 12, 2026): bought while holding one, the new master took the
		// shelf and the held one had nowhere to go.
		refuse(g, "Put down the master you are holding first.")
	case g.cash < p && !master_on_account(g):
		refuse(g, "Not enough cash.")
	case:
		credit := g.cash < p
		g.cash -= p
		g.masters_bought += 1
		g.master_on_shelf, g.shelf_passes = true, 0
		if credit {
			sayf(g, "On account: a new master, on the shelf. Owed $%d.", -g.cash)
			g.message_t = 3
		} else {
			say(g, "Bought: a new master. It is on the master's shelf.")
		}
		play(g, .Buy)
	}
}

buy :: proc(g: ^Game, u: Upgrade) {
	e := CATALOGUE[u]
	switch {
	case !unlocked(g, u):
		refuse(g, fmt.bprintf(g.msg_buf[:], "Fill %d orders to unlock it.", e.orders))
		g.message_t = 2.5
	case g.cash < e.price:
		refuse(g, "Not enough cash.")
	case:
		g.cash -= e.price
		g.owned += {u}
		if u == .Back_Room {
			// The back copier comes with its own master, played to the end.
			g.lines[1] = {}
			g.lines[1].master_in, g.lines[1].master_at_end = true, true
			g.master_passes[1] = 0
			g.deck_dirt[1] = {}
		}
		sayf(g, "Bought: %s.", e.name)
		play(g, .Buy)
	}
}

// --- Time ---------------------------------------------------------------------------------------

update :: proc(g: ^Game, dt: f32) {
	if g.message_t > 0 {
		g.message_t -= dt
		if g.message_t <= 0 {g.message = ""}
	}
	if g.phase != .Play {return}
	g.time += dt
	for l in 0 ..< line_count(g) {
		ln := &g.lines[l]
		if ln.copying > 0 {
			ln.copying -= dt
			if ln.copying <= 0 {
				ln.copying = 0
				ln.master_at_end = true
				for &dk, d in ln.decks {
					if !dk.recording {continue}
					dk.recording = false
					dk.tape, dk.at_end = .Copy, true
					g.copies += 1
					g.deck_dirt[l][d] += 1
				}
				play(g, .Copied)
			}
		}
		if ln.master_rewind > 0 {
			ln.master_rewind -= dt
			if ln.master_rewind <= 0 {
				ln.master_rewind = 0
				ln.master_at_end = false
				play(g, .Rewound)
			}
		}
		for &dk, d in ln.decks {
			if dk.rewind > 0 {
				dk.rewind -= dt
				if dk.rewind <= 0 {
					dk.rewind = 0
					dk.at_end = false
					if dk.tape == .Cleaner {
						// The cleaning tape is used up.
						dk.tape = .Empty
						g.deck_dirt[l][d] = 0
						say(g, "Heads cleaned.")
					}
					play(g, .Rewound)
				}
			}
		}
	}
	for &s in g.rewinder {
		if s.full && s.t > 0 {
			s.t -= dt
			if s.t <= 0 {
				s.t = 0
				play(g, .Rewound)
			}
		}
	}
	if g.belt > 0 {
		g.belt -= dt
		if g.belt <= 0 {
			g.belt = 0
			ship(g)
		}
	}
	for h in Helper {
		if !has(g, HELPER_UPGRADE[h]) {continue}
		g.helper_t[h] += dt
		if g.helper_t[h] >= HELPER_STEP {
			g.helper_t[h] = 0
			helper_act(g, h)
		}
	}
}

// One action by a hired helper, if there is one to do. Helpers work beside the player and never take
// what the player is holding.
helper_act :: proc(g: ^Game, h: Helper) {
	switch h {
	case .Sleeve_Folder:
		#partial switch g.sleeve {
		case .Empty:
			if g.sleeves_ready < SLEEVES_READY_MAX && g.flat_sleeves > 0 {
				g.flat_sleeves -= 1
				g.sleeve, g.sleeve_folds = .Flat, 0
			}
		case .Flat:
			fold_sleeve(g)
		}
	case .Box_Folder:
		#partial switch g.box {
		case .Empty:
			if g.flat_boxes <= 0 {return}
			g.flat_boxes -= 1
			g.box, g.box_folds, g.box_tapes = .Flat, 0, 0
		case .Flat:
			g.box_folds += 1
			if g.box_folds >= BOX_FOLDS {g.box = .Open}
		}
	case .Packer:
		#partial switch g.box {
		case .Open:
			if g.box_tapes >= BOX_TAPES {g.box = .Closed}
		case .Closed:
			g.box = .Taped
		case .Taped:
			if g.belt == 0 {
				g.box, g.box_tapes = .Empty, 0
				g.belt = BELT_SECONDS
				play(g, .Belt)
			}
		}
	case .Sleever:
		// Straight from the stack into the box, so it never waits on the folder's spot; with no box to
		// fill, one copy waits sleeved on the table.
		room := g.box == .Open && g.box_tapes < BOX_TAPES
		switch {
		case room && g.sleeved_n > 0:
			g.sleeved_n -= 1
			g.box_tapes += 1
		case room && g.sleeves_ready > 0 && take_rewound_copy(g):
			g.sleeves_ready -= 1
			g.box_tapes += 1
		case !room && g.sleeved_n < SLEEVED_MAX && g.sleeves_ready > 0 && g.held != .Sleeved && take_rewound_copy(g):
			// Not while the player carries sleeved copies: the stack is where they go back (December 12, 2026).
			g.sleeves_ready -= 1
			g.sleeved_n += 1
		}
	case .Operator:
		operate(g)
	}
}

// A rewound copy for the sleever, from a copy deck or the rewinder.
take_rewound_copy :: proc(g: ^Game) -> bool {
	for i in 0 ..< rewinder_slots(g) {
		s := &g.rewinder[i]
		if s.full && s.t == 0 {
			s.full = false
			return true
		}
	}
	for l in 0 ..< line_count(g) {
		for d in 0 ..< deck_count(g) {
			dk := &g.lines[l].decks[d]
			if dk.tape == .Copy && !dk.at_end && dk.rewind == 0 && !dk.recording {
				dk.tape = .Empty
				return true
			}
		}
	}
	return false
}

// The copier operator's next action on any line: clear wound copies (to the rewinder when it has
// room), load blanks, rewind the master, and press COPY once every deck holds a tape.
operate :: proc(g: ^Game) {
	// While the player carries copies, the operator leaves free decks and rewinder slots alone, so there is
	// always somewhere to put them down (the QA pass, December 12, 2026: it filled every spot and left the
	// player holding copies with nowhere to go).
	yield := g.held == .Copy || g.held == .Wound
	for l in 0 ..< line_count(g) {
		ln := &g.lines[l]
		for d in 0 ..< deck_count(g) {
			dk := &ln.decks[d]
			if dk.recording || dk.rewind > 0 {continue}
			if dk.tape == .Copy && dk.at_end {
				if i := rewinder_free(g); i >= 0 && !yield {
					dk.tape, dk.at_end = .Empty, false
					g.rewinder[i] = {true, rewind_seconds(g)}
				} else {
					dk.rewind = rewind_seconds(g)
				}
				return
			}
			if dk.tape == .Empty && ln.copying == 0 && g.blanks > 0 && !dirty(g, l, d) && !yield {
				g.blanks -= 1
				dk.tape = .Blank
				return
			}
		}
		if ln.master_in && ln.master_at_end && ln.copying == 0 && ln.master_rewind == 0 {
			ln.master_rewind = rewind_seconds(g)
			return
		}
		if master_ready(g, l) && ln.copying == 0 {
			// Every deck loaded, or out of blanks with at least one in.
			empty, blank := false, false
			for d in 0 ..< deck_count(g) {
				if ln.decks[d].tape == .Empty && !dirty(g, l, d) {empty = true}
				if ln.decks[d].tape == .Blank {blank = true}
			}
			if !empty || (g.blanks == 0 && blank) {
				if ok, _ := start_copy(g, l); ok {return}
			}
		}
	}
}

// Where the tape in a deck is wound to: 0 at the start, 1 at the end.
master_position :: proc(g: ^Game, l: int) -> f32 {
	ln := &g.lines[l]
	if ln.copying > 0 {return 1 - ln.copying / ln.copy_len}
	if ln.master_rewind > 0 {return min(ln.master_rewind / rewind_seconds(g), 1)}
	return 1 if ln.master_at_end else 0
}

deck_position :: proc(g: ^Game, l, d: int) -> f32 {
	ln := &g.lines[l]
	dk := &ln.decks[d]
	if dk.recording {return 1 - ln.copying / ln.copy_len}
	if dk.tape == .Cleaner {return dk.rewind / CLEAN_SECONDS}
	if dk.rewind > 0 {return min(dk.rewind / rewind_seconds(g), 1)}
	return 1 if dk.at_end else 0
}

// One line about the faced station and what the action button would do there.
describe :: proc(g: ^Game) -> string {
	b := g.desc_buf[:]
	sp := faced_spot(g)
	switch sp.st {
	case .None:
		return ""
	case .Master_Shelf:
		switch {
		case !g.master_on_shelf:
			return "Master's shelf: empty."
		case worn(g.shelf_passes):
			return "Master's shelf: a worn master."
		}
		c: [16]u8
		return fmt.bprintf(b, "Master's shelf: the master, %s left in it.", counted(c[:], MASTER_PASSES - g.shelf_passes, "copy", "copies"))
	case .Master_Deck:
		ln := &g.lines[sp.line]
		left := MASTER_PASSES - g.master_passes[sp.line]
		switch {
		case !ln.master_in:
			return "Master deck: empty."
		case ln.copying > 0:
			c: [16]u8
			return fmt.bprintf(b, "Master deck: playing. %s left in it.", counted(c[:], left, "copy", "copies"))
		case ln.master_rewind > 0:
			return fmt.bprintf(b, "Master deck: rewinding, %ds.", int(ln.master_rewind + 0.99))
		case left <= 0:
			return "Master deck: worn out. Take it to the shelf to throw it out."
		case ln.master_at_end:
			return fmt.bprintf(b, "Master deck: at the end. Press to rewind. %d left.", left)
		case sp.line != 0:
			c: [16]u8
			return fmt.bprintf(b, "Master deck: rewound, %s left in it.", counted(c[:], left, "copy", "copies"))
		}
		return fmt.bprintf(b, "Master deck: rewound, %d left. Press to take it out.", left)
	case .Copy_Button:
		ln := &g.lines[sp.line]
		if ln.copying > 0 {return fmt.bprintf(b, "COPY: copying, %ds left.", int(ln.copying + 0.99))}
		return "COPY: press to copy every blank."
	case .Copy_Deck:
		dk := &g.lines[sp.line].decks[sp.deck]
		clean := HEAD_COPIES - g.deck_dirt[sp.line][sp.deck]
		switch {
		case dk.tape == .Cleaner:
			return fmt.bprintf(b, "Copy deck: cleaning, %ds.", int(dk.rewind + 0.99))
		case dk.tape == .Empty && clean <= 0:
			return "Copy deck: dirty heads. Load a cleaning tape."
		case dk.tape == .Empty:
			return fmt.bprintf(b, "Copy deck: empty. Clean for %d more.", clean)
		case dk.recording:
			return "Copy deck: recording."
		case dk.rewind > 0:
			return fmt.bprintf(b, "Copy deck: rewinding, %ds.", int(dk.rewind + 0.99))
		case dk.tape == .Blank:
			return "Copy deck: a blank."
		case dk.at_end && rewinder_free(g) >= 0:
			return "Copy deck: a copy, at the end. Press to take it out."
		case dk.at_end:
			return "Copy deck: a copy, at the end. Press to rewind."
		}
		return "Copy deck: a copy, rewound. Press to take it out."
	case .Cleaners:
		return fmt.bprintf(b, "Cleaning tapes: %d.", g.cleaners) if g.cleaners > 0 else "Cleaning tapes: none. Buy more at the order desk."
	case .Blanks:
		return fmt.bprintf(b, "Blank tapes: %d.", g.blanks) if g.blanks > 0 else "Blank tapes: none. Buy more at the order desk."
	case .Sleeves:
		return fmt.bprintf(b, "Flat sleeves: %d.", g.flat_sleeves) if g.flat_sleeves > 0 else "Flat sleeves: none. Buy more at the order desk."
	case .Flat_Boxes:
		return fmt.bprintf(b, "Flat boxes: %d.", g.flat_boxes) if g.flat_boxes > 0 else "Flat boxes: none. Buy more at the order desk."
	case .Sleeve_Table:
		if g.sleeve == .Flat {
			return fmt.bprintf(b, "Sleeve table: folding, %d of %d. %d ready, %d sleeved.", g.sleeve_folds, SLEEVE_FOLDS, g.sleeves_ready, g.sleeved_n)
		}
		if g.sleeves_ready == 0 && g.sleeved_n == 0 {return "Sleeve table: empty."}
		r, c: [24]u8
		return fmt.bprintf(b, "Sleeve table: %s ready, %s.", counted(r[:], g.sleeves_ready, "sleeve", "sleeves"), counted(c[:], g.sleeved_n, "sleeved copy", "sleeved copies"))
	case .Box_Table:
		switch g.box {
		case .Empty:
			return "Box table: empty."
		case .Flat:
			return fmt.bprintf(b, "Box table: folding, %d of %d. Press to fold.", g.box_folds, BOX_FOLDS)
		case .Open:
			if g.box_tapes >= BOX_TAPES {return "Box table: full. Press to close the flaps."}
			return fmt.bprintf(b, "Box table: %d of %d tapes.", g.box_tapes, BOX_TAPES)
		case .Closed:
			return "Box table: flaps closed. Press to tape it."
		case .Taped:
			return "Box table: taped. Take it to the belt."
		}
	case .Belt:
		return "Belt: busy." if g.belt > 0 else "Belt: out to the boxes."
	case .Order_Desk:
		c: [16]u8
		return fmt.bprintf(b, "Order desk: %d of %s for $%d. Press to shop.", g.order_shipped, counted(c[:], order_boxes(g), "box", "boxes"), order_pay(g))
	case .Rewinder:
		ready, busy := 0, 0
		for i in 0 ..< rewinder_slots(g) {
			s := &g.rewinder[i]
			if s.full && s.t == 0 {ready += 1} else if s.full {busy += 1}
		}
		c: [16]u8
		return fmt.bprintf(b, "Rewinder: %d rewound, %d rewinding, %s.", ready, busy, counted(c[:], rewinder_slots(g), "slot", "slots"))
	}
	return ""
}

// Hands queued sounds to the caller and empties the queue.
take_sounds :: proc(g: ^Game) -> []Sound {
	n := g.sound_count
	g.sound_count = 0
	return g.sounds[:n]
}

// Whether n bytes read back over a new game are a save this build can use. A version 2 save fills only the
// front of Game; the supplies after it keep their new-game values.
save_ok :: proc(g: ^Game, n: int) -> bool {
	switch {
	case n == size_of(Game) && g.version == SAVE_VERSION:
		return true
	case n == V4_SIZE && g.version == 4:
		// The money sinks start fresh: clean heads, unworn masters, Better copies not bought.
		g.version = SAVE_VERSION
		return true
	case n == V2_SIZE && g.version == 2, n == V3_SIZE && g.version == 3:
		g.version = SAVE_VERSION
		// What the working spot held now lives on the stacks, and the hands carry a count.
		#partial switch g.sleeve {
		case .Folded:
			g.sleeve, g.sleeves_ready = .Empty, g.sleeves_ready + 1
		case .Sleeved:
			g.sleeve, g.sleeved_n = .Empty, g.sleeved_n + 1
		}
		g.held_n = 0 if g.held == .None else 1
		return true
	}
	return false
}

// After a save is read back: what can't be trusted across a reload is cleared.
loaded :: proc(g: ^Game) {
	g.message, g.message_t = "", 0
	g.sound_count = 0
	g.shop = false
	g.phase = .Title
}
