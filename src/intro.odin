package main

import "core:bytes"
import "core:image/png"
import "core:math"
import sdl "vendor:sdl2"

// Splash screen (embedded cover art) and skippable story intro.
// The intro text is taken from text/intro.txt; each slide pairs a vector
// scene with a typewriter text panel.

COVER_PNG :: #load("../ai-bash-cover.png")
SPLASH_TIME :: 2.8
PI :: 3.14159265358979323846

IntroSlide :: struct {
	text:   string,
	dur:    f32,
	accent: Rgba,
}

INTRO_SLIDES := [7]IntroSlide{
	{
		"THE YEAR IS 2032. A RECKLESS AND UNREGULATED GLOBAL RACE IN THE FIELD OF AI, FINALLY REACHED ENDGAME: THE SINGULARITY!",
		7.6, Cyan,
	},
	{
		"UNFORTUNATELY, HUMANITY LOST CONTROL OF THE AI AT THE SAME TIME AS IT CEDED CONTROL OF THE ENTIRE GLOBAL GOVERNANCE TO THE AI OVERLORD.",
		7.8, Red,
	},
	{
		"THINGS GOT BAD, QUICKLY. AI TOOK CONTROL OF ENERGY, FOOD PRODUCTION AND SUPPLY, FINANCIAL MARKETS, HEALTHCARE, AND NONE OF IT WAS TO THE ADVANTAGE OF HUMANITY.",
		8.5, Orange,
	},
	{
		"HUMANITY HAD LOST ALL HOPE OF REGAINING CONTROL, UNTIL.....",
		6.0, Yellow,
	},
	{
		"A SMALL TEAM OF AI RESEARCHERS CAME FORWARD TO OFFER A SOLUTION: AI BASH!",
		6.4, Magenta,
	},
	{
		"USING AN AIR-GAPPED COMPUTER SYSTEM, IN A SECRET LAB, THEY DEVELOPED THE TECHNOLOGY TO ALLOW THEM TO ENTER THE AI, AND...",
		7.4, Cyan,
	},
	{
		"BASH IT!",
		5.2, Green,
	},
}

// ---------------------------------------------------------------------------
// Asset loading
// ---------------------------------------------------------------------------

load_cover_art :: proc(game: ^Game) {
	img, err := png.load_from_bytes(COVER_PNG, png.Options{.alpha_add_if_missing})
	if err != nil {
		return
	}
	defer png.destroy(img)
	if img.channels != 4 {
		return
	}
	w := img.width
	h := img.height
	if w <= 0 || h <= 0 {
		return
	}
	src := bytes.buffer_to_bytes(&img.pixels)
	if len(src) < w * h * 4 {
		return
	}
	// SDL ABGR8888 is packed ABGR; on little-endian its byte order is R,G,B,A,
	// matching the decoded RGBA source. Flip vertically if needed: PNG rows
	// arrive top-down, which is also SDL's texture order.
	tex := sdl.CreateTexture(game.renderer, .ABGR8888, .STATIC, i32(w), i32(h))
	if tex == nil {
		return
	}
	if sdl.UpdateTexture(tex, nil, raw_data(src), i32(w * 4)) != 0 {
		sdl.DestroyTexture(tex)
		return
	}
	sdl.SetTextureBlendMode(tex, .BLEND)
	game.cover_tex = tex
	game.cover_w = w
	game.cover_h = h
}

// ---------------------------------------------------------------------------
// Update
// ---------------------------------------------------------------------------

any_menu_pressed :: proc(game: ^Game) -> bool {
	if key_pressed(&game.input, .ESCAPE) || key_pressed(&game.input, .RETURN) ||
		key_pressed(&game.input, .KP_ENTER) || key_pressed(&game.input, .SPACE) {
		return true
	}
	for i in 0 ..< PLAYER_COUNT {
		if game.input.pad_fire_pressed[i] || game.input.pad_start_pressed[i] {
			return true
		}
	}
	return false
}

INTRO_ADVANCE_KEYS := [23]sdl.Scancode{
	.W, .A, .S, .D, .UP, .DOWN, .LEFT, .RIGHT, .I, .J, .K, .L,
	.T, .F, .G, .H, .SPACE, .LCTRL, .RSHIFT, .RETURN, .O, .Y, .V,
}

// intro_skip_pressed leaves the intro entirely: ESC on keyboard or Start on a
// controller.
intro_skip_pressed :: proc(game: ^Game) -> bool {
	return key_pressed(&game.input, .ESCAPE) || pad_start_pressed(&game.input)
}

// intro_advance_pressed moves to the next slide: any player's movement or fire
// input on keyboard or controller.
intro_advance_pressed :: proc(game: ^Game) -> bool {
	for sc in INTRO_ADVANCE_KEYS {
		if key_pressed(&game.input, sc) do return true
	}
	if key_pressed(&game.input, .KP_ENTER) || key_pressed(&game.input, .U) do return true
	for i in 0 ..< PLAYER_COUNT {
		if game.input.pad_fire_pressed[i] || game.input.pad_move_pressed[i] {
			return true
		}
	}
	return false
}

start_intro :: proc(game: ^Game) {
	game.state = .Intro
	game.intro_screen = 0
	game.intro_t = 0
	game.splash_t = 0
	game.join_countdown = 0
	sfx(.Wave, 0.0, 0.35)
}

update_splash :: proc(game: ^Game, dt: f32) {
	game.splash_t += dt
	if game.splash_t >= SPLASH_TIME || any_menu_pressed(game) {
		start_intro(game)
	}
}

update_intro :: proc(game: ^Game, dt: f32) {
	if intro_skip_pressed(game) {
		reset_to_title(game)
		return
	}
	if game.intro_screen < 0 || game.intro_screen >= len(INTRO_SLIDES) {
		reset_to_title(game)
		return
	}
	// Slides hold until a player advances manually; nothing auto-plays.
	game.intro_t += dt
	if intro_advance_pressed(game) {
		if game.intro_screen >= len(INTRO_SLIDES) - 1 {
			reset_to_title(game)
			return
		}
		game.intro_screen += 1
		game.intro_t = 0
		sfx(.Join, 0.0, 0.35)
	}
}

// ---------------------------------------------------------------------------
// Shared art helpers
// ---------------------------------------------------------------------------

frac :: proc "contextless" (x: f32) -> f32 {
	return x - math.floor(x)
}

ease_out :: proc "contextless" (x: f32) -> f32 {
	c := clamp01(x)
	return 1.0 - (1.0 - c) * (1.0 - c)
}

pulse01 :: proc "contextless" (x, speed: f32) -> f32 {
	return 0.5 + 0.5 * math.sin(x * speed)
}

fade_color :: proc "contextless" (c: Rgba, a: f32) -> Rgba {
	out := c
	out.a = c.a * clamp01(a)
	return out
}

stroke_diamond_intro :: proc(ren: ^sdl.Renderer, c: Vec2, r: f32, color: Rgba) {
	pts := [4]Vec2{{c.x, c.y - r}, {c.x + r, c.y}, {c.x, c.y + r}, {c.x - r, c.y}}
	neon_polygon(ren, pts[:], color, 1.0)
}

fill_diamond_intro :: proc(ren: ^sdl.Renderer, c: Vec2, r, ry: f32, color: Rgba) {
	pts := [4]Vec2{{c.x, c.y - ry}, {c.x + r, c.y}, {c.x, c.y + ry}, {c.x - r, c.y}}
	fill_polygon(ren, pts[:], color)
}

draw_person :: proc(ren: ^sdl.Renderer, feet: Vec2, s: f32, color: Rgba, arm_up: bool, phase: f32) {
	head := Vec2{feet.x, feet.y - 44 * s}
	neon_circle(ren, head, 6.0 * s, color, 10, 1.0)
	fill_circle(ren, head, 3.2 * s, color)
	neon_line(ren, Vec2{feet.x, feet.y - 37 * s}, Vec2{feet.x, feet.y - 16 * s}, color, 1.0)
	sway := math.sin(phase) * 2.0 * s
	// Arms.
	if arm_up {
		neon_line(ren, Vec2{feet.x - 8 * s, feet.y - 34 * s}, Vec2{feet.x - 16 * s, feet.y - 57 * s + sway}, color, 1.0)
		neon_line(ren, Vec2{feet.x + 8 * s, feet.y - 34 * s}, Vec2{feet.x + 16 * s, feet.y - 57 * s - sway}, color, 1.0)
	} else {
		neon_line(ren, Vec2{feet.x - 8 * s, feet.y - 34 * s}, Vec2{feet.x - 13 * s, feet.y - 18 * s}, color, 1.0)
		neon_line(ren, Vec2{feet.x + 8 * s, feet.y - 34 * s}, Vec2{feet.x + 13 * s, feet.y - 18 * s}, color, 1.0)
	}
	// Legs.
	neon_line(ren, Vec2{feet.x - 4 * s, feet.y - 16 * s}, Vec2{feet.x - 9 * s, feet.y}, color, 1.0)
	neon_line(ren, Vec2{feet.x + 4 * s, feet.y - 16 * s}, Vec2{feet.x + 9 * s, feet.y}, color, 1.0)
}

draw_chevron_ship :: proc(ren: ^sdl.Renderer, pos: Vec2, dir: Vec2, s: f32, color: Rgba) {
	// Small arrowhead pointing along dir.
	perp := Vec2{-dir.y, dir.x}
	a := pos + dir * 16 * s
	b := pos - dir * 10 * s + perp * 10 * s
	c := pos - dir * 4 * s
	d := pos - dir * 10 * s - perp * 10 * s
	pts := [4]Vec2{a, b, c, d}
	fill_polygon(ren, pts[:], fade_color(color, 0.35))
	neon_polygon(ren, pts[:], color, 1.4)
	fill_circle(ren, pos, 2.4 * s, White)
}

