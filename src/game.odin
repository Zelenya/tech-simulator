package game

import k2 "../karl2d"
import "base:runtime"
import "core:container/queue"
import "core:fmt"
import "core:math"

GameState :: enum {
	DifficultySelection,
	ModifierSelection,
	Playing,
	TitleMenu,
	PauseMenu,
	SettingsMenu,
	GameOver,
}

GameRules :: struct {
	good_catch_magnet:              f32,
	good_catch_margin:              f32,
	item_speed:                     f32,
	score_base:                     f32,
	item_hidden_until_screen_ratio: Maybe(f32),
	item_preference:                Maybe(ItemKind),
	item_movement:                  ItemMovement,
	item_spawn_interval:            f32,
	item_normal_cap:                u8,
	// TODO: Not sure this is the right place for it
	// Revisit when cleaning up the pools of items
	item_hard_cap:                  u8,
	show_score:                     bool,
	item_damage_immune:             bool,
	final_mode:                     bool,
}

ItemOutcomeSummary :: struct {
	score_delta:      f32,
	score_multiplier: f32,
	combo_after:      u32,
	lives_delta:      i8,
}

game_rules_build :: proc(
	config: GameConfig,
	difficulty: Difficulty,
	modifier_picks: []ModifierKind,
) -> GameRules {
	assert(len(modifier_picks) < len(config.waves))

	settings := config.difficulties[difficulty]
	rules := GameRules {
		good_catch_magnet              = 1,
		good_catch_margin              = 1,
		item_speed                     = settings.item_speed,
		score_base                     = 1,
		item_spawn_interval            = settings.spawn_interval,
		item_normal_cap                = settings.max_active,
		item_hard_cap                  = config.item_pool.hard_cap,
		item_hidden_until_screen_ratio = nil,
		item_preference                = nil,
		item_movement                  = .Normal,
		show_score                     = true,
		item_damage_immune             = false,
		final_mode                     = false,
	}

	for modifier, i in modifier_picks {
		wave := config.waves[i + 1]
		rules.item_speed *= wave.speed_multiplier
		rules.item_spawn_interval *= wave.spawn_multiplier
		modifier_apply_rules(config, &rules, modifier)
	}

	return rules
}

get_multiplier :: proc(rules: GameRules, combo: u32, item_kind: ItemKind) -> f32 {
	// TODO: Move this to config and/or play with formulas
	item_multiplier: f32 = 2 if rules.item_preference == item_kind else 1
	multiplier: f32 = math.round(item_multiplier * f32(get_combo_multiplier(combo)) * 10.0) / 10
	return rules.score_base * multiplier
}

// TODO: Move this to config and/or play with formulas
get_combo_multiplier :: proc(combo: u32) -> u32 {
	return 1.0 + combo / 10
}

Session :: struct {
	player:         Player,
	item_catalog:   ItemCatalog,
	item_pool:      ItemPool,
	rules:          GameRules,
	modifiers:      ModifierSystem,
	difficulty:     Difficulty,
	modifier_picks: [dynamic]ModifierKind,
	effects:        Effects,
	combo:          u32,
	score:          u32,
	// just in case we go below 0
	lives:          i8,
	current_wave:   int,
	wave_timer:     f32,
	elapsed_time:   f32,
}

game_init :: proc(
	allocator: runtime.Allocator,
	config: GameConfig,
	difficulty: Difficulty,
) -> Session {
	settings := config.difficulties[difficulty]

	return Session {
		player         = player_init(config.player),
		item_catalog   = item_catalog_init(allocator, config.items, config.item_pool),
		item_pool      = item_pool_init(
			allocator,
			config.item_pool.hard_cap,
			settings.spawn_interval,
		),
		rules          = game_rules_build(config, difficulty, nil),
		modifiers      = modifier_system_init(allocator),
		difficulty     = difficulty,
		// TODO: Max is number of waves
		modifier_picks = make([dynamic]ModifierKind, 0, 5, allocator),
		effects        = effects_init(allocator, config.effects),
		combo          = 0,
		score          = 0,
		lives          = cast(i8)settings.lives,
		current_wave   = 0,
		wave_timer     = 0,
		elapsed_time   = 0,
	}
}

when ODIN_DEBUG {
	game_session_from_snapshot :: proc(
		allocator: runtime.Allocator,
		config: GameConfig,
		snapshot: Snapshot,
	) -> (
		session: Session,
		err: Maybe(string),
	) {
		if snapshot.lives <= 0 {
			return {}, fmt.tprintf("Snapshot requires positive lives, got %v", snapshot.lives)
		}
		if len(snapshot.modifier_picks) >= len(config.waves) {
			return {}, fmt.tprintf("Snapshot requires %v waves, but config has %v", len(snapshot.modifier_picks) + 1, len(config.waves))
		}

		session = game_init(allocator, config, snapshot.difficulty)
		append(&session.modifier_picks, ..snapshot.modifier_picks)
		session.score = snapshot.score
		session.lives = snapshot.lives
		session.current_wave = len(snapshot.modifier_picks)
		session.elapsed_time = snapshot.elapsed_seconds
		game_session_rebuild(config, &session)
		// Note: This is different from "normal" hot reload, but might want to unify later
		session.item_pool.spawn_cooldown = session.rules.item_spawn_interval
		for modifier in snapshot.modifier_picks {
			modifier_runtime_init(&session.modifiers, modifier)
		}

		return session, nil
	}

	game_snapshot_from_session :: proc(session: Session) -> Snapshot {
		return Snapshot {
			difficulty = session.difficulty,
			modifier_picks = session.modifier_picks[:],
			score = session.score,
			lives = session.lives,
			elapsed_seconds = session.elapsed_time,
		}
	}
}

