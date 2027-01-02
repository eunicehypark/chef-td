## Playable hero unit extending [Unit] with manual move orders, optional auto-chase, skill loadouts, revive timers, and stat layers.
##
## Manages [code]QWER[/code] active skills, [code]1234[/code] passive toggles, timed damage reflection,
## empowered AoE basic attacks, downed/revive state, and layered [StatModifier] recomputation.
class_name Hero
extends Unit

## Portrait used by the HUD and dialogue panels.
@export var portrait: Texture2D
## Projectile scene used when a hero's basic attack is ranged rather than direct melee.
@export var projectile_scene: PackedScene
## Movement speed in world pixels per second for manual orders and optional auto-chase.
@export var move_speed: float = 110.0
## Minimum distance to keep when auto-chasing an enemy.
@export var stop_distance: float = 36.0
## Arrival radius in pixels for snapping to a move-order target.
@export var move_arrive_threshold: float = 4.0
## When `true`, auto-chase only runs if no enemy is already in attack range.
@export var chase_only_when_no_target_in_range: bool = true
## Enables automatic movement toward enemies during combat when no manual move order is active.
@export var auto_chase_enemies: bool = false
## Prefers enemies further left on the board before breaking ties by distance.
@export var prefer_leftmost_target: bool = true

## Visual body node resolved from [code]Visuals/Body[/code] or legacy [code]Body[/code].
@onready var body: Node2D = _resolve_body_node()
## Optional animation player for attack, cast, and toggle animations.
@onready var anim_player: AnimationPlayer = get_node_or_null("AnimationPlayer") as AnimationPlayer
## Optional projectile spawn origin marker.
@onready var muzzle: Marker2D = get_node_or_null("Muzzle") as Marker2D
## Optional label displaying the downed revive countdown.
@onready var revive_label: Label = get_node_or_null("ReviveLabel") as Label

## Pool of skills the hero is allowed to equip.
@export var skill_pool: Array[SkillData] = []
## Equipped active skills (typically mapped to 1/2/3/4).
@export var active_skills: Array[SkillData] = []
## Equipped passive skills (typically mapped to 5/6/7/8).
@export var passive_skills: Array[SkillData] = []
## Inner margin in pixels when clamping the hero inside the board bounds.
@export var board_padding: float = 12.0 # Keeps the sprite from half-hanging off the edge
## Restricts movement and revival placement to the player's half of the board.
@export var restrict_to_player_half: bool = false

var _attack_tween: Tween
var _use_second_attack_animation_half: bool = false
## Runtime map of equipped passive IDs to their enabled state (`{ &"passive_id": bool }`).
var active_passives: Dictionary = {}

## Remaining full waves until a downed hero automatically revives.
var revive_waves_remaining: int = 0
var _home_pos: Vector2 = Vector2.ZERO
var _downed_pos: Vector2 = Vector2.ZERO
var _body_rest_position: Vector2 = Vector2.ZERO

# Manual move-order state (takes priority over auto-chase until arrived or cancelled)
var _has_move_order: bool = false
var _move_target_pos: Vector2 = Vector2.ZERO
var _move_target_cell: Vector2i = Vector2i(-1, -1)

# Timed reflect buff state
var _reflect_time_remaining: float = 0.0
var _reflect_ratio: float = 0.0
var _reflect_damage_type: UnitStats.DamageType = UnitStats.DamageType.MAGIC
var _reflect_reentry_guard: bool = false # Prevents infinite reflect loops

# Charge-based AoE % max-HP empowerment state
var _empowered_hits_remaining: int = 0
var _empowered_aoe_radius_px: float = 0.0
var _empowered_max_hp_pct: float = 0.0
var _empowered_damage_type: UnitStats.DamageType = UnitStats.DamageType.MAGIC
var _empowered_hit_vfx_scene: PackedScene = null
var _empowered_splash_guard: bool = false # Prevents re-entrant splash triggers

## Optional explicit [Board] reference; falls back to [method Unit.resolve_board].
var board: Board = null
var skill_vfx: SkillVfxController = null

## Emitted when the hero enters the downed state.
signal hero_died
## Emitted whenever [member resource] or its max/label changes.
signal resource_changed(current: float, max_val: float, res_name: String)
## Emitted whenever [member active_skills] or [member passive_skills] is updated.
signal skills_changed(active: Array[SkillData], passives: Array[SkillData])

## Runtime wrapper pairing a [StatModifier] with its remaining wave duration.
class ActiveStatModifier:
	extends RefCounted
	## Underlying stat modifier resource.
	var modifier: StatModifier
	## Remaining wave count (`-1` for run-long, `>0` decrements at wave end).
	var remaining_waves: int

## Hub/meta-level modifiers applied before active run modifiers.
var meta_modifiers: Array[StatModifier] = []
var _active_run_modifiers: Array[ActiveStatModifier] = []
## Run-scoped dish upgrade IDs already applied to this hero.
var applied_dish_upgrade_ids: Dictionary = {}

## Resolves the hero's visual body node, preferring [code]Visuals/Body[/code] over legacy [code]Body[/code].
func _resolve_body_node() -> Node2D:
	var visuals_body := get_node_or_null("Visuals/Body") as Node2D
	if visuals_body != null:
		return visuals_body
	return get_node_or_null("Body") as Node2D

