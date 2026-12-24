package game

import k2 "../karl2d"
import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:reflect"
import "core:strings"
import "core:time"

// TODO: There isn't much use for this left
BaseConfig :: struct {
	effects:   EffectsConfig,
	item_pool: ItemPoolConfig,
}

GameConfig :: struct {
	using _:          BaseConfig,
	background:       BackgroundConfig,
	cards:            CardsConfig,
	difficulties:     [Difficulty]DifficultyConfig,
	fonts:            FontsConfig,
	hud:              HudConfig,
	items:            map[ItemKind]ItemConfig,
	modifier_effects: ModifierEffectsConfig,
	modifiers:        ModifiersConfig,
	player:           PlayerConfig,
	sounds:           SoundsConfig,
	waves:            []WaveConfig,
	updated_at:       time.Time,
	attempted_at:     time.Time,
}

// TODO: Get rid of this, parse directly,
// we already have to be explicit about each field for validations.
// This doesn't add much anymore
GameConfigRaw :: struct {
	using _:          BaseConfig,
	background:       []BackgroundPieceConfigRaw,
	cards:            CardsConfigRaw,
	difficulties:     []DifficultyConfigRaw,
	fonts:            []FontConfigRaw,
	hud:              HudConfigRaw,
	items:            []ItemConfigRaw,
	modifier_effects: ModifierEffectsConfigRaw,
	modifiers:        []ModifierConfigRaw,
	player:           PlayerConfigRaw,
	sounds:           []SoundConfigRaw,
	waves:            []WaveConfigRaw,
}

BackgroundKind :: enum {
	Floor,
	Wall,
	Window,
	Whiteboard,
}

BackgroundConfig :: struct {
	pieces: map[BackgroundKind]BackgroundPieceConfig,
}

BackgroundPieceConfigData :: struct($Kind, $Sprite: typeid) {
	kind:   Kind,
	sprite: Sprite,
	width:  f32,
	height: f32,
}

BackgroundPieceConfigRaw :: BackgroundPieceConfigData(string, string)
BackgroundPieceConfig :: BackgroundPieceConfigData(BackgroundKind, k2.Texture)

CardsConfigData :: struct($Sprite: typeid) {
	gap:             f32,
	sprite:          Sprite,
	scale:           f32,
	icon_box:        k2.Rect,
	title_box:       k2.Rect,
	description_box: k2.Rect,
}

CardsConfigRaw :: CardsConfigData(string)
CardsConfig :: CardsConfigData(k2.Texture)

DifficultyConfigData :: struct($Kind, $Sprite: typeid) {
	kind:           Kind,
	label:          string,
	sprite:         Sprite,
	spawn_interval: f32,
	item_speed:     f32,
	max_active:     u8,
	lives:          u8,
}

DifficultyConfigRaw :: DifficultyConfigData(string, string)
DifficultyConfig :: DifficultyConfigData(Difficulty, k2.Texture)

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
	H1,
	P,
	CardTitle,
	CardBody,
}

FontsConfig :: struct {
	by_kind: map[FontKind]FontConfig,
}

FontConfigData :: struct($Kind, $Font: typeid) {
	kind: Kind,
	font: Font,
	size: f32,
}

FontConfigRaw :: FontConfigData(string, string)
FontConfig :: FontConfigData(FontKind, k2.Font)

HudConfigData :: struct($LivesSprite: typeid) {
	margin:       f32,
	lives_sprite: LivesSprite,
	lives_width:  f32,
	lives_height: f32,
	lives_gap:    f32,
}

HudConfigRaw :: HudConfigData(string)
HudConfig :: HudConfigData(k2.Texture)

ItemPoolConfig :: struct {
	good_to_bad_ratio: f32,
	hard_cap:          u8,
}

ModifierEffectsConfigData :: struct($Item: typeid) {
	prestige_preference_item:     Item,
	tech_stack_preference_item:   Item,
	compensation_preference_item: Item,
	remote_work_preference_item:  Item,
	using _:                      ModifierEffectsTuningConfig,
}

ModifierEffectsConfigRaw :: ModifierEffectsConfigData(string)
ModifierEffectsConfig :: ModifierEffectsConfigData(ItemKind)

ModifierEffectsTuningConfig :: struct {
	add_pet_project_catch_number:           u32,
	ask_for_referral_weight_multiplier:     f32,
	file_unemployment_lives_delta:          i8,
	give_conference_talk_margin_multiplier: f32,
	give_conference_talk_magnet_multiplier: f32,
	hiring_freeze_item_speed_multiplier:    f32,
	burnout_item_speed_multiplier:          f32,
	burnout_score_base_multiplier:          f32,
	leet_code_ratio_multiplier:             f32,
	lower_quality_bar_ratio_multiplier:     f32,
	lower_quality_bar_lives_delta:          i8,
	tighten_cv_ratio_multiplier:            f32,
	tighten_cv_score_base_multiplier:       f32,
	spray_and_pray_ratio_multiplier:        f32,
	spray_and_pray_score_base_divisor:      f32,
	blind_application_hidden_ratio:         f32,
	give_up_timer:                          f32,
	give_up_one_heart_timer:                f32,
	continue_timer:                         f32,
	recruiter_spawn_timer:                  f32,
	recruiter_spawn_rate:                   f32,
}

