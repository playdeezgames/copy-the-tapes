#+build !js
package game

import "core:testing"

playing :: proc() -> Game {
	g := new_game()
	press(&g, .Action) // past the title
	return g
}

advance :: proc(g: ^Game, secs: f32) {
	for t: f32 = 0; t < secs; t += 1.0 / 60 {update(g, 1.0 / 60)}
}

// Walks (with real commands) to a walkable cell next to station cell (sx, sz) and turns to face it.
go_face :: proc(t: ^testing.T, g: ^Game, sx, sz: int) -> bool {
	// Breadth-first search over walkable cells from the player.
	prev: [GRID_D][GRID_W]int
	seen: [GRID_D][GRID_W]bool
	queue: [GRID_W * GRID_D][2]int
	head, tail := 0, 0
	queue[tail] = {g.px, g.pz}
	tail += 1
	seen[g.pz][g.px] = true
	goal := [2]int{-1, -1}
	for head < tail {
		c := queue[head]
		head += 1
		if abs(c.x - sx) + abs(c.y - sz) == 1 {
			goal = c
			break
		}
		for d in Dir {
			nx, nz := c.x + DIR_DX[d], c.y + DIR_DZ[d]
			if !walkable(nx, nz) || seen[nz][nx] {continue}
			seen[nz][nx] = true
			prev[nz][nx] = c.y * GRID_W + c.x
			queue[tail] = {nx, nz}
			tail += 1
		}
	}
	if goal.x < 0 {
		testing.expectf(t, false, "no way to station at %d,%d", sx, sz)
		return false
	}
	path: [GRID_W * GRID_D][2]int
	n := 0
	for c := goal; c != {g.px, g.pz}; {
		path[n] = c
		n += 1
		p := prev[c.y][c.x]
		c = {p % GRID_W, p / GRID_W}
	}
	for i := n - 1; i >= 0; i -= 1 {
		face_dir(g, path[i].x - g.px, path[i].y - g.pz)
		press(g, .Forward)
	}
	face_dir(g, sx - g.px, sz - g.pz)
	fx, fz := faced(g)
	return fx == sx && fz == sz
}

face_dir :: proc(g: ^Game, dx, dz: int) {
	for _ in 0 ..< 4 {
		if DIR_DX[g.facing] == dx && DIR_DZ[g.facing] == dz {return}
		press(g, .Turn_Right)
	}
}

go :: proc(t: ^testing.T, g: ^Game, s: Station) {
	for z in 0 ..< GRID_D {
		for x in 0 ..< GRID_W {
			if station_at(x, z) == s {
				testing.expect(t, go_face(t, g, x, z))
				return
			}
		}
	}
	testing.expectf(t, false, "no station %v", s)
}

@(test)
title_then_play :: proc(t: ^testing.T) {
	g := new_game()
	testing.expect_value(t, g.phase, Phase.Title)
	press(&g, .Forward) // any command starts, and is not also a step
	testing.expect_value(t, g.phase, Phase.Play)
	testing.expect_value(t, g.pz, START_Z)
}

@(test)
about_from_title_and_back :: proc(t: ^testing.T) {
	g := new_game()
	press(&g, .About)
	testing.expect_value(t, g.phase, Phase.About)
	press(&g, .Action) // anything goes back to the title, not into play
	testing.expect_value(t, g.phase, Phase.Title)
	press(&g, .Action)
	testing.expect_value(t, g.phase, Phase.Play)
	press(&g, .About) // nothing in play
	testing.expect_value(t, g.phase, Phase.Play)
}

@(test)
stations_block_walking :: proc(t: ^testing.T) {
	g := playing()
	g.px, g.pz, g.facing = 3, 1, .North
	press(&g, .Forward) // into the copier
	testing.expect_value(t, g.pz, 1)
	testing.expect_value(t, g.message, "The copier.")
}

@(test)
copy_needs_a_rewound_master_and_a_blank :: proc(t: ^testing.T) {
	g := playing()
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect_value(t, g.message, "Put the master in the master deck.")
	go(t, &g, .Master_Shelf)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Master)
	go(t, &g, .Copy_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Master) // the wrong deck
	go(t, &g, .Master_Deck)
	press(&g, .Action)
	testing.expect(t, g.master_in_deck)
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect_value(t, g.message, "Rewind the master first.")
	go(t, &g, .Master_Deck)
	press(&g, .Action)
	testing.expect(t, g.master_rewind > 0)
	advance(&g, REWIND_SECONDS + 0.1)
	testing.expect(t, !g.master_at_end)
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect_value(t, g.message, "Put a blank tape in the copy deck.")
	testing.expect_value(t, g.copying, 0)
}

@(test)
master_cannot_rewind_while_copying :: proc(t: ^testing.T) {
	g := playing()
	g.master_on_shelf, g.master_in_deck, g.master_at_end = false, true, false
	g.copy_deck = .Blank
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect(t, g.copying > 0)
	go(t, &g, .Master_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.None)
	testing.expect_value(t, g.master_rewind, 0)
	advance(&g, COPY_SECONDS + 0.1)
	testing.expect(t, g.master_at_end)
	testing.expect_value(t, g.copy_deck, Deck_Tape.Copy)
	testing.expect(t, g.copy_at_end)
	testing.expect_value(t, g.copies, 1)
	// Both decks rewind at once, each with its own button.
	press(&g, .Action)
	go(t, &g, .Copy_Deck)
	press(&g, .Action)
	testing.expect(t, g.master_rewind > 0 && g.copy_rewind > 0)
	advance(&g, REWIND_SECONDS + 0.1)
	testing.expect(t, !g.master_at_end && !g.copy_at_end)
}