## Initializes groups, board reference, duplicated stat layers, HP/resource state, and UI labels.
func _ready() -> void:
	target_group = &"enemies"
	if not is_in_group(&"hero"):
		add_to_group(&"hero")
	if not is_in_group(&"heroes"):
		add_to_group(&"heroes")

	_home_pos = global_position

	super._ready()
	if body != null:
		_body_rest_position = body.position
	skill_vfx = SkillVfxController.new()
	skill_vfx.name = "SkillVfxController"
	add_child(skill_vfx)
	if board == null:
		board = resolve_board() as Board

	_sync_lane_row_meta()
	_init_stat_layers()
	if body is AnimatedSprite2D:
		var animated_body := body as AnimatedSprite2D
		if animated_body.sprite_frames != null and animated_body.sprite_frames.has_animation(&"default"):
			animated_body.play(&"default")
		if not animated_body.animation_finished.is_connected(_on_body_animation_finished):
			animated_body.animation_finished.connect(_on_body_animation_finished)
	set_hp_value(float(stats.max_hp), false)
	unit_resource = stats.get_clamped_start_resource() if stats.has_method("get_clamped_start_resource") else clampf(stats.start_resource, 0.0, stats.max_resource)

	_sync_health_bar(true)
	_emit_resource_changed()
	_update_revive_label()

## Emits [signal resource_changed] using the current [member unit_resource] and [member stats] metadata.
func _emit_resource_changed() -> void:
	if stats == null:
		return
	resource_changed.emit(unit_resource, stats.max_resource, stats.unit_resource_name)
	_sync_health_bar(false)

func can_equip_skill(skill: SkillData) -> bool:
	if skill == null:
		return true
	if skill_pool.is_empty():
		return active_skills.has(skill) or passive_skills.has(skill)
	return skill_pool.has(skill)

func equip_active_skill(slot_index: int, skill: SkillData) -> bool:
	if slot_index < 0 or slot_index >= active_skills.size():
		return false
	if not can_equip_skill(skill):
		return false
	active_skills[slot_index] = skill
	skills_changed.emit(active_skills, passive_skills)
	return true

func equip_passive_skill(slot_index: int, skill: SkillData) -> bool:
	if slot_index < 0 or slot_index >= passive_skills.size():
		return false
	if not can_equip_skill(skill):
		return false

	var old_skill: SkillData = passive_skills[slot_index]
	passive_skills[slot_index] = skill

	if old_skill != null and old_skill != skill and old_skill.passive_id != &"":
		var still_equipped := false
		for s in passive_skills:
			if s != null and s.passive_id == old_skill.passive_id:
				still_equipped = true
				break
		if not still_equipped:
			active_passives.erase(old_skill.passive_id)
			_on_passive_unequipped(old_skill)

	skills_changed.emit(active_skills, passive_skills)
	return true

func swap_active_slots(index_a: int, index_b: int) -> void:
	if index_a < 0 or index_b < 0:
		return
	if index_a >= active_skills.size() or index_b >= active_skills.size():
		return
	if index_a == index_b:
		return
	var tmp: SkillData = active_skills[index_a]
	active_skills[index_a] = active_skills[index_b]
	active_skills[index_b] = tmp
	skills_changed.emit(active_skills, passive_skills)

func set_loadout(new_active: Array[SkillData], new_passives: Array[SkillData]) -> void:
	var prev_passives := passive_skills.duplicate()
	active_skills = new_active.duplicate()
	passive_skills = new_passives.duplicate()

	for old_skill in prev_passives:
		if old_skill == null or old_skill.passive_id == &"":
			continue
		var still_present := false
		for s in passive_skills:
			if s != null and s.passive_id == old_skill.passive_id:
				still_present = true
				break
		if not still_present:
			active_passives.erase(old_skill.passive_id)
			_on_passive_unequipped(old_skill)

	skills_changed.emit(active_skills, passive_skills)

func _on_passive_unequipped(_skill: SkillData) -> void:
	pass

func _sync_lane_row_meta(cell_override: Vector2i = Vector2i(-1, -1)) -> void:
	var target_board: Board = board if board != null else (resolve_board() as Board)
	if cell_override.y >= 0:
		set_meta(&"lane_row", cell_override.y)
		return
	if target_board != null and is_instance_valid(target_board):
		var cell := get_grid_cell(target_board)
		if cell.y >= 0:
			set_meta(&"lane_row", cell.y)

func order_move_to_cell(cell: Vector2i, world_pos: Vector2) -> void:
	if not can_act():
		return
	_move_target_cell = cell
	_move_target_pos = world_pos
	_has_move_order = true
	_sync_lane_row_meta(cell)

func cancel_move_order() -> void:
	_has_move_order = false
	_move_target_cell = Vector2i(-1, -1)

func has_move_order() -> bool:
	return _has_move_order

func _on_freeze_changed(frozen: bool) -> void:
	if frozen:
		cancel_move_order()
	if frozen and _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.pause()
	elif not frozen and _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.play()

func _physics_process(delta: float) -> void:
	if _reflect_time_remaining > 0.0:
		_reflect_time_remaining = maxf(0.0, _reflect_time_remaining - delta)
		if _reflect_time_remaining <= 0.0:
			_reflect_ratio = 0.0

	if is_downed:
		if global_position != _downed_pos:
			global_position = _downed_pos
		return

	if is_frozen or hp <= 0.0:
		return

	tick_regen(delta)

	if _has_move_order:
		var to_target: Vector2 = _move_target_pos - global_position
		var dist: float = to_target.length()
		var threshold: float = maxf(0.5, move_arrive_threshold)

		if dist <= threshold:
			global_position = _move_target_pos
			var completed_cell: Vector2i = _move_target_cell
			cancel_move_order()
			_clamp_hero_to_board()
			_sync_lane_row_meta(completed_cell)

			var target_board: Board = board if board != null else (resolve_board() as Board)
			if target_board != null and is_instance_valid(target_board):
				board = target_board
				if target_board.has_signal(&"hero_moved"):
					var player_id: int = int(target_board.get("LOCAL_PLAYER_ID")) if ("LOCAL_PLAYER_ID" in target_board) else 0
					target_board.emit_signal(&"hero_moved", player_id, completed_cell, global_position)
			return

		var step: float = minf(move_speed * delta, dist)
		global_position += (to_target / dist) * step
		_clamp_hero_to_board()
		return

	if not active_combat or not auto_chase_enemies:
		return

	if chase_only_when_no_target_in_range and _find_enemy_in_range() != null:
		return

	var closest: Node2D = _find_closest_enemy()
	if closest == null:
		return

	var to_enemy: Vector2 = closest.global_position - global_position
	if to_enemy.length() <= stop_distance:
		return

	global_position += to_enemy.normalized() * move_speed * delta
	_clamp_hero_to_board()
	_sync_lane_row_meta()

