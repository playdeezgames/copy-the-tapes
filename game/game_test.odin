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
	for g.held != .None {press(&g, .Action)} // they go back, one a press
	testing.expect_value(t, g.held, Held.None)
	testing.expect_value(t, g.blanks, START_BLANKS)
	go(t, &g, .Sleeve_Table)
	for _ in 0 ..< SLEEVE_FOLDS {press(&g, .Action)}
	testing.expect_value(t, g.sleeve, Sleeve_State.Empty)
	testing.expect_value(t, g.sleeves_ready, 1)
	go(t, &g, .Blanks)
	press(&g, .Action)
	go(t, &g, .Sleeve_Table)
	press(&g, .Action)
	testing.expect_value(t, g.message, "That tape is blank. Copy it first.")
	testing.expect_value(t, g.sleeves_ready, 1)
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
		for g.held_n > 1 {press(&g, .Action)} // one deck: keep one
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
	testing.expect_value(t, g.cash, 300) // a box pays the same whatever the order (December 12, 2026)
	testing.expect_value(t, order_boxes(&g), 2) // the fourth order wants two boxes
	ship_one(t, &g)
	testing.expect_value(t, g.orders_filled, 3)
	testing.expect_value(t, g.order_shipped, 1)
	ship_one(t, &g)
	testing.expect_value(t, g.orders_filled, 4)
	testing.expect_value(t, g.cash, 300 + 2 * 100)
}

@(test)
better_copies_raise_box_pay :: proc(t: ^testing.T) {
	g := playing()
	buy_quality(&g)
	testing.expect_value(t, g.message, "Not enough cash.")
	testing.expect_value(t, g.quality, 0)
	g.cash = 1000
	testing.expect_value(t, quality_price(&g), QUALITY_PRICE)
	buy_quality(&g)
	testing.expect_value(t, g.quality, 1)
	testing.expect_value(t, g.cash, 1000 - QUALITY_PRICE)
	testing.expect_value(t, box_pay(&g), BOX_PAY + QUALITY_PAY)
	testing.expect_value(t, quality_price(&g), QUALITY_PRICE * 8 / 5) // each level costs more
	before := g.cash
	ship_one(t, &g)
	testing.expect_value(t, g.cash, before + BOX_PAY + QUALITY_PAY)
}

// Puts the master in line 0's deck, rewound, with passes played, and a blank in deck 0.
ready_to_copy :: proc(g: ^Game, passes: int) {
	g.master_on_shelf = false
	g.lines[0].master_in, g.lines[0].master_at_end = true, false
	g.master_passes[0] = passes
	g.lines[0].decks[0].tape = .Blank
}

@(test)
dirty_heads_refuse_until_cleaned :: proc(t: ^testing.T) {
	g := playing()
	ready_to_copy(&g, 0)
	g.deck_dirt[0][0] = HEAD_COPIES - 1
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	advance(&g, COPY_SECONDS + 0.1)
	testing.expect_value(t, g.deck_dirt[0][0], HEAD_COPIES) // the copy that made it dirty still counts
	testing.expect(t, dirty(&g, 0, 0))
	g.lines[0].decks[0] = {} // the copy taken away
	g.lines[0].master_at_end = false
	go(t, &g, .Blanks)
	press(&g, .Action)
	go(t, &g, .Copy_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.message, "The heads are dirty. Run a cleaning tape.")
	testing.expect_value(t, g.held, Held.Blank) // refused
	g.held, g.held_n = .None, 0
	// A blank already in a dirty deck is not copied either.
	g.lines[0].decks[0].tape = .Blank
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect_value(t, g.message, "The heads are dirty. Run a cleaning tape.")
	testing.expect_value(t, g.lines[0].copying, 0)
	g.lines[0].decks[0].tape = .Empty
	// No cleaning tapes to start; three are bought.
	go(t, &g, .Cleaners)
	press(&g, .Action)
	testing.expect_value(t, g.message, "Out of cleaning tapes. Buy more at the order desk.")
	g.cash = 10
	restock(&g, .Cleaners)
	testing.expect_value(t, g.cleaners, 3)
	testing.expect_value(t, g.cash, 4)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Cleaner)
	testing.expect_value(t, g.held_n, 1) // one copy deck
	go(t, &g, .Copy_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.lines[0].decks[0].tape, Deck_Tape.Cleaner)
	press(&g, .Action)
	testing.expect_value(t, g.message, "It is cleaning.")
	advance(&g, CLEAN_SECONDS + 0.1)
	testing.expect_value(t, g.lines[0].decks[0].tape, Deck_Tape.Empty) // used up
	testing.expect_value(t, g.deck_dirt[0][0], 0)
	testing.expect_value(t, g.cleaners, 2)
	// A clean deck refuses a cleaning tape.
	go(t, &g, .Cleaners)
	press(&g, .Action)
	go(t, &g, .Copy_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.message, "The heads are clean.")
}

