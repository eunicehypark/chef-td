## Tactical grid board managing tower placement, hero spawning/movement, drag/feed ghosts, and skill previews.
##
## Coordinates [enum Phase] transitions (`SETUP` vs `COMBAT`), lane tower inventory and row swaps,
## hero cell occupancy checks, and world/grid conversion helpers. Locks the local hero to the
## column directly in front of the tower column and supports vertical Up/Down lane stepping.
class_name Board
extends Node2D

## High-level gameplay phase controlling placement, movement, and combat activation.
enum Phase { SETUP, COMBAT }

## Number of horizontal lanes on the board.
@export var rows: int = 5
## Number of columns on the board.
@export var cols: int = 9
## Pixel dimensions of each grid cell.
@export var cell_size: Vector2 = Vector2(96, 96)

## Primary alternating tile tint.
@export var color_a: Color = Color(0.22, 0.30, 0.35)
## Secondary alternating tile tint.
@export var color_b: Color = Color(0.18, 0.25, 0.30)
## Overlay tint applied to the tower column (column `0`).
@export var tower_col_color: Color = Color(0.45, 0.32, 0.14, 0.45)
## Overlay tint applied to the enemy spawn column.
@export var enemy_spawn_col_color: Color = Color(0.65, 0.16, 0.16, 0.25)
## Highlight tint drawn over [member hovered_cell].
@export var hover_color: Color = Color(0.95, 0.85, 0.35, 0.28)
## Default starting grid cell for the local hero when no run state override is present.
@export var default_hero_cell: Vector2i = Vector2i(1, 2)
## When `true`, spawns the local hero automatically during [method _ready].
@export var spawn_hero_on_ready: bool = true

## Fallback tower scene used when a [TowerData] entry does not specify its own scene.
@export var tower_scene: PackedScene
## Fallback hero scene used when [member run_state] does not provide one.
@export var hero_scene: PackedScene
## Initial towers granted to the player's inventory on ready/reset.
@export var starting_tower_pool: Array[TowerData] = []

## Container node holding placed lane towers with Y-sorting.
@onready var towers_container: Node2D = $Towers
## Container node holding heroes, enemies, and units with Y-sorting.
@onready var units_container: Node2D = $Units

## Player ID used for single-player / local hero ownership.
const LOCAL_PLAYER_ID := 0
## Maximum number of unplaced towers allowed in [member tower_inventory].
const MAX_TOWER_INVENTORY := 5

## Current board phase ([enum Phase.SETUP] or [enum Phase.COMBAT]).
var phase: Phase = Phase.SETUP
## Allows tower placement and rearrangement during combat for Kitchen Mode runs.
var allow_tower_adjustments_during_combat: bool = false
## Blocks placement, movement, and tower adjustments when `true`.
var game_over: bool = false
## Optional run-scoped state synced for hero cell and tower inventory/HP persistence.
var run_state: RunState

## Grid cells currently highlighted for active skill targeting or preview.
var skill_preview_cells: Array[Vector2i] = []
var skill_preview_hover_shape: int = 0
var skill_preview_origin_world: Vector2 = Vector2.ZERO
var skill_preview_radius_px: float = 0.0
## Fill color used when drawing [member skill_preview_cells].
var skill_preview_color: Color = Color(0.35, 0.75, 1.0, 0.35)

## Unplaced towers currently available to deploy.
var tower_inventory: Array[TowerData] = []
## Rows open for play. Empty means all configured lanes are available.
var unlocked_lane_rows: Array[int] = []
## Index of the currently selected tower in [member tower_inventory], or `-1`.
var selected_tower_index: int = -1
## Deployed tower instances indexed by lane row (`Array[Node2D]`).
var towers_by_row: Array[Node2D] = []
## Active hero nodes keyed by `player_id`.
var heroes_by_player: Dictionary = {}
## Last known grid cells for heroes keyed by `player_id`.
var hero_cells_by_player: Dictionary = {}
## Grid cell currently under the mouse cursor, or `Vector2i(-1, -1)` if outside.
var hovered_cell: Vector2i = Vector2i(-1, -1)

var _drag_ghost: Node2D = null
var _drag_ghost_data: TowerData = null

var _feed_ghost: Node2D = null
var _feed_ghost_dish: DishData = null
var _feed_target_node: Node2D = null

## Emitted when a hero is spawned, moved, or returned to a cell.
signal hero_moved(player_id: int, cell: Vector2i, world_pos: Vector2)
## Emitted when a tower is placed, returned, swapped, or adjusted in a lane.
signal tower_adjusted(player_id: int, row: int, action: StringName)
## Emitted whenever [member tower_inventory] changes.
signal tower_inventory_changed(inventory: Array[TowerData])

## Configures Y-sorting, initializes tower inventory, and optionally spawns the local hero.
func _ready() -> void:
	if not is_in_group(&"board"):
		add_to_group(&"board")
	y_sort_enabled = true
	towers_container.y_sort_enabled = true
	units_container.y_sort_enabled = true
	towers_by_row.clear()
	towers_by_row.resize(rows)

	tower_inventory.clear()
	for data in starting_tower_pool:
		if data != null and not has_tower_type(data):
			tower_inventory.append(_make_tower_instance(data))
	selected_tower_index = 0 if not tower_inventory.is_empty() else -1
	tower_inventory_changed.emit(tower_inventory)

	if spawn_hero_on_ready:
		var start_cell := run_state.hero_setup_cell if run_state != null else default_hero_cell
		start_cell = Vector2i(get_hero_locked_col(), clampi(start_cell.y, 0, rows - 1))
		ensure_hero_spawned(LOCAL_PLAYER_ID, start_cell)

	queue_redraw()

