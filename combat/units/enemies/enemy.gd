## Autonomous enemy unit that marches down lanes, engages blockers/heroes, commits to crystal gates, and rolls ingredient drops.
##
## Extends [Unit] with lane-locking, a three-state crystal approach machine
## ([enum CrystalApproachState]), unstuck recovery, and tier-aware drop emission.
class_name Enemy
extends Unit

## Difficulty classification used for scaling and ingredient drop-table rolls.
enum EnemyTier {
	NORMAL,
	ELITE,
	BOSS,
}

## Movement/targeting states for enemies advancing past the tower line toward the crystal.
enum CrystalApproachState {
	LANE_MARCH,
	TO_TOWER_CENTER,
	ATTACK_CRYSTAL,
}

## Emitted when an enemy dies without a drop table assigned, passing its table and tier.
signal died_with_drops(enemy: Enemy, drop_table: IngredientDropTable, tier: EnemyTier)
## Emitted when ingredient drops are rolled on death, including world position and tier.
signal drops_rolled(enemy: Enemy, drops: Array[IngredientData], world_pos: Vector2, tier: EnemyTier)

## Assigned board row index for lane marching and blocker checks.
@export var lane_row: int = 0
## Difficulty tier controlling drop rolls and hover metadata.
@export var tier: EnemyTier = EnemyTier.NORMAL
## Data-driven abilities available to this enemy; runtime behavior remains enemy-specific.
@export var abilities: Array[AbilityData] = []
## Drop table used to roll [IngredientData] rewards on depletion.
@export var drop_table: IngredientDropTable
## Horizontal/steering movement speed in world pixels per second.
@export var move_speed: float = 55.0
## Fallback damage value when [member Unit.stats] is null.
@export var contact_damage: int = 10
## Inner margin in pixels when clamping inside the board bounds.
@export var board_padding: float = 12.0
## Enables clamping enemy movement to the resolved board rectangle.
@export var clamp_to_board_enabled: bool = true
## Restricts blocker checks to [member lane_row] when true.
@export var lock_to_lane: bool = true
## Vertical tolerance in pixels used for lane alignment checks.
@export var lane_tolerance_px: float = 28.0
## Distance threshold in pixels for reaching the crystal gate alignment point.
@export var gate_arrive_threshold: float = 10.0
## Multiplier applied to [member move_speed] during axis-alignment steering.
@export var axis_align_speed_mult: float = 1.25
## Seconds an enemy may remain stalled without a target before resetting gate state and nudging forward.
@export var unstuck_stall_seconds: float = 0.75

## Visual body node resolved from [code]Visuals/Body[/code] or legacy [code]Body[/code].
@onready var body: Node2D = _resolve_body_node()

static var _drop_rng: RandomNumberGenerator = null

var _drops_emitted: bool = false
## Most recent ingredient drops rolled when this enemy was depleted.
var last_rolled_drops: Array[IngredientData] = []
var _body_tween: Tween
var _crystal_state: CrystalApproachState = CrystalApproachState.LANE_MARCH
var _gate_committed: bool = false
var _stall_time: float = 0.0

## Resolves the enemy's visual body node, preferring [code]Visuals/Body[/code] over [code]Body[/code].
func _resolve_body_node() -> Node2D:
	var visuals_body := get_node_or_null("Visuals/Body") as Node2D
	if visuals_body != null:
		return visuals_body
	return get_node_or_null("Body") as Node2D

## Registers enemy groups, initializes base [Unit] state, and starts the recurring attack timer.
func _ready() -> void:
	target_groups = [&"towers", &"allied_unit", &"hero", &"crystal"]
	hoverable = true
	if not is_in_group(&"enemies"):
		add_to_group(&"enemies")

	super._ready()
	set_combat_active(true)

	if attack_timer != null:
		if attack_interval <= 0.0:
			attack_interval = 1.0
		attack_timer.wait_time = attack_interval
		attack_timer.one_shot = false
		if not is_frozen and attack_timer.is_stopped():
			attack_timer.start()

## Advances passive HP regeneration up to [member UnitStats.max_hp].
func _process_regen(delta: float) -> void:
	if stats == null or stats.hp_regen <= 0.0:
		return
	if hp < float(stats.max_hp):
		set_hp_value(hp + stats.hp_regen * delta, false)