@(test)
master_wears_out_and_is_replaced :: proc(t: ^testing.T) {
	g := playing()
	ready_to_copy(&g, MASTER_PASSES - 1)
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect(t, g.lines[0].copying > 0) // the last pass
	testing.expect_value(t, g.master_passes[0], MASTER_PASSES)
	advance(&g, COPY_SECONDS + REWIND_SECONDS + 0.2)
	go(t, &g, .Master_Deck)
	press(&g, .Action) // rewind
	advance(&g, REWIND_SECONDS + 0.1)
	g.lines[0].decks[0] = {tape = .Blank}
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect_value(t, g.message, "The master is worn out. Buy a new one at the order desk.")
	testing.expect_value(t, g.lines[0].copying, 0)
	// A new one, on the shelf; another can't be bought while it waits there.
	g.cash = 200
	testing.expect_value(t, master_price(&g), MASTER_PRICE)
	buy_master(&g)
	testing.expect(t, g.master_on_shelf)
	testing.expect_value(t, g.cash, 200 - MASTER_PRICE)
	testing.expect_value(t, master_price(&g), MASTER_PRICE * 3 / 2)
	buy_master(&g)
	testing.expect_value(t, g.message, "A master is on the shelf already.")
	testing.expect_value(t, g.masters_bought, 1)
	// Not while holding one either (found by the soak test): the held one would have nowhere to go.
	h := g
	h.master_on_shelf = false
	h.held, h.held_n = .Master, 1
	buy_master(&h)
	testing.expect_value(t, h.message, "Put down the master you are holding first.")
	testing.expect(t, !h.master_on_shelf)
	// Swap: the worn one out of the deck, onto the shelf (thrown out), the new one into the hands.
	go(t, &g, .Master_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Master)
	go(t, &g, .Master_Shelf)
	press(&g, .Action)
	testing.expect_value(t, g.message, "Threw out the worn master. Took the new one.")
	testing.expect_value(t, g.held, Held.Master)
	testing.expect_value(t, g.held_passes, 0)
	testing.expect(t, !g.master_on_shelf)
	go(t, &g, .Master_Deck)
	press(&g, .Action)
	testing.expect_value(t, g.master_passes[0], 0)
	go(t, &g, .Copy_Button)
	press(&g, .Action)
	testing.expect(t, g.lines[0].copying > 0)
	testing.expect_value(t, g.master_passes[0], 1)
}

@(test)
back_room_master_comes_out_only_when_worn :: proc(t: ^testing.T) {
	g := playing()
	g.cash = 2000
	g.orders_filled = 8
	buy(&g, .Back_Room)
	g.lines[1].master_at_end = false
	go(t, &g, .Master_Deck, 1)
	press(&g, .Action)
	testing.expect_value(t, g.message, "This master stays in its deck.")
	g.master_passes[1] = MASTER_PASSES
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Master)
	testing.expect(t, !g.lines[1].master_in)
}

// Moves the catalogue's selection to an upgrade; false if it is not listed.
select :: proc(g: ^Game, u: Upgrade) -> bool {
	items: [SHOP_MAX]Shop_Item
	n := shop_items(g, items[:])
	for i in 0 ..< n {
		if items[i].kind == .Upgrade && items[i].upgrade == u {
			g.shop_sel = i
			return true
		}
	}
	return false
}

