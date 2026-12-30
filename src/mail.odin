package game

import k2 "../karl2d"
import "core:fmt"
import "core:math"
import "core:slice"
import "core:sys/wasm/js"

MAIL_LABEL_SIZE :: 26
MAIL_SPACING :: 12
MAIL_TOP :: 9
MAIL_ICON_SIZE :: 32
MAIL_SCROLL_STEP :: 28
MAIL_BAR_HEIGHT :: MAIL_LABEL_SIZE + WINDOW_PADDING
MAIL_ATTACHMENTS_HEIGHT :: MAIL_BAR_HEIGHT + MAIL_SPACING
MAIL_SUMMARY_HEIGHT :: 3 * MAIL_BAR_HEIGHT + 2 * WINDOW_PADDING
MAIL_LIST_HEADER_HEIGHT :: MAIL_BAR_HEIGHT + 2 * WINDOW_PADDING
MAIL_ROW_HEIGHT :: MAIL_BAR_HEIGHT + 2 * WINDOW_GAP

MailScroll :: struct {
	offset: f32,
	wheel:  [js.Delta_Mode]f32,
	drag:   struct {
		start_y, start_offset, ratio: f32,
	},
	hold:   struct {
		step, repeat_in: f32,
	},
}

MailPages :: struct {
	summary, limit: f32,
	pick_count:     int,
}

mail_pages :: proc(height, divider: f32, picks: []ModifierKind) -> MailPages {
	count := len(picks) - slice.count(picks, ModifierKind.Continue)
	summary := divider + MAIL_ATTACHMENTS_HEIGHT
	end := summary + MAIL_SUMMARY_HEIGHT
	if count > 0 {
		end += MAIL_LIST_HEADER_HEIGHT + f32(count) * MAIL_ROW_HEIGHT + WINDOW_PADDING
	}
	limit := max(0, end - height)
	return {min(summary - MAIL_TOP, limit), limit, count}
}

@(private = "file")
mail_sprite :: proc(texture: k2.Texture, src, box: k2.Rect) {
	scale := MAIL_ICON_SIZE / max(src.w, src.h)
	size := k2.Vec2{math.round(src.w * scale), math.round(src.h * scale)}
	pos := k2.rect_center(box) - size / 2
	k2.draw_texture_fit(
		texture,
		src,
		k2.rect_from_pos_size({math.floor(pos.x), math.floor(pos.y)}, size),
	)
}

mail_attachments :: proc(bar: k2.Rect, config: GameConfig, new_best: bool) {
	k2.draw_rect({bar.x, bar.y, bar.w, 2}, RAISED_BEVEL.face)
	font := config.fonts.by_kind[.H1].font
	row := k2.rect_shrink(bar, 1, 0)
	row.h -= WINDOW_GAP // Keep the CV clear of the first summary page
	if cv, found := config.items[.Normal]; found {
		icon := k2.rect_cut_left(&row, MAIL_ICON_SIZE, 0)
		mail_sprite(cv.sprite, k2.get_texture_rect(cv.sprite), icon)
		k2.rect_cut_left(&row, WINDOW_PADDING, 0)
	}
	if new_best {
		message :: "New session best!"
		width := min(k2.measure_text(message, MAIL_LABEL_SIZE, font).x, row.w / 2)
		badge := k2.rect_cut_right(&row, width, 0)
		cat := k2.rect_cut_right(&row, MAIL_ICON_SIZE, WINDOW_PADDING)
		mail_sprite(config.player.sprite, player_frame_rect(config.player.sprite, .Rest), cat)
		mail_label(message, badge, font, LETTER_INK, .Right)
	}
	mail_label("Attachments", row, font, INDIGO, .Left)
}

mail_duration :: proc(elapsed: f64) -> string {
	seconds := int(elapsed)
	if seconds < 60 do return fmt.tprintf("%ds", seconds)
	return fmt.tprintf("%dm %ds", seconds / 60, seconds % 60)
}

