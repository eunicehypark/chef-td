class_name GrantSpecialEffectDishEffect
extends DishEffect

@export var special_effect_id: StringName = &""
@export_range(1, 99, 1) var stacks: int = 1
@export_multiline var description: String = ""

func apply_to_unit(target: Unit) -> bool:
	if target == null or special_effect_id == &"" or not target.has_method("grant_special_effect"):
		return false
	target.call("grant_special_effect", special_effect_id, stacks)
	return true

func can_apply_to_unit(target: Unit) -> bool:
	return target != null and special_effect_id != &"" and target.has_method("grant_special_effect")

func get_description() -> String:
	return description
