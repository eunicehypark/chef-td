## Main HUD controller managing hero vitals, wave/phase status, action buttons, skill bars, and unit inspection.
##
## Binds to [Hero] and [RunState] signals, synchronizes overlaid [Range]/[Label] bars,
## and reports arena viewport slot resizing to the game layout.
class_name UIHud
extends Control

const TRAIL_RAIL_WIDTH := 168.0

## Emitted when the player requests the cooking UI.
signal cook_pressed()
## Emitted when the player requests the prepared food inventory.
signal feed_pressed()
## Emitted when the player requests the tower UI.
signal tower_pressed()
## Emitted when the player requests a board/run reset.
signal reset_pressed()
## Emitted when the player presses the start-wave control.
signal start_wave_pressed()
## Emitted when [member arena_viewport_slot]'s global rectangle changes.
signal arena_slot_resized(rect: Rect2)

## Optional dialogue stage node referenced by HUD integrations.
@export var dialogue_stage: DialogueStage
## Active skill bar used for slot labels and state updates; falls back to [member bottom_skills_bar].
@export var skill_bar: SkillBar
## Optional badge control shown while an event freeze is active.
@export var event_badge: Control
## Optional packed scene used when instantiating the right-rail trail map widget.
@export var trail_map_scene: PackedScene
## Optional right-rail trail map widget.
@export var trail_map_widget: TrailMapWidget

## Fallback bottom skill bar resolved from the HUD scene tree.
@export var bottom_skills_bar: SkillBar
## Container control defining the arena viewport bounds.
@export var arena_viewport_slot: Control
## Left-rail container for extra HUD widgets.
@export var side_extras_container: Control

## Button that opens the cooking interface.
@export var cook_button: BaseButton
## Button that opens the prepared food inventory.
@export var feed_button: BaseButton
## Button that opens the tower interface.
@export var tower_button: BaseButton
## Button that triggers a reset action.
@export var reset_button: BaseButton
## Button that starts the next wave.
@export var start_wave_button: BaseButton
@export var next_wave_type_option: OptionButton

## Label displaying the bound hero's name.
@export var hero_name_label: Label
## Label displaying the bound hero's level or downed revive countdown.
@export var hero_level_label: Label

## Wrapper control for the hero HP bar and overlay label.
@export var hp_bar_wrap: Control
## Range control displaying the hero's current/max HP.
@export var hp_bar: Range
## Overlay label formatting the hero's HP text.
@export var hp_bar_label: Label
@export var hero_shield_bar: ProgressBar

## Wrapper control for the hero secondary resource bar and overlay label.
@export var mana_bar_wrap: Control
## Range control displaying the hero's secondary resource (MP/Water/etc.).
@export var mana_bar: Range
## Overlay label formatting the hero's resource text.
@export var mana_bar_label: Label

## Wrapper control for the inspected unit's HP bar.
@export var inspect_hp_bar_wrap: Control
## Range control displaying the inspected unit's HP.
@export var inspect_hp_bar: Range
## Overlay label for the inspected unit's HP.
@export var inspect_hp_bar_label: Label

## Wrapper control for the inspected unit's secondary resource bar.
@export var inspect_res_bar_wrap: Control
## Range control displaying the inspected unit's secondary resource.
@export var inspect_res_bar: Range
## Overlay label for the inspected unit's secondary resource.
@export var inspect_res_bar_label: Label

## Portrait texture for the bound hero.
@export var hero_portrait_rect: TextureRect

## Label showing the current wave number.
@export var wave_label: Label
## Label showing the current game phase and event-freeze status.
@export var phase_label: Label

## Label showing the inspected unit's name.
@export var inspect_name_label: Label
## Label showing secondary metadata for the inspected unit.
@export var inspect_meta_label: Label
## Label showing stat/summary lines for the inspected unit.
@export var inspect_stats_label: Label
## Portrait texture for the inspected unit.
@export var inspect_portrait_rect: TextureRect
## Persistent icon-stat panel created beside the arena when a unit is inspected.
var unit_inspector_panel: UnitInspectorPanel = null

## Cached skill buttons collected from [member skill_bar] or [member bottom_skills_bar].
var skill_buttons: Array[Button] = []
var _last_slot_rect: Rect2 = Rect2()

var _bound_hero: Hero
var _bound_run_state: RunState
var _event_active: bool = false
var _post_wave_locked: bool = false
var _announcement_layer: CanvasLayer
var _announcement_root: Control
var _hero_downed: bool = false
var _resource_name: String = "MP"
var _base_phase_text: String = ""
var _base_start_wave_label: String = "Start Wave"
var _base_start_wave_enabled: bool = true
var hero_health_bar: HealthBar = null
var inspect_health_bar: HealthBar = null

