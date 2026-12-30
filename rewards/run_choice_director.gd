## Rolls, formats, and resolves between-wave [RunChoice] paths, dialogues, and fallback outcomes.
class_name RunChoiceDirector
extends Node

## Emitted when a resolved outcome requests a tower draft.
signal draft_requested()
## Emitted when a choice/dialogue flow completes with no deferred draft.
signal finished_flow()

## Candidate [RunChoice] templates sampled for post-wave path choices.
@export var choice_pool: Array[RunChoice] = []
## Number of path choices presented per wave transition.
@export var path_choice_count: int = 3
## Speaker prefix style forwarded to [member formatter].
@export var speaker_style: DialogueFormatter.SpeakerStyle = DialogueFormatter.SpeakerStyle.PREFIX
## Enables BBCode formatting on generated dialogue lines and tags.
@export var use_bbcode: bool = true

## Formatter used for token replacement, speaker lines, and option tags.
var formatter: DialogueFormatter = DialogueFormatter.new()

var _used_choice_ids: Dictionary = {} # StringName -> bool
var _pending_tower_draft_outcome: ChoiceOutcome = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _get_context: Callable = Callable()
var _apply_outcome_cb: Callable = Callable()
var _mark_used_cb: Callable = Callable()

## Binds run-context, outcome-application, and used-choice callbacks and seeds the RNG.
func setup(
	get_context: Callable,
	apply_outcome_cb: Callable,
	mark_used_cb: Callable = Callable()
) -> void:
	_get_context = get_context
	_apply_outcome_cb = apply_outcome_cb
	_mark_used_cb = mark_used_cb
	_rng.randomize()

	formatter.speaker_style = speaker_style
	formatter.use_bbcode = use_bbcode

## Clears per-run once-per-run choice tracking and any pending tower-draft outcome.
func reset_run_state() -> void:
	_used_choice_ids.clear()
	_pending_tower_draft_outcome = null

## Returns `true` if [param choice] is marked once-per-run and was already consumed.
func is_choice_already_used(choice: RunChoice) -> bool:
	return choice != null and choice.once_per_run and choice.id != &"" and bool(_used_choice_ids.get(choice.id, false))

## Records [param choice] as consumed for the current run when eligible.
func mark_choice_used(choice: RunChoice) -> void:
	if choice != null and choice.once_per_run and choice.id != &"":
		_used_choice_ids[choice.id] = true

## Builds a deduplicated, kind-varied list of formatted [RunChoice] entries for [param completed_wave].
func build_path_choices(completed_wave: int) -> Array[RunChoice]:
	var ctx: Dictionary = _get_context.call() if _get_context.is_valid() else {}
	var fresh_eligible: Array[RunChoice] = []
	var used_once_eligible: Array[RunChoice] = []

	for template in choice_pool:
		if template == null or not _is_choice_hard_eligible(template, ctx):
			continue
		if is_choice_already_used(template):
			used_once_eligible.append(template)
		else:
			fresh_eligible.append(template)

	var defaults: Array[RunChoice] = _default_choice_templates(ctx)
	var fallback_pool: Array[RunChoice] = []
	for template in defaults:
		if template != null and _is_choice_hard_eligible(template, ctx):
			fallback_pool.append(template)
	fallback_pool.append_array(used_once_eligible)

	if fresh_eligible.is_empty() and fallback_pool.is_empty():
		fallback_pool = defaults

	fresh_eligible.shuffle()
	fallback_pool.shuffle()

	var ordered: Array[RunChoice] = _order_by_unique_kind(fresh_eligible)
	var fallback_ordered: Array[RunChoice] = _order_by_unique_kind(fallback_pool)

	var out: Array[RunChoice] = []
	var seen_ids: Dictionary = {}

	for template in ordered:
		if out.size() >= path_choice_count:
			break
		_append_formatted_choice(out, seen_ids, template, completed_wave, ctx, false)

	for template in fallback_ordered:
		if out.size() >= path_choice_count:
			break
		_append_formatted_choice(out, seen_ids, template, completed_wave, ctx, false)

	for template in fallback_ordered:
		if out.size() >= path_choice_count:
			break
		_append_formatted_choice(out, seen_ids, template, completed_wave, ctx, true)

	return out

