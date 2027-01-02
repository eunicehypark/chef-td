## Coordinates the main gameplay loop, HUD bindings, cooking/combat controllers, and full run resets.
class_name MainGame
extends Node

@export var ui_hud: UIHud
@export var board: Board
@export var board_drop_zone: BoardDropZone
@export var skill_bar: SkillBar
@export var arena_layout: ArenaLayout
@export var dialogue_stage: DialogueStage

@export var combat_controller: CombatController
@export var events_controller: EventsController
@export var setup_controller: SetupController
@export var trail_controller: TrailController
@export var tooltip_controller: UnitTooltipController

@export var cooking_window: CookingWindow
@export var feed_inventory_window: FeedInventoryWindow
@export var cooking_controller: CookingController
@export var dish_catalog: DishCatalog
@export var apparatus_catalog: ApparatusCatalog
@export var ingredient_catalog: IngredientCatalog
@export var fallback_dish: DishData

@export_category("Debug")
## Temporary feeding-test aid. Disable before a production build.
@export var debug_dev_mode_enabled: bool = true

@export_file("*.tres", "*.res") var dish_catalog_path: String = ""
@export_file("*.tres", "*.res") var apparatus_catalog_path: String = ""
@export_file("*.tres", "*.res") var ingredient_catalog_path: String = ""

@export var tower_inventory_window: CanvasLayer
@export var reward_window: CanvasLayer
@export var victory_layer: CanvasLayer
@export var victory_retry_button: BaseButton

@export var hero_portrait: Texture2D
@export var npc_portrait: Texture2D
@export var hero_id: StringName = &"hero"

@export var hud_left_reserve: float = 140.0
@export var hud_top_reserve: float = 104.0
@export var hud_bottom_reserve: float = 72.0
@export var hud_right_reserve: float = 160.0

@export var blocked_hero_cols: PackedInt32Array = []
@export var blocked_hero_rows: PackedInt32Array = []

var run_state: RunState = RunState.new()
var ingredient_pouch: IngredientPouch
var _drop_fly_controller: DropFlyController
var apparatus_pouch: ApparatusPouch
var dish_pouch: DishPouch
var _dev_item_panel: DevItemPanel
var _start_menu: StartMenu
var _tutorial_mode: TutorialDirector
var _tutorial_run_active: bool = false
var _kitchen_mode_active: bool = false
var _kitchen_room: Node2D
var _kitchen_wave_timer: Timer
var _kitchen_reward_queue: Array[Dictionary] = []
var _kitchen_reward_open: bool = false
var _kitchen_wave_timer_paused_for_reward: bool = false
var _kitchen_wave_time_remaining: float = 0.0
var _kitchen_purifier_level: int = 0
var _kitchen_purifier_batch_level: int = 0
var _kitchen_twice_purified_water_unlocked: bool = false
var _hidden_arena_layers: Array[Dictionary] = []
var _kitchen_hidden_hero: Hero
var _kitchen_hero_was_visible: bool = true
var _kitchen_hero_was_combat_active: bool = false
var _kitchen_hero_had_hero_group: bool = false
var _kitchen_hero_had_heroes_group: bool = false
var _kitchen_hero_hurtbox_was_monitorable: bool = true
const KITCHEN_WAVE_INTERVAL_SECONDS := 120.0
const BLOOD_WORM_INGREDIENT: IngredientData = preload("res://cooking/ingredients/rare/blood_worm.tres")
@export_range(1, 20, 1) var kitchen_waves_per_lane_pair: int = 3
const KITCHEN_START_TOWER_OPTIONS: Array[TowerData] = [
	preload("res://combat/units/towers/pearly/pearly.tres"),
	preload("res://combat/units/towers/pom/pom_tower.tres"),
	preload("res://combat/units/towers/mixie/mixie.tres"),
]
var _kitchen_tower_choice_layer: CanvasLayer
var _recipe_unlock_layer: CanvasLayer
var _recipe_unlock_panel: PanelContainer
var _recipe_unlock_rows: VBoxContainer
var _continue_after_recap_close: bool = false
var _wave_ingredient_drops: Dictionary = {}

var _ui: StageBootstrapper.UIBindings
var _run_profile: RunProfile
var _resetting: bool = false
var _inspector: UnitInspectionController = UnitInspectionController.new()
var _pending_trail_kind: int = -1
var _pending_wave_hint: int = -1
var _pending_button_label: String = "Start Wave"
var _awaiting_wave_continue: bool = false
var _wave_start_pending: bool = false
var _wave_start_token: int = 0

func get_hud() -> UIHud:
	return _ui.hud if (_ui != null and _ui.hud != null) else ui_hud

func _ready() -> void:
	_kitchen_wave_timer = Timer.new()
	_kitchen_wave_timer.name = "KitchenWaveTimer"
	_kitchen_wave_timer.one_shot = true
	add_child(_kitchen_wave_timer)
	_kitchen_wave_timer.timeout.connect(_on_kitchen_wave_timer_timeout)
	_bootstrap_ui()
	_bind_board()
	_bind_tooltip()
	_bind_trail_controller()
	_connect_viewport_resize()
	_create_start_screens()

func _process(_delta: float) -> void:
	if tooltip_controller != null:
		tooltip_controller.tick()
	if (
		_kitchen_mode_active
		and board != null
		and cooking_controller != null
		and cooking_controller.is_feeding
		and board.phase == Board.Phase.COMBAT
	):
		var feed_world_pos := board.get_global_mouse_position()
		var feed_target := cooking_controller.find_feed_target_at_world_pos(feed_world_pos)
		board.update_feed_ghost(cooking_controller.pending_feed_dish, feed_world_pos, feed_target)
	if _kitchen_mode_active and _get_kitchen_wave_time_left() > 0.0:
		var hud := get_hud()
		if hud != null and hud.phase_label != null:
			var phase_name := run_state.phase if run_state != null else "Combat"
			hud.phase_label.text = "%s · Next wave in %ds" % [phase_name, ceili(_get_kitchen_wave_time_left())]
	_poll_kitchen_wave_clear_state()

func _poll_kitchen_wave_clear_state() -> void:
	if not _kitchen_mode_active or _kitchen_reward_open or combat_controller == null or combat_controller.wave_spawner == null:
		return
	var spawner := combat_controller.wave_spawner
	if not spawner.are_wave_enemies_cleared():
		return
	var hud := get_hud()
	if hud == null or hud.start_wave_button == null or not hud.start_wave_button.disabled:
		return
	if hud.start_wave_button is Button and (hud.start_wave_button as Button).text == "In Wave":
		_on_kitchen_wave_enemies_cleared(spawner.wave)

func _unhandled_input(event: InputEvent) -> void:
	if _kitchen_mode_active and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
		if cooking_controller != null and cooking_controller.is_feeding:
			get_viewport().set_input_as_handled()
			return
		if _kitchen_room != null and _kitchen_room.has_method("is_kitchen_modal_open") and bool(_kitchen_room.call("is_kitchen_modal_open")):
			get_viewport().set_input_as_handled()
			return
		if _kitchen_room == null:
			_open_kitchen_room()
		else:
			_on_kitchen_arena_door_entered()
		get_viewport().set_input_as_handled()
		return

	if _kitchen_mode_active and _kitchen_room == null and event.is_action_pressed("ui_cancel"):
		_open_kitchen_room()
		get_viewport().set_input_as_handled()
		return

	if _start_menu != null and _start_menu.visible:
		return

	if debug_dev_mode_enabled and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		_toggle_dev_item_panel()
		get_viewport().set_input_as_handled()
		return

	if (cooking_controller == null or not cooking_controller.is_feeding) and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C:
			_on_cook_pressed()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F:
			_on_feed_pressed()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_T:
			_on_tower_pressed()
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_dismiss_inspection_if_clicked_outside(event.position)

	if _awaiting_wave_continue:
		# The board is intentionally locked here, but frozen units should remain
		# inspectable while the player decides when to continue.
		if event.is_action_pressed("ui_cancel"):
			_close_overlays_and_inspector()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			if _tutorial_allows_inspection() and _try_inspect_hovered_unit():
				get_viewport().set_input_as_handled()
				return
		get_viewport().set_input_as_handled()
		return

	if setup_controller != null and setup_controller.handle_unhandled_input(event):
		get_viewport().set_input_as_handled()
		return

	if cooking_controller != null and cooking_controller.is_feeding:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				var world_pos: Vector2 = (
					board.get_global_mouse_position()
					if board != null
					else (get_viewport().get_canvas_transform().affine_inverse() * event.position)
				)
				if cooking_controller.try_feed_at_world_pos(world_pos):
					get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				cooking_controller.cancel_feed_selection()
				get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_cancel"):
			if setup_controller != null:
				setup_controller.cancel_feed_and_close_feeder()
			else:
				cooking_controller.cancel_feed_selection()
				if cooking_window != null and cooking_window.visible:
					cooking_window.close_window()
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("ui_cancel"):
		if _try_cancel_active_skill_cast():
			get_viewport().set_input_as_handled()
			return
		if _close_overlays_and_inspector():
			get_viewport().set_input_as_handled()
			return

	if event is InputEventKey and event.pressed and not event.echo:
		if not _is_tooltip_blocked() and board != null and not board.game_over:
			var delta_row := 0
			if event.keycode == KEY_UP:
				delta_row = -1
			elif event.keycode == KEY_DOWN:
				delta_row = 1
			if delta_row != 0 and board.step_hero_lane(delta_row, Board.LOCAL_PLAYER_ID):
				get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.pressed and not _is_tooltip_blocked() and board != null and not board.game_over:
		var delta_row := 0
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			delta_row = -1
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			delta_row = 1
		if delta_row != 0 and board.step_hero_lane(delta_row, Board.LOCAL_PLAYER_ID):
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if _try_cancel_active_skill_cast():
			get_viewport().set_input_as_handled()
			return
		if _tutorial_allows_inspection() and _try_inspect_hovered_unit():
			get_viewport().set_input_as_handled()

func _tutorial_allows_inspection() -> bool:
	return not _tutorial_run_active or _tutorial_mode == null or _tutorial_mode.can_inspect_units()

func _is_unit_inspector_visible() -> bool:
	var hud := get_hud()
	return hud != null and hud.unit_inspector_panel != null and is_instance_valid(hud.unit_inspector_panel) and hud.unit_inspector_panel.visible

func _close_overlays_and_inspector() -> bool:
	var did_close := false
	if cooking_window != null and cooking_window.visible:
		cooking_window.close_window()
		did_close = true
	if tower_inventory_window != null and tower_inventory_window.visible:
		if tower_inventory_window.has_method("close_window"):
			tower_inventory_window.call("close_window")
		else:
			tower_inventory_window.visible = false
		did_close = true
	if feed_inventory_window != null and feed_inventory_window.visible:
		_close_overlay_layer(feed_inventory_window)
		did_close = true
	if _is_unit_inspector_visible():
		if _inspector != null:
			_inspector.clear()
		else:
			var hud := get_hud()
			if hud != null:
				hud.clear_unit_inspection()
		did_close = true
	return did_close

func _dismiss_inspection_if_clicked_outside(viewport_position: Vector2) -> void:
	if not _is_unit_inspector_visible():
		return
	var hud := get_hud()
	var panel := hud.unit_inspector_panel
	if panel.get_global_rect().has_point(viewport_position):
		return
	if _inspector != null:
		_inspector.clear()
	else:
		hud.clear_unit_inspection()

func _toggle_dev_item_panel() -> void:
	if _dev_item_panel == null or not is_instance_valid(_dev_item_panel):
		_dev_item_panel = DevItemPanel.new()
		_dev_item_panel.name = "DevItemPanelLayer"
		add_child(_dev_item_panel)
		_dev_item_panel.visible = false
	_dev_item_panel.configure(
		ingredient_catalog,
		apparatus_catalog,
		dish_catalog,
		ingredient_pouch,
		apparatus_pouch,
		dish_pouch,
		cooking_controller
	)
	_dev_item_panel.visible = not _dev_item_panel.visible

## Opens (or clears) the unit inspector for the current world hover target.
## This deliberately remains available during the post-wave Continue pause.
func _try_inspect_hovered_unit() -> bool:
	if _is_tooltip_blocked():
		return false
	var hovered: Unit = tooltip_controller.get_hovered_unit() if tooltip_controller != null else null
	if tooltip_controller != null:
		hovered = tooltip_controller.get_unit_at_world(board.get_global_mouse_position()) if board != null else hovered
	if hovered != null and is_instance_valid(hovered):
		_inspector.inspect_unit(hovered)
		return true
	if _inspector != null:
		_inspector.clear()
		return true
	return false

