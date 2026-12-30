class_name WaterYouDoingProjectile
extends Projectile

var board: Board
var stun_duration: float = 1.0
var _drag_offsets: Dictionary = {}
var _blade: Polygon2D = null

@onready var _rectangle: RectangleShape2D = (
	$CollisionShape2D.shape as RectangleShape2D if $CollisionShape2D.shape is RectangleShape2D else null
)

func _init() -> void:
	collision_layer = 0
	collision_mask = 0

	var collision := CollisionShape2D.new()
	collision.name = "CollisionShape2D"
	_rectangle = RectangleShape2D.new()
	collision.shape = _rectangle
	add_child(collision)

	var visuals := Node2D.new()
	visuals.name = "Sprite2D"
	var blade := Polygon2D.new()
	blade.name = "Polygon2D"
	blade.color = Color(0.20, 0.72, 1.0, 0.82)
	blade.polygon = PackedVector2Array([-36, -240, 36, -240, 36, 240, -36, 240])
	visuals.add_child(blade)
	add_child(visuals)
	_visuals = visuals
	_blade = blade
	_shape_node = collision
	z_as_relative = false
	z_index = 200

## Configures the full-height projectile at Talax's body position.
func setup(owner_board: Board, stun: float, dmg: int) -> void:
	board = owner_board
	stun_duration = stun
	pierce = 1000
	damage = dmg
	speed = 0.0

	if board != null:
		var width := maxf(board.cell_size.x * 0.72, 36.0)
		var height := board.cell_size.y * float(board.rows)
		if _rectangle != null:
			_rectangle.size = Vector2(width, height)
		if _blade != null:
			_blade.polygon = PackedVector2Array([
				Vector2(-width * 0.5, -height * 0.5),
				Vector2(width * 0.5, -height * 0.5),
				Vector2(width * 0.5, height * 0.5),
				Vector2(-width * 0.5, height * 0.5),
			])
			_blade.visible = true
		if _visuals != null:
			_visuals.scale = Vector2.ONE
			_visuals.visible = true
		global_position.y = board.global_position.y + height * 0.5
		visible = true
		refresh_base_shape()

func _ready() -> void:
	super._ready()
	if board != null:
		refresh_base_shape()

## Moves exactly two board columns per second until the projectile leaves the board.
func _physics_process(delta: float) -> void:
	if board == null:
		queue_free()
		return

	global_position.x += board.cell_size.x * 2.0 * delta
	_drag_contacted_enemies()

	var right_edge := board.global_position.x + board.cell_size.x * float(board.cols)
	if global_position.x - board.cell_size.x * 0.36 >= right_edge:
		queue_free()

func _drag_contacted_enemies() -> void:
	if board == null:
		return

	var half_width := board.cell_size.x * 0.36
	for id in _drag_offsets.keys():
		var enemy: Unit = instance_from_id(int(id)) as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			_drag_offsets.erase(id)
			continue
		var offset: Vector2 = _drag_offsets[id] as Vector2
		enemy.global_position = _clamp_enemy_position(global_position + offset)

	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Unit
		if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			continue
		var id := enemy.get_instance_id()
		if _drag_offsets.has(id):
			continue
		if absf(enemy.global_position.x - global_position.x) <= half_width:
			if enemy.global_position.y >= board.global_position.y and enemy.global_position.y <= board.global_position.y + board.cell_size.y * float(board.rows):
				_drag_offsets[id] = enemy.global_position - global_position
				if enemy.has_method("apply_stun"):
					enemy.call("apply_stun", stun_duration)
				elif enemy.has_method("apply_freeze"):
					enemy.call("apply_freeze", stun_duration)

func _clamp_enemy_position(pos: Vector2) -> Vector2:
	if board == null:
		return pos
	if board.has_method("clamp_world_pos"):
		return board.call("clamp_world_pos", pos, 12.0)
	return pos