## Resets stall tracking and pauses or resumes active body tweens on freeze changes.
func _on_freeze_changed(frozen: bool) -> void:
	_stall_time = 0.0
	if _body_tween != null and _body_tween.is_valid():
		if frozen:
			_body_tween.pause()
		else:
			_body_tween.play()

## Returns the center grid row index for [param board_node], or `0` if unavailable.
func _get_center_row(board_node: Node2D) -> int:
	if board_node == null or not ("rows" in board_node):
		return 0
	return maxi(0, int(float(int(board_node.get("rows"))) * 0.5))

## Returns the world-space Y center for [param row] on [param board_node].
func _get_lane_center_y(board_node: Node2D, row: int) -> float:
	if board_node != null and board_node.has_method("cell_to_world_center"):
		var pt: Vector2 = board_node.call("cell_to_world_center", Vector2i(0, row))
		return pt.y
	if board_node != null and "cell_size" in board_node:
		var cell_size: Vector2 = board_node.get("cell_size")
		if cell_size.y > 0.0:
			return board_node.global_position.y + (float(row) + 0.5) * cell_size.y
	return global_position.y

## Returns the world-space X center of the tower column on [param board_node].
func _get_tower_col_center_x(board_node: Node2D) -> float:
	if board_node != null and board_node.has_method("cell_to_world_center"):
		var pt: Vector2 = board_node.call("cell_to_world_center", Vector2i(0, _get_center_row(board_node)))
		return pt.x
	if board_node != null and "cell_size" in board_node:
		var cell_size: Vector2 = board_node.get("cell_size")
		if cell_size.x > 0.0:
			return board_node.global_position.x + cell_size.x * 0.5
	return global_position.x

## Returns the right-edge world X coordinate of column `0` on [param board_node].
func _get_tower_col_right_edge_x(board_node: Node2D) -> float:
	if board_node == null or not ("cell_size" in board_node):
		return global_position.x
	var cell_size: Vector2 = board_node.get("cell_size")
	return board_node.global_position.x + cell_size.x

## Returns the world-space gate alignment position at the center-row tower cell.
func _get_tower_center_gate_pos(board_node: Node2D) -> Vector2:
	var center_row := _get_center_row(board_node)
	if board_node != null and board_node.has_method("cell_to_world_center"):
		return board_node.call("cell_to_world_center", Vector2i(0, center_row))
	if board_node != null and "cell_size" in board_node:
		var cell_size: Vector2 = board_node.get("cell_size")
		return Vector2(
			board_node.global_position.x + cell_size.x * 0.5,
			board_node.global_position.y + (float(center_row) + 0.5) * cell_size.y
		)
	return global_position

## Computes a deterministic vertical stacking offset so multiple enemies do not overlap at the gate.
func _get_gate_stack_offset_y(board_node: Node2D) -> float:
	if board_node == null or not ("cell_size" in board_node):
		return 0.0
	var cell_size: Vector2 = board_node.get("cell_size")
	var spread := minf(14.0, cell_size.y * 0.22)
	var slot := (get_instance_id() % 3) - 1
	return float(slot) * spread

## Returns `true` if [param node] is a valid, active, non-downed [Unit] with positive HP.
func _is_live_unit(node: Node) -> bool:
	var u := node as Unit
	if u == null or not is_instance_valid(u) or not u.is_inside_tree() or u.is_queued_for_deletion():
		return false
	return not u.is_downed and u.hp > 0.0

## Returns the live crystal node in the [code]crystal[/code] group, if any.
func _get_live_crystal() -> Unit:
	var crystal := get_tree().get_first_node_in_group(&"crystal") as Unit
	return crystal if _is_live_unit(crystal) else null

## Finds the closest live tower occupying the board's center row.
func _get_center_tower(board_node: Node2D) -> Unit:
	var center_row := _get_center_row(board_node)
	var best: Unit = null
	var best_dist_sq := INF

	for node in get_tree().get_nodes_in_group(&"towers"):
		if not _is_live_unit(node):
			continue
		var tower := node as Unit
		var row := _resolve_unit_row(tower, board_node)
		if row != center_row:
			continue
		var d_sq := global_position.distance_squared_to(tower.global_position)
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best = tower
	return best

