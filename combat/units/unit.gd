class_name Unit
extends Node2D

signal unit_died(unit: Unit)
signal hp_changed(current: float, max_hp: float)
signal freeze_state_changed(frozen: bool)
signal combat_state_changed(active: bool)
signal attack_landed(target: Unit, attack_number: int)
signal shield_changed(amount: float)

## Display name of the unit
@export var unit_name: String = ""

## Stat sheet of the unit. If no UnitStats is passed, a new one is initialized with default values.
@export var stats: UnitStats

@export var attack_interval: float = 1.0
@export var attack_range: float = 180.0:
	set(value):
		attack_range = maxf(16.0, value)
		_sync_attack_area_shape()
		if is_inside_tree():
			_sync_range_indicator()
@export var apply_stats_attack_range: bool = false
@export var sync_attack_area_radius: bool = false
@export var regen_outside_combat: bool = false
@export var shield_decay_rate: float = 2.0
@export var protected_by_adds: bool = false
@export var hoverable: bool = true
@export var hover_radius: float = 44.0
@export var hover_glow_color: Color = Color(1.0, 0.92, 0.45, 0.55)
@export var enemy_glow_color: Color = Color(1.0, 0.42, 0.35, 0.55)
@export var resource_bar_color: Color = Color(0.05, 0.35, 0.95, 0.95)
@export var target_group: StringName = &"enemies"
@export var target_groups: Array[StringName] = []

@export_group("Grid Range")
@export var use_grid_attack_range: bool = true
@export var grid_attack_range: int = 1 # 1 = adjacent squares including diagonals
enum HoverShape { TILE, RADIAL }
## Whether melee/range hover indicators use Chebyshev tiles or a pure radial pixel circle.
@export var hover_shape: HoverShape = HoverShape.RADIAL

@export_group("Range Indicator")
@export var show_range_indicator: bool = true
@export var range_indicator_always_visible: bool = false
@export var range_indicator_on_hover: bool = true
@export var range_fill_color: Color = Color(1.0, 0.85, 0.35, 0.08)
@export var range_border_color: Color = Color(1.0, 0.85, 0.35, 0.45)
@export var enemy_range_fill_color: Color = Color(1.0, 0.38, 0.32, 0.07)
@export var enemy_range_border_color: Color = Color(1.0, 0.38, 0.32, 0.38)

@onready var health_bar: HealthBar = get_node_or_null("HealthBar") as HealthBar
@onready var attack_area: Area2D = get_node_or_null("AttackArea") as Area2D
@onready var attack_shape: CollisionShape2D = get_node_or_null("AttackArea/CollisionShape2D") as CollisionShape2D
@onready var attack_timer: Timer = get_node_or_null("AttackTimer") as Timer

var hp: float = 0.0
var unit_resource: float = 0.0
var is_downed: bool = false
var is_frozen: bool = false
var active_combat: bool = false
## Amount of Osmosis shield currently protecting this unit.
var osmosis_shield: float = 0.0

## Count of basic attacks landed since last attack reset
var attack_count: int = 0

var base_stats: UnitStats
var active_modifiers: Array[StatModifier] = []
## Runtime effect stacks granted by modular dishes and unit abilities.
var active_special_effects: Dictionary = {}

var _timer_was_paused_before_freeze: bool = false
var _timer_was_stopped_before_freeze: bool = false

var _hover_highlighted: bool = false
var _hover_glow: Sprite2D = null
var _range_indicator: _UnitRangeIndicator = null
var _damage_numbers: DamageNumbers = null
var _base_attack_tween: Tween = null
var _osmosis_shield_visual: Line2D = null
var _damage_flash_tween: Tween = null
var _damage_recoil_tween: Tween = null
var _damage_recoil_base_position: Vector2 = Vector2.ZERO
var _damage_flash_items: Array[CanvasItem] = []
var _damage_flash_original_materials: Array[Material] = []
var _damage_flash_materials: Array[ShaderMaterial] = []
var _damage_flash_shader: Shader

func _enter_tree() -> void:
	add_to_group(&"units")
	add_to_group(&"board_blockers")

func _ready() -> void:
	_init_stats()
	call_deferred("sync_visual_size_to_cell")
	hp = float(stats.max_hp)
	unit_resource = float(stats.get_clamped_start_resource())
	if health_bar != null and is_in_group(&"enemies"):
		health_bar.set_hp_color(Color(0.95, 0.12, 0.12, 1.0))
	_sync_health_bar(true)
	_sync_attack_area_shape()
	_sync_range_indicator()
	_ensure_damage_numbers()

	if attack_timer != null:
		attack_timer.wait_time = attack_interval
		if not attack_timer.timeout.is_connected(_on_attack_timeout):
			attack_timer.timeout.connect(_on_attack_timeout)

