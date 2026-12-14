#+build !js
package game

// A playthrough by a scripted player (December 14, 2026, the user's "do a good playthrough for me"): every
// move is a real command at a human pace, and the player picks its next job from what it sees, as a
// careful first-time player would. It keeps the copier busy, folds sleeves and boxes while it copies, buys
// upgrades in a sensible order when the cash allows, restocks piles that run out, cleans dirty heads and
// replaces worn masters. It logs each order's time and money, the purchases, how long it stood waiting,
// and every refusal it met. Off by default; run tools/qa-play.sh.

import "core:fmt"
import "core:testing"

PACE :: f32(#config(PLAY_PACE_MS, 300)) / 1000 // seconds of game time a key press costs the player
PLAY_ORDERS :: #config(PLAY_ORDERS, 10) // stop after this many orders
PLAY_HOURS :: #config(PLAY_HOURS, 6) // or after this much game time

Play_Log :: struct {
	presses:   int,
	waited:    f32, // seconds with nothing useful to do
	refusals:  map[string]int,
	last_copy: f32, // game time the copies count last went up
	copies:    int,
}

// One key press at the human pace; a refusal is counted by its message.
pp :: proc(g: ^Game, lg: ^Play_Log, cmd: Command) {
	g.sound_count = 0
	press(g, cmd)
	lg.presses += 1
	for s in g.sounds[:g.sound_count] {
		if s == .Bump {lg.refusals[fmt.aprint(g.message)] += 1} // keys freed at the end
	}
	advance(g, PACE)
}

wait :: proc(g: ^Game, lg: ^Play_Log, secs: f32) {
	advance(g, secs)
	lg.waited += secs
}

// Walks to stand next to cell (sx, sz) and face it, a press at a time.
walk_face :: proc(g: ^Game, lg: ^Play_Log, sx, sz: int) -> bool {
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
	if goal.x < 0 {return false}
	path: [GRID_W * MAX_D][2]int
	n := 0
	for c := goal; c != {g.px, g.pz}; {
		path[n] = c
		n += 1
		p := prev[c.y][c.x]
		c = {p % GRID_W, p / GRID_W}
	}
	for i := n - 1; i >= 0; i -= 1 {
		turn_to(g, lg, path[i].x - g.px, path[i].y - g.pz)
		pp(g, lg, .Forward)
	}
	turn_to(g, lg, sx - g.px, sz - g.pz)
	fx, fz := faced(g)
	return fx == sx && fz == sz
}

turn_to :: proc(g: ^Game, lg: ^Play_Log, dx, dz: int) {
	for _ in 0 ..< 4 {
		if DIR_DX[g.facing] == dx && DIR_DZ[g.facing] == dz {return}
		// The shorter way round, as a person would turn.
		left := turn(g.facing, -1)
		pp(g, lg, .Turn_Left if DIR_DX[left] == dx && DIR_DZ[left] == dz else .Turn_Right)
	}
}

// Walks to a station (on line 0 and deck d where that matters) and presses Action there.
use_at :: proc(g: ^Game, lg: ^Play_Log, s: Station, d := 0) -> bool {
	for z in 0 ..< depth(g) {
		for x in 0 ..< GRID_W {
			sp := spot_at(g, x, z)
			if sp.st != s {continue}
			if (s == .Copy_Deck || s == .Master_Deck || s == .Copy_Button) && (sp.line != 0 || sp.deck != d) {continue}
			if !walk_face(g, lg, x, z) {return false}
			pp(g, lg, .Action)
			return true
		}
	}
	return false
}

// Buys one catalogue line at the order desk, then steps away from it.
shop_buy :: proc(g: ^Game, lg: ^Play_Log, want: Shop_Item) -> bool {
	if !use_at(g, lg, .Order_Desk) {return false}
	items: [SHOP_MAX]Shop_Item
	n := shop_items(g, items[:])
	ok := false
	for i in 0 ..< n {
		if items[i] != want {continue}
		for _ in 0 ..< i {pp(g, lg, .Back)}
		cash, owned, q, mb := g.cash, g.owned, g.quality, g.masters_bought
		pp(g, lg, .Action)
		ok = g.cash != cash || g.owned != owned || g.quality != q || g.masters_bought != mb
		break
	}
	if g.shop {pp(g, lg, .Turn_Left)}
	return ok
}

WISHLIST := [?]Upgrade {
	.Deck_2, .Copier_1, .Rewinder_1, .Sleeve_Folder, .Copier_2, .Deck_3, .Box_Folder, .Rewinder_2,
	.Packer, .Copier_3, .Deck_4, .Sleever, .Rewinder_4, .Back_Room, .Operator,
}

Bought :: struct {
	what:  string,
	price: int,
	order: int,
	time:  f32,
}

// The next upgrade a careful player wants, whether or not they can pay yet.
next_want :: proc(g: ^Game) -> (Upgrade, bool) {
	for u in WISHLIST {
		if !has(g, u) && listed(g, u) && unlocked(g, u) {return u, true}
	}
	return {}, false
}

line_idle :: proc(g: ^Game) -> bool {
	ln := &g.lines[0]
	return ln.copying == 0
}

any_deck :: proc(g: ^Game, want: proc(g: ^Game, d: int) -> bool) -> (int, bool) {
	for d in 0 ..< deck_count(g) {if want(g, d) {return d, true}}
	return 0, false
}

deck_loadable :: proc(g: ^Game, d: int) -> bool {
	dk := &g.lines[0].decks[d]
	return dk.tape == .Empty && !dirty(g, 0, d)
}
deck_dirty_empty :: proc(g: ^Game, d: int) -> bool {
	dk := &g.lines[0].decks[d]
	return dk.tape == .Empty && dirty(g, 0, d)
}
deck_copy_wound :: proc(g: ^Game, d: int) -> bool {
	dk := &g.lines[0].decks[d]
	return dk.tape == .Copy && dk.at_end && dk.rewind == 0
}
deck_copy_ready :: proc(g: ^Game, d: int) -> bool {
	dk := &g.lines[0].decks[d]
	return dk.tape == .Copy && !dk.at_end && dk.rewind == 0
}
deck_blank :: proc(g: ^Game, d: int) -> bool {
	dk := &g.lines[0].decks[d]
	return dk.tape == .Blank
}

rewound_in_rewinder :: proc(g: ^Game) -> bool {
	for i in 0 ..< rewinder_slots(g) {if g.rewinder[i].full && g.rewinder[i].t == 0 {return true}}
	return false
}

supply_item :: proc(sp: Supply) -> Shop_Item {return {kind = .Supply, supply = sp}}

// Fetches from a pile, buying more first when it is out.
fetch :: proc(g: ^Game, lg: ^Play_Log, s: Station, sp: Supply) {
	if stock(g, sp)^ == 0 {shop_buy(g, lg, supply_item(sp))}
	use_at(g, lg, s)
}

// Puts what the hands hold where it goes; false if nothing took it.
deliver :: proc(g: ^Game, lg: ^Play_Log) -> bool {
	held, n := g.held, g.held_n
	#partial switch g.held {
	case .Master:
		if !g.lines[0].master_in && !worn(g.held_passes) {use_at(g, lg, .Master_Deck)} else {use_at(g, lg, .Master_Shelf)}
	case .Blank:
		if d, ok := any_deck(g, deck_loadable); ok && line_idle(g) {use_at(g, lg, .Copy_Deck, d)} else {use_at(g, lg, .Blanks)}
	case .Cleaner:
		if d, ok := any_deck(g, deck_dirty_empty); ok {use_at(g, lg, .Copy_Deck, d)} else {use_at(g, lg, .Cleaners)}
	case .Wound:
		use_at(g, lg, .Rewinder)
	case .Copy:
		if g.sleeves_ready > 0 && g.sleeved_n < SLEEVED_MAX {
			use_at(g, lg, .Sleeve_Table)
		} else if has(g, .Rewinder_1) && rewinder_free(g) >= 0 {
			use_at(g, lg, .Rewinder) // parked until a sleeve is folded
		} else {
			return false
		}
	case .Sleeved:
		if g.box == .Open && g.box_tapes < BOX_TAPES {use_at(g, lg, .Box_Table)} else {use_at(g, lg, .Sleeve_Table)}
	case .Flat_Sleeve:
		if g.sleeve != .Flat && g.sleeves_ready < SLEEVES_READY_MAX {use_at(g, lg, .Sleeve_Table)} else {use_at(g, lg, .Sleeves)}
	case .Flat_Box:
		if g.box == .Empty {use_at(g, lg, .Box_Table)} else {use_at(g, lg, .Flat_Boxes)}
	case .Full_Box:
		if g.belt > 0 {return false}
		use_at(g, lg, .Belt)
	}
	return g.held != held || g.held_n != n
}

