package game

import k2 "../karl2d"
import "core:fmt"
import "core:math"
import "core:math/rand"

@(private = "file")
MENU_BUTTON_SIZE :: k2.Vec2{288, 52}

@(private = "file")
SLIDER_THUMB_SIZE :: 16

MenuAction :: enum {
	NoAction,
	Continue,
	NewRun,
	Settings,
	Quit,
	SaveRun,
}

MenuRowIndex :: distinct int
FIRST_MENU_ROW :: MenuRowIndex(0)

@(private = "file")
MenuButton :: struct {
	label:  string,
	action: MenuAction,
}

TitleMenuState :: struct {
	selected: MenuRowIndex,
	papers:   MenuPapers,
}

menu_title_init :: proc() -> TitleMenuState {
	return {selected = FIRST_MENU_ROW, papers = menu_papers_init()}
}

menu_title :: proc(config: GameConfig, state: ^TitleMenuState, dt: f32) -> MenuAction {
	if document, found := config.items[.Normal]; found {
		menu_papers_make_it_rain(document.sprite, &state.papers, dt)
	}
	buttons := [?]MenuButton{{"start", .NewRun}, {"desk setup", .Settings}, {"quit tech", .Quit}}
	return menu_buttons(config.fonts, &state.selected, "CV Catcher", buttons)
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
	MIN_OPACITY, MAX_OPACITY :: 80, 142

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
		paper.opacity = MIN_OPACITY + (MAX_OPACITY - MIN_OPACITY) * depth
	}
	return papers
}

@(private = "file")
menu_papers_make_it_rain :: proc(sprite: k2.Texture, papers: ^MenuPapers, dt: f32) {
	MAX_TILT_RADIANS :: 0.10
	CENTER_OPACITY_FACTOR :: 0.5

	source := k2.get_texture_rect(sprite)
	aspect := source.w / source.h
	screen := game_screen_size()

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

		// Fade close to the title and buttons to keep those readable
		distance := clamp(abs(x - screen.x / 2) / MENU_BUTTON_SIZE.x, 0, 1)
		fade := CENTER_OPACITY_FACTOR + (1 - CENTER_OPACITY_FACTOR) * distance
		opacity := u8(paper.opacity * fade)

		dest := k2.rect_from_pos_size({x, y}, size)
		k2.draw_texture_fit(
			sprite,
			source,
			dest,
			size / 2,
			rotation,
			k2.color_alpha(k2.WHITE, opacity),
		)
	}
}

menu_pause :: proc(fonts: FontsConfig, selection: ^MenuRowIndex) -> MenuAction {
	buttons := [?]MenuButton {
		{"back to work", .Continue},
		{"restart", .NewRun},
		{"desk setup", .Settings},
		{"quit tech", .Quit},
	}
	action := menu_buttons(fonts, selection, "coffee break", buttons)
	return .Continue if k2.key_went_down(.Escape) else action
}

menu_gameover :: proc(
	fonts: FontsConfig,
	selection: ^MenuRowIndex,
	score: u32,
	run_saved: bool,
) -> MenuAction {
	PAPER_SIZE :: k2.Vec2{840, 340}
	OUTER_MARGIN :: 24

	APPLY_AGAIN :: MenuButton{"apply again", .NewRun}
	when ODIN_DEBUG {
		buttons := [?]MenuButton{APPLY_AGAIN, {"save to history", .SaveRun}}
		if run_saved do buttons[1] = {"saved", .NoAction}
	} else {
		buttons := [?]MenuButton{APPLY_AGAIN}
	}

	screen := game_screen_size()
	if screen.x <= 0 || screen.y <= 0 do return .NoAction

	paper_size := PAPER_SIZE
	paper_size.x = clamp(screen.x - 2 * OUTER_MARGIN, MENU_BUTTON_SIZE.x, PAPER_SIZE.x)
	position, rows := menu_button_layout(paper_size, len(buttons))
	menu_draw_rejection_letter(k2.rect_from_pos_size(position, paper_size), fonts, score)
	action := menu_button_rows(fonts.by_kind[.P], selection, buttons, rows)
	return .NewRun if k2.key_went_down(.R) else action
}