func _try_cancel_active_skill_cast() -> bool:
	if combat_controller != null and combat_controller.has_method("cancel_skill_targeting"):
		if bool(combat_controller.call("cancel_skill_targeting")):
			return true

	var cancelled := false
	if skill_bar != null:
		var targeting := false
		if "targeting_slot" in skill_bar:
			targeting = int(skill_bar.get("targeting_slot")) >= 0
		if targeting and skill_bar.has_method("cancel_targeting"):
			skill_bar.call("cancel_targeting")
			cancelled = true
		for method_name in [&"clear_selection", &"deselect_all", &"cancel_selection"]:
			if skill_bar.has_method(method_name):
				skill_bar.call(method_name)
				cancelled = true
				break

	if board != null and not board.skill_preview_cells.is_empty():
		board.clear_skill_preview()
		cancelled = true

	return cancelled

func _disable_arrow_focus_on_controls(root: Node) -> void:
	if root == null:
		return
	if root is BaseButton:
		(root as Control).focus_mode = Control.FOCUS_NONE
	for child in root.get_children():
		_disable_arrow_focus_on_controls(child)

func _release_button_focus() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var focused := vp.gui_get_focus_owner()
	if focused is BaseButton:
		focused.release_focus()

func _resolve_hero_portrait(hero_node: Node) -> Texture2D:
	if hero_node != null and is_instance_valid(hero_node):
		if hero_node.has_method("get_portrait"):
			var method_tex: Variant = hero_node.call("get_portrait")
			if method_tex is Texture2D and method_tex != null:
				return method_tex as Texture2D

		for prop in [&"portrait", &"hero_portrait", &"icon", &"avatar"]:
			if prop in hero_node:
				var val: Variant = hero_node.get(prop)
				if val is Texture2D and val != null:
					return val as Texture2D

		if "stats" in hero_node and hero_node.stats != null:
			for stat_prop in [&"portrait", &"icon"]:
				if stat_prop in hero_node.stats:
					var stat_tex: Variant = hero_node.stats.get(stat_prop)
					if stat_tex is Texture2D and stat_tex != null:
						return stat_tex as Texture2D

	return hero_portrait

func _sync_hero_portraits(hero_node: Node) -> void:
	var resolved := _resolve_hero_portrait(hero_node)
	if resolved != null:
		hero_portrait = resolved

	if _inspector != null:
		_inspector.set_fallback_portrait(hero_portrait)

	var target_hud := get_hud()
	if target_hud != null:
		if "hero_portrait" in target_hud:
			target_hud.set("hero_portrait", resolved)
		if target_hud.has_method("set_hero_portrait"):
			target_hud.call("set_hero_portrait", resolved)

	if _ui != null and _ui.dialogue_stage != null:
		_ui.dialogue_stage.set_portraits(resolved, npc_portrait, hero_id)

func _bootstrap_ui() -> void:
	if ui_hud != null and dialogue_stage != null and ui_hud.dialogue_stage == null:
		ui_hud.dialogue_stage = dialogue_stage

	_ui = StageBootstrapper.bind_hud(
		ui_hud,
		Callable(self, "_on_cook_pressed"),
		Callable(self, "_on_tower_pressed"),
		Callable(self, "_on_reset_pressed"),
		Callable(self, "_on_skill_pressed"),
		Callable(self, "_on_stage_choice_selected"),
		Callable(self, "_on_stage_inline_reward_selected"),
		Callable(self, "_on_stage_proceed_pressed"),
		Callable(self, "_on_stage_closed"),
		run_state
	)
	if _ui != null and _ui.hud != null:
		var slot_cb := Callable(self, "_on_arena_slot_resized")
		if not _ui.hud.arena_slot_resized.is_connected(slot_cb):
			_ui.hud.arena_slot_resized.connect(slot_cb)
		if not _ui.hud.start_wave_pressed.is_connected(_on_start_wave_pressed):
			_ui.hud.start_wave_pressed.connect(_on_start_wave_pressed)
		if skill_bar == null and "skill_bar" in _ui.hud and _ui.hud.skill_bar is SkillBar:
			skill_bar = _ui.hud.skill_bar as SkillBar
		if skill_bar != null and not skill_bar.skill_unlocked.is_connected(_on_skill_unlocked):
			skill_bar.skill_unlocked.connect(_on_skill_unlocked)
		if skill_bar != null and not skill_bar.passive_toggled.is_connected(_on_setup_passive_toggled):
			skill_bar.passive_toggled.connect(_on_setup_passive_toggled)
		if skill_bar != null and not skill_bar.active_skill_cast.is_connected(_on_tutorial_active_skill_cast):
			skill_bar.active_skill_cast.connect(_on_tutorial_active_skill_cast)
		if not _ui.hud.feed_pressed.is_connected(_on_feed_pressed):
			_ui.hud.feed_pressed.connect(_on_feed_pressed)
		if _ui.hud.has_method("bind_run_state"):
			_ui.hud.bind_run_state(run_state)

	if cooking_window != null:
		var recipe_cb := Callable(self, "_on_tutorial_recipe_selected")
		if cooking_window.has_signal(&"recipe_selected") and not cooking_window.is_connected(&"recipe_selected", recipe_cb):
			cooking_window.connect(&"recipe_selected", recipe_cb)
		var apparatus_cb := Callable(self, "_on_tutorial_apparatus_selected")
		if cooking_window.has_signal(&"apparatus_selected") and not cooking_window.is_connected(&"apparatus_selected", apparatus_cb):
			cooking_window.connect(&"apparatus_selected", apparatus_cb)
		var cooking_closed_cb := Callable(self, "_on_tutorial_cooking_window_closed")
		if cooking_window.has_signal(&"closed") and not cooking_window.is_connected(&"closed", cooking_closed_cb):
			cooking_window.connect(&"closed", cooking_closed_cb)
	if tower_inventory_window != null and tower_inventory_window.has_signal(&"place_requested"):
		var tower_cb := Callable(self, "_on_tutorial_tower_selected")
		if not tower_inventory_window.is_connected(&"place_requested", tower_cb):
			tower_inventory_window.connect(&"place_requested", tower_cb)

	var target_hud := get_hud()
	_disable_arrow_focus_on_controls(target_hud)
	_disable_arrow_focus_on_controls(skill_bar)

	if _inspector != null:
		_inspector.setup(target_hud, hero_portrait, Callable(self, "_resolve_hero_portrait"))

	if _ui != null and _ui.dialogue_stage != null:
		_ui.dialogue_stage.set_portraits(hero_portrait, npc_portrait, hero_id)
		var stage_formatter := _ui.dialogue_stage.formatter
		if stage_formatter != null:
			stage_formatter.use_bbcode = _ui.dialogue_stage.use_bbcode
			stage_formatter.tag_separator = " · "
			_ui.dialogue_stage.set_tag_formatter(func(opt: Variant) -> String:
				return stage_formatter.build_option_tag(opt, {
					"in_run": true,
					"hero_name": String(hero_id),
					"tower_count": board.tower_inventory.size() if board != null else 0,
					"currency": _run_profile.currency if (_run_profile != null and "currency" in _run_profile) else 0,
				})
			)

	call_deferred("_sync_dialogue_stage_to_arena")

func _create_start_screens() -> void:
	_start_menu = StartMenu.new()
	_start_menu.name = "StartMenu"
	add_child(_start_menu)
	_start_menu.start_run_requested.connect(_on_start_run_requested)
	_start_menu.tutorial_requested.connect(_on_tutorial_requested)
	_start_menu.kitchen_mode_requested.connect(_on_kitchen_mode_requested)

	_tutorial_mode = TutorialDirector.new()
	_tutorial_mode.name = "TutorialDirector"
	add_child(_tutorial_mode)

func _on_start_run_requested() -> void:
	_kitchen_mode_active = false
	if _start_menu != null:
		_start_menu.hide_menu()
	if _tutorial_mode != null:
		_tutorial_mode.stop_tutorial()
	_perform_full_reset()

func _on_tutorial_requested() -> void:
	_kitchen_mode_active = false
	if _start_menu != null:
		_start_menu.hide_menu()
	if _tutorial_mode != null:
		_tutorial_mode.start_tutorial(self)

func _on_kitchen_mode_requested() -> void:
	if _tutorial_mode != null:
		_tutorial_mode.stop_tutorial()
	_show_kitchen_start_tower_choice()

func _show_kitchen_start_tower_choice() -> void:
	if _kitchen_tower_choice_layer != null and is_instance_valid(_kitchen_tower_choice_layer):
		_kitchen_tower_choice_layer.queue_free()
	_kitchen_tower_choice_layer = CanvasLayer.new()
	_kitchen_tower_choice_layer.name = "KitchenStartingTowerChoice"
	_kitchen_tower_choice_layer.layer = 110
	add_child(_kitchen_tower_choice_layer)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.015, 0.025, 0.035, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_kitchen_tower_choice_layer.add_child(backdrop)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-390, -205)
	panel.custom_minimum_size = Vector2(780, 410)
	backdrop.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_%s" % side, 22)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 18)
	panel.add_child(margin)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 16)
	margin.add_child(stack)
	var heading := Label.new()
	heading.text = "CHOOSE YOUR STARTING TOWER"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 24)
	stack.add_child(heading)
	var subtitle := Label.new()
	subtitle.text = "Your choice starts deployed in the center lane."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(subtitle)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 12)
	choices.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(choices)

	for tower in KITCHEN_START_TOWER_OPTIONS:
		if tower == null:
			continue
		var choice := Button.new()
		choice.custom_minimum_size = Vector2(225, 270)
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.tooltip_text = tower.description
		var contents := VBoxContainer.new()
		contents.mouse_filter = Control.MOUSE_FILTER_PASS
		contents.add_theme_constant_override("separation", 9)
		contents.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		choice.add_child(contents)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(94, 94)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = tower.icon
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		contents.add_child(icon)
		var name_label := Label.new()
		name_label.text = tower.display_name
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", 20)
		contents.add_child(name_label)
		var description := Label.new()
		description.text = tower.description
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		description.mouse_filter = Control.MOUSE_FILTER_IGNORE
		contents.add_child(description)
		var choose_label := Label.new()
		choose_label.text = "SELECT"
		choose_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		choose_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		contents.add_child(choose_label)
		choice.pressed.connect(_begin_kitchen_mode.bind(tower))
		choices.add_child(choice)

func _begin_kitchen_mode(starting_tower: TowerData) -> void:
	if _kitchen_tower_choice_layer != null and is_instance_valid(_kitchen_tower_choice_layer):
		_kitchen_tower_choice_layer.queue_free()
	_kitchen_tower_choice_layer = null
	_tutorial_run_active = false
	_kitchen_mode_active = true
	_kitchen_reward_queue.clear()
	_kitchen_reward_open = false
	_kitchen_wave_timer_paused_for_reward = false
	_kitchen_wave_time_remaining = 0.0
	_kitchen_purifier_level = 0
	_kitchen_purifier_batch_level = 0
	_kitchen_twice_purified_water_unlocked = false
	if _start_menu != null:
		_start_menu.hide_menu()
	_perform_full_reset()
	if board != null:
		var center_row := floori(float(board.rows) / 2.0)
		board.set_unlocked_lane_rows([center_row])
	if board != null and starting_tower != null:
		board.clear_run_towers()
		if board.add_tower_to_inventory(starting_tower):
			board.place_tower_at_row(0, floori(float(board.rows) / 2.0))
	if trail_controller != null:
		trail_controller.event_weight = 0.0
		trail_controller.combat_weight = 1.0
		trail_controller.roll_next_column()
	_open_kitchen_room()
	# The startup recipe notice is created during the reset while MainGame is
	# still under the arena scene. Keep it above the kitchen after that scene hides.
	if _recipe_unlock_layer != null and is_instance_valid(_recipe_unlock_layer):
		var popup_parent := _recipe_unlock_layer.get_parent()
		if popup_parent != null:
			popup_parent.remove_child(_recipe_unlock_layer)
		get_tree().root.add_child(_recipe_unlock_layer)
	_start_kitchen_wave_timer(KITCHEN_WAVE_INTERVAL_SECONDS)
	_sync_hud_status("Next wave in 120 seconds", true, "Start Wave", _get_trail_display_step())

