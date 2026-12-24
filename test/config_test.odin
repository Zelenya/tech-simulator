package game_tests

import game "../src"
import "core:encoding/json"
import "core:fmt"
import "core:testing"

@(test)
game_config_json_has_expected_shape :: proc(t: ^testing.T) {
	_, err := game.game_config_read_raw()
	testing.expectf(t, err == nil, "%v", err)
}

@(test)
game_config_referenced_assets_exist :: proc(t: ^testing.T) {
	raw, err := game.game_config_read_raw()
	if !testing.expectf(t, err == nil, "%v", err) do return

	check :: proc(t: ^testing.T, $directory: string, name, extension: string) {
		filename := fmt.tprintf("%s.%s", name, extension)
		data, err := game.asset_bytes(directory, filename)
		if !testing.expectf(t, err == nil, "%v", err) do return
		testing.expectf(t, len(data) > 0, "Empty asset %s/%s", directory, filename)
	}

	for font in raw.fonts do check(t, "fonts", font.font, "ttf")
	for sound in raw.sounds do check(t, "sounds", sound.sound, "wav")
	for piece in raw.background do check(t, "sprites", piece.sprite, "png")
	for difficulty in game.DIFFICULTIES do check(t, "sprites", difficulty.sprite, "png")
	for item in raw.items do check(t, "sprites", item.sprite, "png")
	for modifier in game.MODIFIER_CARDS do check(t, "sprites", modifier.sprite, "png")
	check(t, "sprites", raw.cards.sprite, "png")
	check(t, "sprites", raw.hud.lives_sprite, "png")
	check(t, "sprites", raw.player.sprite, "png")
}

@(test)
missing_asset_returns_an_error :: proc(t: ^testing.T) {
	data, err := game.asset_bytes("sprites", "missing-sprite.png")
	testing.expect(t, err != nil && len(data) == 0)
}

ConfigShapeTest :: struct {
	value:  f32,
	nested: ConfigShapeNestedTest,
	items:  []ConfigShapeNestedTest,
}

ConfigShapeNestedTest :: struct {
	name: string,
}

@(test)
config_validate_shape_accepts_present_fields :: proc(t: ^testing.T) {
	_ = t

	value: json.Value
	err := json.unmarshal_string(
		`{"value":0,"nested":{"name":"one"},"items":[{"name":"two"}]}`,
		&value,
		allocator = context.temp_allocator,
	)
	assert(err == nil)

	_, ok := game.config_validate_shape(value, type_info_of(ConfigShapeTest), "test")
	assert(ok)
}

@(test)
config_validate_shape_rejects_missing_fields :: proc(t: ^testing.T) {
	_ = t
	test_config_shape_error(
		raw = `{"value":0,"items":[]}`,
		expected_error = "Invalid test: missing required field 'nested'",
	)
}

@(test)
config_validate_shape_rejects_null_fields :: proc(t: ^testing.T) {
	_ = t
	test_config_shape_error(
		raw = `{"value":0,"nested":null,"items":[]}`,
		expected_error = "Invalid test.nested: value must not be null",
	)
}

@(test)
config_validate_shape_rejects_missing_nested_fields :: proc(t: ^testing.T) {
	_ = t
	test_config_shape_error(
		raw = `{"value":0,"nested":{"wrong":1},"items":[]}`,
		expected_error = "Invalid test.nested: missing required field 'name'",
	)
}

@(test)
config_validate_shape_rejects_wrong_object_type :: proc(t: ^testing.T) {
	_ = t
	test_config_shape_error(
		raw = `{"value":0,"nested":1,"items":[]}`,
		expected_error = "Invalid test.nested: expected object",
	)
}

@(test)
config_validate_shape_rejects_wrong_slice_type :: proc(t: ^testing.T) {
	_ = t
	test_config_shape_error(
		raw = `{"value":0,"nested":{"name":"one"},"items":{"wrong": 1}}`,
		expected_error = "Invalid test.items: expected array",
	)
}

@(test)
config_validate_shape_rejects_wrong_item :: proc(t: ^testing.T) {
	_ = t
	test_config_shape_error(
		raw = `{"value":0,"nested":{"name":"one"},"items":[42]}`,
		expected_error = "Invalid test.items[0]: expected object",
	)
}

test_config_shape_error :: proc(raw: string, expected_error: string) {
	value: json.Value
	err := json.unmarshal_string(raw, &value, allocator = context.temp_allocator)
	assert(err == nil)

	message, ok := game.config_validate_shape(value, type_info_of(ConfigShapeTest), "test")
	assert(!ok)
	assert(message == expected_error)
}