func _clamp_hero_to_board() -> void:
	var target_board: Board = board if board != null else (resolve_board() as Board)
	if target_board == null:
		return
	board = target_board

	var max_col: int = -1
	if restrict_to_player_half and target_board.cols > 0:
		max_col = maxi(0, int(float(target_board.cols) * 0.5) - 1)

	clamp_to_board(target_board, board_padding, max_col)

func _can_tick_resource_regen() -> bool:
	if stats == null:
		return false
	var combat_only: bool = bool(stats.get("resource_regen_combat_only")) if ("resource_regen_combat_only" in stats) else true
	if combat_only and not active_combat:
		return false
	var b: Board = board if board != null else (resolve_board() as Board)
	if combat_only and b != null and b.phase != Board.Phase.COMBAT:
		return false
	return true

func _get_resource_regen_rate() -> float:
	return stats.resource_regen if stats != null else 0.0

func _get_bonus_hp_regen() -> float:
	return 0.0

func _process_regen(delta: float) -> void:
	if is_frozen or stats == null:
		return

	var total_hp_regen := stats.hp_regen + _get_active_passive_regen() + _get_bonus_hp_regen()
	if total_hp_regen > 0.0 and hp < float(stats.max_hp):
		var before := hp
		var next_hp := minf(float(stats.max_hp), hp + total_hp_regen * delta)
		set_hp_value(next_hp, false)
		var healed := maxf(0.0, next_hp - before)
		if healed >= 0.5:
			_spawn_damage_number_heal(healed)
		notify_healed(healed)

	var res_regen := _get_resource_regen_rate()
	if res_regen != 0.0 and _can_tick_resource_regen() and stats.max_resource > 0.0:
		var next_res := clampf(unit_resource + res_regen * delta, 0.0, stats.max_resource)
		if not is_equal_approx(next_res, unit_resource):
			unit_resource = next_res
			_emit_resource_changed()

func notify_healed(_amount: float) -> void:
	pass

func spend_resource(cost: float) -> bool:
	if unit_resource < cost:
		return false
	unit_resource -= cost
	_emit_resource_changed()
	return true

func get_skill_resource_cost(skill: SkillData) -> float:
	if skill == null:
		return 0.0
	var max_resource := float(stats.max_resource) if stats != null else 0.0
	return skill.resolve_resource_cost(unit_resource, max_resource)

func can_cast_active_skill(skill: SkillData) -> bool:
	if skill == null or is_downed or is_frozen:
		return false
	var cost := get_skill_resource_cost(skill)
	if cost > 0.0 and unit_resource < cost:
		return false
	return true

## Returns progress for a skill-specific timer; subclasses can override this.
## The value is a normalized fraction from 0 to 1.
func get_skill_timer_progress(_skill: SkillData) -> Dictionary:
	return {}

func preview_skill_vfx(skill: SkillData, target_cell: Vector2i) -> void:
	if skill_vfx == null or skill == null:
		return
	skill_vfx.hide_directional_rect()
	var active_board := board if board != null else resolve_board() as Board
	if active_board == null or not active_board.is_valid_cell(target_cell):
		return
	var direction_cell := _cardinal_direction_to_cell(target_cell, active_board)
	if direction_cell == Vector2i.ZERO:
		return
	var direction := Vector2(direction_cell).normalized()
	var origin_cell := active_board.get_hero_cell()
	if not active_board.is_valid_cell(origin_cell):
		return
	var origin := active_board.cell_to_world_center(origin_cell)
	if skill.skill_id == &"water_hammer" or skill.behavior_id == &"water_hammer":
		var extra_length_cells := maxi(0, int(active_special_effects.get(&"water_hammer_length", 0)))
		var length_cells := 3.0 + float(extra_length_cells)
		var along_cell_size := active_board.cell_size.x if direction_cell.x != 0 else active_board.cell_size.y
		var across_cell_size := active_board.cell_size.y if direction_cell.x != 0 else active_board.cell_size.x
		var strike_cell := origin_cell + direction_cell
		var center_world := active_board.cell_to_world_center(strike_cell) if active_board.is_valid_cell(strike_cell) else origin + direction * along_cell_size
		center_world += direction * along_cell_size * float(extra_length_cells) * 0.5
		skill_vfx.show_directional_rect(center_world, direction, along_cell_size * length_cells, across_cell_size * 3.0)
	elif skill.skill_id == &"water_jet" or skill.behavior_id == &"water_jet":
		var edge_cell := Vector2i(active_board.cols - 1, origin_cell.y) if direction_cell.x > 0 else (Vector2i(0, origin_cell.y) if direction_cell.x < 0 else (Vector2i(origin_cell.x, active_board.rows - 1) if direction_cell.y > 0 else Vector2i(origin_cell.x, 0)))
		var edge := active_board.cell_to_world_center(edge_cell)
		var center_world := (origin + edge) * 0.5
		var length := absf((edge - origin).dot(direction))
		var width := active_board.cell_size.y * 0.55 if direction_cell.x != 0 else active_board.cell_size.x * 0.55
		skill_vfx.show_directional_rect(center_world, direction, maxf(length, 1.0), width)

