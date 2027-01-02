class_name DishData
extends Resource

## Limits which allied units may receive this dish. Trail and expedition dishes
## should use [enum FeedTargetRule.HERO_ONLY], while ordinary combat dishes can
## retain the default [enum FeedTargetRule.ANY_ALLY].
enum FeedTargetRule {
	ANY_ALLY,
	HERO_ONLY,
	TOWER_ONLY,
	HERO_OR_TOWER,
}

## Whether the prepared food is consumed by a unit or applied to shared run state.
enum ApplicationScope { UNIT, RUN }

@export var uid: String = ""
@export var display_name: String = "Hearty Stew"
@export var icon: Texture2D
@export var ingredients: Array[IngredientData] = []
@export var modifiers: Array[StatModifier] = [] # Recipe bonus modifiers (skipped on fallback)
@export var base_stat_values: Dictionary = {} # Optional per-stat base values for % breakdown, e.g. {"attack_damage": 50.0}
@export var unlocked_by_default: bool = false
@export var is_fallback_dish: bool = false
@export var feed_target_rule: FeedTargetRule = FeedTargetRule.ANY_ALLY
@export var application_scope: ApplicationScope = ApplicationScope.UNIT
@export var special_effects: Array[StringName] = []
## Reusable effects applied to an allied unit when this food is consumed.
@export var effects: Array[DishEffect] = []
## Optional successful-application cap shared across the current run.
@export var application_rule: DishApplicationRule
## Skill improved by this dish. Empty for ordinary dishes.
@export var upgrade_skill_id: StringName = &""
## Additional skills this dish can upgrade. A serving upgrades one selected skill.
@export var upgrade_skill_ids: Array[StringName] = []
## Allows this skill-upgrade dish to be applied repeatedly, adding its effect stacks each time.
@export var upgrade_stackable: bool = false
## Player-facing explanation shown on the upgraded skill's inspection tooltip.
@export_multiline var upgrade_effect_description: String = ""
@export var notes: String = ""
@export var required_apparatus: CookingApparatusData
@export_range(0, 99, 1) var apparatus_charges_cost: int = 0
## Optional hero restriction for recipes that only a specific hero can use.
@export var required_hero_id: StringName = &""
## Optional tower ownership restriction for recipes tied to a specific tower.
@export var required_tower_id: StringName = &""
## If set, cooking this recipe grants an ingredient instead of a prepared dish.
@export var output_ingredient: IngredientData

func get_upgrade_skill_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	if upgrade_skill_id != &"":
		ids.append(upgrade_skill_id)
	for skill_id in upgrade_skill_ids:
		if skill_id != &"" and not ids.has(skill_id):
			ids.append(skill_id)
	return ids

func is_skill_upgrade_dish() -> bool:
	return not get_upgrade_skill_ids().is_empty()

func supports_skill_upgrade(skill_id: StringName) -> bool:
	return skill_id != &"" and get_upgrade_skill_ids().has(skill_id)

func get_upgrade_effect_description(skill_id: StringName) -> String:
	for effect in effects:
		if effect == null or effect.skill_id != skill_id:
			continue
		var effect_description := effect.get_description().strip_edges()
		if effect_description != "":
			return effect_description
	if upgrade_effect_description.strip_edges() != "":
		return upgrade_effect_description
	return notes

var _is_baked: bool = false

func mark_baked() -> void:
	_is_baked = true

func get_required_apparatus_kind() -> CookingApparatusData.Kind:
	if required_apparatus != null:
		return required_apparatus.kind
	return CookingApparatusData.Kind.POT

func get_effective_charge_cost() -> int:
	if apparatus_charges_cost > 0:
		return apparatus_charges_cost
	if required_apparatus != null:
		return required_apparatus.effective_cook_cost()
	return 0

## Returns whether [param target] is an allowed living allied recipient.
## The cooking controller owns the final allied/living checks; this method only
## describes the dish's recipient rule.
func can_feed_target(target: Node) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	match feed_target_rule:
		FeedTargetRule.HERO_ONLY:
			return target is Hero
		FeedTargetRule.TOWER_ONLY:
			return target is Tower
		FeedTargetRule.HERO_OR_TOWER:
			return target is Hero or target is Tower
		_:
			return target is Unit

## Short player-facing description of [member feed_target_rule].
func get_feed_target_hint() -> String:
	match feed_target_rule:
		FeedTargetRule.HERO_ONLY:
			return "Feed to hero only"
		FeedTargetRule.TOWER_ONLY:
			return "Feed to a tower only"
		FeedTargetRule.HERO_OR_TOWER:
			return "Feed to hero or tower"
		_:
			return "Feed to any ally"

func get_effective_modifiers(ingredients_override: Array = []) -> Array[StatModifier]:
	if _is_baked and ingredients_override.is_empty():
		var baked_out: Array[StatModifier] = []
		for mod in modifiers:
			if mod != null:
				baked_out.append(mod)
		return baked_out

	var out: Array[StatModifier] = []
	var source: Array = ingredients_override if not ingredients_override.is_empty() else ingredients

	# Baseline: all stat modifiers from ingredients
	for entry in source:
		var item := entry as IngredientData
		if item == null or item.modifiers.is_empty():
			continue
		for mod in item.modifiers:
			if mod != null:
				out.append(mod)

	# Bonus recipe modifiers (excluded for fallback dishes)
	if not is_fallback_dish and not modifiers.is_empty():
		for mod in modifiers:
			if mod != null:
				out.append(mod)

	return out

func get_tooltip_text() -> String:
	var lines := PackedStringArray()
	lines.append(display_name if display_name != "" else "Stew")
	lines.append("Ingredients: %d" % ingredients.size())
	lines.append(get_feed_target_hint())

	if required_apparatus != null:
		var app_name := required_apparatus.resolved_display_name()
		var cost := get_effective_charge_cost()
		lines.append("Apparatus: %s (%d chg)" % [app_name, cost])
	if is_skill_upgrade_dish():
		var upgrade_labels := PackedStringArray()
		for skill_id in get_upgrade_skill_ids():
			upgrade_labels.append(String(skill_id))
		lines.append("Upgrade options: %s" % ", ".join(upgrade_labels))

	var effective_mods := get_effective_modifiers()
	if not effective_mods.is_empty():
		lines.append("Modifiers:")
		for summary_line in CookingController.format_modifiers_summary(effective_mods, base_stat_values):
			if summary_line != "":
				lines.append("  • %s" % summary_line)

	if not special_effects.is_empty():
		var effects := PackedStringArray()
		for eff in special_effects:
			effects.append(String(eff))
		lines.append("Effects: %s" % ", ".join(effects))
	for effect in self.effects:
		if effect == null:
			continue
		if effect.skill_id != &"":
			continue
		var effect_description := effect.get_description()
		if effect_description != "":
			lines.append(effect_description)

	if notes != "":
		lines.append(notes)

	return "\n".join(lines)
