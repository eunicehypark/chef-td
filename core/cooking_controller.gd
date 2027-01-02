## Coordinates recipe unlocks, pot matching, cooking/rollback, apparatus charge checks, and dish feeding.
class_name CookingController
extends Node

signal dishes_changed(dishes: Array[DishData])
signal recipes_changed(recipes: Array[DishData])
signal feed_mode_changed(active: bool, dish: DishData)
signal dish_fed(dish: DishData, target: Node)
signal catalogs_changed()
signal recipe_unlocked(dish: DishData)

var _pouch: IngredientPouch
var _apparatus_pouch: ApparatusPouch
var _dish_pouch: DishPouch
var _run_state: RunState
var _world: Node
var _hero_getter: Callable = Callable()
var _hero_node_getter: Callable = Callable()
var _notify: Callable = Callable()
var _bound_window: CookingWindow = null

var dish_catalog: DishCatalog = null
var apparatus_catalog: ApparatusCatalog = null
var ingredient_catalog: IngredientCatalog = null

var recipes: Array[DishData] = []
var apparatuses: Array[CookingApparatusData] = []
var ingredients: Array[IngredientData] = []

var unlocked_recipe_keys: Dictionary = {}
var require_unlock_for_pot_match: bool = true
var require_apparatus_to_cook: bool = true

var prepared_dishes: Array[DishData] = []
var pending_feed_dish: DishData = null
var selected_apparatus_id: StringName = &""
var staged_pot: Array[IngredientData] = []
var fallback_dish: DishData = null

## Prepared testing dishes which are intentionally not consumed on feed.
var _debug_infinite_dishes: Array[DishData] = []

var is_feeding: bool:
	get:
		return pending_feed_dish != null

func bind_window(window: CookingWindow) -> void:
	if _bound_window != null and is_instance_valid(_bound_window):
		var old_app_cb := Callable(self, "on_window_apparatus_selected")
		if _bound_window.has_signal(&"apparatus_selected") and _bound_window.apparatus_selected.is_connected(old_app_cb):
			_bound_window.apparatus_selected.disconnect(old_app_cb)

	_bound_window = window
	if _bound_window == null or not is_instance_valid(_bound_window):
		return

	var app_cb := Callable(self, "on_window_apparatus_selected")
	if _bound_window.has_signal(&"apparatus_selected") and not _bound_window.apparatus_selected.is_connected(app_cb):
		_bound_window.apparatus_selected.connect(app_cb)


func on_window_apparatus_selected(apparatus_id: StringName) -> void:
	set_selected_apparatus(apparatus_id)

func bind_pouch(pouch: IngredientPouch) -> void:
	_pouch = pouch

func bind_apparatus_pouch(apparatus_pouch: ApparatusPouch) -> void:
	_apparatus_pouch = apparatus_pouch
	_sync_apparatus_defs()

func bind_dish_pouch(dish_pouch: DishPouch, seed_defaults: bool = true) -> void:
	if _dish_pouch != null:
		var old_cb := Callable(self, "_on_dish_pouch_changed")
		if _dish_pouch.changed.is_connected(old_cb):
			_dish_pouch.changed.disconnect(old_cb)

	_dish_pouch = dish_pouch
	if _dish_pouch != null:
		var cb := Callable(self, "_on_dish_pouch_changed")
		if not _dish_pouch.changed.is_connected(cb):
			_dish_pouch.changed.connect(cb)
		_merge_pouch_dishes_into_recipes()

	if seed_defaults:
		seed_default_recipes()

	recipes_changed.emit(recipes.duplicate())

func bind_world(world: Node, hero_getter: Callable = Callable(), notify: Callable = Callable()) -> void:
	_world = world
	_hero_getter = hero_getter
	_notify = notify

func bind_run_state(run_state: RunState) -> void:
	_run_state = run_state

func bind_hero_node_getter(hero_getter: Callable) -> void:
	_hero_node_getter = hero_getter

func bind_context(
	pouch: IngredientPouch,
	apparatus_pouch: ApparatusPouch,
	world: Node,
	hero_getter: Callable = Callable(),
	notify: Callable = Callable(),
	new_recipes: Array[DishData] = [],
	new_fallback: DishData = null,
	dish_pouch: DishPouch = null
) -> void:
	bind_pouch(pouch)
	bind_apparatus_pouch(apparatus_pouch)
	if dish_pouch != null:
		bind_dish_pouch(dish_pouch, false)
	bind_world(world, hero_getter, notify)
	if not new_recipes.is_empty():
		set_recipes(new_recipes)
	if new_fallback != null:
		fallback_dish = new_fallback

func bind_catalogs(
	new_dishes: DishCatalog,
	new_apparatuses: ApparatusCatalog,
	new_ingredients: IngredientCatalog
) -> void:
	dish_catalog = new_dishes
	apparatus_catalog = new_apparatuses
	ingredient_catalog = new_ingredients

	recipes.clear()
	if dish_catalog != null:
		recipes = dish_catalog.get_dishes()

	apparatuses.clear()
	if apparatus_catalog != null:
		apparatuses = apparatus_catalog.get_all()

	ingredients.clear()
	if ingredient_catalog != null:
		for item in ingredient_catalog.ingredients:
			if item != null and not ingredients.has(item):
				ingredients.append(item)

	if _dish_pouch != null:
		_merge_pouch_dishes_into_recipes()
		seed_default_recipes()

	_sync_apparatus_defs()
	catalogs_changed.emit()
	recipes_changed.emit(recipes.duplicate())

func set_recipes(new_recipes: Array[DishData]) -> void:
	recipes.clear()
	for r in new_recipes:
		if r != null and not recipes.has(r):
			recipes.append(r)
	recipes_changed.emit(recipes.duplicate())

