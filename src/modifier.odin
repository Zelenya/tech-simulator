package game

import k2 "../karl2d"
import "base:runtime"
import "core:container/queue"
import "core:fmt"
import "core:math"
import "core:math/rand"

PetProjectModifier :: struct {
	catches: u32,
}

GiveUpModifier :: struct {
	elapsed:         f64,
	// Only the heart count at selection matters. Losing a heart never extends the next one.
	one_heart_start: bool,
}

RecruiterSpamModifier :: struct {
	elapsed: f64,
	spawned: int,
}

ModifierRuntime :: union {
	PetProjectModifier,
	GiveUpModifier,
	RecruiterSpamModifier,
}

SpawnItemAction :: struct {
	item_kind: Maybe(ItemKind),
}

ChangeLivesAction :: struct {
	delta: i8,
}

ModifierAction :: union {
	SpawnItemAction,
	ChangeLivesAction,
}

ModifierSystem :: struct {
	runtime_states:       [dynamic]ModifierRuntime,
	pending_actions:      queue.Queue(ModifierAction),
	pending_life_changes: int,
}

// TODO: Add a way to pre-select/debug the picks
modifier_system_init :: proc(allocator: runtime.Allocator, max_picks: int) -> ModifierSystem {
	pending_queue: queue.Queue(ModifierAction)
	queue.init(&pending_queue, capacity = 8, allocator = allocator)

	return ModifierSystem {
		runtime_states = make([dynamic]ModifierRuntime, 0, max_picks, allocator),
		pending_actions = pending_queue,
	}
}

modifier_system_update :: proc(
	modifier_config: ModifierEffectsConfig,
	modifiers: ^ModifierSystem,
	dt: f64,
) {
	i := 0
	for i < len(modifiers.runtime_states) {
		has_expired := false

		switch &state in &modifiers.runtime_states[i] {
		case PetProjectModifier:
		case GiveUpModifier:
			interval := modifier_give_up_interval(state, modifier_config)
			if interval <= 0 do break
			state.elapsed += dt
			if state.elapsed >= interval {
				loss := i8(min(state.elapsed / interval, f64(max(i8))))
				modifier_queue_live_change(modifiers, -loss)
				state.elapsed = math.mod(state.elapsed, interval)
			}
		case RecruiterSpamModifier:
			duration := f64(modifier_config.recruiter_spawn_timer)
			state.elapsed = min(state.elapsed + dt, duration)
			has_expired = state.elapsed >= duration

			interval := f64(modifier_config.recruiter_spawn_rate)
			if interval <= 0 do break
			due := int(state.elapsed / interval)
			for state.spawned < due {
				queue.push_back(&modifiers.pending_actions, SpawnItemAction{ItemKind.Neutral})
				state.spawned += 1
			}
		}

		if has_expired do unordered_remove(&modifiers.runtime_states, i)
		else do i += 1
	}
}

@(private = "file")
modifier_queue_live_change :: proc(modifiers: ^ModifierSystem, delta: i8) {
	queued, _ := queue.push_back(&modifiers.pending_actions, ChangeLivesAction{delta = delta})
	if queued do modifiers.pending_life_changes += 1
}

modifiers_on_item_outcome :: proc(
	modifier_config: ModifierEffectsConfig,
	modifiers: ^ModifierSystem,
	item_preference: Maybe(ItemKind),
	outcome: ItemOutcome,
) {
	for &modifier in modifiers.runtime_states {
		#partial switch &state in modifier {
		case PetProjectModifier:
			if outcome.kind == .CaughtGood {
				state.catches += 1

				if state.catches >= modifier_config.add_pet_project_catch_number {
					state.catches = 0
					queue.push_back(&modifiers.pending_actions, SpawnItemAction{item_preference})
				}
			}
		}
	}
}

// TODO: Split enum?
ModifierKind :: enum {
	// Preferences:
	Prestige,
	TechStack,
	Compensation,
	RemoteWork,
	// Good:
	AddPetProject,
	AskForReferral,
	HiringFreeze,
	FileUnemployment,
	GiveConferenceTalk,
	// Curses:
	Burnout,
	LeetCodeGrind,
	LowerQualityBar,
	TightenCV,
	SprayAndPray,
	// Wild:
	AutomatePipeline,
	BlindApplication,
	GiveUp,
	RecruiterSpam,
	ImposterSyndrome,
	// Final:
	AIMode,
	Continue,
}

