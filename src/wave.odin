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
		append(
			&menu.cards,
			WaveMenuCard(Difficulty) {
				kind = kind,
				title = settings.label,
				sprite = settings.sprite,
			},
		)
	}
	wave_menu_layout(&menu, cards_config)
	return menu
}

wave_modifier_init :: proc(config: GameConfig, wave: int) -> WaveMenu(ModifierKind) {
	menu: WaveMenu(ModifierKind)
	for option in modifiers_pick(config, wave) {
		def := config.modifiers.by_kind[option]
		append(
			&menu.cards,
			WaveMenuCard(ModifierKind) {
				kind = option,
				title = def.title,
				description = def.description,
				sprite = def.sprite,
			},
		)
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

wave_menu_draw :: proc(
	$Kind: typeid,
	cards_config: CardsConfig,
	fonts_config: FontsConfig,
	menu: WaveMenu(Kind),
) {
	for _, i in menu.cards {
		wave_card_draw(menu, i, cards_config, fonts_config)
	}
}

@(private = "file")
wave_card_draw :: proc(
	menu: WaveMenu($Kind),
	index: int,
	config: CardsConfig,
	fonts: FontsConfig,
) {
	card := menu.cards[index]
	face := card.card
	source := k2.get_texture_rect(config.sprite)
	k2.draw_texture_fit(config.sprite, source, face)
	if index == menu.selected do k2.draw_rect_outline(face, 5, k2.color_alpha(k2.GREEN, 200))

	// TODO: Move the illustration beside the title and center the description.
	title := k2.rect_shrink(face, config.title_box.x_margin, 0)
	title.y += config.title_box.top_y
	title.h = config.title_box.height
	description := k2.rect_shrink(face, config.description_box.x_margin, 0)
	description.y += face.h + config.description_box.bottom_y
	description.h = config.description_box.height
	wave_card_draw_text(card.title, title, fonts.by_kind[.H1])

	GAP :: 20
	art := k2.get_texture_rect(card.sprite)
	top := title.y + title.h
	scale := min(min(title.w, description.w) / art.w, (description.y - top - 2 * GAP) / art.h)
	// Whole-pixel scaling keeps the illustrations crisp without stretching them.
	if scale >= 1 do scale = math.floor(scale)
	if scale > 0 {
		size := k2.Vec2{art.w, art.h} * scale
		x := math.floor(face.x + (face.w - size.x) / 2)
		y := math.floor(top + (description.y - top - size.y) / 2)
		k2.draw_texture_fit(card.sprite, art, k2.rect_from_pos_size({x, y}, size))
	}

	wave_card_draw_text(card.description, description, fonts.by_kind[.P])
}

@(private = "file")
wave_card_draw_text :: proc(text: string, box: k2.Rect, font: FontConfig) {
	// TODO: Fit the text once when the menu is laid out.
	wrapped, size, bounds := fit_text_into_box(text, box.w, box.h, font.font, font.size)
	k2.draw_text(wrapped, k2.rect_center(box) - bounds / 2, size, k2.BLACK, font.font)
}

@(private = "file")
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
