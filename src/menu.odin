package game

import k2 "../karl2d"
import "core:fmt"
import "core:math"
import "core:math/rand"

@(private = "file")
MENU_BUTTON_SIZE :: k2.Vec2{288, 52}

MenuAction :: enum {
	NoAction,
	Continue,
	NewRun,
	Settings,
	MainMenu,
	Quit,
	SaveRun,
}

MenuRowIndex :: distinct int
FIRST_MENU_ROW :: MenuRowIndex(0)

menu_confirm_pressed :: proc() -> bool {
	return k2.key_went_down(.Enter) || k2.key_went_down(.Space)
}

menu_pause_pressed :: proc() -> bool {
	return k2.key_went_down(.Escape) || k2.key_went_down(.P)
}

@(private = "file")
MenuButton :: struct {
	label:  string,
	action: MenuAction,
}

@(private = "file")
SETTINGS_BUTTON :: MenuButton{"desk setup", .Settings}

@(private = "file")
QUIT_BUTTON :: MenuButton{"quit tech", .Quit}

TitleMenuState :: struct {
	selected: MenuRowIndex,
	papers:   MenuPapers,
}

menu_title_init :: proc() -> TitleMenuState {
	return {selected = FIRST_MENU_ROW, papers = menu_papers_init()}
}

menu_title :: proc(fonts: FontsConfig, selection: ^MenuRowIndex) -> MenuAction {
	HEADING :: "Job Hunt Simulator"
	TITLE_SCALE :: 1.5

	when ODIN_OS == .JS {
		buttons := [?]MenuButton{{"start", .NewRun}, SETTINGS_BUTTON}
	} else {
		buttons := [?]MenuButton{{"start", .NewRun}, SETTINGS_BUTTON, QUIT_BUTTON}
	}
	title := fonts[.Display]
	text_size := title.size * TITLE_SCALE
	heading_size := k2.measure_text(HEADING, text_size, title.font)
	heading_position, rows := menu_button_layout(heading_size, len(buttons))
	k2.draw_text(HEADING, heading_position, text_size, PAPER_WHITE, title.font)
	return menu_button_rows(title.font, selection, buttons, rows)
}

@(private = "file")
MENU_PAPER_COUNT :: 15

MenuPapers :: [MENU_PAPER_COUNT]struct {
	lane:           f32,
	progress:       f32,
	sway_phase:     f32,
	height:         f32,
	fall_speed:     f32,
	sway_amplitude: f32,
	opacity:        f32,
}

@(private = "file")
menu_papers_init :: proc() -> MenuPapers {
	LANE_MARGIN :: 0.2
	MIN_HEIGHT, MAX_HEIGHT :: 30, 60
	MIN_FALL_SPEED, MAX_FALL_SPEED :: 80, 160
	MIN_SWAY, MAX_SWAY :: 3, 6
	FAR_OPACITY, NEAR_OPACITY :: 0.85, 1.0

	papers: MenuPapers
	random := rand.create(u64(MENU_PAPER_COUNT))
	gen := rand.default_random_generator(&random)
	for &paper, i in papers {
		offset := rand.float32_range(LANE_MARGIN, 1 - LANE_MARGIN, gen)
		paper.lane = (f32(i) + offset) / f32(len(papers))
		paper.progress = rand.float32(gen)
		// Closer papers should look larger, fall faster, and appear "clearer" (no atmosphere)
		depth := rand.float32(gen)
		paper.sway_phase = rand.float32_range(0, math.TAU, gen)
		paper.height = MIN_HEIGHT + (MAX_HEIGHT - MIN_HEIGHT) * depth
		paper.fall_speed = MIN_FALL_SPEED + (MAX_FALL_SPEED - MIN_FALL_SPEED) * depth
		paper.sway_amplitude = MIN_SWAY + (MAX_SWAY - MIN_SWAY) * depth
		paper.opacity = math.lerp(f32(FAR_OPACITY), NEAR_OPACITY, depth)
	}
	return papers
}

