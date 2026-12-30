## Data-driven definition for active and toggleable passive hero skills.
class_name SkillData
extends Resource

enum Kind { ACTIVE, PASSIVE_TOGGLE }
enum TargetShape { TILE, LANE, GLOBAL }
enum HoverShape { TILE, RADIAL }
enum ResourceCostMode { FLAT, MAX_RESOURCE_PCT, CURRENT_RESOURCE_PCT }

@export_group("Identity")
## Label shown in HUD buttons, loadouts, and tooltips.
@export var display_name: String = "Skill"
## Lookup key used by hero scripts for custom skill overrides.
@export var skill_id: StringName = &""
## Optional fallback behavior key when skill_id is unset.
@export var behavior_id: StringName = &""
## Multi-line tooltip/Inspector description of the skill.
@export_multiline var description: String = ""
## Icon texture used by skill bars and swap menus.
@export var icon: Texture2D
## Whether this skill is cast on demand or toggled as a passive.
@export var kind: Kind = Kind.ACTIVE

@export_group("Animation & VFX")
## AnimationPlayer clip played when casting an active skill.
@export var cast_animation: StringName = &""
## AnimationPlayer clip played when toggling a passive skill.
@export var toggle_animation: StringName = &""
## Optional world VFX scene spawned on cast.
@export var cast_vfx_scene: PackedScene

@export_group("Resource Cost")
## How resource_cost is interpreted for affordability checks and spending.
@export var resource_cost_mode: ResourceCostMode = ResourceCostMode.FLAT
## Base cost value (flat units, or 0-100 percentage depending on resource_cost_mode).
@export var resource_cost: float = 0.0
## When true, casting dumps all remaining secondary resource (e.g., Water Hammer).
@export var consumes_all_resource: bool = false

@export_group("Targeting & Displacement")
## Targeting shape used by generic skill execution and board previews.
@export var target_shape: TargetShape = TargetShape.TILE
## Hover preview geometry: exact grid tile or a pure pixel-radius circle.
@export var hover_shape: HoverShape = HoverShape.TILE
## When true, casting requires a valid board cell selection.
@export var requires_target_cell: bool = true
## Directional anchor / cast reach in grid cells.
@export var range_cells: int = 2
## Radius in grid cells around the target tile (0 = single tile, 1 = 3x3).
@export var aoe_radius_cells: int = 0
## Dash distance in pixels for movement skills (e.g., Water Jet).
@export var dash_distance_px: float = 0.0
## Pushback distance in pixels applied to hit enemies.
@export var knockback_px: float = 0.0
## When true, dash/movement skills drag caught enemies toward the destination.
@export var drag_on_hit: bool = false

@export_group("Active Damage, CC & Healing")
## Cooldown in seconds between casts.
@export var cooldown: float = 8.0
## Flat base damage dealt to targets in the affected area.
@export var damage: int = 30
## Damage mitigation category for base and scaling damage.
@export var damage_type: UnitStats.DamageType = UnitStats.DamageType.MAGIC
## Extra damage dealt per unit of resource consumed (e.g., water_hammer_damage_per_water).
@export var resource_damage_ratio: float = 0.0
## Bonus damage as a fraction (0.0-1.0) of each target's max HP.
@export var max_hp_damage_pct: float = 0.0
## Stun duration in seconds (falls back to freeze if a target lacks stun).
@export var stun_duration: float = 0.0
## Freeze duration in seconds applied to hit enemies.
@export var freeze_duration: float = 0.0
## Flat HP restored to the casting hero.
@export var heal_hero_amount: int = 0
## Flat HP restored to allied towers.
@export var heal_towers_amount: int = 0

@export_group("Timed Buffs & Reflect")
## Duration in seconds for temporary buffs (e.g., Moisturized).
@export var buff_duration: float = 0.0
## Bonus HP regen per second granted as a fraction of the resource spent.
@export var buff_regen_from_cost_ratio: float = 0.0
## Flat incoming damage reduction granted as a fraction of the resource spent.
@export var flat_damage_reduction_from_cost_ratio: float = 0.0
## Duration in seconds for incoming damage reflection.
@export var reflect_duration: float = 0.0
## Fraction of incoming damage reflected back to the attacker.
@export var reflect_ratio: float = 0.5
## Damage type used for reflected damage.
@export var reflect_damage_type: UnitStats.DamageType = UnitStats.DamageType.MAGIC

@export_group("Empowered Attacks")
## Number of subsequent basic attacks that trigger bonus AoE damage.
@export var empowered_hits: int = 0
## Splash radius in pixels around the impacted enemy.
@export var empowered_aoe_radius_px: float = 96.0
## Bonus AoE damage as a fraction of each nearby enemy's max HP.
@export var empowered_max_hp_pct: float = 0.0
## Damage type used for empowered AoE splashes.
@export var empowered_damage_type: UnitStats.DamageType = UnitStats.DamageType.MAGIC

@export_group("Passive Toggle")
## Unique identifier tracked in Hero.active_passives.
@export var passive_id: StringName = &""
## Passive HP regeneration per second while toggled on.
@export var passive_regen_per_sec: float = 0.0
## Multiplicative outgoing damage modifier while toggled on.
@export var passive_damage_mult: float = 1.0
## Interval in seconds for periodic passives (e.g., I Suck siphon).
@export var passive_interval_sec: float = 0.0
## Radius in grid cells for aura/siphon passives.
@export var passive_radius_cells: float = 0.0

## Resolves the effective resource cost for UI affordability checks and cast validation.
func resolve_resource_cost(current_res: float, max_res: float) -> float:
	if consumes_all_resource:
		return maxf(0.0, current_res)
	match resource_cost_mode:
		ResourceCostMode.MAX_RESOURCE_PCT:
			return maxf(0.0, max_res * (resource_cost / 100.0))
		ResourceCostMode.CURRENT_RESOURCE_PCT:
			return maxf(0.0, current_res * (resource_cost / 100.0))
		_:
			return maxf(0.0, resource_cost)
