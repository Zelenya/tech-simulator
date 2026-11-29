package game

import k2 "../karl2d"

@(private = "file")
MENU_BUTTON_SIZE :: k2.Vec2{288, 52}

MenuAction :: enum {
	Continue,
	NewRun,
	Settings,
	Quit,
	NoAction,
}

@(private = "file")
MenuButton :: struct {
	label:  string,
	action: MenuAction,
}

menu_title :: proc(fonts: FontsConfig, selection: ^int) -> MenuAction {
	buttons := [?]MenuButton{{"start", .NewRun}, {"desk setup", .Settings}, {"quit tech", .Quit}}
	return menu_buttons(fonts, selection, "CV Catcher", buttons)
}

menu_pause :: proc(fonts: FontsConfig, selection: ^int) -> MenuAction {
	buttons := [?]MenuButton {
		{"back to work", .Continue},
		{"restart", .NewRun},
		{"desk setup", .Settings},
		{"quit tech", .Quit},
	}
	action := menu_buttons(fonts, selection, "coffee break", buttons)
	if k2.key_went_down(.Escape) {
		selection^ = 0
		return .Continue
	}
	return action
}

@(private = "file")
menu_buttons :: proc(
	fonts: FontsConfig,
	selection: ^int,
	heading: string,
	buttons: [$N]MenuButton,
) -> MenuAction {
	heading_size := k2.measure_text(heading, MENU_TITLE_SIZE, fonts.title_font)
	row_sizes: [N]k2.Vec2
	for &size in row_sizes do size = MENU_BUTTON_SIZE
	heading_position, rows := menu_layout(heading_size, row_sizes)
	mouse := game_mouse_position()
	hovered := -1
	for row, i in rows {
		if k2.point_in_rect(mouse, row) {
			hovered = i
			break
		}
	}
	clicked := hovered >= 0 && k2.mouse_button_went_down(.Left)

	if clicked {
		selection^ = hovered
	} else if k2.key_went_down(.Up) && selection^ > 0 {
		selection^ -= 1
	} else if k2.key_went_down(.Down) && selection^ < len(buttons) - 1 {
		selection^ += 1
	} else if hovered >= 0 && k2.get_mouse_delta() != {} {
		selection^ = hovered
	}

	k2.draw_text(heading, heading_position, MENU_TITLE_SIZE, k2.BLACK, fonts.title_font)
	for button, i in buttons {
		menu_button_draw(button.label, rows[i], fonts.by_kind[.P], i == selection^)
	}

	if clicked || k2.key_went_down(.Enter) || k2.key_went_down(.Space) {
		action := buttons[selection^].action
		selection^ = 0
		return action
	}
	return .NoAction
}

// TODO
menu_settings :: proc(fonts: FontsConfig) -> bool {
	heading := "desk setup"
	heading_size := k2.measure_text(heading, MENU_TITLE_SIZE, fonts.title_font)
	heading_position, rows := menu_layout(heading_size, [1]k2.Vec2{MENU_BUTTON_SIZE})
	back := rows[0]
	k2.draw_text(heading, heading_position, MENU_TITLE_SIZE, k2.BLACK, fonts.title_font)
	menu_button_draw("back", back, fonts.by_kind[.P], selected = true)
	return(
		k2.key_went_down(.Escape) ||
		k2.key_went_down(.Enter) ||
		k2.key_went_down(.Space) ||
		(k2.mouse_button_went_down(.Left) && k2.point_in_rect(game_mouse_position(), back)) \
	)
}

@(private = "file")
menu_layout :: proc(
	heading_size: k2.Vec2,
	row_sizes: [$N]k2.Vec2,
) -> (heading_position: k2.Vec2, rows: [N]k2.Rect) {
	HEADING_GAP :: 44
	ROW_GAP :: 12

	center := game_screen_size() / 2
	block_height := heading_size.y + HEADING_GAP + f32(N - 1) * ROW_GAP
	for size in row_sizes do block_height += size.y
	heading_top := center.y - block_height / 2
	heading_position = {center.x - heading_size.x / 2, heading_top}

	row_top := heading_top + heading_size.y + HEADING_GAP
	for size, i in row_sizes {
		rows[i] = k2.rect_from_pos_size({center.x - size.x / 2, row_top}, size)
		row_top += size.y + ROW_GAP
	}
	return
}

@(private = "file")
menu_button_draw :: proc(label: string, box: k2.Rect, font: FontConfig, selected: bool) {
	k2.draw_rect(box, k2.WHITE)
	if selected do k2.draw_rect_outline(box, 5, k2.color_alpha(k2.GREEN, 200))
	center := k2.rect_top_left(box) + k2.Vec2{box.w, box.h} / 2
	size := f32(font.size)
	position := center - k2.measure_text(label, size, font.font) / 2
	k2.draw_text(label, position, size, k2.BLACK, font.font)
}