## Resolves [param candidate]'s board row dynamically for heroes, or from metadata/property/world Y.
func _resolve_unit_row(candidate: Unit, board_node: Node2D) -> int:
	if candidate.is_in_group(&"hero") or candidate.is_in_group(&"heroes"):
		var b := board_node if board_node != null else candidate.resolve_board()
		if b != null and is_instance_valid(b):
			if b.has_method("get_hero_cell"):
				var cell: Vector2i = b.call("get_hero_cell")
				if cell.y >= 0:
					return cell.y
			var c := candidate.get_grid_cell(b)
			if c.y >= 0:
				return c.y

	if candidate.has_meta(&"lane_row"):
		return int(candidate.get_meta(&"lane_row"))
	if "lane_row" in candidate:
		return int(candidate.get("lane_row"))
	if board_node != null and "rows" in board_node and "cell_size" in board_node:
		var cell_size: Vector2 = board_node.get("cell_size")
		if cell_size.y > 0.0:
			return clampi(
				floori((candidate.global_position.y - board_node.global_position.y) / cell_size.y),
				0,
				maxi(0, int(board_node.get("rows")) - 1)
			)
	return lane_row

## Returns `true` if [param candidate] shares [member lane_row] when [member lock_to_lane] is enabled.
func _is_same_lane(candidate: Unit, board_node: Node2D) -> bool:
	if not lock_to_lane:
		return true
	return _resolve_unit_row(candidate, board_node) == lane_row

## Returns `true` if [param unit] is alive and positioned at or ahead of this enemy in its lane.
func _is_unit_ahead_in_lane(unit: Unit, board_node: Node2D) -> bool:
	if not _is_live_unit(unit):
		return false
	if lock_to_lane and _resolve_unit_row(unit, board_node) != lane_row:
		return false
	if board_node != null and is_instance_valid(board_node):
		var my_cell := get_grid_cell(board_node)
		var unit_cell := unit.get_grid_cell(board_node)
		if my_cell.x > -9000 and unit_cell.x > -9000:
			return unit_cell.x <= my_cell.x

	return unit.global_position.x <= global_position.x + 8.0

## Finds the closest live tower, allied unit, or ahead-in-lane hero blocking this enemy's lane.
func _find_lane_blocker(board_node: Node2D) -> Unit:
	var best: Unit = null
	var best_dist_sq := INF
	var seen: Dictionary = {}

	for grp in [&"towers", &"allied_unit", &"hero", &"heroes"]:
		for node in get_tree().get_nodes_in_group(grp):
			if not _is_live_unit(node):
				continue
			var candidate := node as Unit
			var id := candidate.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			if not _is_same_lane(candidate, board_node):
				continue
			if candidate.is_in_group(&"hero") or candidate.is_in_group(&"heroes") or candidate.is_in_group(&"allied_unit"):
				if not _is_unit_ahead_in_lane(candidate, board_node):
					continue
			var d_sq := global_position.distance_squared_to(candidate.global_position)
			if d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best = candidate
	return best

## Updates [member _crystal_state] and gate commitment based on crystal presence and blockers.
func _update_crystal_approach_state(board_node: Node2D) -> void:
	var crystal := _get_live_crystal()
	if crystal == null:
		_crystal_state = CrystalApproachState.LANE_MARCH
		_gate_committed = false
		return

	if not _gate_committed and _find_lane_blocker(board_node) != null and _crystal_state == CrystalApproachState.LANE_MARCH:
		return

	var gate_pos := _get_tower_center_gate_pos(board_node)
	var center_row := _get_center_row(board_node)

	match _crystal_state:
		CrystalApproachState.LANE_MARCH:
			var hit_tower_col := false
			if board_node != null and "cell_size" in board_node:
				var cell_size: Vector2 = board_node.get("cell_size")
				hit_tower_col = global_position.x <= _get_tower_col_right_edge_x(board_node) + cell_size.x * 0.15
			if hit_tower_col:
				_gate_committed = true
				if lane_row == center_row and global_position.distance_to(gate_pos) <= maxf(gate_arrive_threshold, attack_range * 0.5):
					_crystal_state = CrystalApproachState.ATTACK_CRYSTAL
				else:
					_crystal_state = CrystalApproachState.TO_TOWER_CENTER
		CrystalApproachState.TO_TOWER_CENTER:
			var gate_target_y := gate_pos.y + _get_gate_stack_offset_y(board_node)
			if absf(global_position.y - gate_target_y) <= maxf(6.0, gate_arrive_threshold):
				lane_row = center_row
				_crystal_state = CrystalApproachState.ATTACK_CRYSTAL
		CrystalApproachState.ATTACK_CRYSTAL:
			pass

