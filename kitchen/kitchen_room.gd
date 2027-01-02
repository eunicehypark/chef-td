extends Node2D

signal arena_door_entered

const GRID_COLS := 9
const GRID_ROWS := 5
const CELL_SIZE := Vector2(96, 96)
const TALAX_SPRITE_FRAMES: SpriteFrames = preload("res://combat/units/heroes/talax/talax_sprite_frames.tres")
const PURE_WATER: IngredientData = preload("res://cooking/ingredients/common/pure_water.tres")

var _player: CharacterBody2D
var _hint: Label
var _wave_status_label: Label
var _room_rect: Rect2
var _door_position := Vector2.ZERO
var _door_cell_rect := Rect2()
var _door_triggered := false
var _station_rect := Rect2()
var _station_position := Vector2.ZERO
var _cauldron_rect := Rect2()
var _cauldron_position := Vector2.ZERO
var _station_window: CanvasLayer
var _minigame_controller: KitchenMinigameController
var _hovered_station: StringName = &""
var _context_layer: CanvasLayer
var _upgrade_layer: CanvasLayer
var _purifier_upgrade_button: Button
var _purifier_upgrade_details: Label
var _purifier_batch_upgrade_button: Button
var _purifier_batch_upgrade_details: Label
var _twice_purified_unlock_button: Button
var _twice_purified_unlock_details: Label

func _ready() -> void:
	var viewport_size := get_viewport_rect().size
	var room_size := Vector2(GRID_COLS, GRID_ROWS) * CELL_SIZE
	_room_rect = Rect2((viewport_size - room_size) * 0.5, room_size)
	_door_position = Vector2(_room_rect.end.x + CELL_SIZE.x * 0.5, _room_rect.get_center().y)
	_door_cell_rect = Rect2(_room_rect.end.x, _door_position.y - CELL_SIZE.y * 0.5, CELL_SIZE.x, CELL_SIZE.y)
	_station_rect = Rect2(_room_rect.position + Vector2((GRID_COLS - 2) * CELL_SIZE.x, 0), CELL_SIZE * 2.0)
	_station_position = _station_rect.get_center()
	_cauldron_rect = Rect2(_room_rect.position + Vector2((GRID_COLS - 2) * CELL_SIZE.x, (GRID_ROWS - 2) * CELL_SIZE.y), CELL_SIZE * 2.0)
	_cauldron_position = _cauldron_rect.get_center()
	_minigame_controller = KitchenMinigameController.new()
	_minigame_controller.name = "KitchenMinigameController"
	add_child(_minigame_controller)
	queue_redraw()
	_create_player()
	_create_hud()

func _draw() -> void:
	for y in range(GRID_ROWS):
		for x in range(GRID_COLS):
			var rect := Rect2(_room_rect.position + Vector2(x, y) * CELL_SIZE, CELL_SIZE)
			var fill := Color("263b42") if (x + y) % 2 == 0 else Color("20343b")
			draw_rect(rect, fill, true)
			draw_rect(rect, Color("73919a", 0.52), false, 2.0)
	draw_rect(_room_rect, Color("a2c0bf"), false, 4.0)
	draw_rect(_door_cell_rect, Color("263b42"), true)
	draw_rect(_door_cell_rect, Color("73919a", 0.72), false, 2.0)
	var door_rect := Rect2(_door_position - Vector2(24, 42), Vector2(48, 84))
	draw_rect(door_rect, Color("7b4d32"), true)
	draw_rect(door_rect, Color("e4ba75"), false, 3.0)
	draw_circle(_door_position + Vector2(14, 2), 3.5, Color("f6db8d"))
	_draw_purifying_station()
	_draw_cauldron_station()
	if _hovered_station == &"purifier":
		draw_rect(_station_rect, Color(0.45, 0.85, 1.0, 0.20), true)
		draw_rect(_station_rect, Color("8fe7ff"), false, 6.0)
	elif _hovered_station == &"cauldron":
		draw_rect(_cauldron_rect, Color(0.45, 0.85, 1.0, 0.20), true)
		draw_rect(_cauldron_rect, Color("8fe7ff"), false, 6.0)

func _draw_purifying_station() -> void:
	draw_rect(_station_rect, Color("27343b"), true)
	draw_rect(_station_rect, Color("a8bbc3"), false, 4.0)
	var center := _station_position + Vector2(0, 10)
	var metal := Color("b8c5ca")
	draw_rect(Rect2(center + Vector2(-25, -56), Vector2(50, 35)), Color(0.65, 0.82, 0.9, 0.72), true)
	draw_arc(center + Vector2(0, 8), 48.0, PI, TAU, 32, metal, 7.0, true)
	draw_line(center + Vector2(-64, 8), center + Vector2(64, 8), metal, 7.0, true)
	draw_line(center + Vector2(-38, 55), center + Vector2(-20, 76), metal, 7.0, true)
	draw_line(center + Vector2(38, 55), center + Vector2(20, 76), metal, 7.0, true)
	draw_line(center + Vector2(-50, 76), center + Vector2(50, 76), metal, 8.0, true)

