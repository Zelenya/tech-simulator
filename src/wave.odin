package game

import k2 "../karl2d"
import "core:math"
import "core:math/ease"
import "core:strings"

@(private = "file")
CARD_DEAL_DURATION :: 0.30
@(private = "file")
CARD_DEAL_STAGGER :: 0.075
@(private = "file")
CARD_PICK_DURATION :: 0.10

CardIndex :: distinct int

WaveMenu :: struct($Kind: typeid) {
	cards:        [dynamic; 3]WaveMenuCard(Kind),
	selected:     Maybe(CardIndex),
	deal_origin:  k2.Vec2,
	deal_elapsed: Maybe(f32),
	pick_elapsed: Maybe(f32),
}

WaveMenuCard :: struct($Kind: typeid) {
	kind:           Kind,
	title:          string,
	description:    string,
	sprite:         k2.Texture,
	resting_bounds: k2.Rect,
	hover:          f32, // 0 at rest, 1 when fully raised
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
	mouse := game_mouse_position()
	menu.deal_origin = {(screen.x - config.width) / 2, screen.y + 4}
	step := config.width + config.gap
	width := step * f32(len(menu.cards)) - config.gap
	for &option, i in menu.cards {
		option.resting_bounds = {
			x = (screen.x - width) / 2 + f32(i) * step,
			y = (screen.y - config.height) / 2,
			w = config.width,
			h = config.height,
		}
		if i == 0 || k2.point_in_rect(mouse, option.resting_bounds) do menu.selected = CardIndex(i)
	}
}

// TODO: Allow picks with 1,2,3
wave_menu_update :: proc(menu: ^WaveMenu($Kind), sounds: SoundsConfig, dt: f32) -> Maybe(Kind) {
	HOVER_DURATION :: 0.10

	clicked: Maybe(CardIndex)
	mouse := game_mouse_position()
	if k2.mouse_button_went_down(.Left) && menu.pick_elapsed == nil {
		// Check the click before moving the cards (we need to use the position they saw on screen)
		clicked = wave_card_at_pointer(menu, mouse, in_flight = true)
	}

	// Advance the deal
	last := CardIndex(len(menu.cards) - 1)
	previous_count := wave_menu_dealt_count(menu^)
	menu.deal_elapsed = min(
		(menu.deal_elapsed.? or_else 0) + dt,
		f32(last) * CARD_DEAL_STAGGER + CARD_DEAL_DURATION,
	)

	if elapsed, picking := menu.pick_elapsed.?; picking {
		// Finish the pick once the selected card has been visible long enough
		index := menu.selected.?
		elapsed += dt
		menu.pick_elapsed = elapsed
		visible_at := f32(index) * CARD_DEAL_STAGGER
		if elapsed >= CARD_PICK_DURATION &&
		   menu.deal_elapsed.? >= visible_at + CARD_PICK_DURATION {
			return menu.cards[index].kind
		}
	} else {
		// Update the selection from mouse or keyboard.
		// Priority: A click on a card >> arrow keys >> a pointer movement.
		// e.g., if the cursor rests on the middle card,
		//       pressing Right focuses on the right card (until the mouse moves again)
		previous := menu.selected
		confirm := k2.key_went_down(.Enter)
		direction := int(k2.key_went_down(.Right)) - int(k2.key_went_down(.Left))
		if clicked != nil {
			menu.selected = clicked
		} else if direction != 0 && last >= 0 {
			if index, ok := menu.selected.?; ok {
				menu.selected = clamp(index + CardIndex(direction), 0, last)
			} else {
				menu.selected = 0 if direction > 0 else last
			}
		} else if !confirm && (k2.get_mouse_delta() != {} || menu.selected == nil) {
			menu.selected = wave_card_at_pointer(menu, mouse, in_flight = false)
		}

		// Start a pick or play a sound
		if menu.selected != nil && (clicked != nil || confirm) {
			k2.play_sound(sounds.by_kind[.WaveNext])
			menu.pick_elapsed = 0
		} else if menu.selected != nil && menu.selected != previous {
			k2.play_sound(sounds.by_kind[.CardHover])
		} else if wave_menu_dealt_count(menu^) > previous_count {
			k2.play_sound(sounds.by_kind[.CardDeal])
		}
	}

	// Raise the selected card and rest the others
	step := dt / HOVER_DURATION
	for &card, i in menu.cards {
		card.hover = clamp(card.hover + (step if CardIndex(i) == menu.selected else -step), 0, 1)
	}
	return nil
}

