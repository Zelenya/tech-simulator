package game

import k2 "../karl2d"

WINDOW_WIDTH :: 1280
WINDOW_HEIGHT :: 720

game_screen_size :: proc() -> k2.Vec2 {
	when ODIN_OS == .JS do return {WINDOW_WIDTH, WINDOW_HEIGHT}
	return k2.get_screen_size() / k2.get_window_scale()
}

game_camera :: proc(target: k2.Vec2 = {}) -> k2.Camera {
	when ODIN_OS == .JS {
		// Keep gameplay coordinates stable when the browser or iframe resizes.
		screen := k2.get_screen_size()
		scale := screen / game_screen_size()
		zoom := min(scale.x, scale.y)
		return {target = target, offset = (screen - game_screen_size() * zoom) / 2, zoom = zoom}
	}
	return k2.Camera{target = target, offset = {}, rotation = 0, zoom = k2.get_window_scale()}
}

set_game_camera :: proc(target: k2.Vec2 = {}) {
	k2.set_camera(game_camera(target))
}

game_mouse_position :: proc() -> k2.Vec2 {
	return k2.screen_to_world(k2.get_mouse_position(), game_camera())
}

game_screen_clip :: proc(camera: k2.Camera) -> Maybe(k2.Rect) {
	when ODIN_OS == .JS {
		return k2.rect_from_pos_size(camera.offset, game_screen_size() * camera.zoom)
	}
	return nil
}
