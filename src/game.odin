package main

import "core:fmt"
import "core:math"
import "core:math/rand"
import "core:time"
import sdl "vendor:sdl2"

MAX_BOTS :: 192
MAX_BULLETS :: 256
PLAYER_SPEED :: 300.0
BULLET_SPEED :: 1050.0
ENEMY_BULLET_SPEED :: 320.0
FIRE_COOLDOWN :: 0.16
SPAWN_TIME :: 0.40

BOSS_MAX_HP :: 120
BOSS_CORE_RADIUS :: f32(42.0)
BOSS_POD_RADIUS :: f32(19.0)
BOSS_POD_ORBIT :: f32(118.0)
BOSS_SCORE :: 1500
BOSS_POD_SCORE :: 25

PANG_PLAYER_Y :: f32(ARENA_BOTTOM - 46)
PANG_PLAYER_SPEED :: 340.0
MAX_PANG_BALLS :: 64

State :: enum {
	Splash,
	Intro,
	Title,
	Playing,
	Paused,
	GameOver,
	Victory,
}

BotKind :: enum u8 {
	Grunt,
	Zipper,
	Brute,
	Spitter,
}

Player :: struct {
	joined:    bool,
	in_run:    bool,
	idx:       int,
	pos:       Vec2,
	facing:    Vec2,
	move_dir:  Vec2,
	hp:        int,
	max_hp:    int,
	downed:    bool,
	invuln:    f32,
	fire_cd:   f32,
	muzzle:    f32,
	walk:      f32,
	move_amt:  f32,
	hit_flash: f32,
	kills:     int,
	score:     int,
	saves:     int,
}

Bot :: struct {
	active:    bool,
	kind:      BotKind,
	pos:       Vec2,
	angle:     f32,
	radius:    f32,
	hp:        int,
	max_hp:    int,
	speed:     f32,
	spawn_t:   f32,
	fire_cd:   f32,
	stun:      f32,
	hit_flash: f32,
	phase:     f32,
	score:     int,
	color:     Rgba,
}

Bullet :: struct {
	active: bool,
	pos:    Vec2,
	dir:    Vec2,
	speed:  f32,
	life:   f32,
	owner:  int,
	color:  Rgba,
	damage: int,
}

PangBall :: struct {
	active:    bool,
	pos:       Vec2,
	vel:       Vec2,
	radius:    f32,
	tier:      int,
	hp:        int,
	hit_flash: f32,
	spawn_t:   f32,
	spin:      f32,
	color:     Rgba,
}

BossPod :: struct {
	active:    bool,
	pos:       Vec2,
	hp:        int,
	max_hp:    int,
	hit_flash: f32,
}

Boss :: struct {
	active:      bool,
	pos:         Vec2,
	hp:          int,
	max_hp:      int,
	phase:       int,
	spin:        f32,
	spawn_t:     f32,
	phase_flash: f32,
	hit_flash:   f32,
	pod_count:   int,
	pods:        [4]BossPod,
	volley_t:    f32,
	ring_t:      f32,
	add_t:       f32,
	spiral_t:    f32,
	spiral_ang:  f32,
}

Game :: struct {
	renderer: ^sdl.Renderer,
	window:   ^sdl.Window,
	width:    f32,
	height:   f32,
	state:    State,
	running:  bool,
	fullscreen: bool,

	dt:      f32,
	time:    f32,
	elapsed: f64,

	input:     Input,
	arena:     Arena,
	particles: ParticleSystem,
	floaters:  FloaterSystem,
	shocks:    ShockSystem,

	players:    [PLAYER_COUNT]Player,
	bots:       [MAX_BOTS]Bot,
	bullets:    [MAX_BULLETS]Bullet,
	pang_balls: [MAX_PANG_BALLS]PangBall,
	pang_active: bool,
	boss:       Boss,

	wave:        int,
	wave_budget: int,
	spawn_timer: f32,
	intermission: f32,
	wave_banner_t: f32,

	combo:       int,
	combo_timer: f32,
	score:       int,
	best:        int,

	scores:       ScoreTable,
	scores_file:  string,
	name_buf:     [NAME_MAX]u8,
	name_len:     int,
	run_completed: bool,
	run_players:   int,
	mvp_idx:       int,
	mode:          Mode,

	shake:   f32,
	shake_t: f32,
	hurt_t:  f32,

	join_countdown: f32,
	gameover_t:     f32,

	// Title-screen cheat codes (typed on the title only; each applies to the
	// next run once, then clears).
	cheat_buf:      [8]u8,
	cheat_len:      int,
	cheat_flash:    f32,
	pending_boss:   bool,
	pending_strong: bool,
	strong_run:     bool,
	cheat_run:      bool,

	// Splash and intro screen state.
	cover_tex:    ^sdl.Texture,
	cover_w:      int,
	cover_h:      int,
	splash_t:     f32,
	intro_screen: int,
	intro_t:      f32,
}

game_init :: proc(game: ^Game) {
	rand.reset_u64(u64(sdl.GetPerformanceCounter()) ~ (u64(sdl.GetTicks()) << 20) + 0x9E3779B97F4A7C15)
	arena_init(&game.arena)
	particle_init(&game.particles)
	input_init(&game.input)
	audio_init()
	game.mvp_idx = -1
	game.mode = .Classic
	for i in 0 ..< PLAYER_COUNT {
		game.players[i].idx = i
		game.players[i].max_hp = 3
		game.players[i].facing = Vec2{0, -1}
		game.players[i].move_dir = Vec2{0, -1}
	}
	game.scores_file = score_default_path()
	when AUTOTEST {
		game.scores_file = "/tmp/ai_bash_autotest_scores.txt"
	}
	load_scores(&game.scores, game.scores_file)
	seeded := false
	for m in 0 ..< MODE_COUNT {
		if game.scores.counts[m] == 0 {
			seed_default_scores(&game.scores, Mode(m))
			seeded = true
		}
	}
	if seeded do _ = save_scores(&game.scores, game.scores_file)
	refresh_best(game)
	when !AUTOTEST {
		load_cover_art(game)
	}
}

game_destroy :: proc(game: ^Game) {
	if game.cover_tex != nil {
		sdl.DestroyTexture(game.cover_tex)
		game.cover_tex = nil
	}
	input_destroy(&game.input)
	audio_quit()
	arena_destroy(&game.arena)
	particle_destroy(&game.particles)
}

toggle_fullscreen :: proc(game: ^Game) {
	game.fullscreen = !game.fullscreen
	if game.fullscreen {
		sdl.SetWindowFullscreen(game.window, sdl.WINDOW_FULLSCREEN_DESKTOP)
	} else {
		sdl.SetWindowFullscreen(game.window, sdl.WindowFlags{})
	}
}

joined_count :: proc(game: ^Game) -> int {
	n := 0
	for i in 0 ..< PLAYER_COUNT {
		if game.players[i].joined do n += 1
	}
	return n
}

warp_grid :: proc(game: ^Game, pos: Vec2, color: Rgba, radius, strength, dur: f32) {
	arena_spawn_warp(&game.arena, pos, color, radius, strength, dur)
}

refresh_best :: proc(game: ^Game) {
	m := int(game.mode)
	game.best = 0
	if m >= 0 && m < MODE_COUNT && game.scores.counts[m] > 0 {
		game.best = game.scores.entries[m][0].score
	}
}

reset_to_title :: proc(game: ^Game) {
	game.state = .Title
	game.join_countdown = 0
	game.combo = 0
	game.score = 0
	game.hurt_t = 0
	game.shake_t = 0
	game.name_len = 0
	game.run_completed = false
	game.run_players = 0
	game.mvp_idx = -1
	game.cheat_len = 0
	game.strong_run = false
	game.cheat_run = false
	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		p.joined = false
		p.in_run = false
		p.downed = false
		p.hp = 0
		p.score = 0
		p.kills = 0
		p.saves = 0
	}
	for i in 0 ..< MAX_BOTS {
		game.bots[i].active = false
	}
	for i in 0 ..< MAX_BULLETS {
		game.bullets[i].active = false
	}
	game.pang_active = false
	for i in 0 ..< MAX_PANG_BALLS {
		game.pang_balls[i].active = false
	}
	game.boss = {}
	clear(&game.arena.warps)
	game.shocks = {}
	refresh_best(game)
}