@(private = "file")
wave_menu_dealt_count :: proc(menu: WaveMenu($Kind)) -> int {
	elapsed, started := menu.deal_elapsed.?
	if !started do return 0
	return min(1 + int(elapsed / CARD_DEAL_STAGGER), len(menu.cards))
}

@(private = "file")
wave_card_at_pointer :: proc(
	menu: ^WaveMenu($Kind),
	mouse: k2.Vec2,
	in_flight: bool,
) -> Maybe(CardIndex) {
	// The last drawn card is on top where the moving faces overlap
	#reverse for card, i in menu.cards[:wave_menu_dealt_count(menu^)] {
		index := CardIndex(i)
		hit, _ := wave_card_bounds(menu^, index)
		settled := menu.deal_elapsed.? >= f32(index) * CARD_DEAL_STAGGER + CARD_DEAL_DURATION
		// Allow clicks at the bottom edge even when the card rises
		if settled do hit.h = card.resting_bounds.y + card.resting_bounds.h - hit.y
		if k2.point_in_rect(mouse, hit) do return index if settled || in_flight else nil
	}
	return nil
}

@(private = "file")
wave_card_bounds :: proc(menu: WaveMenu($Kind), index: CardIndex) -> (face: k2.Rect, lift: f32) {
	HOVER_HEIGHT :: 12
	PICK_HEIGHT :: 16

	card := menu.cards[index]
	lift = HOVER_HEIGHT * math.smoothstep(f32(0), 1, card.hover)
	if elapsed, picking := menu.pick_elapsed.?; picking && index == menu.selected {
		t := min(elapsed / CARD_PICK_DURATION, 1)
		lift += PICK_HEIGHT * ease.quadratic_out(t)
	}
	lift = math.round(lift)

	// Ease out from the bottom center into the card's resting position
	elapsed := menu.deal_elapsed.? or_else 0
	t := clamp((elapsed - f32(index) * CARD_DEAL_STAGGER) / CARD_DEAL_DURATION, 0, 1)
	progress := ease.cubic_out(t)
	face = card.resting_bounds
	face.x = math.round(math.lerp(menu.deal_origin.x, face.x, progress))
	face.y = math.round(math.lerp(menu.deal_origin.y, face.y, progress) - lift)
	return
}

wave_menu_draw :: proc(
	cards_config: CardsConfig,
	fonts_config: FontsConfig,
	menu: WaveMenu($Kind),
) {
	dealt_count := wave_menu_dealt_count(menu)
	for index in CardIndex(0) ..< CardIndex(dealt_count) {
		if menu.pick_elapsed != nil && index == menu.selected do continue
		face, lift := wave_card_bounds(menu, index)
		wave_card_draw(menu.cards[index], face, lift, cards_config, fonts_config)
	}
	if index, ok := menu.selected.?; ok && menu.pick_elapsed != nil && int(index) < dealt_count {
		face, lift := wave_card_bounds(menu, index)
		wave_card_draw(menu.cards[index], face, lift, cards_config, fonts_config)
	}
}

@(private = "file")
wave_card_draw :: proc(
	card: WaveMenuCard($Kind),
	face: k2.Rect,
	lift: f32,
	config: CardsConfig,
	fonts: FontsConfig,
) {
	source := k2.get_texture_rect(config.sprite)
	shadow := face
	shadow.x += 3 + math.round(lift / 4)
	shadow.y += 4 + lift
	k2.draw_texture_fit(config.sprite, source, shadow, tint = k2.color_alpha(k2.BLACK, 60))
	k2.draw_texture_fit(config.sprite, source, face)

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
