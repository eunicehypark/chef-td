## Rolls, grants, and applies run drops (towers, ingredients, apparatus charges, and recipe unlocks).
class_name DropController
extends RefCounted

const MONSTER_VIAL: CookingApparatusData = preload("res://cooking/apparatus/vial.tres")
const MONSTER_VIAL_DROP_CHANCE := 0.25

## Emitted with summary lines when drops are granted from a source.
signal drops_granted(summary: PackedStringArray, source: String)
## Emitted for each ingredient dropped by an enemy, before its HUD pickup visual.
signal enemy_ingredient_dropped(ingredient: IngredientData, world_position: Vector2)
## Emitted after a draft entry is applied.
signal draft_entry_applied(entry: Dictionary)
## Emitted when a soul-rarity ingredient is rolled or claimed.
signal soul_dropped(ingredient: IngredientData)

## Run ingredient inventory.
var ingredient_pouch: IngredientPouch
## Run apparatus charge inventory.
var apparatus_pouch: ApparatusPouch
## Run unlocked-dish inventory.
var dish_pouch: DishPouch

## Default ingredient drop table.
var ingredient_drop_table: IngredientDropTable
## Default tower drop table.
var tower_drop_table: TowerDropTable
## Default recipe/dish drop table.
var dish_drop_table: DishDropTable
## Default apparatus drop table.
var apparatus_drop_table: ApparatusDropTable
## Fallback tower pool used when draft tables are sparse.
var tower_pool: Array[TowerData] = []

## Optional callback used to route recipe unlocks into `CookingController` (keeps `DishPouch` in sync).
var unlock_recipe_callback: Callable = Callable()
## Optional lookup from id/key (`StringName` or `String`) to `CookingApparatusData`.
var resolve_apparatus_callback: Callable = Callable()

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _get_world: Callable = Callable()
var _get_hero_id: Callable = Callable()
var _notify: Callable = Callable()
var _registered_enemies: Dictionary = {} # instance_id -> Enemy
var _water_use_fractional_units: float = 0.0

## Initializes the controller and optionally binds pouches and callbacks.
func _init(
	p_ingredient_pouch: IngredientPouch = null,
	p_apparatus_pouch: ApparatusPouch = null,
	p_dish_pouch: DishPouch = null,
	get_world: Callable = Callable(),
	get_hero_id: Callable = Callable(),
	notify: Callable = Callable(),
	p_unlock_recipe_callback: Callable = Callable(),
	p_resolve_apparatus_callback: Callable = Callable()
) -> void:
	ingredient_pouch = p_ingredient_pouch
	apparatus_pouch = p_apparatus_pouch
	dish_pouch = p_dish_pouch
	_get_world = get_world
	_get_hero_id = get_hero_id
	_notify = notify
	unlock_recipe_callback = p_unlock_recipe_callback
	resolve_apparatus_callback = p_resolve_apparatus_callback
	_rng.randomize()

## Binds the active pouches for the run.
func bind_pouches(
	p_ingredient_pouch: IngredientPouch,
	p_apparatus_pouch: ApparatusPouch,
	p_dish_pouch: DishPouch = null
) -> void:
	ingredient_pouch = p_ingredient_pouch
	apparatus_pouch = p_apparatus_pouch
	if p_dish_pouch != null:
		dish_pouch = p_dish_pouch

## Binds optional unlock and apparatus-resolution hooks (e.g., from `CookingController`).
func bind_hooks(
	p_unlock_recipe_callback: Callable = Callable(),
	p_resolve_apparatus_callback: Callable = Callable()
) -> void:
	if p_unlock_recipe_callback.is_valid():
		unlock_recipe_callback = p_unlock_recipe_callback
	if p_resolve_apparatus_callback.is_valid():
		resolve_apparatus_callback = p_resolve_apparatus_callback

