## Modal UI for staging ingredients, selecting apparatuses, and viewing locked/unlocked recipes.
class_name CookingWindow
extends CanvasLayer

## Emitted when the window closes.
signal closed
## Emitted when the player picks an apparatus from the dropdown.
signal apparatus_selected(apparatus_id: StringName)
signal recipe_selected(dish: DishData)

## Filter tabs for ingredient rarity.
enum IngredientTab { ALL, COMMON, RARE, LEGENDARY }
## Filter tabs for recipe/dish views.
enum DishTab { ALL, OWNED, COOKABLE, UNLOCKED }

## Icon size used in ingredient pouch and pot slots.
const SLOT_ICON_SIZE := Vector2(44, 44)
## Icon size used in recipe cards.
const RECIPE_ICON_SIZE := Vector2(52, 52)

## Button that closes the cooking window.
@export var close_button: Button
## Container displaying owned ingredients.
@export var pouch_row: Container
## Optional container showing apparatus charge cards.
@export var apparatus_row: Container
## Dropdown for selecting the active apparatus.
@export var apparatus_option: OptionButton
## Label showing charges for the selected apparatus.
@export var fire_label: Label
## Legacy/unused add button (hidden at runtime).
@export var add_button: Button
## Container holding recipe and prepared-dish cards.
@export var recipes_list: Container
## Button that cooks the staged pot or selected unlocked recipe.
@export var cook_button: Button
## Status/feedback label at the bottom of the window.
@export var status_label: Label
## Floating tooltip container.
@export var tooltip_panel: PanelContainer
## Label inside `tooltip_panel`.
@export var tooltip_label: Label
## Container holding staged pot slot buttons.
@export var pot_slots_box: Container
## Preview label describing the current pot outcome.
@export var pot_preview_label: Label
## Number of ingredient slots available in the pot.
@export var pot_slot_count: int = 3
## Optional fallback dish override when no unlocked recipe matches.
@export var fallback_dish: DishData
## When `false`, locked recipes remain visible in a dimmed, non-cookable state.
@export var hide_locked_recipes: bool = false

@export_group("Tabs")
## Shows all ingredients.
@export var ingredient_tab_all: Button
## Shows common ingredients.
@export var ingredient_tab_common: Button
## Shows rare ingredients.
@export var ingredient_tab_rare: Button
## Shows legendary ingredients.
@export var ingredient_tab_legendary: Button
## Shows every recipe plus currently prepared dishes.
@export var dish_tab_all: Button
## Shows only dishes that have already been prepared.
@export var dish_tab_owned: Button
## Shows unlocked dishes whose costs can currently be paid.
@export var dish_tab_cookable: Button
## Shows only unlocked recipes.
@export var dish_tab_unlocked: Button

@export_group("Recipe Inspector")
## Panel displaying details for the selected recipe or prepared dish.
@export var recipe_preview_panel: PanelContainer
## Icon preview for the inspected dish.
@export var recipe_preview_icon: TextureRect
## Title label for the inspected dish.
@export var recipe_preview_name: Label
## Formatted stat bonus summary for the inspected dish.
@export var recipe_preview_stats: Label
## Ingredient and apparatus requirements for the inspected dish.
@export var recipe_preview_ingredients: Label

var _pot_slots: Array[IngredientData] = []
var _pot_committed: bool = false

var _main: Node
var _controller: CookingController
var _pouch: IngredientPouch
var _apparatus_pouch: ApparatusPouch
var _dish_pouch: DishPouch

var _selected_recipe: DishData = null
var _selected_ingredient: IngredientData = null
var _selected_apparatus_id: StringName = &""
var _recipe_prefill_incomplete: bool = false
var _ingredient_tab: IngredientTab = IngredientTab.ALL
var _dish_tab: DishTab = DishTab.ALL
var _wired: bool = false

## Binds the window to `controller` and `pouch` without apparatus/dish pouches.
func setup(main: Node, controller: CookingController, pouch: IngredientPouch) -> void:
	setup_with_apparatus(main, controller, pouch, null, null)

## Binds controllers and pouches, connects signals, and performs an initial refresh.
func setup_with_apparatus(
	main: Node,
	controller: CookingController,
	pouch: IngredientPouch,
	apparatus_pouch: ApparatusPouch,
	dish_pouch: DishPouch = null
) -> void:
	if _controller != null:
		if _controller.dishes_changed.is_connected(_on_dishes_changed):
			_controller.dishes_changed.disconnect(_on_dishes_changed)
		if _controller.recipes_changed.is_connected(_on_recipes_changed):
			_controller.recipes_changed.disconnect(_on_recipes_changed)
	if _pouch != null and _pouch.changed.is_connected(_on_pouch_changed):
		_pouch.changed.disconnect(_on_pouch_changed)
	if _apparatus_pouch != null and _apparatus_pouch.changed.is_connected(_on_apparatus_changed):
		_apparatus_pouch.changed.disconnect(_on_apparatus_changed)
	if _dish_pouch != null and _dish_pouch.changed.is_connected(_on_dish_pouch_changed):
		_dish_pouch.changed.disconnect(_on_dish_pouch_changed)

	_main = main
	_controller = controller
	_pouch = pouch
	_apparatus_pouch = apparatus_pouch
	_dish_pouch = dish_pouch if dish_pouch != null else (_controller._dish_pouch if (_controller != null and "_dish_pouch" in _controller) else null)
	visible = false

	if add_button != null:
		add_button.visible = false

	if _controller != null and _controller.selected_apparatus_id != &"":
		_selected_apparatus_id = _controller.selected_apparatus_id

	if not _wired:
		_wired = true
		if close_button != null and not close_button.pressed.is_connected(close_window):
			close_button.pressed.connect(close_window)
		if cook_button != null and not cook_button.pressed.is_connected(_on_cook_pressed):
			cook_button.pressed.connect(_on_cook_pressed)
		if apparatus_option != null and not apparatus_option.item_selected.is_connected(_on_apparatus_option_selected):
			apparatus_option.item_selected.connect(_on_apparatus_option_selected)
		_wire_tabs()

	if _controller != null:
		if not _controller.dishes_changed.is_connected(_on_dishes_changed):
			_controller.dishes_changed.connect(_on_dishes_changed)
		if not _controller.recipes_changed.is_connected(_on_recipes_changed):
			_controller.recipes_changed.connect(_on_recipes_changed)
	if _pouch != null and not _pouch.changed.is_connected(_on_pouch_changed):
		_pouch.changed.connect(_on_pouch_changed)
	if _apparatus_pouch != null and not _apparatus_pouch.changed.is_connected(_on_apparatus_changed):
		_apparatus_pouch.changed.connect(_on_apparatus_changed)
	if _dish_pouch != null and not _dish_pouch.changed.is_connected(_on_dish_pouch_changed):
		_dish_pouch.changed.connect(_on_dish_pouch_changed)

	_sync_tab_buttons()
	refresh()