// One job with empty hands; false if there was nothing worth doing.
job :: proc(g: ^Game, lg: ^Play_Log, bought: ^[dynamic]Bought) -> bool {
	ln := &g.lines[0]
	// A box to finish and ship.
	switch {
	case g.box == .Taped && g.belt == 0:
		use_at(g, lg, .Box_Table)
		return true
	case g.box == .Closed, g.box == .Open && g.box_tapes >= BOX_TAPES:
		use_at(g, lg, .Box_Table)
		return true
	}
	// The master: replace a worn one, rewind it, start the copy.
	if ln.master_in && worn(g.master_passes[0]) && line_idle(g) && ln.master_rewind == 0 {
		if !g.master_on_shelf {
			p := master_price(g)
			if shop_buy(g, lg, {kind = .Master}) {append(bought, Bought{"new master", p, g.orders_filled, g.time})}
		}
		use_at(g, lg, .Master_Deck)
		return true
	}
	if !ln.master_in && !g.lines[0].master_in {
		if g.master_on_shelf {
			use_at(g, lg, .Master_Shelf)
			return true
		}
	}
	if ln.master_in && ln.master_at_end && ln.master_rewind == 0 && line_idle(g) {
		use_at(g, lg, .Master_Deck)
		return true
	}
	// Copies off the decks.
	if d, ok := any_deck(g, deck_copy_wound); ok {
		use_at(g, lg, .Copy_Deck, d)
		return true
	}
	if d, ok := any_deck(g, deck_copy_ready); ok && (g.sleeves_ready > 0 || has(g, .Rewinder_1)) {
		use_at(g, lg, .Copy_Deck, d)
		return true
	}
	if rewound_in_rewinder(g) && g.sleeves_ready > 0 && g.sleeved_n < SLEEVED_MAX && !has(g, .Sleever) {
		use_at(g, lg, .Rewinder)
		return true
	}
	// Start a copy once every deck that can take a blank has one.
	if line_idle(g) && master_ready(g, 0) && !worn(g.master_passes[0]) {
		if _, ok := any_deck(g, deck_loadable); ok {
			fetch(g, lg, .Blanks, .Blanks)
			return true
		}
		if _, ok := any_deck(g, deck_dirty_empty); ok {
			fetch(g, lg, .Cleaners, .Cleaners)
			return true
		}
		if _, ok := any_deck(g, deck_blank); ok {
			use_at(g, lg, .Copy_Button)
			return true
		}
	}
	// Shopping, once the copier is running: the next upgrade on the list, then Better copies with a new master's price kept back.
	if u, ok := next_want(g); ok && g.cash >= CATALOGUE[u].price {
		if shop_buy(g, lg, {upgrade = u}) {append(bought, Bought{CATALOGUE[u].name, CATALOGUE[u].price, g.orders_filled, g.time})}
		return true
	}
	if _, ok := next_want(g); !ok && g.cash >= quality_price(g) + master_price(g) {
		p := quality_price(g)
		if shop_buy(g, lg, {kind = .Quality}) {append(bought, Bought{fmt.tprintf("Better copies %d", g.quality), p, g.orders_filled, g.time})}
		return true
	}
	// Sleeved copies into an open box.
	if g.sleeved_n > 0 && g.box == .Open && g.box_tapes < BOX_TAPES && !has(g, .Sleever) {
		use_at(g, lg, .Sleeve_Table)
		return true
	}
	// Work while it copies: sleeves, then the box.
	if !has(g, .Sleeve_Folder) {
		if g.sleeve == .Flat {
			use_at(g, lg, .Sleeve_Table)
			return true
		}
		if g.sleeves_ready < 4 {
			fetch(g, lg, .Sleeves, .Sleeves)
			return true
		}
	}
	if !has(g, .Box_Folder) {
		if g.box == .Flat {
			use_at(g, lg, .Box_Table)
			return true
		}
		if g.box == .Empty {
			fetch(g, lg, .Flat_Boxes, .Boxes)
			return true
		}
	}
	// Helpers' piles: keep them stocked.
	if has(g, .Sleeve_Folder) && g.flat_sleeves == 0 {shop_buy(g, lg, supply_item(.Sleeves)); return true}
	if has(g, .Box_Folder) && g.flat_boxes == 0 {shop_buy(g, lg, supply_item(.Boxes)); return true}
	return false
}