ModifiersConfig :: struct {
	by_kind:                       map[ModifierKind]ModifierConfig,
	give_up_one_heart_description: string,
}

ModifierConfigData :: struct($Kind, $Sprite: typeid) {
	kind:        Kind,
	title:       string,
	description: string,
	sprite:      Sprite,
}

ModifierConfigRaw :: ModifierConfigData(string, string)
ModifierConfig :: ModifierConfigData(ModifierKind, k2.Texture)

ItemConfig :: struct {
	kind:   ItemKind,
	sprite: k2.Texture,
	shape:  ItemShape,
	width:  f32,
	height: f32,
	weight: f32,
	effect: CatchEffect,
}

ItemConfigRaw :: struct {
	kind:    string,
	sprite:  string,
	shape:   string,
	width:   f32,
	height:  f32,
	weight:  f32,
	is_good: bool,
	points:  u32,
}

PlayerConfigData :: struct($Sprite: typeid) {
	sprite:         Sprite,
	width:          f32,
	height:         f32,
	speed:          f32,
	floor_offset:   f32,
	squash_scale_x: f32,
	squash_scale_y: f32,
	squash_time:    f32,
}

PlayerConfigRaw :: PlayerConfigData(string)
PlayerConfig :: PlayerConfigData(k2.Texture)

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

SoundsConfig :: struct {
	by_kind: map[SoundKind]k2.Sound,
}

SoundConfigRaw :: struct {
	kind:  string,
	sound: string,
}

WaveConfigData :: struct($Modifier: typeid) {
	spawn_multiplier: f32,
	speed_multiplier: f32,
	duration:         f32,
	modifiers:        []Modifier,
}

WaveConfigRaw :: WaveConfigData(string)
WaveConfig :: WaveConfigData(ModifierKind)

ConfigSnapshot :: struct {
	arena: runtime.Arena,
	value: GameConfig,
}

@(private = "file")
game_config_snapshot_create :: proc(gpa: runtime.Allocator) -> ^ConfigSnapshot {
	snapshot := new(ConfigSnapshot, gpa)
	snapshot.arena.backing_allocator = gpa
	return snapshot
}

game_config_snapshot_destroy :: proc(snapshot: ^ConfigSnapshot) {
	if snapshot == nil do return

	backing_allocator := snapshot.arena.backing_allocator
	game_config_destroy(&snapshot.value)
	runtime.arena_destroy(&snapshot.arena)
	free(snapshot, backing_allocator)
}

game_config_load :: proc(gpa: runtime.Allocator) -> ^ConfigSnapshot {
	snapshot := game_config_snapshot_create(gpa)
	config_allocator := runtime.arena_allocator(&snapshot.arena)

	updated_at, time_err := game_config_write_time()
	if message, failed := time_err.?; failed do panic(message)

	raw, read_err := game_config_read_raw()
	if message, failed := read_err.?; failed do panic(message)

	config, parse_err := parse_game_config(config_allocator, raw, updated_at)
	if message, failed := parse_err.?; failed do panic(message)

	snapshot.value = config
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

	raw, maybe_error := game_config_read_raw()
	if message, failed := maybe_error.?; failed {
		fmt.eprintln(message)
		return nil, .Rejected
	}

	gpa := current.arena.backing_allocator
	candidate = game_config_snapshot_create(gpa)
	candidate_allocator := runtime.arena_allocator(&candidate.arena)

	new_config, parse_error := parse_game_config(candidate_allocator, raw, last_write_at)
	if message, failed := parse_error.?; failed {
		fmt.eprintln(message)
		game_config_snapshot_destroy(candidate)
		return nil, .Rejected
	} else {
		candidate.value = new_config
	}

	return candidate, .ReadyToReload
}

game_config_read_raw :: proc() -> (raw: GameConfigRaw, err: Maybe(string)) {
	data := asset_bytes("config", "game.json") or_return

	// I don't want to miss and zero-init any config value, so I'd rather double decode.
	// This validates basic shape (object/slices/required fields), the second unmarshalling checks the primitive types
	config_json: json.Value
	json_err := json.unmarshal(data, &config_json, allocator = context.temp_allocator)
	if json_err != nil {
		return {}, fmt.tprintf("Failed to decode config JSON: %v", json_err)
	}

	if message, shape_ok := config_validate_shape(
		config_json,
		type_info_of(GameConfigRaw),
		"game_config",
	); !shape_ok {
		return {}, message
	}

	raw_config: GameConfigRaw
	json_err = json.unmarshal(data, &raw_config, allocator = context.temp_allocator)
	if json_err != nil {
		return {}, fmt.tprintf("Failed to decode typed config: %v", json_err)
	}

	return raw_config, nil
}

