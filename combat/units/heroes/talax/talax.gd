## Talax hero controller: water-based secondary resource, drying/osmosis/siphon passives, and skill overrides.
class_name Talax
extends Hero

signal water_spent(amount: float)

const WATER_HIGH_THRESHOLD := 0.50
const WATER_LOW_THRESHOLD := 0.10
const DRY_OUT_MAX_HP_PCT_PER_SEC := 0.1

const PASSIVE_BIGGER_GAUNTLETS := &"bigger_gauntlets"
const PASSIVE_OSMOSIS := &"osmosis"
const PASSIVE_WATER_GANG := &"water_gang"
const PASSIVE_I_SUCK := &"i_suck"

## Fallback water cap only; tune max_resource, start_resource, resource_regen, and HP in talax_stats.tres.
@export var max_water: float = 200.0
## Talax-only tuning: fraction of target HP dealt on third-hit procs.
@export var third_hit_hp_ratio: float = 0.15
## Talax-only tuning: damage dealt per point of water consumed by Water Hammer.
@export var water_hammer_damage_per_water: float = 1.0
## Talax-only tuning: dash distance in pixels for Water Jet.
@export var water_jet_dash_distance_px: float = 180.0
## Talax-only tuning: fraction of enemy max HP dealt along the Water Jet path.
@export var water_jet_max_hp_pct: float = 0.25
## Talax-only tuning: knockback distance in pixels for Water You Doing.
@export var wave_knockback_px: float = 140.0
## Talax-only tuning: stun duration in seconds for Water You Doing.
@export var wave_stun_duration: float = 1.0
## Talax-only tuning: stun duration in seconds for Water Hammer.
@export var hammer_stun_duration: float = 1.0
## Talax-only tuning: interval in seconds between I Suck siphon ticks.
@export var siphon_interval: float = 5.0

var water: float = 0.0
var _water_jet_dashing: bool = false
var _water_jet_dash_tween: Tween = null
var _water_jet_drag_offsets: Dictionary = {}
var _water_jet_drag_board: Board = null

var _moisturized_timer: float = 0.0
var _moisturized_bonus_regen: float = 0.0
var _moisturized_flat_reduction: float = 0.0

var _siphon_timer: float = 0.0
var _base_siphon_interval: float = 5.0
var _osmosis_shield_target: Unit = null

var _bonus_max_hp_from_water_gang: float = 0.0
var _applied_water_gang_max_hp: int = 0
var _splash_guard: bool = false
var _siphon_guard: bool = false

## Returns the active water cap from [member stats].max_resource when available.
func _water_cap() -> float:
	if stats != null and stats.max_resource > 0.0:
		return stats.max_resource
	return maxf(0.0, max_water)

## Syncs initial water with [member Hero.resource] and hooks unit-defeat tracking.
func _ready() -> void:
	resource_bar_color = Color(0.10, 0.85, 1.0, 0.95)
	_base_siphon_interval = siphon_interval
	super._ready()
	var cap := _water_cap()
	if cap > 0.0:
		max_water = cap
	water = clampf(unit_resource, 0.0, cap) if cap > 0.0 else 0.0
	_sync_water_resource()
	_connect_death_tracking()

## Mirrors [member water] into [member Hero.unit_resource] and emits [signal Hero.resource_changed].
func _sync_water_resource() -> void:
	var cap := _water_cap()
	unit_resource = clampf(water, 0.0, cap) if cap > 0.0 else water
	var res_name := stats.unit_resource_name if (stats != null and stats.unit_resource_name != "") else "Water"
	resource_changed.emit(unit_resource, cap, res_name)

## Applies a signed water delta from events, optionally allowing osmosis overflow.
func apply_event_water_delta(delta_water: float, allow_osmosis: bool = false) -> void:
	if delta_water > 0.0:
		gain_water(delta_water, allow_osmosis)
	elif delta_water < 0.0:
		water = maxf(0.0, water + delta_water)
		_sync_water_resource()

## Connects to [signal SceneTree.node_removed] to award water from nearby defeats.
func _connect_death_tracking() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var cb := Callable(self, "_on_any_unit_tree_exiting")
	if not tree.node_removed.is_connected(cb):
		tree.node_removed.connect(cb)