## Moves toward [param dest] at [member move_speed], stopping [param stop_dist] away; returns `true` if moved.
func _move_toward_point(dest: Vector2, delta: float, stop_dist: float = 0.0) -> bool:
	var to_dest := dest - global_position
	var dist := to_dest.length()
	if dist > maxf(0.001, stop_dist):
		var step := minf(move_speed * delta, dist - stop_dist)
		if step > 0.0:
			global_position += (to_dest / dist) * step
			return true
	return false

## Smoothly steps [param axis] (`&"x"` or `&"y"`) toward [param target_val] using [member axis_align_speed_mult].
func _align_axis_smooth(axis: StringName, target_val: float, delta: float) -> void:
	var max_step := move_speed * axis_align_speed_mult * delta
	if axis == &"x":
		global_position.x = move_toward(global_position.x, target_val, max_step)
	elif axis == &"y":
		global_position.y = move_toward(global_position.y, target_val, max_step)

## Steps regen, crystal-approach steering, lane movement, board clamping, and unstuck recovery.
func _physics_process(delta: float) -> void:
	if is_frozen or is_downed or hp <= 0.0:
		_stall_time = 0.0
		return

	tick_regen(delta)

	var prev_pos := global_position
	var board_node := resolve_board()
	_update_crystal_approach_state(board_node)
	if board_node != null and _crystal_state == CrystalApproachState.LANE_MARCH:
		var lane_y := _get_lane_center_y(board_node, lane_row)
		global_position.y = lane_y

	var moved := false
	var center_tower := _get_center_tower(board_node)
	var can_attack_center_tower := _is_live_unit(center_tower) and is_target_in_attack_range(center_tower, board_node)

	if _crystal_state != CrystalApproachState.LANE_MARCH and can_attack_center_tower:
		var tower_dest := Vector2(_get_tower_col_center_x(board_node), center_tower.global_position.y)
		moved = _move_toward_point(tower_dest, delta, attack_range * 0.65)
		_align_axis_smooth(&"x", _get_tower_col_center_x(board_node), delta)
	else:
		match _crystal_state:
			CrystalApproachState.TO_TOWER_CENTER:
				var gate_pos := _get_tower_center_gate_pos(board_node)
				gate_pos.y += _get_gate_stack_offset_y(board_node)
				moved = _move_toward_point(gate_pos, delta, 0.0)
				_align_axis_smooth(&"x", gate_pos.x, delta)
			CrystalApproachState.ATTACK_CRYSTAL:
				var crystal := _get_live_crystal()
				if crystal != null:
					var gate_pos := _get_tower_center_gate_pos(board_node)
					gate_pos.y += _get_gate_stack_offset_y(board_node)
					var dist := global_position.distance_to(crystal.global_position)
					var desired_dist := minf(dist, maxf(16.0, attack_range * 0.85))
					if dist > desired_dist:
						moved = _move_toward_point(crystal.global_position, delta, desired_dist)
					else:
						_align_axis_smooth(&"y", gate_pos.y, delta)
			CrystalApproachState.LANE_MARCH:
				var lane_y := _get_lane_center_y(board_node, lane_row)
				var blocker := _find_lane_blocker(board_node)
				if blocker != null and is_target_in_attack_range(blocker, board_node):
					var dest := Vector2(blocker.global_position.x, lane_y)
					moved = _move_toward_point(dest, delta, attack_range * 0.75)
				else:
					global_position += Vector2(-move_speed * delta, 0.0)
					moved = true
				_align_axis_smooth(&"y", lane_y, delta)

	if clamp_to_board_enabled:
		var pad := 0.0 if _gate_committed else board_padding
		clamp_to_board(board_node, pad)

	# Unstuck nudge if held motionless without an active in-range attack target.
	var has_attack_target := _find_attack_target() != null
	if not moved and not has_attack_target and global_position.distance_to(prev_pos) < 0.25:
		_stall_time += delta
		if _stall_time >= unstuck_stall_seconds:
			_stall_time = 0.0
			_gate_committed = false
			_crystal_state = CrystalApproachState.LANE_MARCH
			global_position += Vector2(-move_speed * delta * 1.5, 0.0)
	else:
		_stall_time = 0.0

