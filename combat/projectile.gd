class_name Projectile
extends Area2D

@export var speed: float = 520.0
@export var damage: int = 10
@export var damage_type: UnitStats.DamageType = UnitStats.DamageType.PHYSICAL
@export var pierce: int = 0 # 0 = destroy on first hit

@export var max_lifetime: float = 5.0

@export var size_scale: float = 1.0:
	set(value):
		size_scale = maxf(0.1, value)
		if is_node_ready():
			_apply_size_scale()

@export var scale_damage_with_size: bool = false

var direction: Vector2 = Vector2.RIGHT
var source_owner: Node2D = null
var _hits: int = 0
var _life: float = 0.0
var _base_damage: int = 0
var _hit_targets: Dictionary = {}

@onready var _visuals: Node2D = get_node_or_null("Sprite2D") as Node2D
@onready var _shape_node: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D

var _shape_cached: bool = false
var _base_rect_size: Vector2 = Vector2.ZERO
var _base_circle_radius: float = 0.0
var _base_capsule_radius: float = 0.0
var _base_capsule_height: float = 0.0

func _ready() -> void:
	if _base_damage <= 0:
		_base_damage = damage
	add_to_group(&"projectiles")
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not area_entered.is_connected(_on_area_entered):
		area_entered.connect(_on_area_entered)
	refresh_base_shape()
	_apply_size_scale()

func _physics_process(delta: float) -> void:
	global_position += direction * speed * delta
	_life += delta
	if _life >= max_lifetime:
		queue_free()

func refresh_base_shape() -> void:
	_shape_cached = false
	if _shape_node == null or _shape_node.shape == null:
		return

	# Isolate the shape resource per instance so scaling never leaks across scenes.
	_shape_node.shape = _shape_node.shape.duplicate() as Shape2D

	if _shape_node.shape is RectangleShape2D:
		_base_rect_size = (_shape_node.shape as RectangleShape2D).size
		_shape_cached = true
	elif _shape_node.shape is CircleShape2D:
		_base_circle_radius = (_shape_node.shape as CircleShape2D).radius
		_shape_cached = true
	elif _shape_node.shape is CapsuleShape2D:
		var capsule := _shape_node.shape as CapsuleShape2D
		_base_capsule_radius = capsule.radius
		_base_capsule_height = capsule.height
		_shape_cached = true

func set_projectile_scale(new_scale: float, damage_mult: float = 1.0) -> void:
	size_scale = new_scale
	var base := _base_damage if _base_damage > 0 else damage
	if not is_equal_approx(damage_mult, 1.0):
		base = maxi(1, roundi(float(base) * damage_mult))
	_base_damage = base
	damage = base
	_apply_size_scale()

func _apply_size_scale() -> void:
	var s := maxf(0.1, size_scale)

	if _visuals != null:
		_visuals.scale = Vector2.ONE * s

	if _shape_cached and _shape_node != null and _shape_node.shape != null:
		if _shape_node.shape is RectangleShape2D:
			(_shape_node.shape as RectangleShape2D).size = _base_rect_size * s
		elif _shape_node.shape is CircleShape2D:
			(_shape_node.shape as CircleShape2D).radius = _base_circle_radius * s
		elif _shape_node.shape is CapsuleShape2D:
			var capsule := _shape_node.shape as CapsuleShape2D
			capsule.radius = _base_capsule_radius * s
			capsule.height = _base_capsule_height * s

	if scale_damage_with_size:
		var base := _base_damage if _base_damage > 0 else damage
		damage = maxi(1, roundi(float(base) * s))

func _on_body_entered(body: Node) -> void:
	_try_hit(body)

func _on_area_entered(area: Area2D) -> void:
	_try_hit(area)

func _resolve_enemy_target(node: Node) -> Node:
	var cur: Node = node
	while cur != null:
		if cur.is_in_group(&"enemies"):
			return cur
		cur = cur.get_parent()
	return null

func _try_hit(node: Node) -> void:
	if is_queued_for_deletion() or _hits > pierce:
		return
	var target: Node = _resolve_enemy_target(node)
	if target == null or not is_instance_valid(target) or target.is_queued_for_deletion():
		return
	if source_owner != null and is_instance_valid(source_owner) and target == source_owner:
		return
	var target_unit := target as Unit
	if target_unit != null and (target_unit.is_downed or target_unit.hp <= 0.0):
		return

	var id: int = target.get_instance_id()
	if _hit_targets.has(id):
		return
	_hit_targets[id] = true

	if target.has_method("take_damage"):
		target.take_damage(damage, damage_type)
	_on_hit(target)

	_hits += 1
	if _hits > pierce:
		queue_free()

# Override in child scripts for splash, slow, knockback, VFX, etc.
func _on_hit(_target: Node) -> void:
	pass