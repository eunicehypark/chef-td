## Coordinates between-wave event phases, unit freeze state, choice dialogues, reward/sacrifice drafts, and outcome grants.
class_name EventsController
extends Node

## Emitted when an event phase begins for [param completed_wave].
signal event_started(completed_wave: int)
## Emitted when an event phase finishes and transitions to [param next_wave].
signal event_completed(next_wave: int)
## Emitted when unit freeze state toggles for event presentation.
signal event_state_changed(active: bool)
## Emitted after a [ChoiceOutcome] has been applied.
signal outcome_applied(outcome: ChoiceOutcome)
## Emitted when a tower draft is awarded to the player.
signal tower_draft_awarded(tower_data: TowerData)

## Number of event choices rolled per event phase.
const EVENT_CHOICE_COUNT: int = 3

## Controller rendering path choices, drafts, and choice dialogues.
@export var reward_controller: RewardController
## Dialogue stage used when delegating dialogue flows.
@export var dialogue_stage: DialogueStage
## Weighted drop table used to roll [RunChoice] options.
@export var choice_drop_table: RunChoiceDropTable
## Optional themed content pool. Empty entries fall back to [member choice_drop_table].
@export var active_cycle: CycleData
var _run_state: RunState
var _board: Board
var _combat_controller: CombatController
var _drop_controller: DropController
var _dish_pouch: DishPouch
var _cooking_controller: CookingController
var _skill_bar: SkillBar
var _get_hero: Callable = Callable()
var _notify: Callable = Callable()

var _active: bool = false
var _completed_wave: int = 0
var _draft_queue: Array[Dictionary] = []
var _is_draining_draft_queue: bool = false

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _used_once_choice_ids: Dictionary = {}

## Seeds the RNG for event choice rolls.
func _ready() -> void:
	_rng.randomize()

## Assigns the [DropController] used to build drafts and grant outcome drops.
func set_drop_controller(dc: DropController) -> void:
	_drop_controller = dc

## Assigns the authoritative [DishPouch] used for recipe-unlock grants.
func set_dish_pouch(pouch: DishPouch) -> void:
	_dish_pouch = pouch

func set_cooking_controller(controller: CookingController) -> void:
	_cooking_controller = controller

## Binds run state, board, controllers, hero resolver, and HUD callbacks.
func bind(
	run_state: RunState,
	board: Board,
	combat_controller: CombatController,
	get_hero: Callable,
	notify: Callable = Callable(),
	skill_bar: SkillBar = null
) -> void:
	_run_state = run_state
	_board = board
	_combat_controller = combat_controller
	if _combat_controller != null and _drop_controller == null:
		var dc: Variant = _combat_controller.get("drop_controller")
		if dc is DropController:
			_drop_controller = dc as DropController
	_get_hero = get_hero
	_notify = notify
	_skill_bar = skill_bar

	if reward_controller != null:
		if dialogue_stage != null and reward_controller.dialogue_stage == null:
			reward_controller.set_dialogue_stage(dialogue_stage)
		if not reward_controller.reward_chosen.is_connected(_on_reward_tower_chosen):
			reward_controller.reward_chosen.connect(_on_reward_tower_chosen)
		if not reward_controller.choice_chosen.is_connected(_on_path_choice_chosen):
			reward_controller.choice_chosen.connect(_on_path_choice_chosen)
		if not reward_controller.panel_closed.is_connected(_on_reward_panel_closed):
			reward_controller.panel_closed.connect(_on_reward_panel_closed)

## Resets active event state, consumed once-per-run IDs, draft queues, and open UI.
func reset_run() -> void:
	_active = false
	_completed_wave = 0
	_used_once_choice_ids.clear()
	_clear_draft_queue()
	_set_units_frozen(false)
	if reward_controller != null:
		reward_controller.close_for_transition()
	elif dialogue_stage != null:
		dialogue_stage.close_stage()

