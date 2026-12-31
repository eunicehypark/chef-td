class_name TutorialDirector
extends CanvasLayer

enum Step {
	OFF,
	INTRO,
	WAIT_START_1,
	WAVE_1,
	WAIT_CONTINUE_1,
	WAIT_COOK_1,
	PURE_WATER,
	WAIT_CLOSE_COOK,
	WAIT_SKILLS,
	SKILLS_UNLOCKED_DIALOGUE,
	WAIT_PASSIVE,
	I_SUCK_ON,
	WAIT_START_2,
	WAVE_2_ISUCK,
	WAVE_2_WATERJET_APPROACH,
	WAIT_WATERJET_CAST,
	WAVE_2_CLEAR,
	WAIT_CONTINUE_2,
	WAIT_COOK_2,
	WAIT_TASTELESS_STEW,
	WAIT_KELP_RECIPE,
	WAIT_STEW_COOK,
	WAIT_STEW_SELECT,
	WAIT_FEED_BUTTON,
	WAIT_FEED_TARGET,
	WAIT_TOWER,
	WAIT_PEARLY,
	WAIT_PLACE_PEARLY,
	WAIT_START_3,
	WAVE_3,
	WAIT_CONTINUE_3,
	WAIT_BOSS,
	BOSS,
	WAIT_CONTINUE_BOSS,
	ENDING,
}

var _main: MainGame
var _step: Step = Step.OFF
var _active: bool = false
var _card: PanelContainer
var _speaker_label: Label
var _body_label: Label
var _page_label: Label
var _portrait: TextureRect
var _next_button: Button
var _spotlight: Panel
var _highlight_target: Control
var _highlight_rect_provider: Callable = Callable()
var _highlight_delay_remaining: float = 0.0
var _inspection_enabled: bool = false
var _saved_trail_pulse_enabled: bool = true
var _saved_trail_pulse_valid: bool = false
var _dialogue_lines: PackedStringArray = PackedStringArray()
var _dialogue_speakers: PackedStringArray = PackedStringArray()
var _dialogue_index: int = 0
var _story_generation: int = 0
var _dialogue_done: Callable
var _card_side: StringName = &"right"
var _next_enable_remaining: float = 0.0
var _unlocked_for_tutorial: Dictionary = {}
var _fallback_dish_count_before: int = 0
var _kelp_stew_count_before: int = 0
var _demo_talax: Talax
var _demo_saved_siphon_interval: float = 0.0
var _demo_saved_attack_range: float = 0.0
var _demo_saved_grid_attack_range: int = 0
var _demo_tuning_active: bool = false
var _saved_starting_tower_pool: Array[TowerData] = []
var _saved_tower_pool_valid: bool = false

const CORY_ICON: Texture2D = preload("res://cory_icon-ph.png")
const TALAX_ICON: Texture2D = preload("res://combat/units/heroes/talax/talax_icon_ph.png")
const PEARLY_DATA: TowerData = preload("res://combat/units/towers/pearly/pearly.tres")

func _ready() -> void:
	layer = 90
	_build_ui()
	visible = false

func start_tutorial(main: MainGame) -> void:
	_main = main
	if _main == null:
		return
	_save_and_set_tutorial_tower_pool()
	_set_tutorial_trail_pulse(false)
	_active = true
	_step = Step.INTRO
	_inspection_enabled = false
	_main.start_tutorial_run()
	visible = true
	_unlocked_for_tutorial.clear()
	_show_story(
		PackedStringArray([
			"Hey kid. Heard you're doing your first dungeon run.",
			"Yeah! I'm ready to bring back some good, juicy soul ingredients.",
			"Hah, well. Don't get your hopes up too high. It took me a few runs to get the hang of it.",
			"Well, you're you. And I'm me!",
			"Don't get cocky. Let me show you some things you should know.",
			"What you see here is your crystal ship. This is where your traveling base is.",
			"This is the most important thing on your run, your soul crystal. It's what lets you project your soul into the dungeon.",
			"You physically can't move too far from it. If you let it break, your projection will end.",
			"That's okay, I can punch them!",
			"Yeah, you can punch them. But not as hard as usual. You don't have many skills unlocked yet.",
			"Aw man! I can ONLY punch them!",
			"Look, enemies are approaching. Punch them down. Move with the scroll wheel or the Up and Down arrow keys.\n\n[Talax attacks the closest enemy in range automatically.]",
			"[Right-click a unit to inspect its details.]",
		]),
		PackedStringArray(["Cory", "Talax", "Cory", "Talax", "Cory", "Cory", "Cory", "Cory", "Talax", "Cory", "Talax", "Cory", "Cory"]),
		&"board_intro",
		Callable(self, "_finish_intro")
	)

func stop_tutorial() -> void:
	_close_tutorial()

func is_running() -> bool:
	return _active