config_validate_shape :: proc(
	value: json.Value,
	type_info: ^reflect.Type_Info,
	path: string,
) -> (
	err_message: string,
	shape_ok: bool,
) {
	if _, is_null := value.(json.Null); is_null {
		return fmt.tprintf("Invalid %v: value must not be null", path), false
	}

	info := reflect.type_info_base(type_info)
	#partial switch type in info.variant {
	// Struct should match json object
	case reflect.Type_Info_Struct:
		object, object_ok := value.(json.Object)
		if !object_ok {
			return fmt.tprintf("Invalid %v: expected object", path), false
		}

		// Verify that we have all the required fields (of expected shapes)
		object_map := (map[string]json.Value)(object)
		for field in reflect.struct_fields_zipped(info.id) {
			// Special "using field". Treat the "nested" fields as if they live directly on this object
			if field.is_using && field.name == "_" {
				if child_message, child_ok := config_validate_shape(value, field.type, path);
				   !child_ok {
					return child_message, false
				}
			} else {
				// Normal (required) field
				name := field.name
				field_value, found := object_map[name]
				if !found {
					return fmt.tprintf("Invalid %v: missing required field '%v'", path, name),
						false
				}

				if child_message, child_ok := config_validate_shape(
					field_value,
					field.type,
					fmt.tprintf("%v.%v", path, name),
				); !child_ok {
					return child_message, false
				}
			}
		}
	// Slice should match json array
	case reflect.Type_Info_Slice:
		array, array_ok := value.(json.Array)
		if !array_ok {
			return fmt.tprintf("Invalid %v: expected array", path), false
		}
		// Verify that all the children have expected shape
		for item, i in array {
			if child_message, child_ok := config_validate_shape(
				item,
				type.elem,
				fmt.tprintf("%v[%v]", path, i),
			); !child_ok {
				return child_message, false
			}
		}
	}

	return "", true
}

parse_game_config :: proc(
	allocator: runtime.Allocator,
	raw: GameConfigRaw,
	updated_at: time.Time,
) -> (
	config: GameConfig,
	err: Maybe(string),
) {
	for difficulty in raw.difficulties {
		interval := difficulty.spawn_interval
		for wave, i in raw.waves {
			if i > 0 do interval *= wave.spawn_multiplier
			if !(interval > 0 && interval <= max(f32)) {
				return {}, fmt.tprintf("Invalid spawn interval %v for '%v' on wave %v: expected a positive, finite duration", interval, difficulty.kind, i + 1)
			}
		}
	}

	defer if err != nil {
		game_config_destroy(&config)
	}

	config.effects = parse_effects_config(raw.effects) or_return
	config.cards = parse_cards_config(raw.cards) or_return
	config.difficulties, err = parse_difficulties_config(allocator, raw.difficulties)
	if err != nil do return config, err
	config.hud = parse_hud_config(raw.hud) or_return
	config.modifiers, err = parse_modifiers_config(allocator, raw.modifiers, raw.modifier_effects)
	if err != nil do return config, err
	config.player = parse_player_config(raw.player) or_return
	config.waves = parse_waves_config(allocator, raw.waves, config.modifiers) or_return
	config.item_pool = parse_item_pool_config(
		raw.item_pool,
		raw.items,
		raw.modifier_effects,
	) or_return

	// These allocate something that needs to be cleaned up in case of failure
	config.background, err = parse_background_config(allocator, raw.background)
	if err != nil do return config, err
	config.fonts, err = parse_fonts_config(allocator, raw.fonts)
	if err != nil do return config, err
	config.items, err = parse_items_config(allocator, raw.items)
	if err != nil do return config, err
	config.sounds, err = parse_sound_config(allocator, raw.sounds)
	if err != nil do return config, err

	config.modifier_effects = parse_modifier_effects_config(
		raw.modifier_effects,
		config.items,
	) or_return

	config.updated_at = updated_at
	config.attempted_at = updated_at
	return config, nil
}

parse_effects_config :: proc(raw: EffectsConfig) -> (config: EffectsConfig, err: Maybe(string)) {
	if raw.flashing_lifetime < 0 ||
	   raw.flashing_speed < 0 ||
	   raw.full_flash_duration < 0 ||
	   raw.shake_duration < 0 ||
	   raw.dust_timer < 0 {
		return {}, "Invalid effects config: durations and flashing speed must be non-negative"
	}
	if raw.floating_text_lifetime <= 0 || raw.particle_lifetime <= 0 {
		return {}, "Invalid effects config: text and particle lifetimes must be positive"
	}
	if raw.particle_lifetime_min_multiplier <= 0 ||
	   raw.particle_lifetime_min_multiplier > 1 ||
	   raw.dust_lifetime_min_multiplier <= 0 ||
	   raw.dust_lifetime_min_multiplier > 1 {
		return {}, "Invalid effects config: lifetime multipliers must be in (0, 1]"
	}
	if raw.particle_speed < 0 ||
	   raw.shake_strength < 0 ||
	   raw.dust_x_jitter < 0 ||
	   raw.dust_y_jitter < 0 {
		return {},
			"Invalid effects config: particle speed, shake strength and jitter must be non-negative"
	}
	if raw.dust_vx_min_multiplier > raw.dust_vx_max_multiplier ||
	   raw.dust_vy_min_multiplier > raw.dust_vy_max_multiplier {
		return {}, "Invalid effects config: dust velocity ranges are reversed"
	}
	if raw.floating_text_size < 0 ||
	   raw.particle_size < 0 ||
	   raw.particle_size_min_multiplier < 0 ||
	   raw.dust_size_min_multiplier < 0 ||
	   raw.dust_size_max_multiplier < 0 {
		return {}, "Invalid effects config: sizes and size multipliers must be non-negative"
	}
	if raw.particle_size_min_multiplier > 1 ||
	   raw.dust_size_min_multiplier > raw.dust_size_max_multiplier {
		return {}, "Invalid effects config: size ranges are reversed"
	}
	return raw, nil
}