## Binds [param state] and hydrates empty tower inventory or hero setup position if needed.
func bind_run_state(state: RunState) -> void:
	run_state = state
	if run_state == null:
		return
	if not run_state.tower_inventory.is_empty() and tower_inventory.is_empty():
		tower_inventory = run_state.tower_inventory.duplicate()
		selected_tower_index = 0
	var seen_instance_ids: Dictionary = {}
	for i in range(tower_inventory.size()):
		var tower_data := tower_inventory[i]
		if tower_data == null:
			continue
		if tower_data.instance_id == "" or seen_instance_ids.has(tower_data.instance_id):
			tower_data = _make_tower_instance(tower_data)
			tower_inventory[i] = tower_data
		seen_instance_ids[tower_data.instance_id] = true
	normalize_tower_inventory()
	if not tower_inventory.is_empty():
		_sync_inventory_to_run_state()
		tower_inventory_changed.emit(tower_inventory)
	var locked_cell := Vector2i(get_hero_locked_col(), clampi(run_state.hero_setup_cell.y, 0, rows - 1))
	run_state.hero_setup_cell = locked_cell
	if heroes_by_player.has(LOCAL_PLAYER_ID) and is_can_hero_occupy_cell(locked_cell):
		request_move_hero(LOCAL_PLAYER_ID, locked_cell)

## Copies the current [member tower_inventory] into [member run_state].
func _sync_inventory_to_run_state() -> void:
	if run_state != null:
		run_state.tower_inventory = tower_inventory.duplicate()

## Adds [param data] to [member tower_inventory] up to [constant MAX_TOWER_INVENTORY].
func add_tower_to_inventory(data: TowerData, saved_hp: float = -1.0) -> bool:
	normalize_tower_inventory()
	if data == null or has_tower_type(data) or tower_inventory.size() >= MAX_TOWER_INVENTORY:
		return false
	var instance_data := _make_tower_instance(data)
	tower_inventory.append(instance_data)
	if saved_hp >= 0.0 and run_state != null:
		run_state.save_tower_hp(instance_data.get_instance_id(), saved_hp)
	_sync_inventory_to_run_state()
	tower_inventory_changed.emit(tower_inventory)
	return true

## Returns whether this tower type is already owned, either deployed or in inventory.
func has_tower_type(data: TowerData) -> bool:
	if data == null:
		return false
	for owned in tower_inventory:
		if _same_tower_type(owned, data):
			return true
	for tower in towers_by_row:
		if not is_instance_valid(tower):
			continue
		var owned_data := tower.get_meta("tower_data", null) as TowerData
		if _same_tower_type(owned_data, data):
			return true
	return false

## Removes duplicate tower types from inventory and anything already deployed.
func normalize_tower_inventory() -> void:
	var seen_types: Array[TowerData] = []
	for deployed in towers_by_row:
		if not is_instance_valid(deployed):
			continue
		var deployed_data := deployed.get_meta("tower_data", null) as TowerData
		if deployed_data != null and not seen_types.has(deployed_data):
			seen_types.append(deployed_data)

	var unique_inventory: Array[TowerData] = []
	for data in tower_inventory:
		if data == null:
			continue
		var duplicate_type := false
		for seen in seen_types:
			if _same_tower_type(seen, data):
				duplicate_type = true
				break
		if duplicate_type:
			continue
		seen_types.append(data)
		unique_inventory.append(data)

	if unique_inventory.size() == tower_inventory.size():
		return
	tower_inventory = unique_inventory
	selected_tower_index = clampi(selected_tower_index, -1, tower_inventory.size() - 1) if not tower_inventory.is_empty() else -1
	_sync_inventory_to_run_state()
	tower_inventory_changed.emit(tower_inventory)

func _same_tower_type(first: TowerData, second: TowerData) -> bool:
	if first == null or second == null:
		return false
	if first.id != &"" and second.id != &"" and first.id == second.id:
		return true
	if first.behavior_id != &"" and second.behavior_id != &"" and first.behavior_id == second.behavior_id:
		return true
	if first.resource_path != "" and second.resource_path != "" and first.resource_path == second.resource_path:
		return true
	var first_name := first.display_name.strip_edges().to_lower()
	var second_name := second.display_name.strip_edges().to_lower()
	return first_name != "" and first_name == second_name

func _make_tower_instance(data: TowerData) -> TowerData:
	var instance_data := data.duplicate(false) as TowerData
	instance_data.instance_id = str(ResourceUID.create_id())
	instance_data.is_dead = false
	return instance_data

func revive_tower(instance_id: String) -> bool:
	if instance_id == "":
		return false
	for data in tower_inventory:
		if data != null and data.instance_id == instance_id and data.is_dead:
			data.is_dead = false
			if run_state != null:
				run_state.take_saved_tower_hp(data.get_instance_id())
			_sync_inventory_to_run_state()
			tower_inventory_changed.emit(tower_inventory)
			return true
	return false

func has_tower_instance(instance_id: String) -> bool:
	for data in tower_inventory:
		if data != null and data.instance_id == instance_id:
			return true
	return false

## Selects [param index] in [member tower_inventory], or clears selection if out of range.
func select_tower(index: int) -> void:
	if index >= 0 and index < tower_inventory.size():
		selected_tower_index = index
	else:
		selected_tower_index = -1

## Clears ghosts, inventory, deployed towers, and saved tower state for a fresh run.
func clear_run_towers() -> void:
	clear_drag_ghost()
	clear_feed_ghost()
	tower_inventory.clear()
	selected_tower_index = -1
	for tower in towers_by_row:
		if is_instance_valid(tower):
			tower.queue_free()
	towers_by_row.clear()
	towers_by_row.resize(rows)
	if run_state != null:
		run_state.clear_tower_state()
	tower_inventory_changed.emit(tower_inventory)

## Frees and clears all tracked hero instances and cell mappings.
func clear_heroes() -> void:
	for player_id in heroes_by_player.keys():
		var raw_hero: Variant = heroes_by_player.get(player_id)
		if raw_hero != null and is_instance_valid(raw_hero):
			var hero_node := raw_hero as Node
			if hero_node != null and not hero_node.is_queued_for_deletion():
				hero_node.queue_free()
	heroes_by_player.clear()
	hero_cells_by_player.clear()

