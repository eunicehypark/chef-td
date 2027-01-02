extends CanvasLayer

signal closed

const VIAL: CookingApparatusData = preload("res://cooking/apparatus/vial.tres")
const PURE_WATER: IngredientData = preload("res://cooking/ingredients/common/pure_water.tres")
const TWICE_PURIFIED_WATER: IngredientData = preload("res://cooking/ingredients/common/twice_purified_water.tres")
const PURIFICATION_MINIGAME: PackedScene = preload("res://kitchen/minigames/purifying_minigame.tscn")
const FLASK_STAND_SCRIPT: Script = preload("res://kitchen/flask_stand_art.gd")

var _main_game: Node
var _minigame_controller: KitchenMinigameController
var _vials_loaded: int = 0
var _vials_consumed: bool = false
var _status_label: Label
var _stand_button: Button
var _stand_button_text: Label
var _recipe_inventory_label: Label
var _ingredients_panel: VBoxContainer
var _recipes_panel: VBoxContainer
var _recipe_buttons: Array[Button] = []
var _selected_recipe: DishData
var _consumed_ingredients: Dictionary = {}

func open(main_game: Node, minigame_controller: KitchenMinigameController) -> void:
	_main_game = main_game
	_minigame_controller = minigame_controller
	layer = 70
	_build_ui()
	if not _minigame_controller.minigame_completed.is_connected(_on_minigame_completed):
		_minigame_controller.minigame_completed.connect(_on_minigame_completed)
	if not _minigame_controller.minigame_cancelled.is_connected(_on_minigame_cancelled):
		_minigame_controller.minigame_cancelled.connect(_on_minigame_cancelled)
	var state := _get_run_state()
	if state != null and state.ingredient_pouch != null:
		if not state.ingredient_pouch.changed.is_connected(_on_ingredient_inventory_changed):
			state.ingredient_pouch.changed.connect(_on_ingredient_inventory_changed)
	_refresh_stand_button()
	_refresh_recipe_inventory()
	_select_initial_recipe()

func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.015, 0.025, 0.035, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-555, -310)
	panel.custom_minimum_size = Vector2(1110, 620)
	backdrop.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_%s" % side, 18)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 16)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)

	var heading_row := HBoxContainer.new()
	content.add_child(heading_row)
	var heading := Label.new()
	heading.text = "PURIFYING STATION"
	heading.add_theme_font_size_override("font_size", 24)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_row.add_child(heading)
	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(close_window)
	heading_row.add_child(close_button)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 12)
	content.add_child(columns)
	columns.add_child(_build_recipe_panel())
	columns.add_child(_build_stand_panel())
	columns.add_child(_build_ingredient_panel())

	_status_label = Label.new()
	_status_label.text = "Select a purification recipe, then load a vial."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_status_label)

func _build_recipe_panel() -> Control:
	var panel := _side_panel("RECIPES REQUIRING THIS STEP")
	panel.custom_minimum_size.x = 260
	_recipes_panel = VBoxContainer.new()
	_recipes_panel.add_theme_constant_override("separation", 6)
	(panel.get_child(0) as VBoxContainer).add_child(_recipes_panel)
	_recipe_inventory_label = Label.new()
	_recipe_inventory_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	(panel.get_child(0) as VBoxContainer).add_child(_recipe_inventory_label)
	_build_recipe_buttons()
	return panel

func _build_ingredient_panel() -> Control:
	var panel := _side_panel("ELIGIBLE RAW INGREDIENTS")
	panel.custom_minimum_size.x = 260
	_ingredients_panel = panel.get_child(0) as VBoxContainer
	return panel