start_run :: proc(game: ^Game) {
	game.state = .Playing
	game.join_countdown = 0
	game.wave = 0
	game.strong_run = game.pending_strong
	game.cheat_run = game.pending_boss || game.pending_strong
	game.pending_strong = false
	if game.pending_boss {
		// Start straight at the Mainframe Core fight; next_wave still bumps
		// the wave counter and spawns the boss.
		game.pending_boss = false
		game.wave = FINAL_WAVE - 1
	}
	game.score = 0
	refresh_best(game)
	game.combo = 0
	game.combo_timer = 0
	game.hurt_t = 0
	game.shake = 0
	game.shake_t = 0
	game.name_len = 0
	game.run_completed = false
	game.run_players = 0
	game.mvp_idx = -1

	for i in 0 ..< MAX_BOTS { game.bots[i].active = false }
	for i in 0 ..< MAX_BULLETS { game.bullets[i].active = false }
	for i in 0 ..< MAX_PANG_BALLS { game.pang_balls[i].active = false }
	game.pang_active = false
	game.boss = {}
	clear(&game.arena.warps)
	game.shocks = {}

	count := 0
	for i in 0 ..< PLAYER_COUNT {
		if game.players[i].joined do count += 1
	}
	spacing: f32 = 120
	start_x := 640 - f32(count - 1) * spacing * 0.5
	k := 0
	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		p.in_run = p.joined
		p.kills = 0
		p.score = 0
		p.saves = 0
		p.downed = false
		p.hp = 0
		if p.joined {
			p.pos = Vec2{start_x + f32(k) * spacing, 528}
			k += 1
			p.facing = Vec2{0, -1}
			p.move_dir = Vec2{0, -1}
			p.hp = p.max_hp
			p.invuln = 1.6
			p.fire_cd = 0
			p.muzzle = 0
			p.walk = 0
			p.move_amt = 0
			p.hit_flash = 0
			burst(&game.particles, p.pos, 18, 40, 180, PLAYER_COLORS[i], PLAYER_COLORS[i], 0.3, 0.7, 1, 3.0)
			ring_burst(&game.particles, p.pos, 14, 180, PLAYER_COLORS[i], PLAYER_COLORS[i], 0.45, 2.0)
		}
	}
	next_wave(game)
	sfx(.Start, 0.0, 0.6)
}

// threat_scale softens the wave pressure for smaller teams. 4 players is the
// baseline; fewer players get a proportional reduction in enemies/tempo.
threat_scale :: proc(players: int) -> f32 {
	p := players
	if p < 1 do p = 1
	if p > PLAYER_COUNT do p = PLAYER_COUNT
	switch p {
	case 1: return 0.50
	case 2: return 0.70
	case 3: return 0.80
	case: return 1.00
	}
}

is_boss_wave :: proc(game: ^Game, wave: int) -> bool {
	if game.mode == .Endless {
		return wave > 0 && wave % FINAL_WAVE == 0
	}
	return wave == FINAL_WAVE
}

// is_pang_wave marks the Endless bonus round right after every 10th wave
// (waves 11, 21, 31, ...): a Pang-style orb-splitting round.
is_pang_wave :: proc(game: ^Game, wave: int) -> bool {
	return game.mode == .Endless && wave > FINAL_WAVE && wave % FINAL_WAVE == 1
}

wave_base_budget :: proc(game: ^Game, wave: int) -> int {
	if game.mode == .Endless {
		return 16 + wave * 3
	}
	return 16 + wave * 4
}

wave_budget_for :: proc(game: ^Game, wave: int) -> int {
	base := f32(wave_base_budget(game, wave)) * threat_scale(count_run_players(game))
	if base < 1.0 do base = 1.0
	return int(math.ceil(base))
}

spawn_interval :: proc(game: ^Game, wave: int) -> f32 {
	base: f32
	if game.mode == .Endless {
		base = math.max(0.12, 0.32 - f32(wave - 1) * 0.008)
	} else {
		base = math.max(0.14, 0.32 - f32(wave - 1) * 0.012)
	}
	return base / threat_scale(count_run_players(game))
}

spawn_batch_size :: proc(game: ^Game, wave: int) -> int {
	if game.mode == .Endless {
		return math.min(3, 1 + wave / 8)
	}
	return math.min(3, 1 + wave / 6)
}

alive_cap_for :: proc(game: ^Game, wave: int) -> int {
	base := math.min(42, 24 + wave * 2)
	cap := f32(base) * threat_scale(count_run_players(game))
	if cap < 4.0 do cap = 4.0
	return int(math.ceil(cap))
}

enemy_speed_scale :: proc(game: ^Game, wave: int) -> f32 {
	if game.mode == .Endless {
		return 1.0 + f32(math.min(max(wave - 1, 0), 14)) * 0.022
	}
	return 1.0 + f32(math.min(max(wave - 1, 0), 12)) * 0.03
}

brute_hp_for :: proc(game: ^Game, wave: int) -> int {
	if game.mode == .Endless {
		return 5 + wave / 6
	}
	return 5 + wave / 5
}

spitter_hp_for :: proc(game: ^Game, wave: int) -> int {
	if game.mode == .Endless {
		return 2 + wave / 10
	}
	return 2 + wave / 8
}

boss_max_hp_for :: proc(game: ^Game) -> int {
	cycle := 0
	if game.wave >= FINAL_WAVE do cycle = game.wave / FINAL_WAVE - 1
	if cycle < 0 do cycle = 0
	cycle_scale := f32(1.0) + f32(cycle) * 0.20
	hp := f32(BOSS_MAX_HP) * threat_scale(count_run_players(game)) * cycle_scale
	if hp < 1.0 do hp = 1.0
	return int(math.ceil(hp))
}

next_wave :: proc(game: ^Game) {
	was_pang := game.pang_active
	game.wave += 1
	game.wave_budget = wave_budget_for(game, game.wave)
	game.spawn_timer = 0
	game.intermission = 1.5
	game.wave_banner_t = 2.0
	if is_boss_wave(game, game.wave) {
		// Boss waves (wave 10 in Classic, every 10th wave in Endless) have no
		// regular budget; the boss itself summons adds during phases 2 and 3.
		game.wave_budget = 0
		spawn_boss(game)
	} else if is_pang_wave(game, game.wave) {
		game.wave_budget = 0
		spawn_pang_round(game)
	} else {
		game.pang_active = false
		for i in 0 ..< MAX_PANG_BALLS {
			game.pang_balls[i].active = false
		}
		if was_pang {
			for i in 0 ..< PLAYER_COUNT {
				p := &game.players[i]
				if !p.in_run do continue
				p.pos.y = 528
				p.pos.x = math.clamp(p.pos.x, f32(ARENA_LEFT + 20), f32(ARENA_RIGHT - 20))
				p.facing = Vec2{0, -1}
			}
		}
	}
	sfx(.Wave, 0.0, 0.5)
}

wave_clear :: proc(game: ^Game) {
	was_pang := is_pang_wave(game, game.wave)
	bonus := game.wave * 50
	if was_pang do bonus += 500
	game.score += bonus
	sfx(.WaveClear, 0.0, 0.45)

	alive_any := false
	downed_count := 0
	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		if !p.in_run do continue
		if p.downed {
			downed_count += 1
		} else {
			alive_any = true
		}
	}
	// Credit a save to every player still standing when a teammate goes down
	// over the course of the wave.
	if downed_count > 0 && alive_any {
		for i in 0 ..< PLAYER_COUNT {
			p := &game.players[i]
			if p.in_run && !p.downed {
				p.saves += 1
			}
		}
	}
	if alive_any {
		for i in 0 ..< PLAYER_COUNT {
			p := &game.players[i]
			if p.in_run && p.downed {
				p.downed = false
				p.hp = 2
				p.invuln = 2.2
				p.pos = Vec2{640, 528}
				burst(&game.particles, p.pos, 26, 60, 220, PLAYER_COLORS[i], White, 0.3, 0.8, 1, 3.0)
				ring_burst(&game.particles, p.pos, 16, 240, PLAYER_COLORS[i], PLAYER_COLORS[i], 0.5, 2.0)
				floater_spawn(&game.floaters, p.pos - Vec2{0, 30}, "REBOOTED", PLAYER_COLORS[i], 1.4)
				sfx(.Join, 0.0, 0.5)
			}
		}
	}

	if was_pang {
		for i in 0 ..< PLAYER_COUNT {
			p := &game.players[i]
			if !p.in_run || p.downed do continue
			if p.hp < p.max_hp {
				p.hp += 1
				if p.invuln < 1.0 do p.invuln = 1.0
				floater_spawn(&game.floaters, p.pos - Vec2{0, 44}, "BONUS LIFE", Green, 1.4)
				sfx(.Combo, 0.0, 0.4)
			}
		}
	}

	fbuf: [40]u8
	label := "WAVE CLEAR"
	if was_pang do label = "PANG BONUS"
	msg := fmt.bprintf(fbuf[:], "%s  +%d", label, bonus)
	floater_spawn(&game.floaters, Vec2{640, 260}, msg, Yellow, 2.0)
	if game.mode != .Endless && game.wave >= FINAL_WAVE {
		enter_victory(game)
		return
	}
	next_wave(game)
}

count_run_players :: proc(game: ^Game) -> int {
	n := 0
	for i in 0 ..< PLAYER_COUNT {
		if game.players[i].in_run do n += 1
	}
	if n < 1 do n = 1
	return n
}

mvp_rating :: proc(p: ^Player) -> int {
	// Score and kills reward combat output; saves are weighted heavily since a
	// teammate only goes down under real pressure.
	return p.score + p.kills * 100 + p.saves * 500
}