## Grants 5% of a defeated nearby unit's max HP as water (no osmosis overflow).
func _on_any_unit_tree_exiting(node: Node) -> void:
	var unit := node as Unit
	if unit == null or unit == self:
		return
	if unit.hp > 0.0 and not unit.is_downed:
		return
	if unit is Node2D and (unit as Node2D).global_position.distance_to(global_position) <= _cells_to_px(2.0):
		var max_hp_val := float(unit.stats.max_hp) if unit.stats != null else 0.0
		if max_hp_val > 0.0:
			gain_water(max_hp_val * 0.05, false)

## Runs combat-gated water regen, drying damage, buff timers, shield decay, and siphon ticks.
func _physics_process(delta: float) -> void:
	if _water_jet_dashing:
		_update_water_jet_drag_targets()
		return
	super._physics_process(delta)
	if is_downed or is_frozen or hp <= 0.0 or not active_combat:
		return
	if board != null and board.phase != Board.Phase.COMBAT:
		return

	var regen_rate := stats.resource_regen if stats != null else 0.0
	if regen_rate > 0.0:
		gain_water(regen_rate * delta, true)
	var gelatinous_water_stacks := int(active_special_effects.get(&"gelatinous_water_regen", 0))
	if stats != null and is_passive_active(PASSIVE_WATER_GANG) and gelatinous_water_stacks > 0:
		gain_water(float(stats.max_hp) * 0.005 * gelatinous_water_stacks * delta, true)

	if _moisturized_timer > 0.0:
		_moisturized_timer = maxf(0.0, _moisturized_timer - delta)
		if _moisturized_timer <= 0.0:
			_moisturized_bonus_regen = 0.0
			_moisturized_flat_reduction = 0.0

	var cap := _water_cap()
	if cap > 0.0 and (water / cap) < WATER_LOW_THRESHOLD and stats != null:
		var dry_dmg := float(stats.max_hp) * DRY_OUT_MAX_HP_PCT_PER_SEC * delta
		set_hp_value(hp - dry_dmg, true)

	if _osmosis_shield_target != null and is_instance_valid(_osmosis_shield_target):
		if _osmosis_shield_target.osmosis_shield <= 0.0:
			_osmosis_shield_target = null
			if skill_vfx != null:
				skill_vfx.clear_shield_visual()
		elif skill_vfx != null:
			skill_vfx.set_shield_visual(_osmosis_shield_target, _osmosis_shield_target.osmosis_shield, self)

	if is_passive_active(PASSIVE_I_SUCK):
		_siphon_timer += delta
		if _siphon_timer >= siphon_interval:
			_siphon_timer -= siphon_interval
			_execute_i_suck_siphon()

## Adds high-water HP regen and Moisturized bonus regen on top of [Hero] bonuses.
func _get_bonus_hp_regen() -> float:
	var cap := _water_cap()
	var ratio := (water / cap) if cap > 0.0 else 0.0
	var high_water_regen := (cap * 0.10) if ratio > WATER_HIGH_THRESHOLD else 0.0
	return high_water_regen + _moisturized_bonus_regen

## Ticks [Hero] regen, feeds Water Gang scaling from heals, and keeps [member water] aligned.
func _process_regen(delta: float) -> void:
	super._process_regen(delta)
	if not is_equal_approx(unit_resource, water):
		_sync_water_resource()

## Exposes Talax's passive siphon and temporary buff timers to the skill bar.
func get_skill_timer_progress(skill: SkillData) -> Dictionary:
	if skill == null:
		return {}
	var key := _resolve_skill_key(skill)
	if key == &"i_suck" and is_passive_active(PASSIVE_I_SUCK) and siphon_interval > 0.0:
		return {"active": true, "progress": clampf(_siphon_timer / siphon_interval, 0.0, 1.0)}
	if key == &"moisturized" and _moisturized_timer > 0.0:
		return {"active": true, "progress": clampf(_moisturized_timer / 3.0, 0.0, 1.0)}
	return {}

