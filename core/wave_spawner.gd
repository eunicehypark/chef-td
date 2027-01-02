class_name WaveSpawner
extends Node

enum WaveType { BASIC, CAMP, ELITE, BOSS, FINAL_BOSS }

signal wave_started(wave_number: int, wave_type: WaveType)
signal wave_spawns_finished(wave_number: int)
signal wave_enemies_cleared(wave_number: int)
signal wave_cleared(completed_wave: int)
signal final_boss_defeated(completed_wave: int)
signal enemy_spawned(enemy: Enemy)
signal objective_spawned(objective: Unit, wave_type: WaveType)

@export var board: Board
@export var arena_layout: ArenaLayout
@export var enemy_spawns: Node2D
@export var timer: Timer

@export var enemy_scene: PackedScene
@export var active_cycle: CycleData
## Lightweight enemies used for the opening swarm. One spawn event creates a whole pack.
@export var soul_mite_scene: PackedScene
@export var elite_scene: PackedScene
@export var camp_scene: PackedScene
@export var boss_scene: PackedScene
@export var final_boss_scene: PackedScene

@export var enemies_per_wave: int = 6
@export_range(3, 5, 1) var soul_mite_min_group_size: int = 3
@export_range(3, 5, 1) var soul_mite_max_group_size: int = 5
@export var soul_mite_group_radius: float = 26.0
@export var spawn_inset_x: float = 0.0
@export var final_wave: int = 30
@export var boss_wave_interval: int = 10
## Additional wave numbers that always spawn the configured boss objective.
@export var forced_boss_waves: PackedInt32Array = PackedInt32Array()
@export_range(0.0, 1.0, 0.01) var elite_chance: float = 0.10
@export_range(0.0, 1.0, 0.01) var camp_chance: float = 0.10

var wave: int = 0
var current_wave_type: WaveType = WaveType.BASIC
var remaining_to_spawn: int = 0
var active_enemies: int = 0
var active_objective: Unit = null
var _tracked_wave_enemy_ids: Dictionary = {}
var _is_combat: bool = false
## When enabled, boss and final boss waves come only from TrailController overrides.
var trail_controls_boss_schedule: bool = false

var pending_wave_multiplier: float = 1.0
var pending_elite_chance_bonus: float = 0.0
var pending_wave_type_override: int = -1
var _enemies_cleared_for_wave: int = -1
var active_wave_multiplier: float = 1.0
var active_hp_scale: float = 1.0
var _tutorial_next_batches: Array[Dictionary] = []
var _tutorial_active_batches: Array[Dictionary] = []
var _tutorial_hold_wave_clear: bool = false
var _spawns_finished_for_wave: int = -1

func configure_tutorial_batches(batches: Array[Dictionary]) -> void:
	_tutorial_next_batches = batches.duplicate(true)

func spawn_next_tutorial_batch() -> bool:
	if not _is_combat or _tutorial_active_batches.is_empty():
		return false
	_spawn_tutorial_batch_from_queue()
	return true

func has_live_tutorial_batch(batch_id: int) -> bool:
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if int(node.get_meta(&"tutorial_batch_id", -1)) != batch_id:
			continue
		if not ("is_downed" in node and bool(node.get("is_downed"))) and float(node.get("hp")) > 0.0:
			return true
	return false

func _ready() -> void:
	if timer != null and not timer.timeout.is_connected(_on_timer_timeout):
		timer.timeout.connect(_on_timer_timeout)

func set_next_wave_multiplier(multiplier: float) -> void:
	pending_wave_multiplier = maxf(1.0, multiplier)

func consume_wave_multiplier() -> float:
	var mult := pending_wave_multiplier
	pending_wave_multiplier = 1.0
	return mult

func add_elite_chance_bonus(bonus: float) -> void:
	pending_elite_chance_bonus += bonus

func set_next_wave_type(wt: WaveType) -> void:
	pending_wave_type_override = wt as int