@(test)
catalogue_buys_what_is_unlocked_and_affordable :: proc(t: ^testing.T) {
	g := playing()
	go(t, &g, .Order_Desk)
	press(&g, .Action)
	testing.expect(t, g.shop)
	testing.expect(t, select(&g, .Copier_1))
	press(&g, .Action) // no cash
	testing.expect_value(t, g.message, "Not enough cash.")
	g.cash = 1000
	press(&g, .Action)
	testing.expect(t, has(&g, .Copier_1))
	testing.expect_value(t, g.cash, 940)
	testing.expect_value(t, copy_seconds(&g), 24)
	// The rewinder needs two orders filled.
	testing.expect(t, select(&g, .Rewinder_1))
	press(&g, .Action)
	testing.expect(t, !has(&g, .Rewinder_1))
	// Faster copier II is listed now that I is owned; III is not yet.
	testing.expect(t, select(&g, .Copier_2) && !select(&g, .Copier_3))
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
	g.sleeves_ready = 1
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
	g.held, g.held_n = .None, 0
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
	g.blanks, g.flat_sleeves, g.flat_boxes = 1000, 1000, 100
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
	testing.expect(t, g.sleeves_ready >= 2) // one at a time, onto the stack
	testing.expect_value(t, g.flat_sleeves, START_SLEEVES - g.sleeves_ready - (1 if g.sleeve == .Flat else 0))
	testing.expect_value(t, g.box, Box_State.Open)
	testing.expect_value(t, g.flat_boxes, START_BOXES - 1)
	testing.expect_value(t, g.held, Held.None)
}

@(test)
supplies_run_out_and_restock :: proc(t: ^testing.T) {
	g := playing()
	testing.expect_value(t, g.blanks, 24)
	testing.expect_value(t, g.flat_sleeves, 20)
	testing.expect_value(t, g.flat_boxes, 10)
	g.blanks = 1
	go(t, &g, .Blanks)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Blank)
	testing.expect_value(t, g.held_n, 1) // all there was
	testing.expect_value(t, g.blanks, 0)
	press(&g, .Action) // back on the shelf
	testing.expect_value(t, g.blanks, 1)
	press(&g, .Action)
	g.held, g.held_n = .None, 0 // used
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.None)
	testing.expect_value(t, g.message, "Out of blank tapes. Buy more at the order desk.")
	// The catalogue's first lines restock: 12 blanks $6, 20 sleeves $5, 10 boxes $5.
	g.cash = 16
	go(t, &g, .Order_Desk)
	press(&g, .Action)
	g.shop_sel = 0
	press(&g, .Action)
	testing.expect_value(t, g.blanks, 12)
	testing.expect_value(t, g.cash, 10)
	g.shop_sel = 1
	press(&g, .Action)
	testing.expect_value(t, g.flat_sleeves, 40)
	g.shop_sel = 2
	press(&g, .Action)
	testing.expect_value(t, g.flat_boxes, 20)
	testing.expect_value(t, g.cash, 0)
	press(&g, .Action)
	testing.expect_value(t, g.message, "Not enough cash.")
	testing.expect_value(t, g.flat_boxes, 20)
}

@(test)
sleeve_table_stacks_sleeves :: proc(t: ^testing.T) {
	g := playing()
	for _ in 0 ..< 3 {
		go(t, &g, .Sleeves)
		press(&g, .Action)
		go(t, &g, .Sleeve_Table)
		press(&g, .Action)
		press(&g, .Action) // a flat sleeve is being folded: no second one on top of it
		testing.expect_value(t, g.held, Held.None)
		for _ in 1 ..< SLEEVE_FOLDS {press(&g, .Action)}
	}
	testing.expect_value(t, g.sleeves_ready, 3)
	testing.expect_value(t, g.flat_sleeves, START_SLEEVES - 3)
	g.held, g.held_n = .Copy, 1
	press(&g, .Action)
	testing.expect_value(t, g.sleeved_n, 1)
	testing.expect_value(t, g.sleeves_ready, 2)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Sleeved)
	// The stack is full at SLEEVES_READY_MAX.
	g.held, g.held_n, g.sleeves_ready = .Flat_Sleeve, 1, SLEEVES_READY_MAX
	press(&g, .Action)
	testing.expect_value(t, g.message, "No room for another sleeve.")
	testing.expect_value(t, g.held, Held.Flat_Sleeve)
}