menu_title_draw_papers :: proc(config: GameConfig, papers: ^MenuPapers, dt: f32) {
	MAX_TILT_RADIANS :: 0.10

	sprite := config.items[.Normal].sprite
	source := k2.get_texture_rect(sprite)
	aspect := source.w / source.h
	padding := game_screen_padding()
	screen := game_screen_size() + 2 * padding

	for &paper in papers^ {
		// Advance the fall. We need to wrap beyond the edges so the tilted paper properly goes off screen
		size := k2.Vec2{aspect * paper.height, paper.height}
		offscreen_padding := max(size.x, size.y)
		travel := screen.y + 2 * offscreen_padding
		paper.progress = math.mod(paper.progress + paper.fall_speed * dt / travel, 1)
		y := paper.progress * travel - offscreen_padding

		// Sway and tilt once per fall
		flutter_angle := paper.sway_phase + paper.progress * math.TAU
		x := paper.lane * screen.x + math.sin(flutter_angle) * paper.sway_amplitude
		rotation := MAX_TILT_RADIANS * math.cos(flutter_angle)

		dest := k2.rect_from_pos_size(k2.Vec2{x, y} - padding, size)
		k2.draw_texture_fit(
			sprite,
			source,
			dest,
			size / 2,
			rotation,
			color_scale_alpha(k2.WHITE, paper.opacity),
		)
	}
}

menu_pause :: proc(fonts: FontsConfig, selection: ^MenuRowIndex) -> MenuAction {
	DIALOG :: DialogLayout {
		size           = {404, 338},
		side_padding   = 20,
		title_gap      = 18,
		bottom_padding = 28,
	}
	BUTTON_GAP :: 12

	buttons := [?]MenuButton {
		{"back to work", .Continue},
		{"restart", .NewRun},
		SETTINGS_BUTTON,
		MenuButton{"main menu", .MainMenu} if ODIN_OS == .JS else QUIT_BUTTON,
	}
	font := fonts[.Display].font
	content := window_draw_dialog("coffee break", DIALOG, font)
	rows: [len(buttons)]k2.Rect
	row_height := (content.h - (len(rows) - 1) * BUTTON_GAP) / len(rows)
	for &row, i in rows {
		row = k2.rect_cut_top(&content, row_height, 0 if i == 0 else BUTTON_GAP)
	}
	action := menu_button_rows(font, selection, buttons, rows)
	return .Continue if menu_pause_pressed() else action
}

menu_gameover :: proc(
	config: GameConfig,
	state: ^GameOverMenuState,
	session: ^Session,
	best: u32,
	dt: f32,
) -> MenuAction {
	DIALOG :: DialogLayout {
		size           = {736, 432},
		side_padding   = 16,
		title_gap      = MAIL_SPACING,
		bottom_padding = 16,
	}
	CAPTION_WIDTH :: 118
	APPLY_BUTTON_SIZE :: k2.Vec2{180, 50}

	APPLY_AGAIN :: MenuButton{"apply again", .NewRun}
	when DESKTOP_DEBUG {
		HISTORY_ROW :: MenuRowIndex(1)
		HISTORY_BUTTON_WIDTH :: 232
		buttons := [?]MenuButton{APPLY_AGAIN, {"save to history", .SaveRun}}
		if state.saved do buttons[HISTORY_ROW] = {"saved", .NoAction}
	} else {
		buttons := [?]MenuButton{APPLY_AGAIN}
	}

	screen := game_screen_size()
	if screen.x <= 0 || screen.y <= 0 do return .NoAction
	layout := DIALOG
	layout.size.x = min(layout.size.x, screen.x - 2 * DIALOG.side_padding)
	title, content := window_draw_dialog_frame(layout)
	font := config.fonts[.Display].font
	envelope := config.items[.Neutral].sprite
	icon := k2.rect_cut_left(&title, f32(envelope.width) + MAIL_SPACING, 0)
	icon.y += math.round((icon.h - f32(envelope.height)) / 2)
	k2.draw_texture(envelope, k2.rect_top_left(icon))
	window_draw_label("Desk Mail", title, font, PAPER_WHITE, .Left, MAIL_LABEL_SIZE)

	headers := [?]struct {
		label, value: string,
	} {
		{"From", "Hiring team"},
		{"Subject", fmt.tprint("Final score:", format_score(session.score))},
	}
	for field in headers {
		row := k2.rect_cut_top(&content, MAIL_BAR_HEIGHT, 0)
		row = k2.rect_shrink(row, MAIL_SPACING, 0)
		caption := k2.rect_cut_left(&row, CAPTION_WIDTH, 0)
		window_draw_label(field.label, caption, font, INK, .Left, MAIL_LABEL_SIZE)
		window_draw_label(field.value, row, font, INK, .Left, MAIL_LABEL_SIZE)
	}

	footer := k2.rect_cut_bottom(&content, APPLY_BUTTON_SIZE.y, 0)
	rows: [len(buttons)]k2.Rect
	rows[FIRST_MENU_ROW] = k2.rect_cut_right(&footer, min(APPLY_BUTTON_SIZE.x, footer.w / 2), 0)
	when DESKTOP_DEBUG {
		history_width := min(HISTORY_BUTTON_WIDTH, footer.w - WINDOW_PADDING)
		rows[HISTORY_ROW] = k2.rect_cut_left(&footer, history_width, 0)
	}

	k2.rect_cut_top(&content, MAIL_SPACING / 2, 0)
	k2.rect_cut_bottom(&content, MAIL_SPACING, 0)
	menu_draw_rejection_letter(content, config, state, session, best, dt)
	// The first action is on the right (reserve Up and Down for the document)
	action := menu_button_rows(
		font,
		&state.selected,
		buttons,
		rows,
		MAIL_LABEL_SIZE,
		{.Right, .Left},
	)
	return .NewRun if k2.key_went_down(.R) else action
}