func resolve_wave_type(wave_num: int) -> WaveType:
	if pending_wave_type_override >= 0:
		var wt := pending_wave_type_override as WaveType
		pending_wave_type_override = -1
		return wt

	if not trail_controls_boss_schedule:
		if final_wave > 0 and wave_num == final_wave:
			return WaveType.FINAL_BOSS
		if forced_boss_waves.has(wave_num):
			return WaveType.BOSS
		if boss_wave_interval > 0 and wave_num % boss_wave_interval == 0:
			return WaveType.BOSS

	var effective_elite_chance := clampf(elite_chance + pending_elite_chance_bonus, 0.0, 1.0)
	pending_elite_chance_bonus = 0.0
	if randf() < effective_elite_chance:
		return WaveType.ELITE

	if randf() < clampf(camp_chance, 0.0, 1.0):
		return WaveType.CAMP
	return WaveType.BASIC

func start_wave() -> int:
	wave += 1
	_is_combat = true
	_enemies_cleared_for_wave = -1
	current_wave_type = resolve_wave_type(wave)
	_spawns_finished_for_wave = -1
	var preserve_live_objective := (
		active_objective != null
		and is_instance_valid(active_objective)
		and not active_objective.is_downed
		and active_objective.hp > 0.0
	)
	# Keep a live objective alive; this timed mode can start another wave before
	# the previous one has been fully cleared, so do not replace that objective.

	active_wave_multiplier = consume_wave_multiplier()
	active_hp_scale = lerpf(1.0, active_wave_multiplier, 0.75)

	var base_count := enemies_per_wave + (wave - 1) * 2
	match current_wave_type:
		WaveType.CAMP:
			base_count = 0
		WaveType.ELITE:
			base_count = maxi(1, int(round(float(base_count) * 1.15)))
		WaveType.BOSS:
			base_count = maxi(2, int(round(float(base_count) * 0.75)))
		WaveType.FINAL_BOSS:
			base_count = maxi(3, int(round(float(base_count) * 1.1)))

	var has_tutorial_batches := not _tutorial_next_batches.is_empty()
	_tutorial_active_batches = _tutorial_next_batches.duplicate(true)
	_tutorial_next_batches.clear()
	_tutorial_hold_wave_clear = false
	if has_tutorial_batches:
		remaining_to_spawn = 0
		_tutorial_hold_wave_clear = _tutorial_active_batches.size() > 1
	else:
		remaining_to_spawn = maxi(1, int(round(float(base_count) * active_wave_multiplier)))

	if not preserve_live_objective:
		_clear_objective()
	if not preserve_live_objective and _wave_uses_objective(current_wave_type):
		_spawn_objective(current_wave_type)

	if has_tutorial_batches:
		_spawn_tutorial_batch_from_queue()
	elif current_wave_type == WaveType.CAMP:
		_spawn_camp_wave()
	else:
		_spawn_one()
	_sync_objective_shield()

	if timer != null and remaining_to_spawn > 0:
		timer.start()
	elif remaining_to_spawn <= 0:
		_emit_wave_spawns_finished()

	wave_started.emit(wave, current_wave_type)
	return wave

func stop_wave(clear_counts: bool = true) -> void:
	_is_combat = false
	active_wave_multiplier = 1.0
	active_hp_scale = 1.0
	if timer != null:
		timer.stop()
	if clear_counts:
		remaining_to_spawn = 0
		active_enemies = 0
		_tracked_wave_enemy_ids.clear()
		_tutorial_active_batches.clear()
		_tutorial_hold_wave_clear = false
		_clear_objective()

func _wave_uses_objective(wave_type: WaveType) -> bool:
	return wave_type == WaveType.BOSS or wave_type == WaveType.FINAL_BOSS

func _get_objective_scene(wave_type: WaveType) -> PackedScene:
	match wave_type:
		WaveType.CAMP:
			return null
		WaveType.BOSS:
			if active_cycle != null and active_cycle.boss_scene != null:
				return active_cycle.boss_scene
			return boss_scene if boss_scene != null else enemy_scene
		WaveType.FINAL_BOSS:
			return final_boss_scene if final_boss_scene != null else boss_scene
		_:
			return null