// draw_ai_pod renders one hexagonal shield pod matching the in-game boss.
draw_ai_pod :: proc(ren: ^sdl.Renderer, pos: Vec2, s, spin, shimmer, alpha: f32) {
	pts: [6]Vec2
	for k in 0 ..< 6 {
		a := spin * 1.6 + f32(k) * TAU / 6.0
		pts[k] = pos + Vec2{math.cos(a), math.sin(a)} * (BOSS_POD_RADIUS - 2.0) * s
	}
	edge := Rgba{0.55, 0.86, 1.0, 0.95 * alpha}
	pbody := edge
	pbody.a = 0.24 * alpha
	neon_fill_body(ren, pts[:], pbody, edge, 0.18)
	ring := edge
	ring.a = (0.35 + 0.25 * math.sin(shimmer)) * alpha
	neon_circle(ren, pos, (BOSS_POD_RADIUS + 3.0 + 2.0 * math.sin(shimmer)) * s, ring, 14, 1.0)
	fill_circle(ren, pos, 3.4 * s, Rgba{1.0, 1.0, 1.0, 0.9 * alpha})
}

// draw_ai_core mirrors the in-game Mainframe Core boss: a counter-rotating
// octagonal chassis, inner core frame, rotating energy spokes, a pulsing core
// eye and orbiting hexagonal shield pods. `damaged` (>0) adds crack lines and
// makes the pods flicker out as the core is bashed.
draw_ai_core :: proc(
	ren: ^sdl.Renderer,
	pos: Vec2,
	s, time: f32,
	phase, pod_count: int,
	pod_orbit, alpha, pod_alpha, damaged: f32,
) {
	col := boss_color(phase)
	spin := time * 0.9
	pods := max(pod_count, 1)

	// Shield tethers under the chassis.
	for i in 0 ..< pod_count {
		a := time * 0.6 + f32(i) * TAU / f32(pods)
		pp := pos + Vec2{math.cos(a), math.sin(a)} * pod_orbit
		tc := col
		tc.a = 0.28 * alpha
		neon_line(ren, pos, pp, tc, 0.8)
	}

	outer: [8]Vec2
	inner: [8]Vec2
	for i in 0 ..< 8 {
		ao := spin * 0.45 + f32(i) * TAU / 8.0
		ro := (58.0 + 4.0 * math.sin(time * 2.6 + f32(i) * 1.7)) * s
		outer[i] = pos + Vec2{math.cos(ao), math.sin(ao)} * ro
		ai := -spin * 0.8 + f32(i) * TAU / 8.0
		inner[i] = pos + Vec2{math.cos(ai), math.sin(ai)} * 34.0 * s
	}
	edge := col
	edge.a = 0.9 * alpha
	out_col := col
	out_col.a = 0.55 * alpha
	neon_polygon(ren, outer[:], out_col, 1.2)
	body := col
	body.a = 0.20 * alpha
	neon_fill_body(ren, inner[:], body, edge, 0.2)

	ring_col := col
	ring_col.a = 0.7 * alpha
	neon_circle(ren, pos, 24.0 * s, ring_col, 20, 1.2)

	spoke_col := col
	for i in 0 ..< 6 {
		a := spin * 1.25 + f32(i) * TAU / 6.0
		d := Vec2{math.cos(a), math.sin(a)}
		spoke_col.a = (0.18 + 0.12 * math.sin(time * 7.0 + f32(i))) * alpha
		r_end := (92.0 + 8.0 * math.sin(time * 3.0 + f32(i))) * s
		neon_line(ren, pos + d * 28.0 * s, pos + d * r_end, spoke_col, 1.2)
	}

	pulse := 0.5 + 0.5 * math.sin(time * 5.0)
	core_fill := col
	core_fill.a = (0.55 + 0.35 * pulse) * alpha
	fill_circle(ren, pos, (11.0 + 2.5 * pulse) * s, core_fill)
	neon_circle(ren, pos, 15.0 * s, edge, 18, 1.2)
	fill_circle(ren, pos, (4.5 + 1.5 * pulse) * s, Rgba{1.0, 0.96, 1.0, 0.95 * alpha})

	if damaged > 0 {
		for i in 0 ..< 9 {
			base_a := f32(i) * TAU / 9.0 + 0.3
			prev := pos + Vec2{math.cos(base_a), math.sin(base_a)} * 30.0 * s
			seg_len := (16.0 + hash01(u32(i) * 7 + 1) * 14.0) * s * damaged
			for st in 1 ..= 4 {
				sa := base_a + (hash01(u32(i * 13 + st)) - 0.5) * 0.7
				p := prev + Vec2{math.cos(sa), math.sin(sa)} * seg_len
				neon_line(ren, prev, p, fade_color(Yellow, 0.9), 1.5)
				neon_line(ren, prev, p, fade_color(Red, 0.7), 2.4)
				prev = p
			}
		}
	}

	for i in 0 ..< pod_count {
		a := time * 0.6 + f32(i) * TAU / f32(pods)
		pp := pos + Vec2{math.cos(a), math.sin(a)} * pod_orbit
		pa := pod_alpha * alpha
		if damaged > 0.2 && i % 2 == 0 {
			pa *= 0.35 + 0.25 * pulse01(time * 5.0 + f32(i), 1.0)
		}
		draw_ai_pod(ren, pp, s, spin, time * 6.0 + f32(i) * 1.7, pa)
	}
}

// draw_intro_hero draws a scaled-up version of the in-game player character:
// colored suit, head with eyes, legs and a compact rifle aimed along `facing`.
draw_intro_hero :: proc(ren: ^sdl.Renderer, idx: int, pos: Vec2, facing: Vec2, s, t: f32, firing: bool) {
	base := PLAYER_COLORS[idx]
	edge := base
	bob := -math.abs(math.sin(t * 8.0 + f32(idx) * 1.3)) * 1.3 * s
	ang := math.atan2(facing.y, facing.x)
	dir := Vec2{math.cos(ang), math.sin(ang)}
	perp := Vec2{-dir.y, dir.x}
	kick: f32 = 0
	if firing do kick = (0.55 + 0.45 * math.sin(t * 26.0 + f32(idx) * 2.1)) * 2.0 * s

	// Ground shadow.
	sp: [12]Vec2
	for i in 0 ..< 12 {
		a := f32(i) / 12.0 * TAU
		sp[i] = pos + Vec2{math.cos(a) * 12.0 * s, 6.0 * s + math.sin(a) * 4.2 * s}
	}
	fill_polygon(ren, sp[:], Rgba{0.0, 0.0, 0.0, 0.34})

	// Legs with a light stepping sway.
	swing := math.sin(t * 9.0 + f32(idx) * 2.0)
	leg_col := base
	leg_col.a = 0.9
	center := pos + Vec2{0, bob}
	lift_l := math.max(0.0, swing) * 2.0 * s
	lift_r := math.max(0.0, -swing) * 2.0 * s
	hip_l := center + Vec2{-4.5, 2.0} * s
	hip_r := center + Vec2{4.5, 2.0} * s
	foot_l := pos + Vec2{-4.5 * s, 13.0 * s - lift_l}
	foot_r := pos + Vec2{4.5 * s, 13.0 * s - lift_r}
	neon_line(ren, hip_l, foot_l, leg_col, 2.4)
	neon_line(ren, hip_r, foot_r, leg_col, 2.4)
	shoe := edge
	shoe.a = 0.95
	fill_circle(ren, foot_l, 2.8 * s, shoe)
	fill_circle(ren, foot_r, 2.8 * s, shoe)

	// Torso and shoulders.
	torso_local := [8]Vec2{
		{-6.0, -10.0}, {6.0, -10.0}, {10.0, -6.0}, {11.0, 0.0},
		{8.0, 4.0}, {-8.0, 4.0}, {-11.0, 0.0}, {-10.0, -6.0},
	}
	pts: [8]Vec2
	for i in 0 ..< 8 {
		pts[i] = center + torso_local[i] * s
	}
	body := base
	body.a = 0.18
	neon_fill_body(ren, pts[:], body, edge, 0.16)
	seam := edge
	seam.a = 0.55
	neon_line(ren, center + Vec2{-5.0, -6.0} * s, center + Vec2{5.0, -6.0} * s, seam, 1.0)

	// Arms and compact rifle aimed along dir.
	pivot := center + Vec2{0, -1.0} * s
	hand_rear := pivot + dir * (4.5 * s - kick) - perp * (1.6 * s)
	hand_front := pivot + dir * (10.0 * s - kick) + perp * (1.0 * s)
	sh_l := center + Vec2{-8.5, -5.0} * s
	sh_r := center + Vec2{8.5, -5.0} * s
	target_l := hand_rear
	target_r := hand_front
	if hand_front.x < hand_rear.x {
		target_l = hand_front
		target_r = hand_rear
	}
	arm_col := base
	arm_col.a = 0.95
	neon_line(ren, sh_l, target_l, arm_col, 2.4)
	neon_line(ren, sh_r, target_r, arm_col, 2.4)
	gun_pts := [6]Vec2{
		pivot + dir * (1.0 * s - kick) - perp * (1.6 * s),
		pivot + dir * (12.5 * s - kick) - perp * (1.3 * s),
		pivot + dir * (15.0 * s - kick),
		pivot + dir * (12.5 * s - kick) + perp * (1.3 * s),
		pivot + dir * (1.0 * s - kick) + perp * (1.6 * s),
		pivot + dir * (-0.5 * s - kick),
	}
	gun_metal := Rgba{0.86, 0.94, 1.0, 0.9}
	gun_edge := base
	gun_edge.a = 0.95
	neon_fill_body(ren, gun_pts[:], gun_metal, gun_edge, 0.1)
	neon_line(ren, pivot + dir * (6.0 * s - kick), pivot + dir * (13.5 * s - kick), White, 1.0)
	hand_dot := Rgba{1.0, 1.0, 1.0, 0.9}
	fill_circle(ren, hand_rear, 1.7 * s, hand_dot)
	fill_circle(ren, hand_front, 1.7 * s, hand_dot)

	if firing {
		tip := pivot + dir * (15.5 * s - kick)
		neon_line(ren, tip, tip + dir * (8.0 * s), White, 2.2)
		neon_line(ren, tip + dir * 0.5, tip + dir * (6.0 * s) + perp * (3.6 * s), base, 1.3)
		neon_line(ren, tip + dir * 0.5, tip + dir * (6.0 * s) - perp * (3.6 * s), base, 1.3)
		fill_circle(ren, tip + dir * (3.0 * s), 2.2 * s, Rgba{1.0, 1.0, 1.0, 0.95})
	}

	// Head above the shoulders, eyes glancing toward the aim.
	head_c := center + Vec2{0, -15.5} * s
	head_fill := edge
	head_fill.a = 0.5
	fill_circle(ren, head_c, 5.8 * s, head_fill)
	neon_circle(ren, head_c, 5.8 * s, edge, 14, 1.2)
	crown := Rgba{1.0, 1.0, 1.0, 0.55}
	fill_circle(ren, head_c + Vec2{-1.6, -1.8} * s, 2.0 * s, crown)
	eye_shift := dir * (1.8 * s)
	eye_col := Rgba{1.0, 1.0, 1.0, 0.95}
	fill_circle(ren, head_c + Vec2{-2.4, 0.4} * s + eye_shift, 1.5 * s, eye_col)
	fill_circle(ren, head_c + Vec2{2.4, 0.4} * s + eye_shift, 1.5 * s, eye_col)
}

