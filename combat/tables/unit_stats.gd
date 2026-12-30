## Reusable combat and resource stat block for heroes, towers, and enemies.
class_name UnitStats
extends Resource

## Damage categories used for mitigation and resistance calculations.
enum DamageType {
	PHYSICAL, ## Mitigated by [member armor].
	MAGIC,    ## Mitigated by [member magic_resist].
	TRUE,     ## Ignores armor and magic resistance.
}

@export_group("Health")
## Maximum health points for the unit.
@export var max_hp: int = 100
## Health points restored per second outside of combat/freeze restrictions.
@export var hp_regen: float = 0.0

@export_group("Resource")
## Display label for the unit's secondary resource (e.g., "Mana", "Water", "Heat").
@export var unit_resource_name: String = "Mana"
## Upper cap for the unit's secondary resource.
@export var max_resource: float = 100.0
## Starting amount of the secondary resource when initialized. -1 to set at maximum.
@export var start_resource: float = -1
## Secondary resource regenerated per second.
@export var resource_regen: float = 5.0
## When true, secondary resource regeneration only ticks during active combat.
@export var resource_regen_combat_only: bool = true
## Optional ratio (0..1) above which bonus resource-linked HP regen can trigger.
## should be removed and implemented in Talax specifically (check if used anywhere else)
@export var high_resource_threshold: float = 0.50
## Fraction of [member max_resource] granted as bonus HP regen above [member high_resource_threshold].
## should be removed and implemented in Talax specifically (check if used anywhere else)
@export var high_resource_hp_regen_ratio: float = 0.0

@export_group("Offense")
## Base physical attack damage dealt by standard attacks.
@export var attack_damage: int = 10
## Base magic damage dealt when using magic-typed attacks.
@export var magic_damage: int = 0
## Final damage modifier (always applied after all other scalings calculated; damage * damage_modifier)
@export var damage_modifier: float = 1.0
## Maximum attack reach in world pixels.
@export var attack_range: float = 180.0
## Damage type used by [method get_default_damage] and standard attacks.
@export var default_damage_type: DamageType = DamageType.PHYSICAL

@export_group("Defense")
## Defense rating that reduces incoming [enum DamageType.PHYSICAL] damage.
@export var armor: float = 0.0
## Resistance rating that reduces incoming [enum DamageType.MAGIC] damage.
@export var magic_resist: float = 0.0
## Final damage reduction modifier (always applied after all other scalings calculated; damage_taken *
## damage_reduction_modifier)
@export var damage_reduction_modifier: float = 1.0

## Computes final damage after applying mitigation for [param damage_type] (minimum 1 for non-true damage).
## input should be dictionary with (DamageType) damage_type : (int) damage done by attack
## input (int, DamageType) also works if only one damage type
func calculate_damage_taken(amount: int, damage_type: DamageType, damage_dict: Dictionary = {}) -> int:
	var final_amount : float = 0.0
	
	if not damage_dict:
		damage_dict = {damage_type:amount}

	for type in damage_dict:
		var damage_amount :float = damage_dict[type]
		var mitigation := 0.0

		match type:
			DamageType.TRUE:
				pass
			DamageType.PHYSICAL:
				mitigation = armor
			DamageType.MAGIC:
				mitigation = magic_resist

		var multiplier := 100.0 / (100.0 + maxf(0.0, mitigation))
			
		final_amount += damage_amount*multiplier
	
	final_amount *= damage_reduction_modifier
	
	return final_amount

## Returns [member magic_damage] if [member default_damage_type] is magic, otherwise [member attack_damage].
func get_default_damage() -> int:
	return magic_damage if default_damage_type == DamageType.MAGIC else attack_damage

## Returns [member start_resource] clamped to [0, max_resource].
func get_clamped_start_resource() -> float:
	var initial := max_resource if start_resource < 0.0 else start_resource
	return clampf(initial, 0.0, maxf(0.0, max_resource))
