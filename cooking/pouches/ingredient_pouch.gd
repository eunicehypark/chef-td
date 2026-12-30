## Tracks run-scoped ingredient counts and keeps a lookup table of seen definitions.
class_name IngredientPouch
extends RefCounted

## Emitted whenever ingredient counts change (including clears).
signal changed(counts: Dictionary)

## Maps ingredient key (`StringName`) to owned quantity (`int`).
var counts: Dictionary = {}
## Maps ingredient key (`StringName`) to its `IngredientData` resource.
var catalog: Dictionary = {}

## Returns the canonical lookup key for an ingredient, or `&""` if null.
func key_for(item: IngredientData) -> StringName:
	if item == null:
		return &""
	if item.id != &"":
		return item.id
	if item.resource_path != "":
		return StringName(item.resource_path)
	if item.display_name != "":
		return StringName(item.display_name)
	return StringName(item.resource_name)

## Adds `amount` copies of `item` to the pouch and emits `changed`.
func add_item(item: IngredientData, amount: int = 1) -> void:
	if item == null or amount <= 0:
		return
	var k := key_for(item)
	if k == &"":
		return
	catalog[k] = item
	counts[k] = int(counts.get(k, 0)) + amount
	changed.emit(counts.duplicate())

## Returns the owned quantity of `item` in the pouch.
func count_for(item: IngredientData) -> int:
	if item == null:
		return 0
	var k := key_for(item)
	return int(counts.get(k, 0)) if k != &"" else 0

## Returns the total owned quantity across all ingredients matching `rarity`.
func count_by_rarity(rarity: IngredientData.Rarity) -> int:
	var total := 0
	for k in counts.keys():
		var item := catalog.get(k) as IngredientData
		if item != null and item.rarity == rarity:
			total += int(counts[k])
	return total

## Consumes `amount` copies of `item` if available; returns `false` without mutating on failure.
func consume_item(item: IngredientData, amount: int = 1) -> bool:
	if item == null or amount <= 0:
		return false
	var k := key_for(item)
	if k == &"":
		return false
	var have := int(counts.get(k, 0))
	if have < amount:
		return false
	counts[k] = have - amount
	changed.emit(counts.duplicate())
	return true

## Returns an array of `{"key", "item", "count"}` dictionaries for all non-zero entries.
func entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in counts.keys():
		var cnt := int(counts[k])
		var item := catalog.get(k) as IngredientData
		if item != null and cnt > 0:
			out.append({"key": k, "item": item, "count": cnt})
	return out

## Clears all counts and cached definitions, then emits `changed` with an empty dictionary.
func clear() -> void:
	counts.clear()
	catalog.clear()
	changed.emit({})
