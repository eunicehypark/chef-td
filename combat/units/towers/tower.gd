class_name Tower
extends Unit

enum Mode { BREACH_CLEAR, LANE_SHOOTER }

@export var tower_data: TowerData
@export var mode: Mode = Mode.BREACH_CLEAR
@export var fire_interval: float = 1.2
@export var projectile_scene: PackedScene
@export var projectile_scale: float = 1.0
@export var projectile_damage_multiplier: float = 1.0
@export var lane_height: float = 96.0

@onready var trigger_area: Area2D = get_node_or_null("TriggerArea") as Area2D
@onready var muzzle: Marker2D = get_node_or_null("Muzzle") as Marker2D
@onready var cooldown: Timer = get_node_or_null("Cooldown") as Timer
@onready var trigger_shape: CollisionShape2D = get_node_or_null("TriggerArea/CollisionShape2D") as CollisionShape2D

var triggered: bool = false
var _active_projectile: Node2D = null

signal tower_triggered(tower: Tower)
signal tower_destroyed(tower: Tower)
signal resource_changed(current: float, max_val: float, res_name: String)

## Resolves the data behavior key for custom tower implementations.
func get_tower_behavior_id() -> StringName:
	if tower_data != null:
		if tower_data.behavior_id != &"":
			return tower_data.behavior_id
		if tower_data.id != &"":
			return tower_data.id
	return &""

## Override hook for tower-specific projectile or attack implementations.
func _execute_tower_shot_override(_damage: int, _damage_type: UnitStats.DamageType) -> bool:
	return false

func apply_tower_data(data: TowerData) -> void:
	tower_data = data
	if tower_data == null:
		return
	if tower_data.display_name != "":
		unit_name = tower_data.display_name
	mode = Mode.LANE_SHOOTER if tower_data.mode == TowerData.Mode.LANE_SHOOTER else Mode.BREACH_CLEAR
	fire_interval = tower_data.fire_interval
	lane_height = tower_data.lane_height
	projectile_scale = tower_data.projectile_scale
	projectile_damage_multiplier = tower_data.projectile_damage_multiplier
	if tower_data.projectile_scene != null:
		projectile_scene = tower_data.projectile_scene
	if tower_data.stats != null:
		stats = tower_data.stats

func _ready() -> void:
	target_group = &"enemies"
	apply_stats_attack_range = false
	sync_attack_area_radius = false
	add_to_group(&"towers")
	add_to_group(&"allied_unit")

	if tower_data != null:
		apply_tower_data(tower_data)

	if stats == null:
		stats = UnitStats.new()
		stats.max_hp = 120
		stats.attack_damage = 999 if mode == Mode.BREACH_CLEAR else 25

	super._ready()

	if attack_timer != null and attack_timer.timeout.is_connected(_on_attack_timeout):
		attack_timer.timeout.disconnect(_on_attack_timeout)

	unit_resource = clampf(stats.start_resource, 0.0, stats.max_resource)
	resource_changed.emit(unit_resource, stats.max_resource, stats.unit_resource_name)
	_sync_health_bar(false)

	if cooldown != null:
		cooldown.wait_time = fire_interval
		if mode == Mode.LANE_SHOOTER and not cooldown.timeout.is_connected(_on_shooter_timeout):
			cooldown.timeout.connect(_on_shooter_timeout)

	_sync_trigger_shape()

	if trigger_area != null and not trigger_area.area_entered.is_connected(_on_area_entered):
		trigger_area.area_entered.connect(_on_area_entered)

	var shape_res: Resource = trigger_shape.shape if trigger_shape != null else null
	print(name, " mode: ", mode, " attack_range: ", stats.attack_range, " trigger_shape: ", shape_res)

func _sync_trigger_shape() -> void:
	if trigger_shape == null or stats == null:
		return
	if trigger_shape.shape is RectangleShape2D:
		var rect := (trigger_shape.shape as RectangleShape2D).duplicate() as RectangleShape2D
		rect.size.x = maxf(16.0, stats.attack_range)
		rect.size.y = lane_height
		trigger_shape.shape = rect
		trigger_shape.position = Vector2(rect.size.x * 0.5, 0.0)
	elif trigger_shape.shape is CircleShape2D:
		var circle := (trigger_shape.shape as CircleShape2D).duplicate() as CircleShape2D
		circle.radius = maxf(16.0, stats.attack_range)
		trigger_shape.shape = circle
		trigger_shape.position = Vector2.ZERO

func _physics_process(delta: float) -> void:
	if is_downed or hp <= 0.0:
		return
	tick_regen(delta)

