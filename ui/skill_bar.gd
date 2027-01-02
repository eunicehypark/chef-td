## Action bar managing Q/W/E/R active skill targeting/cooldowns and 1/2/3/4 passive toggles.
class_name SkillBar
extends HBoxContainer

## Emitted when an active skill cast is confirmed on [param target_cell].
signal active_skill_cast(slot: int, skill: SkillData, target_cell: Vector2i)
## Emitted when a passive skill is toggled during setup.
signal passive_toggled(slot: int, skill: SkillData, enabled: bool)
## Emitted after spending Pure Water to unlock a skill.
signal skill_unlocked(skill: SkillData, skill_key: StringName)
## Emitted by a right-click so the HUD can open the persistent skill card.
signal skill_inspect_requested(skill: SkillData, is_passive: bool)

## Active skills bound to slots `0..3` (`Q`, `W`, `E`, `R`).
@export var active_skills: Array[SkillData] = []
## Passive skills bound to slots `0..3` (`1`, `2`, `3`, `4`).
@export var passive_skills: Array[SkillData] = []
## Allows prepared dish upgrades to be applied while combat is active in Kitchen Mode.
var allow_skill_actions_during_combat: bool = false

## Node names searched when adopting pre-built active skill buttons.
@export var active_button_names: PackedStringArray = ["SkillQ", "SkillW", "SkillE", "SkillR"]
## Node names searched when adopting pre-built passive skill buttons.
@export var passive_button_names: PackedStringArray = ["Skill1", "Skill2", "Skill3", "Skill4"]

const ACTIVE_KEYS := [KEY_Q, KEY_W, KEY_E, KEY_R]
const PASSIVE_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4]
const ACTIVE_LABELS := ["Q", "W", "E", "R"]
const WATER_HAMMER_ICON: Texture2D = preload("res://combat/units/heroes/talax/skills/active/water_hammer_icon-ph.png")

## Board reference used for phase checks, cell picking, and skill previews.
var board: Board
## Legacy cooldown mirror for slots `0..3`.
var cooldowns: Array[float] = [0.0, 0.0, 0.0, 0.0]
## Legacy passive toggle mirror for slots `0..3`.
var passive_states: Array[bool] = [false, false, false, false]
## Active slot currently in target-selection mode, or `-1`.
var targeting_slot: int = -1

var _bound_hero: Hero = null
var _cooldowns_by_key: Dictionary = {} # StringName -> float
var _passive_states_by_id: Dictionary = {} # StringName -> bool

var _skills_enabled: bool = true
var _active_buttons: Array[Button] = []
var _passive_buttons: Array[Button] = []
var _active_progress_bars: Array[ProgressBar] = []
var _passive_progress_bars: Array[ProgressBar] = []
var _active_unlock_buttons: Array[Button] = []
var _passive_unlock_buttons: Array[Button] = []
var _active_upgrade_buttons: Array[Button] = []
var _passive_upgrade_buttons: Array[Button] = []
var _unlock_pouch: IngredientPouch = null
var _unlock_ingredient: IngredientData = null
var _unlocked_skill_ids: Dictionary = {}
var _upgrade_cooking_controller: CookingController = null
var _adopted_existing_buttons: bool = false

## Binds or builds skill buttons on entry.
func _ready() -> void:
	_bind_or_build_buttons()

## Binds the bar to [param hero] and mirrors its active/passive skill lists.
func bind_hero(hero: Hero) -> void:
	if _bound_hero != null and is_instance_valid(_bound_hero):
		var cb := Callable(self, "_on_hero_skills_changed")
		if _bound_hero.skills_changed.is_connected(cb):
			_bound_hero.skills_changed.disconnect(cb)

	_bound_hero = hero
	if _bound_hero != null and is_instance_valid(_bound_hero):
		var cb := Callable(self, "_on_hero_skills_changed")
		if not _bound_hero.skills_changed.is_connected(cb):
			_bound_hero.skills_changed.connect(cb)
		set_skills(_bound_hero.active_skills, _bound_hero.passive_skills, false)

## Binds the run's Pure Water supply and unlocked-skill state.
func configure_skill_unlocks(pouch: IngredientPouch, pure_water: IngredientData, unlocked_ids: Dictionary) -> void:
	_unlock_pouch = pouch
	_unlock_ingredient = pure_water
	_unlocked_skill_ids = unlocked_ids
	refresh_labels()

## Binds the cooking controller used by setup-time skill upgrade buttons.
func configure_skill_upgrades(controller: CookingController) -> void:
	_upgrade_cooking_controller = controller
	refresh_labels()

func get_skill_action_button(skill_key: StringName, action: StringName = &"skill") -> Button:
	for i in active_skills.size():
		var skill := active_skills[i]
		if skill == null or _skill_key(skill) != skill_key or i >= _active_buttons.size():
			continue
		match action:
			&"unlock":
				return _active_unlock_buttons[i] if i < _active_unlock_buttons.size() else null
			&"upgrade":
				return _active_upgrade_buttons[i] if i < _active_upgrade_buttons.size() else null
			_:
				return _active_buttons[i]
	for i in passive_skills.size():
		var skill := passive_skills[i]
		if skill == null or _skill_key(skill) != skill_key or i >= _passive_buttons.size():
			continue
		match action:
			&"unlock":
				return _passive_unlock_buttons[i] if i < _passive_unlock_buttons.size() else null
			&"upgrade":
				return _passive_upgrade_buttons[i] if i < _passive_upgrade_buttons.size() else null
			_:
				return _passive_buttons[i]
	return null

func _is_skill_unlocked(skill: SkillData) -> bool:
	var key := _skill_key(skill)
	return key != &"" and bool(_unlocked_skill_ids.get(key, false))

func _can_unlock_skill(skill: SkillData) -> bool:
	return skill != null and not _is_skill_unlocked(skill) and _unlock_pouch != null and _unlock_ingredient != null and _unlock_pouch.count_for(_unlock_ingredient) > 0

func _skill_action_phase_allowed() -> bool:
	return board != null and (board.phase == Board.Phase.SETUP or (allow_skill_actions_during_combat and board.phase == Board.Phase.COMBAT))

