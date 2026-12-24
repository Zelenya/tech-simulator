package game

import k2 "../karl2d"
import "base:runtime"

DESKTOP_DEBUG :: ODIN_DEBUG && ODIN_OS != .JS

@(private = "file")
game: struct {
	app:           AppState,
	config:        ^ConfigSnapshot,
	audio:         AudioState,
	session_arena: runtime.Arena,
}

main :: proc() {
	init()
	defer shutdown()
	for step() {}
}

init :: proc() {
	options: k2.Init_Options
	when ODIN_OS == .JS do options.window_mode = .Windowed_Resizable
	k2.init(WINDOW_WIDTH, WINDOW_HEIGHT, "Job Hunt Simulator", options)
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

	dt := k2.get_frame_time()
	camera := game_camera()
	when ODIN_OS == .JS {
		// A suspended tab can resume with an entire wave's worth of elapsed time
		dt = min(dt, 0.1)
		k2.clear(k2.BLACK)
		if camera.zoom <= 0 do return true
		k2.set_scissor_rect(k2.rect_from_pos_size(camera.offset, game_screen_size() * camera.zoom))
	} else {
		k2.clear(k2.LIGHT_BLUE)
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
