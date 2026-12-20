package game

import k2 "../karl2d"
import "base:runtime"
import "core:math"
import "core:math/linalg"
import "core:math/rand"

// TODO: I'm not happy with this shape, see more usage and re-shape
ItemKind :: enum {
	Neutral,
	// Good
	Normal,
	Call,
	Faang,
	FireStack,
	BigMoney,
	Remote,
	// Bad
	Rejection,
	Ignore,
	NightmareStack,
}

ItemShape :: enum {
	Rect,
	Circle,
}

ItemMovement :: enum {
	Normal,
	MixedSpeed,
	ErraticMotion,
}

// TODO: Merge with item?
ItemDef :: struct {
	weight: f32,
	effect: CatchEffect,
}

WeightedItem :: struct {
	kind:   ItemKind,
	weight: f32,
}

GoodItemCaught :: struct {
	points: u32,
}

BadItemCaught :: struct {}

NeutralItemCaught :: struct {}

CatchEffect :: union {
	GoodItemCaught,
	BadItemCaught,
	NeutralItemCaught,
}

ItemOutcomeKind :: enum {
	CaughtGood,
	CaughtBad,
	CaughtNeutral,
	MissedGood,
	MissedOther,
}

ItemOutcome :: struct {
	kind:        ItemOutcomeKind,
	item:        Item,
	base_points: u32,
	catcher:     ^Player,
	catch_point: k2.Vec2,
}

item_outcome_is_caught :: proc(outcome: ItemOutcome) -> bool {
	switch outcome.kind {
	case .CaughtGood, .CaughtBad, .CaughtNeutral:
		return true
	case .MissedGood, .MissedOther:
		return false
	}
	unreachable()
}

ItemCatalog :: struct {
	by_kind:           map[ItemKind]ItemDef,
	good:              [dynamic]WeightedItem,
	bad:               [dynamic]WeightedItem,
	good_weight:       f32,
	bad_weight:        f32,
	good_to_bad_ratio: f32,
}

// TODO: This should be unified with item pool
item_catalog_init :: proc(
	allocator: runtime.Allocator,
	item_configs: map[ItemKind]ItemConfig,
	item_pool_config: ItemPoolConfig,
) -> ItemCatalog {
	item_catalog := ItemCatalog {
		by_kind = make(map[ItemKind]ItemDef, allocator),
		// TODO: Do we need some capacity here? or use maps?
		good    = make([dynamic]WeightedItem, allocator),
		bad     = make([dynamic]WeightedItem, allocator),
	}
	item_catalog_reset_from_config(item_configs, item_pool_config, &item_catalog)
	return item_catalog
}

item_catalog_rebuild :: proc(
	config: GameConfig,
	modifier_picks: []ModifierKind,
	catalog: ^ItemCatalog,
) {
	item_catalog_reset_from_config(config.items, config.item_pool, catalog)

	preference: Maybe(ItemKind)
	for modifier in modifier_picks {
		new_preference, changes_preference := modifier_preference(
			config.modifier_effects,
			modifier,
		).?
		if changes_preference do preference = new_preference
		modifier_apply_catalog(config.modifier_effects, preference, catalog, modifier)
	}
}

item_catalog_reset_from_config :: proc(
	item_configs: map[ItemKind]ItemConfig,
	item_pool_config: ItemPoolConfig,
	item_catalog: ^ItemCatalog,
) {
	clear(&item_catalog.by_kind)
	item_catalog.good_to_bad_ratio = item_pool_config.good_to_bad_ratio

	for kind, config in item_configs {
		map_insert(
			&item_catalog.by_kind,
			kind,
			ItemDef{weight = config.weight, effect = config.effect},
		)
	}

	item_catalog_refill(item_catalog)
}