func _unlock_skill(skill: SkillData) -> bool:
	if skill == null or _is_skill_unlocked(skill) or not _skill_action_phase_allowed():
		return false
	var key := _skill_key(skill)
	if key == &"":
		return false
	if _unlock_pouch == null or _unlock_ingredient == null or not _unlock_pouch.consume_item(_unlock_ingredient, 1):
		return false
	_unlocked_skill_ids[key] = true
	skill_unlocked.emit(skill, key)
	_unlock_upgrade_recipes_for_skill(key)
	refresh_labels()
	return true

## Marks a skill unlocked when its upgrade dish is fed to the hero.
func unlock_skill_by_id(skill_id: StringName) -> bool:
	for skill in active_skills + passive_skills:
		if skill == null or _skill_key(skill) != skill_id or _is_skill_unlocked(skill):
			continue
		var key := _skill_key(skill)
		_unlocked_skill_ids[key] = true
		skill_unlocked.emit(skill, key)
		_unlock_upgrade_recipes_for_skill(key)
		refresh_labels()
		return true
	return false

func _unlock_upgrade_recipes_for_skill(skill_id: StringName) -> void:
	if _upgrade_cooking_controller != null and _upgrade_cooking_controller.has_method("unlock_upgrade_recipes_for_skill"):
		_upgrade_cooking_controller.call("unlock_upgrade_recipes_for_skill", skill_id)

## Replaces active and passive skill arrays, optionally clearing cooldown and toggle state.
func set_skills(new_active: Array[SkillData], new_passives: Array[SkillData], clear_states: bool = false) -> void:
	cancel_targeting()
	active_skills = new_active.duplicate()
	passive_skills = new_passives.duplicate()
	if clear_states:
		_cooldowns_by_key.clear()
		_passive_states_by_id.clear()
	_sync_legacy_arrays()
	refresh_labels()

func _on_hero_skills_changed(new_active: Array[SkillData], new_passives: Array[SkillData]) -> void:
	set_skills(new_active, new_passives, false)

func _skill_key(skill: SkillData) -> StringName:
	if skill == null:
		return &""
	if "skill_id" in skill and skill.skill_id != &"":
		return skill.skill_id
	if "behavior_id" in skill and skill.behavior_id != &"":
		return skill.behavior_id
	return StringName(skill.resource_name.to_lower())

func _skill_cooldown_key(skill: SkillData, slot: int) -> StringName:
	if skill == null:
		return StringName("slot_%d" % slot)
	if "skill_id" in skill and skill.skill_id != &"":
		return skill.skill_id
	if "behavior_id" in skill and skill.behavior_id != &"":
		return skill.behavior_id
	if skill.resource_path != "":
		return StringName(skill.resource_path)
	return StringName("slot_%d" % slot)

func _get_cooldown(slot: int, skill: SkillData) -> float:
	if skill == null:
		return cooldowns[slot] if slot >= 0 and slot < cooldowns.size() else 0.0
	var key := _skill_cooldown_key(skill, slot)
	if _cooldowns_by_key.has(key):
		return float(_cooldowns_by_key[key])
	return 0.0

func _set_cooldown(slot: int, skill: SkillData, value: float) -> void:
	var clamped := maxf(0.0, value)
	if skill != null:
		var key := _skill_cooldown_key(skill, slot)
		if clamped <= 0.0:
			_cooldowns_by_key.erase(key)
		else:
			_cooldowns_by_key[key] = clamped
	if slot >= 0 and slot < cooldowns.size():
		cooldowns[slot] = clamped

func get_effective_skill_cooldown(skill: SkillData) -> float:
	if skill == null:
		return 0.0
	var cooldown := maxf(0.0, skill.cooldown)
	if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("get_skill_cooldown_multiplier"):
		cooldown *= float(_bound_hero.call("get_skill_cooldown_multiplier", _skill_key(skill)))
	return maxf(0.0, cooldown)

## Starts or refreshes the cooldown for an active skill after a cast is confirmed.
func commit_active_cooldown(slot: int, skill: SkillData = null) -> void:
	var resolved := skill if skill != null else _get_active_skill(slot)
	if resolved == null:
		return
	_set_cooldown(slot, resolved, get_effective_skill_cooldown(resolved))
	_update_active_button_label(slot, ACTIVE_LABELS[slot])

func _get_passive_state(slot: int, skill: SkillData) -> bool:
	if skill != null and skill.passive_id != &"":
		if _bound_hero != null and is_instance_valid(_bound_hero):
			return _bound_hero.is_passive_active(skill.passive_id)
		return bool(_passive_states_by_id.get(skill.passive_id, false))
	return passive_states[slot] if slot >= 0 and slot < passive_states.size() else false

func _set_passive_state(slot: int, skill: SkillData, enabled: bool) -> void:
	if skill != null and skill.passive_id != &"":
		_passive_states_by_id[skill.passive_id] = enabled
	if slot >= 0 and slot < passive_states.size():
		passive_states[slot] = enabled

func _sync_legacy_arrays() -> void:
	for i in 4:
		var a_skill := _get_active_skill(i)
		cooldowns[i] = _get_cooldown(i, a_skill)
		var p_skill := _get_passive_skill(i)
		passive_states[i] = _get_passive_state(i, p_skill)

func _bind_or_build_buttons() -> void:
	var found_active: Array[Button] = []
	var found_passive: Array[Button] = []

	for name_str in active_button_names:
		var node := find_child(name_str, false, false)
		if node is Button:
			found_active.append(node as Button)

	for name_str in passive_button_names:
		var node := find_child(name_str, false, false)
		if node is Button:
			found_passive.append(node as Button)

	if found_active.size() == 4 and found_passive.size() == 4:
		_adopted_existing_buttons = true
		_active_buttons = found_active
		_passive_buttons = found_passive
		_wire_existing_buttons()
	else:
		_adopted_existing_buttons = false
		_build_buttons_fallback()
	_setup_progress_bars()

	refresh_labels()
	set_skills_enabled(_skills_enabled)

func _wire_existing_buttons() -> void:
	for i in 4:
		var a_btn := _active_buttons[i]
		a_btn.focus_mode = Control.FOCUS_NONE
		var a_cb := Callable(self, "_on_active_button_pressed").bind(i)
		for conn in a_btn.pressed.get_connections():
			if conn.callable.get_object() == self and conn.callable.get_method() == &"_on_active_button_pressed":
				a_btn.pressed.disconnect(conn.callable)
		a_btn.pressed.connect(a_cb)
		_wire_skill_inspect(a_btn, false, i)

		var p_btn := _passive_buttons[i]
		p_btn.toggle_mode = true
		p_btn.focus_mode = Control.FOCUS_NONE
		var p_cb := Callable(self, "_on_passive_button_pressed").bind(i)
		for conn in p_btn.pressed.get_connections():
			if conn.callable.get_object() == self and conn.callable.get_method() == &"_on_passive_button_pressed":
				p_btn.pressed.disconnect(conn.callable)
		p_btn.pressed.connect(p_cb)
		_wire_skill_inspect(p_btn, true, i)