func seed_default_recipes() -> void:
	if dish_catalog == null:
		return
	var changed_any := false
	for dish in dish_catalog.get_default_unlocked_dishes():
		if unlock_recipe(dish, false):
			changed_any = true
	if changed_any:
		recipes_changed.emit(recipes.duplicate())

func is_recipe_unlocked(dish: DishData) -> bool:
	if dish == null:
		return false
	if dish.required_tower_id != &"" and not _has_required_tower(dish.required_tower_id):
		return false
	if dish.is_skill_upgrade_dish():
		if _dish_pouch != null and _dish_pouch.has_dish(dish):
			return true
		if _run_state != null:
			for skill_id in dish.get_upgrade_skill_ids():
				if bool(_run_state.unlocked_skill_ids.get(skill_id, false)):
					return true
		var hero_value: Variant = _hero_node_getter.call() if _hero_node_getter.is_valid() else null
		if hero_value is Node and hero_value.has_method("has_dish_upgrade"):
			return bool(hero_value.call("has_dish_upgrade", dish))
		return false
	if dish.required_hero_id != &"":
		return _current_hero_id() == dish.required_hero_id
	if dish.unlocked_by_default:
		return true
	if _dish_pouch != null and _dish_pouch.has_dish(dish):
		return true
	var key := _recipe_key(dish)
	return key != "" and unlocked_recipe_keys.has(key)

func _has_required_tower(tower_id: StringName) -> bool:
	if tower_id == &"":
		return true
	var board_ref := _world as Board
	if board_ref == null and _world != null and "board" in _world:
		board_ref = _world.get("board") as Board
	if board_ref != null:
		for tower_data in board_ref.tower_inventory:
			if tower_data != null and tower_data.id == tower_id:
				return true
		for row in range(board_ref.towers_by_row.size()):
			var tower_node := board_ref.get_lane_tower(row)
			if tower_node == null:
				continue
			var tower_data := tower_node.get_meta("tower_data", null) as TowerData
			if tower_data == null and "tower_data" in tower_node:
				tower_data = tower_node.get("tower_data") as TowerData
			if tower_data != null and tower_data.id == tower_id:
				return true
	if _run_state != null:
		for tower_data in _run_state.tower_inventory:
			if tower_data != null and tower_data.id == tower_id:
				return true
		for snapshot in _run_state.placed_tower_snapshots:
			if snapshot is Dictionary:
				var tower_data := snapshot.get("data") as TowerData
				if tower_data != null and tower_data.id == tower_id:
					return true
	return false

func _current_hero_id() -> StringName:
	if not _hero_getter.is_valid():
		return &""
	var hero_value: Variant = _hero_getter.call()
	if hero_value is Node:
		var hero_node := hero_value as Node
		if "hero_id" in hero_node:
			return StringName(str(hero_node.get("hero_id")))
		return StringName(str(hero_node.name).to_snake_case())
	return StringName(str(hero_value))

func _hero_can_use_recipe(dish: DishData) -> bool:
	return dish != null and (dish.required_hero_id == &"" or _current_hero_id() == dish.required_hero_id)

func unlock_recipe(dish: DishData, notify: bool = true, upgrade_target: Node = null) -> bool:
	if dish == null:
		return false
	if dish.is_skill_upgrade_dish() and not _can_unlock_upgrade_recipe(dish, upgrade_target):
		return false
	var key := _recipe_key(dish)
	if key == "":
		return false

	var already_known := is_recipe_unlocked(dish)
	unlocked_recipe_keys[key] = true

	var added_to_pouch := false
	if _dish_pouch != null:
		added_to_pouch = _dish_pouch.add_dish(dish)

	var added_to_list := false
	if not recipes.has(dish):
		recipes.append(dish)
		added_to_list = true

	if not already_known or added_to_pouch or added_to_list:
		recipes_changed.emit(recipes.duplicate())
		if notify and not already_known:
			recipe_unlocked.emit(dish)
			_push_notify("Unlocked recipe: %s!" % _dish_name(dish))
		return true
	return false

func _can_unlock_upgrade_recipe(dish: DishData, target: Node = null) -> bool:
	if dish == null or not dish.is_skill_upgrade_dish():
		return false
	if _run_state != null:
		for skill_id in dish.get_upgrade_skill_ids():
			if bool(_run_state.unlocked_skill_ids.get(skill_id, false)):
				return true
	return _has_applied_dish_upgrade(dish, target)

func unlock_upgrade_recipes_for_skill(skill_id: StringName) -> void:
	if skill_id == &"" or _run_state == null or not bool(_run_state.unlocked_skill_ids.get(skill_id, false)):
		return
	for dish in recipes:
		if dish != null and dish.supports_skill_upgrade(skill_id):
			unlock_recipe(dish, true)

func _has_applied_dish_upgrade(dish: DishData, target: Node = null) -> bool:
	if dish == null or not dish.is_skill_upgrade_dish():
		return false
	if target != null and is_instance_valid(target) and target.has_method("has_dish_upgrade"):
		return bool(target.call("has_dish_upgrade", dish))
	var hero_value: Variant = _hero_node_getter.call() if _hero_node_getter.is_valid() else null
	return hero_value is Node and hero_value.has_method("has_dish_upgrade") and bool(hero_value.call("has_dish_upgrade", dish))

func unlock_recipe_by_id(id_or_uid: Variant, notify: bool = true) -> bool:
	var dish := find_recipe_by_id(id_or_uid)
	return unlock_recipe(dish, notify)

func grant_recipe_unlock(dish_or_id: Variant, notify: bool = true, source: StringName = &"") -> bool:
	var dish: DishData = dish_or_id as DishData if dish_or_id is DishData else find_recipe_by_id(dish_or_id)
	if dish == null:
		push_warning("CookingController: unknown recipe unlock '%s' (source=%s)." % [str(dish_or_id), String(source)])
		return false
	return unlock_recipe(dish, notify)

