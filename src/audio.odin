package main

import "base:runtime"
import "core:c"
import "core:math"
import sdl "vendor:sdl2"

// Tiny procedural SFX synthesizer feeding SDL2's audio device via callback.
// No sample files: every sound is a short-lived synthesized voice.
// Voices layer a main oscillator with a sub oscillator, a detuned second
// oscillator, LFO tremolo, saturation drive and a short stereo echo tail
// for extra punch and depth (especially on the boss cues).

AUDIO_RATE :: 48000
AUDIO_CHANNELS :: 2
AUDIO_BUFFER :: 512
AUDIO_MAX_VOICES :: 32

AUDIO_ECHO_LEN :: 8192
AUDIO_ECHO_DELAY :: 6000

Sfx :: enum u8 {
	Shoot,
	Pop,
	BigPop,
	Hurt,
	Join,
	Start,
	Wave,
	GameOver,
	Hit,
	EnemyShoot,
	ShieldBlock,
	PlayerDown,
	WaveClear,
	Combo,
	BossSpawn,
	BossVolley,
	BossRing,
	BossSpiral,
	BossPod,
	BossPhase,
	BossDefeat,
}

Voice :: struct {
	active: bool,
	kind:   Sfx,
	t:      f32,
	phase:  f32,
	phase2: f32,
	dur:    f32,
	f0:     f32,
	f1:     f32,
	f2:     f32,
	peak:   f32,
	pan:    f32,
	seed:   u64,
	attack: f32,
	drive:  f32,
	sub_wt: f32,
	lfo_f:  f32,
	lfo_wt: f32,
}

AudioState :: struct {
	device: sdl.AudioDeviceID,
	ok:     bool,
	voices: [AUDIO_MAX_VOICES]Voice,
	master: f32,
}

AUDIO: AudioState
ECHO_BUF: [AUDIO_ECHO_LEN]f32
ECHO_POS: int

audio_init :: proc() -> bool {
	want: sdl.AudioSpec
	want.freq = AUDIO_RATE
	want.format = sdl.AUDIO_F32
	want.channels = AUDIO_CHANNELS
	want.samples = AUDIO_BUFFER
	want.callback = audio_callback

	got: sdl.AudioSpec
	dev := sdl.OpenAudioDevice(nil, false, &want, &got, sdl.AUDIO_ALLOW_ANY_CHANGE)
	if dev == 0 {
		return false
	}
	AUDIO.device = dev
	AUDIO.ok = true
	AUDIO.master = 0.55
	for i in 0 ..< AUDIO_ECHO_LEN {
		ECHO_BUF[i] = 0
	}
	ECHO_POS = 0
	sdl.PauseAudioDevice(dev, false)
	return true
}

audio_quit :: proc() {
	if AUDIO.device != 0 {
		sdl.CloseAudioDevice(AUDIO.device)
		AUDIO.device = 0
	}
	AUDIO.ok = false
}

