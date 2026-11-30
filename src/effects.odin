package game

import k2 "../karl2d"
import "base:runtime"
import "core:fmt"
import "core:math"
import "core:math/rand"

Effects :: struct {
	shake_is_active: bool,
	shake_elapsed:   f32,
	dust_timer:      f32,
	flash_color:     Maybe(k2.Color),
	flash_timer:     f32,
	item_flashes:    [dynamic]ItemFlash,
	floating_texts:  [16]FloatingText,
	particle_pool:   [dynamic]Particle,
	floor_debris:    FloorDebris,
}

ItemFlash :: struct {
	item:    Item,
	elapsed: f32,
}

// TODO: Also needs better pools
// TODO: Pass config for items and use it for flashes
effects_init :: proc(allocator: runtime.Allocator, config: EffectsConfig) -> Effects {
	empty: [16]FloatingText
	// TODO: Pass active from difficulty config + dust (lifetime vs timer)
	max_particles := 5 * (config.particle_count + config.dust_particle_count) + 20

	return Effects {
		shake_is_active = false,
		shake_elapsed = 0,
		dust_timer = 0,
		flash_color = nil,
		flash_timer = 0,
		floating_texts = empty,
		item_flashes = make([dynamic]ItemFlash, 0, 16, allocator),
		particle_pool = make([dynamic]Particle, 0, max_particles, allocator),
		floor_debris = {
			pieces = make([dynamic]FloorPiece, 0, FLOOR_DEBRIS_CAP, allocator),
			random = rand.create(u64(FLOOR_DEBRIS_CAP)),
		},
	}
}

// TODO: Not sure if catching bad should have same effect as missing good (v2 is for this)
effects_set_hit :: proc(config: EffectsConfig, effects: ^Effects, v2: bool) {
	effects.shake_is_active = true
	effects.flash_color = k2.YELLOW if v2 else k2.RED
	effects.flash_timer = config.full_flash_duration
}

effects_on_item_outcome :: proc(
	config: GameConfig,
	player: Player,
	effects: ^Effects,
	screen_width: f32,
	outcome: ItemOutcome,
	summary: ItemOutcomeSummary,
) {
	item_flash_spawn(effects, outcome.item)

	switch outcome.kind {
	case .CaughtGood:
		k2.play_sound(config.sounds.by_kind[.CatchGood])
		// TODO: We should pass something closer to collision's x,y
		floating_text_spawn(
			&effects.floating_texts,
			{player.x + player.width / 2, player.y - 10},
			outcome.base_points,
			summary.score_multiplier,
		)
	case .CaughtBad:
		k2.play_sound(config.sounds.by_kind[.CatchBad])
		// TODO: Improve position passing (maybe trigger particles somewhere else)
		particles_spawn(config.effects, &effects.particle_pool, {outcome.item.x, outcome.item.y})
		if summary.lives_delta < 0 {
			effects_set_hit(config.effects, effects, v2 = false)
		}
	case .CaughtNeutral:
		k2.play_sound(config.sounds.by_kind[.CatchDull])
	case .MissedGood:
		if summary.lives_delta < 0 {
			// TODO: Consider different sound
			k2.play_sound(config.sounds.by_kind[.CatchBad])
			effects_set_hit(config.effects, effects, v2 = true)
		}
	case .MissedOther:
	}
	floor_debris_spawn(&effects.floor_debris, player, screen_width, outcome)
}

effects_update :: proc(config: EffectsConfig, player: Player, effects: ^Effects, dt: f32) {
	floating_text_pool_update(config, &effects.floating_texts, dt)
	flash_update(effects, dt)
	item_flash_update(config, effects, dt)
	particle_dust_update(config, player, effects, dt)
	particle_pool_update(&effects.particle_pool, dt)
	shake_update(config, effects, dt)
}

effects_restore_camera :: proc(effects: Effects) {
	if effects.shake_is_active {
		k2.set_camera(nil)
	}
}

effects_clear :: proc(effects: ^Effects) {
	clear(&effects.item_flashes)
	clear(&effects.particle_pool)
	clear(&effects.floor_debris.pieces)
	effects.floor_debris.time = 0

	effects^ = Effects {
		item_flashes  = effects.item_flashes,
		particle_pool = effects.particle_pool,
		floor_debris  = effects.floor_debris,
	}
}

effects_draw_foreground :: proc(config: GameConfig, rules: GameRules, effects: Effects) {
	flash_draw(effects)
	for text in effects.floating_texts {
		if text.active do floating_text_draw(config.effects, text)
	}

	for item_flash in effects.item_flashes {
		item_flash_draw(config.effects, config.items[item_flash.item.kind], rules, item_flash)
	}

	for particle in effects.particle_pool {
		particle_draw(particle)
	}
}