## Stretches this unit's visible body to the current board cell without scaling gameplay nodes.
func sync_visual_size_to_cell() -> void:
	if not is_inside_tree():
		return
	var board := resolve_board()
	if board == null or not is_instance_valid(board) or not ("cell_size" in board):
		return
	var cell_size: Vector2 = board.get("cell_size")
	if cell_size.x <= 0.0 or cell_size.y <= 0.0:
		return
	var visual := get_node_or_null("Visuals/Body") as Node2D
	if visual == null:
		visual = get_node_or_null("Body") as Node2D
	if visual == null:
		return

	if not visual.has_meta(&"cell_fill_base_scale"):
		visual.set_meta(&"cell_fill_base_scale", visual.scale)
		visual.set_meta(&"cell_fill_base_position", visual.position)
	var rects: Array[Rect2] = []
	_collect_visual_rects(visual, visual, rects)
	if rects.is_empty():
		return
	var bounds := rects[0]
	for i in range(1, rects.size()):
		bounds = bounds.merge(rects[i])
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return

	var base_scale: Vector2 = visual.get_meta(&"cell_fill_base_scale")
	var base_position: Vector2 = visual.get_meta(&"cell_fill_base_position")
	var base_scale_abs := Vector2(absf(base_scale.x), absf(base_scale.y))
	if base_scale_abs.x <= 0.0 or base_scale_abs.y <= 0.0:
		return
	var fill_scale := cell_size / (bounds.size * base_scale_abs)
	visual.scale = base_scale * fill_scale
	var scaled_bounds_position := Vector2(bounds.position.x * visual.scale.x, bounds.position.y * visual.scale.y)
	visual.position = base_position - scaled_bounds_position + Vector2(-cell_size.x * 0.5, -cell_size.y * 0.6)
	if health_bar != null:
		var bar_size := health_bar.size
		if bar_size.x <= 0.0:
			bar_size.x = health_bar.custom_minimum_size.x
		if bar_size.y <= 0.0:
			bar_size.y = health_bar.custom_minimum_size.y
		health_bar.position = Vector2(-bar_size.x * 0.5, -cell_size.y * 0.6 - bar_size.y - 4.0)

func _collect_visual_rects(node: Node, visual_root: Node2D, rects: Array[Rect2]) -> void:
	if node is Node2D and node is CanvasItem and (node as CanvasItem).is_visible_in_tree():
		var item := node as Node2D
		var local_rect := Rect2()
		var has_rect := false
		if item is Sprite2D:
			local_rect = (item as Sprite2D).get_rect()
			has_rect = true
		elif item is Polygon2D:
			var polygon := (item as Polygon2D).polygon
			if not polygon.is_empty():
				var min_point: Vector2 = polygon[0]
				var max_point: Vector2 = polygon[0]
				for point_index in range(1, polygon.size()):
					min_point = min_point.min(polygon[point_index])
					max_point = max_point.max(polygon[point_index])
				local_rect = Rect2(min_point, max_point - min_point)
				has_rect = true
		elif item is AnimatedSprite2D:
			var animated := item as AnimatedSprite2D
			if animated.sprite_frames != null and animated.sprite_frames.has_animation(animated.animation) and animated.frame >= 0 and animated.frame < animated.sprite_frames.get_frame_count(animated.animation):
				var texture := animated.sprite_frames.get_frame_texture(animated.animation, animated.frame)
				if texture != null:
					var texture_size := texture.get_size()
					var rect_origin := animated.offset - texture_size * 0.5 if animated.centered else animated.offset
					local_rect = Rect2(rect_origin, texture_size)
					has_rect = true
		if has_rect:
			var relative_transform := visual_root.global_transform.affine_inverse() * item.global_transform
			var corners := [local_rect.position, Vector2(local_rect.end.x, local_rect.position.y), local_rect.end, Vector2(local_rect.position.x, local_rect.end.y)]
			var first_point: Vector2 = relative_transform * corners[0]
			var min_point := first_point
			var max_point := first_point
			for corner_index in range(1, corners.size()):
				var point: Vector2 = relative_transform * corners[corner_index]
				min_point = min_point.min(point)
				max_point = max_point.max(point)
			rects.append(Rect2(min_point, max_point - min_point))
	for child in node.get_children():
		_collect_visual_rects(child, visual_root, rects)

func reset_attack_count() -> void:
	attack_count = 0

func record_attack_landed(target: Unit) -> int:
	attack_count += 1
	attack_landed.emit(target, attack_count)
	return attack_count

func set_combat_active(enabled: bool) -> void:
	if is_downed and enabled:
		enabled = false
	var changed: bool = active_combat != enabled
	active_combat = enabled

	if attack_timer != null:
		if enabled and not is_frozen and not is_downed and hp > 0.0 and attack_timer.is_stopped():
			attack_timer.start()
		elif not enabled:
			attack_timer.stop()

	_on_combat_state_changed(enabled)
	if changed:
		combat_state_changed.emit(enabled)

func is_combat_active() -> bool:
	return active_combat

# Subclasses can override this for combat-entry/exit hooks.
func _on_combat_state_changed(_active: bool) -> void:
	pass