@(private = "file")
menu_draw_rejection_letter :: proc(paper: k2.Rect, fonts: FontsConfig, score: u32) {
	STATIONERY :: k2.Color{255, 250, 237, 255}
	LETTERHEAD :: k2.Color{126, 55, 66, 255}
	SHADOW_OFFSET :: 6
	SHADOW_ALPHA :: 52
	PAPER_PADDING :: k2.Vec2{40, 32}
	MASTHEAD_SIZE :: 20

	BODY ::
		"Thank you for your interest in joining our team.\n" +
		"We've decided to move forward with another candidate.\n\n" +
		"If another role catches your eye, please apply again.\n\n" +
		"Best regards,\n" +
		"The Hiring Team"

	shadow := paper
	shadow.x += SHADOW_OFFSET
	shadow.y += SHADOW_OFFSET
	k2.draw_rect(shadow, k2.color_alpha(LETTER_INK, SHADOW_ALPHA))
	k2.draw_rect(paper, STATIONERY)
	content := k2.rect_shrink(paper, PAPER_PADDING.x, PAPER_PADDING.y)

	heading := fonts.by_kind[.H1]
	font := fonts.by_kind[.P]
	masthead := k2.rect_cut_top(&content, 24, 0)
	k2.draw_text("CV CATCHER", k2.rect_top_left(masthead), MASTHEAD_SIZE, LETTERHEAD, heading.font)
	score_label := fmt.tprint("Final score:", format_score(score))
	score_width := k2.measure_text(score_label, MASTHEAD_SIZE, font.font).x
	score_position := k2.rect_top_right(masthead) - k2.Vec2{score_width, 0}
	k2.draw_text(score_label, score_position, MASTHEAD_SIZE, LETTER_INK, font.font)
	k2.draw_rect(k2.rect_cut_top(&content, 3, 8), LETTERHEAD)

	k2.rect_cut_top(&content, 24, 0)
	bounds := k2.measure_text(BODY, font.size, font.font)
	size := font.size * min(1, content.w / bounds.x, content.h / bounds.y)
	k2.draw_text(BODY, k2.rect_top_left(content), size, LETTER_INK, font.font)
}

@(private = "file")
SettingsControl :: enum {
	Music,
	Sounds,
	Back,
}

SettingsMenuState :: struct {
	selected: SettingsControl,
	dragging: bool,
}

menu_settings :: proc(
	fonts: FontsConfig,
	state: ^SettingsMenuState,
	audio: ^AudioSettings,
) -> bool {
	SLIDER_ROW_SIZE :: k2.Vec2{MENU_BUTTON_SIZE.x, 64}
	SLIDER_HIT_MARGIN_Y :: 12
	VOLUME_STEP :: 10

	heading := "desk setup"
	title := fonts.by_kind[.H1]
	heading_size := k2.measure_text(heading, title.size, title.font)
	row_sizes := [SettingsControl]k2.Vec2 {
		.Music  = SLIDER_ROW_SIZE,
		.Sounds = SLIDER_ROW_SIZE,
		.Back   = MENU_BUTTON_SIZE,
	}
	heading_position, rows := menu_layout(heading_size, row_sizes)

	sliders := #partial [SettingsControl]struct {
		label:  string,
		track:  k2.Rect,
		volume: ^int,
	} {
		.Music  = {"music", menu_slider_track(rows[.Music]), &audio.music},
		.Sounds = {"sounds", menu_slider_track(rows[.Sounds]), &audio.sounds},
	}

	// Check if we need to close
	mouse := game_mouse_position()
	pressed := k2.mouse_button_went_down(.Left)
	back := k2.key_went_down(.Escape) || (pressed && k2.point_in_rect(mouse, rows[.Back]))

	// Start a drag on the slider that received the press
	if pressed && !back {
		state.dragging = false
		for control in SettingsControl.Music ..= SettingsControl.Sounds {
			hit_box := k2.rect_expand(
				sliders[control].track,
				SLIDER_THUMB_SIZE / 2,
				SLIDER_HIT_MARGIN_Y,
			)
			if k2.point_in_rect(mouse, hit_box) {
				state.selected = control
				state.dragging = true
				break
			}
		}
	}

	// Unless we are dragging or leaving settings, move keyboard focus
	switch {
	case back, state.dragging:
	case k2.key_went_down(.Up) && state.selected > .Music:
		state.selected = SettingsControl(int(state.selected) - 1)
	case k2.key_went_down(.Down) && state.selected < .Back:
		state.selected = SettingsControl(int(state.selected) + 1)
	}

	// Handle Back or adjust the selected slider
	selected_slider := sliders[state.selected]
	volume := selected_slider.volume
	switch {
	case back:
	case state.selected == .Back:
		back = k2.key_went_down(.Enter) || k2.key_went_down(.Space)
	case state.dragging:
		track := selected_slider.track
		fraction := clamp((mouse.x - track.x) / track.w, 0, 1)
		volume^ = int(math.round(fraction * AUDIO_MAX_PERCENT))
		state.dragging = k2.mouse_button_is_held(.Left)
	case k2.key_went_down(.Left):
		volume^ = max(volume^ - VOLUME_STEP, 0)
	case k2.key_went_down(.Right):
		volume^ = min(volume^ + VOLUME_STEP, AUDIO_MAX_PERCENT)
	case k2.key_went_down(.Home):
		volume^ = 0
	case k2.key_went_down(.End):
		volume^ = AUDIO_MAX_PERCENT
	}

	// Draw the settings (even on the closing frame)
	font := fonts.by_kind[.P]
	k2.draw_text(heading, heading_position, title.size, k2.BLACK, title.font)
	for control in SettingsControl.Music ..= SettingsControl.Sounds {
		slider := sliders[control]
		menu_slider_draw(
			slider.label,
			rows[control],
			slider.track,
			font,
			slider.volume^,
			state.selected == control,
		)
	}
	menu_button_draw("back", rows[.Back], font, state.selected == .Back)
	return back
}


