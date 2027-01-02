package game

import k2 "../karl2d"
import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:reflect"
import "core:time"

GameConfig :: struct {
	effects:            EffectsConfig,
	item_pool:          ItemPoolConfig,
	background:         BackgroundConfig,
	cards:              CardsConfig,
	difficulty_sprites: [Difficulty]k2.Texture,
	fonts:              FontsConfig,
	hud:                HudConfig,
	items:              ItemsConfig,
	mail_paperclip:     k2.Texture,
	mail_trophy:        k2.Texture,
	modifiers:          ModifiersConfig,
	player:             PlayerConfig,
	sounds:             SoundsConfig,
	waves:              []WaveConfig,
	updated_at:         time.Time,
	attempted_at:       time.Time,
}

BackgroundKind :: enum {
	Floor,
	Wall,
	Window,
	Whiteboard,
}

BackgroundConfig :: [BackgroundKind]BackgroundPieceConfig

BackgroundPieceConfig :: struct {
	name:   string,
	sprite: k2.Texture,
	width:  f32,
	height: f32,
}

CardsConfig :: struct {
	gap:             f32,
	sprite:          k2.Texture,
	scale:           f32,
	icon_box:        k2.Rect,
	title_box:       k2.Rect,
	description_box: k2.Rect,
}

EffectsConfig :: struct {
	flashing_lifetime:                f32,
	flashing_speed:                   f32,
	full_flash_duration:              f32,
	floating_text_lifetime:           f32,
	floating_text_speed:              f32,
	floating_text_size:               f32,
	shake_duration:                   f32,
	shake_strength:                   f32,
	dust_timer:                       f32,
	dust_particle_count:              u32,
	dust_floor_offset:                f32,
	dust_x_jitter:                    f32,
	dust_y_jitter:                    f32,
	dust_vx_min_multiplier:           f32,
	dust_vx_max_multiplier:           f32,
	dust_vy_min_multiplier:           f32,
	dust_vy_max_multiplier:           f32,
	dust_lifetime_min_multiplier:     f32,
	dust_size_min_multiplier:         f32,
	dust_size_max_multiplier:         f32,
	particle_count:                   u32,
	particle_lifetime:                f32,
	particle_lifetime_min_multiplier: f32,
	particle_size:                    f32,
	particle_size_min_multiplier:     f32,
	particle_speed:                   f32,
}

FontKind :: enum {
	Display,
	UI,
	CardTitle,
	CardBody,
}

FontsConfig :: [FontKind]FontConfig

FontConfig :: struct {
	font: k2.Font,
	size: f32,
}

HudConfig :: struct {
	margin:       f32,
	lives_sprite: k2.Texture,
	lives_width:  f32,
	lives_height: f32,
	lives_gap:    f32,
}

ItemPoolConfig :: struct {
	good_to_bad_ratio: f32,
}

ItemDefinition :: struct {
	name:    string,
	sprite:  string,
	shape:   ItemShape,
	width:   f32,
	height:  f32,
	is_good: bool,
}

@(rodata)
ITEM_DEFINITIONS := [ItemKind]ItemDefinition {
	.Neutral        = {"neutral", "item-neutral", .Rect, 50, 30, true},
	.Normal         = {"normal", "item-good-normal", .Rect, 62, 80, true},
	.Call           = {"call", "item-good-call", .Circle, 64, 64, true},
	.Faang          = {"faang", "item-good-faang", .Rect, 62, 80, true},
	.FireStack      = {"fire-stack", "item-good-stack", .Rect, 62, 80, true},
	.BigMoney       = {"big-money", "item-good-money", .Rect, 64, 80, true},
	.Remote         = {"remote", "item-good-remote", .Rect, 64, 80, true},
	.Rejection      = {"rejection", "item-bad-rejection", .Circle, 64, 64, false},
	.Ignore         = {"ignore", "item-bad-ignore", .Circle, 64, 64, false},
	.NightmareStack = {"nightmare-stack", "item-bad-stack", .Rect, 62, 80, false},
}

ItemsConfig :: [ItemKind]ItemConfig