func _on_kitchen_wave_spawns_finished(wave_number: int) -> void:
	if not _kitchen_mode_active or _kitchen_wave_timer == null:
		return
	if board != null:
		var center_row := floori(float(board.rows) / 2.0)
		var unlock_distance := mini(floori(float(board.rows) / 2.0), floori(float(wave_number) / float(maxi(1, kitchen_waves_per_lane_pair))))
		var open_rows: Array[int] = [center_row]
		for distance in range(1, unlock_distance + 1):
			open_rows.append(center_row - distance)
			if center_row + distance < board.rows:
				open_rows.append(center_row + distance)
		board.set_unlocked_lane_rows(open_rows)
	if trail_controller != null:
		var was_boss := false
		if combat_controller != null and combat_controller.wave_spawner != null:
			var kind := combat_controller.wave_spawner.current_wave_type
			was_boss = kind == WaveSpawner.WaveType.BOSS or kind == WaveSpawner.WaveType.FINAL_BOSS
		if not was_boss:
			var next_kind := trail_controller.advance_after_beat(false)
			if combat_controller != null and combat_controller.wave_spawner != null:
				trail_controller.prepare_wave_spawner(combat_controller.wave_spawner, next_kind)
	_start_kitchen_wave_timer(KITCHEN_WAVE_INTERVAL_SECONDS)
	if run_state != null:
		run_state.set_phase("Combat", _get_trail_display_step())
	_sync_hud_status("Wave active · next wave in 120 seconds", false, "In Wave", _get_trail_display_step())

func _on_kitchen_wave_enemies_cleared(_wave_number: int) -> void:
	if not _kitchen_mode_active or _kitchen_reward_open or board == null or board.game_over:
		return
	var seconds_left := ceili(_get_kitchen_wave_time_left()) if _get_kitchen_wave_time_left() > 0.0 else 0
	var status := "Next wave in %d seconds" % seconds_left if seconds_left > 0 else "Next wave starting"
	_sync_hud_status(status, true, "Start Wave", _get_trail_display_step())

func _on_kitchen_wave_timer_timeout() -> void:
	if _kitchen_reward_open:
		_kitchen_wave_timer_paused_for_reward = true
		_kitchen_wave_time_remaining = 0.0
		return
	if not _kitchen_mode_active or board == null or board.game_over or combat_controller == null:
		return
	var started_wave := combat_controller.enter_combat_phase()
	if started_wave <= 0:
		_kitchen_wave_timer.start(1.0)
		return
	if _kitchen_room != null:
		_set_kitchen_hero_present(false)
	if run_state != null:
		run_state.set_phase("Combat", _get_trail_display_step())

func _start_kitchen_wave_timer(seconds: float) -> void:
	if _kitchen_wave_timer == null:
		return
	if _kitchen_reward_open or _kitchen_wave_timer_paused_for_reward:
		_kitchen_wave_timer_paused_for_reward = true
		_kitchen_wave_time_remaining = maxf(0.0, seconds)
		_kitchen_wave_timer.stop()
		return
	_kitchen_wave_timer.start(maxf(0.0, seconds))

func _pause_kitchen_wave_timer_for_reward() -> void:
	if _kitchen_wave_timer_paused_for_reward:
		return
	_kitchen_wave_timer_paused_for_reward = true
	_kitchen_wave_time_remaining = _kitchen_wave_timer.time_left if _kitchen_wave_timer != null else 0.0
	if _kitchen_wave_timer != null:
		_kitchen_wave_timer.stop()

func _resume_kitchen_wave_timer_after_reward() -> void:
	if not _kitchen_wave_timer_paused_for_reward:
		return
	var seconds := _kitchen_wave_time_remaining
	_kitchen_wave_timer_paused_for_reward = false
	_kitchen_wave_time_remaining = 0.0
	if seconds > 0.0 and _kitchen_wave_timer != null:
		_kitchen_wave_timer.start(seconds)

func _get_kitchen_wave_time_left() -> float:
	if _kitchen_wave_timer_paused_for_reward:
		return _kitchen_wave_time_remaining
	return _kitchen_wave_timer.time_left if _kitchen_wave_timer != null else 0.0

func _on_kitchen_mode_wave_cleared(completed_wave: int) -> void:
	var completed_type := WaveSpawner.WaveType.BASIC
	if trail_controller != null and combat_controller != null and combat_controller.wave_spawner != null:
		var kind := combat_controller.wave_spawner.current_wave_type
		completed_type = kind
		if kind == WaveSpawner.WaveType.BOSS or kind == WaveSpawner.WaveType.FINAL_BOSS:
			var next_kind := trail_controller.on_boss_cleared()
			trail_controller.prepare_wave_spawner(combat_controller.wave_spawner, next_kind)
	if run_state != null:
		run_state.set_phase("Combat", completed_wave)
	if board != null and not board.game_over:
		board.set_phase(Board.Phase.COMBAT)
	if _kitchen_room != null:
		_set_kitchen_hero_present(false)
	if skill_bar != null:
		skill_bar.set_skills_enabled(true)
	_kitchen_reward_queue.append({"wave": completed_wave, "type": completed_type})
	_show_next_kitchen_reward()

func _show_next_kitchen_reward() -> void:
	if not _kitchen_mode_active or _kitchen_reward_open or _kitchen_reward_queue.is_empty():
		return
	var reward: Dictionary = _kitchen_reward_queue.pop_front()
	var wave_number := int(reward.get("wave", 0))
	var wave_type := int(reward.get("type", WaveSpawner.WaveType.BASIC))
	var on_closed := func() -> void:
		_kitchen_reward_open = false
		if _kitchen_reward_queue.is_empty():
			_resume_kitchen_wave_timer_after_reward()
		var seconds_left := ceili(_get_kitchen_wave_time_left()) if _get_kitchen_wave_time_left() > 0.0 else 0
		var status := "Next wave in %d seconds" % seconds_left if seconds_left > 0 else "Next wave starting"
		_sync_hud_status(status, true, "Start Wave", _get_trail_display_step())
		call_deferred("_show_next_kitchen_reward")
	_kitchen_reward_open = true
	_pause_kitchen_wave_timer_for_reward()
	if _open_battle_reward_draft(wave_number, wave_type, on_closed):
		return
	else:
		_kitchen_reward_open = false
		if _kitchen_reward_queue.is_empty():
			_resume_kitchen_wave_timer_after_reward()
		var seconds_left := ceili(_get_kitchen_wave_time_left()) if _get_kitchen_wave_time_left() > 0.0 else 0
		var status := "Next wave in %d seconds" % seconds_left if seconds_left > 0 else "Next wave starting"
		_sync_hud_status(status, true, "Start Wave", _get_trail_display_step())
		call_deferred("_show_next_kitchen_reward")

func _open_kitchen_room() -> void:
	if _kitchen_room != null and is_instance_valid(_kitchen_room):
		_kitchen_room.queue_free()
	_kitchen_room = load("res://kitchen/kitchen_room.tscn").instantiate() as Node2D
	if _kitchen_room == null:
		push_error("[MainGame] Could not load kitchen room.")
		return
	_kitchen_room.name = "KitchenRoom"
	_set_kitchen_hero_present(false)
	get_tree().root.add_child(_kitchen_room)
	_kitchen_room.set_meta("main_game", self)
	if _kitchen_room.has_method("place_player_at_door"):
		_kitchen_room.call("place_player_at_door")
	if _kitchen_room.has_signal(&"arena_door_entered"):
		_kitchen_room.connect(&"arena_door_entered", Callable(self, "_on_kitchen_arena_door_entered"))
	_set_arena_scene_visible(false)

func _on_kitchen_arena_door_entered() -> void:
	if _kitchen_room != null and is_instance_valid(_kitchen_room):
		_kitchen_room.queue_free()
	_kitchen_room = null
	_set_kitchen_hero_present(true)
	_set_arena_scene_visible(true)

func _set_kitchen_hero_present(present: bool) -> void:
	if present:
		if _kitchen_hidden_hero == null or not is_instance_valid(_kitchen_hidden_hero):
			_kitchen_hidden_hero = null
			return
		var restore_hero := _kitchen_hidden_hero
		restore_hero.visible = _kitchen_hero_was_visible
		if _kitchen_hero_had_hero_group:
			restore_hero.add_to_group(&"hero")
		if _kitchen_hero_had_heroes_group:
			restore_hero.add_to_group(&"heroes")
		var restore_hurtbox := restore_hero.get_node_or_null("HurtboxArea") as Area2D
		if restore_hurtbox != null:
			restore_hurtbox.monitorable = _kitchen_hero_hurtbox_was_monitorable
		var resume_combat := board.phase == Board.Phase.COMBAT if board != null else _kitchen_hero_was_combat_active
		restore_hero.set_combat_active(resume_combat)
		_kitchen_hidden_hero = null
		return

	if _kitchen_hidden_hero != null and is_instance_valid(_kitchen_hidden_hero):
		_kitchen_hidden_hero.visible = false
		_kitchen_hidden_hero.set_combat_active(false)
		_kitchen_hidden_hero.remove_from_group(&"hero")
		_kitchen_hidden_hero.remove_from_group(&"heroes")
		var hidden_hurtbox := _kitchen_hidden_hero.get_node_or_null("HurtboxArea") as Area2D
		if hidden_hurtbox != null:
			hidden_hurtbox.monitorable = false
		return

	var arena_hero := _get_hero_target() as Hero
	if arena_hero == null:
		return
	_kitchen_hidden_hero = arena_hero
	_kitchen_hero_was_visible = arena_hero.visible
	_kitchen_hero_was_combat_active = arena_hero.active_combat
	_kitchen_hero_had_hero_group = arena_hero.is_in_group(&"hero")
	_kitchen_hero_had_heroes_group = arena_hero.is_in_group(&"heroes")
	var arena_hurtbox := arena_hero.get_node_or_null("HurtboxArea") as Area2D
	_kitchen_hero_hurtbox_was_monitorable = arena_hurtbox.monitorable if arena_hurtbox != null else true
	arena_hero.visible = false
	arena_hero.set_combat_active(false)
	arena_hero.remove_from_group(&"hero")
	arena_hero.remove_from_group(&"heroes")
	if arena_hurtbox != null:
		arena_hurtbox.monitorable = false

func _set_arena_scene_visible(is_visible: bool) -> void:
	var arena_scene := get_tree().current_scene as CanvasItem
	if arena_scene != null:
		arena_scene.visible = is_visible
		if is_visible:
			for entry in _hidden_arena_layers:
				var layer_node := arena_scene.get_node_or_null(NodePath(str(entry.get("path", ""))))
				if layer_node is CanvasLayer:
					(layer_node as CanvasLayer).visible = bool(entry.get("visible", true))
			_hidden_arena_layers.clear()
		else:
			_hidden_arena_layers.clear()
			for node in arena_scene.find_children("*", "CanvasLayer", true, false):
				var layer := node as CanvasLayer
				if layer == null:
					continue
				_hidden_arena_layers.append({
					"path": str(arena_scene.get_path_to(layer)),
					"visible": layer.visible,
				})
				layer.visible = false

func get_kitchen_wave_status() -> String:
	var spawner: WaveSpawner = combat_controller.wave_spawner if combat_controller != null else null
	if _get_kitchen_wave_time_left() > 0.0:
		var upcoming_wave := (spawner.wave + 1) if spawner != null else 1
		return "NEXT WAVE %d · %02dS" % [upcoming_wave, ceili(_get_kitchen_wave_time_left())]
	if spawner == null or spawner.wave <= 0:
		return "FIRST WAVE IN 120S"
	if spawner.remaining_to_spawn > 0:
		return "WAVE %d · SPAWNING" % spawner.wave
	return "WAVE %d · FIGHTING" % spawner.wave

func get_kitchen_purifier_bubble_rate() -> int:
	return 5 * (1 + _kitchen_purifier_level)

func get_kitchen_purifier_level() -> int:
	return _kitchen_purifier_level

func get_kitchen_purifier_batch_level() -> int:
	return _kitchen_purifier_batch_level

func get_kitchen_purifier_batch_size() -> int:
	return 1 + _kitchen_purifier_batch_level