func _cardinal_direction_to_cell(target_cell: Vector2i, active_board: Board) -> Vector2i:
	if active_board == null:
		return Vector2i.ZERO
	var origin_cell := active_board.get_hero_cell()
	if not active_board.is_valid_cell(origin_cell) or not active_board.is_valid_cell(target_cell):
		return Vector2i.ZERO
	var delta := target_cell - origin_cell
	if delta == Vector2i.ZERO:
		return Vector2i.ZERO
	if absi(delta.x) >= absi(delta.y):
		return Vector2i(signi(delta.x), 0)
	return Vector2i(0, signi(delta.y))

func clear_skill_vfx_preview() -> void:
	if skill_vfx != null:
		skill_vfx.hide_directional_rect()

func _find_closest_enemy() -> Node2D:
	var best: Node2D = null
	var best_dist_sq: float = INF

	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy: Unit = node as Unit
		if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree():
			continue
		if enemy.is_downed or enemy.hp <= 0.0:
			continue
		var dist_sq: float = global_position.distance_squared_to(enemy.global_position)
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best = enemy

	return best

func set_combat_active(enabled: bool) -> void:
	if is_downed:
		super.set_combat_active(false)
		return
	super.set_combat_active(enabled)

func _on_combat_state_changed(active: bool) -> void:
	if active:
		return
	_reset_attack_visual()

func _reset_attack_visual() -> void:
	if _base_attack_tween != null and _base_attack_tween.is_valid():
		_base_attack_tween.kill()
	_base_attack_tween = null
	if _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.kill()
	_attack_tween = null
	if body == null:
		return
	body.position = _body_rest_position
	if body is AnimatedSprite2D:
		var animated_body := body as AnimatedSprite2D
		if animated_body.sprite_frames != null and animated_body.sprite_frames.has_animation(&"default"):
			animated_body.play(&"default")

func _play_attack_animation(target: Node2D) -> void:
	var dir_x: float = signf(target.global_position.x - global_position.x)
	if dir_x == 0.0:
		dir_x = 1.0
	if body is AnimatedSprite2D:
		var animated_body := body as AnimatedSprite2D
		animated_body.flip_h = dir_x > 0.0
		if animated_body.sprite_frames != null and animated_body.sprite_frames.has_animation(&"attack"):
			var attack_animation: StringName = &"attack_alt" if _use_second_attack_animation_half and animated_body.sprite_frames.has_animation(&"attack_alt") else &"attack"
			_use_second_attack_animation_half = not _use_second_attack_animation_half
			animated_body.play(attack_animation)
			return

	if anim_player != null and anim_player.has_animation(&"attack"):
		anim_player.stop()
		anim_player.play(&"attack")
		return

	if body == null:
		return

	if _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.kill()

	var base_pos := body.position
	var lunge_pos: Vector2 = base_pos + Vector2(dir_x * 14.0, 0.0)

	body.position = base_pos
	_attack_tween = create_tween()
	_attack_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_attack_tween.tween_property(body, "position", lunge_pos, 0.08)
	_attack_tween.set_ease(Tween.EASE_IN)
	_attack_tween.tween_property(body, "position", base_pos, 0.14)

func _on_body_animation_finished() -> void:
	if not (body is AnimatedSprite2D):
		return
	var animated_body := body as AnimatedSprite2D
	if (animated_body.animation == &"attack" or animated_body.animation == &"attack_alt") and animated_body.sprite_frames != null and animated_body.sprite_frames.has_animation(&"default"):
		animated_body.play(&"default")

func _on_attack_timeout() -> void:
	if is_frozen or not active_combat or is_downed:
		return
	var target: Node2D = _find_enemy_in_range()
	if target == null:
		return
	_play_attack_animation(target)
	# Animated hero attacks already contain their own movement/pose. A second,
	# full-distance melee lunge moves the body toward the target and can leave it
	# visually offset when attack timing overlaps a phase change.
	var has_sprite_attack := false
	if body is AnimatedSprite2D:
		var animated_body := body as AnimatedSprite2D
		has_sprite_attack = animated_body.sprite_frames != null and animated_body.sprite_frames.has_animation(&"attack")
	if not has_sprite_attack:
		play_base_attack_tween(target)

	var dmg: int = stats.get_default_damage()
	var dmg_type: UnitStats.DamageType = stats.default_damage_type
	dmg = _modify_outgoing_damage(target, dmg, dmg_type)

	var attacked := false
	if projectile_scene != null:
		var proj: Node2D = projectile_scene.instantiate() as Node2D
		var origin: Vector2 = muzzle.global_position if muzzle != null else global_position
		proj.global_position = origin
		var dir: Vector2 = (target.global_position - origin).normalized()
		if proj.has_method("setup"):
			proj.setup(dir, dmg)
		if proj is Projectile:
			var typed_projectile := proj as Projectile
			typed_projectile.damage_type = dmg_type
			typed_projectile.source_owner = self
		get_tree().current_scene.add_child(proj)
		attacked = true
	elif target.has_method("take_damage"):
		if target.has_method("take_damage_from"):
			target.call("take_damage_from", self, dmg, dmg_type, true)
		else:
			target.take_damage(dmg, dmg_type)
		attacked = true

	if attacked:
		var hit_unit := target as Unit
		record_attack_landed(hit_unit)
		if projectile_scene == null:
			_try_apply_empowered_aoe(target, target.global_position)

func _is_better_enemy_candidate(candidate: Unit, current_best: Unit, best_x: float, best_dist_sq: float) -> bool:
	var dist_sq: float = global_position.distance_squared_to(candidate.global_position)
	if current_best == null:
		return true
	if prefer_leftmost_target:
		var x: float = candidate.global_position.x
		if x < best_x - 0.5:
			return true
		if absf(x - best_x) <= 0.5 and dist_sq < best_dist_sq:
			return true
		return false
	return dist_sq < best_dist_sq

