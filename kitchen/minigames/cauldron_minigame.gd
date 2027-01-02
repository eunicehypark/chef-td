## Three rounds of tracing a randomized number order to stir the cauldron.
extends Control

signal completed(result: Dictionary)
signal cancelled

const MIN_ROUND_COUNT := 3
const MAX_ROUND_COUNT := 6
const NUMBER_COUNT := 20
const NUMBER_SIZE := Vector2(46, 46)

var _random := RandomNumberGenerator.new()
var _playfield: Control
var _progress: ProgressBar
var _title: Label
var _round_label: Label
var _instruction: Label
var _round := 0
var _next_number := 0
var _round_count := MIN_ROUND_COUNT
var _buttons: Array[Button] = []
var _finished := false
var _dish_name := "Dish"

func _ready() -> void:
	_random.randomize()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	call_deferred("_start_round")

func configure(_context: Dictionary) -> void:
	_dish_name = str(_context.get("dish_name", "Dish"))
	_round_count = clampi(int(_context.get("ingredient_quantity", MIN_ROUND_COUNT)), MIN_ROUND_COUNT, MAX_ROUND_COUNT)
	if _progress != null:
		_progress.max_value = _round_count
	if _title != null:
		_title.text = "PREPARING: %s" % _dish_name.to_upper()

func _build_ui() -> void:
	var background := ColorRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.color = Color("f5f4ee")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 15)
	_title.anchor_left = 0.04
	_title.anchor_right = 0.96
	_title.offset_top = 2
	_title.offset_bottom = 24
	add_child(_title)

	_progress = ProgressBar.new()
	_progress.min_value = 0
	_progress.max_value = _round_count
	_progress.value = 0
	_progress.show_percentage = false
	_progress.anchor_left = 0.08
	_progress.anchor_right = 0.92
	_progress.offset_top = 26
	_progress.offset_bottom = 48
	add_child(_progress)

	_round_label = Label.new()
	_round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_label.anchor_left = 0.08
	_round_label.anchor_right = 0.92
	_round_label.offset_top = 50
	_round_label.offset_bottom = 72
	add_child(_round_label)

	_playfield = Control.new()
	_playfield.anchor_left = 0.03
	_playfield.anchor_top = 0.18
	_playfield.anchor_right = 0.97
	_playfield.anchor_bottom = 0.88
	_playfield.mouse_filter = Control.MOUSE_FILTER_PASS
	_playfield.draw.connect(_draw_cauldron)
	add_child(_playfield)

	_instruction = Label.new()
	_instruction.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_instruction.anchor_left = 0.03
	_instruction.anchor_right = 0.97
	_instruction.anchor_bottom = 1.0
	_instruction.offset_top = -34
	_instruction.offset_bottom = -2
	_instruction.text = "Click 1 to begin, then trace each number in order."
	_instruction.add_theme_font_size_override("font_size", 13)
	add_child(_instruction)

func _draw_cauldron() -> void:
	if _playfield == null or _playfield.size == Vector2.ZERO:
		return
	var center := _playfield.size * 0.5
	var radius := minf(_playfield.size.x * 0.42, _playfield.size.y * 0.46)
	_playfield.draw_circle(center, radius + 9.0, Color("22272b"))
	_playfield.draw_circle(center, radius + 3.0, Color("f4f4ef"))
	_playfield.draw_circle(center, radius, Color("30383f"))
	_playfield.draw_circle(center, radius - 10.0, Color("00a4dc"))
	_playfield.draw_arc(center, radius + 5.0, 0.0, TAU, 72, Color("111719"), 4.0, true)
	_playfield.draw_arc(center, radius - 14.0, 0.0, TAU, 72, Color("0877d2"), 4.0, true)

func _start_round() -> void:
	if _finished:
		return
	for button in _buttons:
		if is_instance_valid(button):
			button.queue_free()
	_buttons.clear()
	_next_number = 0
	if _round >= _round_count:
		_finish_success()
		return
	if _playfield.size.x < 80.0 or _playfield.size.y < 80.0:
		call_deferred("_start_round")
		return
	_round_label.text = "STIR %d / %d" % [_round + 1, _round_count]
	_title.text = "PREPARING: %s" % _dish_name.to_upper()
	_progress.value = _round
	var points := _make_random_points()
	for index in NUMBER_COUNT:
		var button := _make_number_button(index + 1, points[index])
		_playfield.add_child(button)
		_buttons.append(button)
	_refresh_highlight()

