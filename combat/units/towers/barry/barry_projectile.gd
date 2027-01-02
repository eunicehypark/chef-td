class_name BarryProjectile
extends Projectile

@export var max_travel_distance: float = 1400.0

var _travelled: float = 0.0

func _ready() -> void:
	damage_type = UnitStats.DamageType.MAGIC
	pierce = 1000
	max_lifetime = 4.0
	super._ready()

func setup(dir: Vector2, dmg: int, owner_tower: Node2D = null, _dmg_type: UnitStats.DamageType = UnitStats.DamageType.MAGIC) -> void:
	direction = dir.normalized()
	damage = dmg
	damage_type = UnitStats.DamageType.MAGIC
	source_owner = owner_tower
	if owner_tower != null and owner_tower.has_method("resolve_board"):
		var active_board := owner_tower.call("resolve_board") as Board
		if active_board != null:
			max_travel_distance = active_board.cell_size.x * float(active_board.cols) + active_board.cell_size.x

func _physics_process(delta: float) -> void:
	var step := speed * delta
	global_position += direction * step
	_travelled += step
	_life += delta
	if _travelled >= max_travel_distance or _life >= max_lifetime:
		queue_free()
