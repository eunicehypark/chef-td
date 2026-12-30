class_name TrailController
extends Node

enum ColumnKind {
	COMBAT,
	EVENT,
	REWARD,
	REST,
	BOSS_AMBUSH,
}

signal trail_updated(state: Dictionary)
signal ambush_triggered(boss_index: int)
signal cycle_completed(bosses_defeated: int)

@export var event_weight: float = 0.45
@export var combat_weight: float = 0.35
@export var reward_weight: float = 0.20

var _run_state: RunState
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()

func bind(run_state: RunState) -> void:
	_run_state = run_state
	if _run_state != null:
		_sync_column_kind_from_state()

func reset_run(actions_per_cycle: int = -1, normal_bosses_required: int = -1) -> void:
	if _run_state == null:
		return
	var actions := actions_per_cycle if actions_per_cycle > 0 else _run_state.max_actions_per_cycle
	var bosses := normal_bosses_required if normal_bosses_required >= 0 else _run_state.normal_bosses_required
	_run_state.reset_trail_state(actions, bosses)
	_run_state.active_column_kind = ColumnKind.EVENT
	trail_updated.emit(get_state_summary())

func record_completed_beat(kind: int, label: String = "", step_override: int = -1) -> void:
	if _run_state == null:
		return
	var step := step_override if step_override >= 0 else _run_state.trail_step
	var resolved_label := label if label != "" else _short_kind_label(kind)

	if "trail_history" in _run_state and _run_state.trail_history is Array:
		if not _run_state.trail_history.is_empty():
			var last: Dictionary = _run_state.trail_history[_run_state.trail_history.size() - 1]
			if int(last.get("step", -1)) == step and int(last.get("kind", -1)) == kind:
				trail_updated.emit(get_state_summary())
				return

	if _run_state.has_method("record_trail_history"):
		_run_state.call("record_trail_history", step, kind, resolved_label)
	elif "trail_history" in _run_state:
		_run_state.trail_history.append({
			"step": step,
			"kind": kind,
			"label": resolved_label,
		})
	trail_updated.emit(get_state_summary())

func get_history() -> Array[Dictionary]:
	if _run_state == null:
		return []
	if _run_state.has_method("get_trail_history"):
		return _run_state.call("get_trail_history") as Array[Dictionary]
	if "trail_history" in _run_state:
		return _run_state.trail_history.duplicate(true)
	return []

func get_bosses_remaining_until_final_boss() -> int:
	if _run_state == null:
		return 0
	return maxi(0, _run_state.normal_bosses_required - _run_state.bosses_defeated)

func get_actions_remaining_in_cycle() -> int:
	if _run_state == null:
		return 0
	return maxi(0, _run_state.actions_remaining)

func get_final_boss_progress_text() -> String:
	if _run_state == null:
		return ""
	var remaining := get_bosses_remaining_until_final_boss()
	if remaining <= 0:
		if _run_state.final_cycle_active and not is_final_boss_ready():
			return "Final Cycle: %d actions left" % _run_state.actions_remaining
		return "Final Boss Ready"
	return "Bosses until Final Boss: %d (%d/%d)" % [
		remaining,
		_run_state.bosses_defeated,
		_run_state.normal_bosses_required,
	]

func get_final_boss_step() -> int:
	if _run_state == null:
		return 15
	var cycle_len := maxi(1, _run_state.max_actions_per_cycle)
	var bosses_req := maxi(1, _run_state.normal_bosses_required)
	return (bosses_req + 1) * (cycle_len + 1)

func is_final_boss_trigger_next() -> bool:
	if _run_state == null:
		return false
	return _run_state.final_cycle_active and (_run_state.pending_boss_ambush or _run_state.actions_remaining <= 0)

func is_final_boss_encounter_next() -> bool:
	return is_final_boss_ready()

func is_final_boss_pending() -> bool:
	return is_final_boss_ready()