## Forwards external heals into Water Gang max-HP scaling.
func notify_healed(amount: float) -> void:
	_apply_water_gang_from_heal(amount)

## Applies Moisturized flat reduction before delegating reflect checks to [Hero].
func notify_incoming_damage(amount: float, attacker: Node) -> void:
	super.notify_incoming_damage(maxf(0.0, amount - _moisturized_flat_reduction), attacker)

func _apply_water_gang_from_heal(amount: float) -> void:
	if amount <= 0.0 or not is_passive_active(PASSIVE_WATER_GANG):
		return
	_bonus_max_hp_from_water_gang += amount * 0.10
	recompute_stats(true)

## Layers Water Gang bonus max HP after [Hero.recompute_stats] without clobbering [member stats].max_resource.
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
		
## Gains passive water up to the cap without triggering Osmosis overflow.
func gain_water_passive(amount: float) -> void:
	var cap := _water_cap()
	if amount <= 0.0 or cap <= 0.0:
		return
	water = minf(cap, water + amount)
	_sync_water_resource()

## Gains water up to the cap, redirecting overflow into an Osmosis shield when active.
func gain_water(amount: float, allow_osmosis: bool = true) -> void:
	var cap := _water_cap()
	if amount <= 0.0 or cap <= 0.0:
		return
	if water >= cap:
		if allow_osmosis and is_passive_active(PASSIVE_OSMOSIS):
			_redirect_water_to_osmosis_shield(amount)
		return

	var next_water := water + amount
	if next_water > cap:
		var overflow := next_water - cap
		water = cap
		if allow_osmosis and is_passive_active(PASSIVE_OSMOSIS):
			_redirect_water_to_osmosis_shield(overflow)
	else:
		water = next_water
	_sync_water_resource()

## Spends [param amount] of water if available and syncs the resource bar.
func spend_resource(amount: float) -> bool:
	if amount <= 0.0:
		return true
	if water < amount:
		return false
	water -= amount
	_sync_water_resource()
	water_spent.emit(amount)
	return true

func _consume_all_water() -> float:
	var consumed := maxf(0.0, water)
	if consumed <= 0.0:
		return 0.0
	water = 0.0
	_sync_water_resource()
	water_spent.emit(consumed)
	return consumed

## Prevents normal movement and actions while a Water Jet dash is in progress.
func can_act() -> bool:
	return not _water_jet_dashing and super.can_act()

func _redirect_water_to_osmosis_shield(amount: float) -> void:
	var ally := _find_nearest_ally()
	if ally == null:
		return
	_osmosis_shield_target = ally
	var visited: Array[Unit] = []
	var previous_target: Unit = self
	var chain_count := int(active_special_effects.get(&"osmosis_shield_chain", 0))
	for chain_index in range(chain_count + 1):
		if ally == null:
			break
		_apply_osmosis_shield(ally, amount, previous_target)
		visited.append(ally)
		previous_target = ally
		if chain_index < chain_count:
			ally = _find_nearest_ally_from(ally.global_position, visited)

func _apply_osmosis_shield(ally: Unit, amount: float, source: Unit) -> void:
	if ally == null or not is_instance_valid(ally):
		return
	var current_shield: float = float(ally.get("osmosis_shield")) if "osmosis_shield" in ally else 0.0
	var new_shield := current_shield + amount
	if ally.has_method("set_shield"):
		ally.call("set_shield", new_shield)
	elif "osmosis_shield" in ally:
		ally.set("osmosis_shield", new_shield)
		ally.set_meta(&"osmosis_shield", new_shield)
	if skill_vfx != null:
		var source_position := source.global_position if source != null and is_instance_valid(source) else global_position
		skill_vfx.play_line(source_position, ally.global_position, 0.35, Color(0.25, 0.82, 1.0, 0.55), 2.0)
		skill_vfx.set_shield_visual(ally, new_shield, self)

