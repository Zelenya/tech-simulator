package game

import k2 "../karl2d"
import "core:math/rand"

AI_PLAYER_COUNT :: 3
AI_PLAYER_SCALE :: 0.6

Moving :: enum {
	Idle,
	Left,
	Right,
}

Player :: struct {
	x, y:          f32,
	width, height: f32,
	moving:        Moving,
	facing:        Moving,
	squash_timer:  f32,
	// TODO
	// hitbox_offset: k2.Vec2,
	// hitbox_size:   k2.Vec2,
}

player_init :: proc(config: PlayerConfig, scale: f32 = 1) -> Player {
	screen := game_screen_size()
	width := config.width * scale
	height := config.height * scale
	return Player {
		x = (screen.x - width) / 2,
		y = screen.y - height - config.floor_offset,
		width = width,
		height = height,
		facing = .Right,
		squash_timer = 0,
	}
}

player_update :: proc(config: PlayerConfig, player: ^Player, dt: f32) {
	screen := game_screen_size()

	old_x := player.x
	player.moving = .Idle

	mouse := game_mouse_position()
	mouse_delta := k2.get_mouse_delta()
	if mouse_delta.x != 0 do player.x = mouse.x - config.width / 2
	if k2.key_is_held(.Left) do player.x -= config.speed * dt
	if k2.key_is_held(.Right) do player.x += config.speed * dt

	player.x = clamp(player.x, 0, screen.x - config.width)

	delta_x := player.x - old_x
	if delta_x < -0.1 {
		player.moving = .Left
		player.facing = .Left
	} else if delta_x > 0.1 {
		player.moving = .Right
		player.facing = .Right
	}

	player_update_squash_timer(player, dt)
}

ai_players_init :: proc(config: PlayerConfig, players: []Player) {
	screen := game_screen_size()
	template := player_init(config, AI_PLAYER_SCALE)
	start_positions := [AI_PLAYER_COUNT]f32{0.2, 0.4, 0.8}
	for &player, i in players {
		player = template
		player.x = screen.x * start_positions[i] - player.width / 2
		player.facing = .Left if rand.float32() < 0.5 else .Right
	}
}

ai_players_update :: proc(config: PlayerConfig, players: []Player, screen_x, dt: f32) {
	// Just wander a bit (with random turns) at slightly different speeds
	for &player, i in players {
		max_x := max(0, screen_x - player.width)
		if player.x <= 0 {
			player.facing = .Right
		} else if player.x >= max_x {
			player.facing = .Left
		} else if rand.float32() < dt * 0.5 {
			player.facing = .Right if player.facing == .Left else .Left
		}
		// 15%, 20%, etc. of the player’s speed
		distance := config.speed * (0.15 + 0.05 * f32(i)) * dt
		if player.facing == .Left do distance = -distance
		player.x = clamp(player.x + distance, 0, max_x)
		player_update_squash_timer(&player, dt)
	}
}

@(private = "file")
player_update_squash_timer :: proc(player: ^Player, dt: f32) {
	player.squash_timer = max(0, player.squash_timer - dt)
}

player_react_to_catch :: proc(config: PlayerConfig, player: ^Player) {
	player.squash_timer = config.squash_time
}

player_draw :: proc(player: Player, config: PlayerConfig) {
	// scale_x, scale_y := 1.0, 1.0

	player_box := k2.Rect {
		x = player.x,
		y = player.y,
		w = player.width,
		h = player.height,
	}

	// TODO: Proper animation frame
	if player.squash_timer > 0 {
		squashed_h := player_box.h * config.squash_scale_y
		player_box.y += player_box.h - squashed_h
		player_box.w *= config.squash_scale_x
		player_box.h = squashed_h
	}

	source := k2.get_texture_rect(config.sprite)
	// TODO: Until we have better sprites, that'll do
	if player.facing == .Left do source.w = -source.w

	// k2.draw_rect_outline(player_box, 1, k2.RED) // test hit box
	k2.draw_texture_fit(config.sprite, source, player_box)
}
