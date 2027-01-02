class_name IllioTower
extends Tower

const ICE_STUN_SECONDS := 0.5

@export var yeti_drain_per_second: float = 5.0
@export_range(0.0, 1.0, 0.01) var yeti_damage_max_hp_fraction: float = 0.12
@export var ice_damage: int = 12
@export var ice_stun_seconds: float = ICE_STUN_SECONDS

var is_yeti: bool = false
var _normal_texture: Texture2D
var _yeti_texture: Texture2D
var _body_sprite: Sprite2D

func _ready() -> void:
	_normal_texture = preload("res://combat/units/towers/illio/ilio.png")
	_yeti_texture = preload("res://combat/units/towers/illio/ilio_big.png")
	super._ready()
	_body_sprite = get_node_or_null("Body/Sprite2D") as Sprite2D
	_update_form_visual()

func _process_regen(delta: float) -> void:
	if is_frozen or stats == null:
		return
	if stats.hp_regen > 0.0 and hp < float(stats.max_hp):
		set_hp_value(hp + stats.hp_regen * delta, false)
	if is_yeti:
		unit_resource = maxf(0.0, unit_resource - yeti_drain_per_second * delta)
		resource_changed.emit(unit_resource, stats.max_resource, stats.unit_resource_name)
		_sync_health_bar(false)
		if unit_resource <= 0.001:
			unit_resource = 0.0
			_set_yeti_form(false)
		return
	if stats.resource_regen != 0.0:
		unit_resource = minf(stats.max_resource, unit_resource + stats.resource_regen * delta)
		resource_changed.emit(unit_resource, stats.max_resource, stats.unit_resource_name)
		_sync_health_bar(false)
		if stats.max_resource > 0.0 and unit_resource >= stats.max_resource - 0.001:
			_set_yeti_form(true)

func _find_shooter_target() -> Enemy:
	var board := resolve_board() as Board
	var origin_cell := get_grid_cell(board) if board != null else Vector2i.ZERO
	var nearest: Enemy
	var nearest_distance := INF
	var tower_row := int(get_meta(&"lane_row")) if has_meta(&"lane_row") else -1
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Enemy
		if not _is_live_enemy(enemy):
			continue
		if board != null:
			var cell := enemy.get_grid_cell(board)
			if is_yeti:
				if absi(cell.x - origin_cell.x) > 2 or absi(cell.y - origin_cell.y) > 2:
					continue
			elif tower_row >= 0 and cell.y != tower_row:
				continue
		else:
			if not is_yeti and absf(enemy.global_position.y - global_position.y) > lane_height * 0.5:
				continue
			if is_yeti and (absf(enemy.global_position.x - global_position.x) > lane_height * 2.5 or absf(enemy.global_position.y - global_position.y) > lane_height * 2.5):
				continue
		var distance := absf(enemy.global_position.x - global_position.x) if not is_yeti else global_position.distance_squared_to(enemy.global_position)
		if not is_yeti and distance > maxf(stats.attack_range if stats != null else 1000.0, lane_height):
			continue
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = enemy
	return nearest

func _execute_tower_shot_override(_damage: int, _damage_type: UnitStats.DamageType) -> bool:
	var target := _find_shooter_target()
	if target == null:
		return true
	if is_yeti:
		var yeti_board := resolve_board() as Board
		var origin_cell := get_grid_cell(yeti_board) if yeti_board != null else Vector2i.ZERO
		var hit_damage := maxi(1, roundi(float(stats.max_hp) * yeti_damage_max_hp_fraction))
		for node in get_tree().get_nodes_in_group(&"enemies"):
			var enemy := node as Enemy
			if not _is_live_enemy(enemy):
				continue
			if yeti_board != null:
				var cell := enemy.get_grid_cell(yeti_board)
				if absi(cell.x - origin_cell.x) > 2 or absi(cell.y - origin_cell.y) > 2:
					continue
			elif absf(enemy.global_position.x - global_position.x) > lane_height * 2.5 or absf(enemy.global_position.y - global_position.y) > lane_height * 2.5:
				continue
			enemy.take_damage_from(self, hit_damage, UnitStats.DamageType.MAGIC, true)
		return true
	var ice_board := resolve_board() as Board
	if ice_board == null:
		return true
	var projectile := preload("res://combat/units/towers/illio/ice_fall.gd").new() as IllioIceFall
	if projectile == null:
		return true
	var target_cell := target.get_grid_cell(ice_board)
	projectile.setup(ice_board, target_cell, self, ice_damage, ice_stun_seconds)
	projectile.global_position = ice_board.cell_to_world_center(target_cell) + Vector2(0.0, -ice_board.cell_size.y * 2.0)
	var host := get_tree().current_scene
	if host == null:
		host = ice_board.units_container
	if host != null:
		host.add_child(projectile)
	else:
		projectile.queue_free()
	return true

func _set_yeti_form(enabled: bool) -> void:
	if is_yeti == enabled:
		return
	is_yeti = enabled
	_update_form_visual()
	show_floating_message("Yeti form!" if enabled else "Form ended", Color(0.55, 0.86, 1.0))

func _update_form_visual() -> void:
	if _body_sprite == null:
		return
	_body_sprite.texture = _yeti_texture if is_yeti else _normal_texture
	_body_sprite.scale = Vector2(0.72, 0.72) if is_yeti else Vector2(0.48, 0.48)

func _is_live_enemy(enemy: Enemy) -> bool:
	return enemy != null and is_instance_valid(enemy) and enemy.is_inside_tree() and not enemy.is_queued_for_deletion() and not enemy.is_downed and enemy.hp > 0.0