## Re-snaps deployed towers and heroes to their grid centers and redraws the board.
func rebuild_grid() -> void:
	for r in rows:
		var tower := get_lane_tower(r)
		if tower != null:
			tower.global_position = cell_to_world_center(Vector2i(0, r))

	var locked_col := get_hero_locked_col()
	for player_id in hero_cells_by_player.keys():
		var hero: Variant = heroes_by_player.get(player_id)
		if hero != null and is_instance_valid(hero) and not (hero as Node).is_queued_for_deletion():
			var cell: Vector2i = hero_cells_by_player[player_id]
			var clamped_cell := Vector2i(locked_col, clampi(cell.y, 0, rows - 1))
			hero_cells_by_player[player_id] = clamped_cell
			(hero as Node2D).global_position = cell_to_world_center(clamped_cell)

	queue_redraw()

## Refits unit body visuals after an arena layout changes the cell dimensions.
func sync_unit_visual_sizes() -> void:
	for node in get_tree().get_nodes_in_group(&"units"):
		if node != null and is_instance_valid(node) and node.has_method("sync_visual_size_to_cell"):
			node.call("sync_visual_size_to_cell")

## Updates [member hovered_cell] from the mouse cursor and triggers a redraw on change.
func _process(_delta: float) -> void:
	var new_hover := world_to_cell(get_global_mouse_position())
	if new_hover != hovered_cell:
		hovered_cell = new_hover
		queue_redraw()

## Draws the checkerboard grid, tower/spawn column tints, hover/drag/feed highlights, and skill previews.
func _draw() -> void:
	var spawn_col := get_enemy_spawn_col()
	for r in rows:
		for c in cols:
			var rect := Rect2(Vector2(c, r) * cell_size, cell_size)
			var tile_color := color_a if (r + c) % 2 == 0 else color_b
			draw_rect(rect, tile_color, true)
			if c == 0:
				draw_rect(rect, tower_col_color, true)
			elif c == spawn_col:
				draw_rect(rect, enemy_spawn_col_color, true)
			draw_rect(rect, Color(1, 1, 1, 0.10), false, 1.0)

	for r in rows:
		if is_lane_unlocked(r):
			continue
		var lane_rect := Rect2(Vector2(0, r) * cell_size, Vector2(float(cols) * cell_size.x, cell_size.y))
		draw_rect(lane_rect, Color(0.025, 0.035, 0.045, 0.78), true)
		draw_rect(lane_rect, Color(0.55, 0.65, 0.68, 0.28), false, 2.0)
		var label_pos := Vector2(12.0, (float(r) + 0.5) * cell_size.y + 7.0)
		draw_string(ThemeDB.fallback_font, label_pos, "LOCKED", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.8, 0.85, 0.86, 0.75))

	if is_valid_cell(hovered_cell):
		draw_rect(Rect2(Vector2(hovered_cell) * cell_size, cell_size), hover_color, true)

	if _drag_ghost != null and is_instance_valid(_drag_ghost) and _drag_ghost_data != null and is_valid_cell(hovered_cell):
		var lane_y := float(hovered_cell.y) * cell_size.y
		var lane_h := _drag_ghost_data.lane_height if _drag_ghost_data.lane_height > 0.0 else cell_size.y
		var lane_rect := Rect2(
			Vector2(0.0, lane_y + (cell_size.y - lane_h) * 0.5),
			Vector2(float(cols) * cell_size.x, lane_h)
		)
		draw_rect(lane_rect, Color(1.0, 0.85, 0.35, 0.10), true)
		draw_rect(lane_rect, Color(1.0, 0.85, 0.35, 0.45), false, 1.5)

	if _feed_target_node != null and is_instance_valid(_feed_target_node):
		var local_pos := to_local(_feed_target_node.global_position)
		var r := Rect2(local_pos - cell_size * 0.45, cell_size * 0.9)
		draw_rect(r, Color(0.35, 1.0, 0.65, 0.22), true)
		draw_rect(r, Color(0.45, 1.0, 0.7, 0.95), false, 3.0)

	for cell in skill_preview_cells:
		var preview_rect := Rect2(Vector2(cell) * cell_size, cell_size)
		draw_rect(preview_rect, skill_preview_color, true)
		draw_rect(preview_rect, Color(0.6, 0.9, 1.0, 0.8), false, 2.0)
	if skill_preview_hover_shape == 1 and skill_preview_radius_px > 0.0:
		var origin := to_local(skill_preview_origin_world)
		draw_circle(origin, skill_preview_radius_px, skill_preview_color)
		draw_arc(origin, skill_preview_radius_px, 0.0, TAU, 48, Color(0.6, 0.9, 1.0, 0.8), 2.0, true)

# --- Coordinate & Lane Rules ---

## Returns the column index reserved for towers (`0`).
func get_tower_col() -> int:
	return 0

## Returns the column directly in front of the tower column where heroes are locked.
func get_hero_locked_col() -> int:
	return get_first_walkable_hero_col()

## Returns the rightmost column index where enemies spawn.
func get_enemy_spawn_col() -> int:
	return maxi(0, cols - 1)

## Returns `true` if [param col] is the tower column.
func is_tower_col(col: int) -> bool:
	return col == get_tower_col()

## Returns `true` if [param col] is the enemy spawn column (when [member cols] > 1).
func is_enemy_spawn_col(col: int) -> bool:
	return cols > 1 and col == get_enemy_spawn_col()

## Returns `true` if [param cell] is out of bounds or reserved for towers/spawns.
func is_hero_cell_blocked(cell: Vector2i) -> bool:
	if not is_valid_cell(cell):
		return true
	return is_tower_col(cell.x) or is_enemy_spawn_col(cell.x)

## Returns `true` if a hero is allowed to occupy [param cell].
func is_can_hero_occupy_cell(cell: Vector2i) -> bool:
	return not is_hero_cell_blocked(cell)

## Returns the leftmost column index a hero can walk into.
func get_first_walkable_hero_col() -> int:
	return mini(1, get_enemy_spawn_col())

