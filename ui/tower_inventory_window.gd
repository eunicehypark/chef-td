class_name TowerInventoryWindow
extends CanvasLayer

signal closed
signal place_requested(tower: TowerData)

const SLOT_ICON_SIZE := Vector2(44, 44)
const REVIVAL_POTION: DishData = preload("res://cooking/dishes/revival_potion.tres")

@export var close_button: Button
@export var tower_row: HBoxContainer
@export var place_button: Button
@export var count_label: Label
@export var tooltip_panel: PanelContainer
@export var tooltip_label: Label

var _board: Board
var _max_inventory: int = 5
var _selected_tower: TowerData
var _cooking_controller: CookingController

func setup(board: Board, max_inventory: int = 5, cooking_controller: CookingController = null) -> void:
	_board = board
	_max_inventory = max_inventory
	_cooking_controller = cooking_controller
	visible = false

	if close_button != null and not close_button.pressed.is_connected(close_window):
		close_button.pressed.connect(close_window)
	if place_button != null:
		place_button.visible = false
	if _board != null and not _board.tower_inventory_changed.is_connected(_on_inventory_changed):
		_board.tower_inventory_changed.connect(_on_inventory_changed)
	if _cooking_controller != null and not _cooking_controller.dishes_changed.is_connected(_on_dishes_changed):
		_cooking_controller.dishes_changed.connect(_on_dishes_changed)

	if _board != null:
		_board.normalize_tower_inventory()
	refresh()

func open_window() -> void:
	if _board != null:
		_board.normalize_tower_inventory()
	visible = true
	_hide_tooltip()
	refresh()

func close_window() -> void:
	visible = false
	_hide_tooltip()
	closed.emit()

func refresh() -> void:
	if tower_row == null or _board == null:
		return
	for c in tower_row.get_children():
		tower_row.remove_child(c)
		c.queue_free()

	var inv: Array[TowerData] = _board.tower_inventory
	if count_label != null:
		count_label.text = "Towers: %d / %d" % [inv.size(), _max_inventory]

	if _selected_tower != null and not inv.has(_selected_tower):
		_selected_tower = null

	for slot_index in range(_max_inventory):
		if slot_index < inv.size() and inv[slot_index] != null:
			tower_row.add_child(_build_tower_slot(inv[slot_index]))
		else:
			tower_row.add_child(_build_empty_tower_slot())

func _build_empty_tower_slot() -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(92, 82)
	btn.disabled = true
	btn.text = "EMPTY"
	btn.modulate = Color(0.55, 0.58, 0.62, 0.65)
	return btn

func _build_tower_slot(tower: TowerData) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(92, 82)
	btn.toggle_mode = true
	btn.button_pressed = (tower == _selected_tower)
	btn.modulate = Color(0.46, 0.48, 0.52, 1.0) if tower.is_dead else Color.WHITE

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 4
	box.offset_right = -4
	box.offset_top = 4
	box.offset_bottom = -4
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	btn.add_child(box)

	if "icon" in tower and tower.icon != null:
		var icon_rect := TextureRect.new()
		icon_rect.texture = tower.icon
		icon_rect.custom_minimum_size = SLOT_ICON_SIZE
		icon_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(icon_rect)

	var label := Label.new()
	var label_text := tower.display_name if ("display_name" in tower and tower.display_name != "") else tower.resource_name
	label.text = label_text if label_text != "" else "Tower"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(label)
	if tower.is_dead:
		var revive_button := Button.new()
		revive_button.name = "ReviveTowerButton"
		revive_button.custom_minimum_size = Vector2(30, 30)
		revive_button.anchor_left = 1.0
		revive_button.anchor_right = 1.0
		revive_button.anchor_top = 1.0
		revive_button.anchor_bottom = 1.0
		revive_button.offset_left = -34.0
		revive_button.offset_right = -2.0
		revive_button.offset_top = -34.0
		revive_button.offset_bottom = -2.0
		revive_button.icon = REVIVAL_POTION.icon
		revive_button.expand_icon = true
		revive_button.tooltip_text = "Use Revival Potion to revive this tower."
		revive_button.visible = _has_revival_potion()
		revive_button.disabled = not revive_button.visible
		revive_button.modulate = Color.WHITE
		revive_button.pressed.connect(_on_revive_pressed.bind(tower))
		btn.add_child(revive_button)

	btn.pressed.connect(func() -> void:
		if tower.is_dead:
			return
		_selected_tower = tower
		close_window()
		place_requested.emit(tower)
	)
	btn.mouse_entered.connect(func() -> void:
		_show_tooltip(_format_tower_tooltip(tower), btn.global_position)
	)
	TooltipHoverFeedback.attach(btn, _format_tower_tooltip(tower))
	btn.mouse_exited.connect(_hide_tooltip)
	return btn

func _on_inventory_changed(_inventory: Array[TowerData]) -> void:
	refresh()

func _on_dishes_changed(_dishes: Array[DishData]) -> void:
	refresh()

func _has_revival_potion() -> bool:
	return _cooking_controller != null and _cooking_controller.get_prepared_dish_count_by_id(StringName(REVIVAL_POTION.uid)) > 0

func _on_revive_pressed(tower: TowerData) -> void:
	if tower == null or not tower.is_dead or not _has_revival_potion() or _board == null:
		return
	if not _board.has_tower_instance(tower.instance_id):
		return
	if _cooking_controller.consume_prepared_dish_by_id(StringName(REVIVAL_POTION.uid)):
		_board.revive_tower(tower.instance_id)

func _format_tower_tooltip(tower: TowerData) -> String:
	var title := tower.display_name if "display_name" in tower and tower.display_name != "" else "Tower"
	if tower.has_method("get_tooltip_text"):
		return str(tower.call("get_tooltip_text"))
	return title

func _show_tooltip(text: String, anchor_global: Vector2) -> void:
	if tooltip_panel == null or tooltip_label == null:
		return
	tooltip_label.text = text
	tooltip_panel.visible = true

	var vp_size := get_viewport().get_visible_rect().size
	var pos := anchor_global + Vector2(12, -56)
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp_size.x - tooltip_panel.size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vp_size.y - tooltip_panel.size.y - 8.0))
	tooltip_panel.global_position = pos

func _hide_tooltip() -> void:
	if tooltip_panel != null:
		tooltip_panel.visible = false