## Builds [DialogueStage] choice dictionaries for [param choice] with availability and tag metadata.
func build_stage_entries(choice: RunChoice) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if choice == null:
		return entries

	var ctx: Dictionary = _get_context.call() if _get_context.is_valid() else {}
	var full_ctx: Dictionary = ctx.duplicate()
	full_ctx["in_run"] = true

	for opt in choice.dialogue_options:
		if opt == null:
			continue
		var outcome: ChoiceOutcome = opt.to_outcome(choice) if opt.has_method("to_outcome") else choice.to_outcome()
		var avail: Dictionary = evaluate_outcome_availability(outcome, full_ctx)
		var allowed: bool = bool(avail.get("allowed", true))
		var reason: String = str(avail.get("reason", ""))
		var prompt_text: String = opt.label if opt.label != "" else str(opt)
		entries.append(formatter.build_choice_entry(opt, prompt_text, full_ctx, allowed, reason, false))

	return entries

## Opens [param choice] in [param rewards] when dialogue exists, or immediately emits its outcome.
func handle_choice_chosen(rewards: RewardController, choice: RunChoice) -> void:
	if choice == null:
		finished_flow.emit()
		return

	_pending_tower_draft_outcome = null
	var ctx: Dictionary = _get_context.call() if _get_context.is_valid() else {}
	var hero_alive: bool = bool(ctx.get("hero_alive", true))
	var reply_speaker: String = str(ctx.get("hero_name", ""))

	if rewards != null and rewards.has_method("open_choice_dialogue") and not choice.dialogue_lines.is_empty():
		if not choice.dialogue_options.is_empty() and rewards.has_method("open_choice_dialogue_with_options"):
			if rewards.has_method("set_option_context"):
				rewards.set_option_context({
					"hero_alive": hero_alive,
					"currency": int(ctx.get("currency", 0)),
					"inventory_full": bool(ctx.get("inventory_full", false)),
					"tower_count": int(ctx.get("tower_count", 0)),
				})
			if rewards.has_method("set_reply_speaker"):
				rewards.set_reply_speaker(reply_speaker)
			if rewards.has_method("set_hero_alive_for_options"):
				rewards.set_hero_alive_for_options(hero_alive)
			rewards.open_choice_dialogue_with_options(
				choice,
				func(opt: DialogueOption) -> void: on_dialogue_option_selected(choice, opt),
				func(finished_choice: RunChoice) -> void: on_dialogue_finished(finished_choice)
			)
			return

		rewards.open_choice_dialogue(choice, func(c: RunChoice) -> void:
			mark_choice_used(c)
			if _mark_used_cb.is_valid():
				_mark_used_cb.call(c)
			_emit_outcome(c.to_outcome(), true)
		)
		return

	mark_choice_used(choice)
	if _mark_used_cb.is_valid():
		_mark_used_cb.call(choice)
	_emit_outcome(choice.to_outcome(), true)

## Resolves [param option]'s outcome, deferring tower drafts until reply lines finish.
func on_dialogue_option_selected(parent_choice: RunChoice, option: DialogueOption) -> void:
	mark_choice_used(parent_choice)
	if _mark_used_cb.is_valid():
		_mark_used_cb.call(parent_choice)

	var outcome: ChoiceOutcome = option.to_outcome(parent_choice) if (option != null and option.has_method("to_outcome")) else parent_choice.to_outcome()
	var has_reply: bool = option != null and not option.reply_lines.is_empty()

	if has_reply and outcome != null and outcome.action == ChoiceOutcome.Action.TOWER_DRAFT:
		_pending_tower_draft_outcome = outcome
		return

	_emit_outcome(outcome, not has_reply)

## Flushes any deferred tower-draft outcome when dialogue ends, or emits [signal finished_flow].
func on_dialogue_finished(_finished_choice: RunChoice) -> void:
	if _pending_tower_draft_outcome != null:
		var draft_outcome: ChoiceOutcome = _pending_tower_draft_outcome
		_pending_tower_draft_outcome = null
		_emit_outcome(draft_outcome, true)
		return
	finished_flow.emit()

