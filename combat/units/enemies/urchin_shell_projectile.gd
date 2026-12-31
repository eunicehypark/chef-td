class_name UrchinShellProjectile
extends Node2D

@export var blast_damage: int = 24
@export var flight_speed: float = 420.0

var board: Board
var target_cell: Vector2i = Vector2i(-1, -1)
var source: Unit
var _target_position: Vector2
var _has_impacted: bool = false
var _warning: UrchinShellWarning

func setup(active_board: Board, cell: Vector2i, damage: int, speed: float, owner: Unit) -> void:
	board = active_board
	target_cell = cell
	blast_damage = damage
	flight_speed = maxf(1.0, speed)
	source = owner
	if board != null and board.is_valid_cell(target_cell):
		_target_position = board.cell_to_world_center(target_cell)

func start_warning() -> void:
	if board == null or not is_instance_valid(board):
		return
	var scene_root := get_tree().current_scene
	if scene_root == null:
		return
	_warning = UrchinShellWarning.new()
	_warning.name = "UrchinShellLandingWarning"
	_warning.cell_size = board.cell_size
	_warning.z_as_relative = false
	_warning.z_index = 75
	scene_root.add_child(_warning)
	_warning.global_position = _target_position

func _physics_process(delta: float) -> void:
	if board == null or not is_instance_valid(board) or not board.is_valid_cell(target_cell):
		_clear_warning()
		queue_free()
		return
	global_position = global_position.move_toward(_target_position, flight_speed * delta)
	rotation += delta * 5.0
	if global_position.distance_squared_to(_target_position) <= 16.0:
		_impact()

func _impact() -> void:
	if _has_impacted:
		return
	_has_impacted = true
	_clear_warning()
	global_position = _target_position
	var seen: Dictionary = {}
	for group in [&"towers", &"allied_unit", &"hero", &"heroes", &"crystal"]:
		for node in get_tree().get_nodes_in_group(group):
			var unit := node as Unit
			if unit == null or not is_instance_valid(unit) or unit.is_queued_for_deletion() or unit.is_downed or unit.hp <= 0.0:
				continue
			var instance_id := unit.get_instance_id()
			if seen.has(instance_id):
				continue
			seen[instance_id] = true
			var cell := unit.get_grid_cell(board)
			if cell.x < 0 or absi(cell.x - target_cell.x) > 1 or absi(cell.y - target_cell.y) > 1:
				continue
			var live_source: Unit = source if is_instance_valid(source) else null
			if unit.has_method("take_damage_from"):
				unit.call("take_damage_from", live_source, blast_damage, UnitStats.DamageType.PHYSICAL, false)
			else:
				unit.take_damage(blast_damage, UnitStats.DamageType.PHYSICAL)
	_spawn_blast_visual()

func _spawn_blast_visual() -> void:
	var blast := Polygon2D.new()
	blast.name = "UrchinShellBlast"
	blast.color = Color(0.88, 0.62, 0.22, 0.48)
	var half_size := board.cell_size * 1.5
	blast.polygon = PackedVector2Array([
		Vector2(-half_size.x, -half_size.y),
		Vector2(half_size.x, -half_size.y),
		Vector2(half_size.x, half_size.y),
		Vector2(-half_size.x, half_size.y),
	])
	blast.z_as_relative = false
	blast.z_index = 100
	var scene_root := get_tree().current_scene
	if scene_root == null:
		queue_free()
		return
	scene_root.add_child(blast)
	blast.global_position = _target_position
	var fade := blast.create_tween()
	fade.tween_property(blast, "modulate:a", 0.0, 0.24)
	fade.tween_callback(blast.queue_free)
	queue_free()

func _clear_warning() -> void:
	if _warning != null and is_instance_valid(_warning):
		_warning.queue_free()
	_warning = null

class UrchinShellWarning extends Node2D:
	var cell_size: Vector2 = Vector2(64.0, 64.0)
	var _elapsed: float = 0.0

	func _process(delta: float) -> void:
		_elapsed += delta
		queue_redraw()

	func _draw() -> void:
		var bounds := Rect2(-cell_size * 1.5, cell_size * 3.0)
		var pulse := (sin(_elapsed * 12.0) + 1.0) * 0.5
		draw_rect(bounds, Color(1.0, 0.08, 0.06, 0.10 + pulse * 0.13), true)
		draw_rect(bounds, Color(1.0, 0.12, 0.08, 0.55 + pulse * 0.35), false, 3.0)