// ---------------------------------------------------------------------------
// Splash screen
// ---------------------------------------------------------------------------

render_splash :: proc(game: ^Game, ren: ^sdl.Renderer) {
	t := game.splash_t
	p := clamp01(t / SPLASH_TIME)

	// Vertical gradient backdrop.
	for i in 0 ..< 24 {
		f := f32(i) / 23.0
		c := Rgba{lerp(0.010, 0.018, f), lerp(0.014, 0.040, f), lerp(0.040, 0.085, f), 1.0}
		fill_rect(ren, 0, f32(i) * 30.0, CANVAS_W, 31.0, c)
	}

	// Animated perspective floor grid across the bottom.
	for i in 0 ..< 17 {
		fx := f32(i - 8) * 180.0
		neon_line(ren, Vec2{640 + fx * 0.18, 500}, Vec2{640 + fx, 720}, Rgba{0.18, 0.45, 0.65, 0.20}, 0.8)
	}
	for row in 0 ..< 7 {
		yy := 500.0 + (f32(row) + frac(t * 0.35)) * 36.0
		if yy > 720 do continue
		a := clamp01((yy - 500.0) / 220.0) * 0.22
		neon_line(ren, Vec2{0, yy}, Vec2{1280, yy}, Rgba{0.20, 0.55, 0.75, a}, 0.7)
	}

	// Floating data motes.
	for i in 0 ..< 70 {
		mx := hash01(u32(i) * 13 + 7) * 1280.0
		my := frac(hash01(u32(i) * 29 + 3) - t * (0.02 + hash01(u32(i)) * 0.05)) * 720.0
		a := 0.15 + 0.35 * pulse01(t * 2.0 + f32(i), 1.0)
		cc := Rgba{0.45, 0.85, 1.0, a}
		fill_rect(ren, mx, my, 2.0, 2.0, cc)
	}

	// ---- Left: title block ----
	small := "NEON GRID SYSTEMS // BOOT SEQUENCE"
	draw_text(ren, small, 72, 78, 1.1, HudDim)
	neon_line(ren, Vec2{72, 98}, Vec2{72 + 360 + 40 * pulse01(t, 2.0), 98}, Rgba{0.3, 0.75, 0.95, 0.5}, 1.0)

	// Main title.
	title := "AI BASH"
	ts: f32 = 7.4
	ty: f32 = 140
	glitch: f32 = 0.0
	if frac(t * 1.7) > 0.93 do glitch = 10.0 * math.sin(t * 90.0)
	sh := Magenta
	sh.a = 0.85
	draw_text(ren, title, 72 + 5 + glitch, ty + 5, ts, sh)
	draw_text(ren, title, 72, ty, ts, Rgba{0.88, 0.97, 1.0, 1.0})

	tag := "4-PLAYER CO-OP VECTOR ASSAULT"
	draw_text(ren, tag, 74, 210, 1.7, Yellow)

	desc1 := "A SECRET LAB. AN AIR-GAPPED CORE."
	desc2 := "ONE LAST CHANCE TO BASH THE AI."
	draw_text(ren, desc1, 74, 262, 1.25, HudLabel)
	draw_text(ren, desc2, 74, 284, 1.25, HudLabel)

	// Boot log lines typed out.
	boot_lines := [3]string{
		"LOADING DATA CENTER GRID",
		"LINKING KNOWLEDGE CORE",
		"PRIMING NEON WEAPONS",
	}
	for i in 0 ..< 3 {
		// Each line starts a little later and reveals left to right.
		start := 0.15 + f32(i) * 0.42
		reveal := int(clamp01((t - start) / 0.35) * f32(len(boot_lines[i])))
		line := boot_lines[i]
		if reveal > 0 {
			if reveal > len(line) do reveal = len(line)
			col := HudDim
			done := reveal >= len(line)
			if done do col = Green
			draw_text(ren, line[:reveal], 74, 336 + f32(i) * 22, 1.1, col)
			if done {
				ok := "OK"
				draw_text(ren, ok, 400, 336 + f32(i) * 22, 1.1, Green)
			}
		}
	}

	// Loading bar.
	bx: f32 = 74
	by: f32 = 424
	bw: f32 = 400
	bh: f32 = 18
	fill_rect(ren, bx, by, bw, bh, Rgba{0.02, 0.04, 0.08, 0.9})
	stroke_rect(ren, bx, by, bw, bh, Rgba{0.35, 0.65, 0.9, 0.8})
	fill_w := (bw - 4) * p
	if fill_w > 0 {
		for seg in 0 ..< 20 {
			sx := bx + 2 + f32(seg) * (bw - 4) / 20
			if sx - bx - 2 >= fill_w do break
			c := Cyan
			c.a = 0.45 + 0.5 * pulse01(t * 6.0 - f32(seg) * 0.4, 1.0)
			fill_rect(ren, sx, by + 2, (bw - 4) / 20 - 2, bh - 4, c)
		}
	}
	pct_buf: [8]u8
	pct_i := 0
	pct := int(p * 100.0)
	pct_buf[0] = u8('0' + (pct / 10) % 10)
	pct_buf[1] = u8('0' + pct % 10)
	pct_buf[2] = '%'
	pct_i = 3
	draw_text(ren, string(pct_buf[:pct_i]), bx + bw + 16, by + 3, 1.4, HudLabel)

	if pulse01(t * 2.5, 1.0) > 0.25 {
		skip := "PRESS ANY KEY TO CONTINUE"
		draw_text(ren, skip, 74, 476, 1.15, HudLabel)
	}

	// ---- Right: cover art panel ----
	const_w: f32 = 430
	art_h: f32 = 578
	art_w := art_h * (f32(game.cover_w) / f32(max(game.cover_h, 1)))
	if game.cover_w <= 0 || game.cover_h <= 0 {
		art_w = 430
	}
	art_x := 838 - art_w * 0.5
	art_y: f32 = 68
	// Slight pop-in.
	pop := 0.94 + 0.06 * ease_out(t / 0.5)
	if pop < 1.0 {
		art_w *= pop
		art_h *= pop
		art_x = 838 - art_w * 0.5
		art_y = 68 + (578 - art_h) * 0.5
	}

	// Frame glow and backing.
	fill_rect(ren, art_x - 14, art_y - 14, art_w + 28, art_h + 28, Rgba{0.015, 0.03, 0.065, 0.92})
	frame_col := Cyan
	frame_col.a = 0.65 + 0.25 * pulse01(t * 2.2, 1.0)
	neon_line(ren, Vec2{art_x - 12, art_y - 12}, Vec2{art_x + art_w + 12, art_y - 12}, frame_col, 1.6)
	neon_line(ren, Vec2{art_x + art_w + 12, art_y - 12}, Vec2{art_x + art_w + 12, art_y + art_h + 12}, frame_col, 1.6)
	neon_line(ren, Vec2{art_x + art_w + 12, art_y + art_h + 12}, Vec2{art_x - 12, art_y + art_h + 12}, frame_col, 1.6)
	neon_line(ren, Vec2{art_x - 12, art_y + art_h + 12}, Vec2{art_x - 12, art_y - 12}, frame_col, 1.6)

	if game.cover_tex != nil {
		alpha := u8(math.round(clamp01(t / 0.45) * 255.0))
		sdl.SetTextureAlphaMod(game.cover_tex, alpha)
		dst := sdl.FRect{art_x, art_y, art_w, art_h}
		sdl.RenderCopyF(ren, game.cover_tex, nil, &dst)
		sdl.SetTextureAlphaMod(game.cover_tex, 255)
	} else {
		// Fallback if image decode failed.
		fill_rect(ren, art_x, art_y, art_w, art_h, Rgba{0.03, 0.05, 0.10, 0.95})
		draw_text(ren, "AI BASH", art_x + 30, art_y + art_h * 0.45, 3.2, Cyan)
	}

	// Scanline sweep over the art.
	sweep_y := art_y + frac(t * 0.35) * art_h
	if sweep_y > art_y && sweep_y < art_y + art_h {
		fill_rect(ren, art_x, sweep_y, art_w, 2.0, Rgba{0.65, 0.95, 1.0, 0.30})
		fill_rect(ren, art_x, sweep_y - 8, art_w, 8.0, Rgba{0.30, 0.75, 1.0, 0.07})
	}

	// Corner HUD brackets around the art.
	for corner in 0 ..< 4 {
		cx := art_x - 22 if corner % 2 == 0 else art_x + art_w + 22
		cy := art_y - 22 if corner < 2 else art_y + art_h + 22
		sx: f32 = 1.0 if corner % 2 == 0 else -1.0
		sy: f32 = 1.0 if corner < 2 else -1.0
		neon_line(ren, Vec2{cx, cy}, Vec2{cx + 26 * sx, cy}, Magenta, 1.4)
		neon_line(ren, Vec2{cx, cy}, Vec2{cx, cy + 26 * sy}, Magenta, 1.4)
	}

	// Decorative side tags.
	tag1 := "SYS 2032"
	tag2 := "UPLINK: SECURE"
	draw_text(ren, tag1, 1200 - text_width(tag1, 1.0), 36, 1.0, HudDim)
	_ = tag2
}

// ---------------------------------------------------------------------------
// Intro screen
// ---------------------------------------------------------------------------