@(private = "file")
mail_label :: proc(
	text: string,
	box: k2.Rect,
	font: k2.Font,
	color: k2.Color,
	align: TextAlignment,
	size: f32 = MAIL_LABEL_SIZE,
) {
	width := k2.measure_text(text, size, font).x
	window_draw_label(text, box, font, color, align, size * clamp(box.w / width, 0, 1))
}

@(private = "file")
mail_header :: proc(bar: k2.Rect, font: k2.Font, title: string, count := 0) {
	k2.draw_rect(bar, INDIGO)
	header := k2.rect_shrink(bar, MAIL_SPACING, 0)
	window_draw_label(title, header, font, PAPER_WHITE, .Left, MAIL_LABEL_SIZE)
	if count > 0 do window_draw_label(fmt.tprint(count), header, font, PAPER_WHITE, .Right, MAIL_LABEL_SIZE)
}

mail_draw_report :: proc(
	top: k2.Rect,
	config: GameConfig,
	best: u32,
	session: ^Session,
	count: int,
) {
	bar := top
	font := config.fonts.by_kind[.H1].font
	value_font := config.fonts.by_kind[.CardTitle]
	mail_header(bar, font, "Run summary")
	stats := [?]struct {
		label, value: string,
	} {
		{"Session best", format_score(best)},
		{"Survived", mail_duration(session.elapsed_time)},
		{"Best combo", format_score(session.best_combo)},
	}
	width := bar.w / len(stats)
	for stat, i in stats {
		col := k2.Rect{bar.x + f32(i) * width, bar.y + bar.h + WINDOW_PADDING, width, bar.h}
		mail_label(stat.label, col, font, INDIGO, .Center)
		col.y += col.h
		mail_label(stat.value, col, value_font.font, LETTER_INK, .Center, value_font.size)
	}

	if count == 0 do return
	bar.y += MAIL_SUMMARY_HEIGHT
	mail_header(bar, font, "Modifiers", count)
	first_y := bar.y + MAIL_LIST_HEADER_HEIGHT
	row := k2.Rect{bar.x + MAIL_SPACING, first_y, bar.w - 2 * MAIL_SPACING, MAIL_ROW_HEIGHT}
	for kind, i in session.modifier_picks {
		if kind == .Continue do continue
		if row.y > first_y do k2.draw_rect({bar.x + 1, row.y, bar.w - 2, 1}, RAISED_BEVEL.face)
		sprite := config.modifiers.sprites[kind]
		title := row
		icon := k2.rect_cut_left(&title, MAIL_ICON_SIZE, 0)
		mail_sprite(sprite, k2.get_texture_rect(sprite), icon)
		k2.rect_cut_left(&title, MAIL_SPACING, 0)
		text := fmt.tprint("Wave", i + 1)
		wave := k2.rect_cut_right(&title, k2.measure_text(text, MAIL_LABEL_SIZE, font).x, 0)
		title.w -= MAIL_SPACING
		mail_label(MODIFIER_CARDS[kind].title, title, font, LETTER_INK, .Left)
		window_draw_label(text, wave, font, INDIGO, .Right, MAIL_LABEL_SIZE)
		row.y += MAIL_ROW_HEIGHT
	}
}

mail_page :: proc(pages: MailPages, offset: f32, down: bool) -> f32 {
	if down do return pages.summary if offset < pages.summary else pages.limit
	return pages.summary if offset > pages.summary else 0
}