## Rebinds `dish_pouch` and refreshes visible recipe cards.
func bind_dish_pouch(dish_pouch: DishPouch) -> void:
	if _dish_pouch != null and _dish_pouch.changed.is_connected(_on_dish_pouch_changed):
		_dish_pouch.changed.disconnect(_on_dish_pouch_changed)
	_dish_pouch = dish_pouch
	if _dish_pouch != null and not _dish_pouch.changed.is_connected(_on_dish_pouch_changed):
		_dish_pouch.changed.connect(_on_dish_pouch_changed)
	if visible:
		_refresh_recipes()

func _wire_tabs() -> void:
	var ing_map := {
		IngredientTab.ALL: ingredient_tab_all,
		IngredientTab.COMMON: ingredient_tab_common,
		IngredientTab.RARE: ingredient_tab_rare,
		IngredientTab.LEGENDARY: ingredient_tab_legendary,
	}
	for tab_id in ing_map.keys():
		var btn: Button = ing_map[tab_id]
		if btn != null:
			btn.toggle_mode = true
			var cb := Callable(self, "_on_ingredient_tab_pressed").bind(tab_id)
			if not btn.pressed.is_connected(cb):
				btn.pressed.connect(cb)

	var dish_map := {
		DishTab.ALL: dish_tab_all,
		DishTab.OWNED: dish_tab_owned,
		DishTab.COOKABLE: dish_tab_cookable,
		DishTab.UNLOCKED: dish_tab_unlocked,
	}
	for tab_id in dish_map.keys():
		var btn: Button = dish_map[tab_id]
		if btn != null:
			btn.toggle_mode = true
			var cb := Callable(self, "_on_dish_tab_pressed").bind(tab_id)
			if not btn.pressed.is_connected(cb):
				btn.pressed.connect(cb)

func _on_ingredient_tab_pressed(tab: IngredientTab) -> void:
	_ingredient_tab = tab
	_sync_tab_buttons()
	_refresh_pouch()

func _on_dish_tab_pressed(tab: DishTab) -> void:
	_dish_tab = tab
	_sync_tab_buttons()
	_refresh_recipes()

func _sync_tab_buttons() -> void:
	if ingredient_tab_all != null:
		ingredient_tab_all.button_pressed = (_ingredient_tab == IngredientTab.ALL)
	if ingredient_tab_common != null:
		ingredient_tab_common.button_pressed = (_ingredient_tab == IngredientTab.COMMON)
	if ingredient_tab_rare != null:
		ingredient_tab_rare.button_pressed = (_ingredient_tab == IngredientTab.RARE)
	if ingredient_tab_legendary != null:
		ingredient_tab_legendary.button_pressed = (_ingredient_tab == IngredientTab.LEGENDARY)

	if dish_tab_all != null:
		dish_tab_all.button_pressed = (_dish_tab == DishTab.ALL)
	if dish_tab_owned != null:
		dish_tab_owned.button_pressed = (_dish_tab == DishTab.OWNED)
	if dish_tab_cookable != null:
		dish_tab_cookable.button_pressed = (_dish_tab == DishTab.COOKABLE)
	if dish_tab_unlocked != null:
		dish_tab_unlocked.button_pressed = (_dish_tab == DishTab.UNLOCKED)

func _matches_ingredient_tab(item: IngredientData) -> bool:
	if _ingredient_tab == IngredientTab.ALL or item == null:
		return true
	if not ("rarity" in item):
		return false
	var r := int(item.rarity)
	match _ingredient_tab:
		IngredientTab.COMMON:
			return r == IngredientData.Rarity.COMMON
		IngredientTab.RARE:
			return r == IngredientData.Rarity.RARE
		IngredientTab.LEGENDARY:
			return r == IngredientData.Rarity.LEGENDARY
	return true

func _is_recipe_unlocked(dish: DishData) -> bool:
	if dish == null:
		return false
	if _controller != null and _controller.has_method("is_recipe_unlocked"):
		return bool(_controller.is_recipe_unlocked(dish))
	if dish.unlocked_by_default:
		return true
	if _dish_pouch != null:
		return _dish_pouch.has_dish(dish)
	return true

func _recipe_tier(dish: DishData, prepared_counts: Dictionary) -> int:
	if dish == null or _controller == null:
		return 2
	if int(prepared_counts.get(_dish_identity(dish), 0)) > 0:
		return 0
	if _is_recipe_unlocked(dish) and _controller.can_cook_dish(dish):
		return 1
	return 2

func _matches_dish_tab(dish: DishData, prepared_counts: Dictionary) -> bool:
	if dish == null or _controller == null:
		return false
	if _controller.has_method("is_purifier_station_recipe") and bool(_controller.call("is_purifier_station_recipe", dish)):
		return false
	var is_prepared := int(prepared_counts.get(_dish_identity(dish), 0)) > 0
	var unlocked := _is_recipe_unlocked(dish)
	if hide_locked_recipes and not unlocked and not is_prepared:
		return false
	match _dish_tab:
		DishTab.OWNED:
			return is_prepared
		DishTab.COOKABLE:
			return unlocked and _controller.can_cook_dish(dish)
		DishTab.UNLOCKED:
			return unlocked or is_prepared
		_:
			return true