// sfx triggers a one-shot synthesized sound. pan is -1..1, peak 0..1.
sfx :: proc(kind: Sfx, pan: f32 = 0.0, peak: f32 = 1.0) {
	if !AUDIO.ok do return
	sdl.LockAudioDevice(AUDIO.device)
	slot := -1
	for i in 0 ..< AUDIO_MAX_VOICES {
		if !AUDIO.voices[i].active {
			slot = i
			break
		}
	}
	if slot >= 0 {
		v := &AUDIO.voices[slot]
		v^ = Voice{}
		v.active = true
		v.kind = kind
		v.pan = pan
		v.peak = peak
		v.seed = u64(slot + 1) * 2654435761 + 12345
		v.drive = 1.0
		switch kind {
		case .Shoot:
			v.dur = 0.09; v.f0 = 1600; v.f1 = 420; v.drive = 1.2
		case .Pop:
			v.dur = 0.24; v.f0 = 460; v.f1 = 65; v.drive = 1.4; v.sub_wt = 0.22; v.f2 = 920
		case .BigPop:
			v.dur = 0.55; v.f0 = 240; v.f1 = 34; v.drive = 1.8; v.sub_wt = 0.35; v.f2 = 480
		case .Hurt:
			v.dur = 0.34; v.f0 = 280; v.f1 = 55; v.drive = 1.4; v.sub_wt = 0.2
		case .Join:
			v.dur = 0.16; v.f0 = 520; v.f1 = 1040
		case .Start:
			v.dur = 0.50; v.f0 = 300; v.f1 = 1200; v.drive = 1.1; v.f2 = 600
		case .Wave:
			v.dur = 0.36; v.f0 = 440; v.f1 = 880; v.drive = 1.1
		case .GameOver:
			v.dur = 1.10; v.f0 = 330; v.f1 = 45; v.drive = 1.5; v.sub_wt = 0.3; v.lfo_f = 5; v.lfo_wt = 0.2
		case .Hit:
			v.dur = 0.10; v.f0 = 200; v.f1 = 90; v.drive = 1.2
		case .EnemyShoot:
			v.dur = 0.14; v.f0 = 900; v.f1 = 240; v.drive = 1.2
		case .ShieldBlock:
			v.dur = 0.16; v.f0 = 1350; v.f1 = 560; v.f2 = 2700; v.drive = 1.6; v.attack = 0.002
		case .PlayerDown:
			v.dur = 0.72; v.f0 = 330; v.f1 = 40; v.f2 = 660; v.drive = 2.0; v.sub_wt = 0.4; v.attack = 0.005
		case .WaveClear:
			v.dur = 0.50; v.f0 = 520; v.f1 = 1560; v.f2 = 780; v.drive = 1.1; v.lfo_f = 18; v.lfo_wt = 0.35; v.attack = 0.01
		case .Combo:
			v.dur = 0.14; v.f0 = 880; v.f1 = 1760; v.f2 = 1320; v.drive = 1.2
		case .BossSpawn:
			v.dur = 1.60; v.f0 = 62; v.f1 = 170; v.f2 = 124; v.drive = 2.4; v.sub_wt = 0.55; v.lfo_f = 6; v.lfo_wt = 0.3; v.attack = 0.06
		case .BossVolley:
			v.dur = 0.36; v.f0 = 170; v.f1 = 42; v.f2 = 340; v.drive = 2.6; v.sub_wt = 0.55; v.attack = 0.003
		case .BossRing:
			v.dur = 0.75; v.f0 = 130; v.f1 = 46; v.f2 = 260; v.drive = 2.0; v.sub_wt = 0.45; v.lfo_f = 32; v.lfo_wt = 0.45; v.attack = 0.03
		case .BossSpiral:
			v.dur = 0.14; v.f0 = 780; v.f1 = 250; v.f2 = 1560; v.drive = 1.7; v.sub_wt = 0.15
		case .BossPod:
			v.dur = 0.42; v.f0 = 540; v.f1 = 88; v.f2 = 1080; v.drive = 2.2; v.sub_wt = 0.42; v.attack = 0.003
		case .BossPhase:
			v.dur = 1.30; v.f0 = 220; v.f1 = 30; v.f2 = 440; v.drive = 2.8; v.sub_wt = 0.6; v.lfo_f = 7; v.lfo_wt = 0.35; v.attack = 0.004
		case .BossDefeat:
			v.dur = 2.30; v.f0 = 150; v.f1 = 22; v.f2 = 300; v.drive = 3.0; v.sub_wt = 0.55; v.lfo_f = 11; v.lfo_wt = 0.5; v.attack = 0.004
		}
	}
	sdl.UnlockAudioDevice(AUDIO.device)
}

hash_noise :: proc(seed: u64, t: f32) -> f32 {
	x := seed ~ (u64(t * 32000.0) * 2654435761)
	x = (x ~ (x >> 13)) * 1274126177
	x = x ~ (x >> 16)
	return (f32(x & 0xFFFF) / 32767.5) - 1.0
}

