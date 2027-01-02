class_name RunState
extends Resource

const DEFAULT_ACTIONS_PER_CYCLE: int = 10
const DEFAULT_NORMAL_BOSSES: int = 2

## Core run metadata & phase state.
var run_id: int = 0
var wave: int = 1
var phase: String = "Prep"
var defeated: bool = false
var next_wave_multiplier: float = 1.0
var active_choice_context: String = ""
var pending_reward_draft: bool = false

## Live references (transient; never treat as serialized save data).
var hero_scene: PackedScene = null
var active_crystal: Node = null

## Run pouches.
var ingredient_pouch: IngredientPouch = null
var apparatus_pouch: ApparatusPouch = null
var dish_pouch: DishPouch = null

## Trail & ambush pacing state.
var max_actions_per_cycle: int = DEFAULT_ACTIONS_PER_CYCLE
var actions_remaining: int = DEFAULT_ACTIONS_PER_CYCLE
var bosses_defeated: int = 0
var normal_bosses_required: int = DEFAULT_NORMAL_BOSSES
var trail_step: int = 0
var pending_boss_ambush: bool = false
var final_cycle_active: bool = false
var active_column_kind: int = 0
var trail_history: Array[Dictionary] = []

## Persisted tower inventory, HP/modifier cache, and out-of-combat board snapshots.
var tower_inventory: Array[TowerData] = []
var selected_tower_index: int = -1
var saved_tower_hp_by_id: Dictionary = {} # instance_id (int) -> float
var saved_tower_hp_by_key: Dictionary = {} # stable key (String) -> float
var saved_tower_modifiers_by_key: Dictionary = {} # stable key (String) -> Array[StatModifier]
var placed_tower_snapshots: Array[Dictionary] = [] # [{ "row": int, "data": TowerData, "hp": float, "modifiers": Array[StatModifier] }]
var hero_setup_cell: Vector2i = Vector2i(2, 2)

## Hero snapshot fields (persisted across phases; no live Hero node ref).
var hero_hp_snapshot: float = -1.0
var hero_resource_snapshot: float = -1.0
var hero_alive_snapshot: bool = true
var hero_passive_toggles: Dictionary = {} # skill_key (String) -> bool
## Skill IDs unlocked by spending Pure Water this run.
var unlocked_skill_ids: Dictionary = {}
## Successful dish applications keyed by DishApplicationRule.application_key.
var dish_application_counts: Dictionary = {}
var hero_modifiers_snapshot: Array[StatModifier] = []
var hero_special_effects_snapshot: Dictionary = {}
var hero_dish_upgrade_ids_snapshot: Dictionary = {}

func start_new_run(reset_pouches: bool = true) -> void:
	run_id += 1
	wave = 1
	phase = "Prep"
	defeated = false
	next_wave_multiplier = 1.0
	active_choice_context = ""
	pending_reward_draft = false
	active_crystal = null

	reset_trail_state()
	clear_tower_state()
	clear_hero_snapshot()
	unlocked_skill_ids.clear()
	dish_application_counts.clear()

	if reset_pouches:
		if ingredient_pouch != null and ingredient_pouch.has_method("clear"):
			ingredient_pouch.call("clear")
		if apparatus_pouch != null and apparatus_pouch.has_method("reset_charges"):
			apparatus_pouch.call("reset_charges")
		if dish_pouch != null and dish_pouch.has_method("clear"):
			dish_pouch.call("clear")

func ensure_pouches(
	ing: IngredientPouch = null,
	app: ApparatusPouch = null,
	dishes: DishPouch = null
) -> void:
	if ing != null:
		ingredient_pouch = ing
	elif ingredient_pouch == null:
		ingredient_pouch = IngredientPouch.new()

	if app != null:
		apparatus_pouch = app
	elif apparatus_pouch == null:
		apparatus_pouch = ApparatusPouch.new()

	if dishes != null:
		dish_pouch = dishes
	elif dish_pouch == null:
		dish_pouch = DishPouch.new()

func set_phase(next_phase: String, wave_num: int = -1) -> void:
	phase = next_phase
	if wave_num >= 0:
		wave = wave_num

func get_dish_application_count(application_key: StringName) -> int:
	return int(dish_application_counts.get(application_key, 0))

func record_dish_application(application_key: StringName) -> void:
	if application_key == &"":
		return
	dish_application_counts[application_key] = get_dish_application_count(application_key) + 1

