class_name TowerDropTable
extends Resource

@export var pool: Array[TowerData] = []
@export var excluded_ids: Array[StringName] = []

@export_range(0.0, 10.0, 0.1) var normal_weight: float = 1.0
@export_range(0.0, 10.0, 0.1) var elite_weight: float = 1.5
@export_range(0.0, 10.0, 0.1) var boss_weight: float = 2.0

func roll_drop(
	rng: RandomNumberGenerator,
	enemy_tier: Enemy.EnemyTier = Enemy.EnemyTier.NORMAL
) -> TowerData:
	if rng == null:
		return null
	if _weight_for_tier(enemy_tier) <= 0.0:
		return null
	var candidates := _effective_pool()
	if candidates.is_empty():
		return null
	return candidates[rng.randi_range(0, candidates.size() - 1)]

func _weight_for_tier(enemy_tier: Enemy.EnemyTier) -> float:
	match enemy_tier:
		Enemy.EnemyTier.ELITE:
			return elite_weight
		Enemy.EnemyTier.BOSS:
			return boss_weight
		_:
			return normal_weight

func _effective_pool() -> Array[TowerData]:
	var out: Array[TowerData] = []
	var seen: Dictionary = {}
	for tower in pool:
		if tower == null:
			continue
		if "id" in tower and tower.id != &"" and excluded_ids.has(tower.id):
			continue
		var key := _tower_key(tower)
		if seen.has(key):
			continue
		out.append(tower)
		seen[key] = true
	return out

func _tower_key(tower: TowerData) -> String:
	if "id" in tower and StringName(tower.id) != &"":
		return String(tower.id)
	if tower.resource_path != "":
		return tower.resource_path
	return tower.display_name if ("display_name" in tower and tower.display_name != "") else str(tower.get_instance_id())
