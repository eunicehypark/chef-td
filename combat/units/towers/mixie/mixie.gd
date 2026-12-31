class_name Mixie
extends Tower

const CHAIN_LIGHTNING_HITS := 5

@export_range(0.0, 120.0, 1.0) var punch_knockback_px: float = 24.0
@export var tentacle_color: Color = Color(0.40, 0.94, 0.88, 1.0)
@export var lightning_color: Color = Color(0.53, 0.86, 1.0, 1.0)

var _lightning_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _full_resource_attack_active: bool = false

func _ready() -> void:
	_lightning_rng.randomize()
	super._ready()
	if not resource_changed.is_connected(_on_resource_changed):
		resource_changed.connect(_on_resource_changed)
	_try_full_resource_attack(unit_resource, stats.max_resource if stats != null else 0.0)

func _on_resource_changed(current: float, maximum: float, _resource_name: String) -> void:
	_try_full_resource_attack(current, maximum)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if stats != null and unit_resource >= stats.max_resource - 0.001:
		_try_full_resource_attack(unit_resource, stats.max_resource)

func _try_full_resource_attack(current: float, maximum: float) -> void:
	if _full_resource_attack_active or maximum <= 0.0:
		return
	if current < maximum - 0.001:
		return
	var active_board := resolve_board()
	if active_board != null:
		if active_board.phase != Board.Phase.COMBAT:
			return
	elif not active_combat:
		return
	if not _has_live_enemies():
		return
	_full_resource_attack_active = true
	if not spend_resource(minf(unit_resource, maximum)):
		_full_resource_attack_active = false
		return
	_perform_chain_lightning()
	_full_resource_attack_active = false

func _has_live_enemies() -> bool:
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Enemy
		if enemy != null and is_instance_valid(enemy) and enemy.is_inside_tree() and not enemy.is_queued_for_deletion() and not enemy.is_downed and enemy.hp > 0.0:
			return true
	return false

func play_base_attack_tween(_target: Unit) -> void:
	pass

## Chooses the first enemy the rightward punch would touch in Mixie's lane.
func _find_shooter_target() -> Enemy:
	var board_node := resolve_board()
	var origin := muzzle.global_position if muzzle != null else global_position
	var tower_row := int(get_meta(&"lane_row")) if has_meta(&"lane_row") else -1
	var attack_reach := maxf(stats.attack_range if stats != null else 1000.0, lane_height)
	var first_contact: Enemy = null
	var first_contact_distance := INF

	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Enemy
		if enemy == null or not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.is_downed or enemy.hp <= 0.0:
			continue
		if board_node != null and tower_row >= 0:
			if enemy.get_grid_cell(board_node).y != tower_row:
				continue
		elif absf(enemy.global_position.y - origin.y) > lane_height * 0.5:
			continue

		var contact_distance := enemy.global_position.x - origin.x - _enemy_half_width(enemy)
		if contact_distance < 0.0 or contact_distance > attack_reach:
			continue
		if contact_distance < first_contact_distance:
			first_contact_distance = contact_distance
			first_contact = enemy
	return first_contact

func _enemy_half_width(enemy: Enemy) -> float:
	var hurtbox_shape := enemy.get_node_or_null("HurtboxArea/CollisionShape2D") as CollisionShape2D
	if hurtbox_shape != null and hurtbox_shape.shape is RectangleShape2D:
		return (hurtbox_shape.shape as RectangleShape2D).size.x * 0.5
	if hurtbox_shape != null and hurtbox_shape.shape is CircleShape2D:
		return (hurtbox_shape.shape as CircleShape2D).radius
	if hurtbox_shape != null and hurtbox_shape.shape is CapsuleShape2D:
		return (hurtbox_shape.shape as CapsuleShape2D).radius
	return maxf(12.0, enemy.hover_radius * 0.5)

func _execute_tower_shot_override(damage: int, _damage_type: UnitStats.DamageType) -> bool:
	var target := _find_shooter_target()
	if target == null or not is_instance_valid(target):
		return true
	_spawn_tentacle_punch(target)
	target.take_damage_from(self, damage, UnitStats.DamageType.PHYSICAL, true)
	if target is Enemy and is_instance_valid(target) and target.hp > 0.0:
		var enemy := target as Enemy
		enemy.global_position.x += punch_knockback_px
		var active_board := resolve_board()
		if active_board != null:
			enemy.clamp_to_board(active_board, enemy.board_padding)
	return true

func _perform_chain_lightning() -> void:
	var previous_position := global_position
	var already_hit: Dictionary = {}
	var damage := stats.get_default_damage() if stats != null else 10
	var damage_type := UnitStats.DamageType.MAGIC
	for _hop in range(CHAIN_LIGHTNING_HITS):
		var target := _select_chain_target(previous_position, already_hit)
		if target == null:
			break
		var target_position := target.global_position
		_spawn_lightning_arc(previous_position, target_position)
		target.take_damage_from(self, damage, damage_type, false)
		already_hit[target.get_instance_id()] = true
		previous_position = target_position
	show_floating_message("Chain Lightning!", lightning_color)

func _select_chain_target(origin: Vector2, already_hit: Dictionary) -> Enemy:
	var nearest_unhit: Enemy = null
	var nearest_unhit_distance := INF
	var nearest_live: Enemy = null
	var nearest_live_distance := INF
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Enemy
		if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree() or enemy.is_queued_for_deletion():
			continue
		if enemy.is_downed or enemy.hp <= 0.0:
			continue
		var distance := origin.distance_to(enemy.global_position)
		if distance < nearest_live_distance:
			nearest_live_distance = distance
			nearest_live = enemy
		if not already_hit.has(enemy.get_instance_id()) and distance < nearest_unhit_distance:
			nearest_unhit_distance = distance
			nearest_unhit = enemy
	return nearest_unhit if nearest_unhit != null else nearest_live

func _spawn_tentacle_punch(target: Unit) -> void:
	if target == null or not is_instance_valid(target):
		return
	var start := global_position + Vector2(12.0, 0.0)
	var end := target.global_position
	_spawn_line_effect(start, end, tentacle_color, 9.0, 0.18, false)

func _spawn_lightning_arc(start: Vector2, end: Vector2) -> void:
	_spawn_line_effect(start, end, lightning_color, 4.0, 0.24, true)

func _spawn_line_effect(start: Vector2, finish: Vector2, color: Color, line_width: float, lifetime: float, jagged: bool) -> void:
	var effect_parent := get_tree().current_scene as Node2D
	if effect_parent == null:
		effect_parent = get_parent() as Node2D
	if effect_parent == null:
		return
	var line := Line2D.new()
	line.width = line_width
	line.default_color = color
	line.z_index = 40
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	var points := PackedVector2Array()
	var delta := finish - start
	var normal := Vector2(-delta.y, delta.x).normalized()
	var segments := 6 if jagged else 3
	for index in range(segments + 1):
		var ratio := float(index) / float(segments)
		var point := start.lerp(finish, ratio)
		if jagged and index > 0 and index < segments:
			point += normal * _lightning_rng.randf_range(-15.0, 15.0)
		points.append(effect_parent.to_local(point))
	effect_parent.add_child(line)
	line.points = points
	var fade := line.create_tween()
	fade.tween_property(line, "modulate:a", 0.0, lifetime)
	fade.tween_callback(line.queue_free)