func can_reduce_skill_cooldown(skill_id: StringName) -> bool:
	if skill_id == PASSIVE_I_SUCK:
		for skill in passive_skills:
			if skill != null and skill.passive_id == PASSIVE_I_SUCK:
				return true
		return false
	for skill in active_skills:
		if skill == null or skill.cooldown <= 0.0:
			continue
		var candidate_id := skill.skill_id if skill.skill_id != &"" else skill.behavior_id
		if candidate_id == skill_id:
			return true
	return false

func apply_skill_cooldown_reduction(skill_id: StringName, reduction_fraction: float) -> bool:
	if not can_reduce_skill_cooldown(skill_id):
		return false
	var effect_key := StringName("skill_cooldown_reduction_%s" % String(skill_id))
	var current_reduction := clampf(float(active_special_effects.get(effect_key, 0.0)), 0.0, 0.9)
	if current_reduction >= 0.9:
		return false
	var reduction := minf(0.9, current_reduction + clampf(reduction_fraction, 0.0, 0.9))
	active_special_effects[effect_key] = reduction
	if skill_id == PASSIVE_I_SUCK:
		siphon_interval = maxf(0.1, _base_siphon_interval * (1.0 - reduction))
	return true

func get_skill_cooldown_multiplier(skill_id: StringName) -> float:
	var effect_key := StringName("skill_cooldown_reduction_%s" % String(skill_id))
	var reduction := clampf(float(active_special_effects.get(effect_key, 0.0)), 0.0, 0.9)
	return 1.0 - reduction

func _find_nearest_ally() -> Unit:
	return _find_nearest_ally_from(global_position, [])

func _find_nearest_ally_from(origin: Vector2, excluded: Array[Unit]) -> Unit:
	var best: Unit = null
	var best_dist_sq := INF
	for group_name in [&"towers", &"heroes", &"crystal"]:
		for node in get_tree().get_nodes_in_group(group_name):
			var unit := node as Unit
			if unit == null or unit == self or excluded.has(unit) or not is_instance_valid(unit) or unit.is_downed or unit.hp <= 0.0:
				continue
			var d := origin.distance_squared_to(unit.global_position)
			if d < best_dist_sq:
				best_dist_sq = d
				best = unit
	return best

## Consumes 10% of current water for Bigger Gauntlets splash damage around the basic-attack target.
func _on_attack_timeout() -> void:
	if is_frozen or not active_combat or is_downed:
		return
	var target: Node2D = _find_enemy_in_range()
	if target == null:
		return

	var gauntlet_splash_dmg := 0
	if is_passive_active(PASSIVE_BIGGER_GAUNTLETS) and water > 0.0:
		var consumed := water * 0.10
		if spend_resource(consumed):
			gauntlet_splash_dmg = maxi(1, roundi(consumed))

	super._on_attack_timeout()

	if gauntlet_splash_dmg > 0 and not _splash_guard:
		_splash_guard = true
		var radius_px := _cells_to_px(1.0)
		for node in get_tree().get_nodes_in_group(&"enemies"):
			var enemy := node as Unit
			if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
				continue
			if enemy.global_position.distance_to(target.global_position) <= radius_px:
				enemy.take_damage(gauntlet_splash_dmg, UnitStats.DamageType.MAGIC)
		_splash_guard = false

func _resolve_skill_key(skill: SkillData) -> StringName:
	if skill == null:
		return &""
	if "skill_id" in skill and skill.skill_id != &"":
		return skill.skill_id
	if "behavior_id" in skill and skill.behavior_id != &"":
		return skill.behavior_id
	return StringName(skill.resource_name.to_lower())

func get_skill_resource_cost(skill: SkillData) -> float:
	match _resolve_skill_key(skill):
		&"water_hammer", &"water_you_doing":
			return maxf(0.0, water)
		&"moisturized":
			return _water_cap() * 0.25
		&"water_jet":
			return 100.0
		_:
			return super.get_skill_resource_cost(skill)

## Overrides custom Talax active skills; returns false to fall back to [Hero].
func _execute_hero_skill_override(skill: SkillData, target_cell: Vector2i, active_board: Board) -> bool:
	match _resolve_skill_key(skill):
		&"water_hammer":
			_cast_water_hammer(skill, target_cell, active_board)
			return true
		&"moisturized":
			_cast_moisturized(skill)
			return true
		&"water_jet":
			_cast_water_jet(skill, target_cell, active_board)
			return true
		&"water_you_doing":
			_cast_water_you_doing(skill, active_board)
			return true
		_:
			return false