func _on_active_button_pressed(slot: int) -> void:
	var skill := _get_active_skill(slot)
	if skill != null and not _is_skill_unlocked(skill):
		return
	start_targeting_active(slot)

func _on_passive_button_pressed(slot: int) -> void:
	toggle_passive(slot)

func _build_buttons_fallback() -> void:
	for child in get_children():
		child.queue_free()
	_active_buttons.clear()
	_passive_buttons.clear()

	for i in 4:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(76, 68)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_active_button_pressed.bind(i))
		_wire_skill_inspect(btn, false, i)
		add_child(btn)
		_active_buttons.append(btn)

	var sep := VSeparator.new()
	add_child(sep)

	for i in 4:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(76, 68)
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_passive_button_pressed.bind(i))
		_wire_skill_inspect(btn, true, i)
		add_child(btn)
		_passive_buttons.append(btn)

func _setup_progress_bars() -> void:
	_active_progress_bars.clear()
	_passive_progress_bars.clear()
	_active_unlock_buttons.clear()
	_passive_unlock_buttons.clear()
	_active_upgrade_buttons.clear()
	_passive_upgrade_buttons.clear()
	for i in _active_buttons.size():
		var btn := _active_buttons[i]
		_active_progress_bars.append(_get_or_create_progress_bar(btn))
		_active_unlock_buttons.append(_get_or_create_unlock_button(btn, false, i))
		_active_upgrade_buttons.append(_get_or_create_upgrade_button(btn, false, i))
	for i in _passive_buttons.size():
		var btn := _passive_buttons[i]
		_passive_progress_bars.append(_get_or_create_progress_bar(btn))
		_passive_unlock_buttons.append(_get_or_create_unlock_button(btn, true, i))
		_passive_upgrade_buttons.append(_get_or_create_upgrade_button(btn, true, i))

func _get_or_create_unlock_button(skill_button: Button, is_passive: bool, slot: int) -> Button:
	var unlock_button := skill_button.get_node_or_null(^"UnlockSkillButton") as Button
	if unlock_button == null:
		unlock_button = Button.new()
		unlock_button.name = "UnlockSkillButton"
		unlock_button.pressed.connect(_on_skill_action_button_pressed.bind(is_passive, slot, false))
		skill_button.add_child(unlock_button)
	_style_skill_action_button(unlock_button)
	unlock_button.visible = false
	return unlock_button

func _get_or_create_upgrade_button(skill_button: Button, is_passive: bool, slot: int) -> Button:
	var upgrade_button := skill_button.get_node_or_null(^"UpgradeDishButton") as Button
	if upgrade_button == null:
		upgrade_button = Button.new()
		upgrade_button.name = "UpgradeDishButton"
		upgrade_button.pressed.connect(_on_skill_action_button_pressed.bind(is_passive, slot, true))
		skill_button.add_child(upgrade_button)
	_style_skill_action_button(upgrade_button)
	upgrade_button.visible = false
	return upgrade_button

func _style_skill_action_button(button: Button) -> void:
	button.custom_minimum_size = Vector2(59.0, 29.0)
	button.focus_mode = Control.FOCUS_NONE
	button.z_index = 10
	button.anchor_left = 0.5
	button.anchor_right = 0.5
	button.anchor_top = 0.0
	button.anchor_bottom = 0.0
	button.offset_left = -29.5
	button.offset_top = -27.0
	button.offset_right = 29.5
	button.offset_bottom = 2.0

func _on_skill_action_button_pressed(is_passive: bool, slot: int, is_upgrade: bool) -> void:
	if board == null:
		return
	if not _skill_action_phase_allowed():
		return
	var skill := _get_passive_skill(slot) if is_passive else _get_active_skill(slot)
	if skill == null:
		return
	if not is_upgrade and not _is_skill_unlocked(skill):
		_unlock_skill(skill)
		return
	var dish := _find_upgrade_dish_for_skill(skill)
	if dish == null or _upgrade_cooking_controller == null or _bound_hero == null or not is_instance_valid(_bound_hero):
		return
	if _upgrade_cooking_controller.has_method("cook_and_feed_upgrade"):
		_upgrade_cooking_controller.call("cook_and_feed_upgrade", dish, _bound_hero, _skill_key(skill))
	refresh_labels()

func _find_upgrade_dish_for_skill(skill: SkillData) -> DishData:
	if skill == null or _upgrade_cooking_controller == null:
		return null
	for dish in _upgrade_cooking_controller.recipes:
		if dish != null and dish.supports_skill_upgrade(_skill_key(skill)):
			return dish
	return null

func get_applied_upgrade_for_skill(skill: SkillData) -> DishData:
	var dish := _find_upgrade_dish_for_skill(skill)
	if dish == null or _bound_hero == null or not is_instance_valid(_bound_hero):
		return null
	return dish if _bound_hero.has_dish_upgrade(dish, _skill_key(skill)) else null

func get_applied_upgrade_count_for_skill(skill: SkillData) -> int:
	var dish := get_applied_upgrade_for_skill(skill)
	if dish == null or _bound_hero == null or not is_instance_valid(_bound_hero):
		return 0
	if _bound_hero.has_method("get_dish_upgrade_count"):
		return int(_bound_hero.call("get_dish_upgrade_count", dish, _skill_key(skill)))
	return 1

func get_bounce_upgrade_summary_for_skill(skill: SkillData) -> String:
	var dish := get_applied_upgrade_for_skill(skill)
	if dish == null:
		return ""
	var effect_text := dish.get_upgrade_effect_description(_skill_key(skill)).to_lower()
	if not effect_text.contains("bounce") and not effect_text.contains("chain"):
		return ""
	var count := get_applied_upgrade_count_for_skill(skill)
	if count <= 0:
		return ""
	return "Bounces %d times (%s*%d)" % [count, dish.display_name, count]

func _can_apply_upgrade_dish(dish: DishData, skill_id: StringName) -> bool:
	return dish != null and _upgrade_cooking_controller != null and _bound_hero != null and is_instance_valid(_bound_hero) and _upgrade_cooking_controller.can_apply_upgrade_dish(dish, _bound_hero, skill_id)

