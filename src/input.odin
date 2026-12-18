package main

import "core:math"
import sdl "vendor:sdl2"

// Four players share one keyboard, and up to four controllers map 1:1 onto
// the player slots (first controller -> P1, second -> P2, third -> P3, fourth
// -> P4; the next free slot when hot-plugged). Keyboard input stays active for
// every slot alongside gamepad input, so players can mix keyboard and
// controllers. Everything is polled state with per-step edge detection.

PlayerKeys :: struct {
	up, down, left, right, fire, fire_alt: sdl.Scancode,
}

KEYMAP := [PLAYER_COUNT]PlayerKeys{
	{up = .W, down = .S, left = .A, right = .D, fire = .SPACE, fire_alt = .LCTRL},
	{up = .UP, down = .DOWN, left = .LEFT, right = .RIGHT, fire = .RSHIFT, fire_alt = .RETURN},
	{up = .I, down = .K, left = .J, right = .L, fire = .O, fire_alt = .U},
	{up = .T, down = .G, left = .F, right = .H, fire = .Y, fire_alt = .V},
}

Input :: struct {
	held:    [256]bool,
	pressed: [256]bool,
	prev:    [256]bool,

	// One controller per player slot (nil when absent), with its SDL instance
	// id for hot-plug matching.
	pads:             [PLAYER_COUNT]^sdl.GameController,
	pad_ids:          [PLAYER_COUNT]sdl.JoystickID,
	pad_move:         [PLAYER_COUNT]Vec2,
	pad_aim:          [PLAYER_COUNT]Vec2,
	pad_move_prev:    [PLAYER_COUNT]bool,
	pad_move_pressed: [PLAYER_COUNT]bool,
	pad_fire:         [PLAYER_COUNT]bool,
	pad_fire_pressed: [PLAYER_COUNT]bool,
	pad_fire_prev:    [PLAYER_COUNT]bool,
	pad_start_pressed:[PLAYER_COUNT]bool,
	pad_start_prev:   [PLAYER_COUNT]bool,
}

input_init :: proc(inp: ^Input) {
	for i in 0 ..< PLAYER_COUNT {
		inp.pads[i] = nil
		inp.pad_ids[i] = -1
	}
	input_refresh_pads(inp)
}

input_destroy :: proc(inp: ^Input) {
	for i in 0 ..< PLAYER_COUNT {
		if inp.pads[i] != nil {
			sdl.GameControllerClose(inp.pads[i])
			inp.pads[i] = nil
			inp.pad_ids[i] = -1
		}
	}
}

// input_refresh_pads tracks controller hot-plugging: disconnected pads free
// their player slot, and newly connected pads are paired into the next free
// slot in order. Existing pairings never shuffle while their pad is attached.
input_refresh_pads :: proc(inp: ^Input) {
	for i in 0 ..< PLAYER_COUNT {
		if inp.pads[i] != nil && !sdl.GameControllerGetAttached(inp.pads[i]) {
			sdl.GameControllerClose(inp.pads[i])
			inp.pads[i] = nil
			inp.pad_ids[i] = -1
		}
	}
	n := int(sdl.NumJoysticks())
	for j in 0 ..< n {
		if !sdl.IsGameController(i32(j)) do continue
		id := sdl.JoystickGetDeviceInstanceID(i32(j))
		if id < 0 do continue
		paired := false
		for i in 0 ..< PLAYER_COUNT {
			if inp.pads[i] != nil && inp.pad_ids[i] == id {
				paired = true
				break
			}
		}
		if paired do continue
		slot := -1
		for i in 0 ..< PLAYER_COUNT {
			if inp.pads[i] == nil {
				slot = i
				break
			}
		}
		if slot < 0 do break
		pad := sdl.GameControllerOpen(i32(j))
		if pad != nil {
			inp.pads[slot] = pad
			inp.pad_ids[slot] = id
		}
	}
}

