class_name RunSessionBinder
extends RefCounted

static func ensure_pouches_and_catalogs(main: MainGame, run_state: RunState) -> void:
	if run_state == null:
		return
	run_state.ensure_pouches(main.ingredient_pouch, main.apparatus_pouch, main.dish_pouch)
	main.ingredient_pouch = run_state.ingredient_pouch
	main.apparatus_pouch = run_state.apparatus_pouch
	main.dish_pouch = run_state.dish_pouch

	if main.dish_catalog == null and main.dish_catalog_path != "" and ResourceLoader.exists(main.dish_catalog_path):
		main.dish_catalog = ResourceLoader.load(main.dish_catalog_path) as DishCatalog
	if main.apparatus_catalog == null and main.apparatus_catalog_path != "" and ResourceLoader.exists(main.apparatus_catalog_path):
		main.apparatus_catalog = ResourceLoader.load(main.apparatus_catalog_path) as ApparatusCatalog
	if main.ingredient_catalog == null and main.ingredient_catalog_path != "" and ResourceLoader.exists(main.ingredient_catalog_path):
		main.ingredient_catalog = ResourceLoader.load(main.ingredient_catalog_path) as IngredientCatalog

static func bind_session(main: MainGame, run_state: RunState, ui_stage: DialogueStage) -> void:
	if main == null or run_state == null:
		return
	ensure_pouches_and_catalogs(main, run_state)

	if main.board != null and main.board.has_method("bind_run_state"):
		main.board.call("bind_run_state", run_state)

	_bind_cooking(main, run_state)
	_bind_combat(main, run_state)
	_bind_events_and_setup(main, run_state, ui_stage)
	_bind_drop_hooks(main)
	_bind_trail(main, run_state)

static func _bind_cooking(main: MainGame, run_state: RunState) -> void:
	if main.cooking_controller == null:
		main.cooking_controller = CookingController.new()
		main.cooking_controller.name = "CookingController"
		main.add_child(main.cooking_controller)

	var catalog_recipes: Array[DishData] = main.dish_catalog.get_dishes() if main.dish_catalog != null else []
	var effective_fallback := main.fallback_dish if main.fallback_dish != null else (
		main.cooking_window.fallback_dish if main.cooking_window != null else null
	)
	var board_context: Node = main.board if main.board != null else main

	main.cooking_controller.bind_context(
		run_state.ingredient_pouch,
		run_state.apparatus_pouch,
		board_context,
		Callable(main, "_get_hero_id"),
		Callable(main, "_on_cooking_notify"),
		catalog_recipes,
		effective_fallback,
		run_state.dish_pouch
	)
	main.cooking_controller.bind_run_state(run_state)
	main.cooking_controller.bind_hero_node_getter(Callable(main, "_get_hero_target"))
	main.cooking_controller.bind_catalogs(main.dish_catalog, main.apparatus_catalog, main.ingredient_catalog)
	main.cooking_controller.bind_dish_pouch(run_state.dish_pouch, true)

	_connect_once(main.cooking_controller, &"feed_mode_changed", Callable(main, "_on_controller_feed_mode_changed"))
	_connect_once(main.cooking_controller, &"dish_fed", Callable(main, "_on_dish_fed"))
	_connect_once(main.cooking_controller, &"recipe_unlocked", Callable(main, "_on_recipe_unlocked"))

	if main.cooking_window != null:
		main.cooking_window.setup_with_apparatus(
			main,
			main.cooking_controller,
			run_state.ingredient_pouch,
			run_state.apparatus_pouch,
			run_state.dish_pouch
		)
		main.cooking_controller.bind_window(main.cooking_window)

static func _bind_combat(main: MainGame, run_state: RunState) -> void:
	var combat := main.combat_controller
	if combat == null:
		return

	if main.victory_retry_button != null:
		_connect_once(main.victory_retry_button, &"pressed", Callable(main, "_on_reset_pressed"))

	if combat.wave_spawner != null and main.arena_layout != null and combat.wave_spawner.arena_layout == null:
		combat.wave_spawner.arena_layout = main.arena_layout

	combat.bind(
		main.board,
		run_state.ingredient_pouch,
		run_state.apparatus_pouch,
		Callable(main, "_get_world_node"),
		Callable(main, "_get_hero_target"),
		Callable(main, "_get_hero_id"),
		Callable(main, "_get_run_profile"),
		Callable(main, "_on_cooking_notify"),
		run_state,
		main.skill_bar,
		run_state.dish_pouch
	)

	_connect_once(combat, &"wave_started", Callable(main, "_on_combat_wave_started"))
	_connect_once(combat, &"wave_cleared", Callable(main, "_on_combat_wave_cleared"))
	_connect_once(combat, &"defeat_triggered", Callable(main, "_on_combat_defeat_triggered"))
	_connect_once(combat, &"retry_requested", Callable(main, "_on_reset_pressed"))

	if combat.wave_spawner != null:
		_connect_once(combat.wave_spawner, &"final_boss_defeated", Callable(main, "_on_final_boss_defeated"))
		_connect_once(combat.wave_spawner, &"wave_spawns_finished", Callable(main, "_on_kitchen_wave_spawns_finished"))
		_connect_once(combat.wave_spawner, &"wave_enemies_cleared", Callable(main, "_on_kitchen_wave_enemies_cleared"))
	if combat.retry_button != null:
		_connect_once(combat.retry_button, &"pressed", Callable(main, "_on_reset_pressed"))