## Initializes bar overlays, button signal wiring, skill button cache, inspection defaults, and slot resize tracking.
func _ready() -> void:
	if skill_bar == null and bottom_skills_bar != null:
		skill_bar = bottom_skills_bar

	if event_badge == null:
		event_badge = get_node_or_null("RootMargin/OuterVBox/WaveControlStrip/WaveControlRow/EventBadge") as Control

	if bottom_skills_bar == null:
		bottom_skills_bar = get_node_or_null("RootMargin/OuterVBox/BottomSkillsBar") as SkillBar
	if arena_viewport_slot == null:
		arena_viewport_slot = get_node_or_null("RootMargin/OuterVBox/MiddleRow/ArenaViewportSlot") as Control
	if side_extras_container == null:
		side_extras_container = get_node_or_null("RootMargin/OuterVBox/MiddleRow/LeftRail/SideExtrasScroll/SideExtrasContainer") as Control

	if cook_button == null:
		cook_button = _find_button(["RootMargin/OuterVBox/MiddleRow/LeftRail/ActionButtons/CookButton", "CookButton"])
	if feed_button == null:
		feed_button = _find_button(["RootMargin/OuterVBox/MiddleRow/LeftRail/ActionButtons/FeedButton", "FeedButton"])
	if tower_button == null:
		tower_button = _find_button(["RootMargin/OuterVBox/MiddleRow/LeftRail/ActionButtons/TowerButton", "TowerButton"])
	if reset_button == null:
		reset_button = _find_button(["RootMargin/OuterVBox/MiddleRow/LeftRail/ActionButtons/ResetButton", "ResetButton"])
	if start_wave_button == null:
		start_wave_button = _find_button(["RootMargin/OuterVBox/WaveControlStrip/WaveControlRow/StartWaveButton", "StartWaveButton"])
	if next_wave_type_option == null:
		next_wave_type_option = get_node_or_null("RootMargin/OuterVBox/WaveControlStrip/WaveControlRow/NextWaveTypeOption") as OptionButton
	if next_wave_type_option != null:
		next_wave_type_option.clear()
		next_wave_type_option.add_item("Auto", -1)
		next_wave_type_option.add_item("Camp Wave", WaveSpawner.WaveType.CAMP)

	if hero_name_label == null:
		hero_name_label = get_node_or_null("RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroPortrait/HeroNameBand/HeroNameLabel") as Label
	if hero_level_label == null:
		hero_level_label = get_node_or_null("RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/HeaderRow/HeroLevelLabel") as Label

	if hp_bar_wrap == null:
		hp_bar_wrap = get_node_or_null("RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/HpBarWrap") as Control
	if hp_bar == null:
		hp_bar = _find_range([
			"RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/HpBarWrap/HpBar",
			"RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/HpBar"
		])
	if hp_bar_label == null:
		hp_bar_label = _find_label([
			"RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/HpBarWrap/HpLabel",
			"RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/HpLabel"
		])
	if hero_shield_bar == null:
		hero_shield_bar = get_node_or_null("RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/HpBarWrap/HeroShieldBar") as ProgressBar

	if mana_bar_wrap == null:
		mana_bar_wrap = get_node_or_null("RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/ManaBarWrap") as Control
	if mana_bar == null:
		mana_bar = _find_range([
			"RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/ManaBarWrap/ManaBar",
			"RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/ManaBar"
		])
	if mana_bar_label == null:
		mana_bar_label = _find_label([
			"RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/ManaBarWrap/ManaLabel",
			"RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroInfo/ManaLabel"
		])

	if inspect_hp_bar_wrap == null:
		inspect_hp_bar_wrap = get_node_or_null("RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectBars/InspectHpBarWrap") as Control
	if inspect_hp_bar == null:
		inspect_hp_bar = _find_range([
			"RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectBars/InspectHpBarWrap/InspectHpBar",
			"RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectHpBar"
		])
	if inspect_hp_bar_label == null:
		inspect_hp_bar_label = _find_label([
			"RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectBars/InspectHpBarWrap/InspectHpLabel",
			"RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectHpLabel"
		])

	if inspect_res_bar_wrap == null:
		inspect_res_bar_wrap = get_node_or_null("RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectBars/InspectResourceBarWrap") as Control
	if inspect_res_bar == null:
		inspect_res_bar = _find_range([
			"RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectBars/InspectResourceBarWrap/InspectResourceBar",
			"RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectResourceBar"
		])
	if inspect_res_bar_label == null:
		inspect_res_bar_label = _find_label([
			"RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectBars/InspectResourceBarWrap/InspectResourceLabel",
			"RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectResourceLabel"
		])

	if hero_portrait_rect == null:
		hero_portrait_rect = get_node_or_null("RootMargin/OuterVBox/TopBar/HeroCard/HeroRow/HeroPortrait") as TextureRect

	if wave_label == null:
		wave_label = _find_label([
			"RootMargin/OuterVBox/WaveControlStrip/WaveControlRow/WaveLabel"
		])
	if phase_label == null:
		phase_label = _find_label([
			"RootMargin/OuterVBox/WaveControlStrip/WaveControlRow/PhaseLabel"
		])

	if inspect_name_label == null:
		inspect_name_label = get_node_or_null("RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectNameLabel") as Label
	if inspect_meta_label == null:
		inspect_meta_label = get_node_or_null("RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectInfo/InspectMetaLabel") as Label
	if inspect_stats_label == null:
		inspect_stats_label = get_node_or_null("RootMargin/OuterVBox/TopBar/InspectCard/InspectRow/InspectStatsLabel") as Label
	if inspect_portrait_rect == null:
		inspect_portrait_rect = get_node_or_null("RootMargin/OuterVBox/TopBar/InspectCard/InspectPortrait") as TextureRect

	_ensure_trail_map_widget()
	_configure_bar_overlays()
	_ensure_duplicate_health_bars()
	_ensure_unit_inspector_panel()

	_connect_button(cook_button, cook_pressed.emit)
	_connect_button(feed_button, feed_pressed.emit)
	_connect_button(tower_button, tower_pressed.emit)
	_connect_button(reset_button, reset_pressed.emit)
	_connect_button(start_wave_button, start_wave_pressed.emit)

	_collect_skill_buttons()
	if skill_bar != null and not skill_bar.skill_inspect_requested.is_connected(_on_skill_inspect_requested):
		skill_bar.skill_inspect_requested.connect(_on_skill_inspect_requested)
	clear_unit_inspection()
	_sync_event_visuals()

	if arena_viewport_slot != null:
		arena_viewport_slot.resized.connect(_emit_arena_slot_resized)
		call_deferred("_emit_arena_slot_resized")

