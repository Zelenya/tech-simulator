package game

import k2 "../karl2d"
import "base:runtime"
import "core:fmt"
@(require) import "core:os"

main :: proc() {
	k2.init(WINDOW_WIDTH, WINDOW_HEIGHT, "Don't forget to drink some water")

	memory: AppMemory
	memory_init(&memory)

	current_config: ^ConfigSnapshot = game_config_load(context.allocator)
	config := current_config.value

	game_state := GameState.TitleMenu
	resume_state := GameState.Playing
	settings_return_state := GameState.TitleMenu
	menu_selection := FIRST_MENU_ROW
	title_papers := menu_papers_init()
	run_saved := false
	settings_menu: SettingsMenuState
	session: Session
	difficulty_menu: WaveMenu(Difficulty)
	modifier_menu: WaveMenu(ModifierKind)

	audio := audio_init()
	when ODIN_DEBUG {
		debug_session, loaded := debug_session_init(memory, config).?
		if loaded {
			fmt.printfln("Loaded a game session from snapshot")
			session = debug_session
			game_state = .PauseMenu
		}
	}

	game_loop: for k2.update() {
		audio_update(audio)
		defer free_all(context.temp_allocator)

		dt := k2.get_frame_time()
		k2.clear(k2.LIGHT_BLUE)
		set_game_camera()

		// Hot config reload:
		config_candidate, config_status := game_config_reload(current_config)
		if config_status == .ReadyToReload {
			reload_state := game_state
			if reload_state == .SettingsMenu do reload_state = settings_return_state
			if reload_state == .PauseMenu do reload_state = resume_state
			#partial switch reload_state {
			case .Playing, .ModifierSelection:
				required_waves := len(session.modifier_picks) + 1
				if reload_state == .ModifierSelection do required_waves += 1

				issue, rejected := game_reload_check(
					config_candidate.value,
					&session,
					required_waves,
				).?

				if rejected {
					switch reason in issue {
					case ReloadMissingWaves:
						fmt.eprintfln(
							"Config reload rejected: need %v waves, got %v",
							reason.required,
							reason.available,
						)
					case ReloadMissingItem:
						fmt.eprintfln(
							"Config reload rejected: pending spawn requires item %v",
							reason.kind,
						)
					}
					game_config_snapshot_destroy(config_candidate)
					config_candidate = nil
				}
			}

			if config_candidate != nil {
				previous := current_config
				current_config = config_candidate
				config = current_config.value
				audio_apply_sound_settings(audio, config.sounds)
				switch reload_state {
				case .DifficultySelection:
					difficulty_menu = wave_menu_init(config.cards, config.difficulties)
				case .ModifierSelection:
					game_reload(config, &session)
					// Note that this reshuffles the cards
					modifier_menu = wave_modifier_init(config, len(session.modifier_picks))
				case .Playing:
					game_reload(config, &session)
				case .GameOver, .TitleMenu, .PauseMenu, .SettingsMenu:
				}
				game_config_snapshot_destroy(previous)
			}
		}

		switch game_state {
		case .DifficultySelection:
			back := k2.key_went_down(.Escape)
			choice, picked := (wave_menu_update(Difficulty, &difficulty_menu) if !back else nil).?
			if picked {
				session = game_init(memory.session, config, choice)
				game_state = .Playing
			} else {
				wave_menu_draw(Difficulty, config.cards, config.fonts, difficulty_menu)
				if back do game_state = .TitleMenu
			}

		case .ModifierSelection:
			pausing := k2.key_went_down(.Escape)
			choice, picked := (wave_menu_update(ModifierKind, &modifier_menu) if !pausing else nil).?
			if picked {
				game_state = wave_next(config, &session, choice)
			} else {
				wave_menu_draw(ModifierKind, config.cards, config.fonts, modifier_menu)
				if pausing {
					resume_state = .ModifierSelection
					game_state = .PauseMenu
				}
			}

		case .Playing:
			next_state := game_update(config, &session, dt)
			if next_state == .ModifierSelection {
				modifier_menu = wave_modifier_init(config, len(session.modifier_picks))
			} else if next_state == .PauseMenu {
				resume_state = .Playing
			}
			game_state = next_state
			game_draw(config, session)
			effects_restore_camera(session.effects)

		case .TitleMenu, .PauseMenu, .GameOver:
			action: MenuAction
			#partial switch game_state {
			case .TitleMenu:
				action = menu_title(config, &menu_selection, &title_papers, dt)
			case .PauseMenu:
				action = menu_pause(config.fonts, &menu_selection)
			case .GameOver:
				action = menu_gameover(config.fonts, &menu_selection, session.score, run_saved)
			}
			switch action {
			case .NoAction:
			case .Continue:
				menu_selection = FIRST_MENU_ROW
				game_state = resume_state
			case .NewRun:
				menu_selection = FIRST_MENU_ROW
				run_saved = false
				difficulty_menu = prepare_new_run(config, &session, memory.session)
				game_state = .DifficultySelection
			case .Settings:
				menu_selection = FIRST_MENU_ROW
				settings_return_state = game_state
				settings_menu = {}
				game_state = .SettingsMenu
			case .Quit:
				break game_loop
			case .SaveRun:
				when ODIN_DEBUG {
					if !run_saved {
						snapshot := game_snapshot_from_session(session)
						if err := snapshot_save_history(snapshot); err != nil {
							fmt.eprintln(err)
						} else {
							run_saved = true
							fmt.println("Saved snapshot to history")
						}
					}
				}
			}

		case .SettingsMenu:
			settings := audio.settings
			if menu_settings(config.fonts, &settings_menu, &settings) {
				game_state = settings_return_state
			}
			audio_set_settings(&audio, settings, config.sounds)
		}
		k2.present()
	}

	// Clean up:
	game_config_snapshot_destroy(current_config)
	free_all(memory.session)
	audio_destroy(audio)
	k2.shutdown()
}

@(private = "file")
prepare_new_run :: proc(
	config: GameConfig,
	session: ^Session,
	allocator: runtime.Allocator,
) -> WaveMenu(Difficulty) {
	free_all(allocator)
	session^ = {}
	return wave_menu_init(config.cards, config.difficulties)
}

when ODIN_DEBUG {
	debug_session_init :: proc(memory: AppMemory, config: GameConfig) -> Maybe(Session) {
		if !os.is_file(DEV_SNAPSHOT_PATH) do return nil
		snapshot, snapshot_err := snapshot_load(DEV_SNAPSHOT_PATH)
		if snapshot_err != nil {
			fmt.eprintln(snapshot_err)
			return nil
		}
		defer delete(snapshot.modifier_picks)
		session, session_err := game_session_from_snapshot(memory.session, config, snapshot)
		if session_err != nil {
			fmt.eprintln(session_err)
			return nil
		}
		return session
	}
}
