package game

import k2 "../karl2d"
import "core:fmt"
import "core:math"

COMBO_PANEL_HEIGHT :: 82
COMBO_TIER_SIZE :: 10
COMBO_FULL_HOLD :: 0.4

get_combo_multiplier :: proc(combo: u32) -> u32 {
	return 1 + combo / COMBO_TIER_SIZE
}

// Keep the completed row in its tier color while new catches count toward the next row.
combo_bar_progress :: proc(combo: u32, ripple_timer: f32) -> (blocks, ink_tier: u32) {
	tier := get_combo_multiplier(combo)
	if tier > 1 && ripple_timer > 0 {
		return COMBO_TIER_SIZE, tier - 1
	}
	return combo % COMBO_TIER_SIZE, tier
}

combo_bar_draw :: proc(screen_width, margin: f32, font: k2.Font, combo: u32, ripple_timer: f32) {

	// Center the frame on whole pixels and draw the "frame"
	PANEL_WIDTH :: 280
	x := math.round((screen_width - PANEL_WIDTH) / 2)
	panel := k2.Rect{x, math.round(margin), PANEL_WIDTH, COMBO_PANEL_HEIGHT}
	title := window_draw_frame(panel)
	track := k2.Rect {
		x = panel.x + WINDOW_PADDING,
		y = title.y + title.h + WINDOW_GAP,
		w = panel.w - 2 * WINDOW_PADDING,
		h = 32,
	}
	window_draw_bevel(track, RECESSED_BEVEL)

	// Fill the streak blocks from the left
	BLOCK_GAP :: 2
	BLOCK_STAGGER :: 0.021
	inside := k2.rect_shrink(track, 3, 3)
	block_width := (inside.w - (COMBO_TIER_SIZE - 1) * BLOCK_GAP) / COMBO_TIER_SIZE
	blocks, ink_tier := combo_bar_progress(combo, ripple_timer)
	elapsed := COMBO_FULL_HOLD - ripple_timer if blocks == COMBO_TIER_SIZE else 0
	tier_inks := [?]k2.Color{NAVY, TEAL, AMBER}
	fill := tier_inks[min(ink_tier, len(tier_inks)) - 1]
	for i in 0 ..< blocks {
		block_x := inside.x + f32(i) * (block_width + BLOCK_GAP)
		block := k2.Rect{block_x, inside.y, block_width, inside.h}
		// Stagger the same pulse across the row so each block is brightest at the top of its hop
		hop := combo_pulse(elapsed - f32(i) * BLOCK_STAGGER, 0.125)
		block.y -= math.round(5 * hop)
		k2.draw_rect(block, fill)
		if hop > 0 do k2.draw_rect(block, color_scale_alpha(MINT, hop))
	}

	// Fit both labels at the same (rest) size, leaving a gap even when the counts grow.
	TEXT_SIZE :: 30
	label := fmt.tprintf("Combo %d", combo)
	multiplier := fmt.tprintf("%dx", get_combo_multiplier(combo))
	label_width := k2.measure_text(label, TEXT_SIZE, font).x
	multiplier_size := k2.measure_text(multiplier, TEXT_SIZE, font)
	text_width := label_width + multiplier_size.x
	size := min(f32(TEXT_SIZE), math.floor(TEXT_SIZE * (track.w - WINDOW_PADDING) / text_width))
	scale := size / TEXT_SIZE
	text_y := title.y + math.round((title.h - multiplier_size.y * scale) / 2)
	k2.draw_text(label, {track.x, text_y}, size, PAPER_WHITE, font)

	// Bounce with the last block (grow left from the right edge)
	last_block_start := f32(COMBO_TIER_SIZE - 1) * BLOCK_STAGGER
	bounce := combo_pulse(elapsed - last_block_start, 0.180)
	available := track.w - label_width * scale - WINDOW_PADDING
	multiplier_scale := min(scale * (1 + 0.13 * bounce), available / multiplier_size.x)
	multiplier_x := track.x + track.w - math.round(multiplier_size.x * multiplier_scale)
	multiplier_y :=
		title.y + math.round((title.h - multiplier_size.y * multiplier_scale) / 2 - 2 * bounce)
	k2.draw_text(
		multiplier,
		{multiplier_x, multiplier_y},
		TEXT_SIZE * multiplier_scale,
		PAPER_WHITE,
		font,
	)
}

@(private = "file")
combo_pulse :: proc(elapsed, duration: f32) -> f32 {
	if elapsed <= 0 || elapsed >= duration do return 0
	return math.sin(math.PI * elapsed / duration)
}