func _process_regen(delta: float) -> void:
	if is_frozen or stats == null:
		return

	if stats.hp_regen > 0.0 and hp < float(stats.max_hp):
		set_hp_value(hp + stats.hp_regen * delta, false)

	if stats.resource_regen != 0.0:
		var new_res := clampf(unit_resource + stats.resource_regen * delta, 0.0, stats.max_resource)
		if not is_equal_approx(new_res, unit_resource):
			unit_resource = new_res
			resource_changed.emit(unit_resource, stats.max_resource, stats.unit_resource_name)
			_sync_health_bar(false)

func spend_resource(cost: float) -> bool:
	if unit_resource < cost:
		return false
	unit_resource -= cost
	resource_changed.emit(unit_resource, stats.max_resource, stats.unit_resource_name)
	_sync_health_bar(false)
	return true

func set_combat_active(enabled: bool) -> void:
	super.set_combat_active(enabled)
	if mode != Mode.LANE_SHOOTER or cooldown == null:
		return
	if active_combat and not is_frozen and cooldown.is_stopped():
		cooldown.start()
	elif not active_combat:
		cooldown.stop()

## Returns the closest live enemy in this tower's lane or trigger range.
func _find_shooter_target() -> Enemy:
	var board_node := resolve_board()
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy := node as Enemy
		if enemy == null or not is_instance_valid(enemy) or enemy.is_downed or enemy.hp <= 0.0:
			continue
		if board_node != null and enemy.has_method("get_grid_cell"):
			var tower_row := int(get_meta(&"lane_row")) if has_meta(&"lane_row") else -1
			var enemy_cell := enemy.get_grid_cell(board_node)
			if tower_row >= 0 and enemy_cell.y != tower_row:
				continue
		var distance := absf(enemy.global_position.x - global_position.x)
		if distance <= maxf(stats.attack_range if stats != null else 1000.0, lane_height):
			return enemy
	return null

func _on_freeze_changed(frozen: bool) -> void:
	if mode != Mode.LANE_SHOOTER or cooldown == null:
		return
	if frozen:
		cooldown.paused = true
	else:
		cooldown.paused = false
		if active_combat and not is_downed and hp > 0.0 and cooldown.is_stopped():
			cooldown.start()

func _on_area_entered(area: Area2D) -> void:
	var enemy := area.get_parent()
	if enemy == null or not enemy.is_in_group(&"enemies"):
		return

	if mode == Mode.BREACH_CLEAR and not triggered:
		triggered = true
		_fire_lane_clear(enemy)
		tower_triggered.emit(self)
		tower_destroyed.emit(self)
		queue_free()

func _on_shooter_timeout() -> void:
	if triggered or not active_combat or is_frozen or trigger_area == null:
		return
	if is_instance_valid(_active_projectile):
		return
	var shooter_target := _find_shooter_target()
	if shooter_target != null:
		play_base_attack_tween(shooter_target)
		_fire_shot()
		return
	for area in trigger_area.get_overlapping_areas():
		var enemy := area.get_parent()
		if enemy != null and enemy.is_in_group(&"enemies"):
			_fire_shot()
			break

func _fire_shot() -> void:
	var dmg: int = stats.get_default_damage()
	var dmg_type: UnitStats.DamageType = stats.default_damage_type
	if _execute_tower_shot_override(dmg, dmg_type):
		return
	if projectile_scene == null:
		return
	var proj := projectile_scene.instantiate() as Node2D
	if proj == null:
		return

	proj.global_position = muzzle.global_position if muzzle != null else global_position
	if proj.has_method("setup"):
		proj.setup(Vector2.RIGHT, dmg, self, dmg_type)

	if proj is Projectile:
		var p := proj as Projectile
		p.set_projectile_scale(projectile_scale, projectile_damage_multiplier)

	get_tree().current_scene.add_child(proj)

func _fire_lane_clear(triggering_enemy: Node = null) -> void:
	if trigger_area == null:
		return
	var dmg: int = stats.get_default_damage()
	var dmg_type: UnitStats.DamageType = stats.default_damage_type
	var hit: Array[Node] = []

	if triggering_enemy != null and triggering_enemy.has_method("take_damage"):
		triggering_enemy.take_damage(dmg, dmg_type)
		hit.append(triggering_enemy)

	for area in trigger_area.get_overlapping_areas():
		var enemy := area.get_parent()
		if enemy != null and enemy not in hit and enemy.is_in_group(&"enemies") and enemy.has_method("take_damage"):
			enemy.take_damage(dmg, dmg_type)
			hit.append(enemy)

func _on_hp_depleted() -> void:
	if is_downed:
		return
	set_combat_active(false)
	super._on_hp_depleted()
	tower_destroyed.emit(self)
	queue_free()
