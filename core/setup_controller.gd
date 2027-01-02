class_name SetupController
extends Node

signal passive_toggled(slot: int, skill: SkillData, enabled: bool)
signal dish_fed(dish: DishData, target: Node)

@export var board: Board
@export var drop_zone: BoardDropZone
@export var cooking_controller: CookingController
@export var cooking_window: CookingWindow
@export var feed_inventory_window: FeedInventoryWindow
@export var tower_inventory_window: CanvasLayer
@export var skill_bar: SkillBar
@export var snap_threshold_px: float = 72.0

var _run_state: RunState
var _notify: Callable = Callable()

var _armed_tower: TowerData = null
var _armed_index: int = -1
var _moving_row: int = -1
var _moving_data: TowerData = null

var _reopen_feed_inventory_on_feed_end: bool = false
var _reopen_tower_inventory_on_end: bool = false
var _active_dish_eat_animations: int = 0

func is_interacting() -> bool:
	return _armed_tower != null or _moving_row >= 0

func _is_feeding_active() -> bool:
	return cooking_controller != null and cooking_controller.is_feeding

func bind(
	run_state: RunState,
	board_ref: Board,
	skill_bar_ref: SkillBar = null,
	cooking_ctrl: CookingController = null,
	cooking_win: CookingWindow = null,
	tower_win: CanvasLayer = null,
	drop_zone_ref: BoardDropZone = null,
	notify: Callable = Callable(),
	feed_window: FeedInventoryWindow = null
) -> void:
	_run_state = run_state
	if board_ref != null:
		board = board_ref
		board.bind_run_state(_run_state)
	if skill_bar_ref != null:
		skill_bar = skill_bar_ref
	if cooking_ctrl != null:
		cooking_controller = cooking_ctrl
	if cooking_win != null:
		cooking_window = cooking_win
	if tower_win != null:
		tower_inventory_window = tower_win
	if feed_window != null:
		feed_inventory_window = feed_window
	if drop_zone_ref != null:
		drop_zone = drop_zone_ref
	_notify = notify

	if drop_zone != null:
		drop_zone.board = board
		drop_zone.snap_threshold_px = snap_threshold_px
		if not drop_zone.tower_dropped.is_connected(_on_tower_dropped):
			drop_zone.tower_dropped.connect(_on_tower_dropped)
		if not drop_zone.tower_moved.is_connected(_on_tower_moved):
			drop_zone.tower_moved.connect(_on_tower_moved)

	if skill_bar != null:
		skill_bar.board = board
		if not skill_bar.passive_toggled.is_connected(_on_passive_toggled):
			skill_bar.passive_toggled.connect(_on_passive_toggled)

	if cooking_controller != null:
		if not cooking_controller.dish_fed.is_connected(_on_dish_fed):
			cooking_controller.dish_fed.connect(_on_dish_fed)
		if not cooking_controller.feed_mode_changed.is_connected(_on_feed_mode_changed):
			cooking_controller.feed_mode_changed.connect(_on_feed_mode_changed)
	if feed_inventory_window != null and cooking_controller != null:
		feed_inventory_window.setup(cooking_controller)

	if tower_inventory_window != null:
		if tower_inventory_window.has_method("setup"):
			tower_inventory_window.call("setup", board, Board.MAX_TOWER_INVENTORY, cooking_controller)
		var place_cb := Callable(self, "_on_tower_place_requested")
		if tower_inventory_window.has_signal(&"place_requested") and not tower_inventory_window.is_connected(&"place_requested", place_cb):
			tower_inventory_window.connect(&"place_requested", place_cb)

func sync_skills_from_hero(hero: Node) -> void:
	if skill_bar == null or hero == null or not is_instance_valid(hero):
		return
	var actives: Array[SkillData] = []
	var passives: Array[SkillData] = []

	if "active_skills" in hero and hero.active_skills is Array:
		for s in hero.active_skills:
			if s is SkillData:
				actives.append(s as SkillData)
	if "passive_skills" in hero and hero.passive_skills is Array:
		for s in hero.passive_skills:
			if s is SkillData:
				passives.append(s as SkillData)

	skill_bar.active_skills = actives
	skill_bar.passive_skills = passives
	skill_bar.refresh_labels()

