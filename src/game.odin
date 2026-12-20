package game

import k2 "../karl2d"
import "base:runtime"
import "core:container/queue"
import "core:fmt"
import "core:math"

TUTORIAL_DURATION :: 4.5
TUTORIAL_FADE_DURATION :: 0.5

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

Session :: struct {
	player:         Player,
	ai_players:     [AI_PLAYER_COUNT]Player,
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
	wave_timer:     f32,
	elapsed_time:   f32,
	tutorial_timer: f32,
}

game_starting_state :: proc(config: GameConfig, difficulty: Difficulty) -> Session {
	return Session {
		player = player_init(config.player),
		rules = game_rules_build(config, difficulty, nil),
		difficulty = difficulty,
		lives = i8(config.difficulties[difficulty].lives),
	}
}

game_init :: proc(
	allocator: runtime.Allocator,
	config: GameConfig,
	difficulty: Difficulty,
	seed: Maybe(u32) = nil,
) -> Session {
	session := game_starting_state(config, difficulty)
	session.item_catalog = item_catalog_init(allocator, config.items, config.item_pool)
	session.item_pool = item_pool_init(
		allocator,
		config.item_pool.hard_cap,
		session.rules.item_spawn_interval,
		seed,
	)
	session.modifiers = modifier_system_init(allocator)
	// TODO: Max is number of waves
	session.modifier_picks = make([dynamic]ModifierKind, 0, 5, allocator)
	session.effects = effects_init(allocator, config.effects)
	return session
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

		session = game_init(allocator, config, snapshot.difficulty, snapshot.seed)
		append(&session.modifier_picks, ..snapshot.modifier_picks)
		session.score = snapshot.score
		session.lives = snapshot.lives
		session.elapsed_time = snapshot.elapsed_seconds
		game_session_rebuild(config, &session)
		// Note: This is different from "normal" hot reload, but might want to unify later
		session.item_pool.spawn_cooldown = f64(session.rules.item_spawn_interval)
		for modifier in snapshot.modifier_picks {
			modifier_runtime_init(&session.modifiers, modifier)
		}

		return session, nil
	}

	game_snapshot_from_session :: proc(session: Session) -> Snapshot {
		return Snapshot {
			difficulty = session.difficulty,
			seed = session.item_pool.seed,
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
	if session.rules.final_mode do ai_players_init(config.player, session.ai_players[:])
}

GameUpdateResult :: enum {
	Continue,
	ChooseModifier,
	Pause,
	GameOver,
}

game_update :: proc(config: GameConfig, session: ^Session, dt: f32) -> GameUpdateResult {
	screen := game_screen_size()

	if k2.key_went_down(.Escape) do return .Pause

	dt := dt // shrug (just need to align this with the end of the wave)
	wave := len(session.modifier_picks)
	wave_ended := false
	if !session.rules.final_mode && wave < len(config.waves) - 1 {
		remaining := config.waves[wave].duration - session.wave_timer
		if dt >= remaining {
			dt = max(0, remaining)
			wave_ended = true
		}
	}
	session.wave_timer += dt
	session.elapsed_time += dt
	session.tutorial_timer = max(0, session.tutorial_timer - dt)

	if !wave_ended do game_update_field(config, session, screen, dt)
	modifier_system_update(config.modifier_effects, &session.modifiers, dt)
	game_process_modifier_actions(config, session, screen.x)
	if !wave_ended do effects_update(config, session.player, &session.effects, dt)

	if session.lives <= 0 {
		k2.play_sound(config.sounds.by_kind[.GameOver])
		return .GameOver
	}
	return .ChooseModifier if wave_ended else .Continue
}

@(private = "file")
game_update_field :: proc(config: GameConfig, session: ^Session, screen: k2.Vec2, dt: f32) {
	player := &session.player
	previous_player_x := player.x
	player_update(config.player, player, dt)
	effects_update_floor(config, &session.effects, player^, previous_player_x, screen.x, dt)

	if session.rules.final_mode {
		ai_players_update(config.player, session.ai_players[:], screen.x, dt)
	}

	item_outcomes := item_pool_update(
		config.items,
		session.rules,
		player,
		session.item_catalog,
		&session.item_pool,
		screen,
		dt,
		session.ai_players[:] if session.rules.final_mode else nil,
	)

	// Advance existing popups before spawning new ones
	floating_text_pool_update(config.effects, &session.effects.floating_texts, dt)
	for outcome in item_outcomes {
		result := game_resolve_item_outcome(session.rules, session.combo, outcome)

		session.score += u32(result.score_delta)
		if get_combo_multiplier(result.combo_after) > get_combo_multiplier(session.combo) {
			effects_on_combo_tier_up(&session.effects, config.sounds, session.elapsed_time)
		}
		session.combo = result.combo_after
		session.lives += result.lives_delta

		catcher := outcome.catcher
		if catcher != nil do player_react_to_catch(config.player, catcher)
		effects_on_item_outcome(
			config,
			(catcher if catcher != nil else player)^,
			&session.effects,
			screen.x,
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
game_process_modifier_actions :: proc(config: GameConfig, session: ^Session, screen_x: f32) {
	// If the pool is full and the queue contains only spawns, skip the queue
	if session.modifiers.pending_life_changes == 0 &&
	   len(session.item_pool.items) >= int(session.rules.item_hard_cap) {
		return
	}

	pending_count := queue.len(session.modifiers.pending_actions)
	for _ in 0 ..< pending_count {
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
			session.lives = i8(clamp(int(session.lives) + int(action.delta), 0, int(max(i8))))
			effects_set_hit(config.effects, &session.effects, k2.RED)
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

format_score :: proc(score: u32) -> string {
	if score < 1000 do return fmt.tprint(score)
	return fmt.tprintf("%s,%03d", format_score(score / 1000), score % 1000)
}

game_draw :: proc(config: GameConfig, session: Session) {
	if session.effects.camera_offset != {} {
		set_game_camera(session.effects.camera_offset)
	}
	defer set_game_camera()
	screen := game_screen_size()
	hud_font := config.fonts.by_kind[.P].font
	margin := config.hud.margin

	game_background_draw(config, session.tutorial_timer)
	ripple_left := max(0, session.effects.combo_ripple_until - session.elapsed_time)
	combo_bar_draw(screen.x, margin, hud_font, session.combo, ripple_left)
	effects_draw_floor(session.effects)
	if session.rules.final_mode {
		for ai_player in session.ai_players do player_draw(ai_player, config.player)
	}
	player_draw(session.player, config.player)
	for &item in session.item_pool.items {
		item_draw(config.items, session.rules, item, false)
	}
	effects_draw_foreground(config, session.rules, session.effects)
	game_lives_draw(config, session, screen.x)

	if session.rules.show_score {
		PADDING_X :: 12
		TEXT_SIZE :: 28
		label := fmt.tprint("Score", format_score(session.score))
		bounds := k2.measure_text(label, TEXT_SIZE, hud_font)
		width := math.round(bounds.x) + 2 * PADDING_X
		field := k2.Rect{margin, margin, width, 42}
		window_draw_bevel(field, RECESSED_BEVEL)
		// Bottom of the text should sit below the center of its line box
		text_y := field.y + math.round((field.h - bounds.y) / 2) - 3
		k2.draw_text(label, {field.x + PADDING_X, text_y}, TEXT_SIZE, LETTER_INK, hud_font)
	}
}

@(private = "file")
game_lives_draw :: proc(config: GameConfig, session: Session, screen_width: f32) {
	if session.lives <= 0 do return

	// Layout
	hud := config.hud
	spacing := hud.lives_width + hud.lives_gap
	span := f32(session.lives) * spacing
	left := screen_width - hud.margin - span

	// Hearts
	source := k2.get_texture_rect(hud.lives_sprite)
	for i in 0 ..< session.lives {
		heart := k2.Rect{left + f32(i) * spacing, hud.margin, hud.lives_width, hud.lives_height}
		k2.draw_texture_fit(hud.lives_sprite, source, heart)
	}

	// Countdown (for Give Up modifier)
	interval := config.modifier_effects.give_up_timer
	remaining, active := modifier_give_up_time_left(session.modifiers, interval).?
	if !active do return
	// Skip the trailing gap so the Give Up bar ends at the last heart
	track := k2.Rect{left, hud.margin + hud.lives_height + 6, span - hud.lives_gap, 8}
	fill := window_draw_bevel(track, RECESSED_BEVEL)
	fill.w = math.ceil(fill.w * remaining / interval)
	k2.draw_rect(fill, k2.DARK_RED if remaining <= 5 else INDIGO)
}

game_background_draw :: proc(config: GameConfig, tutorial_timer: f32) {
	screen := game_screen_size()
	floor := config.background.pieces[.Floor]
	wall := config.background.pieces[.Wall]
	window := config.background.pieces[.Window]
	whiteboard := config.background.pieces[.Whiteboard]
	floor_y := screen.y - floor.height

	floor_cols := int(screen.x / floor.width) + 1
	for x in 0 ..< floor_cols {
		rect := k2.Rect {
			x = f32(x) * floor.width,
			y = floor_y,
			w = floor.width,
			h = floor.height,
		}
		k2.draw_texture_fit(floor.sprite, k2.get_texture_rect(floor.sprite), rect)
	}

	wall_cols := int(screen.x / wall.width) + 1
	wall_rows := int(floor_y / wall.height) + 1
	for row in 0 ..< wall_rows {
		y := floor_y - wall.height - f32(row) * wall.height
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
	window_positions := [?]k2.Vec2{{276, 124}, {600, 200}, {900, 300}}
	for position in window_positions {
		window_rect := k2.rect_from_pos_size(position, {window.width, window.height})
		k2.draw_texture_fit(window.sprite, k2.get_texture_rect(window.sprite), window_rect)
	}

	WHITEBOARD_MARGIN :: 24
	board := k2.Rect {
		x = WHITEBOARD_MARGIN,
		y = floor_y - whiteboard.height - WHITEBOARD_MARGIN,
		w = whiteboard.width,
		h = whiteboard.height,
	}
	k2.draw_texture_fit(whiteboard.sprite, k2.get_texture_rect(whiteboard.sprite), board)
	if tutorial_timer > 0 do game_tutorial_draw(board, config.fonts.by_kind[.P], tutorial_timer)
}

@(private = "file")
game_tutorial_draw :: proc(board: k2.Rect, font_config: FontConfig, time_left: f32) {
	opacity := min(1, time_left / TUTORIAL_FADE_DURATION)
	text_size := board.h / 4 // TODO: Need to do smarter wrap here
	center := k2.rect_center(board)
	lines := [?]struct {
		label: string,
		ink:   k2.Color,
	}{{"Catch green.", k2.DARK_GREEN}, {"Dodge red.", k2.DARK_RED}}
	for line, i in lines {
		line_center := center + k2.Vec2{0, (f32(i) - 0.5) * text_size * 1.3}
		pos := line_center - k2.measure_text(line.label, text_size, font_config.font) / 2
		k2.draw_text(
			line.label,
			pos,
			text_size,
			color_scale_alpha(line.ink, opacity),
			font_config.font,
		)
	}
}