func find_recipe_by_id(id_or_uid: Variant) -> DishData:
	if id_or_uid == null:
		return null
	var target := str(id_or_uid)
	if target == "":
		return null

	if dish_catalog != null:
		var from_catalog := dish_catalog.find_by_id(StringName(target))
		if from_catalog != null:
			return from_catalog

	var pool: Array[DishData] = dish_catalog.get_dishes() if dish_catalog != null else recipes
	for dish in pool:
		if dish == null:
			continue
		if _recipe_key(dish) == target or dish.resource_name == target:
			return dish
	return null

func _merge_pouch_dishes_into_recipes() -> void:
	if _dish_pouch == null:
		return
	for dish in _dish_pouch.entries():
		if dish == null:
			continue
		var k := String(_dish_pouch.key_for(dish))
		if k != "":
			unlocked_recipe_keys[k] = true
		if not recipes.has(dish):
			recipes.append(dish)

func _on_dish_pouch_changed(_unlocked_ids: Array[StringName]) -> void:
	_merge_pouch_dishes_into_recipes()
	recipes_changed.emit(recipes.duplicate())

func _recipe_key(dish: DishData) -> String:
	if dish == null:
		return ""
	if _dish_pouch != null:
		var pk := String(_dish_pouch.key_for(dish))
		if pk != "":
			return pk
	if dish.uid != "":
		return dish.uid
	if dish.resource_path != "":
		return dish.resource_path
	if dish.display_name != "":
		return dish.display_name
	return dish.resource_name

func get_apparatus_def(id_or_key: Variant) -> CookingApparatusData:
	if id_or_key == null:
		return null
	if id_or_key is CookingApparatusData:
		return id_or_key

	var key_name := id_or_key as StringName if id_or_key is StringName else StringName(str(id_or_key))
	if _apparatus_pouch != null and _apparatus_pouch.defs_by_id is Dictionary:
		var found := _apparatus_pouch.defs_by_id.get(key_name) as CookingApparatusData
		if found == null:
			found = _apparatus_pouch.defs_by_id.get(str(key_name)) as CookingApparatusData
		if found != null:
			return found

	if apparatus_catalog != null:
		return apparatus_catalog.get_by_id(key_name)
	return null

func get_ingredient_def(id_or_key: Variant) -> IngredientData:
	if id_or_key == null:
		return null
	if id_or_key is IngredientData:
		return id_or_key

	var key_name := id_or_key as StringName if id_or_key is StringName else StringName(str(id_or_key))
	if ingredient_catalog != null:
		return ingredient_catalog.get_by_id(key_name)
	return null

func set_selected_apparatus(apparatus_id: StringName) -> void:
	selected_apparatus_id = apparatus_id

func set_staged_pot(slots: Array[IngredientData]) -> void:
	staged_pot.clear()
	for item in slots:
		if item != null:
			staged_pot.append(item)

func get_apparatus_charges(apparatus: CookingApparatusData) -> int:
	if apparatus == null or _apparatus_pouch == null:
		return 0
	return _apparatus_pouch.get_charges(apparatus)

func has_any_apparatus_charges() -> bool:
	if _apparatus_pouch == null:
		return false
	for apparatus in _apparatus_pouch.defs_by_id.values():
		var def := apparatus as CookingApparatusData
		if def != null and not def.uses_charges:
			return true
	if _apparatus_pouch.charges is Dictionary:
		for v in _apparatus_pouch.charges.values():
			if int(v) > 0:
				return true
	return false

func find_matching_recipe(offered: Array[IngredientData], ignore_unlock: bool = false) -> DishData:
	var offered_counts := _count_ingredients(offered)
	if offered_counts.is_empty():
		return null

	for dish in recipes:
		if dish == null:
			continue
		if not _hero_can_use_recipe(dish):
			continue
		if not ignore_unlock and require_unlock_for_pot_match and not is_recipe_unlocked(dish):
			continue
		var req_counts := _count_ingredients(dish.ingredients)
		if _dicts_equal(req_counts, offered_counts):
			return dish
	return null

func preview_pot(slots: Array[IngredientData], pot_capacity: int) -> Dictionary:
	var matched := find_matching_recipe(slots)
	var locked_match := find_matching_recipe(slots, true) if matched == null else null
	if locked_match == matched:
		locked_match = null
	var locked_upgrade := locked_match != null and locked_match.is_skill_upgrade_dish()
	var result_dish := matched if matched != null else (locked_match if locked_upgrade else fallback_dish)
	var can_cook := false
	var missing_apparatus := false
	var missing_ingredients := false

	if result_dish != null:
		missing_ingredients = not has_ingredients_for_dish(result_dish)
		var dish_app: CookingApparatusData = result_dish.required_apparatus
		if dish_app != null and not locked_upgrade:
			missing_apparatus = not has_apparatus_for_dish(result_dish)
		elif require_apparatus_to_cook and not locked_upgrade:
			var sel_app := get_apparatus_def(selected_apparatus_id) if selected_apparatus_id != &"" else null
			if sel_app != null:
				missing_apparatus = not _apparatus_pouch.has_charges(sel_app)
			else:
				missing_apparatus = not has_any_apparatus_charges()
		can_cook = not missing_ingredients and not missing_apparatus

	return {
		"is_empty": slots.is_empty(),
		"is_full": slots.size() >= maxi(1, pot_capacity),
		"matched": matched,
		"locked_match": locked_match,
		"result_dish": result_dish,
		"is_fallback": matched == null and result_dish != null and not locked_upgrade,
		"is_locked_upgrade": locked_upgrade,
		"can_cook": can_cook,
		"missing_ingredients": missing_ingredients,
		"missing_apparatus": missing_apparatus,
	}