static func _bind_events_and_setup(main: MainGame, run_state: RunState, ui_stage: DialogueStage) -> void:
	if main.setup_controller != null:
		main.setup_controller.bind(
			run_state,
			main.board,
			main.skill_bar,
			main.cooking_controller,
			main.cooking_window,
			main.tower_inventory_window,
			main.board_drop_zone,
			Callable(main, "_on_cooking_notify"),
			main.feed_inventory_window
		)
		_connect_once(main.setup_controller, &"passive_toggled", Callable(main, "_on_setup_passive_toggled"))
		_connect_once(main.setup_controller, &"dish_fed", Callable(main, "_on_dish_fed"))

	if main.events_controller != null:
		if main.events_controller.dialogue_stage == null and ui_stage != null:
			main.events_controller.dialogue_stage = ui_stage
		if main.events_controller.reward_controller == null and main.reward_window is RewardController:
			main.events_controller.reward_controller = main.reward_window as RewardController

		main.events_controller.bind(
			run_state,
			main.board,
			main.combat_controller,
			Callable(main, "_get_hero_target"),
			Callable(main, "_on_cooking_notify"),
			main.skill_bar
		)
		if main.combat_controller != null and main.combat_controller.drop_controller != null:
			main.events_controller.set_drop_controller(main.combat_controller.drop_controller)
		if main.events_controller.has_method("set_dish_pouch") and run_state.dish_pouch != null:
			main.events_controller.set_dish_pouch(run_state.dish_pouch)
		if main.events_controller.has_method("set_cooking_controller") and main.cooking_controller != null:
			main.events_controller.set_cooking_controller(main.cooking_controller)

		_connect_once(main.events_controller, &"event_started", Callable(main, "_on_event_started"))
		_connect_once(main.events_controller, &"event_completed", Callable(main, "_on_event_completed"))
		_connect_once(main.events_controller, &"tower_draft_awarded", Callable(main, "_on_tower_draft_awarded"))

static func _bind_drop_hooks(main: MainGame) -> void:
	if main.combat_controller == null or main.combat_controller.drop_controller == null or main.cooking_controller == null:
		return
	var dc := main.combat_controller.drop_controller
	if dc.has_method("bind_hooks"):
		dc.call(
			"bind_hooks",
			func(dish: DishData) -> bool: return main.cooking_controller.grant_recipe_unlock(dish, true, &"drop"),
			func(key: Variant) -> CookingApparatusData: return main.cooking_controller.get_apparatus_def(key)
		)
	_connect_once(dc, &"enemy_ingredient_dropped", Callable(main, "_on_enemy_ingredient_drop_visual"))

static func _bind_trail(main: MainGame, run_state: RunState) -> void:
	if main.trail_controller == null:
		main.trail_controller = TrailController.new()
		main.trail_controller.name = "TrailController"
		main.add_child(main.trail_controller)

	main.trail_controller.bind(run_state)
	_connect_once(main.trail_controller, &"ambush_triggered", Callable(main, "_on_trail_ambush_triggered"))
	_connect_once(main.trail_controller, &"cycle_completed", Callable(main, "_on_trail_cycle_completed"))

	var target_hud: UIHud = main._ui.hud if (main._ui != null and main._ui.hud != null) else main.ui_hud
	if target_hud != null and target_hud.has_method("set_trail_state"):
		_connect_once(main.trail_controller, &"trail_updated", Callable(target_hud, "set_trail_state"))
		target_hud.call("set_trail_state", main.trail_controller.get_state_summary())

static func _connect_once(obj: Object, signal_name: StringName, callable: Callable) -> void:
	if obj == null or not obj.has_signal(signal_name):
		return
	if not obj.is_connected(signal_name, callable):
		obj.connect(signal_name, callable)
