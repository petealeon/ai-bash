package main

import "core:fmt"
import "core:math/rand"
import "core:os"
import sdl "vendor:sdl2"

// Headless gameplay smoke test. Build with -define:AUTOTEST=true, run with
// SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy. Drives four players firing and
// weaving for up to 40 simulated seconds, rendering every step (software
// renderer), and fails if no combat or wave progress is observed.

when AUTOTEST {
	run_autotest :: proc(game: ^Game) {
		// Fixed seed so the smoke-test invariants are deterministic.
		rand.reset_u64(0xC0FFEE)
		// Keep the smoke test away from the real high score file.
		game.scores_file = "/tmp/ai_bash_autotest_scores.txt"
		game.scores = {}
		game.best = 0
		game.mode = .Classic
		_ = os.remove(game.scores_file)

		for i in 0 ..< PLAYER_COUNT {
			game.players[i].joined = true
		}
		start_run(game)

		kills_seen := 0
		max_bots_seen := 0
		max_wave := 0

		for step in 0 ..< 60 * 40 {
			// Start from the real polled state, then inject synthetic input:
			// every player holds fire, and they weave around the arena.
			input_update(&game.input)
			game.input.held[int(sdl.Scancode.SPACE)] = true
			game.input.held[int(sdl.Scancode.RSHIFT)] = true
			game.input.held[int(sdl.Scancode.O)] = true
			game.input.held[int(sdl.Scancode.Y)] = true
			if (step / 90) % 2 == 0 {
				game.input.held[int(sdl.Scancode.D)] = true
				game.input.held[int(sdl.Scancode.UP)] = true
				game.input.held[int(sdl.Scancode.L)] = true
				game.input.held[int(sdl.Scancode.H)] = true
			} else {
				game.input.held[int(sdl.Scancode.A)] = true
				game.input.held[int(sdl.Scancode.DOWN)] = true
				game.input.held[int(sdl.Scancode.J)] = true
				game.input.held[int(sdl.Scancode.F)] = true
			}

			update(game, 1.0 / 60.0)
			render(game)

			if game.wave > max_wave do max_wave = game.wave

			kills := 0
			for i in 0 ..< PLAYER_COUNT {
				kills += game.players[i].kills
			}
			if kills > kills_seen do kills_seen = kills

			alive := 0
			for i in 0 ..< MAX_BOTS {
				if game.bots[i].active do alive += 1
			}
			if alive > max_bots_seen do max_bots_seen = alive

			if game.state == .GameOver do break
		}

		fmt.printfln("AUTOTEST: wave=%d kills=%d score=%d max_bots=%d state=%v",
			max_wave, kills_seen, game.score, max_bots_seen, game.state)

		if kills_seen <= 0 || max_wave < 2 {
			fmt.eprintln("AUTOTEST: FAILED (insufficient combat/wave progress)")
			os.exit(1)
		}

		// Phase 2: idle players that never fire must take contact damage,
		// get downed and reach game over (exercising those render paths).
		reset_to_title(game)
		for i in 0 ..< PLAYER_COUNT {
			game.players[i].joined = true
		}
		start_run(game)
		for step in 0 ..< 60 * 40 {
			input_update(&game.input)
			update(game, 1.0 / 60.0)
			render(game)
			if game.state == .GameOver do break
		}
		fmt.printfln("AUTOTEST: idle run -> wave=%d score=%d state=%v", game.wave, game.score, game.state)
		if game.state != .GameOver {
			fmt.eprintln("AUTOTEST: FAILED (idle players never reached game over)")
			os.exit(1)
		}

		// Phase 3: a lone player parked in the middle of the arena holding
		// fire must not stroll deep into the waves; the swarm should overrun
		// a camper well before the late waves.
		reset_to_title(game)
		game.players[0].joined = true
		start_run(game)
		game.players[0].pos = Vec2{640, 360}
		camper_wave := 0
		for step in 0 ..< 60 * 120 {
			input_update(&game.input)
			game.input.held[int(sdl.Scancode.SPACE)] = true
			update(game, 1.0 / 60.0)
			render(game)
			if game.wave > camper_wave do camper_wave = game.wave
			if game.state == .GameOver do break
		}
		fmt.printfln("AUTOTEST: solo center camper -> wave=%d kills=%d state=%v", camper_wave, game.players[0].kills, game.state)
		if game.state != .GameOver || camper_wave > 8 {
			fmt.eprintln("AUTOTEST: FAILED (solo center camper survives too long)")
			os.exit(1)
		}

		// Phase 4: wave 10 spawns the Mainframe Core boss; shield pods must be
		// stripped before the core takes damage, phases 2 and 3 trigger, and
		// defeating the boss leads to victory. Submitting a name persists
		// score, "AI BASHED" result and player count.
		reset_to_title(game)
		game.players[0].joined = true
		game.players[2].joined = true
		start_run(game)
		game.wave = FINAL_WAVE - 1
		next_wave(game)
		if game.wave != FINAL_WAVE || !game.boss.active || !boss_shielded(&game.boss) {
			fmt.eprintln("AUTOTEST: FAILED (final wave did not spawn shielded boss)")
			os.exit(1)
		}
		boss_hp_start := game.boss.hp
		game.intermission = 0
		game.wave_banner_t = 0
		game.boss.spawn_t = 0
		saw_phase2 := false
		saw_phase3 := false
		saw_exposed := false
		for step in 0 ..< 60 * 60 {
			input_update(&game.input)
			game.input.held[int(sdl.Scancode.SPACE)] = true
			game.input.held[int(sdl.Scancode.RSHIFT)] = true
			for i in 0 ..< PLAYER_COUNT {
				p := &game.players[i]
				if p.in_run do p.invuln = 100.0
			}
			update(game, 1.0 / 60.0)
			if step % 5 == 0 do render(game)
			if game.boss.active {
				if game.boss.phase == 2 do saw_phase2 = true
				if game.boss.phase >= 3 do saw_phase3 = true
				if !boss_shielded(&game.boss) do saw_exposed = true
			}
			if game.state == .Victory do break
		}
		render(game)
		if game.state != .Victory || game.boss.active || !saw_phase2 || !saw_phase3 || !saw_exposed {
			fmt.eprintln("AUTOTEST: FAILED (boss fight did not complete through all phases)")
			os.exit(1)
		}
		if game.boss.hp >= boss_hp_start {
			fmt.eprintln("AUTOTEST: FAILED (boss took no damage)")
			os.exit(1)
		}
		fmt.printfln("AUTOTEST: boss defeated -> wave=%d score=%d", game.wave, game.score)
		game.gameover_t = 1.0
		name := "TEAM 2"
		for i in 0 ..< len(name) {
			name_append_char(game, name[i])
		}
		if string(game.name_buf[:game.name_len]) != "TEAM 2" {
			fmt.eprintln("AUTOTEST: FAILED (name entry mismatch)")
			os.exit(1)
		}
		submit_score(game)
		render(game)
		if game.scores.counts[0] != 1 || !game.scores.entries[0][0].completed ||
		   game.scores.entries[0][0].wave != FINAL_WAVE ||
		   game.scores.entries[0][0].players != 2 ||
		   game.scores.entries[0][0].score != game.score ||
		   score_name(&game.scores.entries[0][0]) != "TEAM 2" {
			fmt.eprintln("AUTOTEST: FAILED (victory score entry wrong)")
			os.exit(1)
		}
		reloaded: ScoreTable
		load_scores(&reloaded, game.scores_file)
		if reloaded.counts[0] != 1 || !reloaded.entries[0][0].completed ||
		   reloaded.entries[0][0].score != game.score ||
		   reloaded.entries[0][0].wave != FINAL_WAVE ||
		   reloaded.entries[0][0].players != 2 ||
		   score_name(&reloaded.entries[0][0]) != "TEAM 2" {
			fmt.eprintln("AUTOTEST: FAILED (high score persistence roundtrip failed)")
			os.exit(1)
		}
		fmt.printfln("AUTOTEST: victory saved -> name=%s score=%d wave=%d players=%d",
			score_name(&reloaded.entries[0][0]), reloaded.entries[0][0].score,
			reloaded.entries[0][0].wave, reloaded.entries[0][0].players)
		if game.mvp_idx != 0 && game.mvp_idx != 2 {
			fmt.eprintln("AUTOTEST: FAILED (2-player victory did not pick an MVP)")
			os.exit(1)
		}
		_ = os.remove(game.scores_file)

		// Phase 5: saves are credited to a player who survives a wave with a
		// downed teammate, and help decide the MVP in 2-4 player runs. Solo
		// runs do not show an MVP.
		reset_to_title(game)
		game.players[0].joined = true
		game.players[1].joined = true
		start_run(game)
		game.players[0].downed = true
		game.players[0].hp = 0
		wave_clear(game)
		if game.players[0].saves != 0 || game.players[1].saves != 1 {
			fmt.eprintln("AUTOTEST: FAILED (save credit wrong)")
			os.exit(1)
		}
		if game.players[0].downed {
			fmt.eprintln("AUTOTEST: FAILED (downed player not rebooted on wave clear)")
			os.exit(1)
		}
		// P2 has fewer kills/score but the save should tip the MVP.
		game.players[0].kills = 2
		game.players[0].score = 200
		game.players[1].kills = 1
		game.players[1].score = 100
		enter_gameover(game)
		render(game)
		if game.mvp_idx != 1 {
			fmt.eprintln("AUTOTEST: FAILED (MVP did not account for saves)")
			os.exit(1)
		}
		reset_to_title(game)
		game.players[0].joined = true
		start_run(game)
		game.players[0].kills = 10
		enter_gameover(game)
		if game.mvp_idx != -1 {
			fmt.eprintln("AUTOTEST: FAILED (solo run should not pick an MVP)")
			os.exit(1)
		}
		fmt.printfln("AUTOTEST: mvp saves check -> mvp_idx=%d", game.mvp_idx)

		// Phase 6: four-player runs count all four players, credit saves to
		// every survivor, pick an MVP among all four, and persist players=4.
		reset_to_title(game)
		for i in 0 ..< PLAYER_COUNT {
			game.players[i].joined = true
		}
		start_run(game)
		if count_run_players(game) != 4 {
			fmt.eprintln("AUTOTEST: FAILED (four-player run did not count 4 players)")
			os.exit(1)
		}
		game.players[0].downed = true
		game.players[0].hp = 0
		wave_clear(game)
		if game.players[0].saves != 0 || game.players[1].saves != 1 ||
		   game.players[2].saves != 1 || game.players[3].saves != 1 {
			fmt.eprintln("AUTOTEST: FAILED (four-player save credit wrong)")
			os.exit(1)
		}
		if game.players[0].downed {
			fmt.eprintln("AUTOTEST: FAILED (four-player downed player not rebooted)")
			os.exit(1)
		}
		for i in 0 ..< PLAYER_COUNT {
			game.players[i].kills = 0
			game.players[i].score = 0
		}
		game.players[3].kills = 5
		game.players[3].score = 500
		enter_gameover(game)
		render(game)
		if game.run_players != 4 || game.mvp_idx != 3 {
			fmt.eprintln("AUTOTEST: FAILED (four-player MVP/run player count wrong)")
			os.exit(1)
		}
		game.scores = {}
		submit_score(game)
		render(game)
		reloaded4: ScoreTable
		load_scores(&reloaded4, game.scores_file)
		if game.scores.counts[0] != 1 || reloaded4.counts[0] != 1 ||
		   reloaded4.entries[0][0].players != 4 ||
		   reloaded4.entries[0][0].score != game.score {
			fmt.eprintln("AUTOTEST: FAILED (four-player score persistence wrong)")
			os.exit(1)
		}
		_ = os.remove(game.scores_file)
		fmt.printfln("AUTOTEST: four-player check -> players=%d mvp_idx=%d",
			game.run_players, game.mvp_idx)

		// Phase 7: difficulty scales down for smaller teams, and Endless starts
		// at wave 1, continues after the wave-10 boss, and saves separately.
		if threat_scale(1) != 0.50 || threat_scale(2) != 0.70 ||
		   threat_scale(3) != 0.80 || threat_scale(4) != 1.00 {
			fmt.eprintln("AUTOTEST: FAILED (threat scale table wrong)")
			os.exit(1)
		}
		game.mode = .Classic
		reset_to_title(game)
		for i in 0 ..< PLAYER_COUNT {
			game.players[i].joined = true
		}
		start_run(game)
		if wave_budget_for(game, 9) != 52 {
			fmt.eprintln("AUTOTEST: FAILED (4-player classic wave-9 budget wrong)")
			os.exit(1)
		}
		reset_to_title(game)
		game.players[0].joined = true
		start_run(game)
		if wave_budget_for(game, 9) != 26 {
			fmt.eprintln("AUTOTEST: FAILED (solo classic wave-9 budget wrong)")
			os.exit(1)
		}
		reset_to_title(game)
		game.mode = .Endless
		for i in 0 ..< PLAYER_COUNT {
			game.players[i].joined = true
		}
		start_run(game)
		if wave_budget_for(game, 9) != 43 {
			fmt.eprintln("AUTOTEST: FAILED (endless wave-9 budget wrong)")
			os.exit(1)
		}
		if game.wave != 1 || is_boss_wave(game, 1) || !is_boss_wave(game, FINAL_WAVE) {
			fmt.eprintln("AUTOTEST: FAILED (endless did not start at wave 1 / boss schedule wrong)")
			os.exit(1)
		}
		reset_to_title(game)
		game.players[0].joined = true
		game.players[1].joined = true
		start_run(game)
		game.wave = FINAL_WAVE - 1
		game.boss = {}
		next_wave(game)
		if game.wave != FINAL_WAVE || !game.boss.active || !boss_shielded(&game.boss) {
			fmt.eprintln("AUTOTEST: FAILED (endless wave 10 did not spawn boss)")
			os.exit(1)
		}
		game.boss.active = false
		game.wave_budget = 0
		wave_clear(game)
		if game.state != .Playing || game.wave != FINAL_WAVE + 1 ||
		   is_boss_wave(game, FINAL_WAVE + 1) || !is_boss_wave(game, FINAL_WAVE * 2) {
			fmt.eprintln("AUTOTEST: FAILED (endless boss defeat did not continue to wave 11)")
			os.exit(1)
		}
		enter_gameover(game)
		game.scores = {}
		submit_score(game)
		render(game)
		reloaded_e: ScoreTable
		load_scores(&reloaded_e, game.scores_file)
		if reloaded_e.counts[1] != 1 || reloaded_e.counts[0] != 0 ||
		   reloaded_e.entries[1][0].mode != .Endless ||
		   reloaded_e.entries[1][0].completed ||
		   reloaded_e.entries[1][0].players != 2 ||
		   reloaded_e.entries[1][0].wave != FINAL_WAVE + 1 {
			fmt.eprintln("AUTOTEST: FAILED (endless score persistence wrong)")
			os.exit(1)
		}
		old_entry, old_ok := parse_score_line("OLD|123|4|0|2")
		if !old_ok || old_entry.mode != .Classic || old_entry.score != 123 {
			fmt.eprintln("AUTOTEST: FAILED (old score line did not default to Classic)")
			os.exit(1)
		}
		_ = os.remove(game.scores_file)
		fmt.printfln("AUTOTEST: endless check -> wave=%d mode=%s", game.wave, MODE_NAMES[int(game.mode)])

		// Phase 8: Endless bonus Pang round after every 10th wave. Orbs split
		// when shot, aiming follows the right stick instead of auto-lock,
		// players are held on the floor line, clearing heals a bonus life,
		// and the following wave returns to normal.
		reset_to_title(game)
		game.mode = .Endless
		game.players[0].joined = true
		game.players[1].joined = true
		start_run(game)
		game.wave = FINAL_WAVE
		game.boss = {}
		game.wave_budget = 0
		wave_clear(game)
		if game.wave != FINAL_WAVE + 1 || !is_pang_wave(game, game.wave) ||
		   !game.pang_active || game.wave_budget != 0 || game.boss.active {
			fmt.eprintln("AUTOTEST: FAILED (endless wave 11 did not start Pang bonus round)")
			os.exit(1)
		}
		if pang_ball_count(game) == 0 {
			fmt.eprintln("AUTOTEST: FAILED (Pang bonus round spawned no orbs)")
			os.exit(1)
		}
		for i in 0 ..< PLAYER_COUNT {
			p := &game.players[i]
			if p.in_run && !p.downed && p.pos.y != PANG_PLAYER_Y {
				fmt.eprintln("AUTOTEST: FAILED (Pang players not on floor line)")
				os.exit(1)
			}
		}
		// Right-stick aim beats auto-lock: no enemies are present, so a
		// non-upward stick direction must produce a matching bullet.
		game.players[0].pos = Vec2{300, PANG_PLAYER_Y}
		game.players[0].fire_cd = 0
		game.players[0].invuln = 100
		game.input.pad_aim[0] = Vec2{0.7071, -0.7071}
		game.input.held[int(sdl.Scancode.SPACE)] = true
		update_players(game, 1.0 / 60.0)
		game.input.held[int(sdl.Scancode.SPACE)] = false
		game.input.pad_aim[0] = Vec2{0, 0}
		aim_ok := false
		for i in 0 ..< MAX_BULLETS {
			b := &game.bullets[i]
			if b.active && b.owner == 0 {
				if b.dir.x > 0.5 && b.dir.y < -0.5 do aim_ok = true
				break
			}
		}
		if !aim_ok {
			fmt.eprintln("AUTOTEST: FAILED (Pang right-stick aim did not steer shot)")
			os.exit(1)
		}
		// Shooting a large orb splits it into two smaller orbs and scores.
		first_ball := -1
		for i in 0 ..< MAX_PANG_BALLS {
			if game.pang_balls[i].active && game.pang_balls[i].tier == 0 {
				first_ball = i
				break
			}
		}
		before_balls := pang_ball_count(game)
		before_score := game.score
		if first_ball < 0 {
			fmt.eprintln("AUTOTEST: FAILED (Pang round had no large orb)")
			os.exit(1)
		}
		hit_pang_ball(game, first_ball, 1, 0, Vec2{0, -1})
		if pang_ball_count(game) != before_balls + 1 || game.score <= before_score {
			fmt.eprintln("AUTOTEST: FAILED (Pang orb did not split/score)")
			os.exit(1)
		}
		// With orbs alive, finishing the wave must wait.
		game.intermission = 0
		update(game, 1.0 / 60.0)
		if game.wave != FINAL_WAVE + 1 || game.state != .Playing {
			fmt.eprintln("AUTOTEST: FAILED (Pang wave cleared with orbs still alive)")
			os.exit(1)
		}
		// Clearing the bonus round heals +1 HP and resumes normal waves.
		game.players[0].hp = 1
		game.players[0].downed = false
		game.players[0].invuln = 100
		for i in 0 ..< MAX_PANG_BALLS {
			game.pang_balls[i].active = false
		}
		game.intermission = 0
		update(game, 1.0 / 60.0)
		if game.state != .Playing || game.wave != FINAL_WAVE + 2 ||
		   game.pang_active || is_pang_wave(game, game.wave) ||
		   !is_pang_wave(game, FINAL_WAVE * 2 + 1) {
			fmt.eprintln("AUTOTEST: FAILED (Pang clear did not resume endless)")
			os.exit(1)
		}
		if game.players[0].hp != 2 {
			fmt.eprintln("AUTOTEST: FAILED (Pang clear did not heal bonus life)")
			os.exit(1)
		}
		render(game)
		fmt.printfln("AUTOTEST: pang bonus check -> wave=%d healed_hp=%d", game.wave, game.players[0].hp)

		fmt.println("AUTOTEST: ok")
	}
}
