// Rules and state for VHS Bootlegger of SPLORR!! (repo copy-the-tapes). No browser imports: tested natively.
package game

import "core:fmt"

// The copy room is a grid of cells seen from above; x runs east, z runs south. Stations (the copier's
// three units, shelves, tables, the belt) stand in cells along the walls and block walking. The player
// faces a station and presses the action button; what it does depends on what is in their hands.
GRID_W :: 7
GRID_D :: 6

START_X :: 3
START_Z :: 3

// Provisional timings (December 11, 2026).
COPY_SECONDS :: 30
REWIND_SECONDS :: 6
BELT_SECONDS :: 3

SLEEVE_FOLDS :: 3 // presses to fold a flat sleeve
BOX_FOLDS :: 3 // presses to fold a flat little box
BOX_TAPES :: 16 // 1 high, 2 wide, 8 deep (the user, December 11, 2026)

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
	Copy, // a recorded copy, always rewound (an unrewound copy cannot leave the deck)
	Flat_Sleeve,
	Sleeved, // a copy in its sleeve
	Flat_Box,
	Full_Box, // 16 tapes, flaps closed, taped
}

Deck_Tape :: enum u8 {
	Empty,
	Blank,
	Copy,
}

Sleeve_State :: enum u8 {
	Empty,
	Flat, // sleeve_folds of SLEEVE_FOLDS done
	Folded,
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
}

Game :: struct {
	px, pz:          int,
	facing:          Dir,
	held:            Held,
	phase:           Phase,
	// The copier.
	master_on_shelf: bool,
	master_in_deck:  bool,
	master_at_end:   bool,
	master_rewind:   f32, // seconds left; > 0 while rewinding
	copy_deck:       Deck_Tape,
	copy_at_end:     bool,
	copy_rewind:     f32,
	copying:         f32, // seconds left; > 0 while copying
	// The tables and the belt.
	sleeve:          Sleeve_State,
	sleeve_folds:    int,
	box:             Box_State,
	box_folds:       int,
	box_tapes:       int,
	belt:            f32, // seconds left; > 0 while a box rides out
	// Counts. copies and shipped are kept between visits by the web layer.
	copies:          int,
	shipped:         int,
	time:            f32,
	message:         string,
	message_t:       f32,
	msg_buf:         [64]u8,
	desc_buf:        [96]u8,
	sounds:          [8]Sound,
	sound_count:     int,
}

station_at :: proc(x, z: int) -> Station {
	switch {
	case z == 0 && x == 1:
		return .Master_Shelf
	case z == 0 && x == 2:
		return .Master_Deck
	case z == 0 && x == 3:
		return .Copy_Button
	case z == 0 && x == 4:
		return .Copy_Deck
	case x == 0 && z == 1:
		return .Blanks
	case x == 0 && z == 3:
		return .Sleeves
	case x == 0 && z == 4:
		return .Sleeve_Table
	case x == GRID_W - 1 && z == 1:
		return .Flat_Boxes
	case x == GRID_W - 1 && z == 3:
		return .Box_Table
	case x == GRID_W - 1 && z == 4:
		return .Belt
	}
	return .None
}

in_room :: proc(x, z: int) -> bool {return x >= 0 && x < GRID_W && z >= 0 && z < GRID_D}

walkable :: proc(x, z: int) -> bool {return in_room(x, z) && station_at(x, z) == .None}

new_game :: proc() -> Game {
	g: Game
	reset_room(&g)
	g.phase = .Title
	return g
}

// A fresh shift: the master on its shelf, played to the end (someone did not rewind it); everything
// else empty. Counts are kept.
reset_room :: proc(g: ^Game) {
	g.px, g.pz = START_X, START_Z
	g.facing = .North
	g.held = .None
	g.master_on_shelf, g.master_in_deck, g.master_at_end = true, false, true
	g.master_rewind, g.copy_rewind, g.copying = 0, 0, 0
	g.copy_deck, g.copy_at_end = .Empty, false
	g.sleeve, g.sleeve_folds = .Empty, 0
	g.box, g.box_folds, g.box_tapes = .Empty, 0, 0
	g.belt = 0
	g.time = 0
	g.message = ""
	g.phase = .Play
}