func _update_unlock_button(buttons: Array[Button], slot: int, skill: SkillData) -> void:
	if slot < 0 or slot >= buttons.size():
		return
	var unlock_button := buttons[slot]
	if unlock_button == null or not is_instance_valid(unlock_button):
		return
	var can_unlock := skill != null and not _is_skill_unlocked(skill) and _skill_action_phase_allowed() and _skills_enabled and _can_unlock_skill(skill)
	var skill_button := _passive_buttons[slot] if buttons == _passive_unlock_buttons else _active_buttons[slot]
	if can_unlock and skill_button != null and is_instance_valid(skill_button):
		skill_button.disabled = false
	unlock_button.visible = can_unlock
	unlock_button.disabled = not can_unlock
	unlock_button.text = ""
	_set_action_button_ingredient_icon(unlock_button, _unlock_ingredient)
	unlock_button.tooltip_text = "Consume 1 Pure Water to unlock %s." % skill.display_name if skill != null else ""
	TooltipHoverFeedback.attach(unlock_button)
	if can_unlock:
		var pulse := 0.72 + 0.28 * (sin(Time.get_ticks_msec() * 0.008) + 1.0) * 0.5
		unlock_button.modulate = Color(1.0, 0.88, 0.28, pulse)
	else:
		unlock_button.modulate = Color.WHITE

func _update_upgrade_button(buttons: Array[Button], slot: int, skill: SkillData) -> void:
	if slot < 0 or slot >= buttons.size():
		return
	var upgrade_button := buttons[slot]
	if upgrade_button == null or not is_instance_valid(upgrade_button):
		return
	var dish := _find_upgrade_dish_for_skill(skill)
	var upgrade_phase_allowed := _skill_action_phase_allowed()
	var skill_id := _skill_key(skill)
	var can_upgrade := skill != null and _is_skill_unlocked(skill) and upgrade_phase_allowed and _skills_enabled and _can_apply_upgrade_dish(dish, skill_id)
	var skill_button := _passive_buttons[slot] if buttons == _passive_upgrade_buttons else _active_buttons[slot]
	if can_upgrade and skill_button != null and is_instance_valid(skill_button):
		# Keep the child action clickable even when the skill itself cannot be cast/toggled.
		skill_button.disabled = false
	upgrade_button.visible = can_upgrade
	upgrade_button.disabled = not can_upgrade
	upgrade_button.text = ""
	_set_action_button_dish_icon(upgrade_button, dish)
	upgrade_button.tooltip_text = _format_upgrade_button_tooltip(dish, skill_id) if dish != null else ""
	TooltipHoverFeedback.attach(upgrade_button)
	if can_upgrade:
		var pulse := 0.72 + 0.28 * (sin(Time.get_ticks_msec() * 0.008) + 1.0) * 0.5
		upgrade_button.modulate = Color(1.0, 0.88, 0.28, pulse)
	else:
		upgrade_button.modulate = Color.WHITE

func _set_action_button_cost_icons(button: Button, ingredients: Array) -> void:
	var signature_parts := PackedStringArray()
	for raw in ingredients:
		var item := raw as IngredientData
		if item != null:
			var key := _ingredient_cost_key(item)
			var found_index := signature_parts.find(String(key))
			if found_index >= 0:
				var pair := signature_parts[found_index].split(":")
				pair[1] = str(int(pair[1]) + 1)
				signature_parts[found_index] = ":".join(pair)
			else:
				signature_parts.append("%s:1" % String(key))
	var signature := "|".join(signature_parts)
	if String(button.get_meta(&"cost_icon_signature", "")) == signature and button.get_node_or_null(^"CostIcons") != null:
		return
	button.set_meta(&"cost_icon_signature", signature)
	var old_contents := button.get_node_or_null(^"CostIcons")
	if old_contents != null:
		old_contents.queue_free()
	var old_arrow := button.get_node_or_null(^"UpgradeArrow")
	if old_arrow != null:
		old_arrow.queue_free()
	var contents := HBoxContainer.new()
	contents.name = "CostIcons"
	contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
	contents.set_anchors_preset(Control.PRESET_FULL_RECT)
	contents.alignment = BoxContainer.ALIGNMENT_CENTER
	contents.add_theme_constant_override("separation", 2)
	button.add_child(contents)
	button.move_child(contents, 0)
	var seen: Dictionary = {}
	for raw in ingredients:
		var item := raw as IngredientData
		if item == null or item.icon == null:
			continue
		var key := _ingredient_cost_key(item)
		if seen.has(key):
			seen[key]["count"] = int(seen[key]["count"]) + 1
		else:
			seen[key] = {"item": item, "count": 1}
	for key in seen.keys():
		var data: Dictionary = seen[key]
		var item := data["item"] as IngredientData
		var icon_wrap := Control.new()
		icon_wrap.custom_minimum_size = Vector2(12.0, 12.0)
		contents.add_child(icon_wrap)
		var icon := TextureRect.new()
		icon.texture = item.icon
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_wrap.add_child(icon)
		if int(data["count"]) > 1:
			var count_label := Label.new()
			count_label.text = str(data["count"])
			count_label.add_theme_font_size_override("font_size", 8)
			count_label.add_theme_color_override("font_color", Color.WHITE)
			count_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.05, 1.0))
			count_label.add_theme_constant_override("outline_size", 2)
			count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			count_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			count_label.set_anchors_preset(Control.PRESET_FULL_RECT)
			count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icon_wrap.add_child(count_label)
	var arrow := Label.new()
	arrow.name = "UpgradeArrow"
	arrow.text = "^"
	arrow.add_theme_font_size_override("font_size", 11)
	arrow.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45, 1.0))
	arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	arrow.set_anchors_preset(Control.PRESET_FULL_RECT)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(arrow)

