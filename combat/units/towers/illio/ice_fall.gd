class_name IllioIceFall
extends Node2D

const WARNING_TIME := 0.38
const FALL_TIME := 0.28

var _board: Board
var _target_cell := Vector2i.ZERO
var _owner: Unit
var _damage := 1
var _stun_seconds := 0.5
var _elapsed := 0.0
var _start_position := Vector2.ZERO
var _target_position := Vector2.ZERO

func setup(board: Board, target_cell: Vector2i, source_unit: Unit, damage: int, stun_seconds: float) -> void:
	_board = board
	_target_cell = target_cell
	_owner = source_unit
	_damage = damage
	_stun_seconds = stun_seconds
	_target_position = board.cell_to_world_center(target_cell)
	_start_position = _target_position + Vector2(0.0, -board.cell_size.y * 2.0)
	global_position = _start_position

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed <= WARNING_TIME:
		queue_redraw()
		return
	var fall_progress := clampf((_elapsed - WARNING_TIME) / FALL_TIME, 0.0, 1.0)
	global_position = _start_position.lerp(_target_position, fall_progress)
	queue_redraw()
	if fall_progress >= 1.0:
		_impact()

func _draw() -> void:
	if _board == null:
		return
	if _elapsed <= WARNING_TIME:
		var area_rect := Rect2(_target_position - _board.cell_size * 1.5 - global_position, _board.cell_size * 3.0)
		draw_rect(area_rect, Color(0.22, 0.8, 1.0, 0.2), true)
		draw_rect(area_rect, Color(0.55, 0.92, 1.0, 0.85), false, 3.0)
	else:
		var size := Vector2(9.0, 32.0)
		var points := PackedVector2Array([Vector2(0.0, -size.y * 0.5), Vector2(size.x * 0.5, 0.0), Vector2(0.0, size.y * 0.5), Vector2(-size.x * 0.5, 0.0)])
		draw_colored_polygon(points, Color(0.68, 0.94, 1.0))
		draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[3], points[0]]), Color(0.1, 0.48, 0.76), 2.0)

func _impact() -> void:
	if _board == null or not is_instance_valid(_board):
		queue_free()
		return
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Enemy
		if enemy == null or not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.is_downed or enemy.hp <= 0.0:
			continue
		var cell := enemy.get_grid_cell(_board)
		if absi(cell.x - _target_cell.x) > 1 or absi(cell.y - _target_cell.y) > 1:
			continue
		enemy.take_damage_from(_owner, _damage, UnitStats.DamageType.MAGIC, false)
		_apply_stun(enemy)
	queue_free()

func _apply_stun(enemy: Unit) -> void:
	if enemy == null:
		return
	if enemy.is_frozen and not enemy.has_meta(&"illio_stun_until"):
		return
	var expiry := float(enemy.get_meta(&"illio_stun_until", 0.0))
	var now := Time.get_ticks_msec() / 1000.0
	var new_expiry := maxf(expiry, now + _stun_seconds)
	enemy.set_meta(&"illio_stun_until", new_expiry)
	enemy.set_frozen(true)
	var timer := enemy.get_node_or_null("IllioStunTimer") as Timer
	if timer == null:
		timer = Timer.new()
		timer.name = "IllioStunTimer"
		timer.one_shot = true
		enemy.add_child(timer)
		timer.timeout.connect(func() -> void:
			if is_instance_valid(enemy) and enemy.has_meta(&"illio_stun_until"):
				if float(enemy.get_meta(&"illio_stun_until")) <= Time.get_ticks_msec() / 1000.0 + 0.01:
					enemy.remove_meta(&"illio_stun_until")
					enemy.set_frozen(false)
		)
	timer.start(maxf(0.01, new_expiry - now))
