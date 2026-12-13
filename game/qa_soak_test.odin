#+build !js
package game

// Soak tests that hunt for traps: random play through real commands, checking invariants and that the
// hands can always be emptied. Off by default (they take a while); run tools/qa-soak.sh.

import "base:runtime"
import "core:fmt"
import "core:math/rand"
import "core:testing"

QA_SOAK :: #config(QA_SOAK, false)
ON_ACCOUNT :: #config(ON_ACCOUNT, true) // false: the money check as it was before the desk gave credit
SOAK_RUNS :: #config(SOAK_RUNS, 200)
SOAK_STEPS :: #config(SOAK_STEPS, 1500)
SOAK_NO_OPERATOR :: #config(SOAK_NO_OPERATOR, false) // to look past the operator's traps
SOAK_OPERATOR :: #config(SOAK_OPERATOR, false) // every run owns the operator and a random set of other upgrades

// Every station cell in the room now.
station_cells :: proc(g: ^Game, out: [][2]int) -> int {
	n := 0
	for z in 0 ..< depth(g) {
		for x in 0 ..< GRID_W {
			if station_at(g, x, z) != .None && n < len(out) {
				out[n] = {x, z}
				n += 1
			}
		}
	}
	return n
}

// Walks to a station cell and presses Action there; false if it can't be reached.
visit :: proc(t: ^testing.T, g: ^Game, c: [2]int) -> bool {
	if g.shop {press(g, .Turn_Left)}
	if !go_face(t, g, c.x, c.y) {return false}
	press(g, .Action)
	return true
}

// Opens the catalogue and buys line i (whatever it is), then leaves.
shop_line :: proc(t: ^testing.T, g: ^Game, i: int) {
	if g.shop {press(g, .Turn_Left)}
	go(t, g, .Order_Desk)
	press(g, .Action)
	for _ in 0 ..< i {press(g, .Back)}
	press(g, .Action)
	if g.shop {press(g, .Turn_Left)}
}

// Whether the hands are lighter in k than in g: emptied, or fewer of the same kind.
lighter :: proc(g, k: ^Game) -> bool {
	return k.held == .None || (k.held == g.held && k.held_n < g.held_n)
}

// Visits c (after wait) and keeps pressing while the stack in the hands shrinks.
visit_and_unload :: proc(t: ^testing.T, g: ^Game, c: [2]int, wait: f32) -> bool {
	if wait > 0 {advance(g, wait)}
	if !visit(t, g, c) {return false}
	for g.held != .None {
		k := g^
		press(&k, .Action)
		if !lighter(g, &k) {break}
		g^ = k
	}
	return true
}

// A state reached from g within depth visits (each after no wait or a long one) with lighter hands.
lighten :: proc(t: ^testing.T, g, from: ^Game, depth: int) -> (Game, bool) {
	cells: [GRID_W * MAX_D][2]int
	n := station_cells(g, cells[:])
	for wait in ([2]f32{0, 30}) {
		for c in cells[:n] {
			h := g^
			if !visit_and_unload(t, &h, c, wait) {continue}
			if lighter(from, &h) {return h, true}
			if depth > 1 {
				if k, ok := lighten(t, &h, from, depth - 1); ok {return k, true}
			}
		}
	}
	return {}, false
}

// The same, stepping time a quarter second at a time for a minute: a window a helper leaves open.
lighten_in_window :: proc(t: ^testing.T, g: ^Game) -> (Game, bool) {
	cells: [GRID_W * MAX_D][2]int
	n := station_cells(g, cells[:])
	w := g^
	for _ in 0 ..< 240 {
		advance(&w, 0.25)
		for c in cells[:n] {
			h := w
			if visit_and_unload(t, &h, c, 0) && lighter(g, &h) {return h, true}
		}
	}
	return {}, false
}