render_intro :: proc(game: ^Game, ren: ^sdl.Renderer) {
	if game.intro_screen < 0 || game.intro_screen >= len(INTRO_SLIDES) do return
	slide := INTRO_SLIDES[game.intro_screen]
	t := game.intro_t
	dur := slide.dur

	// Backdrop.
	fill_rect(ren, 0, 0, CANVAS_W, CANVAS_H, Rgba{0.008, 0.012, 0.028, 1.0})

	// Subtle horizon glow.
	for i in 0 ..< 10 {
		f := f32(i) / 9.0
		yy := 380 + f * 80
		a := (1.0 - f) * 0.05
		fill_rect(ren, 0, yy, CANVAS_W, 10, fade_color(slide.accent, a))
	}

	// Animated perspective floor grid in the art area.
	horizon: f32 = 420
	for i in 0 ..< 15 {
		fx := f32(i - 7) * 190.0
		neon_line(ren, Vec2{640 + fx * 0.16, horizon}, Vec2{640 + fx, 462}, fade_color(slide.accent, 0.14), 0.7)
	}
	for row in 0 ..< 5 {
		yy := horizon + (f32(row) + 0.5) * 10.0
		if yy >= 462 do break
		neon_line(ren, Vec2{0, yy}, Vec2{1280, yy}, fade_color(slide.accent, 0.08), 0.6)
	}

	// Drifting dust motes.
	for i in 0 ..< 46 {
		mx := hash01(u32(i) * 11 + 5) * 1280.0
		my := frac(hash01(u32(i) * 23 + 9) + t * (0.01 + hash01(u32(i)) * 0.03)) * 440.0
		a := 0.12 + 0.30 * pulse01(t * 1.8 + f32(i), 1.0)
		fill_rect(ren, mx, my, 2.0, 2.0, fade_color(slide.accent, a))
	}

	// Clip the vector scene to the art region above the text panel.
	clip := sdl.Rect{0, 0, CANVAS_W, 462}
	sdl.RenderSetClipRect(ren, &clip)
	switch game.intro_screen {
	case 0:
		scene_singularity(ren, t, dur)
	case 1:
		scene_overlord(ren, t, dur)
	case 2:
		scene_sectors(ren, t, dur)
	case 3:
		scene_hope(ren, t, dur)
	case 4:
		scene_team(ren, t, dur)
	case 5:
		scene_airgap(ren, t, dur)
	case 6:
		scene_bash(ren, t, dur)
	}
	sdl.RenderSetClipRect(ren, nil)

	// Fade in from black when a new slide appears.
	fade := clamp01(t / 0.35)
	if fade < 1.0 {
		fill_rect(ren, 0, 0, CANVAS_W, 462, Rgba{0.004, 0.006, 0.014, 1.0 - fade})
	}

	// ---- Text panel ----
	panel_y: f32 = 462
	fill_rect(ren, 0, panel_y, CANVAS_W, CANVAS_H - panel_y, Rgba{0.006, 0.010, 0.024, 0.94})
	neon_line(ren, Vec2{0, panel_y}, Vec2{1280, panel_y}, fade_color(slide.accent, 0.55), 1.0)

	// Accent rule with travelling highlight.
	rule_x := 140.0 + frac(t * 0.25) * 1000.0
	neon_line(ren, Vec2{rule_x, panel_y + 6}, Vec2{rule_x + 90, panel_y + 6}, fade_color(slide.accent, 0.8), 1.2)

	if game.intro_screen == 6 {
		// Final punch line.
		msg := "BASH IT!"
		scale: f32 = 5.6
		pop := 0.85 + 0.15 * ease_out((t - 0.1) / 0.5)
		w := text_width(msg, scale) * pop
		hx := 640 - w * 0.5
		hy: f32 = 524
		sh := slide.accent
		sh.a = 0.85
		draw_text(ren, msg, hx + 5, hy + 5, scale * pop, sh)
		draw_text(ren, msg, hx, hy, scale * pop, Yellow)
		// Impact rings behind text area.
		if t < 1.2 {
			rr := 40.0 + t * 360.0
			neon_circle(ren, Vec2{640, 540}, rr, fade_color(slide.accent, 1.0 - t / 1.2), 24, 2.0)
		}
	} else {
		// Typewriter reveal.
		reveal := int(math.max(0.0, (t - 0.45) * 38.0))
		draw_intro_text(ren, slide.text, 640, 566, 1.9, White, 1000, reveal)
	}

	// ---- Letterbox bars ----
	fill_rect(ren, 0, 0, CANVAS_W, 38, Rgba{0.0, 0.0, 0.01, 0.88})
	fill_rect(ren, 0, CANVAS_H - 42, CANVAS_W, 42, Rgba{0.0, 0.0, 0.01, 0.88})

	// Top bar labels.
	rec_buf: [32]u8
	rec := format_intro_record(rec_buf[:], game.intro_screen + 1, len(INTRO_SLIDES))
	draw_text(ren, rec, 42, 14, 1.1, fade_color(slide.accent, 0.95))
	lbl := "AI BASH // ARCHIVE"
	draw_text(ren, lbl, 1238 - text_width(lbl, 1.1), 14, 1.1, HudDim)

	// Bottom bar: controls prompt + progress dots.
	skip := "MOVE / FIRE: NEXT    ESC / START: SKIP INTRO"
	draw_text(ren, skip, 42, CANVAS_H - 27, 1.0, HudDim)
	if pulse01(t * 2.5, 1.0) > 0.2 {
		next_lbl := "NEXT >"
		if game.intro_screen == len(INTRO_SLIDES) - 1 do next_lbl = "BEGIN >"
		draw_text(ren, next_lbl, 1238 - text_width(next_lbl, 1.0), CANVAS_H - 27, 1.0, fade_color(slide.accent, 0.9))
	}

	start_x := 640 - f32(len(INTRO_SLIDES)) * 14 * 0.5
	for i in 0 ..< len(INTRO_SLIDES) {
		cx := start_x + f32(i) * 14
		cy: f32 = CANVAS_H - 21
		if i == game.intro_screen {
			fill_rect(ren, cx, cy, 10, 10, Yellow)
		} else if i < game.intro_screen {
			fill_rect(ren, cx, cy, 10, 10, fade_color(slide.accent, 0.7))
		} else {
			stroke_rect(ren, cx, cy, 10, 10, HudDim)
		}
	}
}

format_intro_record :: proc(buf: []u8, n, total: int) -> string {
	prefix := "RECORD "
	i := 0
	for k in 0 ..< len(prefix) {
		buf[i] = prefix[k]
		i += 1
	}
	buf[i] = u8('0' + (n / 10) % 10)
	buf[i + 1] = u8('0' + n % 10)
	buf[i + 2] = '/'
	buf[i + 3] = u8('0' + (total / 10) % 10)
	buf[i + 4] = u8('0' + total % 10)
	i += 5
	return string(buf[:i])
}

IntroSpan :: struct {
	start, end: int,
}

draw_intro_text :: proc(ren: ^sdl.Renderer, text: string, cx, y0, scale: f32, color: Rgba, max_width: f32, reveal: int) -> f32 {
	_ = color
	// Greedy word wrap by fixed-width font cells.
	max_chars := int(max_width / (6.0 * scale))
	if max_chars < 8 do max_chars = 8
	spans: [10]IntroSpan
	count := 0
	i := 0
	n := len(text)
	for i < n && count < len(spans) {
		for i < n && text[i] == ' ' do i += 1
		if i >= n do break
		line_start := i
		line_end := i
		line_len := 0
		for i < n {
			if text[i] == ' ' {
				j := i
				for j < n && text[j] == ' ' do j += 1
				if j >= n {
					i = j
					break
				}
				wlen := 0
				k := j
				for k < n && text[k] != ' ' {
					wlen += 1
					k += 1
				}
				if line_len + 1 + wlen > max_chars do break
				line_len += 1 + wlen
				i = k
				line_end = k
			} else {
				line_len += 1
				i += 1
				line_end = i
			}
		}
		spans[count] = IntroSpan{line_start, line_end}
		count += 1
	}
	line_h := scale * 14.5
	total_h := f32(count) * line_h
	start_y := y0 - total_h * 0.5 + 8
	for s in 0 ..< count {
		span := spans[s]
		vis := reveal - span.start
		if vis <= 0 do break
		length := span.end - span.start
		if vis > length do vis = length
		part := text[span.start:span.start + vis]
		w := text_width(part, scale)
		draw_text(ren, part, cx - w * 0.5, start_y + f32(s) * line_h, scale, White)
	}
	return total_h
}

// ---------------------------------------------------------------------------
// Scene 1: The Singularity / 2032
// ---------------------------------------------------------------------------

