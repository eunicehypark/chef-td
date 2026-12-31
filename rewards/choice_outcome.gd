class_name ChoiceOutcome
extends Resource

enum Action {
	NONE,
	TOWER_DRAFT,
	REVIVE_HEAL,
	HERO_STAT,
	ELITE_WAVE,
	PACT,
	UNLOCK_RECIPE,
}

@export var id: StringName = &""
@export var title_override: String = ""
@export var action: Action = Action.NONE

# Hero / wave effects
@export var revive_hero: bool = false
@export var hp_restore_ratio: float = 0.0
@export var hp_cost_ratio: float = 0.0
@export var resource_restore_ratio: float = 0.0
@export var resource_cost_ratio: float = 0.0
@export var attack_bonus: float = 0.0
@export var attack_range_increase: float = 0.0
@export var attack_range_decrease: float = 0.0
@export var next_wave_multiplier: float = 1.0
@export var modifiers: Array[StatModifier] = []
@export var penalty_modifiers: Array[StatModifier] = []

# Guaranteed grants
@export var tower_grants: Array[TowerData] = []
@export var ingredient_drops: Array[IngredientData] = []
@export var ingredient_drop_count: int = 1
@export var apparatus_charge_grants: Dictionary = {}
@export var apparatus_charge_grant_ranges: Dictionary = {}
@export var recipe_unlocks: Array[DishData] = []

# Weighted drop tables & draft rolls
@export var drop_rolls: int = 0
@export var ingredient_drop_table: IngredientDropTable
@export var ingredient_table_rolls: int = 0
@export var tower_drop_table: TowerDropTable
@export var tower_table_rolls: int = 0
@export var dish_drop_table: DishDropTable
@export var dish_table_rolls: int = 0
@export var apparatus_drop_table: ApparatusDropTable
@export var apparatus_table_rolls: int = 0

# Loss / sacrifice mechanics
@export var lose_random_tower_count: int = 0
@export var allow_losing_last_tower: bool = false
@export var sacrifice_tower_count: int = 0
@export var sacrifice_allow_last_tower: bool = false
@export var sacrifice_ingredient_count: int = 0
@export var sacrifice_ingredient_qty: int = 1

static func action_from_choice_kind(choice_kind: int) -> Action:
	match choice_kind:
		0: # RunChoice.Kind.TOWER
			return Action.TOWER_DRAFT
		1: # RunChoice.Kind.REVIVE_HEAL
			return Action.REVIVE_HEAL
		2: # RunChoice.Kind.HERO_STAT
			return Action.HERO_STAT
		3: # RunChoice.Kind.ELITE_WAVE
			return Action.ELITE_WAVE
		4: # RunChoice.Kind.PACT
			return Action.PACT
		_:
			return Action.NONE

func has_hp_cost() -> bool:
	return hp_cost_ratio > 0.0

func has_resource_cost() -> bool:
	return resource_cost_ratio > 0.0

func has_drops() -> bool:
	return (
		drop_rolls > 0
		or not tower_grants.is_empty()
		or not ingredient_drops.is_empty()
		or not apparatus_charge_grants.is_empty()
		or not apparatus_charge_grant_ranges.is_empty()
		or not recipe_unlocks.is_empty()
		or ingredient_drop_table != null
		or tower_drop_table != null
		or dish_drop_table != null
		or apparatus_drop_table != null
		or apparatus_drop_table != null
	)

func has_sacrifices() -> bool:
	return (
		lose_random_tower_count > 0
		or sacrifice_tower_count > 0
		or sacrifice_ingredient_count > 0
	)

func all_modifiers() -> Array[StatModifier]:
	var combined: Array[StatModifier] = []
	for mod in modifiers:
		if mod != null:
			combined.append(mod)
	for mod in penalty_modifiers:
		if mod != null:
			combined.append(mod)
	return combined