func is_kitchen_twice_purified_water_unlocked() -> bool:
	return _kitchen_twice_purified_water_unlocked

func purchase_kitchen_twice_purified_water_unlock() -> bool:
	if not _kitchen_mode_active or _kitchen_twice_purified_water_unlocked or run_state == null or run_state.ingredient_pouch == null or cooking_controller == null:
		return false
	var pure_water := load("res://cooking/ingredients/common/pure_water.tres") as IngredientData
	var recipe := load("res://cooking/dishes/twice_purified_water_recipe.tres") as DishData
	if pure_water == null or recipe == null or run_state.ingredient_pouch.count_for(pure_water) < 10:
		return false
	if not run_state.ingredient_pouch.consume_item(pure_water, 10):
		return false
	if not cooking_controller.unlock_recipe(recipe, false):
		run_state.ingredient_pouch.add_item(pure_water, 10)
		return false
	_kitchen_twice_purified_water_unlocked = true
	return true

func purchase_kitchen_purifier_upgrade() -> bool:
	if not _kitchen_mode_active or run_state == null or run_state.ingredient_pouch == null:
		return false
	var pure_water := load("res://cooking/ingredients/common/pure_water.tres") as IngredientData
	if pure_water == null or not run_state.ingredient_pouch.consume_item(pure_water, 1):
		return false
	_kitchen_purifier_level += 1
	return true

func purchase_kitchen_purifier_batch_upgrade() -> bool:
	if not _kitchen_mode_active or run_state == null or run_state.ingredient_pouch == null:
		return false
	var pure_water := load("res://cooking/ingredients/common/pure_water.tres") as IngredientData
	if pure_water == null or not run_state.ingredient_pouch.consume_item(pure_water, 1):
		return false
	_kitchen_purifier_batch_level += 1
	return true

func _exit_tree() -> void:
	if _kitchen_room != null and is_instance_valid(_kitchen_room):
		_kitchen_room.queue_free()
	_kitchen_room = null

func start_tutorial_run() -> void:
	_perform_full_reset(true)

func return_to_start_menu() -> void:
	_tutorial_run_active = false
	if _start_menu != null:
		_start_menu.show_menu()

func _bind_board() -> void:
	if board == null:
		push_warning("[MainGame] Board reference is not assigned.")
		return

	if board_drop_zone != null:
		board_drop_zone.board = board

	if not board.hero_moved.is_connected(_on_board_hero_moved):
		board.hero_moved.connect(_on_board_hero_moved)
	if not board.tower_adjusted.is_connected(_on_board_tower_adjusted):
		board.tower_adjusted.connect(_on_board_tower_adjusted)
	if not board.tower_inventory_changed.is_connected(_on_board_tower_inventory_changed):
		board.tower_inventory_changed.connect(_on_board_tower_inventory_changed)

func _bind_tooltip() -> void:
	if tooltip_controller == null:
		tooltip_controller = UnitTooltipController.new()
		tooltip_controller.name = "UnitTooltipController"
		add_child(tooltip_controller)

	var target_hud := get_hud()
	var hud_layer: CanvasLayer = target_hud.get_parent() as CanvasLayer if target_hud != null else null
	var main_2d: Node2D = board as Node2D
	tooltip_controller.setup(
		main_2d,
		hud_layer,
		Callable(self, "_is_tooltip_blocked"),
		Callable(self, "_is_current_feed_target_valid")
	)

func _bind_trail_controller() -> void:
	if trail_controller == null:
		return
	var cb := Callable(self, "_on_trail_controller_updated")
	if not trail_controller.trail_updated.is_connected(cb):
		trail_controller.trail_updated.connect(cb)
	var ambush_cb := Callable(self, "_on_trail_ambush_triggered")
	if not trail_controller.ambush_triggered.is_connected(ambush_cb):
		trail_controller.ambush_triggered.connect(ambush_cb)
	var cycle_cb := Callable(self, "_on_trail_cycle_completed")
	if not trail_controller.cycle_completed.is_connected(cycle_cb):
		trail_controller.cycle_completed.connect(cycle_cb)

func _is_opening_event_active() -> bool:
	if run_state == null:
		return false
	return run_state.phase == "Event" and run_state.trail_step == 0 and run_state.trail_history.is_empty()

func _get_trail_display_step(state: Dictionary = {}) -> int:
	if run_state == null:
		return 1
	if _awaiting_wave_continue and _pending_wave_hint >= 0:
		return maxi(1, _pending_wave_hint)
	if _is_opening_event_active():
		return 0
	if not state.is_empty():
		return maxi(1, int(state.get("trail_step", run_state.trail_step)) + 1)
	return maxi(1, run_state.trail_step + 1)

func _on_trail_controller_updated(state: Dictionary) -> void:
	if _resetting or run_state == null:
		return
	var step := _get_trail_display_step(state)
	run_state.wave = step
	var hud := get_hud()
	if hud != null and hud.has_method("set_wave_phase"):
		hud.set_wave_phase(step, run_state.phase)

func _is_tooltip_blocked() -> bool:
	if cooking_window != null and cooking_window.visible:
		return true
	if feed_inventory_window != null and feed_inventory_window.visible:
		return true
	if tower_inventory_window != null and tower_inventory_window.visible:
		return true
	if reward_window != null and reward_window.visible:
		return true
	if _ui != null and _ui.dialogue_stage != null and _ui.dialogue_stage.visible:
		return true
	return false

## Returns whether the pending dish can be fed to [param target]. Outside feed
## mode this remains true, leaving the normal hover color untouched.
func _is_current_feed_target_valid(target: Node) -> bool:
	if cooking_controller == null:
		return true
	return cooking_controller.is_current_feed_target_valid(target)

func _connect_viewport_resize() -> void:
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)

func _on_viewport_size_changed() -> void:
	call_deferred("_apply_arena_layout")
	call_deferred("_sync_dialogue_stage_to_arena")

func _on_arena_slot_resized(_rect: Rect2) -> void:
	_apply_arena_layout()
	_sync_dialogue_stage_to_arena()

func _sync_dialogue_stage_to_arena() -> void:
	var target_hud := get_hud()
	var stage := _ui.dialogue_stage if (_ui != null and _ui.dialogue_stage != null) else dialogue_stage
	if target_hud == null or stage == null:
		return

	var slot_rect := target_hud.get_arena_slot_rect()
	if slot_rect.size.x <= 1.0 or slot_rect.size.y <= 1.0:
		return

	stage.clip_contents = true
	stage.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var parent_ctrl := stage.get_parent() as Control
	var local_pos := (
		parent_ctrl.get_global_transform().affine_inverse() * slot_rect.position
		if parent_ctrl != null
		else slot_rect.position
	)
	stage.position = local_pos
	stage.size = slot_rect.size

func _apply_arena_layout() -> void:
	if arena_layout == null or board == null:
		return

	var slot_rect := Rect2()
	var target_hud := get_hud()
	if target_hud != null:
		slot_rect = target_hud.get_arena_slot_rect()

	if slot_rect.size.x > 1.0 and slot_rect.size.y > 1.0:
		arena_layout.layout_in_rect(slot_rect)
		return

	var vp := get_viewport()
	if vp != null:
		arena_layout.layout(
			vp.get_visible_rect().size,
			hud_left_reserve,
			hud_top_reserve,
			hud_bottom_reserve,
			hud_right_reserve
		)

func _set_trail_hold_reveal(hold: bool, locked_step: int = -1, locked_kind: int = -1) -> void:
	var hud := get_hud()
	if hud != null and hud.trail_map_widget != null and hud.trail_map_widget.has_method("set_hold_reveal"):
		hud.trail_map_widget.set_hold_reveal(hold, locked_step, locked_kind)

func _perform_full_reset(tutorial_run: bool = false) -> void:
	_wave_start_token += 1
	_wave_start_pending = false
	if _resetting:
		return
	_resetting = true
	_close_recipe_unlock_panel()
	if not tutorial_run and _tutorial_mode != null and _tutorial_mode.is_running():
		_tutorial_mode.stop_tutorial()
	_tutorial_run_active = tutorial_run
	if skill_bar != null:
		skill_bar.allow_skill_actions_during_combat = _kitchen_mode_active and not tutorial_run
		skill_bar.refresh_labels()
	if board != null:
		board.allow_tower_adjustments_during_combat = _kitchen_mode_active and not tutorial_run
	if combat_controller != null and combat_controller.wave_spawner != null:
		combat_controller.wave_spawner.trail_controls_boss_schedule = _kitchen_mode_active and not tutorial_run

	_awaiting_wave_continue = false
	_pending_trail_kind = -1
	_pending_wave_hint = -1
	_pending_button_label = "Start Wave"
	_set_trail_hold_reveal(false, -1, -1)
	_set_post_wave_buttons_locked(false)

	run_state.start_new_run(true)
	ingredient_pouch = null
	apparatus_pouch = null
	dish_pouch = null

	if _inspector != null:
		_inspector.clear()
	_close_overlays()
	_clear_combat_entities()

	if tooltip_controller != null:
		tooltip_controller.hide_tooltip()

	var target_hud := get_hud()
	if target_hud != null:
		StageBootstrapper.unbind_hero(target_hud)

	if events_controller != null:
		events_controller.reset_run()
	if setup_controller != null:
		setup_controller.reset_run()
	if combat_controller != null:
		combat_controller.reset_run(true)

	var stage := _ui.dialogue_stage if (_ui != null and _ui.dialogue_stage != null) else dialogue_stage
	if tutorial_run and stage != null:
		stage.close_stage()
	RunSessionBinder.bind_session(self, run_state, stage)
	var starter_vial := apparatus_catalog.get_by_id(&"vial") if apparatus_catalog != null else null
	if starter_vial != null and run_state.apparatus_pouch != null:
		run_state.apparatus_pouch.add_charges(starter_vial, 2)
	if cooking_controller != null:
		cooking_controller.bind_window(cooking_window)
		if not cooking_controller.dish_fed.is_connected(_on_dish_fed):
			cooking_controller.dish_fed.connect(_on_dish_fed)
		if not cooking_controller.feed_mode_changed.is_connected(_on_controller_feed_mode_changed):
			cooking_controller.feed_mode_changed.connect(_on_controller_feed_mode_changed)
		cooking_controller.seed_default_recipes()
	if trail_controller != null:
		trail_controller.reset_run(3, 1) if tutorial_run else trail_controller.reset_run()
		if tutorial_run:
			run_state.active_column_kind = TrailController.ColumnKind.COMBAT

	if tutorial_run and ingredient_catalog != null and ingredient_pouch != null:
		var kelp := ingredient_catalog.get_by_id(&"jagged_kelp")
		var jelly := ingredient_catalog.get_by_id(&"iron_jelly")
		if kelp != null:
			ingredient_pouch.add_item(kelp, 5)
		if jelly != null:
			ingredient_pouch.add_item(jelly, 5)

	_setup_board_and_entities()
	if setup_controller != null:
		setup_controller.enter_setup_phase()
	_sync_hud_defaults()

	_enter_prep_phase(1 if tutorial_run else run_state.wave, "Start Wave")
	if not tutorial_run:
		_show_startup_recipe_announcement()

	_resetting = false

func _restore_board_snapshot_if_available(target_wave: int = -1, button_label: String = "Start Wave") -> bool:
	if run_state == null or board == null:
		return false
	if not run_state.has_method("restore_board_snapshot"):
		return false

	_awaiting_wave_continue = false
	_set_trail_hold_reveal(false, -1, -1)
	_set_post_wave_buttons_locked(false)

	if combat_controller != null:
		combat_controller.stop_combat(true)
	_clear_combat_entities()
	_close_overlays()

	if tooltip_controller != null:
		tooltip_controller.hide_tooltip()
	if _inspector != null:
		_inspector.clear()

	var restored := bool(run_state.call("restore_board_snapshot", board))
	if not restored:
		return false

	board.game_over = false
	board.clear_skill_preview()
	board.clear_drag_ghost()
	board.set_phase(Board.Phase.SETUP)
	board.rebuild_grid()

	var hero := _get_hero_target()
	_bind_hud_hero(hero)

	if skill_bar != null and hero is Hero and skill_bar.has_method("bind_hero"):
		skill_bar.call("bind_hero", hero as Hero)
	_configure_skill_unlocks()
	if skill_bar != null and skill_bar.has_method("set_skills_enabled"):
		skill_bar.call("set_skills_enabled", false)
	if setup_controller != null and hero != null:
		setup_controller.sync_skills_from_hero(hero)

	var wave_num := target_wave if target_wave >= 0 else _get_trail_display_step()
	_enter_prep_phase(wave_num, button_label)
	return true