## Starts the between-wave event phase and opens path choices.
func begin_event_phase(completed_wave: int, choices: Array[RunChoice] = []) -> void:
	if _active:
		return
	_active = true
	_completed_wave = completed_wave
	_clear_draft_queue()

	if _skill_bar != null:
		_skill_bar.cancel_targeting()
		_skill_bar.set_skills_enabled(false)

	if _run_state != null:
		_run_state.set_phase("Event", completed_wave)

	_set_units_frozen(true)
	event_started.emit(completed_wave)

	var pool: Array[RunChoice] = _select_event_choices(completed_wave, choices)
	if pool.is_empty() or reward_controller == null:
		finish_event_phase()
		return

	var ctx: Dictionary = _build_context()
	reward_controller.set_option_context(ctx)
	reward_controller.set_hero_alive_for_options(bool(ctx.get("hero_alive", true)))

	var inv_full: bool = bool(ctx.get("inventory_full", false))
	var cb: Callable = Callable(self, "_on_panel_closed_callback")
	reward_controller.open_path_choices("Choose a path (After Wave %d)." % completed_wave, pool, inv_full, cb)

## Ends the active event phase, unfreezes units, and transitions to the next prep wave.
func finish_event_phase() -> void:
	if not _active:
		return
	_active = false
	_clear_draft_queue()
	_set_units_frozen(false)
	var next_wave: int = _completed_wave + 1
	if _run_state != null:
		_run_state.set_phase("Prep", next_wave)
	event_completed.emit(next_wave)

## Maps [member _completed_wave] to an [enum Enemy.EnemyTier] for choice-table scaling.
func _resolve_wave_tier() -> Enemy.EnemyTier:
	if _completed_wave >= 10:
		return Enemy.EnemyTier.BOSS
	if _completed_wave >= 5:
		return Enemy.EnemyTier.ELITE
	return Enemy.EnemyTier.NORMAL

## Rolls event choices for [param completed_wave], ignoring [param _explicit_choices] when using the drop table.
func _select_event_choices(completed_wave: int, _explicit_choices: Array[RunChoice]) -> Array[RunChoice]:
	var _wave_hint: int = completed_wave
	if completed_wave == 0 and active_cycle != null and not active_cycle.opening_choices.is_empty():
		var opening: Array[RunChoice] = []
		for choice in active_cycle.opening_choices:
			if choice != null:
				opening.append(choice)
		if not opening.is_empty():
			return opening
	var table := choice_drop_table
	if active_cycle != null:
		var beat_kind := int(_run_state.active_column_kind) if _run_state != null else TrailController.ColumnKind.EVENT
		if beat_kind == TrailController.ColumnKind.REWARD and active_cycle.reward_choices != null:
			table = active_cycle.reward_choices
		elif active_cycle.event_choices != null:
			table = active_cycle.event_choices
	if table == null:
		return []
	var tier: Enemy.EnemyTier = _resolve_wave_tier()
	return table.roll_choices(EVENT_CHOICE_COUNT, _rng, _used_once_choice_ids, tier)

## Clears pending draft/sacrifice steps and resets the queue-drain flag.
func _clear_draft_queue() -> void:
	_draft_queue.clear()
	_is_draining_draft_queue = false

## Freezes or unfreezes all active units (and the resolved hero if missing from the group) and emits [signal event_state_changed].
func _set_units_frozen(frozen: bool) -> void:
	var seen: Dictionary = {}

	for node in get_tree().get_nodes_in_group(&"units"):
		var unit := node as Unit
		if unit == null or not is_instance_valid(unit) or unit.is_queued_for_deletion():
			continue
		seen[unit.get_instance_id()] = true
		unit.set_frozen(frozen)

	var hero: Unit = _resolve_hero_node() as Unit
	if hero != null and is_instance_valid(hero) and not hero.is_queued_for_deletion():
		if not seen.has(hero.get_instance_id()):
			hero.set_frozen(frozen)

	event_state_changed.emit(frozen)

## Builds a context dictionary describing hero liveness, tower counts, and inventory capacity for choice filtering.
func _build_context() -> Dictionary:
	var hero: Node = _resolve_hero_node()
	var hero_alive: bool = false
	if hero != null and is_instance_valid(hero) and not hero.is_queued_for_deletion():
		hero_alive = not bool(hero.get("is_downed")) if ("is_downed" in hero) else true

	var tower_count: int = 0
	var inv_full: bool = false
	if _board != null:
		tower_count = _board.tower_inventory.size()
		for t in _board.towers_by_row:
			if is_instance_valid(t) and not t.is_queued_for_deletion():
				tower_count += 1
		inv_full = _board.tower_inventory.size() >= Board.MAX_TOWER_INVENTORY

	return {
		"hero_alive": hero_alive,
		"tower_count": tower_count,
		"inventory_full": inv_full,
		"in_run": true,
	}

