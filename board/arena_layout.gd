class_name ArenaLayout
extends Node

@export var board: Board
@export var drop_zone: BoardDropZone
@export var enemy_spawns: Node2D
@export var crystal_scene: PackedScene
@export var right_objective_scene: PackedScene
@export var crystal_col_width: float = 96.0
@export var crystal_margin: float = 120.0
@export var spawn_margin: float = 96.0
@export var top_hud_margin: float = 56.0
@export var side_padding: float = 24.0
@export_range(0.5, 0.98, 0.01) var board_height_ratio: float = 0.9
@export var slot_change_epsilon: float = 2.0

var crystal: Crystal
var right_objective: Unit
var _crystal_defeat_cb: Callable = Callable()
var _right_objective_defeat_cb: Callable = Callable()
var _last_layout_rect: Rect2 = Rect2()

func spawn_crystal(host: Node, on_destroyed: Callable) -> Crystal:
	if crystal_scene == null or board == null or host == null:
		return null

	if is_instance_valid(crystal):
		_connect_crystal_defeat(crystal, on_destroyed)
		_position_crystal()
		return crystal

	crystal = crystal_scene.instantiate() as Crystal
	if crystal == null:
		return null

	crystal.z_index = 20
	if not crystal.is_in_group(&"crystal"):
		crystal.add_to_group(&"crystal")

	_connect_crystal_defeat(crystal, on_destroyed)
	host.add_child(crystal)
	_position_crystal()
	return crystal

func clear_crystal() -> void:
	_crystal_defeat_cb = Callable()
	if is_instance_valid(crystal):
		crystal.queue_free()
	crystal = null

func get_right_objective_pos() -> Vector2:
	if board == null:
		return Vector2.ZERO
	var board_w: float = board.cols * board.cell_size.x
	var board_h: float = board.rows * board.cell_size.y
	var strip_w: float = maxf(spawn_margin, board.cell_size.x)
	return Vector2(
		board.global_position.x + board_w + strip_w * 0.5,
		board.global_position.y + board_h * 0.5
	)

func spawn_right_objective(host: Node, scene_override: PackedScene = null, on_destroyed: Callable = Callable()) -> Unit:
	var scene_to_use := scene_override if scene_override != null else right_objective_scene
	if scene_to_use == null or board == null or host == null:
		return null

	clear_right_objective()

	var instance := scene_to_use.instantiate()
	var unit := instance as Unit
	if unit == null:
		if instance != null:
			instance.queue_free()
		return null

	unit.z_index = 20
	if not unit.is_in_group(&"wave_objective"):
		unit.add_to_group(&"wave_objective")

	_right_objective_defeat_cb = on_destroyed
	if on_destroyed.is_valid() and unit.has_signal(&"unit_died"):
		var cb := Callable(self, "_on_right_objective_died")
		if not unit.unit_died.is_connected(cb):
			unit.unit_died.connect(cb, CONNECT_ONE_SHOT)

	right_objective = unit
	host.add_child(unit)
	_position_right_objective()
	return unit

func clear_right_objective() -> void:
	_right_objective_defeat_cb = Callable()
	if is_instance_valid(right_objective):
		right_objective.queue_free()
	right_objective = null

func layout_in_rect(slot_rect: Rect2) -> void:
	if board == null or slot_rect.size.x <= 0.0 or slot_rect.size.y <= 0.0:
		return

	if _last_layout_rect.size.x > 0.0:
		var pos_delta := slot_rect.position.distance_to(_last_layout_rect.position)
		var size_delta := slot_rect.size.distance_to(_last_layout_rect.size)
		if pos_delta < slot_change_epsilon and size_delta < slot_change_epsilon:
			slot_rect = _last_layout_rect
		else:
			_last_layout_rect = slot_rect
	else:
		_last_layout_rect = slot_rect

	var eff_left := maxf(crystal_margin, crystal_col_width) + side_padding
	var eff_right := spawn_margin + side_padding
	# Do not manufacture a larger rect than the HUD supplied; that pushes the
	# board beneath the side rails on tight viewports.
	var usable_w := maxf(1.0, slot_rect.size.x - eff_left - eff_right)
	var usable_h := maxf(1.0, slot_rect.size.y * clampf(board_height_ratio, 0.5, 0.98))

	var cell_width_px := maxf(1.0, floorf(minf(usable_w / float(maxi(1, board.cols)), usable_h / float(maxi(1, board.rows)))))
	var cell_height_px := maxf(1.0, floorf(usable_h / float(maxi(1, board.rows))))
	board.cell_size = Vector2(cell_width_px, cell_height_px)

	var board_w := board.cols * board.cell_size.x
	var board_h := board.rows * board.cell_size.y

	var board_x := slot_rect.position.x + eff_left + maxf(0.0, (usable_w - board_w) * 0.5)
	var board_y := slot_rect.position.y + (slot_rect.size.y - board_h) * 0.5

	board.global_position = Vector2(board_x, board_y)
	if board.has_method("rebuild_grid"):
		board.rebuild_grid()
	if board.has_method("sync_unit_visual_sizes"):
		board.sync_unit_visual_sizes()

	_apply_drop_zone_rect(board.global_position, Vector2(board_w, board_h))

	_position_lane_spawns()
	_position_crystal()
	_position_right_objective()