func _set_action_button_dish_icon(button: Button, dish: DishData) -> void:
	var dish_key := ""
	if dish != null:
		dish_key = dish.uid if dish.uid != "" else dish.resource_path
	var signature := "dish:%s" % dish_key
	button.set_meta(&"cost_icon_signature", signature)
	for child_name in [&"CostIcons", &"UpgradeArrow"]:
		var old_child := button.get_node_or_null(NodePath(child_name))
		if old_child != null:
			button.remove_child(old_child)
			old_child.queue_free()
	button.icon = dish.icon if dish != null else null
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _set_action_button_ingredient_icon(button: Button, ingredient: IngredientData) -> void:
	var ingredient_key := ""
	if ingredient != null:
		ingredient_key = String(_ingredient_cost_key(ingredient))
	var signature := "ingredient:%s" % ingredient_key
	if String(button.get_meta(&"cost_icon_signature", "")) == signature:
		return
	button.set_meta(&"cost_icon_signature", signature)
	for child_name in [&"CostIcons", &"UpgradeArrow"]:
		var old_child := button.get_node_or_null(NodePath(child_name))
		if old_child != null:
			button.remove_child(old_child)
			old_child.queue_free()
	button.icon = ingredient.icon if ingredient != null else null
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _ingredient_cost_key(item: IngredientData) -> StringName:
	if item.id != &"":
		return item.id
	return StringName(item.resource_path if item.resource_path != "" else item.display_name)

func _format_upgrade_button_tooltip(dish: DishData, skill_id: StringName) -> String:
	if dish == null:
		return ""
	var effect := dish.get_upgrade_effect_description(skill_id)
	return "Use cooked %s\n%s" % [dish.display_name, effect]

func _get_or_create_progress_bar(btn: Button) -> ProgressBar:
	var bar := btn.get_node_or_null(^"SkillProgress") as ProgressBar
	if bar == null:
		bar = ProgressBar.new()
		bar.name = "SkillProgress"
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.z_index = 5
		bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		bar.offset_left = 5.0
		bar.offset_top = -6.0
		bar.offset_right = -5.0
		bar.offset_bottom = -2.0
		var background := StyleBoxFlat.new()
		background.bg_color = Color(0.02, 0.07, 0.10, 0.85)
		background.set_corner_radius_all(2)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.12, 0.82, 0.92, 0.95)
		fill.set_corner_radius_all(2)
		bar.add_theme_stylebox_override("background", background)
		bar.add_theme_stylebox_override("fill", fill)
		btn.add_child(bar)
	bar.visible = false
	return bar

## Clears targeting, cooldowns, and optionally passive toggle states for a new run.
func reset_run(clear_passives: bool = true) -> void:
	cancel_targeting()
	_cooldowns_by_key.clear()
	if clear_passives:
		if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("on_passive_toggled"):
			for skill in passive_skills:
				if skill != null and _get_passive_state(-1, skill):
					_bound_hero.call("on_passive_toggled", skill, false)
		_passive_states_by_id.clear()
	for i in 4:
		cooldowns[i] = 0.0
		if clear_passives:
			passive_states[i] = false
	refresh_labels()

## Refreshes all active and passive button labels and enabled states.
func refresh_labels() -> void:
	for i in 4:
		_update_active_button_label(i, ACTIVE_LABELS[i])
		_update_passive_button_label(i)
		_update_unlock_button(_active_unlock_buttons, i, _get_active_skill(i))
		_update_unlock_button(_passive_unlock_buttons, i, _get_passive_skill(i))
		_update_upgrade_button(_active_upgrade_buttons, i, _get_active_skill(i))
		_update_upgrade_button(_passive_upgrade_buttons, i, _get_passive_skill(i))

## Overrides a slot's text and enabled state while respecting [member _skills_enabled].
func set_slot_label(slot_index: int, label_text: String, enabled: bool = true) -> void:
	if slot_index < 0 or slot_index >= 8:
		return
	if slot_index < 4:
		if slot_index < _active_buttons.size() and is_instance_valid(_active_buttons[slot_index]):
			var btn := _active_buttons[slot_index]
			btn.text = label_text
			btn.disabled = not enabled or not _skills_enabled
	else:
		var p_idx := slot_index - 4
		if p_idx < _passive_buttons.size() and is_instance_valid(_passive_buttons[p_idx]):
			var btn := _passive_buttons[p_idx]
			btn.text = label_text
			btn.disabled = not enabled or not _skills_enabled

func _update_board_preview(skill: SkillData, cell: Vector2i) -> void:
	if board == null or skill == null:
		return
	var skill_key := _skill_key(skill)
	var origin_cell := board.get_hero_cell()
	if _skill_key(skill) == &"water_hammer":
		var extra_length := int(_bound_hero.active_special_effects.get(&"water_hammer_length", 0)) if _bound_hero != null and is_instance_valid(_bound_hero) else 0
		if not board.set_directional_hammer_skill_preview(origin_cell, cell, extra_length):
			board.clear_skill_preview()
		if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("clear_skill_vfx_preview"):
			_bound_hero.call("clear_skill_vfx_preview")
		return
	elif skill_key == &"water_jet":
		if not board.set_directional_lane_skill_preview(origin_cell, cell):
			board.clear_skill_preview()
		if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("clear_skill_vfx_preview"):
			_bound_hero.call("clear_skill_vfx_preview")
		return
	elif skill_key == &"water_you_doing" and board.has_method("set_forward_skill_preview"):
		board.call("set_forward_skill_preview", skill)
		if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("clear_skill_vfx_preview"):
			_bound_hero.call("clear_skill_vfx_preview")
		return
	else:
		board.set_skill_preview(skill, cell)
	if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("preview_skill_vfx"):
		_bound_hero.call("preview_skill_vfx", skill, cell)

func _process(delta: float) -> void:
	var in_combat := board != null and board.phase == Board.Phase.COMBAT

	if (not _skills_enabled or not in_combat) and targeting_slot >= 0:
		cancel_targeting()

	var keys_to_erase: Array = []
	for key in _cooldowns_by_key.keys():
		var next_cd := maxf(0.0, float(_cooldowns_by_key[key]) - delta)
		if next_cd <= 0.0:
			keys_to_erase.append(key)
		else:
			_cooldowns_by_key[key] = next_cd
	for key in keys_to_erase:
		_cooldowns_by_key.erase(key)

	for i in 4:
		var a_skill := _get_active_skill(i)
		cooldowns[i] = _get_cooldown(i, a_skill)
		var p_skill := _get_passive_skill(i)
		passive_states[i] = _get_passive_state(i, p_skill)
		_update_active_button_label(i, ACTIVE_LABELS[i])
		_update_passive_button_label(i)
		_update_unlock_button(_active_unlock_buttons, i, a_skill)
		_update_unlock_button(_passive_unlock_buttons, i, p_skill)
		_update_upgrade_button(_active_upgrade_buttons, i, a_skill)
		_update_upgrade_button(_passive_upgrade_buttons, i, p_skill)
		_update_skill_progress(_active_progress_bars, i, a_skill, false)
		_update_skill_progress(_passive_progress_bars, i, p_skill, true)

	if _skills_enabled and targeting_slot >= 0 and board != null:
		var skill := _get_active_skill(targeting_slot)
		var cell := board.world_to_cell(board.get_global_mouse_position())
		_update_board_preview(skill, cell)