func retry_from_snapshot(target_wave: int = -1, button_label: String = "Start Wave") -> void:
	if _resetting:
		return
	_resetting = true
	var restored := _restore_board_snapshot_if_available(target_wave, button_label)
	_resetting = false
	if not restored:
		_perform_full_reset()

func _clear_combat_entities() -> void:
	if arena_layout != null:
		arena_layout.clear_right_objective()
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if is_instance_valid(node):
			node.queue_free()
	if board != null and board.units_container != null:
		for child in board.units_container.get_children():
			if not is_instance_valid(child):
				continue
			if child.is_in_group(&"enemies"):
				child.queue_free()
	_clear_projectiles()

func _clear_projectiles() -> void:
	for node in get_tree().get_nodes_in_group(&"projectiles"):
		if is_instance_valid(node):
			node.queue_free()

func _close_overlay_layer(layer: CanvasLayer) -> void:
	if layer == null:
		return
	if layer.has_method("close_window"):
		layer.call("close_window")
	else:
		layer.visible = false

func _close_overlays() -> void:
	_close_overlay_layer(cooking_window)
	_close_overlay_layer(feed_inventory_window)
	_close_overlay_layer(tower_inventory_window)
	_close_overlay_layer(reward_window)
	_close_overlay_layer(victory_layer)
	if combat_controller != null:
		combat_controller.hide_defeat_layer()

func _set_overlay_visible(target: CanvasLayer, is_open: bool) -> void:
	if target == null:
		return
	if is_open:
		if cooking_window != null and cooking_window != target:
			_close_overlay_layer(cooking_window)
		if feed_inventory_window != null and feed_inventory_window != target:
			_close_overlay_layer(feed_inventory_window)
		if tower_inventory_window != null and tower_inventory_window != target:
			_close_overlay_layer(tower_inventory_window)
		if reward_window != null and reward_window != target:
			_close_overlay_layer(reward_window)
		if victory_layer != null and victory_layer != target:
			_close_overlay_layer(victory_layer)
		if combat_controller != null and combat_controller.defeat_layer != target:
			combat_controller.hide_defeat_layer()
	target.visible = is_open

func _bind_hud_hero(hero: Node) -> void:
	var hero_node := hero as Hero
	if hero_node == null:
		var target_hud := get_hud()
		if target_hud == null:
			return
		StageBootstrapper.unbind_hero(target_hud)
		return
	if hero_node is Talax:
		var water_spent_cb := Callable(self, "_on_talax_water_spent")
		if not (hero_node as Talax).water_spent.is_connected(water_spent_cb):
			(hero_node as Talax).water_spent.connect(water_spent_cb)
	var target_hud := get_hud()
	if target_hud == null:
		return
	_sync_hero_portraits(hero_node)
	StageBootstrapper.bind_hero(target_hud, hero_node)

func _on_talax_water_spent(amount: float) -> void:
	if combat_controller == null or combat_controller.drop_controller == null:
		return
	var talax := _get_hero_target() as Talax
	var world_position := talax.global_position if talax != null and is_instance_valid(talax) else Vector2.INF
	combat_controller.drop_controller.roll_per_unit_ingredient_drop(
		amount,
		BLOOD_WORM_INGREDIENT,
		0.005,
		"Talax Water",
		world_position
	)

func _setup_board_and_entities() -> void:
	if cooking_controller != null:
		cooking_controller.clear_run_dishes()

	if board != null:
		board.game_over = false
		board.clear_run_towers()
		board.clear_skill_preview()
		board.clear_drag_ghost()

		if board.has_method("clear_heroes"):
			board.call("clear_heroes")
		elif board.has_method("clear_hero"):
			board.call("clear_hero")

		for data in board.starting_tower_pool:
			if data != null:
				board.add_tower_to_inventory(data)
		if not board.tower_inventory.is_empty():
			board.select_tower(0)

		var hero_scene_to_use: PackedScene = StageBootstrapper.resolve_hero_scene(run_state, board)
		if hero_scene_to_use != null and "hero_scene" in board:
			board.hero_scene = hero_scene_to_use
		if hero_scene_to_use != null and board.has_method("set_hero_scene"):
			board.call("set_hero_scene", hero_scene_to_use)

		board.set_phase(Board.Phase.SETUP)
		board.ensure_hero_spawned(Board.LOCAL_PLAYER_ID, board.default_hero_cell)

		var spawned_hero: Node = _get_hero_target()
		_bind_hud_hero(spawned_hero)

		if skill_bar != null and spawned_hero is Hero and skill_bar.has_method("bind_hero"):
			skill_bar.call("bind_hero", spawned_hero as Hero)
		_configure_skill_unlocks()

		if setup_controller != null and spawned_hero != null:
			setup_controller.sync_skills_from_hero(spawned_hero)
		elif skill_bar != null and spawned_hero != null:
			var actives: Array[SkillData] = []
			var passives: Array[SkillData] = []
			if "active_skills" in spawned_hero and spawned_hero.active_skills is Array:
				for s in spawned_hero.active_skills:
					if s is SkillData:
						actives.append(s as SkillData)
			if "passive_skills" in spawned_hero and spawned_hero.passive_skills is Array:
				for s in spawned_hero.passive_skills:
					if s is SkillData:
						passives.append(s as SkillData)
			skill_bar.active_skills = actives
			skill_bar.passive_skills = passives
			skill_bar.refresh_labels()

	if arena_layout != null and board != null:
		arena_layout.clear_right_objective()
		if arena_layout.has_method("reset_crystal"):
			arena_layout.call("reset_crystal")
		elif arena_layout.has_method("clear_crystal"):
			arena_layout.call("clear_crystal")

		var spawned_crystal: Variant = arena_layout.spawn_crystal(
			board.get_parent(),
			Callable(self, "_on_crystal_destroyed")
		)
		var crystal_node: Node = null
		if spawned_crystal is Node:
			crystal_node = spawned_crystal as Node
		elif "crystal" in arena_layout and arena_layout.crystal is Node:
			crystal_node = arena_layout.crystal as Node

		run_state.active_crystal = crystal_node
		if combat_controller != null and crystal_node != null:
			combat_controller.bind_crystal(crystal_node)

		_apply_arena_layout()
		call_deferred("_apply_arena_layout")
	elif board != null:
		board.rebuild_grid()

func _set_post_wave_buttons_locked(locked: bool) -> void:
	var target_hud := get_hud()
	if target_hud == null:
		return
	if target_hud.has_method("set_post_wave_lock"):
		target_hud.call("set_post_wave_lock", locked)

func _sync_hud_status(phase_text: String, button_enabled: bool, button_label: String, wave_num: int = -1) -> void:
	var effective_wave := wave_num if wave_num >= 0 else _get_trail_display_step()
	run_state.wave = effective_wave
	print("[HUD Status] phase_text: '%s' | button_label: '%s' | wave: %d | enabled: %s" % [phase_text, button_label, effective_wave, button_enabled])
	var target_hud := get_hud()
	if target_hud == null:
		return
	target_hud.set_wave_phase(effective_wave, phase_text)
	target_hud.set_start_wave_enabled(button_enabled, button_label)
	if target_hud.feed_button != null:
		var kitchen_feed_allowed := _kitchen_mode_active and board != null and not board.game_over
		target_hud.feed_button.disabled = _awaiting_wave_continue or board == null or board.game_over or (board.phase != Board.Phase.SETUP and not kitchen_feed_allowed)

func _sync_hud_defaults() -> void:
	var target_hud := get_hud()
	if target_hud == null:
		return
	var hero := _get_hero_target() as Hero
	if hero != null:
		_bind_hud_hero(hero)
	else:
		StageBootstrapper.unbind_hero(target_hud)
		target_hud.set_hero_status("Hero", 1, 100.0, 100.0, 50.0, 50.0, hero_portrait)
	_sync_hud_status(run_state.phase, true, "Start Wave", _get_trail_display_step())
	if _inspector != null:
		_inspector.clear()

	var default_labels: PackedStringArray = ["[1]", "[2]", "[3]", "[4]", "[5]", "[6]", "[7]", "[8]"]
	var skill_count: int = _ui.skill_count if _ui != null else default_labels.size()
	for i in range(skill_count):
		var label: String = default_labels[i] if i < default_labels.size() else "[%d]" % (i + 1)
		target_hud.set_skill_slot(i, label, true)

	_disable_arrow_focus_on_controls(target_hud)
	_disable_arrow_focus_on_controls(skill_bar)

func _is_final_boss_beat(kind: int) -> bool:
	if trail_controller == null:
		return false
	if kind == TrailController.ColumnKind.BOSS_AMBUSH:
		return trail_controller.has_method("is_final_boss_encounter_next") and bool(trail_controller.call("is_final_boss_encounter_next"))
	return kind == TrailController.ColumnKind.COMBAT and trail_controller.is_final_boss_ready()

func _label_for_trail_kind(kind: int) -> String:
	if kind == TrailController.ColumnKind.BOSS_AMBUSH and _is_final_boss_beat(kind):
		return "Start Final Boss"
	if trail_controller != null and trail_controller.has_method("label_for_column_kind"):
		return str(trail_controller.call("label_for_column_kind", kind))
	match kind:
		TrailController.ColumnKind.BOSS_AMBUSH:
			return "Start Boss Ambush"
		TrailController.ColumnKind.EVENT:
			return "Start Event"
		TrailController.ColumnKind.REWARD:
			return "Start Reward"
		TrailController.ColumnKind.REST:
			return "Start Rest"
		_:
			if trail_controller != null and trail_controller.is_final_boss_ready():
				return "Start Final Boss"
			return "Start Wave"

func _enter_prep_phase(_next_wave: int, button_label: String = "Start Wave") -> void:
	var trail_wave := _get_trail_display_step()
	run_state.set_phase("Prep", trail_wave)
	if setup_controller != null:
		setup_controller.enter_setup_phase()
	elif board != null:
		board.set_phase(Board.Phase.SETUP)
	_sync_hud_status(run_state.phase, board == null or not board.game_over, button_label, trail_wave)

func _on_cook_pressed() -> void:
	if _awaiting_wave_continue:
		return
	if _tutorial_run_active and _tutorial_mode != null and not _tutorial_mode.allow_control(&"cook"):
		return
	if _kitchen_mode_active:
		if _kitchen_room == null:
			_open_kitchen_room()
		return
	_release_button_focus()
	if setup_controller != null:
		setup_controller.toggle_cooking_window()
		if _tutorial_run_active and _tutorial_mode != null and cooking_window != null:
			_tutorial_mode.on_cooking_window_changed(cooking_window.visible)
		return
	if cooking_window == null:
		push_warning("[MainGame] cooking_window is not assigned.")
		return
	if cooking_window.visible:
		cooking_window.close_window()
	else:
		_set_overlay_visible(cooking_window, true)
		cooking_window.open_window()
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_cooking_window_changed(cooking_window.visible)

func _on_feed_pressed() -> void:
	if _kitchen_mode_active:
		if _awaiting_wave_continue or board == null or board.game_over:
			return
		if _kitchen_room != null:
			if _kitchen_room.has_method("is_kitchen_modal_open") and bool(_kitchen_room.call("is_kitchen_modal_open")):
				return
			_on_kitchen_arena_door_entered()
		_release_button_focus()
		if feed_inventory_window == null:
			return
		_set_overlay_visible(feed_inventory_window, not feed_inventory_window.visible)
		if feed_inventory_window.visible:
			feed_inventory_window.open_window()
		else:
			feed_inventory_window.close_window()
		return
	if _awaiting_wave_continue or board == null or board.game_over or board.phase != Board.Phase.SETUP:
		return
	if _tutorial_run_active and _tutorial_mode != null and not _tutorial_mode.allow_control(&"feed"):
		return
	_release_button_focus()
	if setup_controller != null:
		setup_controller.toggle_feed_window()
		return
	if feed_inventory_window == null:
		return
	_set_overlay_visible(feed_inventory_window, not feed_inventory_window.visible)
	if feed_inventory_window.visible:
		feed_inventory_window.open_window()
	else:
		feed_inventory_window.close_window()

