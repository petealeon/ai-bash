package main

import "core:fmt"
import "core:os"

// Persistent high score board stored as a small plain-text table under
// ~/.ai_bash/highscores.txt. One line per entry:
//   NAME|SCORE|WAVE|COMPLETED(0/1)|PLAYERS|MODE(0/1)
// Old 5-field lines load as Classic. Each mode keeps its own top MAX_SCORES
// board, sorted best-first.

MAX_SCORES :: 8
NAME_MAX :: 12

ScoreEntry :: struct {
	name:      [NAME_MAX]u8,
	name_len:  int,
	score:     int,
	wave:      int,
	completed: bool,
	players:   int,
	mode:      Mode,
}

ScoreTable :: struct {
	entries: [MODE_COUNT][MAX_SCORES]ScoreEntry,
	counts:  [MODE_COUNT]int,
}

score_default_path :: proc() -> string {
	home, err := os.user_home_dir(context.allocator)
	if err != nil || len(home) == 0 do return ""
	return fmt.aprintf("%s/.ai_bash/highscores.txt", home)
}

// score_sanitize_char uppercases and filters a name character to ones the
// bitmap font can draw. Returns 0 when the character is not allowed.
score_sanitize_char :: proc(c: u8) -> u8 {
	u := c
	if u >= 'a' && u <= 'z' do u -= 32
	if (u >= 'A' && u <= 'Z') || (u >= '0' && u <= '9') do return u
	switch u {
	case ' ', '-', '.', ':', '!', '\'', ',', '/', '?', '+', '=', '>', '<', '*', '#':
		return u
	}
	return 0
}

score_name :: proc(e: ^ScoreEntry) -> string {
	return string(e.name[:e.name_len])
}

// score_result_text renders the run result: "AI BASHED" when the game was
// completed, otherwise the wave reached.
score_result_text :: proc(buf: []u8, e: ^ScoreEntry) -> string {
	if e.completed {
		txt := "AI BASHED"
		for i in 0 ..< len(txt) {
			buf[i] = txt[i]
		}
		return string(buf[:len(txt)])
	}
	digits := 2
	if e.wave >= 100 do digits = 3
	if e.wave >= 1000 do digits = 4
	return format_labeled_number(buf, "WAVE ", e.wave, digits)
}

score_players_text :: proc(buf: []u8, n: int) -> string {
	v := n
	if v < 1 do v = 1
	if v > PLAYER_COUNT do v = PLAYER_COUNT
	i := 0
	buf[i] = u8('0' + v)
	i += 1
	suffix := " PLAYERS"
	if v == 1 do suffix = " PLAYER"
	for k in 0 ..< len(suffix) {
		buf[i] = suffix[k]
		i += 1
	}
	return string(buf[:i])
}

score_better :: proc(a, b: ^ScoreEntry) -> bool {
	if a.score != b.score do return a.score > b.score
	if a.completed != b.completed do return a.completed
	if a.wave != b.wave do return a.wave > b.wave
	if a.players != b.players do return a.players > b.players
	return false
}

sort_scores_mode :: proc(t: ^ScoreTable, mode: Mode) {
	m := int(mode)
	if m < 0 || m >= MODE_COUNT do return
	for i in 1 ..< t.counts[m] {
		key := t.entries[m][i]
		j := i - 1
		for j >= 0 && score_better(&key, &t.entries[m][j]) {
			t.entries[m][j + 1] = t.entries[m][j]
			j -= 1
		}
		t.entries[m][j + 1] = key
	}
}

sort_scores :: proc(t: ^ScoreTable) {
	for m in 0 ..< MODE_COUNT {
		sort_scores_mode(t, Mode(m))
	}
}

// add_score inserts an entry in sorted order on its mode's board, dropping the
// worst when that board is full. Returns the 0-based rank of the new entry, or
// -1 if it did not make the board.
add_score :: proc(t: ^ScoreTable, e: ScoreEntry) -> int {
	m := int(e.mode)
	if m < 0 || m >= MODE_COUNT do return -1
	cand := e
	pos := 0
	for pos < t.counts[m] && !score_better(&cand, &t.entries[m][pos]) {
		pos += 1
	}
	if pos >= MAX_SCORES do return -1
	last := t.counts[m]
	if last >= MAX_SCORES do last = MAX_SCORES - 1
	for i := last; i > pos; i -= 1 {
		t.entries[m][i] = t.entries[m][i - 1]
	}
	t.entries[m][pos] = e
	if t.counts[m] < MAX_SCORES do t.counts[m] += 1
	return pos
}

parse_score_int :: proc(s: string) -> (v: int, ok: bool) {
	if len(s) == 0 do return 0, false
	v = 0
	for i in 0 ..< len(s) {
		c := s[i]
		if c < '0' || c > '9' do return 0, false
		v = v * 10 + int(c - '0')
		if v > 100000000 do return 0, false
	}
	return v, true
}

