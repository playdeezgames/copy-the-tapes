// Browser layer: wireframe 3D drawing (Load the Truck's renderer and look), sounds, saving and input
// routing. Rules and state live in package game.
#+build js
package main

import "base:runtime"
import "core:fmt"
import "core:math"
import "ctt:game"

foreign import canvas "canvas"
@(default_calling_convention = "contextless")
foreign canvas {
	// rgb is 0xRRGGBB; coordinates are logical pixels, y down.
	clear_screen :: proc(rgb: u32) ---
	// A filled polygon of n points (x, y pairs), outlined. fill_alpha 0 leaves it hollow.
	poly :: proc(pts: [^]f32, n: i32, fill: u32, fill_alpha: f32, line: u32, dashed: bool) ---
	line :: proc(x1, y1, x2, y2: f32, rgb: u32) ---
	play_sound :: proc(sound: i32) ---
	// Bitmap text (m5x7). y is the baseline; x is the centre when centered.
	draw_text :: proc(x, y: f32, text: string, rgb: u32, scale: i32, centered: bool) ---
	// True when the page runs on a TV with only a remote (index.html?remote).
	remote_mode :: proc() -> b32 ---
	// Counts kept between visits in localStorage: 0 copies, 1 boxes shipped (the saves before the shop).
	load_count :: proc(which: i32) -> i32 ---
	save_counts :: proc(copies, shipped: i32) ---
	// The whole shop, kept between visits: the Game struct's bytes. load_state returns how many bytes it
	// wrote into buf, 0 when there is no save.
	save_state :: proc(buf: rawptr, n: i32) ---
	load_state :: proc(buf: rawptr, n: i32) -> i32 ---
}

W :: 320
H :: 200
HORIZON :: 100
FOV_DEG :: 70
PITCH_DEG :: 25
NEAR :: 0.05
EYE :: 1.5
BACK :: 0.7 // the camera stands this far behind the centre of the player's cell
WALL_H :: 3.0
TOP :: 0.75 // table height

BG :: 0x050a07
FLOOR_LINE :: 0x1c4a2e
WALL_LINE :: 0x3fa866
MACHINE :: 0x5ac8fa // the copier, the belt
MACHINE_DIM :: 0x1d4a5e
CARD :: 0xf2c14e // cardboard: sleeves and little boxes, the same amber as the other box games
TAPE :: 0xe86fd0 // blank tapes and copies
MASTER :: 0xff8a5c
LABEL :: 0xd8f5dc
FURNITURE :: 0x3fa866
HILITE :: 0xffffff
HELPER :: 0xc8a2ff // hired helpers
TEXT :: 0xd8f5dc
DIM :: 0x6f9a7a
CLEANER :: 0xd8f5dc // cleaning tapes: white shells
DIRTY :: 0xff5c5c // the lamp on a dirty deck or a worn master

// Item sizes, about 1.6 times real (a sleeve is 190 x 106 x 26 mm) so they read at this resolution.
TAPE_L :: 0.30
TAPE_W :: 0.165
TAPE_H :: 0.04
SLEEVE_L :: 0.31
SLEEVE_W :: 0.175
SLEEVE_H :: 0.046
BOX_X :: 0.37 // 2 sleeves wide
BOX_Z :: 0.39 // 8 sleeves deep
BOX_Y :: 0.32 // 1 sleeve high, standing on its short end

V3 :: [3]f32

Cam :: struct {
	pos:  V3,
	f, r: V3,
}

ctx: runtime.Context
state: game.Game
cam: Cam
focal: f32
pitch_cos, pitch_sin: f32
remote: bool
anim: f32 // seconds, for blinking lamps and the belt
saved_copies, saved_shipped: int
save_t: f32 // seconds since the shop was last saved

main :: proc() {
	ctx = context
	remote = bool(remote_mode())
	state = game.new_game()
	if n := load_state(&state, size_of(game.Game)); n > 0 && game.save_ok(&state, int(n)) {
		game.loaded(&state)
	} else {
		state = game.new_game()
		state.copies = int(load_count(0))
		state.shipped = int(load_count(1))
	}
	saved_copies, saved_shipped = state.copies, state.shipped
	focal = (W / 2) / math.tan(f32(FOV_DEG) * math.PI / 360)
	pitch_cos, pitch_sin = math.cos(f32(PITCH_DEG) * math.PI / 180), math.sin(f32(PITCH_DEG) * math.PI / 180)
}

@(export)
press :: proc "c" (cmd: i32) {
	context = ctx
	if cmd < 0 || cmd > i32(max(game.Command)) {return}
	game.press(&state, game.Command(cmd))
}

// Back on a TV remote: from play back to the title (true); on the title, false so the host app exits.
@(export)
back :: proc "c" () -> b32 {
	context = ctx
	if state.phase == .Title {return false}
	state.shop = false
	state.phase = .Title // the shop is kept; the title continues it
	save_shop()
	return true
}

// The page asks this so a click on the title's bottom strip opens About instead of starting.
@(export)
on_title :: proc "c" () -> b32 {
	context = ctx
	return state.phase == .Title && !remote
}

// QA: advance the game by secs in 60 Hz frames and draw, for a browser that is not running frames.
@(export)
qa_advance :: proc "c" (secs: f32) {
	context = ctx
	for t: f32 = 0; t < secs; t += 1.0 / 60 {tick(1.0 / 60)}
	draw()
}

// QA: a box one sleeved copy from full, the player holding that copy and facing the box table.
@(export)
qa_last_tape :: proc "c" () {
	context = ctx
	state.phase = .Play
	state.box, state.box_tapes = .Open, game.BOX_TAPES - 1
	state.held, state.held_n = .Sleeved, 1
	state.px, state.pz, state.facing = game.GRID_W - 2, 3, .East
	draw()
}

// QA: the player at the sleeve table (which 0) or the box table (1) with it at fold count n (past the
// folds: folded / open; for the box n = BOX_FOLDS + 1 is closed, + 2 taped), the open box holding
// copies copies. The fold is shown already finished.
@(export)
qa_fold :: proc "c" (which, n, copies: i32) {
	context = ctx
	g := &state
	g.phase = .Play
	g.held, g.held_n = .None, 0
	if which == 0 {
		g.px, g.pz, g.facing = 1, 4, .West
		if n >= game.SLEEVE_FOLDS {g.sleeve, g.sleeves_ready = .Empty, max(g.sleeves_ready, 1)} else {g.sleeve, g.sleeve_folds = .Flat, int(n)}
	} else {
		g.px, g.pz, g.facing = game.GRID_W - 2, 3, .East
		g.box_tapes = int(copies)
		switch {
		case n < game.BOX_FOLDS:
			g.box, g.box_folds = .Flat, int(n)
		case n == game.BOX_FOLDS:
			g.box = .Open
		case n == game.BOX_FOLDS + 1:
			g.box = .Closed
		case:
			g.box = .Taped
		}
	}
	sleeve_shown, box_shown = 0, 0
	for _ in 0 ..< 120 {
		ease_folds(1.0 / 30)
		ease_lean(1.0 / 30)
	}
	draw()
}

tick :: proc(dt: f32) {
	anim += dt
	game.update(&state, dt)
	ease_folds(dt)
	ease_lean(dt)
	for s in game.take_sounds(&state) {play_sound(i32(s))}
	if state.copies != saved_copies || state.shipped != saved_shipped {
		saved_copies, saved_shipped = state.copies, state.shipped
		save_counts(i32(state.copies), i32(state.shipped))
	}
	save_t += dt
	if save_t >= 1 && state.phase == .Play {save_shop()}
}

save_shop :: proc() {
	save_t = 0
	save_state(&state, size_of(game.Game))
}

// QA: cash and orders filled, to try the catalogue without playing up to it.
@(export)
qa_cash :: proc "c" (cash, orders: i32) {
	context = ctx
	state.cash, state.orders_filled = int(cash), int(orders)
}

// QA: everything bought, the master in, so the helpers run the shop.
@(export)
qa_all :: proc "c" () {
	context = ctx
	g := &state
	g.phase = .Play
	for u in game.Upgrade {g.owned += {u}}
	if !g.lines[0].master_in && g.held != .Master {
		g.master_on_shelf = false
		g.lines[0].master_in = true
	}
	g.lines[1].master_in = true
}

