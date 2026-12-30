class_name DishDropTable
extends Resource

@export var catalog: DishCatalog
@export var auto_populate_from_catalog: bool = true

@export_range(0.0, 1.0, 0.01) var normal_chance: float = 0.0
@export_range(0.0, 1.0, 0.01) var elite_chance: float = 0.15
@export_range(0.0, 1.0, 0.01) var boss_chance: float = 0.60

@export var pool: Array[DishData] = []
@export var excluded_uids: Array[String] = []
@export var skip_already_unlocked: bool = true

func roll_drop(
	rng: RandomNumberGenerator,
	enemy_tier: Enemy.EnemyTier = Enemy.EnemyTier.NORMAL,
	unlocked_keys: Dictionary = {}
) -> DishData:
	if rng == null:
		return null

	var chance := _chance_for_tier(enemy_tier)
	if chance <= 0.0 or rng.randf() > chance:
		return null

	var candidates := _effective_pool(unlocked_keys)
	if candidates.is_empty():
		return null

	return candidates[rng.randi_range(0, candidates.size() - 1)]

func _chance_for_tier(enemy_tier: Enemy.EnemyTier) -> float:
	match enemy_tier:
		Enemy.EnemyTier.NORMAL:
			return normal_chance
		Enemy.EnemyTier.ELITE:
			return elite_chance
		Enemy.EnemyTier.BOSS:
			return boss_chance
	return normal_chance

func _effective_pool(unlocked_keys: Dictionary) -> Array[DishData]:
	var out: Array[DishData] = []
	var seen: Dictionary = {}

	var sources: Array[DishData] = []
	sources.append_array(pool)
	if auto_populate_from_catalog and catalog != null:
		sources.append_array(catalog.get_dishes())

	for dish in sources:
		if dish == null or _is_excluded(dish):
			continue
		var key := _dish_key(dish)
		if seen.has(key):
			continue
		if skip_already_unlocked and unlocked_keys.has(key):
			continue
		out.append(dish)
		seen[key] = true

	return out

func _is_excluded(dish: DishData) -> bool:
	return dish.uid != "" and excluded_uids.has(dish.uid)

func _dish_key(dish: DishData) -> String:
	if dish.uid != "":
		return dish.uid
	if dish.resource_path != "":
		return dish.resource_path
	return dish.display_name if dish.display_name != "" else str(dish.get_instance_id())
