package game

import k2 "../karl2d"
import "base:runtime"
import "core:container/queue"
import "core:fmt"
import "core:math"
import "core:math/rand"

TUTORIAL_DURATION :: 4.5
TUTORIAL_FADE_DURATION :: 0.5

Difficulty :: enum {
	Easy,
	Medium,
	Hard,
}

DifficultyDefinition :: struct {
	title:          string,
	description:    string,
	sprite:         string,
	spawn_interval: f32,
	item_speed:     f32,
	max_active:     u8,
	lives:          i8,
}

DIFFICULTIES := [Difficulty]DifficultyDefinition {
	.Easy = {
		title = "2021-2022",
		description = "Requirements:\nHas a pulse.\nBenefits: Smoothies, nap pods, six figures.",
		sprite = "difficulty-1",
		spawn_interval = 0.7,
		item_speed = 250,
		max_active = 2,
		lives = 5,
	},
	.Medium = {
		title = "2023-2024",
		description = "The COVID boom is over. One salary, three job descriptions.",
		sprite = "difficulty-2",
		spawn_interval = 0.7,
		item_speed = 275,
		max_active = 3,
		lives = 4,
	},
	.Hard = {
		title = "2025-2026",
		description = "Your AI applied to 500 jobs. Their AI said no 500 times.",
		sprite = "difficulty-3",
		spawn_interval = 0.7,
		item_speed = 300,
		max_active = 4,
		lives = 4,
	},
}

GameRules :: struct {
	preferred_combo:                u32,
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
	preferred:        bool,
	combo_after:      u32,
	lives_delta:      i8,
}

game_rules_build :: proc(
	config: GameConfig,
	difficulty: Difficulty,
	modifier_picks: []ModifierKind,
) -> GameRules {
	assert(len(modifier_picks) < len(config.waves))

	settings := DIFFICULTIES[difficulty]
	rules := GameRules {
		preferred_combo                = 1,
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

PREFERRED_JOB_MULTIPLIER :: 2

get_multiplier :: proc(rules: GameRules, combo: u32, item_kind: ItemKind) -> f32 {
	// TODO: Move this to config and/or play with formulas
	item_multiplier: f32 = PREFERRED_JOB_MULTIPLIER if rules.item_preference == item_kind else 1
	multiplier: f32 = math.round(item_multiplier * f32(get_combo_multiplier(combo)) * 10.0) / 10
	return rules.score_base * multiplier
}

Session :: struct {
	seed:           u32,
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
	best_combo:     u32,
	score:          u32,
	// just in case we go below 0
	lives:          i8,
	wave_timer:     f64,
	ai_deferred:    bool,
	elapsed_time:   f64,
	tutorial:       Tutorial,
}

game_init :: proc(
	allocator: runtime.Allocator,
	config: GameConfig,
	difficulty: Difficulty,
	seed: Maybe(u32) = nil,
) -> Session {
	session := Session {
		seed       = seed.? or_else rand.uint32(),
		player     = player_init(config.player, game_screen_size()),
		rules      = game_rules_build(config, difficulty, nil),
		difficulty = difficulty,
		lives      = DIFFICULTIES[difficulty].lives,
	}

	session.item_catalog = item_catalog_build(config, nil)
	session.item_pool = item_pool_init(
		allocator,
		config.item_pool.hard_cap,
		session.rules.item_spawn_interval,
		session.seed,
	)
	max_picks := len(config.waves) - 1
	session.modifiers = modifier_system_init(allocator, max_picks)
	session.modifier_picks = make([dynamic]ModifierKind, 0, max_picks, allocator)
	session.effects = effects_init(allocator, session.seed)
	return session
}

when DESKTOP_DEBUG {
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
		session.elapsed_time = f64(snapshot.elapsed_seconds)
		game_session_rebuild(config, &session)
		// Note: This is different from "normal" hot reload, but might want to unify later
		session.item_pool.spawn_cooldown = f64(session.rules.item_spawn_interval)
		for modifier in snapshot.modifier_picks {
			modifier_runtime_init(&session.modifiers, modifier, session.lives)
		}

		return session, nil
	}

	game_snapshot_from_session :: proc(session: Session) -> Snapshot {
		return Snapshot {
			difficulty = session.difficulty,
			seed = session.seed,
			modifier_picks = session.modifier_picks[:],
			score = session.score,
			lives = session.lives,
			elapsed_seconds = f32(session.elapsed_time),
		}
	}
}

game_session_rebuild :: proc(config: GameConfig, session: ^Session) {
	session.rules = game_rules_build(config, session.difficulty, session.modifier_picks[:])
	session.item_catalog = item_catalog_build(config, session.modifier_picks[:])
	if session.rules.final_mode do ai_players_init(config.player, session.ai_players[:])
}

GameUpdateResult :: enum {
	Continue,
	ChooseModifier,
	GameOver,
}

game_update :: proc(config: GameConfig, session: ^Session, frame_time: f32) -> GameUpdateResult {
	screen := game_screen_size()

	// A long frame can cross both the last heart and the next card
	active := max(0, f64(frame_time))
	until_loss, interval, giving_up := modifier_give_up_clock(
		session.modifiers,
		config.modifier_effects,
	)
	if giving_up && session.lives > 0 {
		active = min(active, until_loss + f64(session.lives - 1) * interval)
	}

	// Only timed waves can end. AI Mode is endless :)
	wave := len(session.modifier_picks)
	timed := !session.rules.final_mode && wave + 1 < len(config.waves)
	duration := config.waves[wave].duration
	if session.ai_deferred do duration = config.modifier_effects.continue_timer

	remaining := max(0, f64(duration) - session.wave_timer)
	wave_ended := timed && active >= remaining
	if wave_ended do active = remaining

	session.wave_timer += active
	session.elapsed_time += active
	dt := f32(active)
	session.tutorial.time_left = max(0, session.tutorial.time_left - dt)

	lives_before := session.lives
	if dt > 0 do game_update_field(config, session, screen, dt)
	modifier_system_update(config.modifier_effects, &session.modifiers, active)
	game_process_modifier_actions(config, session, screen.x)
	if dt > 0 do effects_update(config, session.player, &session.effects, dt)
	if session.lives != lives_before {
		effects_on_lives_changed(&session.effects, lives_before, session.lives)
	}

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
	effects_floating_text_pool_update(config.effects, &session.effects.floating_texts, dt)
	for outcome in item_outcomes {
		result := game_resolve_item_outcome(session.rules, session.combo, outcome)

		session.score += u32(result.score_delta)
		if get_combo_multiplier(result.combo_after) > get_combo_multiplier(session.combo) {
			effects_on_combo_tier_up(&session.effects, config.sounds, f32(session.elapsed_time))
		}
		session.combo = result.combo_after
		session.best_combo = max(session.best_combo, session.combo)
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
		summary.preferred = rules.item_preference == outcome.item.kind
		summary.score_multiplier = get_multiplier(rules, combo, outcome.item.kind)
		summary.score_delta = math.round(f32(outcome.base_points) * summary.score_multiplier)
		summary.combo_after = combo + (rules.preferred_combo if summary.preferred else 1)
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
			before := session.lives
			session.lives = i8(clamp(int(before) + int(action.delta), 0, int(max(i8))))
			if session.lives < before do effects_set_hit(config.effects, &session.effects, RED)
		}
	}
}