// compute_mvp picks the most valuable player for 2+ player runs. Solo runs and
// runs with no stats leave mvp_idx at -1 so no MVP panel is shown.
compute_mvp :: proc(game: ^Game) {
	game.mvp_idx = -1
	if game.run_players < 2 do return
	best := -1
	best_rating := -1
	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		if !p.in_run do continue
		r := mvp_rating(p)
		if r > best_rating {
			best_rating = r
			best = i
		}
	}
	game.mvp_idx = best
}

enter_gameover :: proc(game: ^Game) {
	game.state = .GameOver
	game.gameover_t = 0
	game.combo = 0
	game.run_completed = false
	game.run_players = count_run_players(game)
	compute_mvp(game)
	game.name_len = 0
	if !game.cheat_run && game.score > game.best {
		game.best = game.score
	}
	sfx(.GameOver, 0.0, 0.7)
}

enter_victory :: proc(game: ^Game) {
	game.state = .Victory
	game.gameover_t = 0
	game.combo = 0
	game.run_completed = true
	game.run_players = count_run_players(game)
	compute_mvp(game)
	game.name_len = 0
	if !game.cheat_run && game.score > game.best {
		game.best = game.score
	}
	sfx(.Wave, 0.0, 0.8)
	sfx(.BigPop, 0.1, 0.7)
}

name_append_char :: proc(game: ^Game, c: u8) {
	if game.name_len >= NAME_MAX do return
	u := score_sanitize_char(c)
	if u == 0 do return
	if u == ' ' && game.name_len == 0 do return
	game.name_buf[game.name_len] = u
	game.name_len += 1
}

// submit_score stores the finished run on the high score board (name trimmed,
// defaulting to TEAM/SOLO when left blank) and writes the board to disk.
submit_score :: proc(game: ^Game) {
	if game.cheat_run do return
	start := 0
	end := game.name_len
	for start < end && game.name_buf[start] == ' ' do start += 1
	for end > start && game.name_buf[end - 1] == ' ' do end -= 1

	e := ScoreEntry{}
	if end > start {
		n := end - start
		if n > NAME_MAX do n = NAME_MAX
		for i in 0 ..< n {
			e.name[i] = game.name_buf[start + i]
		}
		e.name_len = n
	} else {
		def := "TEAM"
		if game.run_players <= 1 do def = "SOLO"
		for i in 0 ..< len(def) {
			e.name[i] = def[i]
		}
		e.name_len = len(def)
	}
	e.score = game.score
	e.wave = game.wave
	e.completed = game.run_completed
	e.players = game.run_players
	if e.players < 1 do e.players = 1
	e.mode = game.mode
	add_score(&game.scores, e)
	save_scores(&game.scores, game.scores_file)
	refresh_best(game)
}

update :: proc(game: ^Game, dt: f32) {
	game.dt = dt
	game.time += dt
	particle_update(&game.particles, dt)
	floater_update(&game.floaters, dt)
	arena_update(&game.arena, dt)
	shock_update(&game.shocks, dt)

	if key_pressed(&game.input, .F11) {
		toggle_fullscreen(game)
	}
	if game.cheat_flash > 0 do game.cheat_flash -= dt

	switch game.state {
	case .Splash:
		update_splash(game, dt)
	case .Intro:
		update_intro(game, dt)
	case .Title:
		update_title(game, dt)
	case .Playing:
		update_playing(game, dt)
	case .Paused:
		update_paused(game, dt)
	case .GameOver:
		update_end_screen(game, dt)
	case .Victory:
		update_end_screen(game, dt)
	}
}

// update_cheats watches for the title-screen words "BOSS" and "STRONG". It
// returns true when the 'O' key was consumed as part of a cheat word so P3's
// keyboard join does not fire ("STRONG" contains O). P4's join key (Y) does
// not collide with either cheat word.
update_cheats :: proc(game: ^Game) -> bool {
	consumed_o := false
	for i in 0 ..< 26 {
		sc := sdl.Scancode(int(sdl.Scancode.A) + i)
		if !key_pressed(&game.input, sc) do continue
		ch := u8('A' + i)
		if game.cheat_len >= len(game.cheat_buf) {
			game.cheat_len = 0
		}
		game.cheat_buf[game.cheat_len] = ch
		game.cheat_len += 1
		word := string(game.cheat_buf[:game.cheat_len])
		boss_possible := word == "B" || word == "BO" || word == "BOS"
		strong_possible := word == "S" || word == "ST" || word == "STR" || word == "STRO" || word == "STRON"
		if word == "BOSS" {
			game.pending_boss = true
			game.cheat_flash = 0.6
			game.cheat_len = 0
			sfx(.Combo, 0.0, 0.55)
		} else if word == "STRONG" {
			game.pending_strong = true
			game.cheat_flash = 0.6
			game.cheat_len = 0
			sfx(.Combo, 0.0, 0.55)
		} else if !boss_possible && !strong_possible {
			// Keep a fresh starting letter so mistyped prefixes don't wedge.
			if ch == 'B' || ch == 'S' {
				game.cheat_buf[0] = ch
				game.cheat_len = 1
			} else {
				game.cheat_len = 0
			}
		} else if ch == 'O' && strong_possible {
			consumed_o = true
		}
	}
	return consumed_o
}

update_title :: proc(game: ^Game, dt: f32) {
	cheat_used_o := update_cheats(game)
	if key_pressed(&game.input, .M) && joined_count(game) == 0 {
		game.mode = Mode((int(game.mode) + 1) % MODE_COUNT)
		refresh_best(game)
		sfx(.Join, 0.0, 0.35)
	}
	if key_pressed(&game.input, .I) {
		start_intro(game)
		return
	}
	for i in 0 ..< PLAYER_COUNT {
		if i == 2 && cheat_used_o do continue
		if player_fire_pressed(&game.input, i) {
			p := &game.players[i]
			if !p.joined {
				p.joined = true
				p.idx = i
				sfx(.Join, f32(i - 1) * 0.3, 0.5)
				if game.join_countdown <= 0 {
					game.join_countdown = 3.0
				} else {
					game.join_countdown = math.min(game.join_countdown + 1.0, 4.0)
				}
			}
		}
	}

	if key_pressed(&game.input, .ESCAPE) {
		game.running = false
		return
	}

	if joined_count(game) > 0 {
		game.join_countdown -= dt
		if game.join_countdown <= 0 {
			start_run(game)
		}
	}
}

update_playing :: proc(game: ^Game, dt: f32) {
	if key_pressed(&game.input, .ESCAPE) || key_pressed(&game.input, .P) || pad_start_pressed(&game.input) {
		game.state = .Paused
		sfx(.Join, 0.0, 0.35)
		return
	}

	if game.wave_banner_t > 0 do game.wave_banner_t -= dt
	if game.hurt_t > 0 do game.hurt_t -= dt
	if game.shake_t > 0 do game.shake_t -= dt

	if game.combo_timer > 0 {
		game.combo_timer -= dt
		if game.combo_timer <= 0 do game.combo = 0
	}

	update_players(game, dt)
	update_bots(game, dt)
	update_pang(game, dt)
	update_boss(game, dt)
	update_bullets(game, dt)
	collide_players(game)
	check_gameover(game)
	if game.state != .Playing do return

	// --- Wave flow ---
	alive_count := 0
	for i in 0 ..< MAX_BOTS {
		if game.bots[i].active do alive_count += 1
	}

	if game.intermission > 0 {
		game.intermission -= dt
	} else if game.wave_budget > 0 {
		game.spawn_timer -= dt
		if game.spawn_timer <= 0 {
			cap := alive_cap_for(game, game.wave)
			edge := rand_int(0, 4)
			batch := spawn_batch_size(game, game.wave)
			for _ in 0 ..< batch {
				if game.wave_budget <= 0 || alive_count >= cap do break
				if !spawn_bot(game, edge) do break
				game.wave_budget -= 1
				alive_count += 1
			}
			game.spawn_timer = spawn_interval(game, game.wave)
		}
	}

	if game.wave_budget == 0 && game.intermission <= 0 && !game.boss.active {
		// Recount after any spawn this step so the last bot isn't skipped.
		left := 0
		if game.pang_active {
			for i in 0 ..< MAX_PANG_BALLS {
				if game.pang_balls[i].active do left += 1
			}
		} else {
			for i in 0 ..< MAX_BOTS {
				if game.bots[i].active do left += 1
			}
		}
		if left == 0 {
			wave_clear(game)
		}
	}
}

update_paused :: proc(game: ^Game, dt: f32) {
	if key_pressed(&game.input, .ESCAPE) || key_pressed(&game.input, .P) || pad_start_pressed(&game.input) {
		game.state = .Playing
		sfx(.Join, 0.0, 0.35)
	} else if key_pressed(&game.input, .Q) {
		sfx(.Join, 0.0, 0.3)
		reset_to_title(game)
	}
}

