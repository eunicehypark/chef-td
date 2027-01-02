class_name CampEnemyUnit
extends Enemy

signal spawn_enemy_requested(camp: CampEnemyUnit)

@export var resource_gain_per_second: float = 25.0

func _ready() -> void:
	super._ready()
	move_speed = 0.0
	if attack_timer != null:
		attack_timer.stop()

func _physics_process(delta: float) -> void:
	if is_frozen or is_downed or hp <= 0.0:
		return
	tick_regen(delta)

func _process_regen(delta: float) -> void:
	if stats == null or stats.max_resource <= 0.0:
		return
	unit_resource = minf(stats.max_resource, unit_resource + resource_gain_per_second * delta)
	if health_bar != null:
		health_bar.set_resource(unit_resource, stats.max_resource)
	if unit_resource >= stats.max_resource:
		unit_resource = 0.0
		if health_bar != null:
			health_bar.set_resource(unit_resource, stats.max_resource)
		spawn_enemy_requested.emit(self)

func _find_attack_target() -> Unit:
	return null

func perform_attack(_target: Unit) -> void:
	pass
