class_name DishApplicationRule
extends Resource

## Stable key used to share a run-scoped application limit across dishes.
@export var application_key: StringName = &""
## Zero means unlimited. Positive values cap successful applications per run.
@export_range(0, 999, 1) var max_applications_per_run: int = 0

func resolved_key(dish: DishData) -> StringName:
	if application_key != &"":
		return application_key
	if dish == null:
		return &""
	if dish.uid != "":
		return StringName(dish.uid)
	return StringName(dish.resource_path)

func is_limited() -> bool:
	return max_applications_per_run > 0