item_catalog_refill :: proc(item_catalog: ^ItemCatalog) {
	clear(&item_catalog.good)
	clear(&item_catalog.bad)
	item_catalog.good_weight = 0
	item_catalog.bad_weight = 0

	// A seeded roll must cover the same weight intervals after every rebuild.
	for kind in ItemKind {
		def, present := item_catalog.by_kind[kind]
		if !present do continue
		switch effect in def.effect {
		case NeutralItemCaught:
		case GoodItemCaught:
			append_elem(&item_catalog.good, WeightedItem{kind = kind, weight = def.weight})
			item_catalog.good_weight += def.weight
		case BadItemCaught:
			append_elem(&item_catalog.bad, WeightedItem{kind = kind, weight = def.weight})
			item_catalog.bad_weight += def.weight
		}
	}
}

item_catalog_update_weight :: proc(
	item_catalog: ^ItemCatalog,
	item_kind: ItemKind,
	multiplier: f32,
) {
	item := &item_catalog.by_kind[item_kind]
	item.weight *= multiplier
	item_catalog_refill(item_catalog)
}

item_catalog_update_good_to_bad_ratio :: proc(item_catalog: ^ItemCatalog, multiplier: f32) {
	item_catalog.good_to_bad_ratio *= multiplier
	item_catalog_refill(item_catalog)
}


ItemSpawnPolicy :: enum {
	Normal,
	BypassCap,
}

Item :: struct {
	x, y:          f32,
	width, height: f32,
	speed:         f32,
	// TODO: This needs state
	movement:      ItemMovement,
	kind:          ItemKind,
	spawn_policy:  ItemSpawnPolicy,
	spawn_elapsed: f32,
	hidden:        bool,
}

item_init :: proc(
	config: ItemConfig,
	rules: GameRules,
	kind: ItemKind,
	spawn_policy: ItemSpawnPolicy,
	screen_x: f32,
) -> Item {
	_, starts_hidden := rules.item_hidden_until_screen_ratio.?

	return Item {
		x = rand.float32_range(0, max(0, screen_x - config.width)),
		y = -config.height,
		width = config.width,
		height = config.height,
		speed = rules.item_speed,
		movement = rules.item_movement,
		kind = kind,
		spawn_elapsed = 0,
		spawn_policy = spawn_policy,
		hidden = starts_hidden,
	}
}

pick_weighted_item_kind :: proc(items: ItemCatalog, gen: rand.Generator) -> ItemKind {
	weighted := items.good[:]
	total_weight := items.good_weight
	if rand.float32(gen) >= items.good_to_bad_ratio {
		weighted = items.bad[:]
		total_weight = items.bad_weight
	}

	return pick_weighted_item_kind_from(weighted, total_weight, gen)
}

pick_weighted_item_kind_from :: proc(
	items: []WeightedItem,
	total_weight: f32,
	gen: rand.Generator,
) -> ItemKind {
	assert(len(items) > 0)
	assert(total_weight > 0)

	r := rand.float32(gen) * total_weight
	for d in items {
		r -= d.weight
		if r <= 0 do return d.kind
	}

	return items[0].kind
}

item_update :: proc(
	rules: GameRules,
	player: Player,
	item: ^Item,
	def: ItemDef,
	dt: f32,
	screen_height: f32 = WINDOW_HEIGHT,
) {
	item.spawn_elapsed += dt

	// TODO: This is way to crud, just testing
	// Those will need some state and better movement shapes
	switch item.movement {
	case .Normal:
		item.y += item.speed * dt
	case .MixedSpeed:
		FAST :: 1.5
		SLOW :: 0.75
		slowdown_lane := screen_height / 3
		fast_step := item.speed * FAST * dt
		to_slowdown := max(0, slowdown_lane - (item.y + item.height / 2))
		// Check if we are going to pass the lane
		if fast_step < to_slowdown {
			item.y += fast_step
		} else {
			// Upto the lane we move fast, after - slow
			item.y += to_slowdown + (fast_step - to_slowdown) * (SLOW / FAST)
			item.speed *= SLOW
			item.movement = .Normal
		}
	case .ErraticMotion:
		item.y += item.speed * dt
		if int(item.spawn_elapsed * 10) % 2 == 0 {
			item.x += item.speed * dt
		} else {
			item.x -= item.speed * dt
		}
	}

	_, is_good := def.effect.(GoodItemCaught)
	if rules.good_catch_magnet > 1 && is_good {
		to_player := (player.x + player.width / 2) - (item.x + item.width / 2)
		if abs(to_player) <= 2 * player.width {
			item.x += to_player * min(rules.good_catch_magnet * dt, 1)
		}
	}
}