modifier_give_up_clock :: proc(
	modifiers: ModifierSystem,
	effects: ModifierEffectsConfig,
) -> (
	remaining, interval: f64,
	active: bool,
) {
	for modifier in modifiers.runtime_states {
		if state, ok := modifier.(GiveUpModifier); ok {
			interval = modifier_give_up_interval(state, effects)
			return max(0, interval - state.elapsed), interval, interval > 0
		}
	}
	return 0, 0, false
}

modifier_give_up_interval :: proc(state: GiveUpModifier, effects: ModifierEffectsConfig) -> f64 {
	return f64(effects.give_up_one_heart_timer if state.one_heart_start else effects.give_up_timer)
}

modifier_apply_rules :: proc(config: GameConfig, rules: ^GameRules, modifier: ModifierKind) {
	effects := config.modifier_effects

	// These have special handling so we can reuse a bit of that code
	preference, changes_preference := modifier_preference(effects, modifier).?
	if changes_preference do rules.item_preference = preference

	#partial switch modifier {
	case .GiveConferenceTalk:
		rules.good_catch_margin +=
			config.player.width * effects.give_conference_talk_margin_multiplier
		rules.good_catch_magnet *= effects.give_conference_talk_magnet_multiplier
	case .HiringFreeze:
		rules.item_speed *= effects.hiring_freeze_item_speed_multiplier
		rules.item_normal_cap = u8(min(int(rules.item_normal_cap) + 1, int(rules.item_hard_cap)))

	case .Burnout:
		rules.item_speed *= effects.burnout_item_speed_multiplier
		rules.score_base *= effects.burnout_score_base_multiplier
	case .LeetCodeGrind:
		rules.item_movement = .ErraticMotion
	case .TightenCV:
		rules.score_base *= effects.tighten_cv_score_base_multiplier
	case .SprayAndPray:
		rules.score_base /= effects.spray_and_pray_score_base_divisor

	case .AutomatePipeline:
		rules.item_movement = .MixedSpeed
	case .BlindApplication:
		rules.item_hidden_until_screen_ratio = effects.blind_application_hidden_ratio
	case .ImposterSyndrome:
		rules.show_score = false
	case .GiveUp:
		rules.item_damage_immune = true
	case .AIMode:
		rules.final_mode = true
	}
}

modifier_preference :: proc(
	effects: ModifierEffectsConfig,
	modifier: ModifierKind,
) -> Maybe(ItemKind) {
	#partial switch modifier {
	case .Prestige:
		return effects.prestige_preference_item
	case .TechStack:
		return effects.tech_stack_preference_item
	case .Compensation:
		return effects.compensation_preference_item
	case .RemoteWork:
		return effects.remote_work_preference_item
	}

	return nil
}

modifier_apply_catalog :: proc(
	effects: ModifierEffectsConfig,
	preference: Maybe(ItemKind),
	catalog: ^ItemCatalog,
	modifier: ModifierKind,
) {
	#partial switch modifier {
	case .AskForReferral:
		// We update preferences on the prev. wave, player should always have one
		item_to_boost, has_preference := preference.?
		if has_preference {
			catalog.by_kind[item_to_boost].weight *= effects.ask_for_referral_weight_multiplier
		}

	case .LeetCodeGrind:
		catalog.good_to_bad_ratio *= effects.leet_code_ratio_multiplier

	case .LowerQualityBar:
		catalog.good_to_bad_ratio *= effects.lower_quality_bar_ratio_multiplier

	case .TightenCV:
		catalog.good_to_bad_ratio *= effects.tighten_cv_ratio_multiplier

	case .SprayAndPray:
		catalog.good_to_bad_ratio *= effects.spray_and_pray_ratio_multiplier
	}
}

modifier_activate :: proc(
	effects: ModifierEffectsConfig,
	modifiers: ^ModifierSystem,
	modifier: ModifierKind,
	lives: i8,
) {
	// Ongoing behavior
	modifier_runtime_init(modifiers, modifier, lives)
	// One-off effects
	#partial switch modifier {
	case .FileUnemployment:
		modifier_queue_live_change(modifiers, effects.file_unemployment_lives_delta)
	case .LowerQualityBar:
		modifier_queue_live_change(modifiers, effects.lower_quality_bar_lives_delta)
	}
}

