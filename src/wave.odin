package game

import k2 "../karl2d"
import "core:math"
import "core:strings"

WaveMenu :: struct($Kind: typeid) {
	cards:    [dynamic; 3]WaveMenuCard(Kind),
	selected: int,
}

WaveMenuCard :: struct($Kind: typeid) {
	kind:        Kind,
	title:       string,
	description: string,
	sprite:      k2.Texture,
	card:        k2.Rect,
}

wave_menu_init :: proc(
	cards_config: CardsConfig,
	difficulties: [Difficulty]DifficultyConfig,
) -> WaveMenu(Difficulty) {
	menu: WaveMenu(Difficulty)
	for settings, kind in difficulties {
		append(&menu.cards, WaveMenuCard(Difficulty){
			kind = kind,
			title = settings.label,
			sprite = settings.sprite,
		})
	}
	wave_menu_layout(&menu, cards_config)
	return menu
}

wave_modifier_init :: proc(config: GameConfig, wave: int) -> WaveMenu(ModifierKind) {
	menu: WaveMenu(ModifierKind)
	for option in modifiers_pick(config, wave) {
		def := config.modifiers.by_kind[option]
		append(&menu.cards, WaveMenuCard(ModifierKind){
			kind        = option,
			title       = def.title,
			description = def.description,
			sprite      = def.sprite,
		})
	}
	wave_menu_layout(&menu, config.cards)
	return menu
}

@(private = "file")
wave_menu_layout :: proc(menu: ^WaveMenu($Kind), config: CardsConfig) {
	screen := game_screen_size()
	step := config.width + config.gap
	width := step * f32(len(menu.cards)) - config.gap
	for &option, i in menu.cards {
		option.card = {
			x = (screen.x - width) / 2 + f32(i) * step,
			y = (screen.y - config.height) / 2,
			w = config.width,
			h = config.height,
		}
	}
}

// TODO: Allow picks with 1,2,3
wave_menu_update :: proc($Kind: typeid, menu: ^WaveMenu(Kind)) -> Maybe(Kind) {
	if k2.key_went_down(.Left) do menu.selected -= 1
	if k2.key_went_down(.Right) do menu.selected += 1
	menu.selected = clamp(menu.selected, 0, len(menu.cards) - 1)

	mouse := game_mouse_position()
	mouse_over_card := false
	for option, i in menu.cards {
		if k2.point_in_rect(mouse, option.card) {
			menu.selected = i
			mouse_over_card = true
		}
	}

	if k2.key_went_down(.Enter) {
		return menu.cards[menu.selected].kind
	}

	if mouse_over_card && k2.mouse_button_went_down(.Left) {
		return menu.cards[menu.selected].kind
	}

	return nil
}