func add_actions_per_cycle(amount: int) -> void:
	if amount <= 0:
		return
	max_actions_per_cycle += amount
	actions_remaining += amount

func latch_defeat(for_run_id: int = -1) -> bool:
	if for_run_id >= 0 and for_run_id != run_id:
		return false
	if defeated:
		return false
	defeated = true
	phase = "Defeat"
	return true

func is_crystal_current(crystal: Node, for_run_id: int = -1) -> bool:
	if defeated:
		return false
	if for_run_id >= 0 and for_run_id != run_id:
		return false
	return crystal != null and is_instance_valid(crystal) and crystal == active_crystal

func reset_trail_state(
	actions: int = DEFAULT_ACTIONS_PER_CYCLE,
	normal_bosses: int = DEFAULT_NORMAL_BOSSES
) -> void:
	max_actions_per_cycle = maxi(1, actions)
	normal_bosses_required = maxi(0, normal_bosses)
	actions_remaining = max_actions_per_cycle
	bosses_defeated = 0
	trail_step = 0
	pending_boss_ambush = false
	final_cycle_active = false
	active_column_kind = 0
	trail_history.clear()

func record_trail_history(step: int, kind: int, label: String) -> void:
	trail_history.append({
		"step": step,
		"kind": kind,
		"label": label,
	})

func get_trail_history() -> Array[Dictionary]:
	return trail_history.duplicate(true)

func clear_trail_history() -> void:
	trail_history.clear()

## Compatibility helpers expected by Board.
func save_tower_hp(instance_id: int, hp: float) -> void:
	saved_tower_hp_by_id[instance_id] = hp

func take_saved_tower_hp(instance_id: int) -> float:
	if not saved_tower_hp_by_id.has(instance_id):
		return -1.0
	var hp := float(saved_tower_hp_by_id[instance_id])
	saved_tower_hp_by_id.erase(instance_id)
	return hp

func clear_tower_state() -> void:
	tower_inventory.clear()
	selected_tower_index = -1
	saved_tower_hp_by_id.clear()
	saved_tower_hp_by_key.clear()
	saved_tower_modifiers_by_key.clear()
	placed_tower_snapshots.clear()

func clear_hero_snapshot() -> void:
	hero_hp_snapshot = -1.0
	hero_resource_snapshot = -1.0
	hero_alive_snapshot = true
	hero_passive_toggles.clear()
	hero_modifiers_snapshot.clear()
	hero_special_effects_snapshot.clear()
	hero_dish_upgrade_ids_snapshot.clear()

func capture_hero_snapshot(hero: Node) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	if "hp" in hero:
		hero_hp_snapshot = float(hero.get("hp"))
		hero_alive_snapshot = hero_hp_snapshot > 0.0
	if "resource" in hero:
		hero_resource_snapshot = float(hero.get("resource"))

	hero_modifiers_snapshot = _extract_unit_modifiers(hero)
	hero_special_effects_snapshot = _extract_dictionary_property(hero, &"active_special_effects")
	hero_dish_upgrade_ids_snapshot = _extract_dictionary_property(hero, &"applied_dish_upgrade_ids")

	hero_passive_toggles.clear()
	if "passive_skills" in hero and hero.passive_skills is Array:
		for skill in hero.passive_skills:
			if skill == null:
				continue
			var key := _skill_key(skill)
			var enabled := true
			if "enabled" in skill:
				enabled = bool(skill.get("enabled"))
			elif hero.has_method("is_passive_enabled"):
				enabled = bool(hero.call("is_passive_enabled", skill))
			hero_passive_toggles[key] = enabled

