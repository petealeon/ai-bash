package main

import sdl "vendor:sdl2"
import "core:math"
import "core:math/linalg"

// Neon vector renderer layered on the SDL2 renderer (adapted from ion-drift).
// Technique: draw a wide translucent additive "glow" pass, then a thin bright
// core on top. Filled shapes are rasterized as scanline polygons (no textures,
// no binary assets anywhere).

set_blend_add :: proc(ren: ^sdl.Renderer) {
	sdl.SetRenderDrawBlendMode(ren, sdl.BlendMode.ADD)
}

set_blend_alpha :: proc(ren: ^sdl.Renderer) {
	sdl.SetRenderDrawBlendMode(ren, sdl.BlendMode.BLEND)
}

set_blend_none :: proc(ren: ^sdl.Renderer) {
	sdl.SetRenderDrawBlendMode(ren, sdl.BlendMode.NONE)
}

set_rgba :: proc(ren: ^sdl.Renderer, c: Rgba) {
	r := u8(math.round(clamp01(c.r) * 255))
	g := u8(math.round(clamp01(c.g) * 255))
	b := u8(math.round(clamp01(c.b) * 255))
	a := u8(clamp01(c.a) * 255)
	sdl.SetRenderDrawColor(ren, r, g, b, a)
}

// fill_rect draws a plain alpha-blended rectangle.
fill_rect :: proc(ren: ^sdl.Renderer, x, y, w, h: f32, color: Rgba) {
	set_blend_alpha(ren)
	set_rgba(ren, color)
	sdl.RenderFillRectF(ren, &sdl.FRect{x, y, w, h})
	set_blend_none(ren)
}

// stroke_rect outlines a rectangle with thin alpha-blended lines.
stroke_rect :: proc(ren: ^sdl.Renderer, x, y, w, h: f32, color: Rgba) {
	set_blend_alpha(ren)
	set_rgba(ren, color)
	sdl.RenderDrawLineF(ren, x, y, x + w, y)
	sdl.RenderDrawLineF(ren, x + w, y, x + w, y + h)
	sdl.RenderDrawLineF(ren, x + w, y + h, x, y + h)
	sdl.RenderDrawLineF(ren, x, y + h, x, y)
	set_blend_none(ren)
}

// neon_line draws a glowing neon segment. thickness controls glow radius.
neon_line :: proc(ren: ^sdl.Renderer, a, b: Vec2, color: Rgba, thickness: f32) {
	set_blend_add(ren)
	ghost := color
	ghost.a = color.a * 0.25
	set_rgba(ren, ghost)
	draw_wire(ren, a, b, thickness * 1.5)

	set_blend_alpha(ren)
	core := color
	set_rgba(ren, core)
	draw_wire(ren, a, b, 1.0)

	set_blend_none(ren)
}

// draw_wire renders a segment as a box of given half-width.
draw_wire :: proc(ren: ^sdl.Renderer, a, b: Vec2, half_w: f32) {
	dir := b - a
	length := linalg.length(dir)
	if length < 0.0001 do return
	n := linalg.normalize(dir)
	perp := Vec2{-n.y, n.x} * half_w

	corners := [4]sdl.FPoint{
		{a.x + perp.x, a.y + perp.y},
		{b.x + perp.x, b.y + perp.y},
		{b.x - perp.x, b.y - perp.y},
		{a.x - perp.x, a.y - perp.y},
	}
	sdl.RenderDrawLinesF(ren, raw_data(corners[:]), 4)
	sdl.RenderDrawLineF(ren, corners[3].x, corners[3].y, corners[0].x, corners[0].y)
}

// neon_polygon draws a closed wireframe polygon with a glow pass.
neon_polygon :: proc(ren: ^sdl.Renderer, points: []Vec2, color: Rgba, thickness: f32) {
	if len(points) < 2 do return

	set_blend_add(ren)
	ghost := color
	ghost.a = color.a * 0.30
	set_rgba(ren, ghost)
	draw_poly_wire(ren, points, thickness * 1.6)

	set_blend_alpha(ren)
	core := color
	set_rgba(ren, core)
	draw_poly_wire(ren, points, 1.0)

	set_blend_none(ren)
}