parse_background_config :: proc(
	allocator: runtime.Allocator,
	raw: []BackgroundPieceConfigRaw,
) -> (
	config: BackgroundConfig,
	err: Maybe(string),
) {
	if len(raw) == 0 {
		return {}, "Invalid background config: background must be non-empty"
	}

	config.pieces = make(map[BackgroundKind]BackgroundPieceConfig, allocator)
	for piece in raw {
		kind, kind_ok := background_kind_from_string(piece.kind).?
		if !kind_ok do return config, fmt.tprintf("Invalid background config: unknown piece kind '%v'", piece.kind)
		if kind in config.pieces do return config, fmt.tprintf("Invalid background config: duplicate piece kind '%v'", piece.kind)
		if piece.width <= 0 || piece.height <= 0 {
			return config, fmt.tprintf(
				"Invalid background config: '%v' width and height must be positive",
				piece.kind,
			)
		}

		sprite, load_err := load_texture_from(piece.sprite)
		if load_err != nil do return config, load_err
		map_insert(
			&config.pieces,
			kind,
			BackgroundPieceConfig {
				kind = kind,
				sprite = sprite,
				width = piece.width,
				height = piece.height,
			},
		)
	}

	if .Floor not_in config.pieces ||
	   .Wall not_in config.pieces ||
	   .Window not_in config.pieces ||
	   .Whiteboard not_in config.pieces {
		return config,
			"Invalid background config: floor, wall, window, and whiteboard pieces are required"
	}

	return config, nil
}

parse_cards_config :: proc(config: CardsConfigRaw) -> (parsed: CardsConfig, err: Maybe(string)) {
	sprite := load_texture_from(config.sprite) or_return
	return CardsConfig {
			gap = config.gap,
			sprite = sprite,
			scale = config.scale,
			icon_box = config.icon_box,
			title_box = config.title_box,
			description_box = config.description_box,
		},
		nil
}

parse_difficulties_config :: proc(
	allocator: runtime.Allocator,
	raw: []DifficultyConfigRaw,
) -> (
	configs: [Difficulty]DifficultyConfig,
	err: Maybe(string),
) {
	if len(raw) == 0 {
		return {}, "Invalid difficulties config: difficulties must be non-empty"
	}

	seen: [Difficulty]bool
	for difficulty in raw {
		err = parse_difficulty(allocator, &configs, &seen, difficulty)
		if err != nil do return configs, err
	}

	if !seen[.Easy] || !seen[.Medium] || !seen[.Hard] {
		return configs,
			"Invalid difficulties config: easy, medium, and hard difficulties are required"
	}

	return configs, nil
}

parse_difficulty :: proc(
	allocator: runtime.Allocator,
	configs: ^[Difficulty]DifficultyConfig,
	seen: ^[Difficulty]bool,
	difficulty: DifficultyConfigRaw,
) -> Maybe(string) {
	kind, kind_ok := difficulty_from_string(difficulty.kind).?
	if !kind_ok {
		return fmt.tprintf(
			"Invalid difficulty config: unknown difficulty kind '%v'",
			difficulty.kind,
		)
	}
	if seen[kind] {
		return fmt.tprintf(
			"Invalid difficulty config: duplicate difficulty kind '%v'",
			difficulty.kind,
		)
	}

	sprite := load_card_sprite(difficulty.sprite) or_return
	label := strings.clone(difficulty.label, allocator)
	configs[kind] = DifficultyConfig {
		kind           = kind,
		label          = label,
		sprite         = sprite,
		spawn_interval = difficulty.spawn_interval,
		item_speed     = difficulty.item_speed,
		max_active     = difficulty.max_active,
		lives          = difficulty.lives,
	}
	seen[kind] = true
	return nil
}