## Dynamically derives upcoming ambush/final-boss steps directly from actions_remaining and final_cycle_active.
func get_upcoming_entries(count: int = 8) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if _run_state == null:
		return entries

	var step := _run_state.trail_step + 1
	var actions_left := maxi(0, _run_state.actions_remaining)
	var cycle_len := maxi(1, _run_state.max_actions_per_cycle)
	var final_step := get_final_boss_step()
	var triggers_remaining := maxi(0, _run_state.normal_bosses_required - _run_state.bosses_defeated)
	var ambush_latched := _run_state.pending_boss_ambush
	var in_final_cycle := _run_state.final_cycle_active

	for i in range(count):
		if step > final_step:
			break

		var is_ambush := false
		var is_final := false

		if ambush_latched and i == 0:
			is_ambush = true
			is_final = in_final_cycle
			ambush_latched = false
			actions_left = cycle_len
			if not in_final_cycle:
				triggers_remaining = maxi(0, triggers_remaining - 1)
				if triggers_remaining == 0:
					in_final_cycle = true
		elif actions_left == 0:
			is_ambush = true
			is_final = in_final_cycle
			actions_left = cycle_len
			if not in_final_cycle and triggers_remaining > 0:
				triggers_remaining = maxi(0, triggers_remaining - 1)
				if triggers_remaining == 0:
					in_final_cycle = true
		else:
			actions_left = maxi(0, actions_left - 1)

		entries.append({
			"step": step,
			"is_ambush": is_ambush,
			"is_final_boss": is_final,
			"label": "FINAL BOSS" if is_final else ("AMBUSH" if is_ambush else "?"),
		})
		step += 1

	return entries

func get_state_summary() -> Dictionary:
	if _run_state == null:
		return {}
	var bosses_remaining := get_bosses_remaining_until_final_boss()
	var nominal_final_step := get_final_boss_step()
	var display_final_step := maxi(nominal_final_step, _run_state.trail_step + 1)
	var upcoming_count := maxi(0, display_final_step - (_run_state.trail_step + 1))
	return {
		"trail_step": _run_state.trail_step,
		"actions_remaining": _run_state.actions_remaining,
		"max_actions_per_cycle": _run_state.max_actions_per_cycle,
		"bosses_defeated": _run_state.bosses_defeated,
		"normal_bosses_required": _run_state.normal_bosses_required,
		"bosses_remaining_until_final_boss": bosses_remaining,
		"final_cycle_active": _run_state.final_cycle_active,
		"final_boss_step": display_final_step,
		"nominal_final_boss_step": nominal_final_step,
		"final_boss_ready": is_final_boss_ready(),
		"final_boss_pending": is_final_boss_pending(),
		"pending_boss_ambush": _run_state.pending_boss_ambush,
		"active_column_kind": _run_state.active_column_kind,
		"history": get_history(),
		"upcoming": get_upcoming_entries(upcoming_count),
	}

func peek_column_kind(fallback: ColumnKind = ColumnKind.COMBAT) -> ColumnKind:
	if _run_state == null:
		return fallback
	if _run_state.pending_boss_ambush or _run_state.actions_remaining <= 0:
		return ColumnKind.BOSS_AMBUSH
	return _run_state.active_column_kind as ColumnKind

func consume_event_beat(fallback: ColumnKind = ColumnKind.COMBAT) -> ColumnKind:
	if _run_state == null:
		return fallback
	if _run_state.pending_boss_ambush or _run_state.actions_remaining <= 0:
		_run_state.pending_boss_ambush = true
		_run_state.active_column_kind = ColumnKind.BOSS_AMBUSH
		return ColumnKind.BOSS_AMBUSH
	var current := _run_state.active_column_kind as ColumnKind
	if current == ColumnKind.EVENT or current == ColumnKind.REWARD or current == ColumnKind.REST:
		_run_state.active_column_kind = fallback
		trail_updated.emit(get_state_summary())
	return _run_state.active_column_kind as ColumnKind

func clear_pending_boss_ambush() -> void:
	if _run_state == null:
		return
	if _run_state.pending_boss_ambush:
		_run_state.pending_boss_ambush = false
		trail_updated.emit(get_state_summary())

func label_for_column_kind(kind: int) -> String:
	match kind:
		ColumnKind.BOSS_AMBUSH:
			return "Start Final Boss" if is_final_boss_encounter_next() else "Start Boss Ambush"
		ColumnKind.EVENT:
			return "Start Event"
		ColumnKind.REWARD:
			return "Start Reward"
		ColumnKind.REST:
			return "Start Rest"
		_:
			if is_final_boss_ready():
				return "Start Final Boss"
			return "Start Wave"

func prepare_wave_spawner(spawner: WaveSpawner, kind: int) -> String:
	if kind == ColumnKind.BOSS_AMBUSH:
		var is_final := is_final_boss_encounter_next()
		clear_pending_boss_ambush()
		if spawner != null:
			spawner.add_elite_chance_bonus(1.0)
			spawner.set_next_wave_type(WaveSpawner.WaveType.FINAL_BOSS if is_final else WaveSpawner.WaveType.BOSS)
		return "Start Final Boss" if is_final else "Start Boss Ambush"

	if kind == ColumnKind.COMBAT and is_final_boss_ready():
		if spawner != null:
			spawner.set_next_wave_type(WaveSpawner.WaveType.FINAL_BOSS)
		return "Start Final Boss"

	return label_for_column_kind(kind)