## Returns the rightmost column index a hero can walk into.
func get_last_walkable_hero_col() -> int:
	if cols <= 2:
		return 0
	return cols - 2

## Returns `true` if [param cell] lies within `[0, cols) x [0, rows)`.
func is_valid_cell(cell: Vector2i) -> bool:
	return cell.y >= 0 and cell.y < rows and cell.x >= 0 and cell.x < cols and is_lane_unlocked(cell.y)

## Returns whether [param row] is currently open for play.
func is_lane_unlocked(row: int) -> bool:
	return row >= 0 and row < rows and (unlocked_lane_rows.is_empty() or row in unlocked_lane_rows)

## Returns unlocked lane rows in board order.
func get_unlocked_lane_rows() -> Array[int]:
	if unlocked_lane_rows.is_empty():
		var all_rows: Array[int] = []
		for row in rows:
			all_rows.append(row)
		return all_rows
	return unlocked_lane_rows.duplicate()

## Sets the active rows and redraws their locked/open appearance.
func set_unlocked_lane_rows(rows_to_unlock: Array) -> void:
	var next_rows: Array[int] = []
	for value in rows_to_unlock:
		var row := int(value)
		if row >= 0 and row < rows and row not in next_rows:
			next_rows.append(row)
	next_rows.sort()
	unlocked_lane_rows = next_rows
	queue_redraw()

## Converts a world-space coordinate into a board grid cell.
func world_to_cell(world_pos: Vector2) -> Vector2i:
	var local_pos := to_local(world_pos)
	return Vector2i(floori(local_pos.x / cell_size.x), floori(local_pos.y / cell_size.y))

## Converts a board grid cell into its world-space center position.
func cell_to_world_center(cell: Vector2i) -> Vector2:
	return to_global((Vector2(cell) + Vector2(0.5, 0.5)) * cell_size)

## Finds the closest tower-column row within [param threshold_px] of [param world_pos], or `-1`.
func find_snap_row(world_pos: Vector2, threshold_px: float) -> int:
	var best_row := -1
	var best_dist := threshold_px
	for r in rows:
		if not is_lane_unlocked(r):
			continue
		var dist := world_pos.distance_to(cell_to_world_center(Vector2i(0, r)))
		if dist <= best_dist:
			best_dist = dist
			best_row = r
	return best_row

# --- Command API ---

## Moves or spawns [param player_id]'s hero within the locked column at [param cell.y] during [enum Phase.SETUP].
func request_move_hero(player_id: int, cell: Vector2i) -> bool:
	if game_over or phase != Phase.SETUP:
		return false

	var target_cell := Vector2i(get_hero_locked_col(), clampi(cell.y, 0, rows - 1))
	if is_hero_cell_blocked(target_cell):
		return false

	var hero := ensure_hero_spawned(player_id, target_cell)
	if hero == null or not hero.is_inside_tree():
		return false

	hero_cells_by_player[player_id] = target_cell
	if run_state != null and player_id == LOCAL_PLAYER_ID:
		run_state.hero_setup_cell = target_cell
	var world_pos := cell_to_world_center(target_cell)
	hero.global_position = world_pos
	hero_moved.emit(player_id, target_cell, world_pos)
	return true

## Steps [param player_id]'s hero up or down by [param delta_row] lanes within the locked column.
func step_hero_lane(delta_row: int, player_id: int = LOCAL_PLAYER_ID) -> bool:
	if game_over or delta_row == 0:
		return false

	var locked_col := get_hero_locked_col()
	var current_cell := get_hero_cell(player_id)
	var target_row := clampi(current_cell.y + delta_row, 0, rows - 1)
	var target_cell := Vector2i(locked_col, target_row)
	if target_cell == current_cell or is_hero_cell_blocked(target_cell):
		return false

	var hero := ensure_hero_spawned(player_id, target_cell)
	if hero == null or not hero.is_inside_tree():
		return false

	hero_cells_by_player[player_id] = target_cell
	if phase == Phase.SETUP and run_state != null and player_id == LOCAL_PLAYER_ID:
		run_state.hero_setup_cell = target_cell

	var world_pos := cell_to_world_center(target_cell)
	hero.global_position = world_pos
	hero_moved.emit(player_id, target_cell, world_pos)
	return true

## Cleans up hero tracking dictionaries when a spawned hero exits the scene tree.
func _on_hero_tree_exited(player_id: int, hero: Node2D) -> void:
	if heroes_by_player.get(player_id) == hero:
		heroes_by_player.erase(player_id)
	hero_cells_by_player.erase(player_id)

## Attempts to deploy the selected tower into [param row] or emits [signal tower_adjusted].
func request_adjust_tower(player_id: int, row: int, action: StringName) -> bool:
	if not can_adjust_towers() or not is_lane_unlocked(row):
		return false

	if get_lane_tower(row) == null and selected_tower_index >= 0 and selected_tower_index < tower_inventory.size():
		if place_tower_at_row(selected_tower_index, row):
			return true

	tower_adjusted.emit(player_id, row, action)
	return true

## Removes the tower at [param row], saves its HP if available, and returns it to [member tower_inventory].
func return_tower_to_inventory(row: int) -> bool:
	if not can_adjust_towers() or not is_lane_unlocked(row):
		return false
	if tower_inventory.size() >= MAX_TOWER_INVENTORY:
		return false
	var tower := get_lane_tower(row)
	if tower == null:
		return false

	var data := tower.get_meta("tower_data", null) as TowerData
	if data == null:
		return false

	var hp_val := _extract_tower_hp(tower)
	towers_by_row[row] = null
	tower.queue_free()

	tower_inventory.append(data)
	if hp_val >= 0.0 and run_state != null:
		run_state.save_tower_hp(data.get_instance_id(), hp_val)
	selected_tower_index = tower_inventory.size() - 1
	_sync_inventory_to_run_state()
	tower_inventory_changed.emit(tower_inventory)
	tower_adjusted.emit(LOCAL_PLAYER_ID, row, &"returned")
	return true

