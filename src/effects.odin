package game

import k2 "../karl2d"
import "base:runtime"
import "core:fmt"
import "core:math"
import "core:math/ease"
import "core:math/rand"

@(private = "file")
FLOATING_TEXT_CAP :: 16

@(private = "file")
PARTICLE_CAP :: 96

HitFeedback :: struct {
	shake_is_active: bool,
	shake_elapsed:   f32,
	camera_offset:   k2.Vec2,
	flash_color:     Maybe(k2.Color),
	flash_timer:     f32,
	heart_timers:    HeartTimers,
}

Effects :: struct {
	using feedback:     HitFeedback,
	dust_timer:         f32,
	combo_ripple_until: f32,
	item_flashes:       [dynamic]ItemFlash,
	floating_texts:     [FLOATING_TEXT_CAP]FloatingText,
	particle_pool:      [dynamic]Particle,
	particle_random:    rand.Default_Random_State,
	floor_debris:       FloorDebris,
}

ItemFlash :: struct {
	item:    Item,
	elapsed: f32,
}

// TODO: Also needs better pools
effects_init :: proc(allocator: runtime.Allocator, seed: u32) -> Effects {
	// TODO: Pass active from difficulty config + dust (lifetime vs timer)
	// Dropping particles must not change item positions or AI decisions.
	PARTICLE_STREAM :: 4 << 32
	return Effects {
		item_flashes = make([dynamic]ItemFlash, 0, 16, allocator),
		particle_pool = make([dynamic]Particle, 0, PARTICLE_CAP, allocator),
		particle_random = rand.create(u64(seed) | PARTICLE_STREAM),
		floor_debris = {
			pieces = make([dynamic]FloorPiece, 0, FLOOR_DEBRIS_CAP, allocator),
			random = rand.create(256), // Keep the debris sequence independent of pool size
		},
	}
}

effects_set_hit :: proc(config: EffectsConfig, effects: ^Effects, flash_color: k2.Color) {
	effects.shake_is_active = true
	effects.flash_color = flash_color
	effects.flash_timer = config.full_flash_duration
}

LIFE_GAIN_DURATION :: 0.6
LIFE_LOSS_DURATION :: 0.3

// Should be more than enough to cover the usual 4–6 lives (it's impossible to loose more than a couple)
HeartTimers :: [6]f32

// Start the animation on lives change
effects_on_lives_changed :: proc(effects: ^Effects, before, after: i8) {
	// A frame can cost several lives (and might try to go into negative)
	first := max(0, min(before, after))
	duration: f32 = LIFE_GAIN_DURATION if after > before else LIFE_LOSS_DURATION
	for i in first ..< min(max(before, after), len(effects.heart_timers)) {
		effects.heart_timers[i] = duration
	}
}

@(private = "file")
effects_heart_timers_update :: proc(effects: ^Effects, dt: f32) {
	for &remaining in effects.heart_timers {
		if remaining > 0 do remaining = max(0, remaining - dt)
	}
}

HeartState :: enum {
	None,
	Normal,
	Gaining,
	Losing,
}

effects_heart_state :: proc(owned: bool, remaining: f32) -> HeartState {
	if owned {
		return .Gaining if remaining > 0 else .Normal
	} else {
		return .Losing if remaining > 0 else .None
	}
}

effects_hearts_draw :: proc(hud: HudConfig, lives: i8, timers: HeartTimers = {}) {
	row_right := game_screen_size().x - hud.margin
	normal_frame := k2.get_texture_rect(hud.lives_sprite)
	normal_frame.w /= 2 // Normal heart on the left, white flash on the right
	for i in 0 ..< max(int(lives), len(timers)) {
		remaining := timers[i] if i < len(timers) else 0
		source := normal_frame
		offset, lift: f32
		switch effects_heart_state(i < int(lives), remaining) {
		case .None:
			continue
		case .Normal: // No need to do more adjustments
		case .Gaining:
			// Grow from below, overshoot, then settle
			offset = ease.back_out(1 - remaining / LIFE_GAIN_DURATION) - 1
			lift = math.round(hud.lives_height * offset)
		case .Losing:
			source.x = source.w
			// Peak early, then shrink into the center of the slot
			t := ease.sine_out(1 - remaining / LIFE_LOSS_DURATION)
			offset = -ease.back_in(t)
		}

		x := row_right - f32(i + 1) * (hud.lives_width + hud.lives_gap)
		rect := k2.Rect{x, hud.margin - lift, hud.lives_width, hud.lives_height}
		rect = k2.rect_expand(
			rect,
			math.round(rect.w * offset / 2),
			math.round(rect.h * offset / 2),
		)
		k2.draw_texture_fit(hud.lives_sprite, source, rect)
	}
}

