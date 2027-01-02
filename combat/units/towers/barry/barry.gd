class_name BarryTower
extends Tower

const EMPOWERED_ATTACKS := 3

var empowered_attacks_remaining: int = 0

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not active_combat or is_frozen or is_downed or hp <= 0.0 or stats == null:
		return
	if empowered_attacks_remaining > 0 or stats.max_resource <= 0.0:
		return
	if unit_resource < stats.max_resource - 0.001 or not _has_live_enemies():
		return
	if spend_resource(stats.max_resource):
		empowered_attacks_remaining = EMPOWERED_ATTACKS
		show_floating_message("Barracuda barrage!", Color(0.28, 0.84, 1.0, 1.0))

func _find_shooter_target() -> Enemy:
	if empowered_attacks_remaining > 0:
		for node in get_tree().get_nodes_in_group(&"enemies"):
			var enemy := node as Enemy
			if enemy != null and is_instance_valid(enemy) and enemy.is_inside_tree() and not enemy.is_queued_for_deletion() and not enemy.is_downed and enemy.hp > 0.0:
				return enemy
		return null
	return super._find_shooter_target()

func _execute_tower_shot_override(damage: int, _damage_type: UnitStats.DamageType) -> bool:
	if empowered_attacks_remaining <= 0:
		return false
	var active_board := resolve_board() as Board
	if active_board == null or active_board.rows <= 0:
		return false
	for lane in range(active_board.rows):
		_spawn_barracuda(damage, lane, active_board)
	empowered_attacks_remaining -= 1
	return true

func _spawn_barracuda(damage: int, lane: int, active_board: Board) -> void:
	if projectile_scene == null or active_board == null:
		return
	var projectile := projectile_scene.instantiate() as Node2D
	if projectile == null:
		return
	var spawn_position := muzzle.global_position if muzzle != null else global_position
	spawn_position.y = active_board.cell_to_world_center(Vector2i(0, lane)).y
	projectile.global_position = spawn_position
	if projectile.has_method("setup"):
		projectile.call("setup", Vector2.RIGHT, damage, self, UnitStats.DamageType.MAGIC)
	var host := get_tree().current_scene
	if host == null:
		host = active_board.units_container
	if host != null:
		host.add_child(projectile)
	else:
		projectile.queue_free()

func _has_live_enemies() -> bool:
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Enemy
		if enemy != null and is_instance_valid(enemy) and enemy.is_inside_tree() and not enemy.is_queued_for_deletion() and not enemy.is_downed and enemy.hp > 0.0:
			return true
	return false
