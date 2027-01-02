class_name StartMenu
extends CanvasLayer

signal start_run_requested
signal tutorial_requested
signal kitchen_mode_requested

var _root: Control

const MENU_ART: Texture2D = preload("res://ui/menu_art_ph.png")

func _ready() -> void:
	layer = 100
	_build_ui()

func show_menu() -> void:
	visible = true

func hide_menu() -> void:
	visible = false

func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var background := TextureRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.texture = MENU_ART
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(background)

	var tint := ColorRect.new()
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tint.color = Color(0.015, 0.035, 0.05, 0.24)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tint)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.offset_left = -404
	panel.offset_top = -260
	panel.offset_right = -24
	panel.offset_bottom = -24
	panel.custom_minimum_size = Vector2(380, 236)
	panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.045, 0.13, 0.16, 1.0), Color(0.14, 0.76, 0.68, 1.0), 3))
	_root.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)

	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 12)
	contents.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(contents)

	var start_button := _make_button("Start Run")
	start_button.pressed.connect(func() -> void: start_run_requested.emit())
	contents.add_child(start_button)

	var kitchen_button := _make_button("Kitchen Mode (Prototype)")
	kitchen_button.pressed.connect(func() -> void: kitchen_mode_requested.emit())
	contents.add_child(kitchen_button)

	var tutorial_button := _make_button("Tutorial")
	tutorial_button.pressed.connect(func() -> void: tutorial_requested.emit())
	contents.add_child(tutorial_button)


func _make_button(label_text: String) -> Button:
	var button := Button.new()
	button.text = label_text
	button.custom_minimum_size = Vector2(0, 52)
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_color_override("font_color", Color(0.96, 0.98, 0.94))
	button.add_theme_stylebox_override("normal", _make_panel_style(Color(0.08, 0.3, 0.32), Color(0.12, 0.62, 0.58), 2))
	button.add_theme_stylebox_override("hover", _make_panel_style(Color(0.1, 0.4, 0.4), Color(0.25, 0.9, 0.75), 2))
	button.add_theme_stylebox_override("pressed", _make_panel_style(Color(0.035, 0.2, 0.23), Color(0.14, 0.76, 0.68), 2))
	return button

func _make_panel_style(fill: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12
	style.content_margin_top = 10
	style.content_margin_right = 12
	style.content_margin_bottom = 10
	return style
