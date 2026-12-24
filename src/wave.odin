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
	stock_tint:     k2.Color,
	resting_bounds: k2.Rect,
	hover:          f32, // 0 at rest, 1 when fully focused
}

wave_menu_init :: proc(config: GameConfig) -> WaveMenu(Difficulty) {
	menu: WaveMenu(Difficulty)
	for difficulty, kind in DIFFICULTIES {
		append(
			&menu.cards,
			WaveMenuCard(Difficulty) {
				kind = kind,
				title = difficulty.title,
				description = difficulty.description,
				sprite = config.difficulty_sprites[kind],
			},
		)
	}
	wave_menu_layout(&menu, config.cards)
	return menu
}

wave_modifier_init :: proc(config: GameConfig, wave: int, lives: i8) -> WaveMenu(ModifierKind) {
	menu: WaveMenu(ModifierKind)
	for option in modifiers_pick(config, wave, lives) {
		description := config.modifiers.descriptions[option]
		if option == .GiveUp && lives == 1 {
			description = config.modifiers.give_up_one_heart_description
		}
		append(
			&menu.cards,
			WaveMenuCard(ModifierKind) {
				kind = option,
				title = MODIFIER_CARDS[option].title,
				description = description,
				sprite = config.modifiers.sprites[option],
			},
		)
	}
	wave_menu_layout(&menu, config.cards)
	return menu
}

@(private = "file")
wave_menu_layout :: proc(menu: ^WaveMenu($Kind), config: CardsConfig) {
	DEAL_OFFSCREEN_MARGIN :: 4

	screen := game_screen_size()
	mouse := game_mouse_position()
	source := k2.get_texture_rect(config.sprite)
	size := k2.Vec2{source.w, source.h} * config.scale
	menu.deal_origin = {(screen.x - size.x) / 2, screen.y + DEAL_OFFSCREEN_MARGIN}
	step := k2.Vec2{0, size.y + config.gap}
	start := (screen - size - step * f32(len(menu.cards) - 1)) / 2
	stock_tints := CARD_STOCK_TINTS
	for &option, i in menu.cards {
		option.stock_tint = stock_tints[i]
		option.resting_bounds = k2.rect_from_pos_size(start + f32(i) * step, size)
		if i == 0 || k2.point_in_rect(mouse, option.resting_bounds) do menu.selected = CardIndex(i)
	}
}

