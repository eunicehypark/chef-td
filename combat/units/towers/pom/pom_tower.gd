## Farmer damselfish tower: gains Algae (via Unit.unit_resource) on board unit deaths,
## summons/accelerates Mysid Shrimp, and performs global melee attacks only while an enemy
## is inside Mysid Shrimp range.
class_name PomTower
extends Tower

signal algae_changed(current: float, max_value: float)
signal shrimp_spawned(shrimp: MysidShrimp, cell: Vector2i)
signal shrimp_ingredient_dropped(ingredient: Resource, shrimp: MysidShrimp)

## Scene for MysidShrimp (root must extend MysidShrimp).
@export var mysid_shrimp_scene: PackedScene
## Maximum Algae capacity; each board unit death grants 50% of this value.
@export var max_algae: float = 100.0
## Maximum simultaneous Egg-stage shrimp allowed on the board.
@export var max_eggs: int = 3
## Hard cap on live Mysid Shrimp owned by this Pom tower (-1 for unlimited).
@export var max_total_shrimp: int = 3
## Fallback attack range (px) used if a shrimp does not expose its own range.
@export var fallback_shrimp_range_px: float = 128.0
## Fallback melee damage used only if UnitStats is missing.
@export var pom_melee_damage: int = 12
## Fallback attack interval (s) used if AttackTimer is missing or stopped during active combat.
@export var pom_attack_interval: float = 1.0

## Compatibility alias backed by Unit.unit_resource.
var algae: float:
	get:
		return unit_resource
	set(value):
		_set_algae(value)

var _active_shrimp: Array[MysidShrimp] = []
var _spawn_counter: int = 0
var _pending_shrimp_spawns: int = 0
var _summoning_shrimp: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _tracked_units: Dictionary = {} # int instance_id -> bool
var _fallback_attack_cd: float = 0.0

var _attack_tween: Tween
var _attack_base_pos: Vector2
var _attack_base_scale: Vector2
var _attack_base_rot: float
var _attack_base_modulate: Color
var _attack_has_baseline: bool = false
var _vfx: SkillVfxController = null

const EGG_ICON := preload("res://combat/units/towers/pom/mysid_shrimp/mysid_shrimp_egg-ph.png")

func _ready() -> void:
	_rng.randomize()
	super._ready()
	_ensure_algae_resource_config()
	_set_algae(0.0)
	_vfx = SkillVfxController.new()
	_vfx.name = "PomVfxController"
	add_child(_vfx)
	_sync_and_count_owned_shrimp()
	_hook_board_units()

	if attack_timer != null:
		if attack_interval <= 0.0:
			attack_interval = pom_attack_interval
		attack_timer.wait_time = attack_interval
		attack_timer.one_shot = false
		var cb := Callable(self, "_on_attack_timeout")
		if not attack_timer.timeout.is_connected(cb):
			attack_timer.timeout.connect(cb)
		if active_combat and not is_frozen and attack_timer.is_stopped():
			attack_timer.start()

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_prune_shrimp()
	_hook_board_units()

	if not active_combat or is_frozen or is_downed or hp <= 0.0:
		return
	if attack_timer != null and not attack_timer.is_stopped():
		return

	_fallback_attack_cd -= delta
	if _fallback_attack_cd <= 0.0:
		_fallback_attack_cd = maxf(0.1, pom_attack_interval if pom_attack_interval > 0.0 else attack_interval)
		perform_global_melee_attack()

func _on_attack_timeout() -> void:
	if is_frozen or is_downed or hp <= 0.0 or not active_combat:
		return
	perform_global_melee_attack()

func _ensure_algae_resource_config() -> void:
	var cap := maxf(1.0, max_algae)
	if stats == null:
		stats = UnitStats.new()
	else:
		stats = stats.duplicate(true) as UnitStats
	stats.max_resource = cap
	if "start_resource" in stats:
		stats.start_resource = 0.0
	if "resource_regen" in stats:
		stats.resource_regen = 0.0
	if "unit_resource_name" in stats and str(stats.unit_resource_name).strip_edges() == "":
		stats.unit_resource_name = "Algae"
	base_stats = stats.duplicate(true) as UnitStats

func _get_algae_cap() -> float:
	if stats != null and stats.max_resource > 0.0:
		return stats.max_resource
	return maxf(1.0, max_algae)