func can_inspect_units() -> bool:
	return not _active or _inspection_enabled

func allow_control(action: StringName) -> bool:
	if not _active:
		return true
	match action:
		&"cook":
			return _step in [Step.WAIT_COOK_1, Step.PURE_WATER, Step.WAIT_CLOSE_COOK, Step.WAIT_COOK_2, Step.WAIT_TASTELESS_STEW, Step.WAIT_KELP_RECIPE, Step.WAIT_STEW_COOK]
		&"feed":
			return _step == Step.WAIT_FEED_BUTTON
		&"tower":
			return _step in [Step.WAIT_TOWER, Step.WAIT_PEARLY, Step.WAIT_PLACE_PEARLY]
	return true

func allow_wave_button(is_continue: bool) -> bool:
	if not _active:
		return true
	if is_continue:
		return _step in [Step.WAIT_CONTINUE_1, Step.WAIT_CONTINUE_2, Step.WAIT_CONTINUE_3, Step.WAIT_CONTINUE_BOSS]
	match _step:
		Step.WAIT_START_1:
			_main.combat_controller.wave_spawner.configure_tutorial_batches([
				{"id": 11, "rows": [0, 2, 4], "hp": 45},
			])
			_step = Step.WAVE_1
		Step.WAIT_START_2:
			_main.combat_controller.wave_spawner.configure_tutorial_batches([
				{"id": 21, "rows": [1, 2, 3], "hp": 1},
				{"id": 22, "rows": [2, 2, 2], "hp": 50},
			])
			_step = Step.WAVE_2_ISUCK
		Step.WAIT_START_3:
			_main.combat_controller.wave_spawner.configure_tutorial_batches([
				{"id": 31, "rows": [0, 1, 2, 3, 4], "hp": 50},
			])
			_step = Step.WAVE_3
		Step.WAIT_BOSS:
			_main.combat_controller.wave_spawner.configure_tutorial_batches([
				{"id": 41, "rows": [1, 2, 3], "hp": 60},
			])
			_step = Step.BOSS
		_:
			return false
	_set_highlight(null, &"right")
	return true

func on_continue_clicked() -> void:
	match _step:
		Step.WAIT_CONTINUE_1:
			_show_story(
				PackedStringArray([
					"Easy, kid! You already killed them. Look, the enemies dropped ingredients. Let's get to cooking!",
				]),
				PackedStringArray(["Cory"]),
				&"right",
				Callable(self, "_wait_for_first_cooking")
			)
		Step.WAIT_CONTINUE_2:
			_set_tutorial_trail_pulse(true)
			_show_story(
				PackedStringArray([
					"All right! Now, remember your map to the soul ingredients? Each action moves you toward them and can bring an event, a reward, or a fight.",
					"This tutorial uses a short three-action cycle. When it ends, you'll face the cycle boss. Bosses are protected while other enemies remain on the board.",
					"Anywho, back to cooking. Ingredients can be used in different apparatuses to make food.",
				]),
				PackedStringArray(["Cory", "Cory", "Cory"]),
				&"left",
				Callable(self, "_wait_for_second_cooking")
			)
		Step.WAIT_CONTINUE_3:
			_show_story(
				PackedStringArray([
					"This tutorial uses a short three-wave cycle. In a normal run, each cycle has ten actions. During preparation, start the next step with the button here. The trail shows what's coming up.",
					"When the cycle ends, a much stronger boss ambushes you. Clear its other enemies first to break its protection, then defeat the boss.",
				]),
				PackedStringArray(["Cory", "Cory"]),
				&"left",
				Callable(self, "_wait_for_boss")
			)
		Step.WAIT_CONTINUE_BOSS:
			_show_story(
				PackedStringArray([
					"When you get past all the cycle bosses, you'll reach the soul ingredients. From there, you can choose another cycle or the final boss. That part of the journey is still being built.",
					"Defeat the final boss to earn a soul ingredient, then touch the soul crystal while carrying it to return with it.",
					"And our friends? And food? And recipes?",
					"They've always lived in the dungeon, so they'll be fine. We can't bring physical ingredients back. Some discoveries can let you bring friends to the sanctuary permanently.",
					"Yay!",
					"Now that you know how to complete a run, get in there! I know you'll be great, kid.",
				]),
				PackedStringArray(["Cory", "Cory", "Talax", "Cory", "Talax", "Cory"]),
				&"right",
				Callable(self, "_finish_tutorial")
			)

func on_wave_cleared(was_boss: bool) -> void:
	if not _active:
		return
	_set_highlight(_hud_button(&"start"), &"right")
	if was_boss:
		_step = Step.WAIT_CONTINUE_BOSS
	elif _step == Step.WAVE_1:
		_step = Step.WAIT_CONTINUE_1
	elif _step == Step.WAVE_2_CLEAR:
		_step = Step.WAIT_CONTINUE_2
	elif _step == Step.WAVE_3:
		_step = Step.WAIT_CONTINUE_3