faced :: proc(g: ^Game) -> (x, z: int) {
	return g.px + DIR_DX[g.facing], g.pz + DIR_DZ[g.facing]
}

faced_station :: proc(g: ^Game) -> Station {
	x, z := faced(g)
	return station_at(x, z)
}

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
}

step_toward :: proc(g: ^Game, d: Dir) {
	nx, nz := g.px + DIR_DX[d], g.pz + DIR_DZ[d]
	if walkable(nx, nz) {
		g.px, g.pz = nx, nz
		play(g, .Step)
		return
	}
	if in_room(nx, nz) {refuse(g, STATION_NAMES[station_at(nx, nz)])} else {refuse(g, "A wall.")}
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

// Whether the master is ready for a copy.
master_ready :: proc(g: ^Game) -> bool {
	return g.master_in_deck && !g.master_at_end && g.master_rewind == 0
}

action :: proc(g: ^Game) {
	switch faced_station(g) {
	case .None:
		x, z := faced(g)
		if in_room(x, z) {refuse(g, "Nothing there.")} else {refuse(g, "A wall.")}
	case .Master_Shelf:
		master_shelf(g)
	case .Master_Deck:
		master_deck(g)
	case .Copy_Button:
		copy_button(g)
	case .Copy_Deck:
		copy_deck(g)
	case .Blanks:
		supply(g, .Blank, "Only blank tapes go back on this shelf.")
	case .Sleeves:
		supply(g, .Flat_Sleeve, "Only flat sleeves go back on this pile.")
	case .Flat_Boxes:
		supply(g, .Flat_Box, "Only flat boxes go back on this pile.")
	case .Sleeve_Table:
		sleeve_table(g)
	case .Box_Table:
		box_table(g)
	case .Belt:
		belt(g)
	}
}

// An endless pile: take one with empty hands, put one back.
supply :: proc(g: ^Game, item: Held, wrong: string) {
	if g.held == .None {
		g.held = item
		play(g, .Pick)
	} else if g.held == item {
		g.held = .None
		play(g, .Drop)
	} else {
		refuse(g, wrong)
	}
}

master_shelf :: proc(g: ^Game) {
	if g.held == .Master {
		g.master_on_shelf = true
		g.held = .None
		play(g, .Drop)
	} else if g.held != .None {
		refuse(g, "That shelf is for the master.")
	} else if g.master_on_shelf {
		g.master_on_shelf = false
		g.held = .Master
		play(g, .Pick)
	} else {
		refuse(g, "The master is not on its shelf.")
	}
}

master_deck :: proc(g: ^Game) {
	if !g.master_in_deck {
		#partial switch g.held {
		case .Master:
			g.master_in_deck = true
			g.held = .None
			play(g, .Clunk)
		case .None:
			refuse(g, "The master deck is empty.")
		case .Blank, .Copy:
			refuse(g, "That goes in the copy deck.")
		case:
			refuse(g, "Only the master goes in this deck.")
		}
		return
	}
	switch {
	case g.copying > 0:
		refuse(g, "It is copying.")
	case g.master_rewind > 0:
		refuse(g, "It is rewinding.")
	case g.master_at_end:
		g.master_rewind = REWIND_SECONDS
		play(g, .Button)
	case g.held != .None:
		refuse(g, "The master is in. Your hands are full.")
	case:
		g.master_in_deck = false
		g.held = .Master
		play(g, .Clunk)
	}
}