ItemConfig :: struct {
	sprite: k2.Texture,
	weight: int,
	effect: CatchEffect,
}

PlayerConfig :: struct {
	sprite:         k2.Texture,
	width:          f32,
	height:         f32,
	speed:          f32,
	floor_offset:   f32,
	squash_scale_x: f32,
	squash_scale_y: f32,
	squash_time:    f32,
}

SoundKind :: enum {
	CatchBad,
	CatchGood,
	CatchDull,
	MissGood,
	ComboTierUp,
	GameOver,
	WaveNext,
	CardDeal,
	CardHover,
}

SoundsConfig :: [SoundKind]k2.Sound

WaveConfig :: struct {
	spawn_multiplier: f32,
	speed_multiplier: f32,
	duration:         f32,
	modifiers:        []ModifierKind,
}

CARD_SPRITE :: "punch-card"
LIVES_SPRITE :: "life"
PLAYER_SPRITE :: "player"

SOUND_NAMES :: [SoundKind]string {
	.CatchBad    = "catch-bad",
	.CatchGood   = "catch-good",
	.CatchDull   = "catch-dull",
	.MissGood    = "miss-good",
	.ComboTierUp = "combo-tier-up",
	.GameOver    = "game-over",
	.WaveNext    = "wave-next",
	.CardDeal    = "card-deal",
	.CardHover   = "card-hover",
}

GAME_DEFAULTS :: GameConfig {
	background = {
		.Floor = {name = "bg-floor", width = 64, height = 64},
		.Wall = {name = "bg-wall", width = 64, height = 64},
		.Window = {name = "bg-window", width = 200, height = 200},
		.Whiteboard = {name = "whiteboard", width = 288, height = 144},
	},
	cards = {
		gap = 24,
		scale = 2,
		icon_box = {x = 9, y = 8, w = 31.25, h = 40},
		title_box = {x = 54, y = 7, w = 138, h = 17},
		description_box = {x = 54, y = 28, w = 137, h = 49},
	},
	fonts = {
		.Display = {size = 40},
		.UI = {size = 30},
		.CardTitle = {size = 32},
		.CardBody = {size = 25},
	},
	hud = {margin = 20, lives_gap = 10, lives_width = 36, lives_height = 28},
	player = {
		width = 96,
		height = 126,
		speed = 1500,
		floor_offset = 8,
		squash_scale_x = 1.1,
		squash_scale_y = 0.9,
		squash_time = 0.5,
	},
	effects = {
		flashing_lifetime = 0.3,
		flashing_speed = 10,
		full_flash_duration = 0.05,
		floating_text_lifetime = 0.65,
		floating_text_speed = 40,
		floating_text_size = 28,
		shake_duration = 0.5,
		shake_strength = 10,
		dust_timer = 0.2,
		dust_particle_count = 3,
		dust_floor_offset = 8,
		dust_x_jitter = 4,
		dust_y_jitter = 3,
		dust_vx_min_multiplier = 0.2,
		dust_vx_max_multiplier = 0.8,
		dust_vy_min_multiplier = 0.1,
		dust_vy_max_multiplier = 0.3,
		dust_lifetime_min_multiplier = 0.5,
		dust_size_min_multiplier = 0.3,
		dust_size_max_multiplier = 0.7,
		particle_count = 8,
		particle_lifetime = 0.5,
		particle_lifetime_min_multiplier = 0.2,
		particle_size = 10,
		particle_size_min_multiplier = 0,
		particle_speed = 100,
	},
}