func on_cooking_window_changed(is_open: bool) -> void:
	if not _active:
		return
	if is_open and _step == Step.WAIT_COOK_1:
		_step = Step.PURE_WATER
		_show_story(
			PackedStringArray([
				"The ingredients are on the left.",
				"The apparatuses are in the dropdown.",
				"Select the vial to purify water. It is consumed, and you have two vials, so make two Pure Waters.",
			]),
			PackedStringArray(["Cory", "Cory", "Cory"]),
			&"right",
			Callable(self, "_finish_pure_water_instructions")
		)
	elif is_open and _step == Step.WAIT_COOK_2:
		_step = Step.WAIT_TASTELESS_STEW
		_fallback_dish_count_before = _prepared_count(_main.fallback_dish)
		_show_story(
			PackedStringArray([
				"You can also cook ordinary dishes. You can choose an apparatus and use the ingredients you've found to make different foods.",
				"First select Pot in the apparatus dropdown. Then add kelp until all three pot slots are full, and cook it.",
			]),
			PackedStringArray(["Cory", "Talax"]),
			&"left",
			Callable(self, "_finish_tasteless_instructions")
		)
	elif not is_open and _step == Step.WAIT_CLOSE_COOK:
		if _main.cooking_window != null:
			_main.cooking_window.close_button.disabled = false
		_show_skill_unlock_instructions()

func on_skill_unlocked(skill_key: StringName) -> void:
	if not _active or _step != Step.WAIT_SKILLS:
		return
	if skill_key in [&"i_suck", &"water_jet"]:
		_unlocked_for_tutorial[skill_key] = true
	if not bool(_unlocked_for_tutorial.get(&"i_suck", false)):
		_set_highlight(_skill_button(&"i_suck", &"unlock"), &"right")
		return
	if not bool(_unlocked_for_tutorial.get(&"water_jet", false)):
		_set_highlight(_skill_button(&"water_jet", &"unlock"), &"right")
		return
	_step = Step.SKILLS_UNLOCKED_DIALOGUE
	_show_story(
		PackedStringArray([
			"All right! I like I Suck and Water Jet!",
			"Each skill's unlock button consumes Pure Water. Dish upgrades show their food icon on the skill bar and are applied there too.",
			"Passives can only be toggled before battle. Actives are used during battle. Toggle I Suck with 2 or click its button.",
		]),
		PackedStringArray(["Talax", "Cory", "Cory"]),
		&"right",
		Callable(self, "_wait_for_i_suck")
	)

func on_passive_toggled(skill: SkillData, enabled: bool) -> void:
	if not _active or _step not in [Step.SKILLS_UNLOCKED_DIALOGUE, Step.WAIT_PASSIVE] or not enabled or _skill_key(skill) != &"i_suck":
		return
	_begin_i_suck_on_dialogue()

func _begin_i_suck_on_dialogue() -> void:
	if not _active or _step not in [Step.SKILLS_UNLOCKED_DIALOGUE, Step.WAIT_PASSIVE]:
		return
	_step = Step.I_SUCK_ON
	_show_story(
		PackedStringArray(["I Suck is on! It will siphon nearby enemies during the next wave. Let's see it in action."]),
		PackedStringArray(["Cory"]),
		&"right",
		Callable(self, "_wait_for_wave_2")
	)

func on_active_skill_cast(_slot: int, skill: SkillData, target_cell: Vector2i) -> void:
	if not _active or _step != Step.WAIT_WATERJET_CAST or _skill_key(skill) != &"water_jet":
		return
	if target_cell.y != 2:
		return
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if is_instance_valid(node) and int(node.get_meta(&"tutorial_batch_id", -1)) == 22 and node.has_method("set_frozen"):
			node.call("set_frozen", false)
	_set_highlight(null)
	_step = Step.WAVE_2_CLEAR

func on_dish_fed(dish: DishData, target: Node) -> void:
	if not _active or _step != Step.WAIT_FEED_TARGET or dish == null or target == null:
		return
	if dish.uid != "kelp_stew" or not target is Hero:
		return
	_show_story(
		PackedStringArray([
			"Yum!",
			"You can feed allies most dishes, but some won't want everything. You want a krillburger?",
			"No, too big?",
			"Exactly. Now let's arrange the team. Open the tower inventory.",
		]),
		PackedStringArray(["Talax", "Cory", "Talax", "Cory"]),
		&"right",
		Callable(self, "_wait_for_tower")
	)

func on_tower_window_opened() -> void:
	on_tower_window_changed(true)