func _find_enemy_in_range() -> Node2D:
	var target_board: Board = board if board != null else (resolve_board() as Board)
	var best: Unit = null
	var best_x: float = INF
	var best_dist_sq: float = INF
	var seen: Dictionary = {}

	if attack_area != null and attack_area.monitoring:
		for area in attack_area.get_overlapping_areas():
			var area_2d: Area2D = area as Area2D
			if area_2d == null:
				continue
			var enemy: Unit = _resolve_enemy_from_area(area_2d) as Unit
			if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree():
				continue
			if enemy.is_downed or enemy.hp <= 0.0:
				continue
			if not is_target_in_attack_range(enemy, target_board, attack_range):
				continue
			var id: int = enemy.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			var dist_sq: float = global_position.distance_squared_to(enemy.global_position)
			if _is_better_enemy_candidate(enemy, best, best_x, best_dist_sq):
				best = enemy
				best_x = enemy.global_position.x
				best_dist_sq = dist_sq

	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy: Unit = node as Unit
		if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree():
			continue
		if enemy.is_downed or enemy.hp <= 0.0:
			continue
		if not is_target_in_attack_range(enemy, target_board, attack_range):
			continue
		var id: int = enemy.get_instance_id()
		if seen.has(id):
			continue
		seen[id] = true
		var dist_sq: float = global_position.distance_squared_to(enemy.global_position)
		if _is_better_enemy_candidate(enemy, best, best_x, best_dist_sq):
			best = enemy
			best_x = enemy.global_position.x
			best_dist_sq = dist_sq

	return best

func _resolve_enemy_from_area(area: Area2D) -> Node2D:
	var candidate: Node = area.get_parent()
	while candidate != null:
		if candidate is Node2D and candidate.is_in_group("enemies"):
			return candidate as Node2D
		candidate = candidate.get_parent()
	return null

func _on_hp_depleted() -> void:
	_clear_active_skill_buffs()
	_enter_downed_state()

func activate_reflect(duration: float, ratio: float, dmg_type: UnitStats.DamageType = UnitStats.DamageType.MAGIC) -> void:
	if duration <= 0.0 or ratio <= 0.0:
		return
	_reflect_time_remaining = maxf(_reflect_time_remaining, duration)
	_reflect_ratio = maxf(_reflect_ratio, ratio)
	_reflect_damage_type = dmg_type

func notify_incoming_damage(amount: float, attacker: Node) -> void:
	if _reflect_reentry_guard or _reflect_time_remaining <= 0.0 or _reflect_ratio <= 0.0:
		return
	if attacker == null or not is_instance_valid(attacker) or attacker == self:
		return
	if not attacker.is_in_group(&"enemies"):
		return
	var enemy := attacker as Unit
	if enemy != null and (enemy.is_downed or enemy.hp <= 0.0):
		return

	var reflected := maxi(1, roundi(amount * _reflect_ratio))
	if attacker.has_method("take_damage"):
		_reflect_reentry_guard = true
		attacker.call("take_damage", reflected, _reflect_damage_type)
		_reflect_reentry_guard = false

func _try_apply_empowered_aoe(primary_target: Node, hit_pos: Vector2) -> void:
	if _empowered_splash_guard or _empowered_hits_remaining <= 0 or _empowered_max_hp_pct <= 0.0:
		return

	_empowered_splash_guard = true
	_empowered_hits_remaining -= 1

	var origin: Vector2 = hit_pos
	if primary_target is Node2D and is_instance_valid(primary_target):
		origin = (primary_target as Node2D).global_position

	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			continue
		if enemy.is_downed or enemy.hp <= 0.0:
			continue
		if enemy.global_position.distance_to(origin) > _empowered_aoe_radius_px:
			continue

		var max_hp_val: float = float(enemy.stats.max_hp) if enemy.stats != null else enemy.hp
		var bonus_dmg: int = maxi(1, roundi(max_hp_val * _empowered_max_hp_pct))
		enemy.take_damage(bonus_dmg, _empowered_damage_type)

	if _empowered_hit_vfx_scene != null and get_tree().current_scene != null:
		var vfx := _empowered_hit_vfx_scene.instantiate() as Node2D
		if vfx != null:
			vfx.global_position = origin
			get_tree().current_scene.add_child(vfx)

	if _empowered_hits_remaining <= 0:
		_empowered_max_hp_pct = 0.0
		_empowered_aoe_radius_px = 0.0
		_empowered_hit_vfx_scene = null

	_empowered_splash_guard = false

func _clear_active_skill_buffs() -> void:
	_reflect_time_remaining = 0.0
	_reflect_ratio = 0.0
	_empowered_hits_remaining = 0
	_empowered_aoe_radius_px = 0.0
	_empowered_max_hp_pct = 0.0
	_empowered_hit_vfx_scene = null

func _execute_hero_skill_override(_skill: SkillData, _target_cell: Vector2i, _active_board: Board) -> bool:
	return false