func _process(_delta: float) -> void:
	if board == null or not board.can_adjust_towers():
		return
	var mouse_pos := board.get_global_mouse_position()

	if _is_feeding_active():
		if board.phase == Board.Phase.COMBAT:
			return
		if is_interacting():
			clear_interaction()
		else:
			board.clear_drag_ghost()
		var target: Node = null
		if cooking_controller.has_method("find_feed_target_at_world_pos"):
			target = cooking_controller.find_feed_target_at_world_pos(mouse_pos)
		if board.has_method("update_feed_ghost"):
			board.update_feed_ghost(cooking_controller.pending_feed_dish, mouse_pos, target)
		return

	if board.has_method("is_feed_ghost_active") and board.is_feed_ghost_active():
		board.clear_feed_ghost()

	if _armed_tower != null:
		var row := board.find_snap_row(mouse_pos, snap_threshold_px)
		board.hovered_cell = Vector2i(0, row) if row >= 0 else Vector2i(-1, -1)
		if row >= 0:
			board.update_drag_ghost(_armed_tower, row, false)
		else:
			board.update_drag_ghost(_armed_tower, -1, false, mouse_pos)
		board.queue_redraw()
	elif _moving_row >= 0:
		var cell := board.world_to_cell(mouse_pos)
		if board.is_valid_cell(cell):
			board.hovered_cell = Vector2i(0, cell.y)
			board.update_drag_ghost(_moving_data, cell.y, true)
		else:
			board.hovered_cell = Vector2i(-1, -1)
			board.clear_drag_ghost()
		board.queue_redraw()

func enter_setup_phase() -> void:
	if board != null:
		board.game_over = false
		board.set_phase(Board.Phase.SETUP)
	if skill_bar != null:
		skill_bar.board = board
		skill_bar.cancel_targeting()
		skill_bar.set_skills_enabled(true)
	if _run_state != null:
		_run_state.set_phase("Prep")

func exit_setup_phase() -> void:
	_reopen_feed_inventory_on_feed_end = false
	_reopen_tower_inventory_on_end = false
	if cooking_controller != null and cooking_controller.is_feeding:
		cooking_controller.cancel_feed_selection()
	clear_interaction()
	if board != null:
		board.clear_drag_ghost()
		if board.has_method("clear_feed_ghost"):
			board.clear_feed_ghost()
		board.clear_skill_preview()
		board.hovered_cell = Vector2i(-1, -1)
		board.queue_redraw()
	if skill_bar != null:
		skill_bar.cancel_targeting()

func reset_run(reseed_recipes: bool = false) -> void:
	exit_setup_phase()
	if skill_bar != null:
		skill_bar.reset_run(true)
	if cooking_controller != null:
		cooking_controller.clear_run_dishes()
		if reseed_recipes and cooking_controller.has_method("seed_default_recipes"):
			cooking_controller.seed_default_recipes()

func clear_interaction() -> void:
	if _moving_row >= 0 and board != null:
		var t := board.get_lane_tower(_moving_row)
		if t != null:
			t.modulate = Color.WHITE
	_armed_tower = null
	_armed_index = -1
	_moving_row = -1
	_moving_data = null
	if board != null:
		board.clear_drag_ghost()
		if board.has_method("clear_feed_ghost"):
			board.clear_feed_ghost()
		board.hovered_cell = Vector2i(-1, -1)
		board.queue_redraw()

func _open_overlay(overlay: CanvasLayer) -> void:
	if overlay == null:
		return
	_close_other_overlays(overlay)
	if overlay.has_method("open_window"):
		overlay.call("open_window")
	else:
		overlay.visible = true

func _maybe_reopen_tower_inventory() -> void:
	if not _reopen_tower_inventory_on_end:
		return
	_reopen_tower_inventory_on_end = false
	if board == null or not board.can_adjust_towers():
		return
	if _is_feeding_active():
		return
	_open_overlay(tower_inventory_window)

func _maybe_reopen_feed_inventory_window() -> void:
	if not _reopen_feed_inventory_on_feed_end:
		return
	if _active_dish_eat_animations > 0:
		return
	_reopen_feed_inventory_on_feed_end = false
	if board == null or board.game_over or board.phase != Board.Phase.SETUP:
		return
	if feed_inventory_window != null and feed_inventory_window.visible:
		return
	if is_interacting():
		return
	_open_overlay(feed_inventory_window)

func _cancel_feed_mode() -> void:
	var was_feeding := cooking_controller != null and cooking_controller.is_feeding
	if was_feeding:
		cooking_controller.cancel_feed_selection()
	if board != null and board.has_method("clear_feed_ghost"):
		board.clear_feed_ghost()
	if _notify.is_valid():
		_notify.call("Feed mode canceled")
	if not was_feeding:
		_maybe_reopen_feed_inventory_window()

