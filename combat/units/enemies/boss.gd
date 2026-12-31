class_name Boss
extends Enemy

signal boss_resource_changed(current: float, max_resource: float)
signal boss_skill_cast(skill: SkillData)

@export var boss_resource_name: String = "Power"
@export var boss_max_hp: int = 500
@export var boss_max_resource: float = 100.0
@export var boss_resource_per_second: float = 10.0
@export var boss_basic_attack_interval: float = 1.0
@export var boss_basic_projectile_speed: float = 120.0
@export var boss_basic_projectile_damage: int = 50
## When enabled, each basic attack launches one projectile down every board lane.
@export var boss_basic_attack_all_lanes: bool = false
@export var boss_scale: float = 1.5
@export var boss_tier: EnemyTier = EnemyTier.BOSS
@export var boss_basic_projectile_scene: PackedScene
@export var boss_skill_pool: Array[AbilityData] = []
@export var boss_skills: Array[AbilityData] = []

## how much damage ramps based on attacks done. damage calculation = base * (1 + ramping_factor * total_projectiles)
@export var ramping_factor: float = 0.05

var boss_resource_max: float = 100.0
var total_projectiles: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var lane_director: LaneAttackDirector = LaneAttackDirector.new()
var _add_protection_sheen: Polygon2D = null
var _blocked_hit_message_cooldown: float = 0.0

## Initializes boss resource, projectile attack timing, and random skill rotation.
func _ready() -> void:
	_rng.randomize()
	lane_director.setup(true)
	scale = Vector2.ONE * boss_scale
	tier = boss_tier
	target_groups = [&"towers", &"allied_unit", &"heroes", &"hero", &"crystal"]
	super._ready()
	boss_resource_max = boss_max_resource
	if stats != null:
		stats.max_hp = boss_max_hp
		stats.max_resource = boss_resource_max
		stats.unit_resource_name = boss_resource_name
		stats.attack_damage = boss_basic_projectile_damage
		unit_resource = clampf(unit_resource, 0.0, boss_resource_max)
	if boss_skills.is_empty():
		boss_skills = boss_skill_pool.duplicate()
	if attack_timer != null:
		attack_timer.wait_time = boss_basic_attack_interval
		attack_timer.one_shot = false
		for conn in attack_timer.timeout.get_connections():
			var cb: Callable = conn.get("callable", Callable())
			if cb.is_valid() and cb.get_method() == &"_on_attack_timeout":
				attack_timer.timeout.disconnect(cb)
		var boss_attack_cb := Callable(self, "_on_attack_timeout")
		if not attack_timer.timeout.is_connected(boss_attack_cb):
			attack_timer.timeout.connect(boss_attack_cb)
		if active_combat and not is_frozen and attack_timer.is_stopped():
			attack_timer.start()
	_sync_boss_resource()

## Bosses stay at their objective position and do not use Enemy crystal-gate movement.
func _physics_process(delta: float) -> void:
	_blocked_hit_message_cooldown = maxf(0.0, _blocked_hit_message_cooldown - delta)
	_update_add_protection_sheen()
	if is_frozen or is_downed or hp <= 0.0:
		return
	tick_regen(delta)
	if active_combat:
		unit_resource = clampf(unit_resource + boss_resource_per_second * delta, 0.0, boss_resource_max)
		_sync_boss_resource()
		if unit_resource >= boss_resource_max:
			unit_resource = 0.0
			_cast_random_boss_skill()
			_sync_boss_resource()

## Gives bosses a visible white aura while adds make them immune to damage.
func set_protected_by_adds(shielded: bool) -> void:
	super.set_protected_by_adds(shielded)
	_update_add_protection_sheen()

func _update_add_protection_sheen() -> void:
	if _add_protection_sheen == null or not is_instance_valid(_add_protection_sheen):
		_add_protection_sheen = Polygon2D.new()
		_add_protection_sheen.name = "AddProtectionSheen"
		_add_protection_sheen.polygon = PackedVector2Array([
			Vector2(-46, 0), Vector2(-28, -38), Vector2(0, -52),
			Vector2(28, -38), Vector2(46, 0), Vector2(28, 38),
			Vector2(0, 52), Vector2(-28, 38),
		])
		_add_protection_sheen.z_index = -1
		add_child(_add_protection_sheen)
		move_child(_add_protection_sheen, 0)
	var shielded := is_damage_shielded()
	_add_protection_sheen.visible = shielded
	if shielded:
		var pulse := 0.20 + 0.10 * (sin(Time.get_ticks_msec() * 0.006) + 1.0) * 0.5
		_add_protection_sheen.color = Color(1.0, 1.0, 1.0, pulse)