## Resolves the active hero node via [member _get_hero], or `null` if unavailable.
func _resolve_hero_node() -> Node:
	if not _get_hero.is_valid():
		return null
	var raw_hero: Variant = _get_hero.call()
	return raw_hero as Node if raw_hero is Node else null

## Resolves and caches the authoritative [DishPouch] from controller or run state fallbacks.
func _resolve_dish_pouch() -> DishPouch:
	if _dish_pouch != null:
		return _dish_pouch
	if _drop_controller != null and "dish_pouch" in _drop_controller:
		var raw_pouch: Variant = _drop_controller.get("dish_pouch")
		if raw_pouch is DishPouch:
			_dish_pouch = raw_pouch as DishPouch
			return _dish_pouch
	if _run_state != null and "dish_pouch" in _run_state:
		var raw_run_pouch: Variant = _run_state.get("dish_pouch")
		if raw_run_pouch is DishPouch:
			_dish_pouch = raw_run_pouch as DishPouch
			return _dish_pouch
	return null

## Opens the choice dialogue for [param choice] and records once-per-run consumption.
func _on_path_choice_chosen(choice: RunChoice) -> void:
	if choice == null or reward_controller == null:
		finish_event_phase()
		return
	if choice.once_per_run and choice.id != &"":
		_used_once_choice_ids[choice.id] = true
	reward_controller.open_choice_dialogue_with_options(
		choice,
		Callable(self, "_on_dialogue_option_selected").bind(choice),
		Callable(self, "_on_choice_dialogue_finished")
	)

## Resolves and applies the [ChoiceOutcome] for the selected [param opt] (or [param choice] fallback).
func _on_dialogue_option_selected(opt: DialogueOption, choice: RunChoice) -> void:
	var outcome: ChoiceOutcome = null
	if opt != null and opt.has_method("resolve_outcome"):
		outcome = opt.resolve_outcome(choice) as ChoiceOutcome
	if outcome == null and choice != null and choice.has_method("resolve_default_outcome"):
		outcome = choice.resolve_default_outcome() as ChoiceOutcome
	_apply_outcome(outcome)

## Drains any queued reward/sacrifice drafts after choice dialogue closes, or finishes the event phase.
func _on_choice_dialogue_finished(_choice: RunChoice) -> void:
	if _drain_draft_queue():
		return
	finish_event_phase()

## Builds and queues confirmation, table-roll, pool, and sacrifice draft steps for [param outcome].
func _enqueue_outcome_drafts(outcome: ChoiceOutcome) -> void:
	_draft_queue.clear()
	if outcome == null or reward_controller == null or not reward_controller.has_method("open_drop_draft"):
		return

	var tier: Enemy.EnemyTier = Enemy.EnemyTier.BOSS if outcome.action == ChoiceOutcome.Action.ELITE_WAVE else _resolve_wave_tier()
	var has_explicit_table_rolls: bool = (
		outcome.ingredient_table_rolls > 0
		or outcome.tower_table_rolls > 0
		or outcome.dish_table_rolls > 0
	)

	# 0. Guaranteed grants confirmation draft (instead of auto-granting)
	if _drop_controller != null and _drop_controller.has_method("build_outcome_guaranteed_entries"):
		var raw_guaranteed: Variant = _drop_controller.call("build_outcome_guaranteed_entries", outcome)
		var guaranteed_entries: Array[Dictionary] = []
		if raw_guaranteed is Array:
			for item in raw_guaranteed:
				if item is Dictionary:
					guaranteed_entries.append(item as Dictionary)
		if not guaranteed_entries.is_empty():
			var confirm_title := outcome.title_override if outcome.title_override != "" else "Claim Reward"
			_draft_queue.append({
				"kind": "confirm_grants_step",
				"title": confirm_title,
				"entries": guaranteed_entries,
				"remaining": 1,
				"mandatory": _has_claimable_entry(guaranteed_entries),
			})

	# 1. Explicit drop-table draft rolls (tower / recipe / ingredient tables)
	if _drop_controller != null and _drop_controller.has_method("roll_outcome_table_drafts"):
		var table_entries: Array[Dictionary] = _drop_controller.roll_outcome_table_drafts(outcome, tier)
		if not table_entries.is_empty():
			var table_title := outcome.title_override if outcome.title_override != "" else "Event Rewards"
			_draft_queue.append({
				"kind": "reward_step",
				"title": table_title,
				"entries": table_entries,
				"remaining": 1,
				"mandatory": false,
			})

	# 2. Generic drop_rolls pool (gated so it doesn't double-queue behind explicit table rolls)
	if not has_explicit_table_rolls and outcome.drop_rolls > 0 and _drop_controller != null and _drop_controller.has_method("build_draft_pool"):
		var count := maxi(3, outcome.drop_rolls * 2)
		var raw_pool: Variant = _drop_controller.call("build_draft_pool", count, tier, [], true)
		var drop_pool: Array[Dictionary] = []
		if raw_pool is Array:
			for item in raw_pool:
				if item is Dictionary:
					drop_pool.append(item as Dictionary)
		if not drop_pool.is_empty():
			_draft_queue.append({
				"kind": "reward_step",
				"title": "Choose Your Reward",
				"entries": drop_pool,
				"remaining": 1,
				"mandatory": false,
			})

	# 3. Player-chosen tower sacrifice
	if outcome.sacrifice_tower_count > 0 and _board != null:
		var tower_sac_entries := _build_owned_tower_sacrifice_entries(outcome.sacrifice_allow_last_tower)
		if not tower_sac_entries.is_empty():
			_draft_queue.append({
				"kind": "sacrifice_tower_step",
				"title": "Sacrifice a Tower",
				"entries": tower_sac_entries,
				"remaining": outcome.sacrifice_tower_count,
				"allow_last": outcome.sacrifice_allow_last_tower,
				"mandatory": true,
			})

	# 4. Player-chosen ingredient sacrifice
	if outcome.sacrifice_ingredient_count > 0 and _drop_controller != null:
		var qty := maxi(1, outcome.sacrifice_ingredient_qty)
		var ing_sac_entries := _build_ingredient_sacrifice_entries(qty)
		if not ing_sac_entries.is_empty():
			_draft_queue.append({
				"kind": "sacrifice_ingredient_step",
				"title": "Sacrifice Ingredients",
				"entries": ing_sac_entries,
				"remaining": outcome.sacrifice_ingredient_count,
				"qty": qty,
				"mandatory": true,
			})

