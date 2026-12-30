## Drop-zone control translating Godot drag-and-drop and click-arming interactions into [Board] tower commands.
##
## Supports dragging towers from inventory or repositioning existing lane towers, managing placement
## ghosts and hover highlights, and canceling pending placement state on drag completion.
class_name BoardDropZone
extends Control

## Emitted when an inventory tower is dropped onto the board at [param world_pos].
signal tower_dropped(data: TowerData, index: int, world_pos: Vector2)
## Emitted when a placed tower is dragged from [param from_row] to [param to_row].
signal tower_moved(from_row: int, to_row: int)
## Emitted when an armed or dragged placement is cleared before committing.
signal placement_canceled

## Pixel snap radius used when resolving a tower row near the mouse cursor.
@export var snap_threshold_px: float = 72.0

## Target [Board] instance receiving drag ghosts, hover highlights, and tower queries.
var board: Board
## Inventory tower data currently armed for click-to-place, or `null` when idle.
var pending_place_tower: TowerData = null
## Inventory index paired with [member pending_place_tower], or `-1` when idle.
var pending_place_index: int = -1

## Returns `true` if a tower placement is currently armed.
func is_arming_placement() -> bool:
	return pending_place_tower != null

## Arms [param data] at [param index] for placement and updates the board's drag ghost if bound.
func arm_placement(data: TowerData, index: int) -> void:
	pending_place_tower = data
	pending_place_index = index
	if board == null:
		return
	if pending_place_tower == null:
		board.clear_drag_ghost()
		return

	var mouse_pos := board.get_global_mouse_position()
	var row := board.find_snap_row(mouse_pos, snap_threshold_px)
	if row >= 0:
		board.hovered_cell = Vector2i(0, row)
		board.update_drag_ghost(pending_place_tower, row, false)
	else:
		board.hovered_cell = Vector2i(-1, -1)
		board.update_drag_ghost(pending_place_tower, -1, false, mouse_pos)
	board.queue_redraw()

## Clears armed placement state, removes any drag ghost, and emits [signal placement_canceled].
func clear_placement() -> void:
	pending_place_tower = null
	pending_place_index = -1
	if board != null:
		board.clear_drag_ghost()
		board.hovered_cell = Vector2i(-1, -1)
		board.queue_redraw()
	placement_canceled.emit()

## Begins a drag payload for repositioning a placed tower from column `0` during setup.
func _get_drag_data(at_position: Vector2) -> Variant:
	if board == null or board.phase != Board.Phase.SETUP or board.game_over:
		return null
	if is_arming_placement():
		return null

	var cell := board.world_to_cell(global_position + at_position)
	if not board.is_valid_cell(cell) or cell.x != 0:
		return null

	var tower := board.get_lane_tower(cell.y)
	if tower == null:
		return null

	var data: TowerData = tower.get_meta("tower_data", null)
	tower.modulate = Color(1, 1, 1, 0.35)

	var preview := Control.new()
	set_drag_preview(preview)

	return {
		"type": "move_tower",
		"from_row": cell.y,
		"data": data,
		"node": tower
	}

## Validates tower drag payloads and updates the board hover cell and placement ghost.
func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if board == null or board.phase != Board.Phase.SETUP or board.game_over:
		return false
	if not (data is Dictionary):
		return false

	var drag_type: String = data.get("type", "")
	if drag_type != "tower" and drag_type != "move_tower":
		return false

	var cell := board.world_to_cell(global_position + at_position)
	if board.is_valid_cell(cell):
		board.hovered_cell = Vector2i(0, cell.y)
		var is_move := (drag_type == "move_tower")
		board.update_drag_ghost(data.get("data", null), cell.y, is_move)
	else:
		board.hovered_cell = Vector2i(-1, -1)
		board.clear_drag_ghost()

	board.queue_redraw()
	return true

## Completes a tower drop or move operation and clears temporary ghost/arming state.
func _drop_data(at_position: Vector2, data: Variant) -> void:
	if board == null:
		return
	board.clear_drag_ghost()
	pending_place_tower = null
	pending_place_index = -1

	var drag_type: String = data.get("type", "")
	if drag_type == "move_tower":
		var tower: Node2D = data.get("node")
		if is_instance_valid(tower):
			tower.modulate = Color.WHITE
		var target_cell := board.world_to_cell(global_position + at_position)
		if board.is_valid_cell(target_cell):
			tower_moved.emit(data["from_row"], target_cell.y)
	else:
		var world_pos := global_position + at_position
		tower_dropped.emit(data["data"], data["index"], world_pos)

## Cleans up drag ghosts, hover highlights, and dimmed tower tints when a drag ends.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and board != null:
		board.clear_drag_ghost()
		board.hovered_cell = Vector2i(-1, -1)
		board.queue_redraw()
		for r in board.rows:
			var t := board.get_lane_tower(r)
			if t != null:
				t.modulate = Color.WHITE
