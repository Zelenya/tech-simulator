package game

import k2 "../karl2d"

CREAM :: k2.Color{241, 223, 173, 255}
MINT :: k2.Color{150, 221, 201, 255}
DUSTY_ROSE :: k2.Color{234, 153, 159, 255}
PALE_BLUE :: k2.Color{168, 197, 230, 255}
PAPER_WHITE :: k2.Color{242, 240, 229, 255}
INDIGO :: k2.Color{67, 67, 106, 255}
NAVY :: k2.Color{30, 49, 104, 255}
TEAL :: k2.Color{86, 123, 121, 255}
AMBER :: k2.Color{154, 101, 47, 255}

CARD_STOCK_TINTS :: [?]k2.Color {
	{222, 186, 118, 255}, // Mustard
	{128, 193, 197, 255}, // Teal
	{237, 169, 176, 255}, // Pale rose
}

MENU_BACKDROP :: k2.Color{41, 39, 60, 124}

// TODO: Make those inks match when we unify background colors:
CARD_INK :: k2.Color{58, 39, 32, 255}
LETTER_INK :: k2.Color{52, 45, 49, 255}

color_scale_alpha :: proc(color: k2.Color, fraction: f32) -> k2.Color {
	return k2.color_alpha(color, u8(f32(color.a) * fraction))
}