game_session_rebuild :: proc(config: GameConfig, session: ^Session) {
	session.rules = game_rules_build(config, session.difficulty, session.modifier_picks[:])
	item_catalog_rebuild(config, session.modifier_picks[:], &session.item_catalog)
}

game_update :: proc(config: GameConfig, session: ^Session, dt: f32) -> GameState {
	screen := game_screen_size()

	if k2.key_went_down(.Escape) do return GameState.PauseMenu

	session.wave_timer += dt
	session.elapsed_time += dt
	// Make progress (clamp it to X waves to be reasonable... for now)
	if session.wave_timer > config.waves[session.current_wave].duration &&
	   session.current_wave < len(config.waves) - 1 {
		return .ModifierSelection
	}

	player_update_movement(config.player, &session.player, dt)

	item_pool_update_spawn(
		config,
		session.rules,
		session.item_catalog,
		&session.item_pool,
		screen.x,
		dt,
	)

	item_outcomes := item_pool_update(
		session.rules,
		session.player,
		session.item_catalog,
		&session.item_pool,
		screen.y,
		dt,
	)

	caught := false
	for outcome in item_outcomes {
		result := game_resolve_item_outcome(session.rules, session.combo, outcome)

		session.score += u32(result.score_delta)
		session.combo = result.combo_after
		session.lives += result.lives_delta

		caught = caught || item_outcome_is_caught(outcome)
		item_outcome_feedback(
			config.effects,
			config.sounds,
			session.player,
			&session.effects,
			outcome,
			result,
		)
		modifiers_on_item_outcome(
			config.modifier_effects,
			&session.modifiers,
			session.rules.item_preference,
			outcome,
		)
	}

	modifier_system_update(config.modifier_effects, &session.modifiers, dt)
	game_process_modifier_actions(config, session, screen.x)
	// TODO: This could return new location that we can pass down for effects
	player_update_reaction(config.player, &session.player, caught, dt)
	effects_update(config.effects, session.player, &session.effects, dt)

	if session.lives <= 0 {
		k2.play_sound(config.sounds.by_kind[.GameOver])
		return .GameOver
	} else {return .Playing}
}

@(private = "file")
game_resolve_item_outcome :: proc(
	rules: GameRules,
	combo: u32,
	outcome: ItemOutcome,
) -> ItemOutcomeSummary {
	summary := ItemOutcomeSummary {
		combo_after = combo,
	}

	switch outcome.kind {
	case .CaughtGood:
		summary.score_multiplier = get_multiplier(rules, combo, outcome.item.kind)
		summary.score_delta = math.round(f32(outcome.base_points) * summary.score_multiplier)
		summary.combo_after = combo + 1
	case .CaughtBad, .MissedGood:
		summary.combo_after = 0
		if !rules.item_damage_immune do summary.lives_delta = -1
	case .CaughtNeutral, .MissedOther:
	// noop (keep the combo)
	}

	return summary
}

@(private = "file")
item_outcome_feedback :: proc(
	config: EffectsConfig,
	sounds: SoundsConfig,
	player: Player,
	effects: ^Effects,
	outcome: ItemOutcome,
	summary: ItemOutcomeSummary,
) {
	item_flash_spawn(effects, outcome.item)

	switch outcome.kind {
	case .CaughtGood:
		k2.play_sound(sounds.by_kind[.CatchGood])
		// TODO: We should pass something closer to collision's x,y
		floating_text_spawn(
			&effects.floating_texts,
			{player.x + player.width / 2, player.y - 10},
			outcome.base_points,
			summary.score_multiplier,
		)
	case .CaughtBad:
		k2.play_sound(sounds.by_kind[.CatchBad])
		// TODO: Improve position passing (maybe trigger particles somewhere else)
		particles_spawn(config, &effects.particle_pool, {outcome.item.x, outcome.item.y})
		if summary.lives_delta < 0 {
			effects_set_hit(config, effects, v2 = false)
		}
	case .CaughtNeutral:
		k2.play_sound(sounds.by_kind[.CatchDull])

	case .MissedGood:
		if summary.lives_delta < 0 {
			// TODO: Consider different sound
			k2.play_sound(sounds.by_kind[.CatchBad])
			effects_set_hit(config, effects, v2 = true)
		}

	case .MissedOther: // No additional effects
	}
}