## Binds drop tables and the fallback tower pool.
func bind_tables(
	p_ingredient_table: IngredientDropTable = null,
	p_tower_table: TowerDropTable = null,
	p_dish_table: DishDropTable = null,
	p_tower_pool: Array[TowerData] = [],
	p_apparatus_table: ApparatusDropTable = null
) -> void:
	if p_ingredient_table != null:
		ingredient_drop_table = p_ingredient_table
	if p_tower_table != null:
		tower_drop_table = p_tower_table
	if p_dish_table != null:
		dish_drop_table = p_dish_table
	if p_apparatus_table != null:
		apparatus_drop_table = p_apparatus_table
	if not p_tower_pool.is_empty():
		tower_pool = p_tower_pool.duplicate()

## Clears run-scoped pouches and registered enemy drop listeners.
func reset_run_state() -> void:
	_registered_enemies.clear()
	_water_use_fractional_units = 0.0
	if ingredient_pouch != null:
		ingredient_pouch.clear()
	if apparatus_pouch != null:
		apparatus_pouch.clear()
	if dish_pouch != null:
		dish_pouch.clear()

## Rolls once per full resource unit spent and grants any successful ingredient drops.
func roll_per_unit_ingredient_drop(
	amount_used: float,
	ingredient: IngredientData,
	chance_per_unit: float,
	source_label: String,
	world_position: Vector2
) -> int:
	if amount_used <= 0.0 or ingredient == null:
		return 0
	var accumulated_units := _water_use_fractional_units + amount_used
	var roll_count := floori(accumulated_units)
	_water_use_fractional_units = accumulated_units - float(roll_count)
	var drops: Array[IngredientData] = []
	for _roll_index in roll_count:
		if _rng.randf() < clampf(chance_per_unit, 0.0, 1.0):
			drops.append(ingredient)
	if not drops.is_empty():
		grant_ingredients(drops, source_label, world_position)
	return drops.size()

## Connects drop signals on an enemy once and tracks cleanup on tree exit.
func register_enemy_drop_source(enemy: Enemy) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	var id := enemy.get_instance_id()
	if _registered_enemies.has(id):
		return
	_registered_enemies[id] = enemy

	var rolled_cb := Callable(self, "_on_enemy_drops_rolled")
	if enemy.has_signal(&"drops_rolled") and not enemy.is_connected(&"drops_rolled", rolled_cb):
		enemy.connect(&"drops_rolled", rolled_cb)

	var died_cb := Callable(self, "_on_enemy_died_with_drops")
	if enemy.has_signal(&"died_with_drops") and not enemy.is_connected(&"died_with_drops", died_cb):
		enemy.connect(&"died_with_drops", died_cb)

	var exiting_cb := Callable(self, "_unregister_enemy").bind(enemy)
	if not enemy.tree_exiting.is_connected(exiting_cb):
		enemy.tree_exiting.connect(exiting_cb)

## Grants guaranteed towers, ingredients, apparatus charges, and recipe unlocks from a `ChoiceOutcome`.
func grant_choice_drops(outcome: ChoiceOutcome, source_label: String = "Event") -> PackedStringArray:
	var summary := PackedStringArray()
	if outcome == null:
		return summary

	var board := _resolve_board()
	for tower in outcome.tower_grants:
		if tower == null:
			continue
		if board != null and board.has_method("add_tower_to_inventory"):
			var added: bool = bool(board.call("add_tower_to_inventory", tower))
			if added:
				summary.append("+1 %s" % _tower_label(tower))
			else:
				summary.append("%s (Inventory Full)" % _tower_label(tower))

	var ing_qty: int = maxi(1, outcome.ingredient_drop_count)
	for ing in outcome.ingredient_drops:
		if ing == null:
			continue
		var qty := 1 if ing.rarity == IngredientData.Rarity.SOUL else ing_qty
		if _add_ingredient(ing, qty):
			summary.append("+%d %s" % [qty, _ingredient_label(ing)])

	var apparatus_grants := outcome.apparatus_charge_grants.duplicate()
	for key in outcome.apparatus_charge_grant_ranges.keys():
		var bounds: Variant = outcome.apparatus_charge_grant_ranges[key]
		if bounds is Vector2i:
			var range_bounds: Vector2i = bounds
			apparatus_grants[key] = _rng.randi_range(mini(range_bounds.x, range_bounds.y), maxi(range_bounds.x, range_bounds.y))
		elif bounds is Array and bounds.size() >= 2:
			var min_charges := int(bounds[0])
			var max_charges := int(bounds[1])
			apparatus_grants[key] = _rng.randi_range(mini(min_charges, max_charges), maxi(min_charges, max_charges))
	if not apparatus_grants.is_empty() and apparatus_pouch != null:
		for key in apparatus_grants.keys():
			var amount: int = int(apparatus_grants[key])
			if amount == 0:
				continue
			var app_data := _resolve_apparatus_data(key)
			if app_data == null:
				continue
			var added_charges := apparatus_pouch.add_charges(app_data, amount)
			if added_charges > 0:
				summary.append("+%d %s charge" % [added_charges, app_data.resolved_display_name()])

	for dish in outcome.recipe_unlocks:
		if dish == null:
			continue
		if _unlock_dish(dish):
			summary.append("Recipe: %s" % _dish_label(dish))

	if not summary.is_empty():
		drops_granted.emit(summary, source_label)
		if _notify.is_valid():
			_notify.call(", ".join(summary))

	return summary