func layout(
	viewport_size: Vector2,
	left_reserve: float = 0.0,
	top_reserve: float = 0.0,
	bottom_reserve: float = 0.0,
	right_reserve: float = 0.0
) -> void:
	if board == null:
		return

	var eff_top := maxf(top_hud_margin, top_reserve)
	var eff_bottom := maxf(side_padding, bottom_reserve)
	var eff_left := maxf(side_padding + maxf(crystal_margin, crystal_col_width), left_reserve + crystal_col_width)
	var eff_right := maxf(side_padding + spawn_margin, right_reserve + spawn_margin)

	var usable_w := maxf(1.0, viewport_size.x - eff_left - eff_right)
	var available_h := maxf(1.0, viewport_size.y - eff_top - eff_bottom)
	var usable_h := maxf(1.0, available_h * clampf(board_height_ratio, 0.5, 0.98))

	var cell_width_px := maxf(1.0, floorf(minf(usable_w / float(maxi(1, board.cols)), usable_h / float(maxi(1, board.rows)))))
	var cell_height_px := maxf(1.0, floorf(usable_h / float(maxi(1, board.rows))))
	board.cell_size = Vector2(cell_width_px, cell_height_px)

	var board_w := board.cols * board.cell_size.x
	var board_h := board.rows * board.cell_size.y

	var board_x := eff_left + maxf(0.0, (usable_w - board_w) * 0.5)
	var board_y := eff_top + (available_h - board_h) * 0.5

	board.global_position = Vector2(board_x, board_y)
	if board.has_method("rebuild_grid"):
		board.rebuild_grid()
	if board.has_method("sync_unit_visual_sizes"):
		board.sync_unit_visual_sizes()

	_apply_drop_zone_rect(board.global_position, Vector2(board_w, board_h))

	_position_lane_spawns()
	_position_crystal()
	_position_right_objective()

func _apply_drop_zone_rect(pos: Vector2, rect_size: Vector2) -> void:
	if drop_zone == null:
		return
	drop_zone.set_anchors_preset(Control.PRESET_TOP_LEFT)
	drop_zone.offset_left = 0.0
	drop_zone.offset_top = 0.0
	drop_zone.offset_right = 0.0
	drop_zone.offset_bottom = 0.0
	drop_zone.global_position = pos
	drop_zone.size = rect_size

func _position_crystal() -> void:
	if not is_instance_valid(crystal) or board == null:
		return
	var board_h: float = board.rows * board.cell_size.y
	var strip_w: float = maxf(crystal_col_width, board.cell_size.x)
	var crystal_x: float = board.global_position.x - strip_w * 0.5
	var crystal_y: float = board.global_position.y + board_h * 0.5
	crystal.global_position = Vector2(crystal_x, crystal_y)

func _position_right_objective() -> void:
	if not is_instance_valid(right_objective) or board == null:
		return
	right_objective.global_position = get_right_objective_pos()

func _position_lane_spawns() -> void:
	if enemy_spawns == null or board == null:
		return
	var last_col := maxi(0, board.cols - 1)
	var spawn_x := board.global_position.x + (float(last_col) + 0.5) * board.cell_size.x
	for r in board.rows:
		var marker := enemy_spawns.get_node_or_null("Lane%d" % r) as Marker2D
		if marker != null:
			marker.global_position = Vector2(
				spawn_x,
				board.global_position.y + (float(r) + 0.5) * board.cell_size.y
			)

func _connect_crystal_defeat(node: Crystal, on_destroyed: Callable) -> void:
	_crystal_defeat_cb = on_destroyed
	if not on_destroyed.is_valid():
		return

	if node.has_signal(&"unit_died"):
		var cb := Callable(self, "_on_crystal_unit_died")
		if not node.unit_died.is_connected(cb):
			node.unit_died.connect(cb, CONNECT_ONE_SHOT)
		return

	if node.has_signal(&"crystal_destroyed"):
		var cb := Callable(self, "_on_crystal_signal_destroyed")
		if not node.crystal_destroyed.is_connected(cb):
			node.crystal_destroyed.connect(cb, CONNECT_ONE_SHOT)
		return

	var exit_cb := Callable(self, "_on_crystal_tree_exited")
	if not node.tree_exited.is_connected(exit_cb):
		node.tree_exited.connect(exit_cb, CONNECT_ONE_SHOT)

func _on_crystal_unit_died(_unit: Unit) -> void:
	if _crystal_defeat_cb.is_valid():
		_crystal_defeat_cb.call()

func _on_crystal_signal_destroyed() -> void:
	if _crystal_defeat_cb.is_valid():
		_crystal_defeat_cb.call()

func _on_crystal_tree_exited() -> void:
	if _crystal_defeat_cb.is_valid():
		_crystal_defeat_cb.call()

func _on_right_objective_died(unit: Unit) -> void:
	if _right_objective_defeat_cb.is_valid():
		_right_objective_defeat_cb.call(unit)