audio_callback :: proc "c" (userdata: rawptr, stream: [^]u8, len: c.int) {
	context = runtime.default_context()
	samples := int(len) / (2 * size_of(f32))
	out := ([^]f32)(stream)
	dt := 1.0 / f32(AUDIO_RATE)

	for si in 0 ..< samples {
		l: f32 = 0
		r: f32 = 0
		for vi in 0 ..< AUDIO_MAX_VOICES {
			v := &AUDIO.voices[vi]
			if !v.active do continue
			t := v.t
			if t >= v.dur {
				v.active = false
				continue
			}
			u := t / v.dur
			freq := v.f0 * math.pow(v.f1 / v.f0, u)
			v.phase += freq * dt
			ph := v.phase - math.floor(v.phase)

			sq := f32(1.0) if ph < 0.5 else f32(-1.0)
			saw := ph * 2.0 - 1.0
			sinv := math.sin(ph * TAU)
			sub := math.sin(ph * TAU * 0.5)
			noise := hash_noise(v.seed, t)

			sin2: f32 = 0
			if v.f2 > 0 {
				v.phase2 += v.f2 * (1.0 - 0.55 * u) * dt
				ph2 := v.phase2 - math.floor(v.phase2)
				sin2 = math.sin(ph2 * TAU)
			}

			atk := v.attack if v.attack > 0 else f32(0.004)
			env := math.min(t / atk, 1.0) * math.pow(1.0 - u, 1.55)
			if v.lfo_wt > 0 {
				lfo := math.sin(t * v.lfo_f * TAU)
				env *= 1.0 - v.lfo_wt * (0.5 + 0.5 * lfo)
			}

			val: f32 = 0
			switch v.kind {
			case .Shoot:      val = sq * 0.50 + sinv * 0.45
			case .Pop:        val = sinv * 0.50 + noise * 0.40 + sin2 * 0.16
			case .BigPop:     val = sinv * 0.45 + noise * 0.45 + sq * 0.18 + sin2 * 0.16
			case .Hurt:       val = saw * 0.50 + noise * 0.45
			case .Join:       val = sq * 0.50 + sinv * 0.50
			case .Start:      val = sinv * 0.55 + sq * 0.30 + sin2 * 0.20
			case .Wave:       val = sinv * 0.55 + sq * 0.25 + sin2 * 0.20
			case .GameOver:   val = sq * 0.45 + saw * 0.40 + sin2 * 0.20
			case .Hit:        val = noise * 0.60 + sq * 0.30
			case .EnemyShoot: val = saw * 0.45 + sq * 0.35
			case .ShieldBlock: val = sinv * 0.45 + sin2 * 0.40 + sq * 0.25 + noise * 0.15
			case .PlayerDown:  val = saw * 0.55 + sq * 0.35 + sin2 * 0.20 + noise * 0.20
			case .WaveClear:   val = sinv * 0.50 + sin2 * 0.35 + sq * 0.20
			case .Combo:       val = sinv * 0.55 + sin2 * 0.40
			case .BossSpawn:   val = saw * 0.40 + noise * 0.35 + sin2 * 0.30 + sq * 0.15
			case .BossVolley:  val = sq * 0.35 + saw * 0.30 + noise * 0.30 + sin2 * 0.20
			case .BossRing:    val = sinv * 0.35 + noise * 0.30 + sin2 * 0.30 + saw * 0.15
			case .BossSpiral:  val = saw * 0.40 + sq * 0.35 + sin2 * 0.25
			case .BossPod:     val = noise * 0.45 + sinv * 0.35 + sin2 * 0.30
			case .BossPhase:   val = saw * 0.35 + noise * 0.35 + sinv * 0.30 + sin2 * 0.30
			case .BossDefeat:  val = noise * 0.45 + saw * 0.35 + sinv * 0.25 + sin2 * 0.30
			}

			// Punchy transient click on the heavy boss hits.
			if v.kind == .BossVolley || v.kind == .BossPhase || v.kind == .BossDefeat || v.kind == .BossPod {
				val += noise * math.exp(-t * 90.0) * 1.1
			}
			if v.sub_wt > 0 do val += sub * v.sub_wt
			val = math.tanh(val * v.drive)

			v.t += dt
			g := val * env * v.peak * AUDIO.master
			l += g * (1.0 - math.max(v.pan, 0.0) * 0.6)
			r += g * (1.0 + math.min(v.pan, 0.0) * 0.6)
		}

		// Short feedback echo tail for depth.
		read_pos := (ECHO_POS - AUDIO_ECHO_DELAY + AUDIO_ECHO_LEN) % AUDIO_ECHO_LEN
		wet := ECHO_BUF[read_pos]
		ECHO_BUF[ECHO_POS] = math.tanh((l + r) * 0.4 + wet * 0.30)
		ECHO_POS = (ECHO_POS + 1) % AUDIO_ECHO_LEN
		l += wet * 0.26
		r += wet * 0.26

		out[si * 2] = math.tanh(l * 1.15) * 0.75
		out[si * 2 + 1] = math.tanh(r * 1.15) * 0.75
	}
}