update_end_screen :: proc(game: ^Game, dt: f32) {
	game.gameover_t += dt
	if game.gameover_t <= 0.8 do return

	if key_pressed(&game.input, .ESCAPE) {
		reset_to_title(game)
		return
	}

	// Cheated runs cannot be entered on the score board; just dismiss.
	if game.cheat_run {
		dismiss := key_pressed(&game.input, .RETURN) || key_pressed(&game.input, .KP_ENTER)
		for i in 0 ..< PLAYER_COUNT {
			if game.input.pad_fire_pressed[i] do dismiss = true
		}
		if dismiss {
			sfx(.Join, 0.0, 0.4)
			reset_to_title(game)
		}
		return
	}

	// Name entry: letters, digits and a few punctuation marks.
	for i in 0 ..< 26 {
		if key_pressed(&game.input, sdl.Scancode(int(sdl.Scancode.A) + i)) {
			name_append_char(game, u8('A' + i))
		}
	}
	for i in 0 ..< 9 {
		if key_pressed(&game.input, sdl.Scancode(int(sdl.Scancode.NUM1) + i)) {
			name_append_char(game, u8('1' + i))
		}
	}
	if key_pressed(&game.input, .NUM0) do name_append_char(game, '0')
	if key_pressed(&game.input, .SPACE) do name_append_char(game, ' ')
	if key_pressed(&game.input, .MINUS) do name_append_char(game, '-')
	if key_pressed(&game.input, .PERIOD) do name_append_char(game, '.')
	if key_pressed(&game.input, .APOSTROPHE) do name_append_char(game, '\'')
	if key_pressed(&game.input, .BACKSPACE) && game.name_len > 0 {
		game.name_len -= 1
	}

	submit := key_pressed(&game.input, .RETURN) || key_pressed(&game.input, .KP_ENTER)
	for i in 0 ..< PLAYER_COUNT {
		if game.input.pad_fire_pressed[i] do submit = true
	}
	if submit {
		submit_score(game)
		sfx(.Join, 0.0, 0.45)
		reset_to_title(game)
	}
}

update_players :: proc(game: ^Game, dt: f32) {
	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		if !p.in_run do continue

		if p.invuln > 0 do p.invuln -= dt
		if p.muzzle > 0 do p.muzzle -= dt
		if p.hit_flash > 0 do p.hit_flash -= dt
		if p.downed do continue

		if game.pang_active {
			// Pang bonus round: players slide along the bottom line and fire
			// along the aim stick instead of auto-locking a target.
			mx := player_move_x(&game.input, i)
			if mx != 0 {
				p.pos.x += mx * PANG_PLAYER_SPEED * dt
				p.move_dir = Vec2{mx, 0}
				p.walk += dt * 13.0
				p.move_amt = math.min(1.0, p.move_amt + dt * 10.0)
			} else {
				p.move_amt = math.max(0.0, p.move_amt - dt * 8.0)
			}
			p.pos.x = math.clamp(p.pos.x, f32(ARENA_LEFT + 20), f32(ARENA_RIGHT - 20))
			p.pos.y = PANG_PLAYER_Y
			aim := player_aim(&game.input, i)
			p.facing = aim
			p.fire_cd -= dt
			if p.fire_cd < 0 do p.fire_cd = 0
			if player_fire_held(&game.input, i) && p.fire_cd <= 0 {
				dir := aim
				if vlen2(dir) < 0.0001 do dir = Vec2{0, -1}
				dir = dir / math.max(math.sqrt(vlen2(dir)), 0.0001)
				p.facing = dir
				spawn_bullet(game, p.pos + dir * 18.0, dir, i, PLAYER_COLORS[i])
				p.fire_cd = FIRE_COOLDOWN
				p.muzzle = 0.06
				burst(&game.particles, p.pos + dir * 20.0, 3, 60, 160, PLAYER_COLORS[i], White, 0.08, 0.18, 1, 2.0)
				sfx(.Shoot, f32(i - 1) * 0.15, 0.22)
			}
			continue
		}

		mv := player_move(&game.input, i)
		if mv.x != 0 || mv.y != 0 {
			p.pos += mv * PLAYER_SPEED * dt
			p.facing = mv
			p.move_dir = mv
			p.walk += dt * 13.0
			p.move_amt = math.min(1.0, p.move_amt + dt * 10.0)
		} else {
			p.move_amt = math.max(0.0, p.move_amt - dt * 8.0)
		}
		p.pos.x = math.clamp(p.pos.x, f32(ARENA_LEFT + 20), f32(ARENA_RIGHT - 20))
		p.pos.y = math.clamp(p.pos.y, f32(ARENA_TOP + 20), f32(ARENA_BOTTOM - 20))

		p.fire_cd -= dt
		if p.fire_cd < 0 do p.fire_cd = 0

		firing := player_fire_held(&game.input, i)
		if firing && p.fire_cd <= 0 {
			// Auto-aim at the nearest active target (bots, then boss shield pods,
			// or the exposed core); otherwise fire straight ahead.
			aim_pos := Vec2{0, 0}
			has_target := false
			best_d := f32(1e12)
			for bi in 0 ..< MAX_BOTS {
				b := &game.bots[bi]
				if !b.active do continue
				d2 := vlen2(b.pos - p.pos)
				if d2 < best_d {
					best_d = d2
					aim_pos = b.pos
					has_target = true
				}
			}
			if game.boss.active && game.boss.spawn_t <= 0 {
				boss := &game.boss
				if boss_shielded(boss) {
					for pi in 0 ..< boss.pod_count {
						pod := &boss.pods[pi]
						if !pod.active do continue
						d2 := vlen2(pod.pos - p.pos)
						if d2 < best_d {
							best_d = d2
							aim_pos = pod.pos
							has_target = true
						}
					}
				} else {
					d2 := vlen2(boss.pos - p.pos)
					if d2 < best_d {
						best_d = d2
						aim_pos = boss.pos
						has_target = true
					}
				}
			}
			dir := p.facing
			if has_target {
				to := aim_pos - p.pos
				l := math.sqrt(vlen2(to))
				if l > 0.01 {
					dir = to / l
				}
			}
			dir = dir / math.max(math.sqrt(vlen2(dir)), 0.0001)
			p.facing = dir
			spawn_bullet(game, p.pos + dir * 18.0, dir, i, PLAYER_COLORS[i])
			p.fire_cd = FIRE_COOLDOWN
			p.muzzle = 0.06
			burst(&game.particles, p.pos + dir * 20.0, 3, 60, 160, PLAYER_COLORS[i], White, 0.08, 0.18, 1, 2.0)
			sfx(.Shoot, f32(i - 1) * 0.15, 0.22)
		}
	}
}

spawn_bullet :: proc(game: ^Game, pos: Vec2, dir: Vec2, owner: int, color: Rgba) {
	for i in 0 ..< MAX_BULLETS {
		b := &game.bullets[i]
		if b.active do continue
		b^ = Bullet{
			active = true,
			pos = pos,
			dir = dir,
			speed = BULLET_SPEED,
			life = 0.95,
			owner = owner,
			color = color,
			damage = 1,
		}
		return
	}
}

update_bots :: proc(game: ^Game, dt: f32) {
	for i in 0 ..< MAX_BOTS {
		b := &game.bots[i]
		if !b.active do continue

		if b.hit_flash > 0 do b.hit_flash -= dt
		if b.spawn_t > 0 do b.spawn_t -= dt
		if b.stun > 0 do b.stun -= dt

		target := -1
		best_d := f32(1e12)
		for pi in 0 ..< PLAYER_COUNT {
			p := &game.players[pi]
			if !p.in_run || p.downed do continue
			d2 := vlen2(p.pos - b.pos)
			if d2 < best_d {
				best_d = d2
				target = pi
			}
		}
		if target < 0 do continue

		to := game.players[target].pos - b.pos
		dist := math.sqrt(vlen2(to))
		if dist > 0.001 {
			dir := to / dist
			b.angle = math.atan2(to.y, to.x)
			if b.kind == .Spitter {
				// Ranged bot: hover around mid range, strafe, and shoot at the
				// target so standing still in the middle is no longer safe.
				perp := Vec2{-dir.y, dir.x}
				strafe := math.sin(game.time * 2.2 + b.phase)
				move := Vec2{0, 0}
				if dist > 330 {
					move = dir + perp * strafe * 0.5
				} else if dist < 230 {
					move = -dir + perp * strafe * 0.5
				} else {
					move = perp * strafe
				}
				ml := math.sqrt(vlen2(move))
				if ml > 0.001 do move /= ml
				if b.spawn_t <= 0 && b.stun <= 0 {
					b.pos += move * b.speed * dt
					b.fire_cd -= dt
					if b.fire_cd <= 0 && dist < 560 {
						cd_floor: f32 = 1.35
						if game.mode == .Endless do cd_floor = 1.45
						b.fire_cd = math.max(cd_floor, 2.1 - f32(game.wave) * 0.06)
						shots := 1
						if game.wave >= FINAL_WAVE {
							shots = 3
						} else if game.wave >= 5 {
							shots = 2
						}
						aim := math.atan2(to.y, to.x)
						for s in 0 ..< shots {
							ang := aim + (f32(s) - f32(shots - 1) * 0.5) * 0.22
							d := Vec2{math.cos(ang), math.sin(ang)}
							spawn_enemy_bullet(game, b.pos + d * 18.0, d, b.color)
						}
						sfx(.EnemyShoot, 0.0, 0.28)
					}
				}
			} else {
				if b.kind == .Zipper {
					ang := math.atan2(dir.y, dir.x) + math.sin(game.time * 6.0 + b.phase) * 0.75
					dir = Vec2{math.cos(ang), math.sin(ang)}
				}
				if b.spawn_t <= 0 && b.stun <= 0 {
					b.pos += dir * b.speed * dt
				}
			}
		}
		b.pos.x = math.clamp(b.pos.x, f32(ARENA_LEFT + 10), f32(ARENA_RIGHT - 10))
		b.pos.y = math.clamp(b.pos.y, f32(ARENA_TOP + 10), f32(ARENA_BOTTOM - 10))
	}
}