func tick_shield_decay(delta: float) -> void:
	if is_frozen or is_downed or hp <= 0.0 or osmosis_shield <= 0.0 or shield_decay_rate <= 0.0:
		return
	var new_shield := maxf(0.0, osmosis_shield - shield_decay_rate * delta)
	if not is_equal_approx(new_shield, osmosis_shield):
		set_shield(new_shield)

func tick_regen(delta: float) -> void:
	if is_frozen or is_downed or hp <= 0.0:
		return
	if osmosis_shield > 0.0:
		tick_shield_decay(delta)
	if not active_combat and not regen_outside_combat:
		return
	_process_regen(delta)

# Subclasses override this to apply HP/resource regeneration.
func _process_regen(_delta: float) -> void:
	pass

func set_protected_by_adds(shielded: bool) -> void:
	protected_by_adds = shielded

func is_damage_shielded() -> bool:
	if protected_by_adds:
		return true
	if has_meta(&"protected_by_adds") and bool(get_meta(&"protected_by_adds")):
		return true
	return false

func set_frozen(frozen: bool) -> void:
	if is_frozen == frozen:
		return
	is_frozen = frozen

	if attack_timer != null:
		if frozen:
			_timer_was_paused_before_freeze = attack_timer.paused
			_timer_was_stopped_before_freeze = attack_timer.is_stopped()
			attack_timer.paused = true
		else:
			attack_timer.paused = _timer_was_paused_before_freeze
			if not _timer_was_stopped_before_freeze and not is_downed and hp > 0.0 and attack_timer.is_stopped():
				attack_timer.start()

	_on_freeze_changed(frozen)
	freeze_state_changed.emit(frozen)

func is_unit_frozen() -> bool:
	return is_frozen

func can_act() -> bool:
	return not is_downed and not is_frozen and hp > 0.0

func can_attack() -> bool:
	if is_downed or hp <= 0.0:
		return false
	if use_grid_attack_range and grid_attack_range > 0:
		return not get_effective_target_groups().is_empty()
	if attack_range <= 0.0:
		return false
	return not get_effective_target_groups().is_empty()

# Subclasses can override this for visual/audio freeze hooks (e.g., tweens, anims).
func _on_freeze_changed(_frozen: bool) -> void:
	pass

func resolve_board() -> Node2D:
	var parent_node := get_parent()
	if parent_node != null and parent_node.get_script() != null:
		if parent_node.has_method("cell_to_world_center") and "cols" in parent_node and "rows" in parent_node:
			return parent_node as Node2D
	if parent_node != null and parent_node.get_parent() != null:
		var grand := parent_node.get_parent()
		if grand.has_method("cell_to_world_center") and "cols" in grand and "rows" in grand:
			return grand as Node2D
	return get_tree().get_first_node_in_group(&"board") as Node2D

func get_grid_cell(board_node: Node2D = null) -> Vector2i:
	var board := board_node if board_node != null else resolve_board()
	if board == null or not is_instance_valid(board):
		return Vector2i(-9999, -9999)
	if board.has_method("world_to_cell"):
		return board.call("world_to_cell", global_position)
	if "cell_size" in board:
		var cell_size: Vector2 = board.get("cell_size")
		if cell_size.x > 0.0 and cell_size.y > 0.0:
			var cols: int = int(board.get("cols")) if "cols" in board else 9999
			var rows: int = int(board.get("rows")) if "rows" in board else 9999
			return Vector2i(
				clampi(floori((global_position.x - board.global_position.x) / cell_size.x), 0, maxi(0, cols - 1)),
				clampi(floori((global_position.y - board.global_position.y) / cell_size.y), 0, maxi(0, rows - 1))
			)
	return Vector2i(-9999, -9999)

func is_target_in_attack_range(target: Unit, board_node: Node2D = null, fallback_pixel_range: float = -1.0) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var board := board_node if board_node != null else resolve_board()
	if use_grid_attack_range and board != null and grid_attack_range > 0:
		var a := get_grid_cell(board)
		var b := target.get_grid_cell(board)
		if a.x > -9000 and b.x > -9000:
			var chebyshev := maxi(absi(a.x - b.x), absi(a.y - b.y))
			return chebyshev <= grid_attack_range
	var r := fallback_pixel_range if fallback_pixel_range >= 0.0 else attack_range
	return global_position.distance_squared_to(target.global_position) <= r * r