// Whether the hands can be emptied, setting down a little at a time; timing is true when that needed
// a window a helper leaves open.
can_empty_hands :: proc(t: ^testing.T, g: ^Game) -> (ok, timing: bool) {
	h := g^
	for _ in 0 ..< 16 {
		if h.held == .None {return true, timing}
		if k, found := lighten(t, &h, &h, 2); found {
			h = k
			continue
		}
		if k, found := lighten_in_window(t, &h); found {
			h = k
			timing = true
			continue
		}
		return false, timing
	}
	return h.held == .None, timing
}

dump :: proc(g: ^Game, why: string) {
	fmt.printf("TRAP: %s\n", why)
	fmt.printf("  held %v x%d  cash $%d  orders %d  owned %v\n", g.held, g.held_n, g.cash, g.orders_filled, g.owned)
	fmt.printf("  blanks %d sleeves %d boxes %d cleaners %d  ready %d sleeved %d  sleeve %v box %v (%d)\n",
		g.blanks, g.flat_sleeves, g.flat_boxes, g.cleaners, g.sleeves_ready, g.sleeved_n, g.sleeve, g.box, g.box_tapes)
	for l in 0 ..< line_count(g) {
		ln := &g.lines[l]
		fmt.printf("  line %d: master in %v end %v passes %d copying %.1f decks", l, ln.master_in, ln.master_at_end, g.master_passes[l], ln.copying)
		for d in 0 ..< deck_count(g) {
			dk := ln.decks[d]
			fmt.printf(" [%v end=%v rw=%.1f dirt=%d]", dk.tape, dk.at_end, dk.rewind, g.deck_dirt[l][d])
		}
		fmt.printf("\n")
	}
	fmt.printf("  rewinder %v  shelf master %v (%d)  held passes %d\n", g.rewinder[:rewinder_slots(g)], g.master_on_shelf, g.shelf_passes, g.held_passes)
}

check_invariants :: proc(g: ^Game) -> string {
	switch {
	case (g.held == .None) != (g.held_n == 0):
		return "held and held_n disagree"
	case g.held_n > carry_max(g, g.held):
		return "carrying more than carry_max"
	case g.blanks < 0 || g.flat_sleeves < 0 || g.flat_boxes < 0 || g.cleaners < 0:
		return "a count went negative"
	case g.sleeves_ready < 0 || g.sleeves_ready > SLEEVES_READY_MAX, g.sleeved_n < 0 || g.sleeved_n > SLEEVED_MAX:
		return "a sleeve stack is out of range"
	case g.box_tapes < 0 || g.box_tapes > BOX_TAPES:
		return "box_tapes out of range"
	}
	for l in 0 ..< LINES {
		for d in 0 ..< MAX_DECKS {
			if (l >= line_count(g) || d >= deck_count(g)) && g.lines[l].decks[d].tape != .Empty {
				return "a tape in a deck that isn't there"
			}
		}
	}
	return ""
}