func _collect_display_dishes() -> Array[DishData]:
	var seen: Dictionary = {}
	var combined: Array[DishData] = []
	if _controller == null:
		return combined

	for dish in _controller.recipes:
		if dish != null and not seen.has(_dish_identity(dish)):
			seen[_dish_identity(dish)] = true
			combined.append(dish)

	for prep in _controller.prepared_dishes:
		if prep != null and not seen.has(_dish_identity(prep)):
			seen[_dish_identity(prep)] = true
			combined.append(prep)

	return combined

func _dish_identity(dish: DishData) -> String:
	if dish == null:
		return ""
	if dish.uid != "":
		return dish.uid
	if dish.resource_path != "":
		return dish.resource_path
	return dish.display_name

func _sorted_recipes(prepared_counts: Dictionary) -> Array[DishData]:
	var filtered: Array[DishData] = []
	for dish in _collect_display_dishes():
		if _matches_dish_tab(dish, prepared_counts):
			filtered.append(dish)

	filtered.sort_custom(func(a: DishData, b: DishData) -> bool:
		var tier_a := _recipe_tier(a, prepared_counts)
		var tier_b := _recipe_tier(b, prepared_counts)
		if tier_a != tier_b:
			return tier_a < tier_b
		if tier_a == 0:
			var prep_a := int(prepared_counts.get(_dish_identity(a), 0))
			var prep_b := int(prepared_counts.get(_dish_identity(b), 0))
			if prep_a != prep_b:
				return prep_a > prep_b
		var unl_a := _is_recipe_unlocked(a)
		var unl_b := _is_recipe_unlocked(b)
		if unl_a != unl_b:
			return unl_a
		return _dish_name(a).naturalnocasecmp_to(_dish_name(b)) < 0
	)
	return filtered

## Cancels any active feed mode, shows the window, and refreshes all sections.
func open_window() -> void:
	if _controller != null and _controller.is_feeding:
		_controller.cancel_feed_selection()
	visible = true
	_hide_tooltip()
	_sync_tab_buttons()
	refresh()

## Hides the window, clears any tooltip, and emits `closed`.
func close_window() -> void:
	visible = false
	_hide_tooltip()
	closed.emit()

## Refreshes pot slots, pouches, apparatuses, recipes, inspector, and action buttons.
func refresh() -> void:
	_clamp_pot_slots_to_pouch()
	_refresh_pouch()
	_refresh_apparatus()
	_refresh_pot_slots()
	_refresh_recipes()
	_refresh_recipe_inspector()
	_sync_action_buttons()

func _clamp_pot_slots_to_pouch() -> void:
	if _pouch == null:
		_pot_slots.clear()
		_pot_committed = false
		return

	var avail: Dictionary = {}
	var next_slots: Array[IngredientData] = []
	for item in _pot_slots:
		if item == null:
			continue
		var used: int = int(avail.get(item, 0))
		if used < _pouch.count_for(item):
			next_slots.append(item)
			avail[item] = used + 1

	if next_slots.size() != _pot_slots.size():
		_pot_committed = false
	_pot_slots = next_slots

	if _selected_ingredient != null and _pouch.count_for(_selected_ingredient) <= 0:
		_selected_ingredient = null

func _refresh_pouch() -> void:
	if pouch_row == null:
		return
	_clear_container(pouch_row)
	_hide_tooltip()

	if _pouch == null:
		return

	var entries: Array[Dictionary] = []
	for entry in _pouch.entries():
		var item: IngredientData = entry.get("item") as IngredientData
		var count: int = int(entry.get("count", 0))
		if item == null or count <= 0:
			continue
		if _matches_ingredient_tab(item):
			entries.append(entry)

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var item_a := a.get("item") as IngredientData
		var item_b := b.get("item") as IngredientData
		var rem_a := maxi(0, int(a.get("count", 0)) - _count_in_pot(item_a))
		var rem_b := maxi(0, int(b.get("count", 0)) - _count_in_pot(item_b))
		if rem_a != rem_b:
			return rem_a > rem_b
		return _item_name(item_a).naturalnocasecmp_to(_item_name(item_b)) < 0
	)

	if entries.is_empty():
		_add_empty_label(pouch_row, "No ingredients in tab")
		return

	for entry in entries:
		var item: IngredientData = entry.get("item") as IngredientData
		var count: int = int(entry.get("count", 0))
		var staged_count := _count_in_pot(item)
		var remaining := maxi(0, count - staged_count)

		var btn := Button.new()
		btn.toggle_mode = true
		btn.button_pressed = (item == _selected_ingredient or staged_count > 0)
		btn.custom_minimum_size = Vector2(72, 72)
		btn.clip_contents = true

		var icon_rect := TextureRect.new()
		icon_rect.texture = item.icon if "icon" in item else null
		icon_rect.custom_minimum_size = SLOT_ICON_SIZE
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		btn.add_child(icon_rect)

		if item.id == &"pure_water":
			var ingredient_tag := Label.new()
			ingredient_tag.text = "INGREDIENT"
			ingredient_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ingredient_tag.set_anchors_preset(Control.PRESET_TOP_LEFT)
			ingredient_tag.offset_left = 3
			ingredient_tag.offset_top = 2
			ingredient_tag.add_theme_font_size_override("font_size", 8)
			ingredient_tag.add_theme_color_override("font_color", Color(0.45, 1.0, 0.88))
			ingredient_tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
			ingredient_tag.add_theme_constant_override("outline_size", 3)
			btn.add_child(ingredient_tag)

		var rem_lbl := Label.new()
		rem_lbl.text = "x%d" % remaining
		rem_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rem_lbl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		rem_lbl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		rem_lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
		rem_lbl.offset_right = -4
		rem_lbl.offset_bottom = -2
		rem_lbl.add_theme_font_size_override("font_size", 12)
		rem_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		rem_lbl.add_theme_constant_override("outline_size", 3)
		btn.add_child(rem_lbl)

		if staged_count > 0:
			var staged_lbl := Label.new()
			staged_lbl.text = "[%d]" % staged_count
			staged_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			staged_lbl.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			staged_lbl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			staged_lbl.grow_vertical = Control.GROW_DIRECTION_END
			staged_lbl.offset_right = -4
			staged_lbl.offset_top = 2
			staged_lbl.add_theme_font_size_override("font_size", 12)
			staged_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
			staged_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			staged_lbl.add_theme_constant_override("outline_size", 3)
			btn.add_child(staged_lbl)

		btn.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.pressed:
				if event.button_index == MOUSE_BUTTON_LEFT:
					_try_add_ingredient_to_pot(item)
					btn.accept_event()
				elif event.button_index == MOUSE_BUTTON_RIGHT:
					_remove_one_ingredient_from_pot(item)
					btn.accept_event()
		)
		btn.mouse_entered.connect(func():
			var tip := CookingController.format_ingredient_tooltip(item, count)
			tip += "\nLMB: +1 in pot | RMB: -1 from pot"
			_show_tooltip(tip, btn.global_position)
		)
		TooltipHoverFeedback.attach(btn, CookingController.format_ingredient_tooltip(item, count))
		btn.mouse_exited.connect(_hide_tooltip)
		pouch_row.add_child(btn)