## Tears down passive-specific timers and shields when unequipped.
func _on_passive_unequipped(skill: SkillData) -> void:
	if skill == null:
		return
	match skill.passive_id:
		PASSIVE_I_SUCK:
			_siphon_timer = 0.0
		PASSIVE_OSMOSIS:
			_osmosis_shield_target = null
			if skill_vfx != null:
				skill_vfx.clear_shield_visual()

func _cast_water_hammer(skill: SkillData, target_cell: Vector2i, active_board: Board) -> void:
	var b: Board = active_board if active_board != null else board
	var direction_cell := _cardinal_direction_to_cell(target_cell, b)
	if direction_cell == Vector2i.ZERO:
		return
	var direction := Vector2(direction_cell).normalized()
	var consumed := _consume_all_water()
	if consumed <= 0.0:
		return

	var strike_cell := b.get_hero_cell() + direction_cell if b != null else Vector2i(-1, -1)
	var axis_cell_size := b.cell_size.x if b != null and direction_cell.x != 0 else (b.cell_size.y if b != null else 96.0)
	var base_center := b.cell_to_world_center(strike_cell) if b != null and b.is_valid_cell(strike_cell) else global_position + direction * axis_cell_size
	_perform_water_hammer_strike(skill, b, consumed, base_center, 0, direction, direction)
	var extra_hit_count := maxi(0, int(active_special_effects.get(&"water_hammer_echo", 0)))
	var previous_offset := 0
	for hit_index in range(1, extra_hit_count + 1):
		await get_tree().create_timer(0.5).timeout
		if not is_inside_tree() or is_queued_for_deletion() or is_downed or hp <= 0.0 or not active_combat:
			return
		var offset := _water_hammer_echo_offset(hit_index, target_cell, b, direction_cell)
		var animation_direction := direction * (-1.0 if offset < previous_offset else 1.0)
		_perform_water_hammer_strike(skill, b, consumed, base_center, offset, direction, animation_direction)
		previous_offset = offset

func _perform_water_hammer_strike(skill: SkillData, active_board: Board, consumed_water: float, base_center: Vector2, offset_cells: int, direction: Vector2, animation_direction: Vector2 = Vector2.RIGHT) -> void:
	var b: Board = active_board if active_board != null else board
	var dir := direction.normalized()
	var extra_length_cells := maxi(0, int(active_special_effects.get(&"water_hammer_length", 0)))
	var length_cells := 3.0 + float(extra_length_cells)
	var horizontal := absf(dir.x) > 0.5
	var cell_width := b.cell_size.x if b != null and horizontal else (b.cell_size.y if b != null else 96.0)
	var across_width := b.cell_size.y if b != null and horizontal else (b.cell_size.x if b != null else 96.0)
	var length := cell_width * length_cells
	var width := across_width * 3.0
	var center := base_center + dir * cell_width * (float(offset_cells) + float(extra_length_cells) * 0.5)

	var half_len := length * 0.5
	var half_wid := width * 0.5
	var dmg := maxi(1, roundi(consumed_water * water_hammer_damage_per_water))

	if skill_vfx != null:
		skill_vfx.show_hit_square(center, minf(cell_width * 0.42, b.cell_size.y * 0.42) if b != null else 40.0)
		skill_vfx.animate_directional_rect(
			center,
			animation_direction,
			maxf(cell_width * (length_cells - 0.2), 32.0),
			maxf(across_width * 0.34, 18.0)
		)

	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			continue
		var rel := enemy.global_position - center
		if absf(rel.dot(dir)) <= half_len and absf(rel.dot(Vector2(-dir.y, dir.x))) <= half_wid:
			enemy.take_damage(dmg, skill.damage_type)
			_apply_stun_or_freeze(enemy, hammer_stun_duration)

	_play_skill_cast_feedback(skill, center)