// QA: line 0's decks at dirt copies since cleaning and its master (put in, rewound) at passes, the player
// facing the first copy deck with empty hands.
@(export)
qa_wear :: proc "c" (dirt, passes: i32) {
	context = ctx
	g := &state
	g.phase = .Play
	g.held, g.held_n = .None, 0
	for d in 0 ..< game.MAX_DECKS {g.deck_dirt[0][d] = int(dirt)}
	if !g.lines[0].master_in {g.master_on_shelf = false}
	g.lines[0].master_in, g.lines[0].master_at_end, g.lines[0].master_rewind = true, false, 0
	g.master_passes[0] = int(passes)
	g.px, g.pz, g.facing = 3, 1, .North
	draw()
}

// QA: the supply piles, to try running out without folding through them.
@(export)
qa_supplies :: proc "c" (blanks, sleeves, boxes, cleaners: i32) {
	context = ctx
	g := &state
	g.blanks, g.flat_sleeves, g.flat_boxes, g.cleaners = int(blanks), int(sleeves), int(boxes), int(cleaners)
}

// QA (the page art, December 12, 2026): which upgrades are owned, one bit each in Upgrade order; the back
// room's copier comes with its master in.
@(export)
qa_own :: proc "c" (mask: u32) {
	context = ctx
	g := &state
	g.owned = {}
	for u in game.Upgrade {if mask & (1 << u32(u)) != 0 {g.owned += {u}}}
	if .Back_Room in g.owned {g.lines[1].master_in = true}
}

// QA: the sleeve table's stacks and the box on the box table (open, with box_tapes in; -1 leaves it).
@(export)
qa_tables :: proc "c" (ready, sleeved, box_tapes: i32) {
	context = ctx
	g := &state
	g.sleeves_ready, g.sleeved_n = int(ready), int(sleeved)
	if box_tapes >= 0 {g.box, g.box_folds, g.box_tapes = .Open, game.BOX_FOLDS, int(box_tapes)}
	box_shown = f32(game.BOX_FOLDS)
}

// QA: what the hands carry (a game.Held value) and how many.
@(export)
qa_hold :: proc "c" (held, n: i32) {
	context = ctx
	state.held, state.held_n = game.Held(held), int(n)
	if n <= 0 {state.held, state.held_n = .None, 0}
}

// QA: a fresh shop, as on a first visit.
@(export)
qa_reset :: proc "c" () {
	context = ctx
	state = game.new_game()
	save_shop()
}

@(export)
step :: proc(dt: f64, c: runtime.Context) -> bool {
	context = ctx
	tick(f32(min(dt, 0.1)))
	draw()
	free_all(context.temp_allocator)
	return true
}

// --- Camera and projection -------------------------------------------------------------------

dir_v :: proc(d: game.Dir) -> V3 {
	return {f32(game.DIR_DX[d]), 0, f32(game.DIR_DZ[d])}
}

// Facing a work table the player leans over it: the camera comes forward, drops a little and looks
// further down, so the folds read at this resolution (the user found the folding jank, December 11,
// 2026). lean eases between 0 and 1.
Lean :: struct {
	back, eye, pitch_deg: f32,
}
LEAN_SLEEVE :: Lean{-0.25, 1.35, 37} // over the sleeve table's edge, looking down at the sleeve
LEAN_BOX :: Lean{0.15, 1.6, 27} // the box stands taller, so a gentler lean keeps all of it in view
LEAN_SPEED :: 4

lean: f32
lean_to := LEAN_SLEEVE // the table leaned over last, kept while easing back

ease_lean :: proc(dt: f32) {
	target: f32 = 0
	if state.phase == .Play {
		#partial switch game.faced_station(&state) {
		case .Sleeve_Table:
			target, lean_to = 1, LEAN_SLEEVE
		case .Box_Table:
			target, lean_to = 1, LEAN_BOX
		}
	}
	if lean < target {lean = min(target, lean + dt * LEAN_SPEED)} else {lean = max(target, lean - dt * LEAN_SPEED)}
}

make_cam :: proc(g: ^game.Game) -> Cam {
	f := dir_v(g.facing)
	r := dir_v(game.turn(g.facing, 1))
	k := lean * lean * (3 - 2 * lean) // smoothstep
	back := BACK + (lean_to.back - BACK) * k
	eye := EYE + (lean_to.eye - EYE) * k
	pitch := (f32(PITCH_DEG) + (lean_to.pitch_deg - f32(PITCH_DEG)) * k) * math.PI / 180
	pitch_cos, pitch_sin = math.cos(pitch), math.sin(pitch)
	pos := V3{f32(g.px) + 0.5, eye, f32(g.pz) + 0.5} - f * back
	return {pos, f, r}
}

to_cam :: proc(p: V3) -> V3 {
	d := p - cam.pos
	y, z := d.y, d.x * cam.f.x + d.z * cam.f.z
	return {d.x * cam.r.x + d.z * cam.r.z, y * pitch_cos + z * pitch_sin, z * pitch_cos - y * pitch_sin}
}

project :: proc(c: V3) -> (x, y: f32) {
	return W / 2 + c.x / c.z * focal, HORIZON - c.y / c.z * focal
}

// Clips a camera-space polygon to the near plane and draws it.
draw_cam_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	clipped: [12]V3
	n := 0
	for i in 0 ..< len(pts) {
		a := pts[i]
		b := pts[(i + 1) % len(pts)]
		a_in, b_in := a.z >= NEAR, b.z >= NEAR
		if a_in {
			clipped[n] = a
			n += 1
		}
		if a_in != b_in {
			t := (NEAR - a.z) / (b.z - a.z)
			clipped[n] = a + (b - a) * t
			n += 1
		}
	}
	if n < 3 {return}
	flat: [24]f32
	for i in 0 ..< n {
		flat[i * 2], flat[i * 2 + 1] = project(clipped[i])
	}
	poly(&flat[0], i32(n), fill, fill_alpha, line_rgb, dashed)
}

// A world polygon filled with the background (hiding what is behind it) or hollow (fill_alpha 0).
draw_world_poly :: proc(pts: []V3, fill_alpha: f32, line_rgb: u32, dashed := false) {
	fill_world_poly(pts, BG, fill_alpha, line_rgb, dashed)
}

fill_world_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	c: [8]V3
	for p, i in pts {c[i] = to_cam(p)}
	draw_cam_poly(c[:len(pts)], fill, fill_alpha, line_rgb, dashed)
}

draw_world_line :: proc(a, b: V3, rgb: u32) {
	ca, cb := to_cam(a), to_cam(b)
	if ca.z < NEAR && cb.z < NEAR {return}
	if ca.z < NEAR {ca = ca + (cb - ca) * ((NEAR - ca.z) / (cb.z - ca.z))}
	if cb.z < NEAR {cb = cb + (ca - cb) * ((NEAR - cb.z) / (ca.z - cb.z))}
	x1, y1 := project(ca)
	x2, y2 := project(cb)
	line(x1, y1, x2, y2, rgb)
}

BOX_FACES := [6][4]int{{0, 2, 6, 4}, {1, 3, 7, 5}, {0, 1, 5, 4}, {2, 3, 7, 6}, {0, 1, 3, 2}, {4, 5, 7, 6}}

// Draws the faces of a box that face the camera. corners are in camera space; bit 0 of the index is
// the high x, bit 1 the high y, bit 2 the high z.
draw_cam_box :: proc(corners: [8]V3, fill_alpha: f32, line_rgb: u32, dashed: bool) {
	centre: V3
	for c in corners {centre += c}
	centre /= 8
	for face in BOX_FACES {
		q := [4]V3{corners[face[0]], corners[face[1]], corners[face[2]], corners[face[3]]}
		fc := (q[0] + q[1] + q[2] + q[3]) / 4
		n := fc - centre
		if n.x * fc.x + n.y * fc.y + n.z * fc.z >= 0 {continue} // facing away
		draw_cam_poly(q[:], BG, fill_alpha, line_rgb, dashed)
	}
}

draw_world_box :: proc(lo, hi: V3, fill_alpha: f32, line_rgb: u32, dashed := false) {
	corners: [8]V3
	for i in 0 ..< 8 {
		p := V3{lo.x if i & 1 == 0 else hi.x, lo.y if i & 2 == 0 else hi.y, lo.z if i & 4 == 0 else hi.z}
		corners[i] = to_cam(p)
	}
	draw_cam_box(corners, fill_alpha, line_rgb, dashed)
}

// A box standing on point c (its bottom centre), size sx by sy by sz.
box_on :: proc(c: V3, sx, sy, sz: f32, fill_alpha: f32, rgb: u32) {
	draw_world_box({c.x - sx / 2, c.y, c.z - sz / 2}, {c.x + sx / 2, c.y + sy, c.z + sz / 2}, fill_alpha, rgb)
}