## Selects the highest-priority in-range target (center tower, lane blocker, or crystal).
func _find_attack_target() -> Unit:
	var board_node := resolve_board()
	_update_crystal_approach_state(board_node)

	# Prefer the tower physically assigned to this enemy's lane. This lets
	# towers such as Pearly be attacked even while a center-row tower exists.
	if board_node != null and board_node.has_method("get_lane_tower"):
		var lane_tower := board_node.call("get_lane_tower", lane_row) as Unit
		if _is_live_unit(lane_tower) and is_target_in_attack_range(lane_tower, board_node):
			return lane_tower

	var blocker := _find_lane_blocker(board_node)
	if blocker != null and is_target_in_attack_range(blocker, board_node):
		return blocker

	var center_tower := _get_center_tower(board_node)
	if center_tower != null and is_target_in_attack_range(center_tower, board_node):
		return center_tower

	if _crystal_state == CrystalApproachState.ATTACK_CRYSTAL:
		var crystal := _get_live_crystal()
		# The approach state already steers enemies to the crystal's attack gate.
		# Board-cell range can be inaccurate at the edge, leaving enemies beside
		# the objective without ever selecting it as an attack target.
		if crystal != null:
			return crystal

	return null

## Deals this enemy's configured or stat-derived damage to [param target].
func perform_attack(target: Unit) -> void:
	if is_frozen or target == null or not is_instance_valid(target) or target.is_downed or target.hp <= 0.0:
		return
	play_base_attack_tween(target)

	var dmg: int = stats.get_default_damage() if stats != null else contact_damage
	var dmg_type: UnitStats.DamageType = stats.default_damage_type if stats != null else UnitStats.DamageType.PHYSICAL
	target.take_damage(dmg, dmg_type)

## Lazily initializes and returns the shared RNG used for enemy ingredient drops.
static func _get_drop_rng() -> RandomNumberGenerator:
	if _drop_rng == null:
		_drop_rng = RandomNumberGenerator.new()
		_drop_rng.randomize()
	return _drop_rng

## Resolves the active hero's identifier for soul-ingredient drop filtering, or `&""` if none.
func _resolve_active_hero_id() -> StringName:
	var hero := get_tree().get_first_node_in_group(&"hero") as Node
	if hero == null:
		hero = get_tree().get_first_node_in_group(&"heroes") as Node
	if hero == null:
		return &""
	if "hero_id" in hero and hero.hero_id is StringName:
		return hero.hero_id
	if "id" in hero and hero.id is StringName:
		return hero.id
	return &""

## Rolls and emits drops once on HP depletion, leaves the [code]enemies[/code] group, and frees the node.
func _on_hp_depleted() -> void:
	super._on_hp_depleted()
	print("[DROP] enemy dying ", name, " tier=", tier, " table=", drop_table, " emitted=", _drops_emitted)

	if not _drops_emitted:
		_drops_emitted = true
		var death_pos: Vector2 = global_position
		if drop_table != null:
			var rolled: Array[IngredientData] = drop_table.roll_drops(_get_drop_rng(), _resolve_active_hero_id(), tier)
			last_rolled_drops = rolled.duplicate()
			drops_rolled.emit(self, rolled, death_pos, tier)
		else:
			last_rolled_drops.clear()
			died_with_drops.emit(self, null, tier)

	if is_in_group(&"enemies"):
		remove_from_group(&"enemies")

	var knockback_distance := 64.0
	var board_ref := resolve_board()
	if board_ref != null and "cell_size" in board_ref:
		var board_cell_size: Vector2 = board_ref.get("cell_size")
		if board_cell_size.x > 0.0:
			knockback_distance = board_cell_size.x

	var fade_target := modulate
	fade_target.a = 0.0
	var death_tween := create_tween()
	death_tween.set_parallel(true)
	death_tween.tween_property(self, "global_position", global_position + Vector2(knockback_distance, 0.0), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	death_tween.tween_property(self, "rotation", rotation + PI * 0.5, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	death_tween.set_parallel(false)
	death_tween.tween_property(self, "modulate", fade_target, 0.65)
	death_tween.tween_callback(queue_free)

## Returns a tooltip summary including [member tier] and active freeze/shield status flags.
func get_hover_summary() -> String:
	var base: String = super.get_hover_summary()
	var keys: PackedStringArray = EnemyTier.keys()
	var tier_label: String = keys[tier] if (tier >= 0 and tier < keys.size()) else str(tier)
	var status := "\nStatus: FROZEN" if is_frozen else ""
	if is_damage_shielded():
		status += "\nStatus: SHIELDED"
	return "%s\nTier: %s%s" % [base, tier_label, status]
