package main

import "core:math"
import "core:math/linalg"
import "core:math/rand"

Vec2 :: linalg.Vector2f32

TAU :: 6.283185307179586

CANVAS_W :: 1280
CANVAS_H :: 720
PLAYER_COUNT :: 4
FINAL_WAVE :: 10

Mode :: enum u8 {
	Classic,
	Endless,
}
MODE_COUNT :: 2
MODE_NAMES := [MODE_COUNT]string{"CLASSIC", "ENDLESS"}
MODE_TAGLINES := [MODE_COUNT]string{
	"10 WAVES - BEAT THE MAINFRAME CORE",
	"NO WAVE CAP - SURVIVE THE ESCALATION",
}

Rgba :: struct {
	r, g, b, a: f32,
}

rgba :: proc(r, g, b, a: f32) -> Rgba {
	return Rgba{r, g, b, a}
}

Cyan    := Rgba{0.35, 0.95, 1.0, 1.0}
Magenta := Rgba{1.0, 0.38, 0.92, 1.0}
Green   := Rgba{0.45, 1.0, 0.58, 1.0}
Red     := Rgba{1.0, 0.24, 0.20, 1.0}
Orange  := Rgba{1.0, 0.62, 0.12, 1.0}
Yellow  := Rgba{1.0, 0.88, 0.35, 1.0}
White   := Rgba{1.0, 1.0, 1.0, 1.0}

HudLabel := Rgba{0.60, 0.74, 0.92, 0.95}
HudDim   := Rgba{0.36, 0.45, 0.62, 0.80}

lerp :: proc "contextless" (a, b, t: f32) -> f32 {
	return a + (b - a) * t
}

clamp01 :: proc "contextless" (x: f32) -> f32 {
	return math.clamp(x, 0.0, 1.0)
}

vlen2 :: proc "contextless" (v: Vec2) -> f32 {
	return v.x * v.x + v.y * v.y
}

// rotate rotates a vector counter-clockwise on screen (y-down) by ang radians.
rotate :: proc "contextless" (p: Vec2, ang: f32) -> Vec2 {
	c := math.cos(ang)
	s := math.sin(ang)
	return Vec2{p.x * c - p.y * s, p.x * s + p.y * c}
}

rand_range :: proc(lo, hi: f32) -> f32 {
	return lo + (hi - lo) * rand.float32()
}

// rand_int returns a uniformly random int in [lo, hi).
rand_int :: proc(lo, hi: int) -> int {
	if hi <= lo { return lo }
	return lo + int(rand.uint64() % u64(hi - lo))
}

// hash01 maps an integer to a deterministic pseudo-random float in [0, 1).
// Used for static decoration (rack LED phases) so the layout never changes.
hash01 :: proc(n: u32) -> f32 {
	x := u64(n) * 2654435761 + 12345
	x = (x ~ (x >> 15)) * 2246822519
	x = (x ~ (x >> 13)) * 3266489917
	x = x ~ (x >> 16)
	return f32(x & 0xFFFFFF) / f32(0xFFFFFF)
}

// format_score writes `value` as exactly `digits` zero-padded decimal characters
// into buf and returns the resulting string slice.
format_score :: proc(buf: []u8, value: int, digits: int) -> string {
	v := value
	for i in 0 ..< digits {
		buf[digits - 1 - i] = u8('0' + (v % 10))
		v /= 10
	}
	return string(buf[:digits])
}

// format_wave_label writes `prefix` + "NN/10" for the HUD and wave banners.
format_wave_label :: proc(buf: []u8, prefix: string, wave: int) -> string {
	return format_wave_label_mode(buf, prefix, wave, false)
}

// format_wave_label_mode writes the classic "NN/10" label, or a plain
// zero-padded wave number for endless runs (3 digits from wave 100 on).
format_wave_label_mode :: proc(buf: []u8, prefix: string, wave: int, endless: bool) -> string {
	i := 0
	for k in 0 ..< len(prefix) {
		buf[i] = prefix[k]
		i += 1
	}
	w := wave
	if w < 0 do w = 0
	if endless {
		digits := 2
		if w >= 100 do digits = 3
		if w >= 1000 do digits = 4
		for d in 0 ..< digits {
			buf[i + digits - 1 - d] = u8('0' + (w % 10))
			w /= 10
		}
		i += digits
		return string(buf[:i])
	}
	buf[i] = u8('0' + (w / 10) % 10)
	buf[i + 1] = u8('0' + w % 10)
	i += 2
	buf[i] = '/'
	i += 1
	f := FINAL_WAVE
	buf[i] = u8('0' + (f / 10) % 10)
	buf[i + 1] = u8('0' + f % 10)
	i += 2
	return string(buf[:i])
}

// format_labeled_number writes `prefix` followed by a zero-padded number.
format_labeled_number :: proc(buf: []u8, prefix: string, value: int, digits: int) -> string {
	i := 0
	for k in 0 ..< len(prefix) {
		buf[i] = prefix[k]
		i += 1
	}
	v := value
	for d in 0 ..< digits {
		buf[i + digits - 1 - d] = u8('0' + (v % 10))
		v /= 10
	}
	i += digits
	return string(buf[:i])
}