func _update_skill_progress(bars: Array[ProgressBar], slot: int, skill: SkillData, is_passive: bool) -> void:
	if slot < 0 or slot >= bars.size():
		return
	var bar := bars[slot]
	if bar == null or not is_instance_valid(bar):
		return
	if skill == null or not _is_skill_unlocked(skill):
		bar.visible = false
		return

	var hero_timer: Dictionary = {}
	if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("get_skill_timer_progress"):
		hero_timer = _bound_hero.get_skill_timer_progress(skill)
	if bool(hero_timer.get("active", false)):
		bar.value = clampf(float(hero_timer.get("progress", 0.0)) * 100.0, 0.0, 100.0)
		bar.visible = true
		return
	if not is_passive:
		var cooldown := _get_cooldown(slot, skill)
		var cooldown_duration := get_effective_skill_cooldown(skill)
		if cooldown > 0.0 and cooldown_duration > 0.0:
			bar.value = clampf((1.0 - cooldown / cooldown_duration) * 100.0, 0.0, 100.0)
			bar.visible = true
			return
	bar.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if board == null or board.game_over:
		return

	if not _skills_enabled:
		if targeting_slot >= 0:
			cancel_targeting()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and targeting_slot >= 0:
			cancel_targeting()
			get_viewport().set_input_as_handled()
			return

		for i in 4:
			if event.keycode == ACTIVE_KEYS[i]:
				var active_skill := _get_active_skill(i)
				if board.phase == Board.Phase.COMBAT and active_skill != null and _is_skill_unlocked(active_skill):
					start_targeting_active(i)
					get_viewport().set_input_as_handled()
				return
			if event.keycode == PASSIVE_KEYS[i]:
				if _skill_action_phase_allowed():
					toggle_passive(i)
					get_viewport().set_input_as_handled()
				return

	if targeting_slot >= 0 and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			cancel_targeting()
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var skill := _get_active_skill(targeting_slot)
			var cell := board.world_to_cell(board.get_global_mouse_position())
			if _is_valid_aim_cell(skill, cell):
				_confirm_cast(cell)
			get_viewport().set_input_as_handled()

func _is_valid_aim_cell(skill: SkillData, cell: Vector2i) -> bool:
	if board == null or not board.is_valid_cell(cell):
		return false
	if skill == null or _skill_key(skill) != &"water_hammer":
		return true
	var origin_cell := board.get_hero_cell()
	return board.is_valid_cell(origin_cell) and absi(cell.x - origin_cell.x) + absi(cell.y - origin_cell.y) == 1

## Exits targeting mode and clears any board skill preview.
func cancel_targeting() -> void:
	targeting_slot = -1
	if board != null:
		board.clear_skill_preview()
	if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("clear_skill_vfx_preview"):
		_bound_hero.call("clear_skill_vfx_preview")

func _confirm_cast(target_cell: Vector2i) -> void:
	if not _skills_enabled:
		cancel_targeting()
		return
	var slot := targeting_slot
	var skill := _get_active_skill(slot)
	cancel_targeting()
	if skill == null:
		return

	active_skill_cast.emit(slot, skill, target_cell)
	if not active_skill_cast.has_connections():
		commit_active_cooldown(slot, skill)

## Toggles passive slot [param slot] during setup, or during Kitchen Mode combat.
func toggle_passive(slot: int) -> void:
	if not _skills_enabled:
		_sync_passive_button_visuals()
		return
	if not _skill_action_phase_allowed():
		_sync_passive_button_visuals()
		return
	var skill := _get_passive_skill(slot)
	if skill == null:
		return
	if not _is_skill_unlocked(skill):
		return

	var next_state := not _get_passive_state(slot, skill)
	_set_passive_state(slot, skill, next_state)
	_update_passive_button_label(slot)
	passive_toggled.emit(slot, skill, next_state)

func _get_active_skill(slot: int) -> SkillData:
	return active_skills[slot] if slot >= 0 and slot < active_skills.size() else null

func _get_passive_skill(slot: int) -> SkillData:
	return passive_skills[slot] if slot >= 0 and slot < passive_skills.size() else null

## Builds the native hover tooltip text for an active or passive skill.
func _format_skill_tooltip(skill: SkillData) -> String:
	if skill == null:
		return ""
	var title := skill.display_name.strip_edges()
	if title == "":
		title = "Skill"
	var description_text := skill.description.strip_edges()
	if description_text == "":
		description_text = "No description."
	var kind_text := "Passive toggle" if skill.kind == SkillData.Kind.PASSIVE_TOGGLE else "Active skill"
	var lines := PackedStringArray([title, kind_text, description_text])
	if skill.kind == SkillData.Kind.ACTIVE:
		lines.append("Cooldown: %.1fs" % get_effective_skill_cooldown(skill))
		var resource_cost := _get_skill_resource_cost(skill)
		if resource_cost > 0.0:
			lines.append("Cost: %.0f %s" % [resource_cost, _get_resource_name()])
		elif skill.consumes_all_resource:
			lines.append("Cost: all current %s" % _get_resource_name().to_lower())
		if skill.damage > 0:
			var type_text := "Magic" if skill.damage_type == UnitStats.DamageType.MAGIC else ("True" if skill.damage_type == UnitStats.DamageType.TRUE else "Physical")
			lines.append("Damage: %d %s" % [skill.damage, type_text])
	var applied_upgrade := get_applied_upgrade_for_skill(skill)
	if applied_upgrade != null:
		var effect_text := applied_upgrade.get_upgrade_effect_description(_skill_key(skill))
		lines.append("UPGRADED: %s" % effect_text)
		var bounce_summary := get_bounce_upgrade_summary_for_skill(skill)
		if bounce_summary != "":
			lines.append(bounce_summary)
	lines.append("Right-click for full details")
	return "\n".join(lines)

func _wire_skill_inspect(btn: Button, is_passive: bool, slot: int) -> void:
	var cb := Callable(self, "_on_skill_button_gui_input").bind(is_passive, slot)
	if not btn.gui_input.is_connected(cb):
		btn.gui_input.connect(cb)