## Extracts a tower's current HP from properties or [member Unit.stats], or `-1.0` if unavailable.
func _extract_tower_hp(tower: Node2D) -> float:
	if "hp" in tower:
		return float(tower.get("hp"))
	if "current_hp" in tower:
		return float(tower.get("current_hp"))
	if "stats" in tower and tower.stats != null and "hp" in tower.stats:
		return float(tower.stats.hp)
	return -1.0

## Deploys the tower at [member tower_inventory][index] into [param row] during [enum Phase.SETUP].
func place_tower_at_row(index: int, row: int) -> bool:
	if not can_adjust_towers() or not is_lane_unlocked(row):
		return false
	if index < 0 or index >= tower_inventory.size() or get_lane_tower(row) != null:
		return false

	var data := tower_inventory[index]
	if data == null or data.is_dead:
		return false
	var saved_hp := run_state.take_saved_tower_hp(data.get_instance_id()) if run_state != null else -1.0
	if not _spawn_tower_at_row(row, data, saved_hp):
		return false

	tower_inventory.remove_at(index)
	selected_tower_index = 0 if not tower_inventory.is_empty() else -1
	_sync_inventory_to_run_state()
	tower_inventory_changed.emit(tower_inventory)
	tower_adjusted.emit(LOCAL_PLAYER_ID, row, &"placed")
	return true

## Instantiates, configures, and places a [Tower] at [param row] with optional restored HP.
func _spawn_tower_at_row(row: int, data: TowerData, saved_hp: float = -1.0) -> bool:
	var scene_to_use := data.scene if data.scene != null else tower_scene
	if scene_to_use == null or not scene_to_use.can_instantiate():
		push_warning("Board: no valid tower scene assigned for %s." % data.display_name)
		return false

	var tower := scene_to_use.instantiate() as Tower
	if tower == null:
		push_warning("Board: tower scene root does not extend Tower for %s." % data.display_name)
		return false

	tower.set_meta("tower_data", data)
	tower.apply_tower_data(data)
	if data.stats != null:
		tower.stats = data.stats.duplicate(true) as UnitStats
	if saved_hp >= 0.0:
		if "hp" in tower:
			tower.set("hp", saved_hp)
		elif "current_hp" in tower:
			tower.set("current_hp", saved_hp)
		elif "stats" in tower and tower.stats != null and "hp" in tower.stats:
			tower.stats.hp = saved_hp

	tower.set_meta("lane_row", row)
	if not tower.tower_destroyed.is_connected(_on_tower_destroyed):
		tower.tower_destroyed.connect(_on_tower_destroyed)
	towers_container.add_child(tower)
	tower.global_position = cell_to_world_center(Vector2i(0, row))
	towers_by_row[row] = tower
	if phase == Phase.COMBAT and tower.has_method("set_combat_active"):
		tower.set_combat_active(true)

	_play_place_bounce(tower)
	return true

func _on_tower_destroyed(tower: Tower) -> void:
	if tower == null or not is_instance_valid(tower):
		return
	var row := int(tower.get_meta("lane_row", -1))
	if row < 0 or row >= towers_by_row.size() or get_lane_tower(row) != tower:
		return
	var data := tower.get_meta("tower_data", null) as TowerData
	if data == null:
		return
	towers_by_row[row] = null
	data.is_dead = true
	if not tower_inventory.has(data):
		tower_inventory.append(data)
	selected_tower_index = tower_inventory.find(data)
	if run_state != null:
		run_state.save_tower_hp(data.get_instance_id(), 0.0)
	_sync_inventory_to_run_state()
	tower_inventory_changed.emit(tower_inventory)

## Returns the valid tower node occupying [param row], or `null`.
func get_lane_tower(row: int) -> Node2D:
	if row < 0 or row >= towers_by_row.size():
		return null
	var tower := towers_by_row[row]
	return tower if is_instance_valid(tower) else null

func can_adjust_towers() -> bool:
	return not game_over and (phase == Phase.SETUP or (allow_tower_adjustments_during_combat and phase == Phase.COMBAT))

## Updates [member phase] and toggles combat activation across deployed towers and units.
func set_phase(new_phase: Phase) -> void:
	phase = new_phase
	var combat_enabled := (phase == Phase.COMBAT)
	if combat_enabled:
		clear_feed_ghost()

	for tower in towers_by_row:
		if is_instance_valid(tower) and tower.has_method("set_combat_active"):
			tower.set_combat_active(combat_enabled)

	for unit in units_container.get_children():
		if is_instance_valid(unit) and unit.has_method("set_combat_active"):
			unit.set_combat_active(combat_enabled)

## Creates or updates the non-interactive tower placement ghost preview.
func update_drag_ghost(data: TowerData, row: int, is_reposition: bool = false, world_override: Vector2 = Vector2.INF) -> void:
	if data == null or (world_override == Vector2.INF and (row < 0 or row >= rows)):
		clear_drag_ghost()
		return

	if _drag_ghost == null or _drag_ghost_data != data:
		clear_drag_ghost()
		var scene_to_use := data.scene if data.scene != null else tower_scene
		if scene_to_use == null or not scene_to_use.can_instantiate():
			return
		_drag_ghost = scene_to_use.instantiate() as Node2D
		if _drag_ghost == null:
			return
		_drag_ghost.visible = false
		_drag_ghost.process_mode = Node.PROCESS_MODE_DISABLED
		_drag_ghost.z_index = 15
		if _drag_ghost is Unit:
			var ghost_unit := _drag_ghost as Unit
			ghost_unit.show_range_indicator = false
			ghost_unit.range_indicator_always_visible = false
			ghost_unit.range_indicator_on_hover = false
			ghost_unit.hoverable = false
			ghost_unit.set_combat_active(false)
			var ri := ghost_unit.get_node_or_null("RangeIndicator")
			if ri != null:
				ri.queue_free()
		if _drag_ghost is Tower and data != null:
			(_drag_ghost as Tower).apply_tower_data(data)
		var hb := _drag_ghost.get_node_or_null("HealthBar")
		if hb != null:
			hb.visible = false
		var trig := _drag_ghost.get_node_or_null("TriggerArea") as Area2D
		if trig != null:
			trig.monitoring = false
			trig.monitorable = false
		var atk := _drag_ghost.get_node_or_null("AttackArea") as Area2D
		if atk != null:
			atk.monitoring = false
			atk.monitorable = false
		towers_container.add_child(_drag_ghost)
		_drag_ghost_data = data

	if world_override != Vector2.INF:
		_drag_ghost.global_position = world_override
		_drag_ghost.modulate = Color(1.0, 1.0, 1.0, 0.4)
	else:
		_drag_ghost.global_position = cell_to_world_center(Vector2i(0, row))
		var occupied := get_lane_tower(row) != null
		if is_reposition and occupied:
			_drag_ghost.modulate = Color(1.0, 0.85, 0.35, 0.55)
		elif occupied:
			_drag_ghost.modulate = Color(1.0, 0.35, 0.35, 0.5)
		else:
			_drag_ghost.modulate = Color(0.65, 1.0, 0.65, 0.55)

	_drag_ghost.visible = true