func _draw_cauldron_station() -> void:
	draw_rect(_cauldron_rect, Color("27343b"), true)
	draw_rect(_cauldron_rect, Color("a8bbc3"), false, 4.0)
	var center := _cauldron_position + Vector2(0, 4)
	var metal := Color("c2cbd0")
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(-55, -34), center + Vector2(55, -34),
		center + Vector2(48, 45), center + Vector2(28, 62),
		center + Vector2(-28, 62), center + Vector2(-48, 45)
	]), Color("30383f"))
	draw_rect(Rect2(center + Vector2(-44, -18), Vector2(88, 18)), Color("078bc4"), true)
	draw_arc(center + Vector2(0, -34), 56.0, PI, TAU, 36, metal, 7.0, true)
	draw_line(center + Vector2(-64, -32), center + Vector2(64, -32), metal, 8.0, true)
	draw_line(center + Vector2(-43, 52), center + Vector2(-54, 70), metal, 7.0, true)
	draw_line(center + Vector2(43, 52), center + Vector2(54, 70), metal, 7.0, true)
	draw_line(center + Vector2(-58, 70), center + Vector2(58, 70), metal, 8.0, true)

func _create_player() -> void:
	_player = CharacterBody2D.new()
	_player.name = "Player"
	_player.position = Vector2(_room_rect.end.x - 48.0, _door_position.y)
	_player.motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_player.set_script(preload("res://kitchen/kitchen_player.gd"))
	_player.set("room_rect", _room_rect)
	_player.set("station_block_rect", _station_rect)
	_player.set("station_block_rects", [_station_rect, _cauldron_rect])
	add_child(_player)

	var visual := AnimatedSprite2D.new()
	visual.name = "TalaxVisual"
	visual.sprite_frames = TALAX_SPRITE_FRAMES
	visual.animation = &"default"
	visual.play()
	_player.add_child(visual)

	var collision := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 22.0
	collision.shape = shape
	_player.add_child(collision)
	_player.set_physics_process(false)

func _create_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(24, 20)
	layer.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 5)
	margin.add_child(stack)
	var title := Label.new()
	title.text = "KITCHEN MODE"
	title.add_theme_font_size_override("font_size", 18)
	stack.add_child(title)
	_wave_status_label = Label.new()
	_wave_status_label.text = "FIRST WAVE IN 120S"
	_wave_status_label.add_theme_font_size_override("font_size", 20)
	stack.add_child(_wave_status_label)
	_hint = Label.new()
	_hint.text = "Right-click a station · C: switch between kitchen and combat"
	stack.add_child(_hint)

func place_player_at_door() -> void:
	if _player != null:
		_player.position = Vector2(_room_rect.end.x - 48.0, _door_position.y)
	_door_triggered = false

func _process(_delta: float) -> void:
	var main_game: Node = get_meta("main_game", null) as Node
	if _wave_status_label != null and main_game != null and main_game.has_method("get_kitchen_wave_status"):
		_wave_status_label.text = str(main_game.call("get_kitchen_wave_status"))
	if _hint == null or _station_window != null or _context_layer != null or _upgrade_layer != null:
		return
	var mouse_pos := get_global_mouse_position()
	var hovered: StringName = &""
	if _station_rect.has_point(mouse_pos):
		hovered = &"purifier"
	elif _cauldron_rect.has_point(mouse_pos):
		hovered = &"cauldron"
	if hovered != _hovered_station:
		_hovered_station = hovered
		queue_redraw()
	_hint.text = "Right-click %s to use or upgrade · C: switch to combat" % ("a station" if hovered == &"" else ("Purifying Station" if hovered == &"purifier" else "Cauldron"))

func _unhandled_input(event: InputEvent) -> void:
	if _station_window != null:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		var mouse_pos := get_global_mouse_position()
		if _station_rect.has_point(mouse_pos):
			_open_station_context(&"purifier", event.position)
			get_viewport().set_input_as_handled()
		elif _cauldron_rect.has_point(mouse_pos):
			_open_station_context(&"cauldron", event.position)
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		_close_station_panels()
		get_viewport().set_input_as_handled()