func clamp_to_board(board_node: Node2D = null, padding: float = 0.0, max_col_inclusive: int = -1) -> void:
	if not is_inside_tree():
		return
	var target: Node2D = board_node if board_node != null else resolve_board()
	if target == null or not is_instance_valid(target):
		return
	if not ("cols" in target and "rows" in target and "cell_size" in target):
		return

	var cols: int = int(target.get("cols"))
	var rows: int = int(target.get("rows"))
	var cell_size: Vector2 = target.get("cell_size")
	if cols <= 0 or rows <= 0 or cell_size.x <= 0.0 or cell_size.y <= 0.0:
		return

	if max_col_inclusive >= 0:
		cols = mini(cols, max_col_inclusive + 1)

	var board_origin: Vector2 = target.global_position
	var board_size := Vector2(float(cols) * cell_size.x, float(rows) * cell_size.y)
	var min_pos := board_origin + Vector2(padding, padding)
	var max_pos := board_origin + board_size - Vector2(padding, padding)

	if max_pos.x < min_pos.x:
		max_pos.x = min_pos.x
	if max_pos.y < min_pos.y:
		max_pos.y = min_pos.y

	global_position = Vector2(
		clampf(global_position.x, min_pos.x, max_pos.x),
		clampf(global_position.y, min_pos.y, max_pos.y)
	)

func _init_stats() -> void:
	if stats == null:
		stats = UnitStats.new()
		stats.max_hp = 100
		stats.attack_damage = 10
		stats.attack_range = attack_range
	else:
		stats = stats.duplicate(true) as UnitStats
	base_stats = stats.duplicate(true) as UnitStats
	if apply_stats_attack_range and stats.attack_range > 0.0:
		attack_range = stats.attack_range

func get_effective_target_groups() -> Array[StringName]:
	if not target_groups.is_empty():
		return target_groups
	if target_group != &"":
		return [target_group]
	return []

## sets the hp value of this unit, checking if unit should be downed
func set_hp_value(new_hp: float, allow_down: bool = true) -> void:
	var max_hp_val: float = float(stats.max_hp) if stats != null else new_hp
	var previous_hp := hp
	if allow_down:
		hp = clampf(new_hp, 0.0, max_hp_val)
	else:
		hp = clampf(new_hp, 0.0, max_hp_val)

	var hp_delta := hp - previous_hp

	_sync_health_bar(false)
	hp_changed.emit(hp, max_hp_val)

	if allow_down and hp <= 0.0 and not is_downed:
		_on_hp_depleted()

func take_damage(
	amount: int,
	damage_type: UnitStats.DamageType = UnitStats.DamageType.PHYSICAL,
	ignore_add_protection: bool = false,
	source: Unit = null
) -> void:
	if is_downed or (is_damage_shielded() and not ignore_add_protection):
		return
	var final_damage: int = stats.calculate_damage_taken(amount, damage_type) if stats != null else amount
	if osmosis_shield > 0.0:
		var absorbed := minf(osmosis_shield, float(final_damage))
		osmosis_shield -= absorbed
		final_damage = maxi(0, roundi(float(final_damage) - absorbed))
		set_meta(&"osmosis_shield", osmosis_shield)
		_sync_health_bar(false)
		shield_changed.emit(osmosis_shield)
		if absorbed >= 0.5:
			_spawn_damage_number_shield(absorbed)
	print("[Unit] take_damage ", name, " id=", get_instance_id(), " dmg=", final_damage, " hp=", hp)
	if final_damage <= 0:
		return
	_play_damage_flash()
	_play_damage_recoil(source)
	set_hp_value(hp - float(final_damage), true)
	_spawn_damage_number(float(final_damage), false)

func _play_damage_flash() -> void:
	if _damage_flash_tween != null and _damage_flash_tween.is_valid():
		_damage_flash_tween.kill()
	_restore_damage_flash_materials()
	var visual := _get_attack_visual()
	if visual == null:
		return
	if _damage_flash_shader == null:
		_damage_flash_shader = Shader.new()
		_damage_flash_shader.code = "shader_type canvas_item;\nuniform float flash_amount : hint_range(0.0, 1.0) = 0.0;\nvoid fragment() { COLOR.rgb = mix(COLOR.rgb, vec3(1.0), flash_amount); }"
	_collect_damage_flash_items(visual)
	if _damage_flash_items.is_empty():
		return
	for index in _damage_flash_items.size():
		var flash_material := ShaderMaterial.new()
		flash_material.shader = _damage_flash_shader
		flash_material.set_shader_parameter("flash_amount", 1.0)
		_damage_flash_materials.append(flash_material)
		_damage_flash_items[index].material = flash_material
	_damage_flash_tween = create_tween()
	_damage_flash_tween.tween_interval(0.125)
	for flash_material in _damage_flash_materials:
		_damage_flash_tween.parallel().tween_property(flash_material, "shader_parameter/flash_amount", 0.0, 0.125)
	_damage_flash_tween.finished.connect(_restore_damage_flash_materials, CONNECT_ONE_SHOT)

func _play_damage_recoil(source: Unit = null) -> void:
	var visual := _get_attack_visual()
	if visual == null:
		return
	if _damage_recoil_tween != null and _damage_recoil_tween.is_valid():
		_damage_recoil_tween.kill()
		visual.position = _damage_recoil_base_position
	var push_direction := Vector2.LEFT
	if source != null and is_instance_valid(source):
		var away_from_source := global_position - source.global_position
		if away_from_source.length_squared() > 0.01:
			push_direction = away_from_source.normalized()
	_damage_recoil_base_position = visual.position
	_damage_recoil_tween = create_tween()
	_damage_recoil_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_damage_recoil_tween.tween_property(visual, "position", _damage_recoil_base_position + push_direction * 5.0, 0.09)
	_damage_recoil_tween.set_ease(Tween.EASE_OUT)
	_damage_recoil_tween.tween_property(visual, "position", _damage_recoil_base_position, 0.16)