update_bullets :: proc(game: ^Game, dt: f32) {
	for i in 0 ..< MAX_BULLETS {
		b := &game.bullets[i]
		if !b.active do continue

		b.life -= dt
		if b.life <= 0 {
			b.active = false
			continue
		}
		b.pos += b.dir * b.speed * dt

		if b.pos.x < ARENA_LEFT || b.pos.x > ARENA_RIGHT || b.pos.y < ARENA_TOP || b.pos.y > ARENA_BOTTOM {
			b.active = false
			burst(&game.particles, b.pos, 4, 30, 120, b.color, b.color, 0.1, 0.25, 1, 2.0)
			continue
		}

		if b.owner < 0 {
			// Enemy bullet: only hurts living players.
			for pi in 0 ..< PLAYER_COUNT {
				p := &game.players[pi]
				if !p.in_run || p.downed || p.invuln > 0 do continue
				d := p.pos - b.pos
				if vlen2(d) <= 18.0 * 18.0 {
					b.active = false
					burst(&game.particles, b.pos, 8, 50, 200, b.color, White, 0.15, 0.35, 1, 2.5)
					damage_player(game, pi, b.dir * 14.0)
					break
				}
			}
			continue
		}

		if game.pang_active {
			for bi in 0 ..< MAX_PANG_BALLS {
				ball := &game.pang_balls[bi]
				if !ball.active || ball.spawn_t > 0 do continue
				d := ball.pos - b.pos
				r := ball.radius + 6.0
				if vlen2(d) <= r * r {
					hit_pang_ball(game, bi, b.damage, b.owner, b.dir)
					b.active = false
					break
				}
			}
			if !b.active do continue
		}

		for bi in 0 ..< MAX_BOTS {
			bot := &game.bots[bi]
			if !bot.active do continue
			d := bot.pos - b.pos
			r := bot.radius + 6.0
			if vlen2(d) <= r * r {
				hit_bot(game, bi, b.damage, b.owner, b.dir)
				b.active = false
				break
			}
		}
		if !b.active do continue

		if game.boss.active && game.boss.spawn_t <= 0 {
			boss := &game.boss
			if boss_shielded(boss) {
				hit_pod := -1
				for pi in 0 ..< boss.pod_count {
					pod := &boss.pods[pi]
					if !pod.active do continue
					d := pod.pos - b.pos
					r := BOSS_POD_RADIUS + 6.0
					if vlen2(d) <= r * r {
						hit_pod = pi
						break
					}
				}
				if hit_pod >= 0 {
					hit_boss_pod(game, hit_pod, b.damage, b.owner)
					b.active = false
				} else {
					// Shots that reach the core while shield pods live are absorbed.
					d := boss.pos - b.pos
					rr := BOSS_CORE_RADIUS + 6.0
					if vlen2(d) <= rr * rr {
						b.active = false
						shield_col := Rgba{0.55, 0.86, 1.0, 1.0}
						burst(&game.particles, b.pos, 5, 40, 140, shield_col, White, 0.1, 0.25, 1, 2.0)
						shock_spawn(&game.shocks, b.pos, 4.0, 26.0, 0.2, shield_col, 1.6)
						warp_grid(game, b.pos, shield_col, 56.0, 4.0, 0.24)
						sfx(.ShieldBlock, 0.0, 0.26)
					}
				}
			} else {
				d := boss.pos - b.pos
				rr := BOSS_CORE_RADIUS + 6.0
				if vlen2(d) <= rr * rr {
					hit_boss_core(game, b.damage, b.dir)
					b.active = false
				}
			}
		}
	}
}

spawn_enemy_bullet :: proc(game: ^Game, pos: Vec2, dir: Vec2, color: Rgba, spd: f32 = ENEMY_BULLET_SPEED) {
	for i in 0 ..< MAX_BULLETS {
		b := &game.bullets[i]
		if b.active do continue
		b^ = Bullet{
			active = true,
			pos = pos,
			dir = dir,
			speed = spd,
			life = 3.2,
			owner = -1,
			color = color,
			damage = 1,
		}
		return
	}
}

hit_bot :: proc(game: ^Game, bi: int, dmg: int, owner: int, dir: Vec2) {
	bot := &game.bots[bi]
	bot.hp -= dmg
	bot.hit_flash = 0.1
	burst(&game.particles, bot.pos, 8, 60, 240, bot.color, White, 0.12, 0.32, 1, 2.6)
	shock_spawn(&game.shocks, bot.pos, 4.0, 26.0, 0.18, bot.color, 1.6)
	warp_grid(game, bot.pos, bot.color, 64.0, 4.0, 0.28)

	if bot.hp > 0 {
		bot.pos += dir * 5.0
		sfx(.Hit, 0.0, 0.22)
		return
	}

	// Bot destroyed.
	bot.active = false
	game.combo += 1
	game.combo_timer = 2.5
	mult := math.min(game.combo, 8)
	points := bot.score * mult
	game.score += points

	p := &game.players[owner]
	if p.in_run {
		p.score += points
		p.kills += 1
	}

	brute := bot.kind == .Brute
	n := 34 if brute else 20
	burst(&game.particles, bot.pos, n, 80, 480, bot.color, bot.color, 0.25, 0.72, 1, 3.2)
	burst(&game.particles, bot.pos, 10 if brute else 6, 40, 260, White, bot.color, 0.18, 0.45, 3, 2.2)
	ring_burst(&game.particles, bot.pos, 12, 280, bot.color, bot.color, 0.36, 2.0)
	max_r: f32 = 66.0
	warp_r: f32 = 120.0
	warp_s: f32 = 10.0
	warp_d: f32 = 0.42
	if brute {
		max_r = 108.0
		warp_r = 170.0
		warp_s = 16.0
		warp_d = 0.52
	}
	shock_spawn(&game.shocks, bot.pos, 10.0, max_r, 0.36, bot.color, 2.4 if brute else 2.0)
	warp_grid(game, bot.pos, bot.color, warp_r, warp_s, warp_d)
	game.shake = math.max(game.shake, 5.5 if brute else 2.4)
	game.shake_t = 0.26

	fbuf: [24]u8
	fs := fmt.bprintf(fbuf[:], "+%d", points)
	floater_spawn(&game.floaters, bot.pos - Vec2{0, 18}, fs, Yellow, 1.5)

	if game.combo == 4 || game.combo == 8 || game.combo == 12 {
		sfx(.Combo, 0.0, 0.32)
	}
	if brute {
		sfx(.BigPop, 0.0, 0.55)
	} else {
		sfx(.Pop, 0.0, 0.42)
	}
}

damage_player :: proc(game: ^Game, pi: int, push: Vec2) {
	p := &game.players[pi]
	if !game.strong_run do p.hp -= 1
	p.invuln = 1.0
	p.hit_flash = 0.2
	p.pos += push
	p.pos.x = math.clamp(p.pos.x, f32(ARENA_LEFT + 20), f32(ARENA_RIGHT - 20))
	p.pos.y = math.clamp(p.pos.y, f32(ARENA_TOP + 20), f32(ARENA_BOTTOM - 20))

	game.hurt_t = 0.25
	game.shake = math.max(game.shake, 7.0)
	game.shake_t = 0.3
	burst(&game.particles, p.pos, 14, 60, 240, Red, PLAYER_COLORS[pi], 0.2, 0.5, 1, 3.0)
	shock_spawn(&game.shocks, p.pos, 8.0, 54.0, 0.28, Red, 2.0)
	warp_grid(game, p.pos, Red, 100.0, 9.0, 0.36)
	sfx(.Hurt, 0.0, 0.55)

	if game.strong_run {
		p.hp = p.max_hp
	} else if p.hp <= 0 {
		p.hp = 0
		p.downed = true
		burst(&game.particles, p.pos, 34, 80, 380, PLAYER_COLORS[pi], White, 0.3, 0.9, 1, 3.5)
		ring_burst(&game.particles, p.pos, 14, 300, PLAYER_COLORS[pi], PLAYER_COLORS[pi], 0.5, 2.5)
		shock_spawn(&game.shocks, p.pos, 16.0, 145.0, 0.5, PLAYER_COLORS[pi], 2.6)
		warp_grid(game, p.pos, PLAYER_COLORS[pi], 180.0, 16.0, 0.55)
		game.shake = math.max(game.shake, 10.0)
		game.shake_t = 0.45
		sfx(.BigPop, 0.0, 0.55)
		sfx(.PlayerDown, 0.0, 0.5)
	}
}