effects_on_combo_tier_up :: proc(effects: ^Effects, sounds: SoundsConfig, now: f32) {
	effects.combo_ripple_until = now + COMBO_FULL_HOLD
	k2.play_sound(sounds.by_kind[.ComboTierUp])
}

effects_on_item_outcome :: proc(
	config: GameConfig,
	player: Player,
	effects: ^Effects,
	screen_width: f32,
	outcome: ItemOutcome,
	summary: ItemOutcomeSummary,
) {
	effects_item_flash_spawn(effects, outcome.item)

	switch outcome.kind {
	case .CaughtGood:
		k2.play_sound(config.sounds.by_kind[.CatchGood])
		popup := outcome.catch_point - {0, 10}
		effects_floating_text_spawn(&effects.floating_texts, popup, summary)
	case .CaughtBad:
		k2.play_sound(config.sounds.by_kind[.CatchBad])
		effects_bad_catch_burst(config.effects, effects, outcome.catch_point)
		if summary.lives_delta < 0 {
			effects_set_hit(config.effects, effects, RED)
		}
	case .CaughtNeutral:
		k2.play_sound(config.sounds.by_kind[.CatchDull])
	case .MissedGood:
		if summary.lives_delta < 0 {
			k2.play_sound(config.sounds.by_kind[.MissGood])
			effects_set_hit(config.effects, effects, CREAM)
		}
	case .MissedOther:
	}
	effects_floor_debris_spawn(&effects.floor_debris, player, screen_width, outcome)
}

effects_update :: proc(game_config: GameConfig, player: Player, effects: ^Effects, dt: f32) {
	effects_item_flash_update(game_config.effects, effects, dt)
	effects_particle_dust_update(game_config, player, effects, dt)
	effects_particle_pool_update(&effects.particle_pool, dt)
	effects_update_feedback(game_config.effects, effects, dt)
}

effects_update_feedback :: proc(config: EffectsConfig, effects: ^Effects, dt: f32) {
	effects_heart_timers_update(effects, dt)
	effects_flash_update(effects, dt)
	effects_shake_update(config, effects, dt)
}

effects_clear :: proc(effects: ^Effects) {
	clear(&effects.item_flashes)
	clear(&effects.particle_pool)
	clear(&effects.floor_debris.pieces)
	effects.floor_debris.time = 0

	effects^ = Effects {
		combo_ripple_until = effects.combo_ripple_until,
		item_flashes       = effects.item_flashes,
		particle_pool      = effects.particle_pool,
		particle_random    = effects.particle_random,
		floor_debris       = effects.floor_debris,
	}
}

effects_draw_foreground :: proc(config: GameConfig, rules: GameRules, effects: Effects) {
	effects_flash_draw(effects)

	for item_flash in effects.item_flashes {
		effects_item_flash_draw(config.effects, config.items, rules, item_flash)
	}

	for particle in effects.particle_pool {
		effects_particle_draw(particle)
	}

	for text in effects.floating_texts {
		if text.active do effects_floating_text_draw(config.effects, text, config.fonts.by_kind[.P].font)
	}
}

// TODO: Might need to do floating hearts too
FloatingText :: struct {
	x, y:    f32,
	points:  u32,
	color:   k2.Color,
	elapsed: f32,
	active:  bool,
}

effects_floating_text_pool_update :: proc(
	config: EffectsConfig,
	floating_text_pool: ^[FLOATING_TEXT_CAP]FloatingText,
	dt: f32,
) {
	for &text in floating_text_pool {
		if text.active {
			text.elapsed += dt
			if text.elapsed >= config.floating_text_lifetime do text.active = false
		}
	}
}