func _ensure_trail_map_widget() -> void:
	if trail_map_widget == null:
		var middle_row := get_node_or_null("RootMargin/OuterVBox/MiddleRow") as HBoxContainer
		if middle_row != null and trail_map_scene != null:
			trail_map_widget = trail_map_scene.instantiate() as TrailMapWidget
			if trail_map_widget != null:
				trail_map_widget.name = "TrailMapWidget"
				middle_row.add_child(trail_map_widget)
	if trail_map_widget != null:
		trail_map_widget.custom_minimum_size.x = maxf(trail_map_widget.custom_minimum_size.x, TRAIL_RAIL_WIDTH)
		trail_map_widget.size_flags_horizontal = Control.SIZE_SHRINK_END
		trail_map_widget.set_phase(_base_phase_text if _base_phase_text != "" else "Prep")

func set_trail_state(state: Dictionary) -> void:
	if trail_map_widget != null:
		trail_map_widget.update_from_trail_state(state)

## Locks Cook/Tower/Reset/Skills during the post-wave freeze while keeping StartWaveButton usable as "Continue".
func set_post_wave_lock(locked: bool) -> void:
	_post_wave_locked = locked
	for btn in [cook_button, feed_button, tower_button, reset_button]:
		if btn != null and is_instance_valid(btn):
			btn.disabled = locked
	var bar := skill_bar if skill_bar != null else bottom_skills_bar
	if bar != null and bar.has_method("set_skills_enabled"):
		bar.call("set_skills_enabled", not locked)
	_sync_start_wave_button()

## Creates unit-style health/resource/shield bars for hero and inspection cards.
func _ensure_duplicate_health_bars() -> void:
	var scene := load("res://ui/health_bar.tscn") as PackedScene
	if scene == null:
		return
	if hero_health_bar == null:
		hero_health_bar = scene.instantiate() as HealthBar
		if hero_health_bar != null:
			hero_health_bar.name = "HeroDuplicateHealthBar"
			hero_health_bar.hide_when_full = false
			hp_bar_wrap.add_child(hero_health_bar)
			hero_health_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			hp_bar_wrap.visible = true
			hp_bar.visible = false
			hp_bar_wrap.visible = true
			mana_bar.visible = false
			mana_bar_wrap.visible = false

	if inspect_health_bar == null:
		inspect_health_bar = scene.instantiate() as HealthBar
		if inspect_health_bar != null:
			inspect_health_bar.name = "InspectDuplicateHealthBar"
			inspect_health_bar.hide_when_full = false
			inspect_hp_bar_wrap.add_child(inspect_health_bar)
			inspect_health_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## Binds the HUD to [param hero] and connects HP, resource, death, and exit signals.
func bind_hero(hero: Hero) -> void:
	if hero == null or not is_instance_valid(hero):
		unbind_hero()
		_hero_downed = false
		_sync_hero_visuals()
		return

	if _bound_hero == hero:
		_sync_hero_from_bound()
		return

	unbind_hero()
	_bound_hero = hero

	if not _bound_hero.hp_changed.is_connected(_on_hero_hp_changed):
		_bound_hero.hp_changed.connect(_on_hero_hp_changed)
	if not _bound_hero.resource_changed.is_connected(_on_hero_resource_changed):
		_bound_hero.resource_changed.connect(_on_hero_resource_changed)
	if not _bound_hero.shield_changed.is_connected(_on_hero_shield_changed):
		_bound_hero.shield_changed.connect(_on_hero_shield_changed)
	if not _bound_hero.hero_died.is_connected(_on_hero_died):
		_bound_hero.hero_died.connect(_on_hero_died)
	if not _bound_hero.tree_exiting.is_connected(_on_bound_hero_exiting):
		_bound_hero.tree_exiting.connect(_on_bound_hero_exiting)

	_sync_hero_from_bound()

## Disconnects all signals from the currently bound [Hero] and clears the reference.
func unbind_hero() -> void:
	if _bound_hero != null and is_instance_valid(_bound_hero):
		if _bound_hero.hp_changed.is_connected(_on_hero_hp_changed):
			_bound_hero.hp_changed.disconnect(_on_hero_hp_changed)
		if _bound_hero.resource_changed.is_connected(_on_hero_resource_changed):
			_bound_hero.resource_changed.disconnect(_on_hero_resource_changed)
		if _bound_hero.shield_changed.is_connected(_on_hero_shield_changed):
			_bound_hero.shield_changed.disconnect(_on_hero_shield_changed)
		if _bound_hero.hero_died.is_connected(_on_hero_died):
			_bound_hero.hero_died.disconnect(_on_hero_died)
		if _bound_hero.tree_exiting.is_connected(_on_bound_hero_exiting):
			_bound_hero.tree_exiting.disconnect(_on_bound_hero_exiting)
	_bound_hero = null