func _get_objective_host() -> Node:
	if arena_layout != null and arena_layout.board != null and arena_layout.board.get_parent() != null:
		return arena_layout.board.get_parent()
	if board != null and board.get_parent() != null:
		return board.get_parent()
	return get_tree().current_scene

func _get_fallback_objective_pos() -> Vector2:
	if arena_layout != null and arena_layout.board != null:
		return arena_layout.get_right_objective_pos()
	if board == null:
		return Vector2.ZERO
	var board_w := float(board.cols) * board.cell_size.x
	var board_h := float(board.rows) * board.cell_size.y
	return Vector2(board.global_position.x + board_w + board.cell_size.x * 0.75, board.global_position.y + board_h * 0.5)

func _spawn_objective(wave_type: WaveType) -> void:
	var scene_to_use := _get_objective_scene(wave_type)
	if scene_to_use == null or not scene_to_use.can_instantiate():
		return

	var host := _get_objective_host()
	if host == null:
		return

	var on_died := Callable(self, "_on_objective_died")
	var unit: Unit = null
	if arena_layout != null and arena_layout.board != null:
		unit = arena_layout.spawn_right_objective(host, scene_to_use, on_died)
	else:
		var inst := scene_to_use.instantiate()
		unit = inst as Unit
		if unit == null:
			if inst != null:
				inst.queue_free()
			return
		var objective_position := _get_fallback_objective_pos()
		if not unit.is_in_group(&"wave_objective"):
			unit.add_to_group(&"wave_objective")
		if unit.has_signal(&"unit_died") and not unit.unit_died.is_connected(on_died):
			unit.unit_died.connect(on_died, CONNECT_ONE_SHOT)
		host.add_child(unit)
		unit.global_position = objective_position

	active_objective = unit
	if active_objective != null:
		active_objective.set_meta("wave_type", wave_type)
		if active_objective.has_method("set_combat_active"):
			active_objective.call("set_combat_active", true)
		objective_spawned.emit(active_objective, wave_type)

func _clear_objective() -> void:
	if arena_layout != null:
		arena_layout.clear_right_objective()
	elif is_instance_valid(active_objective):
		active_objective.queue_free()
	active_objective = null

func _has_live_adds() -> bool:
	if remaining_to_spawn > 0:
		return true
	for enemy_id in _tracked_wave_enemy_ids.keys():
		var enemy := instance_from_id(int(enemy_id)) as Enemy
		if enemy == null or not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.is_downed or enemy.hp <= 0.0:
			_tracked_wave_enemy_ids.erase(enemy_id)
			continue
		if enemy != active_objective:
			return true
	return false

func _sync_objective_shield() -> void:
	if active_objective == null or not is_instance_valid(active_objective):
		return
	var shielded := _has_live_adds()
	active_objective.set_meta("protected_by_adds", shielded)
	if active_objective.has_method("set_protected_by_adds"):
		active_objective.call("set_protected_by_adds", shielded)

func _on_timer_timeout() -> void:
	if not _is_combat:
		return
	if remaining_to_spawn > 0:
		_spawn_one()
		_sync_objective_shield()
		if remaining_to_spawn <= 0 and timer != null:
			timer.stop()
		if remaining_to_spawn <= 0:
			_emit_wave_spawns_finished()
	elif _can_clear_wave():
		_finish_wave()

func _emit_wave_spawns_finished() -> void:
	if _spawns_finished_for_wave == wave:
		return
	_spawns_finished_for_wave = wave
	wave_spawns_finished.emit(wave)
	call_deferred(&"_try_emit_wave_enemies_cleared")

func _try_emit_wave_enemies_cleared() -> void:
	if not are_wave_enemies_cleared():
		return
	if _enemies_cleared_for_wave == wave:
		return
	_enemies_cleared_for_wave = wave
	wave_enemies_cleared.emit(wave)

## True after the current wave finished spawning and no live enemy adds remain.
func are_wave_enemies_cleared() -> bool:
	return wave > 0 and _spawns_finished_for_wave == wave and remaining_to_spawn <= 0 and not _has_live_adds()

