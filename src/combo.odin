package game

import k2 "../karl2d"
import "core:fmt"
import "core:math"

COMBO_TIER_SIZE :: 10
COMBO_FULL_HOLD :: 0.4

get_combo_multiplier :: proc(combo: u32) -> u32 {
	return 1 + combo / COMBO_TIER_SIZE
}

// We want to show 10 for some time and than 0
combo_bar_progress :: proc(combo: u32, seconds_since_change: f32) -> (blocks, ink_tier: u32) {
	remainder := combo % COMBO_TIER_SIZE
	tier := get_combo_multiplier(combo)
	if combo > 0 && remainder == 0 && seconds_since_change < COMBO_FULL_HOLD {
		return COMBO_TIER_SIZE, tier - 1
	}
	return remainder, tier
}

combo_bar_draw :: proc(
	screen_width, margin: f32,
	font: k2.Font,
	combo: u32,
	seconds_since_change: f32,
) {
	// Center the frame on whole pixels and place draw the "frame"
	PANEL_WIDTH :: 280
	x := math.round((screen_width - PANEL_WIDTH) / 2)
	panel := k2.Rect{x, math.round(margin), PANEL_WIDTH, 82}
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
	inside := k2.rect_shrink(track, 3, 3)
	block_width := (inside.w - (COMBO_TIER_SIZE - 1) * BLOCK_GAP) / COMBO_TIER_SIZE
	blocks, ink_tier := combo_bar_progress(combo, seconds_since_change)
	tier_inks := [?]k2.Color{NAVY, TEAL, AMBER}
	fill := tier_inks[min(ink_tier, len(tier_inks)) - 1]
	for i in 0 ..< blocks {
		block_x := inside.x + f32(i) * (block_width + BLOCK_GAP)
		k2.draw_rect({block_x, inside.y, block_width, inside.h}, fill)
	}

	// Fit both labels at the same size, leaving a gap even when the counts grow.
	TEXT_SIZE :: 30
	label := fmt.tprintf("Combo %d", combo)
	multiplier := fmt.tprintf("x%d", get_combo_multiplier(combo))
	label_width := k2.measure_text(label, TEXT_SIZE, font).x
	multiplier_size := k2.measure_text(multiplier, TEXT_SIZE, font)
	text_width := label_width + multiplier_size.x
	size := min(f32(TEXT_SIZE), math.floor(TEXT_SIZE * (track.w - WINDOW_PADDING) / text_width))
	scale := size / TEXT_SIZE
	text_y := title.y + math.round((title.h - multiplier_size.y * scale) / 2)
	k2.draw_text(label, {track.x, text_y}, size, PAPER_WHITE, font)
	multiplier_x := track.x + track.w - math.round(multiplier_size.x * scale)
	k2.draw_text(multiplier, {multiplier_x, text_y}, size, PAPER_WHITE, font)
}
