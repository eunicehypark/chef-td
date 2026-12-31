## Hero-specific active and toggleable passive skill definition.
class_name SkillData
extends AbilityData

enum Kind { ACTIVE, PASSIVE_TOGGLE }

@export_group("Hero Skill")
## Whether this skill is cast on demand or toggled as a passive.
@export var kind: Kind = Kind.ACTIVE
## AnimationPlayer clip played when toggling a passive skill.
@export var toggle_animation: StringName = &""

@export_group("Passive Toggle")
## Unique identifier tracked in Hero.active_passives.
@export var passive_id: StringName = &""
## Passive HP regeneration per second while toggled on.
@export var passive_regen_per_sec: float = 0.0
## Multiplicative outgoing damage modifier while toggled on.
@export var passive_damage_mult: float = 1.0
## Interval in seconds for periodic passives.
@export var passive_interval_sec: float = 0.0
## Radius in grid cells for aura or siphon passives.
@export var passive_radius_cells: float = 0.0