parse_fonts_config :: proc(
	allocator: runtime.Allocator,
	raw: []FontConfigRaw,
) -> (
	config: FontsConfig,
	err: Maybe(string),
) {
	if len(raw) == 0 {
		return {}, "Invalid fonts config: fonts must be non-empty"
	}

	config.by_kind = make(map[FontKind]FontConfig, allocator)
	for font in raw {
		kind, kind_ok := font_kind_from_string(font.kind).?
		if !kind_ok do return config, fmt.tprintf("Invalid fonts config: unknown font kind '%v'", font.kind)
		if kind in config.by_kind do return config, fmt.tprintf("Invalid fonts config: duplicate font kind '%v'", font.kind)
		def, parse_err := parse_font_def(allocator, font)
		if message, failed := parse_err.?; failed do return config, message
		map_insert(&config.by_kind, def.kind, def)
	}

	// TODO: Test Monogram more, if it's good for title drop the PressStart2P and any font selection
	for kind in FontKind {
		if kind not_in config.by_kind do return config, fmt.tprintf("Invalid fonts config: missing font kind %v", kind)
	}

	return config, nil
}

parse_font_def :: proc(
	allocator: runtime.Allocator,
	raw: FontConfigRaw,
) -> (
	config: FontConfig,
	err: Maybe(string),
) {
	kind, kind_ok := font_kind_from_string(raw.kind).?
	if !kind_ok {
		return {}, fmt.tprintf("Invalid fonts config: unknown font kind '%v'", raw.kind)
	}

	font := load_font_from(raw.font, raw.size) or_return
	return FontConfig{kind = kind, font = font, size = raw.size}, nil
}

parse_hud_config :: proc(raw: HudConfigRaw) -> (config: HudConfig, err: Maybe(string)) {
	sprite := load_texture_from(raw.lives_sprite) or_return
	return HudConfig {
			margin = raw.margin,
			lives_sprite = sprite,
			lives_gap = raw.lives_gap,
			lives_width = raw.lives_width,
			lives_height = raw.lives_height,
		},
		nil
}

parse_item_pool_config :: proc(
	raw: ItemPoolConfig,
	items: []ItemConfigRaw,
	effects: ModifierEffectsConfigRaw,
) -> (
	config: ItemPoolConfig,
	err: Maybe(string),
) {
	if math.is_nan(raw.good_to_bad_ratio) ||
	   raw.good_to_bad_ratio < 0 ||
	   raw.good_to_bad_ratio > 1 {
		return raw, fmt.tprintf(
			"Invalid item pool config: good_to_bad_ratio must be between 0 and 1, got %v",
			raw.good_to_bad_ratio,
		)
	}

	good_weight, bad_weight: f32
	for item in items {
		if math.is_nan(item.weight) || math.is_inf(item.weight) || item.weight < 0 {
			return raw, fmt.tprintf(
				"Invalid item config: weight for '%v' must be finite and non-negative",
				item.kind,
			)
		}
		if !item.is_good {
			bad_weight += item.weight
		} else if item.points > 0 {
			good_weight += item.weight
		}
	}

	if good_weight <= 0 || math.is_inf(good_weight) {
		return raw,
			"Invalid items config: weighted spawning requires a finite, positive total good-item weight"
	}
	if bad_weight <= 0 || math.is_inf(bad_weight) {
		return raw,
			"Invalid items config: weighted spawning requires a finite, positive total bad-item weight"
	}
	return raw, nil
}

parse_modifier_effects_config :: proc(
	raw: ModifierEffectsConfigRaw,
	items: map[ItemKind]ItemConfig,
) -> (
	config: ModifierEffectsConfig,
	err: Maybe(string),
) {
	if !(raw.give_up_one_heart_timer > 0 && raw.give_up_one_heart_timer <= max(f32)) {
		return {},
			"Invalid modifier effects config: give_up_one_heart_timer must be positive and finite"
	}
	if !(raw.continue_timer > 0 && raw.continue_timer <= max(f32)) {
		return {}, "Invalid modifier effects config: continue_timer must be positive and finite"
	}
	if raw.spray_and_pray_score_base_divisor == 0 {
		return {},
			"Invalid modifier effects config: spray_and_pray_score_base_divisor must be greater than zero"
	}

	ratio_multipliers := [4]f32 {
		raw.leet_code_ratio_multiplier,
		raw.lower_quality_bar_ratio_multiplier,
		raw.tighten_cv_ratio_multiplier,
		raw.spray_and_pray_ratio_multiplier,
	}
	for multiplier in ratio_multipliers {
		if math.is_nan(multiplier) || math.is_inf(multiplier) || multiplier < 0 {
			return {},
				"Invalid modifier effects config: ratio multipliers must be finite and non-negative"
		}
	}

	return ModifierEffectsConfig {
			prestige_preference_item = parse_modifier_effect_item(
				items,
				raw.prestige_preference_item,
			) or_return,
			tech_stack_preference_item = parse_modifier_effect_item(
				items,
				raw.tech_stack_preference_item,
			) or_return,
			compensation_preference_item = parse_modifier_effect_item(
				items,
				raw.compensation_preference_item,
			) or_return,
			remote_work_preference_item = parse_modifier_effect_item(
				items,
				raw.remote_work_preference_item,
			) or_return,
			add_pet_project_catch_number = raw.add_pet_project_catch_number,
			ask_for_referral_weight_multiplier = raw.ask_for_referral_weight_multiplier,
			file_unemployment_lives_delta = raw.file_unemployment_lives_delta,
			give_conference_talk_margin_multiplier = raw.give_conference_talk_margin_multiplier,
			give_conference_talk_magnet_multiplier = raw.give_conference_talk_magnet_multiplier,
			hiring_freeze_item_speed_multiplier = raw.hiring_freeze_item_speed_multiplier,
			burnout_item_speed_multiplier = raw.burnout_item_speed_multiplier,
			burnout_score_base_multiplier = raw.burnout_score_base_multiplier,
			leet_code_ratio_multiplier = raw.leet_code_ratio_multiplier,
			lower_quality_bar_ratio_multiplier = raw.lower_quality_bar_ratio_multiplier,
			lower_quality_bar_lives_delta = raw.lower_quality_bar_lives_delta,
			tighten_cv_ratio_multiplier = raw.tighten_cv_ratio_multiplier,
			tighten_cv_score_base_multiplier = raw.tighten_cv_score_base_multiplier,
			spray_and_pray_ratio_multiplier = raw.spray_and_pray_ratio_multiplier,
			spray_and_pray_score_base_divisor = raw.spray_and_pray_score_base_divisor,
			blind_application_hidden_ratio = raw.blind_application_hidden_ratio,
			give_up_timer = raw.give_up_timer,
			give_up_one_heart_timer = raw.give_up_one_heart_timer,
			continue_timer = raw.continue_timer,
			recruiter_spawn_rate = raw.recruiter_spawn_rate,
			recruiter_spawn_timer = raw.recruiter_spawn_timer,
		},
		nil
}