func _on_skill_button_gui_input(event: InputEvent, is_passive: bool, slot: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_RIGHT or not mouse_event.pressed:
		return
	var skill := _get_passive_skill(slot) if is_passive else _get_active_skill(slot)
	if skill == null:
		return
	skill_inspect_requested.emit(skill, is_passive)
	accept_event()

## Returns true when the bound hero has enough secondary resource to cast this skill.
func _can_afford_active_skill(skill: SkillData) -> bool:
	if skill == null:
		return false
	if _bound_hero == null or not is_instance_valid(_bound_hero):
		return true
	var current_resource := 0.0
	if "unit_resource" in _bound_hero:
		current_resource = float(_bound_hero.get("unit_resource"))
	elif "resource" in _bound_hero:
		current_resource = float(_bound_hero.get("resource"))
	var cost := _get_skill_resource_cost(skill)
	return cost <= current_resource

func _get_skill_resource_cost(skill: SkillData) -> float:
	if skill == null:
		return 0.0
	if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.has_method("get_skill_resource_cost"):
		return float(_bound_hero.call("get_skill_resource_cost", skill))
	var current_resource := float(_bound_hero.get("unit_resource")) if _bound_hero != null and is_instance_valid(_bound_hero) and "unit_resource" in _bound_hero else 0.0
	var max_resource := float(_bound_hero.stats.max_resource) if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.stats != null else 0.0
	return skill.resolve_resource_cost(current_resource, max_resource)

func get_skill_cost_display(skill: SkillData) -> String:
	return "%.0f %s" % [_get_skill_resource_cost(skill), _get_resource_name()]

func _get_resource_name() -> String:
	if _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.stats != null:
		var resource_name := str(_bound_hero.stats.unit_resource_name).strip_edges()
		if resource_name != "":
			return resource_name
	return "Resource"

## Appends a clear affordability reason to an active skill tooltip.
func _format_active_skill_tooltip(skill: SkillData) -> String:
	var tooltip := _format_skill_tooltip(skill)
	if not _can_afford_active_skill(skill):
		var current_resource := 0.0
		if _bound_hero != null and is_instance_valid(_bound_hero):
			if "unit_resource" in _bound_hero:
				current_resource = float(_bound_hero.get("unit_resource"))
			elif "resource" in _bound_hero:
				current_resource = float(_bound_hero.get("resource"))
		var cost := _get_skill_resource_cost(skill)
		tooltip += "\nNeed %.0f more %s (have %.0f)" % [maxf(0.0, cost - current_resource), _get_resource_name().to_lower(), current_resource]
	return tooltip

func _update_active_button_label(slot: int, key_name: String) -> void:
	if slot < 0 or slot >= _active_buttons.size():
		return
	var btn := _active_buttons[slot]
	if not is_instance_valid(btn):
		return
	var skill := _get_active_skill(slot)
	var in_combat := board != null and board.phase == Board.Phase.COMBAT
	var cd := _get_cooldown(slot, skill)
	var can_afford := _can_afford_active_skill(skill)

	if skill == null:
		btn.text = ""
		btn.tooltip_text = ""
		btn.disabled = true
		btn.modulate = Color.WHITE
		_set_skill_button_visual(btn, null, "[%s]" % key_name, "", "")
	elif not _is_skill_unlocked(skill):
		btn.text = ""
		var owned := _unlock_pouch.count_for(_unlock_ingredient) if _unlock_pouch != null and _unlock_ingredient != null else 0
		btn.tooltip_text = "Consume 1 Pure Water to unlock. Owned: %d." % owned
		TooltipHoverFeedback.attach(btn)
		btn.disabled = not (allow_skill_actions_during_combat and in_combat and _skills_enabled and _can_unlock_skill(skill))
		btn.modulate = Color(0.48, 0.49, 0.54, 0.72)
		_set_skill_button_visual(btn, skill, "[%s]" % key_name, "[1W]", "LOCKED")
	elif cd > 0.0:
		btn.text = ""
		btn.tooltip_text = _format_active_skill_tooltip(skill)
		TooltipHoverFeedback.attach(btn)
		btn.disabled = true
		btn.modulate = Color.WHITE
		_set_skill_button_visual(btn, skill, "[%s]" % key_name, "[%d]" % roundi(_get_skill_resource_cost(skill)), "%.1f" % cd)
	else:
		btn.text = ""
		btn.tooltip_text = _format_active_skill_tooltip(skill)
		TooltipHoverFeedback.attach(btn)
		btn.disabled = not _skills_enabled or not in_combat or not can_afford
		btn.modulate = Color.WHITE
		_set_skill_button_visual(btn, skill, "[%s]" % key_name, "[%d]" % roundi(_get_skill_resource_cost(skill)), "")

func _update_passive_button_label(slot: int) -> void:
	if slot < 0 or slot >= _passive_buttons.size():
		return
	var btn := _passive_buttons[slot]
	if not is_instance_valid(btn):
		return
	var skill := _get_passive_skill(slot)
	var in_setup := board != null and board.phase == Board.Phase.SETUP
	var is_on := _get_passive_state(slot, skill)

	if skill == null:
		btn.text = ""
		btn.tooltip_text = ""
		btn.disabled = true
		btn.button_pressed = false
		btn.modulate = Color.WHITE
		_set_skill_button_visual(btn, null, "[%d]" % (slot + 1), "", "")
		_set_passive_glow(btn, false)
	elif not _is_skill_unlocked(skill):
		btn.text = ""
		var owned := _unlock_pouch.count_for(_unlock_ingredient) if _unlock_pouch != null and _unlock_ingredient != null else 0
		btn.tooltip_text = "Consume 1 Pure Water to unlock. Owned: %d." % owned
		TooltipHoverFeedback.attach(btn)
		btn.disabled = not (allow_skill_actions_during_combat and not in_setup and board != null and board.phase == Board.Phase.COMBAT and _skills_enabled and _can_unlock_skill(skill))
		btn.button_pressed = false
		btn.modulate = Color(0.48, 0.49, 0.54, 0.72)
		_set_skill_button_visual(btn, skill, "[%d]" % (slot + 1), "[1W]", "LOCKED")
		_set_passive_glow(btn, false)
	else:
		var state_str := "ON" if is_on else "OFF"
		btn.text = ""
		btn.tooltip_text = _format_skill_tooltip(skill)
		TooltipHoverFeedback.attach(btn)
		var passive_toggle_allowed := in_setup or (allow_skill_actions_during_combat and board != null and board.phase == Board.Phase.COMBAT)
		btn.disabled = not _skills_enabled or not passive_toggle_allowed
		btn.button_pressed = is_on
		btn.modulate = Color.WHITE
		_set_skill_button_visual(btn, skill, "[%d]" % (slot + 1), state_str, "")
		_set_passive_glow(btn, is_on)

func _set_skill_button_visual(button: Button, skill: SkillData, key_text: String, detail_text: String, overlay_text: String) -> void:
	button.icon = null
	button.expand_icon = false
	var visual := button.get_node_or_null(^"SkillCardVisual") as VBoxContainer
	if visual == null:
		visual = VBoxContainer.new()
		visual.name = "SkillCardVisual"
		visual.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
		visual.add_theme_constant_override("separation", 0)
		var icon_area := Control.new()
		icon_area.name = "IconArea"
		icon_area.custom_minimum_size = Vector2(0, 29)
		icon_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
		icon_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
		visual.add_child(icon_area)
		var icon := TextureRect.new()
		icon.name = "SkillIcon"
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_area.add_child(icon)
		var state := Label.new()
		state.name = "StateOverlay"
		state.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		state.add_theme_font_size_override("font_size", 8)
		state.add_theme_color_override("font_color", Color.WHITE)
		state.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.05, 0.95))
		state.add_theme_constant_override("outline_size", 3)
		state.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_area.add_child(state)
		var footer := PanelContainer.new()
		footer.name = "Footer"
		footer.custom_minimum_size = Vector2(0, 19)
		footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var footer_style := StyleBoxFlat.new()
		footer_style.bg_color = Color(0.0, 0.0, 0.0, 1.0)
		footer_style.content_margin_left = 3
		footer_style.content_margin_right = 3
		footer_style.content_margin_top = 0
		footer_style.content_margin_bottom = 0
		footer.add_theme_stylebox_override("panel", footer_style)
		var footer_row := HBoxContainer.new()
		footer_row.name = "FooterRow"
		footer_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		footer.add_child(footer_row)
		var key_label := Label.new()
		key_label.name = "KeyLabel"
		key_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key_label.add_theme_font_size_override("font_size", 11)
		key_label.add_theme_color_override("font_color", Color.WHITE)
		key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		footer_row.add_child(key_label)
		var detail_label := Label.new()
		detail_label.name = "DetailLabel"
		detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		detail_label.add_theme_font_size_override("font_size", 11)
		detail_label.add_theme_color_override("font_color", Color.WHITE)
		detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		footer_row.add_child(detail_label)
		visual.add_child(footer)
		button.add_child(visual)
		button.move_child(visual, 0)
	var icon_node := visual.get_node(^"IconArea/SkillIcon") as TextureRect
	icon_node.texture = skill.icon if skill != null and skill.icon != null else (WATER_HAMMER_ICON if skill != null else null)
	var state_node := visual.get_node(^"IconArea/StateOverlay") as Label
	state_node.text = overlay_text
	state_node.visible = overlay_text != ""
	var key_node := visual.get_node(^"Footer/FooterRow/KeyLabel") as Label
	key_node.text = key_text
	var detail_node := visual.get_node(^"Footer/FooterRow/DetailLabel") as Label
	detail_node.text = detail_text
	visual.modulate = Color(0.48, 0.49, 0.54, 0.72) if button.disabled else Color.WHITE