func _pick_enemy_scene() -> PackedScene:
	var normal_scene := active_cycle.normal_enemy_scene if active_cycle != null and active_cycle.normal_enemy_scene != null else enemy_scene
	var themed_elite := active_cycle.elite_enemy_scene if active_cycle != null and active_cycle.elite_enemy_scene != null else elite_scene
	if current_wave_type == WaveType.ELITE and themed_elite != null and randf() < 0.35:
		return themed_elite
	if (current_wave_type == WaveType.BOSS or current_wave_type == WaveType.FINAL_BOSS) and themed_elite != null and randf() < 0.25:
		return themed_elite
	if current_wave_type == WaveType.BASIC and active_cycle != null:
		var candidates: Array[PackedScene] = []
		for candidate in active_cycle.normal_enemy_scenes:
			if candidate != null and candidate.can_instantiate():
				candidates.append(candidate)
		if not candidates.is_empty():
			return candidates[randi_range(0, candidates.size() - 1)]
	return normal_scene

func _spawn_one() -> void:
	var scene_to_use := _pick_enemy_scene()
	if scene_to_use == null or not scene_to_use.can_instantiate():
		remaining_to_spawn = max(0, remaining_to_spawn - 1)
		return
	var mite_scene := active_cycle.soul_mite_scene if active_cycle != null and active_cycle.soul_mite_scene != null else soul_mite_scene
	if mite_scene != null and scene_to_use == mite_scene:
		_spawn_soul_mite_group(scene_to_use)
		remaining_to_spawn = max(0, remaining_to_spawn - 1)
		return
	if board == null or board.units_container == null or remaining_to_spawn <= 0:
		return

	var available_lanes := board.get_unlocked_lane_rows() if board.has_method("get_unlocked_lane_rows") else []
	if available_lanes.is_empty():
		return
	var lane: int = available_lanes[randi() % available_lanes.size()]
	_spawn_enemy(scene_to_use, lane)
	remaining_to_spawn -= 1

func _spawn_camp_wave() -> void:
	if board == null or board.units_container == null or camp_scene == null or not camp_scene.can_instantiate():
		return
	var lanes := board.get_unlocked_lane_rows() if board.has_method("get_unlocked_lane_rows") else []
	for lane in lanes:
		_spawn_enemy(camp_scene, int(lane))

## Spawns one 3-5 mite pack across shuffled lanes near the spawn edge.
func _spawn_soul_mite_group(mite_scene: PackedScene = null) -> void:
	if mite_scene == null:
		mite_scene = active_cycle.soul_mite_scene if active_cycle != null and active_cycle.soul_mite_scene != null else soul_mite_scene
	if board == null or board.units_container == null or mite_scene == null:
		return
	var pack_size := randi_range(soul_mite_min_group_size, soul_mite_max_group_size)
	pack_size = clampi(pack_size, 3, 5)
	var lanes := _get_mite_ring_lanes(pack_size)
	for index in lanes.size():
		var angle := -PI * 0.75 + TAU * float(index) / float(lanes.size())
		_spawn_enemy(mite_scene, lanes[index], cos(angle) * soul_mite_group_radius)

func _get_mite_ring_lanes(pack_size: int) -> Array[int]:
	var lanes: Array[int] = []
	var available_lanes := board.get_unlocked_lane_rows() if board.has_method("get_unlocked_lane_rows") else []
	if available_lanes.is_empty():
		available_lanes.append(0)
	while lanes.size() < pack_size:
		var candidates: Array[int] = []
		candidates.append_array(available_lanes)
		candidates.shuffle()
		for candidate in candidates:
			lanes.append(candidate)
			if lanes.size() >= pack_size:
				break
	return lanes

