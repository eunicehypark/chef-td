class_name UrchinBomber
extends Enemy

const SHELL_SCENE: PackedScene = preload("res://combat/scenes/urchin_shell_projectile.tscn")

@export var shell_damage: int = 24
@export var shell_flight_speed: float = 420.0

func _physics_process(delta: float) -> void:
	if is_frozen or is_downed or hp <= 0.0:
		return
	tick_regen(delta)

func _find_attack_target() -> Unit:
	var active_board := resolve_board() as Board
	var board_reach := 0.0
	if active_board != null:
		var board_size := Vector2(active_board.cell_size.x * float(active_board.cols), active_board.cell_size.y * float(active_board.rows))
		board_reach = board_size.length()
	var attack_reach := maxf(stats.attack_range if stats != null else attack_range, board_reach)
	var best_target: Unit = null
	var best_distance_sq := attack_reach * attack_reach
	var seen: Dictionary = {}
	for group in get_effective_target_groups():
		for node in get_tree().get_nodes_in_group(group):
			var candidate := node as Unit
			if candidate == null or not is_instance_valid(candidate) or candidate.is_queued_for_deletion() or candidate.is_downed or candidate.hp <= 0.0:
				continue
			var candidate_id := candidate.get_instance_id()
			if seen.has(candidate_id):
				continue
			seen[candidate_id] = true
			var distance_sq := global_position.distance_squared_to(candidate.global_position)
			if distance_sq < best_distance_sq:
				best_distance_sq = distance_sq
				best_target = candidate
	return best_target

func perform_attack(target: Unit) -> void:
	if not active_combat or is_frozen or target == null or not is_instance_valid(target) or target.is_downed or target.hp <= 0.0:
		return
	var active_board := resolve_board() as Board
	if active_board == null:
		return
	var shell := SHELL_SCENE.instantiate() as UrchinShellProjectile
	if shell == null:
		return
	var target_cell := target.get_grid_cell(active_board)
	if not active_board.is_valid_cell(target_cell):
		shell.queue_free()
		return
	shell.setup(active_board, target_cell, shell_damage, shell_flight_speed, self)
	var shell_parent := get_tree().current_scene
	if shell_parent == null:
		shell.queue_free()
		return
	shell_parent.add_child(shell)
	shell.global_position = global_position + Vector2(-12.0, -18.0)
	shell.start_warning()