## Applies [param outcome] against the live board, hero, profile, and skill bar, returning summary flags.
func resolve_outcome_with_context(
	outcome: ChoiceOutcome,
	board: Board,
	hero: Hero,
	profile: RunProfile,
	skill_bar: SkillBar,
	notify: Callable
) -> Dictionary:
	var result: Dictionary = {
		"next_wave_multiplier_delta": 1.0,
		"is_elite_wave": false,
		"request_tower_draft": false,
		"profile_dirty": false,
	}
	if outcome == null:
		return result

	var hero_valid: bool = is_instance_valid(hero)

	match outcome.action:
		ChoiceOutcome.Action.REVIVE_HEAL:
			if hero_valid:
				if hero.is_downed and hero.has_method("revive"):
					hero.revive()
				if hero.stats != null:
					var healed_hp: float = minf(float(hero.stats.max_hp), hero.hp + float(hero.stats.max_hp) * outcome.hp_restore_ratio)
					hero.set_hp_value(healed_hp, false)
				if skill_bar != null:
					skill_bar.set_skills_enabled(not hero.is_downed)
		ChoiceOutcome.Action.ELITE_WAVE:
			result["is_elite_wave"] = true
			result["next_wave_multiplier_delta"] = outcome.next_wave_multiplier

	if hero_valid:
		var mods: Array[StatModifier] = outcome.all_modifiers()
		if mods.is_empty() and outcome.attack_bonus != 0.0:
			var fallback := StatModifier.new()
			fallback.stat_name = &"attack_damage"
			fallback.operation = StatModifier.Operation.MULTIPLY_PCT
			fallback.value = outcome.attack_bonus
			fallback.duration_waves = -1
			fallback.source_label = outcome.title_override if outcome.title_override != "" else "Shrine"
			mods.append(fallback)
		if not mods.is_empty() and hero.has_method("add_run_modifiers"):
			hero.add_run_modifiers(mods, true)

	if hero_valid and outcome.has_hp_cost() and not hero.is_downed:
		if hero.stats != null and hero.hp > 0.0:
			var target_hp: float = hero.hp - float(hero.stats.max_hp) * outcome.hp_cost_ratio
			hero.set_hp_value(target_hp, false)

	if outcome.lose_random_tower_count > 0:
		_lose_random_towers(board, outcome.lose_random_tower_count, outcome.allow_losing_last_tower, notify)

	if "currency_cost" in outcome and profile != null:
		var currency_cost := int(outcome.get("currency_cost"))
		if currency_cost > 0 and profile.spend_currency(currency_cost):
			result["profile_dirty"] = true

	if outcome.next_wave_multiplier > 1.0 and outcome.action != ChoiceOutcome.Action.ELITE_WAVE:
		result["next_wave_multiplier_delta"] = outcome.next_wave_multiplier

	if outcome.action == ChoiceOutcome.Action.TOWER_DRAFT:
		result["request_tower_draft"] = true
		draft_requested.emit()

	return result

## Evaluates whether [param outcome] can be afforded/executed under [param ctx].
static func evaluate_outcome_availability(outcome: ChoiceOutcome, ctx: Dictionary) -> Dictionary:
	var hero_alive: bool = bool(ctx.get("hero_alive", true))
	var currency: int = int(ctx.get("currency", 0))
	var inventory_full: bool = bool(ctx.get("inventory_full", false))

	if outcome == null:
		return {"allowed": true, "reason": ""}
	if outcome.has_hp_cost() and not hero_alive:
		return {"allowed": false, "reason": "Hero Downed"}
	if "currency_cost" in outcome:
		var currency_cost := int(outcome.get("currency_cost"))
		if currency_cost > 0 and currency < currency_cost:
			return {"allowed": false, "reason": "Need %d" % currency_cost}
	if outcome.action == ChoiceOutcome.Action.TOWER_DRAFT and inventory_full:
		return {"allowed": false, "reason": "Inventory Full"}
	return {"allowed": true, "reason": ""}

func _emit_outcome(outcome: ChoiceOutcome, close_on_finish: bool) -> void:
	if _apply_outcome_cb.is_valid():
		_apply_outcome_cb.call(outcome, close_on_finish)

func _is_choice_hard_eligible(template: RunChoice, ctx: Dictionary) -> bool:
	var inv_full: bool = bool(ctx.get("inventory_full", false))
	var needs_heal: bool = bool(ctx.get("hero_needs_heal", false))
	if template.kind == RunChoice.Kind.TOWER and inv_full:
		return false
	if template.kind == RunChoice.Kind.REVIVE_HEAL and not needs_heal:
		return false
	return true

func _order_by_unique_kind(pool: Array[RunChoice]) -> Array[RunChoice]:
	var unique_picks: Array[RunChoice] = []
	var leftovers: Array[RunChoice] = []
	var seen_kinds: Dictionary = {}

	for template in pool:
		if not seen_kinds.has(template.kind):
			seen_kinds[template.kind] = true
			unique_picks.append(template)
		else:
			leftovers.append(template)

	var ordered: Array[RunChoice] = []
	ordered.append_array(unique_picks)
	ordered.append_array(leftovers)
	return ordered

func _append_formatted_choice(
	out: Array[RunChoice],
	seen_ids: Dictionary,
	template: RunChoice,
	completed_wave: int,
	ctx: Dictionary,
	allow_duplicate_id: bool
) -> void:
	if template == null:
		return
	if not allow_duplicate_id and template.id != &"" and seen_ids.has(template.id):
		return
	if template.id != &"":
		seen_ids[template.id] = true

	var copy: RunChoice = template.duplicate(true) as RunChoice
	var token_ctx: Dictionary = ctx.duplicate()
	token_ctx["wave"] = completed_wave
	var speaker_name: String = str(copy.get("speaker")) if ("speaker" in copy) else ""
	copy.dialogue_lines = formatter.format_lines(copy.dialogue_lines, speaker_name, token_ctx)
	out.append(copy)