item_outcome :: proc(
	item: Item,
	item_catch_effect: CatchEffect,
	is_colliding: bool,
	is_offscreen: bool,
) -> Maybe(ItemOutcome) {
	if is_colliding {
		switch effect in item_catch_effect {
		case GoodItemCaught:
			return ItemOutcome{kind = .CaughtGood, item = item, base_points = effect.points}
		case BadItemCaught:
			return ItemOutcome{kind = .CaughtBad, item = item}
		case NeutralItemCaught:
			return ItemOutcome{kind = .CaughtNeutral, item = item}
		}
	}

	if is_offscreen {
		switch effect in item_catch_effect {
		case GoodItemCaught:
			return ItemOutcome{kind = .MissedGood, item = item, base_points = effect.points}
		case BadItemCaught, NeutralItemCaught:
			return ItemOutcome{kind = .MissedOther, item = item}
		}
	}

	return nil
}

item_draw :: proc(
	items_config: map[ItemKind]ItemConfig,
	rules: GameRules,
	item: Item,
	flashing: bool,
) {
	// Use a neutral sprite for hidden items
	item_config := items_config[ItemKind.Neutral if item.hidden else item.kind]

	// Stretch on spawn (TODO: this might need to go into update not to mess with magnets and stuff)
	scale := min(item.spawn_elapsed / 0.2, 1.0)
	scale_w := item_config.width * scale
	scale_h := item_config.height * scale
	item_box := k2.Rect {
		x = item.x + (item.width - scale_w) / 2,
		y = item.y + (item.height - scale_h) / 2,
		w = scale_w,
		h = scale_h,
	}

	color := k2.WHITE if flashing else get_item_color(rules.item_preference, item_config)
	sprite := item_config.sprite
	switch item_config.shape {
	case .Rect:
		if flashing {
			k2.draw_rect(item_box, color)
		} else {
			k2.draw_texture_fit(sprite, k2.get_texture_rect(sprite), item_box)
			k2.draw_rect_outline(item_box, 3, color)
		}
	case .Circle:
		item_draw_circlular_outline(item_box, color)
		if !flashing do k2.draw_texture_fit(sprite, k2.get_texture_rect(sprite), item_box)
	}
}

@(private = "file")
item_draw_circlular_outline :: proc(box: k2.Rect, color: k2.Color) {
	// TODO: Should be a sprite?
	// Note: All circular item sprites are 25x25. This is overspezialized (1 pixel wide) for that.
	SPRITE_SIZE :: 25
	bands := [?]struct {
		w, h: f32,
	} {
		{9, 1},
		{13, 1},
		{17, 1},
		{19, 1},
		{21, 1},
		{23, 2},
		{25, 2},
		{27, 9},
		{25, 2},
		{23, 2},
		{21, 1},
		{19, 1},
		{17, 1},
		{13, 1},
		{9, 1},
	}
	pixel := box.w / SPRITE_SIZE
	y := box.y - pixel
	for band in bands {
		w, h := band.w * pixel, band.h * pixel
		k2.draw_rect({box.x + (box.w - w) / 2, y, w, h}, color)
		y += h
	}
}

// Note: If we decide to make effects dynamic and mess with items, this shouldn't use config
get_item_color :: proc(preference: Maybe(ItemKind), item: ItemConfig) -> k2.Color {
	switch effect in item.effect {
	case NeutralItemCaught:
		return k2.GRAY
	case GoodItemCaught:
		if preference == item.kind {
			return k2.PURPLE
		} else {
			return k2.GREEN
		}
	case BadItemCaught:
		return k2.RED
	}
	// idk
	return k2.WHITE
}