func restore_hero_snapshot(hero: Node) -> void:
	if hero == null or not is_instance_valid(hero):
		return

	var restored_hp := -1.0
	if hero_hp_snapshot >= 0.0 and "hp" in hero:
		var max_hp := float(hero.stats.max_hp) if ("stats" in hero and hero.stats != null and "max_hp" in hero.stats) else maxf(hero_hp_snapshot, 1.0)
		restored_hp = clampf(hero_hp_snapshot, 0.0, max_hp) if hero_alive_snapshot else 0.0
		hero.set("hp", restored_hp)
		if hero.has_signal(&"hp_changed"):
			hero.emit_signal(&"hp_changed", restored_hp, max_hp)

	if hero_resource_snapshot >= 0.0 and "resource" in hero:
		var max_res := float(hero.stats.max_resource) if ("stats" in hero and hero.stats != null and "max_resource" in hero.stats) else hero_resource_snapshot
		hero.set("resource", clampf(hero_resource_snapshot, 0.0, max_res))

	if not hero_modifiers_snapshot.is_empty():
		_restore_unit_modifiers(hero, hero_modifiers_snapshot, restored_hp)
	elif restored_hp >= 0.0 and hero.has_method("set_hp_value"):
		hero.call("set_hp_value", restored_hp, false)
	_restore_dictionary_property(hero, &"active_special_effects", hero_special_effects_snapshot)
	_restore_dictionary_property(hero, &"applied_dish_upgrade_ids", hero_dish_upgrade_ids_snapshot)

	if not hero_passive_toggles.is_empty() and "passive_skills" in hero and hero.passive_skills is Array:
		for skill in hero.passive_skills:
			if skill == null:
				continue
			var key := _skill_key(skill)
			if not hero_passive_toggles.has(key):
				continue
			var enabled := bool(hero_passive_toggles[key])
			if "enabled" in skill:
				skill.set("enabled", enabled)
			if hero.has_method("on_passive_toggled"):
				hero.call("on_passive_toggled", skill, enabled)

func capture_board_snapshot(board: Board, hero: Node = null) -> void:
	if board == null or not is_instance_valid(board):
		return

	tower_inventory.clear()
	for item in board.tower_inventory:
		if item != null:
			tower_inventory.append(item)

	selected_tower_index = board.selected_tower_index

	var cell := board.get_hero_cell(Board.LOCAL_PLAYER_ID)
	if board.is_valid_cell(cell):
		hero_setup_cell = cell

	placed_tower_snapshots.clear()
	saved_tower_hp_by_key.clear()
	saved_tower_modifiers_by_key.clear()
	for row in range(board.towers_by_row.size()):
		var tower_node := board.get_lane_tower(row)
		if tower_node == null:
			continue
		var data := tower_node.get_meta("tower_data", null) as TowerData
		if data == null and "tower_data" in tower_node:
			data = tower_node.get("tower_data") as TowerData
		if data == null:
			continue
		var hp_val := _extract_node_hp(board, tower_node)
		var mods := _extract_unit_modifiers(tower_node)
		var special_effects := _extract_dictionary_property(tower_node, &"active_special_effects")
		var dish_upgrade_ids := _extract_dictionary_property(tower_node, &"applied_dish_upgrade_ids")
		var key := _tower_key(data, row)
		placed_tower_snapshots.append({
			"row": row,
			"data": data,
			"hp": hp_val,
			"modifiers": mods,
			"special_effects": special_effects,
			"dish_upgrade_ids": dish_upgrade_ids,
		})
		if hp_val >= 0.0:
			saved_tower_hp_by_key[key] = hp_val
		if not mods.is_empty():
			saved_tower_modifiers_by_key[key] = _clone_modifiers(mods)

	if hero != null:
		capture_hero_snapshot(hero)

func restore_board_snapshot(board: Board, setup_controller: Node = null) -> Node:
	if board == null or not is_instance_valid(board):
		return null

	var prev_phase := board.phase
	var saved_inventory := tower_inventory.duplicate()
	var saved_selected := selected_tower_index

	board.set_phase(Board.Phase.SETUP)
	board.clear_run_towers()

	# Restore inventory once without emitting intermediate churn.
	board.tower_inventory.clear()
	for data in saved_inventory:
		if data != null:
			board.tower_inventory.append(data)

	# Restore placed towers per-row directly so duplicate TowerData assets never collide in HP/modifier caches.
	for entry in placed_tower_snapshots:
		if not (entry is Dictionary):
			continue
		var row := int(entry.get("row", -1))
		var data := entry.get("data", null) as TowerData
		if row < 0 or row >= board.rows or data == null:
			continue
		var key := _tower_key(data, row)
		var hp_val := float(entry.get("hp", saved_tower_hp_by_key.get(key, -1.0)))
		var mods: Array[StatModifier] = []
		var raw_mods: Variant = entry.get("modifiers", saved_tower_modifiers_by_key.get(key, []))
		if raw_mods is Array:
			for m in raw_mods:
				if m is StatModifier:
					mods.append((m as StatModifier).duplicate(true) as StatModifier)

		if board.has_method("_spawn_tower_at_row"):
			if bool(board.call("_spawn_tower_at_row", row, data, hp_val)):
				var placed := board.get_lane_tower(row)
				if placed != null:
					_apply_node_hp(placed, hp_val)
					if not mods.is_empty():
						_restore_unit_modifiers(placed, mods, hp_val)
					elif hp_val >= 0.0 and placed.has_method("set_hp_value"):
						placed.call("set_hp_value", hp_val, false)
					_restore_dictionary_property(placed, &"active_special_effects", entry.get("special_effects", {}))
					_restore_dictionary_property(placed, &"applied_dish_upgrade_ids", entry.get("dish_upgrade_ids", {}))

	board.normalize_tower_inventory()
	board.selected_tower_index = clampi(saved_selected, -1, board.tower_inventory.size() - 1) if not board.tower_inventory.is_empty() else -1
	board.tower_inventory_changed.emit(board.tower_inventory)

	var hero_node: Node = board.ensure_hero_spawned(Board.LOCAL_PLAYER_ID, hero_setup_cell)
	if hero_node != null:
		restore_hero_snapshot(hero_node)
		if setup_controller != null and setup_controller.has_method("sync_skills_from_hero"):
			setup_controller.call("sync_skills_from_hero", hero_node)

	board.set_phase(prev_phase)
	return hero_node