@(private = "file")
menu_buttons :: proc(
	fonts: FontsConfig,
	selection: ^MenuRowIndex,
	heading: string,
	buttons: [$N]MenuButton,
) -> MenuAction {
	title := fonts.by_kind[.H1]
	header_size := k2.measure_text(heading, title.size, title.font)
	heading_position, rows := menu_button_layout(header_size, N)
	k2.draw_text(heading, heading_position, title.size, k2.BLACK, title.font)
	return menu_button_rows(fonts.by_kind[.P], selection, buttons, rows)
}

@(private = "file")
menu_button_layout :: proc(
	header_size: k2.Vec2,
	$N: int,
) -> (
	heading_position: k2.Vec2,
	rows: [N]k2.Rect,
) {
	return menu_layout(header_size, [N]k2.Vec2{0 ..< N = MENU_BUTTON_SIZE})
}

@(private = "file")
menu_button_rows :: proc(
	button_font: FontConfig,
	selection: ^MenuRowIndex,
	buttons: [$N]MenuButton,
	rows: [N]k2.Rect,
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
	} else if k2.key_went_down(.Up) && selection^ > FIRST_MENU_ROW {
		selection^ -= 1
	} else if k2.key_went_down(.Down) && selection^ < MenuRowIndex(len(buttons) - 1) {
		if buttons[selection^ + 1].action != .NoAction do selection^ += 1
	} else if hovering_button && k2.get_mouse_delta() != {} {
		selection^ = row_index
	}

	for button, i in buttons {
		menu_button_draw(
			button.label,
			rows[i],
			button_font,
			MenuRowIndex(i) == selection^,
			button.action != .NoAction,
		)
	}

	if clicked || k2.key_went_down(.Enter) || k2.key_went_down(.Space) {
		return buttons[selection^].action
	}
	return .NoAction
}

@(private = "file")
menu_slider_track :: proc(row: k2.Rect) -> k2.Rect {
	TRACK_HEIGHT :: 4
	inside := k2.rect_shrink(row, SLIDER_THUMB_SIZE / 2, 0)
	return k2.rect_cut_bottom(&inside, TRACK_HEIGHT, SLIDER_THUMB_SIZE / 2)
}

@(private = "file")
menu_slider_draw :: proc(
	label: string,
	row, track: k2.Rect,
	font: FontConfig,
	percent: int,
	selected: bool,
) {
	size := font.size
	value := fmt.tprintf("%d%%", percent)
	value_width := k2.measure_text(value, size, font.font).x
	k2.draw_text(label, k2.rect_top_left(row), size, k2.BLACK, font.font)
	k2.draw_text(value, {row.x + row.w - value_width, row.y}, size, k2.BLACK, font.font)

	k2.draw_rect(track, k2.LIGHT_GRAY)
	fill := track
	fill.w *= audio_gain(percent)
	k2.draw_rect(fill, k2.GREEN)

	thumb_size := k2.Vec2{SLIDER_THUMB_SIZE, SLIDER_THUMB_SIZE}
	thumb_center := k2.Vec2{fill.x + fill.w, k2.rect_center(track).y}
	thumb := k2.rect_from_pos_size(thumb_center - thumb_size / 2, thumb_size)
	k2.draw_rect(thumb, k2.WHITE)
	k2.draw_rect_outline(thumb, 3, k2.GREEN if selected else k2.GRAY)
}

@(private = "file")
menu_layout :: proc(
	heading_size: k2.Vec2,
	row_sizes: [$N]k2.Vec2,
) -> (
	heading_position: k2.Vec2,
	rows: [N]k2.Rect,
) {
	HEADING_GAP :: 44
	ROW_GAP :: 12

	center := game_screen_size() / 2
	block_height := heading_size.y + HEADING_GAP + f32(len(row_sizes) - 1) * ROW_GAP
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
menu_button_draw :: proc(
	label: string,
	box: k2.Rect,
	font: FontConfig,
	selected: bool,
	enabled := true,
) {
	k2.draw_rect(box, k2.WHITE if enabled else k2.LIGHT_GRAY)
	if selected && enabled do k2.draw_rect_outline(box, 5, k2.color_alpha(k2.GREEN, 200))
	center := k2.rect_center(box)
	size := font.size
	position := center - k2.measure_text(label, size, font.font) / 2
	k2.draw_text(label, position, size, k2.BLACK if enabled else k2.DARK_GRAY, font.font)
}
