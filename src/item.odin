package game

import k2 "../karl2d"
import "base:runtime"
import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "core:slice"

ItemKind :: enum u8 {
	Neutral,
	Normal,
	Call,
	Faang,
	FireStack,
	BigMoney,
	Remote,
	Rejection,
	Ignore,
	NightmareStack,
}

ItemShape :: enum u8 {
	Rect,
	Circle,
}

ItemMovement :: enum u8 {
	Normal,
	MixedSpeed,
	ErraticMotion,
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
	frame_time:  f32, // Seconds into the frame (to assess in chronological order)
	kind:        ItemOutcomeKind,
	item:        Item,
	catcher:     ^Player,
	catch_point: k2.Vec2,
}

ItemWeights :: [ItemKind]int

WeightedItems :: struct {
	weights: ItemWeights,
	total:   int,
}

ItemCatalog :: struct {
	effects:           [ItemKind]CatchEffect,
	good_items:        WeightedItems,
	bad_items:         WeightedItems,
	good_to_bad_ratio: f32,
}

ItemSpawnPolicy :: enum u8 {
	Normal,
	BypassCap,
}

ZIGZAG_TURN_SECONDS :: 0.1

Item :: struct {
	x, y:          f32,
	spawn_x:       f32,
	width, height: f32,
	speed:         f32,
	movement:      ItemMovement,
	kind:          ItemKind,
	shape:         ItemShape,
	spawn_policy:  ItemSpawnPolicy,
	effect:        CatchEffect,
	spawn_elapsed: f32,
	hidden:        bool,
}

@(private = "file")
item_init :: proc(
	effect: CatchEffect,
	rules: GameRules,
	kind: ItemKind,
	spawn_policy: ItemSpawnPolicy,
	screen_x: f32,
) -> Item {
	def := ITEM_DEFINITIONS[kind]
	_, starts_hidden := rules.item_reveal_height.?

	max_x := screen_x - def.width
	if rules.item_movement == .ErraticMotion {
		max_x -= rules.item_speed * ZIGZAG_TURN_SECONDS
	}
	spawn_x := rand.float32_range(0, max(0, max_x))
	return Item {
		x = spawn_x,
		spawn_x = spawn_x,
		y = -def.height,
		width = def.width,
		height = def.height,
		speed = rules.item_speed,
		movement = rules.item_movement,
		kind = kind,
		shape = def.shape,
		effect = effect,
		spawn_elapsed = 0,
		spawn_policy = spawn_policy,
		hidden = starts_hidden,
	}
}