parse_modifier_effect_item :: proc(
	items: map[ItemKind]ItemConfig,
	raw: string,
) -> (
	ItemKind,
	Maybe(string),
) {
	kind, ok := kind_from_string(raw).?
	if !ok {
		return .Neutral, fmt.tprintf(
			"Invalid modifier effect item config: unknown item kind '%v'",
			raw,
		)
	}
	if kind not_in items {
		return .Neutral, fmt.tprintf(
			"Invalid modifier effect item config: item '%v' isn't defined",
			raw,
		)
	}
	return kind, nil
}

parse_modifiers_config :: proc(
	allocator: runtime.Allocator,
	raw: []ModifierConfigRaw,
	effects: ModifierEffectsConfigRaw,
) -> (
	config: ModifiersConfig,
	err: Maybe(string),
) {
	if len(raw) == 0 {
		return {}, "Invalid modifiers config: modifiers must be non-empty"
	}

	config.by_kind = make(map[ModifierKind]ModifierConfig, allocator)
	config.by_kind[.GiveUp] = ModifierConfig {
		kind        = .GiveUp,
		title       = "Give Up",
		sprite      = load_card_sprite("effects-farmer") or_return,
		description = fmt.aprintf(
			"No item damage. Lose a heart every %gs.",
			effects.give_up_timer,
			allocator = allocator,
		),
	}
	config.give_up_one_heart_description = fmt.aprintf(
		"No item damage. Your last heart runs out in %gs.",
		effects.give_up_one_heart_timer,
		allocator = allocator,
	)

	for modifier in raw {
		def, parse_err := parse_modifier_def(allocator, modifier)
		if parse_err != nil do return config, parse_err
		if def.kind in config.by_kind {
			k2.destroy_texture(def.sprite)
			return config, fmt.tprintf(
				"Invalid modifier config: duplicate modifier kind '%v'",
				modifier.kind,
			)
		}
		config.by_kind[def.kind] = def
	}

	return config, nil
}

parse_modifier_def :: proc(
	allocator: runtime.Allocator,
	raw: ModifierConfigRaw,
) -> (
	config: ModifierConfig,
	err: Maybe(string),
) {
	kind, kind_ok := modifier_kind_from_string(raw.kind).?
	if !kind_ok {
		return {}, fmt.tprintf("Invalid modifier config: unknown modifier kind '%v'", raw.kind)
	}

	return ModifierConfig {
			kind = kind,
			title = strings.clone(raw.title, allocator),
			description = strings.clone(raw.description, allocator),
			sprite = load_card_sprite(raw.sprite) or_return,
		},
		nil
}

// Fill out item catalog so we don't have to recalculate the weights for each random generation
parse_items_config :: proc(
	allocator: runtime.Allocator,
	raw: []ItemConfigRaw,
) -> (
	config: map[ItemKind]ItemConfig,
	err: Maybe(string),
) {

	if len(raw) == 0 {
		return nil, "Invalid items config: items must be non-empty"
	}

	by_kind := make(map[ItemKind]ItemConfig, allocator)
	config = by_kind
	for item in raw {
		kind, kind_ok := kind_from_string(item.kind).?
		if !kind_ok do return config, fmt.tprintf("Invalid item config: unknown item kind '%v'", item.kind)
		if kind in by_kind do return config, fmt.tprintf("Invalid item config: duplicate item kind '%v'", item.kind)
		def, parse_err := parse_item_def(item)
		if message, failed := parse_err.?; failed do return config, message
		if item.is_good {
			if item.points > 0 {
				def.effect = GoodItemCaught {
					points = item.points,
				}
			} else {
				def.effect = NeutralItemCaught{}
			}
		} else {
			def.effect = BadItemCaught{}
		}
		map_insert(&by_kind, def.kind, def)
	}

	if .Neutral not_in by_kind {
		return nil, "Neutral item is missing, but it's required"
	}

	return by_kind, nil
}