func _count_in_pot(item: IngredientData) -> int:
	var c := 0
	for entry in _pot_slots:
		if entry == item:
			c += 1
	return c

func _pot_capacity() -> int:
	return maxi(1, pot_slot_count)

func _try_add_ingredient_to_pot(item: IngredientData) -> void:
	if item == null or _pouch == null:
		return
	if _pot_slots.size() >= _pot_capacity():
		return
	if _count_in_pot(item) >= _pouch.count_for(item):
		return
	_pot_committed = true
	_pot_slots.append(item)
	_selected_ingredient = item
	_recipe_prefill_incomplete = false
	if _controller != null:
		_controller.set_staged_pot(_pot_slots)
	_sync_selected_recipe_to_pot()
	refresh()

func _remove_one_ingredient_from_pot(item: IngredientData) -> void:
	var idx := _pot_slots.rfind(item)
	if idx == -1:
		return
	_pot_slots.remove_at(idx)
	_pot_committed = not _pot_slots.is_empty()
	_recipe_prefill_incomplete = false
	if _controller != null:
		_controller.set_staged_pot(_pot_slots)
	_sync_selected_recipe_to_pot()
	refresh()

func _sync_selected_recipe_to_pot() -> void:
	if _controller == null or _pot_slots.is_empty():
		return
	var preview: Dictionary = _controller.preview_pot(_pot_slots, _pot_capacity())
	_selected_recipe = preview.get("result_dish") as DishData
	if _selected_recipe != null:
		_select_apparatus_for_recipe(_selected_recipe)

func _get_apparatus_charge_map() -> Dictionary:
	if _apparatus_pouch == null:
		return {}
	if _apparatus_pouch.charges is Dictionary:
		return _apparatus_pouch.charges
	return {}

func _get_apparatus_def(key: Variant) -> CookingApparatusData:
	if key is CookingApparatusData:
		return key
	if _controller != null:
		return _controller.get_apparatus_def(key)
	if _apparatus_pouch != null and _apparatus_pouch.defs_by_id is Dictionary:
		var found := _apparatus_pouch.defs_by_id.get(key) as CookingApparatusData
		if found != null:
			return found
	return null

func _get_selected_apparatus_def() -> CookingApparatusData:
	if _selected_apparatus_id == &"":
		return null
	var def := _get_apparatus_def(_selected_apparatus_id)
	if def != null:
		return def
	return _get_apparatus_def(str(_selected_apparatus_id))

func _has_usable_apparatus_for_ui(dish: DishData = null) -> bool:
	if _controller == null:
		return false
	if dish != null and dish.required_apparatus != null:
		var required_id := dish.required_apparatus.apparatus_key()
		var selected := _get_selected_apparatus_def()
		return (
			selected != null
			and selected.apparatus_key() == required_id
			and _controller.has_apparatus_for_dish(dish)
		)
	if _controller.require_apparatus_to_cook:
		if _selected_apparatus_id == &"":
			return false
		var selected := _get_selected_apparatus_def()
		return selected != null and _controller.get_apparatus_charges(selected) > 0
	return true

func _refresh_apparatus() -> void:
	var charge_map := _get_apparatus_charge_map()

	if apparatus_option != null:
		apparatus_option.clear()
		var selected_idx := -1
		var i := 0
		for key in charge_map.keys():
			var charges := int(charge_map.get(key, 0))
			var def := _get_apparatus_def(key)
			var title := def.resolved_display_name() if def != null else str(key)
			var id_name := def.apparatus_key() if def != null else StringName(str(key))
			var charge_text := "Unlimited" if def != null and not def.uses_charges else str(charges)
			apparatus_option.add_item("%s (%s)" % [title, charge_text], i)
			apparatus_option.set_item_metadata(i, id_name)
			if id_name == _selected_apparatus_id:
				selected_idx = i
			i += 1

		if apparatus_option.item_count == 0:
			apparatus_option.add_item("No apparatus", 0)
			apparatus_option.set_item_disabled(0, true)
			_selected_apparatus_id = &""
		else:
			if selected_idx == -1:
				selected_idx = 0
			apparatus_option.select(selected_idx)
			var selected_meta: Variant = apparatus_option.get_item_metadata(selected_idx)
			_selected_apparatus_id = selected_meta as StringName if selected_meta is StringName else StringName(str(selected_meta))
			if _controller != null:
				_controller.set_selected_apparatus(_selected_apparatus_id)

	if fire_label != null and fire_label != pot_preview_label:
		if _selected_apparatus_id == &"":
			fire_label.text = "Charges: 0"
		else:
			var chg := int(charge_map.get(_selected_apparatus_id, charge_map.get(str(_selected_apparatus_id), 0)))
			var selected := _get_selected_apparatus_def()
			fire_label.text = "Charges: Unlimited" if selected != null and not selected.uses_charges else "Charges: %d" % chg

	if apparatus_row != null:
		_clear_container(apparatus_row)
		if charge_map.is_empty():
			_add_empty_label(apparatus_row, "No apparatus charges")
			return

		for key in charge_map.keys():
			var charges := int(charge_map.get(key, 0))
			var def := _get_apparatus_def(key)
			var title := def.resolved_display_name() if def != null else str(key)
			var icon: Texture2D = def.icon if def != null else null

			var charge_text := "Unlimited" if def != null and not def.uses_charges else "%d chg" % charges
			var slot := _build_icon_card(
				icon,
				"%s (%s)" % [title, charge_text],
				Vector2(118, 80),
				SLOT_ICON_SIZE
			)
			slot.mouse_entered.connect(func():
				var tip := CookingController.format_apparatus_tooltip(def, charges)
				_show_tooltip(tip, slot.global_position)
			)
			TooltipHoverFeedback.attach(slot, CookingController.format_apparatus_tooltip(def, charges))
			slot.mouse_exited.connect(_hide_tooltip)
			apparatus_row.add_child(slot)