## Unbinds the hero and resets downed visuals when the bound hero exits the tree.
func _on_bound_hero_exiting() -> void:
	unbind_hero()
	_hero_downed = false
	_sync_hero_visuals()

## Synchronizes hero name, HP, resource label, and downed state from the bound [Hero].
func _sync_hero_from_bound() -> void:
	if _bound_hero == null or not is_instance_valid(_bound_hero):
		return

	var hero_title := _resolve_hero_display_name(_bound_hero)
	var max_hp_val := float(_bound_hero.stats.max_hp) if _bound_hero.stats != null else _bound_hero.hp
	var max_res_val := _bound_hero.stats.max_resource if _bound_hero.stats != null else 0.0
	var res_label := _bound_hero.stats.unit_resource_name if _bound_hero.stats != null else ""

	if res_label.strip_edges() != "":
		_resource_name = res_label.strip_edges()

	_hero_downed = _bound_hero.is_downed

	set_hero_status(hero_title, 1, _bound_hero.hp, max_hp_val, _bound_hero.unit_resource, max_res_val, null)
	_on_hero_resource_changed(_bound_hero.unit_resource, max_res_val, _resource_name)

## Resolves a human-readable display name for [param hero].
func _resolve_hero_display_name(hero: Hero) -> String:
	if hero == null or not is_instance_valid(hero):
		return "Hero"
	var direct := hero.unit_name.strip_edges()
	if direct != "":
		return direct
	if hero.stats != null:
		var stat_name := hero.stats.resource_name.strip_edges()
		if stat_name != "":
			return stat_name
	return String(hero.name)

## Binds the HUD to [param run_state] and syncs initial wave/phase/freeze state.
func bind_run_state(run_state: RunState) -> void:
	if _bound_run_state == run_state:
		return
	unbind_run_state()
	_bound_run_state = run_state
	if _bound_run_state == null:
		_on_run_phase_changed("Prep", 1, false)
		return

	if _bound_run_state.has_signal(&"phase_changed") and not _bound_run_state.is_connected(&"phase_changed", _on_run_phase_changed):
		_bound_run_state.connect(&"phase_changed", _on_run_phase_changed)

	var current_phase := str(_bound_run_state.get("phase")) if ("phase" in _bound_run_state) else "Prep"
	var current_wave := int(_bound_run_state.get("wave")) if ("wave" in _bound_run_state) else 1
	var is_frozen := bool(_bound_run_state.get("is_event_frozen")) if ("is_event_frozen" in _bound_run_state) else (current_phase == "Event")
	_on_run_phase_changed(current_phase, current_wave, is_frozen)

## Disconnects from the currently bound [RunState] and clears the reference.
func unbind_run_state() -> void:
	if _bound_run_state != null and is_instance_valid(_bound_run_state):
		if _bound_run_state.has_signal(&"phase_changed") and _bound_run_state.is_connected(&"phase_changed", _on_run_phase_changed):
			_bound_run_state.disconnect(&"phase_changed", _on_run_phase_changed)
	_bound_run_state = null

## Returns names of missing critical HUD nodes for startup diagnostics.
func get_missing_critical_nodes() -> PackedStringArray:
	var missing := PackedStringArray()
	if arena_viewport_slot == null:
		missing.append("arena_viewport_slot")
	if skill_bar == null and bottom_skills_bar == null:
		missing.append("skill_bar")
	return missing

## Returns the global screen rectangle of [member arena_viewport_slot], or the last cached rect.
func get_arena_slot_rect() -> Rect2:
	if arena_viewport_slot != null:
		return arena_viewport_slot.get_global_rect()
	return _last_slot_rect

## Updates [param slot_index]'s label and enabled state, respecting event freezes, post-wave lock, and downed state.
func set_skill_slot(slot_index: int, label_text: String, enabled: bool = true) -> void:
	var effective_enabled := enabled and not _event_active and not _post_wave_locked and not _hero_downed
	var bar := skill_bar if skill_bar != null else bottom_skills_bar
	if bar != null and bar.has_method("set_slot_label"):
		bar.call("set_slot_label", slot_index, label_text, effective_enabled)
		return
	if slot_index >= 0 and slot_index < skill_buttons.size():
		var btn := skill_buttons[slot_index]
		if is_instance_valid(btn):
			btn.text = label_text
			btn.disabled = not effective_enabled

## Sets the base enabled state and label for [member start_wave_button].
func set_start_wave_enabled(enabled: bool, label: String = "Start Wave") -> void:
	_base_start_wave_enabled = enabled
	_base_start_wave_label = label
	_sync_start_wave_button()

func consume_next_wave_type_override() -> int:
	if next_wave_type_option == null or next_wave_type_option.selected < 0:
		return -1
	var wave_type := next_wave_type_option.get_item_id(next_wave_type_option.selected)
	next_wave_type_option.select(0)
	return wave_type

