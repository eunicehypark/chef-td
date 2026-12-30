## Tracks unlocked dishes/recipes for the active context and keeps a lookup catalog.
class_name DishPouch
extends RefCounted

## Emitted with the current unlocked `Array[StringName]` keys whenever the pouch changes.
signal changed(unlocked_ids: Array[StringName])

## Maps dish key (`StringName`) to `true` when unlocked.
var unlocked: Dictionary = {}
## Maps dish key (`StringName`) to its `DishData` resource.
var catalog: Dictionary = {}

## Returns the canonical lookup key for a dish, or `&""` if null.
func key_for(dish: DishData) -> StringName:
	if dish == null:
		return &""
	if dish.uid != "":
		return StringName(dish.uid)
	if dish.resource_path != "":
		return StringName(dish.resource_path)
	if dish.display_name != "":
		return StringName(dish.display_name)
	return StringName(dish.resource_name)

## Registers and unlocks `dish`; returns `true` if newly unlocked and emits `changed`.
func add_dish(dish: DishData) -> bool:
	if dish == null:
		return false
	var k := key_for(dish)
	if k == &"":
		return false
	catalog[k] = dish
	if bool(unlocked.get(k, false)):
		return false
	unlocked[k] = true
	changed.emit(unlocked_keys())
	return true

## Returns `true` if `dish` is currently marked unlocked in this pouch.
func has_dish(dish: DishData) -> bool:
	if dish == null:
		return false
	var k := key_for(dish)
	return k != &"" and bool(unlocked.get(k, false))

## Returns all currently unlocked dish keys as a typed `Array[StringName]`.
func unlocked_keys() -> Array[StringName]:
	var out: Array[StringName] = []
	for k in unlocked.keys():
		if bool(unlocked.get(k, false)):
			out.append(StringName(k))
	return out

## Returns all unlocked `DishData` entries present in `catalog`.
func entries() -> Array[DishData]:
	var out: Array[DishData] = []
	for k in unlocked.keys():
		if bool(unlocked.get(k, false)):
			var dish := catalog.get(k) as DishData
			if dish != null:
				out.append(dish)
	return out

## Clears unlocked flags and catalog entries, then emits `changed` with a typed empty array.
func clear() -> void:
	unlocked.clear()
	catalog.clear()
	var empty: Array[StringName] = []
	changed.emit(empty)