@(test)
version_2_save_reads_with_new_supplies :: proc(t: ^testing.T) {
	g := new_game()
	g.version = 2
	g.sleeve = .Folded
	testing.expect(t, save_ok(&g, V2_SIZE))
	testing.expect_value(t, g.version, SAVE_VERSION)
	testing.expect_value(t, g.sleeve, Sleeve_State.Empty)
	testing.expect_value(t, g.sleeves_ready, 1)
	testing.expect_value(t, g.blanks, START_BLANKS)
	// A version 3 save: a sleeved copy in the working spot joins the sleeved stack; the hands get a count.
	g.version, g.sleeve, g.held, g.held_n = 3, .Sleeved, .Copy, 0
	testing.expect(t, save_ok(&g, V3_SIZE))
	testing.expect_value(t, g.sleeved_n, 1)
	testing.expect_value(t, g.held_n, 1)
	testing.expect(t, save_ok(&g, size_of(Game)))
	// A version 4 save: the money sinks start fresh.
	g.version = 4
	testing.expect(t, save_ok(&g, V4_SIZE))
	testing.expect_value(t, g.version, SAVE_VERSION)
	testing.expect_value(t, g.quality, 0)
	testing.expect_value(t, g.master_passes[0], 0)
	g.version = 1
	testing.expect(t, !save_ok(&g, size_of(Game)))
}

@(test)
blanks_no_more_than_decks :: proc(t: ^testing.T) {
	g := playing()
	go(t, &g, .Blanks)
	press(&g, .Action)
	testing.expect_value(t, g.held_n, 1) // one copy deck
	press(&g, .Action)
	g.owned += {.Deck_2, .Deck_3, .Deck_4, .Back_Room}
	press(&g, .Action)
	testing.expect_value(t, g.held_n, CARRY_MAX) // eight decks, but the hands hold four
}

@(test)
carry_several_tapes :: proc(t: ^testing.T) {
	g := playing()
	g.owned += {.Deck_2, .Deck_3}
	go(t, &g, .Blanks)
	press(&g, .Action) // empty hands take a blank for each copy deck: three
	testing.expect_value(t, g.held_n, 3)
	press(&g, .Action) // holding blanks, a press puts one back
	testing.expect_value(t, g.held_n, 2)
	press(&g, .Action)
	press(&g, .Action)
	press(&g, .Action) // all back, then all three again
	testing.expect_value(t, g.held_n, 3)
	testing.expect_value(t, g.blanks, START_BLANKS - 3)
	for d in 0 ..< 3 {
		go(t, &g, .Copy_Deck, 0, d)
		press(&g, .Action)
	}
	testing.expect_value(t, g.held, Held.None)
	testing.expect_value(t, g.lines[0].decks[2].tape, Deck_Tape.Blank)
	// Copies come out onto each other, and go into sleeves one press each.
	for d in 0 ..< 3 {g.lines[0].decks[d] = {tape = .Copy}}
	for d in 0 ..< 3 {
		go(t, &g, .Copy_Deck, 0, d)
		press(&g, .Action)
	}
	testing.expect_value(t, g.held, Held.Copy)
	testing.expect_value(t, g.held_n, 3)
	g.sleeves_ready = 2
	go(t, &g, .Sleeve_Table)
	for _ in 0 ..< 3 {press(&g, .Action)}
	testing.expect_value(t, g.message, "Fold a sleeve for it first.")
	testing.expect_value(t, g.sleeved_n, 2)
	testing.expect_value(t, g.held_n, 1)
	// The last copy goes back in a deck; then both sleeved copies come up together.
	go(t, &g, .Copy_Deck, 0, 0)
	press(&g, .Action)
	go(t, &g, .Sleeve_Table)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.Sleeved)
	testing.expect_value(t, g.held_n, 2)
	press(&g, .Action) // one goes back
	testing.expect_value(t, g.held_n, 1)
	testing.expect_value(t, g.sleeved_n, 1)
	// The stuck case the user found: blanks in hand, every deck holding a copy. The shelf takes them back.
	g.held, g.held_n = .Blank, 2
	go(t, &g, .Blanks)
	press(&g, .Action)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.None)
	g.held, g.held_n = .Sleeved, 1
	g.box, g.box_tapes = .Open, 0
	go(t, &g, .Box_Table)
	press(&g, .Action)
	testing.expect_value(t, g.box_tapes, 1)
	testing.expect_value(t, g.held, Held.None)
}