collide_players :: proc(game: ^Game) {
	if game.pang_active {
		for bi in 0 ..< MAX_PANG_BALLS {
			b := &game.pang_balls[bi]
			if !b.active || b.spawn_t > 0 do continue
			for pi in 0 ..< PLAYER_COUNT {
				p := &game.players[pi]
				if !p.in_run || p.downed || p.invuln > 0 do continue
				d := p.pos - b.pos
				rr := b.radius + 14.0
				if vlen2(d) <= rr * rr {
					l := math.sqrt(vlen2(d))
					n := Vec2{0, 1}
					if l > 0.001 do n = d / l
					if n.y > 0 { n.y = -n.y }
					b.vel.y = -math.abs(b.vel.y)
					if math.abs(b.vel.y) < 40 do b.vel.y = -80
					b.pos.y = math.min(b.pos.y, p.pos.y - b.radius - 8.0)
					damage_player(game, pi, n * 26.0)
				}
			}
		}
	}
	for bi in 0 ..< MAX_BOTS {
		b := &game.bots[bi]
		if !b.active || b.spawn_t > 0 || b.stun > 0 do continue

		for pi in 0 ..< PLAYER_COUNT {
			p := &game.players[pi]
			if !p.in_run || p.downed || p.invuln > 0 do continue

			d := p.pos - b.pos
			rr := b.radius + 14.0
			if vlen2(d) > rr * rr do continue

			b.stun = 0.45
			l := math.sqrt(vlen2(d))
			n := Vec2{0, 1}
			if l > 0.001 do n = d / l
			b.pos -= n * 18.0
			b.pos.x = math.clamp(b.pos.x, f32(ARENA_LEFT + 10), f32(ARENA_RIGHT - 10))
			b.pos.y = math.clamp(b.pos.y, f32(ARENA_TOP + 10), f32(ARENA_BOTTOM - 10))
			damage_player(game, pi, n * 26.0)
		}
	}
}

check_gameover :: proc(game: ^Game) {
	if game.state != .Playing do return
	alive := 0
	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		if p.in_run && !p.downed do alive += 1
	}
	if alive == 0 {
		enter_gameover(game)
	}
}

// ---------------------------------------------------------------------------
// Final boss: the Mainframe Core (wave 10)
// ---------------------------------------------------------------------------

boss_color :: proc(phase: int) -> Rgba {
	if phase >= 3 do return Rgba{1.0, 0.25, 0.72, 1.0}
	if phase == 2 do return Rgba{1.0, 0.52, 0.18, 1.0}
	return Rgba{0.86, 0.36, 1.0, 1.0}
}

boss_shielded :: proc(boss: ^Boss) -> bool {
	for i in 0 ..< boss.pod_count {
		if boss.pods[i].active do return true
	}
	return false
}

boss_active_pods :: proc(boss: ^Boss) -> int {
	n := 0
	for i in 0 ..< boss.pod_count {
		if boss.pods[i].active do n += 1
	}
	return n
}

boss_place_pods :: proc(boss: ^Boss) {
	if boss.pod_count <= 0 do return
	for i in 0 ..< boss.pod_count {
		a := boss.spin + TAU * f32(i) / f32(boss.pod_count)
		boss.pods[i].pos = boss.pos + Vec2{math.cos(a), math.sin(a)} * BOSS_POD_ORBIT
	}
}

boss_respawn_pods :: proc(boss: ^Boss) {
	count := 4
	pod_hp := 5
	if boss.phase == 2 {
		count = 3
		pod_hp = 7
	} else if boss.phase >= 3 {
		count = 2
		pod_hp = 9
	}
	boss.pod_count = count
	for i in 0 ..< 4 {
		pod := &boss.pods[i]
		pod^ = BossPod{}
		if i < count {
			pod.active = true
			pod.hp = pod_hp
			pod.max_hp = pod_hp
		}
	}
	boss_place_pods(boss)
}

spawn_boss :: proc(game: ^Game) {
	boss := &game.boss
	boss^ = Boss{}
	boss.active = true
	boss.pos = Vec2{640, 232}
	boss_hp := boss_max_hp_for(game)
	boss.hp = boss_hp
	boss.max_hp = boss_hp
	boss.phase = 1
	boss.spawn_t = 1.5
	boss.volley_t = 1.6
	boss.ring_t = 3.2
	boss.add_t = 4.0
	boss.spiral_t = 0.0
	boss_respawn_pods(boss)
	ring_burst(&game.particles, boss.pos, 28, 340, boss_color(1), White, 0.65, 2.4)
	shock_spawn(&game.shocks, boss.pos, 20.0, 340.0, 0.9, boss_color(1), 3.0)
	warp_grid(game, boss.pos, boss_color(1), 280.0, 18.0, 0.8)
	sfx(.BossSpawn, 0.0, 0.85)
}

boss_phase_for_hp :: proc(hp, max_hp: int) -> int {
	if hp * 3 <= max_hp do return 3
	if hp * 3 <= max_hp * 2 do return 2
	return 1
}

boss_fire_volley :: proc(game: ^Game) {
	boss := &game.boss
	shots := 3 if boss.phase <= 2 else 5
	spread: f32 = 0.22
	col := boss_color(boss.phase)
	fired := false
	for pi in 0 ..< PLAYER_COUNT {
		p := &game.players[pi]
		if !p.in_run || p.downed do continue
		to := p.pos - boss.pos
		aim := math.atan2(to.y, to.x)
		for s in 0 ..< shots {
			a := aim + (f32(s) - f32(shots - 1) * 0.5) * spread
			d := Vec2{math.cos(a), math.sin(a)}
			spawn_enemy_bullet(game, boss.pos + d * (BOSS_CORE_RADIUS + 6), d, col, 330.0)
		}
		fired = true
	}
	if fired do sfx(.BossVolley, 0.0, 0.62)
	shock_spawn(&game.shocks, boss.pos, BOSS_CORE_RADIUS, BOSS_CORE_RADIUS + 34.0, 0.28, boss_color(boss.phase), 1.8)
	warp_grid(game, boss.pos, boss_color(boss.phase), 110.0, 6.0, 0.3)
}

boss_fire_ring :: proc(game: ^Game) {
	boss := &game.boss
	n := 12
	speed: f32 = 195
	if boss.phase == 2 {
		n = 16
		speed = 210
	} else if boss.phase >= 3 {
		n = 18
		speed = 225
	}
	col := boss_color(boss.phase)
	for i in 0 ..< n {
		a := TAU * f32(i) / f32(n) + boss.spin * 0.4
		d := Vec2{math.cos(a), math.sin(a)}
		spawn_enemy_bullet(game, boss.pos + d * (BOSS_CORE_RADIUS + 4), d, col, speed)
	}
	sfx(.BossRing, 0.0, 0.58)
	shock_spawn(&game.shocks, boss.pos, BOSS_CORE_RADIUS, 260.0, 0.7, col, 2.6)
	warp_grid(game, boss.pos, col, 220.0, 12.0, 0.55)
}

update_boss :: proc(game: ^Game, dt: f32) {
	boss := &game.boss
	if !boss.active do return

	if boss.hit_flash > 0 do boss.hit_flash -= dt
	if boss.phase_flash > 0 do boss.phase_flash -= dt
	for i in 0 ..< boss.pod_count {
		pod := &boss.pods[i]
		if pod.hit_flash > 0 do pod.hit_flash -= dt
	}
	boss.spin += dt * (0.55 + f32(boss.phase - 1) * 0.24)
	boss_place_pods(boss)

	if boss.spawn_t > 0 {
		boss.spawn_t -= dt
		return
	}

	// Aimed spread volleys at every living player.
	boss.volley_t -= dt
	if boss.volley_t <= 0 {
		boss.volley_t = 2.0 if boss.phase == 1 else (1.55 if boss.phase == 2 else 1.15)
		boss_fire_volley(game)
	}

	// Slow radial ring of orb bullets.
	boss.ring_t -= dt
	if boss.ring_t <= 0 {
		boss.ring_t = 4.6 if boss.phase == 1 else (3.8 if boss.phase == 2 else 3.1)
		boss_fire_ring(game)
	}

	// Phases 2 and 3 summon minions from the racks.
	if boss.phase >= 2 {
		boss.add_t -= dt
		if boss.add_t <= 0 {
			alive := 0
			for i in 0 ..< MAX_BOTS {
				if game.bots[i].active do alive += 1
			}
			cap := 8 if boss.phase == 2 else 6
			count := 3 if boss.phase == 2 else 2
			if alive < cap {
				boss.add_t = 5.5 if boss.phase == 2 else 6.5
				for _ in 0 ..< count {
					if alive >= cap do break
					if spawn_bot(game) do alive += 1
				}
				sfx(.Join, 0.0, 0.28)
			} else {
				boss.add_t = 0.8
			}
		}
	}

	// Phase 3: rotating spiral stream.
	if boss.phase >= 3 {
		boss.spiral_t -= dt
		if boss.spiral_t <= 0 {
			boss.spiral_t = 0.13
			boss.spiral_ang += 0.42
			col := Rgba{1.0, 0.34, 0.82, 1.0}
			for k in 0 ..< 2 {
				a := boss.spiral_ang + f32(k) * TAU * 0.5
				d := Vec2{math.cos(a), math.sin(a)}
				spawn_enemy_bullet(game, boss.pos + d * (BOSS_CORE_RADIUS + 6), d, col, 235.0)
			}
			sfx(.BossSpiral, 0.0, 0.14)
		}
	}
}