// Ongoing behavior
modifier_runtime_init :: proc(modifiers: ^ModifierSystem, modifier: ModifierKind, lives: i8) {
	#partial switch modifier {
	case .AddPetProject:
		append(&modifiers.runtime_states, PetProjectModifier{catches = 0})
	case .GiveUp:
		append(&modifiers.runtime_states, GiveUpModifier{one_heart_start = lives == 1})
	case .RecruiterSpam:
		append(&modifiers.runtime_states, RecruiterSpamModifier{})
	}
}

modifiers_pick :: proc(config: GameConfig, wave: int, lives: i8) -> []ModifierKind {
	for_wave := config.waves[wave].modifiers
	options := make([dynamic]ModifierKind, 0, len(for_wave), context.temp_allocator)
	lives_after_lower_quality_bar := lives + config.modifier_effects.lower_quality_bar_lives_delta
	for kind in for_wave {
		// This is a special case: the modifier costs a life, but shouldn't take the last one
		if kind == .LowerQualityBar && lives_after_lower_quality_bar <= 0 do continue
		append(&options, kind)
	}
	if len(options) < 3 do return options[:]
	rand.shuffle(options[:])
	return options[:3]
}

wave_next :: proc(config: GameConfig, session: ^Session, modifier: ModifierKind) {
	session.wave_timer = 0
	// A deferral reopens the same picker without replaying any picks or effects.
	session.ai_deferred = modifier == .Continue
	if session.ai_deferred do return

	// Record selection, rebuild persistent rules and catalog, update current runtime state
	append(&session.modifier_picks, modifier)
	game_session_rebuild(config, session)
	modifier_activate(config.modifier_effects, &session.modifiers, modifier, session.lives)

	preference, picked := modifier_preference(config.modifier_effects, modifier).?
	if picked && session.item_catalog.good_items.weights[preference] > 0 {
		queue.push_back(&session.modifiers.pending_actions, SpawnItemAction{preference})
	}
}

ModifierCard :: struct {
	title, sprite: string,
}

MODIFIER_CARDS := [ModifierKind]ModifierCard {
	.Prestige           = {"Prefer Prestige", "item-good-faang"},
	.TechStack          = {"Prefer Interesting Tech", "item-good-stack"},
	.Compensation       = {"Prefer Compensation", "item-good-money"},
	.RemoteWork         = {"Prefer Remote", "item-good-remote"},
	.AddPetProject      = {"Add Pet Project", "effects-pet-project"},
	.AskForReferral     = {"Ask for Referrals", "effects-referral"},
	.HiringFreeze       = {"Hiring Freeze", "effects-freeze"},
	.FileUnemployment   = {"File Unemployment", "effects-unemployment"},
	.GiveConferenceTalk = {"Give Conference Talk", "effects-conference"},
	.Burnout            = {"Burnout", "effects-burnout"},
	.LeetCodeGrind      = {"LeetCode Grind", "effects-grind"},
	.LowerQualityBar    = {"Lower Quality Bar", "effects-lower-quality"},
	.TightenCV          = {"Tighten CV", "effects-tighter-cv"},
	.SprayAndPray       = {"Spray and Pray", "effects-pray-spray"},
	.AutomatePipeline   = {"Automate Pipeline", "effects-automation-pipeline"},
	.BlindApplication   = {"Blind Application", "effects-blind-application"},
	.GiveUp             = {"Give Up", "effects-farmer"},
	.RecruiterSpam      = {"Recruiter Spam", "effects-recruiter-spam"},
	.ImposterSyndrome   = {"Imposter Syndrome", "effects-imposter"},
	.AIMode             = {"AI Mode", "effects-ai-mode"},
	.Continue           = {"Not Yet", "effects-continue"},
}

ModifiersConfig :: struct {
	sprites:                       [ModifierKind]k2.Texture,
	descriptions:                  [ModifierKind]string,
	give_up_one_heart_description: string,
}