// TODO: Might need to do floating hearts too
FloatingText :: struct {
	x, y:       f32,
	points:     u32,
	multiplier: f32,
	elapsed:    f32,
	active:     bool,
}

// TODO: Currently, if we get more than 16 notifications, we won't show anything (ok for now)
floating_text_pool_update :: proc(
	config: EffectsConfig,
	floating_text_pool: ^[16]FloatingText,
	dt: f32,
) {
	for &text in floating_text_pool {
		if text.active {
			text.elapsed += dt
			text.y -= config.floating_text_speed * dt
			if text.elapsed > config.floating_text_lifetime do text.active = false
		}
	}
}

// TODO: Currently, if we get more than 16 notifications, we won't show anything (ok for now)
floating_text_spawn :: proc(
	floating_text_pool: ^[16]FloatingText,
	pos: k2.Vec2,
	points: u32,
	multiplier: f32,
) {
	for &spot in floating_text_pool {
		if !spot.active {
			spot.x = pos.x
			spot.y = pos.y
			spot.points = points
			spot.multiplier = multiplier
			spot.elapsed = 0
			spot.active = true
			return
		}
	}
}

// TODO: Pass the score as int or something and use it to manipulate the size (and color)
floating_text_draw :: proc(config: EffectsConfig, floating_text: FloatingText) {
	text: string
	if floating_text.multiplier == 1 {
		text = fmt.tprintf("+%d", floating_text.points)
	} else {
		text = fmt.tprintf("+%d x%.1f", floating_text.points, floating_text.multiplier)
	}

	text_width := k2.measure_text(text, config.floating_text_size).x
	text_x := floating_text.x - (text_width / 2)

	alpha := 1.0 - floating_text.elapsed / config.floating_text_lifetime
	faded_green := k2.GREEN
	faded_green[3] = u8(alpha * 255)

	k2.draw_text(text, {text_x, floating_text.y}, config.floating_text_size, faded_green)
}

flash_update :: proc(effects: ^Effects, dt: f32) {
	if effects.flash_color != nil {
		effects.flash_timer -= dt
		if effects.flash_timer <= 0 do effects.flash_color = nil
	}
}

flash_draw :: proc(effects: Effects) {
	if flash_color, is_flashing := effects.flash_color.?; is_flashing {
		screen := game_screen_size()
		k2.draw_rect_vec({0, 0}, screen, flash_color)
	}
}

item_flash_spawn :: proc(effects: ^Effects, item: Item) {
	append(&effects.item_flashes, ItemFlash{item = item, elapsed = 0})
}

item_flash_update :: proc(config: EffectsConfig, effects: ^Effects, dt: f32) {
	i := 0
	for i < len(effects.item_flashes) {
		flashing_item := &effects.item_flashes[i]
		flashing_item.elapsed += dt
		if flashing_item.elapsed > config.flashing_lifetime {
			pos: k2.Vec2 = {
				flashing_item.item.x + flashing_item.item.width / 2,
				flashing_item.item.y + flashing_item.item.height / 2,
			}
			particles_spawn(config, &effects.particle_pool, pos)
			unordered_remove(&effects.item_flashes, i)
			continue
		}
		i += 1
	}
}

item_flash_draw :: proc(
	effects_config: EffectsConfig,
	item_config: ItemConfig,
	rules: GameRules,
	flashing_item: ItemFlash,
) {
	flashing := int(flashing_item.elapsed * effects_config.flashing_speed) % 2 == 0
	// TOOD: This is a bit weird
	item_draw(item_config, rules, flashing_item.item, flashing)
}

shake_update :: proc(config: EffectsConfig, effects: ^Effects, dt: f32) {
	if effects.shake_is_active {
		effects.shake_elapsed += dt
		if effects.shake_elapsed >= config.shake_duration {
			effects.shake_is_active = false
			effects.shake_elapsed = 0
		}

		offset := shake_offset(config, effects^)
		set_game_camera(offset)
	}
}