func _set_algae(value: float) -> void:
	var cap := _get_algae_cap()
	unit_resource = clampf(value, 0.0, cap)
	var res_name: String = str(stats.unit_resource_name) if (stats != null and "unit_resource_name" in stats) else "Algae"
	resource_changed.emit(unit_resource, cap, res_name)
	_sync_health_bar(false)
	algae_changed.emit(unit_resource, cap)

## No passive regen for Pom; Algae is gained from board unit deaths or Adult shrimp.
func gain_algae_from_unit_death() -> void:
	var cap := _get_algae_cap()
	var delta_algae := cap * 0.5
	_set_algae(unit_resource + delta_algae)
	if unit_resource >= cap:
		cast_algae_summon()

## Receives 50% nutrients from an Adult Mysid Shrimp at max nutrients.
func receive_algae_from_adult_shrimp(amount: float) -> void:
	if amount <= 0.0:
		return
	var cap := _get_algae_cap()
	_set_algae(unit_resource + amount)
	if unit_resource >= cap:
		cast_algae_summon()

## Casts Algae to summon an Egg shrimp (or accelerates an existing shrimp if at Egg/board cap).
func cast_algae_summon() -> bool:
	if _summoning_shrimp:
		return false
	_summoning_shrimp = true

	var cap := _get_algae_cap()
	if unit_resource < cap:
		_summoning_shrimp = false
		return false
	if not spend_resource(cap):
		_summoning_shrimp = false
		return false
	algae_changed.emit(unit_resource, cap)

	var cap_limit := max_total_shrimp
	var owned_shrimp_count := _sync_and_count_owned_shrimp()
	if cap_limit > 0 and (owned_shrimp_count + _pending_shrimp_spawns) >= cap_limit:
		_summoning_shrimp = false
		return _accelerate_priority_shrimp()
	if _count_eggs() >= max_eggs:
		_summoning_shrimp = false
		return _accelerate_priority_shrimp()

	var board := resolve_board() as Board
	if board == null or mysid_shrimp_scene == null:
		_summoning_shrimp = false
		return false

	var cell := _pick_lowest_shrimp_lane_cell(board)
	if cell == Vector2i(-1, -1):
		_summoning_shrimp = false
		return _accelerate_priority_shrimp()

	var inst := mysid_shrimp_scene.instantiate() as MysidShrimp
	if inst == null:
		_summoning_shrimp = false
		return false

	# Final atomic check right before committing the node to the tree.
	owned_shrimp_count = _sync_and_count_owned_shrimp()
	if cap_limit > 0 and (owned_shrimp_count + _pending_shrimp_spawns) >= cap_limit:
		inst.queue_free()
		_summoning_shrimp = false
		return _accelerate_priority_shrimp()

	_pending_shrimp_spawns += 1
	_spawn_counter += 1
	inst.spawn_order = _spawn_counter
	inst.owner_pom = self

	var host: Node = board.units_container if board.units_container != null else get_tree().current_scene
	var spawn_position := board.cell_to_world_center(cell)
	# Reserve the cell now, but attach the CollisionObject after the current
	# physics query flush has completed.
	inst.set_board_cell_lock(board, cell)
	call_deferred("_commit_shrimp_spawn", inst, board, host, cell, spawn_position)
	_summoning_shrimp = false
	return true

func _commit_shrimp_spawn(inst: MysidShrimp, board: Board, host: Node, cell: Vector2i, spawn_position: Vector2) -> void:
	if inst == null or not is_instance_valid(inst):
		_pending_shrimp_spawns = maxi(0, _pending_shrimp_spawns - 1)
		return
	if board == null or not is_instance_valid(board) or host == null or not is_instance_valid(host):
		inst.clear_board_cell_lock()
		inst.queue_free()
		_pending_shrimp_spawns = maxi(0, _pending_shrimp_spawns - 1)
		return
	host.add_child(inst)
	inst.global_position = spawn_position
	inst.set_combat_active(active_combat)
	inst.set_frozen(is_frozen)
	_play_egg_throw(spawn_position)

	if not inst.adult_ingredient_requested.is_connected(_on_shrimp_adult_ingredient):
		inst.adult_ingredient_requested.connect(_on_shrimp_adult_ingredient)
	var exit_cb := Callable(self, "_on_shrimp_tree_exited").bind(inst)
	if not inst.tree_exited.is_connected(exit_cb):
		inst.tree_exited.connect(exit_cb, CONNECT_ONE_SHOT)

	if not _active_shrimp.has(inst):
		_active_shrimp.append(inst)
	_pending_shrimp_spawns = maxi(0, _pending_shrimp_spawns - 1)
	shrimp_spawned.emit(inst, cell)