func _spawn_enemy(
	scene_to_use: PackedScene,
	lane: int,
	horizontal_offset: float = 0.0,
	tutorial_hp_override: int = 0,
	tutorial_batch_id: int = -1
) -> void:
	var last_col: int = board.get_enemy_spawn_col() if board.has_method("get_enemy_spawn_col") else maxi(0, board.cols - 1)
	var lane_center: Vector2 = board.cell_to_world_center(Vector2i(last_col, lane))

	var marker: Marker2D = (
		enemy_spawns.get_node_or_null("Lane%d" % lane) as Marker2D
		if enemy_spawns != null
		else null
	)
	if marker != null:
		marker.global_position = lane_center

	var instance: Node = scene_to_use.instantiate()
	var enemy := instance as Enemy
	if enemy == null:
		if instance != null:
			instance.queue_free()
		return

	var min_x: float = board.global_position.x + board.cell_size.x * 0.5
	var max_x: float = board.global_position.x + float(board.cols) * board.cell_size.x - board.cell_size.x * 0.5
	var spawn_x: float = clampf(lane_center.x + spawn_inset_x + horizontal_offset, min_x, max_x)
	var spawn_y: float = lane_center.y
	var spawn_position := Vector2(spawn_x, spawn_y)

	if not enemy.is_in_group(&"enemies"):
		enemy.add_to_group(&"enemies")
	var enemy_id := enemy.get_instance_id()
	var enemy_exit_callback := Callable(self, "_on_enemy_exited").bind(enemy_id)
	if not enemy.tree_exited.is_connected(enemy_exit_callback):
		enemy.tree_exited.connect(enemy_exit_callback)
	if not enemy.unit_died.is_connected(_on_enemy_died):
		enemy.unit_died.connect(_on_enemy_died, CONNECT_ONE_SHOT)
	_tracked_wave_enemy_ids[enemy_id] = true

	if "lane_row" in enemy:
		enemy.lane_row = lane
	if enemy is CampEnemyUnit:
		var camp := enemy as CampEnemyUnit
		if not camp.spawn_enemy_requested.is_connected(_on_camp_spawn_enemy_requested):
			camp.spawn_enemy_requested.connect(_on_camp_spawn_enemy_requested)

	match current_wave_type:
		WaveType.ELITE:
			if "tier" in enemy:
				enemy.tier = Enemy.EnemyTier.ELITE
		WaveType.BOSS:
			if "tier" in enemy:
				enemy.tier = Enemy.EnemyTier.BOSS
			_apply_boss_scale(enemy, 1.25)
		WaveType.FINAL_BOSS:
			if "tier" in enemy:
				enemy.tier = Enemy.EnemyTier.BOSS
			_apply_boss_scale(enemy, 1.75)

	board.units_container.add_child(enemy)
	# Set world position after parenting; the unit container has its own transform.
	enemy.global_position = spawn_position

	if active_hp_scale > 1.0 and not enemy is CampEnemyUnit:
		_apply_wave_hp_scale(enemy, active_hp_scale)
	if tutorial_batch_id >= 0:
		enemy.set_meta(&"tutorial_batch_id", tutorial_batch_id)
	if tutorial_hp_override > 0:
		_set_tutorial_enemy_hp(enemy, tutorial_hp_override)

	enemy_spawned.emit(enemy)

	active_enemies += 1

func _on_camp_spawn_enemy_requested(camp: CampEnemyUnit) -> void:
	if not _is_combat or camp == null or not is_instance_valid(camp) or board == null:
		return
	var normal_scene := active_cycle.normal_enemy_scene if active_cycle != null and active_cycle.normal_enemy_scene != null else enemy_scene
	if normal_scene == null or not normal_scene.can_instantiate():
		return
	_spawn_enemy(normal_scene, camp.lane_row, -board.cell_size.x * 0.8)

func _apply_wave_hp_scale(enemy: Enemy, hp_scale: float) -> void:
	if enemy == null or not is_instance_valid(enemy) or enemy.stats == null:
		return

	enemy.stats = enemy.stats.duplicate() as UnitStats
	if enemy.stats == null:
		return

	var scaled_max_hp: int = maxi(1, roundi(float(enemy.stats.max_hp) * hp_scale))
	enemy.stats.max_hp = scaled_max_hp

	if enemy.is_node_ready():
		enemy.hp = float(scaled_max_hp)
		enemy.hp_changed.emit(enemy.hp, float(scaled_max_hp))
		if enemy.health_bar != null:
			enemy.health_bar.setup(scaled_max_hp, scaled_max_hp)