## Frees and clears the active tower drag-ghost preview.
func clear_drag_ghost() -> void:
	if _drag_ghost != null and is_instance_valid(_drag_ghost):
		_drag_ghost.queue_free()
	_drag_ghost = null
	_drag_ghost_data = null

## Returns `true` if a dish-feeding cursor ghost is currently visible.
func is_feed_ghost_active() -> bool:
	return _feed_ghost != null and is_instance_valid(_feed_ghost) and _feed_ghost.visible

## Updates the dish-feeding cursor ghost and highlights the hovered valid target unit.
func update_feed_ghost(dish: DishData, world_pos: Vector2, target: Node = null) -> void:
	if dish == null:
		clear_feed_ghost()
		return

	if _feed_ghost == null or not is_instance_valid(_feed_ghost) or _feed_ghost_dish != dish:
		clear_feed_ghost()
		_feed_ghost = _create_feed_ghost(dish)
		_feed_ghost_dish = dish

	_feed_ghost.global_position = world_pos
	_feed_ghost.visible = true

	var next_target := target as Node2D
	if next_target != _feed_target_node:
		_feed_target_node = next_target
		queue_redraw()

## Frees and clears the dish-feeding ghost and target highlight.
func clear_feed_ghost() -> void:
	var had_target := _feed_target_node != null
	_feed_target_node = null
	if _feed_ghost != null and is_instance_valid(_feed_ghost):
		_feed_ghost.queue_free()
	_feed_ghost = null
	_feed_ghost_dish = null
	if had_target:
		queue_redraw()

## Builds the top-level sprite or polygon preview node for [param dish].
func _create_feed_ghost(dish: DishData) -> Node2D:
	var root := Node2D.new()
	root.name = "FeedGhost"
	root.z_index = 100
	root.top_level = true
	root.modulate = Color(1.0, 0.96, 0.75, 0.85)

	var tex: Texture2D = dish.icon if ("icon" in dish) else null
	if tex != null:
		var sprite := Sprite2D.new()
		sprite.texture = tex
		var max_dim := maxf(float(tex.get_width()), float(tex.get_height()))
		if max_dim > 0.0:
			var target_px := minf(cell_size.x, cell_size.y) * 0.55
			var s := target_px / max_dim
			sprite.scale = Vector2(s, s)
		root.add_child(sprite)
	else:
		var poly := Polygon2D.new()
		var pts := PackedVector2Array()
		for i in range(16):
			var a := (TAU * float(i)) / 16.0
			pts.append(Vector2(cos(a), sin(a)) * 20.0)
		poly.polygon = pts
		poly.color = Color(1.0, 0.85, 0.3, 0.85)
		root.add_child(poly)

	add_child(root)
	return root

## Moves a tower from [param from_row] to [param to_row], swapping if [param to_row] is occupied.
func move_or_swap_tower(from_row: int, to_row: int) -> bool:
	if not can_adjust_towers() or from_row == to_row:
		return false
	if not is_lane_unlocked(from_row) or not is_lane_unlocked(to_row):
		return false

	var moving := get_lane_tower(from_row)
	if moving == null:
		return false

	var other := get_lane_tower(to_row)
	towers_by_row[from_row] = other
	towers_by_row[to_row] = moving

	moving.set_meta("lane_row", to_row)
	moving.global_position = cell_to_world_center(Vector2i(0, to_row))
	_play_place_bounce(moving)

	if other != null:
		other.set_meta("lane_row", from_row)
		other.global_position = cell_to_world_center(Vector2i(0, from_row))
		_play_place_bounce(other)

	tower_adjusted.emit(LOCAL_PLAYER_ID, to_row, &"moved")
	return true

## Plays a brief scale-bounce tween when a tower is placed or swapped.
func _play_place_bounce(tower: Node2D) -> void:
	tower.scale = Vector2(0.6, 0.6)
	var tween := tower.create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(tower, "scale", Vector2.ONE, 0.22)

## Returns the active grid cell for [param player_id]'s hero, locked to [method get_hero_locked_col].
func get_hero_cell(player_id: int = LOCAL_PLAYER_ID) -> Vector2i:
	var locked_col := get_hero_locked_col()
	var hero := heroes_by_player.get(player_id) as Node2D
	if hero != null and is_instance_valid(hero):
		var c := world_to_cell(hero.global_position)
		if c.y >= 0 and c.y < rows:
			return Vector2i(locked_col, c.y)
	if hero_cells_by_player.has(player_id):
		var cell: Vector2i = hero_cells_by_player[player_id]
		if cell.y >= 0 and cell.y < rows:
			return Vector2i(locked_col, cell.y)
	return Vector2i(locked_col, clampi(default_hero_cell.y, 0, rows - 1))