func handle_unhandled_input(event: InputEvent) -> bool:
	if board == null or not board.can_adjust_towers():
		return false

	if _is_feeding_active():
		if board.phase == Board.Phase.COMBAT:
			return false
		if event is InputEventMouseButton and event.pressed:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				cooking_controller.try_feed_at_world_pos(board.get_global_mouse_position())
				return true
			if mb.button_index == MOUSE_BUTTON_RIGHT:
				_cancel_feed_mode()
				return true
		elif event.is_action_pressed("ui_cancel"):
			cancel_feed_and_close_feeder()
			return true
		return true

	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		var world_pos := board.get_global_mouse_position()
		var cell := board.world_to_cell(world_pos)

		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _moving_row >= 0:
				var from_row := _moving_row
				clear_interaction()
				if board.return_tower_to_inventory(from_row):
					if _notify.is_valid():
						_notify.call("Tower returned to inventory")
				_maybe_reopen_tower_inventory()
				return true
			if _armed_tower != null:
				clear_interaction()
				if _notify.is_valid():
					_notify.call("Placement canceled")
				_maybe_reopen_tower_inventory()
				return true
			return false

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if _armed_tower != null:
				var row := board.find_snap_row(world_pos, snap_threshold_px)
				if row < 0 and board.is_valid_cell(cell) and cell.x == 0:
					row = cell.y
				if row >= 0 and board.get_lane_tower(row) == null:
					var idx := _armed_index if (_armed_index >= 0 and _armed_index < board.tower_inventory.size()) else board.tower_inventory.find(_armed_tower)
					clear_interaction()
					if idx >= 0:
						board.place_tower_at_row(idx, row)
					_maybe_reopen_tower_inventory()
				return true

			if _moving_row >= 0:
				var from_row := _moving_row
				clear_interaction()
				if board.is_valid_cell(cell) and cell.x == 0 and from_row != cell.y:
					board.move_or_swap_tower(from_row, cell.y)
				_maybe_reopen_tower_inventory()
				return true

			if board.is_valid_cell(cell):
				if cell.x == 0 and board.get_lane_tower(cell.y) != null:
					_begin_move(cell.y)
					return true

	elif event.is_action_pressed("ui_cancel") and is_interacting():
		clear_interaction()
		if _notify.is_valid():
			_notify.call("Placement canceled")
		_maybe_reopen_tower_inventory()
		return true

	return false

func toggle_cooking_window() -> void:
	if cooking_window == null:
		return
	if cooking_window.visible:
		cooking_window.close_window()
	else:
		_close_other_overlays(cooking_window)
		cooking_window.open_window()

func cancel_feed_and_close_feeder() -> void:
	_reopen_feed_inventory_on_feed_end = false
	if cooking_controller != null and cooking_controller.is_feeding:
		cooking_controller.cancel_feed_selection()
	if feed_inventory_window != null and feed_inventory_window.visible:
		feed_inventory_window.close_window()

func toggle_tower_window() -> void:
	if tower_inventory_window == null:
		if board != null and not board.tower_inventory.is_empty():
			var next_idx := (board.selected_tower_index + 1) % board.tower_inventory.size()
			board.select_tower(next_idx)
		return
	if tower_inventory_window.visible:
		if tower_inventory_window.has_method("close_window"):
			tower_inventory_window.call("close_window")
		else:
			tower_inventory_window.visible = false
	else:
		_close_other_overlays(tower_inventory_window)
		if tower_inventory_window.has_method("open_window"):
			tower_inventory_window.call("open_window")
		else:
			tower_inventory_window.visible = true

func toggle_feed_window() -> void:
	if feed_inventory_window == null or board == null or board.game_over or board.phase != Board.Phase.SETUP:
		return
	if feed_inventory_window.visible:
		feed_inventory_window.close_window()
	else:
		_open_overlay(feed_inventory_window)

func refresh_tower_inventory() -> void:
	if tower_inventory_window != null and tower_inventory_window.has_method("refresh"):
		tower_inventory_window.call("refresh")

func _close_other_overlays(keep: CanvasLayer) -> void:
	if cooking_window != null and cooking_window != keep:
		cooking_window.close_window()
	if tower_inventory_window != null and tower_inventory_window != keep:
		if tower_inventory_window.has_method("close_window"):
			tower_inventory_window.call("close_window")
		else:
			tower_inventory_window.visible = false
	if feed_inventory_window != null and feed_inventory_window != keep:
		feed_inventory_window.close_window()

func _begin_move(row: int) -> void:
	var tower := board.get_lane_tower(row)
	if tower == null:
		return
	clear_interaction()
	_reopen_tower_inventory_on_end = true
	_moving_row = row
	_moving_data = tower.get_meta("tower_data", null) as TowerData
	tower.modulate = Color(1, 1, 1, 0.35)
	board.update_drag_ghost(_moving_data, row, true)