func _clone_modifiers(mods: Array[StatModifier]) -> Array[StatModifier]:
	var copies: Array[StatModifier] = []
	for mod in mods:
		if mod != null:
			copies.append(mod.duplicate(true) as StatModifier)
	return copies

func _extract_unit_modifiers(node: Node) -> Array[StatModifier]:
	var out: Array[StatModifier] = []
	if node == null or not is_instance_valid(node):
		return out
	if "active_modifiers" in node and node.active_modifiers is Array:
		for mod in node.active_modifiers:
			if mod is StatModifier:
				out.append((mod as StatModifier).duplicate(true) as StatModifier)
	return out

func _extract_dictionary_property(node: Node, property: StringName) -> Dictionary:
	if node == null or not is_instance_valid(node) or not (property in node):
		return {}
	var value: Variant = node.get(property)
	return value.duplicate(true) if value is Dictionary else {}

func _restore_dictionary_property(node: Node, property: StringName, value: Dictionary) -> void:
	if node == null or not is_instance_valid(node) or not (property in node):
		return
	node.set(property, value.duplicate(true))

func _restore_unit_modifiers(node: Node, mods: Array[StatModifier], target_hp: float = -1.0) -> void:
	if node == null or not is_instance_valid(node) or mods.is_empty():
		return
	if "active_modifiers" in node:
		var copies := _clone_modifiers(mods)
		var typed: Array[StatModifier] = []
		for mod in copies:
			typed.append(mod)
		node.set("active_modifiers", typed)
	if node.has_method("_recalculate_stats"):
		node.call("_recalculate_stats")
	if target_hp >= 0.0 and node.has_method("set_hp_value"):
		node.call("set_hp_value", target_hp, false)

func _extract_node_hp(board: Board, tower_node: Node2D) -> float:
	if board != null and board.has_method("_extract_tower_hp"):
		return float(board.call("_extract_tower_hp", tower_node))
	if "hp" in tower_node:
		return float(tower_node.get("hp"))
	if "current_hp" in tower_node:
		return float(tower_node.get("current_hp"))
	return -1.0

func _apply_node_hp(tower_node: Node2D, hp_val: float) -> void:
	if hp_val < 0.0 or tower_node == null or not is_instance_valid(tower_node):
		return
	if "hp" in tower_node:
		tower_node.set("hp", hp_val)
	elif "current_hp" in tower_node:
		tower_node.set("current_hp", hp_val)
	elif "stats" in tower_node and tower_node.stats != null and "hp" in tower_node.stats:
		tower_node.stats.hp = hp_val

func _tower_key(data: TowerData, row: int) -> String:
	if data.resource_path != "":
		return "%s:%d" % [data.resource_path, row]
	if "id" in data and str(data.id) != "":
		return "%s:%d" % [str(data.id), row]
	return "%s:%d" % [str(data.get_instance_id()), row]

func _skill_key(skill: Resource) -> String:
	if skill.resource_path != "":
		return skill.resource_path
	if "id" in skill and str(skill.id) != "":
		return str(skill.id)
	if "skill_name" in skill and str(skill.skill_name) != "":
		return str(skill.skill_name)
	return str(skill.get_instance_id())