@(private = "file")
menu_draw_rejection_letter :: proc(
	pane: k2.Rect,
	config: GameConfig,
	state: ^GameOverMenuState,
	session: ^Session,
	best: u32,
	dt: f32,
) {
	BODY :: [?]string {
		"Thank you for your interest in joining our team.",
		"We've decided to move forward with another candidate.",
		"",
		"If another role catches your eye, please apply again.",
		"",
		"Best regards,",
		"The Hiring Team",
	}
	PARAGRAPH_GAP :: 16

	view := window_draw_bevel(pane, RECESSED_BEVEL)
	rail := k2.rect_cut_right(&view, 20, 2)
	rail = k2.rect_shrink(rail, 0, 2)
	if view.w <= 0 do return

	font := config.fonts[.UI]
	width: f32
	for line in BODY do width = max(width, k2.measure_text(line, font.size, font.font).x)
	size := font.size * clamp((view.w - 22) / width, 0, 1)
	line_y: [len(BODY)]f32
	y: f32 = MAIL_TOP
	for line, i in BODY {
		line_y[i] = y
		y += PARAGRAPH_GAP if line == "" else size
	}
	divider := math.floor(y + 10)
	pages := mail_pages(view.h, divider, session.modifier_picks[:])
	mail_scroll(&state.scroll, view, rail, pages, dt)

	camera := game_camera()
	origin := k2.world_to_screen(k2.rect_top_left(view), camera)
	k2.set_scissor_rect(k2.rect_from_pos_size(origin, k2.Vec2{view.w, view.h} * camera.zoom))
	defer k2.set_scissor_rect(nil)

	view.y -= math.round(state.scroll.offset)
	for line, i in BODY {
		k2.draw_text(line, {view.x + 12, view.y + line_y[i]}, size, INK, font.font)
	}

	bar := k2.Rect{view.x + 14, view.y + divider, view.w - 28, MAIL_ATTACHMENTS_HEIGHT}
	mail_attachments(bar, config, state.new_best)
	bar.y += bar.h
	bar.h = MAIL_BAR_HEIGHT
	if bar.y < pane.y + pane.h do mail_draw_report(bar, config, best, session, pages.pick_count)
}

@(private = "file")
SettingsControl :: enum {
	Music,
	Sounds,
	KeyboardSpeed,
	Back,
}

SettingsMenuState :: struct {
	selected:    SettingsControl,
	// To avoid jumping, remember the point where the thumb was grabbed
	grab_offset: Maybe(f32),
}

@(private = "file")
SettingsSlider :: struct {
	control: SettingsControl,
	label:   string,
	value:   ^Percent,
	minimum: Percent,
	row:     SliderRow,
}

@(private = "file")
slider_fraction :: proc(slider: SettingsSlider) -> f32 {
	return f32(slider.value^ - slider.minimum) / f32(100 - slider.minimum)
}