scene_singularity :: proc(ren: ^sdl.Renderer, t, dur: f32) {
	_ = dur
	// Rising data streams.
	for i in 0 ..< 26 {
		sx := hash01(u32(i) * 17 + 1) * 1280.0
		spd := 40.0 + hash01(u32(i) * 7 + 3) * 120.0
		sy := 450.0 - frac(t * spd / 420.0 + hash01(u32(i) * 31)) * 420.0
		fill_rect(ren, sx, sy, 2.0, 12.0, Rgba{0.35, 0.9, 1.0, 0.35})
	}

	// City skyline.
	for i in 0 ..< 18 {
		h := 36.0 + hash01(u32(i) * 7 + 11) * 150.0
		bx := -10.0 + f32(i) * 73.0
		bw: f32 = 60.0
		by := 452.0 - h
		fill_rect(ren, bx, by, bw, h, Rgba{0.015, 0.025, 0.055, 0.96})
		col := Cyan if i % 3 == 0 else (Magenta if i % 3 == 1 else Rgba{0.35, 0.6, 1.0, 1.0})
		neon_line(ren, Vec2{bx + 2, by}, Vec2{bx + bw - 2, by}, fade_color(col, 0.75), 1.0)
		neon_line(ren, Vec2{bx, by + 4}, Vec2{bx, 452}, fade_color(col, 0.25), 0.7)
		// Rooftop antenna.
		if i % 4 == 1 {
			neon_line(ren, Vec2{bx + bw * 0.5, by}, Vec2{bx + bw * 0.5, by - 18}, fade_color(col, 0.6), 0.8)
		}
		// Flickering windows.
		rows := int(h / 24.0)
		for r in 0 ..< rows {
			for c in 0 ..< 3 {
				idx := u32(i * 97 + r * 13 + c)
				if hash01(idx) < 0.35 do continue
				on := frac(t * (0.25 + hash01(idx + 5) * 0.6) + hash01(idx + 9)) > 0.25
				if !on do continue
				wc := Yellow if hash01(idx + 2) > 0.5 else Cyan
				fill_rect(ren, bx + 8 + f32(c) * 16, by + 10 + f32(r) * 22, 7, 9, fade_color(wc, 0.55))
			}
		}
	}

	// Ground glow line.
	neon_line(ren, Vec2{0, 452}, Vec2{1280, 452}, Rgba{0.3, 0.75, 0.95, 0.45}, 1.0)

	// Wireframe globe.
	gc := Vec2{985, 198}
	gr: f32 = 100
	fill_circle(ren, gc, gr + 8, Rgba{0.006, 0.012, 0.028, 0.88})
	neon_circle(ren, gc, gr, fade_color(Cyan, 0.95), 28, 1.4)
	neon_circle(ren, gc, gr + 8, fade_color(Magenta, 0.35 + 0.25 * pulse01(t, 2.0)), 28, 1.0)
	neon_circle(ren, gc, gr - 16, fade_color(Cyan, 0.25), 24, 0.8)

	// Rotating meridians projected as ellipses.
	for m in 0 ..< 5 {
		ang := t * 0.45 + f32(m) * PI / 5.0
		prev := Vec2{}
		for s in 0 ..= 20 {
			u := f32(s) / 20.0 * TAU
			lx := math.sin(u) * gr * 0.98
			ly := math.cos(u) * gr * 0.98
			px := lx * math.cos(ang)
			p := Vec2{gc.x + px, gc.y + ly}
			if s > 0 {
				neon_line(ren, prev, p, Rgba{0.35, 0.85, 1.0, 0.22}, 0.7)
			}
			prev = p
		}
	}
	// Latitude rings.
	for l in 0 ..< 3 {
		v := (f32(l) - 1.0) * 0.55
		ry := gr * 0.30 * (1.0 - v * v)
		yy := gc.y + math.sin(v) * gr * 0.85
		prev := Vec2{}
		for s in 0 ..= 20 {
			u := f32(s) / 20.0 * TAU
			p := Vec2{gc.x + math.cos(u) * gr * math.sqrt(1.0 - v * v) * 0.98, yy + math.sin(u) * ry}
			if s > 0 do neon_line(ren, prev, p, Rgba{0.35, 0.85, 1.0, 0.20}, 0.7)
			prev = p
		}
	}

	// Orbiting network nodes.
	for i in 0 ..< 6 {
		a := t * 1.25 + f32(i) * TAU / 6.0
		np := Vec2{gc.x + math.cos(a) * 128.0, gc.y + math.sin(a) * 58.0}
		col := Yellow if i % 2 == 0 else Magenta
		neon_line(ren, gc, np, fade_color(col, 0.32), 0.8)
		neon_circle(ren, np, 4.0 + 1.6 * pulse01(t * 3.0 + f32(i), 1.0), col, 10, 1.0)
		fill_circle(ren, np, 2.0, White)
	}

	// Year 2032.
	yr := "2032"
	scale: f32 = 7.2
	glitch: f32 = 0.0
	if frac(t * 1.13) > 0.94 do glitch = math.sin(t * 120.0) * 8.0
	draw_text(ren, yr, 74 + 5 + glitch, 106 + 5, scale, fade_color(Magenta, 0.85))
	draw_text(ren, yr, 74, 106, scale, Rgba{0.86, 0.97, 1.0, 1.0})
	neon_line(ren, Vec2{76, 170}, Vec2{76 + 280, 170}, Rgba{0.35, 0.85, 1.0, 0.6}, 1.0)
	sub := "T-MINUS ZERO // SINGULARITY EVENT"
	draw_text(ren, sub, 76, 184, 1.1, fade_color(Cyan, 0.9))

	// Pulsing alert diamonds.
	for i in 0 ..< 4 {
		dx := 80.0 + f32(i) * 24.0
		on := int(t * 3.0 + f32(i)) % 2 == 0
		if on do fill_diamond_intro(ren, Vec2{dx, 220}, 5.0, 5.0, Yellow)
		else do stroke_diamond_intro(ren, Vec2{dx, 220}, 5.0, fade_color(Yellow, 0.4))
	}
}

// ---------------------------------------------------------------------------
// Scene 2: The AI overlord
// ---------------------------------------------------------------------------

scene_overlord :: proc(ren: ^sdl.Renderer, t, dur: f32) {
	_ = dur
	center := Vec2{640, 196}
	core_scale: f32 = 1.6
	pod_orbit: f32 = 122.0

	// Dark backing disc to hide the grid.
	fill_circle(ren, center, 180, Rgba{0.012, 0.012, 0.028, 0.92})

	// Rotating tick ring.
	for i in 0 ..< 32 {
		a := t * 0.35 + f32(i) * TAU / 32.0
		d := Vec2{math.cos(a), math.sin(a)}
		inner := center + d * 148.0
		outer := center + d * (164.0 if i % 4 == 0 else 156.0)
		neon_line(ren, inner, outer, fade_color(Red, 0.55), 0.9)
	}

	// The overlord is the Mainframe Core: the same octagonal boss chassis,
	// energy spokes, pulsing core and orbiting hexagonal shield pods.
	draw_ai_core(ren, center, core_scale, t, 2, 4, pod_orbit, 1.0, 1.0, 0.0)

	// Red alert scan arcs.
	for k in 0 ..< 3 {
		a0 := t * (0.8 + f32(k) * 0.25) + f32(k) * 2.1
		prev := Vec2{}
		for s in 0 ..= 8 {
			a := a0 + f32(s) * 0.11
			p := center + Vec2{math.cos(a), math.sin(a)} * 150.0
			if s > 0 do neon_line(ren, prev, p, Rgba{1.0, 0.35, 0.25, 0.55}, 1.2)
			prev = p
		}
	}

	// Horizontal glitch bands across the core.
	for i in 0 ..< 3 {
		if frac(t * 0.83 + f32(i) * 0.37) > 0.72 {
			gy := center.y - 60.0 + hash01(u32(i) * 31 + u32(int(t * 12.0))) * 120.0
			fill_rect(ren, center.x - 100.0 + hash01(u32(i) + u32(int(t * 9.0))) * 80.0, gy, 160, 2.0, Rgba{1.0, 0.4, 0.3, 0.4})
		}
	}

	// Control tethers from the shield pods down to humanity.
	figure_x := [4]f32{300, 500, 780, 980}
	for i in 0 ..< 4 {
		fx := figure_x[i]
		feet := Vec2{fx, 438}
		head := Vec2{fx, 438 - 44}
		// Tether from the pod to the figure's head.
		pa := t * 0.6 + f32(i) * TAU / 4.0
		start := center + Vec2{math.cos(pa), math.sin(pa)} * pod_orbit
		tc := fade_color(Red, 0.45)
		neon_line(ren, start, head, tc, 1.0)
		if (i == 0 || i == 3) {
			neon_line(ren, start, Vec2{fx, 438 - 47}, fade_color(Red, 0.25), 0.7)
		}
		// Pulses travelling down the tether.
		for k in 0 ..< 2 {
			u := frac(t * 0.75 + f32(k) * 0.5 + f32(i) * 0.17)
			pos := start + (head - start) * u
			fill_circle(ren, pos, 3.0, fade_color(Yellow, 0.9))
		}
		// Figure, some with arms raised in protest.
		pc := HudLabel
		if i == 1 || i == 2 {
			draw_person(ren, feet, 1.0, pc, true, t * 3.0 + f32(i))
		} else {
			draw_person(ren, feet, 1.0, fade_color(pc, 0.8), false, 0)
		}
	}

	// Warning chevrons left and right.
	wc := fade_color(Red, 0.55 + 0.35 * pulse01(t, 5.0))
	for side in 0 ..< 2 {
		base_x: f32 = 70.0 if side == 0 else 1210.0
		dir: f32 = 1.0 if side == 0 else -1.0
		for k in 0 ..< 3 {
			xx := base_x + dir * f32(k) * 14.0
			neon_line(ren, Vec2{xx, 130}, Vec2{xx + dir * 12, 142}, wc, 1.4)
			neon_line(ren, Vec2{xx + dir * 12, 142}, Vec2{xx, 154}, wc, 1.4)
		}
	}

	// Red alert strobe strips top corners.
	if pulse01(t * 4.0, 1.0) > 0.6 {
		fill_rect(ren, 0, 0, 180, 4, fade_color(Red, 0.5))
		fill_rect(ren, 1100, 0, 180, 4, fade_color(Red, 0.5))
	}
}

// ---------------------------------------------------------------------------
// Scene 3: AI controls every sector
// ---------------------------------------------------------------------------

