package main

import "core:fmt"
import "core:os"
import sdl "vendor:sdl2"

// Compile-time switch for the headless gameplay smoke test (autotest.odin).
// Build with -define:AUTOTEST=true.
AUTOTEST :: #config(AUTOTEST, false)

main :: proc() {
	if sdl.Init(sdl.INIT_VIDEO | sdl.INIT_AUDIO | sdl.INIT_GAMECONTROLLER) != 0 {
		fmt.eprintfln("SDL init failed: %s", sdl.GetError())
		os.exit(1)
	}
	defer sdl.Quit()

	window := sdl.CreateWindow("AI BASH", sdl.WINDOWPOS_UNDEFINED, sdl.WINDOWPOS_UNDEFINED,
		CANVAS_W, CANVAS_H, sdl.WINDOW_SHOWN | sdl.WINDOW_RESIZABLE)
	if window == nil {
		fmt.eprintfln("Window creation failed: %s", sdl.GetError())
		os.exit(1)
	}
	defer sdl.DestroyWindow(window)

	renderer := sdl.CreateRenderer(window, -1, sdl.RENDERER_ACCELERATED | sdl.RENDERER_PRESENTVSYNC)
	if renderer == nil {
		renderer = sdl.CreateRenderer(window, -1, sdl.RENDERER_SOFTWARE | sdl.RENDERER_TARGETTEXTURE)
	}
	if renderer == nil {
		fmt.eprintfln("Renderer creation failed: %s", sdl.GetError())
		os.exit(1)
	}
	defer sdl.DestroyRenderer(renderer)

	// Fixed logical canvas: SDL scales and letterboxes to any window size.
	sdl.RenderSetLogicalSize(renderer, CANVAS_W, CANVAS_H)

	game := Game{
		renderer = renderer,
		window = window,
		width = CANVAS_W,
		height = CANVAS_H,
		state = .Splash,
		running = true,
	}
	when AUTOTEST {
		game.state = .Title
	}
	game_init(&game)
	defer game_destroy(&game)

	when AUTOTEST {
		run_autotest(&game)
		return
	}

	run_loop(&game)
}