func on_tower_window_changed(is_open: bool) -> void:
	if not _active:
		return
	if is_open and _step == Step.WAIT_TOWER:
		_show_tower_intro()
	elif not is_open and _step == Step.WAIT_PEARLY:
		_step = Step.WAIT_TOWER
		_set_highlight(_hud_button(&"tower"), &"right")

func _show_tower_intro() -> void:
	_show_story(
		PackedStringArray([
			"Here you can deploy friends who've joined you on the journey.",
			"Look, Pearly has been chilling on the ship with you.",
		]),
		PackedStringArray(["Cory", "Cory"]),
		&"right",
		Callable(self, "_wait_for_pearly")
	)

func on_tower_selected(tower: TowerData) -> void:
	if not _active or _step not in [Step.WAIT_PEARLY, Step.WAIT_PLACE_PEARLY] or tower == null or tower.id != &"pearly":
		return
	if _step == Step.WAIT_PLACE_PEARLY:
		return
	_show_story(
		PackedStringArray([
			"Deploy Pearly on the front of the ship. Towers can only be placed in the leftmost column.",
			"You can have up to five towers total, including the ones in inventory.",
	]),
	PackedStringArray(["Cory", "Cory"]),
	&"left",
	Callable(self, "_wait_for_pearly_placement")
	)

func on_tower_placed(action: StringName) -> void:
	if not _active or _step != Step.WAIT_PLACE_PEARLY or action != &"placed":
		return
	_show_story(
		PackedStringArray([
			"Hey Pearly! I'm Talax.",
			"Leave my pearl alone!",
			"Er, okay. Pearly will do his thing. Let's see what he can do!",
	]),
	PackedStringArray(["Talax", "Pearly", "Cory"]),
	&"right",
	Callable(self, "_wait_for_wave_3")
	)

func on_recipe_selected(dish: DishData) -> void:
	if not _active or dish == null:
		return
	if _step == Step.PURE_WATER and dish.uid == "pure_water":
		_set_highlight(_main.cooking_window.cook_button, &"left")
	elif _step == Step.WAIT_KELP_RECIPE and dish.uid == "kelp_stew":
		_step = Step.WAIT_STEW_COOK
		_kelp_stew_count_before = _prepared_count(dish)
		_set_highlight(_main.cooking_window.cook_button, &"left")

func on_apparatus_selected(apparatus_id: StringName) -> void:
	if not _active or _step != Step.PURE_WATER or apparatus_id != &"vial":
		return
	if _main != null and _main.cooking_window != null:
		_set_highlight(_main.cooking_window.get_recipe_button_by_uid("pure_water"), &"right")

func on_feed_mode_changed(active: bool, dish: DishData) -> void:
	if not _active or _step != Step.WAIT_FEED_BUTTON or not active or dish == null or dish.uid != "kelp_stew":
		return
	_step = Step.WAIT_FEED_TARGET
	_set_highlight(_main.get_hud().arena_viewport_slot, &"left")

func _process(_delta: float) -> void:
	if not _active:
		return
	_update_spotlight()
	if _next_enable_remaining > 0.0:
		_next_enable_remaining = maxf(0.0, _next_enable_remaining - _delta)
		if _next_enable_remaining <= 0.0 and _next_button != null:
			_next_button.disabled = false
	match _step:
		Step.SKILLS_UNLOCKED_DIALOGUE, Step.WAIT_PASSIVE:
			var hero: Node = null
			for group_name in [&"hero", &"heroes"]:
				for candidate in get_tree().get_nodes_in_group(group_name):
					if is_instance_valid(candidate):
						hero = candidate
						break
				if hero != null:
					break
			if hero != null and hero.has_method("is_passive_active") and bool(hero.call("is_passive_active", &"i_suck")):
				_begin_i_suck_on_dialogue()
		Step.PURE_WATER:
			var water := _main.ingredient_catalog.get_by_id(&"pure_water") if _main.ingredient_catalog != null else null
			if water != null and _main.ingredient_pouch != null and _main.ingredient_pouch.count_for(water) >= 2:
				_on_two_pure_waters_cooked()
		Step.WAVE_2_ISUCK:
			var spawner := _main.combat_controller.wave_spawner
			if spawner != null and not spawner.has_live_tutorial_batch(21):
				_restore_i_suck_demo_tuning()
				_step = Step.WAVE_2_WATERJET_APPROACH
				_show_story(
					PackedStringArray([
						"I Suck!",
						"Water Jet blasts enemies in the row Talax is standing in. Let's use it on the next group.",
					]),
					PackedStringArray(["Talax", "Talax"]),
					&"right",
					Callable(self, "_spawn_waterjet_batch")
				)
		Step.WAVE_2_WATERJET_APPROACH:
			if _waterjet_enemies_reached_demo_point():
				_freeze_waterjet_batch()
				_show_story(
					PackedStringArray([
						"Water Jet lets me blast water in their faces. Move Talax to the middle row, press E to target, then click the row again to cast.",
					]),
					PackedStringArray(["Talax"]),
					&"right",
					Callable(self, "_wait_for_waterjet_cast")
				)
		Step.WAIT_TASTELESS_STEW:
			if _prepared_count(_main.fallback_dish) > _fallback_dish_count_before:
				_on_tasteless_stew_cooked()
		Step.WAIT_STEW_COOK:
			var stew := _find_recipe("kelp_stew")
			if stew != null and _prepared_count(stew) > _kelp_stew_count_before:
				_on_kelp_stew_cooked()