func _water_hammer_echo_offset(hit_index: int, target_cell: Vector2i, active_board: Board, direction_cell: Vector2i) -> int:
	if active_board == null:
		return hit_index
	var max_offset := 0
	if direction_cell.x > 0:
		max_offset = active_board.cols - 1 - target_cell.x
	elif direction_cell.x < 0:
		max_offset = target_cell.x
	elif direction_cell.y > 0:
		max_offset = active_board.rows - 1 - target_cell.y
	else:
		max_offset = target_cell.y
	if max_offset <= 0:
		return 0
	var cycle_length := max_offset * 2
	var cycle_position := posmod(hit_index, cycle_length)
	return cycle_position if cycle_position <= max_offset else cycle_length - cycle_position

func _cast_moisturized(skill: SkillData) -> void:
	var cost := _water_cap() * 0.25
	if not spend_resource(cost):
		return

	var before := hp
	var next_hp := minf(float(stats.max_hp), hp + cost)
	set_hp_value(next_hp, true)
	_apply_water_gang_from_heal(maxf(0.0, next_hp - before))

	_moisturized_timer = 3.0
	_moisturized_bonus_regen = cost * 0.10
	_moisturized_flat_reduction = cost * 0.50
	_play_skill_cast_feedback(skill, global_position)

func _cast_water_jet(skill: SkillData, target_cell: Vector2i, active_board: Board) -> void:
	var cost := 100.0
	var b: Board = active_board if active_board != null else board
	if b == null or not is_instance_valid(b) or not b.is_valid_cell(target_cell):
		return
	var direction_cell := _cardinal_direction_to_cell(target_cell, b)
	if direction_cell == Vector2i.ZERO or not spend_resource(cost):
		return
	var direction := Vector2(direction_cell).normalized()
	_perform_water_jet_blast(skill, b, direction)
	var extra_blast_count := maxi(0, int(active_special_effects.get(&"water_jet_blast_echo", 0)))
	for _blast_index in range(extra_blast_count):
		await get_tree().create_timer(1.0).timeout
		if not is_inside_tree() or is_queued_for_deletion() or is_downed or hp <= 0.0 or not active_combat:
			return
		if not is_instance_valid(b):
			return
		_perform_water_jet_blast(skill, b, direction)

func _perform_water_jet_blast(skill: SkillData, b: Board, direction: Vector2) -> void:
	var direction_cell := Vector2i(roundi(direction.x), roundi(direction.y))
	var talax_cell := b.world_to_cell(global_position)
	var blast_row := clampi(talax_cell.y, 0, b.rows - 1)
	var blast_col := clampi(talax_cell.x, 0, b.cols - 1)
	var blast_start := global_position
	var edge_cell := Vector2i(b.cols - 1, blast_row) if direction_cell.x > 0 else (Vector2i(0, blast_row) if direction_cell.x < 0 else (Vector2i(blast_col, b.rows - 1) if direction_cell.y > 0 else Vector2i(blast_col, 0)))
	var blast_end := b.cell_to_world_center(edge_cell)
	var furthest_projection := (blast_end - blast_start).dot(direction)
	var targets: Array[Unit] = []

	# Follow the selected board lane in the chosen cardinal direction, extending
	# past the board edge when a boss stands beyond it.
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			continue
		var enemy_cell := b.world_to_cell(enemy.global_position)
		if (direction_cell.x != 0 and enemy_cell.y != blast_row) or (direction_cell.y != 0 and enemy_cell.x != blast_col):
			continue
		var projection := (enemy.global_position - blast_start).dot(direction)
		if projection < 0.0:
			continue
		targets.append(enemy)
		if projection > furthest_projection:
			blast_end = enemy.global_position
			furthest_projection = projection
	var push_destination := blast_end

	# Water Jet hits each enemy (including bosses) ahead of Talax in his row,
	# dealing its usual max-HP damage once before sweeping survivors forward.
	for enemy in targets:
		enemy.take_damage(_get_water_jet_damage(), UnitStats.DamageType.MAGIC)
		if is_instance_valid(enemy) and not enemy.is_downed and enemy.hp > 0.0:
			enemy.global_position = push_destination

	if skill_vfx != null:
		var trail_width := b.cell_size.y if direction_cell.x != 0 else b.cell_size.x
		skill_vfx.play_trail(blast_start, blast_end, 0.28, Color(0.20, 0.72, 1.0, 0.88), maxf(trail_width * 0.55, 18.0))
	_play_skill_cast_feedback(skill, blast_end)