// The QA pass (December 12, 2026): buying the second copy deck after order 1 left $10, short of order 2's
// sleeves. An empty pile the cash can't cover now goes on account.
@(test)
supplies_on_account_when_out :: proc(t: ^testing.T) {
	g := playing()
	g.cash, g.orders_filled = 100, 1
	buy(&g, .Deck_2)
	testing.expect_value(t, g.cash, 10)
	g.flat_sleeves = 4
	restock(&g, .Sleeves) // the cash covers it: an ordinary purchase
	testing.expect_value(t, g.cash, 5)
	g.cash, g.flat_sleeves = 4, 4
	restock(&g, .Sleeves)
	testing.expect_value(t, g.message, "Not enough cash.") // sleeves left: no credit yet
	g.flat_sleeves = 0
	g.held, g.held_n = .Flat_Sleeve, 1
	restock(&g, .Sleeves)
	testing.expect_value(t, g.message, "Not enough cash.") // one in the hands counts
	g.held, g.held_n = .None, 0
	restock(&g, .Sleeves)
	testing.expect_value(t, g.flat_sleeves, 20)
	testing.expect_value(t, g.cash, -1)
	testing.expect_value(t, g.message, "On account: 20 flat sleeves. Owed $1.")
	g.cash = -1
	buy(&g, .Copier_1)
	testing.expect(t, !has(&g, .Copier_1)) // upgrades need the cash in hand
	ship_one(t, &g)
	testing.expect_value(t, g.cash, -1 + BOX_PAY) // the order pays the debt off
}

@(test)
master_on_account_only_without_a_good_one :: proc(t: ^testing.T) {
	g := playing()
	ready_to_copy(&g, 0)
	buy_master(&g)
	testing.expect_value(t, g.message, "Not enough cash.") // the one in the deck still copies
	g.master_passes[0] = MASTER_PASSES
	buy_master(&g)
	testing.expect(t, g.master_on_shelf)
	testing.expect_value(t, g.cash, -MASTER_PRICE)
}

@(test)
operator_leaves_spots_while_you_carry_copies :: proc(t: ^testing.T) {
	g := playing()
	g.owned += {.Operator, .Rewinder_1}
	g.master_on_shelf = false
	g.lines[0].master_in = true
	g.held, g.held_n = .Copy, 1
	advance(&g, 5)
	testing.expect_value(t, g.lines[0].decks[0].tape, Deck_Tape.Empty) // left free for the copy
	g.lines[0].decks[0] = {tape = .Copy, at_end = true}
	g.held = .Wound
	advance(&g, 1)
	testing.expect(t, !g.rewinder[0].full) // the rewinder slot left free too
	g.held, g.held_n = .None, 0
	g.lines[0].decks[0] = {}
	advance(&g, 2)
	testing.expect_value(t, g.lines[0].decks[0].tape, Deck_Tape.Blank) // hands empty: back to work
}

@(test)
rewinder_takes_a_rewound_copy_back :: proc(t: ^testing.T) {
	g := playing()
	g.owned += {.Rewinder_2}
	g.owned += {.Rewinder_1}
	g.rewinder[0] = {true, 0}
	g.rewinder[1] = {true, 0}
	go(t, &g, .Rewinder)
	press(&g, .Action) // empty hands take both
	testing.expect_value(t, g.held, Held.Copy)
	testing.expect_value(t, g.held_n, 2)
	press(&g, .Action) // holding copies, a press puts one back
	testing.expect_value(t, g.held_n, 1)
	testing.expect(t, g.rewinder[0].full && g.rewinder[0].t == 0)
	press(&g, .Action)
	testing.expect_value(t, g.held, Held.None)
	press(&g, .Action)
	testing.expect_value(t, g.held_n, 2)
}

// Master prices climb by 3/2 and stop at MASTER_PRICE_MAX (the user, December 13, 2026), never wrapping.
@(test)
master_price_capped :: proc(t: ^testing.T) {
	g := playing()
	want := [?]int{50, 75, 112, 168, 252, 378, 400, 400}
	for w, n in want {
		g.masters_bought = n
		testing.expect_value(t, master_price(&g), w)
	}
	g.masters_bought = 1_000_000
	testing.expect_value(t, master_price(&g), MASTER_PRICE_MAX)
}

// Counts read right with one of a thing (December 14, 2026).
@(test)
counts_take_the_singular :: proc(t: ^testing.T) {
	g := playing()
	g.sleeves_ready, g.sleeved_n = 1, 1
	g.px, g.pz, g.facing = 1, 4, .West
	testing.expect_value(t, describe(&g), "Sleeve table: 1 sleeve ready, 1 sleeved copy.")
	g.sleeves_ready, g.sleeved_n = 2, 0
	testing.expect_value(t, describe(&g), "Sleeve table: 2 sleeves ready, 0 sleeved copies.")
	g.shelf_passes = MASTER_PASSES - 1
	g.px, g.pz, g.facing = 0, 1, .North
	testing.expect_value(t, describe(&g), "Master's shelf: the master, 1 copy left in it.")
}
