package game

import k2 "../karl2d"
import "base:runtime"
@(require) import "core:log"
@(require) import "core:sys/wasm/js"

DESKTOP_DEBUG :: ODIN_DEBUG && ODIN_OS != .JS

@(private = "file")
game: struct {
	app:           AppState,
	config:        ^ConfigSnapshot,
	audio:         AudioState,
	session_arena: runtime.Arena,
}

main :: proc() {
	when !ODIN_DEBUG && ODIN_OS != .JS {
		context.logger = log.create_console_logger(.Info)
		defer log.destroy_console_logger(context.logger)
	}

	init()
	defer shutdown()
	for step() {}
}

init :: proc() {
	options: k2.Init_Options
	when ODIN_OS == .JS do options.window_mode = .Windowed_Resizable
	k2.init(WINDOW_WIDTH, WINDOW_HEIGHT, "Job Hunt Simulator", options)
	when ODIN_OS == .JS {
		// Karl2D keeps only the sign of each web wheel event
		js.add_event_listener("webgl-canvas", .Wheel, nil, proc(e: js.Event) {
			mail, open := &game.app.scene.(GameOverMenuState)
			if !open || .Control in k2.get_held_modifiers() do return
			mail.scroll.wheel[e.wheel.delta_mode] += f32(e.wheel.delta.y)
		})
	}
	game.config = game_config_load(context.allocator)
	game.audio = audio_init()
	app_init(&game.app, game.config.value, runtime.arena_allocator(&game.session_arena))
}

step :: proc() -> bool {
	if !k2.update() do return false
	defer free_all(context.temp_allocator)
	audio_update(game.audio)

	for event in k2.get_events() {
		if _, lost := event.(k2.Event_Window_Unfocused); lost {
			app_on_focus_lost(&game.app)
		}
	}

	// A suspended tab can resume with an entire wave's worth of elapsed time
	dt := min(k2.get_frame_time(), 0.1)
	camera := game_camera()
	when ODIN_OS == .JS {
		k2.clear(CHARCOAL)
		// A collapsed iframe can require hundreds of thousands of subpixel tiles
		if camera.zoom * game.config.value.background[.Wall].width < 1 do return true
	} else {
		k2.clear(CYAN)
	}
	k2.set_camera(camera)

	when DESKTOP_DEBUG {
		game.config = app_reload_config(&game.app, game.config, &game.audio)
	}
	allocator := runtime.arena_allocator(&game.session_arena)
	if app_frame(&game.app, game.config.value, &game.audio, allocator, dt) == .Quit do return false

	k2.present()
	return true
}

shutdown :: proc() {
	game_config_snapshot_destroy(game.config)
	runtime.arena_destroy(&game.session_arena)
	audio_destroy(game.audio)
	k2.shutdown()
}
