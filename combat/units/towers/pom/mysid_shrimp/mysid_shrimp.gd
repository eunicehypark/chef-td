## Summoned Mysid Shrimp unit with Egg -> Juvenile -> Adult nutrient growth (via Unit.unit_resource)
## and Adult-only ingredient drop.
class_name MysidShrimp
extends Unit

enum Stage { EGG, JUVENILE, ADULT }

signal nutrients_changed(current: float, max_value: float, stage: Stage)
signal stage_grown(new_stage: Stage)
signal adult_ingredient_requested(ingredient: Resource, shrimp: MysidShrimp)

## Nutrients required to advance a stage (synced into UnitStats.max_resource).
@export var max_nutrients: float = 100.0
## Base HP for the Egg stage; Juvenile doubles this, Adult scales higher.
@export var egg_max_hp: float = 40.0
## Weak attack damage unlocked at Juvenile stage.
@export var juvenile_attack: float = 8.0
## Higher attack damage at Adult stage.
@export var adult_attack: float = 22.0
## Higher HP multiplier relative to egg_max_hp when reaching Adult.
@export var adult_hp_multiplier: float = 3.5
## IngredientData resource dropped ONLY when dying in the Adult stage.
@export var mysid_shrimp_ingredient: Resource
## Nutrients generated per second during active combat (or anytime if regen_outside_combat is true).
@export var nutrient_regen_per_sec: float = 5.0
## Bonus nutrients granted when fed a dish (0 to disable).
@export var feed_nutrient_bonus: float = 25.0
## Compatibility alias backed by Unit.unit_resource.
var nutrients: float:
	get:
		return unit_resource
	set(value):
		_set_nutrients(value, false)

var stage: Stage = Stage.EGG
var spawn_order: int = 0
var owner_pom: PomTower = null
var occupied_cell: Vector2i = Vector2i(-1, -1)

var _death_handled: bool = false

@onready var _anim_sprite: AnimatedSprite2D = get_node_or_null(^"Visuals/Body") as AnimatedSprite2D

func _ready() -> void:
	super._ready()
	add_to_group(&"mysid_shrimp")
	add_to_group(&"allied_unit")
	unit_resource = 0.0
	_apply_stage_stats(true)
	if not unit_died.is_connected(_on_unit_died):
		unit_died.connect(_on_unit_died, CONNECT_ONE_SHOT)

func _physics_process(delta: float) -> void:
	if is_downed or hp <= 0.0:
		return
	tick_regen(delta)

func _process_regen(delta: float) -> void:
	if nutrient_regen_per_sec <= 0.0:
		return
	add_nutrients(nutrient_regen_per_sec * delta)

func _exit_tree() -> void:
	_clear_board_cell_lock()
	if hp <= 0.0 or is_downed:
		_handle_death_drop_once()

func get_grid_cell(board_node: Node2D = null) -> Vector2i:
	if occupied_cell != Vector2i(-1, -1):
		return occupied_cell
	return super.get_grid_cell(board_node)

## Registers this shrimp as blocking [param cell] on [param board].
func set_board_cell_lock(board: Board, cell: Vector2i) -> void:
	_clear_board_cell_lock()
	occupied_cell = cell
	if board == null:
		return
	set_meta(&"board_ref", board)
	var locked: Dictionary = board.get_meta(&"occupied_summon_cells", {})
	locked[cell] = get_instance_id()
	board.set_meta(&"occupied_summon_cells", locked)

func _clear_board_cell_lock() -> void:
	if occupied_cell == Vector2i(-1, -1):
		return
	if has_meta(&"board_ref"):
		var board := get_meta(&"board_ref") as Board
		if board != null and is_instance_valid(board) and board.has_meta(&"occupied_summon_cells"):
			var locked: Dictionary = board.get_meta(&"occupied_summon_cells")
			if locked.get(occupied_cell) == get_instance_id():
				locked.erase(occupied_cell)
				board.set_meta(&"occupied_summon_cells", locked)
	occupied_cell = Vector2i(-1, -1)

func clear_board_cell_lock() -> void:
	_clear_board_cell_lock()

## Applies a dish's stat modifiers/effects and grants optional nutrient growth.
func apply_dish(dish: DishData, selected_skill_id: StringName = &"") -> void:
	if dish == null:
		return
	super.apply_dish(dish, selected_skill_id)
	if feed_nutrient_bonus > 0.0 and not is_downed and hp > 0.0:
		add_nutrients(feed_nutrient_bonus)
	for eff in dish.special_effects:
		match eff:
			&"grow", &"feed_grow":
				accelerate_growth_stage()

## Adds nutrients (into Unit.unit_resource) and advances stages at [member max_nutrients].
func add_nutrients(amount: float) -> void:
	if amount <= 0.0 or is_downed or hp <= 0.0:
		return
	var cap := _get_nutrient_cap()
	unit_resource += amount
	while unit_resource >= cap:
		unit_resource -= cap
		if stage == Stage.EGG:
			_set_stage(Stage.JUVENILE)
			cap = _get_nutrient_cap()
		elif stage == Stage.JUVENILE:
			_set_stage(Stage.ADULT)
			cap = _get_nutrient_cap()
		else:
			if owner_pom != null and is_instance_valid(owner_pom):
				owner_pom.receive_algae_from_adult_shrimp(cap * 0.5)
			unit_resource = 0.0
			break
	_sync_health_bar(false)
	nutrients_changed.emit(unit_resource, cap, stage)