// Note: doesn't set the item effect
parse_item_def :: proc(raw: ItemConfigRaw) -> (config: ItemConfig, err: Maybe(string)) {
	kind, kind_ok := kind_from_string(raw.kind).?
	if !kind_ok {
		return {}, fmt.tprintf("Invalid item config: unknown item kind '%v'", raw.kind)
	}

	shape, shape_ok := shape_from_string(raw.shape).?
	if !shape_ok {
		return {}, fmt.tprintf("Invalid item config: unknown item shape '%v'", raw.shape)
	}

	sprite := load_texture_from(raw.sprite) or_return
	return ItemConfig {
			kind = kind,
			sprite = sprite,
			shape = shape,
			width = raw.width,
			height = raw.height,
			weight = raw.weight,
		},
		nil
}

parse_player_config :: proc(
	config: PlayerConfigRaw,
) -> (
	parsed: PlayerConfig,
	err: Maybe(string),
) {
	sprite := load_texture_from(config.sprite) or_return
	return PlayerConfig {
			sprite = sprite,
			width = config.width,
			height = config.height,
			speed = config.speed,
			floor_offset = config.floor_offset,
			squash_scale_x = config.squash_scale_x,
			squash_scale_y = config.squash_scale_y,
			squash_time = config.squash_time,
		},
		nil
}

parse_sound_config :: proc(
	allocator: runtime.Allocator,
	raw: []SoundConfigRaw,
) -> (
	config: SoundsConfig,
	err: Maybe(string),
) {
	if len(raw) == 0 {
		return {}, "Invalid sounds config: sounds must be non-empty"
	}

	by_kind := make(map[SoundKind]k2.Sound, allocator)
	config.by_kind = by_kind
	for sound in raw {
		kind, kind_ok := sound_kind_from_string(sound.kind).?
		if !kind_ok {
			return config, fmt.tprintf(
				"Invalid sounds config: unknown sound kind '%v'",
				sound.kind,
			)
		}
		if kind in by_kind {
			return config, fmt.tprintf(
				"Invalid sounds config: duplicate sound kind '%v'",
				sound.kind,
			)
		}

		sound_value := load_sound_from(sound.sound) or_return
		map_insert(&by_kind, kind, sound_value)
	}

	for name, kind in SOUND_NAMES {
		if !(kind in by_kind) do return config, fmt.tprintf("Invalid sounds config: missing '%v'", name)
	}

	return SoundsConfig{by_kind = by_kind}, nil
}

parse_waves_config :: proc(
	allocator: runtime.Allocator,
	raw: []WaveConfigRaw,
	modifiers: ModifiersConfig,
) -> (
	config: []WaveConfig,
	err: Maybe(string),
) {
	if len(raw) == 0 {
		return nil, "Invalid waves config: waves must be non-empty"
	}

	local_config := make([]WaveConfig, len(raw), allocator)
	for wave, wave_index in raw {
		if wave_index < len(raw) - 1 && !(wave.duration > 0 && wave.duration <= max(f32)) {
			return nil, fmt.tprintf(
				"Invalid waves config: wave %v needs a positive, finite duration",
				wave_index + 1,
			)
		}
		parsed_modifiers := make([]ModifierKind, len(wave.modifiers), allocator)
		for modifier, modifier_index in wave.modifiers {
			kind, kind_ok := modifier_kind_from_string(modifier).?
			if !kind_ok {
				return nil, fmt.tprintf(
					"Invalid waves config: wave %v uses unknown modifier kind '%v'",
					wave_index,
					modifier,
				)
			}
			if !(kind in modifiers.by_kind) {
				return nil, fmt.tprintf(
					"Invalid waves config: wave %v references missing modifier '%v'",
					wave_index,
					modifier,
				)
			}
			parsed_modifiers[modifier_index] = kind
		}

		if len(parsed_modifiers) == 0 && wave_index < len(raw) - 1 {
			return nil, fmt.tprintf("Invalid waves config: wave %v has no modifiers", wave_index)
		}

		local_config[wave_index] = WaveConfig {
			spawn_multiplier = wave.spawn_multiplier,
			speed_multiplier = wave.speed_multiplier,
			duration         = wave.duration,
			modifiers        = parsed_modifiers,
		}
	}
	return local_config, nil
}

// Asset names come from JSON, so embed whole directories and look up files by name.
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