@(private = "file")
FX :: GAME_DEFAULTS.effects
#assert(FX.flashing_lifetime >= 0 && FX.flashing_speed >= 0 && FX.full_flash_duration >= 0)
#assert(FX.shake_duration >= 0 && FX.shake_strength >= 0)
#assert(FX.floating_text_lifetime > 0 && FX.floating_text_size >= 0)
#assert(FX.particle_lifetime > 0 && FX.particle_size >= 0 && FX.particle_speed >= 0)
#assert(FX.particle_lifetime_min_multiplier > 0 && FX.particle_lifetime_min_multiplier <= 1)
#assert(FX.particle_size_min_multiplier >= 0 && FX.particle_size_min_multiplier <= 1)
#assert(FX.dust_timer >= 0 && FX.dust_x_jitter >= 0 && FX.dust_y_jitter >= 0)
#assert(FX.dust_lifetime_min_multiplier > 0 && FX.dust_lifetime_min_multiplier <= 1)
#assert(FX.dust_vx_min_multiplier <= FX.dust_vx_max_multiplier)
#assert(FX.dust_vy_min_multiplier <= FX.dust_vy_max_multiplier)
#assert(
	FX.dust_size_min_multiplier >= 0 && FX.dust_size_min_multiplier <= FX.dust_size_max_multiplier,
)

ConfigSnapshot :: struct {
	arena: runtime.Arena,
	value: GameConfig,
}

@(private = "file")
game_config_snapshot_create :: proc(
	gpa: runtime.Allocator,
	updated_at: time.Time,
) -> (
	result: ^ConfigSnapshot,
	err: Maybe(string),
) {
	root := game_config_read() or_return
	snapshot := new(ConfigSnapshot, gpa)
	snapshot.arena.backing_allocator = gpa
	defer if err != nil do game_config_snapshot_destroy(snapshot)

	allocator := runtime.arena_allocator(&snapshot.arena)
	snapshot.value = parse_game_config(root, allocator) or_return
	load_config_assets(&snapshot.value, allocator) or_return
	snapshot.value.updated_at = updated_at
	snapshot.value.attempted_at = updated_at
	return snapshot, nil
}

game_config_snapshot_destroy :: proc(snapshot: ^ConfigSnapshot) {
	if snapshot == nil do return

	backing_allocator := snapshot.arena.backing_allocator
	game_config_destroy(&snapshot.value)
	runtime.arena_destroy(&snapshot.arena)
	free(snapshot, backing_allocator)
}

game_config_load :: proc(gpa: runtime.Allocator) -> ^ConfigSnapshot {
	updated_at, time_err := game_config_write_time()
	if message, failed := time_err.?; failed do panic(message)

	snapshot, err := game_config_snapshot_create(gpa, updated_at)
	if message, failed := err.?; failed do panic(message)
	return snapshot
}

@(private = "file")
game_config_write_time :: proc() -> (time.Time, Maybe(string)) {
	when DESKTOP_DEBUG {
		return config_write_time()
	} else {
		return {}, nil
	}
}

ConfigReloadStatus :: enum {
	Unchanged,
	ReadyToReload,
	Rejected,
}

game_config_reload :: proc(
	current: ^ConfigSnapshot,
) -> (
	candidate: ^ConfigSnapshot,
	status: ConfigReloadStatus,
) {
	last_write_at, err := game_config_write_time()
	if message, failed := err.?; failed {
		fmt.eprintln(message)
		return nil, .Rejected
	}

	if last_write_at == current.value.attempted_at {
		return nil, .Unchanged
	}

	// Record this before attempting the read (not to retry the same broken edit on every frame)
	current.value.attempted_at = last_write_at

	candidate, err = game_config_snapshot_create(current.arena.backing_allocator, last_write_at)
	if message, failed := err.?; failed {
		fmt.eprintln(message)
		return nil, .Rejected
	}
	return candidate, .ReadyToReload
}

game_config_read :: proc() -> (root: json.Object, err: Maybe(string)) {
	data := asset_bytes("config", "game.json") or_return
	value: json.Value
	if issue := json.unmarshal(data, &value, allocator = context.temp_allocator); issue != nil {
		return {}, fmt.tprintf("Failed to decode config JSON: %v", issue)
	}
	fields, ok := value.(json.Object)
	if !ok do return {}, "Invalid game_config: expected object"
	return fields, nil
}

parse_game_config :: proc(
	fields: json.Object,
	allocator: runtime.Allocator,
) -> (
	config: GameConfig,
	err: Maybe(string),
) {
	root := ConfigObject{fields, "game_config"}
	config = GAME_DEFAULTS
	config.waves = read_waves(root, allocator) or_return
	config.items = read_items(root) or_return
	config.item_pool = read_item_pool(root, config.items) or_return
	return config, nil
}