hit_boss_pod :: proc(game: ^Game, pi: int, dmg: int, owner: int) {
	boss := &game.boss
	pod := &boss.pods[pi]
	pod.hp -= dmg
	pod.hit_flash = 0.1
	shield_col := Rgba{0.55, 0.86, 1.0, 1.0}
	burst(&game.particles, pod.pos, 5, 60, 200, shield_col, White, 0.1, 0.25, 1, 2.4)
	shock_spawn(&game.shocks, pod.pos, 6.0, 34.0, 0.22, shield_col, 1.8)
	warp_grid(game, pod.pos, shield_col, 72.0, 5.0, 0.28)
	if pod.hp > 0 {
		sfx(.Hit, 0.0, 0.2)
		return
	}
	pod.active = false
	points := BOSS_POD_SCORE
	game.score += points
	if owner >= 0 && owner < PLAYER_COUNT {
		p := &game.players[owner]
		if p.in_run do p.score += points
	}
	col := boss_color(boss.phase)
	burst(&game.particles, pod.pos, 24, 80, 380, shield_col, col, 0.25, 0.65, 1, 3.0)
	ring_burst(&game.particles, pod.pos, 14, 260, col, White, 0.42, 2.0)
	shock_spawn(&game.shocks, pod.pos, 14.0, 112.0, 0.45, col, 2.6)
	warp_grid(game, pod.pos, col, 150.0, 13.0, 0.45)
	game.shake = math.max(game.shake, 4.2)
	game.shake_t = 0.24
	fbuf: [24]u8
	fs := fmt.bprintf(fbuf[:], "+%d", points)
	floater_spawn(&game.floaters, pod.pos - Vec2{0, 20}, fs, Yellow, 1.3)
	sfx(.BossPod, 0.0, 0.55)
}

hit_boss_core :: proc(game: ^Game, dmg: int, dir: Vec2) {
	boss := &game.boss
	boss.hp -= dmg
	boss.hit_flash = 0.08
	col := boss_color(boss.phase)
	impact := boss.pos - dir * BOSS_CORE_RADIUS
	burst(&game.particles, impact, 5, 50, 190, col, White, 0.1, 0.26, 1, 2.4)
	shock_spawn(&game.shocks, impact, 5.0, 38.0, 0.22, col, 1.8)
	warp_grid(game, impact, col, 76.0, 5.0, 0.26)
	if boss.hp <= 0 {
		boss_defeat(game)
		return
	}
	sfx(.Hit, 0.0, 0.22)
	new_phase := boss_phase_for_hp(boss.hp, boss.max_hp)
	if new_phase != boss.phase {
		boss.phase = new_phase
		boss.phase_flash = 0.55
		boss_respawn_pods(boss)
		boss.volley_t = 1.1
		boss.ring_t = 2.2
		boss.add_t = 2.6
		boss.spiral_t = 0.3
		col = boss_color(boss.phase)
		ring_burst(&game.particles, boss.pos, 32, 360, col, White, 0.6, 2.6)
		ring_burst(&game.particles, boss.pos, 20, 220, White, col, 0.55, 2.0)
		burst(&game.particles, boss.pos, 26, 120, 460, col, Yellow, 0.3, 0.8, 1, 3.2)
		shock_spawn(&game.shocks, boss.pos, 30.0, 300.0, 0.72, col, 3.2)
		shock_spawn(&game.shocks, boss.pos, 12.0, 200.0, 0.55, White, 2.0)
		warp_grid(game, boss.pos, col, 320.0, 24.0, 0.8)
		game.shake = math.max(game.shake, 9.0)
		game.shake_t = 0.45
		fbuf: [24]u8
		msg := fmt.bprintf(fbuf[:], "PHASE %d", boss.phase)
		floater_spawn(&game.floaters, boss.pos - Vec2{0, 84}, msg, col, 2.2)
		sfx(.BossPhase, 0.0, 0.78)
	}
}

boss_defeat :: proc(game: ^Game) {
	boss := &game.boss
	if !boss.active do return
	boss.active = false
	col := boss_color(boss.phase)
	game.score += BOSS_SCORE
	for i in 0 ..< 6 {
		a := f32(i) * TAU / 6.0 + 0.4
		off := Vec2{math.cos(a), math.sin(a)} * 76
		p := boss.pos + off
		ring_burst(&game.particles, p, 20, 340, col, White, 0.65, 2.8)
		burst(&game.particles, p, 26, 100, 480, col, Yellow, 0.35, 0.85, 1, 3.4)
		shock_spawn(&game.shocks, p, 8.0, 120.0, 0.5, col, 2.4)
		warp_grid(game, p, col, 170.0, 14.0, 0.65)
	}
	ring_burst(&game.particles, boss.pos, 46, 500, White, col, 0.85, 3.2)
	shock_spawn(&game.shocks, boss.pos, 20.0, 540.0, 1.0, White, 3.6)
	shock_spawn(&game.shocks, boss.pos, 10.0, 360.0, 0.8, col, 2.8)
	warp_grid(game, boss.pos, col, 420.0, 30.0, 1.0)

	// Chain-explode any remaining minions.
	for i in 0 ..< MAX_BOTS {
		b := &game.bots[i]
		if !b.active do continue
		b.active = false
		burst(&game.particles, b.pos, 14, 80, 340, b.color, White, 0.25, 0.55, 1, 3.0)
		shock_spawn(&game.shocks, b.pos, 6.0, 56.0, 0.3, b.color, 2.0)
	}

	game.shake = math.max(game.shake, 18.0)
	game.shake_t = 0.75
	fbuf: [24]u8
	msg := fmt.bprintf(fbuf[:], "+%d", BOSS_SCORE)
	floater_spawn(&game.floaters, boss.pos + Vec2{0, 56}, msg, Yellow, 2.4)
	floater_spawn(&game.floaters, boss.pos - Vec2{0, 84}, "MAINFRAME DOWN", White, 2.0)
	sfx(.BossDefeat, 0.0, 0.95)
}

// ---------------------------------------------------------------------------
// Pang bonus round (Endless waves 11, 21, 31, ...)
// ---------------------------------------------------------------------------

pang_ball_count :: proc(game: ^Game) -> int {
	n := 0
	for i in 0 ..< MAX_PANG_BALLS {
		if game.pang_balls[i].active do n += 1
	}
	return n
}

spawn_pang_ball :: proc(game: ^Game, pos: Vec2, vel: Vec2, tier: int, spawn_t: f32) -> bool {
	slot := -1
	for i in 0 ..< MAX_PANG_BALLS {
		if !game.pang_balls[i].active {
			slot = i
			break
		}
	}
	if slot < 0 do return false
	r: f32 = 46
	col := Magenta
	switch tier {
	case 0:
		r = 46
		col = Magenta
	case 1:
		r = 30
		col = Cyan
	case:
		r = 18
		col = Yellow
	}
	game.pang_balls[slot] = PangBall{
		active = true,
		pos = pos,
		vel = vel,
		radius = r,
		tier = tier,
		hp = 1,
		spawn_t = spawn_t,
		spin = rand_range(0, TAU),
		color = col,
	}
	return true
}