func _refresh_pot_slots() -> void:
	if pot_slots_box == null:
		_refresh_pot_preview()
		return
	_clear_container(pot_slots_box)

	var capacity := _pot_capacity()
	for i in range(capacity):
		var item: IngredientData = _pot_slots[i] if i < _pot_slots.size() else null
		var slot := Button.new()
		slot.custom_minimum_size = Vector2(92, 82)

		if item != null:
			var card := _build_icon_content(
				item.icon,
				_item_name(item),
				SLOT_ICON_SIZE
			)
			card.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.modulate = Color(1.0, 1.0, 1.0, 1.0 if _pot_committed else 0.72)
			slot.add_child(card)
			slot.tooltip_text = "Click to remove %s" % _item_name(item)
			slot.pressed.connect(func():
				_remove_one_ingredient_from_pot(item)
			)
			slot.gui_input.connect(func(event: InputEvent):
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
					_remove_one_ingredient_from_pot(item)
					slot.accept_event()
			)
		else:
			slot.disabled = true
			var is_missing_recipe_ingredient := (
				_selected_recipe != null
				and i < mini(capacity, _selected_recipe.ingredients.size())
				and i >= _pot_slots.size()
			)
			if is_missing_recipe_ingredient:
				slot.text = "x"
				slot.tooltip_text = "Required by selected recipe"
				slot.add_theme_font_size_override("font_size", 28)
				slot.add_theme_color_override("font_disabled_color", Color(0.58, 0.60, 0.64))
			elif _selected_recipe != null:
				slot.text = "No ingredient\nrequired"
				slot.tooltip_text = "This recipe does not use an ingredient in this slot"
				slot.add_theme_font_size_override("font_size", 12)
				slot.add_theme_color_override("font_disabled_color", Color(0.55, 0.68, 0.72))
			else:
				slot.text = "Empty"

		pot_slots_box.add_child(slot)
		TooltipHoverFeedback.attach(slot)

	_refresh_pot_preview()

func _refresh_pot_preview() -> void:
	if pot_preview_label == null:
		return
	if _pot_slots.is_empty():
		pot_preview_label.text = "Pot: Empty"
		return

	var preview: Dictionary = _controller.preview_pot(_pot_slots, _pot_capacity()) if _controller != null else {}
	var matched := preview.get("matched") as DishData
	var locked_match := preview.get("locked_match") as DishData
	var result_dish := preview.get("result_dish") as DishData
	var is_fallback := bool(preview.get("is_fallback", false))
	var is_locked_upgrade := bool(preview.get("is_locked_upgrade", false))

	if matched != null:
		pot_preview_label.text = "Result: %s" % _dish_name(matched)
		return

	if is_locked_upgrade and result_dish != null:
		pot_preview_label.text = "Result: %s (use its skill button to apply and unlock)" % _dish_name(result_dish)
		return

	if is_fallback and result_dish != null:
		if locked_match != null:
			pot_preview_label.text = "Result: %s (Locked: %s)" % [_dish_name(result_dish), _dish_name(locked_match)]
		else:
			pot_preview_label.text = "Result: %s (Fallback)" % _dish_name(result_dish)
	else:
		pot_preview_label.text = "Result: Unknown mix"

func _get_fallback_dish() -> DishData:
	if fallback_dish != null:
		return fallback_dish
	if _controller != null:
		return _controller.fallback_dish
	return null

func _populate_pot_from_recipe(dish: DishData) -> void:
	_pot_slots.clear()
	_pot_committed = false
	_recipe_prefill_incomplete = false
	if dish == null or _pouch == null:
		return

	var needed_slots := maxi(_pot_capacity(), dish.ingredients.size())
	var temp_used: Dictionary = {}
	for entry in dish.ingredients:
		var item := entry as IngredientData
		if item == null:
			continue
		var used: int = int(temp_used.get(item, 0))
		if used < _pouch.count_for(item) and _pot_slots.size() < needed_slots:
			_pot_slots.append(item)
			temp_used[item] = used + 1
	if _controller != null:
		_recipe_prefill_incomplete = not _controller.has_ingredients_for_dish(dish)
	else:
		_recipe_prefill_incomplete = _pot_slots.size() < dish.ingredients.size()

