class_name StatModifier
extends Resource

enum Operation { ADD_FLAT, MULTIPLY_PCT }
enum Scope { META_BASE, RUN_EVENT }

@export var stat_name: StringName = &"attack_damage"
@export var operation: Operation = Operation.MULTIPLY_PCT
@export var value: float = 0.15            # 0.15 = +15% for MULTIPLY_PCT, 10.0 = +10 for ADD_FLAT
@export var duration_waves: int = -1        # -1 = rest of run (or permanent for meta), >0 = ticks down per wave
@export var source_label: String = ""
