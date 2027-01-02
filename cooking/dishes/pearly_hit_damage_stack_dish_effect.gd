class_name PearlyHitDamageStackDishEffect
extends DishEffect

func can_apply_to_unit(target: Unit) -> bool:
	return target is Pearly

func apply_to_unit(target: Unit) -> bool:
	if not can_apply_to_unit(target):
		return false
	return (target as Pearly).enable_hit_damage_stacking()

func get_description() -> String:
	return "Each Pearl Popper adds +1 damage for every unit Pearly has killed, and +1 damage per kill from now on. Multiple Poppers stack and last for this run."
