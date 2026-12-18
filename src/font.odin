package main

import sdl "vendor:sdl2"

// Procedural 5x7 pixel font drawn as glowing blocks. No external font assets.
// Each glyph is stored as 7 rows of 5 bits (bit 4 = leftmost pixel).
// Adapted from ion-drift.

Glyph :: [7]u8

// Uppercase A-Z
FONT_AZ := [26]Glyph{
	{0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001}, // A
	{0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110}, // B
	{0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110}, // C
	{0b11110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11110}, // D
	{0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111}, // E
	{0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000}, // F
	{0b01110, 0b10000, 0b10000, 0b10111, 0b10001, 0b10001, 0b01111}, // G
	{0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001}, // H
	{0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b11111}, // I
	{0b00111, 0b00010, 0b00010, 0b00010, 0b00010, 0b10010, 0b01100}, // J
	{0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001}, // K
	{0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111}, // L
	{0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001}, // M
	{0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001}, // N
	{0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110}, // O
	{0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000}, // P
	{0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101}, // Q
	{0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001}, // R
	{0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110}, // S
	{0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100}, // T
	{0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110}, // U
	{0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100}, // V
	{0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b10101, 0b01010}, // W
	{0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001}, // X
	{0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100}, // Y
	{0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111}, // Z
}

// Digits 0-9
FONT_09 := [10]Glyph{
	{0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110}, // 0
	{0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110}, // 1
	{0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111}, // 2
	{0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110}, // 3
	{0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010}, // 4
	{0b11111, 0b10000, 0b10000, 0b11110, 0b00001, 0b00001, 0b11110}, // 5
	{0b01110, 0b10000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110}, // 6
	{0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000}, // 7
	{0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110}, // 8
	{0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110}, // 9
}

// Extra punctuation glyphs.
FONT_EXTRA := [15]Glyph{
	{0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000}, // 0 space
	{0b00000, 0b00000, 0b00000, 0b11111, 0b00000, 0b00000, 0b00000}, // 1 -
	{0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b01100, 0b01100}, // 2 .
	{0b00000, 0b00000, 0b00100, 0b00100, 0b00000, 0b00100, 0b00100}, // 3 :
	{0b00000, 0b00100, 0b00100, 0b00100, 0b00100, 0b00000, 0b00100}, // 4 !
	{0b00100, 0b01010, 0b00100, 0b00000, 0b00000, 0b00000, 0b00000}, // 5 '
	{0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00100, 0b01000}, // 6 ,
	{0b00000, 0b00100, 0b00010, 0b00001, 0b00010, 0b00100, 0b00000}, // 7 /
	{0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b00000, 0b00100}, // 8 ?
	{0b00000, 0b00100, 0b00100, 0b11111, 0b00100, 0b00100, 0b00000}, // 9 +
	{0b00000, 0b00000, 0b11111, 0b00000, 0b11111, 0b00000, 0b00000}, // 10 =
	{0b10000, 0b01000, 0b00100, 0b00010, 0b00100, 0b01000, 0b10000}, // 11 >
	{0b00001, 0b00010, 0b00100, 0b01000, 0b00100, 0b00010, 0b00001}, // 12 <
	{0b00000, 0b10101, 0b01110, 0b11111, 0b01110, 0b10101, 0b00000}, // 13 *
	{0b01010, 0b01010, 0b11111, 0b01010, 0b11111, 0b01010, 0b01010}, // 14 #
}

draw_text :: proc(ren: ^sdl.Renderer, text: string, x, y: f32, scale: f32, color: Rgba) {
	cursor := x
	for ch in text {
		g, ok := glyph_bitmap(ch)
		if !ok {
			cursor += 6 * scale
			continue
		}
		draw_glyph(ren, g, cursor, y, scale, color)
		cursor += 6 * scale
	}
}

// text_width computes rendered width for centering.
text_width :: proc(text: string, scale: f32) -> f32 {
	n := len(text)
	return f32(n) * 6 * scale
}

glyph_bitmap :: proc(ch: rune) -> (Glyph, bool) {
	u := u8(ch)
	if u >= 'A' && u <= 'Z' { return FONT_AZ[u - 'A'], true }
	if u >= '0' && u <= '9' { return FONT_09[u - '0'], true }
	switch ch {
	case ' ': return FONT_EXTRA[0], true
	case '-': return FONT_EXTRA[1], true
	case '.': return FONT_EXTRA[2], true
	case ':': return FONT_EXTRA[3], true
	case '!': return FONT_EXTRA[4], true
	case '\'': return FONT_EXTRA[5], true
	case ',': return FONT_EXTRA[6], true
	case '/': return FONT_EXTRA[7], true
	case '?': return FONT_EXTRA[8], true
	case '+': return FONT_EXTRA[9], true
	case '=': return FONT_EXTRA[10], true
	case '>': return FONT_EXTRA[11], true
	case '<': return FONT_EXTRA[12], true
	case '*': return FONT_EXTRA[13], true
	case '#': return FONT_EXTRA[14], true
	}
	return Glyph{}, false
}

draw_glyph :: proc(ren: ^sdl.Renderer, glyph: Glyph, x, y: f32, scale: f32, color: Rgba) {
	// Additive glow pass (slightly larger blocks).
	set_blend_add(ren)
	ghost := color
	ghost.a = color.a * 0.30
	set_rgba(ren, ghost)
	draw_glyph_px(ren, glyph, x, y, scale, scale + 1.0)

	// Crisp core pass.
	set_blend_alpha(ren)
	set_rgba(ren, color)
	draw_glyph_px(ren, glyph, x, y, scale, scale)
	set_blend_none(ren)
}

draw_glyph_px :: proc(ren: ^sdl.Renderer, glyph: Glyph, x, y: f32, scale: f32, size: f32) {
	for row: u32 = 0; row < 7; row += 1 {
		bits := glyph[row]
		for col: u32 = 0; col < 5; col += 1 {
			if bits & (u8(1) << (4 - col)) != 0 {
				px := x + f32(col) * scale
				py := y + f32(row) * scale
				sdl.RenderFillRectF(ren, &sdl.FRect{px, py, size, size})
			}
		}
	}
}
