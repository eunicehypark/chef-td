## Coordinates combat phases, wave spawner hooks, crystal defeat freezing, hero skills, and drop registration.
class_name CombatController
extends Node

signal wave_started(wave_number: int)
signal wave_cleared(completed_wave: int)
signal enemy_spawned(enemy: Enemy)
signal active_skill_cast(slot: int, skill: SkillData, target_cell: Vector2i)
signal defeat_triggered()
signal retry_requested()

@export var wave_spawner: WaveSpawner
@export var defeat_layer: CanvasLayer
@export var retry_button: BaseButton

var drop_controller: DropController

var _board: Board
var _skill_bar: SkillBar
var _run_state: RunState
var _active_crystal: Node
var _get_hero: Callable = Callable()

var _frozen_for_defeat: bool = false
var _saved_process_modes: Dictionary = {} # instance_id -> { "node": Node, "mode": int }

func set_drop_controller(dc: DropController) -> void:
	drop_controller = dc

func bind(
	board: Board,
	ingredient_pouch: IngredientPouch,
	apparatus_pouch: ApparatusPouch,
	get_world: Callable,
	get_hero: Callable,
	get_hero_id: Callable,
	_get_profile: Callable,
	notify: Callable = Callable(),
	run_state: RunState = null,
	skill_bar: SkillBar = null,
	dish_pouch: DishPouch = null
) -> void:
	_board = board
	_get_hero = get_hero
	_skill_bar = skill_bar
	if run_state != null:
		_run_state = run_state

	var effective_dish_pouch := dish_pouch
	if effective_dish_pouch == null and _run_state != null:
		effective_dish_pouch = _run_state.dish_pouch

	if defeat_layer != null:
		defeat_layer.visible = false
	if retry_button != null:
		var retry_cb := Callable(self, "_on_retry_pressed")
		if not retry_button.pressed.is_connected(retry_cb):
			retry_button.pressed.connect(retry_cb)

	if wave_spawner != null:
		if wave_spawner.board == null and board != null:
			wave_spawner.board = board
		if not wave_spawner.enemy_spawned.is_connected(_on_enemy_spawned):
			wave_spawner.enemy_spawned.connect(_on_enemy_spawned)
		if not wave_spawner.wave_cleared.is_connected(_on_wave_cleared):
			wave_spawner.wave_cleared.connect(_on_wave_cleared)
	if board != null and not board.tower_adjusted.is_connected(_on_board_tower_adjusted):
		board.tower_adjusted.connect(_on_board_tower_adjusted)

	if drop_controller == null:
		drop_controller = DropController.new(
			ingredient_pouch,
			apparatus_pouch,
			effective_dish_pouch,
			get_world,
			get_hero_id,
			notify
		)
	else:
		drop_controller.bind_pouches(ingredient_pouch, apparatus_pouch, effective_dish_pouch)
	_bind_tower_drop_sources()

	if _skill_bar != null:
		_skill_bar.board = board
		if not _skill_bar.active_skill_cast.is_connected(_on_active_skill_cast):
			_skill_bar.active_skill_cast.connect(_on_active_skill_cast)
		if _skill_bar.has_signal(&"passive_toggled") and not _skill_bar.passive_toggled.is_connected(_on_passive_toggled):
			_skill_bar.passive_toggled.connect(_on_passive_toggled)
		_sync_skill_bar_hero()

func _resolve_bound_hero() -> Hero:
	if not _get_hero.is_valid():
		return null
	var node := _get_hero.call() as Node
	if node == null or not is_instance_valid(node):
		return null
	return node as Hero

func _sync_skill_bar_hero() -> void:
	if _skill_bar == null:
		return
	_skill_bar.board = _board
	var hero := _resolve_bound_hero()
	if hero != null and _skill_bar.has_method("bind_hero"):
		_skill_bar.call("bind_hero", hero)

func is_targeting_skill() -> bool:
	if _skill_bar != null:
		if "is_targeting" in _skill_bar and bool(_skill_bar.get("is_targeting")):
			return true
		if "armed_skill" in _skill_bar and _skill_bar.get("armed_skill") != null:
			return true
	if _board != null and not _board.skill_preview_cells.is_empty():
		return true
	return false

