package game

import k2 "../karl2d"

main :: proc() {
	k2.init(WINDOW_WIDTH, WINDOW_HEIGHT, "Don't forget to drink some water")

	memory: AppMemory
	memory_init(&memory)
	config := game_config_load(context.allocator)
	audio := audio_init()
	app: AppState
	app_init(&app, config.value, memory.session)

	for k2.update() {
		audio_update(audio)
		defer free_all(context.temp_allocator)

		dt := k2.get_frame_time()
		k2.clear(k2.LIGHT_BLUE)
		set_game_camera()

		config = app_reload_config(&app, config, &audio)
		if app_frame(&app, config.value, &audio, memory.session, dt) == .Quit do break

		k2.present()
	}
	game_config_snapshot_destroy(config)
	free_all(memory.session)
	audio_destroy(audio)
	k2.shutdown()
}
