class_name Mixie
extends Tower

const CHAIN_LIGHTNING_HITS := 5

@export_range(0.0, 120.0, 1.0) var punch_knockback_px: float = 24.0
@export_range(0.0, 1.0, 0.01) var lightning_repeat_distance_tolerance: float = 0.35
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
	if active_combat:
		_try_full_resource_attack(current, maximum)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if active_combat and stats != null and unit_resource >= stats.max_resource - 0.001:
		_try_full_resource_attack(unit_resource, stats.max_resource)

func _try_full_resource_attack(current: float, maximum: float) -> void:
	if _full_resource_attack_active or not active_combat or maximum <= 0.0:
		return
	if current < maximum - 0.001:
		return
	if not _has_live_enemies():
		return
	_full_resource_attack_active = true
	if not spend_resource(maximum):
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

func _execute_tower_shot_override(damage: int, _damage_type: UnitStats.DamageType) -> bool:
	var target := _find_shooter_target()
	if target == null or not is_instance_valid(target):
		return true
	_spawn_tentacle_punch(target)
	target.take_damage(damage, UnitStats.DamageType.PHYSICAL)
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
		target.take_damage(damage, damage_type)
		already_hit[target.get_instance_id()] = true
		previous_position = target_position
	show_floating_message("Chain Lightning!", lightning_color)

func _select_chain_target(origin: Vector2, already_hit: Dictionary) -> Enemy:
	var nearest: Enemy = null
	var nearest_distance := INF
	var nearest_unhit: Enemy = null
	var nearest_unhit_distance := INF
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Enemy
		if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree() or enemy.is_queued_for_deletion():
			continue
		if enemy.is_downed or enemy.hp <= 0.0:
			continue
		var distance := origin.distance_to(enemy.global_position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = enemy
		if not already_hit.has(enemy.get_instance_id()) and distance < nearest_unhit_distance:
			nearest_unhit_distance = distance
			nearest_unhit = enemy
	if nearest == null:
		return null
	if nearest_unhit != null:
		var tolerance := maxf(48.0, nearest_distance * lightning_repeat_distance_tolerance)
		if nearest_unhit_distance <= nearest_distance + tolerance:
			return nearest_unhit
	return nearest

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