## Computes a clamped directional anchor cell projected [param step_cells] from [param origin_cell] toward [param aim_cell].
func compute_directional_anchor_cell(
	origin_cell: Vector2i,
	aim_cell: Vector2i,
	step_cells: int = 2,
	player_id: int = LOCAL_PLAYER_ID
) -> Vector2i:
	var base := origin_cell if is_valid_cell(origin_cell) else get_hero_cell(player_id)
	if not is_valid_cell(aim_cell):
		return Vector2i(clampi(base.x + step_cells, 0, cols - 1), base.y)

	var delta := aim_cell - base
	if delta == Vector2i.ZERO:
		return Vector2i(clampi(base.x + step_cells, 0, cols - 1), base.y)

	var dir := Vector2(delta).normalized()
	var projected := Vector2(base) + dir * float(step_cells)
	var anchor := Vector2i(roundi(projected.x), roundi(projected.y))
	return Vector2i(clampi(anchor.x, 0, cols - 1), clampi(anchor.y, 0, rows - 1))

## Populates [member skill_preview_cells] around a directionally projected anchor cell and returns it.
func set_directional_skill_preview(
	skill: SkillData,
	aim_cell: Vector2i,
	radius_cells: int = 1,
	step_cells: int = 2,
	player_id: int = LOCAL_PLAYER_ID
) -> Vector2i:
	skill_preview_cells.clear()
	if skill == null:
		queue_redraw()
		return Vector2i(-1, -1)

	var origin_cell := get_hero_cell(player_id)
	var dir := Vector2(aim_cell - origin_cell)
	if dir.length_squared() <= 0.01:
		dir = Vector2.RIGHT
	else:
		dir = dir.normalized()

	var perpendicular := Vector2(-dir.y, dir.x)
	var r := maxi(1, radius_cells)
	var reach := r * 3
	var origin_world := cell_to_world_center(origin_cell)
	for row in range(reach):
		for col in range(-r, r + 1):
			var world_pos := origin_world + dir * (float(row) + 0.5) * cell_size.x + perpendicular * (float(col) + 0.5) * cell_size.x
			var cell := world_to_cell(world_pos)
			if is_valid_cell(cell):
				skill_preview_cells.append(cell)

	skill_preview_hover_shape = 1
	skill_preview_radius_px = float(reach) * maxf(cell_size.x, cell_size.y)
	skill_preview_origin_world = origin_world

	queue_redraw()
	return world_to_cell(origin_world + dir * float(reach) * cell_size.x)

## Highlights a radial range around the local hero for directional movement skills.
func set_radial_range_preview(
	skill: SkillData,
	aim_cell: Vector2i,
	range_cells: int = 2,
	player_id: int = LOCAL_PLAYER_ID
) -> Vector2i:
	skill_preview_cells.clear()
	var origin_cell := get_hero_cell(player_id)
	skill_preview_hover_shape = 1
	skill_preview_radius_px = float(range_cells) * maxf(cell_size.x, cell_size.y)
	skill_preview_origin_world = cell_to_world_center(origin_cell)
	if skill == null:
		queue_redraw()
		return Vector2i(-1, -1)
	if not is_valid_cell(origin_cell):
		queue_redraw()
		return Vector2i(-1, -1)

	var radius := maxi(1, range_cells)
	var aimed := is_valid_cell(aim_cell)
	var aim_delta := (aim_cell - origin_cell) if aimed else Vector2i.ZERO
	var clamped_aim := aim_cell
	var chebyshev_delta := maxi(abs(aim_delta.x), abs(aim_delta.y))
	if aimed and chebyshev_delta > radius:
		clamped_aim = Vector2i(
			clampi(origin_cell.x + clampi(aim_delta.x, -radius, radius), 0, cols - 1),
			clampi(origin_cell.y + clampi(aim_delta.y, -radius, radius), 0, rows - 1)
		)

	queue_redraw()
	return clamped_aim

## Highlights the full board path of Water You Doing's left-to-right sweep.
func set_forward_skill_preview(skill: SkillData, player_id: int = LOCAL_PLAYER_ID) -> Vector2i:
	skill_preview_cells.clear()
	skill_preview_hover_shape = 0
	skill_preview_radius_px = 0.0
	if skill == null:
		queue_redraw()
		return Vector2i(-1, -1)

	var origin_cell := get_hero_cell(player_id)
	if not is_valid_cell(origin_cell):
		queue_redraw()
		return Vector2i(-1, -1)

	for row in rows:
		for col in cols:
			skill_preview_cells.append(Vector2i(col, row))

	queue_redraw()
	return origin_cell

## Highlights the full horizontal row occupied by the local hero.
## Used by skills such as Talax's Water Jet whose effect ignores the aimed row.
func set_hero_row_skill_preview(player_id: int = LOCAL_PLAYER_ID) -> Vector2i:
	skill_preview_cells.clear()
	var origin_cell := get_hero_cell(player_id)
	if not is_valid_cell(origin_cell):
		queue_redraw()
		return Vector2i(-1, -1)

	for col in range(origin_cell.x, cols):
		skill_preview_cells.append(Vector2i(col, origin_cell.y))
	skill_preview_hover_shape = 0
	skill_preview_radius_px = 0.0
	queue_redraw()
	return origin_cell

## Highlights the 3-cell-wide Water Hammer area aligned to an adjacent cardinal aim cell.
func set_directional_hammer_skill_preview(origin_cell: Vector2i, aim_cell: Vector2i, extra_length_cells: int = 0) -> bool:
	skill_preview_cells.clear()
	skill_preview_hover_shape = 0
	skill_preview_radius_px = 0.0
	if not is_valid_cell(origin_cell) or not is_valid_cell(aim_cell):
		queue_redraw()
		return false
	var delta := aim_cell - origin_cell
	if delta == Vector2i.ZERO:
		queue_redraw()
		return false
	var direction := Vector2i(signi(delta.x), 0) if absi(delta.x) >= absi(delta.y) else Vector2i(0, signi(delta.y))
	var strike_cell := origin_cell + direction
	var length_cells := 3.0 + float(maxi(0, extra_length_cells))
	var center := Vector2(strike_cell) + Vector2(0.5, 0.5) + Vector2(direction) * float(maxi(0, extra_length_cells)) * 0.5
	var direction_f := Vector2(direction)
	var perpendicular := Vector2(-direction_f.y, direction_f.x)
	for row in rows:
		for col in cols:
			var cell := Vector2i(col, row)
			var relative := Vector2(cell) + Vector2(0.5, 0.5) - center
			if absf(relative.dot(direction_f)) <= length_cells * 0.5 and absf(relative.dot(perpendicular)) <= 1.5:
				skill_preview_cells.append(cell)
	queue_redraw()
	return true