## Protected bosses reject hits with clear player-facing feedback.
func take_damage(
	amount: int,
	damage_type: UnitStats.DamageType = UnitStats.DamageType.PHYSICAL,
	ignore_add_protection: bool = false,
	source: Unit = null
) -> void:
	if is_damage_shielded() and not ignore_add_protection:
		if _blocked_hit_message_cooldown <= 0.0:
			show_floating_message("Kill all other enemies first!", Color(1.0, 1.0, 1.0, 1.0))
			_blocked_hit_message_cooldown = 0.45
		return
	super.take_damage(amount, damage_type, ignore_add_protection, source)

func _sync_boss_resource() -> void:
	if stats != null:
		stats.max_resource = boss_resource_max
		stats.unit_resource_name = boss_resource_name
	_sync_health_bar(false)
	boss_resource_changed.emit(unit_resource, boss_resource_max)

## Executes a random ready boss skill and emits it for HUD/control hooks.
func _cast_random_boss_skill() -> void:
	var candidates: Array[SkillData] = []
	for ability in boss_skills:
		var skill := ability as SkillData
		if skill != null:
			candidates.append(skill)
	if candidates.is_empty():
		return
	var skill: SkillData = candidates[_rng.randi_range(0, candidates.size() - 1)]
	_execute_boss_skill(skill)
	boss_skill_cast.emit(skill)

## Override hook for Cadenza and future boss-specific active skill implementations.
func _execute_boss_skill(skill: SkillData) -> void:
	if skill == null:
		return
	play_base_attack_tween(self)

## Collects all currently live units from target_groups for projectile blocking/hit checks.
func _collect_projectile_targets() -> Array[Unit]:
	var result: Array[Unit] = []
	var seen: Dictionary = {}
	for grp in target_groups:
		for node in get_tree().get_nodes_in_group(grp):
			var unit := node as Unit
			if unit == null or not is_instance_valid(unit) or unit.is_downed or unit.hp <= 0.0:
				continue
			var id := unit.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			result.append(unit)
	return result

## Uses a configured projectile, or the generic left-moving BossProjectile.
func _on_attack_timeout() -> void:
	if is_frozen or is_downed or hp <= 0.0 or not active_combat:
		return
	play_base_attack_tween(self)

	var board := resolve_board() as Board
	if board == null:
		board = get_tree().get_first_node_in_group(&"board") as Board
	var damage := boss_basic_projectile_damage
	if stats != null:
		damage = stats.get_default_damage()
	if boss_basic_attack_all_lanes and board != null:
		for row_index in range(maxi(1, board.rows)):
			_spawn_basic_projectile(board, row_index, damage)
	else:
		_spawn_basic_projectile(board, _resolve_boss_lane_row(board), damage)

## Creates one lane-bound projectile for the boss's basic attack pattern.
func _spawn_basic_projectile(board: Board, row_index: int, damage: int) -> void:

	var projectile: Node2D = null
	if boss_basic_projectile_scene != null:
		projectile = boss_basic_projectile_scene.instantiate() as Node2D
	if projectile != null:
		projectile.global_position = global_position
		if projectile.has_method("setup"):
			projectile.setup(
				Vector2.LEFT,
				damage,
				self,
				stats.default_damage_type if stats != null else UnitStats.DamageType.PHYSICAL
			)
	else:
		var boss_projectile := BossProjectile.new()
		boss_projectile.global_position = global_position
		if board != null:
			boss_projectile.global_position.y = board.global_position.y + (float(row_index) + 0.5) * board.cell_size.y
		var targets := _collect_projectile_targets()
		boss_projectile.setup(
			Vector2.LEFT,
			damage,
			self,
			stats.default_damage_type if stats != null else UnitStats.DamageType.PHYSICAL,
			boss_basic_projectile_speed,
			row_index,
			board,
			targets
		)
		if board != null:
			boss_projectile.global_position.y = board.global_position.y + (float(row_index) + 0.5) * board.cell_size.y
		projectile = boss_projectile
		if stats != null and base_stats != null:
			stats.attack_damage = int(round(float(base_stats.attack_damage) * (1.0 + ramping_factor * float(total_projectiles))))
		total_projectiles += 1
	get_tree().current_scene.add_child(projectile)

func _resolve_boss_lane_row(board: Board) -> int:
	if board == null:
		return 0
	return lane_director.next_row(board.rows)