copy_deck :: proc(g: ^Game) {
	if g.copy_deck == .Empty {
		#partial switch g.held {
		case .Blank:
			g.copy_deck = .Blank
			g.held = .None
			play(g, .Clunk)
		case .Copy:
			g.copy_deck = .Copy
			g.copy_at_end = false
			g.held = .None
			play(g, .Clunk)
		case .None:
			refuse(g, "The copy deck is empty.")
		case .Master:
			refuse(g, "The master goes in the other deck.")
		case:
			refuse(g, "Only tapes go in the deck.")
		}
		return
	}
	switch {
	case g.copying > 0:
		refuse(g, "It is copying.")
	case g.copy_rewind > 0:
		refuse(g, "It is rewinding.")
	case g.copy_deck == .Copy && g.copy_at_end:
		g.copy_rewind = REWIND_SECONDS
		play(g, .Button)
	case g.held != .None:
		refuse(g, "The deck is full. Your hands are full.")
	case:
		g.held = .Blank if g.copy_deck == .Blank else .Copy
		g.copy_deck = .Empty
		play(g, .Clunk)
	}
}

copy_button :: proc(g: ^Game) {
	switch {
	case g.copying > 0:
		refuse(g, "It is already copying.")
	case !g.master_in_deck:
		refuse(g, "Put the master in the master deck.")
	case g.master_rewind > 0:
		refuse(g, "The master is still rewinding.")
	case g.master_at_end:
		refuse(g, "Rewind the master first.")
	case g.copy_deck == .Empty:
		refuse(g, "Put a blank tape in the copy deck.")
	case g.copy_deck == .Copy:
		refuse(g, "That tape is already a copy.")
	case:
		g.copying = COPY_SECONDS
		play(g, .Button)
	}
}

sleeve_table :: proc(g: ^Game) {
	switch g.sleeve {
	case .Empty:
		#partial switch g.held {
		case .Flat_Sleeve:
			g.sleeve, g.sleeve_folds = .Flat, 0
			g.held = .None
			play(g, .Drop)
		case .Sleeved:
			g.sleeve = .Sleeved
			g.held = .None
			play(g, .Drop)
		case .None:
			refuse(g, "Bring a flat sleeve.")
		case .Copy:
			refuse(g, "Fold a sleeve for it first.")
		case:
			refuse(g, "That does not go on the sleeve table.")
		}
	case .Flat:
		if g.held != .None {
			refuse(g, "Your hands are full. Folding takes both.")
			return
		}
		g.sleeve_folds += 1
		if g.sleeve_folds >= SLEEVE_FOLDS {g.sleeve = .Folded}
		play(g, .Fold)
	case .Folded:
		#partial switch g.held {
		case .Copy:
			g.sleeve = .Sleeved
			g.held = .None
			play(g, .Drop)
		case .Blank:
			refuse(g, "That tape is blank. Copy it first.")
		case .None:
			refuse(g, "The sleeve is ready. Bring a rewound copy.")
		case:
			refuse(g, "Only a copy goes in the sleeve.")
		}
	case .Sleeved:
		if g.held != .None {
			refuse(g, "Your hands are full.")
			return
		}
		g.sleeve = .Empty
		g.held = .Sleeved
		play(g, .Pick)
	}
}

box_table :: proc(g: ^Game) {
	switch g.box {
	case .Empty:
		#partial switch g.held {
		case .Flat_Box:
			g.box, g.box_folds, g.box_tapes = .Flat, 0, 0
			g.held = .None
			play(g, .Drop)
		case .Full_Box:
			g.box = .Taped
			g.box_tapes = BOX_TAPES
			g.held = .None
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
			g.held = .None
			play(g, .Drop)
		case .Copy:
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
		g.held = .Full_Box
		play(g, .Pick)
	}
}

belt :: proc(g: ^Game) {
	switch {
	case g.belt > 0:
		refuse(g, "The belt is busy.")
	case g.held == .Full_Box:
		g.held = .None
		g.belt = BELT_SECONDS
		play(g, .Belt)
	case g.held == .None:
		refuse(g, "Taped boxes go on the belt.")
	case:
		refuse(g, "Only taped boxes go on the belt.")
	}
}

