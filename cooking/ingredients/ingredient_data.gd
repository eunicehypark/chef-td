class_name IngredientData
extends Resource

enum Rarity {
	COMMON,
	RARE,
	LEGENDARY,
	SOUL
}

@export var id: StringName = &""
@export var display_name: String = ""
@export var icon: Texture2D
@export_multiline var description: String = ""
@export var rarity: Rarity = Rarity.COMMON
@export var hero_id: StringName = &"" # Empty = any hero; set for SOUL ingredients
## When false, this ingredient is excluded from random enemy ingredient drops.
@export var can_drop_from_enemies: bool = true

# Used by COMMON (flat) and RARE (pct) campfire recipes
@export var modifiers: Array[StatModifier] = []

# Used by LEGENDARY ingredients for non-stat mechanics
@export var special_effect_id: StringName = &""

# Used by SOUL ingredients for hub/meta progression
@export var soul_perk_id: StringName = &""
@export var permanent_modifiers: Array[StatModifier] = []
