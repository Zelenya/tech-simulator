package game_tests

import game "../src"
import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:testing"

@(test)
game_config_and_assets_load :: proc(t: ^testing.T) {
	root, err := game.game_config_read()
	if !testing.expectf(t, err == nil, "%v", err) do return
	config, issue := game.parse_game_config(root, context.temp_allocator)
	if !testing.expectf(t, issue == nil, "%v", issue) do return

	check :: proc(t: ^testing.T, $directory: string, name, extension: string) {
		filename := fmt.tprintf("%s.%s", name, extension)
		data, err := game.asset_bytes(directory, filename)
		if !testing.expectf(t, err == nil, "%v", err) do return
		testing.expectf(t, len(data) > 0, "Empty asset %s/%s", directory, filename)
	}

	for sound in game.SOUND_NAMES do check(t, "sounds", sound, "wav")
	for piece in config.background {
		testing.expectf(
			t,
			piece.width > 0 && piece.height > 0,
			"Invalid dimensions for %s",
			piece.name,
		)
		check(t, "sprites", piece.name, "png")
	}
	for font in config.fonts do testing.expect(t, font.size > 0)
	for difficulty in game.DIFFICULTIES do check(t, "sprites", difficulty.sprite, "png")
	for def in game.ITEM_DEFINITIONS do check(t, "sprites", def.sprite, "png")
	for modifier in game.MODIFIER_CARDS do check(t, "sprites", modifier.sprite, "png")
	check(t, "sprites", game.CARD_SPRITE, "png")
	check(t, "sprites", game.LIVES_SPRITE, "png")
	check(t, "sprites", game.PLAYER_SPRITE, "png")
	check(t, "sprites", "mail-paperclip", "png")
	check(t, "sprites", "mail-trophy", "png")
	check(t, "fonts", "Monogram", "ttf")
}

@(test)
missing_asset_returns_an_error :: proc(t: ^testing.T) {
	data, err := game.asset_bytes("sprites", "missing-sprite.png")
	testing.expect(t, err != nil && len(data) == 0)
}

@(test)
config_requires_all_fields :: proc(t: ^testing.T) {
	root, err := game.game_config_read()
	if !testing.expectf(t, err == nil, "%v", err) do return

	// Exercise the real keys without keeping a second list of fields in the test
	check :: proc(t: ^testing.T, root, obj: json.Object, path: string) {
		keys := make([dynamic]string, context.temp_allocator)
		for key in obj do append(&keys, key)
		fields := obj
		for key in keys {
			saved := fields[key]
			delete_key(&fields, key)
			_, issue := game.parse_game_config(root, context.temp_allocator)
			fields[key] = saved
			expected := fmt.tprintf("Invalid %v: missing required field '%v'", path, key)
			testing.expectf(t, issue == expected, "Expected %s, got %v", expected, issue)
		}
	}

	check(t, root, root, "game_config")
	for key, value in root {
		path := fmt.tprintf("game_config.%s", key)
		#partial switch section in value {
		case json.Object:
			check(t, root, section, path)
		case json.Array:
			check(t, root, section[0].(json.Object), fmt.tprintf("%s[0]", path))
		}
	}
	items := root["items"].(json.Object)
	check(t, root, items["normal"].(json.Object), "game_config.items.normal")
}

@(test)
config_invalid_values :: proc(t: ^testing.T) {
	root, err := game.game_config_read()
	if !testing.expectf(t, err == nil, "%v", err) do return

	items := root["items"].(json.Object)
	waves := root["waves"].(json.Array)
	item := items["normal"].(json.Object)
	costly := make(json.Array, 1, context.temp_allocator)
	costly[0] = "LowerQualityBar"
	cases := []struct {
		obj:      json.Object,
		key:      string,
		bad:      json.Value,
		expected: string,
	} {
		{root, "item_pool", false, "game_config.item_pool: expected object"},
		{root, "items", json.Array{}, "game_config.items: expected object"},
		{item, "weight", json.Null(nil), "items.normal.weight: value must not be null"},
		{item, "points", "30", "items.normal.points: expected u32"},
		{item, "points", json.Float(1.5), "points: expected u32"},
		{item, "weight", json.Integer(-1), "Weight for"},
		{item, "weight", json.Integer(max(int)), "Weight for"},
		{waves[0].(json.Object), "duration", json.Integer(0), "waves[0].duration"},
		{waves[0].(json.Object), "modifiers", json.Array{}, "no choice available at one life"},
		{waves[0].(json.Object), "modifiers", costly, "no choice available at one life"},
		{waves[1].(json.Object), "speed_multiplier", json.Integer(0), "waves[1].speed_multiplier"},
		{
			waves[1].(json.Object),
			"speed_multiplier",
			json.Integer(-1),
			"waves[1].speed_multiplier",
		},
		{waves[1].(json.Object), "spawn_multiplier", json.Integer(0), "Invalid spawn interval"},
	}
	for &c in cases {
		saved := c.obj[c.key]
		c.obj[c.key] = c.bad
		_, issue := game.parse_game_config(root, context.temp_allocator)
		c.obj[c.key] = saved
		message, failed := issue.?
		testing.expectf(
			t,
			failed && strings.contains(message, c.expected),
			"Expected %s, got %v",
			c.expected,
			issue,
		)
	}

	item["sprite"] = "replacement"
	_, extra := game.parse_game_config(root, context.temp_allocator)
	testing.expect(
		t,
		extra ==
		"Invalid game_config.items.normal.sprite: only weight and points are configurable",
	)
	delete_key(&item, "sprite")

	names := waves[0].(json.Object)["modifiers"].(json.Array)
	names[0] = false
	_, issue := game.parse_game_config(root, context.temp_allocator)
	testing.expect(t, issue == "Invalid game_config.waves[0].modifiers[0]: expected string")
}

@(test)
config_reports_unknown_item_name :: proc(t: ^testing.T) {
	root, err := game.game_config_read()
	if !testing.expectf(t, err == nil, "%v", err) do return
	items := root["items"].(json.Object)
	items["normla"] = items["normal"]
	expected := "Invalid game_config.items: unknown item 'normla'"
	_, extra := game.parse_game_config(root, context.temp_allocator)
	testing.expect(t, extra == expected)

	delete_key(&items, "normal")
	_, typo := game.parse_game_config(root, context.temp_allocator)
	testing.expect(t, typo == expected)
}

@(test)
config_preserves_values :: proc(t: ^testing.T) {
	root, err := game.game_config_read()
	if !testing.expectf(t, err == nil, "%v", err) do return
	items := root["items"].(json.Object)
	normal := items["normal"].(json.Object)
	normal["weight"] = json.Integer(7)
	normal["points"] = json.Integer(125)
	call := items["call"].(json.Object)
	call["points"] = json.Integer(0)
	pool := root["item_pool"].(json.Object)
	initial := root["waves"].(json.Array)[0].(json.Object)
	initial["speed_multiplier"] = json.Integer(0)
	pool["good_to_bad_ratio"] = json.Float(0.25)
	config, issue := game.parse_game_config(root, context.temp_allocator)
	if !testing.expectf(t, issue == nil, "%v", issue) do return
	testing.expect(
		t,
		config.items[.Normal].weight == 7 &&
		config.items[.Normal].effect == game.GoodItemCaught{points = 125},
	)
	testing.expect(t, config.items[.Call].effect == game.NeutralItemCaught{})
	testing.expect(t, config.items[.Rejection].effect == game.BadItemCaught{})
	testing.expect(t, config.item_pool.good_to_bad_ratio == 0.25)
}