ItemPool :: struct {
	items:          [dynamic]Item,
	normal_active:  u8,
	spawn_cooldown: f64,
	seed:           u32,
	kind_random:    rand.Default_Random_State,
}

// TODO: Should probably just create outside of screen anyways, and then change this on spawn.
// Also should properly pre-allocate and pre-create a list of items and reuse
item_pool_init :: proc(
	allocator: runtime.Allocator,
	hard_cap: u8,
	spawn_cooldown: f32,
	seed: Maybe(u32) = nil,
) -> ItemPool {
	kind_seed := seed.? or_else rand.uint32()
	return ItemPool {
		items = make([dynamic]Item, 0, hard_cap, allocator),
		normal_active = 0,
		spawn_cooldown = f64(spawn_cooldown),
		seed = kind_seed,
		kind_random = rand.create(u64(kind_seed)),
	}
}

@(private = "file")
item_pool_spawn_due :: proc(
	items_config: map[ItemKind]ItemConfig,
	rules: GameRules,
	item_catalog: ItemCatalog,
	item_pool: ^ItemPool,
	screen_x: f32,
	dt: f32,
) {
	item_pool.spawn_cooldown -= f64(dt)
	if item_pool.spawn_cooldown > 0 do return

	interval := f64(rules.item_spawn_interval)
	overdue := -item_pool.spawn_cooldown
	due := 1 + math.floor(overdue / interval)
	item_pool.spawn_cooldown = interval - math.mod(overdue, interval)

	for due > 0 {
		spawned := item_pool_try_spawn(
			items_config,
			rules,
			item_catalog,
			item_pool,
			nil,
			.Normal,
			screen_x,
		)
		if !spawned do break
		due -= 1
	}
}

item_pool_try_spawn :: proc(
	items_config: map[ItemKind]ItemConfig,
	rules: GameRules,
	item_catalog: ItemCatalog,
	item_pool: ^ItemPool,
	item_kind: Maybe(ItemKind),
	policy: ItemSpawnPolicy,
	screen_x: f32,
) -> bool {
	// TODO: If we switch to pre-allocated limited array we won't need this
	// Everyone respects the hard cap
	if len(item_pool.items) >= int(rules.item_hard_cap) {
		return false
	}

	// Normal spawns respect the normal cap, special/modifiers don't
	if policy == .Normal && item_pool.normal_active >= rules.item_normal_cap {
		return false
	}

	gen := rand.default_random_generator(&item_pool.kind_random)
	kind := item_kind.? or_else pick_weighted_item_kind(item_catalog, gen)
	item := item_init(items_config[kind], rules, kind, policy, screen_x)
	append(&item_pool.items, item)

	if policy == .Normal {
		item_pool.normal_active += 1
	}

	return true
}

