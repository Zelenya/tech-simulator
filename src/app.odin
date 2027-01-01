package game

import k2 "../karl2d"
import "base:runtime"
import "core:fmt"
import "core:math/rand"

Percent :: distinct u8

percent_scale :: proc(value: Percent) -> f32 {
	return f32(value) / 100
}

AppState :: struct {
	scene:          Scene,
	overlay:        Overlay,
	background:     BackgroundLayout,
	session:        Session,
	best_score:     Maybe(u32),
	next_tip:       int,
	keyboard_speed: Percent,
}

PlayingScreen :: struct {}

GameOverMenuState :: struct {
	selected: MenuRowIndex,
	saved:    bool,
	new_best: bool,
	scroll:   MailScroll,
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

RestartState :: struct {
	paused_scene: Scene,
}

Overlay :: union {
	RestartState,
	PauseMenuState,
	SettingsMenuState,
}

app_finish_run :: proc(app: ^AppState) {
	previous, played := app.best_score.?
	record := !played || app.session.score > previous
	if record do app.best_score = app.session.score
	app.scene = GameOverMenuState {
		new_best = record,
	}
}

app_init :: proc(app: ^AppState, config: GameConfig, allocator: runtime.Allocator) {
	app.keyboard_speed = 100
	when DESKTOP_DEBUG {
		if session, loaded := debug_session_init(allocator, config).?; loaded {
			fmt.printfln("Loaded a game session from snapshot")
			app_begin_session(app, config, session)
			app_pause(app)
			return
		}
	}
	app.background = game_background_init(config, rand.uint32())
	app.scene = menu_title_init()
}

@(private = "file")
app_begin_session :: proc(app: ^AppState, config: GameConfig, session: Session) {
	app.session = session
	app.background = game_background_init(config, session.seed)
	app.scene = PlayingScreen{}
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

		if len(candidate.value.waves) < required_waves {
			fmt.eprintfln(
				"Config reload rejected: need %v waves, got %v",
				required_waves,
				len(candidate.value.waves),
			)
			game_config_snapshot_destroy(candidate)
			return current
		}
	}

	config := candidate.value
	app.background = game_background_init(config, app.background.seed)
	audio_apply_sound_settings(audio^, config.sounds)
	switch &scene in app.scene {
	case WaveMenu(Difficulty):
		scene = wave_menu_init(config)
	case WaveMenu(ModifierKind):
		game_reload(config, session)
		scene = wave_modifier_init(config, len(session.modifier_picks), session.lives)
	case PlayingScreen:
		game_reload(config, session)
	case TitleMenuState, GameOverMenuState, nil:
	}
	game_config_snapshot_destroy(current)
	return candidate
}

@(private = "file")
app_can_pause :: proc(app: ^AppState) -> bool {
	if app.overlay != nil do return false
	#partial switch _ in app.scene {
	case PlayingScreen, WaveMenu(ModifierKind):
		return true
	}
	return false
}

@(private = "file")
app_pause :: proc(app: ^AppState) {
	app.session.effects.feedback = {}
	app.overlay = PauseMenuState{}
}

app_on_focus_lost :: proc(app: ^AppState) {
	if settings, ok := &app.overlay.(SettingsMenuState); ok {
		settings.grab_offset = nil
	}

	if scene, choosing := &app.scene.(WaveMenu(Difficulty)); choosing {
		scene.pick_elapsed = nil
	} else if app_can_pause(app) {
		app_pause(app)
	}
}

@(private = "file")
app_open_difficulty :: proc(app: ^AppState, menu: WaveMenu(Difficulty)) {
	if _, paused := app.overlay.(PauseMenuState); paused {
		app.overlay = RestartState {
			paused_scene = app.scene,
		}
	}
	app.scene = menu
}

