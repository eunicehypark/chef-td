## First station minigame: click short-lived bubbles to fill a vial while water evaporates.
extends Control

signal completed(result: Dictionary)
signal cancelled

const MILLILITERS_PER_VIAL := 20
const BUBBLE_LIFETIME_SECONDS := 2.0

var milliliters: int = 0
var _random := RandomNumberGenerator.new()
var _playfield: Control
var _progress: ProgressBar
var _amount_label: Label
var _spawn_timer: Timer
var _evaporation_timer: Timer
var _finished := false
var _bubbles_per_second: float = 5.0
var _vial_count: int = 1
var _target_milliliters: int = MILLILITERS_PER_VIAL
var _ingredient_id: StringName = &"pure_water"
var _ingredient_name: String = "Pure Water"

func _ready() -> void:
	_random.randomize()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_refresh_progress()
	_playfield.queue_redraw()
	_spawn_timer.start(1.0 / maxf(1.0, _bubbles_per_second))
	_evaporation_timer.start(1.0)

func configure(context: Dictionary) -> void:
	_bubbles_per_second = maxf(1.0, float(context.get("bubbles_per_second", 5.0)))
	_vial_count = maxi(1, int(context.get("vial_count", 1)))
	_target_milliliters = maxi(1, int(context.get("target_per_vial", MILLILITERS_PER_VIAL))) * _vial_count
	_ingredient_id = StringName(context.get("ingredient_id", &"pure_water"))
	_ingredient_name = str(context.get("ingredient_name", "Pure Water"))

func _build_ui() -> void:
	var background := ColorRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.color = Color("f5f4ee")
	add_child(background)

	var title := Label.new()
	title.text = "PREPARING: %s" % _ingredient_name.to_upper()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 25)
	title.anchor_left = 0.2
	title.anchor_right = 0.8
	title.offset_top = 30
	title.offset_bottom = 66
	add_child(title)

	_progress = ProgressBar.new()
	_progress.min_value = 0
	_progress.max_value = _target_milliliters
	_progress.value = 0
	_progress.show_percentage = false
	_progress.anchor_left = 0.2
	_progress.anchor_right = 0.8
	_progress.offset_top = 82
	_progress.offset_bottom = 112
	add_child(_progress)
	_amount_label = Label.new()
	_amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_amount_label.anchor_left = 0.2
	_amount_label.anchor_right = 0.8
	_amount_label.offset_top = 116
	_amount_label.offset_bottom = 145
	add_child(_amount_label)

	_playfield = Control.new()
	_playfield.anchor_left = 0.04
	_playfield.anchor_top = 0.21
	_playfield.anchor_right = 0.96
	_playfield.anchor_bottom = 0.94
	_playfield.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_playfield)
	_playfield.draw.connect(_draw_flask)

	var instruction := Label.new()
	instruction.text = "Move your cursor over bubbles before they fade. Keep the vial above zero until it reaches %d ml." % _target_milliliters
	instruction.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instruction.anchor_left = 0.08
	instruction.anchor_right = 0.92
	instruction.anchor_bottom = 1.0
	instruction.offset_top = -30
	instruction.offset_bottom = 0
	add_child(instruction)

	_spawn_timer = Timer.new()
	_spawn_timer.one_shot = false
	_spawn_timer.timeout.connect(_spawn_bubble)
	add_child(_spawn_timer)
	_evaporation_timer = Timer.new()
	_evaporation_timer.wait_time = 1.0
	_evaporation_timer.one_shot = false
	_evaporation_timer.timeout.connect(_evaporate)
	add_child(_evaporation_timer)