@(private = "file")
item_kind_from_name :: proc(name: string) -> Maybe(ItemKind) {
	for def, kind in ITEM_DEFINITIONS {
		if def.name == name do return kind
	}
	return nil
}

@(private = "file")
read_items :: proc(root: ConfigObject) -> (items: ItemsConfig, err: Maybe(string)) {
	balance := required(root, "items", ConfigObject) or_return
	for name in balance.fields {
		if item_kind_from_name(name) == nil {
			return {}, fmt.tprintf("Invalid %v: unknown item '%v'", balance.path, name)
		}
	}
	for def, kind in ITEM_DEFINITIONS {
		obj := required(balance, def.name, ConfigObject) or_return
		for key in obj.fields {
			if key != "weight" && key != "points" {
				return {}, fmt.tprintf("Invalid %v.%v: only weight and points are configurable", obj.path, key)
			}
		}
		item := &items[kind]
		item.weight = required(obj, "weight", int) or_return
		points := required(obj, "points", u32) or_return
		// Good items with no points count as neutral. Bad items never award points
		if !def.is_good {
			item.effect = BadItemCaught{}
		} else if points > 0 {
			item.effect = GoodItemCaught {
				points = points,
			}
		} else {
			item.effect = NeutralItemCaught{}
		}
	}
	return items, nil
}

@(private = "file")
read_item_pool :: proc(
	root: ConfigObject,
	items: ItemsConfig,
) -> (
	config: ItemPoolConfig,
	err: Maybe(string),
) {
	obj := required(root, "item_pool", ConfigObject) or_return
	config.good_to_bad_ratio = required(obj, "good_to_bad_ratio", f32) or_return
	if config.good_to_bad_ratio < 0 || config.good_to_bad_ratio > 1 {
		return config, fmt.tprintf(
			"Invalid item pool config: good_to_bad_ratio must be between 0 and 1, got %v",
			config.good_to_bad_ratio,
		)
	}

	// Prevent overflow when adding boosted weights
	max_weight := max(int) / len(ItemKind) / ASK_FOR_REFERRAL_WEIGHT_MULTIPLIER
	good_weight, bad_weight := 0, 0
	for item, kind in items {
		if item.weight < 0 || item.weight > max_weight {
			return config, fmt.tprintf(
				"Weight for '%v' must be between 0 and %d",
				kind,
				max_weight,
			)
		}
		switch _ in item.effect {
		case BadItemCaught:
			bad_weight += item.weight
		case GoodItemCaught:
			good_weight += item.weight
		case NeutralItemCaught:
		}
	}
	if good_weight <= 0 || bad_weight <= 0 {
		return config, "Good and bad items each need at least one positive weight"
	}
	return config, nil
}

@(private = "file")
read_waves :: proc(
	root: ConfigObject,
	allocator: runtime.Allocator,
) -> (
	waves: []WaveConfig,
	err: Maybe(string),
) {
	array := required(root, "waves", json.Array) or_return
	if len(array) == 0 do return nil, "Invalid waves config: waves must be non-empty"

	path := fmt.tprintf("%v.waves", root.path)
	waves = make([]WaveConfig, len(array), allocator)
	for value, i in array {
		obj := object_at(value, path, i) or_return
		wave := &waves[i]
		wave.spawn_multiplier = required(obj, "spawn_multiplier", f32) or_return
		wave.speed_multiplier = required(obj, "speed_multiplier", f32) or_return
		wave.duration = required(obj, "duration", f32) or_return
		modifiers := required(obj, "modifiers", json.Array) or_return

		has_choice_at_one_life := false
		wave.modifiers = make([]ModifierKind, len(modifiers), allocator)
		for item, j in modifiers {
			name, valid := item.(string)
			if !valid do return nil, fmt.tprintf("Invalid %v.modifiers[%v]: expected string", obj.path, j)
			kind, known := reflect.enum_from_name(ModifierKind, name)
			if !known do return nil, fmt.tprintf("Invalid %v.modifiers[%v]: unknown modifier '%v'", obj.path, j, name)
			wave.modifiers[j] = kind
			if modifier_available(kind, 1) do has_choice_at_one_life = true
		}
		if i < len(array) - 1 {
			if wave.duration <= 0 do return nil, fmt.tprintf("Invalid %v.duration: expected positive duration", obj.path)
			if !has_choice_at_one_life {
				return nil, fmt.tprintf(
					"Invalid %v.modifiers: no choice available at one life",
					obj.path,
				)
			}
		}
	}
	for difficulty, kind in DIFFICULTIES {
		speed := difficulty.item_speed
		interval := difficulty.spawn_interval
		for wave, i in waves {
			if i > 0 {
				interval *= wave.spawn_multiplier
				speed *= wave.speed_multiplier
			}
			if !(speed > 0 && speed <= max(f32)) {
				return nil, fmt.tprintf(
					"Invalid %v[%v].speed_multiplier for '%v' on wave %v: expected positive, finite item speed",
					path,
					i,
					kind,
					i + 1,
				)
			}
			if !(interval > 0 && interval <= max(f32)) {
				return nil, fmt.tprintf(
					"Invalid spawn interval %v for '%v' on wave %v: expected a positive, finite duration",
					interval,
					kind,
					i + 1,
				)
			}
		}
	}

	return waves, nil
}

