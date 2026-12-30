class_name RunChoiceCatalog
extends Resource

@export var choices: Array[RunChoice] = []

func get_all() -> Array[RunChoice]:
	var out: Array[RunChoice] = []
	for choice in choices:
		if choice != null:
			out.append(choice)
	return out

func get_by_id(choice_id: StringName) -> RunChoice:
	if choice_id == &"":
		return null
	for choice in choices:
		if choice != null and choice.id == choice_id:
			return choice
	return null

func get_by_kind(kind: RunChoice.Kind) -> Array[RunChoice]:
	var out: Array[RunChoice] = []
	for choice in choices:
		if choice != null and choice.kind == kind:
			out.append(choice)
	return out

func roll_choices(
	count: int = 3,
	rng: RandomNumberGenerator = null,
	used_ids: Dictionary = {},
	allowed_kinds: Array[RunChoice.Kind] = []
) -> Array[RunChoice]:
	var candidates: Array[RunChoice] = []
	for choice in choices:
		if choice == null:
			continue
		if choice.once_per_run and choice.id != &"" and used_ids.has(choice.id):
			continue
		if not allowed_kinds.is_empty() and not allowed_kinds.has(choice.kind):
			continue
		candidates.append(choice)

	if candidates.is_empty():
		return []

	var generator := rng if rng != null else RandomNumberGenerator.new()
	if rng == null:
		generator.randomize()

	for i in range(candidates.size() - 1, 0, -1):
		var j := generator.randi_range(0, i)
		var tmp := candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp

	var take := mini(maxi(1, count), candidates.size())
	return candidates.slice(0, take)
