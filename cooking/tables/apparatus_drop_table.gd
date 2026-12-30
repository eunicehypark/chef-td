class_name ApparatusDropTable
extends Resource

@export var catalog: ApparatusCatalog
@export var auto_populate_from_catalog: bool = true

@export_range(0.0, 1.0, 0.01) var normal_chance: float = 0.10
@export_range(0.0, 1.0, 0.01) var elite_chance: float = 0.30
@export_range(0.0, 1.0, 0.01) var boss_chance: float = 1.0

@export var pool: Array[CookingApparatusData] = []
@export var excluded_ids: Array[StringName] = []

func roll_drop(
	rng: RandomNumberGenerator,
	enemy_tier: Enemy.EnemyTier = Enemy.EnemyTier.NORMAL
) -> CookingApparatusData:
	if rng == null:
		return null

	var chance := _chance_for_tier(enemy_tier)
	if chance <= 0.0 or rng.randf() > chance:
		return null

	var candidates := _effective_pool()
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

func _effective_pool() -> Array[CookingApparatusData]:
	var out: Array[CookingApparatusData] = []
	var seen: Dictionary = {}

	for item in pool:
		if item == null or _is_excluded(item):
			continue
		var key := _item_key(item)
		if seen.has(key):
			continue
		out.append(item)
		seen[key] = true

	if auto_populate_from_catalog and catalog != null:
		for item in catalog.get_all():
			if item == null or _is_excluded(item):
				continue
			var key := _item_key(item)
			if seen.has(key):
				continue
			out.append(item)
			seen[key] = true

	return out

func _is_excluded(item: CookingApparatusData) -> bool:
	return item.id != &"" and excluded_ids.has(item.id)

func _item_key(item: CookingApparatusData) -> String:
	if item.id != &"":
		return String(item.id)
	if item.resource_path != "":
		return item.resource_path
	return item.display_name if item.display_name != "" else str(item.get_instance_id())