menu_settings :: proc(
	fonts: FontsConfig,
	state: ^SettingsMenuState,
	audio: ^AudioSettings,
	keyboard_speed: ^Percent,
) -> bool {
	DIALOG :: DialogLayout {
		size           = {476, 398},
		side_padding   = 28,
		title_gap      = 17,
		bottom_padding = 19,
	}
	SLIDER_ROW_GAP :: 28
	STEP :: Percent(10)

	font := fonts[.Display].font
	content := window_draw_dialog(SETTINGS_BUTTON.label, DIALOG, font)
	back_box := window_footer_button_rect(&content)
	sliders := [?]SettingsSlider {
		{.Music, "music", &audio.music, 0, window_slider_row(&content)},
		{.Sounds, "sounds", &audio.sounds, 0, window_slider_row(&content, SLIDER_ROW_GAP)},
		{
			.KeyboardSpeed,
			"keyboard speed",
			keyboard_speed,
			50,
			window_slider_row(&content, SLIDER_ROW_GAP),
		},
	}

	mouse := game_mouse_position()
	pressed := k2.mouse_button_went_down(.Left)
	moved := k2.get_mouse_delta() != {}
	hovered: Maybe(SettingsControl)
	if pressed do state.grab_offset = nil

	if k2.point_in_rect(mouse, back_box) {
		hovered = .Back
	} else if moved || pressed {
		for slider in sliders {
			thumb := window_slider_thumb(slider.row.track, slider_fraction(slider))
			on_thumb := k2.point_in_rect(mouse, thumb)
			if on_thumb || k2.point_in_rect(mouse, slider.row.track) {
				hovered = slider.control
				if pressed {
					state.selected = slider.control
					state.grab_offset = mouse.x - k2.rect_center(thumb).x if on_thumb else 0
				}
				break
			}
		}
	}

	back := k2.key_went_down(.Escape) || (pressed && hovered == .Back)
	grab_offset, dragging := state.grab_offset.?
	switch {
	case back, dragging:
	case k2.key_went_down(.Up) && state.selected > .Music:
		state.selected = SettingsControl(int(state.selected) - 1)
	case k2.key_went_down(.Down) && state.selected < .Back:
		state.selected = SettingsControl(int(state.selected) + 1)
	case moved && hovered != nil:
		state.selected = hovered.?
	}

	if state.selected == .Back do back = back || menu_confirm_pressed()

	for slider in sliders {
		selected := state.selected == slider.control
		if selected && !back {
			value := int(slider.value^)
			switch {
			case dragging:
				travel := window_slider_travel(slider.row.track)
				fraction := clamp((mouse.x - grab_offset - travel.x) / travel.w, 0, 1)
				value = int(slider.minimum) + int(math.round(fraction * f32(100 - slider.minimum)))
				if !k2.mouse_button_is_held(.Left) do state.grab_offset = nil
			case k2.key_went_down(.Left):
				value -= int(STEP)
			case k2.key_went_down(.Right):
				value += int(STEP)
			case k2.key_went_down(.Home):
				value = int(slider.minimum)
			case k2.key_went_down(.End):
				value = 100
			}
			slider.value^ = Percent(clamp(value, int(slider.minimum), 100))
		}
		window_draw_slider(
			slider.row,
			slider.label,
			fmt.tprintf("%d%%", slider.value^),
			font,
			slider_fraction(slider),
			selected,
		)
	}
	window_draw_button("back", back_box, font, state.selected == .Back)
	return back
}

@(private = "file")
menu_button_layout :: proc(
	header_size: k2.Vec2,
	$N: int,
) -> (
	heading_position: k2.Vec2,
	rows: [N]k2.Rect,
) {
	HEADING_GAP :: 44
	ROW_GAP :: 12

	center := game_screen_size() / 2
	step := MENU_BUTTON_SIZE.y + ROW_GAP
	block_height := header_size.y + HEADING_GAP + f32(N) * step - ROW_GAP
	heading_position = center - k2.Vec2{header_size.x, block_height} / 2

	pos := k2.Vec2 {
		center.x - MENU_BUTTON_SIZE.x / 2,
		heading_position.y + header_size.y + HEADING_GAP,
	}
	for &row in rows {
		row = k2.rect_from_pos_size(pos, MENU_BUTTON_SIZE)
		pos.y += step
	}
	return
}

@(private = "file")
menu_button_rows :: proc(
	font: k2.Font,
	selection: ^MenuRowIndex,
	buttons: [$N]MenuButton,
	rows: [N]k2.Rect,
	text_size: f32 = WINDOW_LABEL_SIZE,
	keys: [2]k2.Keyboard_Key = {.Up, .Down},
) -> MenuAction {
	mouse := game_mouse_position()
	hovered: Maybe(MenuRowIndex)
	for row, i in rows {
		if k2.point_in_rect(mouse, row) {
			hovered = MenuRowIndex(i)
			break
		}
	}
	row_index, under_mouse := hovered.?
	hovering_button := under_mouse && buttons[row_index].action != .NoAction
	clicked := hovering_button && k2.mouse_button_went_down(.Left)

	if clicked {
		selection^ = row_index
	} else if k2.key_went_down(keys[0]) && selection^ > FIRST_MENU_ROW {
		selection^ -= 1
	} else if k2.key_went_down(keys[1]) && selection^ < MenuRowIndex(len(buttons) - 1) {
		if buttons[selection^ + 1].action != .NoAction do selection^ += 1
	} else if hovering_button && k2.get_mouse_delta() != {} {
		selection^ = row_index
	}

	for button, i in buttons {
		window_draw_button(
			button.label,
			rows[i],
			font,
			MenuRowIndex(i) == selection^,
			button.action != .NoAction,
			text_size,
		)
	}

	if clicked || menu_confirm_pressed() do return buttons[selection^].action
	return .NoAction
}
