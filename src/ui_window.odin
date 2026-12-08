package game

import k2 "../karl2d"

WINDOW_GAP :: 4
WINDOW_PADDING :: 8

BevelColors :: struct {
	top_left, bottom_right, face: k2.Color,
}

RAISED_BEVEL :: BevelColors {
	top_left     = PAPER_WHITE,
	bottom_right = {53, 43, 66, 255},
	face         = {184, 181, 185, 255},
}

RECESSED_BEVEL :: BevelColors {
	top_left     = {114, 110, 123, 255},
	bottom_right = PAPER_WHITE,
	face         = {227, 225, 220, 255},
}

window_draw_bevel :: proc(rect: k2.Rect, colors: BevelColors) {
	EDGE :: 2
	k2.draw_rect(rect, colors.bottom_right)
	k2.draw_rect({rect.x, rect.y, rect.w - EDGE, rect.h - EDGE}, colors.top_left)
	k2.draw_rect(k2.rect_shrink(rect, EDGE, EDGE), colors.face)
}

// Draw the raised frame and return the title strip for its labels
window_draw_frame :: proc(rect: k2.Rect) -> k2.Rect {
	window_draw_bevel(rect, RAISED_BEVEL)
	title := k2.rect_shrink(rect, WINDOW_GAP, WINDOW_GAP)
	title.h = 32
	k2.draw_rect(title, INDIGO)
	return title
}