func _open_station_context(station: StringName, screen_position: Vector2) -> void:
	_close_station_panels()
	_context_layer = CanvasLayer.new()
	_context_layer.layer = 65
	add_child(_context_layer)
	var panel := PanelContainer.new()
	panel.position = screen_position + Vector2(10, 10)
	panel.custom_minimum_size = Vector2(190, 0)
	_context_layer.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 6)
	panel.add_child(stack)
	var title := Label.new()
	title.text = "PURIFYING STATION" if station == &"purifier" else "CAULDRON"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(title)
	var use_button := Button.new()
	use_button.text = "Use"
	use_button.pressed.connect(_on_station_use_pressed.bind(station))
	stack.add_child(use_button)
	var upgrade_button := Button.new()
	upgrade_button.text = "Upgrade"
	upgrade_button.pressed.connect(_open_upgrade_panel.bind(station))
	stack.add_child(upgrade_button)

func _on_station_use_pressed(station: StringName) -> void:
	_close_station_panels()
	if station == &"purifier":
		_open_purifying_station()
	else:
		_open_cauldron_station()

func _open_upgrade_panel(station: StringName) -> void:
	if _context_layer != null and is_instance_valid(_context_layer):
		_context_layer.queue_free()
	_context_layer = null
	_upgrade_layer = CanvasLayer.new()
	_upgrade_layer.layer = 66
	add_child(_upgrade_layer)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.42)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_upgrade_layer.add_child(backdrop)
	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -360.0
	panel.offset_right = -20.0
	panel.offset_top = 20.0
	panel.offset_bottom = -20.0
	backdrop.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 14)
	panel.add_child(stack)
	var header := HBoxContainer.new()
	stack.add_child(header)
	var title := Label.new()
	title.text = "PURIFYING STATION UPGRADES" if station == &"purifier" else "CAULDRON UPGRADES"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(_close_station_panels)
	header.add_child(close)
	if station == &"purifier":
		var main_game: Node = get_meta("main_game", null) as Node
		var level := int(main_game.call("get_kitchen_purifier_level")) if main_game != null and main_game.has_method("get_kitchen_purifier_level") else 0
		var upgrade_row := HBoxContainer.new()
		upgrade_row.add_theme_constant_override("separation", 12)
		stack.add_child(upgrade_row)
		_purifier_upgrade_details = Label.new()
		_purifier_upgrade_details.text = "Bubble flow · Level %d\n+5 bubbles per second (currently %d/s)" % [level, 5 * (level + 1)]
		_purifier_upgrade_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_purifier_upgrade_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		upgrade_row.add_child(_purifier_upgrade_details)
		_purifier_upgrade_button = Button.new()
		_purifier_upgrade_button.custom_minimum_size = Vector2(92, 68)
		_purifier_upgrade_button.pressed.connect(_purchase_purifier_upgrade)
		var button_contents := VBoxContainer.new()
		button_contents.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		button_contents.alignment = BoxContainer.ALIGNMENT_CENTER
		button_contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_purifier_upgrade_button.add_child(button_contents)
		var upgrade_text := Label.new()
		upgrade_text.text = "Upgrade"
		upgrade_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		upgrade_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button_contents.add_child(upgrade_text)
		var water_icon := TextureRect.new()
		water_icon.texture = PURE_WATER.icon
		water_icon.custom_minimum_size = Vector2(28, 28)
		water_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		water_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		water_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		water_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button_contents.add_child(water_icon)
		upgrade_row.add_child(_purifier_upgrade_button)
		_refresh_purifier_upgrade_button()
		var batch_level := int(main_game.call("get_kitchen_purifier_batch_level")) if main_game != null and main_game.has_method("get_kitchen_purifier_batch_level") else 0
		var batch_row := HBoxContainer.new()
		batch_row.add_theme_constant_override("separation", 12)
		stack.add_child(batch_row)
		_purifier_batch_upgrade_details = Label.new()
		_purifier_batch_upgrade_details.text = "Vial batch · Level %d\nPurify %d vial%s per batch" % [batch_level, 1 + batch_level, "" if batch_level == 0 else "s"]
		_purifier_batch_upgrade_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_purifier_batch_upgrade_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		batch_row.add_child(_purifier_batch_upgrade_details)
		_purifier_batch_upgrade_button = Button.new()
		_purifier_batch_upgrade_button.custom_minimum_size = Vector2(92, 68)
		_purifier_batch_upgrade_button.pressed.connect(_purchase_purifier_batch_upgrade)
		var batch_button_contents := VBoxContainer.new()
		batch_button_contents.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		batch_button_contents.alignment = BoxContainer.ALIGNMENT_CENTER
		batch_button_contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_purifier_batch_upgrade_button.add_child(batch_button_contents)
		var batch_upgrade_text := Label.new()
		batch_upgrade_text.text = "Upgrade"
		batch_upgrade_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		batch_upgrade_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		batch_button_contents.add_child(batch_upgrade_text)
		var batch_water_icon := TextureRect.new()
		batch_water_icon.texture = PURE_WATER.icon
		batch_water_icon.custom_minimum_size = Vector2(28, 28)
		batch_water_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		batch_water_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		batch_water_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		batch_water_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		batch_button_contents.add_child(batch_water_icon)
		batch_row.add_child(_purifier_batch_upgrade_button)
		_refresh_purifier_batch_upgrade_button()
		var state := main_game.get("run_state") as RunState if main_game != null else null
		if state != null and state.ingredient_pouch != null and not state.ingredient_pouch.changed.is_connected(_on_upgrade_inventory_changed):
			state.ingredient_pouch.changed.connect(_on_upgrade_inventory_changed)
		_add_twice_purified_unlock_row(stack, main_game)
	else:
		var empty := Label.new()
		empty.text = "No upgrades available yet."
		stack.add_child(empty)