## Rolls unique draft entries from the outcome's configured tower, dish, and ingredient drop tables.
func roll_outcome_table_drafts(
	outcome: ChoiceOutcome,
	enemy_tier: Enemy.EnemyTier = Enemy.EnemyTier.ELITE
) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if outcome == null:
		return entries

	var seen_keys: Dictionary = {}
	var hero_id: StringName = _resolve_hero_id()
	var unlocked_map: Dictionary = _build_unlocked_dish_map()

	var t_table := outcome.tower_drop_table if outcome.tower_drop_table != null else tower_drop_table
	if t_table != null and outcome.tower_table_rolls > 0:
		var target_towers := maxi(1, outcome.tower_table_rolls)
		var attempts := 0
		var added := 0
		while added < target_towers and attempts < target_towers * 8:
			attempts += 1
			var tower := t_table.roll_drop(_rng, enemy_tier)
			if tower == null or _is_tower_already_owned(tower):
				continue
			if _append_unique_entry(entries, seen_keys, _make_tower_entry(tower, enemy_tier)):
				added += 1

	var d_table := outcome.dish_drop_table if outcome.dish_drop_table != null else dish_drop_table
	if d_table != null and outcome.dish_table_rolls > 0:
		var target_dishes := maxi(1, outcome.dish_table_rolls)
		var attempts := 0
		var added := 0
		while added < target_dishes and attempts < target_dishes * 8:
			attempts += 1
			var dish := d_table.roll_drop(_rng, enemy_tier, unlocked_map)
			if dish == null:
				continue
			if _append_unique_entry(entries, seen_keys, _make_recipe_entry(dish, enemy_tier)):
				added += 1

	var ing_table := outcome.ingredient_drop_table if outcome.ingredient_drop_table != null else ingredient_drop_table
	if ing_table != null and outcome.ingredient_table_rolls > 0:
		var target_ings := maxi(1, outcome.ingredient_table_rolls)
		var qty := maxi(1, outcome.ingredient_drop_count)
		var attempts := 0
		var added := 0
		while added < target_ings and attempts < target_ings * 8:
			attempts += 1
			var rolled := ing_table.roll_drops(_rng, hero_id, enemy_tier)
			for ing in rolled:
				if ing == null:
					continue
				var entry_qty := 1 if ing.rarity == IngredientData.Rarity.SOUL else qty
				if _append_unique_entry(entries, seen_keys, _make_ingredient_entry(ing, entry_qty, enemy_tier)):
					added += 1
					if added >= target_ings:
						break

	var a_table := outcome.apparatus_drop_table if outcome.apparatus_drop_table != null else apparatus_drop_table
	if a_table == null:
		var default_apparatus_table: Variant = ResourceLoader.load("res://cooking/apparatus/base_app_drop_table.tres")
		if default_apparatus_table is ApparatusDropTable:
			a_table = default_apparatus_table as ApparatusDropTable
			apparatus_drop_table = a_table
	if a_table != null and outcome.apparatus_table_rolls > 0:
		var target_apps := maxi(1, outcome.apparatus_table_rolls)
		var attempts := 0
		var added := 0
		while added < target_apps and attempts < target_apps * 8:
			attempts += 1
			var apparatus := a_table.roll_drop(_rng, enemy_tier)
			if apparatus == null:
				continue
			if _append_unique_entry(entries, seen_keys, _make_apparatus_entry(apparatus, enemy_tier)):
				added += 1

	return entries

