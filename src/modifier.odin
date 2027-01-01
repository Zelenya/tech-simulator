package game

import k2 "../karl2d"
import "base:runtime"
import "core:container/queue"
import "core:fmt"
import "core:math"
import "core:math/rand"

PET_PROJECT_CATCH_COUNT :: u32(4)
ASK_FOR_REFERRAL_WEIGHT_MULTIPLIER :: int(3)
FILE_UNEMPLOYMENT_LIVES_DELTA :: i8(1)

HIRING_FREEZE_SPEED_MULTIPLIER :: f32(0.7)
BURNOUT_SPEED_MULTIPLIER :: f32(1.35)
BURNOUT_SCORE_MULTIPLIER :: f32(1.55)

LEET_CODE_RATIO_MULTIPLIER :: f32(1.2)
LOWER_QUALITY_BAR_RATIO_MULTIPLIER :: f32(1.25)
LOWER_QUALITY_BAR_LIVES_DELTA :: i8(-1)
TIGHTEN_CV_RATIO_MULTIPLIER :: f32(0.5)
TIGHTEN_CV_SCORE_MULTIPLIER :: f32(4)
SPRAY_AND_PRAY_RATIO_MULTIPLIER :: f32(1.3)
SPRAY_AND_PRAY_SCORE_DIVISOR :: f32(2)

BLIND_APPLICATION_HIDDEN_RATIO :: f32(0.4)

GIVE_UP_TIMER :: f32(20)
GIVE_UP_ONE_HEART_TIMER :: f32(35)
CONTINUE_TIMER :: f32(20)

RECRUITER_SPAWN_TIMER :: f32(30)
RECRUITER_SPAWN_INTERVAL :: f32(1)

#assert(ASK_FOR_REFERRAL_WEIGHT_MULTIPLIER > 0)
#assert(LEET_CODE_RATIO_MULTIPLIER >= 0 && LOWER_QUALITY_BAR_RATIO_MULTIPLIER >= 0)
#assert(TIGHTEN_CV_RATIO_MULTIPLIER >= 0 && SPRAY_AND_PRAY_RATIO_MULTIPLIER >= 0)
#assert(SPRAY_AND_PRAY_SCORE_DIVISOR > 0)
#assert(GIVE_UP_TIMER > 0 && GIVE_UP_ONE_HEART_TIMER > 0 && CONTINUE_TIMER > 0)
#assert(RECRUITER_SPAWN_INTERVAL > 0)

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

