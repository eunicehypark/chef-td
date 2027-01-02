class_name SkillCooldownReductionDishEffect
extends DishEffect

@export_range(0.0, 0.9, 0.01) var reduction_fraction: float = 0.25
@export_multiline var description: String = ""

func can_apply_to_unit(target: Unit) -> bool:
	return target is Talax and skill_id != &"" and (target as Talax).can_reduce_skill_cooldown(skill_id)

func apply_to_unit(target: Unit) -> bool:
	if not can_apply_to_unit(target):
		return false
	return (target as Talax).apply_skill_cooldown_reduction(skill_id, reduction_fraction)

func get_description() -> String:
	return description