## Builds a mixed draft pool of recipes, towers, and ingredients, falling back to `tower_pool` if needed.
func build_draft_pool(
	count: int,
	tier: Enemy.EnemyTier = Enemy.EnemyTier.ELITE,
	exclude_keys: Array = [],
	include_recipes: bool = true
) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	var seen_keys: Dictionary = {}
	for k in exclude_keys:
		seen_keys[str(k)] = true

	var hero_id: StringName = _resolve_hero_id()
	var unlocked_map: Dictionary = _build_unlocked_dish_map()
	var target: int = maxi(1, count)
	var a_table := apparatus_drop_table
	if a_table == null:
		var default_apparatus_table: Variant = ResourceLoader.load("res://cooking/apparatus/base_app_drop_table.tres")
		if default_apparatus_table is ApparatusDropTable:
			a_table = default_apparatus_table as ApparatusDropTable
			apparatus_drop_table = a_table

	var attempts: int = 0
	while pool.size() < target and attempts < target * 8:
		attempts += 1
		var roll_selector: float = _rng.randf()

		if include_recipes and dish_drop_table != null and roll_selector < 0.25:
			var dish := dish_drop_table.roll_drop(_rng, tier, unlocked_map)
			if dish != null:
				_append_unique_entry(pool, seen_keys, _make_recipe_entry(dish, tier))
			continue

		if tower_drop_table != null and roll_selector < 0.55:
			var tower := tower_drop_table.roll_drop(_rng, tier)
			if tower != null and not _is_tower_already_owned(tower):
				_append_unique_entry(pool, seen_keys, _make_tower_entry(tower, tier))
			continue

		if a_table != null and roll_selector < 0.70:
			var apparatus := a_table.roll_drop(_rng, tier)
			if apparatus != null:
				_append_unique_entry(pool, seen_keys, _make_apparatus_entry(apparatus, tier))
			continue

		if ingredient_drop_table != null:
			var rolled := ingredient_drop_table.roll_drops(_rng, hero_id, tier)
			for ing in rolled:
				if ing == null:
					continue
				_append_unique_entry(pool, seen_keys, _make_ingredient_entry(ing, 1, tier))
				if pool.size() >= target:
					break

	if pool.size() < target:
		var shuffled := tower_pool.duplicate()
		shuffled.shuffle()
		for tower in shuffled:
			if tower == null or _is_tower_already_owned(tower):
				continue
			_append_unique_entry(pool, seen_keys, _make_tower_entry(tower, tier))
			if pool.size() >= target:
				break

	return pool.slice(0, mini(target, pool.size()))

## Applies a chosen draft entry (tower, ingredient, soul, or recipe unlock) and emits `draft_entry_applied`.
func apply_draft_entry(entry: Dictionary) -> void:
	if entry.is_empty():
		return

	var kind := str(entry.get("kind", ""))
	var payload: Variant = entry.get("payload")

	match kind:
		"tower":
			var tower := payload as TowerData
			var board := _resolve_board()
			if tower != null and board != null and board.has_method("add_tower_to_inventory"):
				board.call("add_tower_to_inventory", tower)
		"ingredient":
			var ing := payload as IngredientData
			var qty := maxi(1, int(entry.get("count", 1)))
			if ing != null:
				if ing.rarity == IngredientData.Rarity.SOUL:
					soul_dropped.emit(ing)
				else:
					_add_ingredient(ing, qty)
		"recipe", "dish":
			var dish := payload as DishData
			if dish != null:
				_unlock_dish(dish)
		"apparatus":
			var apparatus := payload as CookingApparatusData
			if apparatus != null and apparatus_pouch != null:
				var qty := maxi(1, int(entry.get("count", apparatus.effective_charges_per_drop())))
				apparatus_pouch.add_charges(apparatus, qty)
		_:
			pass

	draft_entry_applied.emit(entry)