@(test)
soak_random_play :: proc(t: ^testing.T) {
	when !QA_SOAK {return}
	traps, windows := 0, 0
	copies, shipped, with_operator, held_checks := 0, 0, 0, 0
	for run in 0 ..< SOAK_RUNS {
		st := rand.create(u64(run) + 1)
		context.random_generator = runtime.default_random_generator(&st)
		g := playing()
		// Half the runs start rich and well along, to reach the upgrades; the rest from scratch.
		if run % 2 == 1 {
			g.cash = rand.int_max(6000)
			g.orders_filled = rand.int_max(13)
		}
		when SOAK_OPERATOR {
			g.master_on_shelf = false
			g.lines[0].master_in = true
			for u in Upgrade {
				if rand.int_max(2) == 0 {
					g.owned += {u}
					if u == .Back_Room {g.lines[1].master_in = true}
				}
			}
			g.owned += {.Operator}
			// Upgrades owned without what they build on would never happen; fill those in.
			for u in Upgrade {
				if u in g.owned && CATALOGUE[u].has_prev {g.owned += {CATALOGUE[u].prev}}
			}
		}
		cells: [GRID_W * MAX_D][2]int
		break_run := false
		for step in 0 ..< SOAK_STEPS {
			r := rand.int_max(100)
			switch {
			case r < 70:
				n := station_cells(&g, cells[:])
				c := cells[rand.int_max(n)]
				if !visit(t, &g, c) {
					dump(&g, fmt.tprintf("run %d step %d: no way to the station at %v", run, step, c))
					traps += 1
				}
				for rand.int_max(3) == 0 {press(&g, .Action)}
			case r < 80:
				shop_line(t, &g, rand.int_max(SHOP_MAX))
			case:
				advance(&g, rand.float32() * 20)
			}
			when SOAK_NO_OPERATOR {g.owned -= {.Operator}}
			if why := check_invariants(&g); why != "" {
				dump(&g, fmt.tprintf("run %d step %d: %s", run, step, why))
				traps += 1
				break
			}
			if g.held != .None && rand.int_max(10) == 0 {
				held_checks += 1
				ok, timing := can_empty_hands(t, &g)
				switch {
				case !ok:
					dump(&g, fmt.tprintf("run %d step %d: the hands can't be emptied", run, step))
					traps += 1
					break_run = true
				case timing:
					dump(&g, fmt.tprintf("run %d step %d: the hands empty only in a window a helper leaves", run, step))
					windows += 1
					break_run = true
				}
				if break_run {break}
			}
		}
		copies += g.copies
		shipped += g.shipped
		if has(&g, .Operator) {with_operator += 1}
	}
	fmt.printf("soak: %d runs of %d steps, %d traps, %d timing windows\n", SOAK_RUNS, SOAK_STEPS, traps, windows)
	fmt.printf("soak coverage: %d copies made, %d boxes shipped, %d runs owned the operator, %d hands checks\n", copies, shipped, with_operator, held_checks)
	testing.expect_value(t, traps, 0)
}

// Whether the stock and cash on hand can still fill the current order: the supplies it needs, bought
// with the cash if short, a cleaning tape for a dirty deck, and a new master for a worn one.
can_afford_order :: proc(g: ^Game) -> (ok: bool, short: string) {
	need := (order_boxes(g) - g.order_shipped) * BOX_TAPES - g.box_tapes - g.sleeved_n
	cash := g.cash
	buy_for :: proc(have_now, need: int, sp: Supply, cash: ^int) -> bool {
		have := have_now
		for have < need {
			e := SUPPLIES[sp]
			// Short of cash, the pile is used up first and the rest bought on account (December 12, 2026).
			if cash^ < e.price && !ON_ACCOUNT {return false}
			cash^ -= e.price
			have += e.count
		}
		return true
	}
	// The master: worn masters are replaced, at the next price.
	if worn(g.master_passes[0]) && !g.master_on_shelf {
		if cash < master_price(g) && !ON_ACCOUNT {return false, "a new master"}
		cash -= master_price(g)
	}
	if !buy_for(g.blanks, need, .Blanks, &cash) {return false, "blank tapes"}
	if !buy_for(g.flat_sleeves + g.sleeves_ready, need, .Sleeves, &cash) {return false, "flat sleeves"}
	boxes := order_boxes(g) - g.order_shipped - (0 if g.box == .Empty else 1)
	if !buy_for(g.flat_boxes, boxes, .Boxes, &cash) {return false, "flat boxes"}
	return true, ""
}

// The first upgrades a player is likely to buy, checked for leaving the shop unable to fill the next order.
@(test)
soak_money_traps :: proc(t: ^testing.T) {
	when !QA_SOAK {return}
	g := playing()
	// After the first order as the game has it: $100 paid, 16 of each supply used.
	g.cash, g.orders_filled = 100, 1
	g.blanks, g.flat_sleeves, g.flat_boxes = START_BLANKS - 16, START_SLEEVES - 16, START_BOXES - 1
	g.deck_dirt[0][0], g.master_passes[0] = 16, 16
	for u in Upgrade {
		h := g
		buy(&h, u)
		if !has(&h, u) {continue}
		ok, short := can_afford_order(&h)
		fmt.printf("after the first order, buy %v ($%d): %s\n", u, CATALOGUE[u].price, "fine" if ok else fmt.tprintf("TRAP, can't afford %s for order 2", short))
	}
	h := g
	buy_quality(&h)
	ok, short := can_afford_order(&h)
	fmt.printf("after the first order, buy Better copies: %s\n", "fine" if ok else fmt.tprintf("TRAP, can't afford %s", short))
	// The masters: what each costs against what its 40 passes earn, with every deck and Better copies 5.
	for n in 0 ..< 14 {
		h = g
		h.masters_bought = n
		h.quality = 5
		earns := MASTER_PASSES * MAX_DECKS * box_pay(&h) / BOX_TAPES
		fmt.printf("master %d costs $%d; 40 passes on 4 decks earn $%d at Better copies 5\n", n + 1, master_price(&h), earns)
	}
}