// A flat rectangle at height c.y, centred on c.
sheet :: proc(c: V3, sx, sz: f32, fill_alpha: f32, rgb: u32) {
	q := [4]V3{{c.x - sx / 2, c.y, c.z - sz / 2}, {c.x + sx / 2, c.y, c.z - sz / 2}, {c.x + sx / 2, c.y, c.z + sz / 2}, {c.x - sx / 2, c.y, c.z + sz / 2}}
	draw_world_poly(q[:], fill_alpha, rgb)
}

// --- Items -----------------------------------------------------------------------------------
// Tables stand against the west and east walls, so items lie with their long side along z.

tape_on :: proc(c: V3, rgb: u32, labelled: bool) {
	box_on(c, TAPE_W, TAPE_H, TAPE_L, 1, rgb)
	if labelled {
		y := c.y + TAPE_H + 0.002
		draw_world_line({c.x - TAPE_W * 0.3, y, c.z - TAPE_L * 0.2}, {c.x - TAPE_W * 0.3, y, c.z + TAPE_L * 0.2}, LABEL)
	}
}

// --- Folding ---------------------------------------------------------------------------------
// Folds are shown as continuous hinge angles that ease toward the state's fold count, a quarter of a
// second a fold, so each press visibly folds something rather than jumping to the next picture.

FOLD_SPEED :: 4 // folds a second
FLAP :: 0.17 // a little box's top flaps

sleeve_shown: f32 // 0 flat .. SLEEVE_FOLDS folded
box_shown: f32 // 0 flat .. BOX_FOLDS open .. BOX_FOLDS + 1 closed
sleeve_was: game.Sleeve_State // the tables' states last frame, to tell a finished thing set down
box_was: game.Box_State
sleeve_finishing: bool // the sleeve just folded, still shown in the working spot

ease_folds :: proc(dt: f32) {
	g := &state
	st: f32 = -1
	// The last fold puts the sleeve on the stack at once; it is still shown finishing its fold in the
	// working spot, then joins the stack.
	if sleeve_was == .Flat && g.sleeve == .Empty {sleeve_finishing = true}
	if g.sleeve != .Empty || sleeve_shown >= game.SLEEVE_FOLDS - 0.001 {sleeve_finishing = false}
	switch g.sleeve {
	case .Empty:
		if sleeve_finishing {st = game.SLEEVE_FOLDS}
	case .Flat:
		st = f32(g.sleeve_folds)
	case .Folded, .Sleeved:
		st = game.SLEEVE_FOLDS
	}
	bt: f32 = -1
	switch g.box {
	case .Empty:
	case .Flat:
		bt = f32(g.box_folds)
	case .Open:
		bt = game.BOX_FOLDS
	case .Closed, .Taped:
		bt = game.BOX_FOLDS + 1
	}
	ease :: proc(shown: ^f32, target, dt: f32, arrived: bool) {
		if target < 0 || target < shown^ - 0.01 || arrived {
			shown^ = max(target, 0) // a new one: no folding backwards; one set down already done shows done
		} else {
			shown^ = min(target, shown^ + dt * FOLD_SPEED)
		}
	}
	// A sleeved copy or a full box put back on an empty table arrives finished: no refolding (the user's
	// finding, December 11, 2026).
	ease(&sleeve_shown, st, dt, sleeve_was == .Empty && g.sleeve == .Sleeved)
	ease(&box_shown, bt, dt, box_was == .Empty && g.box == .Taped)
	sleeve_was, box_was = g.sleeve, g.box
}

// Quads collected for one item and drawn far to near.
Quads :: struct {
	q:    [24][4]V3,
	rgb:  [24]u32,
	n:    int,
}

add_quad :: proc(qs: ^Quads, a, b, c, d: V3, rgb: u32 = CARD) {
	if qs.n >= len(qs.q) {return}
	qs.q[qs.n] = {a, b, c, d}
	qs.rgb[qs.n] = rgb
	qs.n += 1
}

quad_dist :: proc(q: [4]V3) -> f32 {
	m := (q[0] + q[1] + q[2] + q[3]) / 4 - cam.pos
	return m.x * m.x + m.y * m.y + m.z * m.z
}

