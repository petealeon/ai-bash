package main

import "core:math"
import sdl "vendor:sdl2"

// The data-center arena: a glowing floor grid framed by server racks with
// blinking LEDs. Arena bounds are the playable rectangle inside the racks.

ARENA_LEFT   :: 92
ARENA_RIGHT  :: 1188
ARENA_TOP    :: 78
ARENA_BOTTOM :: 656

Led :: struct {
	x, y, size: f32,
	color:      Rgba,
	phase:      f32,
}

Rack :: struct {
	x, y, w, h: f32,
	vertical:   bool,
	leds:       [4]Led,
	led_count:  int,
}

// GridWarp is a transient ripple that bends and lights nearby floor grid lines
// when bots are hit or destroyed.
GridWarp :: struct {
	pos:      Vec2,
	age:      f32,
	dur:      f32,
	radius:   f32,
	strength: f32,
	color:    Rgba,
}

Arena :: struct {
	racks: [dynamic]Rack,
	warps: [dynamic]GridWarp,
}

arena_init :: proc(a: ^Arena) {
	// Left wall: 5 racks.
	for i in 0 ..< 5 {
		y := 88 + f32(i) * 113
		r := Rack{x = 8, y = y, w = 78, h = 106, vertical = true}
		arena_add_leds(&r, u32(i + 1))
		append(&a.racks, r)
	}
	// Right wall: 5 racks.
	for i in 0 ..< 5 {
		y := 88 + f32(i) * 113
		r := Rack{x = 1194, y = y, w = 78, h = 106, vertical = true}
		arena_add_leds(&r, u32(i + 21))
		append(&a.racks, r)
	}
	// Bottom wall: 9 horizontal racks.
	for i in 0 ..< 9 {
		x := 100 + f32(i) * 121
		r := Rack{x = x, y = 668, w = 112, h = 44, vertical = false}
		arena_add_leds(&r, u32(i + 51))
		append(&a.racks, r)
	}
}

arena_destroy :: proc(a: ^Arena) {
	delete(a.racks)
	delete(a.warps)
}

arena_spawn_warp :: proc(a: ^Arena, pos: Vec2, color: Rgba, radius, strength, dur: f32) {
	if len(a.warps) >= 24 {
		ordered_remove(&a.warps, 0)
	}
	append(&a.warps, GridWarp{
		pos = pos,
		color = color,
		radius = radius,
		strength = strength,
		dur = dur,
	})
}

arena_update :: proc(a: ^Arena, dt: f32) {
	write := 0
	for i in 0 ..< len(a.warps) {
		w := a.warps[i]
		w.age += dt
		if w.age >= w.dur do continue
		if write != i {
			a.warps[write] = w
		}
		write += 1
	}
	if write < len(a.warps) {
		resize(&a.warps, write)
	}
}

arena_add_leds :: proc(r: ^Rack, seed: u32) {
	colors := [?]Rgba{Cyan, Green, Orange, Red, Magenta, Cyan, Green}
	r.led_count = 4
	for i in 0 ..< 4 {
		h1 := hash01(seed * 17 + u32(i) * 91 + 3)
		h2 := hash01(seed * 31 + u32(i) * 57 + 11)
		h3 := hash01(seed * 13 + u32(i) * 29 + 7)
		led := Led{
			color = colors[int(h3 * 6.999) % len(colors)],
			size = 3.0 + h2 * 1.5,
			phase = h1,
		}
		if r.vertical {
			led.x = r.x + 14 + f32(i % 2) * 44 + h2 * 8
			led.y = r.y + 16 + f32(i / 2) * 48 + h1 * 20
		} else {
			led.x = r.x + 12 + f32(i) * 24 + h1 * 8
			led.y = r.y + 10 + h2 * 20
		}
		r.leds[i] = led
	}
}

