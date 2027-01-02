class_name ShufflerEnemy
extends Enemy

const CRAB_CLAW: IngredientData = preload("res://cooking/ingredients/common/crab_claw.tres")

@export_range(0.0, 2.0, 0.01) var acceleration_cells_per_second_squared: float = 0.04
@export_range(0.1, 3.0, 0.05) var maximum_speed_cells_per_second: float = 1.0

var speed_cells_per_second: float = 0.0
var _crab_claw_emitted: bool = false

func _physics_process(delta: float) -> void:
	if is_frozen or is_downed or hp <= 0.0:
		move_speed = 0.0
		super._physics_process(delta)
		return

	var board_node := resolve_board()
	var target := _find_attack_target()
	var target_in_contact_range := target != null and is_target_in_attack_range(target, board_node)
	if not target_in_contact_range or speed_cells_per_second <= 0.0:
		speed_cells_per_second = minf(
			maximum_speed_cells_per_second,
			speed_cells_per_second + acceleration_cells_per_second_squared * delta
		)
	var cell_width := 96.0
	if board_node != null and "cell_size" in board_node:
		var board_cell_size: Vector2 = board_node.get("cell_size")
		cell_width = board_cell_size.x
	move_speed = speed_cells_per_second * cell_width
	super._physics_process(delta)

func _find_attack_target() -> Unit:
	var board_node := resolve_board()
	var first_blocker := _find_lane_blocker(board_node)
	if first_blocker != null and is_target_in_attack_range(first_blocker, board_node):
		return first_blocker
	return super._find_attack_target()

func perform_attack(target: Unit) -> void:
	if is_frozen or target == null or not is_instance_valid(target) or target.is_downed or target.hp <= 0.0:
		return
	play_base_attack_tween(target)
	var damage := 50 + roundi(50.0 * speed_cells_per_second)
	target.take_damage(damage, UnitStats.DamageType.PHYSICAL)

func _on_freeze_changed(frozen: bool) -> void:
	if frozen:
		speed_cells_per_second = 0.0
		move_speed = 0.0
	super._on_freeze_changed(frozen)

func _on_hp_depleted() -> void:
	var death_position := global_position
	super._on_hp_depleted()
	if _crab_claw_emitted:
		return
	_crab_claw_emitted = true
	var drops: Array[IngredientData] = [CRAB_CLAW]
	drops_rolled.emit(self, drops, death_position, tier)