func cancel_skill_targeting() -> bool:
	var had_preview := _board != null and not _board.skill_preview_cells.is_empty()
	var was_targeting := is_targeting_skill() or had_preview

	if _skill_bar != null:
		if _skill_bar.has_method("cancel_targeting"):
			_skill_bar.call("cancel_targeting")
		for method_name in [&"clear_selection", &"deselect_all", &"cancel_selection"]:
			if _skill_bar.has_method(method_name):
				_skill_bar.call(method_name)
				break

	if _board != null:
		_board.clear_skill_preview()

	return was_targeting

func bind_crystal(crystal: Node) -> void:
	_unbind_crystal()
	_active_crystal = crystal
	if _run_state != null:
		_run_state.active_crystal = crystal
	if crystal == null or not is_instance_valid(crystal):
		return

	var expected_run_id := _current_run_id()
	if crystal.has_signal(&"hp_changed"):
		var hp_cb := Callable(self, "_on_crystal_hp_changed").bind(expected_run_id, crystal)
		if not crystal.is_connected(&"hp_changed", hp_cb):
			crystal.connect(&"hp_changed", hp_cb)

	for sig_name in [&"destroyed", &"crystal_destroyed", &"depleted"]:
		if crystal.has_signal(sig_name):
			var sig_cb := Callable(self, "_on_crystal_depleted_signal").bind(expected_run_id, crystal)
			if not crystal.is_connected(sig_name, sig_cb):
				crystal.connect(sig_name, sig_cb)
			break

func _unbind_crystal() -> void:
	if _active_crystal != null and is_instance_valid(_active_crystal):
		for sig_name in [&"hp_changed", &"destroyed", &"crystal_destroyed", &"depleted"]:
			if not _active_crystal.has_signal(sig_name):
				continue
			for conn in _active_crystal.get_signal_connection_list(sig_name):
				var callable: Callable = conn.get("callable", Callable())
				if callable.get_object() == self:
					_active_crystal.disconnect(sig_name, callable)
	_active_crystal = null
	if _run_state != null:
		_run_state.active_crystal = null

func enter_combat_phase(wave_number: int = -1) -> int:
	if _is_defeated() or wave_spawner == null:
		return 0
	_bind_tower_drop_sources()
	if _board != null:
		_board.set_phase(Board.Phase.COMBAT)
	if _skill_bar != null:
		_sync_skill_bar_hero()
		_skill_bar.cancel_targeting()
		_skill_bar.set_skills_enabled(true)
	var started_wave := wave_spawner.start_wave() if wave_number <= 0 else wave_number
	if _run_state != null and started_wave > 0:
		_run_state.set_phase("Combat", started_wave)
	wave_started.emit(started_wave)
	return started_wave

func exit_combat_phase() -> void:
	if _skill_bar != null:
		_skill_bar.cancel_targeting()
		_skill_bar.set_skills_enabled(false)
	if _board != null and _board.phase == Board.Phase.COMBAT:
		_board.set_phase(Board.Phase.SETUP)
	if _run_state != null and not _is_defeated():
		var wave_num := wave_spawner.wave if wave_spawner != null else 0
		_run_state.set_phase("Setup", wave_num)

func stop_combat(clear_counts: bool = true) -> void:
	exit_combat_phase()
	if wave_spawner != null:
		wave_spawner.stop_wave(clear_counts)

func reset_run(reset_pouches: bool = false) -> void:
	_unbind_crystal()
	unfreeze_game_state()
	hide_defeat_layer()
	stop_combat(true)
	if _board != null:
		_board.set_phase(Board.Phase.SETUP)
	if wave_spawner != null:
		wave_spawner.wave = 0
	if _skill_bar != null and _skill_bar.has_method("reset_run"):
		_skill_bar.call("reset_run", true)
	_sync_skill_bar_hero()
	if drop_controller != null:
		if reset_pouches:
			if drop_controller.has_method("reset_run_state"):
				drop_controller.call("reset_run_state")
			else:
				if drop_controller.ingredient_pouch != null and drop_controller.ingredient_pouch.has_method("clear"):
					drop_controller.ingredient_pouch.call("clear")
				if drop_controller.apparatus_pouch != null and drop_controller.apparatus_pouch.has_method("reset_charges"):
					drop_controller.apparatus_pouch.call("reset_charges")
				if drop_controller.dish_pouch != null and drop_controller.dish_pouch.has_method("clear"):
					drop_controller.dish_pouch.call("clear")
		if "xp" in drop_controller:
			drop_controller.set("xp", 0)
		if "level" in drop_controller:
			drop_controller.set("level", 1)

