package game

import k2 "../karl2d"
import "base:runtime"
import "core:fmt"
@(require) import "core:os"

AppState :: struct {
	scene:   Scene,
	overlay: Overlay,
	session: Session,
}

PlayingScreen :: struct {}

GameOverMenuState :: struct {
	selected: MenuRowIndex,
	saved:    bool,
}

Scene :: union {
	TitleMenuState,
	WaveMenu(Difficulty),
	PlayingScreen,
	WaveMenu(ModifierKind),
	GameOverMenuState,
}

PauseMenuState :: struct {
	selected: MenuRowIndex,
}

SettingsOverlay :: struct {
	controls:        SettingsMenuState,
	return_to_pause: bool,
}

Overlay :: union {
	PauseMenuState,
	SettingsOverlay,
}

app_init :: proc(app: ^AppState, config: GameConfig, allocator: runtime.Allocator) {
	when ODIN_DEBUG {
		if session, loaded := debug_session_init(allocator, config).?; loaded {
			fmt.printfln("Loaded a game session from snapshot")
			app.session = session
			app.scene = PlayingScreen{}
			app.overlay = PauseMenuState {
				selected = FIRST_MENU_ROW,
			}
			return
		}
	}
	app.scene = menu_title_init()
}

@(require_results)
app_reload_config :: proc(
	app: ^AppState,
	current: ^ConfigSnapshot,
	audio: ^AudioState,
) -> ^ConfigSnapshot {
	// Reloading rebuilds the scene. Keep a paused frame and a confirmed pick intact.
	if app.overlay != nil do return current
	if picker, ok := app.scene.(WaveMenu(ModifierKind)); ok && picker.pick_elapsed != nil do return current

	candidate, status := game_config_reload(current)
	if status != .ReadyToReload do return current

	session := &app.session
	#partial switch _ in app.scene {
	case PlayingScreen, WaveMenu(ModifierKind):
		required_waves := len(session.modifier_picks) + 1
		if _, picking := app.scene.(WaveMenu(ModifierKind)); picking do required_waves += 1

		if issue, rejected := game_reload_check(candidate.value, session, required_waves).?;
		   rejected {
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
			game_config_snapshot_destroy(candidate)
			return current
		}
	}

	config := candidate.value
	audio_apply_sound_settings(audio^, config.sounds)
	switch &scene in app.scene {
	case WaveMenu(Difficulty):
		scene = wave_menu_init(config.cards, config.difficulties)
	case WaveMenu(ModifierKind):
		game_reload(config, session)
		scene = wave_modifier_init(config, len(session.modifier_picks))
	case PlayingScreen:
		game_reload(config, session)
	case TitleMenuState, GameOverMenuState, nil:
	}
	game_config_snapshot_destroy(current)
	return candidate
}

AppFrameResult :: enum {
	KeepRunning,
	Quit,
}