func _make_recipe_card_style(tier: int, selected: bool, unlocked: bool = true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(4)
	match tier:
		0:
			sb.bg_color = Color(0.24, 0.21, 0.11, 0.95) if selected else Color(0.18, 0.16, 0.10, 0.88)
			sb.border_color = Color(1.0, 0.84, 0.18, 1.0)
			sb.set_border_width_all(3 if selected else 2)
		1:
			sb.bg_color = Color(0.22, 0.27, 0.32, 0.95) if selected else Color(0.15, 0.19, 0.24, 0.88)
			sb.border_color = Color(0.85, 0.92, 1.0, 0.85) if selected else Color(0.35, 0.42, 0.48, 0.5)
			sb.set_border_width_all(2 if selected else 1)
		_:
			sb.bg_color = Color(0.08, 0.09, 0.11, 0.78) if not unlocked else Color(0.10, 0.12, 0.14, 0.72)
			sb.border_color = Color(0.45, 0.32, 0.32, 0.55) if not unlocked else Color(0.28, 0.30, 0.34, 0.4)
			sb.set_border_width_all(1)
	return sb

func _format_dish_stats(dish: DishData, ingredients_override: Array = []) -> String:
	if dish == null:
		return ""
	var lines := PackedStringArray()
	var mods: Array[StatModifier] = dish.get_effective_modifiers(ingredients_override)
	var summary_lines := CookingController.format_modifiers_summary(mods, dish.base_stat_values)
	for s in summary_lines:
		if s != "":
			lines.append("• " + s)
	if lines.is_empty() and dish.notes != "":
		lines.append(dish.notes)
	return "\n".join(lines) if not lines.is_empty() else "No stat bonuses"

func _format_dish_ingredients_needed(dish: DishData) -> String:
	if dish == null:
		return "Ingredients: None"
	var req: Dictionary = {}
	var order: Array[IngredientData] = []
	for entry in dish.ingredients:
		var item := entry as IngredientData
		if item == null:
			continue
		if not req.has(item):
			order.append(item)
		req[item] = int(req.get(item, 0)) + 1

	var parts := PackedStringArray()
	for item in order:
		var need: int = int(req[item])
		var have: int = _pouch.count_for(item) if _pouch != null else 0
		parts.append("%s %d/%d" % [_item_name(item), have, need])

	if _controller != null and dish.required_apparatus != null:
		var app := dish.required_apparatus
		var need_chg := CookingController.get_dish_apparatus_cost(dish)
		var have_chg := _controller.get_apparatus_charges(app)
		parts.append("%s Unlimited" % app.resolved_display_name() if not app.uses_charges else "%s %d/%d chg" % [app.resolved_display_name(), have_chg, need_chg])
	if dish.required_hero_id != &"":
		parts.append("Hero: %s" % String(dish.required_hero_id).capitalize())
	if dish.output_ingredient != null:
		parts.append("Output: %s" % _item_name(dish.output_ingredient))

	return "Needs: " + (", ".join(parts) if not parts.is_empty() else "None")

func _refresh_recipe_inspector() -> void:
	if recipe_preview_panel == null:
		return
	var dish := _selected_recipe
	if dish == null:
		recipe_preview_panel.visible = false
		return

	var fb := _get_fallback_dish()
	var is_fb := (fb != null and dish == fb and (_controller == null or not _controller.recipes.has(dish)))
	var ing_override: Array = _pot_slots if (is_fb and not _pot_slots.is_empty()) else []
	var unlocked := _is_recipe_unlocked(dish) or _has_prepared_dish(dish)

	recipe_preview_panel.visible = true
	if recipe_preview_icon != null:
		recipe_preview_icon.texture = dish.icon
		recipe_preview_icon.visible = recipe_preview_icon.texture != null
		recipe_preview_icon.modulate = Color.WHITE if unlocked else Color(0.55, 0.55, 0.62, 0.85)
	if recipe_preview_name != null:
		recipe_preview_name.text = _dish_name(dish) if unlocked else "%s (Locked)" % _dish_name(dish)
	if recipe_preview_stats != null:
		var stats_text := _format_dish_stats(dish, ing_override)
		if not unlocked:
			if dish.required_hero_id != &"":
				stats_text += "\nRequires hero: %s." % String(dish.required_hero_id).capitalize()
			elif dish.required_tower_id != &"":
				stats_text += "\nRequires tower: %s." % String(dish.required_tower_id).capitalize()
			else:
				stats_text += "\nHint: Unlock via drops, events, or drafts."
		recipe_preview_stats.text = stats_text
	if recipe_preview_ingredients != null:
		recipe_preview_ingredients.text = _format_dish_ingredients_needed(dish)

func _format_dish_tooltip(dish: DishData) -> String:
	if dish == null:
		return ""
	var text := dish.get_tooltip_text()
	var is_prepared := _has_prepared_dish(dish)
	if not _is_recipe_unlocked(dish) and not is_prepared:
		var locked_reason := "Unlock via drops, events, or drafts"
		if dish.required_hero_id != &"":
			locked_reason = "Requires hero: %s" % String(dish.required_hero_id).capitalize()
		elif dish.required_tower_id != &"":
			locked_reason = "Requires tower: %s" % String(dish.required_tower_id).capitalize()
		text = "LOCKED RECIPE (%s)\n" % locked_reason + text
	var req := _format_dish_ingredients_needed(dish)
	if req != "" and text.find(req) == -1:
		text += "\n" + req
	return text

func _has_prepared_dish(dish: DishData) -> bool:
	if _controller == null or dish == null:
		return false
	var wanted := _dish_identity(dish)
	for prepared in _controller.prepared_dishes:
		if prepared != null and _dish_identity(prepared) == wanted:
			return true
	return false

func _refresh_recipes() -> void:
	if recipes_list == null:
		return
	_clear_container(recipes_list)
	_hide_tooltip()

	if _controller == null:
		_add_empty_label(recipes_list, "No recipes configured")
		return

	var prepared_counts: Dictionary = {}
	for prep in _controller.prepared_dishes:
		if prep != null:
			var identity := _dish_identity(prep)
			prepared_counts[identity] = int(prepared_counts.get(identity, 0)) + 1

	var dishes := _sorted_recipes(prepared_counts)
	if dishes.is_empty():
		_add_empty_label(recipes_list, "No dishes in tab")
		return

	for dish in dishes:
		var unlocked := _is_recipe_unlocked(dish)
		var tier := _recipe_tier(dish, prepared_counts)
		var cooked_count := int(prepared_counts.get(_dish_identity(dish), 0))
		var is_selected := dish == _selected_recipe

		var btn := Button.new()
		btn.set_meta(&"dish_uid", dish.uid)
		btn.toggle_mode = true
		btn.button_pressed = is_selected
		btn.custom_minimum_size = Vector2(0, 94)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var style := _make_recipe_card_style(tier, is_selected, unlocked or cooked_count > 0)
		btn.add_theme_stylebox_override("normal", style)
		btn.add_theme_stylebox_override("hover", style)
		btn.add_theme_stylebox_override("pressed", style)
		btn.add_theme_stylebox_override("disabled", style)

		if not unlocked and cooked_count == 0:
			btn.modulate = Color(0.45, 0.45, 0.50, 0.68)
		elif tier == 2:
			btn.modulate = Color(0.55, 0.58, 0.62, 0.72)
		else:
			btn.modulate = Color.WHITE

		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 10
		row.offset_right = -10
		row.offset_top = 6
		row.offset_bottom = -16
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 10)
		btn.add_child(row)

		if dish.icon != null:
			var icon_rect := TextureRect.new()
			icon_rect.texture = dish.icon
			icon_rect.custom_minimum_size = RECIPE_ICON_SIZE
			icon_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(icon_rect)

		var text_box := VBoxContainer.new()
		text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_box.alignment = BoxContainer.ALIGNMENT_CENTER
		text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(text_box)

		var name_lbl := Label.new()
		name_lbl.text = _dish_name(dish) if (unlocked or cooked_count > 0) else "LOCKED: %s" % _dish_name(dish)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_box.add_child(name_lbl)

		var req_lbl := Label.new()
		req_lbl.text = "Prepared x%d — %s" % [cooked_count, _format_dish_ingredients_needed(dish)] if cooked_count > 0 else _format_dish_ingredients_needed(dish)
		req_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		req_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		req_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		req_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_box.add_child(req_lbl)

		if tier == 0:
			var prepared_lbl := Label.new()
			prepared_lbl.text = "PREPARED"
			prepared_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			prepared_lbl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
			prepared_lbl.grow_horizontal = Control.GROW_DIRECTION_END
			prepared_lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
			prepared_lbl.offset_left = 6
			prepared_lbl.offset_bottom = -2
			prepared_lbl.add_theme_font_size_override("font_size", 11)
			prepared_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.72))
			prepared_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			prepared_lbl.add_theme_constant_override("outline_size", 3)
			btn.add_child(prepared_lbl)
		elif not unlocked:
			var lock_lbl := Label.new()
			lock_lbl.text = "LOCKED"
			lock_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lock_lbl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
			lock_lbl.grow_horizontal = Control.GROW_DIRECTION_END
			lock_lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
			lock_lbl.offset_left = 6
			lock_lbl.offset_bottom = -2
			lock_lbl.add_theme_font_size_override("font_size", 11)
			lock_lbl.add_theme_color_override("font_color", Color(0.95, 0.55, 0.55))
			lock_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			lock_lbl.add_theme_constant_override("outline_size", 3)
			btn.add_child(lock_lbl)
		elif tier == 1:
			var cook_lbl := Label.new()
			cook_lbl.text = "COOKABLE"
			cook_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cook_lbl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
			cook_lbl.grow_horizontal = Control.GROW_DIRECTION_END
			cook_lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
			cook_lbl.offset_left = 6
			cook_lbl.offset_bottom = -2
			cook_lbl.add_theme_font_size_override("font_size", 11)
			cook_lbl.add_theme_color_override("font_color", Color(0.55, 1.0, 0.65))
			cook_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			cook_lbl.add_theme_constant_override("outline_size", 3)
			btn.add_child(cook_lbl)

		if cooked_count > 0:
			var cooked_lbl := Label.new()
			cooked_lbl.text = "x%d" % cooked_count
			cooked_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cooked_lbl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
			cooked_lbl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			cooked_lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
			cooked_lbl.offset_right = -6
			cooked_lbl.offset_bottom = -2
			cooked_lbl.add_theme_font_size_override("font_size", 11)
			cooked_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
			cooked_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			cooked_lbl.add_theme_constant_override("outline_size", 3)
			btn.add_child(cooked_lbl)

		btn.pressed.connect(func():
			recipe_selected.emit(dish)
			_selected_recipe = dish
			if unlocked:
				_populate_pot_from_recipe(dish)
				_select_apparatus_for_recipe(dish)
			refresh()
		)
		btn.mouse_entered.connect(func():
			_show_tooltip(_format_dish_tooltip(dish), btn.global_position)
		)
		TooltipHoverFeedback.attach(btn, _format_dish_tooltip(dish))
		btn.mouse_exited.connect(_hide_tooltip)
		recipes_list.add_child(btn)

