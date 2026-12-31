class_name FeedInventoryWindow
extends CanvasLayer

const FOOD_ICON_SIZE := Vector2(44.0, 44.0)

@export var close_button: Button
@export var food_list: HBoxContainer
@export var count_label: Label

var _controller: CookingController

func _ready() -> void:
	visible = false
	if close_button != null and not close_button.pressed.is_connected(close_window):
		close_button.pressed.connect(close_window)

func setup(controller: CookingController) -> void:
	if _controller != null and _controller.dishes_changed.is_connected(_on_dishes_changed):
		_controller.dishes_changed.disconnect(_on_dishes_changed)
	_controller = controller
	visible = false
	if _controller != null and not _controller.dishes_changed.is_connected(_on_dishes_changed):
		_controller.dishes_changed.connect(_on_dishes_changed)
	refresh()

func open_window() -> void:
	visible = true
	refresh()

func close_window() -> void:
	visible = false

func refresh() -> void:
	if food_list == null:
		return
	for child in food_list.get_children():
		food_list.remove_child(child)
		child.queue_free()

	var counts: Dictionary = {}
	var dishes_by_key: Dictionary = {}
	if _controller != null:
		for dish in _controller.prepared_dishes:
			if dish != null:
				var key := _dish_identity(dish)
				counts[key] = int(counts.get(key, 0)) + 1
				dishes_by_key[key] = dish

	if count_label != null:
		if _controller != null:
			count_label.text = "Prepared foods: %d" % _controller.prepared_dishes.size()
		else:
			count_label.text = "Prepared foods: 0"

	if counts.is_empty():
		_add_empty_label("No prepared food yet. Cook a dish first.")
		return

	var dishes: Array[DishData] = []
	for raw_dish in dishes_by_key.values():
		var dish := raw_dish as DishData
		if dish != null:
			dishes.append(dish)
	dishes.sort_custom(func(a: DishData, b: DishData) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0
	)

	for dish in dishes:
		food_list.add_child(_build_food_button(dish, int(counts[_dish_identity(dish)])))

func _dish_identity(dish: DishData) -> String:
	if dish.uid != "":
		return dish.uid
	if dish.resource_path != "":
		return dish.resource_path
	return dish.display_name

func _build_food_button(dish: DishData, count: int) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(116.0, 88.0)
	button.disabled = dish.upgrade_skill_id != &"" or (
		dish.application_scope == DishData.ApplicationScope.RUN
		and (_controller == null or not _controller.can_apply_prepared_dish_to_run(dish))
	)
	button.tooltip_text = _food_tooltip(dish)
	TooltipHoverFeedback.attach(button)

	var row := VBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 4.0
	row.offset_right = -4.0
	row.offset_top = 4.0
	row.offset_bottom = -4.0
	row.add_theme_constant_override("separation", 2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)

	var icon := TextureRect.new()
	icon.texture = dish.icon
	icon.custom_minimum_size = FOOD_ICON_SIZE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)

	var name_label := Label.new()
	name_label.text = dish.display_name
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)

	var action_label := Label.new()
	if dish.upgrade_skill_id != &"":
		action_label.text = "Skill button"
	elif dish.application_scope == DishData.ApplicationScope.RUN:
		action_label.text = "APPLY TO RUN"
	else:
		action_label.text = dish.get_feed_target_hint()
	action_label.add_theme_font_size_override("font_size", 10)
	action_label.add_theme_color_override("font_color", Color(0.68, 0.83, 0.84))
	action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	action_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(action_label)

	var count_badge := Label.new()
	count_badge.text = "x%d" % count
	count_badge.add_theme_font_size_override("font_size", 12)
	count_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(count_badge)

	button.pressed.connect(_on_food_pressed.bind(dish))
	return button

func _on_food_pressed(dish: DishData) -> void:
	if _controller == null or dish == null:
		return
	if dish.application_scope == DishData.ApplicationScope.RUN:
		_controller.apply_prepared_dish_to_run(dish)
		refresh()
		return
	_controller.begin_feed_selection(dish)

func _on_dishes_changed(_dishes: Array[DishData]) -> void:
	if visible:
		refresh()

func _add_empty_label(message: String) -> void:
	var label := Label.new()
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(300.0, 90.0)
	food_list.add_child(label)

func _food_tooltip(dish: DishData) -> String:
	if dish.upgrade_skill_id != &"":
		return "Use the skill bar to apply this food to its hero skill."
	if dish.application_scope == DishData.ApplicationScope.RUN:
		return "Apply %s to the run." % dish.display_name
	return "Choose a valid ally to receive %s." % dish.display_name