## Tracks enemies touching Talax during Water Jet and moves them with his sprite.
func _update_water_jet_drag_targets() -> void:
	var hit_radius := _cells_to_px(1.2, _water_jet_drag_board)

	for id in _water_jet_drag_offsets.keys():
		var enemy: Unit = instance_from_id(int(id)) as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			_water_jet_drag_offsets.erase(id)
			continue
		var offset: Vector2 = _water_jet_drag_offsets[id] as Vector2
		enemy.global_position = _clamp_pos_to_board(global_position + offset, _water_jet_drag_board)

	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			continue
		var id := enemy.get_instance_id()
		if _water_jet_drag_offsets.has(id):
			continue
		if enemy.global_position.distance_to(global_position) <= hit_radius:
			_water_jet_drag_offsets[id] = enemy.global_position - global_position
			enemy.take_damage(_get_water_jet_damage(), UnitStats.DamageType.MAGIC)

func _get_water_jet_damage() -> int:
	var talax_max_hp := float(stats.max_hp) if stats != null else hp
	return maxi(1, roundi(talax_max_hp * water_jet_max_hp_pct))

func _cast_water_you_doing(skill: SkillData, active_board: Board) -> void:
	var consumed := water
	if consumed <= 0.0:
		return
	consumed = _consume_all_water()

	var projectile := WaterYouDoingProjectile.new()
	if active_board != null and is_instance_valid(active_board):
		projectile.global_position.x = active_board.cell_to_world_center(Vector2i(0, 0)).x - active_board.cell_size.x * 0.5
		projectile.global_position.y = global_position.y
	else:
		projectile.global_position = global_position
	get_tree().current_scene.add_child(projectile)
	projectile.setup(active_board, wave_stun_duration, consumed)
	_play_skill_cast_feedback(skill, global_position)

func _execute_i_suck_siphon() -> void:
	if _siphon_guard:
		return
	_siphon_guard = true
	var siphon_targets: Array[Unit] = []
	var closest_target: Unit = null
	var closest_target_distance := INF
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			continue
		var distance := enemy.global_position.distance_squared_to(global_position)
		if distance < closest_target_distance:
			closest_target_distance = distance
			closest_target = enemy
	if closest_target != null:
		siphon_targets.append(closest_target)

	var bounce_targets: Array[Unit] = []
	var bounce_count := int(active_special_effects.get(&"i_suck_bounce_once", 0))
	var previous_target := closest_target
	for _bounce_index in range(bounce_count):
		if previous_target == null:
			break
		var bounce_target: Unit = null
		var bounce_distance := INF
		for node in get_tree().get_nodes_in_group(&"enemies"):
			var enemy := node as Unit
			if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
				continue
			if enemy == previous_target or siphon_targets.has(enemy) or bounce_targets.has(enemy):
				continue
			var distance := enemy.global_position.distance_to(previous_target.global_position)
			if distance < bounce_distance:
				bounce_distance = distance
				bounce_target = enemy
		if bounce_target == null:
			break
		bounce_targets.append(bounce_target)
		previous_target = bounce_target

	for enemy in siphon_targets:
		if not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			continue
		_apply_i_suck_hit(enemy)
		_spawn_i_suck_line(enemy)
	previous_target = closest_target
	for bounce_target in bounce_targets:
		if not is_instance_valid(bounce_target) or bounce_target.is_downed or bounce_target.hp <= 0.0:
			continue
		_apply_i_suck_hit(bounce_target)
		_spawn_i_suck_line(bounce_target, previous_target.global_position)
		previous_target = bounce_target
	_siphon_guard = false