@(private = "file")
mail_scroll_input :: proc(scroll: ^MailScroll, pages: MailPages, height: f32) -> f32 {
	offset := scroll.offset
	when ODIN_OS == .JS {
		wheel := scroll.wheel
		offset += wheel[.Pixel] + wheel[.Line] * MAIL_LABEL_SIZE + wheel[.Page] * height
		scroll.wheel = {}
	} else {
		offset -= k2.get_mouse_wheel_delta() * MAIL_SCROLL_STEP
	}
	if k2.key_went_down(.Up, true) do offset -= MAIL_SCROLL_STEP
	if k2.key_went_down(.Down, true) do offset += MAIL_SCROLL_STEP
	if k2.key_went_down(.Page_Up, true) do offset = mail_page(pages, offset, false)
	if k2.key_went_down(.Page_Down, true) do offset = mail_page(pages, offset, true)
	if k2.key_went_down(.Home) do offset = 0
	if k2.key_went_down(.End) do offset = pages.limit
	return clamp(offset, 0, pages.limit)
}

mail_scroll :: proc(scroll: ^MailScroll, view, box: k2.Rect, pages: MailPages, dt: f32) {
	track := box
	up := k2.rect_cut_top(&track, box.w, 0)
	down := k2.rect_cut_bottom(&track, box.w, 0)
	track = k2.rect_shrink(track, 1, 1)
	thumb := track
	thumb.h = max(box.w, math.round(track.h * view.h / (view.h + pages.limit)))
	thumb_scale := (track.h - thumb.h) / max(1, pages.limit)
	offset := mail_scroll_input(scroll, pages, view.h)

	pressed := k2.mouse_button_went_down(.Left)
	mouse := game_mouse_position()
	if pressed || !k2.mouse_button_is_held(.Left) {
		scroll.drag, scroll.hold = {}, {}
	}
	if pressed {
		thumb.y += math.round(thumb_scale * offset)
		switch {
		case k2.point_in_rect(mouse, view):
			scroll.drag = {mouse.y, offset, -1}
		case k2.point_in_rect(mouse, thumb) && thumb_scale > 0:
			scroll.drag = {mouse.y, offset, 1 / thumb_scale}
		case k2.point_in_rect(mouse, up):
			scroll.hold = {-MAIL_SCROLL_STEP, 0.37}
		case k2.point_in_rect(mouse, down):
			scroll.hold = {MAIL_SCROLL_STEP, 0.37}
		case k2.point_in_rect(mouse, box):
			offset = mail_page(pages, offset, mouse.y > thumb.y)
		}
		offset += scroll.hold.step
	} else if scroll.drag.ratio != 0 {
		offset = scroll.drag.start_offset + (mouse.y - scroll.drag.start_y) * scroll.drag.ratio
	} else if scroll.hold.step != 0 {
		scroll.hold.repeat_in -= dt
		if scroll.hold.repeat_in <= 0 {
			offset += scroll.hold.step
			scroll.hold.repeat_in = 0.09
		}
	}
	scroll.offset = clamp(offset, 0, pages.limit)
	thumb.y = track.y + math.round(thumb_scale * scroll.offset)
	mail_draw_rail(box, up, down, thumb, scroll.offset, pages.limit)
}

@(private = "file")
mail_draw_rail :: proc(box, up, down, thumb: k2.Rect, offset, limit: f32) {
	window_draw_bevel(box, {RECESSED_BEVEL.top_left, PAPER_WHITE, RAISED_BEVEL.face})
	button := BevelColors{PAPER_WHITE, RAISED_BEVEL.bottom_right, RECESSED_BEVEL.face}
	window_draw_bevel(up, button)
	window_draw_bevel(down, button)
	top, bottom := k2.rect_center(up), k2.rect_center(down)
	up_ink := LETTER_INK if offset > 0 else RECESSED_BEVEL.top_left
	down_ink := LETTER_INK if offset < limit else RECESSED_BEVEL.top_left
	k2.draw_triangle({top + {-7, 4}, top + {0, -4}, top + {7, 4}}, up_ink)
	k2.draw_triangle({bottom + {-7, -4}, bottom + {7, -4}, bottom + {0, 4}}, down_ink)
	window_draw_bevel(thumb, RAISED_BEVEL)
}
