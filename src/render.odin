package main

import "core:fmt"
import "core:math"
import sdl "vendor:sdl2"

PLAYER_COLORS := [PLAYER_COUNT]Rgba{Cyan, Magenta, Green, Orange}

BOT_SHAPES := [4][6]Vec2{
	{{13, 0}, {-9, 9}, {-4, 0}, {-9, -9}, {0, 0}, {0, 0}},              // Grunt
	{{14, 0}, {2, -8}, {-12, 0}, {2, 8}, {0, 0}, {0, 0}},                // Zipper
	{{22, 0}, {11, -14}, {-11, -14}, {-22, 0}, {-11, 14}, {11, 14}},     // Brute
	{{17, 0}, {2, -11}, {-13, -7}, {-7, 0}, {-13, 7}, {2, 11}},          // Spitter
}
BOT_SHAPE_COUNT := [4]int{4, 4, 6, 6}

render :: proc(game: ^Game) {
	ren := game.renderer
	sdl.SetRenderDrawColor(ren, 3, 5, 12, 255)
	sdl.RenderClear(ren)

	// Screen shake offset (applied to action layers, not the room).
	off := Vec2{0, 0}
	if game.shake_t > 0 {
		amp := game.shake * math.min(game.shake_t / 0.3, 1.0)
		off = Vec2{rand_range(-amp, amp), rand_range(-amp, amp)}
	}

	if game.state == .Splash {
		render_splash(game, ren)
	} else if game.state == .Intro {
		render_intro(game, ren)
	} else {
	arena_render(&game.arena, ren, game.time)
	switch game.state {
	case .Splash, .Intro:
		// Handled above.
	case .Title:
		render_title(game, ren)
	case .Playing:
		render_play(game, ren, off)
	case .Paused:
		render_play(game, ren, off)
		render_pause(ren)
	case .GameOver:
		render_play(game, ren, off)
		render_gameover(game, ren)
	case .Victory:
		render_play(game, ren, off)
		render_gameover(game, ren)
	}
	}

	// Cheat activation flash: bright flickering full-screen pulse.
	if game.cheat_flash > 0 {
		a := clamp01(game.cheat_flash / 0.6)
		pulse := 0.65 + 0.35 * math.sin(game.time * 70.0)
		fill_rect(ren, 0, 0, CANVAS_W, CANVAS_H, Rgba{0.82, 0.96, 1.0, a * pulse * 0.85})
	}

	render_scanlines(ren)
	sdl.RenderPresent(ren)
}

render_scanlines :: proc(ren: ^sdl.Renderer) {
	set_blend_alpha(ren)
	set_rgba(ren, Rgba{0.0, 0.0, 0.0, 0.10})
	for y := 0; y < CANVAS_H; y += 3 {
		sdl.RenderDrawLineF(ren, 0, f32(y), CANVAS_W, f32(y))
	}
	set_blend_none(ren)
}

// ---------------------------------------------------------------------------
// Playfield
// ---------------------------------------------------------------------------

render_play :: proc(game: ^Game, ren: ^sdl.Renderer, off: Vec2) {
	if game.boss.active do draw_boss(ren, &game.boss, game.time, off)

	for i in 0 ..< MAX_BOTS {
		b := &game.bots[i]
		if b.active do draw_bot(ren, b, off)
	}

	if game.pang_active {
		set_blend_alpha(ren)
		set_rgba(ren, Rgba{0.35, 0.95, 1.0, 0.28 + 0.08 * math.sin(game.time * 5.0)})
		sdl.RenderDrawLineF(ren, ARENA_LEFT, PANG_PLAYER_Y + 18.0, ARENA_RIGHT, PANG_PLAYER_Y + 18.0)
		set_blend_none(ren)
	}
	for i in 0 ..< MAX_PANG_BALLS {
		b := &game.pang_balls[i]
		if b.active do draw_pang_ball(ren, b, game.time, off)
	}

	for i in 0 ..< MAX_BULLETS {
		b := &game.bullets[i]
		if !b.active do continue
		p := b.pos + off
		if b.owner < 0 {
			pulse := 0.5 + 0.5 * math.sin(game.time * 12.0)
			neon_line(ren, p - b.dir * 14.0, p, b.color, 1.4)
			fill_circle(ren, p, 3.2 + pulse * 0.8, b.color)
			neon_circle(ren, p, 7.0 + pulse * 1.6, b.color, 10, 1.0)
			fill_circle(ren, p, 1.2, White)
		} else {
			neon_line(ren, p - b.dir * 26.0, p + b.dir * 6.0, b.color, 2.4)
			neon_line(ren, p - b.dir * 12.0, p + b.dir * 4.0, White, 1.2)
		}
	}

	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		if p.in_run do draw_player(ren, p, game.time, off)
	}

	shock_render(&game.shocks, ren, off)
	particle_render(&game.particles, ren, off)
	floater_render(&game.floaters, ren, off)
	render_hud(game, ren)
	render_boss_bar(game, ren)
	render_wave_banner(game, ren)

	// Hurt edge pulse.
	if game.hurt_t > 0 {
		a := clamp01(game.hurt_t / 0.25) * 0.35
		c := Rgba{1.0, 0.15, 0.10, a}
		fill_rect(ren, 0, 0, CANVAS_W, 14, c)
		fill_rect(ren, 0, CANVAS_H - 14, CANVAS_W, 14, c)
		fill_rect(ren, 0, 0, 14, CANVAS_H, c)
		fill_rect(ren, CANVAS_W - 14, 0, 14, CANVAS_H, c)
	}
}