fmt_time :: proc(s: f32) -> string {
	return fmt.tprintf("%d:%02d", int(s) / 60, int(s) % 60)
}

@(test)
soak_playthrough :: proc(t: ^testing.T) {
	when !QA_SOAK {return}
	g := playing()
	lg: Play_Log
	bought: [dynamic]Bought
	fmt.printf("order  boxes  at      took    cash  presses  waited  copies\n")
	last_order, last_t, last_p, last_w := 0, f32(0), 0, f32(0)
	stuck := false
	for g.orders_filled < PLAY_ORDERS && g.time < PLAY_HOURS * 3600 {
		if g.copies != lg.copies {lg.copies, lg.last_copy = g.copies, g.time}
		if g.time - lg.last_copy > 900 {
			fmt.printf("STUCK at %s: held %v x%d, line %v, cash %d, box %v %d, sleeve %v ready %d sleeved %d, msg %q\n",
				fmt_time(g.time), g.held, g.held_n, g.lines[0], g.cash, g.box, g.box_tapes, g.sleeve, g.sleeves_ready, g.sleeved_n, g.message)
			stuck = true
			break
		}
		did := false
		if g.held != .None {did = deliver(&g, &lg)} else {did = job(&g, &lg, &bought)}
		if !did {wait(&g, &lg, 0.5)}
		if g.orders_filled != last_order {
			fmt.printf("%5d  %5d  %s  %6s  %6d  %7d  %6s  %6d\n", g.orders_filled, 1 + (g.orders_filled - 1) / 3,
				fmt_time(g.time), fmt_time(g.time - last_t), g.cash, lg.presses - last_p, fmt_time(lg.waited - last_w), g.copies)
			last_order, last_t, last_p, last_w = g.orders_filled, g.time, lg.presses, lg.waited
		}
	}
	fmt.printf("\nbought:\n")
	for b in bought {fmt.printf("  %s  after order %d: %s ($%d)\n", fmt_time(b.time), b.order, b.what, b.price)}
	fmt.printf("\nrefusals met:\n")
	for k, v in lg.refusals {fmt.printf("  %4d  %s\n", v, k)}
	fmt.printf("\nend: %s, %d orders, $%d, %d copies, %d presses, waited %s (%d%%), quality %d, masters bought %d\n",
		fmt_time(g.time), g.orders_filled, g.cash, g.copies, lg.presses, fmt_time(lg.waited), int(100 * lg.waited / max(g.time, 1)), g.quality, g.masters_bought)
	for k in lg.refusals {delete(k)}
	delete(lg.refusals)
	delete(bought)
	testing.expect(t, !stuck)
}
