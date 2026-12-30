class_name DishEffect
extends Resource

## Applies this reusable effect to an allied unit. Override in concrete effects.
func apply_to_unit(_target: Unit) -> bool:
	return false

## Returns whether this effect can be applied to the target before any effects run.
func can_apply_to_unit(_target: Unit) -> bool:
	return false

## Returns whether this effect can be applied to the current run.
func can_apply_to_run(_run_state: RunState) -> bool:
	return false

## Applies this reusable effect to the shared run state.
func apply_to_run(_run_state: RunState) -> bool:
	return false

## Player-facing effect summary used by dish and skill tooltips.
func get_description() -> String:
	return ""