// A full pool skips the newest popup so visible popups finish their animation.
effects_floating_text_spawn :: proc(
	floating_text_pool: ^[FLOATING_TEXT_CAP]FloatingText,
	pos: k2.Vec2,
	summary: ItemOutcomeSummary,
) {
	for &spot in floating_text_pool {
		if !spot.active {
			spot.x = pos.x
			spot.y = pos.y
			spot.points = u32(summary.score_delta)
			spot.color = LILAC if summary.preferred else PAPER_WHITE
			spot.elapsed = 0
			spot.active = true
			return
		}
	}
}

effects_floating_text_draw :: proc(config: EffectsConfig, popup: FloatingText, font: k2.Font) {
	fade_duration := min(config.floating_text_lifetime, 0.4)
	remaining := config.floating_text_lifetime - popup.elapsed
	alpha := clamp(remaining / fade_duration, 0, 1)
	rise := (1 - alpha) * fade_duration * config.floating_text_speed

	text := fmt.tprintf("+%s", format_score(popup.points))
	POP_DURATION :: 0.100
	pop := max(0, 1 - popup.elapsed / POP_DURATION)
	size := config.floating_text_size * (1 + 0.25 * pop)
	bounds := k2.measure_text(text, size, font)
	OUTLINE :: 2
	right := game_screen_size().x - bounds.x - OUTLINE
	x := clamp(popup.x - bounds.x / 2, OUTLINE, max(OUTLINE, right))
	position := k2.Vec2{math.round(x), math.round(popup.y - bounds.y - rise)}

	// Fade the overlapping outline strokes faster
	outline := color_scale_alpha(INDIGO, alpha * alpha * alpha)
	offsets := [?]k2.Vec2{{-1, -1}, {0, -1}, {1, -1}, {-1, 0}, {1, 0}, {-1, 1}, {0, 1}, {1, 1}}
	for offset in offsets {
		k2.draw_text(text, position + offset * OUTLINE, size, outline, font)
	}
	k2.draw_text(text, position, size, color_scale_alpha(popup.color, alpha), font)
}

effects_flash_update :: proc(effects: ^Effects, dt: f32) {
	if effects.flash_color != nil {
		effects.flash_timer -= dt
		if effects.flash_timer <= 0 do effects.flash_color = nil
	}
}

effects_flash_draw :: proc(effects: Effects) {
	if flash_color, is_flashing := effects.flash_color.?; is_flashing {
		screen := game_screen_size()
		k2.draw_rect_vec({0, 0}, screen, flash_color)
	}
}

effects_item_flash_spawn :: proc(effects: ^Effects, item: Item) {
	append(&effects.item_flashes, ItemFlash{item = item, elapsed = 0})
}

effects_item_flash_update :: proc(config: EffectsConfig, effects: ^Effects, dt: f32) {
	i := 0
	for i < len(effects.item_flashes) {
		flashing_item := &effects.item_flashes[i]
		flashing_item.elapsed += dt
		if flashing_item.elapsed > config.flashing_lifetime {
			pos: k2.Vec2 = {
				flashing_item.item.x + flashing_item.item.width / 2,
				flashing_item.item.y + flashing_item.item.height / 2,
			}
			effects_particles_spawn(config, effects, pos)
			unordered_remove(&effects.item_flashes, i)
			continue
		}
		i += 1
	}
}

effects_item_flash_draw :: proc(
	effects_config: EffectsConfig,
	items_config: map[ItemKind]ItemConfig,
	rules: GameRules,
	flashing_item: ItemFlash,
) {
	flashing := int(flashing_item.elapsed * effects_config.flashing_speed) % 2 == 0
	// TOOD: This is a bit weird
	item_draw(items_config, rules, flashing_item.item, flashing)
}

effects_shake_update :: proc(config: EffectsConfig, effects: ^Effects, dt: f32) {
	if effects.shake_is_active {
		effects.shake_elapsed += dt
		if effects.shake_elapsed >= config.shake_duration {
			effects.shake_is_active = false
			effects.shake_elapsed = 0
		}

		effects.camera_offset = effects_shake_offset(config, effects^)
	}
}

effects_shake_offset :: proc(config: EffectsConfig, effects: Effects) -> k2.Vec2 {
	if !effects.shake_is_active do return {0, 0}
	t := effects.shake_elapsed / config.shake_duration
	strength := config.shake_strength * (1.0 - t)
	return {rand.float32_range(-strength, strength), rand.float32_range(-strength, strength)}
}