// Catch outcomes borrow the human player or an element of ai_players
// (because we need to know who/what to animate later)
item_pool_update :: proc(
	items_config: map[ItemKind]ItemConfig,
	rules: GameRules,
	player: ^Player,
	item_catalog: ItemCatalog,
	item_pool: ^ItemPool,
	screen: k2.Vec2,
	dt: f32,
	ai_players: []Player = nil,
) -> []ItemOutcome {
	first_spawn_index := len(item_pool.items)
	first_spawn_time := item_pool.spawn_cooldown
	item_pool_spawn_due(items_config, rules, item_catalog, item_pool, screen.x, dt)

	item_outcomes := make([dynamic]ItemOutcome, 0, len(item_pool.items), context.temp_allocator)

	i, original_index := 0, 0
	for i < len(item_pool.items) {
		item := &item_pool.items[i]
		def := item_catalog.by_kind[item.kind]

		start := k2.Vec2{item.x, item.y}
		step_dt := dt
		if original_index >= first_spawn_index {
			spawn_number := original_index - first_spawn_index
			spawn_time := first_spawn_time + f64(spawn_number) * f64(rules.item_spawn_interval)
			step_dt = f32(clamp(f64(dt) - spawn_time, 0, f64(dt)))
		}
		item_update(rules, player^, item, def, step_dt, screen.y)
		item.x = clamp(item.x, 0, max(0, screen.x - item.width))

		hidden_until_ratio, has_hidden_rule := rules.item_hidden_until_screen_ratio.?

		if item.hidden && has_hidden_rule && item.y > screen.y * hidden_until_ratio {
			item.hidden = false
		}

		// Item can be caught (first only by player, later by "ai")
		catcher, catch_point := item_try_catch(player, start, item^, def, rules.good_catch_margin)
		if catcher == nil {
			for &ai_player in ai_players {
				catcher, catch_point = item_try_catch(
					&ai_player,
					start,
					item^,
					def,
					rules.good_catch_margin,
				)
				if catcher != nil do break
			}
		}

		is_offscreen := item.y + item.height / 2 > screen.y
		outcome, is_terminal := item_outcome(item^, def.effect, catcher != nil, is_offscreen).?

		if is_terminal {
			outcome.catcher = catcher
			outcome.catch_point = catch_point
			// The tail item moves into this slot and keeps its original spawn time
			original_index = len(item_pool.items) - 1
			_ = item_pool_remove_at(item_pool, i)
			append(&item_outcomes, outcome)
		} else {
			i += 1
			original_index = i
		}
	}

	return item_outcomes[:]
}

@(private = "file")
item_try_catch :: proc(
	player: ^Player,
	start: k2.Vec2,
	item: Item,
	def: ItemDef,
	good_margin: f32,
) -> (
	^Player,
	k2.Vec2,
) {
	contact: Maybe(k2.Vec2)
	if _, is_bad := def.effect.(BadItemCaught); is_bad {
		head, body := player_hitboxes(player^)
		contact = item_contact(head, start, item)
		if contact == nil do contact = item_contact(body, start, item)
	} else {
		_, is_good := def.effect.(GoodItemCaught)
		margin := good_margin if is_good else 0
		contact = item_contact(player_bounds(player^), start, item, margin)
	}
	if point, hit := contact.?; hit do return player, point
	return nil, {}
}

@(private = "file")
item_contact :: proc(box: k2.Rect, start: k2.Vec2, item: Item, margin: f32 = 0) -> Maybe(k2.Vec2) {
	// Need to check horizontal and vertical overlap at the same time
	player_min := k2.Vec2{box.x, box.y}
	player_max := player_min + {box.w, box.h}
	item_size := k2.Vec2{item.width, item.height}
	lower := player_min - item_size - margin
	upper := player_max + margin

	// Check the entire movement
	movement := k2.Vec2{item.x, item.y} - start
	enter, leave: f32 = 0, 1
	for distance, axis in movement {
		if distance == 0 {
			if start[axis] <= lower[axis] || start[axis] >= upper[axis] do return nil
			continue
		}

		t0 := (lower[axis] - start[axis]) / distance
		t1 := (upper[axis] - start[axis]) / distance
		enter = max(enter, min(t0, t1))
		leave = min(leave, max(t0, t1))
	}
	if enter >= leave do return nil

	// Calculate the contact point
	impact := start + movement * enter
	near := linalg.clamp(impact, player_min, player_max)
	far := linalg.clamp(impact + item_size, player_min, player_max)
	return (near + far) / 2
}

item_pool_reset_active :: proc(rules: GameRules, item_pool: ^ItemPool) {
	clear(&item_pool.items)
	item_pool.normal_active = 0
	item_pool.spawn_cooldown = f64(rules.item_spawn_interval)
}

item_pool_remove_at :: proc(pool: ^ItemPool, index: int) -> Item {
	removed := pool.items[index]
	unordered_remove(&pool.items, index)

	if removed.spawn_policy == .Normal {
		assert(pool.normal_active > 0)
		pool.normal_active -= 1
	}

	return removed
}
