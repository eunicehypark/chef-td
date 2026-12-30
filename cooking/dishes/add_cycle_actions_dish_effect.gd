class_name AddCycleActionsDishEffect
extends DishEffect

@export_range(1, 99, 1) var amount: int = 1
@export_multiline var description: String = ""

func can_apply_to_run(run_state: RunState) -> bool:
	return run_state != null and amount > 0

func apply_to_run(run_state: RunState) -> bool:
	if not can_apply_to_run(run_state):
		return false
	run_state.add_actions_per_cycle(amount)
	return true

func get_description() -> String:
	return description if description != "" else "+%d action(s) per cycle." % amount