draw_boss :: proc(ren: ^sdl.Renderer, boss: ^Boss, time: f32, off: Vec2) {
	pos := boss.pos + off
	col := boss_color(boss.phase)
	if boss.hit_flash > 0 do col = White

	alpha: f32 = 1.0
	if boss.spawn_t > 0 {
		alpha = clamp01(1.0 - boss.spawn_t / 1.5)
		rc := boss_color(boss.phase)
		rc.a = 0.8 * (1.0 - alpha) + 0.15
		neon_circle(ren, pos, 30.0 + (1.0 - alpha) * 120.0, rc, 24, 1.4)
	}
	if alpha <= 0.05 do return

	// Shield tethers under the chassis.
	for i in 0 ..< boss.pod_count {
		pod := &boss.pods[i]
		if !pod.active do continue
		tc := boss_color(boss.phase)
		tc.a = 0.28 * alpha
		neon_line(ren, pos, pod.pos + off, tc, 0.8)
	}

	// Counter-rotating outer chassis and inner core frame.
	outer: [8]Vec2
	inner: [8]Vec2
	for i in 0 ..< 8 {
		ao := boss.spin * 0.45 + f32(i) * TAU / 8.0
		ro := 58.0 + 4.0 * math.sin(time * 2.6 + f32(i) * 1.7)
		outer[i] = pos + Vec2{math.cos(ao), math.sin(ao)} * ro
		ai := -boss.spin * 0.8 + f32(i) * TAU / 8.0
		inner[i] = pos + Vec2{math.cos(ai), math.sin(ai)} * 34.0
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
	neon_circle(ren, pos, 24.0, ring_col, 20, 1.2)

	// Rotating energy spokes radiating from the core.
	spoke_col := col
	for i in 0 ..< 6 {
		a := boss.spin * 1.25 + f32(i) * TAU / 6.0
		d := Vec2{math.cos(a), math.sin(a)}
		spoke_col.a = (0.18 + 0.12 * math.sin(time * 7.0 + f32(i))) * alpha
		r_end := 92.0 + 8.0 * math.sin(time * 3.0 + f32(i))
		neon_line(ren, pos + d * 28.0, pos + d * r_end, spoke_col, 1.2)
	}

	// Pulsing core eye.
	pulse := 0.5 + 0.5 * math.sin(time * 5.0)
	core_fill := col
	core_fill.a = (0.55 + 0.35 * pulse) * alpha
	fill_circle(ren, pos, 11.0 + 2.5 * pulse, core_fill)
	neon_circle(ren, pos, 15.0, edge, 18, 1.2)
	fill_circle(ren, pos, 4.5 + 1.5 * pulse, Rgba{1.0, 0.96, 1.0, 0.95 * alpha})

	if boss.phase_flash > 0 {
		flash := clamp01(boss.phase_flash / 0.55)
		fc := White
		fc.a = flash * 0.8
		neon_circle(ren, pos, BOSS_CORE_RADIUS + 18.0 + (1.0 - flash) * 80.0, fc, 28, 1.6)
	}

	// Orbiting hexagonal shield pods.
	pod_base := Rgba{0.55, 0.86, 1.0, 0.95 * alpha}
	for i in 0 ..< boss.pod_count {
		pod := &boss.pods[i]
		if !pod.active do continue
		ppos := pod.pos + off
		pcol := pod_base
		if pod.hit_flash > 0 do pcol = White
		pcol.a = alpha
		pts: [6]Vec2
		for k in 0 ..< 6 {
			a := boss.spin * 1.6 + f32(k) * TAU / 6.0
			pts[k] = ppos + Vec2{math.cos(a), math.sin(a)} * (BOSS_POD_RADIUS - 2.0)
		}
		pbody := pcol
		pbody.a = 0.24 * alpha
		neon_fill_body(ren, pts[:], pbody, pcol, 0.18)
		shield_ring := pod_base
		shield_ring.a = (0.35 + 0.25 * math.sin(time * 6.0 + f32(i) * 1.7)) * alpha
		neon_circle(ren, ppos, BOSS_POD_RADIUS + 3.0 + 2.0 * math.sin(time * 6.0 + f32(i)), shield_ring, 14, 1.0)
		fill_circle(ren, ppos, 3.4, Rgba{1.0, 1.0, 1.0, 0.9 * alpha})

		if pod.hp < pod.max_hp && pod.hp > 0 {
			w: f32 = 30
			x := ppos.x - w * 0.5
			y := ppos.y - 31
			fill_rect(ren, x - 1, y - 1, w + 2, 5, Rgba{0.0, 0.0, 0.0, 0.6})
			fill_rect(ren, x, y, w * (f32(pod.hp) / f32(pod.max_hp)), 3, pcol)
		}
	}
}

render_boss_bar :: proc(game: ^Game, ren: ^sdl.Renderer) {
	boss := &game.boss
	if !boss.active do return
	col := boss_color(boss.phase)
	w: f32 = 620
	x := 640 - w * 0.5
	label_y: f32 = 76
	bar_y: f32 = 92
	bar_h: f32 = 10

	name := "MAINFRAME CORE"
	name_col := col
	if boss.phase_flash > 0 do name_col = White
	draw_text(ren, name, x, label_y, 1.4, name_col)

	shield := boss_active_pods(boss)
	sbuf: [24]u8
	status := "CORE EXPOSED"
	status_col := Yellow
	if shield > 0 {
		status = fmt.bprintf(sbuf[:], "SHIELDS %d", shield)
		status_col = Rgba{0.55, 0.86, 1.0, 0.95}
	}
	draw_text(ren, status, x + w - text_width(status, 1.2), label_y + 2, 1.2, status_col)

	fill_rect(ren, x - 3, bar_y - 3, w + 6, bar_h + 6, Rgba{0.015, 0.025, 0.055, 0.85})
	frac := clamp01(f32(boss.hp) / f32(boss.max_hp))
	if frac > 0 {
		fill_rect(ren, x, bar_y, w * frac, bar_h, Rgba{col.r, col.g, col.b, 0.82})
	}
	stroke_rect(ren, x, bar_y, w, bar_h, Rgba{col.r, col.g, col.b, 0.9})
	tick := Rgba{1.0, 1.0, 1.0, 0.35}
	fill_rect(ren, x + w / 3.0, bar_y, 1.5, bar_h, tick)
	fill_rect(ren, x + w * 2.0 / 3.0, bar_y, 1.5, bar_h, tick)
}

draw_bot :: proc(ren: ^sdl.Renderer, b: ^Bot, off: Vec2) {
	ki := int(b.kind)
	n := BOT_SHAPE_COUNT[ki]

	alpha: f32 = 1.0
	if b.spawn_t > 0 {
		alpha = clamp01(1.0 - b.spawn_t / SPAWN_TIME)
	}

	pos := b.pos + off
	col := b.color
	if b.hit_flash > 0 do col = White

	// Materialize ring while emerging from the racks.
	if b.spawn_t > 0 {
		rc := b.color
		rc.a = 0.8 * (1.0 - alpha) + 0.15
		neon_circle(ren, pos, 6.0 + (1.0 - alpha) * 30.0, rc, 14, 1.0)
	}

	if alpha > 0.05 {
		pts: [6]Vec2
		for i in 0 ..< n {
			pts[i] = pos + rotate(BOT_SHAPES[ki][i], b.angle)
		}
		edge := col
		edge.a = alpha
		body := b.color
		body.a = 0.18 * alpha
		neon_fill_body(ren, pts[:n], body, edge, 0.18)

		// Glowing eye.
		eye := pos + Vec2{math.cos(b.angle), math.sin(b.angle)} * 2.0
		ec := Rgba{1.0, 0.92, 0.85, 0.9 * alpha}
		if b.hit_flash > 0 do ec = Rgba{1.0, 1.0, 1.0, alpha}
		fill_circle(ren, eye, 2.4, ec)
	}

	// Brute health bar when damaged.
	if b.kind == .Brute && b.hp < b.max_hp && b.hp > 0 && alpha > 0.5 {
		w: f32 = 40
		x := pos.x - w * 0.5
		y := pos.y - 36
		fill_rect(ren, x - 1, y - 1, w + 2, 6, Rgba{0.0, 0.0, 0.0, 0.6})
		fill_rect(ren, x, y, w * (f32(b.hp) / f32(b.max_hp)), 4, b.color)
	}
}

draw_pang_ball :: proc(ren: ^sdl.Renderer, b: ^PangBall, time: f32, off: Vec2) {
	pos := b.pos + off
	col := b.color
	if b.hit_flash > 0 do col = White
	alpha: f32 = 1.0
	if b.spawn_t > 0 {
		alpha = clamp01(1.0 - b.spawn_t / 0.5)
		rc := b.color
		rc.a = 0.7 * (1.0 - alpha) + 0.15
		neon_circle(ren, pos, b.radius * (0.4 + (1.0 - alpha) * 0.9), rc, 18, 1.2)
	}
	if alpha <= 0.05 do return
	body := col
	body.a = 0.16 * alpha
	fill_circle(ren, pos, b.radius * 0.92, body)
	edge := col
	edge.a = alpha
	neon_circle(ren, pos, b.radius, edge, 20, 1.8)
	inner := col
	inner.a = 0.55 * alpha
	neon_circle(ren, pos, b.radius * 0.58, inner, 14, 1.0)
	ang := b.spin
	p1 := pos + Vec2{math.cos(ang), math.sin(ang)} * (b.radius * 0.58)
	p2 := pos + Vec2{math.cos(ang + 2.1), math.sin(ang + 2.1)} * (b.radius * 0.58)
	neon_line(ren, p1, p2, inner, 1.2)
	highlight := Rgba{1.0, 1.0, 1.0, 0.72 * alpha}
	fill_circle(ren, pos + Vec2{-b.radius * 0.25, -b.radius * 0.25}, math.max(b.radius * 0.12, 1.8), highlight)
}

// draw_player renders a 2.5D top-down vector person: the figure keeps a fixed
// three-quarter orientation (head above shoulders, legs below) no matter where
// it faces, while the arms and a compact rifle pivot to aim along the firing
// direction and the legs scissor underneath along the travel direction.
draw_player :: proc(ren: ^sdl.Renderer, p: ^Player, time: f32, off: Vec2) {
	base := PLAYER_COLORS[p.idx]
	pos := p.pos + off

	if p.downed {
		c := base
		c.a = 0.35
		neon_line(ren, pos + Vec2{-11, -11}, pos + Vec2{11, 11}, c, 1.4)
		neon_line(ren, pos + Vec2{11, -11}, pos + Vec2{-11, 11}, c, 1.4)
		label := "DOWN"
		lw := text_width(label, 0.9)
		dc := Red
		dc.a = 0.8
		draw_text(ren, label, pos.x - lw * 0.5, pos.y + 22, 0.9, dc)
		return
	}

	visible := p.invuln <= 0.0 || (int(p.invuln * 14.0) % 2 == 0)

	edge := base
	if p.hit_flash > 0 do edge = White

	if visible {
		amp := p.move_amt
		swing := math.sin(p.walk) * amp
		bob := -math.abs(math.sin(p.walk)) * 1.3 * amp
		ang := math.atan2(p.facing.y, p.facing.x)
		dir := Vec2{math.cos(ang), math.sin(ang)}
		perp := Vec2{-dir.y, dir.x}
		kick: f32 = 0
		if p.muzzle > 0 do kick = (p.muzzle / 0.06) * 2.0

		// Ground shadow grounds the figure in the top-side view.
		shadow := Rgba{0.0, 0.0, 0.0, 0.34}
		sp: [12]Vec2
		for i in 0 ..< 12 {
			a := f32(i) / 12.0 * TAU
			sp[i] = pos + Vec2{math.cos(a) * 12.0, 6.0 + math.sin(a) * 4.2}
		}
		fill_polygon(ren, sp[:], shadow)

		// Legs: hips under the torso, feet planted below and stepping along the
		// direction of travel, with a lift on the advancing foot.
		leg_col := base
		leg_col.a = 0.9
		mv := p.move_dir
		step_l := mv * (swing * 5.0)
		step_r := mv * (-swing * 5.0)
		lift_l := math.max(0.0, swing) * 2.4
		lift_r := math.max(0.0, -swing) * 2.4
		hip_l := pos + Vec2{-4.5, 2.0 + bob * 0.4}
		hip_r := pos + Vec2{4.5, 2.0 + bob * 0.4}
		foot_l := pos + Vec2{-4.5, 13.0} + step_l - Vec2{0, lift_l}
		foot_r := pos + Vec2{4.5, 13.0} + step_r - Vec2{0, lift_r}
		neon_line(ren, hip_l, foot_l, leg_col, 2.4)
		neon_line(ren, hip_r, foot_r, leg_col, 2.4)
		shoe := edge
		shoe.a = 0.95
		fill_circle(ren, foot_l, 2.8, shoe)
		fill_circle(ren, foot_r, 2.8, shoe)

		// Torso and shoulders: upright, gentle walk bounce.
		center := pos + Vec2{0, bob}
		torso_local := [8]Vec2{
			{-6.0, -10.0},
			{6.0, -10.0},
			{10.0, -6.0},
			{11.0, 0.0},
			{8.0, 4.0},
			{-8.0, 4.0},
			{-11.0, 0.0},
			{-10.0, -6.0},
		}
		pts: [8]Vec2
		for i in 0 ..< 8 {
			pts[i] = center + torso_local[i]
		}
		body := base
		body.a = 0.18
		neon_fill_body(ren, pts[:], body, edge, 0.16)
		// Collar seam.
		seam := edge
		seam.a = 0.55
		neon_line(ren, center + Vec2{-5.0, -6.0}, center + Vec2{5.0, -6.0}, seam, 1.0)

		// Arms and compact rifle pivot around the chest toward the aim angle.
		pivot := center + Vec2{0, -1.0}
		hand_rear := pivot + dir * (4.5 - kick) - perp * 1.6
		hand_front := pivot + dir * (10.0 - kick) + perp * 1.0
		sh_l := center + Vec2{-8.5, -5.0}
		sh_r := center + Vec2{8.5, -5.0}
		target_l := hand_rear
		target_r := hand_front
		if hand_front.x < hand_rear.x {
			target_l = hand_front
			target_r = hand_rear
		}
		arm_col := base
		arm_col.a = 0.95
		neon_line(ren, sh_l, target_l, arm_col, 2.0)
		neon_line(ren, sh_r, target_r, arm_col, 2.0)

		// Small rifle pointing along the aim direction.
		gun_pts := [6]Vec2{
			pivot + dir * (1.0 - kick) - perp * 1.6,
			pivot + dir * (12.5 - kick) - perp * 1.3,
			pivot + dir * (15.0 - kick),
			pivot + dir * (12.5 - kick) + perp * 1.3,
			pivot + dir * (1.0 - kick) + perp * 1.6,
			pivot + dir * (-0.5 - kick),
		}
		gun_metal := Rgba{0.86, 0.94, 1.0, 0.9}
		gun_edge := base
		gun_edge.a = 0.95
		if p.hit_flash > 0 do gun_edge = White
		neon_fill_body(ren, gun_pts[:], gun_metal, gun_edge, 0.1)
		neon_line(ren, pivot + dir * (6.0 - kick), pivot + dir * (13.5 - kick), White, 0.9)

		hand_dot := Rgba{1.0, 1.0, 1.0, 0.9}
		fill_circle(ren, hand_rear, 1.7, hand_dot)
		fill_circle(ren, hand_front, 1.7, hand_dot)

		// Muzzle flash at the barrel tip.
		if p.muzzle > 0 {
			tip := pivot + dir * (15.5 - kick)
			neon_line(ren, tip, tip + dir * 8.0, White, 2.2)
			neon_line(ren, tip + dir * 0.5, tip + dir * 6.0 + perp * 3.6, base, 1.3)
			neon_line(ren, tip + dir * 0.5, tip + dir * 6.0 - perp * 3.6, base, 1.3)
			fill_circle(ren, tip + dir * 3.0, 2.2, Rgba{1.0, 1.0, 1.0, 0.95})
		}

		// Head above the shoulders, with eyes glancing toward the aim.
		head_c := center + Vec2{0, -15.5}
		head_fill := edge
		head_fill.a = 0.5
		fill_circle(ren, head_c, 5.8, head_fill)
		neon_circle(ren, head_c, 5.8, edge, 14, 1.2)
		crown := Rgba{1.0, 1.0, 1.0, 0.55}
		fill_circle(ren, head_c + Vec2{-1.6, -1.8}, 2.0, crown)
		eye_shift := dir * 1.8
		eye_col := Rgba{1.0, 1.0, 1.0, 0.95}
		fill_circle(ren, head_c + Vec2{-2.4, 0.4} + eye_shift, 1.5, eye_col)
		fill_circle(ren, head_c + Vec2{2.4, 0.4} + eye_shift, 1.5, eye_col)
	}

	if p.invuln > 0 {
		sh := base
		sh.a = 0.35 + 0.2 * math.sin(time * 14.0)
		neon_circle(ren, pos, 24.0, sh, 16, 1.0)
	}
}

// ---------------------------------------------------------------------------
// HUD
// ---------------------------------------------------------------------------

fill_diamond :: proc(ren: ^sdl.Renderer, c: Vec2, r: f32, color: Rgba) {
	pts := [4]Vec2{{c.x, c.y - r}, {c.x + r, c.y}, {c.x, c.y + r}, {c.x - r, c.y}}
	fill_polygon(ren, pts[:], color)
}

stroke_diamond :: proc(ren: ^sdl.Renderer, c: Vec2, r: f32, color: Rgba) {
	pts := [4]Vec2{{c.x, c.y - r}, {c.x + r, c.y}, {c.x, c.y + r}, {c.x - r, c.y}}
	set_blend_alpha(ren)
	set_rgba(ren, color)
	for i in 0 ..< 4 {
		a := pts[i]
		b := pts[(i + 1) % 4]
		sdl.RenderDrawLineF(ren, a.x, a.y, b.x, b.y)
	}
	set_blend_none(ren)
}

render_hud :: proc(game: ^Game, ren: ^sdl.Renderer) {
	// Top band backdrop.
	fill_rect(ren, 0, 0, CANVAS_W, 70, Rgba{0.015, 0.025, 0.055, 0.93})
	set_blend_alpha(ren)
	set_rgba(ren, Rgba{0.15, 0.30, 0.50, 0.6})
	sdl.RenderDrawLineF(ren, 0, 70, CANVAS_W, 70)
	set_blend_none(ren)

	// Score (left).
	draw_text(ren, "SCORE", 40, 10, 1.1, HudLabel)
	sbuf: [16]u8
	score_str := format_score(sbuf[:], game.score, 6)
	draw_text(ren, score_str, 40, 28, 2.0, White)

	// Wave (center).
	wbuf: [24]u8
	wave_line := format_wave_label_mode(wbuf[:], "WAVE ", game.wave, game.mode == .Endless)
	draw_text(ren, wave_line, 640 - text_width(wave_line, 2.2) * 0.5, 12, 2.2, White)

	// High score (right).
	hbuf: [24]u8
	hi_line := format_labeled_number(hbuf[:], "HI ", max(game.best, game.score), 6)
	draw_text(ren, hi_line, 1240 - text_width(hi_line, 1.8), 12, 1.8, HudLabel)

	// Combo.
	if game.combo >= 2 {
		cbuf: [24]u8
		cl := format_labeled_number(cbuf[:], "COMBO X", math.min(game.combo, 8), 1)
		cc := Yellow
		cc.a = 0.7 + 0.3 * math.sin(game.time * 12.0)
		draw_text(ren, cl, 640 - text_width(cl, 1.4) * 0.5, 42, 1.4, cc)
	}

	if game.pang_active {
		pbuf: [48]u8
		pl := fmt.bprintf(pbuf[:], "BONUS ROUND - PANG ORBS %d", pang_ball_count(game))
		pc := Cyan
		pc.a = 0.75 + 0.25 * math.sin(game.time * 6.0)
		draw_text(ren, pl, 640 - text_width(pl, 1.0) * 0.5, 57, 1.0, pc)
	}

	// Bottom player status bar.
	joined := 0
	for i in 0 ..< PLAYER_COUNT {
		if game.players[i].in_run do joined += 1
	}
	if joined > 0 {
		fill_rect(ren, 0, 660, CANVAS_W, 60, Rgba{0.015, 0.025, 0.055, 0.92})
		slot_w: f32 = 230
		total_w := f32(joined) * slot_w
		start_x := 640 - total_w * 0.5
		k := 0
		for i in 0 ..< PLAYER_COUNT {
			p := &game.players[i]
			if !p.in_run do continue
			x := start_x + f32(k) * slot_w + 14
			col := PLAYER_COLORS[i]

			nbuf: [8]u8
			pname := format_labeled_number(nbuf[:], "P", i + 1, 1)
			draw_text(ren, pname, x, 678, 1.6, col)

			if p.downed {
				dc := Red
				dc.a = 0.9
				draw_text(ren, "DOWN", x + 46, 681, 1.3, dc)
			} else {
				for h in 0 ..< p.max_hp {
					hx := x + 46 + f32(h) * 20
					hy: f32 = 689.0
					if h < p.hp {
						fill_diamond(ren, Vec2{hx, hy}, 7.0, col)
					} else {
						oc := HudDim
						oc.a = 0.6
						stroke_diamond(ren, Vec2{hx, hy}, 6.0, oc)
					}
				}
			}

			sb: [16]u8
			ps := format_score(sb[:], p.score, 6)
			draw_text(ren, ps, x + 118, 681, 1.4, HudLabel)
			k += 1
		}
	}
}

render_wave_banner :: proc(game: ^Game, ren: ^sdl.Renderer) {
	if game.state != .Playing || game.wave_banner_t <= 0 do return
	a := clamp01(game.wave_banner_t / 0.35)

	wbuf: [24]u8
	line := format_wave_label_mode(wbuf[:], "WAVE ", game.wave, game.mode == .Endless)
	tw := text_width(line, 4.0)

	sh := Magenta
	sh.a = a * 0.8
	draw_text(ren, line, 640 - tw * 0.5 + 4, 136, 4.0, sh)
	c := White
	c.a = a
	draw_text(ren, line, 640 - tw * 0.5, 132, 4.0, c)

	sub := "INCOMING"
	sc := Yellow
	if is_pang_wave(game, game.wave) {
		sub = "BONUS ROUND - PANG!"
		sc = Cyan
	} else if is_boss_wave(game, game.wave) {
		if game.mode == .Endless {
			sub = "CORE BREACH - MAINFRAME CORE"
		} else {
			sub = "FINAL WAVE - MAINFRAME CORE"
		}
	}
	sw := text_width(sub, 1.4)
	sc.a = a * 0.9
	draw_text(ren, sub, 640 - sw * 0.5, 172, 1.4, sc)
}

// render_high_scores draws the persistent top-runs board on the title screen.
render_high_scores :: proc(game: ^Game, ren: ^sdl.Renderer) {
	px: f32 = 200
	py: f32 = 452
	pw: f32 = 880
	ph: f32 = 200
	fill_rect(ren, px, py, pw, ph, Rgba{0.015, 0.025, 0.055, 0.72})
	stroke_rect(ren, px, py, pw, ph, Rgba{0.20, 0.34, 0.56, 0.55})

	hdbuf: [48]u8
	heading := fmt.bprintf(hdbuf[:], "HIGH SCORES - %s", MODE_NAMES[int(game.mode)])
	draw_text(ren, heading, 640 - text_width(heading, 1.4) * 0.5, py + 8, 1.4, Yellow)

	hdr := HudDim
	hy := py + 28
	draw_text(ren, "#", 266, hy, 1.0, hdr)
	draw_text(ren, "NAME", 320, hy, 1.0, hdr)
	draw_text(ren, "SCORE", 654 - text_width("SCORE", 1.0), hy, 1.0, hdr)
	draw_text(ren, "RESULT", 740, hy, 1.0, hdr)
	draw_text(ren, "PLAYERS", 950, hy, 1.0, hdr)

	m := int(game.mode)
	if game.scores.counts[m] == 0 {
		msg := "NO SCORES YET - BE THE FIRST"
		draw_text(ren, msg, 640 - text_width(msg, 1.4) * 0.5, py + 96, 1.4, HudDim)
		return
	}

	row_y := py + 44
	for i in 0 ..< game.scores.counts[m] {
		e := &game.scores.entries[m][i]
		row_col := White
		name_col := HudLabel
		if i == 0 {
			row_col = Yellow
			name_col = Yellow
		}
		rb: [2]u8
		rb[0] = u8('0' + i + 1)
		rb[1] = '.'
		draw_text(ren, string(rb[:]), 266, row_y, 1.4, row_col)

		draw_text(ren, score_name(e), 320, row_y, 1.4, name_col)

		sb: [16]u8
		ss := format_score(sb[:], e.score, 6)
		draw_text(ren, ss, 654 - text_width(ss, 1.4), row_y, 1.4, White)

		resbuf: [16]u8
		res := score_result_text(resbuf[:], e)
		rc := HudLabel
		if e.completed do rc = Green
		draw_text(ren, res, 740, row_y, 1.3, rc)

		pbuf: [16]u8
		ps := score_players_text(pbuf[:], e.players)
		draw_text(ren, ps, 950, row_y, 1.2, HudLabel)

		row_y += 18
	}
}

// ---------------------------------------------------------------------------
// Title screen
// ---------------------------------------------------------------------------

build_join_prompt :: proc(buf: []u8, key: string) -> string {
	prefix := "PRESS "
	mid := " TO JOIN"
	i := 0
	for k in 0 ..< len(prefix) { buf[i] = prefix[k]; i += 1 }
	for k in 0 ..< len(key) { buf[i] = key[k]; i += 1 }
	for k in 0 ..< len(mid) { buf[i] = mid[k]; i += 1 }
	return string(buf[:i])
}

render_title :: proc(game: ^Game, ren: ^sdl.Renderer) {
	fill_rect(ren, 0, 0, CANVAS_W, CANVAS_H, Rgba{0.01, 0.015, 0.04, 0.50})

	// Logo.
	title := "AI BASH"
	scale: f32 = 10.5
	tw := text_width(title, scale)
	tx := 640 - tw * 0.5
	ty: f32 = 92
	sh := Magenta
	sh.a = 0.9
	draw_text(ren, title, tx + 6, ty + 6, scale, sh)
	main := Rgba{0.86, 0.97, 1.0, 1.0}
	draw_text(ren, title, tx, ty, scale, main)

	tag := "4-PLAYER CO-OP VECTOR ASSAULT"
	ts: f32 = 1.8
	draw_text(ren, tag, 640 - text_width(tag, ts) * 0.5, 208, ts, Yellow)

	// Mode selector ribbon.
	mbuf: [96]u8
	mode_line := fmt.bprintf(mbuf[:], "MODE: %s  -  %s  [M]", MODE_NAMES[int(game.mode)], MODE_TAGLINES[int(game.mode)])
	mcol := Cyan
	if game.mode == .Endless do mcol = Orange
	draw_text(ren, mode_line, 640 - text_width(mode_line, 1.1) * 0.5, 232, 1.1, mcol)

	// Join cards.
	card_w: f32 = 250
	card_h: f32 = 186
	card_y: f32 = 262
	join_keys := [PLAYER_COUNT]string{"SPACE", "ENTER", "O", "Y"}
	names := [PLAYER_COUNT]string{"P1", "P2", "P3", "P4"}
	ctrl_a := [PLAYER_COUNT]string{"WASD MOVE", "ARROWS MOVE", "IJKL MOVE", "TFGH MOVE"}
	ctrl_b := [PLAYER_COUNT]string{"SPACE FIRE", "ENTER / RSHIFT FIRE", "O / U FIRE", "Y / V FIRE"}

	for i in 0 ..< PLAYER_COUNT {
		cx := 640 + (f32(i) - f32(PLAYER_COUNT - 1) * 0.5) * 270.0
		x := cx - card_w * 0.5
		col := PLAYER_COLORS[i]
		p := &game.players[i]

		fill_rect(ren, x, card_y, card_w, card_h, Rgba{0.02, 0.03, 0.065, 0.82})
		pts := [4]Vec2{{x, card_y}, {x + card_w, card_y}, {x + card_w, card_y + card_h}, {x, card_y + card_h}}
		oc := col
		oc.a = 1.0 if p.joined else 0.5
		neon_polygon(ren, pts[:], oc, 1.2)

		draw_text(ren, names[i], cx - text_width(names[i], 3.2) * 0.5, card_y + 14, 3.2, col)
		draw_text(ren, ctrl_a[i], cx - text_width(ctrl_a[i], 1.35) * 0.5, card_y + 66, 1.35, HudLabel)
		draw_text(ren, ctrl_b[i], cx - text_width(ctrl_b[i], 1.35) * 0.5, card_y + 88, 1.35, HudLabel)

		if game.input.pads[i] != nil {
			pad_txt := "PAD PAIRED: STICK + A FIRE"
			draw_text(ren, pad_txt, cx - text_width(pad_txt, 1.0) * 0.5, card_y + 108, 1.0, Green)
		}

		if p.joined {
			st := "READY!"
			sc := col
			sc.a = 0.75 + 0.25 * math.sin(game.time * 8.0)
			draw_text(ren, st, cx - text_width(st, 2.0) * 0.5, card_y + 138, 2.0, sc)
		} else {
			if math.sin(game.time * 4.0) > -0.2 {
				pbuf: [32]u8
				st := build_join_prompt(pbuf[:], join_keys[i])
				sc := White
				sc.a = 0.9
				draw_text(ren, st, cx - text_width(st, 1.4) * 0.5, card_y + 146, 1.4, sc)
			}
		}
	}

	render_high_scores(game, ren)

	// Starting countdown replaces the footer while a run is about to begin.
	if joined_count(game) > 0 && game.join_countdown > 0 {
		n := int(math.ceil(game.join_countdown))
		nbuf: [4]u8
		ns := format_score(nbuf[:], n, 1)
		cbuf: [32]u8
		i := 0
		for ch in "STARTING IN " {
			cbuf[i] = u8(ch)
			i += 1
		}
		for k in 0 ..< len(ns) {
			cbuf[i] = ns[k]
			i += 1
		}
		line := string(cbuf[:i])
		draw_text(ren, line, 640 - text_width(line, 1.8) * 0.5, 678, 1.8, Yellow)
	} else {
		foot := "ESC QUIT    M MODE    I REPLAY INTRO    F11 FULLSCREEN    PADS AUTO-PAIR TO P1-P4"
		draw_text(ren, foot, 640 - text_width(foot, 1.2) * 0.5, 682, 1.2, HudDim)
	}
}

// ---------------------------------------------------------------------------
// Overlays
// ---------------------------------------------------------------------------

render_pause :: proc(ren: ^sdl.Renderer) {
	fill_rect(ren, 0, 0, CANVAS_W, CANVAS_H, Rgba{0.0, 0.0, 0.02, 0.62})
	t1 := "PAUSED"
	draw_text(ren, t1, 640 - text_width(t1, 6.0) * 0.5, 236, 6.0, Cyan)
	l1 := "ESC / P  RESUME"
	draw_text(ren, l1, 640 - text_width(l1, 1.8) * 0.5, 360, 1.8, White)
	l2 := "Q  QUIT TO TITLE"
	draw_text(ren, l2, 640 - text_width(l2, 1.8) * 0.5, 398, 1.8, HudLabel)
}

render_gameover :: proc(game: ^Game, ren: ^sdl.Renderer) {
	won := game.state == .Victory
	bg := Rgba{0.02, 0.0, 0.01, 0.68}
	if won do bg = Rgba{0.0, 0.025, 0.02, 0.72}
	fill_rect(ren, 0, 0, CANVAS_W, CANVAS_H, bg)

	t1 := "GAME OVER"
	scale: f32 = 6.0
	sy: f32 = 144
	sh := Red
	sh.a = 0.8
	main_col := White
	if won {
		t1 = "AI BASHED"
		scale = 6.5
		sy = 132
		sh = Green
		sh.a = 0.85
		main_col = Yellow
	}
	tw := text_width(t1, scale)
	draw_text(ren, t1, 640 - tw * 0.5 + 5, sy + 5, scale, sh)
	draw_text(ren, t1, 640 - tw * 0.5, sy, scale, main_col)

	sub := "THE SWARM OVERRAN THE DATA CENTER"
	sub_col := HudLabel
	if won {
		sub = "ALL WAVES CLEARED"
		sub_col = Green
	}
	draw_text(ren, sub, 640 - text_width(sub, 1.5) * 0.5, sy + 68, 1.5, sub_col)

	sbuf: [32]u8
	sl := format_labeled_number(sbuf[:], "SCORE ", game.score, 6)
	draw_text(ren, sl, 640 - text_width(sl, 2.4) * 0.5, 244, 2.4, Yellow)

	resbuf: [32]u8
	resline := "ALL WAVES CLEARED"
	if !won {
		digits := 2
		if game.wave >= 100 do digits = 3
		if game.wave >= 1000 do digits = 4
		resline = format_labeled_number(resbuf[:], "WAVE ", game.wave, digits)
	}
	draw_text(ren, resline, 640 - text_width(resline, 1.8) * 0.5, 292, 1.8, HudLabel)

	mbuf: [32]u8
	ml := fmt.bprintf(mbuf[:], "MODE: %s", MODE_NAMES[int(game.mode)])
	draw_text(ren, ml, 640 - text_width(ml, 1.0) * 0.5, 313, 1.0, HudDim)

	row_y: f32 = 334
	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		if !p.in_run do continue
		col := PLAYER_COLORS[i]
		nbuf: [8]u8
		pname := format_labeled_number(nbuf[:], "P", i + 1, 1)
		draw_text(ren, pname, 520, row_y, 1.8, col)
		psb: [16]u8
		ps := format_score(psb[:], p.score, 6)
		draw_text(ren, ps, 600, row_y, 1.8, White)
		kb: [24]u8
		kl := format_labeled_number(kb[:], "KILLS ", p.kills, 3)
		draw_text(ren, kl, 720, row_y, 1.4, HudDim)
		row_y += 30
	}

	// MVP showcase for 2-4 player runs: avatar to the right of the score.
	if game.mvp_idx >= 0 && game.mvp_idx < PLAYER_COUNT {
		mi := game.mvp_idx
		mc := PLAYER_COLORS[mi]
		px: f32 = 880
		py: f32 = 154
		pw: f32 = 260
		ph: f32 = 250
		fill_rect(ren, px, py, pw, ph, Rgba{0.02, 0.035, 0.07, 0.88})
		stroke_rect(ren, px, py, pw, ph, Rgba{mc.r, mc.g, mc.b, 0.65})
		cx := px + pw * 0.5

		mtitle := "MVP"
		ms: f32 = 2.8
		my: f32 = py + 16
		sh := mc
		sh.a = 0.8
		draw_text(ren, mtitle, cx - text_width(mtitle, ms) * 0.5 + 3, my + 3, ms, sh)
		draw_text(ren, mtitle, cx - text_width(mtitle, ms) * 0.5, my, ms, Yellow)

		// Pulsing halo behind the avatar.
		halo := mc
		halo.a = 0.25 + 0.15 * math.sin(game.time * 5.0)
		fill_circle(ren, Vec2{cx, py + 142}, 46.0, halo)
		neon_circle(ren, Vec2{cx, py + 142}, 44.0, fade_color(mc, 0.5), 22, 1.4)

		facing := Vec2{0.55, -0.83}
		draw_intro_hero(ren, mi, Vec2{cx, py + 150}, facing, 2.5, game.time, false)

		lbuf: [8]u8
		plabel := format_labeled_number(lbuf[:], "P", mi + 1, 1)
		draw_text(ren, plabel, cx - text_width(plabel, 1.8) * 0.5, py + 196, 1.8, PLAYER_COLORS[mi])

		kb: [32]u8
		stats := format_labeled_number(kb[:], "KILLS ", game.players[mi].kills, 3)
		draw_text(ren, stats, cx - text_width(stats, 1.1) * 0.5, py + 222, 1.1, HudDim)
	}

	if game.gameover_t > 0.8 {
		if game.cheat_run {
			msg := "CHEAT USED - SCORE NOT SAVED"
			draw_text(ren, msg, 640 - text_width(msg, 1.6) * 0.5, 474, 1.6, Red)
			hint := "PRESS ENTER OR ESC TO CONTINUE"
			draw_text(ren, hint, 640 - text_width(hint, 1.2) * 0.5, 534, 1.2, HudDim)
		} else {
			lbl := "NAME OR TEAM"
			draw_text(ren, lbl, 640 - text_width(lbl, 1.4) * 0.5, 452, 1.4, HudLabel)

			box_w: f32 = 440
			box_h: f32 = 44
			bx := 640 - box_w * 0.5
			by: f32 = 474
			fill_rect(ren, bx, by, box_w, box_h, Rgba{0.03, 0.05, 0.10, 0.92})
			stroke_rect(ren, bx, by, box_w, box_h, Rgba{0.35, 0.55, 0.85, 0.8})

			ns: f32 = 2.0
			if game.name_len > 0 {
				draw_text(ren, string(game.name_buf[:game.name_len]), bx + 16, by + 13, ns, White)
			}
			if int(game.time * 3.0) % 2 == 0 {
				cx := bx + 16 + f32(game.name_len) * 6 * ns
				fill_rect(ren, cx, by + 11, 6 * ns, 7 * ns, Cyan)
			}

			hint := "TYPE NAME    ENTER SAVE    BACKSPACE DEL    ESC SKIP"
			draw_text(ren, hint, 640 - text_width(hint, 1.2) * 0.5, 534, 1.2, HudDim)
		}
	}
}