arena_render :: proc(a: ^Arena, ren: ^sdl.Renderer, time: f32) {
	// --- Floor grid inside the arena ---
	set_blend_alpha(ren)
	set_rgba(ren, Rgba{0.10, 0.20, 0.36, 0.55})
	step: f32 = 58
	gx := f32(ARENA_LEFT) + step
	for gx < ARENA_RIGHT {
		sdl.RenderDrawLineF(ren, gx, ARENA_TOP, gx, ARENA_BOTTOM)
		gx += step
	}
	gy := f32(ARENA_TOP) + step
	for gy < ARENA_BOTTOM {
		sdl.RenderDrawLineF(ren, ARENA_LEFT, gy, ARENA_RIGHT, gy)
		gy += step
	}

	arena_render_warps(a, ren, time)

	// Faint center glow on the floor.
	set_blend_add(ren)
	set_rgba(ren, Rgba{0.08, 0.22, 0.45, 0.10 + 0.03 * math.sin(time * 1.4)})
	sdl.RenderFillRectF(ren, &sdl.FRect{ARENA_LEFT, ARENA_TOP, ARENA_RIGHT - ARENA_LEFT, ARENA_BOTTOM - ARENA_TOP})
	set_blend_none(ren)

	// --- Server racks + LEDs ---
	for &r in a.racks {
		fill_rect(ren, r.x, r.y, r.w, r.h, Rgba{0.035, 0.05, 0.085, 1.0})
		stroke_rect(ren, r.x + 0.5, r.y + 0.5, r.w - 1, r.h - 1, Rgba{0.14, 0.24, 0.38, 1.0})

		// Rack slot lines.
		set_blend_alpha(ren)
		set_rgba(ren, Rgba{0.085, 0.13, 0.20, 1.0})
		if r.vertical {
			sy := r.y + 12
			for sy < r.y + r.h - 6 {
				sdl.RenderDrawLineF(ren, r.x + 6, sy, r.x + r.w - 6, sy)
				sy += 13
			}
		} else {
			sx := r.x + 14
			for sx < r.x + r.w - 6 {
				sdl.RenderDrawLineF(ren, sx, r.y + 6, sx, r.y + r.h - 6)
				sx += 16
			}
		}

		// Blinking LEDs (additive so they bloom).
		set_blend_add(ren)
		for i in 0 ..< r.led_count {
			led := r.leds[i]
			blink := math.sin(time * (1.2 + led.phase * 2.5) + led.phase * 53.0) > 0.0
			c := led.color
			c.a = 1.0 if blink else 0.16
			set_rgba(ren, c)
			sdl.RenderFillRectF(ren, &sdl.FRect{led.x, led.y, led.size, led.size})
		}
		set_blend_none(ren)
	}

	// --- Arena border glow ---
	bcol := Rgba{0.25, 0.60, 1.0, 0.7 + 0.15 * math.sin(time * 2.0)}
	pts := [4]Vec2{
		{ARENA_LEFT, ARENA_TOP},
		{ARENA_RIGHT, ARENA_TOP},
		{ARENA_RIGHT, ARENA_BOTTOM},
		{ARENA_LEFT, ARENA_BOTTOM},
	}
	neon_polygon(ren, pts[:], bcol, 1.3)
}

grid_warp_point :: proc(p: Vec2, w: ^GridWarp, time: f32) -> Vec2 {
	u := clamp01(w.age / w.dur)
	d := p - w.pos
	r := math.sqrt(vlen2(d))
	if r >= w.radius do return p
	fall := 1.0 - r / w.radius
	fall *= fall
	n := d / math.max(r, 0.001)
	perp := Vec2{-n.y, n.x}
	fade := 1.0 - u
	pulse := 1.0 + 0.3 * math.sin(time * 22.0 + r * 0.12)
	disp := w.strength * fall * fade * pulse
	shimmer := math.sin(time * 30.0 + r * 0.18) * 0.5
	return p + n * disp + perp * (disp * shimmer)
}

arena_warp_line :: proc(ren: ^sdl.Renderer, a, b: Vec2, w: ^GridWarp, time: f32, fade: f32) {
	seg_step: f32 = 22.0
	d := b - a
	total := math.sqrt(vlen2(d))
	if total < 0.01 do return
	steps := int(total / seg_step)
	if steps < 1 do steps = 1
	prev := grid_warp_point(a, w, time)
	for i in 1 ..= steps {
		t := f32(i) / f32(steps)
		base := a + d * t
		cur := grid_warp_point(base, w, time)
		disp := math.sqrt(vlen2(cur - base))
		bright := clamp01(disp / math.max(w.strength, 0.001))
		if bright > 0.03 {
			c := w.color
			c.a = bright * fade * 0.9
			set_rgba(ren, c)
			sdl.RenderDrawLineF(ren, prev.x, prev.y, cur.x, cur.y)
			if bright > 0.35 {
				gc := c
				gc.a *= 0.25
				set_rgba(ren, gc)
				sdl.RenderDrawLineF(ren, prev.x - 2.0, prev.y, cur.x - 2.0, cur.y)
			}
		}
		prev = cur
	}
}

arena_render_warps :: proc(a: ^Arena, ren: ^sdl.Renderer, time: f32) {
	if len(a.warps) == 0 do return
	step: f32 = 58.0
	set_blend_add(ren)
	for wi in 0 ..< len(a.warps) {
		w := &a.warps[wi]
		if w.age >= w.dur do continue
		fade := 1.0 - clamp01(w.age / w.dur)
		gx := f32(ARENA_LEFT) + step
		for gx < ARENA_RIGHT {
			if math.abs(gx - w.pos.x) <= w.radius {
				y0 := math.max(f32(ARENA_TOP), w.pos.y - w.radius)
				y1 := math.min(f32(ARENA_BOTTOM), w.pos.y + w.radius)
				if y1 > y0 do arena_warp_line(ren, Vec2{gx, y0}, Vec2{gx, y1}, w, time, fade)
			}
			gx += step
		}
		gy := f32(ARENA_TOP) + step
		for gy < ARENA_BOTTOM {
			if math.abs(gy - w.pos.y) <= w.radius {
				x0 := math.max(f32(ARENA_LEFT), w.pos.x - w.radius)
				x1 := math.min(f32(ARENA_RIGHT), w.pos.x + w.radius)
				if x1 > x0 do arena_warp_line(ren, Vec2{x0, gy}, Vec2{x1, gy}, w, time, fade)
			}
			gy += step
		}
	}
	set_blend_none(ren)
}
