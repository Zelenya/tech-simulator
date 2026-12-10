package game

import k2 "../karl2d"
import "core:math"

WINDOW_GAP :: 4
WINDOW_PADDING :: 8
WINDOW_LABEL_SIZE :: 34

@(private = "file")
BEVEL_EDGE :: 2

@(private = "file")
SLIDER_THUMB_SIZE :: 24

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
	k2.draw_rect(rect, colors.bottom_right)
	k2.draw_rect({rect.x, rect.y, rect.w - BEVEL_EDGE, rect.h - BEVEL_EDGE}, colors.top_left)
	k2.draw_rect(k2.rect_shrink(rect, BEVEL_EDGE, BEVEL_EDGE), colors.face)
}

// Draw the raised frame and return the title strip for its labels
window_draw_frame :: proc(rect: k2.Rect, title_height: f32 = 32) -> k2.Rect {
	window_draw_bevel(rect, RAISED_BEVEL)
	title := k2.rect_shrink(rect, WINDOW_GAP, WINDOW_GAP)
	title.h = title_height
	k2.draw_rect(title, INDIGO)
	return title
}

DialogLayout :: struct {
	size:           k2.Vec2,
	side_padding:   f32,
	title_gap:      f32,
	bottom_padding: f32,
}

// Draw the centered dialog and return the content area below its title
window_draw_dialog :: proc(heading: string, layout: DialogLayout, font: k2.Font) -> k2.Rect {
	title, content := window_draw_dialog_frame(layout)
	window_draw_label(heading, title, font, PAPER_WHITE, .Left)
	return content
}

window_draw_dialog_frame :: proc(layout: DialogLayout) -> (title_box, content: k2.Rect) {
	TITLE_HEIGHT :: 36
	TITLE_PADDING_X :: 10
	SHADOW_OFFSET :: k2.Vec2{5, 5}
	SHADOW_ALPHA :: 64

	centered := (game_screen_size() - layout.size) / 2
	panel := k2.rect_from_pos_size({math.round(centered.x), math.round(centered.y)}, layout.size)
	shadow := k2.color_alpha(RAISED_BEVEL.bottom_right, SHADOW_ALPHA)
	k2.draw_rect_vec(k2.rect_top_left(panel) + SHADOW_OFFSET, layout.size, shadow)

	title := window_draw_frame(panel, TITLE_HEIGHT)
	title_box = k2.rect_shrink(title, TITLE_PADDING_X, 0)

	content = k2.rect_shrink(panel, layout.side_padding, 0)
	k2.rect_cut_top(&content, WINDOW_GAP + TITLE_HEIGHT, layout.title_gap)
	k2.rect_cut_bottom(&content, layout.bottom_padding, 0)
	return
}

window_footer_button_rect :: proc(content: ^k2.Rect) -> k2.Rect {
	BUTTON_SIZE :: k2.Vec2{140, 48}
	footer := k2.rect_cut_bottom(content, BUTTON_SIZE.y, 0)
	return k2.rect_cut_right(&footer, BUTTON_SIZE.x, 0)
}

window_draw_button :: proc(
	label: string,
	box: k2.Rect,
	font: k2.Font,
	selected: bool,
	enabled := true,
	text_size: f32 = WINDOW_LABEL_SIZE,
) {
	colors := RAISED_BEVEL
	highlighted := selected && enabled
	colors.face = INDIGO if highlighted else RECESSED_BEVEL.face
	window_draw_bevel(box, colors)
	ink := PAPER_WHITE if highlighted else RAISED_BEVEL.bottom_right
	if !enabled do ink = RECESSED_BEVEL.top_left
	window_draw_label(label, box, font, ink, .Center, text_size)
}

TextAlignment :: enum {
	Left,
	Center,
	Right,
}

window_draw_label :: proc(
	text: string,
	box: k2.Rect,
	font: k2.Font,
	ink: k2.Color,
	align: TextAlignment,
	text_size: f32 = WINDOW_LABEL_SIZE,
) {
	BASELINE_ADJUSTMENT :: 3
	bounds := k2.measure_text(text, text_size, font)
	text_x := box.x
	switch align {
	case .Left:
	case .Center:
		text_x += (box.w - bounds.x) / 2
	case .Right:
		text_x += box.w - bounds.x
	}
	// Bottom of the text should sit below the center of its line box
	text_y := box.y + math.round((box.h - bounds.y) / 2) - BASELINE_ADJUSTMENT
	k2.draw_text(text, {math.round(text_x), text_y}, text_size, ink, font)
}

SliderRow :: struct {
	labels, track: k2.Rect,
}

window_slider_row :: proc(content: ^k2.Rect, gap_above: f32 = 0) -> SliderRow {
	LABEL_HEIGHT :: 36
	TRACK_HEIGHT :: 10
	labels := k2.rect_cut_top(content, LABEL_HEIGHT, gap_above)
	track := k2.rect_cut_top(content, TRACK_HEIGHT, WINDOW_PADDING)
	return {labels, track}
}

// The ends of this rectangle mark the leftmost and rightmost thumb centers
window_slider_travel :: proc(track: k2.Rect) -> k2.Rect {
	return k2.rect_shrink(track, SLIDER_THUMB_SIZE / 2, 0)
}

window_slider_thumb :: proc(track: k2.Rect, fraction: f32) -> k2.Rect {
	travel := window_slider_travel(track)
	x := track.x + math.round(travel.w * fraction)
	y := k2.rect_center(track).y - SLIDER_THUMB_SIZE / 2
	return {x, y, SLIDER_THUMB_SIZE, SLIDER_THUMB_SIZE}
}

window_draw_slider :: proc(
	row: SliderRow,
	label, value: string,
	font: k2.Font,
	fraction: f32,
	selected: bool,
) {
	ink := RAISED_BEVEL.bottom_right
	window_draw_label(label, row.labels, font, ink, .Left)
	window_draw_label(value, row.labels, font, ink, .Right)

	window_draw_bevel(row.track, RECESSED_BEVEL)
	thumb := window_slider_thumb(row.track, fraction)
	fill := k2.rect_shrink(row.track, BEVEL_EDGE, BEVEL_EDGE)
	fill.w = k2.rect_center(thumb).x - fill.x
	k2.draw_rect(fill, TEAL)
	colors := RAISED_BEVEL
	if selected do colors.face = INDIGO
	window_draw_bevel(thumb, colors)
}
