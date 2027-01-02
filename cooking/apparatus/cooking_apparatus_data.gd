class_name CookingApparatusData
extends Resource

enum Kind {
	POT,
	SKILLET,
	SKEWER,
	VIAL,
}

@export var id: StringName = &""
@export var display_name: String = ""
@export var icon: Texture2D
@export var kind: Kind = Kind.POT

@export_range(1, 16, 1) var max_slots: int = 3
@export var modifier_scale: float = 1.0
@export var output_dish_name: String = ""

## Most apparatuses are permanent kitchen tools. Enable this only for rare,
## consumable tools that should be earned and spent as charges.
@export var uses_charges: bool = false
@export var max_charges: int = 3
@export var charges_per_drop: int = 1
@export var charges_consumed_on_cook: int = 1

@export_multiline var description: String = ""

func apparatus_key() -> StringName:
	if id != &"":
		return id
	if resource_path != "":
		return StringName(resource_path)
	if display_name != "":
		return StringName(display_name)
	return StringName(resource_name)

func resolved_display_name() -> String:
	if display_name != "":
		return display_name
	if id != &"":
		return String(id)
	return resource_name

func effective_max_charges() -> int:
	return maxi(1, max_charges)

func effective_charges_per_drop() -> int:
	return maxi(1, charges_per_drop)

func effective_cook_cost() -> int:
	return maxi(0, charges_consumed_on_cook) if uses_charges else 0

func effective_modifier_scale() -> float:
	return modifier_scale if modifier_scale > 0.0 else 1.0

func matches_kind(target_kind: Kind) -> bool:
	return kind == target_kind
