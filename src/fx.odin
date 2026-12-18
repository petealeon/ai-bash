package main

import sdl "vendor:sdl2"
import "core:math"
import "core:math/linalg"

// Lightweight particle + floating-text systems (adapted from ion-drift).
// All effects are render-side only: no simulation state depends on them.

Particle :: struct {
	pos:       Vec2,
	vel:       Vec2,
	size:      f32,
	life:      f32,
	max_life:  f32,
	color:     Rgba,
	end_color: Rgba,
	gravity:   f32,
	// 0 = cross spark, 1 = streak along velocity, 3 = short trail
	kind:      int,
	drag:      f32,
}

ParticleSystem :: struct {
	particles: [dynamic]Particle,
}

particle_init :: proc(ps: ^ParticleSystem) {
	// nothing to allocate upfront; slice grows on demand
}

particle_destroy :: proc(ps: ^ParticleSystem) {
	delete(ps.particles)
}

particle_spawn :: proc(ps: ^ParticleSystem, p: Particle) {
	if len(ps.particles) >= 3000 {
		ordered_remove(&ps.particles, 0)
	}
	append(&ps.particles, p)
}

// burst creates n particles radiating from pos with radial speeds.
burst :: proc(ps: ^ParticleSystem, pos: Vec2, n: int, speed_min, speed_max: f32, color, end_color: Rgba, life_start, life_end: f32, kind: int, size: f32, gravity: f32 = 0.0) {
	for _ in 0 ..< n {
		ang := rand_range(0.0, TAU)
		speed := rand_range(speed_min, speed_max)
		vel := Vec2{math.cos(ang), math.sin(ang)} * speed
		life := rand_range(life_start, life_end)
		particle_spawn(ps, Particle{
			pos = pos,
			vel = vel,
			size = size,
			life = life,
			max_life = life,
			color = color,
			end_color = end_color,
			gravity = gravity,
			kind = kind,
			drag = 1.8,
		})
	}
}

// ring_burst spawns particles arranged on an expanding ring shell.
ring_burst :: proc(ps: ^ParticleSystem, pos: Vec2, n: int, ring_speed: f32, color, end_color: Rgba, life: f32, size: f32) {
	for i in 0 ..< n {
		ang := f32(i) / f32(n) * TAU
		speed := ring_speed * rand_range(0.92, 1.08)
		vel := Vec2{math.cos(ang), math.sin(ang)} * speed
		particle_spawn(ps, Particle{
			pos = pos,
			vel = vel,
			size = size,
			life = life,
			max_life = life,
			color = color,
			end_color = end_color,
			kind = 0,
			drag = 0.4,
		})
	}
}

particle_update :: proc(ps: ^ParticleSystem, dt: f32) {
	write := 0
	for i in 0 ..< len(ps.particles) {
		p := &ps.particles[i]
		p.life -= dt
		if p.life <= 0 do continue

		drag_factor := 1.0 / (1.0 + p.drag * dt)
		p.vel *= drag_factor
		p.vel.y += p.gravity * dt
		p.pos += p.vel * dt

		if write != i {
			ps.particles[write] = p^
		}
		write += 1
	}
	if write < len(ps.particles) {
		resize(&ps.particles, write)
	}
}

// particle_render draws all particles additively, offset by `off` (screen shake).
particle_render :: proc(ps: ^ParticleSystem, ren: ^sdl.Renderer, off: Vec2 = Vec2{0, 0}) {
	set_blend_add(ren)
	for p in ps.particles {
		if p.life <= 0 do continue
		t := 1.0 - (p.life / p.max_life)
		c := mix_color(p.color, p.end_color, t)
		c.a = p.life / p.max_life
		set_rgba(ren, c)

		pos := p.pos + off
		sz := p.size * lerp(1.0, 0.2, t)
		switch p.kind {
		case 0:
			sdl.RenderDrawLineF(ren, pos.x - sz, pos.y, pos.x + sz, pos.y)
			sdl.RenderDrawLineF(ren, pos.x, pos.y - sz, pos.x, pos.y + sz)
		case 1:
			dir := Vec2{1, 0}
			if linalg.length(p.vel) >= 0.1 {
				dir = linalg.normalize(p.vel)
			}
			e := pos + dir * sz * 2.0
			sdl.RenderDrawLineF(ren, pos.x, pos.y, e.x, e.y)
		case 3:
			sdl.RenderDrawLineF(ren, pos.x - p.vel.x * 0.05, pos.y - p.vel.y * 0.05, pos.x, pos.y)
		}
	}
	set_blend_none(ren)
}