func _side_panel(title_text: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	panel.add_child(stack)
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(title)
	return panel

func _build_stand_panel() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 500
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(stack)
	var apparatus_label := Label.new()
	apparatus_label.text = "APPARATUS: VIAL PURIFIER"
	apparatus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(apparatus_label)
	var art := Control.new()
	art.custom_minimum_size = Vector2(420, 390)
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art.set_script(FLASK_STAND_SCRIPT)
	stack.add_child(art)
	_stand_button = Button.new()
	_stand_button.custom_minimum_size = Vector2(190, 48)
	_stand_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stand_button.pressed.connect(_on_stand_button_pressed)
	_stand_button_text = Label.new()
	_stand_button_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stand_button_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stand_button_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stand_button_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stand_button.add_child(_stand_button_text)
	stack.add_child(_stand_button)
	return panel

func _refresh_stand_button() -> void:
	if _stand_button_text == null:
		return
	var cooking := _get_cooking_controller()
	var recipe_ready := _selected_recipe != null and cooking != null and cooking.is_recipe_unlocked(_selected_recipe)
	if not recipe_ready:
		_stand_button_text.text = "Recipe locked"
		_stand_button.disabled = true
		return
	if _vials_loaded > 0:
		_stand_button_text.text = "Purify (%d vial%s)" % [_vials_loaded, "" if _vials_loaded == 1 else "s"]
		_stand_button.disabled = false
	else:
		var batch := _get_available_vial_batch()
		_stand_button_text.text = "Load vials (%d available)" % batch if batch > 0 else ("Need Pure Water" if _get_vial_charges() > 0 and not _selected_recipe.ingredients.is_empty() else "No vials available")
		_stand_button.disabled = batch <= 0

func _get_vial_charges() -> int:
	var state := _get_run_state()
	return state.apparatus_pouch.get_charges(VIAL) if state != null and state.apparatus_pouch != null else 0

func _get_run_state() -> RunState:
	return _main_game.get("run_state") as RunState if _main_game != null else null

func _get_cooking_controller() -> CookingController:
	return _main_game.get("cooking_controller") as CookingController if _main_game != null else null

func _get_purification_recipes() -> Array[DishData]:
	var recipes: Array[DishData] = []
	var catalog := _main_game.get("dish_catalog") as DishCatalog if _main_game != null else null
	if catalog == null:
		return recipes
	var cooking := _get_cooking_controller()
	for dish in catalog.get_dishes():
		if dish != null and cooking != null and cooking.is_purifier_station_recipe(dish):
			recipes.append(dish)
	recipes.sort_custom(func(a: DishData, b: DishData) -> bool: return a.display_name.nocasecmp_to(b.display_name) < 0)
	return recipes

func _build_recipe_buttons() -> void:
	if _recipes_panel == null:
		return
	for child in _recipes_panel.get_children():
		child.queue_free()
	_recipe_buttons.clear()
	for dish in _get_purification_recipes():
		var button := Button.new()
		button.custom_minimum_size.y = 64
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.pressed.connect(_on_recipe_selected.bind(dish))
		_recipes_panel.add_child(button)
		_recipe_buttons.append(button)
	_refresh_recipe_buttons()

func _select_initial_recipe() -> void:
	var cooking := _get_cooking_controller()
	for dish in _get_purification_recipes():
		if cooking != null and cooking.is_recipe_unlocked(dish):
			_selected_recipe = dish
			if dish.output_ingredient == PURE_WATER:
				break
	_refresh_recipe_inventory()
	_refresh_stand_button()

func _on_recipe_selected(dish: DishData) -> void:
	_selected_recipe = dish
	_refresh_recipe_inventory()
	_refresh_stand_button()

func _refresh_recipe_inventory() -> void:
	_refresh_recipe_buttons()
	if _recipe_inventory_label != null:
		var state := _get_run_state()
		var output := _selected_recipe.output_ingredient if _selected_recipe != null else null
		var count := state.ingredient_pouch.count_for(output) if output != null and state != null and state.ingredient_pouch != null else 0
		_recipe_inventory_label.text = "In inventory: %d" % count if output != null else "Select a recipe"
	_refresh_ingredients()
	_refresh_stand_button()

func _refresh_ingredients() -> void:
	if _ingredients_panel == null:
		return
	for child in _ingredients_panel.get_children():
		if child is Label and child.text == "ELIGIBLE RAW INGREDIENTS":
			continue
		child.queue_free()
	if _selected_recipe == null or _selected_recipe.ingredients.is_empty():
		var empty := Label.new()
		empty.text = "No raw ingredients required."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ingredients_panel.add_child(empty)
		return
	var state := _get_run_state()
	var counts: Dictionary = {}
	for ingredient in _selected_recipe.ingredients:
		if ingredient != null:
			counts[ingredient] = int(counts.get(ingredient, 0)) + 1
	for ingredient in counts.keys():
		var item := ingredient as IngredientData
		if item == null:
			continue
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = "%s × %d per vial" % [item.display_name, int(counts[ingredient])]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
		var amount := Label.new()
		var owned := state.ingredient_pouch.count_for(item) if state != null and state.ingredient_pouch != null else 0
		amount.text = "Owned: %d" % owned
		amount.modulate = Color("82e3a1") if owned >= int(counts[ingredient]) else Color("ff8585")
		row.add_child(amount)
		_ingredients_panel.add_child(row)

func _get_available_vial_batch() -> int:
	var available := mini(_get_vial_charges(), int(_main_game.call("get_kitchen_purifier_batch_size")) if _main_game != null and _main_game.has_method("get_kitchen_purifier_batch_size") else 1)
	if _selected_recipe == null:
		return 0
	var state := _get_run_state()
	if state == null or state.ingredient_pouch == null:
		return 0
	var counts: Dictionary = {}
	for ingredient in _selected_recipe.ingredients:
		if ingredient != null:
			counts[ingredient] = int(counts.get(ingredient, 0)) + 1
	for ingredient in counts.keys():
		var item := ingredient as IngredientData
		if item != null:
			var ingredient_batches := floori(float(state.ingredient_pouch.count_for(item)) / float(counts[ingredient]))
			available = mini(available, ingredient_batches)
	return maxi(0, available)

func _refresh_recipe_buttons() -> void:
	var recipes := _get_purification_recipes()
	var cooking := _get_cooking_controller()
	for index in _recipe_buttons.size():
		var button := _recipe_buttons[index]
		if index >= recipes.size():
			continue
		var dish := recipes[index]
		var unlocked := cooking != null and cooking.is_recipe_unlocked(dish)
		var target_per_vial := 100 if dish.output_ingredient == TWICE_PURIFIED_WATER else 20
		var ingredient_summary := "Empty vial"
		if not dish.ingredients.is_empty() and dish.ingredients[0] != null:
			ingredient_summary = "%s + empty vial" % dish.ingredients[0].display_name
		button.text = "%s%s\n%s · collect %d ml per vial" % ["" if unlocked else "LOCKED · ", dish.display_name, ingredient_summary, target_per_vial]
		button.disabled = _vials_loaded > 0 or (_minigame_controller != null and _minigame_controller.active_minigame != null)
		button.modulate = Color.WHITE if unlocked else Color(0.65, 0.68, 0.72, 0.8)
		button.button_pressed = dish == _selected_recipe

func _on_ingredient_inventory_changed(_counts: Dictionary) -> void:
	_refresh_recipe_inventory()

func _on_stand_button_pressed() -> void:
	if _vials_loaded <= 0:
		var to_load := _get_available_vial_batch()
		if _get_vial_charges() <= 0:
			_status_label.text = "You need at least one vial to use the stand."
			_refresh_stand_button()
			return
		if to_load <= 0:
			_status_label.text = "You need more recipe ingredients for one vial."
			_refresh_stand_button()
			return
		_vials_loaded = to_load
		_status_label.text = "%d vial%s staged. Purify to consume them." % [to_load, "" if to_load == 1 else "s"]
		_refresh_stand_button()
		return

	var state := _get_run_state()
	if state == null or state.apparatus_pouch == null or not state.apparatus_pouch.consume_charges(VIAL, _vials_loaded):
		_vials_loaded = 0
		_status_label.text = "Those vials are no longer available."
		_refresh_stand_button()
		return
	if not _consume_recipe_ingredients(_selected_recipe, _vials_loaded):
		state.apparatus_pouch.add_charges(VIAL, _vials_loaded)
		_vials_loaded = 0
		_status_label.text = "You do not have enough ingredients for that batch."
		_refresh_stand_button()
		return
	_vials_consumed = true
	visible = false
	var bubbles_per_second := int(_main_game.call("get_kitchen_purifier_bubble_rate")) if _main_game != null and _main_game.has_method("get_kitchen_purifier_bubble_rate") else 5
	var target_per_vial := 100 if _selected_recipe.output_ingredient == TWICE_PURIFIED_WATER else 20
	if not _minigame_controller.start_minigame(&"purification", PURIFICATION_MINIGAME, {"recipe": StringName(_selected_recipe.uid), "ingredient_id": _selected_recipe.output_ingredient.id, "ingredient_name": _selected_recipe.output_ingredient.display_name, "target_per_vial": target_per_vial, "bubbles_per_second": bubbles_per_second, "vial_count": _vials_loaded}):
		_refund_vials()
		visible = true
		_status_label.text = "Could not start purification."

func _on_minigame_completed(minigame_id: StringName, result: Dictionary) -> void:
	if minigame_id != &"purification":
		return
	var state := _get_run_state()
	var result_ingredient := _find_ingredient(StringName(result.get("ingredient_id", &"")))
	if result_ingredient != null and state != null and state.ingredient_pouch != null:
		state.ingredient_pouch.add_item(result_ingredient, int(result.get("quantity", 1)))
	var prepared_vials := _vials_loaded
	_vials_loaded = 0
	_vials_consumed = false
	_consumed_ingredients.clear()
	_return_to_station_window("Prepared %s using %d vial%s." % [_selected_recipe.display_name if _selected_recipe != null else "water", prepared_vials, "" if prepared_vials == 1 else "s"])

func _consume_recipe_ingredients(recipe: DishData, vial_count: int) -> bool:
	_consumed_ingredients.clear()
	var state := _get_run_state()
	if recipe == null or state == null or state.ingredient_pouch == null:
		return false
	var counts: Dictionary = {}
	for ingredient in recipe.ingredients:
		if ingredient != null:
			counts[ingredient] = int(counts.get(ingredient, 0)) + vial_count
	for ingredient in counts.keys():
		var item := ingredient as IngredientData
		if item == null or state.ingredient_pouch.count_for(item) < int(counts[ingredient]):
			return false
	for ingredient in counts.keys():
		var consumed_item := ingredient as IngredientData
		var count := int(counts[ingredient])
		if not state.ingredient_pouch.consume_item(consumed_item, count):
			for consumed in _consumed_ingredients.keys():
				state.ingredient_pouch.add_item(consumed as IngredientData, int(_consumed_ingredients[consumed]))
			_consumed_ingredients.clear()
			return false
		_consumed_ingredients[consumed_item] = count
	return true

func _find_ingredient(ingredient_id: StringName) -> IngredientData:
	if ingredient_id == PURE_WATER.id:
		return PURE_WATER
	if ingredient_id == TWICE_PURIFIED_WATER.id:
		return TWICE_PURIFIED_WATER
	return null

func _on_minigame_cancelled(minigame_id: StringName) -> void:
	if minigame_id != &"purification":
		return
	_refund_vials()
	_return_to_station_window("Purification cancelled. Your vials and ingredients were returned.")

func _return_to_station_window(message: String) -> void:
	_vials_loaded = 0
	visible = true
	_status_label.text = message
	_refresh_stand_button()
	_refresh_recipe_inventory()

func _refund_vials() -> void:
	var refund_count := _vials_loaded
	_vials_loaded = 0
	var was_consumed := _vials_consumed
	_vials_consumed = false
	var state := _main_game.get("run_state") as RunState if _main_game != null else null
	if was_consumed and refund_count > 0 and state != null and state.apparatus_pouch != null:
		state.apparatus_pouch.add_charges(VIAL, refund_count)
	if state != null and state.ingredient_pouch != null:
		for ingredient in _consumed_ingredients.keys():
			state.ingredient_pouch.add_item(ingredient as IngredientData, int(_consumed_ingredients[ingredient]))
	_consumed_ingredients.clear()

func close_window() -> void:
	if _minigame_controller != null and _minigame_controller.active_minigame != null:
		_minigame_controller.cancel_minigame()
	elif _vials_loaded > 0:
		_refund_vials()
	closed.emit()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _minigame_controller != null and _minigame_controller.active_minigame != null:
			return
		close_window()
		get_viewport().set_input_as_handled()