func roll_next_column() -> ColumnKind:
	if _run_state == null:
		return ColumnKind.COMBAT

	if _run_state.pending_boss_ambush or _run_state.actions_remaining <= 0:
		_run_state.pending_boss_ambush = true
		_run_state.active_column_kind = ColumnKind.BOSS_AMBUSH
		trail_updated.emit(get_state_summary())
		return ColumnKind.BOSS_AMBUSH

	if _run_state.actions_remaining <= 1 and _run_state.active_column_kind != ColumnKind.COMBAT:
		_run_state.active_column_kind = ColumnKind.COMBAT
		trail_updated.emit(get_state_summary())
		return ColumnKind.COMBAT

	var total_w := maxf(0.001, event_weight + combat_weight + reward_weight)
	var pick := _rng.randf() * total_w
	var chosen := ColumnKind.EVENT
	if pick < event_weight:
		chosen = ColumnKind.EVENT
	elif pick < event_weight + combat_weight:
		chosen = ColumnKind.COMBAT
	else:
		chosen = ColumnKind.REWARD

	_run_state.active_column_kind = chosen
	trail_updated.emit(get_state_summary())
	return chosen

func _consume_action_and_check_ambush() -> ColumnKind:
	_run_state.actions_remaining = maxi(0, _run_state.actions_remaining - 1)
	if _run_state.actions_remaining <= 0:
		_run_state.pending_boss_ambush = true
		_run_state.active_column_kind = ColumnKind.BOSS_AMBUSH
		if _run_state.final_cycle_active:
			cycle_completed.emit(_run_state.bosses_defeated)
		else:
			ambush_triggered.emit(_run_state.bosses_defeated + 1)
		trail_updated.emit(get_state_summary())
		return ColumnKind.BOSS_AMBUSH
	return roll_next_column()

func advance_after_beat(was_boss_fight: bool = false) -> ColumnKind:
	if _run_state == null:
		return ColumnKind.COMBAT

	if was_boss_fight:
		return on_boss_cleared()

	var completed_step := _run_state.trail_step
	_run_state.trail_step += 1
	record_completed_beat(ColumnKind.COMBAT, "normal wave", completed_step)
	return _consume_action_and_check_ambush()

func advance_after_event(event_kind: int = ColumnKind.EVENT, label: String = "") -> ColumnKind:
	if _run_state == null:
		return ColumnKind.COMBAT

	var recorded_kind := event_kind
	if recorded_kind not in [ColumnKind.EVENT, ColumnKind.REWARD, ColumnKind.REST]:
		recorded_kind = ColumnKind.EVENT

	var is_opening_event := _run_state.trail_history.is_empty() and _run_state.trail_step == 0
	if is_opening_event:
		record_completed_beat(recorded_kind, label, 0)
		return consume_event_beat(ColumnKind.COMBAT)

	var completed_step := _run_state.trail_step
	_run_state.trail_step += 1
	record_completed_beat(recorded_kind, label, completed_step)
	consume_event_beat(ColumnKind.COMBAT)
	return _consume_action_and_check_ambush()

func on_boss_cleared() -> ColumnKind:
	if _run_state == null:
		return ColumnKind.EVENT

	var completed_step := _run_state.trail_step
	_run_state.bosses_defeated += 1
	_run_state.pending_boss_ambush = false
	_run_state.actions_remaining = _run_state.max_actions_per_cycle
	_run_state.trail_step += 1
	record_completed_beat(ColumnKind.BOSS_AMBUSH, "boss ambush", completed_step)

	if _run_state.bosses_defeated >= _run_state.normal_bosses_required:
		_run_state.final_cycle_active = true

	cycle_completed.emit(_run_state.bosses_defeated)
	return roll_next_column()

func is_final_boss_ready() -> bool:
	if _run_state == null:
		return false
	return _run_state.final_cycle_active and (_run_state.pending_boss_ambush or _run_state.actions_remaining <= 0)

func _short_kind_label(kind: int) -> String:
	match kind:
		ColumnKind.BOSS_AMBUSH:
			return "boss ambush"
		ColumnKind.EVENT:
			return "event"
		ColumnKind.REWARD:
			return "reward"
		ColumnKind.REST:
			return "rest"
		_:
			return "normal wave"

func _sync_column_kind_from_state() -> void:
	if _run_state.pending_boss_ambush or _run_state.actions_remaining <= 0:
		_run_state.active_column_kind = ColumnKind.BOSS_AMBUSH
