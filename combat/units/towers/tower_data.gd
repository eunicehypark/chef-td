class_name TowerData
extends Resource

enum Mode { BREACH_CLEAR, LANE_SHOOTER }

@export var id: StringName = &""
## Lookup key used by tower scripts for custom behavior overrides.
@export var behavior_id: StringName = &""
@export var display_name: String = "Basic Tower"
@export_multiline var description: String = ""
@export var icon: Texture2D
## Data-driven abilities available to this tower; runtime behavior remains tower-specific.
@export var abilities: Array[AbilityData] = []
@export var scene: PackedScene  # Falls back to Board's default tower_scene if null
@export var mode: Mode = Mode.LANE_SHOOTER
@export var stats: UnitStats
@export var fire_interval: float = 1.2
@export var projectile_scene: PackedScene
@export var projectile_scale: float = 1.0
@export var projectile_damage_multiplier: float = 1.0
@export var lane_height: float = 96.0
## Runtime identity and life state for this individual tower copy.
@export_storage var instance_id: String = ""
@export_storage var is_dead: bool = false
## Board-relative tuning used by data-driven projectile towers.
@export var projectile_speed: float = 100.0
@export var projectile_max_distance: float = 650.0
@export var projectile_hitbox_height: float = 28.0