func _default_choice_templates(ctx: Dictionary) -> Array[RunChoice]:
	var inv_full: bool = bool(ctx.get("inventory_full", false))
	var out: Array[RunChoice] = []

	var tower_outcome := ChoiceOutcome.new()
	tower_outcome.action = ChoiceOutcome.Action.TOWER_DRAFT

	var tower_choice := RunChoice.new()
	tower_choice.kind = RunChoice.Kind.TOWER
	tower_choice.title = "Draft Tower"
	tower_choice.subtitle = "Full" if inv_full else "Scout the armory for a tower"
	tower_choice.speaker = "Quartermaster"
	tower_choice.dialogue_lines = PackedStringArray([
		"Wave {wave} is behind us. The supply crates are still intact.",
		"Pick a blueprint quickly—the next column is already forming up."
	])
	tower_choice.default_outcome = tower_outcome
	out.append(tower_choice)

	var camp_outcome := ChoiceOutcome.new()
	camp_outcome.action = ChoiceOutcome.Action.REVIVE_HEAL
	camp_outcome.revive_hero = true
	camp_outcome.hp_restore_ratio = 0.6

	var camp_choice := RunChoice.new()
	camp_choice.kind = RunChoice.Kind.REVIVE_HEAL
	camp_choice.title = "Campfire"
	camp_choice.subtitle = "Revive hero & restore 60% HP"
	camp_choice.speaker = "Hearthkeeper"
	camp_choice.dialogue_lines = PackedStringArray([
		"You bank the embers between the lanes and wash the ash from your armor.",
		"Even fallen blades can be tempered again if you stay to rest."
	])
	camp_choice.default_outcome = camp_outcome
	out.append(camp_choice)

	var whetstone_mod := StatModifier.new()
	whetstone_mod.stat_name = &"attack_damage"
	whetstone_mod.operation = StatModifier.Operation.MULTIPLY_PCT
	whetstone_mod.value = 0.15
	whetstone_mod.duration_waves = 2
	whetstone_mod.source_label = "Whetstone Shrine"

	var stat_outcome := ChoiceOutcome.new()
	stat_outcome.action = ChoiceOutcome.Action.HERO_STAT
	stat_outcome.attack_bonus = 0.15
	stat_outcome.modifiers = [whetstone_mod]

	var stat_choice := RunChoice.new()
	stat_choice.kind = RunChoice.Kind.HERO_STAT
	stat_choice.title = "Whetstone Shrine"
	stat_choice.subtitle = "+15% hero attack damage (2 waves)"
	stat_choice.speaker = "Stone Carving"
	stat_choice.dialogue_lines = PackedStringArray([
		"A faint hum runs up the monolith as your weapon catches the edge."
	])
	stat_choice.default_outcome = stat_outcome
	out.append(stat_choice)

	var edge_outcome := ChoiceOutcome.new()
	edge_outcome.action = ChoiceOutcome.Action.ELITE_WAVE
	edge_outcome.next_wave_multiplier = 1.35

	var edge_choice := RunChoice.new()
	edge_choice.kind = RunChoice.Kind.ELITE_WAVE
	edge_choice.title = "Risky Lane"
	edge_choice.subtitle = "Next wave 1.35x pressure"
	edge_choice.speaker = "Scout"
	edge_choice.dialogue_lines = PackedStringArray([
		"We spotted heavier vanguard banners on the ridge.",
		"Cut through their flank now if you want to break the line early."
	])
	edge_choice.default_outcome = edge_outcome
	out.append(edge_choice)

	return out

func _lose_random_towers(board: Board, count: int, allow_last: bool, notify: Callable) -> void:
	if board == null or count <= 0:
		return
	var inv: Array[TowerData] = board.tower_inventory
	if inv.is_empty():
		return

	var removed_names := PackedStringArray()
	for _i in range(count):
		if inv.is_empty():
			break
		if not allow_last and inv.size() <= 1:
			break

		var idx: int = _rng.randi_range(0, inv.size() - 1)
		var lost: TowerData = inv[idx]
		var lost_name: String = lost.display_name if (lost != null and lost.display_name != "") else "Tower"

		if board.has_method("remove_tower_at_inventory_index"):
			board.call("remove_tower_at_inventory_index", idx)
		else:
			inv.remove_at(idx)
			board.tower_inventory_changed.emit(inv)

		removed_names.append(lost_name)

	if not removed_names.is_empty() and notify.is_valid():
		notify.call("Lost tower: %s" % ", ".join(removed_names))