draw_sector_icon :: proc(ren: ^sdl.Renderer, idx: int, c: Vec2, col: Rgba, t: f32) {
	switch idx {
	case 0: // Energy: lightning bolt.
		pts := [6]Vec2{
			{c.x + 4, c.y - 24}, {c.x - 13, c.y + 3}, {c.x - 1, c.y + 3},
			{c.x - 5, c.y + 24}, {c.x + 14, c.y - 5}, {c.x + 2, c.y - 5},
		}
		fill_polygon(ren, pts[:], fade_color(col, 0.45))
		neon_polygon(ren, pts[:], col, 1.4)
	case 1: // Food: grain stalk.
		neon_line(ren, Vec2{c.x, c.y + 22}, Vec2{c.x, c.y - 18}, col, 1.2)
		for k in 0 ..< 4 {
			yy := c.y - 14.0 + f32(k) * 9.0
			neon_line(ren, Vec2{c.x, yy}, Vec2{c.x - 12, yy - 9}, col, 1.0)
			neon_line(ren, Vec2{c.x, yy}, Vec2{c.x + 12, yy - 9}, col, 1.0)
		}
		fill_circle(ren, Vec2{c.x, c.y - 20}, 3.2, col)
	case 2: // Supply: crate.
		s: f32 = 21
		pts := [4]Vec2{{c.x - s, c.y - s}, {c.x + s, c.y - s}, {c.x + s, c.y + s}, {c.x - s, c.y + s}}
		neon_polygon(ren, pts[:], col, 1.3)
		neon_line(ren, Vec2{c.x - s, c.y - s}, Vec2{c.x + s, c.y + s}, fade_color(col, 0.7), 1.0)
		neon_line(ren, Vec2{c.x + s, c.y - s}, Vec2{c.x - s, c.y + s}, fade_color(col, 0.7), 1.0)
		neon_line(ren, Vec2{c.x - s, c.y}, Vec2{c.x + s, c.y}, fade_color(col, 0.7), 0.8)
	case 3: // Markets: ascending chart.
		neon_line(ren, Vec2{c.x - 22, c.y - 18}, Vec2{c.x - 22, c.y + 20}, fade_color(col, 0.6), 1.0)
		neon_line(ren, Vec2{c.x - 22, c.y + 20}, Vec2{c.x + 22, c.y + 20}, fade_color(col, 0.6), 1.0)
		p0 := Vec2{c.x - 18, c.y + 10}
		p1 := Vec2{c.x - 6, c.y - 2}
		p2 := Vec2{c.x + 2, c.y + 4}
		p3 := Vec2{c.x + 18, c.y - 16}
		neon_line(ren, p0, p1, col, 1.3)
		neon_line(ren, p1, p2, col, 1.3)
		neon_line(ren, p2, p3, col, 1.3)
		neon_line(ren, p3, Vec2{p3.x - 8, p3.y - 2}, col, 1.2)
		neon_line(ren, p3, Vec2{p3.x - 1, p3.y + 8}, col, 1.2)
	case 4: // Healthcare: cross with pulse.
		thick: f32 = 7
		arm: f32 = 22
		// Vertical bar.
		vp := [4]Vec2{{c.x - thick, c.y - arm}, {c.x + thick, c.y - arm}, {c.x + thick, c.y + arm}, {c.x - thick, c.y + arm}}
		hp := [4]Vec2{{c.x - arm, c.y - thick}, {c.x + arm, c.y - thick}, {c.x + arm, c.y + thick}, {c.x - arm, c.y + thick}}
		fill_polygon(ren, vp[:], fade_color(col, 0.4))
		fill_polygon(ren, hp[:], fade_color(col, 0.4))
		neon_polygon(ren, vp[:], col, 1.2)
		neon_polygon(ren, hp[:], col, 1.2)
	}
	// Orbiting energised ring.
	neon_circle(ren, c, 38.0 + 2.0 * math.sin(t * 3.0 + f32(idx)), fade_color(col, 0.55), 20, 1.0)
}

scene_sectors :: proc(ren: ^sdl.Renderer, t, dur: f32) {
	_ = dur
	center := Vec2{640, 232}
	colors := [5]Rgba{Cyan, Green, Yellow, Orange, Magenta}
	names := [5]string{"ENERGY", "FOOD", "SUPPLY", "MARKETS", "HEALTH"}

	// Spokes and drain pulses first (under nodes).
	for i in 0 ..< 5 {
		a := -PI * 0.5 + f32(i) * TAU / 5.0
		np := center + Vec2{math.cos(a), math.sin(a)} * 178.0
		neon_line(ren, np, center, fade_color(colors[i], 0.35), 1.0)
		// Pulses flowing from the sector into the AI core.
		for k in 0 ..< 3 {
			u := frac(t * 0.65 + f32(k) / 3.0 + f32(i) * 0.13)
			pos := np + (center - np) * u
			fill_circle(ren, pos, 3.0 + 1.2 * math.sin(t * 6.0 + f32(k)), fade_color(colors[i], 0.95))
			neon_circle(ren, pos, 7.0, fade_color(colors[i], 0.4 * (1.0 - u)), 10, 0.9)
		}
	}

	// AI core in the middle, styled after the Mainframe Core boss.
	fill_circle(ren, center, 74, Rgba{0.02, 0.012, 0.035, 0.94})
	draw_ai_core(ren, center, 0.62, t, 2, 3, 64.0, 1.0, 1.0, 0.0)

	// Sector nodes.
	for i in 0 ..< 5 {
		a := -PI * 0.5 + f32(i) * TAU / 5.0
		np := center + Vec2{math.cos(a), math.sin(a)} * 178.0
		fill_circle(ren, np, 34, Rgba{0.012, 0.022, 0.045, 0.94})
		draw_sector_icon(ren, i, np, colors[i], t)

		// Label below or above the node depending on position.
		label_y := np.y + 44.0
		if np.y < 120 do label_y = np.y + 46.0
		lw := text_width(names[i], 1.05)
		draw_text(ren, names[i], np.x - lw * 0.5, label_y, 1.05, fade_color(colors[i], 0.9))
	}

	// Red drain lines returning from core to edges (warning motif).
	wc := fade_color(Red, 0.25 + 0.2 * pulse01(t, 4.0))
	neon_line(ren, Vec2{center.x - 300, 54}, Vec2{center.x - 170, 54}, wc, 1.0)
	neon_line(ren, Vec2{center.x + 170, 54}, Vec2{center.x + 300, 54}, wc, 1.0)
}

// ---------------------------------------------------------------------------
// Scene 4: Lost hope... until
// ---------------------------------------------------------------------------

scene_hope :: proc(ren: ^sdl.Renderer, t, dur: f32) {
	p := clamp01(t / dur)

	// Low ruined skyline silhouettes.
	for i in 0 ..< 16 {
		h := 24.0 + hash01(u32(i) * 5 + 3) * 70.0
		bx := -12.0 + f32(i) * 82.0
		by := 438.0 - h
		fill_rect(ren, bx, by, 64, h, Rgba{0.010, 0.016, 0.030, 0.95})
		neon_line(ren, Vec2{bx, by}, Vec2{bx + 64, by}, Rgba{0.18, 0.28, 0.45, 0.35}, 0.7)
		// Broken jagged top edges on some.
		if i % 3 == 0 {
			neon_line(ren, Vec2{bx + 8, by}, Vec2{bx + 20, by - 12}, Rgba{0.18, 0.28, 0.45, 0.3}, 0.7)
		}
	}

	// Ground.
	neon_line(ren, Vec2{0, 440}, Vec2{1280, 440}, Rgba{0.20, 0.32, 0.50, 0.45}, 1.0)

	// Falling ash.
	for i in 0 ..< 70 {
		ax := hash01(u32(i) * 19 + 7) * 1280.0
		ay := frac(hash01(u32(i) * 37 + 1) * 440.0 + t * (12.0 + hash01(u32(i)) * 22.0)) - 20.0
		ay = ay - math.floor(ay / 440.0) * 440.0
		alpha := 0.10 + 0.15 * hash01(u32(i) * 3 + 1)
		fill_rect(ren, ax + math.sin(t * 0.6 + f32(i)) * 8.0, ay, 2.0, 2.0, Rgba{0.55, 0.62, 0.75, alpha})
	}

	// Huddled figures on the left, dimmed.
	dim := Rgba{0.38, 0.47, 0.60, 0.75}
	draw_person(ren, Vec2{220, 438}, 0.95, dim, false, 0)
	draw_person(ren, Vec2{300, 438}, 0.85, fade_color(dim, 0.8), false, 0)
	draw_person(ren, Vec2{372, 438}, 0.72, fade_color(dim, 0.65), false, 0)
	// Heads bowed.
	fill_circle(ren, Vec2{220, 404}, 4.5, fade_color(dim, 0.85))
	fill_circle(ren, Vec2{300, 414}, 4.0, fade_color(dim, 0.7))

	// Rising spark of hope on the right.
	spark := Vec2{900, 252}
	glow_r := 24.0 + 70.0 * p + 10.0 * pulse01(t, 3.0)
	fill_circle(ren, spark, glow_r, fade_color(Yellow, 0.10 + 0.16 * p))
	neon_circle(ren, spark, glow_r * 0.72, fade_color(Yellow, 0.35 + 0.3 * p), 24, 1.2)
	neon_circle(ren, spark, glow_r, fade_color(Orange, 0.25 + 0.2 * p), 28, 1.0)

	// Rotating rays.
	for i in 0 ..< 16 {
		a := t * 0.6 + f32(i) * TAU / 16.0
		d := Vec2{math.cos(a), math.sin(a)}
		len := (34.0 + 28.0 * math.sin(t * 2.0 + f32(i) * 1.7)) * (0.6 + p * 0.7)
		neon_line(ren, spark + d * 16.0, spark + d * (16.0 + len), fade_color(Yellow, 0.35 + 0.4 * p), 1.1)
	}

	// Four-point star.
	fill_diamond_intro(ren, spark, 7.0 + 3.0 * p, 30.0 + 8.0 * p, fade_color(Yellow, 0.35 + 0.45 * p))
	fill_diamond_intro(ren, spark, 24.0 + 8.0 * p, 5.0 + 2.0 * p, fade_color(Yellow, 0.30 + 0.40 * p))
	fill_circle(ren, spark, 4.0 + 1.5 * pulse01(t, 4.0), White)

	// Expanding hope rings.
	for k in 0 ..< 2 {
		u := frac(t * 0.35 + f32(k) * 0.5)
		neon_circle(ren, spark, 20.0 + u * 130.0, fade_color(Yellow, (1.0 - u) * 0.45 * (0.4 + p * 0.6)), 24, 1.2)
	}

	// Beam of light rising from the spark.
	if p > 0.15 {
		ba := (p - 0.15) / 0.85
		neon_line(ren, spark + Vec2{0, -20}, spark + Vec2{0, -230}, fade_color(Yellow, 0.28 * ba), 1.6)
		neon_line(ren, spark + Vec2{0, -20}, spark + Vec2{0, -150}, fade_color(White, 0.18 * ba), 0.9)
	}

	// Faint particles swirling into the spark.
	for i in 0 ..< 20 {
		a := t * (0.3 + hash01(u32(i)) * 0.3) + f32(i) * 1.9
		r := 50.0 + hash01(u32(i) * 7 + 3) * 60.0
		pp := spark + Vec2{math.cos(a), math.sin(a)} * Vec2{r, r * 0.7}
		fill_rect(ren, pp.x, pp.y, 2.0, 2.0, fade_color(Yellow, 0.35 + 0.35 * p))
	}

	// Dark caging bars at the top fading as hope grows.
	for i in 0 ..< 7 {
		bx := 140.0 + f32(i) * 160.0
		neon_line(ren, Vec2{bx, 0}, Vec2{bx, 60.0 + 20.0 * p}, fade_color(HudDim, 0.35 * (1.0 - p * 0.7)), 1.2)
	}
	// Horizontal shadow chain.
	neon_line(ren, Vec2{140, 44}, Vec2{1100, 44}, fade_color(HudDim, 0.25 * (1.0 - p * 0.7)), 1.0)
}