func set_next_wave_multiplier(multiplier: float) -> void:
	if _run_state != null:
		_run_state.next_wave_multiplier = multiplier
	if wave_spawner != null:
		wave_spawner.set_next_wave_multiplier(multiplier)

func show_defeat_layer() -> void:
	if defeat_layer != null:
		defeat_layer.visible = true

func hide_defeat_layer() -> void:
	if defeat_layer != null:
		defeat_layer.visible = false

func freeze_game_state() -> void:
	if _frozen_for_defeat:
		return
	_frozen_for_defeat = true

	var targets: Array[Node] = []
	if _board != null and is_instance_valid(_board) and not _board.is_queued_for_deletion():
		targets.append(_board)
	if wave_spawner != null and is_instance_valid(wave_spawner) and not wave_spawner.is_queued_for_deletion():
		targets.append(wave_spawner)

	var tree := get_tree()
	if tree != null:
		for group_name in [&"units", &"heroes", &"hero", &"towers", &"enemies", &"projectiles"]:
			for n in tree.get_nodes_in_group(group_name):
				if n is Node and is_instance_valid(n) and not (n as Node).is_queued_for_deletion():
					targets.append(n as Node)

	_saved_process_modes.clear()
	for node in targets:
		if node == null or not is_instance_valid(node) or node.is_queued_for_deletion() or node == self:
			continue
		if _is_defeat_ui_node(node):
			continue
		var id := node.get_instance_id()
		if _saved_process_modes.has(id):
			continue
		_saved_process_modes[id] = {"node": node, "mode": int(node.process_mode)}
		if node.has_method("set_combat_active"):
			node.call("set_combat_active", false)
		if node is Timer:
			(node as Timer).stop()
		node.process_mode = Node.PROCESS_MODE_DISABLED

	if defeat_layer != null:
		defeat_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	if retry_button != null:
		retry_button.process_mode = Node.PROCESS_MODE_ALWAYS

func unfreeze_game_state() -> void:
	if not _frozen_for_defeat and _saved_process_modes.is_empty():
		return
	_frozen_for_defeat = false

	for entry in _saved_process_modes.values():
		if not (entry is Dictionary):
			continue
		var raw_node: Variant = (entry as Dictionary).get("node")
		if raw_node == null or not is_instance_valid(raw_node):
			continue
		var node := raw_node as Node
		if node == null or node.is_queued_for_deletion():
			continue
		var saved_mode := int((entry as Dictionary).get("mode", Node.PROCESS_MODE_INHERIT))
		node.process_mode = saved_mode as Node.ProcessMode
	_saved_process_modes.clear()

	if _board != null and is_instance_valid(_board) and not _board.is_queued_for_deletion():
		_board.process_mode = Node.PROCESS_MODE_INHERIT
	if wave_spawner != null and is_instance_valid(wave_spawner) and not wave_spawner.is_queued_for_deletion():
		wave_spawner.process_mode = Node.PROCESS_MODE_INHERIT

func _is_defeat_ui_node(node: Node) -> bool:
	if defeat_layer == null:
		return false
	return node == defeat_layer or defeat_layer.is_ancestor_of(node)

func on_crystal_destroyed(for_run_id: int = -1) -> void:
	var target_run_id := for_run_id if for_run_id >= 0 else _current_run_id()
	if _run_state != null and not _run_state.latch_defeat(target_run_id):
		return
	if _board != null:
		_board.game_over = true
	if _skill_bar != null:
		_skill_bar.set_skills_enabled(false)
	stop_combat(true)
	show_defeat_layer()
	freeze_game_state()
	defeat_triggered.emit()

