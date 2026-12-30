class_name HubUpgrade
extends Resource

enum StackMode {
	APPEND_PER_RANK,
	MULTIPLY_RANK
}

@export var id: StringName = &"hub_atk"
@export var title: String = "Forged Blade"
@export var max_rank: int = 5
@export var base_cost: int = 50
@export var cost_step: int = 25
@export var stack_mode: StackMode = StackMode.MULTIPLY_RANK
@export var modifier: StatModifier

func get_cost(current_rank: int) -> int:
	return base_cost + cost_step * maxi(0, current_rank)