func _purchase_purifier_upgrade() -> void:
	var main_game: Node = get_meta("main_game", null) as Node
	if main_game != null and main_game.has_method("purchase_kitchen_purifier_upgrade") and bool(main_game.call("purchase_kitchen_purifier_upgrade")):
		var level := int(main_game.call("get_kitchen_purifier_level"))
		if _purifier_upgrade_details != null:
			_purifier_upgrade_details.text = "Bubble flow · Level %d\n+5 bubbles per second (currently %d/s)" % [level, 5 * (level + 1)]
		_refresh_purifier_upgrade_button()
		return
	if _purifier_upgrade_button != null:
		_purifier_upgrade_button.tooltip_text = "You need 1 Pure Water."

func _add_twice_purified_unlock_row(stack: VBoxContainer, main_game: Node) -> void:
	var unlocked := bool(main_game.call("is_kitchen_twice_purified_water_unlocked")) if main_game != null and main_game.has_method("is_kitchen_twice_purified_water_unlocked") else false
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	stack.add_child(row)
	_twice_purified_unlock_details = Label.new()
	_twice_purified_unlock_details.text = "Twice Purified Water\nUses 1 Pure Water + 1 empty vial; collect 100 ml per vial%s" % ("\nUnlocked" if unlocked else "\nUnlock cost: 10 Pure Water")
	_twice_purified_unlock_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_twice_purified_unlock_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_twice_purified_unlock_details)
	_twice_purified_unlock_button = Button.new()
	_twice_purified_unlock_button.custom_minimum_size = Vector2(92, 68)
	_twice_purified_unlock_button.pressed.connect(_purchase_twice_purified_unlock)
	var contents := VBoxContainer.new()
	contents.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	contents.alignment = BoxContainer.ALIGNMENT_CENTER
	contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_twice_purified_unlock_button.add_child(contents)
	var text_label := Label.new()
	text_label.text = "Unlocked" if unlocked else "Upgrade"
	text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	contents.add_child(text_label)
	var icon := TextureRect.new()
	icon.texture = PURE_WATER.icon
	icon.custom_minimum_size = Vector2(28, 28)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	contents.add_child(icon)
	row.add_child(_twice_purified_unlock_button)
	_refresh_twice_purified_unlock_button()

func _on_upgrade_inventory_changed(_counts: Dictionary) -> void:
	_refresh_purifier_upgrade_button()
	_refresh_purifier_batch_upgrade_button()
	_refresh_twice_purified_unlock_button()

func _purchase_twice_purified_unlock() -> void:
	var main_game: Node = get_meta("main_game", null) as Node
	if main_game != null and main_game.has_method("purchase_kitchen_twice_purified_water_unlock") and bool(main_game.call("purchase_kitchen_twice_purified_water_unlock")):
		if _twice_purified_unlock_details != null:
			_twice_purified_unlock_details.text = "Twice Purified Water\nUses 1 Pure Water + 1 empty vial; collect 100 ml per vial\nUnlocked"
	_refresh_twice_purified_unlock_button()