## Accelerates growth by immediately completing remaining nutrients to advance one stage.
func accelerate_growth_stage() -> bool:
	var cap := _get_nutrient_cap()
	if stage == Stage.ADULT:
		if owner_pom != null and is_instance_valid(owner_pom):
			owner_pom.receive_algae_from_adult_shrimp(cap * 0.5)
		unit_resource = 0.0
		_sync_health_bar(false)
		nutrients_changed.emit(unit_resource, cap, stage)
		return true
	var needed := maxf(0.0, cap - unit_resource)
	add_nutrients(needed)
	return true

func _set_nutrients(value: float, emit_signal: bool) -> void:
	var cap := _get_nutrient_cap()
	unit_resource = clampf(value, 0.0, cap)
	_sync_health_bar(false)
	if emit_signal:
		nutrients_changed.emit(unit_resource, cap, stage)

func _get_nutrient_cap() -> float:
	if stats != null and stats.max_resource > 0.0:
		return stats.max_resource
	return maxf(1.0, max_nutrients)

func _set_stage(next_stage: Stage) -> void:
	stage = next_stage
	unit_resource = 0.0
	_apply_stage_stats(false)
	_play_growth_glow()
	stage_grown.emit(stage)

## Briefly highlights both Egg -> Juvenile and Juvenile -> Adult growth events.
func _play_growth_glow() -> void:
	if get_tree().current_scene == null:
		return
	var glow := Polygon2D.new()
	glow.name = "MysidGrowthGlow"
	glow.color = Color(0.78, 1.0, 0.66, 0.62)
	var points := PackedVector2Array()
	for i in range(17):
		var angle := TAU * float(i) / 16.0
		points.append(Vector2(cos(angle), sin(angle)) * 34.0)
	glow.polygon = points
	glow.global_position = global_position
	glow.scale = Vector2(0.35, 0.35)
	glow.z_as_relative = false
	glow.z_index = 90
	get_tree().current_scene.add_child(glow)
	var tween := glow.create_tween()
	tween.set_parallel(true)
	tween.tween_property(glow, "scale", Vector2(1.5, 1.5), 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(glow, "modulate:a", 0.0, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(glow.queue_free)

func _apply_stage_stats(is_initial: bool) -> void:
	var prev_max_hp: float = float(stats.max_hp) if stats != null else egg_max_hp
	var stage_base := UnitStats.new()
	if stats != null:
		stage_base = stats.duplicate(true) as UnitStats

	var cap := maxf(1.0, max_nutrients)
	stage_base.max_resource = cap
	if "start_resource" in stage_base:
		stage_base.start_resource = 0.0

	match stage:
		Stage.EGG:
			stage_base.max_hp = int(round(egg_max_hp))
			if "attack_damage" in stage_base:
				stage_base.attack_damage = 0
		Stage.JUVENILE:
			stage_base.max_hp = int(round(egg_max_hp * 2.0))
			if "attack_damage" in stage_base:
				stage_base.attack_damage = int(round(juvenile_attack))
		Stage.ADULT:
			stage_base.max_hp = int(round(egg_max_hp * adult_hp_multiplier))
			if "attack_damage" in stage_base:
				stage_base.attack_damage = int(round(adult_attack))

	base_stats = stage_base.duplicate(true) as UnitStats
	stats = base_stats.duplicate(true) as UnitStats

	if not active_modifiers.is_empty():
		_recalculate_stats()

	is_downed = false
	unit_resource = clampf(unit_resource, 0.0, cap)

	if is_initial:
		hp = float(stats.max_hp)
	else:
		var hp_delta := maxf(0.0, float(stats.max_hp) - prev_max_hp)
		hp = clampf(hp + hp_delta, 1.0, float(stats.max_hp))

	# Stage growth changes max HP; reset the bar's max as well as its current value.
	_sync_health_bar(true)
	_sync_stage_visuals()
	if not is_initial:
		hp_changed.emit(hp, float(stats.max_hp))
		nutrients_changed.emit(unit_resource, cap, stage)

func _sync_stage_visuals() -> void:
	if _anim_sprite == null or _anim_sprite.sprite_frames == null:
		return
	var anim_name := &"egg"
	match stage:
		Stage.JUVENILE:
			anim_name = &"juvenile"
		Stage.ADULT:
			anim_name = &"adult"
	if _anim_sprite.sprite_frames.has_animation(anim_name):
		_anim_sprite.play(anim_name)

func _on_unit_died(_unit: Unit) -> void:
	_handle_death_drop_once()
	if not is_queued_for_deletion():
		call_deferred(&"queue_free")

func _handle_death_drop_once() -> void:
	if _death_handled:
		return
	_death_handled = true
	_clear_board_cell_lock()
	if stage == Stage.ADULT and mysid_shrimp_ingredient != null:
		adult_ingredient_requested.emit(mysid_shrimp_ingredient, self)