modifier_cards_load :: proc(
	allocator: runtime.Allocator,
	effects: ModifierEffectsConfig,
) -> (
	cards: ModifiersConfig,
	err: Maybe(string),
) {
	for card, kind in MODIFIER_CARDS {
		cards.sprites[kind] = load_card_sprite(card.sprite) or_return
	}

	context.allocator = allocator
	modifier_percent_change :: proc(
		multiplier: f32,
		up := "more",
		down := "less",
		same := "equally",
	) -> string {
		delta := math.round((multiplier - 1) * 100)
		if delta == 0 do return same
		return fmt.tprintf("%g%% %s", abs(delta), up if delta > 0 else down)
	}

	modifier_speed_change :: proc(multiplier: f32) -> string {
		return modifier_percent_change(multiplier, "faster", "slower", "at normal speed")
	}

	modifier_round_multiplier :: proc(multiplier: f32) -> f32 {
		return math.round(multiplier * 10) / 10
	}

	cards.descriptions = {
		.Prestige           = fmt.aprintf(
			"Jobs at big-name companies worth %dx points",
			PREFERRED_JOB_MULTIPLIER,
		),
		.TechStack          = fmt.aprintf(
			"Jobs with a hot tech stack worth %dx points",
			PREFERRED_JOB_MULTIPLIER,
		),
		.Compensation       = fmt.aprintf(
			"High-paying jobs worth %dx points",
			PREFERRED_JOB_MULTIPLIER,
		),
		.RemoteWork         = fmt.aprintf(
			"Remote jobs worth %dx points",
			PREFERRED_JOB_MULTIPLIER,
		),
		.AddPetProject      = fmt.aprintf(
			"Every %d good catches, spawn an extra preferred job",
			effects.add_pet_project_catch_number,
		),
		.AskForReferral     = "Preferred jobs appear about 2.5x as often",
		.FileUnemployment   = "Gain an extra life",
		.GiveConferenceTalk = "Good jobs about to miss you get one tug toward your paws",
		.HiringFreeze       = fmt.aprintf(
			"Jobs fall %s, but one more can be on screen at once",
			modifier_speed_change(effects.hiring_freeze_item_speed_multiplier),
		),
		.Burnout            = fmt.aprintf(
			"Earn %s points per catch, but jobs fall %s",
			modifier_percent_change(
				effects.burnout_score_base_multiplier,
				"more",
				"fewer",
				"the same",
			),
			modifier_speed_change(effects.burnout_item_speed_multiplier),
		),
		.LeetCodeGrind      = fmt.aprintf(
			"Good jobs are %s likely, but all jobs zigzag as they fall",
			modifier_percent_change(effects.leet_code_ratio_multiplier),
		),
		.LowerQualityBar    = fmt.aprintf(
			"Good jobs are %s likely, but you lose a life",
			modifier_percent_change(effects.lower_quality_bar_ratio_multiplier),
		),
		.TightenCV          = fmt.aprintf(
			"Earn %gx points per catch, but good jobs are %s likely",
			modifier_round_multiplier(effects.tighten_cv_score_base_multiplier),
			modifier_percent_change(effects.tighten_cv_ratio_multiplier),
		),
		.SprayAndPray       = fmt.aprintf(
			"Good jobs are %s likely, but you earn %gx points per catch",
			modifier_percent_change(effects.spray_and_pray_ratio_multiplier),
			modifier_round_multiplier(1 / effects.spray_and_pray_score_base_divisor),
		),
		.AutomatePipeline   = "Jobs fall fast at first, then slow down",
		.BlindApplication   = "All jobs look the same at first, they uncover partway down",
		.GiveUp             = fmt.aprintf(
			"No item damage. Lose a heart every %gs.",
			effects.give_up_timer,
		),
		.RecruiterSpam      = fmt.aprintf(
			"For %g seconds, get a bunch of neutral useless emails",
			effects.recruiter_spawn_timer,
		),
		.ImposterSyndrome   = "Hide your total score",
		.AIMode             = "Three agents help you catch good and bad jobs",
		.Continue           = fmt.aprintf(
			"Don't go agentic yet, but we'll ask again in %g seconds",
			effects.continue_timer,
		),
	}
	cards.give_up_one_heart_description = fmt.aprintf(
		"No item damage. Your last heart runs out in %gs.",
		effects.give_up_one_heart_timer,
	)
	return cards, nil
}