func _set_passive_glow(btn: Button, enabled: bool) -> void:
	var glow := btn.get_node_or_null(^"PassiveGlow") as Panel
	if glow == null and enabled:
		glow = Panel.new()
		glow.name = "PassiveGlow"
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.set_anchors_preset(Control.PRESET_FULL_RECT)
		glow.offset_left = -5.0
		glow.offset_top = -5.0
		glow.offset_right = 5.0
		glow.offset_bottom = 5.0
		glow.z_index = -1
		var glow_style := StyleBoxFlat.new()
		glow_style.bg_color = Color(0.1, 0.75, 1.0, 0.0)
		glow_style.corner_radius_top_left = 8
		glow_style.corner_radius_top_right = 8
		glow_style.corner_radius_bottom_left = 8
		glow_style.corner_radius_bottom_right = 8
		glow_style.shadow_color = Color(0.1, 0.85, 1.0, 0.95)
		glow_style.shadow_size = 12
		glow.add_theme_stylebox_override("panel", glow_style)
		btn.add_child(glow)
		btn.move_child(glow, 0)
	if glow != null:
		glow.visible = enabled

func _sync_passive_button_visuals() -> void:
	for i in 4:
		if i < _passive_buttons.size() and is_instance_valid(_passive_buttons[i]):
			var skill := _get_passive_skill(i)
			_passive_buttons[i].button_pressed = _get_passive_state(i, skill)

## Enters target-selection mode for active skill [param slot] if ready during combat.
func start_targeting_active(slot: int) -> void:
	if not _skills_enabled:
		return
	if board == null or board.phase != Board.Phase.COMBAT:
		return
	var skill := _get_active_skill(slot)
	if skill == null or not _is_skill_unlocked(skill) or _get_cooldown(slot, skill) > 0.0:
		return
	if not _can_afford_active_skill(skill):
		return
	if not skill.requires_target_cell:
		var target_cell := board.world_to_cell(_bound_hero.global_position) if _bound_hero != null and is_instance_valid(_bound_hero) else board.world_to_cell(board.get_global_mouse_position())
		if not board.is_valid_cell(target_cell):
			return
		active_skill_cast.emit(slot, skill, target_cell)
		if not active_skill_cast.has_connections():
			commit_active_cooldown(slot, skill)
		return
	if targeting_slot == slot:
		cancel_targeting()
		return
	targeting_slot = slot

## Enables or disables skill input, targeting, and button states.
func set_skills_enabled(enabled: bool) -> void:
	_skills_enabled = enabled
	# Keep the whole bar at full brightness; locked skills are dimmed individually.
	modulate = Color.WHITE
	mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE

	if not enabled:
		cancel_targeting()

	for btn in _active_buttons:
		if is_instance_valid(btn):
			btn.disabled = not enabled
	for btn in _passive_buttons:
		if is_instance_valid(btn):
			btn.disabled = not enabled

	refresh_labels()