func show_arena_announcement(message: String, hold_seconds: float = 0.45) -> Tween:
	if _announcement_layer == null or not is_instance_valid(_announcement_layer):
		_announcement_layer = CanvasLayer.new()
		_announcement_layer.name = "ArenaAnnouncementLayer"
		_announcement_layer.layer = 60
		add_child(_announcement_layer)
		_announcement_root = Control.new()
		_announcement_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_announcement_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_announcement_layer.add_child(_announcement_root)

	var popup := PanelContainer.new()
	popup.name = "ArenaAnnouncement"
	popup.custom_minimum_size = Vector2(560.0, 116.0)
	popup.z_index = 10
	popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var arena_rect := arena_viewport_slot.get_global_rect() if arena_viewport_slot != null else get_viewport_rect()
	popup.position = arena_rect.get_center() - popup.custom_minimum_size * 0.5
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.015, 0.075, 0.095, 0.96)
	panel_style.border_color = Color(0.08, 0.88, 0.78, 1.0)
	panel_style.set_border_width_all(3)
	panel_style.set_corner_radius_all(12)
	panel_style.content_margin_left = 28.0
	panel_style.content_margin_top = 18.0
	panel_style.content_margin_right = 28.0
	panel_style.content_margin_bottom = 18.0
	popup.add_theme_stylebox_override("panel", panel_style)
	var label := Label.new()
	label.text = message.to_upper()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 34)
	label.add_theme_color_override("font_color", Color(0.9, 1.0, 0.96))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popup.add_child(label)
	_announcement_root.add_child(popup)
	popup.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var tween := create_tween().bind_node(popup)
	tween.tween_property(popup, "modulate", Color.WHITE, 0.12)
	tween.tween_interval(maxf(0.0, hold_seconds))
	tween.tween_property(popup, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.2)
	tween.tween_callback(popup.queue_free)
	return tween

func show_wave_start_popup(wave_number: int) -> Tween:
	return show_arena_announcement("Wave %d Start" % wave_number)

## Updates the wave counter and base phase label text.
func set_wave_phase(wave: int, phase_text: String) -> void:
	_base_phase_text = phase_text
	if wave_label != null:
		wave_label.text = "Wave %d" % maxi(1, wave)
		wave_label.visible = true
	if trail_map_widget != null:
		trail_map_widget.set_phase(phase_text)
	_refresh_phase_label()

## Updates hero card labels, HP/resource bars, optional portrait, and downed visuals.
func set_hero_status(
	hero_name: String,
	level: int,
	hp: float,
	max_hp: float,
	mp: float,
	max_mp: float,
	portrait: Texture2D
) -> void:
	if hero_name_label != null:
		hero_name_label.text = hero_name
	if hero_level_label != null:
		hero_level_label.text = "Lv %d" % level

	_set_bar_visible(hp_bar, hp_bar_wrap, true)
	_apply_bar_value(hp_bar, hp, max_hp, "HP")
	if hero_health_bar != null:
		hero_health_bar.setup(roundi(hp), roundi(max_hp))
		hero_health_bar.add_hud_value_labels("HP", "Water")
	hp_bar.visible = false
	_sync_hero_shield()

	var show_res := max_mp > 0.0
	mana_bar.visible = false
	mana_bar_wrap.visible = false
	if hero_health_bar != null:
		hero_health_bar.set_resource(mp, max_mp)

	if hero_portrait_rect != null and portrait != null:
		hero_portrait_rect.texture = portrait

	if _bound_hero != null and is_instance_valid(_bound_hero):
		_hero_downed = _bound_hero.is_downed
	_sync_hero_visuals()

func set_hero_portrait(portrait: Texture2D) -> void:
	if portrait != null and hero_portrait_rect != null:
		hero_portrait_rect.texture = portrait

## Resets the inspection card to its empty state and hides inspection bars.
func clear_unit_inspection() -> void:
	if unit_inspector_panel != null:
		unit_inspector_panel.clear_unit()
	if inspect_name_label != null:
		inspect_name_label.text = "No Target"
	if inspect_meta_label != null:
		inspect_meta_label.text = ""
	if inspect_stats_label != null:
		inspect_stats_label.text = "Right-click a unit"
	if inspect_portrait_rect != null:
		inspect_portrait_rect.texture = null

	_set_bar_visible(inspect_hp_bar, inspect_hp_bar_wrap, false)
	_set_bar_visible(inspect_res_bar, inspect_res_bar_wrap, false)
	if inspect_health_bar != null:
		inspect_health_bar.visible = false
	if inspect_hp_bar != null:
		inspect_hp_bar.visible = false
	if inspect_res_bar != null:
		inspect_res_bar.visible = false

## Populates the inspection card with [param unit_name], [param meta], stripped [param stats], and [param portrait].
func show_unit_inspection(unit_name: String, meta: String, stats: String, portrait: Texture2D) -> void:
	if inspect_name_label != null:
		inspect_name_label.text = unit_name
	if inspect_meta_label != null:
		inspect_meta_label.text = meta
	if inspect_stats_label != null:
		inspect_stats_label.text = _strip_bar_lines(stats)
	if inspect_portrait_rect != null:
		inspect_portrait_rect.texture = portrait

	_set_bar_visible(inspect_hp_bar, inspect_hp_bar_wrap, false)
	_set_bar_visible(inspect_res_bar, inspect_res_bar_wrap, false)
	if inspect_health_bar != null:
		inspect_health_bar.visible = false

## Updates the persistent detailed inspector. The legacy top-bar card remains
## populated for compatibility but is hidden in favor of this panel.
func show_unit_inspection_panel(unit_data: Dictionary) -> void:
	_ensure_unit_inspector_panel()
	if unit_inspector_panel != null:
		unit_inspector_panel.show_unit(unit_data)
	var old_card := get_node_or_null("RootMargin/OuterVBox/TopBar/InspectCard") as Control
	if old_card != null:
		old_card.visible = false

