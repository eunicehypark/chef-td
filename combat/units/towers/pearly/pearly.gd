class_name Pearly
extends Tower

signal pearl_shavings_dropped(ingredient: IngredientData, enemy: Unit)

@export var pearl_shavings: IngredientData

const HIT_DAMAGE_STACK_ENABLED := &"pearly_hit_damage_stack_enabled"
const HIT_DAMAGE_STACK_COUNT := &"pearly_hit_damage_stack_count"
const HIT_DAMAGE_POPPER_COUNT := &"pearly_hit_damage_popper_count"
const RESOURCE_FULL_EPSILON := 0.001

var _pearl_haste_active: bool = false

func _ready() -> void:
	super._ready()
	if not resource_changed.is_connected(_on_pearl_resource_changed):
		resource_changed.connect(_on_pearl_resource_changed)
	_check_pearl_resource_full(unit_resource, stats.max_resource if stats != null else 0.0)

func set_combat_active(enabled: bool) -> void:
	if enabled:
		_set_pearl_haste_active(false)
	super.set_combat_active(enabled)
	if enabled:
		unit_resource = 0.0
		if stats != null:
			resource_changed.emit(unit_resource, stats.max_resource, stats.unit_resource_name)
	else:
		_set_pearl_haste_active(false)

func _on_pearl_resource_changed(current: float, maximum: float, _resource_name: String) -> void:
	if active_combat:
		_check_pearl_resource_full(current, maximum)

func _check_pearl_resource_full(current: float, maximum: float) -> void:
	if maximum > 0.0 and current >= maximum - RESOURCE_FULL_EPSILON:
		_set_pearl_haste_active(true)

func _set_pearl_haste_active(enabled: bool) -> void:
	if _pearl_haste_active == enabled:
		return
	_pearl_haste_active = enabled
	if is_instance_valid(_active_projectile) and _active_projectile.has_method("set_wave_haste"):
		_active_projectile.call("set_wave_haste", enabled)
	if enabled:
		show_floating_message("Pearl Haste!", Color(0.55, 0.90, 1.0, 1.0))

func is_pearl_haste_active() -> bool:
	return _pearl_haste_active

func has_hit_damage_stack_upgrade() -> bool:
	return int(active_special_effects.get(HIT_DAMAGE_STACK_ENABLED, 0)) > 0

func enable_hit_damage_stacking() -> bool:
	if not has_hit_damage_stack_upgrade():
		active_special_effects[HIT_DAMAGE_STACK_ENABLED] = 1
		active_special_effects[HIT_DAMAGE_STACK_COUNT] = 0
		active_special_effects[HIT_DAMAGE_POPPER_COUNT] = 1
		return true
	var old_popper_count := get_hit_damage_popper_count()
	var new_popper_count := old_popper_count + 1
	active_special_effects[HIT_DAMAGE_POPPER_COUNT] = new_popper_count
	var bonus_damage := get_hit_damage_stack_count() * (new_popper_count - old_popper_count)
	if bonus_damage > 0 and is_instance_valid(_active_projectile) and _active_projectile.has_method("add_permanent_damage"):
		_active_projectile.call("add_permanent_damage", bonus_damage)
	return true

func get_hit_damage_stack_count() -> int:
	return int(active_special_effects.get(HIT_DAMAGE_STACK_COUNT, 0))

func get_hit_damage_popper_count() -> int:
	if not has_hit_damage_stack_upgrade():
		return 0
	return maxi(1, int(active_special_effects.get(HIT_DAMAGE_POPPER_COUNT, 1)))

func get_hit_damage_bonus() -> int:
	return get_hit_damage_stack_count() * get_hit_damage_popper_count()

func get_damage_per_unit_hit() -> int:
	return get_hit_damage_popper_count()

func record_projectile_unit_hit() -> bool:
	if not has_hit_damage_stack_upgrade():
		return false
	active_special_effects[HIT_DAMAGE_STACK_COUNT] = get_hit_damage_stack_count() + 1
	return true

## Tower-specific Pearly projectile implementation.
func _execute_tower_shot_override(damage: int, damage_type: UnitStats.DamageType) -> bool:
	if projectile_scene == null:
		return false

	var projectile: Node2D = projectile_scene.instantiate() as Node2D
	if projectile == null:
		return false

	projectile.global_position = muzzle.global_position if muzzle != null else global_position
	var stacked_damage := damage + get_hit_damage_bonus()
	if projectile.has_method("setup"):
		projectile.setup(Vector2.RIGHT, stacked_damage, self, damage_type)

	if projectile is Projectile:
		var typed_projectile := projectile as Projectile
		typed_projectile.set_projectile_scale(projectile_scale, projectile_damage_multiplier)
		if projectile is PearlyProjectile:
			(projectile as PearlyProjectile).set_damage_scaled_size(typed_projectile.size_scale)

	get_tree().current_scene.add_child(projectile)

	if projectile is PearlyProjectile:
		_active_projectile = projectile
		var pearly_projectile := projectile as PearlyProjectile
		pearly_projectile.enemy_hit.connect(_on_projectile_enemy_hit)
	return true

func _on_projectile_enemy_hit(enemy: Unit) -> void:
	if pearl_shavings == null or enemy == null or not is_instance_valid(enemy):
		return
	pearl_shavings_dropped.emit(pearl_shavings, enemy)