spawn_pang_round :: proc(game: ^Game) {
	game.pang_active = true
	game.wave_budget = 0
	for i in 0 ..< MAX_BOTS { game.bots[i].active = false }
	for i in 0 ..< MAX_BULLETS { game.bullets[i].active = false }
	for i in 0 ..< MAX_PANG_BALLS { game.pang_balls[i].active = false }

	cycle := game.wave / FINAL_WAVE
	if cycle < 1 do cycle = 1
	count := 1 + math.min(cycle, 3)
	speed := 175.0 + f32(cycle) * 12.0
	for i in 0 ..< count {
		x := f32(ARENA_LEFT) + f32(ARENA_RIGHT - ARENA_LEFT) * (f32(i) + 0.5) / f32(count)
		y := rand_range(f32(ARENA_TOP + 90), f32(ARENA_TOP + 170))
		sgn_x: f32 = 1
		if i % 2 == 1 do sgn_x = -1
		sgn_y: f32 = -1
		if rand.float32() < 0.5 do sgn_y = 1
		vx := speed * rand_range(0.55, 0.80) * sgn_x
		vy_mag := math.sqrt(math.max(speed * speed - vx * vx, 1.0))
		spawn_pang_ball(game, Vec2{x, y}, Vec2{vx, vy_mag * sgn_y}, 0, 0.45 * f32(i))
	}
	for i in 0 ..< PLAYER_COUNT {
		p := &game.players[i]
		if !p.in_run do continue
		p.pos.y = PANG_PLAYER_Y
		p.pos.x = math.clamp(p.pos.x, f32(ARENA_LEFT + 20), f32(ARENA_RIGHT - 20))
		p.facing = Vec2{0, -1}
		if p.invuln < 0.8 do p.invuln = 0.8
	}
	ring_burst(&game.particles, Vec2{640, 360}, 24, 300, Cyan, Magenta, 0.55, 2.2)
	sfx(.Join, 0.0, 0.5)
}

hit_pang_ball :: proc(game: ^Game, bi: int, dmg: int, owner: int, dir: Vec2) {
	ball := &game.pang_balls[bi]
	if !ball.active do return
	ball.hp -= dmg
	ball.hit_flash = 0.1
	if ball.hp > 0 {
		sfx(.Hit, 0.0, 0.22)
		return
	}
	pos := ball.pos
	vel := ball.vel
	tier := ball.tier
	col := ball.color
	ball.active = false

	if tier < 2 {
		base_ang := math.atan2(vel.y, vel.x)
		if vlen2(vel) < 1.0 do base_ang = math.atan2(dir.y, dir.x)
		spd := math.sqrt(vlen2(vel)) * 1.12
		if spd < 150 do spd = 150
		if spd > 430 do spd = 430
		spread := rand_range(0.45, 0.75)
		for k in 0 ..< 2 {
			a := base_ang + (f32(k) * 2.0 - 1.0) * spread
			d := Vec2{math.cos(a), math.sin(a)}
			spawn_pang_ball(game, pos + d * 6.0, d * spd, tier + 1, 0.0)
		}
	} else {
		burst(&game.particles, pos, 18, 80, 300, col, White, 0.2, 0.5, 1, 2.8)
	}

	game.combo += 1
	game.combo_timer = 2.5
	mult := math.min(game.combo, 8)
	points := 0
	switch tier {
	case 0:
		points = 150
	case 1:
		points = 100
	case:
		points = 75
	}
	points *= mult
	game.score += points
	if owner >= 0 && owner < PLAYER_COUNT {
		p := &game.players[owner]
		if p.in_run {
			p.score += points
			p.kills += 1
		}
	}
	burst(&game.particles, pos, 14, 70, 360, col, col, 0.2, 0.55, 1, 2.8)
	ring_burst(&game.particles, pos, 12, 240, col, White, 0.34, 2.0)
	shock_spawn(&game.shocks, pos, 8.0, 70.0, 0.34, col, 2.0)
	warp_grid(game, pos, col, 110.0, 9.0, 0.38)
	game.shake = math.max(game.shake, 3.0)
	game.shake_t = 0.22
	fbuf: [24]u8
	fs := fmt.bprintf(fbuf[:], "+%d", points)
	floater_spawn(&game.floaters, pos - Vec2{0, 18}, fs, Yellow, 1.3)
	if game.combo == 4 || game.combo == 8 || game.combo == 12 {
		sfx(.Combo, 0.0, 0.32)
	}
	if tier == 0 {
		sfx(.BigPop, 0.0, 0.5)
	} else {
		sfx(.Pop, 0.0, 0.4)
	}
}

update_pang :: proc(game: ^Game, dt: f32) {
	if !game.pang_active || game.intermission > 0 do return
	for i in 0 ..< MAX_PANG_BALLS {
		b := &game.pang_balls[i]
		if !b.active do continue
		if b.hit_flash > 0 do b.hit_flash -= dt
		if b.spawn_t > 0 {
			b.spawn_t -= dt
			continue
		}
		b.spin += dt * 1.6
		b.pos += b.vel * dt
		min_x := f32(ARENA_LEFT) + b.radius
		max_x := f32(ARENA_RIGHT) - b.radius
		min_y := f32(ARENA_TOP) + b.radius
		max_y := f32(ARENA_BOTTOM) - b.radius
		if b.pos.x < min_x {
			b.pos.x = min_x
			b.vel.x = math.abs(b.vel.x)
		}
		if b.pos.x > max_x {
			b.pos.x = max_x
			b.vel.x = -math.abs(b.vel.x)
		}
		if b.pos.y < min_y {
			b.pos.y = min_y
			b.vel.y = math.abs(b.vel.y)
		}
		if b.pos.y > max_y {
			b.pos.y = max_y
			b.vel.y = -math.abs(b.vel.y)
		}
	}
}

spawn_bot :: proc(game: ^Game, edge := -1) -> bool {
	slot := -1
	for i in 0 ..< MAX_BOTS {
		if !game.bots[i].active {
			slot = i
			break
		}
	}
	if slot < 0 do return false

	w := game.wave
	kind: BotKind = .Grunt
	spitter_p := f32(0)
	brute_p := f32(0)
	if w >= 2 do spitter_p = 0.14 + f32(math.min(w - 2, 8)) * 0.01
	if w >= 3 do brute_p = 0.12 + f32(math.min(w - 3, 8)) * 0.008
	zip_p := 0.34 + f32(math.min(w - 1, 6)) * 0.02
	roll := rand.float32()
	if roll < spitter_p {
		kind = .Spitter
	} else if roll < spitter_p + brute_p {
		kind = .Brute
	} else if roll < spitter_p + brute_p + zip_p {
		kind = .Zipper
	}

	edge_i := edge
	if edge_i < 0 do edge_i = rand_int(0, 4)
	pos: Vec2
	switch edge_i {
	case 0:
		pos = Vec2{rand_range(f32(ARENA_LEFT + 30), f32(ARENA_RIGHT - 30)), f32(ARENA_TOP + 22)}
	case 1:
		pos = Vec2{rand_range(f32(ARENA_LEFT + 30), f32(ARENA_RIGHT - 30)), f32(ARENA_BOTTOM - 22)}
	case 2:
		pos = Vec2{f32(ARENA_LEFT + 22), rand_range(f32(ARENA_TOP + 30), f32(ARENA_BOTTOM - 30))}
	case:
		pos = Vec2{f32(ARENA_RIGHT - 22), rand_range(f32(ARENA_TOP + 30), f32(ARENA_BOTTOM - 30))}
	}

	scale := enemy_speed_scale(game, w)
	b := Bot{
		active = true,
		kind = kind,
		pos = pos,
		spawn_t = SPAWN_TIME,
		phase = rand_range(0, TAU),
	}
	switch kind {
	case .Grunt:
		b.radius = 15
		b.hp = 1
		b.speed = 135 * scale
		b.score = 10
		b.color = Rgba{1.0, 0.24, 0.20, 1.0}
	case .Zipper:
		b.radius = 13
		b.hp = 1
		b.speed = 170 * scale
		b.score = 15
		b.color = Rgba{1.0, 0.62, 0.12, 1.0}
	case .Brute:
		b.radius = 26
		b.hp = brute_hp_for(game, w)
		b.speed = 82 * scale
		b.score = 40
		b.color = Rgba{1.0, 0.15, 0.38, 1.0}
	case .Spitter:
		b.radius = 16
		b.hp = spitter_hp_for(game, w)
		b.speed = 110 * scale
		b.score = 25
		b.color = Rgba{0.68, 0.42, 1.0, 1.0}
		b.fire_cd = rand_range(0.5, 1.4)
	}
	b.max_hp = b.hp
	game.bots[slot] = b

	burst(&game.particles, pos, 8, 20, 90, b.color, b.color, 0.2, 0.45, 1, 2.5)
	return true
}

// ---------------------------------------------------------------------------
// Frame loop
// ---------------------------------------------------------------------------

run_loop :: proc(game: ^Game) {
	last := time.now()
	accumulator: f32 = 0.0
	step: f32 = 1.0 / 60.0

	for game.running {
		now := time.now()
		frame_dt := f32(time.duration_seconds(time.since(last)))
		last = now
		if frame_dt > 0.25 do frame_dt = 0.25
		accumulator += frame_dt

		event: sdl.Event
		for sdl.PollEvent(&event) {
			#partial switch event.type {
			case .QUIT:
				game.running = false
			}
		}

		steps := 0
		for accumulator >= step && steps < 5 {
			input_update(&game.input)
			update(game, step)
			accumulator -= step
			steps += 1
		}
		if steps == 5 do accumulator = 0

		render(game)
		game.elapsed += f64(frame_dt)
	}
}