## Highlights the full lane from the hero through the selected board edge.
func set_directional_lane_skill_preview(origin_cell: Vector2i, aim_cell: Vector2i) -> bool:
	skill_preview_cells.clear()
	skill_preview_hover_shape = 0
	skill_preview_radius_px = 0.0
	if not is_valid_cell(origin_cell) or not is_valid_cell(aim_cell):
		queue_redraw()
		return false
	var delta := aim_cell - origin_cell
	if delta.x == 0 and delta.y == 0:
		queue_redraw()
		return false
	if absi(delta.x) >= absi(delta.y):
		var horizontal_step := signi(delta.x)
		var end_col := cols if horizontal_step > 0 else -1
		for col in range(origin_cell.x, end_col, horizontal_step):
			skill_preview_cells.append(Vector2i(col, origin_cell.y))
	else:
		var vertical_step := signi(delta.y)
		var end_row := rows if vertical_step > 0 else -1
		for row in range(origin_cell.y, end_row, vertical_step):
			skill_preview_cells.append(Vector2i(origin_cell.x, row))
	queue_redraw()
	return true

## Populates [member skill_preview_cells] according to [member SkillData.target_shape] around [param center_cell].
func set_skill_preview(skill: SkillData, center_cell: Vector2i) -> void:
	skill_preview_cells.clear()
	if skill == null or not is_valid_cell(center_cell):
		queue_redraw()
		return

	if skill.hover_shape == SkillData.HoverShape.RADIAL:
		skill_preview_hover_shape = 1
		skill_preview_origin_world = cell_to_world_center(center_cell)
		var radius_cells := maxi(1, skill.range_cells)
		skill_preview_radius_px = float(radius_cells) * maxf(cell_size.x, cell_size.y)
		queue_redraw()
		return

	match skill.target_shape:
		SkillData.TargetShape.TILE:
			var r := maxi(0, skill.aoe_radius_cells)
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var c := Vector2i(center_cell.x + dx, center_cell.y + dy)
					if is_valid_cell(c):
						skill_preview_cells.append(c)
		SkillData.TargetShape.LANE:
			for c in cols:
				skill_preview_cells.append(Vector2i(c, center_cell.y))
		SkillData.TargetShape.GLOBAL:
			for row in rows:
				for c in cols:
					skill_preview_cells.append(Vector2i(c, row))

	queue_redraw()

## Clears any active skill-targeting preview cells and redraws the board.
func clear_skill_preview() -> void:
	if not skill_preview_cells.is_empty():
		skill_preview_cells.clear()
		queue_redraw()
	skill_preview_hover_shape = 0
	skill_preview_radius_px = 0.0

## Returns [param player_id]'s hero to its last recorded setup cell in the locked column if unblocked.
func return_hero_to_setup_cell(player_id: int = LOCAL_PLAYER_ID) -> bool:
	var raw_cell: Vector2i = hero_cells_by_player.get(player_id, default_hero_cell)
	var cell := Vector2i(get_hero_locked_col(), clampi(raw_cell.y, 0, rows - 1))
	if is_hero_cell_blocked(cell):
		return false

	var raw_hero: Variant = heroes_by_player.get(player_id)
	if raw_hero == null or not is_instance_valid(raw_hero):
		return false

	var hero := raw_hero as Node2D
	if hero == null or not hero.is_inside_tree() or hero.is_queued_for_deletion():
		return false

	hero_cells_by_player[player_id] = cell
	var world_pos := cell_to_world_center(cell)
	hero.global_position = world_pos
	hero_moved.emit(player_id, cell, world_pos)
	return true

## Returns an existing valid hero for [param player_id], or instantiates and places one in the locked column.
func ensure_hero_spawned(player_id: int = LOCAL_PLAYER_ID, fallback_cell: Vector2i = default_hero_cell) -> Node2D:
	var raw_hero: Variant = heroes_by_player.get(player_id)
	if raw_hero != null and is_instance_valid(raw_hero):
		var existing := raw_hero as Node2D
		if existing != null and existing.is_inside_tree() and not existing.is_queued_for_deletion():
			return existing

	heroes_by_player.erase(player_id)
	hero_cells_by_player.erase(player_id)

	var scene_to_use := hero_scene
	if scene_to_use == null and run_state != null:
		scene_to_use = run_state.hero_scene
	if scene_to_use == null or not scene_to_use.can_instantiate():
		push_warning("Board: hero_scene is missing or cannot be instantiated.")
		return null

	var instance := scene_to_use.instantiate()
	var hero := instance as Node2D
	if hero == null:
		if instance != null:
			instance.queue_free()
		push_warning("Board: hero_scene root is not a Node2D.")
		return null

	var locked_col := get_hero_locked_col()
	var cell := Vector2i(locked_col, clampi(fallback_cell.y, 0, rows - 1))
	if is_hero_cell_blocked(cell):
		cell = Vector2i(locked_col, int(float(rows) * 0.5))

	hero.add_to_group(&"heroes")
	hero.add_to_group(&"hero")
	hero.tree_exited.connect(_on_hero_tree_exited.bind(player_id, hero))
	units_container.add_child(hero)
	heroes_by_player[player_id] = hero

	hero_cells_by_player[player_id] = cell
	var world_pos := cell_to_world_center(cell)
	hero.global_position = world_pos
	hero_moved.emit(player_id, cell, world_pos)
	return hero