@(private = "file")
app_return_to_menu :: proc(app: ^AppState, allocator: runtime.Allocator) {
	if restart, ok := app.overlay.(RestartState); ok {
		app.scene = restart.paused_scene
		app_pause(app)
	} else {
		free_all(allocator)
		app.session = {}
		app.overlay = nil
		app.scene = menu_title_init()
	}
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
	if k2.key_went_down(.Escape) && app_can_pause(app) {
		app_pause(app)
		app_draw_menu_backdrop(app, config, dt)
		return .KeepRunning
	}

	session := &app.session
	if _, playing := app.scene.(PlayingScreen); playing && app.overlay == nil {
		update := game_update(config, session, dt, percent_scale(app.keyboard_speed))
		game_draw(config, app.background, session^)
		switch update {
		case .Continue:
		case .ChooseModifier:
			app.scene = wave_modifier_init(config, len(session.modifier_picks), session.lives)
		case .GameOver:
			app_finish_run(app)
		}
		return .KeepRunning
	}

	// Note: A hit on the last frame of a wave can carry into the card picker or game over
	if app.overlay == nil do effects_update_feedback(config.effects, &session.effects, dt)

	// We need to know the selection to show correct life count
	if _, choosing := app.scene.(WaveMenu(Difficulty)); !choosing {
		app_draw_menu_backdrop(app, config, dt)
	}
	switch &overlay in app.overlay {
	case PauseMenuState:
		action := menu_pause(config.fonts, &overlay.selected)
		return app_menu_action(app, action, config, allocator)
	case SettingsMenuState:
		audio_settings := audio.settings
		if menu_settings(config.fonts, &overlay, &audio_settings, &app.keyboard_speed) {
			if title, from_title := &app.scene.(TitleMenuState); from_title {
				title.selected = FIRST_MENU_ROW
				app.overlay = nil
			} else {
				app_pause(app)
			}
		}
		audio_set_settings(audio, audio_settings, config.sounds)
		return .KeepRunning
	case RestartState, nil:
	}

	switch &scene in app.scene {
	case TitleMenuState:
		action := menu_title(config.fonts, &scene.selected)
		return app_menu_action(app, action, config, allocator)

	case WaveMenu(Difficulty):
		escape := scene.pick_elapsed == nil && k2.key_went_down(.Escape)
		choice, picked := (wave_menu_update(&scene, config.sounds, dt) if !escape else nil).?
		app_draw_menu_backdrop(app, config, dt)
		wave_menu_draw_cards(config, scene)
		if picked {
			free_all(allocator)
			app.overlay = nil
			run := game_init(allocator, config, choice)
			run.tutorial = Tutorial {
				index     = app.next_tip,
				time_left = TUTORIAL_DURATION,
			}
			// Show the rules and controls once per launch, then cycle through the jokes.
			app.next_tip += 1
			if app.next_tip == len(TUTORIALS) do app.next_tip = 2
			app_begin_session(app, config, run)
		} else if escape {
			app_return_to_menu(app, allocator)
		}

	case WaveMenu(ModifierKind):
		if len(scene.cards) == 0 {
			// Count the wave as completed without applying a modifier.
			append(&session.modifier_picks, ModifierKind.Continue)
			game_session_rebuild(config, session)
			session.wave_timer = 0
			session.ai_deferred = false
			app.scene = PlayingScreen{}
			return .KeepRunning
		}
		choice, picked := wave_menu_update(&scene, config.sounds, dt).?
		wave_menu_draw_cards(config, scene)
		if picked {
			wave_next(config, session, choice)
			app.scene = PlayingScreen{}
		}

	case GameOverMenuState:
		effects_hearts_draw(config.hud, session.lives, session.effects.heart_timers)
		action := menu_gameover(config, &scene, session, app.best_score.?, dt)
		when DESKTOP_DEBUG {
			if action == .SaveRun && !scene.saved {
				snapshot := game_snapshot_from_session(session^)
				if err := snapshot_save_history(snapshot); err != nil {
					fmt.eprintln(err)
				} else {
					scene.saved = true
					scene.selected = FIRST_MENU_ROW
					fmt.println("Saved snapshot to history")
				}
			}
		}
		return app_menu_action(app, action, config, allocator)
	case PlayingScreen, nil:
		unreachable()
	}
	return .KeepRunning
}

@(private = "file")
app_draw_menu_backdrop :: proc(app: ^AppState, config: GameConfig, dt: f32) {
	switch &scene in app.scene {
	case TitleMenuState, GameOverMenuState:
		game_background_draw(config, app.background)
		if title, ok := &app.scene.(TitleMenuState); ok && app.overlay == nil {
			menu_title_draw_papers(config, &title.papers, dt)
		}
	case WaveMenu(Difficulty):
		index := scene.selected.? or_else 0
		game_preview_draw(config, app.background, scene.cards[index].kind)
	case PlayingScreen:
		game_draw(config, app.background, app.session)
	case WaveMenu(ModifierKind):
		game_draw(config, app.background, app.session)
		// A paused card picker stays behind the dialog
		if app.overlay != nil do wave_menu_draw_cards(config, scene)
	case nil:
		unreachable()
	}
	k2.draw_rect_vec({}, game_screen_size(), MENU_BACKDROP)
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
		app_open_difficulty(app, wave_menu_init(config))
	case .MainMenu:
		app_return_to_menu(app, allocator)
	case .Settings:
		app.overlay = SettingsMenuState{}
	case .Quit:
		return .Quit
	}
	return .KeepRunning
}

when DESKTOP_DEBUG {
	debug_session_init :: proc(
		allocator: runtime.Allocator,
		config: GameConfig,
	) -> Maybe(Session) {
		path := dev_path(DEV_SNAPSHOT_PATH)
		if !dev_file_exists(path) do return nil
		snapshot, snapshot_err := snapshot_load(path)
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