draw_quads :: proc(qs: ^Quads) {
	order: [24]int
	dist: [24]f32
	for i in 0 ..< qs.n {
		order[i] = i
		dist[i] = quad_dist(qs.q[i])
	}
	for i in 1 ..< qs.n {
		k := order[i]
		j := i - 1
		for j >= 0 && dist[order[j]] < dist[k] {
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = k
	}
	for k in 0 ..< qs.n {
		i := order[k]
		draw_world_poly(qs.q[i][:], 1, qs.rgb[i])
	}
}

rad :: proc(folds: f32) -> f32 {return clamp(folds, 0, 1) * math.PI / 2}

// A VHS sleeve folding from its flat blank: front, spine, back, glue flap side by side across x, the
// closed end's flap at one short end. Fold 1 lifts the glue flap, fold 2 the spine (carrying the front
// up with it), fold 3 lays the front over the top and lifts the end flap. f runs 0 to SLEEVE_FOLDS.
sleeve_on :: proc(c: V3, f: f32, sleeved: bool) {
	W: f32 = SLEEVE_W
	H: f32 = SLEEVE_H
	L: f32 = SLEEVE_L
	y0 := c.y + 0.003
	z0, z1 := c.z - L / 2, c.z + L / 2
	tg, t1, t2 := rad(f), rad(f - 1), rad(f - 2)
	bx := c.x - W / 2
	// Cross-section points (x, y), extruded along z.
	// The table is against the west wall, so -x is away from the player: the glue flap lifts on the near
	// edge where it is seen, and the spine and front stand up at the back.
	g0 := [2]f32{bx + W, y0}
	g1 := g0 + H * [2]f32{math.cos(tg), math.sin(tg)}
	s0 := [2]f32{bx, y0}
	s1 := s0 + H * [2]f32{-math.cos(t1), math.sin(t1)}
	f1 := s1 + W * [2]f32{-math.cos(t1 + t2), math.sin(t1 + t2)}
	ext :: proc(qs: ^Quads, a, b: [2]f32, z0, z1: f32) {
		add_quad(qs, {a.x, a.y, z0}, {b.x, b.y, z0}, {b.x, b.y, z1}, {a.x, a.y, z1})
	}
	qs: Quads
	ext(&qs, g0, s0, z0, z1) // back
	ext(&qs, g0, g1, z0, z1) // glue flap
	ext(&qs, s0, s1, z0, z1) // spine
	ext(&qs, s1, f1, z0, z1) // front
	// The end flap, hinged on the back's end edge.
	ey, ez := y0 + H * math.sin(t2), z0 - H * math.cos(t2)
	add_quad(&qs, {bx, y0, z0}, {bx + W, y0, z0}, {bx + W, ey, ez}, {bx, ey, ez})
	draw_quads(&qs)
	if sleeved {
		y := y0 + H + 0.002
		draw_world_line({c.x, y, c.z - L * 0.35}, {c.x, y, c.z + L * 0.35}, TAPE) // the spine label
	}
}

// A little box, from f = 0 (lying flat, knocked down) to BOX_FOLDS (open) to BOX_FOLDS + 1 (closed).
// Fold 1 stands the flat box up on its edge, fold 2 squares it into a tube (its bottom flaps tucked
// under), fold 3 opens the top flaps out. Closing folds the end flaps in, then the long flaps over them.
// Long walls (BOX_Z, along z) stand at the low and high x; end walls (BOX_X) at the low and high z.
little_box_on :: proc(c: V3) {
	g := &state
	if g.box == .Empty {return}
	f := box_shown
	top := c.y + 0.003
	if f >= game.BOX_FOLDS + 1 - 0.001 {
		closed_box(c)
		return
	}
	qs: Quads
	if f < 1 {
		// The knocked-down box: two walls' width along z, wall height plus flap along x, rising about
		// its edge at x = c.x.
		psi := rad(f)
		span: f32 = BOX_Z + BOX_X
		za, zm, zb := c.z - span / 2, c.z - span / 2 + BOX_Z, c.z + span / 2
		at :: proc(c: V3, top, psi, h, z: f32) -> V3 {
			return {c.x + h * math.cos(psi), top + h * math.sin(psi), z}
		}
		p := proc(c: V3, top, psi, h0, h1, z0, z1: f32, qs: ^Quads) {
			add_quad(qs, at(c, top, psi, h0, z0), at(c, top, psi, h0, z1), at(c, top, psi, h1, z1), at(c, top, psi, h1, z0))
		}
		p(c, top, psi, 0, BOX_Y, za, zm, &qs)
		p(c, top, psi, 0, BOX_Y, zm, zb, &qs)
		p(c, top, psi, BOX_Y, BOX_Y + FLAP, za, zm - 0.006, &qs)
		p(c, top, psi, BOX_Y, BOX_Y + FLAP, zm + 0.006, zb, &qs)
		draw_quads(&qs)
		return
	}
	// Standing: a tube squaring from flat (phi 0) to a rectangle (phi 90 degrees).
	phi := rad(f - 1)
	d := [2]f32{math.sin(phi), math.cos(phi)} // the end walls' direction in (x, z)
	ax := c.x - BOX_X * d.x / 2
	az := c.z - (BOX_Z + BOX_X * d.y) / 2
	A := [2]f32{ax, az}
	B := A + {0, BOX_Z}
	C := B + BOX_X * d
	D := A + BOX_X * d
	mid := (A + B + C + D) / 4
	corners := [4][2]f32{A, B, C, D}
	// Flap angles out from straight up: opening (fold 3) leans them out; closing brings them in flat.
	OPEN :: 1.75 // radians: a little past level, resting outward
	open := rad(f - 2) * (OPEN / (math.PI / 2))
	close := clamp(f - game.BOX_FOLDS, 0, 1)
	Wall :: struct {
		a, b:    [2]f32,
		long:    bool,
		outside: bool, // the camera sees its outer face
		flap:    [4]V3,
		flap_out: bool, // the flap leans away from the box
	}
	walls: [4]Wall
	for i in 0 ..< 4 {
		w := &walls[i]
		w.a, w.b = corners[i], corners[(i + 1) % 4]
		w.long = i % 2 == 0
		m := (w.a + w.b) / 2
		n := m - mid
		nl := math.sqrt(n.x * n.x + n.y * n.y)
		if nl > 0.0001 {n /= nl}
		w.outside = (cam.pos.x - m.x) * n.x + (cam.pos.z - m.y) * n.y > 0
		// End flaps close in the first half of the closing, long flaps in the second.
		ang := open
		if close > 0 {
			k := clamp(close * 2 - (1 if w.long else 0), 0, 1)
			ang = OPEN - k * (OPEN + math.PI / 2)
		}
		lift: f32 = 0.004 if w.long else 0.002
		y1 := top + BOX_Y + (lift if close > 0 else 0)
		fh := [2]f32{n.x * math.sin(ang), n.y * math.sin(ang)} * FLAP
		fy := FLAP * math.cos(ang)
		w.flap = {{w.a.x, y1, w.a.y}, {w.b.x, y1, w.b.y}, {w.b.x + fh.x, y1 + fy, w.b.y + fh.y}, {w.a.x + fh.x, y1 + fy, w.a.y + fh.y}}
		w.flap_out = ang > math.PI / 2 - 0.01
	}
	wall_quad :: proc(w: ^Wall, top: f32) -> [4]V3 {
		return {{w.a.x, top, w.a.y}, {w.b.x, top, w.b.y}, {w.b.x, top + BOX_Y, w.b.y}, {w.a.x, top + BOX_Y, w.a.y}}
	}
	if g.box != .Open && g.box != .Closed && g.box != .Taped {
		// Still folding: nothing inside, so far to near is enough.
		if phi > 0.02 {add_quad(&qs, {A.x, top, A.y}, {B.x, top, B.y}, {C.x, top, C.y}, {D.x, top, D.y})}
		for &w in walls {
			q := wall_quad(&w, top)
			add_quad(&qs, q[0], q[1], q[2], q[3])
			add_quad(&qs, w.flap[0], w.flap[1], w.flap[2], w.flap[3])
		}
		draw_quads(&qs)
		return
	}
	// Open or closing, with copies inside: flaps leaning away behind the box first, then the bottom,
	// the walls seen from inside, the copies, the walls seen from outside, then the remaining flaps
	// (end flaps under long ones).
	for &w in walls {if w.flap_out && !w.outside {draw_world_poly(w.flap[:], 1, CARD)}}
	bottom := [4]V3{{A.x, top, A.y}, {B.x, top, B.y}, {C.x, top, C.y}, {D.x, top, D.y}}
	draw_world_poly(bottom[:], 1, CARD)
	for &w in walls {if !w.outside {q := wall_quad(&w, top); draw_world_poly(q[:], 1, CARD)}}
	box_copies(c, top)
	for &w in walls {if w.outside {q := wall_quad(&w, top); draw_world_poly(q[:], 1, CARD)}}
	for &w in walls {if w.flap_out && w.outside {draw_world_poly(w.flap[:], 1, CARD)}}
	for long in ([2]bool{false, true}) {
		for &w in walls {if !w.flap_out && w.long == long {draw_world_poly(w.flap[:], 1, CARD)}}
	}
}

// The sleeved copies standing in an open box, on their short ends, 2 wide (x) and 8 deep (z).
box_copies :: proc(c: V3, top: f32) {
	g := &state
	x0 := c.x - BOX_X / 2
	z0 := c.z - BOX_Z / 2
	sw: f32 = (BOX_X - 0.01) / 2
	st: f32 = (BOX_Z - 0.01) / 8
	order: [game.BOX_TAPES]int
	dist: [game.BOX_TAPES]f32
	n := g.box_tapes
	for i in 0 ..< n {
		order[i] = i
		px := x0 + 0.005 + sw * (f32(i % 2) + 0.5)
		pz := z0 + 0.005 + st * (f32(i / 2) + 0.5)
		dist[i] = (px - cam.pos.x) * (px - cam.pos.x) + (pz - cam.pos.z) * (pz - cam.pos.z)
	}
	for i in 1 ..< n { 	// far to near
		k := order[i]
		j := i - 1
		for j >= 0 && dist[order[j]] < dist[k] {
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = k
	}
	for k in 0 ..< n {
		i := order[k]
		px := x0 + 0.005 + sw * (f32(i % 2) + 0.5)
		pz := z0 + 0.005 + st * (f32(i / 2) + 0.5)
		box_on({px, top + 0.002, pz}, sw - 0.008, BOX_Y - 0.02, st - 0.006, 1, CARD)
	}
}

// A closed box: the long flaps meet in a seam along the top; taped, a strip runs along the seam and
// down both ends.
closed_box :: proc(c: V3) {
	g := &state
	top := c.y + 0.003
	box_on({c.x, top, c.z}, BOX_X, BOX_Y, BOX_Z, 1, CARD)
	y1 := top + BOX_Y
	z0, z1 := c.z - BOX_Z / 2, c.z + BOX_Z / 2
	draw_world_line({c.x, y1 + 0.002, z0}, {c.x, y1 + 0.002, z1}, CARD)
	if g.box == .Taped {
		// A filled strip over the seam, and down each end only where that end faces the camera (lines
		// through the box read as floating; the user's finding, December 11, 2026).
		T :: 0.03 // half the tape's width
		DROP :: 0.08
		xa, xb := c.x - T, c.x + T
		strip := [4]V3{{xa, y1 + 0.003, z0 - 0.003}, {xb, y1 + 0.003, z0 - 0.003}, {xb, y1 + 0.003, z1 + 0.003}, {xa, y1 + 0.003, z1 + 0.003}}
		draw_world_poly(strip[:], 1, LABEL)
		if cam.pos.z < z0 {
			e := [4]V3{{xa, y1 + 0.003, z0 - 0.003}, {xb, y1 + 0.003, z0 - 0.003}, {xb, y1 - DROP, z0 - 0.003}, {xa, y1 - DROP, z0 - 0.003}}
			draw_world_poly(e[:], 1, LABEL)
		}
		if cam.pos.z > z1 {
			e := [4]V3{{xa, y1 + 0.003, z1 + 0.003}, {xb, y1 + 0.003, z1 + 0.003}, {xb, y1 - DROP, z1 + 0.003}, {xa, y1 - DROP, z1 + 0.003}}
			draw_world_poly(e[:], 1, LABEL)
		}
	}
}

// --- Fixtures --------------------------------------------------------------------------------

table :: proc(x, z: int, rgb: u32) -> V3 {
	fx, fz := f32(x), f32(z)
	for c in ([4][2]f32{{0.14, 0.14}, {0.86, 0.14}, {0.14, 0.86}, {0.86, 0.86}}) {
		draw_world_line({fx + c[0], 0, fz + c[1]}, {fx + c[0], TOP - 0.05, fz + c[1]}, rgb)
	}
	draw_world_box({fx + 0.08, TOP - 0.05, fz + 0.08}, {fx + 0.92, TOP, fz + 0.92}, 1, rgb)
	return {fx + 0.5, TOP, fz + 0.5}
}

FRONT :: 0.75 // the copier's front face, z

// A point on a copier unit's front face: u across the unit as its user sees it, v up, off out from the
// face. Line 0 stands on the north wall facing south; line 1 on the back room's south wall facing north.
face_pt :: proc(x, l: int, u, v, off: f32) -> V3 {
	fx := f32(x)
	if l == 0 {return {fx + u, v, FRONT + off}}
	zb := f32(game.line_z(1) + 1)
	return {fx + 1 - u, v, zb - FRONT - off}
}

// A rectangle on the copier's front face, from (u0, v0) to (u1, v1): u across the unit, v up.
panel_rect :: proc(x, l: int, u0, v0, u1, v1: f32, fill: u32, fill_alpha: f32, rgb: u32) {
	q := [4]V3{face_pt(x, l, u0, v0, 0.004), face_pt(x, l, u1, v0, 0.004), face_pt(x, l, u1, v1, 0.004), face_pt(x, l, u0, v1, 0.004)}
	fill_world_poly(q[:], fill, fill_alpha, rgb)
}

face_line :: proc(x, l: int, u0, v0, u1, v1: f32, rgb: u32) {
	draw_world_line(face_pt(x, l, u0, v0, 0.006), face_pt(x, l, u1, v1, 0.006), rgb)
}

blink :: proc() -> bool {return int(anim * 3) % 2 == 0}

copier_unit :: proc(x, l: int, rgb: u32) {
	fx := f32(x)
	if l == 0 {
		draw_world_box({fx + 0.03, 0, 0.06}, {fx + 0.97, 0.95, FRONT}, 1, rgb)
	} else {
		zb := f32(game.line_z(1) + 1)
		draw_world_box({fx + 0.03, 0, zb - FRONT}, {fx + 0.97, 0.95, zb - 0.06}, 1, rgb)
	}
}

// A deck: the tape slot (showing the tape's end when loaded), a REWIND button with its << mark, and a
// bar showing how far the tape is wound.
deck_face :: proc(x, l: int, loaded: bool, tape_rgb: u32, rewinding, busy: bool, pos: f32, warn := false) {
	panel_rect(x, l, 0.2, 0.62, 0.8, 0.74, BG, 1, MACHINE)
	// A lamp right of the window, lit red while the heads are dirty or the master is worn out.
	panel_rect(x, l, 0.84, 0.64, 0.94, 0.72, DIRTY if warn else BG, 1, DIRTY if warn else MACHINE_DIM)
	if loaded {panel_rect(x, l, 0.26, 0.645, 0.74, 0.715, tape_rgb, 0.9, tape_rgb)}
	lit := rewinding && blink()
	panel_rect(x, l, 0.12, 0.28, 0.32, 0.44, HILITE, 1 if lit else 0, HILITE if lit else MACHINE)
	for off in ([2]f32{0, 0.06}) {
		u := 0.16 + off
		face_line(x, l, u + 0.05, 0.40, u, 0.36, BG if lit else MACHINE)
		face_line(x, l, u, 0.36, u + 0.05, 0.32, BG if lit else MACHINE)
	}
	panel_rect(x, l, 0.4, 0.32, 0.88, 0.40, BG, 1, MACHINE_DIM if !loaded else MACHINE)
	if loaded && pos > 0.01 {
		col: u32 = HILITE if busy else MACHINE
		panel_rect(x, l, 0.4, 0.32, 0.4 + 0.48 * pos, 0.40, col, 0.8, col)
	}
}

control_face :: proc(x, l: int) {
	g := &state
	copying := g.lines[l].copying > 0
	lit := copying && blink()
	panel_rect(x, l, 0.3, 0.45, 0.7, 0.72, HILITE, 1 if lit else 0, HILITE if lit else MACHINE)
	// COPY written on the button as two little stacked tape shapes: a plain mark keeps it wireframe.
	mark: u32 = BG if lit else MACHINE
	face_line(x, l, 0.38, 0.585, 0.62, 0.585, mark)
	face_line(x, l, 0.5, 0.5, 0.5, 0.67, mark)
	panel_rect(x, l, 0.12, 0.18, 0.88, 0.27, BG, 1, MACHINE)
	if copying {
		p := game.master_position(g, l)
		panel_rect(x, l, 0.12, 0.18, 0.12 + 0.76 * p, 0.27, HILITE, 0.8, HILITE)
	}
}

// The rewinder against the east wall, facing west: a low machine with a slot window a tape, lit while
// that tape rewinds; slots not bought yet are drawn dim.
REW_FRONT :: 0.35 // its front face, back from the cell's west edge
rewinder_unit :: proc(x, z: int, rgb: u32) {
	g := &state
	fx, fz := f32(x), f32(z)
	xf := fx + REW_FRONT
	draw_world_box({xf, 0, fz + 0.06}, {fx + 0.94, 0.85, fz + 0.94}, 1, rgb)
	n := game.rewinder_slots(g)
	for i in 0 ..< game.MAX_REWIND {
		// Two rows of two, read left to right by someone facing east (their left is north).
		u0 := 0.1 + f32(i % 2) * 0.42
		v0: f32 = 0.6 - f32(i / 2) * 0.24
		s := &g.rewinder[i]
		col: u32 = MACHINE if i < n else MACHINE_DIM
		lit := s.full && s.t > 0 && blink()
		q := [4]V3{{xf - 0.004, v0, fz + u0}, {xf - 0.004, v0, fz + u0 + 0.36}, {xf - 0.004, v0 + 0.16, fz + u0 + 0.36}, {xf - 0.004, v0 + 0.16, fz + u0}}
		fill_world_poly(q[:], HILITE if lit else BG, 1, col)
		if s.full && !lit {
			t := [4]V3{{xf - 0.006, v0 + 0.03, fz + u0 + 0.04}, {xf - 0.006, v0 + 0.03, fz + u0 + 0.32}, {xf - 0.006, v0 + 0.13, fz + u0 + 0.32}, {xf - 0.006, v0 + 0.13, fz + u0 + 0.04}}
			fill_world_poly(t[:], TAPE, 0.9, TAPE)
		}
	}
}

// The order desk: a table with the order sheet and a telephone.
order_desk :: proc(x, z: int, rgb: u32) {
	c := table(x, z, rgb)
	sheet({c.x + 0.08, c.y + 0.004, c.z - 0.05}, 0.22, 0.3, 1, LABEL)
	for i in 0 ..< 4 {
		y := c.y + 0.006
		zz := c.z - 0.15 + f32(i) * 0.06
		draw_world_line({c.x + 0.02, y, zz}, {c.x + 0.14, y, zz}, DIM)
	}
	box_on({c.x - 0.15, c.y, c.z + 0.22}, 0.18, 0.08, 0.24, 1, MACHINE) // the phone
	box_on({c.x - 0.15, c.y + 0.08, c.z + 0.22}, 0.05, 0.05, 0.26, 1, MACHINE) // its handset
}

// A hired helper: a wireframe figure, hollow so it hides nothing, standing at (x, z) facing d; its
// arms move while it works.
helper_figure :: proc(x, z: f32, d: game.Dir, working: bool) {
	f := dir_v(d)
	r := dir_v(game.turn(d, 1))
	p :: proc(x, z: f32, f, r: V3, side, up, fwd: f32) -> V3 {
		return {x + r.x * side + f.x * fwd, up, z + r.z * side + f.z * fwd}
	}
	swing: f32 = 0.08 * math.sin(anim * 8) if working else 0
	// Legs, body, shoulders.
	draw_world_line(p(x, z, f, r, -0.08, 0, 0), p(x, z, f, r, 0, 0.75, 0), HELPER)
	draw_world_line(p(x, z, f, r, 0.08, 0, 0), p(x, z, f, r, 0, 0.75, 0), HELPER)
	draw_world_line(p(x, z, f, r, 0, 0.75, 0), p(x, z, f, r, 0, 1.3, 0), HELPER)
	draw_world_line(p(x, z, f, r, -0.14, 1.25, 0), p(x, z, f, r, 0.14, 1.25, 0), HELPER)
	// Arms reaching forward to the work.
	draw_world_line(p(x, z, f, r, -0.14, 1.25, 0), p(x, z, f, r, -0.1, 0.9 + swing, 0.25), HELPER)
	draw_world_line(p(x, z, f, r, 0.14, 1.25, 0), p(x, z, f, r, 0.1, 0.9 - swing, 0.25), HELPER)
	// The head, a little box.
	h := p(x, z, f, r, 0, 1.32, 0)
	corners: [8]V3
	for i in 0 ..< 8 {
		corners[i] = to_cam({h.x + (0.09 if i & 1 != 0 else -0.09), h.y + (0.2 if i & 2 != 0 else 0), h.z + (0.09 if i & 4 != 0 else -0.09)})
	}
	draw_cam_box(corners, 0, HELPER, false)
}

// The belt: a framed conveyor on legs that runs out through a hole in the east wall, just big enough
// for it and a box, into a short dark tunnel with a strip curtain across the hole.
BELT_Y :: 0.7 // the belt's top
BELT_FRAME :: 0.55 // the frame's underside
BELT_Z0 :: 4.2
BELT_Z1 :: 4.8
HOLE_Z0 :: 4.14
HOLE_Z1 :: 4.86
HOLE_LO :: 0.5
HOLE_HI :: 1.12
TUNNEL :: 0.6 // how far the tunnel goes past the wall
BOX_GONE :: 0.15 // a box is out of sight this far into the tunnel

wall_x :: proc() -> f32 {return f32(game.GRID_W)}

belt_frame :: proc(xa, xb: f32, rgb: u32) {
	draw_world_box({xa, BELT_FRAME, BELT_Z0}, {xb, BELT_Y, BELT_Z1}, 1, rgb)
	// Rollers, which creep along while a box rides out.
	phase := math.mod(anim * 0.8, 0.2) if state.belt > 0 else 0
	for r := xa + 0.05 + phase; r < xb - 0.02; r += 0.2 {
		draw_world_line({r, BELT_Y + 0.002, BELT_Z0 + 0.03}, {r, BELT_Y + 0.002, BELT_Z1 - 0.03}, MACHINE_DIM)
	}
}

riding_box_x :: proc() -> f32 {
	t := 1 - state.belt / game.BELT_SECONDS
	start := f32(game.GRID_W - 1) + 0.5
	return start + t * (wall_x() + BOX_GONE + BOX_Z / 2 - start)
}

// The riding box from x a to x b of its length, cut at the wall so each side is drawn in its own pass.
riding_box_part :: proc(a, b: f32) {
	if b - a < 0.002 {return}
	draw_world_box({a, BELT_Y, (BELT_Z0 + BELT_Z1) / 2 - BOX_X / 2}, {b, BELT_Y + BOX_Y, (BELT_Z0 + BELT_Z1) / 2 + BOX_X / 2}, 1, CARD)
}

// The tunnel behind the hole and whatever of the belt and box is in it: drawn before the room.
draw_outside :: proc() {
	wx := wall_x()
	end := wx + TUNNEL
	back := [4]V3{{end, HOLE_LO, HOLE_Z0}, {end, HOLE_LO, HOLE_Z1}, {end, HOLE_HI, HOLE_Z1}, {end, HOLE_HI, HOLE_Z0}}
	draw_world_poly(back[:], 1, FLOOR_LINE)
	for z in ([2]f32{HOLE_Z0, HOLE_Z1}) {
		side := [4]V3{{wx, HOLE_LO, z}, {end, HOLE_LO, z}, {end, HOLE_HI, z}, {wx, HOLE_HI, z}}
		draw_world_poly(side[:], 1, FLOOR_LINE)
	}
	top := [4]V3{{wx, HOLE_HI, HOLE_Z0}, {end, HOLE_HI, HOLE_Z0}, {end, HOLE_HI, HOLE_Z1}, {wx, HOLE_HI, HOLE_Z1}}
	draw_world_poly(top[:], 1, FLOOR_LINE)
	belt_frame(wx, end, MACHINE_DIM)
	if state.belt > 0 {
		bx := riding_box_x()
		riding_box_part(max(bx - BOX_Z / 2, wx), min(bx + BOX_Z / 2, end))
	}
}

// The belt's own cell: the frame and legs, the part of a riding box still in the room, the curtain.
draw_belt_cell :: proc(x: int, rgb: u32) {
	x0 := f32(x) + 0.05
	wx := wall_x()
	for lx in ([2]f32{x0 + 0.08, wx - 0.08}) {
		for lz in ([2]f32{BELT_Z0 + 0.05, BELT_Z1 - 0.05}) {
			draw_world_line({lx, 0, lz}, {lx, BELT_FRAME, lz}, rgb)
		}
	}
	belt_frame(x0, wx, rgb)
	if state.belt > 0 {
		bx := riding_box_x()
		riding_box_part(bx - BOX_Z / 2, min(bx + BOX_Z / 2, wx))
	}
	// Strips hanging in the hole, the lower half cut away where the belt is.
	for z: f32 = HOLE_Z0 + 0.06; z < HOLE_Z1; z += 0.09 {
		draw_world_line({wx, HOLE_HI, z}, {wx, BELT_Y + BOX_Y + 0.03, z}, MACHINE_DIM)
	}
}

// --- The scene -------------------------------------------------------------------------------

Cell :: struct {
	x, z: int,
	dist: f32,
}

draw_floor :: proc() {
	d := game.depth(&state)
	for x in 0 ..= game.GRID_W {
		draw_world_line({f32(x), 0, 0}, {f32(x), 0, f32(d)}, FLOOR_LINE)
	}
	for z in 0 ..= d {
		draw_world_line({0, 0, f32(z)}, {f32(game.GRID_W), 0, f32(z)}, FLOOR_LINE)
	}
}

// A wall on side d of cell (x, z), from y0 to y1.
draw_wall :: proc(x, z: int, d: game.Dir, y0, y1: f32, rgb: u32) {
	fx, fz := f32(x), f32(z)
	a, b: [2]f32
	switch d {
	case .North:
		a, b = {fx, fz}, {fx + 1, fz}
	case .South:
		a, b = {fx, fz + 1}, {fx + 1, fz + 1}
	case .West:
		a, b = {fx, fz}, {fx, fz + 1}
	case .East:
		a, b = {fx + 1, fz}, {fx + 1, fz + 1}
	}
	// Walls are seen only from inside the room. The camera stands behind the player, so with the player's
	// back to a wall it is outside that wall, and drawing it would black out the whole view.
	switch d {
	case .North:
		if cam.pos.z < a[1] {return}
	case .South:
		if cam.pos.z > a[1] {return}
	case .West:
		if cam.pos.x < a[0] {return}
	case .East:
		if cam.pos.x > a[0] {return}
	}
	q := [4]V3{{a[0], y0, a[1]}, {b[0], y0, b[1]}, {b[0], y1, b[1]}, {a[0], y1, a[1]}}
	draw_world_poly(q[:], 1, rgb)
}

draw_cell :: proc(x, z: int) {
	g := &state
	sp := game.spot_at(g, x, z)
	st := sp.st
	for d in game.Dir {
		if game.in_room(g, x + game.DIR_DX[d], z + game.DIR_DZ[d]) {continue}
		if st == .Belt && d == .East {
			// The wall around the belt's hole: below, above, and either side of it.
			fx, fz := f32(x + 1), f32(z)
			pieces := [4][4]f32 {
				{fz, fz + 1, 0, HOLE_LO},
				{fz, fz + 1, HOLE_HI, WALL_H},
				{fz, HOLE_Z0, HOLE_LO, HOLE_HI},
				{HOLE_Z1, fz + 1, HOLE_LO, HOLE_HI},
			}
			for p in pieces {
				q := [4]V3{{fx, p[2], p[0]}, {fx, p[2], p[1]}, {fx, p[3], p[1]}, {fx, p[3], p[0]}}
				draw_world_poly(q[:], 1, WALL_LINE)
			}
		} else {
			draw_wall(x, z, d, 0, WALL_H, WALL_LINE)
		}
	}
	fx, fz := game.faced(g)
	faced := g.phase == .Play && fx == x && fz == z
	hi :: proc(faced: bool, rgb: u32) -> u32 {return HILITE if faced else rgb}
	switch st {
	case .None:
		draw_helpers(x, z)
	case .Master_Shelf:
		c := table(x, z, hi(faced, FURNITURE))
		if g.master_on_shelf {tape_on(c, DIM if game.worn(g.shelf_passes) else MASTER, true)}
	case .Master_Deck:
		ln := &g.lines[sp.line]
		copier_unit(x, sp.line, hi(faced, MACHINE))
		worn := ln.master_in && game.worn(g.master_passes[sp.line])
		deck_face(x, sp.line, ln.master_in, DIM if worn else MASTER, ln.master_rewind > 0, ln.copying > 0 || ln.master_rewind > 0, game.master_position(g, sp.line), worn)
	case .Copy_Button:
		copier_unit(x, sp.line, hi(faced, MACHINE))
		control_face(x, sp.line)
	case .Copy_Deck:
		dk := &g.lines[sp.line].decks[sp.deck]
		copier_unit(x, sp.line, hi(faced, MACHINE))
		deck_face(x, sp.line, dk.tape != .Empty, CLEANER if dk.tape == .Cleaner else TAPE, dk.rewind > 0, dk.recording || dk.rewind > 0, game.deck_position(g, sp.line, sp.deck), game.dirty(g, sp.line, sp.deck))
	case .Blanks:
		c := table(x, z, hi(faced, FURNITURE))
		for i in 0 ..< pile(g.blanks, 5) {tape_on({c.x, c.y + f32(i) * (TAPE_H + 0.004), c.z}, TAPE, false)}
	case .Sleeves:
		c := table(x, z, hi(faced, FURNITURE))
		for i in 0 ..< pile(g.flat_sleeves, 6) {sheet({c.x, c.y + 0.004 + f32(i) * 0.012, c.z}, SLEEVE_W * 2 + SLEEVE_H * 2, SLEEVE_L, 1, CARD)}
	case .Flat_Boxes:
		c := table(x, z, hi(faced, FURNITURE))
		// Knocked-down boxes: wall height plus flap across, two walls' width along.
		for i in 0 ..< pile(g.flat_boxes, 5) {sheet({c.x, c.y + 0.004 + f32(i) * 0.014, c.z}, BOX_Y + FLAP, BOX_Z + BOX_X, 1, CARD)}
	case .Sleeve_Table:
		c := table(x, z, hi(faced, FURNITURE))
		// At the back (by the wall), folded sleeves to the north and sleeved copies to the south; the
		// working spot, where a flat sleeve is folded, at the front.
		// The three are painted far to near from where the camera stands, so a nearer stack is never
		// drawn under a farther one (the user, December 14, 2026: from the COPY button, looking south, the
		// sleeved copies were drawn over the folded sleeves).
		ready := g.sleeves_ready - (1 if sleeve_finishing else 0)
		spots := [3]V3{{c.x - 0.25, c.y, c.z - 0.2}, {c.x - 0.25, c.y, c.z + 0.2}, {c.x + 0.2, c.y, c.z}}
		order := [3]int{0, 1, 2}
		far :: proc(p: V3) -> f32 {return (p.x - cam.pos.x) * (p.x - cam.pos.x) + (p.z - cam.pos.z) * (p.z - cam.pos.z)}
		for i in 1 ..< 3 {
			for j := i; j > 0 && far(spots[order[j - 1]]) < far(spots[order[j]]); j -= 1 {
				order[j - 1], order[j] = order[j], order[j - 1]
			}
		}
		for k in order {
			p := spots[k]
			switch k {
			case 0:
				for i in 0 ..< ready {sleeve_on({p.x, p.y + f32(i) * (SLEEVE_H + 0.003), p.z}, game.SLEEVE_FOLDS, false)}
			case 1:
				for i in 0 ..< g.sleeved_n {sleeve_on({p.x, p.y + f32(i) * (SLEEVE_H + 0.003), p.z}, game.SLEEVE_FOLDS, true)}
			case 2:
				if g.sleeve == .Flat || sleeve_finishing {sleeve_on(p, sleeve_shown, false)}
			}
		}
	case .Box_Table:
		c := table(x, z, hi(faced, FURNITURE))
		little_box_on(c)
	case .Belt:
		draw_belt_cell(x, hi(faced, MACHINE))
	case .Order_Desk:
		order_desk(x, z, hi(faced, FURNITURE))
	case .Rewinder:
		rewinder_unit(x, z, hi(faced, MACHINE))
	case .Cleaners:
		c := table(x, z, hi(faced, FURNITURE))
		for i in 0 ..< pile(g.cleaners, 5) {tape_on({c.x, c.y + f32(i) * (TAPE_H + 0.004), c.z}, CLEANER, false)}
	}
}

// How many of a supply to draw: the pile shrinks only as it runs low, and is gone when it is out.
pile :: proc(count, most: int) -> int {return clamp(count, 0, most)}

// Helpers stand in the open cells beside their stations, off the cell's middle where the player stands.
draw_helpers :: proc(x, z: int) {
	g := &state
	fx, fz := f32(x), f32(z)
	if x == 1 && z == 4 {
		if game.has(g, .Sleeve_Folder) {helper_figure(fx + 0.25, fz + 0.12, .West, g.sleeve == .Flat)}
		if game.has(g, .Sleever) {helper_figure(fx + 0.25, fz + 0.88, .West, g.sleeved_n > 0 || g.sleeves_ready > 0)}
	}
	if x == game.GRID_W - 2 && z == 3 {
		if game.has(g, .Box_Folder) {helper_figure(fx + 0.75, fz + 0.12, .East, g.box == .Flat)}
		if game.has(g, .Packer) {helper_figure(fx + 0.75, fz + 0.88, .East, g.box == .Closed || g.box == .Taped)}
	}
	if game.has(g, .Operator) && x == 0 {
		for l in 0 ..< game.line_count(g) {
			lz := game.line_z(l)
			if l == 0 && z == 1 {helper_figure(fx + 0.85, fz + 0.3, .North, g.lines[l].copying == 0)}
			if l == 1 && z == lz {helper_figure(fx + 0.5, fz + 0.5, .East, g.lines[l].copying == 0)}
		}
	}
}

draw_scene :: proc() {
	cam = make_cam(&state)
	draw_outside()
	draw_floor()
	cells: [game.GRID_W * game.MAX_D]Cell
	count := 0
	for z in 0 ..< game.depth(&state) {
		for x in 0 ..< game.GRID_W {
			dx := f32(x) + 0.5 - cam.pos.x
			dz := f32(z) + 0.5 - cam.pos.z
			cells[count] = {x, z, dx * dx + dz * dz}
			count += 1
		}
	}
	for i in 1 ..< count { 	// far to near
		c := cells[i]
		j := i - 1
		for j >= 0 && cells[j].dist < c.dist {
			cells[j + 1] = cells[j]
			j -= 1
		}
		cells[j + 1] = c
	}
	for c in cells[:count] {draw_cell(c.x, c.z)}
}

// What the player carries, low in the view, hollow so it hides nothing.
draw_held :: proc() {
	cb :: proc(lo, hi: V3, rgb: u32) {
		corners: [8]V3
		for i in 0 ..< 8 {
			corners[i] = {lo.x if i & 1 == 0 else hi.x, lo.y if i & 2 == 0 else hi.y, lo.z if i & 4 == 0 else hi.z}
		}
		draw_cam_box(corners, 0, rgb, false)
	}
	switch state.held {
	case .None:
	case .Master:
		cb({-0.16, -0.5, 0.75}, {0.16, -0.46, 0.93}, DIM if game.worn(state.held_passes) else MASTER)
	case .Blank, .Copy, .Wound, .Cleaner:
		for i in 0 ..< state.held_n {
			y := f32(i) * 0.045
			cb({-0.16, -0.5 + y, 0.75}, {0.16, -0.46 + y, 0.93}, CLEANER if state.held == .Cleaner else TAPE)
		}
	case .Flat_Sleeve:
		cb({-0.28, -0.5, 0.75}, {0.28, -0.497, 0.95}, CARD)
	case .Sleeved:
		for i in 0 ..< state.held_n {
			y := f32(i) * 0.055
			cb({-0.17, -0.5 + y, 0.75}, {0.17, -0.45 + y, 0.94}, CARD)
		}
	case .Flat_Box:
		cb({-0.4, -0.55, 0.8}, {0.4, -0.545, 1.3}, CARD)
	case .Full_Box:
		cb({-0.22, -0.62, 0.8}, {0.22, -0.3, 1.2}, CARD)
	}
}

// --- HUD -------------------------------------------------------------------------------------

text :: proc(x, y: f32, s: string, rgb: u32 = TEXT, scale: i32 = 1, centered := false) {
	draw_text(x, y, s, rgb, scale, centered)
}

draw_hud :: proc() {
	g := &state
	buf: [64]u8
	if g.phase == .About {
		fill_band(30, 146)
		text(W / 2, 48, "ABOUT", HILITE, 2, true)
		text(W / 2, 66, "VHS Bootlegger of SPLORR!!", TEXT, 1, true)
		text(W / 2, 78, "A SPLORR!! game by TheGrumpyGameDev.", TEXT, 1, true)
		text(W / 2, 94, "Made in Odin by an AI agent (Claude Code)", DIM, 1, true)
		text(W / 2, 104, "at the author's direction.", DIM, 1, true)
		text(W / 2, 118, "Font: m5x7 by Daniel Linssen (CC0).", DIM, 1, true)
		text(W / 2, 128, "Music and sounds made in Web Audio.", DIM, 1, true)
		text(W / 2, 142, fmt.bprintf(buf[:], "Copies made %d   Boxes shipped %d", g.copies, g.shipped), DIM, 1, true)
		text(W / 2, 162, "Press Space or click to go back", HILITE, 1, true)
		return
	}
	if g.phase == .Title {
		fill_band(40, 140)
		text(W / 2, 60, "VHS BOOTLEGGER OF SPLORR!!", HILITE, 2, true)
		text(W / 2, 76, "Copy the master. Rewind. Fold. Sleeve. Box. Belt. Again.", TEXT, 1, true)
		text(W / 2, 88, "Fill orders by the box. Buy upgrades at the order desk.", TEXT, 1, true)
		if remote {
			text(W / 2, 102, "Up/Down: walk   Left/Right: turn", DIM, 1, true)
			text(W / 2, 112, "Rewind/Fast-forward: sidestep   Back: quit", DIM, 1, true)
			text(W / 2, 122, "Select: use whatever you face", DIM, 1, true)
			text(W / 2, 154, "Press Select to start", HILITE, 1, true)
		} else {
			text(W / 2, 102, "W/S or Up/Down: walk   Q/E or Left/Right: turn", DIM, 1, true)
			text(W / 2, 112, "A/D: sidestep   Space: use whatever you face", DIM, 1, true)
			text(W / 2, 122, "Mouse: click sides to turn, top to walk, bottom to use", DIM, 1, true)
			text(W / 2, 132, "M: music on/off   I: about", DIM, 1, true)
			text(W / 2, 154, "Press Space or click to continue" if g.time > 0 || g.cash > 0 || g.owned != {} else "Press Space or click to start", HILITE, 1, true)
			text(W / 2, 170, "About: press I or click here", DIM, 1, true)
		}
		if g.shipped > 0 || g.copies > 0 {
			text(W / 2, 143, fmt.bprintf(buf[:], "Copies made %d   Boxes shipped %d", g.copies, g.shipped), DIM, 1, true)
		}
		return
	}
	box := "BOX -"
	#partial switch g.box {
	case .Open, .Closed, .Taped:
		box = fmt.bprintf(buf[:], "BOX %d/%d", g.box_tapes, game.BOX_TAPES)
	case .Flat:
		box = "BOX flat"
	}
	text(4, 10, box)
	sbuf: [48]u8
	text(W / 2, 10, fmt.bprintf(sbuf[:], "ORDER %d/%d  $%d", g.order_shipped, game.order_boxes(g), game.order_pay(g)), TEXT, 1, true)
	mbuf: [16]u8
	cash := fmt.bprintf(mbuf[:], "$%d", g.cash) if g.cash >= 0 else fmt.bprintf(mbuf[:], "OWE $%d", -g.cash)
	text(W - 4 - f32(len(cash)) * 5, 10, cash, HILITE if g.cash >= 0 else DIRTY)
	cbuf: [32]u8
	copier := "COPIER idle"
	busy := false
	for l in 0 ..< game.line_count(g) {
		if c := g.lines[l].copying; c > 0 {
			copier = fmt.bprintf(cbuf[:], "COPYING %ds", int(c + 0.99))
			busy = true
			break
		}
	}
	text(4, 20, copier, HILITE if busy else DIM)
	hbuf: [32]u8
	if g.held != .None {
		tbuf: [32]u8
		h := fmt.bprintf(hbuf[:], "HOLDING %s", game.held_text(g, tbuf[:]))
		text(W - 4 - 5 * f32(len(h)), 20, h, DIM)
	}
	draw_held()
	if g.shop {
		draw_shop()
		return
	}
	if g.message != "" {
		backed_line(H - 6, g.message, HILITE)
	} else {
		d := game.describe(g)
		if d != "" {backed_line(H - 6, d, DIM)}
	}
}

// The catalogue at the order desk: the order, the cash, then what can be bought, one line each.
SHOP_ROWS :: 9
draw_shop :: proc() {
	g := &state
	buf: [96]u8
	fill_band(26, 168)
	text(W / 2, 38, "ORDER DESK", HILITE, 1, true)
	cbuf: [16]u8
	text(W / 2, 50, fmt.bprintf(buf[:], "Order %d: %d of %s shipped, pays $%d", g.orders_filled + 1, g.order_shipped, game.counted(cbuf[:], game.order_boxes(g), "box", "boxes"), game.order_pay(g)), TEXT, 1, true)
	if g.cash >= 0 {
		text(W / 2, 60, fmt.bprintf(buf[:], "Cash $%d   Orders filled %d", g.cash, g.orders_filled), TEXT, 1, true)
	} else {
		text(W / 2, 60, fmt.bprintf(buf[:], "Owed $%d   Orders filled %d", -g.cash, g.orders_filled), DIRTY, 1, true)
	}
	items: [game.SHOP_MAX]game.Shop_Item
	n := game.shop_items(g, items[:])
	first := clamp(g.shop_sel - SHOP_ROWS / 2, 0, max(0, n + 1 - SHOP_ROWS))
	y: f32 = 76
	blurb := ""
	bbuf: [48]u8
	for i in first ..< min(n + 1, first + SHOP_ROWS) {
		sel := i == g.shop_sel
		if i == n {
			text(W / 2, y, "> Leave <" if sel else "Leave", HILITE if sel else DIM, 1, true)
			break
		}
		it := items[i]
		col: u32 = TEXT
		pbuf: [32]u8
		nbuf: [32]u8
		name: string
		price: string
		switch it.kind {
		case .Supply:
			e := game.SUPPLIES[it.supply]
			name = e.name
			price = fmt.bprintf(pbuf[:], "$%d", e.price)
			credit := game.on_account(g, it.supply)
			if credit {price = fmt.bprintf(pbuf[:], "$%d on acct", e.price)}
			if g.cash < e.price && !credit {col = DIM}
			if sel {
				blurb = "None left: on account, paid from orders." if credit else fmt.bprintf(bbuf[:], "You have %d.", game.stock(g, it.supply)^)
			}
		case .Quality:
			p := game.quality_price(g)
			name = fmt.bprintf(nbuf[:], "Better copies %d", g.quality + 1)
			price = fmt.bprintf(pbuf[:], "$%d", p)
			if g.cash < p {col = DIM}
			if sel {blurb = fmt.bprintf(bbuf[:], "A box pays $%d, not $%d.", game.box_pay(g) + game.QUALITY_PAY, game.box_pay(g))}
		case .Master:
			p := game.master_price(g)
			name = "New master tape"
			price = fmt.bprintf(pbuf[:], "$%d", p)
			credit := game.master_on_account(g) && !g.master_on_shelf
			if credit {price = fmt.bprintf(pbuf[:], "$%d on acct", p)}
			if (g.cash < p && !credit) || g.master_on_shelf {col = DIM}
			if sel {blurb = fmt.bprintf(bbuf[:], "Good for %d copies. On the master's shelf.", game.MASTER_PASSES)}
		case .Upgrade:
			e := game.CATALOGUE[it.upgrade]
			name = e.name
			price = fmt.bprintf(pbuf[:], "$%d", e.price)
			switch {
			case !game.unlocked(g, it.upgrade):
				col = DIM
				price = fmt.bprintf(pbuf[:], "after %d orders", e.orders)
			case g.cash < e.price:
				col = DIM
			}
			if sel {blurb = e.blurb}
		}
		if sel {
			col = HILITE
			text(14, y, ">", HILITE)
		}
		text(22, y, name, col)
		text(W - 14 - f32(len(price)) * 5, y, price, col)
		y += 10
	}
	if blurb != "" {text(W / 2, 176, blurb, DIM, 1, true)}
	if g.message != "" {
		text(W / 2, 188, g.message, HILITE, 1, true)
	} else {
		text(W / 2, 188, "Up/Down: choose   Space: buy   Turn: leave", DIM, 1, true)
	}
}

// A centred line of text on a dark backing, so the scene's lines don't run through it (December 14, 2026,
// after the playthrough found the box table's edge crossing its line). The width is estimated: m5x7 is
// about 5 px a character.
backed_line :: proc(y: f32, s: string, rgb: u32) {
	w := f32(len(s)) * 5 + 12
	x0, x1 := max(0, W / 2 - w / 2), min(W, W / 2 + w / 2)
	pts := [8]f32{x0, y - 9, x1, y - 9, x1, y + 3, x0, y + 3}
	poly(&pts[0], 4, BG, 0.85, BG, false)
	text(W / 2, y, s, rgb, 1, true)
}

fill_band :: proc(y, h: f32) {
	pts := [8]f32{0, y, W, y, W, y + h, 0, y + h}
	poly(&pts[0], 4, BG, 0.85, BG, false)
}

draw :: proc() {
	clear_screen(BG)
	draw_scene()
	draw_hud()
}