game_reload :: proc(config: GameConfig, session: ^Session) {
	game_session_rebuild(config, session)
	item_pool_reset_active(session.rules, &session.item_pool)
	session.player = player_init(config.player, game_screen_size())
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

game_preview_draw :: proc(
	config: GameConfig,
	background: BackgroundLayout,
	difficulty: Difficulty,
) {
	screen := game_screen_size()
	game_background_draw(config, background)
	combo_bar_draw(screen.x, config.hud.margin, config.fonts.by_kind[.P].font, 0, 0)
	player_draw(player_init(config.player, screen), config.player)
	effects_hearts_draw(config.hud, DIFFICULTIES[difficulty].lives)
	game_score_draw(config, 0)
}

game_draw :: proc(config: GameConfig, background: BackgroundLayout, session: Session) {
	if session.effects.camera_offset != {} {
		set_game_camera(session.effects.camera_offset)
	}
	game_background_draw(config, background, session.tutorial)
	effects_draw_floor(session.effects)
	if session.rules.final_mode {
		for ai_player in session.ai_players do player_draw(ai_player, config.player)
	}
	player_draw(session.player, config.player)
	for &item in session.item_pool.items {
		item_draw(config.items, session.rules, item, false)
	}
	effects_draw_foreground(config, session.rules, session.effects)

	// The HUD should be fixed during the shake
	set_game_camera()
	screen := game_screen_size()
	hud_font := config.fonts.by_kind[.P].font
	margin := config.hud.margin

	ripple_left := max(0, session.effects.combo_ripple_until - f32(session.elapsed_time))
	combo_bar_draw(screen.x, margin, hud_font, session.combo, ripple_left)
	if session.rules.show_score do game_score_draw(config, session.score)
	effects_hearts_draw(config.hud, session.lives, session.effects.heart_timers)
	game_give_up_timer_draw(config, screen.x, session.lives, session.modifiers)
}

@(private = "file")
game_score_draw :: proc(config: GameConfig, score: u32) {
	hud_font := config.fonts.by_kind[.P].font
	margin := config.hud.margin
	PADDING_X :: 12
	TEXT_SIZE :: 28
	label := fmt.tprint("Score", format_score(score))
	bounds := k2.measure_text(label, TEXT_SIZE, hud_font)
	width := math.round(bounds.x) + 2 * PADDING_X
	field := k2.Rect{margin, margin, width, 42}
	window_draw_bevel(field, RECESSED_BEVEL)
	// Bottom of the text should sit below the center of its line box
	text_y := field.y + math.round((field.h - bounds.y) / 2) - 3
	k2.draw_text(label, {field.x + PADDING_X, text_y}, TEXT_SIZE, INK, hud_font)
}

@(private = "file")
game_give_up_timer_draw :: proc(
	config: GameConfig,
	screen_width: f32,
	lives: i8,
	modifiers: ModifierSystem,
) {
	if lives <= 0 do return

	remaining, interval, active := modifier_give_up_clock(modifiers, config.modifier_effects)
	if !active do return

	hud := config.hud
	span := f32(lives) * (hud.lives_width + hud.lives_gap)
	left := screen_width - hud.margin - span
	// Skip the trailing gap so the Give Up bar ends at the last heart
	track := k2.Rect{left, hud.margin + hud.lives_height + 6, span - hud.lives_gap, 8}
	fill := window_draw_bevel(track, RECESSED_BEVEL)
	fill.w = math.ceil(fill.w * f32(remaining / interval))
	k2.draw_rect(fill, RED if remaining <= 5 else INDIGO)
}

BackgroundLayout :: struct {
	seed:    u32,
	board:   k2.Rect,
	windows: [dynamic; 3]k2.Rect,
}

game_background_init :: proc(config: GameConfig, seed: u32) -> BackgroundLayout {
	// Keep the layout stream separate from item draws and replay it on reload.
	BACKGROUND_STREAM :: 1 << 32
	random := rand.create(u64(seed) | BACKGROUND_STREAM)
	gen := rand.default_random_generator(&random)
	layout := game_background_layout(config, game_screen_size(), gen)
	layout.seed = seed
	return layout
}

game_background_layout :: proc(
	config: GameConfig,
	screen: k2.Vec2,
	gen: rand.Generator,
) -> (
	layout: BackgroundLayout,
) {
	GAP :: 24

	// Place the whiteboard above the floor on the left
	floor_y := screen.y - config.background.pieces[.Floor].height
	whiteboard := config.background.pieces[.Whiteboard]
	layout.board = {
		x = GAP,
		y = floor_y - whiteboard.height - GAP,
		w = whiteboard.width,
		h = whiteboard.height,
	}
	board_top_right := k2.rect_top_right(k2.rect_expand(layout.board, GAP, GAP))

	// Windows will go below the HUD and above the player and floor
	player_top := screen.y - config.player.height - config.player.floor_offset
	windows_top := config.hud.margin + COMBO_PANEL_HEIGHT + GAP
	windows_bottom := min(floor_y, player_top) - GAP
	// Split the room into columns to place windows there without overlap
	window := config.background.pieces[.Window]
	window_count := cap(layout.windows)
	column_width := (screen.x - GAP) / f32(window_count)
	// Fit whole pixels so rounding the window size cannot reverse the x range.
	max_scale := math.floor(column_width - GAP) / window.width
	// Place each window (vary the position and size)
	for i in 0 ..< window_count {
		scale := min(rand.choice([]f32{0.9, 1, 1.1}, gen), max_scale)
		width := math.round(window.width * scale)
		height := math.round(window.height * scale)
		// Pick a random horizontal position within the column
		column_left := f32(i) * column_width + GAP
		column_right := f32(i + 1) * column_width
		x := math.round(rand.float32_range(column_left, column_right - width, gen))
		// Pick a vertical position. Leave space above the whiteboard
		max_y := windows_bottom - height
		if x < board_top_right.x do max_y = min(max_y, board_top_right.y - height)
		if max_y < windows_top do continue
		y := math.round(rand.float32_range(windows_top, max_y, gen))
		append(&layout.windows, k2.Rect{x, y, width, height})
	}
	return
}

game_background_draw :: proc(
	config: GameConfig,
	layout: BackgroundLayout,
	tutorial: Tutorial = {},
) {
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

	for rect in layout.windows {
		k2.draw_texture_fit(window.sprite, k2.get_texture_rect(window.sprite), rect)
	}
	board := layout.board
	k2.draw_texture_fit(whiteboard.sprite, k2.get_texture_rect(whiteboard.sprite), board)
	if tutorial.time_left > 0 do game_tutorial_draw(board, config.fonts.by_kind[.P], tutorial)
}

Tutorial :: struct {
	index:     int,
	time_left: f32,
}

TutorialLine :: struct {
	label: string,
	ink:   k2.Color,
}

TUTORIALS := [?][2]TutorialLine {
	{{"Catch green.", FOREST}, {"Dodge red.", BROWN}},
	{{"Mouse or arrows to move.", INDIGO}, {"Shift + arrows to run.", INDIGO}},
	{{"We're a family.", INDIGO}, {"Run.", RED}},
	{{"Work-life balance.", INDIGO}, {"Pick one.", RED}},
}

@(private = "file")
game_tutorial_draw :: proc(board: k2.Rect, font_config: FontConfig, tutorial: Tutorial) {
	opacity := min(1, tutorial.time_left / TUTORIAL_FADE_DURATION)
	lines := TUTORIALS[tutorial.index]
	text_size := board.h / 4
	// Fit both lines at the same size inside the whiteboard frame
	available := board.w - 48
	for line in lines {
		width := k2.measure_text(line.label, text_size, font_config.font).x
		if width > available do text_size = math.floor(text_size * available / width)
	}

	center := k2.rect_center(board)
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
