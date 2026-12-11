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
	prev: [MAX_D][GRID_W]int
	seen: [MAX_D][GRID_W]bool
	queue: [GRID_W * MAX_D][2]int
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
			if !walkable(g, nx, nz) || seen[nz][nx] {continue}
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
	path: [GRID_W * MAX_D][2]int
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

go :: proc(t: ^testing.T, g: ^Game, s: Station, line := 0, deck := 0) {
	for z in 0 ..< depth(g) {
		for x in 0 ..< GRID_W {
			sp := spot_at(g, x, z)
			if sp.st == s && (s != .Copy_Deck && s != .Master_Deck && s != .Copy_Button || sp.line == line && sp.deck == deck) {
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
	g.px, g.pz, g.facing = 2, 1, .North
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
	testing.expect(t, g.lines[0].master_in)
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect_value(t, g.message, "Rewind the master first.")
	go(t, &g, .Master_Deck)
	press(&g, .Action)
	testing.expect(t, g.lines[0].master_rewind > 0)
	advance(&g, REWIND_SECONDS + 0.1)
	testing.expect(t, !g.lines[0].master_at_end)
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect_value(t, g.message, "Put a blank tape in a copy deck.")
	testing.expect_value(t, g.lines[0].copying, 0)
}

@(test)
master_cannot_rewind_while_copying :: proc(t: ^testing.T) {
	g := playing()
	g.master_on_shelf = false
	g.lines[0].master_in, g.lines[0].master_at_end = true, false
	g.lines[0].decks[0].tape = .Blank
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect(t, g.lines[0].copying > 0)
	go(t, &g, .Master_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.None)
	testing.expect_value(t, g.lines[0].master_rewind, 0)
	advance(&g, COPY_SECONDS + 0.1)
	testing.expect(t, g.lines[0].master_at_end)
	testing.expect_value(t, g.lines[0].decks[0].tape, Deck_Tape.Copy)
	testing.expect(t, g.lines[0].decks[0].at_end)
	testing.expect_value(t, g.copies, 1)
	// Both decks rewind at once, each with its own button.
	press(&g, .Action)
	go(t, &g, .Copy_Deck)
	press(&g, .Action)
	testing.expect(t, g.lines[0].master_rewind > 0 && g.lines[0].decks[0].rewind > 0)
	advance(&g, REWIND_SECONDS + 0.1)
	testing.expect(t, !g.lines[0].master_at_end && !g.lines[0].decks[0].at_end)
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
		testing.expect(t, g.lines[0].copying > 0)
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
		testing.expect(t, g.lines[0].copying > 0) // all of that fits in one copy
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

// Ships one taped box straight from the box table (a shortcut for the order tests).
ship_one :: proc(t: ^testing.T, g: ^Game) {
	g.box, g.box_tapes = .Taped, BOX_TAPES
	go(t, g, .Box_Table)
	press(g, .Action)
	go(t, g, .Belt)
	press(g, .Action)
	advance(g, BELT_SECONDS + 0.1)
}

@(test)
orders_pay_when_filled :: proc(t: ^testing.T) {
	g := playing()
	testing.expect_value(t, order_boxes(&g), 1)
	testing.expect_value(t, order_pay(&g), 100)
	ship_one(t, &g)
	testing.expect_value(t, g.cash, 100)
	testing.expect_value(t, g.orders_filled, 1)
	ship_one(t, &g)
	ship_one(t, &g)
	testing.expect_value(t, g.orders_filled, 3)
	testing.expect_value(t, g.cash, 100 + 150 + 200)
	testing.expect_value(t, order_boxes(&g), 2) // the fourth order wants two boxes
	ship_one(t, &g)
	testing.expect_value(t, g.orders_filled, 3)
	testing.expect_value(t, g.order_shipped, 1)
	ship_one(t, &g)
	testing.expect_value(t, g.orders_filled, 4)
	testing.expect_value(t, g.cash, 450 + 2 * 250)
}

@(test)
catalogue_buys_what_is_unlocked_and_affordable :: proc(t: ^testing.T) {
	g := playing()
	go(t, &g, .Order_Desk)
	press(&g, .Action)
	testing.expect(t, g.shop)
	press(&g, .Action) // Faster copier I, no cash
	testing.expect_value(t, g.message, "Not enough cash.")
	g.cash = 1000
	press(&g, .Action)
	testing.expect(t, has(&g, .Copier_1))
	testing.expect_value(t, g.cash, 940)
	testing.expect_value(t, copy_seconds(&g), 24)
	// The rewinder needs two orders filled.
	items: [len(Upgrade)]Upgrade
	n := shop_items(&g, items[:])
	for i in 0 ..< n {if items[i] == .Rewinder_1 {g.shop_sel = i}}
	press(&g, .Action)
	testing.expect(t, !has(&g, .Rewinder_1))
	// Faster copier II is listed now that I is owned; III is not yet.
	n = shop_items(&g, items[:])
	found2, found3 := false, false
	for i in 0 ..< n {
		if items[i] == .Copier_2 {found2 = true}
		if items[i] == .Copier_3 {found3 = true}
	}
	testing.expect(t, found2 && !found3)
	// Down past the last item is Leave; turning also leaves.
	press(&g, .Turn_Left)
	testing.expect(t, !g.shop)
	testing.expect_value(t, g.facing, Dir.West) // the turn closed the catalogue instead of turning
}

@(test)
one_copy_records_every_blank_deck :: proc(t: ^testing.T) {
	g := playing()
	g.owned += {.Deck_2, .Deck_3}
	g.master_on_shelf = false
	g.lines[0].master_in, g.lines[0].master_at_end = true, false
	go(t, &g, .Blanks)
	press(&g, .Action)
	go(t, &g, .Copy_Deck, 0, 2)
	press(&g, .Action)
	go(t, &g, .Blanks)
	press(&g, .Action)
	go(t, &g, .Copy_Deck, 0, 0)
	press(&g, .Action)
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect(t, g.lines[0].decks[0].recording && g.lines[0].decks[2].recording)
	testing.expect(t, !g.lines[0].decks[1].recording)
	advance(&g, COPY_SECONDS + 0.1)
	testing.expect_value(t, g.copies, 2)
	testing.expect(t, g.lines[0].decks[2].tape == .Copy && g.lines[0].decks[2].at_end)
}

@(test)
rewinder_frees_the_deck :: proc(t: ^testing.T) {
	g := playing()
	g.owned += {.Rewinder_1}
	g.lines[0].decks[0] = {tape = .Copy, at_end = true}
	go(t, &g, .Copy_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Wound)
	testing.expect_value(t, g.lines[0].decks[0].tape, Deck_Tape.Empty)
	go(t, &g, .Sleeve_Table)
	g.sleeve = .Folded
	press(&g, .Action)
	testing.expect_value(t, g.message, "Rewind it first.")
	go(t, &g, .Rewinder)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.None)
	press(&g, .Action)
	testing.expect_value(t, g.message, "It is rewinding.")
	advance(&g, REWIND_SECONDS + 0.1)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Copy)
	// With the rewinder full, a copy at its end rewinds in its deck as before.
	g.held = .None
	g.rewinder[0] = {true, 1}
	g.lines[0].decks[0] = {tape = .Copy, at_end = true}
	go(t, &g, .Copy_Deck)
	press(&g, .Action)
	testing.expect(t, g.lines[0].decks[0].rewind > 0)
}

@(test)
back_room_adds_rows_and_a_copier :: proc(t: ^testing.T) {
	g := playing()
	testing.expect(t, !in_room(&g, 3, GRID_D))
	g.cash, g.orders_filled = 5000, 8
	buy(&g, .Back_Room)
	testing.expect(t, in_room(&g, 3, MAX_D - 1))
	testing.expect_value(t, station_at(&g, 2, MAX_D - 1), Station.Copy_Button)
	testing.expect(t, g.lines[1].master_in && g.lines[1].master_at_end)
	go(t, &g, .Master_Deck, 1)
	press(&g, .Action)
	advance(&g, REWIND_SECONDS + 0.1)
	press(&g, .Action)
	testing.expect_value(t, g.message, "This master stays in its deck.")
	testing.expect_value(t, g.held, Held.None)
}

// With every helper hired, the shop fills orders on its own once the master is in.
@(test)
helpers_run_the_shop :: proc(t: ^testing.T) {
	g := playing()
	g.owned = {.Deck_2, .Deck_3, .Deck_4, .Copier_1, .Copier_2, .Copier_3, .Rewinder_1, .Rewinder_2,
		.Rewinder_4, .Sleeve_Folder, .Box_Folder, .Packer, .Sleever, .Operator}
	g.master_on_shelf = false
	g.lines[0].master_in = true
	advance(&g, 600)
	testing.expect(t, g.shipped >= 5)
	testing.expect(t, g.orders_filled >= 3)
	testing.expect(t, g.copies >= 16 * g.shipped)
}

@(test)
helpers_leave_held_things_alone :: proc(t: ^testing.T) {
	g := playing()
	g.owned = {.Sleeve_Folder, .Box_Folder}
	advance(&g, 10)
	testing.expect_value(t, g.sleeve, Sleeve_State.Folded)
	testing.expect_value(t, g.box, Box_State.Open)
	testing.expect_value(t, g.held, Held.None)
}
