class_name StageBootstrapper
extends RefCounted

const DEFAULT_HERO_SCENE_PATH := "res://combat/units/heroes/talax/talax.tscn"

class UIBindings:
	var hud: UIHud
	var dialogue_stage: DialogueStage
	var side_extras: Control
	var skill_buttons: Array[Button] = []
	var skill_count: int = 0

static func resolve_hero_scene(
	run_state: RunState = null,
	board: Board = null,
	fallback_path: String = DEFAULT_HERO_SCENE_PATH
) -> PackedScene:
	if run_state != null:
		var raw_state_scene: Variant = run_state.get("hero_scene")
		if raw_state_scene is PackedScene and (raw_state_scene as PackedScene).can_instantiate():
			return raw_state_scene as PackedScene

	if board != null and board.hero_scene != null and board.hero_scene.can_instantiate():
		return board.hero_scene

	if fallback_path != "" and ResourceLoader.exists(fallback_path):
		var loaded := ResourceLoader.load(fallback_path) as PackedScene
		if loaded != null and loaded.can_instantiate():
			return loaded

	return null

static func bind_hud(
	hud: UIHud,
	on_cook: Callable = Callable(),
	on_tower: Callable = Callable(),
	on_reset: Callable = Callable(),
	on_skill: Callable = Callable(),
	on_stage_choice_selected: Callable = Callable(),
	on_stage_inline_reward_selected: Callable = Callable(),
	on_stage_proceed_pressed: Callable = Callable(),
	on_stage_closed: Callable = Callable(),
	run_state: RunState = null
) -> UIBindings:
	var bindings := UIBindings.new()
	bindings.hud = hud

	if hud == null:
		push_error("[StageBootstrapper] UIHud reference is null in bind_hud().")
		return bindings

	if hud.has_method("get_missing_critical_nodes"):
		var missing: PackedStringArray = hud.get_missing_critical_nodes()
		if not missing.is_empty():
			push_warning("[StageBootstrapper] Missing UIHud critical nodes: %s" % ", ".join(missing))

	_connect_once(hud, &"cook_pressed", on_cook)
	_connect_once(hud, &"tower_pressed", on_tower)
	_connect_once(hud, &"reset_pressed", on_reset)
	_connect_once(hud, &"skill_pressed", on_skill)

	if run_state != null:
		bind_run_state(hud, run_state)

	if "side_extras_container" in hud and hud.side_extras_container is Control:
		bindings.side_extras = hud.side_extras_container as Control

	bindings.skill_buttons = _collect_skill_buttons(hud)
	bindings.skill_count = bindings.skill_buttons.size()

	var stage: DialogueStage = _resolve_dialogue_stage(hud)
	bindings.dialogue_stage = stage
	if stage != null:
		_connect_once(stage, &"choice_selected", on_stage_choice_selected)
		_connect_once(stage, &"inline_reward_selected", on_stage_inline_reward_selected)
		_connect_once(stage, &"proceed_pressed", on_stage_proceed_pressed)
		_connect_once(stage, &"stage_closed", on_stage_closed)

	return bindings

static func bind_run_state(hud: UIHud, run_state: RunState) -> void:
	if hud == null or run_state == null:
		return
	if hud.has_method("bind_run_state"):
		hud.call("bind_run_state", run_state)

static func bind_hero(hud: UIHud, hero: Hero) -> void:
	if hud == null:
		return
	if hud.has_method("bind_hero"):
		hud.call("bind_hero", hero)

static func unbind_hero(hud: UIHud) -> void:
	if hud == null:
		return
	if hud.has_method("unbind_hero"):
		hud.call("unbind_hero")

static func _resolve_dialogue_stage(hud: UIHud) -> DialogueStage:
	if "dialogue_stage" in hud and hud.dialogue_stage is DialogueStage:
		return hud.dialogue_stage as DialogueStage
	var found := hud.find_child("DialogueStage", true, false)
	return found as DialogueStage if found is DialogueStage else null

static func _collect_skill_buttons(hud: UIHud) -> Array[Button]:
	var out: Array[Button] = []

	if "skill_buttons" in hud and hud.skill_buttons is Array:
		for raw in hud.skill_buttons:
			if raw is Button and is_instance_valid(raw):
				out.append(raw as Button)
		if not out.is_empty():
			return out

	var bar: Node = null
	if "skill_bar" in hud and hud.skill_bar is Node:
		bar = hud.skill_bar as Node
	elif "bottom_skills_bar" in hud and hud.bottom_skills_bar is Node:
		bar = hud.bottom_skills_bar as Node

	if bar != null:
		for name_str in ["SkillQ", "SkillW", "SkillE", "SkillR", "Skill1", "Skill2", "Skill3", "Skill4"]:
			var btn := bar.find_child(name_str, false, false)
			if btn is Button and is_instance_valid(btn):
				out.append(btn as Button)
		if out.is_empty():
			for child in bar.get_children():
				if child is Button and is_instance_valid(child):
					out.append(child as Button)

	return out

static func _connect_once(source: Object, signal_name: StringName, target: Callable) -> void:
	if source == null or not target.is_valid():
		return
	if not source.has_signal(signal_name):
		return
	if not source.is_connected(signal_name, target):
		source.connect(signal_name, target)