func execute_active_skill(skill: SkillData, target_cell: Vector2i, target_board: Board) -> void:
	if is_downed or is_frozen or skill == null:
		return

	var active_board: Board = target_board if target_board != null else (board if board != null else (resolve_board() as Board))
	if _execute_hero_skill_override(skill, target_cell, active_board):
		return

	if skill.resource_cost > 0.0 and not spend_resource(skill.resource_cost):
		return

	if skill.reflect_duration > 0.0 and skill.reflect_ratio > 0.0:
		activate_reflect(skill.reflect_duration, skill.reflect_ratio, skill.reflect_damage_type)

	if skill.empowered_hits > 0 and skill.empowered_max_hp_pct > 0.0:
		_empowered_hits_remaining = skill.empowered_hits
		_empowered_aoe_radius_px = maxf(16.0, skill.empowered_aoe_radius_px)
		_empowered_max_hp_pct = skill.empowered_max_hp_pct
		_empowered_damage_type = skill.empowered_damage_type
		_empowered_hit_vfx_scene = skill.empowered_hit_vfx_scene

	var affected_cells: Dictionary = _collect_skill_cells(skill, target_cell, active_board)
	var radius_px: float = 48.0
	if active_board != null and "cell_size" in active_board:
		var cs: Vector2 = active_board.get("cell_size")
		radius_px = maxf(cs.x, cs.y) * (0.65 + float(maxi(0, skill.aoe_radius_cells)))

	var center_world: Vector2 = global_position
	if active_board != null and active_board.has_method("cell_to_world_center") and target_cell.x >= 0 and target_cell.y >= 0:
		center_world = active_board.call("cell_to_world_center", target_cell)

	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			continue
		if enemy.is_downed or enemy.hp <= 0.0:
			continue

		var hit := false
		match skill.target_shape:
			AbilityData.TargetShape.GLOBAL:
				hit = true
			AbilityData.TargetShape.LANE:
				var row := _resolve_enemy_row(enemy, active_board)
				hit = (target_cell.y >= 0 and row == target_cell.y)
			AbilityData.TargetShape.TILE:
				if active_board != null and not affected_cells.is_empty():
					var e_cell := enemy.get_grid_cell(active_board)
					if e_cell.x >= 0 and e_cell.y >= 0 and affected_cells.has(e_cell):
						hit = true
				if not hit:
					hit = enemy.global_position.distance_to(center_world) <= radius_px

		if hit:
			if skill.damage > 0:
				var dmg := _modify_outgoing_damage(enemy, skill.damage, skill.damage_type)
				enemy.take_damage(dmg, skill.damage_type)
				record_attack_landed(enemy)
			if skill.freeze_duration > 0.0 and enemy.has_method("apply_freeze"):
				enemy.call("apply_freeze", skill.freeze_duration)

	if skill.heal_hero_amount > 0 and stats != null and hp < float(stats.max_hp):
		var before := hp
		var next_hp := minf(float(stats.max_hp), hp + float(skill.heal_hero_amount))
		set_hp_value(next_hp, true)
		notify_healed(maxf(0.0, next_hp - before))

	if skill.heal_towers_amount > 0:
		for node in get_tree().get_nodes_in_group(&"towers"):
			var tower := node as Unit
			if tower != null and is_instance_valid(tower) and not tower.is_downed and tower.stats != null:
				tower.set_hp_value(minf(float(tower.stats.max_hp), tower.hp + float(skill.heal_towers_amount)), true)

	_play_skill_cast_feedback(skill, center_world)

func _collect_skill_cells(skill: SkillData, target_cell: Vector2i, active_board: Board) -> Dictionary:
	var cells: Dictionary = {}
	if active_board == null or target_cell.x < 0 or target_cell.y < 0:
		return cells
	if skill.target_shape != AbilityData.TargetShape.TILE:
		return cells

	var r: int = maxi(0, skill.aoe_radius_cells)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := Vector2i(target_cell.x + dx, target_cell.y + dy)
			if c.x >= 0 and c.y >= 0 and c.x < active_board.cols and c.y < active_board.rows:
				cells[c] = true
	return cells

func _resolve_enemy_row(enemy: Unit, active_board: Board) -> int:
	if "lane_row" in enemy:
		return int(enemy.get("lane_row"))
	if active_board != null:
		var c := enemy.get_grid_cell(active_board)
		if c.y >= 0:
			return c.y
	return -1

func _play_skill_cast_feedback(skill: SkillData, world_pos: Vector2) -> void:
	if skill != null and skill.cast_vfx_scene != null and get_tree().current_scene != null:
		var vfx := skill.cast_vfx_scene.instantiate() as Node2D
		if vfx != null:
			vfx.global_position = world_pos
			get_tree().current_scene.add_child(vfx)

	if skill != null and skill.cast_animation != &"" and anim_player != null and anim_player.has_animation(skill.cast_animation):
		anim_player.stop()
		anim_player.play(skill.cast_animation)
		return

	if body == null:
		return
	if _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.kill()
	_attack_tween = create_tween()
	_attack_tween.tween_property(body, "modulate", Color(1.35, 1.25, 1.6, 1.0), 0.08)
	_attack_tween.tween_property(body, "modulate", Color.WHITE, 0.18)

func on_passive_toggled(skill: SkillData, enabled: bool) -> void:
	if is_downed:
		return
	if skill != null and skill.passive_id != &"":
		active_passives[skill.passive_id] = enabled
		if skill.toggle_animation != &"" and anim_player != null and anim_player.has_animation(skill.toggle_animation):
			anim_player.stop()
			anim_player.play(skill.toggle_animation)

func is_passive_active(passive_id: StringName) -> bool:
	return bool(active_passives.get(passive_id, false))

func _get_active_passive_regen() -> float:
	var total := 0.0
	for skill in passive_skills:
		if skill == null or skill.passive_id == &"":
			continue
		if is_passive_active(skill.passive_id) and skill.passive_regen_per_sec > 0.0:
			total += skill.passive_regen_per_sec
	return total

func get_hover_summary() -> String:
	var base: String = super.get_hover_summary()
	var lines := PackedStringArray([base])
	lines.append("Status: %s" % ("DOWNED" if is_downed else ("FROZEN" if is_frozen else "ACTIVE")))

	if stats != null and stats.max_resource > 0.0:
		var res_name: String = stats.unit_resource_name if stats.unit_resource_name != "" else "Resource"
		lines.append("%s: %d / %d" % [res_name, roundi(unit_resource), roundi(stats.max_resource)])

	if _empowered_hits_remaining > 0:
		lines.append("Empowered Hits: %d" % _empowered_hits_remaining)
	if _reflect_time_remaining > 0.0:
		lines.append("Reflecting: %.1fs" % _reflect_time_remaining)

	var mod_summary: String = get_modifier_summary()
	if mod_summary != "":
		lines.append(mod_summary)

	return "\n".join(lines)