func _finish_intro() -> void:
	_step = Step.WAIT_START_1
	_set_highlight(_hud_button(&"start"), &"right")

func _wait_for_first_cooking() -> void:
	_step = Step.WAIT_COOK_1
	_set_highlight(_hud_button(&"cook"), &"right")

func _finish_pure_water_instructions() -> void:
	_set_highlight(_main.cooking_window.apparatus_option, &"right")

func _on_two_pure_waters_cooked() -> void:
	# Change state before presenting dialogue; otherwise _process sees the count
	# every frame and restarts this story at its first line.
	_step = Step.WAIT_CLOSE_COOK
	_set_highlight(null)
	if _main.cooking_window != null and _main.cooking_window.visible:
		_main.cooking_window.close_button.disabled = true
	_show_story(
		PackedStringArray([
			"Pure Water! Yum!",
			"It unlocks one skill per water. Close the cooking window and use the unlock buttons above I Suck and Water Jet.",
	]),
	PackedStringArray(["Talax", "Cory"]),
	&"left",
	Callable(self, "_wait_for_cooking_close")
	)

func _wait_for_cooking_close() -> void:
	if _main.cooking_window != null:
		_main.cooking_window.close_button.disabled = false
		_set_highlight(_main.cooking_window.close_button, &"left")

func _show_skill_unlock_instructions() -> void:
	_step = Step.WAIT_SKILLS
	if _main.skill_bar != null:
		_main.skill_bar.set_skills_enabled(true)
	_set_highlight(_skill_button(&"i_suck", &"unlock"), &"right")

func _wait_for_i_suck() -> void:
	_step = Step.WAIT_PASSIVE
	if _main.skill_bar != null:
		_main.skill_bar.set_skills_enabled(true)
	_set_highlight(_skill_button(&"i_suck"), &"right")

func _wait_for_wave_2() -> void:
	_set_i_suck_demo_tuning()
	_step = Step.WAIT_START_2
	_set_highlight(_hud_button(&"start"), &"right")

func _set_i_suck_demo_tuning() -> void:
	_restore_i_suck_demo_tuning()
	var hero: Talax = null
	if _main != null:
		hero = _main._get_hero_target() as Talax
	if hero == null:
		return
	_demo_talax = hero
	_demo_saved_siphon_interval = hero.siphon_interval
	_demo_saved_attack_range = hero.attack_range
	_demo_saved_grid_attack_range = hero.grid_attack_range
	_demo_tuning_active = true
	hero.siphon_interval = 0.1
	# Keep enemies inside I Suck's two-cell radius while excluding them from Talax's basic attack.
	hero.grid_attack_range = 0
	hero.attack_range = 16.0

func _restore_i_suck_demo_tuning() -> void:
	if not _demo_tuning_active or not is_instance_valid(_demo_talax):
		_demo_tuning_active = false
		_demo_talax = null
		return
	_demo_talax.siphon_interval = _demo_saved_siphon_interval
	_demo_talax.attack_range = _demo_saved_attack_range
	_demo_talax.grid_attack_range = _demo_saved_grid_attack_range
	_demo_tuning_active = false
	_demo_talax = null

func _spawn_waterjet_batch() -> void:
	var spawner := _main.combat_controller.wave_spawner
	if spawner != null:
		spawner.spawn_next_tutorial_batch()
	_step = Step.WAVE_2_WATERJET_APPROACH

func _waterjet_enemies_reached_demo_point() -> bool:
	if _main.board == null:
		return false
	var target_col := maxi(0, _main.board.cols - 5)
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if not is_instance_valid(node) or int(node.get_meta(&"tutorial_batch_id", -1)) != 22:
			continue
		var cell := _main.board.world_to_cell((node as Node2D).global_position)
		if cell.x <= target_col:
			return true
	return false

func _freeze_waterjet_batch() -> void:
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if is_instance_valid(node) and int(node.get_meta(&"tutorial_batch_id", -1)) == 22 and node.has_method("set_frozen"):
			node.call("set_frozen", true)

func _wait_for_waterjet_cast() -> void:
	_step = Step.WAIT_WATERJET_CAST
	_set_highlight(_skill_button(&"water_jet"), &"right")

func _wait_for_second_cooking() -> void:
	_step = Step.WAIT_COOK_2
	_set_highlight(_hud_button(&"cook"), &"left")