@(private = "file")
game_process_modifier_actions :: proc(config: GameConfig, session: ^Session, screen_x: f32) {
	// If the pool is full and the queue contains only spawns, skip the queue
	if session.modifiers.pending_life_changes == 0 &&
	   len(session.item_pool.items) >= int(session.rules.item_hard_cap) {
		return
	}

	for _ in 0 ..< queue.len(session.modifiers.pending_actions) {
		pending_action := queue.pop_front(&session.modifiers.pending_actions)

		switch action in pending_action {
		case SpawnItemAction:
			spawned := item_pool_try_spawn(
				config.items,
				session.rules,
				session.item_catalog,
				&session.item_pool,
				action.item_kind,
				.BypassCap,
				screen_x,
			)
			if !spawned do queue.push_back(&session.modifiers.pending_actions, pending_action)

		case ChangeLivesAction:
			session.modifiers.pending_life_changes -= 1
			session.lives += action.delta
			effects_set_hit(config.effects, &session.effects, v2 = false)
		}
	}
}

game_reload :: proc(config: GameConfig, session: ^Session) {
	game_session_rebuild(config, session)
	item_pool_reset_active(session.rules, &session.item_pool)
	session.player = player_init(config.player)
	effects_clear(&session.effects)
}

ReloadMissingWaves :: struct {
	required:  int,
	available: int,
}

ReloadMissingItem :: struct {
	kind: ItemKind,
}

GameReloadIssue :: union {
	ReloadMissingWaves,
	ReloadMissingItem,
}

game_reload_check :: proc(
	config: GameConfig,
	session: ^Session,
	required_waves: int,
) -> Maybe(GameReloadIssue) {
	if len(config.waves) < required_waves {
		return ReloadMissingWaves{required = required_waves, available = len(config.waves)}
	}

	for i in 0 ..< queue.len(session.modifiers.pending_actions) {
		switch action in queue.get(&session.modifiers.pending_actions, i) {
		case SpawnItemAction:
			kind, explicit_kind := action.item_kind.?
			if explicit_kind && kind not_in config.items {
				return ReloadMissingItem{kind = kind}
			}
		case ChangeLivesAction:
		}
	}

	return nil
}

game_draw :: proc(config: GameConfig, session: Session) {
	screen := game_screen_size()

	// all the main elements
	game_background_draw(config.background)
	player_draw(session.player, config.player)
	for &item in session.item_pool.items {
		item_draw(config.items[item.kind], session.rules, item, false)
	}
	effects_draw(config, session.rules, session.effects)

	// lives
	// TODO: Move to the right and draw in other direction
	for i in 1 ..= session.lives {
		rect := k2.Rect {
			x = screen.x - config.hud.margin - f32(i) * (config.hud.lives_width + config.hud.lives_gap),
			y = config.hud.margin,
			w = config.hud.lives_width,
			h = config.hud.lives_height,
		}
		k2.draw_texture_fit(
			config.hud.lives_sprite,
			k2.get_texture_rect(config.hud.lives_sprite),
			rect,
		)
	}

	// TODO: A more fun way to hide score?
	if session.rules.show_score {
		k2.draw_text(
			fmt.tprintf("Score: %d", session.score),
			{config.hud.margin, config.hud.margin},
			20,
			k2.BLACK,
		)
	}

	// TODO: mock visuals (split and prittify)
	multiplier := get_combo_multiplier(session.combo)
	combo :=
		fmt.tprintf("Combo: %d x%d", session.combo, multiplier) if multiplier > 1 else fmt.tprintf("Combo: %d", session.combo)
	k2.draw_text(combo, {config.hud.margin, config.hud.margin + 20}, 20, k2.BLACK)
}

game_background_draw :: proc(config: BackgroundConfig) {
	screen := game_screen_size()
	floor := config.pieces[.Floor]
	wall := config.pieces[.Wall]
	window := config.pieces[.Window]

	floor_cols := int(screen.x / floor.width) + 1
	for x in 0 ..< floor_cols {
		rect := k2.Rect {
			x = f32(x) * floor.width,
			y = screen.y - floor.height,
			w = floor.width,
			h = floor.height,
		}
		k2.draw_texture_fit(floor.sprite, k2.get_texture_rect(floor.sprite), rect)
	}

	wall_cols := int(screen.x / wall.width) + 1
	wall_rows := int((screen.y - floor.height) / wall.height) + 1
	for row in 0 ..< wall_rows {
		y := screen.y - floor.height - wall.height - f32(row) * wall.height
		for x in 0 ..< wall_cols {
			rect := k2.Rect {
				x = f32(x) * wall.width,
				y = y,
				w = wall.width,
				h = wall.height,
			}
			k2.draw_texture_fit(wall.sprite, k2.get_texture_rect(wall.sprite), rect)
		}
	}

	// TODO: Just mock, (pre)generate random positions
	for i in 1 ..= 3 {
		window_rect := k2.Rect {
			x = f32(300 * i),
			y = f32(100 * i),
			w = window.width,
			h = window.height,
		}

		k2.draw_texture_fit(window.sprite, k2.get_texture_rect(window.sprite), window_rect)
	}
}