func _draw_flask() -> void:
	if _playfield == null:
		return
	var center := _playfield.size * 0.5
	var glass := Color(0.78, 0.89, 0.95, 0.78)
	var metal := Color("30383f")
	var neck := Rect2(center + Vector2(-35, -175), Vector2(70, 75))
	var body := PackedVector2Array([
		center + Vector2(-35, -100), center + Vector2(-125, -35),
		center + Vector2(-155, 135), center + Vector2(-115, 205),
		center + Vector2(115, 205), center + Vector2(155, 135),
		center + Vector2(125, -35), center + Vector2(35, -100)
	])
	_playfield.draw_rect(neck, glass, true)
	_playfield.draw_colored_polygon(body, glass)
	_playfield.draw_polyline(PackedVector2Array([center + Vector2(-38, -103), center + Vector2(-38, -174), center + Vector2(38, -174), center + Vector2(38, -103)]), metal, 9.0, true)
	_playfield.draw_polyline(PackedVector2Array([
		center + Vector2(-36, -100), center + Vector2(-130, -40), center + Vector2(-160, 130),
		center + Vector2(-120, 210), center + Vector2(120, 210), center + Vector2(160, 130),
		center + Vector2(130, -40), center + Vector2(36, -100)
	]), metal, 8.0, true)
	var water_height := lerpf(165.0, -75.0, float(milliliters) / float(_target_milliliters))
	_playfield.draw_line(center + Vector2(-115, water_height), center + Vector2(115, water_height), Color("5168dc"), 7.0, true)
	_playfield.draw_line(center + Vector2(-8, 12), center + Vector2(-8, 210), metal, 10.0, true)
	_playfield.draw_line(center + Vector2(8, 12), center + Vector2(8, 210), metal, 10.0, true)
	_playfield.draw_line(center + Vector2(-205, 105), center + Vector2(205, 105), metal, 12.0, true)
	_playfield.draw_line(center + Vector2(-145, 195), center + Vector2(145, 195), metal, 12.0, true)

func _spawn_bubble() -> void:
	if _finished or _playfield == null or _playfield.size.x < 80.0 or _playfield.size.y < 80.0:
		return
	var bubble := Button.new()
	bubble.text = "●"
	bubble.flat = true
	bubble.focus_mode = Control.FOCUS_NONE
	bubble.add_theme_font_size_override("font_size", 28)
	bubble.add_theme_color_override("font_color", Color("536be8"))
	bubble.add_theme_color_override("font_hover_color", Color("788bff"))
	bubble.custom_minimum_size = Vector2(42, 42)
	var margin := Vector2(30, 30)
	bubble.position = Vector2(
		_random.randf_range(margin.x, maxf(margin.x, _playfield.size.x - margin.x - 42.0)),
		_random.randf_range(margin.y, maxf(margin.y, _playfield.size.y - margin.y - 42.0))
	)
	bubble.mouse_entered.connect(_on_bubble_hovered.bind(bubble))
	_playfield.add_child(bubble)
	var lifetime := Timer.new()
	lifetime.one_shot = true
	lifetime.wait_time = BUBBLE_LIFETIME_SECONDS
	lifetime.timeout.connect(bubble.queue_free)
	bubble.add_child(lifetime)
	lifetime.start()

func _on_bubble_hovered(bubble: Button) -> void:
	if _finished or not is_instance_valid(bubble) or bubble.is_queued_for_deletion():
		return
	bubble.queue_free()
	milliliters += 1
	_refresh_progress()
	if milliliters >= _target_milliliters:
		_finish_success()
	else:
		_playfield.queue_redraw()

func _evaporate() -> void:
	if _finished:
		return
	milliliters = maxi(0, milliliters - 1)
	_refresh_progress()
	_playfield.queue_redraw()

func _refresh_progress() -> void:
	_progress.value = milliliters
	_amount_label.text = "%d / %d ml" % [milliliters, _target_milliliters]

func _finish_success() -> void:
	if _finished:
		return
	_finished = true
	_spawn_timer.stop()
	_evaporation_timer.stop()
	completed.emit({"ingredient_id": _ingredient_id, "quantity": _vial_count, "milliliters": _target_milliliters, "vials": _vial_count})

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _finished:
		_finished = true
		cancelled.emit()
		get_viewport().set_input_as_handled()