func _current_run_id() -> int:
	return _run_state.run_id if _run_state != null else 0

func _is_defeated() -> bool:
	return _run_state != null and _run_state.defeated

func _on_crystal_hp_changed(hp: float, max_hp: float, run_id: int, crystal: Node) -> void:
	if _run_state != null and not _run_state.is_crystal_current(crystal, run_id):
		return
	if max_hp > 0.0 and hp <= 0.0:
		on_crystal_destroyed(run_id)

func _on_crystal_depleted_signal(run_id: int, crystal: Node) -> void:
	if _run_state != null and not _run_state.is_crystal_current(crystal, run_id):
		return
	on_crystal_destroyed(run_id)

func _on_enemy_spawned(enemy: Enemy) -> void:
	if drop_controller != null and drop_controller.has_method("register_enemy_drop_source"):
		drop_controller.call("register_enemy_drop_source", enemy)
	enemy_spawned.emit(enemy)

## Hooks tower-specific ingredient sources whenever a tower is placed/restored.
func _bind_tower_drop_sources() -> void:
	if _board == null:
		return
	for tower_node in _board.towers_by_row:
		if tower_node == null or not is_instance_valid(tower_node):
			continue
		var pom := tower_node as PomTower
		if pom != null and not pom.shrimp_ingredient_dropped.is_connected(_on_pom_shrimp_ingredient_dropped):
			pom.shrimp_ingredient_dropped.connect(_on_pom_shrimp_ingredient_dropped)
		var pearly := tower_node as Pearly
		if pearly != null and not pearly.pearl_shavings_dropped.is_connected(_on_pearly_pearl_shavings_dropped):
			pearly.pearl_shavings_dropped.connect(_on_pearly_pearl_shavings_dropped)

func _on_board_tower_adjusted(_player_id: int, _row: int, _action: StringName) -> void:
	_bind_tower_drop_sources()

func _on_pom_shrimp_ingredient_dropped(ingredient: Resource, _shrimp: MysidShrimp) -> void:
	var mysid_ingredient := ingredient as IngredientData
	if mysid_ingredient == null or drop_controller == null:
		return
	var drop_position := _shrimp.global_position if _shrimp != null and is_instance_valid(_shrimp) else Vector2.INF
	drop_controller.grant_ingredients([mysid_ingredient], "Adult Mysid Shrimp", drop_position)

func _on_pearly_pearl_shavings_dropped(ingredient: IngredientData, enemy: Unit) -> void:
	if ingredient == null or drop_controller == null:
		return
	var drop_position := enemy.global_position if enemy != null and is_instance_valid(enemy) else Vector2.INF
	drop_controller.grant_ingredients([ingredient], "Pearly", drop_position)

func _on_wave_cleared(completed_wave: int) -> void:
	if _is_defeated():
		return
	exit_combat_phase()
	wave_cleared.emit(completed_wave)

func _on_active_skill_cast(slot: int, skill: SkillData, target_cell: Vector2i) -> void:
	if _is_defeated() or _board == null or _board.phase != Board.Phase.COMBAT or skill == null:
		return
	var hero := _resolve_bound_hero()
	if hero != null and hero.has_method("execute_active_skill"):
		if hero.has_method("can_cast_active_skill") and not bool(hero.call("can_cast_active_skill", skill)):
			return
		hero.call("execute_active_skill", skill, target_cell, _board)
	if _skill_bar != null and _skill_bar.has_method("commit_active_cooldown"):
		_skill_bar.call("commit_active_cooldown", slot, skill)
	active_skill_cast.emit(slot, skill, target_cell)

func _on_passive_toggled(_slot: int, skill: SkillData, enabled: bool) -> void:
	if _is_defeated() or skill == null:
		return
	var hero := _resolve_bound_hero()
	if hero != null and hero.has_method("on_passive_toggled"):
		hero.call("on_passive_toggled", skill, enabled)

func _on_retry_pressed() -> void:
	retry_requested.emit()