Particle :: struct {
	x, y:     f32,
	vx, vy:   f32,
	size:     f32,
	lifetime: f32,
	elapsed:  f32,
	color:    k2.Color,
}

effects_particle_dust_update :: proc(
	game_config: GameConfig,
	player: Player,
	effects: ^Effects,
	dt: f32,
) {
	config := game_config.effects
	effects.dust_timer -= dt
	if effects.dust_timer <= 0 {
		gen := rand.default_random_generator(&effects.particle_random)
		// The rear wheel is ~11-12 pixels from the center of 32-pixel wide sprite
		center_x := player.x + player.width / 2
		wheel_offset := player.width * (11.5 / 32)
		floor_offset := config.dust_floor_offset
		if player.squash_timer > 0 {
			wheel_offset *= game_config.player.squash_scale_x
			floor_offset *= game_config.player.squash_scale_y
		}
		y := player.y + player.height - floor_offset
		switch player.moving {
		case .Left:
			pos: k2.Vec2 = {center_x + wheel_offset, y}
			for _ in 0 ..< config.dust_particle_count {
				vx := rand.float32_range(0, config.particle_speed, gen)
				effects_particle_dust_spawn(config, &effects.particle_pool, pos, vx, gen)
			}
		case .Right:
			pos: k2.Vec2 = {center_x - wheel_offset, y}
			for _ in 0 ..< config.dust_particle_count {
				vx := rand.float32_range(-config.particle_speed, 0, gen)
				effects_particle_dust_spawn(config, &effects.particle_pool, pos, vx, gen)
			}
		case .Idle:
		}
		effects.dust_timer = config.dust_timer
	}
}

effects_particle_dust_spawn :: proc(
	config: EffectsConfig,
	particle_pool: ^[dynamic]Particle,
	pos: k2.Vec2,
	vx: f32,
	gen: rand.Generator,
) {
	DUST_ALPHA :: 210
	if len(particle_pool) == cap(particle_pool) do return

	append_elem(
		particle_pool,
		Particle {
			x        = pos.x + rand.float32_range(-config.dust_x_jitter, config.dust_x_jitter, gen),
			y        = pos.y + rand.float32_range(-config.dust_y_jitter, config.dust_y_jitter, gen),
			vx       = vx * rand.float32_range(
				config.dust_vx_min_multiplier,
				config.dust_vx_max_multiplier,
				gen,
			),
			vy       = -rand.float32_range(
				config.dust_vy_min_multiplier * config.particle_speed,
				config.dust_vy_max_multiplier * config.particle_speed,
				gen,
			),
			lifetime = rand.float32_range(
				config.dust_lifetime_min_multiplier * config.particle_lifetime,
				config.particle_lifetime,
				gen,
			),
			color    = k2.color_alpha(PAPER_WHITE, DUST_ALPHA),
			size     = rand.float32_range(
				config.dust_size_min_multiplier * config.particle_size,
				config.dust_size_max_multiplier * config.particle_size,
				gen,
			),
		},
	)
	dust := &particle_pool[len(particle_pool) - 1]
	dust.x -= dust.size / 2
	dust.y -= dust.size / 2
}

effects_particle_pool_update :: proc(particle_pool: ^[dynamic]Particle, dt: f32) {
	i := 0
	for i < len(particle_pool) {
		particle := &particle_pool[i]
		particle.elapsed += dt
		if particle.elapsed > particle.lifetime {
			unordered_remove(particle_pool, i)
			continue
		}
		particle.x += particle.vx * dt
		particle.y += particle.vy * dt
		i += 1
	}
}

effects_bad_catch_burst :: proc(
	config: EffectsConfig,
	effects: ^Effects,
	pos: k2.Vec2,
) {
	particle_pool := &effects.particle_pool
	gen := rand.default_random_generator(&effects.particle_random)
	count := min(int(config.particle_count), cap(particle_pool) - len(particle_pool))
	for i in 0 ..< count {
		angle := 0.3 + math.TAU * f32(i) / f32(count)
		strength := rand.float32(gen)
		speed := config.particle_speed * (2.0 + 0.9 * strength)
		size := config.particle_size * (0.5 + 0.5 * strength)
		particle := Particle {
			x        = pos.x - size / 2,
			y        = pos.y - size / 2,
			vx       = math.cos(angle) * speed,
			vy       = math.sin(angle) * speed,
			size     = size,
			lifetime = config.particle_lifetime * (0.5 + 0.2 * strength),
			color    = RED if i % 2 == 0 else PAPER_WHITE,
		}
		append_elem(particle_pool, particle)
	}
}