func get_recipe_button_by_uid(dish_uid: String) -> Button:
	if recipes_list == null:
		return null
	for child in recipes_list.get_children():
		if child is Button and str((child as Button).get_meta(&"dish_uid", "")) == dish_uid:
			return child as Button
	return null

func _select_apparatus_for_recipe(dish: DishData) -> void:
	if dish == null or dish.required_apparatus == null or apparatus_option == null:
		return
	var wanted_id := dish.required_apparatus.apparatus_key()
	for index in apparatus_option.item_count:
		var meta: Variant = apparatus_option.get_item_metadata(index)
		var item_id := meta as StringName if meta is StringName else StringName(str(meta))
		if item_id == wanted_id:
			apparatus_option.select(index)
			_on_apparatus_option_selected(index)
			return

func _can_cook_current_selection() -> bool:
	if _controller == null:
		return false
	if _recipe_prefill_incomplete:
		return false
	if not _pot_slots.is_empty():
		var preview: Dictionary = _controller.preview_pot(_pot_slots, _pot_capacity())
		var result_dish := preview.get("result_dish") as DishData
		var locked_upgrade := bool(preview.get("is_locked_upgrade", false))
		return bool(preview.get("can_cook", false)) and (locked_upgrade or _has_usable_apparatus_for_ui(result_dish))
	if _selected_recipe != null:
		return (
			_selected_recipe.output_ingredient != null
			and _is_recipe_unlocked(_selected_recipe)
			and _controller.can_cook_dish(_selected_recipe)
			and _has_usable_apparatus_for_ui(_selected_recipe)
		)
	return false

