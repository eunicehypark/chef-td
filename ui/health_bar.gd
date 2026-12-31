class_name HealthBar
extends ProgressBar

@export var hide_when_full: bool = false

var shield_bar: ProgressBar
var resource_bar: Panel
var resource_fill: ColorRect
var resource_color: Color = Color(0.05, 0.35, 0.95, 0.95)
var _shield_peak: float = 1.0

func _ready() -> void:
	_create_shield_bar()
	_create_resource_bar()
	resized.connect(_sync_aux_bar_geometry)
	call_deferred("_sync_aux_bar_geometry")

## Keeps shield/resource height at half of the actual health-bar height.
func _sync_aux_bar_geometry() -> void:
	var half_height := maxf(2.0, size.y * 0.5)
	call_deferred("_apply_aux_bar_geometry", half_height)

func _apply_aux_bar_geometry(half_height: float) -> void:
	if shield_bar != null and is_instance_valid(shield_bar):
		shield_bar.anchor_left = 0.0
		shield_bar.anchor_right = 1.0
		shield_bar.anchor_top = 0.0
		shield_bar.anchor_bottom = 0.0
		shield_bar.offset_left = 0.0
		shield_bar.offset_right = 0.0
		shield_bar.offset_top = -(half_height + 2.0)
		shield_bar.offset_bottom = -2.0

	if resource_bar != null and is_instance_valid(resource_bar):
		resource_bar.anchor_left = 0.0
		resource_bar.anchor_right = 1.0
		resource_bar.anchor_top = 1.0
		resource_bar.anchor_bottom = 1.0
		resource_bar.offset_left = 0.0
		resource_bar.offset_right = 0.0
		resource_bar.offset_top = 2.0
		resource_bar.offset_bottom = 2.0 + half_height

func _create_shield_bar() -> void:
	if shield_bar != null and is_instance_valid(shield_bar):
		return

	shield_bar = ProgressBar.new()
	shield_bar.name = "ShieldBar"
	var bar_height := maxf(2.0, size.y * 0.5)
	shield_bar.custom_minimum_size = Vector2(custom_minimum_size.x, bar_height)
	shield_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	shield_bar.offset_top = -(bar_height + 2.0)
	shield_bar.offset_bottom = -2.0
	shield_bar.max_value = 1.0
	shield_bar.value = 0.0
	shield_bar.show_percentage = false
	shield_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shield_bar.visible = false

	var shield_label := Label.new()
	shield_label.name = "ShieldLabel"
	shield_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shield_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shield_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	shield_label.add_theme_font_size_override(&"font_size", 8)
	shield_label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	shield_label.add_theme_constant_override(&"outline_size", 3)
	shield_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shield_bar.add_child(shield_label)

	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.06, 0.08, 0.10, 0.75)
	background.corner_radius_top_left = 2
	background.corner_radius_top_right = 2
	background.corner_radius_bottom_right = 2
	background.corner_radius_bottom_left = 2
	shield_bar.add_theme_stylebox_override(&"background", background)

	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.62, 0.62, 0.62, 0.82)
	fill.corner_radius_top_left = 2
	fill.corner_radius_top_right = 2
	fill.corner_radius_bottom_right = 2
	fill.corner_radius_bottom_left = 2
	shield_bar.add_theme_stylebox_override(&"fill", fill)
	add_child(shield_bar)

func _create_resource_bar() -> void:
	if resource_bar != null and is_instance_valid(resource_bar):
		return

	resource_bar = Panel.new()
	resource_bar.name = "ResourceBar"
	resource_bar.custom_minimum_size = Vector2(custom_minimum_size.x, maxf(2.0, size.y * 0.5))
	resource_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	resource_bar.offset_top = 2.0
	resource_bar.offset_bottom = 7.0
	resource_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resource_bar.visible = false

	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.05, 0.07, 0.10, 0.80)
	background.corner_radius_top_left = 2
	background.corner_radius_top_right = 2
	background.corner_radius_bottom_right = 2
	background.corner_radius_bottom_left = 2
	resource_bar.add_theme_stylebox_override(&"background", background)

	resource_fill = ColorRect.new()
	resource_fill.name = "ResourceFill"
	resource_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resource_fill.position = Vector2.ZERO
	resource_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resource_fill.offset_right = 0.0
	resource_fill.color = resource_color
	resource_bar.add_child(resource_fill)
	add_child(resource_bar)