effects_particles_spawn :: proc(
	config: EffectsConfig,
	effects: ^Effects,
	pos: k2.Vec2,
) {
	particle_pool := &effects.particle_pool
	gen := rand.default_random_generator(&effects.particle_random)
	count := min(int(config.particle_count), cap(particle_pool) - len(particle_pool))
	for _ in 0 ..< count {
		append_elem(
			particle_pool,
			Particle {
				x = pos.x,
				y = pos.y,
				vx = rand.float32_range(-config.particle_speed, config.particle_speed, gen),
				vy = rand.float32_range(-config.particle_speed, config.particle_speed, gen),
				lifetime = rand.float32_range(
					config.particle_lifetime_min_multiplier * config.particle_lifetime,
					config.particle_lifetime,
					gen,
				),
				color = PAPER_WHITE,
				size = rand.float32_range(
					config.particle_size_min_multiplier * config.particle_size,
					config.particle_size,
					gen,
				),
			},
		)
	}
}

effects_particle_draw :: proc(particle: Particle) {
	alpha := 1.0 - particle.elapsed / particle.lifetime
	color := color_scale_alpha(particle.color, alpha)
	k2.draw_rect({particle.x, particle.y, particle.size, particle.size}, color)
}

@(private = "file")
FLOOR_DEBRIS_CAP :: 320

@(private = "file")
// Note: Could derive this from the floor height (but plumbing isn't worth it)
FLOOR_DEBRIS_DEPTH :: 42

FloorDebris :: struct {
	pieces: [dynamic]FloorPiece,
	time:   f32,
	random: rand.Default_Random_State,
}

FloorPiece :: struct {
	x, y:          f32,
	vx, vy:        f32,
	expires_at:    f32,
	hop, duration: f32,
	peak_height:   f32,
	angle, spin:   f32,
	width, height: f32,
	color:         k2.Color,
}

@(private = "file")
effects_floor_debris_spawn :: proc(
	debris: ^FloorDebris,
	player: Player,
	screen_width: f32,
	outcome: ItemOutcome,
) {
	PAPER_ALPHA :: 245
	if outcome.kind == .CaughtGood do return

	available := cap(debris.pieces) - len(debris.pieces)
	if available == 0 do return
	gen := rand.default_random_generator(&debris.random)
	count :=
		rand.int_range(5, 10, gen) if outcome.kind == .MissedGood else rand.int_range(3, 6, gen)
	n_to_create := min(count, available)

	origin_x :=
		player.x + player.width / 2 if item_outcome_is_caught(outcome) else outcome.item.x + outcome.item.width / 2
	feet_y := player.y + player.height
	paper_colors := [?]k2.Color{CREAM, MINT, DUSTY_ROSE, CYAN}
	for i in 0 ..< n_to_create {
		width := rand.float32_range(6, 12, gen)
		height := rand.float32_range(3, 5, gen)
		speed := rand.float32_range(120, 360, gen)
		if i % 2 == 0 do speed = -speed
		duration := rand.float32_range(0.30, 0.60, gen)
		lifetime := rand.float32_range(10, 20, gen) // seconds
		piece := FloorPiece {
			x           = clamp(
				origin_x + rand.float32_range(-7, 7, gen),
				width / 2,
				screen_width - width / 2,
			),
			y           = feet_y - rand.float32_range(1, FLOOR_DEBRIS_DEPTH, gen),
			vx          = speed,
			vy          = rand.float32_range(-30, 30, gen),
			expires_at  = debris.time + lifetime,
			hop         = duration,
			duration    = duration,
			peak_height = rand.float32_range(10, 30, gen),
			angle       = rand.float32_range(-0.25, 0.25, gen),
			spin        = rand.float32_range(-6, 6, gen),
			width       = width,
			height      = height,
			color       = k2.color_alpha(
				paper_colors[rand.int_range(0, len(paper_colors), gen)],
				PAPER_ALPHA,
			),
		}
		append_elem(&debris.pieces, piece)
	}
}