func _sync_action_buttons() -> void:
	if add_button != null:
		add_button.visible = false

	if cook_button != null:
		cook_button.disabled = not _can_cook_current_selection()
		cook_button.text = ("PREPARE %s" % _selected_recipe.output_ingredient.display_name.to_upper()) if _pot_slots.is_empty() and _selected_recipe != null and _selected_recipe.output_ingredient != null else "COOK SELECTED INGREDIENTS"

	if status_label != null:
		var inspect_dish := _selected_recipe
		if not _pot_slots.is_empty():
			var preview: Dictionary = _controller.preview_pot(_pot_slots, _pot_capacity()) if _controller != null else {}
			var result_dish := preview.get("result_dish") as DishData
			var locked_match := preview.get("locked_match") as DishData
			var is_fallback := bool(preview.get("is_fallback", false))
			var is_locked_upgrade := bool(preview.get("is_locked_upgrade", false))
			var missing_app := bool(preview.get("missing_apparatus", false)) or not _has_usable_apparatus_for_ui(result_dish)
			if is_locked_upgrade and result_dish != null:
				status_label.text = "%s — cook, then use its skill button to apply and unlock." % _dish_name(result_dish)
			elif missing_app:
				status_label.text = "Select an available cooking apparatus."
			elif is_fallback and locked_match != null and result_dish != null:
				status_label.text = "%s is locked — pot will cook %s." % [_dish_name(locked_match), _dish_name(result_dish)]
			elif result_dish != null:
				status_label.text = "Result: %s" % _dish_name(result_dish)
			else:
				status_label.text = "No matching recipe."
		elif inspect_dish != null:
			if not _is_recipe_unlocked(inspect_dish) and not _has_prepared_dish(inspect_dish):
				status_label.text = "%s is locked — find its recipe drop first." % _dish_name(inspect_dish)
			elif not _has_usable_apparatus_for_ui(inspect_dish):
				status_label.text = "Select an available cooking apparatus to cook %s." % _dish_name(inspect_dish)
			else:
				status_label.text = "%s — %s" % [_dish_name(inspect_dish), _format_dish_ingredients_needed(inspect_dish)]
		else:
			status_label.text = "Select a recipe to inspect it, or stage ingredients to cook."

func _on_apparatus_option_selected(index: int) -> void:
	if apparatus_option == null:
		return
	var meta: Variant = apparatus_option.get_item_metadata(index)
	if meta is StringName:
		_selected_apparatus_id = meta
	elif meta != null:
		_selected_apparatus_id = StringName(str(meta))
	else:
		_selected_apparatus_id = &""
	if _controller != null:
		_controller.set_selected_apparatus(_selected_apparatus_id)
	apparatus_selected.emit(_selected_apparatus_id)
	_refresh_apparatus()

func _on_cook_pressed() -> void:
	if _controller == null or not _can_cook_current_selection():
		return

	var cooked_ok := false
	if not _pot_slots.is_empty():
		var preview: Dictionary = _controller.preview_pot(_pot_slots, _pot_capacity())
		var result_dish := preview.get("result_dish") as DishData
		var locked_upgrade := bool(preview.get("is_locked_upgrade", false))
		if not bool(preview.get("can_cook", false)) or (not locked_upgrade and not _has_usable_apparatus_for_ui(result_dish)):
			return
		var used_app := _get_selected_apparatus_def()
		cooked_ok = (_controller.cook_ingredients(_pot_slots, used_app) != null)
	elif _selected_recipe != null:
		if not _is_recipe_unlocked(_selected_recipe) or not _controller.can_cook_dish(_selected_recipe) or not _has_usable_apparatus_for_ui(_selected_recipe):
			return
		cooked_ok = _controller.cook_dish(_selected_recipe)

	if cooked_ok:
		_pot_slots.clear()
		_pot_committed = false
		_recipe_prefill_incomplete = false
		refresh()

func _on_pouch_changed(_counts: Dictionary) -> void:
	if visible:
		refresh()

func _on_apparatus_changed(_charges: Dictionary) -> void:
	if visible:
		refresh()

func _on_dishes_changed(_dishes: Array[DishData]) -> void:
	if visible:
		refresh()

func _on_recipes_changed(_recipes: Array[DishData]) -> void:
	if visible:
		_refresh_recipes()
		_refresh_recipe_inspector()
		_sync_action_buttons()

func _on_dish_pouch_changed(_unlocked_ids: Array[StringName]) -> void:
	if visible:
		_refresh_recipes()
		_refresh_recipe_inspector()
		_sync_action_buttons()

func _build_icon_content(icon: Texture2D, caption: String, icon_size: Vector2) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 4)

	var icon_rect := TextureRect.new()
	icon_rect.texture = icon
	icon_rect.custom_minimum_size = icon_size
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(icon_rect)

	var lbl := Label.new()
	lbl.text = caption
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lbl)

	return box

func _build_icon_card(
	icon: Texture2D,
	caption: String,
	card_size: Vector2,
	icon_size: Vector2
) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = card_size
	panel.add_child(_build_icon_content(icon, caption, icon_size))
	return panel

func _clear_container(container: Container) -> void:
	if container == null:
		return
	for child in container.get_children():
		child.queue_free()

func _add_empty_label(container: Container, text: String) -> void:
	if container == null:
		return
	var lbl := Label.new()
	lbl.text = text
	lbl.modulate = Color(0.75, 0.78, 0.82, 0.85)
	container.add_child(lbl)

func _show_tooltip(text: String, anchor_global_pos: Vector2) -> void:
	if tooltip_panel == null or tooltip_label == null or text == "":
		return
	tooltip_label.text = text
	tooltip_panel.visible = true
	tooltip_panel.reset_size()

	var vp_size := get_viewport().get_visible_rect().size if get_viewport() != null else Vector2(1280, 720)
	var pos := anchor_global_pos + Vector2(12.0, -tooltip_panel.size.y - 8.0)
	if pos.y < 8.0:
		pos.y = anchor_global_pos.y + 12.0
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp_size.x - tooltip_panel.size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vp_size.y - tooltip_panel.size.y - 8.0))
	tooltip_panel.global_position = pos

func _hide_tooltip() -> void:
	if tooltip_panel != null:
		tooltip_panel.visible = false

func _dish_name(dish: DishData) -> String:
	if dish == null:
		return "Dish"
	if dish.display_name != "":
		return dish.display_name
	return dish.resource_name if dish.resource_name != "" else "Dish"

func _item_name(item: IngredientData) -> String:
	if item == null:
		return "Ingredient"
	if item.display_name != "":
		return item.display_name
	return item.resource_name if item.resource_name != "" else "Ingredient"