func _make_random_points() -> Array[Vector2]:
	var points: Array[Vector2] = []
	var center := _playfield.size * 0.5
	var radius_x := maxf(30.0, _playfield.size.x * 0.37)
	var radius_y := maxf(30.0, _playfield.size.y * 0.39)
	var min_distance := NUMBER_SIZE.x * 1.18
	for _number in NUMBER_COUNT:
		var candidate := center
		var found := false
		for _attempt in 300:
			var angle := _random.randf_range(0.0, TAU)
			var radial := sqrt(_random.randf())
			candidate = center + Vector2(cos(angle) * radius_x * radial, sin(angle) * radius_y * radial)
			var too_close := false
			for point in points:
				if point.distance_to(candidate) < min_distance:
					too_close = true
					break
			if not too_close:
				found = true
				break
		if not found:
			var fallback_angle := TAU * float(points.size()) / float(NUMBER_COUNT)
			candidate = center + Vector2(cos(fallback_angle) * radius_x * 0.7, sin(fallback_angle) * radius_y * 0.7)
		points.append(candidate - NUMBER_SIZE * 0.5)
	return points

func _make_number_button(number: int, point: Vector2) -> Button:
	var button := Button.new()
	button.text = str(number)
	button.position = point
	button.custom_minimum_size = NUMBER_SIZE
	button.size = NUMBER_SIZE
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", Color("1266d5"))
	button.add_theme_color_override("font_hover_color", Color("ffffff"))
	button.add_theme_stylebox_override("normal", _number_style(Color("04a5df"), Color("125cdb"), 3, 0))
	button.add_theme_stylebox_override("hover", _number_style(Color("188de0"), Color("b7eaff"), 4, 7))
	button.add_theme_stylebox_override("pressed", _number_style(Color("007dbd"), Color("ffffff"), 4, 8))
	button.add_theme_stylebox_override("focus", _number_style(Color("04a5df"), Color("ffffff"), 4, 7))
	if number == 1:
		button.pressed.connect(_on_start_number_pressed)
	else:
		button.mouse_entered.connect(_on_number_hovered.bind(number))
	return button

func _number_style(fill: Color, border: Color, border_width: int, glow_size: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.border_width_left = border_width
	style.border_width_top = border_width
	style.border_width_right = border_width
	style.border_width_bottom = border_width
	style.corner_radius_top_left = 24
	style.corner_radius_top_right = 24
	style.corner_radius_bottom_right = 24
	style.corner_radius_bottom_left = 24
	style.shadow_color = Color("48c9ff", 0.95)
	style.shadow_size = glow_size
	return style

func _on_start_number_pressed() -> void:
	if _finished or _next_number != 0:
		return
	_next_number = 2
	_instruction.text = "Good. Move to 2, then follow the sequence."
	_refresh_highlight()

func _on_number_hovered(number: int) -> void:
	if _finished or _next_number < 2 or number != _next_number:
		if number != _next_number and _next_number >= 2:
			_instruction.text = "Keep following the highlighted number."
		return
	_next_number += 1
	if _next_number > NUMBER_COUNT:
		_round += 1
		_progress.value = _round
		_instruction.text = "Stir complete. Prepare for the next order."
		if _round >= _round_count:
			_finish_success()
		else:
			call_deferred("_start_round")
		return
	_instruction.text = "Now move to %d." % _next_number
	_refresh_highlight()

func _refresh_highlight() -> void:
	for index in _buttons.size():
		var button := _buttons[index]
		if not is_instance_valid(button):
			continue
		button.disabled = false
		button.mouse_filter = Control.MOUSE_FILTER_STOP
		var is_next := index + 1 == (_next_number if _next_number > 0 else 1)
		var is_past := _next_number > 0 and index + 1 < _next_number
		if is_next:
			button.add_theme_stylebox_override("normal", _number_style(Color("087ec8"), Color("f6fdff"), 5, 13))
			button.add_theme_stylebox_override("hover", _number_style(Color("188de0"), Color("ffffff"), 5, 16))
			button.add_theme_color_override("font_color", Color.WHITE)
		elif is_past:
			button.add_theme_stylebox_override("normal", _number_style(Color("165c87"), Color("547d9c"), 2, 0))
			button.add_theme_stylebox_override("hover", _number_style(Color("165c87"), Color("547d9c"), 2, 0))
			button.add_theme_color_override("font_color", Color("aac5d8"))
			button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		else:
			button.add_theme_stylebox_override("normal", _number_style(Color("04a5df"), Color("125cdb"), 3, 0))
			button.add_theme_stylebox_override("hover", _number_style(Color("188de0"), Color("b7eaff"), 3, 4))
			button.add_theme_color_override("font_color", Color("1266d5"))

func _finish_success() -> void:
	if _finished:
		return
	_finished = true
	_progress.value = _round_count
	_round_label.text = "CAULDRON READY"
	_instruction.text = "Dish prepared."
	completed.emit({"success": true})

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _finished:
		_finished = true
		cancelled.emit()
		get_viewport().set_input_as_handled()
