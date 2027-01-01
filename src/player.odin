package game

import k2 "../karl2d"
import "core:math"
import "core:math/rand"

AI_PLAYER_COUNT :: 3
AI_PLAYER_SIZE :: Percent(60)

PLAYER_RUN_SPEED :: 2000
PLAYER_IDLE_STEP :: 0.350 // 350ms
PLAYER_LEAN_STEP :: 0.150
PLAYER_STOP_DELAY :: 0.070 // 70 ms
PLAYER_SPEED_SMOOTHING :: 0.200 // 200 ms

PLAYER_FULL_LEAN_ENTER :: Percent(80)
PLAYER_FULL_LEAN_EXIT :: Percent(60)

Moving :: enum {
	Idle,
	Left,
	Right,
}

// Hitboxes use pixel coordinates within one frame
PLAYER_FRAME_WIDTH :: 32
PLAYER_FRAME_HEIGHT :: 42

// Left to right in the player sprite sheet
PlayerFrame :: enum {
	Rest,
	HalfLean,
	FullLean,
	RestlessA,
	RestlessB,
}

PlayerPose :: enum {
	Idle,
	Neutral,
	HalfLean,
	FullLean,
}

PlayerAnimation :: struct {
	pose:            PlayerPose,
	elapsed:         f32,
	// To check if we are actually chilling or just tmp
	stationary_time: f32,
	// 0.0 — stationary
	// 0.5 — half speed
	// 1.0 — normal keyboard speed
	smoothed_speed:  f32,
}

Player :: struct {
	x, y:               f32,
	width, height:      f32,
	sprite_pixel_scale: k2.Vec2,
	moving:             Moving,
	facing:             Moving,
	squash_timer:       f32,
	animation:          PlayerAnimation,
}

player_init :: proc(config: PlayerConfig, screen: k2.Vec2, scale: f32 = 1) -> Player {
	width := config.width * scale
	height := config.height * scale
	return Player {
		x = (screen.x - width) / 2,
		y = screen.y - height - config.floor_offset,
		width = width,
		height = height,
		sprite_pixel_scale = {width / PLAYER_FRAME_WIDTH, height / PLAYER_FRAME_HEIGHT},
		facing = .Right,
		squash_timer = 0,
	}
}

PlayerInput :: struct {
	left, right, shift: bool,
}

player_update :: proc(config: PlayerConfig, player: ^Player, dt, keyboard_scale: f32) {
	old_x := player.x
	if k2.get_mouse_delta().x != 0 do player.x = game_mouse_position().x - config.width / 2

	input := PlayerInput {
		left  = k2.key_is_held(.Left),
		right = k2.key_is_held(.Right),
		shift = .Shift in k2.get_held_modifiers(),
	}
	player.x = player_move_x(config, player.x, game_screen_size().x, dt, input, keyboard_scale)
	lean_speed := config.speed * keyboard_scale if input.left != input.right else config.speed
	player_update_motion(player, player.x - old_x, lean_speed, dt)
}

player_move_x :: proc(
	config: PlayerConfig,
	x, screen_width, dt: f32,
	input: PlayerInput,
	keyboard_scale: f32,
) -> f32 {
	max_x := screen_width - config.width
	x := x
	if input.left != input.right && dt > 0 {
		speed := PLAYER_RUN_SPEED if input.shift else config.speed
		x += (-speed if input.left else speed) * keyboard_scale * dt
		// Finish the last fraction of a pixel without waiting another frame
		if input.left && x < 1 do return 0
		if input.right && x > max_x - 1 do return max_x
	}
	return clamp(x, 0, max_x)
}

player_update_motion :: proc(player: ^Player, delta_x, speed, dt: f32) {
	if dt <= 0 do return
	player.moving = .Idle
	if delta_x < -0.1 do player.moving = .Left
	if delta_x > 0.1 do player.moving = .Right

	turned := player.moving != .Idle && player.moving != player.facing
	if player.moving != .Idle do player.facing = player.moving
	player.squash_timer = max(0, player.squash_timer - dt)

	// Measure speed relative to the keyboard movement, while capping large mouse moves
	travel_speed: f32
	if player.moving != .Idle && speed > 0 {
		travel_speed = min(abs(delta_x) / (dt * speed), 2)
	}
	player.animation = player_next_animation(player.animation, travel_speed, turned, dt)

	// Spice up idle animation: two small fidgets, then hold the first pose for some irregular pause
	PLAYER_IDLE_DURATION :: 4 * PLAYER_IDLE_STEP
	if player.animation.pose == .Idle && player.animation.elapsed >= PLAYER_IDLE_DURATION {
		player_idle_pause := rand.float32_range(1, 3)
		player.animation.elapsed -= PLAYER_IDLE_DURATION + player_idle_pause
	}
}

player_next_animation :: proc(
	current: PlayerAnimation,
	travel_speed: f32,
	turned: bool,
	dt: f32,
) -> PlayerAnimation {
	next := current
	next.elapsed += dt
	next.stationary_time = current.stationary_time + dt if travel_speed == 0 else 0

	// Smooth uneven mouse input (but don't carry speed through a turn or stop)
	// Actual speed:   0.8 → 0.0 → 1.6 → 0.4 → 1.2
	// Smoothed speed: 0.8 → 0.7 → 0.8 → 0.7 → 0.8
	if turned do next.smoothed_speed = 0
	next.smoothed_speed +=
		(travel_speed - next.smoothed_speed) * (1 - math.exp(-dt / PLAYER_SPEED_SMOOTHING))

	// Should we consider the player stopped?
	if next.stationary_time >= PLAYER_STOP_DELAY do next.smoothed_speed = 0

	next.pose = player_next_pose(next)
	if next.pose != current.pose {
		next.elapsed = dt if current.pose == .Idle else 0
	}
	return next
}