func _on_tower_pressed() -> void:
	if _awaiting_wave_continue:
		return
	if _tutorial_run_active and _tutorial_mode != null and not _tutorial_mode.allow_control(&"tower"):
		return
	_release_button_focus()
	if setup_controller != null:
		setup_controller.toggle_tower_window()
		if _tutorial_run_active and _tutorial_mode != null and tower_inventory_window != null:
			_tutorial_mode.on_tower_window_changed(tower_inventory_window.visible)
		return
	if tower_inventory_window != null:
		_set_overlay_visible(tower_inventory_window, not tower_inventory_window.visible)
		if _tutorial_run_active and _tutorial_mode != null:
			_tutorial_mode.on_tower_window_changed(tower_inventory_window.visible)
		return
	if board == null or board.tower_inventory.is_empty():
		return
	var next_idx := (board.selected_tower_index + 1) % board.tower_inventory.size()
	board.select_tower(next_idx)

func _on_reset_pressed() -> void:
	if _awaiting_wave_continue:
		return
	_release_button_focus()
	_perform_full_reset()

func _on_start_wave_pressed() -> void:
	if _wave_start_pending:
		return
	if _tutorial_run_active and _tutorial_mode != null and not _tutorial_mode.allow_wave_button(_awaiting_wave_continue):
		return
	_release_button_focus()
	if board != null and board.game_over:
		return
	if _kitchen_mode_active:
		if _kitchen_reward_open:
			return
		if _kitchen_wave_timer != null and _kitchen_wave_timer.time_left > 0.0:
			_kitchen_wave_timer.stop()
			_on_kitchen_wave_timer_timeout()
		return

	if _awaiting_wave_continue:
		_awaiting_wave_continue = false
		_set_trail_hold_reveal(false, -1, -1)
		_set_post_wave_buttons_locked(false)
		if combat_controller != null:
			combat_controller.unfreeze_game_state()
		if trail_controller != null:
			trail_controller.trail_updated.emit(trail_controller.get_state_summary())

		var prep_wave := _get_trail_display_step()
		var prep_label := _pending_button_label
		if _pending_trail_kind == TrailController.ColumnKind.BOSS_AMBUSH or (
			_pending_trail_kind == TrailController.ColumnKind.COMBAT
			and trail_controller != null
			and trail_controller.is_final_boss_ready()
		):
			var spawner: WaveSpawner = combat_controller.wave_spawner if combat_controller != null else null
			if trail_controller != null and trail_controller.has_method("prepare_wave_spawner"):
				prep_label = str(trail_controller.call("prepare_wave_spawner", spawner, _pending_trail_kind))
		_pending_button_label = prep_label
		_enter_prep_phase(prep_wave, prep_label)
		var upcoming_name := prep_label.trim_prefix("Start ").strip_edges()
		var continue_hud := get_hud()
		var continue_tween: Tween
		if continue_hud != null:
			continue_hud.set_start_wave_enabled(false, "Upcoming")
			continue_tween = continue_hud.show_arena_announcement("Upcoming: %s" % upcoming_name, 0.6)
		if continue_tween != null:
			await continue_tween.finished
		if board == null or board.game_over or run_state == null or run_state.phase != "Prep":
			return
		if continue_hud != null:
			continue_hud.set_start_wave_enabled(true, prep_label)
		if _tutorial_run_active and _tutorial_mode != null:
			if _tutorial_mode.is_running():
				_tutorial_mode.on_continue_clicked()
		return

	if _pending_trail_kind != -1:
		var kind := _pending_trail_kind
		var wave_hint := _pending_wave_hint
		_pending_trail_kind = -1
		_pending_wave_hint = -1

		match kind:
			TrailController.ColumnKind.EVENT, TrailController.ColumnKind.REWARD, TrailController.ColumnKind.REST:
				if events_controller != null:
					_close_overlays()
					if setup_controller != null:
						setup_controller.exit_setup_phase()
					_wave_start_pending = true
					_wave_start_token += 1
					var event_start_token := _wave_start_token
					var event_hud := get_hud()
					var event_tween: Tween
					if event_hud != null:
						event_hud.set_start_wave_enabled(false, "Event Starting")
						event_tween = event_hud.show_arena_announcement(_event_announcement_text(), 0.65)
					if event_tween != null:
						await event_tween.finished
					if event_start_token != _wave_start_token:
						return
					_wave_start_pending = false
					if board == null or board.game_over:
						return
					events_controller.begin_event_phase(wave_hint)
					call_deferred("_sync_dialogue_stage_to_arena")
					return
			_:
				var spawner: WaveSpawner = combat_controller.wave_spawner if combat_controller != null else null
				if trail_controller != null and trail_controller.has_method("prepare_wave_spawner"):
					trail_controller.call("prepare_wave_spawner", spawner, kind)

	var display_wave := _get_trail_display_step()
	_wave_start_pending = true
	_wave_start_token += 1
	var wave_start_token := _wave_start_token
	var target_hud := get_hud()
	if target_hud != null:
		target_hud.set_start_wave_enabled(false, "Wave Starting")
		var wave_tween := target_hud.show_wave_start_popup(display_wave)
		await wave_tween.finished
	if wave_start_token != _wave_start_token:
		return
	_wave_start_pending = false
	if board == null or board.game_over or board.phase != Board.Phase.SETUP:
		_sync_hud_status(run_state.phase, true, _pending_button_label, display_wave)
		return
	if run_state != null:
		run_state.capture_board_snapshot(board, _get_hero_target())

	_wave_ingredient_drops.clear()
	if combat_controller != null:
		var manual_wave_type := target_hud.consume_next_wave_type_override() if target_hud != null else -1
		var spawner := combat_controller.wave_spawner
		if manual_wave_type >= 0 and spawner != null:
			var scheduled_type := spawner.pending_wave_type_override as WaveSpawner.WaveType
			if scheduled_type != WaveSpawner.WaveType.BOSS and scheduled_type != WaveSpawner.WaveType.FINAL_BOSS:
				spawner.set_next_wave_type(manual_wave_type as WaveSpawner.WaveType)
		var started_wave := combat_controller.enter_combat_phase()
		if started_wave <= 0:
			push_warning("[MainGame] WaveSpawner returned %d; staying in %s." % [started_wave, run_state.phase])
			_sync_hud_status(run_state.phase, true, _pending_button_label, display_wave)
			return
		run_state.wave = display_wave
	else:
		run_state.set_phase("Combat", display_wave)
		if board != null and board.has_method("start_wave"):
			board.call("start_wave")
		if board != null:
			board.set_phase(Board.Phase.COMBAT)

	_close_overlays()
	if setup_controller != null:
		setup_controller.exit_setup_phase()

	_sync_hud_status(run_state.phase, false, "In Wave", display_wave)

func _on_skill_pressed(_slot_index: int) -> void:
	if _awaiting_wave_continue:
		return
	_release_button_focus()

func _configure_skill_unlocks() -> void:
	if skill_bar == null:
		return
	skill_bar.configure_skill_upgrades(cooking_controller)
	if ingredient_pouch == null:
		return
	var pure_water := ingredient_catalog.get_by_id(&"pure_water") if ingredient_catalog != null else null
	skill_bar.configure_skill_unlocks(ingredient_pouch, pure_water, run_state.unlocked_skill_ids)

func _on_skill_unlocked(skill: SkillData, skill_key: StringName) -> void:
	if skill == null:
		return
	run_state.unlocked_skill_ids[skill_key] = true
	if cooking_controller != null:
		cooking_controller.unlock_upgrade_recipes_for_skill(skill_key)
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_skill_unlocked(skill_key)
	_sync_hud_status("Unlocked %s" % skill.display_name, true, _pending_button_label, _get_trail_display_step())

func on_unit_right_clicked(unit_data: Dictionary) -> void:
	if _inspector == null:
		return
	if unit_data.is_empty():
		_inspector.clear()
		return
	_inspector.apply_unit_data(unit_data)

func _get_world_node() -> Node:
	if board != null:
		return board
	return self

## Shows an enemy ingredient travelling from its world drop point into Cook.
func _on_enemy_ingredient_drop_visual(ingredient: IngredientData, world_position: Vector2) -> void:
	if ingredient == null:
		return
	if run_state != null and run_state.phase == "Combat":
		_wave_ingredient_drops[ingredient] = int(_wave_ingredient_drops.get(ingredient, 0)) + 1
	if _drop_fly_controller == null or not is_instance_valid(_drop_fly_controller):
		_drop_fly_controller = DropFlyController.new()
		_drop_fly_controller.name = "DropFlyController"
		# Keep the animation layer outside the gameplay scene so delayed pickups
		# survive event overlays, pauses, and a current-scene replacement.
		var overlay_parent: Node = get_tree().root if get_tree() != null else self
		overlay_parent.add_child(_drop_fly_controller)
	var target_hud := get_hud()
	var target := target_hud.cook_button if target_hud != null else null
	if target != null:
		_drop_fly_controller.fly_ingredient(ingredient, world_position, target)

func _get_hero_id() -> StringName:
	if board != null:
		var raw_hero: Variant = board.heroes_by_player.get(Board.LOCAL_PLAYER_ID)
		var hero_node := raw_hero as Node if raw_hero is Node else null
		if hero_node != null and is_instance_valid(hero_node):
			if hero_node is Talax:
				return &"talax"
			return StringName(String(hero_node.name).to_snake_case())
	return hero_id

func _get_run_profile() -> RunProfile:
	if _run_profile == null:
		_run_profile = RunProfile.load_or_create()
	return _run_profile

func _on_combat_wave_started(_wave_number: int) -> void:
	var display_wave := _get_trail_display_step()
	run_state.set_phase("Combat", display_wave)
	var hero := _get_hero_target()
	_bind_hud_hero(hero)
	if skill_bar != null:
		if hero is Hero and skill_bar.has_method("bind_hero"):
			skill_bar.call("bind_hero", hero as Hero)
		if skill_bar.has_method("set_skills_enabled"):
			skill_bar.call("set_skills_enabled", true)
	_sync_hud_status(run_state.phase, false, "In Wave", display_wave)

func _on_combat_wave_cleared(completed_wave: int) -> void:
	if board != null and board.game_over:
		return
	if _kitchen_mode_active:
		_on_kitchen_mode_wave_cleared(completed_wave)
		return
	if combat_controller != null:
		combat_controller.stop_combat(true)
		combat_controller.freeze_game_state()
	_clear_projectiles()
	if skill_bar != null:
		skill_bar.set_skills_enabled(false)

	if run_state != null and board != null:
		run_state.capture_board_snapshot(board, _get_hero_target())

	var was_boss := false
	var completed_type := WaveSpawner.WaveType.BASIC
	if combat_controller != null and combat_controller.wave_spawner != null:
		completed_type = combat_controller.wave_spawner.current_wave_type
		was_boss = completed_type == WaveSpawner.WaveType.BOSS or completed_type == WaveSpawner.WaveType.FINAL_BOSS

	var completed_kind := TrailController.ColumnKind.BOSS_AMBUSH if was_boss else TrailController.ColumnKind.COMBAT

	var next_kind: int = TrailController.ColumnKind.COMBAT
	if _tutorial_run_active:
		# Tutorial waves are a scripted sequence. Keep the trail display in sync without
		# rolling a random event beat that could interrupt the next lesson.
		if run_state != null and not was_boss:
			run_state.trail_step += 1
			run_state.actions_remaining = maxi(0, run_state.actions_remaining - 1)
			run_state.active_column_kind = TrailController.ColumnKind.COMBAT
		if trail_controller != null:
			trail_controller.trail_updated.emit(trail_controller.get_state_summary())
	elif trail_controller != null:
		next_kind = trail_controller.advance_after_beat(was_boss)

	var held_step := maxi(1, run_state.trail_step) if run_state != null else completed_wave

	_pending_trail_kind = -1 if _tutorial_run_active else next_kind
	_pending_wave_hint = held_step
	_pending_button_label = "Start Wave" if _tutorial_run_active else _label_for_trail_kind(next_kind)
	_awaiting_wave_continue = true
	_set_trail_hold_reveal(true, held_step, completed_kind)
	_set_post_wave_buttons_locked(true)
	_wave_start_token += 1
	var wave_clear_token := _wave_start_token
	var clear_hud := get_hud()
	var clear_tween: Tween
	if clear_hud != null:
		clear_hud.set_start_wave_enabled(false, "Wave Cleared")
		clear_tween = clear_hud.show_arena_announcement("Wave %d Victory!" % completed_wave, 0.65)
	if clear_tween != null:
		await clear_tween.finished
	if wave_clear_token != _wave_start_token or board == null or board.game_over:
		return
	if _open_battle_reward_draft(completed_wave, completed_type, func() -> void:
		if wave_clear_token == _wave_start_token and board != null and not board.game_over:
			_show_wave_recap(completed_wave, held_step)
			if _tutorial_run_active and _tutorial_mode != null:
				_tutorial_mode.on_wave_cleared(was_boss)
	):
		return
	_show_wave_recap(completed_wave, held_step)
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_wave_cleared(was_boss)