func _apply_boss_scale(enemy: Enemy, hp_multiplier: float) -> void:
	if enemy == null or not is_instance_valid(enemy) or enemy.stats == null:
		return
	enemy.stats = enemy.stats.duplicate() as UnitStats
	if enemy.stats == null:
		return
	var scaled_max_hp := maxi(1, roundi(float(enemy.stats.max_hp) * hp_multiplier))
	enemy.stats.max_hp = scaled_max_hp
	if enemy.is_node_ready():
		enemy.hp = float(scaled_max_hp)
		enemy.hp_changed.emit(enemy.hp, float(scaled_max_hp))
		if enemy.health_bar != null:
			enemy.health_bar.setup(scaled_max_hp, scaled_max_hp)

func _on_enemy_died(unit: Unit) -> void:
	if not is_inside_tree():
		return
	if unit != null:
		_tracked_wave_enemy_ids.erase(unit.get_instance_id())
	call_deferred(&"_sync_objective_shield")
	_try_emit_wave_enemies_cleared()
	if _is_combat and _can_clear_wave():
		call_deferred(&"_finish_wave")

func _on_enemy_exited(enemy_id: int) -> void:
	if not is_inside_tree():
		return
	_tracked_wave_enemy_ids.erase(enemy_id)
	active_enemies = max(0, active_enemies - 1)
	_sync_objective_shield()
	_try_emit_wave_enemies_cleared()
	if _is_combat and _can_clear_wave():
		_finish_wave()

func _on_objective_died(_unit: Unit) -> void:
	active_objective = null
	if _is_combat and _can_clear_wave():
		_finish_wave()

func _can_clear_wave() -> bool:
	if _tutorial_hold_wave_clear:
		return false
	if remaining_to_spawn > 0 or _has_live_adds():
		return false
	if is_instance_valid(active_objective) and not active_objective.is_downed and active_objective.hp > 0.0:
		return false
	return true

func _finish_wave() -> void:
	if not _is_combat:
		return
	var completed_wave := wave
	var completed_type := current_wave_type
	stop_wave(true)
	if completed_type == WaveType.FINAL_BOSS:
		final_boss_defeated.emit(completed_wave)
	wave_cleared.emit(completed_wave)

func _spawn_tutorial_batch_from_queue() -> void:
	if _tutorial_active_batches.is_empty() or board == null or board.rows <= 0:
		_tutorial_hold_wave_clear = false
		return
	var batch: Dictionary = _tutorial_active_batches.pop_front()
	var raw_rows: Variant = batch.get("rows", [2])
	var rows: Array = raw_rows if raw_rows is Array else [2]
	var hp_override := int(batch.get("hp", 0))
	var batch_id := int(batch.get("id", wave * 10 + _tutorial_active_batches.size()))
	var same_row_offsets: Dictionary = {}
	var scene_to_use := active_cycle.normal_enemy_scene if active_cycle != null and active_cycle.normal_enemy_scene != null else enemy_scene
	for raw_lane in rows:
		var lane := clampi(int(raw_lane), 0, board.rows - 1)
		var same_row_index := int(same_row_offsets.get(lane, 0))
		same_row_offsets[lane] = same_row_index + 1
		var offset := -float(same_row_index) * board.cell_size.x * 0.72
		_spawn_enemy(scene_to_use, lane, offset, hp_override, batch_id)
	_tutorial_hold_wave_clear = not _tutorial_active_batches.is_empty()

func _set_tutorial_enemy_hp(enemy: Enemy, hp_value: int) -> void:
	if enemy == null or hp_value <= 0 or enemy.stats == null:
		return
	enemy.stats = enemy.stats.duplicate() as UnitStats
	if enemy.stats == null:
		return
	enemy.stats.max_hp = hp_value
	if enemy.is_node_ready():
		enemy.hp = float(hp_value)
		enemy.hp_changed.emit(enemy.hp, float(hp_value))
		if enemy.health_bar != null:
			enemy.health_bar.setup(hp_value, hp_value)