@(private = "file")
ConfigObject :: struct {
	fields: json.Object,
	path:   string,
}

@(private = "file")
required :: proc(obj: ConfigObject, key: string, $T: typeid) -> (result: T, err: Maybe(string)) {
	value, found := obj.fields[key]
	if !found do return {}, fmt.tprintf("Invalid %v: missing required field '%v'", obj.path, key)
	if _, is_null := value.(json.Null); is_null {
		return {}, fmt.tprintf("Invalid %v.%v: value must not be null", obj.path, key)
	}
	when T == ConfigObject {
		if fields, ok := value.(json.Object); ok {
			return ConfigObject{fields, fmt.tprintf("%v.%v", obj.path, key)}, nil
		}
		return {}, fmt.tprintf("Invalid %v.%v: expected object", obj.path, key)
	} else when T == json.Array {
		if array, ok := value.(json.Array); ok do return array, nil
		return {}, fmt.tprintf("Invalid %v.%v: expected array", obj.path, key)
	} else when T == f32 {
		if n, ok := value.(json.Integer); ok do return f32(n), nil
		if n, ok := value.(json.Float); ok && abs(n) <= f64(max(f32)) do return f32(n), nil
	} else {
		#assert(T == u32 || T == int)
		if n, ok := value.(json.Integer); ok && i64(min(T)) <= n && n <= i64(max(T)) {
			return T(n), nil
		}
	}
	return {}, fmt.tprintf("Invalid %v.%v: expected %v", obj.path, key, typeid_of(T))
}

@(private = "file")
object_at :: proc(value: json.Value, path: string, index: int) -> (ConfigObject, Maybe(string)) {
	child := fmt.tprintf("%v[%v]", path, index)
	fields, ok := value.(json.Object)
	if !ok do return {}, fmt.tprintf("Invalid %v: expected object", child)
	return {fields, child}, nil
}

