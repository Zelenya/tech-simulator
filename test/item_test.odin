package game_tests

import game "../src"
import "core:testing"

@(test)
item_pool_spawn_caps_only_normal_items :: proc(t: ^testing.T) {
	items_config := make(map[game.ItemKind]game.ItemConfig, context.allocator)
	map_insert(&items_config, game.ItemKind.Normal, game.ItemConfig{width = 20, height = 20})
	defer delete(items_config)

	rules := game.GameRules {
		item_normal_cap = 1,
		item_hard_cap   = 3,
	}
	item_catalog: game.ItemCatalog
	screen_x: f32 = 800

	item_pool := game.item_pool_init(
		context.allocator,
		hard_cap = rules.item_hard_cap,
		spawn_cooldown = 0,
		seed = 0,
	)
	defer delete(item_pool.items)

	// Normal item spawn should respects the active cap
	normal_spawned := game.item_pool_try_spawn(
		items_config,
		rules,
		item_catalog,
		&item_pool,
		game.ItemKind.Normal,
		game.ItemSpawnPolicy.Normal,
		screen_x,
	)

	testing.expect(t, normal_spawned)
	testing.expect_value(t, len(item_pool.items), 1)
	testing.expect_value(t, item_pool.normal_active, u8(1))

	// Further normal items should be rejected by the active cap
	second_normal_spawned := game.item_pool_try_spawn(
		items_config,
		rules,
		item_catalog,
		&item_pool,
		game.ItemKind.Normal,
		game.ItemSpawnPolicy.Normal,
		screen_x,
	)

	testing.expect(t, !second_normal_spawned)
	testing.expect_value(t, len(item_pool.items), 1)
	testing.expect_value(t, item_pool.normal_active, u8(1))

	// Special items should bypass the normal active cap
	bypass_spawned := game.item_pool_try_spawn(
		items_config,
		rules,
		item_catalog,
		&item_pool,
		game.ItemKind.Normal,
		game.ItemSpawnPolicy.BypassCap,
		screen_x,
	)

	testing.expect(t, bypass_spawned)
	testing.expect_value(t, len(item_pool.items), 2)
	testing.expect_value(t, item_pool.normal_active, u8(1))

	// Removing the bypass_cap (last) item should not touch the active cap
	bypass_item := game.item_pool_remove_at(&item_pool, 1)
	testing.expect_value(t, bypass_item.spawn_policy, game.ItemSpawnPolicy.BypassCap)
	testing.expect_value(t, item_pool.normal_active, u8(1))

	// Removing normal item should free up the active slot
	normal_item := game.item_pool_remove_at(&item_pool, 0)
	testing.expect_value(t, normal_item.spawn_policy, game.ItemSpawnPolicy.Normal)
	testing.expect_value(t, item_pool.normal_active, u8(0))
	testing.expect_value(t, len(item_pool.items), 0)
}

@(test)
normal_spawns_keep_their_timing_across_a_long_frame :: proc(t: ^testing.T) {
	config: game.GameConfig
	config.item_pool.good_to_bad_ratio = 1
	config.items = make(map[game.ItemKind]game.ItemConfig)
	defer delete(config.items)
	config.items[.Normal] = {
		weight = 1,
		effect = game.GoodItemCaught{},
	}
	catalog := game.item_catalog_build(config, nil)

	rules := game.GameRules {
		item_spawn_interval = 0.5,
		item_speed          = 100,
		item_normal_cap     = 4,
		item_hard_cap       = 4,
	}
	pool := game.item_pool_init(
		context.allocator,
		rules.item_hard_cap,
		rules.item_spawn_interval,
		seed = 0,
	)
	defer delete(pool.items)
	player := game.Player {
		x = -100,
	}

	// Items due at 0.5s and 1.0s have fallen for 0.75s and 0.25s
	game.item_pool_update(nil, rules, &player, catalog, &pool, {800, 600}, 1.25)
	if !testing.expect_value(t, len(pool.items), 2) do return
	testing.expect_value(t, pool.items[0].y, f32(75))
	testing.expect_value(t, pool.items[1].y, f32(25))

	game.item_pool_update(nil, rules, &player, catalog, &pool, {800, 600}, 0.25)
	testing.expect_value(t, len(pool.items), 3)
}
