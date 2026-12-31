## Shared data for an ability used by heroes, towers, enemies, or bosses.
class_name AbilityData
extends Resource

enum TargetShape { TILE, LANE, GLOBAL }
enum HoverShape { TILE, RADIAL }
enum ResourceCostMode { FLAT, MAX_RESOURCE_PCT, CURRENT_RESOURCE_PCT }

@export_group("Identity")
## Label shown in HUD buttons, loadouts, and tooltips.
@export var display_name: String = "Ability"
## Lookup key used by unit behavior overrides.
@export var skill_id: StringName = &""
## Optional fallback behavior key when skill_id is unset.
@export var behavior_id: StringName = &""
## Multi-line tooltip or inspection description.
@export_multiline var description: String = ""
## Icon texture used by buttons and inspection panels.
@export var icon: Texture2D

@export_group("Animation & VFX")
## AnimationPlayer clip played when the ability is cast.
@export var cast_animation: StringName = &""
## Optional world VFX scene spawned on cast.
@export var cast_vfx_scene: PackedScene

@export_group("Resource Cost")
## How resource_cost is interpreted for affordability checks and spending.
@export var resource_cost_mode: ResourceCostMode = ResourceCostMode.FLAT
## Base cost value (flat units, or 0-100 percentage depending on resource_cost_mode).
@export var resource_cost: float = 0.0
## When true, activation consumes all remaining secondary resource.
@export var consumes_all_resource: bool = false

@export_group("Targeting & Displacement")
## Targeting shape used by generic ability execution and board previews.
@export var target_shape: TargetShape = TargetShape.TILE
## Hover preview geometry: exact grid tile or a pure pixel-radius circle.
@export var hover_shape: HoverShape = HoverShape.TILE
## When true, activation requires a valid board cell selection.
@export var requires_target_cell: bool = true
## Directional anchor or cast reach in grid cells.
@export var range_cells: int = 2
## Radius in grid cells around the target tile (0 = single tile, 1 = 3x3).
@export var aoe_radius_cells: int = 0
## Dash distance in pixels for movement abilities.
@export var dash_distance_px: float = 0.0
## Pushback distance in pixels applied to hit enemies.
@export var knockback_px: float = 0.0
## When true, movement abilities drag caught enemies toward the destination.
@export var drag_on_hit: bool = false

@export_group("Damage, Control & Healing")
## Cooldown in seconds between activations.
@export var cooldown: float = 8.0
## Flat base damage dealt to targets in the affected area.
@export var damage: int = 30
## Damage mitigation category for base and scaling damage.
@export var damage_type: UnitStats.DamageType = UnitStats.DamageType.MAGIC
## Extra damage dealt per unit of resource consumed.
@export var resource_damage_ratio: float = 0.0
## Bonus damage as a fraction (0.0-1.0) of each target's max HP.
@export var max_hp_damage_pct: float = 0.0
## Stun duration in seconds (falls back to freeze if a target lacks stun).
@export var stun_duration: float = 0.0
## Freeze duration in seconds applied to hit enemies.
@export var freeze_duration: float = 0.0
## Flat HP restored to the acting hero.
@export var heal_hero_amount: int = 0
## Flat HP restored to allied towers.
@export var heal_towers_amount: int = 0

@export_group("Timed Buffs & Reflect")
## Duration in seconds for temporary buffs.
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

## Resolves the effective resource cost for UI affordability checks and activation.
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