func _on_final_boss_defeated(completed_wave: int) -> void:
	_awaiting_wave_continue = false
	_set_trail_hold_reveal(false, -1, -1)
	_set_post_wave_buttons_locked(false)
	if trail_controller != null:
		var final_step := trail_controller.get_final_boss_step()
		run_state.trail_step = maxi(run_state.trail_step, final_step)
		trail_controller.record_completed_beat(TrailController.ColumnKind.BOSS_AMBUSH, "final boss", run_state.trail_step)
	if run_state != null and board != null:
		run_state.capture_board_snapshot(board, _get_hero_target())
	var display_step := run_state.trail_step if run_state != null else completed_wave
	run_state.set_phase("Victory", display_step)
	if board != null:
		board.game_over = true
	if combat_controller != null:
		combat_controller.stop_combat(true)
		combat_controller.freeze_game_state()
	_clear_projectiles()
	if victory_layer != null:
		victory_layer.visible = false
	var victory_hud := get_hud()
	var victory_tween: Tween
	if victory_hud != null:
		victory_tween = victory_hud.show_arena_announcement("Victory!", 0.9)
	_sync_hud_status("Victory!", false, "Run Complete", display_step)
	if victory_tween != null:
		await victory_tween.finished
	if board == null or not board.game_over or run_state == null or run_state.phase != "Victory":
		return
	var final_type := combat_controller.wave_spawner.current_wave_type if combat_controller != null and combat_controller.wave_spawner != null else WaveSpawner.WaveType.FINAL_BOSS
	if _open_battle_reward_draft(completed_wave, final_type, func() -> void:
		if board != null and board.game_over and run_state != null and run_state.phase == "Victory" and victory_layer != null:
			victory_layer.visible = true
	):
		return
	if victory_layer != null:
		victory_layer.visible = true

func _open_battle_reward_draft(completed_wave: int, wave_type: int, on_closed: Callable) -> bool:
	var reward_controller := reward_window as RewardController
	var drop_controller: DropController = combat_controller.drop_controller if combat_controller != null else null
	if reward_controller == null or drop_controller == null:
		return false
	if board != null:
		board.normalize_tower_inventory()

	if drop_controller.ingredient_drop_table == null:
		drop_controller.ingredient_drop_table = load("res://cooking/ingredients/base_ingredient_drop_table.tres") as IngredientDropTable
	if drop_controller.tower_drop_table == null:
		drop_controller.tower_drop_table = load("res://combat/units/towers/base_tower_drop_table.tres") as TowerDropTable
	if drop_controller.apparatus_drop_table == null:
		drop_controller.apparatus_drop_table = load("res://cooking/apparatus/base_app_drop_table.tres") as ApparatusDropTable

	var tier := Enemy.EnemyTier.NORMAL
	var wave_label := "Wave"
	match wave_type:
		WaveSpawner.WaveType.CAMP:
			wave_label = "Camp Wave"
		WaveSpawner.WaveType.ELITE:
			tier = Enemy.EnemyTier.ELITE
			wave_label = "Elite Wave"
		WaveSpawner.WaveType.BOSS:
			tier = Enemy.EnemyTier.BOSS
			wave_label = "Boss Wave"
		WaveSpawner.WaveType.FINAL_BOSS:
			tier = Enemy.EnemyTier.BOSS
			wave_label = "Final Boss"

	var tower_inventory_full := board != null and board.tower_inventory.size() >= Board.MAX_TOWER_INVENTORY
	var entries := drop_controller.build_draft_pool(reward_controller.draft_count, tier, [], true)
	if tower_inventory_full:
		var available_entries: Array[Dictionary] = []
		for entry in entries:
			if str(entry.get("kind", "")) != "tower":
				available_entries.append(entry)
		entries = available_entries
	if entries.is_empty() and drop_controller.tower_drop_table != null:
		if not tower_inventory_full:
			var fallback_rng := RandomNumberGenerator.new()
			fallback_rng.randomize()
			var fallback_tower := drop_controller.tower_drop_table.roll_drop(fallback_rng, tier)
			if fallback_tower != null and (board == null or not board.has_tower_type(fallback_tower)):
				entries.append({
					"kind": "tower",
					"tier": "boss" if tier == Enemy.EnemyTier.BOSS else ("elite" if tier == Enemy.EnemyTier.ELITE else "normal"),
					"payload": fallback_tower,
					"label": fallback_tower.display_name,
					"icon": fallback_tower.icon,
				})
	if entries.is_empty() and drop_controller.ingredient_drop_table != null and drop_controller.ingredient_drop_table.catalog != null:
		var ingredient_rarity := IngredientData.Rarity.COMMON
		if tier == Enemy.EnemyTier.ELITE:
			ingredient_rarity = IngredientData.Rarity.RARE
		elif tier == Enemy.EnemyTier.BOSS:
			ingredient_rarity = IngredientData.Rarity.SOUL
		var fallback_ingredients := drop_controller.ingredient_drop_table.catalog.get_by_rarity(ingredient_rarity)
		if fallback_ingredients.is_empty():
			fallback_ingredients = drop_controller.ingredient_drop_table.catalog.get_by_rarity(IngredientData.Rarity.COMMON)
		for ingredient in fallback_ingredients:
			if ingredient == null or not ingredient.can_drop_from_enemies:
				continue
			if ingredient.hero_id != &"" and ingredient.hero_id != _get_hero_id():
				continue
			entries.append({
				"kind": "ingredient",
				"tier": "boss" if tier == Enemy.EnemyTier.BOSS else ("elite" if tier == Enemy.EnemyTier.ELITE else "normal"),
				"payload": ingredient,
				"count": 1,
				"label": ingredient.display_name,
				"icon": ingredient.icon,
			})
			break
	if entries.is_empty():
		return false

	if _kitchen_mode_active:
		var reward_parent := reward_controller.get_parent()
		if reward_parent != get_tree().root:
			if reward_parent != null:
				reward_parent.remove_child(reward_controller)
			get_tree().root.add_child(reward_controller)
	var effective_on_closed := on_closed
	if _kitchen_mode_active:
		effective_on_closed = func() -> void:
			if is_instance_valid(reward_controller) and reward_controller.get_parent() == get_tree().root:
				get_tree().root.remove_child(reward_controller)
				add_child(reward_controller)
			if on_closed.is_valid():
				on_closed.call()
	reward_controller.set_option_context({"in_run": true, "inventory_full": tower_inventory_full})
	reward_controller.open_drop_draft(
		"%s Reward (Wave %d)" % [wave_label, completed_wave],
		entries,
		func(entry: Dictionary) -> void: drop_controller.apply_draft_entry(entry),
		effective_on_closed,
		false
	)
	return true

func _on_combat_defeat_triggered() -> void:
	_awaiting_wave_continue = false
	_set_trail_hold_reveal(false, -1, -1)
	_set_post_wave_buttons_locked(false)
	run_state.set_phase("Defeat")
	_sync_hud_status(run_state.phase, false, "Start Wave", _get_trail_display_step())

func _event_announcement_text() -> String:
	var event_name := "Event"
	if events_controller != null and events_controller.active_cycle != null:
		var cycle_name := events_controller.active_cycle.display_name.strip_edges()
		if cycle_name != "":
			event_name = cycle_name
	return "Event: %s" % event_name

func _on_event_started(completed_wave: int) -> void:
	if run_state != null:
		run_state.phase = "Event"
	var display_step := 0 if (run_state != null and run_state.trail_step == 0 and run_state.trail_history.is_empty()) else _get_trail_display_step()
	_sync_hud_status("Event", false, "In Event", display_step if completed_wave <= 0 else display_step)
	call_deferred("_sync_dialogue_stage_to_arena")

func _on_event_completed(next_wave: int) -> void:
	if run_state != null and board != null:
		run_state.capture_board_snapshot(board, _get_hero_target())

	var next_kind: int = TrailController.ColumnKind.COMBAT
	if trail_controller != null:
		var recorded_kind := TrailController.ColumnKind.EVENT
		if run_state != null and int(run_state.active_column_kind) in [
			TrailController.ColumnKind.EVENT,
			TrailController.ColumnKind.REWARD,
			TrailController.ColumnKind.REST,
		]:
			recorded_kind = int(run_state.active_column_kind)
		if trail_controller.has_method("advance_after_event"):
			next_kind = int(trail_controller.call("advance_after_event", recorded_kind))
		else:
			run_state.trail_step += 1
			trail_controller.record_completed_beat(recorded_kind)
			next_kind = int(trail_controller.call("consume_event_beat", next_kind))

	var spawner: WaveSpawner = combat_controller.wave_spawner if combat_controller != null else null
	var label := _label_for_trail_kind(next_kind)
	if trail_controller != null and trail_controller.has_method("prepare_wave_spawner"):
		label = str(trail_controller.call("prepare_wave_spawner", spawner, next_kind))

	var display_step := _get_trail_display_step()
	run_state.wave = display_step
	_pending_trail_kind = next_kind
	_pending_wave_hint = maxi(0, next_wave - 1)
	_pending_button_label = label
	_enter_prep_phase(display_step, label)

func _on_trail_ambush_triggered(boss_index: int) -> void:
	var is_final := (
		trail_controller != null
		and trail_controller.has_method("is_final_boss_encounter_next")
		and bool(trail_controller.call("is_final_boss_encounter_next"))
	)
	var phase_msg := "Final Boss Incoming" if is_final else ("Boss Ambush #%d Incoming" % boss_index)
	var btn_label := "Start Final Boss" if is_final else "Start Boss Ambush"
	_pending_button_label = btn_label
	_sync_hud_status(phase_msg, true, btn_label, _get_trail_display_step())

func _on_trail_cycle_completed(bosses_defeated: int) -> void:
	if trail_controller != null and trail_controller.is_final_boss_ready():
		var spawner: WaveSpawner = combat_controller.wave_spawner if combat_controller != null else null
		var label := "Start Final Boss"
		if trail_controller.has_method("prepare_wave_spawner"):
			label = str(trail_controller.call("prepare_wave_spawner", spawner, TrailController.ColumnKind.COMBAT))
		_pending_button_label = label
		_sync_hud_status("Final Boss Ready (%d/2)" % bosses_defeated, true, label, _get_trail_display_step())

func _on_tower_draft_awarded(data: TowerData) -> void:
	if board != null and board.has_signal(&"tower_inventory_changed"):
		board.tower_inventory_changed.emit(board.tower_inventory)
	if setup_controller != null:
		setup_controller.refresh_tower_inventory()
	elif tower_inventory_window != null and tower_inventory_window.has_method("refresh"):
		tower_inventory_window.call("refresh")
	if data != null:
		var tower_name := data.display_name if ("display_name" in data and data.display_name != "") else data.resource_name
		var state := _resolve_prep_button_state()
		_sync_hud_status(
			"%s — Drafted %s" % [run_state.phase, tower_name],
			bool(state["enabled"]),
			String(state["label"]),
			_get_trail_display_step()
		)

func _on_setup_passive_toggled(_slot: int, skill: SkillData, enabled: bool) -> void:
	var hero := _get_hero_target()
	if hero != null and hero.has_method("on_passive_toggled"):
		hero.call("on_passive_toggled", skill, enabled)
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_passive_toggled(skill, enabled)

func _on_tutorial_active_skill_cast(slot: int, skill: SkillData, target_cell: Vector2i) -> void:
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_active_skill_cast(slot, skill, target_cell)

func _on_tutorial_recipe_selected(dish: DishData) -> void:
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_recipe_selected(dish)

func _on_tutorial_apparatus_selected(apparatus_id: StringName) -> void:
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_apparatus_selected(apparatus_id)