func _bake_dish_for_run(
	template: DishData,
	ingredients_source: Array,
	is_fallback: bool
) -> DishData:
	if template == null:
		return null

	var baked := template.duplicate(false) as DishData
	var baked_ingredients: Array[IngredientData] = []
	var composed_mods: Array[StatModifier] = []

	for entry in ingredients_source:
		var item := entry as IngredientData
		if item == null:
			continue
		baked_ingredients.append(item)
		for mod in item.modifiers:
			if mod != null:
				composed_mods.append(mod.duplicate(true) as StatModifier)

	if not is_fallback:
		for mod in template.modifiers:
			if mod != null:
				composed_mods.append(mod.duplicate(true) as StatModifier)

	baked.ingredients = baked_ingredients
	baked.modifiers = composed_mods
	baked.is_fallback_dish = is_fallback
	baked.mark_baked()
	return baked

func cook_ingredients(
	offered: Array[IngredientData],
	apparatus: CookingApparatusData = null
) -> DishData:
	if _pouch == null or offered.is_empty():
		return null

	var matched := find_matching_recipe(offered)
	var locked_match := find_matching_recipe(offered, true) if matched == null else null
	var locked_upgrade := locked_match != null and locked_match.is_skill_upgrade_dish()
	var is_fallback := matched == null and not locked_upgrade
	var result_dish := matched if matched != null else (locked_match if locked_upgrade else fallback_dish)
	if result_dish == null:
		_push_notify("No matching recipe and no fallback dish configured.")
		return null

	var used_apparatus: CookingApparatusData = apparatus
	if matched != null and matched.required_apparatus != null:
		var required_apparatus := matched.required_apparatus
		if used_apparatus != null and used_apparatus.apparatus_key() != required_apparatus.apparatus_key():
			_push_notify("%s requires a %s." % [_dish_name(matched), required_apparatus.resolved_display_name()])
			return null
		used_apparatus = required_apparatus
	if used_apparatus == null and matched != null:
		used_apparatus = matched.required_apparatus
	elif used_apparatus == null and is_fallback:
		used_apparatus = result_dish.required_apparatus
	if used_apparatus == null and selected_apparatus_id != &"":
		used_apparatus = get_apparatus_def(selected_apparatus_id)

	if used_apparatus == null and require_apparatus_to_cook and not locked_upgrade:
		_push_notify("No apparatus available to cook.")
		return null

	var app_cost: int = 0
	if used_apparatus != null and not locked_upgrade:
		app_cost = get_dish_apparatus_cost(matched) if matched != null else used_apparatus.effective_cook_cost()
	if locked_upgrade:
		used_apparatus = null
		app_cost = 0
	if not _consume_cooking_costs(offered, used_apparatus, app_cost):
		return null
	var consumed: Array[IngredientData] = offered.duplicate()

	var baked_dish := _bake_dish_for_run(result_dish, consumed, is_fallback)
	staged_pot.clear()
	prepared_dishes.append(baked_dish)
	dishes_changed.emit(prepared_dishes.duplicate())
	if locked_upgrade:
		_push_notify("Cooked %s. Use its skill button to apply the upgrade and unlock the recipe." % _dish_name(baked_dish))
	elif is_fallback and locked_match != null:
		_push_notify("%s is locked — cooked %s instead!" % [_dish_name(locked_match), _dish_name(baked_dish)])
	else:
		_push_notify("Cooked %s!" % _dish_name(baked_dish))
	return baked_dish

func _sync_apparatus_defs() -> void:
	if apparatus_catalog == null or _apparatus_pouch == null:
		return
	for app in apparatus_catalog.get_all():
		if app == null:
			continue
		var key := app.apparatus_key()
		if key != &"":
			_apparatus_pouch.defs_by_id[key] = app
			if not app.uses_charges and not _apparatus_pouch.charges.has(key):
				_apparatus_pouch.charges[key] = 0

func _count_ingredients(items: Array) -> Dictionary:
	var counts: Dictionary = {}
	for entry in items:
		var item := entry as IngredientData
		if item == null:
			continue
		counts[item] = int(counts.get(item, 0)) + 1
	return counts

## Consumes a cooking transaction atomically, restoring ingredients and charges on failure.
func _consume_cooking_costs(items: Array, apparatus: CookingApparatusData, apparatus_cost: int) -> bool:
	if _pouch == null:
		return false
	var needed_by_item := _count_ingredients(items)
	for item in needed_by_item.keys():
		if _pouch.count_for(item) < int(needed_by_item[item]):
			return false

	if apparatus != null and (_apparatus_pouch == null or not _apparatus_pouch.consume_charges(apparatus, apparatus_cost)):
		return false

	var consumed: Array[IngredientData] = []
	for item in needed_by_item.keys():
		var needed: int = int(needed_by_item[item])
		if not _pouch.consume_item(item, needed):
			for previous in consumed:
				_pouch.add_item(previous, 1)
			if apparatus != null and _apparatus_pouch != null and apparatus_cost > 0:
				_apparatus_pouch.add_charges(apparatus, apparatus_cost)
			return false
		for _i in range(needed):
			consumed.append(item)
	return true

