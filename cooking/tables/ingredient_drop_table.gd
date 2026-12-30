class_name IngredientDropTable
extends Resource

@export var catalog: IngredientCatalog
@export var auto_populate_from_catalog: bool = true
@export var include_souls_from_catalog: bool = false

@export_range(0.0, 1.0, 0.01) var common_chance: float = 0.25
@export var common_pool: Array[IngredientData] = []

@export_range(0.0, 1.0, 0.01) var rare_chance: float = 0.35
@export var rare_pool: Array[IngredientData] = []

@export_range(0.0, 1.0, 0.01) var legendary_chance: float = 0.03
@export var legendary_pool: Array[IngredientData] = []

@export_range(0.0, 1.0, 0.01) var soul_chance: float = 1.0
@export var soul_pool: Array[IngredientData] = []

func roll_drops(
	rng: RandomNumberGenerator,
	hero_id: StringName = &"",
	enemy_tier: Enemy.EnemyTier = Enemy.EnemyTier.NORMAL
) -> Array[IngredientData]:
	var drops: Array[IngredientData] = []
	if rng == null:
		return drops

	var effective_common := _merged_pool(common_pool, IngredientData.Rarity.COMMON)
	var effective_rare := _merged_pool(rare_pool, IngredientData.Rarity.RARE)
	var effective_legendary := _merged_pool(legendary_pool, IngredientData.Rarity.LEGENDARY)
	var effective_soul := _merged_pool(soul_pool, IngredientData.Rarity.SOUL)

	match enemy_tier:
		Enemy.EnemyTier.NORMAL:
			var common_pick: IngredientData = _pick_filtered(effective_common, IngredientData.Rarity.COMMON, hero_id, rng)
			if common_pick != null and rng.randf() <= common_chance:
				drops.append(common_pick)
		Enemy.EnemyTier.ELITE:
			var rare_pick: IngredientData = _pick_filtered(effective_rare, IngredientData.Rarity.RARE, hero_id, rng)
			if rare_pick != null and rng.randf() <= rare_chance:
				drops.append(rare_pick)
		Enemy.EnemyTier.BOSS:
			var soul_pick: IngredientData = _pick_filtered(effective_soul, IngredientData.Rarity.SOUL, hero_id, rng)
			if soul_pick != null and rng.randf() <= soul_chance:
				drops.append(soul_pick)

	# Legendary ingredients can drop from any enemy tier
	var legendary_pick: IngredientData = _pick_filtered(effective_legendary, IngredientData.Rarity.LEGENDARY, hero_id, rng)
	if legendary_pick != null and rng.randf() <= legendary_chance:
		drops.append(legendary_pick)

	return drops

func _merged_pool(explicit_pool: Array[IngredientData], rarity: IngredientData.Rarity) -> Array[IngredientData]:
	var out: Array[IngredientData] = []
	var seen: Dictionary = {}

	for item in explicit_pool:
		if item == null:
			continue
		out.append(item)
		seen[_item_key(item)] = true

	if not auto_populate_from_catalog or catalog == null:
		return out
	if rarity == IngredientData.Rarity.SOUL and not include_souls_from_catalog:
		return out

	for item in catalog.get_by_rarity(rarity):
		if item == null:
			continue
		var key := _item_key(item)
		if seen.has(key):
			continue
		out.append(item)
		seen[key] = true

	return out

func _item_key(item: IngredientData) -> String:
	if "id" in item and StringName(item.id) != &"":
		return String(item.id)
	if item.resource_path != "":
		return item.resource_path
	return item.display_name if ("display_name" in item and item.display_name != "") else str(item.get_instance_id())

func _pick_filtered(
	pool: Array[IngredientData],
	expected_rarity: IngredientData.Rarity,
	hero_id: StringName,
	rng: RandomNumberGenerator
) -> IngredientData:
	if pool.is_empty():
		return null

	var candidates: Array[IngredientData] = []
	for item in pool:
		if item == null or item.rarity != expected_rarity or not item.can_drop_from_enemies:
			continue
		if item.hero_id != &"" and hero_id != &"" and item.hero_id != hero_id:
			continue
		candidates.append(item)

	if candidates.is_empty():
		return null
	return candidates[rng.randi_range(0, candidates.size() - 1)]
