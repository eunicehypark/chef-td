extends CanvasLayer

signal closed

const CAULDRON_MINIGAME: PackedScene = preload("res://kitchen/minigames/cauldron_minigame.tscn")
const POT_KIND := CookingApparatusData.Kind.POT
enum RecipeGroup { GENERAL, HERO, TOWER }

var _main_game: Node
var _minigame_controller: KitchenMinigameController
var _recipes_panel: VBoxContainer
var _ingredients_panel: VBoxContainer
var _minigame_host: Control
var _start_button: Button
var _status_label: Label
var _selected_recipe: DishData
var _recipe_buttons: Array[Button] = []
var _group_option: OptionButton
var _owner_option: OptionButton
var _selected_group: RecipeGroup = RecipeGroup.GENERAL
var _selected_owner: StringName = &""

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
	if state != null and state.ingredient_pouch != null and not state.ingredient_pouch.changed.is_connected(_on_inventory_changed):
		state.ingredient_pouch.changed.connect(_on_inventory_changed)
	var cooking := _get_cooking_controller()
	if cooking != null and not cooking.dishes_changed.is_connected(_on_inventory_changed):
		cooking.dishes_changed.connect(_on_inventory_changed)
	_build_recipe_buttons()
	_refresh_selection()

func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.015, 0.025, 0.035, 0.82)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-565, -315)
	panel.custom_minimum_size = Vector2(1130, 630)
	backdrop.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_%s" % side, 18)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 14)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	margin.add_child(content)

	var heading_row := HBoxContainer.new()
	content.add_child(heading_row)
	var heading := Label.new()
	heading.text = "CAULDRON · POT RECIPES"
	heading.add_theme_font_size_override("font_size", 24)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_row.add_child(heading)
	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(close_window)
	heading_row.add_child(close_button)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 10)
	content.add_child(columns)
	columns.add_child(_build_recipes_panel())
	columns.add_child(_build_cauldron_panel())
	columns.add_child(_build_ingredients_panel())

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.text = "Choose a pot recipe to inspect its ingredients."
	content.add_child(_status_label)

func _build_recipes_panel() -> Control:
	var panel := _make_side_panel("POT RECIPES")
	panel.custom_minimum_size.x = 240
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 6)
	(panel.get_child(0) as VBoxContainer).add_child(filters)
	_group_option = OptionButton.new()
	_group_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_group_option.add_item("General", RecipeGroup.GENERAL)
	_group_option.add_item("Hero", RecipeGroup.HERO)
	_group_option.add_item("Tower", RecipeGroup.TOWER)
	_group_option.select(RecipeGroup.GENERAL)
	_group_option.item_selected.connect(_on_group_selected)
	filters.add_child(_group_option)
	_owner_option = OptionButton.new()
	_owner_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_owner_option.item_selected.connect(_on_owner_selected)
	filters.add_child(_owner_option)
	(panel.get_child(0) as VBoxContainer).add_child(scroll)
	_recipes_panel = VBoxContainer.new()
	_recipes_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recipes_panel.add_theme_constant_override("separation", 5)
	scroll.add_child(_recipes_panel)
	return panel

func _build_ingredients_panel() -> Control:
	var panel := _make_side_panel("RECIPE INGREDIENTS")
	panel.custom_minimum_size.x = 240
	var stack := panel.get_child(0) as VBoxContainer
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_child(scroll)
	_ingredients_panel = VBoxContainer.new()
	_ingredients_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ingredients_panel.add_theme_constant_override("separation", 8)
	scroll.add_child(_ingredients_panel)
	return panel

func _build_cauldron_panel() -> Control:
	var panel := _make_side_panel("CAULDRON · TRACE THE ORDER")
	panel.custom_minimum_size.x = 555
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stack := panel.get_child(0) as VBoxContainer
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	_minigame_host = Control.new()
	_minigame_host.custom_minimum_size = Vector2(520, 425)
	_minigame_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_minigame_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_minigame_host.draw.connect(_draw_idle_cauldron)
	stack.add_child(_minigame_host)
	_start_button = Button.new()
	_start_button.text = "Start cooking"
	_start_button.custom_minimum_size = Vector2(220, 42)
	_start_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_start_button.pressed.connect(_on_start_pressed)
	stack.add_child(_start_button)
	return panel