func _dicts_equal(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a.keys():
		if not b.has(k) or int(a[k]) != int(b[k]):
			return false
	return true

func has_apparatus_for_dish(dish: DishData) -> bool:
	if dish == null:
		return false
	var apparatus: CookingApparatusData = dish.required_apparatus
	if apparatus == null:
		return not require_apparatus_to_cook or has_any_apparatus_charges()
	if _apparatus_pouch == null:
		return false
	return _apparatus_pouch.has_charges(apparatus, get_dish_apparatus_cost(dish))

func has_ingredients_for_dish(dish: DishData) -> bool:
	if dish == null or _pouch == null:
		return false
	var req := _count_ingredients(dish.ingredients)
	for item in req.keys():
		if _pouch.count_for(item) < int(req[item]):
			return false
	return true

## Returns whether a recipe's output is reserved for the Purifying Station.
func is_purifier_station_recipe(dish: DishData) -> bool:
	return dish != null and dish.output_ingredient != null and dish.required_apparatus != null and dish.required_apparatus.kind == CookingApparatusData.Kind.VIAL

func can_cook_dish(dish: DishData) -> bool:
	if dish == null or is_purifier_station_recipe(dish) or not _hero_can_use_recipe(dish) or not has_ingredients_for_dish(dish):
		return false
	if dish.required_tower_id != &"" and not _has_required_tower(dish.required_tower_id):
		return false
	var apparatus: CookingApparatusData = dish.required_apparatus
	if apparatus != null:
		return has_apparatus_for_dish(dish)
	if require_apparatus_to_cook:
		var sel_app := get_apparatus_def(selected_apparatus_id) if selected_apparatus_id != &"" else null
		if sel_app != null:
			return _apparatus_pouch != null and _apparatus_pouch.has_charges(sel_app)
		return has_any_apparatus_charges()
	return true

func cook_dish(dish: DishData) -> bool:
	if is_purifier_station_recipe(dish):
		_push_notify("%s can only be prepared at the Purifying Station." % dish.display_name if dish != null else "This ingredient can only be prepared at the Purifying Station.")
		return false
	if not can_cook_dish(dish):
		var apparatus_check: CookingApparatusData = dish.required_apparatus if dish != null else null
		if dish != null and apparatus_check != null and not has_apparatus_for_dish(dish):
			_push_notify("Need more %s charges to cook %s." % [apparatus_check.resolved_display_name(), _dish_name(dish)])
		elif require_apparatus_to_cook and not has_any_apparatus_charges():
			_push_notify("No apparatus available to cook %s." % _dish_name(dish))
		return false

	var apparatus: CookingApparatusData = dish.required_apparatus
	if apparatus == null and require_apparatus_to_cook and selected_apparatus_id != &"":
		apparatus = get_apparatus_def(selected_apparatus_id)
	var apparatus_cost: int = get_dish_apparatus_cost(dish) if apparatus != null else 0

	if not _consume_cooking_costs(dish.ingredients, apparatus, apparatus_cost):
		return false
	var consumed := dish.ingredients.duplicate()

	if dish.output_ingredient != null:
		if _pouch != null:
			_pouch.add_item(dish.output_ingredient, 1)
		staged_pot.clear()
		_push_notify("Prepared %s!" % dish.output_ingredient.display_name)
		return true

	var is_fallback := fallback_dish != null and dish == fallback_dish and not recipes.has(dish)
	var baked_dish := _bake_dish_for_run(dish, consumed, is_fallback)
	staged_pot.clear()
	prepared_dishes.append(baked_dish)
	dishes_changed.emit(prepared_dishes.duplicate())
	_push_notify("Cooked %s!" % _dish_name(baked_dish))
	return true

static func _modifier_kind_and_value(mod: Variant) -> Dictionary:
	if mod == null:
		return {"kind": "none", "value": 0.0, "stat_name": ""}

	var stat_name := ""
	if "stat_name" in mod:
		stat_name = str(mod.get("stat_name"))
	if stat_name == "":
		return {"kind": "none", "value": 0.0, "stat_name": ""}

	var val := float(mod.get("value")) if "value" in mod else 0.0
	var op: int = int(mod.get("operation")) if "operation" in mod else -1

	if op == 1 or (op == -1 and absf(val) <= 1.5):
		return {"kind": "pct", "value": val, "stat_name": stat_name}
	return {"kind": "flat", "value": val, "stat_name": stat_name}

static func _fmt_signed_num(val: float) -> String:
	if absf(val - roundf(val)) > 0.01:
		return "%+.1f" % val
	return "%+d" % int(roundf(val))

static func format_modifiers_summary(
	modifiers: Array,
	base_stats: Dictionary = {},
	pct_on_flat_base: bool = false
) -> Array[String]:
	var buckets: Dictionary = {}
	var order_idx := 0

	for mod in modifiers:
		var info := _modifier_kind_and_value(mod)
		var kind: String = str(info["kind"])
		if kind == "none":
			continue
		var stat: String = str(info["stat_name"])
		if not buckets.has(stat):
			buckets[stat] = {"flat": 0.0, "pct": 0.0, "order": order_idx}
			order_idx += 1
		buckets[stat][kind] = float(buckets[stat][kind]) + float(info["value"])

	var keys := buckets.keys()
	keys.sort_custom(func(a, b) -> bool:
		return int(buckets[a]["order"]) < int(buckets[b]["order"])
	)

	var lines: Array[String] = []
	for stat in keys:
		var b: Dictionary = buckets[stat]
		var flat_add: float = float(b["flat"])
		var pct_add: float = float(b["pct"])
		var base_val: float = float(base_stats.get(stat, 0.0))
		var pretty_stat := String(stat).replace("_", " ")

		var pct_base := (base_val + flat_add) if pct_on_flat_base else base_val
		var pct_delta := pct_base * pct_add
		var total_delta := flat_add + pct_delta

		var breakdown_parts := PackedStringArray()
		if absf(flat_add) > 0.0001:
			breakdown_parts.append("(%s flat)" % _fmt_signed_num(flat_add))
		if absf(pct_add) > 0.0001:
			var pct_display := pct_add * 100.0
			var pct_str := "%+.0f%%" % pct_display if absf(pct_display - roundf(pct_display)) <= 0.01 else "%+.1f%%" % pct_display
			if base_val > 0.0 or pct_on_flat_base:
				breakdown_parts.append("(%s = %s)" % [pct_str, _fmt_signed_num(pct_delta)])
			else:
				breakdown_parts.append("(%s)" % pct_str)

		var line := "%s %s" % [_fmt_signed_num(total_delta), pretty_stat]
		if not breakdown_parts.is_empty():
			line += " [%s]" % " ".join(breakdown_parts)
		lines.append(line)

	return lines

static func format_modifier(mod: Variant) -> String:
	if mod == null:
		return ""
	if mod is String:
		return mod
	if mod is StringName:
		return String(mod)

	var label := ""
	if "source_label" in mod and str(mod.get("source_label")) != "":
		label = str(mod.get("source_label"))
	elif "label" in mod and str(mod.get("label")) != "":
		label = str(mod.get("label"))

	var stat_name := ""
	if "stat_name" in mod and str(mod.get("stat_name")) != "":
		stat_name = str(mod.get("stat_name")).replace("_", " ")

	var value_text := ""
	if "value" in mod:
		var val := float(mod.get("value"))
		var op: int = int(mod.get("operation")) if "operation" in mod else -1
		if op == 1 or (op == -1 and absf(val) <= 1.5 and stat_name != ""):
			var pct := val * 100.0
			value_text = "%+.0f%%" % pct
		else:
			value_text = "%+.1f" % val if absf(val - roundf(val)) > 0.01 else "%+d" % int(roundf(val))

	var parts := PackedStringArray()
	if value_text != "" and stat_name != "":
		parts.append("%s %s" % [value_text, stat_name])
	elif stat_name != "":
		parts.append(stat_name)
	elif value_text != "":
		parts.append(value_text)

	if "duration_waves" in mod:
		var dur := int(mod.get("duration_waves"))
		if dur > 0:
			parts.append("(%d waves)" % dur)

	var summary := " ".join(parts)
	if label != "" and summary != "":
		return "%s — %s" % [label, summary]
	if summary != "":
		return summary
	if label != "":
		return label
	return str(mod)

func begin_feed_selection(dish: DishData) -> void:
	if dish == null or dish.is_skill_upgrade_dish() or not prepared_dishes.has(dish):
		return
	pending_feed_dish = dish
	feed_mode_changed.emit(true, dish)

## Used by world-hover UI to color invalid recipients while feeding.
func is_current_feed_target_valid(target: Node) -> bool:
	if pending_feed_dish == null:
		return true
	return _is_valid_dish_target(pending_feed_dish, target)

func cancel_feed_selection() -> void:
	if pending_feed_dish == null:
		return
	pending_feed_dish = null
	feed_mode_changed.emit(false, null)

## Finds the closest valid feedable unit/tower near `world_pos` within `hover_radius`.
func find_feed_target_at_world_pos(world_pos: Vector2, hover_radius: float = 44.0) -> Node:
	if _world == null or not _world.is_inside_tree():
		return null

	var candidates: Array[Node] = []
	var seen: Dictionary = {}
	for group_name in [&"units", &"mysid_shrimp", &"allied_unit", &"heroes", &"hero", &"towers"]:
		for node in _world.get_tree().get_nodes_in_group(group_name):
			if node == null or not is_instance_valid(node) or node.is_queued_for_deletion() or not (node is Node2D):
				continue
			if "is_downed" in node and bool(node.get("is_downed")):
				continue
			if "hp" in node and float(node.get("hp")) <= 0.0:
				continue
			var id := node.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			candidates.append(node)

	var best_target: Node = null
	var best_dist: float = INF
	for node in candidates:
		var unit_node := node as Node2D
		var radius: float = hover_radius
		if "hover_radius" in node and float(node.get("hover_radius")) > 0.0:
			radius = float(node.get("hover_radius"))
		var dist: float = unit_node.global_position.distance_to(world_pos)
		if dist <= radius and dist < best_dist:
			best_dist = dist
			best_target = node

	return best_target

func try_feed_at_world_pos(world_pos: Vector2, hover_radius: float = 44.0) -> bool:
	if pending_feed_dish == null:
		return false

	var best_target := find_feed_target_at_world_pos(world_pos, hover_radius)
	if best_target == null:
		return false

	return feed_dish_to_target(pending_feed_dish, best_target, true)

func feed_dish_to_target(dish: DishData, target: Node, stay_in_feed_mode: bool = false) -> bool:
	if dish == null or target == null or not is_instance_valid(target):
		return false
	if dish.is_skill_upgrade_dish():
		return false
	if dish.application_scope != DishData.ApplicationScope.UNIT:
		return false
	var idx := prepared_dishes.find(dish)
	if idx == -1:
		return false
	if not _is_valid_dish_target(dish, target) or not _hero_can_use_recipe(dish):
		_show_not_feedable_message(target)
		return false
	if not can_apply_dish(dish):
		_push_notify("No more applications of %s are available this run." % _dish_name(dish))
		return false
	var is_debug_infinite := _debug_infinite_dishes.has(dish)
	if not is_debug_infinite:
		prepared_dishes.remove_at(idx)
	var still_has_dish := (stay_in_feed_mode or is_debug_infinite) and prepared_dishes.has(dish)
	pending_feed_dish = dish if still_has_dish else null
	dishes_changed.emit(prepared_dishes.duplicate())
	feed_mode_changed.emit(still_has_dish, pending_feed_dish)
	dish_fed.emit(dish, target)
	_push_notify("Fed %s to %s." % [_dish_name(dish), target.name])
	return true

## Applies a unit dish after the eating animation has finished.
func complete_unit_dish_feed(dish: DishData, target: Node) -> bool:
	if dish == null or target == null or not is_instance_valid(target):
		return false
	if dish.application_scope != DishData.ApplicationScope.UNIT or not _is_valid_dish_target(dish, target):
		return false
	if not can_apply_dish(dish) or not _hero_can_use_recipe(dish):
		return false
	if not _apply_dish_to_target(dish, target):
		push_warning("CookingController: target '%s' has no apply_dish() or receive_dish()." % target.name)
		return false
	_record_dish_application(dish)
	return true

## Cooks and immediately feeds an upgrade dish during setup, preserving the normal feed path/signals.
func cook_and_feed_upgrade(dish: DishData, target: Node, skill_id: StringName = &"") -> bool:
	if dish == null or not dish.is_skill_upgrade_dish() or target == null or not is_instance_valid(target):
		return false
	if skill_id == &"":
		var supported_ids := dish.get_upgrade_skill_ids()
		if supported_ids.size() != 1:
			return false
		skill_id = supported_ids[0]
	if not dish.supports_skill_upgrade(skill_id):
		return false
	if not _is_valid_dish_target(dish, target) or not _hero_can_use_recipe(dish):
		return false
	if not can_apply_dish(dish):
		return false
	if not dish.upgrade_stackable and target.has_method("has_dish_upgrade") and bool(target.call("has_dish_upgrade", dish, skill_id)):
		return false
	var prepared_index := _find_prepared_upgrade_index(dish, skill_id)
	if prepared_index < 0:
		return false
	return _apply_prepared_upgrade_dish(prepared_dishes[prepared_index], target, skill_id)

func _apply_prepared_upgrade_dish(dish: DishData, target: Node, skill_id: StringName) -> bool:
	if dish == null or not dish.supports_skill_upgrade(skill_id) or not prepared_dishes.has(dish):
		return false
	if not _is_valid_dish_target(dish, target) or not _hero_can_use_recipe(dish) or not can_apply_dish(dish):
		return false
	if not dish.upgrade_stackable and target.has_method("has_dish_upgrade") and bool(target.call("has_dish_upgrade", dish, skill_id)):
		return false
	if not _apply_dish_to_target(dish, target, skill_id):
		return false
	_record_dish_application(dish)
	var is_debug_infinite := _debug_infinite_dishes.has(dish)
	if not is_debug_infinite:
		prepared_dishes.erase(dish)
	if pending_feed_dish == dish:
		pending_feed_dish = null
		feed_mode_changed.emit(false, null)
	dishes_changed.emit(prepared_dishes.duplicate())
	dish_fed.emit(dish, target)
	_push_notify("Upgraded %s with %s." % [String(skill_id), _dish_name(dish)])
	return true

func _apply_dish_to_target(dish: DishData, target: Node, skill_id: StringName = &"") -> bool:
	if dish == null or target == null or not is_instance_valid(target):
		return false
	var has_applicable_effect := dish.effects.is_empty()
	for effect in dish.effects:
		if effect == null or (effect.skill_id != &"" and effect.skill_id != skill_id):
			continue
		has_applicable_effect = true
		if not effect.can_apply_to_unit(target):
			return false
	if not has_applicable_effect:
		return false
	if target.has_method("apply_dish"):
		target.call("apply_dish", dish, skill_id)
		return true
	if target.has_method("receive_dish"):
		target.call("receive_dish", dish)
		return true
	return false

func can_apply_prepared_dish_to_run(dish: DishData) -> bool:
	if dish == null or dish.application_scope != DishData.ApplicationScope.RUN or not prepared_dishes.has(dish):
		return false
	if not can_apply_dish(dish) or _run_state == null or dish.effects.is_empty():
		return false
	for effect in dish.effects:
		if effect == null or not effect.can_apply_to_run(_run_state):
			return false
	return true

func apply_prepared_dish_to_run(dish: DishData) -> bool:
	if not can_apply_prepared_dish_to_run(dish):
		return false
	for effect in dish.effects:
		if not effect.apply_to_run(_run_state):
			return false
	_record_dish_application(dish)
	prepared_dishes.erase(dish)
	if pending_feed_dish == dish:
		pending_feed_dish = null
		dishes_changed.emit(prepared_dishes.duplicate())
		feed_mode_changed.emit(false, null)
	else:
		dishes_changed.emit(prepared_dishes.duplicate())
	dish_fed.emit(dish, null)
	_push_notify("Applied %s to the run." % _dish_name(dish))
	return true

func can_apply_dish(dish: DishData) -> bool:
	if dish == null or dish.application_rule == null or not dish.application_rule.is_limited():
		return true
	if _run_state == null:
		return false
	var key := dish.application_rule.resolved_key(dish)
	return key != &"" and _run_state.get_dish_application_count(key) < dish.application_rule.max_applications_per_run

func _record_dish_application(dish: DishData) -> void:
	if dish == null or dish.application_rule == null or not dish.application_rule.is_limited() or _run_state == null:
		return
	var key := dish.application_rule.resolved_key(dish)
	if key != &"":
		_run_state.record_dish_application(key)

func can_apply_upgrade_dish(dish: DishData, target: Node, skill_id: StringName = &"") -> bool:
	if dish == null or not dish.is_skill_upgrade_dish() or target == null or not is_instance_valid(target):
		return false
	if skill_id == &"":
		var supported_ids := dish.get_upgrade_skill_ids()
		if supported_ids.size() != 1:
			return false
		skill_id = supported_ids[0]
	if not dish.supports_skill_upgrade(skill_id):
		return false
	if not _is_valid_dish_target(dish, target) or not _hero_can_use_recipe(dish):
		return false
	if not dish.upgrade_stackable and target.has_method("has_dish_upgrade") and bool(target.call("has_dish_upgrade", dish, skill_id)):
		return false
	return can_apply_dish(dish) and _find_prepared_upgrade_index(dish, skill_id) >= 0

func _find_prepared_upgrade_index(dish: DishData, skill_id: StringName) -> int:
	if dish == null or not dish.supports_skill_upgrade(skill_id):
		return -1
	for i in prepared_dishes.size():
		var prepared := prepared_dishes[i]
		if prepared != null and prepared.supports_skill_upgrade(skill_id) and (prepared == dish or _recipe_key(prepared) == _recipe_key(dish)):
			return i
	return -1

## Adds an always-available prepared copy of [param dish] for local testing.
## The copy is kept after feeding and is cleared on the next run reset.
func add_debug_infinite_dish(dish: DishData) -> void:
	if dish == null:
		push_warning("CookingController: cannot add a null debug dish.")
		return
	for existing in _debug_infinite_dishes:
		if existing != null and existing.uid == dish.uid and existing.display_name == dish.display_name:
			return
	var prepared := dish.duplicate(true) as DishData
	if prepared == null:
		return
	prepared.mark_baked()
	_debug_infinite_dishes.append(prepared)
	prepared_dishes.append(prepared)
	dishes_changed.emit(prepared_dishes.duplicate())
	_push_notify("Debug: infinite %s ready for feeding." % _dish_name(prepared))

## Adds a finite number of prepared copies of [param dish] to the cooking inventory.
func grant_prepared_dish(dish: DishData, amount: int = 1) -> bool:
	if dish == null or amount <= 0:
		return false
	for _i in amount:
		var prepared := dish.duplicate(true) as DishData
		if prepared == null:
			return false
		prepared.mark_baked()
		prepared_dishes.append(prepared)
	dishes_changed.emit(prepared_dishes.duplicate())
	_push_notify("Granted %s x%d." % [_dish_name(dish), amount])
	return true

## Returns whether [param target] is a living ally permitted by [param dish].
func can_feed_dish_to_target(dish: DishData, target: Node) -> bool:
	return _is_valid_dish_target(dish, target)

func _is_valid_dish_target(dish: DishData, target: Node) -> bool:
	if dish == null or target == null or not is_instance_valid(target):
		return false
	if not dish.can_feed_target(target):
		return false
	if target is Unit and not dish.is_skill_upgrade_dish():
		for effect in dish.effects:
			if effect == null or effect.skill_id != &"":
				continue
			if not effect.can_apply_to_unit(target as Unit):
				return false
	if "is_downed" in target and bool(target.get("is_downed")):
		return false
	if "hp" in target and float(target.get("hp")) <= 0.0:
		return false
	return target.is_in_group(&"hero") or target.is_in_group(&"heroes") or target.is_in_group(&"towers") or target.is_in_group(&"allied_unit")

## Gives immediate local feedback while retaining feed mode for another target.
func _show_not_feedable_message(target: Node) -> void:
	if target is Unit:
		(target as Unit).show_floating_message("Unit cannot eat this!")
	else:
		_push_notify("Unit cannot eat this!")

func clear_run_dishes() -> void:
	prepared_dishes.clear()
	_debug_infinite_dishes.clear()
	staged_pot.clear()
	pending_feed_dish = null
	var empty_dishes: Array[DishData] = []
	dishes_changed.emit(empty_dishes)
	feed_mode_changed.emit(false, null)

func get_prepared_dish_count_by_id(dish_id: StringName) -> int:
	var count := 0
	for dish in prepared_dishes:
		if dish != null and StringName(dish.uid) == dish_id:
			count += 1
	return count

func consume_prepared_dish_by_id(dish_id: StringName) -> bool:
	for i in range(prepared_dishes.size()):
		var dish := prepared_dishes[i]
		if dish != null and StringName(dish.uid) == dish_id:
			prepared_dishes.remove_at(i)
			dishes_changed.emit(prepared_dishes.duplicate())
			return true
	return false

static func get_dish_apparatus_cost(dish: DishData) -> int:
	if dish == null:
		return 1
	if dish.apparatus_charges_cost > 0:
		return dish.apparatus_charges_cost
	var app: CookingApparatusData = dish.required_apparatus
	if app != null:
		return app.effective_cook_cost()
	return 1

static func format_ingredient_tooltip(item: IngredientData, count: int = -1) -> String:
	if item == null:
		return ""
	var title := item.display_name if item.display_name != "" else item.resource_name
	if title == "":
		title = "Ingredient"

	var lines := PackedStringArray()
	lines.append(title)
	lines.append("Rarity: %s" % IngredientData.Rarity.keys()[item.rarity])
	if count >= 0:
		lines.append("Owned: %d" % count)
	if "description" in item and str(item.description) != "":
		lines.append(str(item.description))
	return "\n".join(lines)

static func format_apparatus_tooltip(apparatus: CookingApparatusData, charges: int = -1) -> String:
	if apparatus == null:
		return ""
	var lines := PackedStringArray()
	lines.append(apparatus.resolved_display_name())
	if not apparatus.uses_charges:
		lines.append("Charges: Unlimited")
	elif charges >= 0:
		lines.append("Charges: %d" % charges)
	var cook_cost := apparatus.effective_cook_cost()
	if cook_cost > 0:
		lines.append("Cost per cook: %d" % cook_cost)
	return "\n".join(lines)

static func format_dish_tooltip(dish: DishData) -> String:
	if dish == null:
		return ""
	var lines := PackedStringArray()
	lines.append(dish.display_name if dish.display_name != "" else "Dish")
	var app: CookingApparatusData = dish.required_apparatus
	if app != null:
		var use_text := "Unlimited" if not app.uses_charges else "%d chg" % get_dish_apparatus_cost(dish)
		lines.append("Apparatus: %s (%s)" % [app.resolved_display_name(), use_text])
	if "description" in dish and str(dish.description) != "":
		lines.append(str(dish.description))
	return "\n".join(lines)

func _dish_name(dish: DishData) -> String:
	if dish == null:
		return "Dish"
	if dish.display_name != "":
		return dish.display_name
	return dish.resource_name if dish.resource_name != "" else "Dish"

func _push_notify(msg: String) -> void:
	if _notify.is_valid():
		_notify.call(msg)