func _modify_outgoing_damage(_target: Node, base_damage: int, _dmg_type: UnitStats.DamageType) -> int:
	var mult := 1.0
	for skill in passive_skills:
		if skill == null or skill.passive_id == &"":
			continue
		if is_passive_active(skill.passive_id) and skill.passive_damage_mult > 0.0:
			mult *= skill.passive_damage_mult
	return maxi(1, roundi(float(base_damage) * mult))

func _enter_downed_state() -> void:
	_clear_active_skill_buffs()
	cancel_move_order()
	is_downed = true
	revive_waves_remaining = 2
	set_combat_active(false)
	hero_died.emit()

	remove_from_group(&"hero")
	if is_in_group(&"heroes"):
		remove_from_group(&"heroes")

	var crystal: Node2D = get_tree().get_first_node_in_group(&"crystal") as Node2D
	_downed_pos = (crystal.global_position + Vector2(-48.0, 0.0)) if crystal != null else _home_pos
	global_position = _downed_pos

	modulate = Color(0.6, 0.6, 0.6, 0.5)
	_update_revive_label()

func on_wave_ended() -> void:
	tick_wave_modifiers(true)
	if not is_downed:
		return
	revive_waves_remaining -= 1
	if revive_waves_remaining <= 0:
		revive()
	else:
		_update_revive_label()

func revive() -> void:
	_clear_active_skill_buffs()
	cancel_move_order()
	is_downed = false
	revive_waves_remaining = 0
	_downed_pos = Vector2.ZERO
	set_hp_value(float(stats.max_hp), false)

	if _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.kill()

	add_to_group(&"hero")
	add_to_group(&"heroes")
	modulate = Color.WHITE
	if body != null:
		body.modulate = Color.WHITE
		body.position = Vector2.ZERO

	_update_revive_label()

	var target_board: Board = board if board != null else (resolve_board() as Board)
	if target_board != null:
		board = target_board
		var revive_col: int = 1
		if restrict_to_player_half and target_board.cols > 0:
			revive_col = mini(revive_col, maxi(0, int(float(target_board.cols) * 0.5) - 1))
		global_position = target_board.cell_to_world_center(Vector2i(revive_col, int(float(target_board.rows) * 0.5)))
		_clamp_hero_to_board()
		_sync_lane_row_meta()

func _update_revive_label() -> void:
	if revive_label == null:
		return
	if not is_downed:
		revive_label.visible = false
		revive_label.text = ""
		return
	var suffix: String = "wave" if revive_waves_remaining == 1 else "waves"
	revive_label.text = "Reviving in %d %s" % [revive_waves_remaining, suffix]
	revive_label.visible = true

func _init_stat_layers() -> void:
	if stats == null:
		stats = UnitStats.new()
		stats.max_hp = 250
		stats.attack_damage = 35
		stats.attack_range = 90.0
	else:
		stats = stats.duplicate(true) as UnitStats
	base_stats = stats.duplicate(true) as UnitStats
	recompute_stats(false)

func set_meta_modifiers(mods: Array[StatModifier], preserve_hp_ratio: bool = true) -> void:
	meta_modifiers.clear()
	for mod in mods:
		if mod != null:
			meta_modifiers.append(mod)
	recompute_stats(preserve_hp_ratio)

func add_run_modifiers(mods: Array[StatModifier], preserve_hp_ratio: bool = true) -> void:
	for mod in mods:
		if mod == null:
			continue
		var entry := ActiveStatModifier.new()
		entry.modifier = mod
		entry.remaining_waves = mod.duration_waves
		_active_run_modifiers.append(entry)
	recompute_stats(preserve_hp_ratio)

func tick_wave_modifiers(preserve_hp_ratio: bool = true) -> void:
	var changed: bool = false
	for i in range(_active_run_modifiers.size() - 1, -1, -1):
		var entry: ActiveStatModifier = _active_run_modifiers[i]
		if entry.remaining_waves > 0:
			entry.remaining_waves -= 1
			changed = true
			if entry.remaining_waves <= 0:
				_active_run_modifiers.remove_at(i)
	if changed:
		recompute_stats(preserve_hp_ratio)

## Rebuilds [member stats] from [member base_stats] plus meta, run, and dish modifiers.
func recompute_stats(preserve_hp_ratio: bool = true) -> void:
	if base_stats == null:
		return

	var prev_max_hp: int = maxi(1, stats.max_hp if stats != null else base_stats.max_hp)
	var hp_ratio: float = clampf(hp / float(prev_max_hp), 0.0, 1.0) if preserve_hp_ratio else 1.0

	var next_stats: UnitStats = base_stats.duplicate(true) as UnitStats
	var flat_sums: Dictionary = {}
	var pct_sums: Dictionary = {}

	for mod in meta_modifiers:
		_accumulate_modifier(mod, flat_sums, pct_sums)
	for entry in _active_run_modifiers:
		_accumulate_modifier(entry.modifier, flat_sums, pct_sums)
	for mod in active_modifiers:
		_accumulate_modifier(mod, flat_sums, pct_sums)

	next_stats.max_hp = maxi(1, roundi(_apply_stat_math(float(base_stats.max_hp), &"max_hp", flat_sums, pct_sums)))
	next_stats.hp_regen = maxf(0.0, _apply_stat_math(base_stats.hp_regen, &"hp_regen", flat_sums, pct_sums))
	next_stats.max_resource = maxf(0.0, _apply_stat_math(base_stats.max_resource, &"max_resource", flat_sums, pct_sums))
	next_stats.resource_regen = _apply_stat_math(base_stats.resource_regen, &"resource_regen", flat_sums, pct_sums)
	next_stats.attack_damage = maxi(1, roundi(_apply_stat_math(float(base_stats.attack_damage), &"attack_damage", flat_sums, pct_sums)))
	next_stats.magic_damage = maxi(0, roundi(_apply_stat_math(float(base_stats.magic_damage), &"magic_damage", flat_sums, pct_sums)))
	next_stats.attack_range = maxf(16.0, _apply_stat_math(base_stats.attack_range, &"attack_range", flat_sums, pct_sums))
	next_stats.armor = maxf(0.0, _apply_stat_math(base_stats.armor, &"armor", flat_sums, pct_sums))
	next_stats.magic_resist = maxf(0.0, _apply_stat_math(base_stats.magic_resist, &"magic_resist", flat_sums, pct_sums))

	stats = next_stats
	attack_range = stats.attack_range

	if preserve_hp_ratio and not is_downed:
		set_hp_value(clampf(hp_ratio * float(stats.max_hp), 1.0, float(stats.max_hp)), false)
	elif not is_downed:
		set_hp_value(float(stats.max_hp), false)

	unit_resource = clampf(unit_resource, 0.0, stats.max_resource)
	_sync_health_bar(true)
	_emit_resource_changed()