wave_menu_update :: proc(menu: ^WaveMenu($Kind), sounds: SoundsConfig, dt: f32) -> Maybe(Kind) {
	HOVER_DURATION :: 0.16

	direct_pick: Maybe(CardIndex)
	mouse := game_mouse_position()
	if k2.mouse_button_went_down(.Left) && menu.pick_elapsed == nil {
		// Check the click before moving the cards (we need to use the position they saw on screen).
		// Disable the in-flight for difficulty to avoid misclicks on start
		direct_pick = wave_card_at_pointer(menu, mouse, in_flight = Kind == ModifierKind)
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
		// Priority: A click on a card >> number keys >> arrow keys >> a pointer movement.
		// e.g., if the cursor rests on the middle card,
		//       pressing Right focuses on the right card (until the mouse moves again)

		if direct_pick == nil {
			for i in 0 ..< len(menu.cards) {
				number := k2.Keyboard_Key(int(k2.Keyboard_Key.N1) + i)
				numpad := k2.Keyboard_Key(int(k2.Keyboard_Key.NP_1) + i)
				if k2.key_went_down(number) || k2.key_went_down(numpad) {
					direct_pick = CardIndex(i)
					break
				}
			}
		}

		previous := menu.selected
		confirm := k2.key_went_down(.Enter)
		next := k2.key_went_down(.Down) || k2.key_went_down(.Right)
		prev := k2.key_went_down(.Up) || k2.key_went_down(.Left)
		direction := int(next) - int(prev)
		if direct_pick != nil {
			menu.selected = direct_pick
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
		if menu.selected != nil && (direct_pick != nil || confirm) {
			k2.play_sound(sounds.by_kind[.WaveNext])
			menu.pick_elapsed = 0
		} else if menu.selected != nil && menu.selected != previous {
			k2.play_sound(sounds.by_kind[.CardHover])
		} else if wave_menu_dealt_count(menu^) > previous_count {
			k2.play_sound(sounds.by_kind[.CardDeal])
		}
	}

	// Ease focus in on the selected card and out on the others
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
	HOVER_HEIGHT :: 8
	PICK_HEIGHT :: 16

	card := menu.cards[index]
	lift = HOVER_HEIGHT * math.smoothstep(f32(0), 1, card.hover)
	if elapsed, picking := menu.pick_elapsed.?; picking && index == menu.selected {
		t := min(elapsed / CARD_PICK_DURATION, 1)
		lift += PICK_HEIGHT * ease.quadratic_out(t)
	}
	lift = math.round(lift)

	// Ease out from the bottom center into the card's resting position
	deal_age := (menu.deal_elapsed.? or_else 0) - f32(index) * CARD_DEAL_STAGGER
	t := clamp(deal_age / CARD_DEAL_DURATION, 0, 1)
	progress := ease.cubic_out(t)
	face = card.resting_bounds
	face.x = math.round(math.lerp(menu.deal_origin.x, face.x, progress))
	face.y = math.round(math.lerp(menu.deal_origin.y, face.y, progress) - lift)
	return
}

wave_menu_draw_cards :: proc(config: GameConfig, menu: WaveMenu($Kind)) {
	dealt_count := wave_menu_dealt_count(menu)
	for index in CardIndex(0) ..< CardIndex(dealt_count) {
		if menu.pick_elapsed != nil && index == menu.selected do continue
		face, lift := wave_card_bounds(menu, index)
		wave_card_draw(menu.cards[index], face, lift, config.cards, config.fonts)
	}
	if index, ok := menu.selected.?; ok && menu.pick_elapsed != nil && int(index) < dealt_count {
		face, lift := wave_card_bounds(menu, index)
		wave_card_draw(menu.cards[index], face, lift, config.cards, config.fonts)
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
	SHADOW_OFFSET_Y :: 3
	RESTING_SHADOW_ALPHA, FOCUSED_SHADOW_ALPHA :: 60, 106
	PUNCH_FIELD_IN_SPRITE :: k2.Rect{51, 52, 143, 28}

	source := k2.get_texture_rect(config.sprite)
	shadow := face
	shadow.y += SHADOW_OFFSET_Y + lift
	shadow_alpha := u8(math.lerp(f32(RESTING_SHADOW_ALPHA), FOCUSED_SHADOW_ALPHA, card.hover))
	k2.draw_texture_fit(
		config.sprite,
		source,
		shadow,
		tint = k2.color_alpha(k2.BLACK, shadow_alpha),
	)
	k2.draw_texture_fit(config.sprite, source, face, tint = card.stock_tint)

	icon := wave_card_box(face, config.icon_box, config.scale)
	title := wave_card_box(face, config.title_box, config.scale)
	body := wave_card_box(face, config.description_box, config.scale)
	punch_field := wave_card_box(face, PUNCH_FIELD_IN_SPRITE, config.scale)
	wave_card_draw_icon(card.sprite, icon)
	wave_card_draw_text(card.title, title, fonts.by_kind[.CardTitle], center_y = true)
	wave_card_draw_text(
		card.description,
		body,
		fonts.by_kind[.CardBody],
		line_gap = -4,
		punch_field = punch_field,
		stock_tint = card.stock_tint,
	)
}

@(private = "file")
wave_card_box :: proc(card, box: k2.Rect, scale: f32) -> k2.Rect {
	return {card.x + box.x * scale, card.y + box.y * scale, box.w * scale, box.h * scale}
}

@(private = "file")
wave_card_draw_icon :: proc(sprite: k2.Texture, box: k2.Rect) {
	source := k2.get_texture_rect(sprite)
	scale := min(box.w / source.w, box.h / source.h)
	size := k2.Vec2{source.w, source.h} * scale
	x := math.floor(box.x + (box.w - size.x) / 2)
	dest := k2.rect_from_pos_size({x, box.y}, size)
	k2.draw_texture_fit(sprite, source, dest)
}

@(private = "file")
wave_card_draw_text :: proc(
	text: string,
	box: k2.Rect,
	font: FontConfig,
	center_y := false,
	line_gap: f32 = 0,
	punch_field: Maybe(k2.Rect) = nil,
	stock_tint := k2.WHITE,
) {
	wrapped, size, bounds := fit_text_into_box(text, box.w, box.h, font.font, font.size, line_gap)
	pos := k2.rect_top_left(box)
	if center_y do pos.y += math.floor((box.h - bounds.y) / 2)
	if field, ok := punch_field.?; ok {
		// Hide whole printed rows wherever the effect text overlaps the punch field
		PRINTED_ROWS :: 4
		MASK_ALPHA :: 191
		row_height := field.h / PRINTED_ROWS
		rows := clamp(math.ceil((pos.y + bounds.y - field.y) / row_height), 0, PRINTED_ROWS)
		if rows > 0 {
			// Match the paper under the printed rows after the sprite tint is applied.
			base := k2.f32_color_from_color(PAPER_WHITE)
			paper := k2.color_from_f32_color(base * k2.f32_color_from_color(stock_tint))
			k2.draw_rect(
				{field.x, field.y, field.w, rows * row_height},
				k2.color_alpha(paper, MASK_ALPHA),
			)
		}
	}
	for line in strings.split_lines_iterator(&wrapped) {
		k2.draw_text(line, pos, size, CARD_INK, font.font)
		pos.y += k2.measure_text(line, size, font.font).y + line_gap
	}
}

@(private = "file")
MIN_FONT_SIZE :: 2

fit_text_into_box :: proc(
	text: string,
	w, h: f32,
	font: k2.Font,
	initial_size: f32,
	line_gap: f32 = 0,
) -> (
	string,
	f32,
	k2.Vec2,
) {
	size := max(initial_size, MIN_FONT_SIZE)

	for {
		wrapped, wrapped_size := wrap_text(text, w, font, size)
		wrapped_size.y += f32(strings.count(wrapped, "\n")) * line_gap

		// If doesn't fit, try again with a smaller font
		if wrapped_size.x <= w && wrapped_size.y <= h || size == MIN_FONT_SIZE {
			return wrapped, size, wrapped_size
		}

		size = max(MIN_FONT_SIZE, size - 1)
	}
}

wrap_text :: proc(text: string, w: f32, font: k2.Font, size: f32) -> (string, k2.Vec2) {
	remaining := text
	wrapped := ""
	for line in strings.split_lines_iterator(&remaining) {
		words := line
		first, ok := strings.fields_iterator(&words)
		if !ok do continue
		wrapped =
			first if wrapped == "" else strings.concatenate({wrapped, "\n", first}, context.temp_allocator)

		for word in strings.fields_iterator(&words) {
			candidate := strings.concatenate({wrapped, " ", word}, context.temp_allocator)
			if k2.measure_text(candidate, size, font).x <= w {
				wrapped = candidate
			} else {
				wrapped = strings.concatenate({wrapped, "\n", word}, context.temp_allocator)
			}
		}
	}
	return wrapped, k2.measure_text(wrapped, size, font)
}