parse_score_line :: proc(line: string) -> (e: ScoreEntry, ok: bool) {
	fields: [6]string
	fi := 0
	start := 0
	for i in 0 ..< len(line) {
		if line[i] == '|' {
			if fi >= 6 do return e, false
			fields[fi] = line[start:i]
			fi += 1
			start = i + 1
		}
	}
	if fi < 4 || fi > 5 do return e, false
	fields[fi] = line[start:]

	for ch in fields[0] {
		if e.name_len >= NAME_MAX do break
		u := score_sanitize_char(u8(ch))
		if u != 0 {
			e.name[e.name_len] = u
			e.name_len += 1
		}
	}
	if e.name_len == 0 do return e, false

	sc, ok1 := parse_score_int(fields[1])
	wave, ok2 := parse_score_int(fields[2])
	done, ok3 := parse_score_int(fields[3])
	players, ok4 := parse_score_int(fields[4])
	if !ok1 || !ok2 || !ok3 || !ok4 do return e, false

	e.score = sc
	e.wave = wave
	e.completed = done != 0
	e.players = players
	if e.players < 1 do e.players = 1
	if e.players > PLAYER_COUNT do e.players = PLAYER_COUNT
	e.mode = .Classic
	if fi == 5 {
		mode_i, ok5 := parse_score_int(fields[5])
		if !ok5 || mode_i < 0 || mode_i >= MODE_COUNT do return e, false
		e.mode = Mode(mode_i)
	}
	return e, true
}

// seed_default_scores fills an empty mode board with modest placeholder runs
// so a fresh install has something to chase. Real runs quickly replace them.
seed_default_scores :: proc(t: ^ScoreTable, mode: Mode) {
	classic_defaults := [?]string{
		"ACE|2500|4|0|1|0",
		"BOLT|1800|3|0|2|0",
		"CORE|1200|3|0|1|0",
		"DASH|800|2|0|1|0",
		"ECHO|500|2|0|2|0",
		"FLUX|300|1|0|1|0",
		"GLOW|200|1|0|1|0",
		"HEX|100|1|0|1|0",
	}
	endless_defaults := [?]string{
		"ACE|3000|4|0|1|1",
		"BOLT|2200|3|0|2|1",
		"CORE|1500|3|0|1|1",
		"DASH|1000|2|0|1|1",
		"ECHO|700|2|0|2|1",
		"FLUX|450|1|0|1|1",
		"GLOW|250|1|0|1|1",
		"HEX|150|1|0|1|1",
	}
	lines: []string
	switch mode {
	case .Classic: lines = classic_defaults[:]
	case .Endless: lines = endless_defaults[:]
	}
	m := int(mode)
	t.counts[m] = 0
	for line in lines {
		if e, ok := parse_score_line(line); ok {
			t.entries[m][t.counts[m]] = e
			t.counts[m] += 1
		}
	}
	sort_scores_mode(t, mode)
}

load_scores :: proc(t: ^ScoreTable, path: string) {
	t^ = ScoreTable{}
	if path == "" do return
	data, err := os.read_entire_file_from_path(path, context.allocator)
	if err != nil do return
	text := string(data)
	start := 0
	for i := 0; i <= len(text); i += 1 {
		if i == len(text) || text[i] == '\n' {
			line := text[start:i]
			if len(line) > 0 && line[len(line) - 1] == '\r' do line = line[:len(line) - 1]
			if len(line) > 0 {
				if e, ok := parse_score_line(line); ok {
					m := int(e.mode)
					if t.counts[m] < MAX_SCORES {
						t.entries[m][t.counts[m]] = e
						t.counts[m] += 1
					}
				}
			}
			start = i + 1
		}
	}
	sort_scores(t)
}

score_buf_append :: proc(buf: []u8, n: ^int, s: string) {
	for i in 0 ..< len(s) {
		if n^ < len(buf) {
			buf[n^] = s[i]
			n^ += 1
		}
	}
}

score_buf_append_int :: proc(buf: []u8, n: ^int, v: int) {
	tmp: [16]u8
	i := len(tmp)
	val := v
	if val < 0 do val = 0
	if val == 0 {
		i -= 1
		tmp[i] = '0'
	}
	for val > 0 {
		i -= 1
		tmp[i] = u8('0' + val % 10)
		val /= 10
	}
	score_buf_append(buf, n, string(tmp[i:]))
}

save_scores :: proc(t: ^ScoreTable, path: string) -> bool {
	if path == "" do return false

	dir := path
	for i := len(path) - 1; i >= 0; i -= 1 {
		if path[i] == '/' || path[i] == '\\' {
			dir = path[:i]
			break
		}
	}
	if len(dir) > 0 && len(dir) < len(path) {
		_ = os.make_directory_all(dir)
	}

	buf: [2048]u8
	n := 0
	for m in 0 ..< MODE_COUNT {
		for i in 0 ..< t.counts[m] {
			e := &t.entries[m][i]
			score_buf_append(buf[:], &n, score_name(e))
			score_buf_append(buf[:], &n, "|")
			score_buf_append_int(buf[:], &n, e.score)
			score_buf_append(buf[:], &n, "|")
			score_buf_append_int(buf[:], &n, e.wave)
			score_buf_append(buf[:], &n, "|")
			if e.completed {
				score_buf_append(buf[:], &n, "1")
			} else {
				score_buf_append(buf[:], &n, "0")
			}
			score_buf_append(buf[:], &n, "|")
			score_buf_append_int(buf[:], &n, e.players)
			score_buf_append(buf[:], &n, "|")
			score_buf_append_int(buf[:], &n, int(e.mode))
			score_buf_append(buf[:], &n, "\n")
		}
	}
	err := os.write_entire_file_from_string(path, string(buf[:n]))
	if err != nil do return false
	return true
}