func get_modifier_summary() -> String:
	var lines := PackedStringArray()
	if not meta_modifiers.is_empty():
		var meta_count: int = 0
		for mod in meta_modifiers:
			if mod != null:
				meta_count += 1
		if meta_count > 0:
			lines.append("Hub Upgrades: %d" % meta_count)
	if not _active_run_modifiers.is_empty():
		lines.append("Active Buffs:")
		for entry in _active_run_modifiers:
			if entry == null or entry.modifier == null:
				continue
			var mod: StatModifier = entry.modifier
			var label: String = mod.source_label if mod.source_label != "" else String(mod.stat_name)
			lines.append("• %s (%s) — %s" % [label, _format_modifier_value(mod), _format_modifier_duration(entry.remaining_waves)])
	return "\n".join(lines)

func _format_modifier_value(mod: StatModifier) -> String:
	match mod.operation:
		StatModifier.Operation.MULTIPLY_PCT:
			return "%+.0f%%" % (mod.value * 100.0)
		StatModifier.Operation.ADD_FLAT:
			if is_equal_approx(mod.value, roundf(mod.value)):
				return "%+d" % roundi(mod.value)
			return "%+.1f" % mod.value
		_:
			return str(mod.value)

func _format_modifier_duration(remaining_waves: int) -> String:
	if remaining_waves < 0:
		return "Run"
	if remaining_waves == 1:
		return "1 wave"
	return "%d waves" % remaining_waves

func _accumulate_modifier(mod: StatModifier, flat_sums: Dictionary, pct_sums: Dictionary) -> void:
	if mod == null or mod.stat_name == &"":
		return
	match mod.operation:
		StatModifier.Operation.ADD_FLAT:
			flat_sums[mod.stat_name] = float(flat_sums.get(mod.stat_name, 0.0)) + mod.value
		StatModifier.Operation.MULTIPLY_PCT:
			pct_sums[mod.stat_name] = float(pct_sums.get(mod.stat_name, 0.0)) + mod.value

func _apply_stat_math(base_val: float, stat_name: StringName, flat_sums: Dictionary, pct_sums: Dictionary) -> float:
	var flat_val: float = float(flat_sums.get(stat_name, 0.0))
	var pct_val: float = float(pct_sums.get(stat_name, 0.0))
	var mult: float = maxf(0.0, 1.0 + pct_val)
	return (base_val + flat_val) * mult

func has_dish_upgrade(dish: DishData, skill_id: StringName = &"") -> bool:
	return get_dish_upgrade_count(dish, skill_id) > 0

func get_dish_upgrade_count(dish: DishData, skill_id: StringName = &"") -> int:
	if dish == null or not dish.is_skill_upgrade_dish():
		return 0
	var dish_key := dish.uid if dish.uid != "" else dish.resource_path
	if dish_key == "":
		return 0
	if skill_id != &"":
		if not dish.supports_skill_upgrade(skill_id):
			return 0
		var key := _dish_upgrade_tracking_key(dish, skill_id)
		var applied: Variant = applied_dish_upgrade_ids.get(key, null)
		if applied == null and dish.upgrade_skill_id == skill_id:
			applied = applied_dish_upgrade_ids.get(dish_key, 0) # Preserve old single-target snapshots.
		return int(applied) if applied is int or applied is float else (1 if applied == true else 0)
	var total := 0
	for supported_skill_id in dish.get_upgrade_skill_ids():
		total += get_dish_upgrade_count(dish, supported_skill_id)
	return total

func _dish_upgrade_tracking_key(dish: DishData, skill_id: StringName) -> String:
	var dish_key := dish.uid if dish.uid != "" else dish.resource_path
	if dish.get_upgrade_skill_ids().size() == 1:
		return dish_key
	return "%s::%s" % [dish_key, String(skill_id)]

func apply_dish(dish: DishData, selected_skill_id: StringName = &"") -> void:
	if dish == null:
		return
	if not dish.is_skill_upgrade_dish():
		super.apply_dish(dish)
		return
	if selected_skill_id == &"":
		selected_skill_id = dish.upgrade_skill_id
		if selected_skill_id == &"":
			var supported_ids := dish.get_upgrade_skill_ids()
			if supported_ids.size() == 1:
				selected_skill_id = supported_ids[0]
	if not dish.supports_skill_upgrade(selected_skill_id):
		return
	if has_dish_upgrade(dish, selected_skill_id) and not dish.upgrade_stackable:
		return
	super.apply_dish(dish, selected_skill_id)
	var key := _dish_upgrade_tracking_key(dish, selected_skill_id)
	if key != "":
		applied_dish_upgrade_ids[key] = get_dish_upgrade_count(dish, selected_skill_id) + 1

func clear_run_modifiers(preserve_hp_ratio: bool = false) -> void:
	_clear_active_skill_buffs()
	_active_run_modifiers.clear()
	active_special_effects.clear()
	applied_dish_upgrade_ids.clear()
	recompute_stats(preserve_hp_ratio)