func _finish_tasteless_instructions() -> void:
	_set_highlight(_main.cooking_window.cook_button, &"left")

func _on_tasteless_stew_cooked() -> void:
	_step = Step.WAIT_KELP_RECIPE
	var stew := _find_recipe("kelp_stew")
	if stew != null and _main.cooking_controller != null:
		_main.cooking_controller.grant_recipe_unlock(stew, false, &"tutorial")
		_main.cooking_window.refresh()
	_show_story(
		PackedStringArray([
			"Hey! Stop that! You're wasting ingredients!",
			"A lot of ingredients don't have known recipes yet. Without one, the food turns out tasteless. Tasteless food still gives raw ingredient bonuses, but recipes can make better dishes.",
			"Here's a recipe I know for kelp stew. Once unlocked, you can cook it whenever you have the ingredients.",
		]),
		PackedStringArray(["Cory", "Cory", "Cory"]),
		&"right",
		Callable(self, "_highlight_kelp_recipe")
	)

func _highlight_kelp_recipe() -> void:
	var button := _main.cooking_window.get_recipe_button_by_uid("kelp_stew")
	_set_highlight(button, &"right")

func _on_kelp_stew_cooked() -> void:
	_step = Step.WAIT_STEW_SELECT
	_show_story(
		PackedStringArray([
			"The stew is ready. Open Feed, choose the stew, and click Talax.",
	]),
	PackedStringArray(["Cory"]),
	&"left",
		Callable(self, "_wait_for_feed_button")
	)

func _wait_for_feed_button() -> void:
	_step = Step.WAIT_FEED_BUTTON
	_set_highlight(_hud_button(&"feed"), &"right")

func _wait_for_tower() -> void:
	_step = Step.WAIT_TOWER
	_set_highlight(_hud_button(&"tower"), &"right")

func _wait_for_pearly() -> void:
	_step = Step.WAIT_PEARLY
	var target: Control = null
	if _main.tower_inventory_window != null and _main.tower_inventory_window.has_method("get"):
		var row: HBoxContainer = _main.tower_inventory_window.get("tower_row") as HBoxContainer
		if row != null and row.get_child_count() > 0:
			target = row.get_child(0) as Control
	_set_highlight(target, &"right")

func _wait_for_pearly_placement() -> void:
	_step = Step.WAIT_PLACE_PEARLY
	_set_highlight(_main.get_hud().arena_viewport_slot, &"left")

func _wait_for_wave_3() -> void:
	_step = Step.WAIT_START_3
	_set_highlight(_hud_button(&"start"), &"right")

func _wait_for_boss() -> void:
	_step = Step.WAIT_BOSS
	_set_highlight(_hud_button(&"start"), &"left")

func _finish_tutorial() -> void:
	_close_tutorial()
	if _main != null and _main.has_method("return_to_start_menu"):
		_main.return_to_start_menu()

func _close_tutorial() -> void:
	_story_generation += 1
	_active = false
	_step = Step.OFF
	visible = false
	_restore_i_suck_demo_tuning()
	_set_highlight(null)
	_restore_tower_pool()
	_set_tutorial_trail_pulse(_saved_trail_pulse_enabled)

func _show_story(lines: PackedStringArray, speakers: PackedStringArray, side: StringName, done: Callable) -> void:
	_dialogue_lines = PackedStringArray()
	_dialogue_speakers = PackedStringArray()
	_dialogue_index = 0
	_dialogue_done = done
	_card_side = side
	_card.visible = true
	_next_button.disabled = true
	_set_highlight(null, side)
	_story_generation += 1
	_resolve_story(lines, speakers, _story_generation)

func _resolve_story(lines: PackedStringArray, speakers: PackedStringArray, generation: int) -> void:
	var resolved: Dictionary = await DialogueManagerAdapter.resolve_sequence(lines, speakers, "Cory")
	if generation != _story_generation or not _active:
		return
	_dialogue_lines = resolved.get("lines", PackedStringArray())
	_dialogue_speakers = resolved.get("speakers", PackedStringArray())
	_render_line()