effects_update_floor :: proc(
	config: GameConfig,
	effects: ^Effects,
	player: Player,
	previous_player_x: f32,
	screen_width, dt: f32,
) {
	debris := &effects.floor_debris
	if len(debris.pieces) == 0 {
		debris.time = 0
		return
	}
	debris.time += dt

	NUDGE_THRESHOLD :: 0.18
	dx := player.x - previous_player_x
	direction: f32 = 1 if dx > 0 else -1
	distance := abs(dx)
	full_speed_distance := abs(config.player.speed) * dt
	speed_factor := distance / max(distance, full_speed_distance) if distance > 0 else 0
	wheel_x := player.x + player.width if dx > 0 else player.x
	sweep_left, sweep_right := min(wheel_x, wheel_x - dx), max(wheel_x, wheel_x - dx)
	y_floor := player.y + player.height
	wheel_y := y_floor - config.effects.dust_floor_offset
	gen := rand.default_random_generator(&debris.random)
	i := 0
	for i < len(debris.pieces) {
		if debris.pieces[i].expires_at <= debris.time {
			ordered_remove(&debris.pieces, i)
			continue
		}
		piece := &debris.pieces[i]
		if speed_factor >= NUDGE_THRESHOLD && piece.hop == 0 {
			gap := abs(piece.x - clamp(piece.x, sweep_left, sweep_right))
			depth := piece.y - wheel_y
			reach := 10 + 0.25 * piece.width
			strength := speed_factor * max(1 - gap / reach, 0) * max(1 - abs(depth) / 20, 0)
			if strength >= NUDGE_THRESHOLD {
				effects_floor_piece_nudge(piece, direction, depth, strength, gen)
			}
		}
		// Slide and rotate each scrap while it’s hopping
		// https://www.rorydriscoll.com/2016/03/07/frame-rate-independent-damping-using-lerp/
		// https://box2d.org/documentation/md_simulation.html#damping
		if piece.hop > 0 {
			step := min(piece.hop, dt)
			DRAG :: 10.0
			decay := math.exp(-DRAG * step)
			travel := (1 - decay) / DRAG
			piece.x = clamp(
				piece.x + piece.vx * travel,
				piece.width / 2,
				screen_width - piece.width / 2,
			)
			piece.y = clamp(
				piece.y + piece.vy * travel,
				y_floor - (FLOOR_DEBRIS_DEPTH + 4),
				y_floor,
			)
			piece.angle += piece.spin * travel
			piece.vx *= decay
			piece.vy *= decay
			piece.spin *= decay
			piece.hop -= step
		}
		i += 1
	}
}

@(private = "file")
effects_floor_piece_nudge :: proc(
	piece: ^FloorPiece,
	direction, depth, strength: f32,
	gen: rand.Generator,
) {
	// Vary the response at impact so neighboring pieces settle at different times
	piece.vx = direction * strength * rand.float32_range(150, 400, gen)
	piece.vy = strength * (3 * depth + rand.float32_range(-42, 42, gen))
	piece.hop = rand.float32_range(0.15, 0.40, gen)
	piece.duration = piece.hop
	piece.peak_height = 0
	piece.spin = strength * rand.float32_range(-12, 12, gen)
	// Strong hits sometimes lift a scrap (most paper stays in contact with the floor)
	if strength > 0.42 && rand.float32(gen) < 0.42 {
		piece.peak_height = strength * rand.float32_range(6, 12, gen)
	}
}

effects_draw_floor :: proc(effects: Effects) {
	FADE_DURATION :: 2.0
	for &piece in effects.floor_debris.pieces {
		t := piece.hop / piece.duration if piece.hop > 0 else 0
		// Center the peak of the parabola at the middle of the flight path
		// https://quakatoo.com/logs/2025/jan/03-tddef-tut/#:~:text=The%20parabola%20calculation
		lift := 4 * piece.peak_height * t * (1 - t)
		fade := clamp((piece.expires_at - effects.floor_debris.time) / FADE_DURATION, 0, 1)
		color := color_scale_alpha(piece.color, fade)
		size := k2.Vec2{piece.width, piece.height}
		origin := size / 2
		position := k2.Vec2{math.round(piece.x), math.round(piece.y - lift)} - {0, origin.y}
		k2.draw_rect(k2.rect_from_pos_size(position, size), color, origin, piece.angle)
	}
}