modifier_system_update :: proc(modifiers: ^ModifierSystem, dt: f64) {
	i := 0
	for i < len(modifiers.runtime_states) {
		has_expired := false

		switch &state in &modifiers.runtime_states[i] {
		case PetProjectModifier:
		case GiveUpModifier:
			interval := modifier_give_up_interval(state)
			state.elapsed += dt
			if state.elapsed >= interval {
				loss := i8(min(state.elapsed / interval, f64(max(i8))))
				modifier_queue_live_change(modifiers, -loss)
				state.elapsed = math.mod(state.elapsed, interval)
			}
		case RecruiterSpamModifier:
			duration := f64(RECRUITER_SPAWN_TIMER)
			state.elapsed = min(state.elapsed + dt, duration)
			has_expired = state.elapsed >= duration

			interval := f64(RECRUITER_SPAWN_INTERVAL)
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
	modifiers: ^ModifierSystem,
	item_preference: Maybe(ItemKind),
	outcome: ItemOutcome,
) {
	for &modifier in modifiers.runtime_states {
		#partial switch &state in modifier {
		case PetProjectModifier:
			if outcome.kind == .CaughtGood {
				state.catches += 1

				if state.catches >= PET_PROJECT_CATCH_COUNT {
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
) -> (
	remaining, interval: f64,
	active: bool,
) {
	for modifier in modifiers.runtime_states {
		if state, ok := modifier.(GiveUpModifier); ok {
			interval = modifier_give_up_interval(state)
			return max(0, interval - state.elapsed), interval, true
		}
	}
	return 0, 0, false
}

modifier_give_up_interval :: proc(state: GiveUpModifier) -> f64 {
	return f64(GIVE_UP_ONE_HEART_TIMER if state.one_heart_start else GIVE_UP_TIMER)
}

modifier_apply_rules :: proc(rules: ^GameRules, modifier: ModifierKind) {
	// These have special handling so we can reuse a bit of that code
	preference, changes_preference := modifier_preference(modifier).?
	if changes_preference do rules.item_preference = preference

	#partial switch modifier {
	case .GiveConferenceTalk:
		rules.preferred_combo = 3
	case .HiringFreeze:
		rules.item_speed *= HIRING_FREEZE_SPEED_MULTIPLIER
		rules.item_normal_cap = u8(min(int(rules.item_normal_cap) + 1, int(rules.item_hard_cap)))

	case .Burnout:
		rules.item_speed *= BURNOUT_SPEED_MULTIPLIER
		rules.score_base *= BURNOUT_SCORE_MULTIPLIER
	case .LeetCodeGrind:
		rules.item_movement = .ErraticMotion
	case .TightenCV:
		rules.score_base *= TIGHTEN_CV_SCORE_MULTIPLIER
	case .SprayAndPray:
		rules.score_base /= SPRAY_AND_PRAY_SCORE_DIVISOR

	case .AutomatePipeline:
		rules.item_movement = .MixedSpeed
	case .BlindApplication:
		rules.item_hidden_until_screen_ratio = BLIND_APPLICATION_HIDDEN_RATIO
	case .ImposterSyndrome:
		rules.show_score = false
	case .GiveUp:
		rules.item_damage_immune = true
	case .AIMode:
		rules.final_mode = true
	}
}

modifier_preference :: proc(modifier: ModifierKind) -> Maybe(ItemKind) {
	#partial switch modifier {
	case .Prestige:
		return .Faang
	case .TechStack:
		return .FireStack
	case .Compensation:
		return .BigMoney
	case .RemoteWork:
		return .Remote
	}

	return nil
}

modifier_apply_catalog :: proc(
	preference: Maybe(ItemKind),
	catalog: ^ItemCatalog,
	modifier: ModifierKind,
) {
	#partial switch modifier {
	case .AskForReferral:
		// We update preferences on the prev. wave, player should always have one
		item_to_boost, has_preference := preference.?
		if has_preference {
			catalog.by_kind[item_to_boost].weight *= ASK_FOR_REFERRAL_WEIGHT_MULTIPLIER
		}

	case .LeetCodeGrind:
		catalog.good_to_bad_ratio *= LEET_CODE_RATIO_MULTIPLIER

	case .LowerQualityBar:
		catalog.good_to_bad_ratio *= LOWER_QUALITY_BAR_RATIO_MULTIPLIER

	case .TightenCV:
		catalog.good_to_bad_ratio *= TIGHTEN_CV_RATIO_MULTIPLIER

	case .SprayAndPray:
		catalog.good_to_bad_ratio *= SPRAY_AND_PRAY_RATIO_MULTIPLIER
	}
}

modifier_activate :: proc(
	modifiers: ^ModifierSystem,
	modifier: ModifierKind,
	lives: i8,
) {
	// Ongoing behavior
	modifier_runtime_init(modifiers, modifier, lives)
	// One-off effects
	#partial switch modifier {
	case .FileUnemployment:
		modifier_queue_live_change(modifiers, FILE_UNEMPLOYMENT_LIVES_DELTA)
	case .LowerQualityBar:
		modifier_queue_live_change(modifiers, LOWER_QUALITY_BAR_LIVES_DELTA)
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
	lives_after_lower_quality_bar := lives + LOWER_QUALITY_BAR_LIVES_DELTA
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
	modifier_activate(&session.modifiers, modifier, session.lives)

	preference, picked := modifier_preference(modifier).?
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

modifier_cards_load :: proc(allocator: runtime.Allocator) -> (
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
			PET_PROJECT_CATCH_COUNT,
		),
		.AskForReferral     = "Preferred jobs appear about 2.5x as often",
		.FileUnemployment   = "Gain an extra life",
		.GiveConferenceTalk = "Preferred jobs add +3 combo instead of +1",
		.HiringFreeze       = fmt.aprintf(
			"Jobs fall %s, but one more can be on screen at once",
			modifier_speed_change(HIRING_FREEZE_SPEED_MULTIPLIER),
		),
		.Burnout            = fmt.aprintf(
			"Earn %s points per catch, but jobs fall %s",
			modifier_percent_change(
				BURNOUT_SCORE_MULTIPLIER,
				"more",
				"fewer",
				"the same",
			),
			modifier_speed_change(BURNOUT_SPEED_MULTIPLIER),
		),
		.LeetCodeGrind      = fmt.aprintf(
			"Good jobs are %s likely, but all jobs zigzag as they fall",
			modifier_percent_change(LEET_CODE_RATIO_MULTIPLIER),
		),
		.LowerQualityBar    = fmt.aprintf(
			"Good jobs are %s likely, but you lose a life",
			modifier_percent_change(LOWER_QUALITY_BAR_RATIO_MULTIPLIER),
		),
		.TightenCV          = fmt.aprintf(
			"Earn %gx points per catch, but good jobs are %s likely",
			modifier_round_multiplier(TIGHTEN_CV_SCORE_MULTIPLIER),
			modifier_percent_change(TIGHTEN_CV_RATIO_MULTIPLIER),
		),
		.SprayAndPray       = fmt.aprintf(
			"Good jobs are %s likely, but you earn %gx points per catch",
			modifier_percent_change(SPRAY_AND_PRAY_RATIO_MULTIPLIER),
			modifier_round_multiplier(1 / SPRAY_AND_PRAY_SCORE_DIVISOR),
		),
		.AutomatePipeline   = "Jobs alternate between falling at 2x speed and freezing in place",
		.BlindApplication   = "All jobs look the same at first, they uncover partway down",
		.GiveUp             = fmt.aprintf(
			"No item damage. Lose a heart every %gs.",
			GIVE_UP_TIMER,
		),
		.RecruiterSpam      = fmt.aprintf(
			"For %g seconds, get a bunch of neutral useless emails",
			RECRUITER_SPAWN_TIMER,
		),
		.ImposterSyndrome   = "Hide your total score",
		.AIMode             = "Three agents help you catch good and bad jobs",
		.Continue           = fmt.aprintf(
			"Don't go agentic yet, but we'll ask again in %g seconds",
			CONTINUE_TIMER,
		),
	}
	cards.give_up_one_heart_description = fmt.aprintf(
		"No item damage. Your last heart runs out in %gs.",
		GIVE_UP_ONE_HEART_TIMER,
	)
	return cards, nil
}