func _render_line() -> void:
	if _dialogue_lines.is_empty():
		_complete_story()
		return
	var speaker := _dialogue_speakers[_dialogue_index] if _dialogue_index < _dialogue_speakers.size() else "Cory"
	_speaker_label.text = speaker
	_body_label.text = _dialogue_lines[_dialogue_index]
	_page_label.text = "TUTORIAL  %d / %d" % [_dialogue_index + 1, _dialogue_lines.size()]
	_portrait.texture = TALAX_ICON if speaker.to_lower() == "talax" else CORY_ICON
	_next_button.text = "Continue" if _dialogue_index == _dialogue_lines.size() - 1 else "Next"
	_next_enable_remaining = 2.0
	_next_button.disabled = true
	if _step == Step.INTRO:
		if _dialogue_index == 5:
			_set_highlight(null, &"board_intro")
		elif _dialogue_index == 6:
			_set_highlight(null, &"crystal_intro")
		else:
			_set_highlight(null)
		if _dialogue_index == _dialogue_lines.size() - 1:
			_inspection_enabled = true
	elif _step == Step.PURE_WATER:
		match _dialogue_index:
			0:
				var ingredient_panel := _main.cooking_window.pouch_row.get_parent().get_parent() as Control
				_set_highlight(ingredient_panel, &"right")
			1:
				_set_highlight(_main.cooking_window.apparatus_option, &"right")
			_:
				_set_highlight(_main.cooking_window.apparatus_option, &"right")
	elif _step == Step.WAIT_TASTELESS_STEW and _dialogue_index == 1:
		_set_highlight(_main.cooking_window.apparatus_option, &"left")

func _on_next_pressed() -> void:
	if _dialogue_index + 1 < _dialogue_lines.size():
		_dialogue_index += 1
		_render_line()
		return
	_complete_story()

func _complete_story() -> void:
	_card.visible = false
	var done := _dialogue_done
	_dialogue_done = Callable()
	if done.is_valid():
		done.call_deferred()

func _set_highlight(target: Control, side: StringName = &"") -> void:
	_highlight_rect_provider = Callable()
	_highlight_target = target
	if side != &"":
		_card_side = side
	_spotlight.visible = false
	_highlight_delay_remaining = 1.0 if target != null or side in [&"board_intro", &"crystal_intro"] else 0.0
	_position_card()
	if side == &"board_intro":
		_set_board_intro_highlight()
	elif side == &"crystal_intro":
		_set_crystal_intro_highlight()

func _set_board_intro_highlight() -> void:
	_highlight_target = null
	_highlight_rect_provider = Callable(self, "_get_board_intro_rect")
	_highlight_delay_remaining = 1.0

func _set_crystal_intro_highlight() -> void:
	_highlight_target = null
	_highlight_rect_provider = Callable(self, "_get_crystal_intro_rect")
	_highlight_delay_remaining = 1.0

func _get_board_intro_rect() -> Rect2:
	if _main == null or _main.board == null:
		return Rect2()
	var board := _main.board
	var board_top_left := board.global_position
	var board_size := Vector2(board.cell_size.x * 2.0, board.cell_size.y * float(board.rows))
	var rect := Rect2(board_top_left, board_size)
	if _main.arena_layout != null and is_instance_valid(_main.arena_layout.crystal):
		var crystal := _main.arena_layout.crystal
		var crystal_size := Vector2.ONE * 48.0
		if crystal.has_method("get_rect"):
			var local_crystal_rect: Variant = crystal.call("get_rect")
			if local_crystal_rect is Rect2:
				crystal_size = (local_crystal_rect as Rect2).size
		var crystal_rect := Rect2(crystal.global_position - crystal_size * 0.5, crystal_size)
		rect = rect.merge(crystal_rect)
	return rect

func _get_crystal_intro_rect() -> Rect2:
	if _main == null or _main.arena_layout == null or not is_instance_valid(_main.arena_layout.crystal):
		return Rect2()
	var crystal := _main.arena_layout.crystal
	var half_size := Vector2(32.0, 40.0)
	return Rect2(crystal.global_position - half_size, half_size * 2.0)

func _update_spotlight() -> void:
	_position_card()
	if _highlight_delay_remaining > 0.0:
		_highlight_delay_remaining = maxf(0.0, _highlight_delay_remaining - get_process_delta_time())
		_spotlight.visible = false
		return
	if _highlight_rect_provider.is_valid():
		var intro_rect: Rect2 = _highlight_rect_provider.call()
		if intro_rect.size.x <= 0.0 or intro_rect.size.y <= 0.0:
			_spotlight.visible = false
			return
		_spotlight.position = intro_rect.position - Vector2(8, 8)
		_spotlight.size = intro_rect.size + Vector2(16, 16)
		var intro_pulse := 0.62 + 0.38 * (sin(Time.get_ticks_msec() * 0.008) + 1.0) * 0.5
		_spotlight.modulate = Color(1.0, 0.88, 0.28, intro_pulse)
		_spotlight.visible = true
		return
	if _highlight_target == null or not is_instance_valid(_highlight_target) or not _highlight_target.is_visible_in_tree():
		_spotlight.visible = false
		return
	var rect := _highlight_target.get_global_rect()
	_spotlight.position = rect.position - Vector2(6, 6)
	_spotlight.size = rect.size + Vector2(12, 12)
	var pulse := 0.72 + 0.28 * (sin(Time.get_ticks_msec() * 0.008) + 1.0) * 0.5
	_spotlight.modulate = Color(1.0, 0.88, 0.28, pulse)
	_spotlight.visible = true