func _collect_damage_flash_items(node: Node) -> void:
	if node is CanvasItem:
		var canvas_item := node as CanvasItem
		_damage_flash_items.append(canvas_item)
		_damage_flash_original_materials.append(canvas_item.material)
	for child in node.get_children():
		_collect_damage_flash_items(child)

func _restore_damage_flash_materials() -> void:
	for index in mini(_damage_flash_items.size(), _damage_flash_original_materials.size()):
		var item := _damage_flash_items[index]
		if is_instance_valid(item):
			item.material = _damage_flash_original_materials[index]
	_damage_flash_items.clear()
	_damage_flash_original_materials.clear()
	_damage_flash_materials.clear()

## Applies damage with source and attack-style metadata for reactive enemy defenses.
func take_damage_from(_source: Unit, amount: int, damage_type: UnitStats.DamageType = UnitStats.DamageType.PHYSICAL, _is_melee: bool = false) -> void:
	take_damage(amount, damage_type, false, _source)

## default method for spending resource.
func spend_resource(amount: float) -> bool:
	if amount <= 0.0:
		return true
	if unit_resource < amount:
		return false
	unit_resource -= amount
	_sync_health_bar(false)
	return true

## Sets the Osmosis shield amount displayed and applied to this unit.
func set_shield(amount: float) -> void:
	osmosis_shield = maxf(0.0, amount)
	set_meta(&"osmosis_shield", osmosis_shield)
	if osmosis_shield <= 0.0:
		clear_shield_visual()
	_sync_health_bar(false)
	shield_changed.emit(osmosis_shield)

## Shows the persistent Osmosis ring as a child of this unit so reset/removal
## automatically clears the visual with the unit.
func set_shield_visual(amount: float) -> void:
	if amount <= 0.0:
		clear_shield_visual()
		return
	if _osmosis_shield_visual == null or not is_instance_valid(_osmosis_shield_visual):
		_osmosis_shield_visual = Line2D.new()
		_osmosis_shield_visual.name = "OsmosisShieldRing"
		_osmosis_shield_visual.width = 2.0
		_osmosis_shield_visual.default_color = Color(0.35, 0.78, 1.0, 0.38)
		_osmosis_shield_visual.begin_cap_mode = Line2D.LINE_CAP_ROUND
		_osmosis_shield_visual.end_cap_mode = Line2D.LINE_CAP_ROUND
		_osmosis_shield_visual.z_as_relative = false
		_osmosis_shield_visual.z_index = 150
		add_child(_osmosis_shield_visual)
	var radius := clampf(float(stats.max_hp) * 0.08, 28.0, 64.0) if stats != null else 38.0
	var points := PackedVector2Array()
	for i in range(33):
		var angle := TAU * float(i) / 32.0
		points.append(Vector2(cos(angle), sin(angle)) * radius)
	_osmosis_shield_visual.points = points
	_osmosis_shield_visual.position = Vector2.ZERO
	_osmosis_shield_visual.visible = true

## Removes the unit-owned Osmosis ring.
func clear_shield_visual() -> void:
	if _osmosis_shield_visual != null and is_instance_valid(_osmosis_shield_visual):
		_osmosis_shield_visual.queue_free()
	_osmosis_shield_visual = null

## Ensures a shared floating-number renderer exists in the current scene.
func _ensure_damage_numbers() -> DamageNumbers:
	if _damage_numbers != null and is_instance_valid(_damage_numbers):
		return _damage_numbers
	var scene := get_tree().current_scene
	if scene != null:
		var existing := scene.get_node_or_null(^"DamageNumbers") as DamageNumbers
		if existing != null:
			_damage_numbers = existing
			return _damage_numbers
		var controller := DamageNumbers.new()
		controller.name = "DamageNumbers"
		scene.call_deferred(&"add_child", controller)
		_damage_numbers = controller
	return _damage_numbers

func _spawn_damage_number(amount: float, is_crit: bool = false) -> void:
	var controller := _ensure_damage_numbers()
	if controller != null:
		controller.spawn_damage(global_position + Vector2(0.0, -32.0), amount, is_crit, Color(1.0, 0.32, 0.28))

func _spawn_damage_number_heal(amount: float) -> void:
	var controller := _ensure_damage_numbers()
	if controller != null:
		controller.spawn_heal(global_position + Vector2(0.0, -32.0), amount)

func _spawn_damage_number_shield(amount: float) -> void:
	var controller := _ensure_damage_numbers()
	if controller != null:
		controller.spawn_shield(global_position + Vector2(0.0, -32.0), amount)