// The master economy (December 13, 2026, the user's question whether master prices outgrow earnings): plays
// the money forward one master's life at a time with the game's own prices and pay. Each life is
// MASTER_PASSES COPY presses on every copy deck of one line; the copies become boxes, which pay into orders.
// Supplies and cleaning tapes are bought at catalogue prices as used (on account when short). After each
// life the player buys every unlocked upgrade the cash covers, in catalogue order, then Better copies while
// the cash covers it with the next master's price kept back, then the new master (on account if short).
// Walking and carrying are not modelled: the time printed is machine time alone, a floor.
@(test)
soak_master_economy :: proc(t: ^testing.T) {
	when !QA_SOAK {return}
	g := playing()
	g.cash = 0
	copies := 0 // copies made and not yet boxed
	machine: f32 = 0 // seconds of copying and master rewinding, lines in parallel
	pack_left := [Supply]int{.Blanks = START_BLANKS, .Sleeves = START_SLEEVES, .Boxes = START_BOXES, .Cleaners = START_CLEANERS}
	use :: proc(g: ^Game, left: ^[Supply]int, sp: Supply, n: int) {
		for _ in 0 ..< n {
			if left[sp] == 0 {
				g.cash -= SUPPLIES[sp].price
				left[sp] = SUPPLIES[sp].count
			}
			left[sp] -= 1
		}
	}
	fmt.printf("life  line decks quality  master$  earned  cash-after  orders  machine-h\n")
	life := 0
	losing := 0
	for life < 60 {
		for l in 0 ..< line_count(&g) {
			life += 1
			before := g.cash
			made := MASTER_PASSES * deck_count(&g)
			use(&g, &pack_left, .Blanks, made)
			use(&g, &pack_left, .Sleeves, made)
			g.cash -= (made + HEAD_COPIES - 1) / HEAD_COPIES * SUPPLIES[.Cleaners].price / SUPPLIES[.Cleaners].count
			copies += made
			for copies >= BOX_TAPES {
				copies -= BOX_TAPES
				use(&g, &pack_left, .Boxes, 1)
				g.cash += box_pay(&g)
				g.order_shipped += 1
				if g.order_shipped >= order_boxes(&g) {
					g.order_shipped = 0
					g.orders_filled += 1
				}
			}
			if l == line_count(&g) - 1 {
				machine += f32(MASTER_PASSES) * (copy_seconds(&g) + rewind_seconds(&g))
			}
			earned := g.cash - before
			for u in Upgrade {
				if !has(&g, u) && unlocked(&g, u) && g.cash >= CATALOGUE[u].price {
					g.cash -= CATALOGUE[u].price
					g.owned += {u}
				}
			}
			for g.cash - quality_price(&g) >= master_price(&g) {
				g.cash -= quality_price(&g)
				g.quality += 1
			}
			price := master_price(&g)
			if price > earned {losing += 1}
			g.cash -= price
			g.masters_bought += 1
			fmt.printf("%4d  %4d %5d %7d %8d %7d %11d %7d %10.1f\n", life, l + 1, deck_count(&g), g.quality, price, earned, g.cash, g.orders_filled, machine / 3600)
		}
	}
	fmt.printf("lives whose next master cost more than the life earned: %d of %d\n", losing, life)
}
