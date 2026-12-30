class_name BossProjectile
extends Projectile

var lane_row: int = 0
var board: Board
var hit_targets: Dictionary = {}
var target_units: Array[Unit] = []

func _init() -> void:
	collision_layer = 0
	collision_mask = 2
	pierce = 1000

	var collision := CollisionShape2D.new()
	collision.name = "CollisionShape2D"
	var shape := RectangleShape2D.new()
	shape.size = Vector2(28.0, 28.0)
	collision.shape = shape
	add_child(collision)

	var visuals := Node2D.new()
	visuals.name = "Sprite2D"
	var circle_points: PackedVector2Array = []
	for i in range(25):
		var angle := TAU * float(i) / 24.0
		circle_points.append(Vector2(cos(angle), sin(angle)) * 12.0)
	var polygon := Polygon2D.new()
	polygon.name = "Polygon2D"
	polygon.color = Color(0.02, 0.02, 0.02, 1.0)
	polygon.polygon = circle_points
	visuals.add_child(polygon)
	add_child(visuals)
	_visuals = visuals
	_shape_node = collision

## Configures direction, damage, owner, speed, lane, and optional explicit target units.
func setup(
	dir: Vector2,
	dmg: int,
	attack_owner: Node2D,
	damage_category: UnitStats.DamageType,
	projectile_speed: float,
	row: int,
	owner_board: Board,
	targets: Array[Unit] = []
) -> void:
	direction = dir.normalized()
	damage = dmg
	damage_type = damage_category
	speed = projectile_speed
	lane_row = row
	board = owner_board
	source_owner = attack_owner
	set_target_units(targets)
	_apply_lane_y()
	if board != null and speed > 0.0:
		# Bosses stand beyond the spawn edge, so the inherited five-second lifetime
		# could expire before a slow bolt reached the hero/crystal side.
		var end_x := board.global_position.x - board.cell_size.x
		var travel_time := absf(global_position.x - end_x) / speed
		max_lifetime = maxf(max_lifetime, travel_time + 0.5)

func set_target_units(targets: Array[Unit]) -> void:
	target_units.clear()
	for raw in targets:
		if raw == null or not (raw is Object):
			continue
		var obj := raw as Object
		if not is_instance_valid(obj):
			continue
		var unit := obj as Unit
		if unit != null:
			target_units.append(unit)

func _ready() -> void:
	super._ready()
	_apply_lane_y()

func _apply_lane_y() -> void:
	if board != null:
		global_position.y = board.global_position.y + (float(lane_row) + 0.5) * board.cell_size.y

func _physics_process(delta: float) -> void:
	global_position += direction * speed * delta
	if board != null:
		global_position.y = board.global_position.y + (float(lane_row) + 0.5) * board.cell_size.y
	_hit_player_units_in_lane()

	_life += delta
	if _life >= max_lifetime:
		queue_free()
		return

	if board != null:
		# Continue through the full lane and the crystal strip. _hit_player_units_in_lane
		# still removes the bolt immediately after it damages its first valid target.
		var end_x := board.global_position.x - board.cell_size.x
		if global_position.x <= end_x:
			queue_free()
	elif global_position.x < -100.0:
		queue_free()

func _collect_live_candidates() -> Array[Unit]:
	var src := source_owner if (source_owner != null and is_instance_valid(source_owner)) else null
	var candidates: Array[Unit] = []
	var kept_targets: Array[Unit] = []
	var seen: Dictionary = {}

	for raw in target_units:
		if _is_valid_candidate(raw, seen, src):
			var unit := raw as Unit
			candidates.append(unit)
			kept_targets.append(unit)
	target_units = kept_targets

	var groups: Array[StringName] = [&"towers", &"allied_unit", &"heroes", &"hero", &"crystal"]
	if src != null and "target_groups" in src:
		var src_groups: Variant = src.get("target_groups")
		if src_groups is Array and not (src_groups as Array).is_empty():
			groups.clear()
			for g in src_groups:
				groups.append(StringName(g))

	var tree := get_tree()
	if tree != null:
		for grp in groups:
			for node in tree.get_nodes_in_group(grp):
				if _is_valid_candidate(node, seen, src):
					candidates.append(node as Unit)

	return candidates

func _is_valid_candidate(raw: Variant, seen: Dictionary, src: Node2D) -> bool:
	if raw == null or not (raw is Object):
		return false
	var obj := raw as Object
	if not is_instance_valid(obj):
		return false
	var unit := obj as Unit
	if unit == null or unit.is_queued_for_deletion():
		return false
	if unit == src or unit.is_downed or unit.hp <= 0.0:
		return false
	var id := unit.get_instance_id()
	if seen.has(id) or hit_targets.has(id):
		return false
	seen[id] = true
	return true

func _hit_player_units_in_lane() -> void:
	for unit in _collect_live_candidates():
		if board != null:
			var unit_cell := unit.get_grid_cell(board)
			if unit_cell.y != lane_row:
				continue
		if unit.global_position.distance_to(global_position) > 36.0:
			continue
		hit_targets[unit.get_instance_id()] = true
		unit.take_damage(damage, damage_type)
		queue_free()
		return