@(require_results)
app_frame :: proc(
	app: ^AppState,
	config: GameConfig,
	audio: ^AudioState,
	allocator: runtime.Allocator,
	dt: f32,
) -> AppFrameResult {
	if app.overlay != nil {
		switch &scene in app.scene {
		case PlayingScreen:
			game_draw(config, app.session)
		case WaveMenu(ModifierKind):
			wave_menu_draw(config, app.session, scene)
		case TitleMenuState:
			game_background_draw(config, 0)
		case WaveMenu(Difficulty), GameOverMenuState, nil:
			unreachable()
		}
		k2.draw_rect_vec({}, game_screen_size(), {41, 39, 60, 124})
	}

	switch &overlay in app.overlay {
	case PauseMenuState:
		action := menu_pause(config.fonts, &overlay.selected)
		return app_menu_action(app, action, config, allocator)
	case SettingsOverlay:
		audio_settings := audio.settings
		if menu_settings(config.fonts, &overlay.controls, &audio_settings) {
			app_close_settings(app, overlay)
		}
		audio_set_settings(audio, audio_settings, config.sounds)
		return .KeepRunning
	case nil:
	}

	// The "actual" scene (game state):
	session := &app.session
	switch &scene in app.scene {

	case TitleMenuState:
		action := menu_title(config, &scene, dt)
		return app_menu_action(app, action, config, allocator)

	case WaveMenu(Difficulty):
		escape := scene.pick_elapsed == nil && k2.key_went_down(.Escape)
		choice, picked := (wave_menu_update(&scene, config.sounds, dt) if !escape else nil).?
		wave_menu_draw(config, game_starting_state(config, .Easy), scene)
		if picked {
			session^ = game_init(allocator, config, choice)
			session.tutorial_timer = TUTORIAL_DURATION
			app.scene = PlayingScreen{}
		} else if escape {
			app.scene = menu_title_init()
		}

	case WaveMenu(ModifierKind):
		escape := k2.key_went_down(.Escape)
		choice, picked := (wave_menu_update(&scene, config.sounds, dt) if !escape else nil).?

		wave_menu_draw(config, session^, scene)
		if picked {
			wave_next(config, session, choice)
			app.scene = PlayingScreen{}
		} else if escape {
			app.overlay = PauseMenuState {
				selected = FIRST_MENU_ROW,
			}
		}

	case PlayingScreen:
		switch game_update(config, session, dt) {
		case .Continue:
		case .ChooseModifier:
			app.scene = wave_modifier_init(config, len(session.modifier_picks))
		case .Pause:
			app.overlay = PauseMenuState {
				selected = FIRST_MENU_ROW,
			}
		case .GameOver:
			app.scene = GameOverMenuState {
				selected = FIRST_MENU_ROW,
			}
		}
		game_draw(config, session^)

	case GameOverMenuState:
		action := menu_gameover(config.fonts, &scene.selected, session.score, scene.saved)
		when ODIN_DEBUG {
			if action == .SaveRun && !scene.saved {
				snapshot := game_snapshot_from_session(session^)
				if err := snapshot_save_history(snapshot); err != nil {
					fmt.eprintln(err)
				} else {
					scene.saved = true
					fmt.println("Saved snapshot to history")
				}
			}
		}
		return app_menu_action(app, action, config, allocator)
	case nil:
		unreachable()
	}
	return .KeepRunning
}

app_menu_action :: proc(
	app: ^AppState,
	action: MenuAction,
	config: GameConfig,
	allocator: runtime.Allocator,
) -> AppFrameResult {
	switch action {
	case .NoAction, .SaveRun:
	case .Continue:
		app.overlay = nil
	case .NewRun:
		free_all(allocator)
		app.session = {}
		app.overlay = nil
		app.scene = wave_menu_init(config.cards, config.difficulties)
	case .Settings:
		app_open_settings(app)
	case .Quit:
		return .Quit
	}
	return .KeepRunning
}

app_open_settings :: proc(app: ^AppState) {
	_, paused := app.overlay.(PauseMenuState)
	#partial switch &title in app.scene {
	case TitleMenuState:
		title.selected = FIRST_MENU_ROW
	}
	app.overlay = SettingsOverlay {
		return_to_pause = paused,
	}
}

app_close_settings :: proc(app: ^AppState, settings: SettingsOverlay) {
	if settings.return_to_pause {
		app.overlay = PauseMenuState {
			selected = FIRST_MENU_ROW,
		}
	} else {
		app.overlay = nil
	}
}


when ODIN_DEBUG {
	debug_session_init :: proc(
		allocator: runtime.Allocator,
		config: GameConfig,
	) -> Maybe(Session) {
		if !os.is_file(DEV_SNAPSHOT_PATH) do return nil
		snapshot, snapshot_err := snapshot_load(DEV_SNAPSHOT_PATH)
		if snapshot_err != nil {
			fmt.eprintln(snapshot_err)
			return nil
		}
		defer delete(snapshot.modifier_picks)
		session, session_err := game_session_from_snapshot(allocator, config, snapshot)
		if session_err != nil {
			fmt.eprintln(session_err)
			return nil
		}
		return session
	}
}
