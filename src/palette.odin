package game

import k2 "../karl2d"

// CC-29, in swatch order.
PAPER_WHITE :: k2.Color{242, 240, 229, 255}
SILVER :: k2.Color{184, 181, 185, 255}
GRAY :: k2.Color{134, 129, 136, 255}
GRAPHITE :: k2.Color{100, 99, 101, 255}
SLATE :: k2.Color{69, 68, 79, 255}
NAVY :: k2.Color{58, 56, 88, 255}
CHARCOAL :: k2.Color{33, 33, 35, 255}
INK :: k2.Color{53, 43, 66, 255}
INDIGO :: k2.Color{67, 67, 106, 255}
BLUE :: k2.Color{75, 128, 202, 255}
CYAN :: k2.Color{104, 194, 211, 255}
MINT :: k2.Color{162, 220, 199, 255}
CREAM :: k2.Color{237, 225, 158, 255}
GOLD :: k2.Color{211, 160, 104, 255}
RED :: k2.Color{180, 82, 82, 255}
PLUM :: k2.Color{106, 83, 110, 255}
VIOLET :: k2.Color{75, 65, 88, 255}
BROWN :: k2.Color{128, 73, 58, 255}
TAN :: k2.Color{167, 123, 91, 255}
SAND :: k2.Color{229, 206, 180, 255}
LIME :: k2.Color{194, 211, 104, 255}
GREEN :: k2.Color{138, 176, 96, 255}
TEAL :: k2.Color{86, 123, 121, 255}
FOREST :: k2.Color{78, 88, 74, 255}
OLIVE :: k2.Color{123, 114, 67, 255}
KHAKI :: k2.Color{178, 180, 126, 255}
DUSTY_ROSE :: k2.Color{237, 200, 196, 255}
LILAC :: k2.Color{207, 138, 203, 255}
MAUVE :: k2.Color{95, 85, 106, 255}

CARD_STOCK_TINTS :: [?]k2.Color{GOLD, CYAN, DUSTY_ROSE}
MENU_BACKDROP :: k2.Color{INK.r, INK.g, INK.b, 124}

color_scale_alpha :: proc(color: k2.Color, fraction: f32) -> k2.Color {
	return k2.color_alpha(color, u8(f32(color.a) * fraction))
}