func _on_tutorial_cooking_window_closed() -> void:
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_cooking_window_changed(false)

func _on_tutorial_tower_selected(tower: TowerData) -> void:
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_tower_selected(tower)

func _get_hero_target() -> Node:
	for grp in [&"hero", &"heroes"]:
		for node in get_tree().get_nodes_in_group(grp):
			if is_instance_valid(node) and not node.is_queued_for_deletion():
				return node
	for node in get_tree().get_nodes_in_group(&"units"):
		if is_instance_valid(node) and not node.is_queued_for_deletion() and "is_hero" in node and bool(node.get("is_hero")):
			return node
	return null

func _is_prep_wave_button_allowed() -> bool:
	if board != null and board.game_over:
		return false
	if board != null and board.phase == Board.Phase.COMBAT:
		return false
	if run_state == null:
		return true
	return run_state.phase == "Prep" or run_state.phase == "Setup"

func _wave_button_label_for_state() -> String:
	if run_state == null:
		return "Start Wave"
	match run_state.phase:
		"Combat":
			return "In Wave"
		"Event":
			return "In Event"
		"Victory":
			return "Run Complete"
		_:
			return _pending_button_label

func _resolve_prep_button_state() -> Dictionary:
	if _awaiting_wave_continue:
		return {
			"enabled": board == null or not board.game_over,
			"label": "Continue",
		}
	return {
		"enabled": _is_prep_wave_button_allowed(),
		"label": _wave_button_label_for_state(),
	}

func _on_cooking_notify(message: String) -> void:
	var state := _resolve_prep_button_state()
	_sync_hud_status(
		"%s — %s" % [run_state.phase, message],
		bool(state["enabled"]),
		String(state["label"]),
		_get_trail_display_step()
	)

func _on_recipe_unlocked(dish: DishData, is_recap: bool = false, recap_text: String = "") -> void:
	if dish == null and not is_recap:
		return
	if _recipe_unlock_layer == null or not is_instance_valid(_recipe_unlock_layer):
		_recipe_unlock_layer = CanvasLayer.new()
		_recipe_unlock_layer.name = "RecipeUnlockLayer"
		_recipe_unlock_layer.layer = 70
		add_child(_recipe_unlock_layer)

	if _recipe_unlock_panel == null or not is_instance_valid(_recipe_unlock_panel):
		var backdrop := Control.new()
		backdrop.name = "RecipeUnlockBackdrop"
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
		_recipe_unlock_layer.add_child(backdrop)
		_recipe_unlock_panel = PanelContainer.new()
		_recipe_unlock_panel.name = "RecipeUnlockPanel"
		_recipe_unlock_panel.custom_minimum_size = Vector2(430, 0)
		_recipe_unlock_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		var panel_style := StyleBoxFlat.new()
		panel_style.bg_color = Color(0.025, 0.045, 0.075, 1.0)
		panel_style.border_width_left = 2
		panel_style.border_width_top = 2
		panel_style.border_width_right = 2
		panel_style.border_width_bottom = 2
		panel_style.border_color = Color(0.82, 0.94, 1.0, 1.0)
		panel_style.shadow_color = Color(0.85, 0.95, 1.0, 0.0)
		panel_style.shadow_size = 18
		panel_style.corner_radius_top_left = 12
		panel_style.corner_radius_top_right = 12
		panel_style.corner_radius_bottom_right = 12
		panel_style.corner_radius_bottom_left = 12
		panel_style.content_margin_left = 12
		panel_style.content_margin_top = 10
		panel_style.content_margin_right = 12
		panel_style.content_margin_bottom = 10
		_recipe_unlock_panel.add_theme_stylebox_override("panel", panel_style)
		var panel_glow_tween := create_tween().bind_node(_recipe_unlock_panel).set_loops()
		panel_glow_tween.tween_property(panel_style, "shadow_color", Color(0.85, 0.95, 1.0, 0.95), 0.8)
		panel_glow_tween.tween_property(panel_style, "shadow_color", Color(0.85, 0.95, 1.0, 0.15), 0.8)
		_recipe_unlock_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		_recipe_unlock_panel.position = Vector2(-215, -120)
		backdrop.add_child(_recipe_unlock_panel)
		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 18)
		margin.add_theme_constant_override("margin_top", 14)
		margin.add_theme_constant_override("margin_right", 18)
		margin.add_theme_constant_override("margin_bottom", 14)
		_recipe_unlock_panel.add_child(margin)
		var content := VBoxContainer.new()
		content.add_theme_constant_override("separation", 10)
		margin.add_child(content)
		var heading_row := HBoxContainer.new()
		content.add_child(heading_row)
		var heading := Label.new()
		heading.text = "Wave Recap" if is_recap else "New Dishes Unlocked"
		heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		heading.add_theme_font_size_override("font_size", 22)
		heading_row.add_child(heading)
		var close_button := Button.new()
		close_button.text = "Close"
		close_button.pressed.connect(_close_recipe_unlock_panel)
		heading_row.add_child(close_button)
		_recipe_unlock_rows = VBoxContainer.new()
		_recipe_unlock_rows.add_theme_constant_override("separation", 6)
		content.add_child(_recipe_unlock_rows)
		var cook_button := Button.new()
		cook_button.name = "GoToCookButton"
		cook_button.text = "Continue" if is_recap else "Go to Cook"
		cook_button.custom_minimum_size = Vector2(0, 42)
		var cook_style := StyleBoxFlat.new()
		cook_style.bg_color = Color(0.07, 0.11, 0.15, 1.0)
		cook_style.border_width_left = 2
		cook_style.border_width_top = 2
		cook_style.border_width_right = 2
		cook_style.border_width_bottom = 2
		cook_style.border_color = Color.WHITE
		cook_style.corner_radius_top_left = 8
		cook_style.corner_radius_top_right = 8
		cook_style.corner_radius_bottom_right = 8
		cook_style.corner_radius_bottom_left = 8
		cook_style.content_margin_left = 16
		cook_style.content_margin_top = 8
		cook_style.content_margin_right = 16
		cook_style.content_margin_bottom = 8
		cook_button.add_theme_stylebox_override("normal", cook_style)
		cook_button.add_theme_stylebox_override("hover", cook_style)
		cook_button.add_theme_stylebox_override("pressed", cook_style)
		cook_button.add_theme_stylebox_override("focus", cook_style)
		if is_recap:
			cook_button.pressed.connect(_on_wave_recap_continue)
		else:
			cook_button.pressed.connect(_on_recipe_unlock_go_to_cook)
		content.add_child(cook_button)
	_recipe_unlock_layer.visible = true
	if is_recap:
		_continue_after_recap_close = true
		var recap_line := Label.new()
		recap_line.text = recap_text
		recap_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_recipe_unlock_rows.add_child(recap_line)
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(56, 56)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = dish.icon
	icon.tooltip_text = dish.get_tooltip_text()
	TooltipHoverFeedback.attach(icon)
	row.add_child(icon)
	var name_label := Label.new()
	name_label.text = dish.display_name if dish.display_name != "" else "Dish"
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.tooltip_text = dish.get_tooltip_text()
	TooltipHoverFeedback.attach(name_label)
	row.add_child(name_label)
	_recipe_unlock_rows.add_child(row)

func _show_startup_recipe_announcement() -> void:
	if cooking_controller == null:
		return
	var pure_water_recipe := cooking_controller.find_recipe_by_id("pure_water_recipe")
	if pure_water_recipe != null:
		_on_recipe_unlocked(pure_water_recipe)

func _show_wave_recap(completed_wave: int, _held_step: int) -> void:
	_close_recipe_unlock_panel()
	_continue_after_recap_close = true
	var recap_lines := PackedStringArray([
		"Wave %d cleared." % completed_wave,
		"Next: %s" % _pending_button_label,
	])
	_on_recipe_unlocked(null, true, "\n".join(recap_lines))
	if _recipe_unlock_rows == null:
		return
	var drops_heading := Label.new()
	drops_heading.text = "Ingredient Drops"
	drops_heading.add_theme_font_size_override("font_size", 16)
	_recipe_unlock_rows.add_child(drops_heading)
	if _wave_ingredient_drops.is_empty():
		var none_label := Label.new()
		none_label.text = "None"
		_recipe_unlock_rows.add_child(none_label)
		return
	var drops_row := HFlowContainer.new()
	drops_row.add_theme_constant_override("h_separation", 8)
	drops_row.add_theme_constant_override("v_separation", 8)
	_recipe_unlock_rows.add_child(drops_row)
	for raw_ingredient in _wave_ingredient_drops.keys():
		var ingredient := raw_ingredient as IngredientData
		if ingredient == null:
			continue
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 5)
		var ingredient_tip := _ingredient_drop_tooltip(ingredient)
		item.tooltip_text = ingredient_tip
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(42, 42)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = ingredient.icon
		icon.tooltip_text = ingredient_tip
		item.add_child(icon)
		var count_label := Label.new()
		count_label.text = "x%d" % int(_wave_ingredient_drops[ingredient])
		count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		item.add_child(count_label)
		TooltipHoverFeedback.attach(item)
		TooltipHoverFeedback.attach(icon)
		drops_row.add_child(item)

func _ingredient_drop_tooltip(ingredient: IngredientData) -> String:
	if ingredient == null:
		return ""
	var ingredient_name := ingredient.display_name if ingredient.display_name.strip_edges() != "" else String(ingredient.id)
	return ingredient_name if ingredient.description.strip_edges() == "" else "%s\n%s" % [ingredient_name, ingredient.description]

func _close_recipe_unlock_panel() -> void:
	var should_continue := _continue_after_recap_close
	if _recipe_unlock_layer != null and is_instance_valid(_recipe_unlock_layer):
		_recipe_unlock_layer.queue_free()
	_recipe_unlock_layer = null
	_recipe_unlock_panel = null
	_recipe_unlock_rows = null
	_continue_after_recap_close = false
	if should_continue:
		_on_start_wave_pressed()

func _on_recipe_unlock_go_to_cook() -> void:
	_continue_after_recap_close = false
	_close_recipe_unlock_panel()
	_on_cook_pressed()

func _on_wave_recap_continue() -> void:
	_close_recipe_unlock_panel()

func _on_controller_feed_mode_changed(active: bool, dish: DishData) -> void:
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_feed_mode_changed(active, dish)
	if active and dish != null:
		_sync_hud_status("Select target for %s" % dish.display_name, false, "In Wave", _get_trail_display_step())
	else:
		var state := _resolve_prep_button_state()
		_sync_hud_status(run_state.phase, bool(state["enabled"]), String(state["label"]), _get_trail_display_step())

func _on_dish_fed(dish: DishData, target: Node) -> void:
	if dish != null and dish.is_skill_upgrade_dish() and target is Hero:
		if target.has_method("has_dish_upgrade") and bool(target.call("has_dish_upgrade", dish)) and cooking_controller != null:
			cooking_controller.unlock_recipe(dish, false, target)
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_dish_fed(dish, target)
	var state := _resolve_prep_button_state()
	_sync_hud_status(run_state.phase, bool(state["enabled"]), String(state["label"]), _get_trail_display_step())

func _on_board_hero_moved(_player_id: int, cell: Vector2i, _world_pos: Vector2) -> void:
	var hero := _get_hero_target()
	if hero != null and is_instance_valid(hero):
		hero.set_meta(&"lane_row", cell.y)

func _on_board_tower_adjusted(_player_id: int, _row: int, action: StringName) -> void:
	if _tutorial_run_active and _tutorial_mode != null:
		_tutorial_mode.on_tower_placed(action)

func _on_board_tower_inventory_changed(_inventory: Array[TowerData]) -> void:
	if cooking_window != null and cooking_window.visible:
		cooking_window.refresh()

func _on_crystal_destroyed() -> void:
	if combat_controller != null:
		combat_controller.on_crystal_destroyed(run_state.run_id)
		return
	run_state.latch_defeat(run_state.run_id)
	if board != null:
		board.game_over = true
	_sync_hud_status(run_state.phase, false, "Start Wave", _get_trail_display_step())

func _on_stage_choice_selected(_option: Variant, _index: int) -> void:
	pass

func _on_stage_inline_reward_selected(_reward: Variant, _index: int) -> void:
	pass

func _on_stage_proceed_pressed() -> void:
	pass

func _on_stage_closed() -> void:
	run_state.active_choice_context = ""
	run_state.pending_reward_draft = false
