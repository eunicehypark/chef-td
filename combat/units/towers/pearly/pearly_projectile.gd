class_name PearlyProjectile
extends Projectile

signal enemy_hit(enemy: Unit)

var _damage_size_base_scale: float = 1.0
var _visual_base_scale: float = 1.0

func set_damage_scaled_size(base_scale: float) -> void:
	_damage_size_base_scale = maxf(0.1, base_scale)
	_refresh_damage_scaled_size()

func _refresh_damage_scaled_size() -> void:
	_update_visual_base_scale()
	size_scale = _damage_size_base_scale * (1.0 + maxf(0.0, float(damage)) * 0.01)

func add_permanent_damage(amount: int) -> void:
	if amount > 0:
		damage += amount
		_refresh_damage_scaled_size()

func set_wave_haste(enabled: bool) -> void:
	if enabled == _wave_haste_active:
		return
	_wave_haste_active = enabled
	speed = _base_travel_speed * (1.5 if _wave_haste_active else 1.0)

@export var max_distance: float = 650.0  # How far down the lane before returning
@export var hit_on_return: bool = true   # Can hit enemies again on the way back
@export var lane_height: float = 96.0
@export var hitbox_size: float = 28.0    # Set to 0.0 to fall back to lane_height
@export_range(0.0, 20.0, 0.1) var spin_speed: float = 6.0

@onready var collision_shape: CollisionShape2D = $CollisionShape2D

var _start_pos: Vector2
var _returning: bool = false
var _owner_tower: Node2D
var _board: Board = null
var _base_travel_speed: float = 100.0
var _wave_haste_active: bool = false
var _hit_out: Array[Node] = []
var _hit_back: Array[Node] = []

func _ready() -> void:
	super._ready()
	_update_visual_base_scale()
	_sync_hitbox_to_lane()
	refresh_base_shape()
	_refresh_damage_scaled_size()

func _apply_size_scale() -> void:
	super._apply_size_scale()
	if _visuals != null:
		_visuals.scale = Vector2.ONE * _visual_base_scale * maxf(0.1, size_scale)

func _update_visual_base_scale() -> void:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite == null or sprite.texture == null:
		_visual_base_scale = 1.0
		return
	var texture_size := sprite.texture.get_size()
	var max_texture_dimension := maxf(texture_size.x, texture_size.y)
	if max_texture_dimension <= 0.0:
		_visual_base_scale = 1.0
		return
	var target_size := hitbox_size if hitbox_size > 0.0 else lane_height * 0.33
	_visual_base_scale = target_size / max_texture_dimension

func _sync_hitbox_to_lane() -> void:
	if collision_shape == null or collision_shape.shape == null:
		return
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	var texture_size := sprite.texture.get_size() if sprite != null and sprite.texture != null else Vector2.ZERO
	var visual_size := texture_size * _visual_base_scale
	if visual_size.x <= 0.0 or visual_size.y <= 0.0:
		var target_size := hitbox_size if hitbox_size > 0.0 else lane_height * 0.33
		visual_size = Vector2(target_size, target_size)
	if collision_shape.shape is RectangleShape2D:
		var rect := (collision_shape.shape as RectangleShape2D).duplicate() as RectangleShape2D
		rect.size = visual_size
		collision_shape.shape = rect
	elif collision_shape.shape is CircleShape2D:
		var circle := (collision_shape.shape as CircleShape2D).duplicate() as CircleShape2D
		circle.radius = maxf(visual_size.x, visual_size.y) * 0.5
		collision_shape.shape = circle

func setup(dir: Vector2, dmg: int, owner_tower: Node2D = null, dmg_type: UnitStats.DamageType = UnitStats.DamageType.PHYSICAL) -> void:
	direction = dir.normalized()
	damage = dmg
	damage_type = dmg_type
	_owner_tower = owner_tower
	_start_pos = global_position
	if owner_tower != null and not owner_tower.tree_exiting.is_connected(_on_owner_tree_exiting):
		owner_tower.tree_exiting.connect(_on_owner_tree_exiting, CONNECT_ONE_SHOT)
	lane_height = owner_tower.lane_height if (owner_tower != null and "lane_height" in owner_tower) else lane_height
	if owner_tower != null and owner_tower.tower_data != null:
		speed = owner_tower.tower_data.projectile_speed
		max_distance = owner_tower.tower_data.projectile_max_distance
		hitbox_size = lane_height * 0.33
	_base_travel_speed = speed
	if owner_tower is Pearly and (owner_tower as Pearly).is_pearl_haste_active():
		set_wave_haste(true)
	if owner_tower != null and owner_tower.has_method("resolve_board"):
		_board = owner_tower.resolve_board() as Board
	_update_visual_base_scale()
	_sync_hitbox_to_lane()
	refresh_base_shape()
	_apply_size_scale()

func _on_owner_tree_exiting() -> void:
	_owner_tower = null

func _physics_process(delta: float) -> void:
	if _visuals != null:
		_visuals.rotation += spin_speed * delta
	if not _returning:
		global_position += direction * speed * delta
		if _board != null:
			var right_edge := _board.global_position.x + _board.cell_size.x * _board.cols
			if global_position.x >= right_edge - _board.cell_size.x * 0.15:
				_returning = true
		elif global_position.distance_to(_start_pos) >= max_distance:
			_returning = true
	else:
		var target_pos := _owner_tower.global_position if is_instance_valid(_owner_tower) else _start_pos
		var to_target := target_pos - global_position
		if to_target.length() <= speed * delta + 8.0:
			queue_free()
			return
		global_position += to_target.normalized() * speed * delta

# Override base class hit handling so it supports enemy child Areas + boomerang hit lists
func _on_area_entered(area: Area2D) -> void:
	var enemy := area.get_parent()
	if enemy == null or not enemy.is_in_group("enemies") or not enemy.has_method("take_damage"):
		return

	var hit_list := _hit_back if _returning else _hit_out
	if _returning and not hit_on_return:
		return
	if enemy in hit_list:
		return

	hit_list.append(enemy)
	var enemy_was_alive := not _is_enemy_defeated(enemy)
	enemy.take_damage(damage, damage_type)
	if enemy_was_alive and _is_enemy_defeated(enemy) and is_instance_valid(_owner_tower) and _owner_tower is Pearly and (_owner_tower as Pearly).record_projectile_kill():
		damage += (_owner_tower as Pearly).get_damage_per_unit_hit()
		_refresh_damage_scaled_size()
	enemy_hit.emit(enemy as Unit)
	_on_hit(enemy)

func _is_enemy_defeated(enemy: Node) -> bool:
	if enemy == null or not is_instance_valid(enemy):
		return true
	if enemy.has_method("is_downed") and bool(enemy.call("is_downed")):
		return true
	return "hp" in enemy and float(enemy.get("hp")) <= 0.0