player_next_pose :: proc(animation: PlayerAnimation) -> PlayerPose {
	moving := animation.stationary_time == 0
	// Hold the current pose across brief gaps between mouse events
	if !moving && animation.stationary_time < PLAYER_STOP_DELAY do return animation.pose
	if animation.stationary_time >= PLAYER_STOP_DELAY + 2 * PLAYER_LEAN_STEP do return .Idle

	switch animation.pose {
	case .Idle:
		if moving do return .Neutral
	case .Neutral:
		if animation.elapsed >= PLAYER_LEAN_STEP {
			return .HalfLean if moving else .Idle
		}
	case .HalfLean:
		if animation.stationary_time >= PLAYER_STOP_DELAY + PLAYER_LEAN_STEP do return .Neutral
		if moving &&
		   animation.elapsed >= PLAYER_LEAN_STEP &&
		   animation.smoothed_speed >= percent_scale(PLAYER_FULL_LEAN_ENTER) {
			return .FullLean
		}
	case .FullLean:
		if !moving || animation.smoothed_speed < percent_scale(PLAYER_FULL_LEAN_EXIT) do return .HalfLean
	}
	return animation.pose
}

ai_players_init :: proc(config: PlayerConfig, players: []Player) {
	screen := game_screen_size()
	template := player_init(config, screen, percent_scale(AI_PLAYER_SIZE))
	start_positions := [AI_PLAYER_COUNT]Percent{20, 40, 80}
	for &player, i in players {
		player = template
		player.x = screen.x * percent_scale(start_positions[i]) - player.width / 2
		player.facing = .Left if rand.float32() < 0.5 else .Right
	}
}

ai_players_update :: proc(config: PlayerConfig, players: []Player, screen_x, dt: f32) {
	// Just wander a bit (with random turns) at slightly different speeds
	for &player, i in players {
		direction := player.facing
		max_x := max(0, screen_x - player.width)
		if player.x <= 0 {
			direction = .Right
		} else if player.x >= max_x {
			direction = .Left
		} else if rand.float32() < dt * 0.5 {
			direction = .Right if direction == .Left else .Left
		}
		speed := Percent(15 + 5 * i)
		distance := config.speed * percent_scale(speed) * dt
		if direction == .Left do distance = -distance
		old_x := player.x
		player.x = clamp(player.x + distance, 0, max_x)
		player_update_motion(&player, player.x - old_x, config.speed, dt)
	}
}

player_react_to_catch :: proc(config: PlayerConfig, player: ^Player) {
	player.squash_timer = config.squash_time
}

// For drawing and good items
player_bounds :: proc(player: Player) -> k2.Rect {
	return {player.x, player.y, player.width, player.height}
}

// For bad items
player_hitboxes :: proc(player: Player) -> (head, body: k2.Rect) {
	head_x: f32
	switch player.animation.pose {
	case .Idle, .Neutral:
		head_x = 10
	case .HalfLean:
		head_x = 6
	case .FullLean:
		head_x = 3
	}

	head = {head_x, 3, 13, 11}
	body = {8, 14, 16, 13}
	if player.facing == .Left do head.x = PLAYER_FRAME_WIDTH - head.x - head.w

	to_screen :: proc(player: Player, box: k2.Rect) -> k2.Rect {
		sx, sy := player.sprite_pixel_scale.x, player.sprite_pixel_scale.y
		return {player.x + box.x * sx, player.y + box.y * sy, box.w * sx, box.h * sy}
	}

	return to_screen(player, head), to_screen(player, body)
}

player_draw :: proc(player: Player, config: PlayerConfig) {
	source := k2.Rect{0, 0, PLAYER_FRAME_WIDTH, PLAYER_FRAME_HEIGHT}
	source.x = f32(player_frame(player)) * source.w

	player_box := player_bounds(player)
	player_draw_shadow(player_box, player.sprite_pixel_scale.x)

	if player.squash_timer > 0 {
		squashed_h := player_box.h * config.squash_scale_y
		player_box.y += player_box.h - squashed_h
		squashed_w := player_box.w * config.squash_scale_x
		player_box.x += (player_box.w - squashed_w) / 2
		player_box.w = squashed_w
		player_box.h = squashed_h
	}

	if player.facing == .Left do source.w = -source.w

	k2.draw_texture_fit(config.sprite, source, player_box)
}

@(private = "file")
player_frame :: proc(player: Player) -> PlayerFrame {
	switch player.animation.pose {
	case .Idle:
		step_index := int(max(0, player.animation.elapsed) / PLAYER_IDLE_STEP)
		return .RestlessB if step_index % 2 == 1 else .RestlessA
	case .Neutral:
		return .Rest
	case .HalfLean:
		return .HalfLean
	case .FullLean:
		return .FullLean
	}
	unreachable()
}

@(private = "file")
player_draw_shadow :: proc(box: k2.Rect, pixel: f32) {
	// Make an oval from rectangles one row at a time
	widths := [?]int{18, 24, 28, 30, 30, 30, 28, 22, 12}
	ink := k2.color_alpha(MENU_BACKDROP, 65)
	center_x := box.x + box.w / 2
	floor_y := box.y + box.h
	for width, row in widths {
		w := f32(width) * pixel
		y := floor_y + f32(row - 8) * pixel
		k2.draw_rect({center_x - w / 2, y, w, pixel}, ink)
	}
}
