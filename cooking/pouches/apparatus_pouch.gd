## Tracks run-scoped charges for cooking apparatuses and caches their definitions.
class_name ApparatusPouch
extends RefCounted

## Emitted whenever apparatus charges change (including clears).
signal changed(charges_by_id: Dictionary)

## Maps apparatus key (`StringName`) to remaining charges (`int`).
var charges: Dictionary = {}
## Maps apparatus key (`StringName`) to its `CookingApparatusData` resource.
var defs_by_id: Dictionary = {}

## Adds charges for `apparatus` (defaulting to `effective_charges_per_drop()`) and returns the delta applied.
func add_charges(apparatus: CookingApparatusData, amount: int = -1) -> int:
	if apparatus == null:
		return 0
	var key := apparatus.apparatus_key()
	if key == &"":
		return 0
	defs_by_id[key] = apparatus
	if not apparatus.uses_charges:
		if not charges.has(key):
			charges[key] = 0
			changed.emit(charges.duplicate())
		return 0
	var delta := amount if amount > 0 else apparatus.effective_charges_per_drop()
	var previous_val := int(charges.get(key, 0))
	var next_val := mini(apparatus.effective_max_charges(), previous_val + delta)
	charges[key] = next_val
	changed.emit(charges.duplicate())
	return next_val - previous_val

## Returns the remaining charges for `apparatus`.
func get_charges(apparatus: CookingApparatusData) -> int:
	if apparatus == null:
		return 0
	if not apparatus.uses_charges:
		return 999999
	var key := apparatus.apparatus_key()
	return int(charges.get(key, 0)) if key != &"" else 0

## Returns `true` if `apparatus` has at least `needed` charges (or its default cook cost).
func has_charges(apparatus: CookingApparatusData, needed: int = -1) -> bool:
	if apparatus == null:
		return true
	if not apparatus.uses_charges:
		return true
	var cost := needed if needed > 0 else apparatus.effective_cook_cost()
	return get_charges(apparatus) >= cost

## Consumes `needed` charges from `apparatus` if available; returns `false` without mutating on failure.
func consume_charges(apparatus: CookingApparatusData, needed: int = -1) -> bool:
	if apparatus == null:
		return true
	if not apparatus.uses_charges:
		return true
	var cost := needed if needed > 0 else apparatus.effective_cook_cost()
	if not has_charges(apparatus, cost):
		return false
	var key := apparatus.apparatus_key()
	charges[key] = int(charges.get(key, 0)) - cost
	changed.emit(charges.duplicate())
	return true

## Clears remaining charges (and optionally `defs_by_id`), then emits `changed`.
func clear(clear_defs: bool = false) -> void:
	charges.clear()
	if clear_defs:
		defs_by_id.clear()
	changed.emit({})