## Returns `true` if [param entries] contains at least one entry that can currently be claimed.
func _has_claimable_entry(entries: Array[Dictionary]) -> bool:
	var inv_full := _board != null and _board.tower_inventory.size() >= Board.MAX_TOWER_INVENTORY
	for entry in entries:
		if str(entry.get("kind", "")) != "tower":
			return true
		if not inv_full:
			return true
	return false

## Pops and presents the next queued draft or sacrifice step; returns `true` if a draft UI was opened.
func _drain_draft_queue() -> bool:
	if _draft_queue.is_empty():
		_is_draining_draft_queue = false
		return false
	if reward_controller == null or not reward_controller.has_method("open_drop_draft"):
		_clear_draft_queue()
		return false

	_is_draining_draft_queue = true
	var step: Dictionary = _draft_queue.pop_front()
	var step_kind := str(step.get("kind", "reward_step"))
	var title := str(step.get("title", "Choose Your Reward"))
	var mandatory := bool(step.get("mandatory", false))

	var entries: Array[Dictionary] = []
	if step_kind == "sacrifice_tower_step":
		entries = _build_owned_tower_sacrifice_entries(bool(step.get("allow_last", false)))
	elif step_kind == "sacrifice_ingredient_step":
		entries = _build_ingredient_sacrifice_entries(maxi(1, int(step.get("qty", 1))))
	else:
		var raw_entries: Variant = step.get("entries", [])
		if raw_entries is Array:
			for item in raw_entries:
				if item is Dictionary:
					entries.append(item as Dictionary)

	if entries.is_empty():
		return _drain_draft_queue()

	reward_controller.open_drop_draft(
		title,
		entries,
		func(entry: Dictionary) -> void:
			var kind := str(entry.get("kind", ""))
			match kind:
				"sacrifice_tower":
					_apply_tower_sacrifice(entry)
				"sacrifice_ingredient":
					_apply_ingredient_sacrifice(entry)
				_:
					if _drop_controller != null:
						_drop_controller.apply_draft_entry(entry)
					if kind == "tower":
						var payload: Variant = entry.get("payload")
						if payload is TowerData:
							tower_draft_awarded.emit(payload as TowerData)

			var remaining := int(step.get("remaining", 1)) - 1
			if remaining > 0:
				step["remaining"] = remaining
				_draft_queue.push_front(step)

			if not _drain_draft_queue():
				finish_event_phase(),
		func() -> void:
			if mandatory and int(step.get("remaining", 1)) > 0:
				if step_kind == "sacrifice_tower_step":
					var allow_last := bool(step.get("allow_last", false))
					if _count_owned_towers() > (0 if allow_last else 1):
						_remove_random_towers(1, allow_last)
						var remaining := int(step.get("remaining", 1)) - 1
						if remaining > 0:
							step["remaining"] = remaining
							_draft_queue.push_front(step)
				else:
					_draft_queue.push_front(step)
			if not _drain_draft_queue():
				_on_panel_closed_callback()
	)
	return true

