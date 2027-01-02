package game_tests

import game "../src"
import "core:testing"

@(test)
item_pool_bonus_spawns_respect_only_the_hard_cap :: proc(t: ^testing.T) {
	rules := game.GameRules {
		item_normal_cap = 1,
	}
	pool := game.item_pool_init(context.allocator, {}, 0, 0)
	defer delete(pool.items)

	kind := game.ItemKind.Normal
	normal := game.item_pool_try_spawn(&pool, rules, kind, .Normal, 800)
	if !testing.expect(t, normal) do return
	testing.expect(t, !game.item_pool_try_spawn(&pool, rules, kind, .Normal, 800))

	for _ in 1 ..< game.ITEM_POOL_HARD_CAP {
		bonus := game.item_pool_try_spawn(&pool, rules, kind, .BypassCap, 800)
		if !testing.expect(t, bonus) do return
	}
	testing.expect_value(t, pool.normal_active, u8(1))
	testing.expect(t, !game.item_pool_try_spawn(&pool, rules, kind, .BypassCap, 800))

	for len(pool.items) > 1 {
		bypass_item := game.item_pool_remove_at(&pool, 1)
		testing.expect_value(t, bypass_item.spawn_policy, game.ItemSpawnPolicy.BypassCap)
	}
	testing.expect_value(t, pool.normal_active, u8(1))

	normal_item := game.item_pool_remove_at(&pool, 0)
	testing.expect_value(t, normal_item.spawn_policy, game.ItemSpawnPolicy.Normal)
	testing.expect_value(t, pool.normal_active, u8(0))
	testing.expect_value(t, len(pool.items), 0)
}

@(test)
normal_spawns_keep_their_timing_across_a_long_frame :: proc(t: ^testing.T) {
	config := game.GameConfig {
		item_pool = {good_to_bad_ratio = 1},
	}
	config.items[.Normal] = {
		weight = 1,
		effect = game.GoodItemCaught{},
	}

	rules := game.GameRules {
		item_spawn_interval = 0.5,
		item_speed          = 100,
		item_normal_cap     = 4,
	}
	pool := game.item_pool_init(context.allocator, config, rules.item_spawn_interval, 0)
	defer delete(pool.items)
	player := game.Player {
		x = -100,
	}

	// Items due at 0.5s and 1.0s have fallen for 0.75s and 0.25s
	game.item_pool_update(&pool, rules, &player, {800, 600}, 1.25)
	if !testing.expect_value(t, len(pool.items), 2) do return
	testing.expect_value(t, pool.items[0].y, 75 - game.ITEM_DEFINITIONS[.Normal].height)
	testing.expect_value(t, pool.items[1].y, 25 - game.ITEM_DEFINITIONS[.Normal].height)

	game.item_pool_update(&pool, rules, &player, {800, 600}, 0.25)
	testing.expect_value(t, len(pool.items), 3)
}