draw_poly_wire :: proc(ren: ^sdl.Renderer, points: []Vec2, half_w: f32) {
	_ = half_w
	n := len(points)
	if n < 1 || n > 16 do return
	pts: [16]sdl.FPoint
	for i in 0 ..< n {
		pts[i] = sdl.FPoint{points[i].x, points[i].y}
	}
	if n >= 2 {
		sdl.RenderDrawLinesF(ren, raw_data(pts[:]), i32(n))
		sdl.RenderDrawLineF(ren, points[n - 1].x, points[n - 1].y, points[0].x, points[0].y)
	}
}

// fill_polygon rasterizes a filled polygon using an even-odd scanline fill.
// Fixed scratch buffer: no allocations on the hot path.
fill_polygon :: proc(ren: ^sdl.Renderer, points: []Vec2, color: Rgba) {
	n := len(points)
	if n < 3 || n > 16 do return

	min_y := points[0].y
	max_y := points[0].y
	for i in 1 ..< n {
		if points[i].y < min_y do min_y = points[i].y
		if points[i].y > max_y do max_y = points[i].y
	}

	set_blend_alpha(ren)
	set_rgba(ren, color)

	xs: [32]f32
	iy0 := int(math.floor(min_y))
	iy1 := int(math.ceil(max_y))
	for y := iy0; y <= iy1; y += 1 {
		scan := f32(y) + 0.5
		count := 0
		for i in 0 ..< n {
			j := (i + 1) % n
			p0 := points[i]
			p1 := points[j]
			if (p0.y <= scan && p1.y > scan) || (p1.y <= scan && p0.y > scan) {
				if p1.y != p0.y {
					t := (scan - p0.y) / (p1.y - p0.y)
					if count < len(xs) {
						xs[count] = p0.x + t * (p1.x - p0.x)
						count += 1
					}
				}
			}
		}
		// Insertion sort the intersections.
		for i in 1 ..< count {
			key := xs[i]
			j := i - 1
			for j >= 0 && xs[j] > key {
				xs[j + 1] = xs[j]
				j -= 1
			}
			xs[j + 1] = key
		}
		for idx := 0; idx + 1 < count; idx += 2 {
			sdl.RenderDrawLineF(ren, xs[idx], scan, xs[idx + 1], scan)
		}
	}
	set_blend_none(ren)
}

// neon_circle outlines a circle as a glowing closed polygon.
neon_circle :: proc(ren: ^sdl.Renderer, center: Vec2, radius: f32, color: Rgba, segments: int, thickness: f32) {
	seg := segments
	if seg < 3 do seg = 3
	if seg > 32 do seg = 32
	pts: [32]Vec2
	for i in 0 ..< seg {
		ang := (f32(i) / f32(seg)) * TAU
		pts[i] = center + Vec2{math.cos(ang), math.sin(ang)} * radius
	}
	neon_polygon(ren, pts[:seg], color, thickness)
}

// fill_circle draws a solid-additive approximate disc.
fill_circle :: proc(ren: ^sdl.Renderer, center: Vec2, radius: f32, color: Rgba) {
	pts: [12]Vec2
	for i in 0 ..< 12 {
		ang := (f32(i) / 12.0) * TAU
		pts[i] = center + Vec2{math.cos(ang), math.sin(ang)} * radius
	}
	fill_polygon(ren, pts[:], color)
}

// neon_fill_body draws a glowing filled vector body: layered translucent interior
// wash, an outward-blown dim aura picked up by the additive pass, and a crisp
// bright outline on top.
neon_fill_body :: proc(ren: ^sdl.Renderer, points: []Vec2, body, edge: Rgba, glow: f32) {
	n := len(points)
	if n < 3 || n > 16 do return

	// Interior wash: 3 cumulative translucent fills give a usable gradient.
	for k in 0 ..< 3 {
		f := body
		f.a = body.a * (0.22 + 0.26 * f32(k + 1))
		fill_polygon(ren, points, f)
	}

	// Aura: polygon blown outward from the centroid, drawn very dim.
	if glow > 0.0 {
		c := Vec2{}
		for p in points do c += p
		c /= f32(n)
		scale := 1.0 + glow
		aura: [16]Vec2
		for p, i in points do aura[i] = c + (p - c) * scale
		a := edge
		a.a = edge.a * 0.32
		neon_polygon(ren, aura[:n], a, 2.0)
	}

	// Crisp neon edge.
	neon_polygon(ren, points, edge, 1.4)
}
