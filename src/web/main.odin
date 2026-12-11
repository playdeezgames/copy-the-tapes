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
	// Counts kept between visits in localStorage: 0 copies, 1 boxes shipped.
	load_count :: proc(which: i32) -> i32 ---
	save_counts :: proc(copies, shipped: i32) ---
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
TEXT :: 0xd8f5dc
DIM :: 0x6f9a7a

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

main :: proc() {
	ctx = context
	remote = bool(remote_mode())
	state = game.new_game()
	state.copies = int(load_count(0))
	state.shipped = int(load_count(1))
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
	copies, shipped := state.copies, state.shipped
	state = game.new_game()
	state.copies, state.shipped = copies, shipped
	return true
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
	state.held = .Sleeved
	state.px, state.pz, state.facing = game.GRID_W - 2, 3, .East
	draw()
}

tick :: proc(dt: f32) {
	anim += dt
	game.update(&state, dt)
	for s in game.take_sounds(&state) {play_sound(i32(s))}
	if state.copies != saved_copies || state.shipped != saved_shipped {
		saved_copies, saved_shipped = state.copies, state.shipped
		save_counts(i32(state.copies), i32(state.shipped))
	}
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

make_cam :: proc(g: ^game.Game) -> Cam {
	f := dir_v(g.facing)
	r := dir_v(game.turn(g.facing, 1))
	pos := V3{f32(g.px) + 0.5, EYE, f32(g.pz) + 0.5} - f * BACK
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

sleeved_on :: proc(c: V3) {
	box_on(c, SLEEVE_W, SLEEVE_H, SLEEVE_L, 1, CARD)
	y := c.y + SLEEVE_H + 0.002
	draw_world_line({c.x, y, c.z - SLEEVE_L * 0.35}, {c.x, y, c.z + SLEEVE_L * 0.35}, TAPE) // the spine label
}

// A sleeve being folded: flat, then its walls up, then its top over.
sleeve_stage_on :: proc(c: V3, folds: int) {
	if folds == 0 {
		sheet({c.x, c.y + 0.003, c.z}, SLEEVE_W * 2 + SLEEVE_H * 2, SLEEVE_L, 1, CARD)
		return
	}
	sheet({c.x, c.y + 0.003, c.z}, SLEEVE_W, SLEEVE_L, 0, CARD)
	x0, x1 := c.x - SLEEVE_W / 2, c.x + SLEEVE_W / 2
	z0, z1 := c.z - SLEEVE_L / 2, c.z + SLEEVE_L / 2
	y0, y1 := c.y, c.y + SLEEVE_H
	for x in ([2]f32{x0, x1}) {
		q := [4]V3{{x, y0, z0}, {x, y0, z1}, {x, y1, z1}, {x, y1, z0}}
		draw_world_poly(q[:], 0, CARD)
	}
	if folds >= 2 {
		q := [4]V3{{x0, y1, z0}, {c.x, y1, z0}, {c.x, y1, z1}, {x0, y1, z1}}
		draw_world_poly(q[:], 0, CARD)
	} else {
		// The top panel still lies flat beside it.
		sheet({x1 + SLEEVE_W / 2, c.y + 0.003, c.z}, SLEEVE_W, SLEEVE_L, 0, CARD)
	}
}

// A little box on the table at c: flat, folding, open (filled with sleeved copies), closed, taped.
little_box_on :: proc(c: V3) {
	g := &state
	x0, x1 := c.x - BOX_X / 2, c.x + BOX_X / 2
	z0, z1 := c.z - BOX_Z / 2, c.z + BOX_Z / 2
	y0, y1 := c.y, c.y + BOX_Y
	switch g.box {
	case .Empty:
	case .Flat:
		if g.box_folds == 0 {
			sheet({c.x, c.y + 0.003, c.z}, 0.78, 0.78, 1, CARD)
			return
		}
		sheet({c.x, c.y + 0.003, c.z}, BOX_X, BOX_Z, 0, CARD)
		for x in ([2]f32{x0, x1}) {
			q := [4]V3{{x, y0, z0}, {x, y0, z1}, {x, y1, z1}, {x, y1, z0}}
			draw_world_poly(q[:], 0, CARD)
		}
		if g.box_folds >= 2 {
			for z in ([2]f32{z0, z1}) {
				q := [4]V3{{x0, y0, z}, {x1, y0, z}, {x1, y1, z}, {x0, y1, z}}
				draw_world_poly(q[:], 0, CARD)
			}
		}
	case .Open:
		open_box(c)
	case .Closed, .Taped:
		box_on(c, BOX_X, BOX_Y, BOX_Z, 1, CARD)
		draw_world_line({c.x, y1 + 0.002, z0}, {c.x, y1 + 0.002, z1}, CARD)
		if g.box == .Taped {
			for dx in ([2]f32{-0.025, 0.025}) {
				x := c.x + dx
				draw_world_line({x, y1 + 0.003, z0 - 0.002}, {x, y1 + 0.003, z1 + 0.002}, LABEL)
				draw_world_line({x, y1, z0 - 0.003}, {x, y1 - 0.08, z0 - 0.003}, LABEL)
				draw_world_line({x, y1, z1 + 0.003}, {x, y1 - 0.08, z1 + 0.003}, LABEL)
			}
		}
	}
}

// An open box: the bottom, the walls seen from inside, the copies standing in it (2 wide, 8 deep),
// then the walls seen from outside, then the flaps standing up.
open_box :: proc(c: V3) {
	g := &state
	x0, x1 := c.x - BOX_X / 2, c.x + BOX_X / 2
	z0, z1 := c.z - BOX_Z / 2, c.z + BOX_Z / 2
	y0, y1 := c.y, c.y + BOX_Y
	sheet({c.x, c.y + 0.002, c.z}, BOX_X, BOX_Z, 1, CARD)
	Wall :: struct {
		q:       [4]V3,
		outside: bool, // the camera sees its outer face
	}
	walls := [4]Wall {
		{{{x0, y0, z0}, {x0, y0, z1}, {x0, y1, z1}, {x0, y1, z0}}, cam.pos.x < x0},
		{{{x1, y0, z0}, {x1, y0, z1}, {x1, y1, z1}, {x1, y1, z0}}, cam.pos.x > x1},
		{{{x0, y0, z0}, {x1, y0, z0}, {x1, y1, z0}, {x0, y1, z0}}, cam.pos.z < z0},
		{{{x0, y0, z1}, {x1, y0, z1}, {x1, y1, z1}, {x0, y1, z1}}, cam.pos.z > z1},
	}
	for &w in walls {if !w.outside {draw_world_poly(w.q[:], 1, CARD)}}
	// Copies stand on their short end: x is the sleeve's width, z its thickness, y its length.
	sw, st: f32 = (BOX_X - 0.01) / 2, (BOX_Z - 0.01) / 8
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
		box_on({px, y0 + 0.003, pz}, sw - 0.008, BOX_Y - 0.02, st - 0.006, 1, CARD)
	}
	for &w in walls {if w.outside {draw_world_poly(w.q[:], 1, CARD)}}
	// Flaps standing up, leaning out.
	lean: f32 = 0.06
	fh: f32 = BOX_Y * 0.45
	flaps := [4][4]V3 {
		{{x0, y1, z0}, {x0, y1, z1}, {x0 - lean, y1 + fh, z1}, {x0 - lean, y1 + fh, z0}},
		{{x1, y1, z0}, {x1, y1, z1}, {x1 + lean, y1 + fh, z1}, {x1 + lean, y1 + fh, z0}},
		{{x0, y1, z0}, {x1, y1, z0}, {x1, y1 + fh, z0 - lean}, {x0, y1 + fh, z0 - lean}},
		{{x0, y1, z1}, {x1, y1, z1}, {x1, y1 + fh, z1 + lean}, {x0, y1 + fh, z1 + lean}},
	}
	for &f in flaps {draw_world_poly(f[:], 0, CARD)}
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

// A rectangle on the copier's front face, from (u0, v0) to (u1, v1): u across the unit, v up.
panel_rect :: proc(x: int, u0, v0, u1, v1: f32, fill: u32, fill_alpha: f32, rgb: u32) {
	fx: f32 = f32(x)
	zf: f32 = FRONT + 0.004
	q := [4]V3{{fx + u0, v0, zf}, {fx + u1, v0, zf}, {fx + u1, v1, zf}, {fx + u0, v1, zf}}
	fill_world_poly(q[:], fill, fill_alpha, rgb)
}

blink :: proc() -> bool {return int(anim * 3) % 2 == 0}

copier_unit :: proc(x: int, rgb: u32) {
	fx := f32(x)
	draw_world_box({fx + 0.03, 0, 0.06}, {fx + 0.97, 0.95, FRONT}, 1, rgb)
}

// A deck: the tape slot (showing the tape's end when loaded), a REWIND button with its << mark, and a
// bar showing how far the tape is wound.
deck_face :: proc(x: int, loaded: bool, tape_rgb: u32, rewinding, busy: bool, pos: f32) {
	panel_rect(x, 0.2, 0.62, 0.8, 0.74, BG, 1, MACHINE)
	if loaded {panel_rect(x, 0.26, 0.645, 0.74, 0.715, tape_rgb, 0.9, tape_rgb)}
	lit := rewinding && blink()
	panel_rect(x, 0.12, 0.28, 0.32, 0.44, HILITE, 1 if lit else 0, HILITE if lit else MACHINE)
	fx := f32(x)
	zf: f32 = FRONT + 0.006
	for off in ([2]f32{0, 0.06}) {
		u := 0.16 + off
		draw_world_line({fx + u + 0.05, 0.40, zf}, {fx + u, 0.36, zf}, BG if lit else MACHINE)
		draw_world_line({fx + u, 0.36, zf}, {fx + u + 0.05, 0.32, zf}, BG if lit else MACHINE)
	}
	panel_rect(x, 0.4, 0.32, 0.88, 0.40, BG, 1, MACHINE_DIM if !loaded else MACHINE)
	if loaded && pos > 0.01 {
		col: u32 = HILITE if busy else MACHINE
		panel_rect(x, 0.4, 0.32, 0.4 + 0.48 * pos, 0.40, col, 0.8, col)
	}
}

control_face :: proc(x: int) {
	g := &state
	copying := g.copying > 0
	lit := copying && blink()
	panel_rect(x, 0.3, 0.45, 0.7, 0.72, HILITE, 1 if lit else 0, HILITE if lit else MACHINE)
	// COPY written on the button as two little stacked tape shapes: a plain mark keeps it wireframe.
	fx := f32(x)
	zf: f32 = FRONT + 0.006
	mark: u32 = BG if lit else MACHINE
	draw_world_line({fx + 0.38, 0.585, zf}, {fx + 0.62, 0.585, zf}, mark)
	draw_world_line({fx + 0.5, 0.5, zf}, {fx + 0.5, 0.67, zf}, mark)
	panel_rect(x, 0.12, 0.18, 0.88, 0.27, BG, 1, MACHINE)
	if copying {
		p := game.master_position(g)
		panel_rect(x, 0.12, 0.18, 0.12 + 0.76 * p, 0.27, HILITE, 0.8, HILITE)
	}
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
	for x in 0 ..= game.GRID_W {
		draw_world_line({f32(x), 0, 0}, {f32(x), 0, f32(game.GRID_D)}, FLOOR_LINE)
	}
	for z in 0 ..= game.GRID_D {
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
	st := game.station_at(x, z)
	for d in game.Dir {
		if game.in_room(x + game.DIR_DX[d], z + game.DIR_DZ[d]) {continue}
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
	case .Master_Shelf:
		c := table(x, z, hi(faced, FURNITURE))
		if g.master_on_shelf {tape_on(c, MASTER, true)}
	case .Master_Deck:
		copier_unit(x, hi(faced, MACHINE))
		deck_face(x, g.master_in_deck, MASTER, g.master_rewind > 0, g.copying > 0 || g.master_rewind > 0, game.master_position(g))
	case .Copy_Button:
		copier_unit(x, hi(faced, MACHINE))
		control_face(x)
	case .Copy_Deck:
		copier_unit(x, hi(faced, MACHINE))
		deck_face(x, g.copy_deck != .Empty, TAPE, g.copy_rewind > 0, g.copying > 0 || g.copy_rewind > 0, game.copy_position(g))
	case .Blanks:
		c := table(x, z, hi(faced, FURNITURE))
		for i in 0 ..< 5 {tape_on({c.x, c.y + f32(i) * (TAPE_H + 0.004), c.z}, TAPE, false)}
	case .Sleeves:
		c := table(x, z, hi(faced, FURNITURE))
		for i in 0 ..< 6 {sheet({c.x, c.y + 0.004 + f32(i) * 0.012, c.z}, SLEEVE_W * 2 + SLEEVE_H * 2, SLEEVE_L, 1, CARD)}
	case .Flat_Boxes:
		c := table(x, z, hi(faced, FURNITURE))
		for i in 0 ..< 5 {sheet({c.x, c.y + 0.004 + f32(i) * 0.014, c.z}, 0.78, 0.78, 1, CARD)}
	case .Sleeve_Table:
		c := table(x, z, hi(faced, FURNITURE))
		switch g.sleeve {
		case .Empty:
		case .Flat:
			sleeve_stage_on(c, g.sleeve_folds)
		case .Folded:
			box_on(c, SLEEVE_W, SLEEVE_H, SLEEVE_L, 1, CARD)
		case .Sleeved:
			sleeved_on(c)
		}
	case .Box_Table:
		c := table(x, z, hi(faced, FURNITURE))
		little_box_on(c)
	case .Belt:
		draw_belt_cell(x, hi(faced, MACHINE))
	}
}

draw_scene :: proc() {
	cam = make_cam(&state)
	draw_outside()
	draw_floor()
	cells: [game.GRID_W * game.GRID_D]Cell
	count := 0
	for z in 0 ..< game.GRID_D {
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
		cb({-0.16, -0.5, 0.75}, {0.16, -0.46, 0.93}, MASTER)
	case .Blank, .Copy:
		cb({-0.16, -0.5, 0.75}, {0.16, -0.46, 0.93}, TAPE)
	case .Flat_Sleeve:
		cb({-0.28, -0.5, 0.75}, {0.28, -0.497, 0.95}, CARD)
	case .Sleeved:
		cb({-0.17, -0.5, 0.75}, {0.17, -0.45, 0.94}, CARD)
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

clock :: proc(buf: []u8, secs: f32) -> string {
	s := int(secs)
	return fmt.bprintf(buf, "%d:%02d", s / 60, s % 60)
}

draw_hud :: proc() {
	g := &state
	buf: [64]u8
	tbuf: [16]u8
	if g.phase == .Title {
		fill_band(46, 108)
		text(W / 2, 68, "COPY THE TAPES", HILITE, 2, true)
		text(W / 2, 84, "Copy the master. Rewind. Fold. Sleeve. Box. Belt. Again.", TEXT, 1, true)
		if remote {
			text(W / 2, 100, "Up/Down: walk   Left/Right: turn", DIM, 1, true)
			text(W / 2, 110, "Rewind/Fast-forward: sidestep   Back: quit", DIM, 1, true)
			text(W / 2, 120, "Select: use whatever you face", DIM, 1, true)
			text(W / 2, 140, "Press Select to start", HILITE, 1, true)
		} else {
			text(W / 2, 100, "W/S or Up/Down: walk   Q/E or Left/Right: turn", DIM, 1, true)
			text(W / 2, 111, "A/D: sidestep   Space: use whatever you face", DIM, 1, true)
			text(W / 2, 140, "Press Space to start", HILITE, 1, true)
		}
		if g.shipped > 0 || g.copies > 0 {
			text(W / 2, 126, fmt.bprintf(buf[:], "Copies made %d   Boxes shipped %d", g.copies, g.shipped), DIM, 1, true)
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
	sbuf: [32]u8
	text(W / 2, 10, fmt.bprintf(sbuf[:], "SHIPPED %d", g.shipped), TEXT, 1, true)
	text(W - 32, 10, clock(tbuf[:], g.time))
	cbuf: [32]u8
	copier := "COPIER idle"
	if g.copying > 0 {copier = fmt.bprintf(cbuf[:], "COPYING %ds", int(g.copying + 0.99))}
	text(4, 20, copier, HILITE if g.copying > 0 else DIM)
	hbuf: [32]u8
	if g.held != .None {text(W - 4 - 5 * 18, 20, fmt.bprintf(hbuf[:], "HOLDING %s", game.HELD_NAMES[g.held]), DIM)}
	draw_held()
	if g.message != "" {
		text(W / 2, H - 6, g.message, HILITE, 1, true)
	} else {
		d := game.describe(g)
		if d != "" {text(W / 2, H - 6, d, DIM, 1, true)}
	}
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
