class_name UrchinEnemy
extends Enemy

@export_range(0.0, 2.0, 0.05) var melee_reflect_ratio: float = 0.5

func _ready() -> void:
	super._ready()

func _find_attack_target() -> Unit:
	return null

func perform_attack(_target: Unit) -> void:
	pass

func take_damage_from(source: Unit, amount: int, damage_type: UnitStats.DamageType = UnitStats.DamageType.PHYSICAL, is_melee: bool = false) -> void:
	var hp_before := hp
	super.take_damage_from(source, amount, damage_type, is_melee)
	if not is_melee or source == null or not is_instance_valid(source) or source == self:
		return
	var actual_damage := hp_before - hp
	if actual_damage <= 0.0 or source.is_downed or source.hp <= 0.0:
		return
	var reflected := maxi(1, roundi(actual_damage * melee_reflect_ratio))
	source.take_damage(reflected, UnitStats.DamageType.PHYSICAL)
	show_floating_message("Thorns!", Color(0.82, 0.94, 0.68, 1.0))