func _get_pom_melee_damage() -> int:
	var dmg := pom_melee_damage
	if stats != null:
		dmg = stats.attack_damage
	elif base_stats != null:
		dmg = base_stats.attack_damage

	var mult := stats.damage_modifier if stats != null else 1.0
	if has_meta(&"damage_mult"):
		mult *= float(get_meta(&"damage_mult"))
	return maxi(0, int(round(float(dmg) * mult)))

func play_base_attack_tween(target: Unit) -> void:
	if _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.kill()
		_attack_tween = null

	if not _attack_has_baseline:
		_attack_base_pos = position
		_attack_base_scale = scale
		_attack_base_rot = rotation
		_attack_base_modulate = modulate
		_attack_has_baseline = true
	else:
		position = _attack_base_pos
		scale = _attack_base_scale
		rotation = _attack_base_rot
		modulate = _attack_base_modulate

	var dir_x := 1.0
	if target != null and is_instance_valid(target):
		dir_x = -1.0 if target.global_position.x < global_position.x else 1.0

	_attack_tween = create_tween()
	_attack_tween.set_parallel(false)
	_attack_tween.tween_property(self, "position", _attack_base_pos + Vector2(dir_x * 10.0, 0.0), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_attack_tween.tween_property(self, "position", _attack_base_pos, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

## Melee attack anywhere on the board, gated on combat state and at least one enemy in Mysid Shrimp range.
func perform_global_melee_attack(target_enemy: Unit = null) -> bool:
	if not active_combat or is_frozen or is_downed or hp <= 0.0:
		return false
	_prune_shrimp()
	var target := target_enemy
	if target == null or not is_instance_valid(target) or target.is_downed or target.hp <= 0.0:
		target = _find_enemy_in_shrimp_range()
	if target == null:
		return false

	play_base_attack_tween(target)
	var dmg := _get_pom_melee_damage()
	var dmg_type := stats.default_damage_type if stats != null else UnitStats.DamageType.PHYSICAL
	target.take_damage_from(self, dmg, dmg_type, true)
	return true

func _is_any_enemy_in_shrimp_range() -> bool:
	return _find_enemy_in_shrimp_range() != null

func _get_sensor_shrimp() -> Array[MysidShrimp]:
	var sensors: Array[MysidShrimp] = []
	var seen: Dictionary = {}
	for raw in _active_shrimp:
		if _is_live_owned_shrimp(raw):
			var shrimp := raw as MysidShrimp
			sensors.append(shrimp)
			seen[shrimp.get_instance_id()] = true
	for node in get_tree().get_nodes_in_group(&"mysid_shrimp"):
		if not _is_live_owned_shrimp(node):
			continue
		var shrimp := node as MysidShrimp
		var id := shrimp.get_instance_id()
		if not seen.has(id):
			seen[id] = true
			sensors.append(shrimp)
	return sensors

func _find_enemy_in_shrimp_range() -> Unit:
	var enemies := get_tree().get_nodes_in_group(&"enemies")
	var best: Unit = null
	var best_dist_sq := INF

	for shrimp in _get_sensor_shrimp():
		var range_px := _get_shrimp_range_px(shrimp)
		var range_sq := range_px * range_px
		for node in enemies:
			var enemy := node as Unit
			if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
				continue
			var d_sq := shrimp.global_position.distance_squared_to(enemy.global_position)
			if d_sq <= range_sq and d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best = enemy
	return best

func _get_shrimp_range_px(shrimp: MysidShrimp) -> float:
	if shrimp != null and shrimp.stats != null and "attack_range" in shrimp.stats:
		var r := float(shrimp.stats.attack_range)
		if r > 0.0:
			return r
	return fallback_shrimp_range_px

func _find_first_enemy() -> Unit:
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Unit
		if enemy != null and is_instance_valid(enemy) and not enemy.is_downed and enemy.hp > 0.0:
			return enemy
	return null

func _get_blocked_hero_column(board: Board) -> int:
	if board.has_method("get_hero_cell"):
		var hero_cell: Vector2i = board.call("get_hero_cell", Board.LOCAL_PLAYER_ID)
		if hero_cell.x >= 0:
			return hero_cell.x
	if board.has_method("get_hero_locked_col"):
		return int(board.call("get_hero_locked_col"))
	return -1

func _pick_lowest_shrimp_lane_cell(board: Board) -> Vector2i:
	var lane_counts: Array[int] = []
	lane_counts.resize(board.rows)
	for raw in _active_shrimp:
		if not _is_live_owned_shrimp(raw):
			continue
		var shrimp := raw as MysidShrimp
		var c := shrimp.get_grid_cell(board)
		if c.y >= 0 and c.y < board.rows:
			lane_counts[c.y] += 1

	var lanes: Array[int] = []
	for r in board.rows:
		lanes.append(r)
	lanes.sort_custom(func(a: int, b: int) -> bool:
		return lane_counts[a] < lane_counts[b]
	)

	var hero_col := _get_blocked_hero_column(board)
	var tower_col := board.get_tower_col() if board.has_method("get_tower_col") else 0
	var spawn_col := board.get_enemy_spawn_col() if board.has_method("get_enemy_spawn_col") else (board.cols - 1)

	for r in lanes:
		var row_candidates: Array[Vector2i] = []
		for col in board.cols:
			if col == hero_col or col == tower_col or (board.cols > 1 and col == spawn_col):
				continue
			var cell := Vector2i(col, r)
			if not board.is_valid_cell(cell):
				continue
			if _is_cell_blocked_by_any_unit(board, cell):
				continue
			row_candidates.append(cell)
		if not row_candidates.is_empty():
			return row_candidates[_rng.randi_range(0, row_candidates.size() - 1)]
	return Vector2i(-1, -1)

func _is_cell_blocked_by_any_unit(board: Board, cell: Vector2i) -> bool:
	if board.has_meta(&"occupied_summon_cells"):
		var locked: Dictionary = board.get_meta(&"occupied_summon_cells")
		if locked.has(cell):
			return true
	for node in get_tree().get_nodes_in_group(&"board_blockers"):
		var n2d := node as Node2D
		if n2d == null or not is_instance_valid(n2d) or n2d.is_queued_for_deletion():
			continue
		var c: Vector2i = (n2d as Unit).get_grid_cell(board) if n2d is Unit else board.world_to_cell(n2d.global_position)
		if c == cell:
			return true
	return false

func _accelerate_priority_shrimp() -> bool:
	_sync_and_count_owned_shrimp()
	if _active_shrimp.is_empty():
		return false
	var lowest_stage := MysidShrimp.Stage.ADULT
	for shrimp in _active_shrimp:
		if shrimp.stage < lowest_stage:
			lowest_stage = shrimp.stage

	var candidates: Array[MysidShrimp] = []
	for shrimp in _active_shrimp:
		if shrimp.stage == lowest_stage:
			candidates.append(shrimp)
	candidates.sort_custom(func(a: MysidShrimp, b: MysidShrimp) -> bool:
		return a.spawn_order < b.spawn_order
	)
	if candidates.is_empty():
		return false

	var chosen := candidates[_rng.randi_range(0, candidates.size() - 1)]
	return chosen.accelerate_growth_stage()

func _count_eggs() -> int:
	var count := 0
	for raw in _active_shrimp:
		if not _is_live_owned_shrimp(raw):
			continue
		var shrimp := raw as MysidShrimp
		if shrimp.stage == MysidShrimp.Stage.EGG:
			count += 1
	return count

func _is_live_owned_shrimp(raw: Variant) -> bool:
	if raw == null or not (raw is Object):
		return false
	var obj := raw as Object
	if not is_instance_valid(obj):
		return false
	var shrimp := obj as MysidShrimp
	if shrimp == null or shrimp.is_queued_for_deletion():
		return false
	if shrimp.is_downed or shrimp.hp <= 0.0:
		return false
	return shrimp.owner_pom == self

func _sync_and_count_owned_shrimp() -> int:
	_prune_shrimp()
	var seen: Dictionary = {}
	var deduped: Array[MysidShrimp] = []
	for raw in _active_shrimp:
		if not _is_live_owned_shrimp(raw):
			continue
		var shrimp := raw as MysidShrimp
		var id := shrimp.get_instance_id()
		if not seen.has(id):
			seen[id] = true
			deduped.append(shrimp)
	_active_shrimp = deduped

	for node in get_tree().get_nodes_in_group(&"mysid_shrimp"):
		if not _is_live_owned_shrimp(node):
			continue
		var shrimp := node as MysidShrimp
		var id := shrimp.get_instance_id()
		if not seen.has(id):
			seen[id] = true
			_active_shrimp.append(shrimp)
			if not shrimp.adult_ingredient_requested.is_connected(_on_shrimp_adult_ingredient):
				shrimp.adult_ingredient_requested.connect(_on_shrimp_adult_ingredient)

	_prune_shrimp()
	return _active_shrimp.size()

func _prune_shrimp() -> void:
	var kept: Array[MysidShrimp] = []
	for raw in _active_shrimp:
		if _is_live_owned_shrimp(raw):
			kept.append(raw as MysidShrimp)
	_active_shrimp = kept

func _on_shrimp_tree_exited(shrimp: Node) -> void:
	if shrimp == null:
		return
	var next_list: Array[MysidShrimp] = []
	for raw in _active_shrimp:
		if not _is_live_owned_shrimp(raw):
			continue
		var item := raw as MysidShrimp
		if item != shrimp:
			next_list.append(item)
	_active_shrimp = next_list

func _hook_board_units() -> void:
	for node in get_tree().get_nodes_in_group(&"units"):
		var unit := node as Unit
		if unit == null or not is_instance_valid(unit) or unit == self:
			continue
		var id := unit.get_instance_id()
		if _tracked_units.has(id):
			continue
		_tracked_units[id] = true
		var cb := Callable(self, "_on_any_unit_died").bind(id)
		if not unit.unit_died.is_connected(cb):
			unit.unit_died.connect(cb, CONNECT_ONE_SHOT)

func _on_any_unit_died(_unit: Unit, instance_id: int) -> void:
	_tracked_units.erase(instance_id)
	var algae_before := unit_resource
	gain_algae_from_unit_death()
	var restored := minf(_get_algae_cap() - algae_before, _get_algae_cap() * 0.5)
	if restored > 0.0:
		_play_algae_restore_feedback(_unit, restored)

## Throws a temporary egg icon toward the newly selected board cell.
func _play_egg_throw(destination: Vector2) -> void:
	if EGG_ICON == null or get_tree().current_scene == null:
		return
	var egg_icon := Sprite2D.new()
	egg_icon.name = "PomThrownEgg"
	egg_icon.texture = EGG_ICON
	egg_icon.scale = Vector2(0.2, 0.2)
	egg_icon.global_position = global_position + Vector2(0.0, -12.0)
	egg_icon.z_as_relative = false
	egg_icon.z_index = 110
	get_tree().current_scene.add_child(egg_icon)
	var start := egg_icon.global_position
	var arc_peak := start.lerp(destination, 0.5) + Vector2(0.0, -48.0)
	var tween := egg_icon.create_tween()
	tween.tween_property(egg_icon, "global_position", arc_peak, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(egg_icon, "global_position", destination, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(egg_icon, "rotation", TAU, 0.32)
	tween.chain().tween_callback(egg_icon.queue_free)

## Shows the death-to-Pom resource transfer and the amount that was actually restored.
func _play_algae_restore_feedback(dying_unit: Unit, amount: float) -> void:
	if dying_unit != null and is_instance_valid(dying_unit) and _vfx != null:
		_vfx.play_line(global_position, dying_unit.global_position, 0.3, Color(1.0, 1.0, 1.0, 0.9), 2.5)
	show_floating_message("+%d Algae" % roundi(amount), Color(0.55, 1.0, 0.68, 1.0))

func _on_shrimp_adult_ingredient(ingredient: Resource, shrimp: MysidShrimp) -> void:
	shrimp_ingredient_dropped.emit(ingredient, shrimp)