## Reuses the persistent inspector for right-clicked hero skill details.
func show_skill_inspection(skill: SkillData, is_passive: bool) -> void:
	if skill == null:
		return
	var type_text := "Magic" if skill.damage_type == UnitStats.DamageType.MAGIC else ("True" if skill.damage_type == UnitStats.DamageType.TRUE else "Physical")
	var cost_text := skill_bar.get_skill_cost_display(skill) if skill_bar != null and skill_bar.has_method("get_skill_cost_display") else ("All current" if skill.consumes_all_resource else "%.0f" % skill.resource_cost)
	var entries: Array[Dictionary] = [
		{"icon": "TYPE", "value": "Passive" if is_passive else "Active", "label": "Skill Type", "tooltip": "Passive skills toggle during setup. Active skills are cast during combat."},
	]
	if not is_passive:
		entries.append({"icon": "COST", "value": cost_text, "label": "Resource Cost", "tooltip": "Current resource cost when casting this skill."})
		var cooldown := skill.cooldown
		if skill_bar != null and skill_bar.has_method("get_effective_skill_cooldown"):
			cooldown = float(skill_bar.call("get_effective_skill_cooldown", skill))
		entries.append({"icon": "CD", "value": "%.1fs" % cooldown, "label": "Cooldown", "tooltip": "Time before this skill can be cast again."})
		entries.append({"icon": "DMG", "value": "%d %s" % [skill.damage, type_text], "label": "Base Damage", "tooltip": "Base damage and its mitigation type."})
		entries.append({"icon": "RNG", "value": "%d cells" % skill.range_cells, "label": "Cast Range", "tooltip": "Maximum targeting reach in board cells."})
		entries.append({"icon": "AREA", "value": "%d" % skill.aoe_radius_cells, "label": "Area Radius", "tooltip": "Affected tiles around the target cell."})
	else:
		entries.append({"icon": "REGEN", "value": "%.1f/s" % skill.passive_regen_per_sec, "label": "Passive Regeneration", "tooltip": "Health regeneration while this passive is active."})
		entries.append({"icon": "DMG", "value": "x%.2f" % skill.passive_damage_mult, "label": "Damage Multiplier", "tooltip": "Multiplier applied to outgoing damage while active."})
	var status_entries: Array[Dictionary] = [{"label": "Hero Skill", "tooltip": "Part of the hero's current kit.", "color": Color(0.31, 0.62, 0.85, 1.0)}]
	if skill_bar != null and skill_bar.has_method("get_applied_upgrade_for_skill"):
		var upgrade := skill_bar.call("get_applied_upgrade_for_skill", skill) as DishData
		if upgrade != null:
			var upgrade_skill_id := skill.skill_id if skill.skill_id != &"" else skill.behavior_id
			var effect_text := upgrade.get_upgrade_effect_description(upgrade_skill_id)
			var upgrade_count := int(skill_bar.call("get_applied_upgrade_count_for_skill", skill)) if skill_bar.has_method("get_applied_upgrade_count_for_skill") else 1
			var upgrade_tooltip := "%s (x%d)\n%s" % [upgrade.display_name, maxi(1, upgrade_count), effect_text]
			if skill_bar.has_method("get_bounce_upgrade_summary_for_skill"):
				var bounce_summary := String(skill_bar.call("get_bounce_upgrade_summary_for_skill", skill))
				if bounce_summary != "":
					upgrade_tooltip += "\n" + bounce_summary
			status_entries.append({"label": "", "icon": upgrade.icon, "icon_size": Vector2(40.0, 40.0), "count_overlay": "x%d" % maxi(1, upgrade_count), "tooltip": upgrade_tooltip, "color": Color(0.35, 0.62, 0.78, 1.0)})
	var data := {
		"name": skill.display_name if skill.display_name != "" else "Skill",
		"meta": "Passive Skill" if is_passive else "Active Skill",
		"portrait": skill.icon,
		"stat_entries": entries,
		"status_entries": status_entries,
		"details": skill.description if skill.description != "" else "No description.",
	}
	_ensure_unit_inspector_panel()
	unit_inspector_panel.show_unit(data)

func _on_skill_inspect_requested(skill: SkillData, is_passive: bool) -> void:
	show_skill_inspection(skill, is_passive)

func _ensure_unit_inspector_panel() -> void:
	if unit_inspector_panel != null and is_instance_valid(unit_inspector_panel):
		return
	unit_inspector_panel = UnitInspectorPanel.new()
	unit_inspector_panel.name = "UnitInspectorPanel"
	unit_inspector_panel.visible = false
	add_child(unit_inspector_panel)