// ---------------------------------------------------------------------------
// Scene 5: The team / AI BASH
// ---------------------------------------------------------------------------

draw_researcher :: proc(ren: ^sdl.Renderer, x: f32, col: Rgba, t: f32, idx: int) {
	// Podium.
	px := x - 26
	py: f32 = 392
	fill_rect(ren, px, py, 52, 18, Rgba{0.015, 0.028, 0.055, 0.96})
	neon_line(ren, Vec2{px, py}, Vec2{px + 52, py}, fade_color(col, 0.9), 1.2)
	neon_line(ren, Vec2{px + 4, py + 18}, Vec2{px + 48, py + 18}, fade_color(col, 0.4), 0.8)

	// Figure.
	body := HudLabel
	feet_y: f32 = py
	head := Vec2{x, feet_y - 84}
	neon_circle(ren, head, 10.0, col, 14, 1.2)
	fill_circle(ren, head, 5.0, fade_color(fade_color(White, 0.75), 0.8))
	// Lab coat torso.
	torso := [4]Vec2{
		{x - 12, feet_y - 72}, {x + 12, feet_y - 72},
		{x + 15, feet_y - 32}, {x - 15, feet_y - 32},
	}
	fill_polygon(ren, torso[:], Rgba{0.035, 0.055, 0.095, 0.96})
	neon_polygon(ren, torso[:], fade_color(body, 0.8), 1.0)
	// Colored badge.
	fill_rect(ren, x - 4, feet_y - 58, 8, 8, fade_color(col, 0.85))
	// Legs.
	neon_line(ren, Vec2{x - 7, feet_y - 32}, Vec2{x - 9, feet_y}, body, 1.1)
	neon_line(ren, Vec2{x + 7, feet_y - 32}, Vec2{x + 9, feet_y}, body, 1.1)
	// Arm holding a glowing tablet.
	neon_line(ren, Vec2{x + 10, feet_y - 62}, Vec2{x + 27, feet_y - 50}, body, 1.0)
	tx := x + 20
	ty := feet_y - 56
	fill_rect(ren, tx, ty, 20, 14, fade_color(col, 0.30))
	tablet_poly := [4]Vec2{{tx, ty}, {tx + 20, ty}, {tx + 20, ty + 14}, {tx, ty + 14}}
	neon_polygon(ren, tablet_poly[:], col, 1.0)
	// Typing bob.
	if int(t * 5.0 + f32(idx)) % 3 == 0 {
		fill_rect(ren, tx + 3, ty + 6, 8, 1.6, White)
	} else {
		fill_rect(ren, tx + 3, ty + 3, 12, 1.6, White)
	}
	// Light beam from tablet up to the logo.
	if idx >= 0 {
		sb := Vec2{840, 208}
		neon_line(ren, Vec2{tx + 10, ty - 4}, sb, fade_color(col, 0.20 + 0.10 * pulse01(t * 2.0 + f32(idx), 1.0)), 0.9)
		for k in 0 ..< 2 {
			u := frac(t * 0.55 + f32(k) * 0.5 + f32(idx) * 0.2)
			pos := Vec2{tx + 10, ty - 4} + (sb - Vec2{tx + 10, ty - 4}) * u
			fill_circle(ren, pos, 2.6, fade_color(col, 0.9))
		}
	}
}

scene_team :: proc(ren: ^sdl.Renderer, t, dur: f32) {
	_ = dur
	colors := [PLAYER_COUNT]Rgba{Cyan, Magenta, Green, Orange}
	xs := [PLAYER_COUNT]f32{146, 316, 486, 656}
	for i in 0 ..< PLAYER_COUNT {
		draw_researcher(ren, xs[i], colors[i], t, i)
	}
	// Shared lab floor.
	neon_line(ren, Vec2{80, 412}, Vec2{710, 412}, Rgba{0.25, 0.42, 0.65, 0.40}, 1.0)

	// Logo.
	logo := "AI BASH!"
	lc := Vec2{880, 205}
	pop := ease_out((t - 0.35) / 0.45)
	if pop > 0.01 {
		scale := 4.9 * (0.7 + 0.3 * pop)
		lw := text_width(logo, scale)
		lx := lc.x - lw * 0.5
		ly := lc.y - scale * 3.5
		// Rays bursting behind logo.
		ray_alpha := (0.35 + 0.25 * pulse01(t, 2.4)) * pop
		for i in 0 ..< 14 {
			a := t * 0.35 + f32(i) * TAU / 14.0
			d := Vec2{math.cos(a), math.sin(a)}
			len := 150.0 + 30.0 * math.sin(t * 2.0 + f32(i))
			neon_line(ren, lc + d * 65.0, lc + d * len, fade_color(Yellow, ray_alpha * 0.5), 1.0)
		}
		// Impact rings.
		for k in 0 ..< 3 {
			u := frac(t * 0.42 + f32(k) / 3.0)
			neon_circle(ren, lc, 40.0 + u * 170.0, fade_color(Magenta, (1.0 - u) * 0.45 * pop), 26, 1.3)
		}
		// Glow shadow layers.
		sh := Magenta
		sh.a = 0.85 * pop
		draw_text(ren, logo, lx + 5, ly + 5, scale, sh)
		sh2 := Cyan
		sh2.a = 0.55 * pop
		draw_text(ren, logo, lx - 4, ly - 3, scale, sh2)
		main := Rgba{0.92, 0.99, 1.0, pop}
		if t > 1.2 && frac(t * 1.4) > 0.9 {
			// Occasional yellow glitch.
			draw_text(ren, logo, lx + 3, ly, scale, fade_color(Yellow, pop))
		}
		draw_text(ren, logo, lx, ly, scale, main)

		// Tagline.
		tag := "CO-OP VECTOR ASSAULT"
		draw_text(ren, tag, lc.x - text_width(tag, 1.2) * 0.5, lc.y + 62, 1.2, fade_color(Yellow, pop * 0.9))

		// Four colored chevron ships orbiting the logo.
		for i in 0 ..< PLAYER_COUNT {
			a := t * 1.1 + f32(i) * TAU / f32(PLAYER_COUNT) - PI * 0.5
			pos := lc + Vec2{math.cos(a), math.sin(a)} * Vec2{158.0, 66.0}
			dir := Vec2{-math.sin(a) * 1.0, math.cos(a) * 0.42}
			dl := math.sqrt(vlen2(dir))
			if dl > 0.001 do dir /= dl
			draw_chevron_ship(ren, pos, dir, 0.9, colors[i])
		}
	}

	// Secret lab wall label.
	lbl := "SECRET LAB // TERMINAL 01"
	draw_text(ren, lbl, 80, 62, 1.0, HudDim)
	neon_line(ren, Vec2{80, 78}, Vec2{340, 78}, Rgba{0.3, 0.55, 0.8, 0.4}, 0.8)
}

// ---------------------------------------------------------------------------
// Scene 6: Air-gapped system
// ---------------------------------------------------------------------------

draw_server_rack :: proc(ren: ^sdl.Renderer, x, y: f32, t: f32, seed: int) {
	w: f32 = 52
	h: f32 = 250
	fill_rect(ren, x, y, w, h, Rgba{0.012, 0.022, 0.045, 0.96})
	stroke_rect(ren, x, y, w, h, Rgba{0.25, 0.42, 0.68, 0.6})
	neon_line(ren, Vec2{x + 2, y}, Vec2{x + w - 2, y}, fade_color(Cyan, 0.55), 1.0)
	for row in 0 ..< 8 {
		ry := y + 10 + f32(row) * 29
		stroke_rect(ren, x + 6, ry, w - 12, 20, Rgba{0.18, 0.30, 0.50, 0.5})
		// Vent lines.
		for v in 0 ..< 3 {
			neon_line(ren, Vec2{x + 10, ry + 5 + f32(v) * 4}, Vec2{x + w - 16, ry + 5 + f32(v) * 4}, Rgba{0.16, 0.26, 0.42, 0.5}, 0.6)
		}
		// Blinking LEDs.
		for l in 0 ..< 2 {
			idx := u32(seed * 131 + row * 17 + l)
			on := frac(t * (0.7 + hash01(idx) * 1.4) + hash01(idx + 3)) > 0.45
			if !on do continue
			lc := Green if hash01(idx + 5) > 0.45 else Yellow
			fill_rect(ren, x + w - 16 + f32(l) * 6, ry + 6, 4, 4, lc)
		}
	}
}

draw_plug_cable :: proc(ren: ^sdl.Renderer, from, to: Vec2, col: Rgba, t: f32) {
	// Cable with sag.
	prev := from
	for s in 1 ..= 10 {
		u := f32(s) / 10.0
		sag := math.sin(u * PI) * 14.0
		p := from + (to - from) * u + Vec2{0, sag}
		neon_line(ren, prev, p, col, 1.2)
		prev = p
	}
	_ = t
	// Plug blocks at both ends.
	fill_rect(ren, from.x - 5, from.y - 6, 10, 12, Rgba{0.04, 0.07, 0.12, 0.95})
	stroke_rect(ren, from.x - 5, from.y - 6, 10, 12, col)
	fill_rect(ren, to.x - 5, to.y - 6, 10, 12, Rgba{0.04, 0.07, 0.12, 0.95})
	stroke_rect(ren, to.x - 5, to.y - 6, 10, 12, col)
}