update :: proc(g: ^Game, dt: f32) {
	if g.message_t > 0 {
		g.message_t -= dt
		if g.message_t <= 0 {g.message = ""}
	}
	if g.phase != .Play {return}
	g.time += dt
	if g.copying > 0 {
		g.copying -= dt
		if g.copying <= 0 {
			g.copying = 0
			g.master_at_end = true
			g.copy_deck, g.copy_at_end = .Copy, true
			g.copies += 1
			play(g, .Copied)
		}
	}
	if g.master_rewind > 0 {
		g.master_rewind -= dt
		if g.master_rewind <= 0 {
			g.master_rewind = 0
			g.master_at_end = false
			play(g, .Rewound)
		}
	}
	if g.copy_rewind > 0 {
		g.copy_rewind -= dt
		if g.copy_rewind <= 0 {
			g.copy_rewind = 0
			g.copy_at_end = false
			play(g, .Rewound)
		}
	}
	if g.belt > 0 {
		g.belt -= dt
		if g.belt <= 0 {
			g.belt = 0
			g.shipped += 1
		}
	}
}

// Where the tape in a deck is wound to: 0 at the start, 1 at the end.
master_position :: proc(g: ^Game) -> f32 {
	if g.copying > 0 {return 1 - g.copying / COPY_SECONDS}
	if g.master_rewind > 0 {return g.master_rewind / REWIND_SECONDS}
	return 1 if g.master_at_end else 0
}

copy_position :: proc(g: ^Game) -> f32 {
	if g.copying > 0 {return 1 - g.copying / COPY_SECONDS}
	if g.copy_rewind > 0 {return g.copy_rewind / REWIND_SECONDS}
	return 1 if g.copy_at_end else 0
}

// One line about the faced station and what the action button would do there.
describe :: proc(g: ^Game) -> string {
	b := g.desc_buf[:]
	switch faced_station(g) {
	case .None:
		return ""
	case .Master_Shelf:
		return "Master's shelf: the master." if g.master_on_shelf else "Master's shelf: empty."
	case .Master_Deck:
		switch {
		case !g.master_in_deck:
			return "Master deck: empty."
		case g.copying > 0:
			return "Master deck: playing."
		case g.master_rewind > 0:
			return fmt.bprintf(b, "Master deck: rewinding, %ds.", int(g.master_rewind + 0.99))
		case g.master_at_end:
			return "Master deck: at the end. Press to rewind."
		}
		return "Master deck: rewound. Press to take it out."
	case .Copy_Button:
		if g.copying > 0 {return fmt.bprintf(b, "COPY: copying, %ds left.", int(g.copying + 0.99))}
		return "COPY: ready." if master_ready(g) && g.copy_deck == .Blank else "COPY: press to copy."
	case .Copy_Deck:
		switch {
		case g.copy_deck == .Empty:
			return "Copy deck: empty."
		case g.copying > 0:
			return "Copy deck: recording."
		case g.copy_rewind > 0:
			return fmt.bprintf(b, "Copy deck: rewinding, %ds.", int(g.copy_rewind + 0.99))
		case g.copy_deck == .Blank:
			return "Copy deck: a blank."
		case g.copy_at_end:
			return "Copy deck: a copy, at the end. Press to rewind."
		}
		return "Copy deck: a copy, rewound. Press to take it out."
	case .Blanks:
		return "Blank tapes."
	case .Sleeves:
		return "Flat sleeves."
	case .Flat_Boxes:
		return "Flat boxes."
	case .Sleeve_Table:
		switch g.sleeve {
		case .Empty:
			return "Sleeve table: empty."
		case .Flat:
			return fmt.bprintf(b, "Sleeve table: folding, %d of %d. Press to fold.", g.sleeve_folds, SLEEVE_FOLDS)
		case .Folded:
			return "Sleeve table: a sleeve, ready for a copy."
		case .Sleeved:
			return "Sleeve table: a sleeved copy."
		}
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
	}
	return ""
}

// Hands queued sounds to the caller and empties the queue.
take_sounds :: proc(g: ^Game) -> []Sound {
	n := g.sound_count
	g.sound_count = 0
	return g.sounds[:n]
}
