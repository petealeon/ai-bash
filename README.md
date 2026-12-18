# AI BASH

![AI BASH gameplay screenshot](screenshot.png)

AI BASH is a 4-player, one-screen cooperative neon vector shooter. Grab up to
three friends on one keyboard and/or controllers, pick a mode, and hold fire:
shots auto-aim at the nearest bot while you dodge, weave, and clear waves in a
data-center arena. **Classic** is a 10-wave run ending in the Mainframe Core
boss; **Endless** keeps escalating with a returning boss and a Pang-style bonus
round after every tenth wave.

A group of nerdy programmers transferred themselves into a data center as neon
vector avatars to fight off the rogue AI bots that have taken over the
mainframe.

Built with **Odin** and **SDL2**. All in-game visuals (neon glow, pixel font,
vector characters, arena) and every sound effect are generated in code; the
only image asset is the cover art used for the splash screen. SFX only, no
music.

## Build & run

Tested with Odin `dev-2026-08` and SDL2.

Requirements (Linux build):

- [Odin](https://odin-lang.org/docs/install/) (`dev-2026-08` or newer)
- SDL2 development libraries
- `clang` (or `gcc`; `build.sh` falls back to a small `gcc` shim when `clang`
  is missing)

```bash
# Debian / Ubuntu
sudo apt install clang libsdl2-dev

# Fedora
sudo dnf install clang SDL2-devel

# Arch
sudo pacman -S clang sdl2
```

Then from the repository root:

```bash
./build.sh          # release build -> ./ai_bash
./ai_bash           # play
./build.sh check    # compile-check only
./build.sh autotest # headless gameplay smoke test -> ./ai_bash_autotest
./build.sh clean    # remove binaries
```

Run the autotest without a display or sound card:

```bash
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy ./ai_bash_autotest
```

The Odin code is platform-agnostic. `build.sh` and the steps above build on
Linux; `build.ps1` builds and packages on Windows (see below). macOS is not
currently packaged.

### Windows

Prebuilt Windows downloads are attached to
[GitHub Releases](https://github.com/petealeon/ai-bash/releases/latest):
`ai_bash-windows-x86_64.zip` contains `ai_bash.exe`, `SDL2.dll`, `README.md`,
and `LICENSE` at the root. Unzip it and run `ai_bash.exe` — no separate SDL2
install is needed.

To build from source on Windows you need Odin (which ships `SDL2.lib` and
`SDL2.dll` under `vendor\sdl2`) and a Visual Studio C++ build tools
environment (`link.exe` on `PATH`). From the repository root in PowerShell:

```powershell
.\build.ps1
```

The script compiles a release GUI executable with no console window, copies
`SDL2.dll` next to it from Odin's `vendor\sdl2` folder, and writes
`dist\ai_bash-windows-x86_64.zip`. It expects `odin.exe` and
`vendor\sdl2\SDL2.dll` to live in the same Odin directory.

## Releases

Pushing a `v*` tag runs `.github/workflows/release.yml` and publishes a GitHub
Release with:

- `ai_bash-windows-x86_64.zip` — Windows x64, `SDL2.dll` bundled
- `ai_bash-linux-x86_64.tar.gz` — Linux x64 (requires SDL2 installed)

The workflow can also be run manually from the Actions tab to produce the
archives as workflow artifacts. Both builds pin Odin `dev-2026-08`.

## Controls

Four players share one keyboard; up to four SDL game controllers pair 1:1 onto
P1/P2/P3/P4 in connection order (left stick / d-pad to move, A / X / RB / RT to
fire, Start to pause). Controllers are hot-pluggable: unplugging frees the
slot, and a new pad takes the next free slot. Keyboard and controller input
stay active together, so any mix of keyboard and pads works.

| Player | Move | Fire |
|---|---|---|
| **P1** (cyan) | `W A S D` | `SPACE` (or `LCTRL`) |
| **P2** (magenta) | Arrow keys | `ENTER` or `RSHIFT` |
| **P3** (green) | `I J K L` | `O` or `U` |
| **P4** (orange) | `T F G H` | `Y` or `V` |

Global: `F11` toggles fullscreen, `ESC` quits from the title screen, and `M`
cycles the game mode on the title screen (before anyone joins).

## How to play

Modes:

- **Classic**: 10 waves, ending with the Mainframe Core boss on wave 10.
- **Endless**: starts at wave 1 with a softer difficulty ramp and no wave cap.
  The Mainframe Core appears every 10th wave and defeating it continues the
  run; each boss cycle has more health. The wave after every boss (11, 21, 31,
  ...) is a Pang-style bonus round.

The game opens with an embedded cover-art splash screen followed by a
seven-slide vector intro based on `text/intro.txt`. Slides do not auto-advance:
press any movement or fire control (keyboard or controller) to move to the next
slide. Press `ESC` or controller Start to skip the intro, and press `I` on the
title screen to replay it.

Cheat codes (type on the title screen; each applies to the next run only):

- `BOSS` flashes the screen and starts the next run on wave 10 (Mainframe Core).
- `STRONG` flashes the screen and grants unlimited lives for the next run.

Runs started with a cheat active do not set a high score and cannot be saved
to the score board.

On the game-over / victory screen: type a name or team with the keyboard,
`BACKSPACE` deletes, `ENTER` saves the entry to the high score board, and `ESC`
skips saving.

### Gameplay

- **Title screen**: each player presses their fire key to join (READY). A 3
  second countdown starts once the first player joins; more players can join
  while it runs. `M` switches between Classic and Endless while nobody has
  joined.
- **Playing**: move and hold fire — shots auto-aim at the nearest bot (or fire
  straight ahead if none are near). `ESC` / `P` pauses.
- **Pang bonus round (Endless only)**: players are pinned to the bottom line
  and slide left/right only. Shots do not auto-lock: aim with the controller's
  right stick (keyboard aims straight up, or 45° left/right while holding that
  direction; hold up to move sideways and shoot straight up). Bouncing neon
  orbs split when shot (large → 2 medium → 2 small) and score combo points.
  Clearing the round awards `+500` bonus score and heals each standing player
  +1 HP (a bonus life) before normal waves resume.
- **Bots**: red dart Grunts, fast weaving orange Zippers (all waves), violet
  Spitters that keep their distance and shoot at you (wave 2+), and big crimson
  Brutes (wave 3+). They emerge in packs from the server racks and swarm the
  nearest living player.
- **Health**: 3 pips per player. A downed player is **rebooted** at the next
  wave clear if any teammate is still standing. If everyone is downed, game
  over.
- **Scoring**: kills chain a combo multiplier (up to x8) that lasts 2.5
  seconds; wave clear bonus is `wave * 50`.
- **Final boss**: wave 10 is the **Mainframe Core**, a huge stationary core
  guarded by orbiting shield pods (destroy all pods to expose the core). It
  fights in three phases — aimed spreads and slow bullet rings first, then
  minion summons and tighter volleys, then a continuous spiral barrage. Its
  health bar and phase thresholds show along the top of the arena. In Endless,
  the Core returns every 10th wave with more health.
- **Waves**: Classic has 10 waves and defeating the Mainframe Core completes the
  game ("AI BASHED"). Endless has no wave cap. Difficulty is reduced for
  smaller teams (solo 50% easier, 2 players 30%, 3 players 20%, 4 players
  baseline).
- **High scores**: the title screen lists the top 8 runs for the current mode
  with name, score, wave reached (or **AI BASHED** for a completed run), and
  the number of players who took part. Classic and Endless keep separate
  boards. The board persists at `~/.ai_bash/highscores.txt`.

## Layout

```
build.sh            Linux build helper: release / debug / check / autotest / clean
build.ps1           Windows build + package helper (bundles SDL2.dll)
.github/workflows/release.yml  builds release archives; publishes on v* tags
ai-bash-cover.png   cover art, embedded in the splash screen
screenshot.png      README gameplay screenshot (1920x1080, captured in-game)
text/intro.txt      intro slide copy
tools/clang         gcc forwarding shim for systems without clang
src/main.odin       entry: window, renderer, logical canvas scale
src/game.odin       game state machine, waves, bots, bullets, collisions, run loop
src/render.odin     vector characters, HUD, title / pause / game over screens
src/arena.odin      data-center room: floor grid, server racks, blinking LEDs
src/input.odin      4-player keyboard + hot-plugged gamepad polling
src/intro.odin      cover splash, story slides, intro playback
src/neon.odin       additive glow lines/polygons, scanline polygon fill
src/font.odin       procedural 5x7 pixel font
src/fx.odin         particles and floating score text
src/audio.odin      procedural SFX synth over the SDL2 audio callback
src/highscores.odin persistent top-runs board: ranking, text save/load
src/autotest.odin   headless gameplay smoke test (-define:AUTOTEST=true)
src/types.odin      Vec2, Rgba palette, math + formatting helpers
```

## Possible next steps

- A generative synth music bed.
- More bot types (splitter, shield drone) and additional boss variants.
- A dodge/dash ability and a shared overdrive meter.

## License

MIT © 2026 Peter Leonard. See [LICENSE](LICENSE).