## Counts total towers across board inventory and placed lane rows.
func _count_owned_towers() -> int:
	if _board == null:
		return 0
	var total: int = _board.tower_inventory.size()
	for t in _board.towers_by_row:
		if is_instance_valid(t) and not t.is_queued_for_deletion():
			total += 1
	return total

## Builds draft entries for owned bag and lane towers eligible for sacrifice.
func _build_owned_tower_sacrifice_entries(allow_last: bool) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if _board == null:
		return entries

	var total := _count_owned_towers()
	if not allow_last and total <= 1:
		return entries

	for i in range(_board.tower_inventory.size()):
		var tower := _board.tower_inventory[i] as TowerData
		if tower == null:
			continue
		var label := tower.display_name if ("display_name" in tower and tower.display_name != "") else tower.resource_name
		entries.append({
			"kind": "sacrifice_tower",
			"source": "inventory",
			"index": i,
			"payload": tower,
			"label": "Sacrifice: %s (Bag)" % label,
			"icon": tower.icon if "icon" in tower else null,
		})

	for r in range(_board.towers_by_row.size()):
		var node := _board.towers_by_row[r] as Node2D
		if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		var tower_data: TowerData = node.get("tower_data") if ("tower_data" in node) else null
		var label := "Lane %d Tower" % (r + 1)
		var icon: Texture2D = null
		if tower_data != null:
			label = "Sacrifice: %s (Lane %d)" % [
				tower_data.display_name if ("display_name" in tower_data and tower_data.display_name != "") else tower_data.resource_name,
				r + 1,
			]
			icon = tower_data.icon if "icon" in tower_data else null
		entries.append({
			"kind": "sacrifice_tower",
			"source": "lane",
			"row": r,
			"payload": tower_data,
			"label": label,
			"icon": icon,
		})

	return entries

## Removes the tower referenced by [param entry] from inventory or its placed lane row.
func _apply_tower_sacrifice(entry: Dictionary) -> void:
	if _board == null:
		return
	var source := str(entry.get("source", ""))
	if source == "inventory":
		var idx := int(entry.get("index", -1))
		if idx >= 0 and idx < _board.tower_inventory.size():
			_board.tower_inventory.remove_at(idx)
	elif source == "lane":
		var row := int(entry.get("row", -1))
		if row >= 0 and row < _board.towers_by_row.size():
			var node := _board.towers_by_row[row] as Node2D
			if node != null and is_instance_valid(node):
				node.queue_free()
			_board.towers_by_row[row] = null
			if "selected_lane_row" in _board and _board.selected_lane_row == row:
				_board.selected_lane_row = -1
	if _notify.is_valid():
		_notify.call("Sacrificed %s" % str(entry.get("label", "tower")))

## Builds draft entries for ingredients in the pouch that meet the required sacrifice [param qty].
func _build_ingredient_sacrifice_entries(qty: int) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if _drop_controller == null or _drop_controller.ingredient_pouch == null:
		return entries

	var pouch := _drop_controller.ingredient_pouch
	for item_entry in pouch.entries():
		var count := int(item_entry.get("count", 0))
		if count < qty:
			continue
		var key: Variant = item_entry.get("key")
		var ing := item_entry.get("item") as IngredientData
		var label := ing.display_name if (ing != null and "display_name" in ing and ing.display_name != "") else str(key)
		entries.append({
			"kind": "sacrifice_ingredient",
			"key": key,
			"payload": ing,
			"qty": qty,
			"label": "Sacrifice %dx %s (%d)" % [qty, label, count],
			"icon": ing.icon if (ing != null and "icon" in ing) else null,
		})

	return entries

