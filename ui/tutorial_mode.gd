class_name TutorialMode
extends CanvasLayer

const LESSONS: Array[Dictionary] = [
	{
		"title": "Choose your opening path",
		"body": "Pick one of the choices in the event window. Each path offers a different encounter or reward. Your first choice is the start of this run's route.",
	},
	{
		"title": "Get ready on the board",
		"body": "During setup, place and arrange your units on the board. Move your hero up and down with the mouse wheel or the Up and Down arrow keys.",
	},
	{
		"title": "Cook and prepare",
		"body": "Open cooking with C or the Cook button. Combine ingredients and apparatuses into dishes, then feed stat dishes to units. Skill upgrades are used from their skill bar upgrade buttons.",
	},
	{
		"title": "Use your skills",
		"body": "Q, W, E, and R activate skills. Keys 1, 2, 3, and 4 toggle passives. Some skills begin locked and can be unlocked with Pure Water.",
	},
	{
		"title": "Defend the crystal",
		"body": "Start the wave when you are ready. Keep enemies from reaching the crystal, use your units and skills, and collect drops for the next setup. You can reopen cooking with C and towers with T between waves.",
	},
]

var _root: Control
var _title: Label
var _body: Label
var _counter: Label
var _back_button: Button
var _next_button: Button
var _lesson_index: int = 0

func _ready() -> void:
	layer = 90
	_build_ui()
	visible = false

func start_tutorial() -> void:
	_lesson_index = 0
	visible = true
	_show_lesson()

func close_tutorial() -> void:
	visible = false

func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var panel := PanelContainer.new()
	panel.position = Vector2(18, 108)
	panel.size = Vector2(430, 238)
	panel.custom_minimum_size = Vector2(430, 238)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _panel_style())
	_root.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	margin.add_child(layout)

	_counter = Label.new()
	_counter.add_theme_font_size_override("font_size", 12)
	_counter.add_theme_color_override("font_color", Color(0.35, 0.88, 0.78))
	layout.add_child(_counter)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	_title.add_theme_color_override("font_color", Color(0.96, 0.9, 0.65))
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(_title)

	_body = Label.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_font_size_override("font_size", 16)
	_body.add_theme_color_override("font_color", Color(0.9, 0.94, 0.94))
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(_body)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	layout.add_child(buttons)

	var skip_button := Button.new()
	skip_button.text = "Skip Tutorial"
	skip_button.pressed.connect(close_tutorial)
	buttons.add_child(skip_button)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(spacer)

	_back_button = Button.new()
	_back_button.text = "Back"
	_back_button.pressed.connect(_go_back)
	buttons.add_child(_back_button)

	_next_button = Button.new()
	_next_button.text = "Next"
	_next_button.pressed.connect(_go_forward)
	buttons.add_child(_next_button)

func _show_lesson() -> void:
	if _lesson_index < 0 or _lesson_index >= LESSONS.size():
		close_tutorial()
		return
	var lesson: Dictionary = LESSONS[_lesson_index]
	_counter.text = "TUTORIAL  %d / %d" % [_lesson_index + 1, LESSONS.size()]
	_title.text = str(lesson.get("title", ""))
	_body.text = str(lesson.get("body", ""))
	_back_button.disabled = _lesson_index == 0
	_next_button.text = "Start Playing" if _lesson_index == LESSONS.size() - 1 else "Next"

func _go_back() -> void:
	_lesson_index = maxi(0, _lesson_index - 1)
	_show_lesson()

func _go_forward() -> void:
	if _lesson_index >= LESSONS.size() - 1:
		close_tutorial()
		return
	_lesson_index += 1
	_show_lesson()

func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.105, 0.13, 0.97)
	style.border_color = Color(0.15, 0.76, 0.68, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.content_margin_left = 10
	style.content_margin_top = 8
	style.content_margin_right = 10
	style.content_margin_bottom = 8
	return style