func _position_card() -> void:
	if _card == null:
		return
	var viewport_size := get_viewport().get_visible_rect().size
	_card.size = Vector2(440, 270)
	_card.position = Vector2(
		maxf(18.0, viewport_size.x - _card.size.x - 18.0),
		maxf(18.0, viewport_size.y - _card.size.y - 18.0)
	)

func _hud_button(which: StringName) -> Control:
	var hud := _main.get_hud() if _main != null else null
	if hud == null:
		return null
	match which:
		&"start": return hud.start_wave_button
		&"cook": return hud.cook_button
		&"feed": return hud.feed_button
		&"tower": return hud.tower_button
	return null

func _skill_button(skill_key: StringName, action: StringName = &"skill") -> Button:
	return _main.skill_bar.get_skill_action_button(skill_key, action) if _main != null and _main.skill_bar != null else null

func _skill_key(skill: SkillData) -> StringName:
	if skill == null:
		return &""
	if skill.skill_id != &"":
		return skill.skill_id
	if skill.behavior_id != &"":
		return skill.behavior_id
	return skill.passive_id

func _find_recipe(uid: String) -> DishData:
	return _main.cooking_controller.find_recipe_by_id(uid) if _main != null and _main.cooking_controller != null else null

func _prepared_count(dish: DishData) -> int:
	if dish == null or _main == null or _main.cooking_controller == null:
		return 0
	var total := 0
	for prepared in _main.cooking_controller.prepared_dishes:
		if prepared == dish or (prepared != null and prepared.uid == dish.uid):
			total += 1
	return total

func _save_and_set_tutorial_tower_pool() -> void:
	if _main.board == null:
		return
	_saved_starting_tower_pool = _main.board.starting_tower_pool.duplicate()
	_saved_tower_pool_valid = true
	_main.board.starting_tower_pool.clear()
	_main.board.starting_tower_pool.append(PEARLY_DATA)

func _restore_tower_pool() -> void:
	if not _saved_tower_pool_valid or _main == null or _main.board == null:
		return
	_main.board.starting_tower_pool = _saved_starting_tower_pool.duplicate()
	_saved_starting_tower_pool.clear()
	_saved_tower_pool_valid = false

func _set_tutorial_trail_pulse(enabled: bool) -> void:
	var hud := _main.get_hud() if _main != null else null
	if hud == null or hud.trail_map_widget == null:
		return
	if not _saved_trail_pulse_valid:
		_saved_trail_pulse_enabled = hud.trail_map_widget.pulse_enabled
		_saved_trail_pulse_valid = true
	hud.trail_map_widget.pulse_enabled = enabled
	if not enabled:
		hud.trail_map_widget.set_phase("Prep")

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_spotlight = Panel.new()
	_spotlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spotlight.add_theme_stylebox_override("panel", _spotlight_style())
	root.add_child(_spotlight)

	_card = PanelContainer.new()
	_card.size = Vector2(440, 270)
	_card.custom_minimum_size = _card.size
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.add_theme_stylebox_override("panel", _card_style())
	root.add_child(_card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	_card.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	margin.add_child(layout)

	_page_label = Label.new()
	_page_label.add_theme_font_size_override("font_size", 11)
	_page_label.add_theme_color_override("font_color", Color(0.35, 0.88, 0.78))
	layout.add_child(_page_label)

	var speaker_row := HBoxContainer.new()
	speaker_row.add_theme_constant_override("separation", 12)
	layout.add_child(speaker_row)

	_portrait = TextureRect.new()
	_portrait.custom_minimum_size = Vector2(74, 74)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	speaker_row.add_child(_portrait)

	_speaker_label = Label.new()
	_speaker_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_speaker_label.add_theme_font_size_override("font_size", 23)
	_speaker_label.add_theme_color_override("font_color", Color(0.96, 0.9, 0.65))
	speaker_row.add_child(_speaker_label)

	_body_label = Label.new()
	_body_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.add_theme_font_size_override("font_size", 17)
	_body_label.add_theme_color_override("font_color", Color(0.9, 0.94, 0.94))
	layout.add_child(_body_label)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	layout.add_child(buttons)
	var skip := Button.new()
	skip.text = "Skip Tutorial"
	skip.pressed.connect(_close_tutorial)
	buttons.add_child(skip)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(spacer)
	_next_button = Button.new()
	_next_button.text = "Next"
	_next_button.pressed.connect(_on_next_pressed)
	buttons.add_child(_next_button)

func _card_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.105, 0.13, 0.98)
	style.border_color = Color(0.15, 0.76, 0.68, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	return style

func _spotlight_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.82, 0.18, 0.08)
	style.border_color = Color(1.0, 0.86, 0.3, 1.0)
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	return style