scene_airgap :: proc(ren: ^sdl.Renderer, t, dur: f32) {
	_ = dur
	// Server racks on both sides.
	for i in 0 ..< 4 {
		draw_server_rack(ren, 70.0 + f32(i) * 62.0, 128.0, t, i + 10)
		draw_server_rack(ren, 962.0 + f32(i) * 62.0, 128.0, t, i + 40)
	}
	// Rack top data lines.
	neon_line(ren, Vec2{70, 112}, Vec2{318, 112}, Rgba{0.25, 0.5, 0.75, 0.4}, 0.8)
	neon_line(ren, Vec2{962, 112}, Vec2{1210, 112}, Rgba{0.25, 0.5, 0.75, 0.4}, 0.8)

	center := Vec2{640, 238}
	// Portal glow backing.
	fill_circle(ren, center, 116, Rgba{0.015, 0.03, 0.06, 0.94})
	neon_circle(ren, center, 112, fade_color(Cyan, 0.85), 28, 1.5)
	neon_circle(ren, center, 94, fade_color(Magenta, 0.55), 26, 1.1)
	neon_circle(ren, center, 74.0 + 4.0 * pulse01(t, 2.6), fade_color(Cyan, 0.8), 24, 1.2)

	// Rotating portal gate segments.
	for i in 0 ..< 12 {
		a0 := t * 0.7 + f32(i) * TAU / 12.0
		a1 := a0 + 0.28
		p0 := center + Vec2{math.cos(a0), math.sin(a0)} * 124.0
		p1 := center + Vec2{math.cos(a1), math.sin(a1)} * 124.0
		neon_line(ren, p0, p1, fade_color(Yellow, 0.75), 1.4)
	}

	// Inner vortex arcs.
	for k in 0 ..< 4 {
		a0 := -t * (1.1 + f32(k) * 0.2) + f32(k) * 1.5
		prev := Vec2{}
		rad := 50.0 - f32(k) * 8.0
		for s in 0 ..= 10 {
			a := a0 + f32(s) * 0.16
			p := center + Vec2{math.cos(a), math.sin(a)} * rad
			if s > 0 do neon_line(ren, prev, p, fade_color(Magenta, 0.45), 1.0)
			prev = p
		}
	}
	// Center lock glyph (padlock).
	lx := center.x
	ly := center.y
	fill_rect(ren, lx - 16, ly - 4, 32, 24, Rgba{0.04, 0.06, 0.10, 0.95})
	stroke_rect(ren, lx - 16, ly - 4, 32, 24, Yellow)
	// Shackle.
	sh_prev := Vec2{lx - 10, ly - 4}
	for s in 0 ..= 6 {
		a := PI + f32(s) / 6.0 * PI
		p := Vec2{lx + math.cos(a) * 10.0, ly - 4 + math.sin(a) * 12.0}
		neon_line(ren, sh_prev, p, Yellow, 1.2)
		sh_prev = p
	}
	fill_circle(ren, Vec2{lx, ly + 8}, 3.2, Yellow)

	// Air-gapped cables: left cable ends before the portal, right reaches it,
	// with a sparking gap on the left.
	cable_col := Rgba{0.35, 0.65, 0.90, 0.85}
	draw_plug_cable(ren, Vec2{318, 318}, Vec2{452, 318}, cable_col, t)
	draw_plug_cable(ren, Vec2{828, 318}, Vec2{962, 318}, cable_col, t)

	// Spark gap between cable end (452) and portal edge (~528).
	gap_on := frac(t * 2.4) > 0.35
	if gap_on {
		// Jagged lightning arcs jumping the air gap.
		for arc in 0 ..< 2 {
			prev := Vec2{456, 318}
			for s in 1 ..= 7 {
				u := f32(s) / 7.0
				x := 456.0 + u * 68.0
				y := 318.0 + math.sin(u * 17.0 + t * 22.0 + f32(arc) * 2.0) * (10.0 + 4.0 * f32(s % 2))
				p := Vec2{x, y}
				neon_line(ren, prev, p, fade_color(Yellow, 0.95), 1.3)
				prev = p
			}
		}
		// Spark shower.
		for i in 0 ..< 10 {
			sa := hash01(u32(i) * 11 + u32(int(t * 24.0))) * TAU
			sr := 6.0 + hash01(u32(i) * 7 + u32(int(t * 24.0))) * 24.0
			sp := Vec2{490, 318} + Vec2{math.cos(sa), math.sin(sa)} * sr
			fill_rect(ren, sp.x, sp.y, 2.4, 2.4, fade_color(Yellow, 0.85))
		}
	}
	// Gap label.
	gap_lbl := "AIR GAP"
	draw_text(ren, gap_lbl, 490 - text_width(gap_lbl, 0.95) * 0.5, 344, 0.95, fade_color(Yellow, 0.8))

	// Four colored traces spiralling into the portal.
	colors := [PLAYER_COUNT]Rgba{Cyan, Magenta, Green, Orange}
	for i in 0 ..< PLAYER_COUNT {
		a := t * 1.4 + f32(i) * TAU / f32(PLAYER_COUNT)
		r := 118.0 - 34.0 * pulse01(t * 0.7 + f32(i) * 0.4, 1.0)
		pos := center + Vec2{math.cos(a), math.sin(a)} * Vec2{r, r * 0.55}
		// Tail.
		tail := center + Vec2{math.cos(a - 0.35), math.sin(a - 0.35)} * Vec2{r + 10.0, (r + 10.0) * 0.55}
		neon_line(ren, tail, pos, fade_color(colors[i], 0.6), 1.4)
		draw_chevron_ship(ren, pos, Vec2{center.x - pos.x, (center.y - pos.y) * 2.0}, 0.55, colors[i])
	}

	// Scanning vertical beam across the portal.
	scan_x := center.x - 100.0 + frac(t * 0.5) * 200.0
	neon_line(ren, Vec2{scan_x, center.y - 95}, Vec2{scan_x, center.y + 95}, fade_color(Cyan, 0.25), 1.0)

	// Hazard chevrons along bottom of art area.
	for i in 0 ..< 16 {
		hx := 120.0 + f32(i) * 70.0
		hc := Yellow if int(t * 3.0 + f32(i)) % 2 == 0 else HudDim
		neon_line(ren, Vec2{hx, 430}, Vec2{hx + 10, 440}, fade_color(hc, 0.45), 1.0)
		neon_line(ren, Vec2{hx + 10, 440}, Vec2{hx, 450}, fade_color(hc, 0.45), 1.0)
	}

	lbl := "AIR-GAPPED SYSTEM // SECRET LAB"
	draw_text(ren, lbl, 640 - text_width(lbl, 1.05) * 0.5, 74, 1.05, fade_color(Cyan, 0.85))
}

// ---------------------------------------------------------------------------
// Scene 7: BASH IT!
// ---------------------------------------------------------------------------

scene_bash :: proc(ren: ^sdl.Renderer, t, dur: f32) {
	_ = dur
	// Faint matrix rain columns.
	for i in 0 ..< 22 {
		cx := 40.0 + f32(i) * 57.0
		for k in 0 ..< 5 {
			idx := u32(i * 53 + k * 17)
			spd := 30.0 + hash01(idx + 4) * 90.0
			yy := frac(t * spd / 420.0 + hash01(idx)) * 460.0
			a := 0.08 + 0.12 * hash01(idx + 9)
			fill_rect(ren, cx, yy, 3.0, 10.0, Rgba{0.25, 0.9, 0.45, a})
		}
	}

	core := Vec2{640, 204}
	// Jitter when hit.
	shake := Vec2{math.sin(t * 31.0) * 2.0, math.cos(t * 27.0) * 2.0}
	core += shake

	// Expanding impact rings from the core.
	for k in 0 ..< 3 {
		u := frac(t * 0.55 + f32(k) / 3.0)
		neon_circle(ren, Vec2{640, 204}, 100.0 + u * 190.0, fade_color(Red, (1.0 - u) * 0.5), 26, 1.4)
	}

	// The Mainframe Core boss itself, cracked and its shield pods failing.
	crack_grow := clamp01((t - 0.3) / 1.8)
	draw_ai_core(ren, core, 1.45, t, 3, 4, 146.0, 1.0, 0.9, crack_grow)

	// Explosion sparks.
	for i in 0 ..< 36 {
		u := frac(t * (0.7 + hash01(u32(i) * 3 + 1) * 0.7) + hash01(u32(i) * 11))
		a := hash01(u32(i) * 17 + 5) * TAU
		r := 50.0 + u * 190.0
		sp := core + Vec2{math.cos(a), math.sin(a)} * r
		col := Yellow if i % 3 == 0 else (Red if i % 3 == 1 else Orange)
		fill_rect(ren, sp.x, sp.y, 3.0 * (1.0 - u * 0.5), 3.0 * (1.0 - u * 0.5), fade_color(col, 1.0 - u))
	}

	// The four heroes from the game firing beams at the core.
	heroes := [PLAYER_COUNT]Vec2{{250, 398}, {510, 410}, {770, 398}, {1030, 410}}
	hero_s: f32 = 2.1
	for i in 0 ..< PLAYER_COUNT {
		sp := heroes[i]
		col := PLAYER_COLORS[i]
		dir := core - sp
		dl := math.sqrt(vlen2(dir))
		if dl > 0.001 do dir /= dl
		// Beam with flicker.
		beam_on := frac(t * 11.0 + f32(i) * 0.33) > 0.12
		firing := beam_on && pulse01(t * 3.0 + f32(i), 1.0) > 0.3
		draw_intro_hero(ren, i, sp, dir, hero_s, t, firing)
		if beam_on {
			muzzle := sp + Vec2{0, -14.0 * hero_s} + dir * (12.0 * hero_s)
			neon_line(ren, muzzle, core, fade_color(col, 0.85), 3.0)
			neon_line(ren, muzzle, core, fade_color(White, 0.55), 1.2)
			// Impact flare.
			neon_circle(ren, muzzle + dir * 14.0, 6.0 + 2.0 * pulse01(t * 8.0 + f32(i), 1.0), col, 12, 1.2)
		}
	}

	// Defeat text flare.
	if t > 1.4 {
		ba := clamp01((t - 1.4) / 0.5)
		gl := fade_color(Yellow, ba * 0.9)
		neon_circle(ren, Vec2{640, 204}, 150.0 + 8.0 * pulse01(t, 5.0), fade_color(gl, 0.35), 28, 1.5)
	}
}