## Displays a short floating gameplay message above this unit.
func show_floating_message(message: String, color: Color = Color(0, 0, 0, 0)) -> void:
	var controller := _ensure_damage_numbers()
	if controller != null:
		controller.spawn_message(global_position + Vector2(0.0, -44.0), message, color)

func heal(amount: float) -> void:
	if amount <= 0.0 or stats == null:
		return
	var before_hp := hp
	set_hp_value(hp + amount, false)
	var healed := maxf(0.0, hp - before_hp)
	if healed >= 0.5:
		_spawn_damage_number_heal(healed)

func receive_dish(dish: DishData) -> void:
	apply_dish(dish)

func apply_dish(dish: DishData, selected_skill_id: StringName = &"") -> void:
	if dish == null:
		return

	var prev_max_hp: float = float(stats.max_hp) if stats != null else hp
	var hp_delta_bonus: float = 0.0

	for mod in dish.modifiers:
		if mod == null:
			continue
		var copy := mod.duplicate(true) as StatModifier
		active_modifiers.append(copy)

	_recalculate_stats()

	if stats != null:
		var new_max_hp: float = float(stats.max_hp)
		if new_max_hp > prev_max_hp:
			hp_delta_bonus = new_max_hp - prev_max_hp
		set_hp_value(hp + hp_delta_bonus, false)

	for eff in dish.special_effects:
		match eff:
			&"heal":
				heal(float(stats.max_hp) * 0.25 if stats != null else 25.0)
			&"full_heal":
				if stats != null:
					set_hp_value(float(stats.max_hp), false)

	for effect in dish.effects:
		if effect != null and (effect.skill_id == &"" or effect.skill_id == selected_skill_id):
			effect.apply_to_unit(self)

func grant_special_effect(effect_id: StringName, stacks: int = 1) -> void:
	if effect_id == &"" or stacks <= 0:
		return
	active_special_effects[effect_id] = int(active_special_effects.get(effect_id, 0)) + stacks

func tick_modifier_waves() -> void:
	if active_modifiers.is_empty():
		return
	var kept: Array[StatModifier] = []
	for mod in active_modifiers:
		if mod == null:
			continue
		if mod.duration_waves > 0:
			mod.duration_waves -= 1
			if mod.duration_waves > 0:
				kept.append(mod)
		else:
			kept.append(mod)
	active_modifiers = kept
	_recalculate_stats()
	set_hp_value(hp, false)

func _recalculate_stats() -> void:
	if base_stats == null:
		return
	stats = base_stats.duplicate(true) as UnitStats

	var flat_sums: Dictionary = {}
	var pct_sums: Dictionary = {}

	for mod in active_modifiers:
		if mod == null or mod.stat_name == &"":
			continue
		match mod.operation:
			StatModifier.Operation.ADD_FLAT:
				flat_sums[mod.stat_name] = float(flat_sums.get(mod.stat_name, 0.0)) + mod.value
			StatModifier.Operation.MULTIPLY_PCT:
				pct_sums[mod.stat_name] = float(pct_sums.get(mod.stat_name, 0.0)) + mod.value

	var all_keys: Dictionary = {}
	for k in flat_sums.keys():
		all_keys[k] = true
	for k in pct_sums.keys():
		all_keys[k] = true

	for stat_key in all_keys.keys():
		var prop := StringName(stat_key)
		if not (prop in stats):
			continue
		var base_val: Variant = stats.get(prop)
		var flat_add: float = float(flat_sums.get(prop, 0.0))
		var pct_add: float = float(pct_sums.get(prop, 0.0))

		if base_val is int:
			var combined := (float(base_val) + flat_add) * maxf(0.0, 1.0 + pct_add)
			stats.set(prop, roundi(combined))
		elif base_val is float:
			var combined := (float(base_val) + flat_add) * maxf(0.0, 1.0 + pct_add)
			stats.set(prop, combined)

	if apply_stats_attack_range and stats.attack_range > 0.0:
		attack_range = stats.attack_range
	_sync_health_bar(false)
	_sync_range_indicator()

func _sync_health_bar(use_setup: bool) -> void:
	if health_bar == null or stats == null:
		return
	if use_setup:
		health_bar.setup(roundi(hp), stats.max_hp)
	else:
		health_bar.set_hp(roundi(hp))
	if health_bar.has_method("set_shield"):
		health_bar.call("set_shield", osmosis_shield)
	if health_bar.has_method("set_resource"):
		var current_resource := 0.0
		if "unit_resource" in self:
			current_resource = float(self.get("unit_resource"))
		health_bar.call("set_resource", current_resource, stats.max_resource)
	if health_bar.has_method("set_resource_color"):
		health_bar.call("set_resource_color", resource_bar_color)

func _sync_attack_area_shape() -> void:
	if not sync_attack_area_radius:
		return
	if attack_area == null or attack_shape == null:
		return
	var circle: CircleShape2D = attack_shape.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		attack_shape.shape = circle
	circle.radius = attack_range

