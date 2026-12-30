## Small developer panel for granting run inventory content during local testing.
class_name DevItemPanel
extends CanvasLayer

enum ItemKind { INGREDIENT, APPARATUS, PREPARED_DISH }

var ingredient_catalog: IngredientCatalog
var apparatus_catalog: ApparatusCatalog
var dish_catalog: DishCatalog
var ingredient_pouch: IngredientPouch
var apparatus_pouch: ApparatusPouch
var dish_pouch: DishPouch
var cooking_controller: CookingController

var _kind_option: OptionButton
var _item_option: OptionButton
var _amount_spin: SpinBox
var _unlock_recipe_check: CheckBox
var _status_label: Label
var _items: Array[Resource] = []

func _ready() -> void:
	layer = 80
	_build_ui()

func configure(
	new_ingredient_catalog: IngredientCatalog,
	new_apparatus_catalog: ApparatusCatalog,
	new_dish_catalog: DishCatalog,
	new_ingredient_pouch: IngredientPouch,
	new_apparatus_pouch: ApparatusPouch,
	new_dish_pouch: DishPouch,
	new_cooking_controller: CookingController
) -> void:
	ingredient_catalog = new_ingredient_catalog
	apparatus_catalog = new_apparatus_catalog
	dish_catalog = new_dish_catalog
	ingredient_pouch = new_ingredient_pouch
	apparatus_pouch = new_apparatus_pouch
	dish_pouch = new_dish_pouch
	cooking_controller = new_cooking_controller
	if _kind_option != null:
		_refresh_item_list()

func _build_ui() -> void:
	var backdrop := Control.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	var panel := PanelContainer.new()
	panel.name = "DevItemPanel"
	panel.custom_minimum_size = Vector2(320.0, 0.0)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -160.0
	panel.offset_top = -142.0
	panel.offset_right = 160.0
	panel.offset_bottom = 142.0
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	var heading := HBoxContainer.new()
	box.add_child(heading)
	var title := Label.new()
	title.text = "DEV INVENTORY"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color(0.45, 0.9, 1.0, 1.0))
	heading.add_child(title)
	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(func() -> void: visible = false)
	heading.add_child(close_button)

	_kind_option = OptionButton.new()
	_kind_option.add_item("Ingredient", ItemKind.INGREDIENT)
	_kind_option.add_item("Apparatus", ItemKind.APPARATUS)
	_kind_option.add_item("Prepared Dish", ItemKind.PREPARED_DISH)
	_kind_option.select(0)
	_kind_option.item_selected.connect(_on_kind_selected)
	box.add_child(_kind_option)

	_item_option = OptionButton.new()
	box.add_child(_item_option)

	var amount_row := HBoxContainer.new()
	box.add_child(amount_row)
	var amount_label := Label.new()
	amount_label.text = "Amount"
	amount_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	amount_row.add_child(amount_label)
	_amount_spin = SpinBox.new()
	_amount_spin.min_value = 1.0
	_amount_spin.max_value = 99.0
	_amount_spin.value = 5.0
	_amount_spin.step = 1.0
	_amount_spin.custom_minimum_size.x = 86.0
	amount_row.add_child(_amount_spin)

	_unlock_recipe_check = CheckBox.new()
	_unlock_recipe_check.text = "Also unlock recipe"
	_unlock_recipe_check.visible = false
	box.add_child(_unlock_recipe_check)

	var grant_button := Button.new()
	grant_button.text = "Grant"
	grant_button.pressed.connect(_on_grant_pressed)
	box.add_child(grant_button)
	_status_label = Label.new()
	_status_label.text = "Press F1 to close this panel."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status_label)
	_refresh_item_list()

func _on_kind_selected(_index: int) -> void:
	_refresh_item_list()

func _refresh_item_list() -> void:
	if _item_option == null:
		return
	_item_option.clear()
	_items.clear()
	var selected_kind := _kind_option.get_selected_id()
	_unlock_recipe_check.visible = selected_kind == ItemKind.PREPARED_DISH
	match selected_kind:
		ItemKind.INGREDIENT:
			if ingredient_catalog != null:
				for item in ingredient_catalog.ingredients:
					if item != null and not _items.has(item):
						_items.append(item)
			_append_ingredients_from_folder("res://cooking/ingredients")
		ItemKind.APPARATUS:
			if apparatus_catalog != null:
				for item in apparatus_catalog.get_all():
					_items.append(item)
		ItemKind.PREPARED_DISH:
			if dish_catalog != null:
				for item in dish_catalog.get_dishes():
					_items.append(item)
	for i in _items.size():
		var item := _items[i]
		var label := str(item.get("display_name")) if "display_name" in item else item.resource_name
		_item_option.add_item(label, i)
	_item_option.disabled = _items.is_empty()

func _append_ingredients_from_folder(folder_path: String) -> void:
	var dir := DirAccess.open(folder_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		var clean_name := file_name.trim_suffix(".remap")
		if not clean_name.ends_with(".tres") and not clean_name.ends_with(".res"):
			continue
		var resource := load(folder_path.path_join(clean_name))
		if resource is IngredientData and not _items.has(resource):
			_items.append(resource)
	for directory_name in dir.get_directories():
		_append_ingredients_from_folder(folder_path.path_join(directory_name))

func _on_grant_pressed() -> void:
	if _items.is_empty():
		_status_label.text = "No items are available in this catalog."
		return
	var selected := _item_option.get_selected_id()
	if selected < 0 or selected >= _items.size():
		return
	var amount := maxi(1, roundi(_amount_spin.value))
	var item := _items[selected]
	match _kind_option.get_selected_id():
		ItemKind.INGREDIENT:
			if ingredient_pouch == null:
				return
			ingredient_pouch.add_item(item as IngredientData, amount)
			_status_label.text = "Granted %s x%d." % [(item as IngredientData).display_name, amount]
		ItemKind.APPARATUS:
			if apparatus_pouch == null:
				return
			var apparatus := item as CookingApparatusData
			var added := apparatus_pouch.add_charges(apparatus, amount)
			_status_label.text = "Registered %s." % apparatus.display_name if not apparatus.uses_charges else "Granted %s charges (%d added)." % [apparatus.display_name, added]
		ItemKind.PREPARED_DISH:
			var dish := item as DishData
			if cooking_controller == null or not cooking_controller.grant_prepared_dish(dish, amount):
				_status_label.text = "Could not grant prepared dish."
				return
			if _unlock_recipe_check.button_pressed and cooking_controller != null:
				cooking_controller.unlock_recipe(dish, false)
			_status_label.text = "Granted %s x%d." % [dish.display_name, amount]