## Displays HP and optional secondary-resource bars on the inspection card.
func show_unit_inspection_bars(
	hp: float,
	max_hp: float,
	resource: float = 0.0,
	max_resource: float = 0.0,
	resource_name: String = "Resource",
	shield: float = 0.0,
	resource_color: Color = Color(0.05, 0.35, 0.95, 0.95)
) -> void:
	var has_hp := max_hp > 0.0
	inspect_hp_bar.visible = false
	inspect_hp_bar_wrap.visible = has_hp
	if has_hp:
		_apply_bar_value(inspect_hp_bar, hp, max_hp, "HP")
	if inspect_health_bar != null:
		inspect_health_bar.visible = has_hp
		if has_hp:
			inspect_health_bar.setup(roundi(hp), roundi(max_hp))
			inspect_health_bar.add_hud_value_labels("HP", resource_name)
		inspect_health_bar.set_shield(shield)
		inspect_health_bar.set_resource(resource, max_resource)
		inspect_health_bar.set_resource_color(resource_color)

	var has_res := max_resource > 0.0
	inspect_res_bar.visible = false
	inspect_res_bar_wrap.visible = false
	if has_res:
		var res_label := resource_name.strip_edges()
		if res_label == "":
			res_label = "Resource"
		_apply_bar_value(inspect_res_bar, resource, max_resource, res_label)

## Removes redundant HP/resource lines from [param text] before displaying in the inspection card.
func _strip_bar_lines(text: String) -> String:
	var kept := PackedStringArray()
	for line in text.split("\n"):
		var trimmed := line.strip_edges()
		if trimmed.begins_with("HP:") or trimmed.begins_with(_resource_name + ":") or trimmed.begins_with("Water:") or trimmed.begins_with("MP:"):
			continue
		kept.append(line)
	return "\n".join(kept).strip_edges()

## Updates the hero HP bar and visuals when the bound hero's HP changes.
func _on_hero_hp_changed(current: float, max_hp: float) -> void:
	_apply_bar_value(hp_bar, current, max_hp, "HP")
	if hero_health_bar != null:
		hero_health_bar.setup(roundi(current), roundi(max_hp))
	_sync_hero_shield()
	if _bound_hero != null and is_instance_valid(_bound_hero):
		_hero_downed = _bound_hero.is_downed
	_sync_hero_visuals()

## Updates the thin grey shield overlay in the hero top-bar HP card.
func _on_hero_shield_changed(_amount: float) -> void:
	_sync_hero_shield()

func _sync_hero_shield() -> void:
	if hero_shield_bar == null:
		return
	var shield_amount := 0.0
	var max_shield := 1.0
	if _bound_hero != null and is_instance_valid(_bound_hero):
		shield_amount = maxf(0.0, float(_bound_hero.osmosis_shield))
		if _bound_hero.stats != null:
			max_shield = maxf(float(_bound_hero.stats.max_hp), 1.0)
	hero_shield_bar.max_value = max_shield
	hero_shield_bar.value = minf(shield_amount, max_shield)
	hero_shield_bar.visible = false
	if hero_health_bar != null:
		hero_health_bar.set_shield(shield_amount)

## Updates the hero resource label and bar when the bound hero's resource changes.
func _on_hero_resource_changed(current: float, max_val: float, res_name: String) -> void:
	var trimmed := res_name.strip_edges()
	if trimmed != "":
		_resource_name = trimmed
	elif _bound_hero != null and is_instance_valid(_bound_hero) and _bound_hero.stats != null:
		var stat_name := _bound_hero.stats.unit_resource_name.strip_edges()
		if stat_name != "":
			_resource_name = stat_name

	var show_res := max_val > 0.0
	mana_bar.visible = false
	mana_bar_wrap.visible = false
	if hero_health_bar != null:
		hero_health_bar.set_resource(current, max_val)
		var hero_color := _bound_hero.resource_bar_color if (_bound_hero != null and "resource_bar_color" in _bound_hero) else Color(0.05, 0.35, 0.95, 0.95)
		hero_health_bar.set_resource_color(hero_color)

## Marks the hero as downed and refreshes hero visuals.
func _on_hero_died() -> void:
	_hero_downed = true
	_sync_hero_visuals()

## Updates freeze state, wave/phase labels, and button states when [RunState.phase_changed] fires.
func _on_run_phase_changed(phase_name: String, wave_num: int, is_frozen: bool) -> void:
	_event_active = is_frozen
	set_wave_phase(wave_num, phase_name)
	_sync_event_visuals()
	_sync_start_wave_button()

## Configures sizing and outlined overlay labels for all HP and resource bars.
func _configure_bar_overlays() -> void:
	_setup_single_bar_overlay(hp_bar_wrap, hp_bar, hp_bar_label, 20.0)
	_setup_single_bar_overlay(mana_bar_wrap, mana_bar, mana_bar_label, 16.0)

	_setup_single_bar_overlay(inspect_hp_bar_wrap, inspect_hp_bar, inspect_hp_bar_label, 18.0)
	_setup_single_bar_overlay(inspect_res_bar_wrap, inspect_res_bar, inspect_res_bar_label, 14.0)