func _should_show_range_indicator() -> bool:
	if not show_range_indicator or not can_attack():
		return false
	if range_indicator_always_visible:
		return true
	return range_indicator_on_hover and _hover_highlighted

func _sync_range_indicator() -> void:
	if not _should_show_range_indicator():
		if _range_indicator != null and is_instance_valid(_range_indicator):
			_range_indicator.visible = false
		return

	if _range_indicator == null or not is_instance_valid(_range_indicator):
		_range_indicator = _UnitRangeIndicator.new()
		_range_indicator.name = "RangeIndicator"
		_range_indicator.z_as_relative = false
		_range_indicator.z_index = maxi(0, z_index - 1)
		add_child(_range_indicator)
		move_child(_range_indicator, 0)

	var is_enemy := is_in_group(&"enemies")
	var fill := enemy_range_fill_color if is_enemy else range_fill_color
	var border := enemy_range_border_color if is_enemy else range_border_color
	if _hover_highlighted:
		fill.a = minf(1.0, fill.a * 1.6)
		border.a = minf(1.0, border.a * 1.5)

	_range_indicator.configure(self, attack_range, fill, border)
	_range_indicator.visible = true

func _on_attack_timeout() -> void:
	if is_frozen or is_downed or get_effective_target_groups().is_empty():
		return
	var target: Unit = _find_attack_target()
	if target == null:
		return
	var actual_group: StringName = _resolve_target_group(target)
	print("[attack] ", name, " -> ", target.name, " group=", actual_group, " dist=", global_position.distance_to(target.global_position))
	perform_attack(target)
	record_attack_landed(target)

func _resolve_target_group(target: Unit) -> StringName:
	for grp in get_effective_target_groups():
		if grp != &"" and target.is_in_group(grp):
			return grp
	if target.is_in_group(&"crystal"):
		return &"crystal"
	return target_group

func _find_best_target(max_range: float = INF) -> Unit:
	var groups: Array[StringName] = get_effective_target_groups()
	if groups.is_empty():
		return null

	var board := resolve_board()
	var best: Unit = null
	var best_dist_sq: float = INF
	var max_dist_sq: float = INF if is_inf(max_range) else max_range * max_range
	var seen: Dictionary = {}

	for grp in groups:
		if grp == &"":
			continue
		for node in get_tree().get_nodes_in_group(grp):
			var candidate := node as Unit
			if candidate == null or not is_instance_valid(candidate) or not candidate.is_inside_tree():
				continue
			var id: int = candidate.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			if candidate.is_downed or candidate.hp <= 0.0:
				continue
			if not is_inf(max_range) and not is_target_in_attack_range(candidate, board, max_range):
				continue
			var d_sq: float = global_position.distance_squared_to(candidate.global_position)
			if d_sq <= max_dist_sq and d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best = candidate
	return best

func _find_attack_target() -> Unit:
	return _find_best_target(attack_range)

# Subclasses override this for projectiles, AoE, lanes, or passive structures.
func perform_attack(_target: Unit) -> void:
	pass

## Calculates damage of an attack based on values passed in. Damage is applied in order
## of the dictionary.
## Input is a dictionary of appropriate scalings as:
## (string) stat name : (float) intended stat scaling for final damage (i.e. 0.5 for half of the stat)

func calculate_damage(scaling: Dictionary) -> float:
	var final_damage:float = 0

	for stat in scaling:
		var stat_scale = scaling[stat]
		final_damage += stats.stat * stat_scale

	return final_damage

## Resolves the visual body used for the shared attack lunge.
func _get_attack_visual() -> Node2D:
	var visuals_body := get_node_or_null("Visuals/Body") as Node2D
	if visuals_body != null:
		return visuals_body
	return get_node_or_null("Body") as Node2D

## Plays an attack lunge toward [param target] (full connection lunge for melee, short lunge for ranged).
func play_base_attack_tween(target: Unit) -> void:
	if target == null or not is_instance_valid(target):
		return
	var visual := _get_attack_visual()
	if visual == null:
		return
	if _base_attack_tween != null and _base_attack_tween.is_valid():
		_base_attack_tween.kill()

	var is_melee := true
	if "projectile_scene" in self and self.projectile_scene != null:
		is_melee = false

	var base_position := visual.position
	var lunge_position := base_position

	if is_melee:
		var world_to_target := target.global_position - global_position
		var dist := world_to_target.length()
		var connect_dist := maxf(0.0, dist - 18.0)
		lunge_position += world_to_target.normalized() * connect_dist if dist > 1.0 else Vector2.ZERO
	else:
		var direction_x := signf(target.global_position.x - global_position.x)
		if direction_x == 0.0:
			direction_x = 1.0
		lunge_position += Vector2(direction_x * 12.0, 0.0)

	visual.position = base_position
	_base_attack_tween = create_tween()
	_base_attack_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_base_attack_tween.tween_property(visual, "position", lunge_position, 0.09)
	_base_attack_tween.set_ease(Tween.EASE_IN)
	_base_attack_tween.tween_property(visual, "position", base_position, 0.15)