## Consumes the ingredient quantity specified by [param entry] from the ingredient pouch.
func _apply_ingredient_sacrifice(entry: Dictionary) -> void:
	if _drop_controller == null or _drop_controller.ingredient_pouch == null:
		return
	var pouch := _drop_controller.ingredient_pouch
	var qty := maxi(1, int(entry.get("qty", 1)))
	var ing := entry.get("payload") as IngredientData
	if ing == null:
		var key: Variant = entry.get("key")
		if key != null and pouch.catalog.has(key):
			ing = pouch.catalog.get(key) as IngredientData
	if ing == null:
		return
	if pouch.consume_item(ing, qty) and _notify.is_valid():
		_notify.call("Sacrificed %s" % str(entry.get("label", "ingredient")))

## Applies wave multipliers, tower losses, hero revive/heal/costs, modifiers, drafts, and direct grants for [param outcome].
func _apply_outcome(outcome: ChoiceOutcome) -> void:
	if outcome == null:
		return

	if outcome.next_wave_multiplier > 1.0:
		if _run_state != null:
			_run_state.next_wave_multiplier = outcome.next_wave_multiplier
		if _combat_controller != null:
			_combat_controller.set_next_wave_multiplier(outcome.next_wave_multiplier)

	if outcome.lose_random_tower_count > 0 and _board != null:
		_remove_random_towers(outcome.lose_random_tower_count, outcome.allow_losing_last_tower)

	var hero: Node = _resolve_hero_node()
	if hero != null and is_instance_valid(hero):
		var should_revive := outcome.revive_hero or outcome.action == ChoiceOutcome.Action.REVIVE_HEAL
		if should_revive:
			if hero.has_method("revive_and_heal"):
				hero.call("revive_and_heal", outcome.hp_restore_ratio)
			else:
				if hero.has_method("revive"):
					hero.call("revive")
				if outcome.hp_restore_ratio > 0.0 and "stats" in hero and hero.stats != null and hero.has_method("heal"):
					hero.call("heal", float(hero.stats.max_hp) * outcome.hp_restore_ratio)
		else:
			if outcome.hp_restore_ratio > 0.0 and "stats" in hero and hero.stats != null and hero.has_method("heal"):
				hero.call("heal", float(hero.stats.max_hp) * outcome.hp_restore_ratio)
			if outcome.has_hp_cost():
				if hero.has_method("apply_hp_ratio_cost"):
					hero.call("apply_hp_ratio_cost", outcome.hp_cost_ratio)
				elif "hp" in hero and hero.has_method("set_hp_value"):
					var cost: float = float(hero.hp) * outcome.hp_cost_ratio
					hero.call("set_hp_value", maxf(1.0, float(hero.hp) - cost), false)

		_apply_resource_ratios(hero, outcome)
		_apply_attack_range_delta(hero, outcome)

		var mods: Array[StatModifier] = outcome.all_modifiers()
		if not mods.is_empty():
			if hero.has_method("apply_stat_modifiers"):
				hero.call("apply_stat_modifiers", mods)
			elif hero.has_method("add_run_modifiers"):
				hero.call("add_run_modifiers", mods, true)

	_enqueue_outcome_drafts(outcome)

	# Only auto-grant directly when no confirmation draft step was queued (e.g., no reward_controller / open_drop_draft).
	var has_confirm_step := false
	for step in _draft_queue:
		if str(step.get("kind", "")) == "confirm_grants_step":
			has_confirm_step = true
			break
	if not has_confirm_step:
		if _drop_controller != null:
			_drop_controller.grant_choice_drops(outcome, "Event")
		_grant_outcome_recipe_unlocks(outcome)

	outcome_applied.emit(outcome)

## Unlocks guaranteed recipes from [param outcome] into the resolved [DishPouch] and notifies the player.
func _grant_outcome_recipe_unlocks(outcome: ChoiceOutcome) -> void:
	if outcome == null or outcome.recipe_unlocks.is_empty():
		return
	if _cooking_controller != null:
		for dish in outcome.recipe_unlocks:
			_cooking_controller.grant_recipe_unlock(dish, true, &"event")
		return
	var pouch: DishPouch = _resolve_dish_pouch()
	if pouch == null:
		return

	var newly_unlocked: Array[String] = []
	for dish in outcome.recipe_unlocks:
		if dish == null:
			continue
		if pouch.add_dish(dish):
			var label := dish.display_name if ("display_name" in dish and dish.display_name != "") else dish.resource_name
			newly_unlocked.append(label if label != "" else "Recipe")

	if not newly_unlocked.is_empty() and _notify.is_valid():
		_notify.call("Unlocked recipe: %s" % ", ".join(newly_unlocked))