input_update :: proc(inp: ^Input) {
	input_refresh_pads(inp)

	ks := sdl.GetKeyboardStateAsSlice()
	for i in 0 ..< 256 {
		cur := ks[i] != 0
		inp.held[i] = cur
		inp.pressed[i] = cur && !inp.prev[i]
		inp.prev[i] = cur
	}

	for i in 0 ..< PLAYER_COUNT {
		pad := inp.pads[i]
		mv := Vec2{}
		aim := Vec2{}
		fire := false
		start := false
		if pad != nil {
			x := f32(sdl.GameControllerGetAxis(pad, .LEFTX)) / 32767.0
			y := f32(sdl.GameControllerGetAxis(pad, .LEFTY)) / 32767.0
			if math.abs(x) < 0.25 { x = 0 }
			if math.abs(y) < 0.25 { y = 0 }
			if sdl.GameControllerGetButton(pad, .DPAD_LEFT) == 1 { x = -1 }
			if sdl.GameControllerGetButton(pad, .DPAD_RIGHT) == 1 { x = 1 }
			if sdl.GameControllerGetButton(pad, .DPAD_UP) == 1 { y = -1 }
			if sdl.GameControllerGetButton(pad, .DPAD_DOWN) == 1 { y = 1 }
			l := math.sqrt(x * x + y * y)
			if l > 1 {
				x /= l
				y /= l
			}
			mv = Vec2{x, y}
			ax := f32(sdl.GameControllerGetAxis(pad, .RIGHTX)) / 32767.0
			ay := f32(sdl.GameControllerGetAxis(pad, .RIGHTY)) / 32767.0
			if math.abs(ax) < 0.25 { ax = 0 }
			if math.abs(ay) < 0.25 { ay = 0 }
			al := math.sqrt(ax * ax + ay * ay)
			if al > 1 {
				ax /= al
				ay /= al
			}
			aim = Vec2{ax, ay}
			fire = sdl.GameControllerGetButton(pad, .A) == 1 ||
			       sdl.GameControllerGetButton(pad, .X) == 1 ||
			       sdl.GameControllerGetButton(pad, .RIGHTSHOULDER) == 1
			if f32(sdl.GameControllerGetAxis(pad, .TRIGGERRIGHT)) / 32767.0 > 0.4 {
				fire = true
			}
			start = sdl.GameControllerGetButton(pad, .START) == 1
		}
		inp.pad_move[i] = mv
		inp.pad_aim[i] = aim
		mv_on := mv.x != 0 || mv.y != 0
		inp.pad_move_pressed[i] = mv_on && !inp.pad_move_prev[i]
		inp.pad_move_prev[i] = mv_on
		inp.pad_fire[i] = fire
		inp.pad_fire_pressed[i] = fire && !inp.pad_fire_prev[i]
		inp.pad_fire_prev[i] = fire
		inp.pad_start_pressed[i] = start && !inp.pad_start_prev[i]
		inp.pad_start_prev[i] = start
	}
}

// pad_start_pressed reports a controller Start edge on any paired pad.
pad_start_pressed :: proc(inp: ^Input) -> bool {
	for i in 0 ..< PLAYER_COUNT {
		if inp.pad_start_pressed[i] do return true
	}
	return false
}

key_held :: proc(inp: ^Input, sc: sdl.Scancode) -> bool {
	return inp.held[int(sc)]
}

key_pressed :: proc(inp: ^Input, sc: sdl.Scancode) -> bool {
	return inp.pressed[int(sc)]
}

// player_move returns the combined keyboard + gamepad movement vector for a
// player slot, length-clamped to 1.
player_move :: proc(inp: ^Input, idx: int) -> Vec2 {
	km := KEYMAP[idx]
	x: f32 = 0
	y: f32 = 0
	if key_held(inp, km.left) { x -= 1 }
	if key_held(inp, km.right) { x += 1 }
	if key_held(inp, km.up) { y -= 1 }
	if key_held(inp, km.down) { y += 1 }
	mv := Vec2{x, y}
	if inp.pad_move[idx].x != 0 || inp.pad_move[idx].y != 0 {
		mv = inp.pad_move[idx]
	}
	l := math.sqrt(mv.x * mv.x + mv.y * mv.y)
	if l > 1 {
		mv.x /= l
		mv.y /= l
	}
	return mv
}

// player_move_x returns only the horizontal movement axis (used in Pang bonus
// rounds where players slide along the bottom line).
player_move_x :: proc(inp: ^Input, idx: int) -> f32 {
	km := KEYMAP[idx]
	x: f32 = 0
	if key_held(inp, km.left) { x -= 1 }
	if key_held(inp, km.right) { x += 1 }
	if inp.pad_move[idx].x != 0 do x = inp.pad_move[idx].x
	if x < -1 do x = -1
	if x > 1 do x = 1
	return x
}

// player_aim returns the Pang-round firing direction. The right stick aims
// freely on a gamepad; keyboard players aim straight up, or 45 degrees left /
// right while holding that direction (hold up to move sideways and shoot
// straight up).
player_aim :: proc(inp: ^Input, idx: int) -> Vec2 {
	a := inp.pad_aim[idx]
	l := math.sqrt(a.x * a.x + a.y * a.y)
	if l > 0.001 {
		return Vec2{a.x / l, a.y / l}
	}
	km := KEYMAP[idx]
	if key_held(inp, km.up) do return Vec2{0, -1}
	left := key_held(inp, km.left)
	right := key_held(inp, km.right)
	if left && !right do return Vec2{-0.70710678, -0.70710678}
	if right && !left do return Vec2{0.70710678, -0.70710678}
	return Vec2{0, -1}
}

player_fire_held :: proc(inp: ^Input, idx: int) -> bool {
	km := KEYMAP[idx]
	return key_held(inp, km.fire) || key_held(inp, km.fire_alt) || inp.pad_fire[idx]
}

player_fire_pressed :: proc(inp: ^Input, idx: int) -> bool {
	km := KEYMAP[idx]
	return key_pressed(inp, km.fire) || key_pressed(inp, km.fire_alt) || inp.pad_fire_pressed[idx]
}