func _on_hp_depleted() -> void:
	is_downed = true
	active_combat = false
	if attack_timer != null:
		attack_timer.stop()
	_sync_range_indicator()
	unit_died.emit(self)

func get_hover_summary() -> String:
	var display: String = unit_name if unit_name != "" else String(name)
	var max_hp_val: int = stats.max_hp if stats != null else roundi(hp)
	return "%s\nHP: %d / %d" % [display, roundi(hp), max_hp_val]

func set_hover_highlighted(active: bool, color_override: Color = Color(0, 0, 0, 0)) -> void:
	if _hover_highlighted == active and not active:
		return
	_hover_highlighted = active

	_sync_range_indicator()

	var glow := _ensure_hover_glow(active)
	if glow == null:
		return

	glow.visible = active
	if active:
		var is_enemy: bool = is_in_group(&"enemies") or (target_group == &"hero" or target_group == &"heroes")
		glow.modulate = color_override if color_override.a > 0.0 else (enemy_glow_color if is_enemy else hover_glow_color)
		glow.scale = _compute_glow_scale() * 1.05

func _compute_glow_scale() -> Vector2:
	var radius := hover_radius if hover_radius > 0.0 else 44.0
	var diameter := radius * 2
	return Vector2(diameter / 128.0, (diameter * 0.7) / 128.0)

func _ensure_hover_glow(create_if_missing: bool) -> Sprite2D:
	if _hover_glow != null and is_instance_valid(_hover_glow):
		return _hover_glow

	var existing := get_node_or_null("HoverGlow") as Sprite2D
	if existing != null:
		_hover_glow = existing
		return _hover_glow

	if not create_if_missing:
		return null

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([
		Color(0.976, 1.0, 0.933, 1.0),
		Color(1.0, 0.851, 0.349, 0.71),
		Color(1.0, 0.8, 0.2, 0.0)
	])

	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 128
	tex.height = 128

	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	var sprite := Sprite2D.new()
	sprite.name = "HoverGlow"
	sprite.texture = tex
	sprite.material = mat
	sprite.z_as_relative = false
	sprite.z_index = maxi(1, z_index)
	sprite.visible = false
	sprite.scale = _compute_glow_scale()

	add_child(sprite)
	move_child(sprite, 0)
	_hover_glow = sprite
	return _hover_glow

class _UnitRangeIndicator extends Node2D:
	var _unit: Unit = null
	var _radius: float = 90.0
	var _fill_color: Color = Color(1.0, 0.85, 0.35, 0.08)
	var _border_color: Color = Color(1.0, 0.85, 0.35, 0.45)

	func configure(unit: Unit, radius: float, fill: Color, border: Color) -> void:
		_unit = unit
		_radius = maxf(16.0, radius)
		_fill_color = fill
		_border_color = border
		queue_redraw()

	func _draw() -> void:
		if _unit == null or not is_instance_valid(_unit):
			return

		if _unit is Tower:
			var tower := _unit as Tower
			if tower.mode == Tower.Mode.LANE_SHOOTER:
				var height := maxf(16.0, tower.lane_height)
				var width := maxf(16.0, tower.stats.attack_range if tower.stats != null else _radius)
				var rect := Rect2(Vector2(0.0, -height * 0.5), Vector2(width, height))
				draw_rect(rect, _fill_color, true)
				draw_rect(rect, _border_color, false, 2.0)
				return

		if "hover_shape" in _unit and int(_unit.hover_shape) == HoverShape.RADIAL:
			draw_circle(Vector2.ZERO, _radius, _fill_color)
			draw_arc(Vector2.ZERO, _radius, 0.0, TAU, 48, _border_color, 2.0, true)
			return

		var board := _unit.resolve_board()
		if _unit.use_grid_attack_range and board != null and _unit.grid_attack_range > 0 and "cell_size" in board:
			var cell_size: Vector2 = board.get("cell_size")
			var cell := _unit.get_grid_cell(board)
			if cell.x > -9000 and cell_size.x > 0.0 and cell_size.y > 0.0:
				var r := float(_unit.grid_attack_range)
				var cell_origin_world := board.global_position + Vector2(float(cell.x) * cell_size.x, float(cell.y) * cell_size.y)
				var rect_top_left := (cell_origin_world - Vector2(r * cell_size.x, r * cell_size.y)) - _unit.global_position
				var rect_size := Vector2((2.0 * r + 1.0) * cell_size.x, (2.0 * r + 1.0) * cell_size.y)
				var rect := Rect2(rect_top_left, rect_size)
				draw_rect(rect, _fill_color, true)
				draw_rect(rect, _border_color, false, 2.0)
				return

		draw_circle(Vector2.ZERO, _radius, _fill_color)
		draw_arc(Vector2.ZERO, _radius, 0.0, TAU, 48, _border_color, 2.0, true)