func _refresh_twice_purified_unlock_button() -> void:
	if _twice_purified_unlock_button == null or not is_instance_valid(_twice_purified_unlock_button):
		return
	var main_game: Node = get_meta("main_game", null) as Node
	var unlocked := bool(main_game.call("is_kitchen_twice_purified_water_unlocked")) if main_game != null and main_game.has_method("is_kitchen_twice_purified_water_unlocked") else false
	var state := main_game.get("run_state") as RunState if main_game != null else null
	var pure_water := state.ingredient_pouch.count_for(PURE_WATER) if state != null and state.ingredient_pouch != null else 0
	_twice_purified_unlock_button.disabled = unlocked
	_twice_purified_unlock_button.modulate = Color(0.48, 0.5, 0.54, 1.0) if pure_water < 10 and not unlocked else Color.WHITE
	_twice_purified_unlock_button.tooltip_text = "Unlocked." if unlocked else ("Costs 10 Pure Water. Owned: %d." % pure_water)

func _refresh_purifier_upgrade_button() -> void:
	if _purifier_upgrade_button == null or not is_instance_valid(_purifier_upgrade_button):
		return
	var main_game: Node = get_meta("main_game", null) as Node
	var state := main_game.get("run_state") as RunState if main_game != null else null
	var has_water := state != null and state.ingredient_pouch != null and state.ingredient_pouch.count_for(PURE_WATER) > 0
	_purifier_upgrade_button.disabled = false
	_purifier_upgrade_button.modulate = Color(0.48, 0.5, 0.54, 1.0) if not has_water else Color.WHITE
	_purifier_upgrade_button.tooltip_text = "Upgrade costs 1 Pure Water." if has_water else "You need 1 Pure Water."

func _purchase_purifier_batch_upgrade() -> void:
	var main_game: Node = get_meta("main_game", null) as Node
	if main_game != null and main_game.has_method("purchase_kitchen_purifier_batch_upgrade") and bool(main_game.call("purchase_kitchen_purifier_batch_upgrade")):
		var level := int(main_game.call("get_kitchen_purifier_batch_level"))
		if _purifier_batch_upgrade_details != null:
			_purifier_batch_upgrade_details.text = "Vial batch · Level %d\nPurify %d vial%s per batch" % [level, 1 + level, "" if level == 0 else "s"]
		_refresh_purifier_batch_upgrade_button()
		return
	if _purifier_batch_upgrade_button != null:
		_purifier_batch_upgrade_button.tooltip_text = "You need 1 Pure Water."

func _refresh_purifier_batch_upgrade_button() -> void:
	if _purifier_batch_upgrade_button == null or not is_instance_valid(_purifier_batch_upgrade_button):
		return
	var main_game: Node = get_meta("main_game", null) as Node
	var state := main_game.get("run_state") as RunState if main_game != null else null
	var has_water := state != null and state.ingredient_pouch != null and state.ingredient_pouch.count_for(PURE_WATER) > 0
	_purifier_batch_upgrade_button.disabled = false
	_purifier_batch_upgrade_button.modulate = Color(0.48, 0.5, 0.54, 1.0) if not has_water else Color.WHITE
	_purifier_batch_upgrade_button.tooltip_text = "Upgrade costs 1 Pure Water." if has_water else "You need 1 Pure Water."

func _close_station_panels() -> void:
	if _context_layer != null and is_instance_valid(_context_layer):
		_context_layer.queue_free()
	_context_layer = null
	if _upgrade_layer != null and is_instance_valid(_upgrade_layer):
		_upgrade_layer.queue_free()
	_upgrade_layer = null
	_purifier_upgrade_button = null
	_purifier_upgrade_details = null
	_purifier_batch_upgrade_button = null
	_purifier_batch_upgrade_details = null
	_twice_purified_unlock_button = null
	_twice_purified_unlock_details = null
	_hovered_station = &""
	queue_redraw()

func _open_purifying_station() -> void:
	_station_window = CanvasLayer.new()
	_station_window.name = "PurifyingStationWindow"
	_station_window.set_script(preload("res://kitchen/purifying_station_window.gd"))
	add_child(_station_window)
	_player.set_physics_process(false)
	_station_window.connect("closed", Callable(self, "_on_station_window_closed"), CONNECT_ONE_SHOT)
	_station_window.call("open", get_meta("main_game", null), _minigame_controller)

func _open_cauldron_station() -> void:
	_station_window = CanvasLayer.new()
	_station_window.name = "CauldronStationWindow"
	_station_window.set_script(preload("res://kitchen/cauldron_station_window.gd"))
	add_child(_station_window)
	_player.set_physics_process(false)
	_station_window.connect("closed", Callable(self, "_on_station_window_closed"), CONNECT_ONE_SHOT)
	_station_window.call("open", get_meta("main_game", null), _minigame_controller)

func _on_station_window_closed() -> void:
	_station_window = null
	if _player != null:
		_player.set_physics_process(false)

func is_kitchen_modal_open() -> bool:
	return _station_window != null
