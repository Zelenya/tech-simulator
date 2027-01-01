package game_tests

import game "../src"
import "core:testing"

@(test)
game_rules_rebuild_replays_rules_without_compounding :: proc(t: ^testing.T) {
	waves := [5]game.WaveConfig {
		{speed_multiplier = 1}, // Initial wave; not replayed
		{speed_multiplier = 2},
		{speed_multiplier = 3},
		{speed_multiplier = 1},
		{speed_multiplier = 1},
	}

	config: game.GameConfig
	config.waves = waves[:]
	config.item_pool.hard_cap = 8

	picks := [4]game.ModifierKind{.HiringFreeze, .Burnout, .LeetCodeGrind, .AutomatePipeline}

	first := game.game_rules_build(config, game.Difficulty.Easy, picks[:])

	easy := game.DIFFICULTIES[.Easy]
	expected_speed := easy.item_speed * 2 * game.HIRING_FREEZE_SPEED_MULTIPLIER
	expected_speed *= 3
	expected_speed *= game.BURNOUT_SPEED_MULTIPLIER
	testing.expect_value(t, first.item_speed, expected_speed)
	testing.expect_value(t, first.item_normal_cap, easy.max_active + 1)
	testing.expect_value(t, first.score_base, game.BURNOUT_SCORE_MULTIPLIER)
	testing.expect_value(t, first.item_movement, game.ItemMovement.MixedSpeed)

	// Rebuilding from the same inputs, is "idempotent" (doesn't compound effects)
	second := game.game_rules_build(config, game.Difficulty.Easy, picks[:])
	testing.expect_value(t, second, first)
}