func _make_side_panel(title_text: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	panel.add_child(stack)
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(title)
	return panel

func _draw_idle_cauldron() -> void:
	if _minigame_host == null or _minigame_host.size == Vector2.ZERO:
		return
	if _minigame_controller != null and _minigame_controller.active_minigame != null:
		return
	var center := _minigame_host.size * 0.5
	var radius := minf(_minigame_host.size.x * 0.34, _minigame_host.size.y * 0.36)
	_minigame_host.draw_circle(center, radius + 12.0, Color("22272b"))
	_minigame_host.draw_circle(center, radius + 5.0, Color("d9d8d0"))
	_minigame_host.draw_circle(center, radius, Color("30383f"))
	_minigame_host.draw_circle(center, radius - 12.0, Color("067dbd"))
	_minigame_host.draw_arc(center, radius + 5.0, 0.0, TAU, 64, Color("151a1d"), 4.0, true)
	_minigame_host.draw_string(ThemeDB.fallback_font, center + Vector2(-70, 6), "CAULDRON", HORIZONTAL_ALIGNMENT_CENTER, 140, 18, Color.WHITE)

func _get_run_state() -> RunState:
	return _main_game.get("run_state") as RunState if _main_game != null else null

func _get_cooking_controller() -> CookingController:
	return _main_game.get("cooking_controller") as CookingController if _main_game != null else null

func _get_all_pot_recipes() -> Array[DishData]:
	var out: Array[DishData] = []
	var source: Array[DishData] = []
	var catalog := _main_game.get("dish_catalog") as DishCatalog if _main_game != null else null
	var cooking := _get_cooking_controller()
	if catalog != null:
		source = catalog.get_dishes()
	elif cooking != null:
		source = cooking.recipes.duplicate()
	for dish in source:
		if dish != null and dish.required_apparatus != null and dish.required_apparatus.kind == POT_KIND:
			out.append(dish)
	out.sort_custom(func(a: DishData, b: DishData) -> bool: return a.display_name.nocasecmp_to(b.display_name) < 0)
	return out

func _get_visible_pot_recipes() -> Array[DishData]:
	var out: Array[DishData] = []
	for dish in _get_all_pot_recipes():
		match _selected_group:
			RecipeGroup.GENERAL:
				if dish.required_hero_id == &"" and dish.required_tower_id == &"":
					out.append(dish)
			RecipeGroup.HERO:
				if dish.required_hero_id == _selected_owner and dish.required_tower_id == &"":
					out.append(dish)
			RecipeGroup.TOWER:
				if dish.required_tower_id == _selected_owner:
					out.append(dish)
	return out

func _on_group_selected(index: int) -> void:
	_selected_group = index as RecipeGroup
	_refresh_owner_options()
	_build_recipe_buttons()
	_refresh_selection()

func _on_owner_selected(index: int) -> void:
	var metadata: Variant = _owner_option.get_item_metadata(index)
	_selected_owner = StringName(str(metadata))
	_build_recipe_buttons()
	_refresh_selection()

func _refresh_owner_options() -> void:
	if _owner_option == null:
		return
	var previous_owner := _selected_owner
	_owner_option.clear()
	var seen: Dictionary = {}
	for dish in _get_all_pot_recipes():
		var owner_id := dish.required_hero_id if _selected_group == RecipeGroup.HERO else dish.required_tower_id
		if owner_id == &"" or seen.has(owner_id):
			continue
		seen[owner_id] = true
		_owner_option.add_item(String(owner_id).capitalize())
		_owner_option.set_item_metadata(_owner_option.item_count - 1, owner_id)
	_owner_option.visible = _selected_group != RecipeGroup.GENERAL
	if _owner_option.item_count > 0:
		var selected_index := 0
		for option_index in _owner_option.item_count:
			if StringName(str(_owner_option.get_item_metadata(option_index))) == previous_owner:
				selected_index = option_index
				break
		_owner_option.select(selected_index)
		_selected_owner = StringName(str(_owner_option.get_item_metadata(selected_index)))
	else:
		_selected_owner = &""

func _build_recipe_buttons() -> void:
	_refresh_owner_options()
	var visible_recipes := _get_visible_pot_recipes()
	if _selected_recipe != null and not visible_recipes.has(_selected_recipe):
		_selected_recipe = null
	for child in _recipes_panel.get_children():
		child.queue_free()
	_recipe_buttons.clear()
	for dish in visible_recipes:
		var button := Button.new()
		button.text = dish.display_name
		button.custom_minimum_size = Vector2(0, 44)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.tooltip_text = dish.get_tooltip_text()
		button.pressed.connect(_on_recipe_selected.bind(dish))
		_recipes_panel.add_child(button)
		_recipe_buttons.append(button)
	if _recipe_buttons.is_empty():
		var empty := Label.new()
		empty.text = "No pot recipes found."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_recipes_panel.add_child(empty)

func _on_recipe_selected(dish: DishData) -> void:
	_selected_recipe = dish
	_refresh_selection()

func _refresh_selection() -> void:
	var all_recipes := _get_visible_pot_recipes()
	for i in _recipe_buttons.size():
		var dish := all_recipes[i] if i < all_recipes.size() else null
		var button := _recipe_buttons[i]
		if dish == null:
			continue
		var cooking := _get_cooking_controller()
		var unlocked := cooking != null and cooking.is_recipe_unlocked(dish)
		var can_cook := unlocked and cooking.can_cook_dish(dish)
		button.disabled = _minigame_controller != null and _minigame_controller.active_minigame_id == &"cauldron"
		var recipe_state := "READY - " if can_cook else ("LOCKED - " if not unlocked else "NEEDS INGREDIENTS - ")
		button.text = recipe_state + dish.display_name + "  [%d]" % _prepared_count(dish)
		button.modulate = Color(1, 1, 1, 1) if can_cook else Color(0.72, 0.76, 0.8, 0.85)
		button.button_pressed = dish == _selected_recipe
	_refresh_ingredients()
	var cooking_controller := _get_cooking_controller()
	var available := _selected_recipe != null and cooking_controller != null and cooking_controller.is_recipe_unlocked(_selected_recipe) and cooking_controller.can_cook_dish(_selected_recipe)
	_start_button.disabled = not available or (_minigame_controller != null and _minigame_controller.active_minigame != null)
	if _selected_recipe == null:
		_status_label.text = "Choose a pot recipe to inspect its ingredients."
	elif cooking_controller == null or not cooking_controller.is_recipe_unlocked(_selected_recipe):
		_status_label.text = "%s is still locked." % _selected_recipe.display_name
	elif not cooking_controller.has_ingredients_for_dish(_selected_recipe):
		_status_label.text = "You do not have all the ingredients for %s." % _selected_recipe.display_name
	else:
		_status_label.text = "Ready to cook %s." % _selected_recipe.display_name
	if _minigame_controller == null or _minigame_controller.active_minigame == null:
		_minigame_host.queue_redraw()

func _refresh_ingredients() -> void:
	for child in _ingredients_panel.get_children():
		child.queue_free()
	if _selected_recipe == null:
		var empty := Label.new()
		empty.text = "Select a recipe to see its ingredients."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_ingredients_panel.add_child(empty)
		return
	var state := _get_run_state()
	var counts: Dictionary = {}
	for ingredient in _selected_recipe.ingredients:
		if ingredient == null:
			continue
		counts[ingredient] = int(counts.get(ingredient, 0)) + 1
	for ingredient in counts.keys():
		var item := ingredient as IngredientData
		if item == null:
			continue
		var have := state.ingredient_pouch.count_for(item) if state != null and state.ingredient_pouch != null else 0
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = item.display_name
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
		var amount := Label.new()
		amount.text = "%d / %d" % [have, int(counts[ingredient])]
		amount.modulate = Color("82e3a1") if have >= int(counts[ingredient]) else Color("ff8585")
		row.add_child(amount)
		_ingredients_panel.add_child(row)

	var separator := HSeparator.new()
	_ingredients_panel.add_child(separator)
	var effect_heading := Label.new()
	var filtered_name := _selected_filter_name()
	effect_heading.text = "RECIPE EFFECT: %s" % filtered_name if filtered_name != "" else "RECIPE EFFECT"
	effect_heading.add_theme_font_size_override("font_size", 16)
	_ingredients_panel.add_child(effect_heading)
	var effect_description := Label.new()
	effect_description.text = _get_recipe_effect_description(_selected_recipe)
	effect_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ingredients_panel.add_child(effect_description)
	var other_row := HBoxContainer.new()
	var other_title := Label.new()
	other_title.text = "Also works on"
	other_row.add_child(other_title)
	var other_targets := Label.new()
	other_targets.text = _get_other_eligible_target_names(_selected_recipe)
	other_targets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	other_targets.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	other_targets.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	other_row.add_child(other_targets)
	_ingredients_panel.add_child(other_row)

func _selected_filter_name() -> String:
	if _selected_group == RecipeGroup.GENERAL or _selected_owner == &"":
		return ""
	return String(_selected_owner).capitalize()

func _get_recipe_effect_description(dish: DishData) -> String:
	if dish == null:
		return "Select a recipe to see its effect."
	var descriptions := PackedStringArray()
	var modifiers := dish.get_effective_modifiers()
	for line in CookingController.format_modifiers_summary(modifiers, dish.base_stat_values):
		if line.strip_edges() != "":
			descriptions.append(line)
	for effect in dish.effects:
		if effect == null:
			continue
		var effect_text := effect.get_description().strip_edges()
		if effect_text != "" and not descriptions.has(effect_text):
			descriptions.append(effect_text)
	if not descriptions.is_empty():
		return "\n".join(descriptions)
	if dish.upgrade_effect_description.strip_edges() != "":
		return dish.upgrade_effect_description
	if dish.notes.strip_edges() != "":
		return dish.notes
	return "No additional effect description."

func _get_other_eligible_target_names(dish: DishData) -> String:
	if dish == null:
		return "None"
	var names := PackedStringArray()
	var seen: Dictionary = {}
	var cooking := _get_cooking_controller()
	for group_name in [&"hero", &"heroes", &"towers"]:
		for target in get_tree().get_nodes_in_group(group_name):
			if target == null or not is_instance_valid(target) or target.is_queued_for_deletion():
				continue
			var unit := target as Unit
			if unit == null or unit.is_downed or unit.hp <= 0.0:
				continue
			if cooking == null or not cooking.can_feed_dish_to_target(dish, unit) or _is_selected_filter_target(unit):
				continue
			var target_name := _unit_display_name(unit)
			if target_name != "" and not seen.has(target_name):
				seen[target_name] = true
				names.append(target_name)
	names.sort()
	if not names.is_empty():
		return ", ".join(names)
	return "No other eligible characters" if _selected_owner != &"" else "None currently available"

func _is_selected_filter_target(unit: Unit) -> bool:
	if _selected_group == RecipeGroup.GENERAL or _selected_owner == &"" or unit == null:
		return false
	if unit is Tower:
		var data := unit.get_meta("tower_data", null) as TowerData
		return data != null and data.id == _selected_owner
	return _unit_identity(unit) == _selected_owner

func _unit_identity(unit: Unit) -> StringName:
	if unit == null:
		return &""
	return StringName(str(unit.name).to_snake_case())

func _unit_display_name(unit: Unit) -> String:
	if unit is Tower:
		var data := unit.get_meta("tower_data", null) as TowerData
		if data != null and data.display_name.strip_edges() != "":
			return data.display_name
	return str(unit.name).replace("_", " ")

func _prepared_count(dish: DishData) -> int:
	var cooking := _get_cooking_controller()
	if cooking == null or dish == null:
		return 0
	var count := 0
	for prepared in cooking.prepared_dishes:
		if prepared != null and prepared.uid == dish.uid:
			count += 1
	return count

func _on_start_pressed() -> void:
	var cooking := _get_cooking_controller()
	if cooking == null or _selected_recipe == null or not cooking.is_recipe_unlocked(_selected_recipe) or not cooking.can_cook_dish(_selected_recipe):
		_refresh_selection()
		return
	_start_button.disabled = true
	_status_label.text = "Click 1, then trace the numbered order."
	var ingredient_quantity := 0
	for ingredient in _selected_recipe.ingredients:
		if ingredient != null:
			ingredient_quantity += 1
	if not _minigame_controller.start_minigame(&"cauldron", CAULDRON_MINIGAME, {"dish_name": _selected_recipe.display_name, "ingredient_quantity": ingredient_quantity}, _minigame_host):
		_status_label.text = "Could not start the cauldron minigame."
		_refresh_selection()
		return
	_start_button.hide()
	for button in _recipe_buttons:
		button.disabled = true

func _on_minigame_completed(minigame_id: StringName, _result: Dictionary) -> void:
	if minigame_id != &"cauldron":
		return
	_start_button.show()
	var cooking := _get_cooking_controller()
	if cooking != null and _selected_recipe != null and cooking.cook_dish(_selected_recipe):
		var cooked_name := _selected_recipe.display_name
		_refresh_selection()
		_status_label.text = "Cooked %s!" % cooked_name
	else:
		_status_label.text = "Could not cook that recipe. Check the ingredients and try again."
		_refresh_selection()
		_status_label.text = "Could not cook that recipe. Check the ingredients and try again."

func _on_minigame_cancelled(minigame_id: StringName) -> void:
	if minigame_id != &"cauldron":
		return
	_start_button.show()
	_refresh_selection()
	_status_label.text = "Stirring cancelled. No ingredients were used."

func _on_inventory_changed(_counts: Variant = null) -> void:
	_refresh_selection()

func close_window() -> void:
	if _minigame_controller != null and _minigame_controller.active_minigame_id == &"cauldron":
		_minigame_controller.cancel_minigame()
	closed.emit()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _minigame_controller != null and _minigame_controller.active_minigame_id == &"cauldron":
			return
		close_window()
		get_viewport().set_input_as_handled()