@(private = "file")
item_pool_pick :: proc(pool: ^ItemPool, policy: ItemSpawnPolicy) -> ItemKind {
	catalog := &pool.catalog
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

item_update :: proc(item: ^Item, dt: f32) {
	item.spawn_elapsed += dt

	switch item.movement {
	case .Normal:
		item.y += item.speed * dt
	case .MixedSpeed:
		CYCLE_SECONDS :: 0.5
		t := item.spawn_elapsed
		// Adding the triangle wave doubles the fall speed for half a cycle, then cancels it.
		pulse := abs(math.remainder(t, CYCLE_SECONDS))
		item.y = -item.height + item.speed * (t + pulse)
	case .ErraticMotion:
		item.y += item.speed * dt
		// The absolute remainder is the distance to the nearest cycle boundary (a triangle wave)
		offset := abs(math.remainder(item.spawn_elapsed, 2 * ZIGZAG_TURN_SECONDS))
		item.x = item.spawn_x + item.speed * offset
	}
}

item_outcome :: proc(
	item: Item,
	catcher: ^Player,
	catch_point: k2.Vec2,
	is_offscreen: bool,
) -> Maybe(ItemOutcome) {
	caught := catcher != nil
	if !caught && !is_offscreen do return nil

	kind: ItemOutcomeKind
	switch _ in item.effect {
	case GoodItemCaught:
		kind = .CaughtGood if caught else .MissedGood
	case BadItemCaught:
		kind = .CaughtBad if caught else .MissedOther
	case NeutralItemCaught:
		kind = .CaughtNeutral if caught else .MissedOther
	case nil:
		return nil
	}
	return ItemOutcome{kind = kind, item = item, catcher = catcher, catch_point = catch_point}
}

item_draw :: proc(items_config: ItemsConfig, rules: GameRules, item: Item, flashing: bool) {
	// Use a neutral sprite for hidden items
	kind := ItemKind.Neutral if item.hidden else item.kind
	def := ITEM_DEFINITIONS[kind]
	item_config := items_config[kind]

	// Stretch on spawn
	scale := min(item.spawn_elapsed / 0.2, 1.0)
	scale_w := def.width * scale
	scale_h := def.height * scale
	item_box := k2.Rect {
		x = item.x + (item.width - scale_w) / 2,
		y = item.y + (item.height - scale_h) / 2,
		w = scale_w,
		h = scale_h,
	}

	color :=
		PAPER_WHITE if flashing else get_item_color(item_config.effect, rules.item_preference == kind)
	sprite := item_config.sprite
	switch def.shape {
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

get_item_color :: proc(effect: CatchEffect, preferred: bool) -> k2.Color {
	switch _ in effect {
	case NeutralItemCaught:
		return GRAPHITE
	case GoodItemCaught:
		return BLUE if preferred else GREEN
	case BadItemCaught:
		return RED
	}
	return PAPER_WHITE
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

ITEM_POOL_HARD_CAP :: 64
#assert(ITEM_POOL_HARD_CAP > 0)

ItemPool :: struct {
	items:             [dynamic]Item,
	normal_active:     u8,
	spawn_cooldown:    f64,
	kind_random:       rand.Default_Random_State,
	good_bag, bad_bag: ItemBag,
	catalog:           ItemCatalog,
}

item_pool_init :: proc(
	allocator: runtime.Allocator,
	config: GameConfig,
	spawn_cooldown: f32,
	seed: u32,
) -> ItemPool {
	GOOD_STREAM :: 2 << 32
	BAD_STREAM :: 3 << 32
	pool := ItemPool {
		items = make([dynamic]Item, 0, ITEM_POOL_HARD_CAP, allocator),
		spawn_cooldown = f64(spawn_cooldown),
		kind_random = rand.create(u64(seed)),
		good_bag = {random = rand.create(u64(seed) | GOOD_STREAM)},
		bad_bag = {random = rand.create(u64(seed) | BAD_STREAM)},
	}
	item_pool_rebuild(&pool, config, nil)
	return pool
}

item_pool_rebuild :: proc(pool: ^ItemPool, config: GameConfig, modifier_picks: []ModifierKind) {
	catalog := ItemCatalog {
		good_to_bad_ratio = config.item_pool.good_to_bad_ratio,
	}
	for item, kind in config.items {
		catalog.effects[kind] = item.effect
		switch _ in item.effect {
		case GoodItemCaught:
			catalog.good_items.weights[kind] = item.weight
		case BadItemCaught:
			catalog.bad_items.weights[kind] = item.weight
		case nil, NeutralItemCaught:
		}
	}

	preference: Maybe(ItemKind)
	for modifier in modifier_picks {
		new_preference, changes_preference := modifier_preference(modifier).?
		if changes_preference do preference = new_preference
		modifier_apply_catalog(preference, &catalog, modifier)
	}

	for weight in catalog.good_items.weights do catalog.good_items.total += weight
	for weight in catalog.bad_items.weights do catalog.bad_items.total += weight

	pool.catalog = catalog
}

item_pool_has_good_kind :: proc(pool: ^ItemPool, kind: ItemKind) -> bool {
	return pool.catalog.good_items.weights[kind] > 0
}

item_pool_is_full :: proc(pool: ^ItemPool) -> bool {
	return len(pool.items) >= ITEM_POOL_HARD_CAP
}

@(private = "file")
item_pool_spawn_due :: proc(pool: ^ItemPool, rules: GameRules, screen_x: f32, dt: f32) {
	pool.spawn_cooldown -= f64(dt)
	if pool.spawn_cooldown > 0 do return

	interval := f64(rules.item_spawn_interval)
	overdue := -pool.spawn_cooldown
	due := 1 + math.floor(overdue / interval)
	pool.spawn_cooldown = interval - math.mod(overdue, interval)

	for due > 0 {
		if !item_pool_try_spawn(pool, rules, nil, .Normal, screen_x) do break
		due -= 1
	}
}

item_pool_try_spawn :: proc(
	pool: ^ItemPool,
	rules: GameRules,
	item_kind: Maybe(ItemKind),
	policy: ItemSpawnPolicy,
	screen_x: f32,
) -> bool {
	if item_pool_is_full(pool) do return false
	if policy == .Normal && pool.normal_active >= rules.item_normal_cap do return false

	kind := item_kind.? or_else item_pool_pick(pool, policy)
	item := item_init(pool.catalog.effects[kind], rules, kind, policy, screen_x)
	append(&pool.items, item)

	if policy == .Normal {
		pool.normal_active += 1
	}

	return true
}

// Catch outcomes borrow the human player or an element of ai_players
// (because we need to know who/what to animate later)
item_pool_update :: proc(
	pool: ^ItemPool,
	rules: GameRules,
	player: ^Player,
	screen: k2.Vec2,
	dt: f32,
	ai_players: []Player = nil,
) -> []ItemOutcome {
	first_spawn_index := len(pool.items)
	first_spawn_time := pool.spawn_cooldown
	item_pool_spawn_due(pool, rules, screen.x, dt)

	item_outcomes := make([dynamic]ItemOutcome, 0, len(pool.items), context.temp_allocator)

	// Iterate backwards so unordered removal preserves the indices of unprocessed items
	for i := len(pool.items) - 1; i >= 0; i -= 1 {
		item := &pool.items[i]

		start := k2.Vec2{item.x, item.y}
		step_dt := dt
		if i >= first_spawn_index {
			spawn_number := i - first_spawn_index
			spawn_time := first_spawn_time + f64(spawn_number) * f64(rules.item_spawn_interval)
			step_dt = f32(clamp(f64(dt) - spawn_time, 0, f64(dt)))
		}
		item_update(item, step_dt)
		item.x = clamp(item.x, 0, max(0, screen.x - item.width))

		reveal_height, has_hidden_rule := rules.item_reveal_height.?

		if item.hidden && has_hidden_rule && item.y > screen.y * percent_scale(reveal_height) {
			item.hidden = false
		}

		// Item can be caught (first only by player, later by "ai")
		catcher, catch_point, enter := item_try_catch(
			player,
			start,
			item^,
			rules.good_catch_margin,
		)
		if catcher == nil {
			for &ai_player in ai_players {
				catcher, catch_point, enter = item_try_catch(
					&ai_player,
					start,
					item^,
					rules.good_catch_margin,
				)
				if catcher != nil do break
			}
		}

		miss_y := screen.y - item.height / 2
		is_offscreen := item.y > miss_y
		outcome, is_terminal := item_outcome(item^, catcher, catch_point, is_offscreen).?

		if is_terminal {
			if catcher == nil {
				dy := item.y - start.y
				if dy > 0 do enter = max(0, (miss_y - start.y) / dy)
			}
			outcome.frame_time = (dt - step_dt) + enter * step_dt
			_ = item_pool_remove_at(pool, i)
			append(&item_outcomes, outcome)
		}
	}

	slice.sort_by(item_outcomes[:], proc(a, b: ItemOutcome) -> bool {
		if a.frame_time != b.frame_time do return a.frame_time < b.frame_time
		if a.kind != b.kind do return a.kind < b.kind
		return a.item.kind < b.item.kind
	})
	return item_outcomes[:]
}

@(private = "file")
ItemContact :: struct {
	point: k2.Vec2,
	enter: f32,
}

@(private = "file")
item_try_catch :: proc(
	player: ^Player,
	start: k2.Vec2,
	item: Item,
	good_margin: f32,
) -> (
	^Player,
	k2.Vec2,
	f32,
) {
	contact: Maybe(ItemContact)
	if _, is_bad := item.effect.(BadItemCaught); is_bad {
		head, body := player_hitboxes(player^)
		contact = item_contact(head, start, item, shape = item.shape)
		if hit, ok := item_contact(body, start, item, shape = item.shape).?; ok {
			if first, found := contact.?; !found || hit.enter < first.enter do contact = hit
		}
	} else {
		_, is_good := item.effect.(GoodItemCaught)
		margin := good_margin if is_good else 0
		contact = item_contact(player_bounds(player^), start, item, margin)
	}
	if hit, ok := contact.?; ok do return player, hit.point, hit.enter
	return nil, {}, 0
}

@(private = "file")
item_contact :: proc(
	box: k2.Rect,
	start: k2.Vec2,
	item: Item,
	margin: f32 = 0,
	shape: ItemShape = .Rect,
) -> Maybe(ItemContact) {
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
	return ItemContact{(near + far) / 2, enter}
}

item_pool_reset_active :: proc(pool: ^ItemPool, rules: GameRules) {
	clear(&pool.items)
	pool.normal_active = 0
	pool.spawn_cooldown = f64(rules.item_spawn_interval)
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