// Write handles directly into the snapshot so a rejected load releases even partially loaded resources
load_config_assets :: proc(
	config: ^GameConfig,
	allocator: runtime.Allocator,
) -> (
	err: Maybe(string),
) {
	config.cards.sprite = load_texture_from(CARD_SPRITE) or_return
	for difficulty, kind in DIFFICULTIES {
		config.difficulty_sprites[kind] = load_card_sprite(difficulty.sprite) or_return
	}
	config.hud.lives_sprite = load_texture_from(LIVES_SPRITE) or_return
	config.mail_paperclip = load_texture_from("mail-paperclip") or_return
	config.mail_trophy = load_texture_from("mail-trophy") or_return
	config.player.sprite = load_texture_from(PLAYER_SPRITE) or_return
	sprite := config.player.sprite
	if sprite.width != PLAYER_FRAME_WIDTH * len(PlayerFrame) ||
	   sprite.height != PLAYER_FRAME_HEIGHT {
		return fmt.tprintf(
			"Invalid player sprite: expected %v frames of %vx%v",
			len(PlayerFrame),
			PLAYER_FRAME_WIDTH,
			PLAYER_FRAME_HEIGHT,
		)
	}

	for &piece in config.background {
		piece.sprite = load_texture_from(piece.name) or_return
	}
	data := asset_bytes("fonts", "Monogram.ttf") or_return
	for &entry in config.fonts {
		entry.font = k2.load_static_font_from_bytes(data, entry.size)
		if entry.font == k2.FONT_NONE do return "Failed to load font 'Monogram.ttf'"
	}
	for def, kind in ITEM_DEFINITIONS {
		config.items[kind].sprite = load_texture_from(def.sprite) or_return
	}
	for name, kind in SOUND_NAMES {
		config.sounds[kind] = load_sound_from(name) or_return
	}
	config.modifiers, err = modifier_cards_load(allocator)
	return err
}

// Embed whole directories so release builds can look up assets by name
// In debug builds, returned bytes use the temporary allocator
asset_bytes :: proc($directory: string, name: string) -> (data: []byte, err: Maybe(string)) {
	when DESKTOP_DEBUG {
		return read_asset_file(directory, name)
	} else {
		for file in #load_directory("../assets/" + directory) {
			if file.name == name do return file.data, nil
		}
		return nil, fmt.tprintf("Missing embedded asset '%s/%s'", directory, name)
	}
}

load_sound_from :: proc(sound_name: string) -> (sound: k2.Sound, err: Maybe(string)) {
	name := fmt.tprintf("%s.wav", sound_name)
	data := asset_bytes("sounds", name) or_return
	sound = k2.load_sound_from_bytes(data)
	if sound == k2.SOUND_NONE do return {}, fmt.tprintf("Failed to load sound '%v'", name)
	return sound, nil
}

load_music_from :: proc($music_name: string) -> (stream: k2.Audio_Stream, err: Maybe(string)) {
	// Streams retain their source, so never hand them a temporary file buffer
	PATH :: "assets/music/" + music_name + ".ogg"
	when DESKTOP_DEBUG {
		stream = k2.load_audio_stream_from_file(dev_path(PATH))
	} else {
		stream = k2.load_audio_stream_from_bytes(#load("../" + PATH))
	}
	if stream == k2.AUDIO_STREAM_NONE do return {}, fmt.tprintf("Failed to load music '%v'", PATH)
	return stream, nil
}

load_card_sprite :: proc(name: string) -> (sprite: k2.Texture, err: Maybe(string)) {
	sprite = load_texture_from(name) or_return
	k2.set_texture_filter(sprite, .Point)
	return sprite, nil
}

load_texture_from :: proc(sprite_name: string) -> (texture: k2.Texture, err: Maybe(string)) {
	name := fmt.tprintf("%s.png", sprite_name)
	data := asset_bytes("sprites", name) or_return
	texture = k2.load_texture_from_bytes(data)
	if texture.width <= 0 || texture.height <= 0 {
		return {}, fmt.tprintf("Invalid texture config: failed to load sprite '%v' (w: %v, h: %v)", name, texture.width, texture.height)
	}
	return texture, nil
}

game_config_destroy :: proc(config: ^GameConfig) {
	destroy :: proc(texture: k2.Texture) {
		if texture.handle != k2.TEXTURE_NONE do k2.destroy_texture(texture)
	}

	for font in config.fonts {
		if font.font != k2.FONT_NONE do k2.destroy_font(font.font)
	}
	for sprite in config.modifiers.sprites do destroy(sprite)
	for sprite in config.difficulty_sprites do destroy(sprite)
	for item in config.items do destroy(item.sprite)
	for piece in config.background do destroy(piece.sprite)
	for sound in config.sounds {
		if sound != k2.SOUND_NONE do k2.destroy_sound(sound)
	}
	destroy(config.cards.sprite)
	destroy(config.player.sprite)
	destroy(config.hud.lives_sprite)
	destroy(config.mail_paperclip)
	destroy(config.mail_trophy)
}