## Applies minimum height, anchor presets, mouse filtering, and outline styling to a bar/label pair.
func _setup_single_bar_overlay(wrap_control: Control, bar: Range, label: Label, min_height: float) -> void:
	if wrap_control != null:
		wrap_control.custom_minimum_size.y = maxf(wrap_control.custom_minimum_size.y, min_height)
		wrap_control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if wrap_control.size_flags_vertical == 0:
			wrap_control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if bar != null:
		bar.custom_minimum_size.y = maxf(bar.custom_minimum_size.y, min_height)
		if bar is ProgressBar:
			(bar as ProgressBar).show_percentage = false
		if bar is Control and wrap_control != null:
			(bar as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			(bar as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	if label != null:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
		label.add_theme_constant_override(&"outline_size", 2)
		if wrap_control != null:
			label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## Sets visibility on both [param bar] and [param wrap_control].
func _set_bar_visible(bar: Range, wrap_control: Control, visible_state: bool) -> void:
	if wrap_control != null:
		wrap_control.visible = visible_state
	if bar != null:
		bar.visible = visible_state

## Returns the overlay [Label] paired with [param bar], or `null`.
func _get_bar_label(bar: Range) -> Label:
	if bar == hp_bar:
		return hp_bar_label
	if bar == mana_bar:
		return mana_bar_label
	if bar == inspect_hp_bar:
		return inspect_hp_bar_label
	if bar == inspect_res_bar:
		return inspect_res_bar_label
	return null

## Clamps and applies [param current]/[param max_val] to [param bar], updating tooltip and overlay text.
func _apply_bar_value(bar: Range, current: float, max_val: float, label_prefix: String) -> void:
	if bar == null:
		return
	var safe_max := maxf(1.0, max_val)
	bar.max_value = safe_max
	bar.value = clampf(current, 0.0, safe_max)

	var prefix := label_prefix.strip_edges()
	if prefix == "":
		prefix = _resource_name if (bar == mana_bar or bar == inspect_res_bar) else "HP"

	var formatted := "%s: %d / %d" % [prefix, roundi(current), roundi(max_val)]
	bar.tooltip_text = formatted
	TooltipHoverFeedback.attach(bar)

	var overlay := _get_bar_label(bar)
	if overlay != null:
		overlay.text = formatted

## Updates [member start_wave_button] disabled state and label for post-wave locks and event freezes.
func _sync_start_wave_button() -> void:
	if start_wave_button == null:
		return
	if _post_wave_locked:
		start_wave_button.disabled = false
		if start_wave_button is Button:
			(start_wave_button as Button).text = _base_start_wave_label
		return
	start_wave_button.disabled = (not _base_start_wave_enabled) or _event_active
	if start_wave_button is Button:
		(start_wave_button as Button).text = "Event Active" if _event_active else _base_start_wave_label

## Refreshes [member phase_label] text and visibility with the frozen indicator if active.
func _refresh_phase_label() -> void:
	if phase_label == null:
		return
	var text := _base_phase_text.strip_edges()
	if _event_active:
		phase_label.text = "%s · FROZEN" % (text if text != "" else "Event")
	else:
		phase_label.text = text
	phase_label.visible = text != ""

## Syncs [member event_badge] visibility and HP bar tinting for freeze/downed states.
func _sync_event_visuals() -> void:
	if event_badge != null:
		event_badge.visible = _event_active
	var target_hp_node: Control = hp_bar_wrap if hp_bar_wrap != null else (hp_bar as Control)
	if target_hp_node != null:
		if _event_active:
			target_hp_node.modulate = Color(0.75, 0.9, 1.0, 1.0)
		elif _hero_downed:
			target_hp_node.modulate = Color(0.65, 0.65, 0.65, 0.85)
		else:
			target_hp_node.modulate = Color.WHITE

## Updates hero portrait modulation and downed revive-wave badge text.
func _sync_hero_visuals() -> void:
	_sync_event_visuals()
	if hero_portrait_rect != null:
		hero_portrait_rect.modulate = Color(0.55, 0.55, 0.55, 0.75) if _hero_downed else Color.WHITE
	if hero_level_label != null and _bound_hero != null and is_instance_valid(_bound_hero) and _hero_downed:
		var waves_left := _bound_hero.revive_waves_remaining
		if waves_left > 0:
			hero_level_label.text = "DOWN (%dw)" % waves_left

## Collects standard Q/W/E/R and 1/2/3/4 skill buttons from the active skill bar.
func _collect_skill_buttons() -> void:
	skill_buttons.clear()
	var bar := skill_bar if skill_bar != null else bottom_skills_bar
	if bar == null:
		return
	for name_str in ["SkillQ", "SkillW", "SkillE", "SkillR", "Skill1", "Skill2", "Skill3", "Skill4"]:
		var node := bar.find_child(name_str, false, false)
		if node is Button:
			skill_buttons.append(node as Button)

## Returns the first matching [BaseButton] across [param paths], or `null`.
func _find_button(paths: Array[String]) -> BaseButton:
	for p in paths:
		var node := get_node_or_null(p)
		if node is BaseButton:
			return node as BaseButton
	return null

## Returns the first matching [Range] across [param paths], or `null`.
func _find_range(paths: Array[String]) -> Range:
	for p in paths:
		var node := get_node_or_null(p)
		if node is Range:
			return node as Range
	return null

## Returns the first matching [Label] across [param paths], or `null`.
func _find_label(paths: Array[String]) -> Label:
	for p in paths:
		var node := get_node_or_null(p)
		if node is Label:
			return node as Label
	return null

## Connects [param cb] to [param btn]'s `pressed` signal if not already connected.
func _connect_button(btn: BaseButton, cb: Callable) -> void:
	if btn == null:
		return
	if not btn.pressed.is_connected(cb):
		btn.pressed.connect(cb)

## Emits [signal arena_slot_resized] when [member arena_viewport_slot]'s global rect changes.
func _emit_arena_slot_resized() -> void:
	if arena_viewport_slot == null:
		return
	var rect := arena_viewport_slot.get_global_rect()
	if rect != _last_slot_rect:
		_last_slot_rect = rect
		arena_slot_resized.emit(rect)
