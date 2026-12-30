class_name RunProfile
extends Resource

const SAVE_PATH: String = "user://run_profile.tres"
const DUPLICATE_SOUL_CURRENCY_REFUND: int = 50

@export var currency: int = 0
@export var lifetime_waves_cleared: int = 0
@export var upgrade_ranks: Dictionary = {} # StringName -> int
@export var meta_modifiers: Array[StatModifier] = []
@export var unlocked_souls: Dictionary = {} # StringName -> bool

func get_rank(upgrade_id: StringName) -> int:
	return int(upgrade_ranks.get(upgrade_id, 0))

func has_soul_perk(perk_id: StringName) -> bool:
	return perk_id != &"" and bool(unlocked_souls.get(perk_id, false))

func add_currency(amount: int) -> void:
	currency = maxi(0, currency + amount)

func spend_currency(cost: int) -> bool:
	if cost <= 0:
		return true
	if currency < cost:
		return false
	currency -= cost
	return true

func add_meta_modifier(mod: StatModifier, upgrade_id: StringName = &"", rank_delta: int = 1) -> void:
	if mod == null:
		return
	var persisted := mod.duplicate(true) as StatModifier
	persisted.duration_waves = -1
	if persisted.source_label == "" and upgrade_id != &"":
		persisted.source_label = String(upgrade_id)
	meta_modifiers.append(persisted)

	if upgrade_id != &"" and rank_delta != 0:
		upgrade_ranks[upgrade_id] = get_rank(upgrade_id) + rank_delta

func claim_soul_ingredient(ingredient: IngredientData, current_hero_id: StringName) -> bool:
	if ingredient == null or ingredient.rarity != IngredientData.Rarity.SOUL:
		return false
	if ingredient.hero_id != &"" and ingredient.hero_id != current_hero_id:
		return false

	var perk_id: StringName = ingredient.soul_perk_id
	if perk_id != &"":
		if has_soul_perk(perk_id):
			return false
		unlocked_souls[perk_id] = true

	for mod in ingredient.permanent_modifiers:
		if mod == null:
			continue
		var persisted := mod.duplicate(true) as StatModifier
		persisted.duration_waves = -1
		if persisted.source_label == "":
			persisted.source_label = ingredient.display_name if ingredient.display_name != "" else String(perk_id)
		meta_modifiers.append(persisted)

	return true

func save_profile(path: String = SAVE_PATH) -> Error:
	return ResourceSaver.save(self, path)

static func load_or_create(path: String = SAVE_PATH) -> RunProfile:
	if ResourceLoader.exists(path):
		var loaded := ResourceLoader.load(path) as RunProfile
		if loaded != null:
			return loaded
	return RunProfile.new()