## Applies resource restore and cost ratios from [param outcome] to [param hero].
func _apply_resource_ratios(hero: Node, outcome: ChoiceOutcome) -> void:
	if outcome.resource_restore_ratio > 0.0:
		if hero.has_method("restore_resource_ratio"):
			hero.call("restore_resource_ratio", outcome.resource_restore_ratio)
		elif hero.has_method("add_resource_ratio"):
			hero.call("add_resource_ratio", outcome.resource_restore_ratio)
		elif "resource" in hero and "max_resource" in hero and float(hero.max_resource) > 0.0:
			var next_res := minf(
				float(hero.max_resource),
				float(hero.resource) + float(hero.max_resource) * outcome.resource_restore_ratio
			)
			if hero.has_method("set_resource"):
				hero.call("set_resource", next_res)
			else:
				hero.set("resource", next_res)

	if outcome.has_resource_cost():
		if hero.has_method("apply_resource_ratio_cost"):
			hero.call("apply_resource_ratio_cost", outcome.resource_cost_ratio)
		elif "resource" in hero:
			var current := float(hero.resource)
			var cost := current * outcome.resource_cost_ratio
			var next_res := maxf(0.0, current - cost)
			if hero.has_method("set_resource"):
				hero.call("set_resource", next_res)
			else:
				hero.set("resource", next_res)

## Resolves a positive board span used to clamp hero attack-range adjustments.
func _resolve_board_length() -> float:
	if _board == null:
		return 1.0
	for prop in ["columns", "lane_length", "grid_width", "board_length", "col_count"]:
		if prop in _board:
			var val := float(_board.get(prop))
			if val >= 1.0:
				return val
	if "towers_by_row" in _board and _board.towers_by_row.size() >= 1:
		return float(_board.towers_by_row.size())
	return 1.0

## Applies clamped attack-range deltas from [param outcome] to [param hero].
func _apply_attack_range_delta(hero: Node, outcome: ChoiceOutcome) -> void:
	var delta := outcome.attack_range_increase - outcome.attack_range_decrease
	if is_zero_approx(delta):
		return

	var min_range := 1.0
	var max_range := maxf(min_range, _resolve_board_length())

	if hero.has_method("get_attack_range") and hero.has_method("set_attack_range"):
		var current := float(hero.call("get_attack_range"))
		var clamped := clampf(current + delta, min_range, max_range)
		hero.call("set_attack_range", clamped)
		return

	for prop in ["attack_range", "range_tiles", "attack_range_tiles"]:
		if prop in hero:
			var current := float(hero.get(prop))
			var clamped := clampf(current + delta, min_range, max_range)
			hero.set(prop, clamped)
			return

## Frees up to [param count] randomly chosen placed towers, optionally preserving the last tower.
func _remove_random_towers(count: int, allow_last: bool) -> void:
	if _board == null:
		return
	var rows_with_towers: Array[int] = []
	for r in range(_board.towers_by_row.size()):
		var t: Node2D = _board.get_lane_tower(r) if _board.has_method("get_lane_tower") else _board.towers_by_row[r]
		if t != null and is_instance_valid(t) and not t.is_queued_for_deletion():
			rows_with_towers.append(r)
	rows_with_towers.shuffle()

	var removed: int = 0
	for r in rows_with_towers:
		if removed >= count:
			break
		if not allow_last and (rows_with_towers.size() - removed) <= 1:
			break
		var t: Node2D = _board.towers_by_row[r]
		if t != null and is_instance_valid(t):
			t.queue_free()
			_board.towers_by_row[r] = null
			removed += 1

## Adds a chosen draft tower to board inventory and finishes the event phase when not draining a queue.
func _on_reward_tower_chosen(data: TowerData) -> void:
	if _is_draining_draft_queue:
		return
	if data != null and _board != null:
		_board.add_tower_to_inventory(data)
		tower_draft_awarded.emit(data)
	finish_event_phase()

## Callback finishing the event phase when a panel closes outside an active draft queue.
func _on_panel_closed_callback() -> void:
	if _is_draining_draft_queue:
		return
	if _active:
		finish_event_phase()

## Finishes the event phase when the reward controller closes outside an active draft queue.
func _on_reward_panel_closed() -> void:
	if _is_draining_draft_queue:
		return
	if _active:
		finish_event_phase()