func _apply_i_suck_hit(enemy: Unit) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	var enemy_max_hp := float(enemy.stats.max_hp) if enemy.stats != null else enemy.hp
	var damage := maxi(1, roundi(enemy_max_hp * 0.10))
	gain_water(float(damage), true)
	enemy.take_damage(damage, UnitStats.DamageType.MAGIC)

## Creates a short blue siphon beam from Talax to [param enemy].
func _spawn_i_suck_line(enemy: Unit, origin: Vector2 = Vector2.INF) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	if skill_vfx != null:
		var line_origin := global_position if origin == Vector2.INF else origin
		skill_vfx.play_line(line_origin, enemy.global_position)

func _resolve_cast_direction(target_cell: Vector2i, active_board: Board) -> Vector2:
	var b: Board = active_board if active_board != null else board
	if b != null and target_cell.x >= 0 and target_cell.y >= 0 and b.is_valid_cell(target_cell):
		var delta: Vector2 = b.cell_to_world_center(target_cell) - global_position
		if delta.length_squared() > 1.0:
			return delta.normalized()
	return Vector2.RIGHT

func _clamp_pos_to_board(world_pos: Vector2, active_board: Board) -> Vector2:
	if active_board == null:
		return world_pos
	if active_board.has_method("clamp_world_pos"):
		return active_board.call("clamp_world_pos", world_pos, board_padding)
	var min_pos := active_board.to_global(Vector2(board_padding, board_padding))
	var max_pos := active_board.to_global(Vector2(
		float(active_board.cols) * active_board.cell_size.x - board_padding,
		float(active_board.rows) * active_board.cell_size.y - board_padding
	))
	return Vector2(
		clampf(world_pos.x, min_pos.x, max_pos.x),
		clampf(world_pos.y, min_pos.y, max_pos.y)
	)

## Resolves the furthest reachable point along the Water Jet aim line.
func _resolve_water_jet_destination(start_pos: Vector2, aimed_dest: Vector2, active_board: Board) -> Vector2:
	if active_board == null:
		return aimed_dest

	var best_pos := start_pos
	var direction := aimed_dest - start_pos
	if direction.length_squared() <= 0.01:
		return start_pos
	direction = direction.normalized()

	var step_px := maxf(8.0, active_board.cell_size.x * 0.25)
	var remaining := start_pos.distance_to(aimed_dest)
	var traveled := 0.0
	while traveled <= remaining:
		var candidate := start_pos + direction * traveled
		var cell := active_board.world_to_cell(candidate)
		if not active_board.is_valid_cell(cell):
			break
		if active_board.has_method("is_hero_cell_blocked") and bool(active_board.call("is_hero_cell_blocked", cell)):
			break
		if active_board.has_method("is_tower_col") and bool(active_board.call("is_tower_col", cell.x)):
			break
		if active_board.has_method("is_tower_row") and bool(active_board.call("is_tower_row", cell.y)):
			break
		best_pos = _clamp_pos_to_board(candidate, active_board)
		traveled += step_px
	return best_pos

func _cells_to_px(cells: float, target_board: Board = null) -> float:
	var b: Board = target_board if target_board != null else board
	if b != null and "cell_size" in b:
		var cs: Vector2 = b.get("cell_size")
		return maxf(cs.x, cs.y) * cells
	return 96.0 * cells

func _apply_stun_or_freeze(enemy: Unit, duration: float) -> void:
	if enemy.has_method("apply_stun"):
		enemy.call("apply_stun", duration)
	elif enemy.has_method("apply_freeze"):
		enemy.call("apply_freeze", duration)

func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq <= 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)

## Resets Talax-specific timers, shields, and Water Gang scaling before delegating to [Hero].
func clear_run_modifiers(preserve_hp_ratio: bool = false) -> void:
	_bonus_max_hp_from_water_gang = 0.0
	_applied_water_gang_max_hp = 0
	_moisturized_timer = 0.0
	_moisturized_bonus_regen = 0.0
	_moisturized_flat_reduction = 0.0
	_osmosis_shield_target = null
	if skill_vfx != null:
		skill_vfx.clear_shield_visual()
	_siphon_timer = 0.0
	siphon_interval = _base_siphon_interval
	super.clear_run_modifiers(preserve_hp_ratio)