@(test)
blank_cannot_be_sleeved_and_folding_needs_empty_hands :: proc(t: ^testing.T) {
	g := playing()
	go(t, &g, .Sleeves)
	press(&g, .Action)
	go(t, &g, .Sleeve_Table)
	press(&g, .Action)
	testing.expect_value(t, g.sleeve, Sleeve_State.Flat)
	go(t, &g, .Blanks)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Blank)
	go(t, &g, .Sleeve_Table)
	press(&g, .Action) // hands full
	testing.expect_value(t, g.sleeve_folds, 0)
	go(t, &g, .Blanks)
	press(&g, .Action) // put it back
	testing.expect_value(t, g.held, Held.None)
	go(t, &g, .Sleeve_Table)
	for _ in 0 ..< SLEEVE_FOLDS {press(&g, .Action)}
	testing.expect_value(t, g.sleeve, Sleeve_State.Folded)
	go(t, &g, .Blanks)
	press(&g, .Action)
	go(t, &g, .Sleeve_Table)
	press(&g, .Action)
	testing.expect_value(t, g.message, "That tape is blank. Copy it first.")
	testing.expect_value(t, g.sleeve, Sleeve_State.Folded)
}

@(test)
box_closes_only_when_full :: proc(t: ^testing.T) {
	g := playing()
	go(t, &g, .Flat_Boxes)
	press(&g, .Action)
	go(t, &g, .Box_Table)
	press(&g, .Action)
	for _ in 0 ..< BOX_FOLDS {press(&g, .Action)}
	testing.expect_value(t, g.box, Box_State.Open)
	press(&g, .Action)
	testing.expect_value(t, g.box, Box_State.Open)
	testing.expect_value(t, g.message, "16 more to fill it.")
	g.box_tapes = BOX_TAPES - 1
	g.held = .Sleeved
	press(&g, .Action)
	testing.expect_value(t, g.box_tapes, BOX_TAPES)
	press(&g, .Action)
	testing.expect_value(t, g.box, Box_State.Closed)
	press(&g, .Action)
	testing.expect_value(t, g.box, Box_State.Taped)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Full_Box)
	go(t, &g, .Belt)
	press(&g, .Action)
	testing.expect(t, g.belt > 0)
	advance(&g, BELT_SECONDS + 0.1)
	testing.expect_value(t, g.shipped, 1)
}

// A scripted player copies, sleeves and boxes 16 tapes and ships the box, all through real commands,
// folding sleeves (and the box) while the copier runs.
@(test)
scripted_player_ships_a_box :: proc(t: ^testing.T) {
	g := playing()
	go(t, &g, .Master_Shelf)
	press(&g, .Action)
	go(t, &g, .Master_Deck)
	press(&g, .Action) // in
	press(&g, .Action) // rewind
	advance(&g, REWIND_SECONDS + 0.1)
	for i in 0 ..< BOX_TAPES {
		go(t, &g, .Blanks)
		press(&g, .Action)
		go(t, &g, .Copy_Deck)
		press(&g, .Action)
		go(t, &g, .Copy_Button)
		press(&g, .Action)
		testing.expect(t, g.copying > 0)
		// While it copies: a sleeve, and on the first copy the box too.
		go(t, &g, .Sleeves)
		press(&g, .Action)
		go(t, &g, .Sleeve_Table)
		press(&g, .Action)
		for _ in 0 ..< SLEEVE_FOLDS {press(&g, .Action)}
		if i == 0 {
			go(t, &g, .Flat_Boxes)
			press(&g, .Action)
			go(t, &g, .Box_Table)
			press(&g, .Action)
			for _ in 0 ..< BOX_FOLDS {press(&g, .Action)}
		}
		testing.expect(t, g.copying > 0) // all of that fits in one copy
		advance(&g, COPY_SECONDS)
		go(t, &g, .Copy_Deck)
		press(&g, .Action) // rewind the copy
		go(t, &g, .Master_Deck)
		press(&g, .Action) // rewind the master
		advance(&g, REWIND_SECONDS + 0.1)
		go(t, &g, .Copy_Deck)
		press(&g, .Action) // out
		testing.expect_value(t, g.held, Held.Copy)
		go(t, &g, .Sleeve_Table)
		press(&g, .Action) // sleeve it
		press(&g, .Action) // pick it up
		testing.expect_value(t, g.held, Held.Sleeved)
		go(t, &g, .Box_Table)
		press(&g, .Action)
		testing.expect_value(t, g.box_tapes, i + 1)
	}
	press(&g, .Action) // flaps
	press(&g, .Action) // tape
	press(&g, .Action) // pick up
	go(t, &g, .Belt)
	press(&g, .Action)
	advance(&g, BELT_SECONDS + 0.1)
	testing.expect_value(t, g.copies, BOX_TAPES)
	testing.expect_value(t, g.shipped, 1)
	testing.expect_value(t, g.box, Box_State.Empty)
	testing.expect_value(t, g.held, Held.None)
}