shake_offset :: proc(config: EffectsConfig, effects: Effects) -> k2.Vec2 {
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

particle_dust_update :: proc(config: EffectsConfig, player: Player, effects: ^Effects, dt: f32) {
	effects.dust_timer -= dt
	if effects.dust_timer <= 0 {
		// TODO: Switch to player floor offset when we have final sprite?
		y := player.y + player.height - config.dust_floor_offset
		switch player.moving {
		case .Left:
			pos: k2.Vec2 = {player.x + player.width, y}
			for _ in 0 ..< config.dust_particle_count {
				vx := rand.float32_range(0, config.particle_speed)
				particle_dust_spawn(config, &effects.particle_pool, pos, vx)
			}
		case .Right:
			pos: k2.Vec2 = {player.x, y}
			for _ in 0 ..< config.dust_particle_count {
				vx := rand.float32_range(-config.particle_speed, 0)
				particle_dust_spawn(config, &effects.particle_pool, pos, vx)
			}
		case .Idle:
		}
		effects.dust_timer = config.dust_timer
	}
}

particle_dust_spawn :: proc(
	config: EffectsConfig,
	particle_pool: ^[dynamic]Particle,
	pos: k2.Vec2,
	vx: f32,
) {
	if len(particle_pool) == cap(particle_pool) do return

	append_elem(
		particle_pool,
		Particle {
			x        = pos.x + rand.float32_range(-config.dust_x_jitter, config.dust_x_jitter),
			y        = pos.y + rand.float32_range(-config.dust_y_jitter, config.dust_y_jitter),
			vx       = vx * rand.float32_range(
				config.dust_vx_min_multiplier,
				config.dust_vx_max_multiplier,
			),
			vy       = -rand.float32_range(
				config.dust_vy_min_multiplier * config.particle_speed,
				config.dust_vy_max_multiplier * config.particle_speed,
			),
			lifetime = rand.float32_range(
				config.dust_lifetime_min_multiplier * config.particle_lifetime,
				config.particle_lifetime,
			),
			color    = k2.color_alpha(k2.WHITE, 210), // TODO: Brown?
			size     = rand.float32_range(
				config.dust_size_min_multiplier * config.particle_size,
				config.dust_size_max_multiplier * config.particle_size,
			),
		},
	)
}

particle_pool_update :: proc(particle_pool: ^[dynamic]Particle, dt: f32) {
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

// TODO: play with colors and effects
// Catching a good item: green/white, pop upward
// Catching a bad item: red/white, sharper burst
particles_spawn :: proc(config: EffectsConfig, particle_pool: ^[dynamic]Particle, pos: k2.Vec2) {
	count := min(int(config.particle_count), cap(particle_pool) - len(particle_pool))
	for _ in 0 ..< count {
		append_elem(
			particle_pool,
			Particle {
				x = pos.x,
				y = pos.y,
				vx = rand.float32_range(-config.particle_speed, config.particle_speed),
				vy = rand.float32_range(-config.particle_speed, config.particle_speed),
				lifetime = rand.float32_range(
					config.particle_lifetime_min_multiplier * config.particle_lifetime,
					config.particle_lifetime,
				),
				color = k2.WHITE,
				size = rand.float32_range(
					config.particle_size_min_multiplier * config.particle_size,
					config.particle_size,
				),
			},
		)
	}
}

particle_draw :: proc(particle: Particle) {
	alpha := 1.0 - particle.elapsed / particle.lifetime
	color := particle.color
	color[3] = u8(alpha * f32(particle.color[3]))
	k2.draw_rect({particle.x, particle.y, particle.size, particle.size}, color)
}

@(private = "file")
FLOOR_DEBRIS_CAP :: 256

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
	expires_at:    f32,
	width, height: f32,
	color:         k2.Color,
}

@(private = "file")
floor_debris_spawn :: proc(
	debris: ^FloorDebris,
	player: Player,
	screen_width: f32,
	outcome: ItemOutcome,
) {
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
	paper_colors := [?]k2.Color{CREAM, MINT, DUSTY_ROSE, PALE_BLUE}
	for _ in 0 ..< n_to_create {
		width := rand.float32_range(6, 12, gen)
		height := rand.float32_range(3, 5, gen)
		// Make it look like a burst that fades into pieces
		lifetime := rand.float32_range(10, 20, gen) // seconds
		piece := FloorPiece {
			x          = clamp(
				origin_x + rand.float32_range(-7, 7, gen),
				width / 2,
				screen_width - width / 2,
			),
			y          = feet_y - rand.float32_range(1, FLOOR_DEBRIS_DEPTH, gen),
			expires_at = debris.time + lifetime,
			width      = width,
			height     = height,
			color      = k2.color_alpha(
				paper_colors[rand.int_range(0, len(paper_colors), gen)],
				245,
			),
		}
		append_elem(&debris.pieces, piece)
	}
}

effects_update_floor :: proc(effects: ^Effects, dt: f32) {
	debris := &effects.floor_debris
	if len(debris.pieces) == 0 {
		debris.time = 0
		return
	}
	debris.time += dt

	i := 0
	for i < len(debris.pieces) {
		if debris.pieces[i].expires_at <= debris.time {
			ordered_remove(&debris.pieces, i)
			continue
		}
		i += 1
	}
}

effects_draw_floor :: proc(effects: Effects) {
	FADE_DURATION :: 2.0
	for &piece in effects.floor_debris.pieces {
		fade := clamp((piece.expires_at - effects.floor_debris.time) / FADE_DURATION, 0, 1)
		color := piece.color
		color[3] = u8(f32(color[3]) * fade)
		k2.draw_rect(
			{
				math.round(piece.x - piece.width / 2),
				math.round(piece.y - piece.height),
				piece.width,
				piece.height,
			},
			color,
		)
	}
}
