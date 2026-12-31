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
	shape:  ItemShape,
	weight: int,
	effect: CatchEffect,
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

ItemWeights :: [ItemKind]int

WeightedItems :: struct {
	weights: ItemWeights,
	total:   int,
}

ItemCatalog :: struct {
	by_kind:           [ItemKind]ItemDef,
	good_items:        WeightedItems,
	bad_items:         WeightedItems,
	good_to_bad_ratio: f32,
}

// TODO: This should be unified with item pool
item_catalog_build :: proc(config: GameConfig, modifier_picks: []ModifierKind) -> ItemCatalog {
	catalog := ItemCatalog {
		good_to_bad_ratio = config.item_pool.good_to_bad_ratio,
	}
	for kind, item in config.items {
		catalog.by_kind[kind] = ItemDef {
			shape = item.shape,
			weight = item.weight,
			effect = item.effect,
		}
	}

	preference: Maybe(ItemKind)
	for modifier in modifier_picks {
		new_preference, changes_preference := modifier_preference(
			config.modifier_effects,
			modifier,
		).?
		if changes_preference do preference = new_preference
		modifier_apply_catalog(config.modifier_effects, preference, &catalog, modifier)
	}

	for def, kind in catalog.by_kind {
		switch _ in def.effect {
		case nil, NeutralItemCaught:
		case GoodItemCaught:
			catalog.good_items.weights[kind] = def.weight
			catalog.good_items.total += def.weight
		case BadItemCaught:
			catalog.bad_items.weights[kind] = def.weight
			catalog.bad_items.total += def.weight
		}
	}
	return catalog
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

@(private = "file")
item_pool_pick :: proc(
	pool: ^ItemPool,
	catalog: ItemCatalog,
	policy: ItemSpawnPolicy,
) -> ItemKind {
	// Roll twice to keep the seeded category sequence
	gen := rand.default_random_generator(&pool.kind_random)
	is_good := rand.float32(gen) < catalog.good_to_bad_ratio
	category := catalog.good_items if is_good else catalog.bad_items
	ticket := rand.int_max(category.total, gen)

	// Bonuses and oversized categories skip the bag
	if policy == .BypassCap || category.total > ITEM_BAG_CAP {
		for weight, kind in category.weights {
			if ticket < weight do return kind
			ticket -= weight
		}
		unreachable()
	}

	bag := &pool.good_bag if is_good else &pool.bad_bag
	return item_bag_draw(bag, category.weights)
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

ITEM_BAG_CAP :: 32

ItemBag :: struct {
	random:    rand.Default_Random_State,
	weights:   ItemWeights,
	remaining: [dynamic; ITEM_BAG_CAP]ItemKind,
	last:      Maybe(ItemKind),
}

@(private = "file")
item_bag_group :: proc(weights: ItemWeights, gen: rand.Generator) -> ItemWeights {
	bad_weights := #partial ItemWeights {
		.Rejection      = 1,
		.Ignore         = 1,
		.NightmareStack = 1,
	}
	if weights == bad_weights do return bad_weights + bad_weights

	// Each group gets two Normal, two Call and one more of either
	if weights[.Normal] != 5 || weights[.Call] != 5 do return weights
	group := weights - #partial ItemWeights{.Normal = 1, .Call = 1}
	for &w in group {
		if w % 2 != 0 do return weights
		w /= 2
	}
	extra := ItemKind.Normal if rand.int_max(2, gen) == 0 else ItemKind.Call
	group[extra] += 1
	return group
}

@(private = "file")
item_bag_refill :: proc(bag: ^ItemBag) {
	gen := rand.default_random_generator(&bag.random)
	for w, kind in item_bag_group(bag.weights, gen) {
		for _ in 0 ..< w do append(&bag.remaining, kind)
	}

	rand.shuffle(bag.remaining[:], gen)
}

@(private = "file")
item_bag_draw :: proc(bag: ^ItemBag, weights: ItemWeights) -> ItemKind {
	if bag.weights != weights {
		bag.weights = weights
		clear(&bag.remaining)
	}
	if len(bag.remaining) == 0 do item_bag_refill(bag)

	index := 0
	for kind, i in bag.remaining {
		if kind != bag.last {
			index = i
			break
		}
	}
	kind := bag.remaining[index]
	ordered_remove(&bag.remaining, index)
	bag.last = kind
	return kind
}

ItemPool :: struct {
	items:             [dynamic]Item,
	normal_active:     u8,
	spawn_cooldown:    f64,
	kind_random:       rand.Default_Random_State,
	good_bag, bad_bag: ItemBag,
}

item_pool_init :: proc(
	allocator: runtime.Allocator,
	hard_cap: u8,
	spawn_cooldown: f32,
	seed: u32,
) -> ItemPool {
	GOOD_STREAM :: 2 << 32
	BAD_STREAM :: 3 << 32
	return ItemPool {
		items = make([dynamic]Item, 0, hard_cap, allocator),
		normal_active = 0,
		spawn_cooldown = f64(spawn_cooldown),
		kind_random = rand.create(u64(seed)),
		good_bag = {random = rand.create(u64(seed) | GOOD_STREAM)},
		bad_bag = {random = rand.create(u64(seed) | BAD_STREAM)},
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
	if len(item_pool.items) >= int(rules.item_hard_cap) do return false
	if policy == .Normal && item_pool.normal_active >= rules.item_normal_cap do return false

	kind := item_kind.? or_else item_pool_pick(item_pool, item_catalog, policy)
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
		contact = item_contact(head, start, item, shape = def.shape)
		if contact == nil do contact = item_contact(body, start, item, shape = def.shape)
	} else {
		_, is_good := def.effect.(GoodItemCaught)
		margin := good_margin if is_good else 0
		contact = item_contact(player_bounds(player^), start, item, margin)
	}
	if point, hit := contact.?; hit do return player, point
	return nil, {}
}

@(private = "file")
item_contact :: proc(
	box: k2.Rect,
	start: k2.Vec2,
	item: Item,
	margin: f32 = 0,
	shape: ItemShape = .Rect,
) -> Maybe(k2.Vec2) {
	// Need to check horizontal and vertical overlap at the same time
	player_min := k2.Vec2{box.x, box.y}
	player_max := player_min + {box.w, box.h}
	item_size := k2.Vec2{item.width, item.height}
	// Give circular items a more forgiving hitbox on all four sides
	inset := item_size * 0.1 if shape == .Circle else k2.Vec2{}
	lower := player_min - item_size - margin + inset
	upper := player_max + margin - inset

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
	near := linalg.clamp(impact + inset, player_min, player_max)
	far := linalg.clamp(impact + item_size - inset, player_min, player_max)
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