func _on_enemy_drops_rolled(
	enemy: Enemy,
	drops: Array[IngredientData],
	_world_pos: Vector2,
	tier: Enemy.EnemyTier
) -> void:
	_unregister_enemy(enemy)
	for ingredient in drops:
		if ingredient != null:
			enemy_ingredient_dropped.emit(ingredient, _world_pos)
	var summary := _grant_ingredient_list(drops)
	if apparatus_pouch != null and _rng.randf() < MONSTER_VIAL_DROP_CHANCE:
		var added_vials := apparatus_pouch.add_charges(MONSTER_VIAL, 1)
		if added_vials > 0:
			summary.append("+%d Vial" % added_vials)
	if not summary.is_empty():
		drops_granted.emit(summary, "Enemy (%s)" % _tier_key(tier))
		if _notify.is_valid():
			_notify.call(", ".join(summary))

## Grants a known list of ingredients from allied sources such as Adult Mysid Shrimp.
func grant_ingredients(
	ingredients: Array[IngredientData],
	source_label: String = "Reward",
	world_position: Vector2 = Vector2.INF
) -> PackedStringArray:
	if world_position.is_finite():
		for ingredient in ingredients:
			if ingredient != null:
				enemy_ingredient_dropped.emit(ingredient, world_position)
	var summary := _grant_ingredient_list(ingredients)
	if not summary.is_empty():
		drops_granted.emit(summary, source_label)
		if _notify.is_valid():
			_notify.call(", ".join(summary))
	return summary

func _on_enemy_died_with_drops(
	enemy: Enemy,
	table: IngredientDropTable,
	tier: Enemy.EnemyTier
) -> void:
	_unregister_enemy(enemy)
	var effective_table := table if table != null else ingredient_drop_table
	if effective_table == null:
		return
	var rolled: Array[IngredientData] = effective_table.roll_drops(_rng, _resolve_hero_id(), tier)
	_on_enemy_drops_rolled(enemy, rolled, Vector2.ZERO, tier)

func _unregister_enemy(enemy: Enemy) -> void:
	if enemy == null:
		return
	_registered_enemies.erase(enemy.get_instance_id())

func _grant_ingredient_list(drops: Array[IngredientData]) -> PackedStringArray:
	var summary := PackedStringArray()
	var counts: Dictionary = {}
	var order: Array = []

	for ing in drops:
		if ing == null:
			continue
		if ing.rarity == IngredientData.Rarity.SOUL:
			soul_dropped.emit(ing)
			summary.append("+1 %s" % _ingredient_label(ing))
			continue
		var key := ing.resource_path if ing.resource_path != "" else str(ing.get_instance_id())
		if not counts.has(key):
			counts[key] = {"ing": ing, "qty": 0}
			order.append(key)
		counts[key]["qty"] = int(counts[key]["qty"]) + 1

	for key in order:
		var item: Dictionary = counts[key]
		var ing: IngredientData = item["ing"]
		var qty: int = int(item["qty"])
		if _add_ingredient(ing, qty):
			summary.append("+%d %s" % [qty, _ingredient_label(ing)])

	return summary

func _append_unique_entry(target: Array[Dictionary], seen: Dictionary, entry: Dictionary) -> bool:
	var key := _entry_key(entry)
	if key != "" and seen.has(key):
		return false
	if key != "":
		seen[key] = true
	target.append(entry)
	return true

func _entry_key(entry: Dictionary) -> String:
	var kind := str(entry.get("kind", ""))
	var payload: Variant = entry.get("payload")
	if payload is Resource:
		var res := payload as Resource
		return "%s:%s" % [kind, res.resource_path if res.resource_path != "" else str(res.get_instance_id())]
	return "%s:%s" % [kind, str(payload)]

func _make_tower_entry(tower: TowerData, tier: Enemy.EnemyTier) -> Dictionary:
	return {
		"kind": "tower",
		"tier": _tier_key(tier),
		"payload": tower,
		"label": _tower_label(tower),
		"icon": tower.icon if "icon" in tower else null,
	}