// TODO: change the order: make description central and move image next to the title
wave_menu_draw :: proc(
	$Kind: typeid,
	cards_config: CardsConfig,
	fonts_config: FontsConfig,
	menu: WaveMenu(Kind),
) {
	title_font := fonts_config.by_kind[.H1]
	description_font := fonts_config.by_kind[.P]

	for option, i in menu.cards {
		source := k2.get_texture_rect(cards_config.sprite)
		k2.draw_texture_fit(cards_config.sprite, source, option.card)

		color := k2.GREEN if i == menu.selected else k2.BLACK
		if i == menu.selected {
			k2.draw_rect_outline(option.card, 5, k2.color_alpha(color, 200))
		}

		// TODO: Could recalculate with just margin, remove width
		title_text_width := cards_config.width - cards_config.title_box.x_margin * 2
		// TODO: Should be done ones, not on each draw
		title_text, title_font_size, title_text_size := fit_text_into_box(
			option.title,
			title_text_width,
			cards_config.title_box.height,
			title_font.font,
			title_font.size,
		)
		box_position :=
			k2.rect_top_left(option.card) +
			{cards_config.title_box.x_margin, cards_config.title_box.top_y}
		box_size := k2.Vec2{title_text_width, cards_config.title_box.height}
		title_pos := box_position + box_size / 2 - title_text_size / 2
		k2.draw_text(title_text, title_pos, title_font_size, k2.BLACK, title_font.font)

		pic_source := k2.get_texture_rect(option.sprite)
		pic_top := cards_config.title_box.top_y + cards_config.title_box.height
		pic_bottom := option.card.h + cards_config.description_box.bottom_y
		// TODO: Hacky margin, it needs it's own one, or generic one
		pic_width :=
			option.card.w -
			max(cards_config.title_box.x_margin, cards_config.description_box.x_margin) * 2
		gap: f32 = 20
		pic_height := pic_bottom - pic_top - (gap * 2)
		scale := min(pic_width / pic_source.w, pic_height / pic_source.h)
		// Whole-pixel scaling keeps the illustrations crisp without stretching them.
		if scale >= 1 do scale = math.floor(scale)
		// TODO: Need to move this to config (and all the calculations need to be done once anyway)
		if scale > 0 {
			width := pic_source.w * scale
			height := pic_source.h * scale
			pic_rect := k2.Rect {
				x = math.floor(option.card.x + (option.card.w - width) / 2),
				y = math.floor(option.card.y + (pic_top + pic_bottom - height) / 2),
				w = width,
				h = height,
			}
			k2.draw_texture_fit(option.sprite, pic_source, pic_rect)
		}

		description_text_width := cards_config.width - cards_config.description_box.x_margin * 2
		// TODO: Should be done once, not on each draw
		description_text, description_font_size, description_text_size := fit_text_into_box(
			option.description,
			description_text_width,
			cards_config.description_box.height,
			description_font.font,
			description_font.size,
		)
		desc_box_position :=
			k2.rect_bottom_left(option.card) +
			{cards_config.description_box.x_margin, cards_config.description_box.bottom_y}
		desc_box_size := k2.Vec2{description_text_width, cards_config.description_box.height}
		description_pos := desc_box_position + desc_box_size / 2 - description_text_size / 2
		k2.draw_text(
			description_text,
			description_pos,
			description_font_size,
			k2.BLACK,
			description_font.font,
		)
	}
}

MIN_FONT_SIZE :: 2

// TODO: Consider passing `wrap` bool flag
// Try to fit word by word, and if it's not possible at the current font size, try with a smaller one
fit_text_into_box :: proc(
	text: string,
	w, h: f32,
	font: k2.Font,
	initial_size: f32,
) -> (
	string,
	f32,
	k2.Vec2,
) {
	size := max(initial_size, MIN_FONT_SIZE)

	for {
		wrapped, wrapped_size := wrap_text(text, w, font, size)

		// If doesn't fit, try again with a smaller font
		if wrapped_size.x <= w && wrapped_size.y <= h || size == MIN_FONT_SIZE {
			return wrapped, size, wrapped_size
		}

		size = max(MIN_FONT_SIZE, size - 1)
	}
}

// TODO: Should it short-circuit if it overflows on h mid-way?
wrap_text :: proc(text: string, w: f32, font: k2.Font, size: f32) -> (string, k2.Vec2) {
	remaining := text
	wrapped_text: string
	wrapped_text_size: k2.Vec2

	for word in strings.fields_iterator(&remaining) {
		candidate := strings.concatenate(
			{wrapped_text, len(wrapped_text) > 0 ? " " : "", word},
			context.temp_allocator,
		)
		candidate_size := k2.measure_text(candidate, size, font)

		// If doesn't fit width-wise, try with this word on the next line
		if candidate_size.x <= w {
			wrapped_text = candidate
			wrapped_text_size = candidate_size
		} else {
			wrapped_text = strings.concatenate({wrapped_text, "\n", word}, context.temp_allocator)
			wrapped_text_size = k2.measure_text(wrapped_text, size, font)
		}
	}

	return wrapped_text, wrapped_text_size
}