func _on_tower_place_requested(tower: TowerData) -> void:
	if board == null or tower == null:
		return
	var idx := board.tower_inventory.find(tower)
	if idx < 0:
		return
	clear_interaction()
	_reopen_tower_inventory_on_end = true
	board.select_tower(idx)
	_armed_tower = tower
	_armed_index = idx

func _on_tower_dropped(data: TowerData, index: int, _world_pos: Vector2) -> void:
	if board == null or data == null:
		return
	clear_interaction()
	_reopen_tower_inventory_on_end = true
	var cell := board.world_to_cell(board.get_global_mouse_position())
	if board.is_valid_cell(cell):
		board.place_tower_at_row(index, cell.y)
	_maybe_reopen_tower_inventory()

func _on_tower_moved(from_row: int, to_row: int) -> void:
	clear_interaction()
	_reopen_tower_inventory_on_end = true
	if board != null:
		board.move_or_swap_tower(from_row, to_row)
	_maybe_reopen_tower_inventory()

func _on_passive_toggled(slot: int, skill: SkillData, enabled: bool) -> void:
	if board == null or not board.can_adjust_towers():
		return
	if _notify.is_valid():
		_notify.call("%s: %s" % [skill.display_name, "ON" if enabled else "OFF"])
	passive_toggled.emit(slot, skill, enabled)

func _on_feed_mode_changed(active: bool, _dish: DishData) -> void:
	if active:
		_reopen_feed_inventory_on_feed_end = true
		_reopen_tower_inventory_on_end = false
		clear_interaction()
	else:
		if board != null and board.has_method("clear_feed_ghost"):
			board.clear_feed_ghost()
		call_deferred("_maybe_reopen_feed_inventory_window")

func _on_dish_fed(dish: DishData, target: Node) -> void:
	dish_fed.emit(dish, target)
	# Skill-upgrade dishes are applied immediately by CookingController with a
	# selected skill ID. They must not go through the ordinary delayed feed path,
	# which has no selected skill and would report the targeted effect as invalid.
	if dish != null and dish.is_skill_upgrade_dish():
		return
	if dish == null or not (target is Node2D) or board == null:
		if cooking_controller != null:
			cooking_controller.complete_unit_dish_feed(dish, target)
		return
	_play_dish_eat_animation(dish, target)

func _play_dish_eat_animation(dish: DishData, target: Node) -> void:
	if dish == null or not (target is Node2D) or board == null:
		return
	_active_dish_eat_animations += 1
	var target_2d := target as Node2D
	var dish_sprite := Sprite2D.new()
	dish_sprite.texture = dish.icon
	dish_sprite.centered = true
	dish_sprite.z_index = 100
	var icon_scale := 1.0
	if dish.icon != null:
		var icon_size := dish.icon.get_size()
		var max_icon_dimension := maxf(icon_size.x, icon_size.y)
		if max_icon_dimension > 50.0:
			icon_scale = 50.0 / max_icon_dimension
	dish_sprite.scale = Vector2.ONE * icon_scale
	board.add_child(dish_sprite)
	dish_sprite.global_position = target_2d.global_position + Vector2(0.0, -34.0)
	var tween := create_tween().bind_node(self)
	for tilt_index in range(6):
		if tilt_index > 0:
			tween.chain()
		var angle := 0.20 if tilt_index % 2 == 0 else -0.20
		tween.tween_property(dish_sprite, "rotation", angle, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		var scale_amount := icon_scale * (1.0 - float(tilt_index + 1) / 6.0)
		tween.parallel().tween_property(dish_sprite, "scale", Vector2.ONE * scale_amount, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.chain()
	tween.tween_callback(dish_sprite.queue_free)
	var original_modulate: Color = target_2d.modulate
	tween.tween_callback(Callable(self, "_start_unit_eat_glow").bind(target_2d, original_modulate))
	tween.tween_interval(1.0)
	tween.tween_callback(Callable(self, "_finish_dish_eat_animation").bind(dish, target_2d))

func _start_unit_eat_glow(target: Node2D, original_modulate: Color) -> void:
	if target == null or not is_instance_valid(target):
		return
	var glow_tween := create_tween().bind_node(self)
	glow_tween.tween_property(target, "modulate", Color(1.0, 0.88, 0.48, original_modulate.a), 0.15)
	glow_tween.tween_property(target, "modulate", original_modulate, 0.85)

func _finish_dish_eat_animation(dish: DishData, target: Node2D) -> void:
	if cooking_controller != null:
		if not cooking_controller.complete_unit_dish_feed(dish, target) and is_instance_valid(target):
			target.show_floating_message("Dish could not be applied", Color(1.0, 0.45, 0.35, 1.0))
	_active_dish_eat_animations = maxi(0, _active_dish_eat_animations - 1)
	_maybe_reopen_feed_inventory_window()