func _make_recipe_entry(dish: DishData, tier: Enemy.EnemyTier) -> Dictionary:
	return {
		"kind": "recipe",
		"tier": _tier_key(tier),
		"payload": dish,
		"label": "Recipe: %s" % _dish_label(dish),
		"icon": dish.icon if "icon" in dish else null,
	}

func _make_apparatus_entry(apparatus: CookingApparatusData, tier: Enemy.EnemyTier) -> Dictionary:
	var qty := apparatus.effective_charges_per_drop()
	return {
		"kind": "apparatus",
		"tier": _tier_key(tier),
		"payload": apparatus,
		"count": qty,
		"label": "%s x%d" % [apparatus.resolved_display_name(), qty],
		"icon": apparatus.icon if "icon" in apparatus else null,
	}

func _make_ingredient_entry(ing: IngredientData, count: int, tier: Enemy.EnemyTier) -> Dictionary:
	var qty := 1 if ing.rarity == IngredientData.Rarity.SOUL else maxi(1, count)
	return {
		"kind": "ingredient",
		"tier": _tier_key(tier),
		"payload": ing,
		"count": qty,
		"label": "%s x%d" % [_ingredient_label(ing), qty],
		"icon": ing.icon if "icon" in ing else null,
	}

func _add_ingredient(ing: IngredientData, count: int) -> bool:
	if ingredient_pouch == null or ing == null:
		return false
	if ing.rarity == IngredientData.Rarity.SOUL:
		soul_dropped.emit(ing)
		return true
	ingredient_pouch.add_item(ing, count)
	return true

func _unlock_dish(dish: DishData) -> bool:
	if dish == null:
		return false
	if unlock_recipe_callback.is_valid():
		return bool(unlock_recipe_callback.call(dish))
	if dish_pouch == null:
		return false
	return dish_pouch.add_dish(dish)

func _resolve_apparatus_data(key: Variant) -> CookingApparatusData:
	if key is CookingApparatusData:
		return key
	if resolve_apparatus_callback.is_valid():
		var resolved: Variant = resolve_apparatus_callback.call(key)
		if resolved is CookingApparatusData:
			return resolved
	if apparatus_pouch != null:
		var needle := key as StringName if key is StringName else StringName(str(key))
		var found := apparatus_pouch.defs_by_id.get(needle) as CookingApparatusData
		if found != null:
			return found
		found = apparatus_pouch.defs_by_id.get(str(needle)) as CookingApparatusData
		if found != null:
			return found
	return null

func _build_unlocked_dish_map() -> Dictionary:
	var result: Dictionary = {}
	if dish_pouch != null:
		for k in dish_pouch.unlocked_keys():
			result[String(k)] = true
	return result

func _resolve_board() -> Board:
	if not _get_world.is_valid():
		return null
	var world: Variant = _get_world.call()
	if world is Board:
		return world as Board
	if world is Node and "board" in world and world.board is Board:
		return world.board as Board
	return null

func _is_tower_already_owned(tower: TowerData) -> bool:
	var board := _resolve_board()
	return board != null and board.has_tower_type(tower)

func _resolve_hero_id() -> StringName:
	if not _get_hero_id.is_valid():
		return &""
	var raw: Variant = _get_hero_id.call()
	return raw as StringName if raw is StringName else StringName(str(raw))

func _tier_key(tier: Enemy.EnemyTier) -> String:
	match tier:
		Enemy.EnemyTier.BOSS:
			return "boss"
		Enemy.EnemyTier.ELITE:
			return "elite"
		_:
			return "normal"

func _tower_label(tower: TowerData) -> String:
	if tower == null:
		return "Tower"
	if "display_name" in tower and tower.display_name != "":
		return tower.display_name
	return tower.resource_name if tower.resource_name != "" else "Tower"

func _dish_label(dish: DishData) -> String:
	if dish == null:
		return "Dish"
	if "display_name" in dish and dish.display_name != "":
		return dish.display_name
	return dish.resource_name if dish.resource_name != "" else "Dish"

func _ingredient_label(ing: IngredientData) -> String:
	if ing == null:
		return "Ingredient"
	if "display_name" in ing and ing.display_name != "":
		return ing.display_name
	return ing.resource_name if ing.resource_name != "" else "Ingredient"
