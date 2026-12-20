package game

import k2 "../karl2d"
import "base:runtime"

main :: proc() {
	k2.init(WINDOW_WIDTH, WINDOW_HEIGHT, "Don't forget to drink some water")

	session_arena: runtime.Arena
	session_allocator := runtime.arena_allocator(&session_arena)
	config := game_config_load(context.allocator)
	audio := audio_init()

	defer {
		game_config_snapshot_destroy(config)
		runtime.arena_destroy(&session_arena)
		audio_destroy(audio)
		k2.shutdown()
	}

	app: AppState
	app_init(&app, config.value, session_allocator)

	for k2.update() {
		audio_update(audio)
		defer free_all(context.temp_allocator)

		dt := k2.get_frame_time()
		k2.clear(k2.LIGHT_BLUE)
		set_game_camera()

		config = app_reload_config(&app, config, &audio)
		if app_frame(&app, config.value, &audio, session_allocator, dt) == .Quit do break

		k2.present()
	}
}