func setup(current_hp: int, max_hp: int) -> void:
	max_value = float(maxi(1, max_hp))
	set_hp(current_hp)

func set_hp(current_hp: int) -> void:
	var resolved_max := maxf(1.0, float(max_value))
	max_value = resolved_max
	value = clampf(float(current_hp), 0.0, resolved_max)
	visible = not (hide_when_full and value >= resolved_max)
	var hp_label := get_node_or_null(^"HudHpLabel") as Label
	if hp_label != null:
		hp_label.text = "HP: %d / %d" % [roundi(value), roundi(resolved_max)]

func set_hp_color(color: Color) -> void:
	var fill_style := get_theme_stylebox(&"fill").duplicate() as StyleBoxFlat
	if fill_style == null:
		return
	fill_style.bg_color = color
	add_theme_stylebox_override(&"fill", fill_style)

func setup_shield(shield_amount: float, max_shield: float = 0.0) -> void:
	if shield_bar == null or not is_instance_valid(shield_bar):
		_create_shield_bar()
	var resolved_max := maxf(maxf(max_shield, shield_amount), 1.0)
	shield_bar.max_value = resolved_max
	set_shield(shield_amount)

func set_shield(shield_amount: float) -> void:
	if shield_bar == null or not is_instance_valid(shield_bar):
		_create_shield_bar()
	if shield_amount > _shield_peak:
		_shield_peak = shield_amount
	if shield_amount <= 0.5:
		_shield_peak = 1.0
	shield_bar.max_value = maxf(_shield_peak, 1.0)
	shield_bar.value = clampf(maxf(0.0, shield_amount), 0.0, float(shield_bar.max_value))
	shield_bar.visible = shield_amount > 0.5
	var label := shield_bar.get_node_or_null(^"ShieldLabel") as Label
	if label != null:
		label.text = "Shield: %d" % roundi(shield_amount)

func set_resource(current_resource: float, max_resource: float) -> void:
	if resource_bar == null or not is_instance_valid(resource_bar):
		_create_resource_bar()
	var max_value_resolved := maxf(max_resource, 1.0)
	var ratio := clampf(maxf(0.0, current_resource) / max_value_resolved, 0.0, 1.0)
	if resource_fill != null and is_instance_valid(resource_fill):
		resource_fill.anchor_right = ratio
		resource_fill.offset_right = 0.0
	resource_bar.visible = max_resource > 0.5
	var resource_label := resource_bar.get_node_or_null(^"HudResourceLabel") as Label
	if resource_label != null:
		resource_label.text = "Resource: %d / %d" % [roundi(maxf(0.0, current_resource)), roundi(max_resource)]

func set_shield_width(width: float) -> void:
	if shield_bar == null or not is_instance_valid(shield_bar):
		_create_shield_bar()
	shield_bar.size.x = maxf(width, shield_bar.custom_minimum_size.x)

func set_resource_color(color: Color) -> void:
	if resource_bar == null or not is_instance_valid(resource_bar):
		_create_resource_bar()
	resource_color = color
	if resource_fill != null and is_instance_valid(resource_fill):
		resource_fill.color = color

## Adds lightweight current/max text labels over the health and resource bars.
func add_hud_value_labels(hp_name: String, resource_name: String) -> void:
	var hp_label := get_node_or_null(^"HudHpLabel") as Label
	if hp_label == null:
		hp_label = Label.new()
		hp_label.name = "HudHpLabel"
		hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hp_label.add_theme_font_size_override(&"font_size", 9)
		hp_label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
		hp_label.add_theme_constant_override(&"outline_size", 3)
		hp_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(hp_label)
	hp_label.text = "%s: %d / %d" % [hp_name, roundi(value), roundi(max_value)]

	if resource_bar == null or not is_instance_valid(resource_bar):
		_create_resource_bar()
	var resource_label := resource_bar.get_node_or_null(^"HudResourceLabel") as Label
	if resource_label == null:
		resource_label = Label.new()
		resource_label.name = "HudResourceLabel"
		resource_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		resource_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		resource_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		resource_label.add_theme_font_size_override(&"font_size", 8)
		resource_label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
		resource_label.add_theme_constant_override(&"outline_size", 3)
		resource_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resource_bar.add_child(resource_label)