mix_color :: proc(a, b: Rgba, t: f32) -> Rgba {
	return Rgba{
		lerp(a.r, b.r, t),
		lerp(a.g, b.g, t),
		lerp(a.b, b.b, t),
		lerp(a.a, b.a, t),
	}
}

// --- Floating score / callout text ---

Floater :: struct {
	active:   bool,
	pos:      Vec2,
	vel:      Vec2,
	life:     f32,
	max_life: f32,
	scale:    f32,
	color:    Rgba,
	text:     [24]u8,
	len:      int,
}

FloaterSystem :: struct {
	items: [64]Floater,
}

floater_spawn :: proc(fs: ^FloaterSystem, pos: Vec2, text: string, color: Rgba, scale: f32) {
	slot := -1
	for i in 0 ..< len(fs.items) {
		if !fs.items[i].active {
			slot = i
			break
		}
	}
	if slot < 0 {
		slot = 0
		for i in 1 ..< len(fs.items) {
			if fs.items[i].life < fs.items[slot].life {
				slot = i
			}
		}
	}
	f := &fs.items[slot]
	f^ = Floater{}
	f.active = true
	f.pos = pos
	f.vel = Vec2{0, -46}
	f.life = 0.9
	f.max_life = 0.9
	f.scale = scale
	f.color = color
	n := len(text)
	if n > 24 { n = 24 }
	for i in 0 ..< n {
		f.text[i] = text[i]
	}
	f.len = n
}

floater_update :: proc(fs: ^FloaterSystem, dt: f32) {
	for i in 0 ..< len(fs.items) {
		f := &fs.items[i]
		if !f.active do continue
		f.life -= dt
		if f.life <= 0 {
			f.active = false
			continue
		}
		f.pos += f.vel * dt
		f.vel.y *= 1.0 / (1.0 + 2.0 * dt)
	}
}

floater_render :: proc(fs: ^FloaterSystem, ren: ^sdl.Renderer, off: Vec2) {
	for i in 0 ..< len(fs.items) {
		f := &fs.items[i]
		if !f.active do continue
		a := clamp01(f.life / 0.35)
		c := f.color
		c.a = a
		str := string(f.text[:f.len])
		w := text_width(str, f.scale)
		draw_text(ren, str, f.pos.x - w * 0.5 + off.x, f.pos.y + off.y, f.scale, c)
	}
}

// --- Expanding shockwave rings ---

Shockwave :: struct {
	active:     bool,
	pos:        Vec2,
	radius:     f32,
	start_r:    f32,
	max_radius: f32,
	life:       f32,
	max_life:   f32,
	color:      Rgba,
	thickness:  f32,
}

ShockSystem :: struct {
	items: [96]Shockwave,
}

shock_spawn :: proc(ss: ^ShockSystem, pos: Vec2, start_r, max_radius, life: f32, color: Rgba, thickness: f32 = 2.0) {
	slot := -1
	for i in 0 ..< len(ss.items) {
		if !ss.items[i].active {
			slot = i
			break
		}
	}
	if slot < 0 {
		slot = 0
		for i in 1 ..< len(ss.items) {
			if ss.items[i].life < ss.items[slot].life do slot = i
		}
	}
	s := &ss.items[slot]
	s^ = Shockwave{
		active = true,
		pos = pos,
		radius = start_r,
		start_r = start_r,
		max_radius = max_radius,
		life = life,
		max_life = life,
		color = color,
		thickness = thickness,
	}
}

shock_update :: proc(ss: ^ShockSystem, dt: f32) {
	for i in 0 ..< len(ss.items) {
		s := &ss.items[i]
		if !s.active do continue
		s.life -= dt
		if s.life <= 0 {
			s.active = false
			continue
		}
		t := 1.0 - s.life / s.max_life
		ease := 1.0 - (1.0 - t) * (1.0 - t)
		s.radius = lerp(s.start_r, s.max_radius, ease)
	}
}

shock_render :: proc(ss: ^ShockSystem, ren: ^sdl.Renderer, off: Vec2) {
	for i in 0 ..< len(ss.items) {
		s := &ss.items[i]
		if !s.active do continue
		u := clamp01(s.life / s.max_life)
		c := s.color
		c.a = u * 0.85
		seg := 24 + int((1.0 - u) * 8.0)
		neon_circle(ren, s.pos + off, s.radius, c, seg, s.thickness * (0.4 + 0.6 * u))
	}
}
