## A themed set of content played between bosses.
## Leave a field empty to fall back to the global/default content configured on
## the controller that consumes it.
class_name CycleData
extends Resource

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var theme_summary: String = ""

@export_group("Combat")
@export var normal_enemy_scene: PackedScene
## Enemy scenes randomly selected for ordinary waves in this cycle.
@export var normal_enemy_scenes: Array[PackedScene] = []
@export var elite_enemy_scene: PackedScene
@export var soul_mite_scene: PackedScene
@export var boss_scene: PackedScene

@export_group("Choices")
@export var event_choices: RunChoiceDropTable
@export var reward_choices: RunChoiceDropTable
## Shown as the first event of this cycle, in this exact order.
@export var opening_choices: Array[RunChoice] = []

@export_group("Cycle Shape")
@export_range(1, 8, 1) var actions_before_boss: int = 3
@export var opening_label: String = ""
@export var pre_boss_label: String = ""
