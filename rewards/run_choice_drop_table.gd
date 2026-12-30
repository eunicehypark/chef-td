class_name RunChoiceDropTable
extends Resource

@export var catalog: RunChoiceCatalog
@export var auto_populate_from_catalog: bool = true

@export var pool: Array[RunChoice] = []
@export var excluded_ids: Array[StringName] = []

@export_range(0.0, 10.0, 0.1) var normal_weight: float = 1.0
@export_range(0.0, 10.0, 0.1) var elite_weight: float = 1.5
@export_range(0.0, 10.0, 0.1) var boss_weight: float = 2.0

# Optional per-choice weight overrides keyed by RunChoice.id (e.g. &"pact_of_ash": 0.4)
@export var weight_overrides: Dictionary = {}

# Optional per-kind multipliers for event phases (e.g. RunChoice.Kind.PACT -> 0.5)
@export var kind_weights: Dictionary = {}

func roll_choices(
	count: int = 3,
	rng: RandomNumberGenerator = null,
	used_ids: Dictionary = {},
	enemy_tier: Enemy.EnemyTier = Enemy.EnemyTier.NORMAL,
	allowed_kinds: Array[RunChoice.Kind] = []
) -> Array[RunChoice]:
	var target_count := maxi(1, count)
	var candidates := _build_candidates(used_ids, allowed_kinds)
	if candidates.is_empty():
		return []

	var generator := rng if rng != null else RandomNumberGenerator.new()
	if rng == null:
		generator.randomize()

	var remaining: Array[RunChoice] = candidates.duplicate()
	var picked: Array[RunChoice] = []

	while picked.size() < target_count and not remaining.is_empty():
		var total_weight := 0.0
		var weights: Array[float] = []
		weights.resize(remaining.size())

		for i in range(remaining.size()):
			var w := _weight_for_choice(remaining[i], enemy_tier)
			weights[i] = w
			total_weight += w

		if total_weight <= 0.0:
			# Fallback to uniform sampling if all configured weights are 0
			var idx := generator.randi_range(0, remaining.size() - 1)
			picked.append(remaining[idx])
			remaining.remove_at(idx)
			continue

		var roll := generator.randf() * total_weight
		var acc := 0.0
		var chosen_idx := remaining.size() - 1
		for i in range(remaining.size()):
			acc += weights[i]
			if roll <= acc:
				chosen_idx = i
				break

		picked.append(remaining[chosen_idx])
		remaining.remove_at(chosen_idx)

	return picked

func _build_candidates(
	used_ids: Dictionary,
	allowed_kinds: Array[RunChoice.Kind]
) -> Array[RunChoice]:
	var sources: Array[RunChoice] = []
	sources.append_array(pool)
	if auto_populate_from_catalog and catalog != null:
		sources.append_array(catalog.get_all())

	var out: Array[RunChoice] = []
	var seen: Dictionary = {}

	for choice in sources:
		if choice == null or _is_excluded(choice):
			continue
		if choice.once_per_run and choice.id != &"" and used_ids.has(choice.id):
			continue
		if not allowed_kinds.is_empty() and not allowed_kinds.has(choice.kind):
			continue
		var key := _choice_key(choice)
		if seen.has(key):
			continue
		seen[key] = true
		out.append(choice)

	return out

func _weight_for_choice(choice: RunChoice, enemy_tier: Enemy.EnemyTier) -> float:
	var base := _weight_for_tier(enemy_tier)
	if choice.id != &"" and weight_overrides.has(choice.id):
		base = maxf(0.0, float(weight_overrides[choice.id]))

	var kind_mult := 1.0
	if kind_weights.has(choice.kind):
		kind_mult = maxf(0.0, float(kind_weights[choice.kind]))
	elif kind_weights.has(int(choice.kind)):
		kind_mult = maxf(0.0, float(kind_weights[int(choice.kind)]))

	return base * kind_mult

func _weight_for_tier(enemy_tier: Enemy.EnemyTier) -> float:
	match enemy_tier:
		Enemy.EnemyTier.ELITE:
			return elite_weight
		Enemy.EnemyTier.BOSS:
			return boss_weight
		_:
			return normal_weight

func _is_excluded(choice: RunChoice) -> bool:
	return choice.id != &"" and excluded_ids.has(choice.id)

func _choice_key(choice: RunChoice) -> String:
	if choice.id != &"":
		return String(choice.id)
	if choice.resource_path != "":
		return choice.resource_path
	return choice.title if choice.title != "" else str(choice.get_instance_id())