load_font_from :: proc(font_name: string, size: f32) -> (font: k2.Font, err: Maybe(string)) {
	name := fmt.tprintf("%s.ttf", font_name)
	data := asset_bytes("fonts", name) or_return
	font = k2.load_static_font_from_bytes(data, size)
	if font == k2.FONT_NONE do return {}, fmt.tprintf("Failed to load font '%v'", name)
	return font, nil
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

kind_from_string :: proc(raw: string) -> Maybe(ItemKind) {
	switch raw {
	case "neutral":
		return .Neutral
	case "normal":
		return .Normal
	case "call":
		return .Call
	case "faang":
		return .Faang
	case "fire-stack":
		return .FireStack
	case "big-money":
		return .BigMoney
	case "remote":
		return .Remote
	case "rejection":
		return .Rejection
	case "ignore":
		return .Ignore
	case "nightmare-stack":
		return .NightmareStack
	}
	return nil
}

background_kind_from_string :: proc(raw: string) -> Maybe(BackgroundKind) {
	switch raw {
	case "floor":
		return .Floor
	case "wall":
		return .Wall
	case "window":
		return .Window
	case "whiteboard":
		return .Whiteboard
	}
	return nil
}

@(private = "file")
SOUND_NAMES := [SoundKind]string {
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

sound_kind_from_string :: proc(raw: string) -> Maybe(SoundKind) {
	for name, kind in SOUND_NAMES {
		if raw == name do return kind
	}
	return nil
}

@(private = "file")
DIFFICULTY_NAMES := [Difficulty]string {
	.Easy   = "easy",
	.Medium = "medium",
	.Hard   = "hard",
}

difficulty_from_string :: proc(raw: string) -> Maybe(Difficulty) {
	for name, difficulty in DIFFICULTY_NAMES {
		if name == raw do return difficulty
	}
	return nil
}

difficulty_to_string :: proc(difficulty: Difficulty) -> string {
	return DIFFICULTY_NAMES[difficulty]
}

@(private = "file")
MODIFIER_NAMES := [ModifierKind]string {
	.Prestige           = "prestige",
	.TechStack          = "tech-stack",
	.Compensation       = "compensation",
	.RemoteWork         = "remote-work",
	.AddPetProject      = "add-pet-project",
	.AskForReferral     = "ask-for-referral",
	.HiringFreeze       = "hiring-freeze",
	.FileUnemployment   = "file-unemployment",
	.GiveConferenceTalk = "give-conference-talk",
	.Burnout            = "burnout",
	.LeetCodeGrind      = "leetcode-grind",
	.LowerQualityBar    = "lower-quality-bar",
	.TightenCV          = "tighten-cv",
	.SprayAndPray       = "spray-and-pray",
	.AutomatePipeline   = "automate-pipeline",
	.BlindApplication   = "blind-application",
	.GiveUp             = "give-up",
	.RecruiterSpam      = "recruiter-spam",
	.ImposterSyndrome   = "imposter-syndrome",
	.AIMode             = "ai-mode",
	.Continue           = "continue",
}

modifier_kind_to_string :: proc(kind: ModifierKind) -> string {
	return MODIFIER_NAMES[kind]
}

modifier_kind_from_string :: proc(raw: string) -> Maybe(ModifierKind) {
	for name, kind in MODIFIER_NAMES {
		if name == raw {
			return kind
		}
	}
	return nil
}

shape_from_string :: proc(raw: string) -> Maybe(ItemShape) {
	switch raw {
	case "rect":
		return .Rect
	case "circle":
		return .Circle
	}
	return nil
}

// TODO: This is bad, but it's easy to tweak for now.
// h1 and p don't mean what they used too anymore
font_kind_from_string :: proc(raw: string) -> Maybe(FontKind) {
	switch raw {
	case "h1":
		return .H1
	case "p":
		return .P
	case "card-title":
		return .CardTitle
	case "card-body":
		return .CardBody
	}
	return nil
}

destroy_background_config :: proc(config: ^BackgroundConfig) {
	for _, piece in config.pieces {
		k2.destroy_texture(piece.sprite)
	}
}

destroy_fonts_config :: proc(config: ^FontsConfig) {
	for _, font in config.by_kind {
		k2.destroy_font(font.font)
	}
}

destroy_item_configs :: proc(config: map[ItemKind]ItemConfig) {
	for _, item in config {
		k2.destroy_texture(item.sprite)
	}
}

destroy_sounds_config :: proc(config: ^SoundsConfig) {
	for _, sound in config.by_kind {
		k2.destroy_sound(sound)
	}
}

destroy_modifiers_config :: proc(config: ^ModifiersConfig) {
	for _, modifier in config.by_kind {
		k2.destroy_texture(modifier.sprite)
	}
}

destroy_difficulty_configs :: proc(configs: [Difficulty]DifficultyConfig) {
	for difficulty in configs {
		k2.destroy_texture(difficulty.sprite)
	}
}

game_config_destroy :: proc(game_config: ^GameConfig) {
	destroy_fonts_config(&game_config.fonts)
	destroy_modifiers_config(&game_config.modifiers)
	destroy_difficulty_configs(game_config.difficulties)
	k2.destroy_texture(game_config.cards.sprite)
	k2.destroy_texture(game_config.player.sprite)
	destroy_item_configs(game_config.items)
	destroy_background_config(&game_config.background)
	k2.destroy_texture(game_config.hud.lives_sprite)
	destroy_sounds_config(&game_config.sounds)
}
