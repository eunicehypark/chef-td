## Persistent, icon-first inspection panel for tactical unit information.
class_name UnitInspectorPanel
extends PanelContainer

const PANEL_WIDTH := 312.0

var _title: Label
var _subtitle: Label
var _portrait: TextureRect
var _hp_bar: ProgressBar
var _hp_label: Label
var _resource_bar: ProgressBar
var _resource_label: Label
var _stats_grid: GridContainer
var _status_row: HBoxContainer
var _detail_label: Label

func _ready() -> void:
	_build_if_needed()

func show_unit(data: Dictionary) -> void:
	_build_if_needed()
	visible = true
	_title.text = str(data.get("name", "Unit"))
	_subtitle.text = str(data.get("meta", ""))
	_portrait.texture = data.get("portrait", null) as Texture2D
	_portrait.visible = _portrait.texture != null
	_set_bar(_hp_bar, _hp_label, float(data.get("hp", 0.0)), float(data.get("max_hp", 0.0)), "HP", Color(0.30, 0.92, 0.42, 1.0))
	_set_bar(_resource_bar, _resource_label, float(data.get("resource", 0.0)), float(data.get("max_resource", 0.0)), str(data.get("resource_name", "Resource")), data.get("resource_color", Color(0.20, 0.58, 1.0, 1.0)) as Color)
	_rebuild_stats(data.get("stat_entries", []) as Array)
	_rebuild_statuses(data.get("status_entries", []) as Array)
	_detail_label.text = str(data.get("details", ""))

func clear_unit() -> void:
	visible = false

func _build_if_needed() -> void:
	if _title != null:
		return
	custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
	set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	offset_left = -PANEL_WIDTH - 12.0
	offset_top = 112.0
	offset_right = -12.0
	offset_bottom = -88.0
	z_index = 40
	add_theme_stylebox_override(&"panel", _panel_style())

	var margin := MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 12)
	margin.add_theme_constant_override(&"margin_right", 12)
	margin.add_theme_constant_override(&"margin_top", 12)
	margin.add_theme_constant_override(&"margin_bottom", 12)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 8)
	margin.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 10)
	box.add_child(header)
	_portrait = TextureRect.new()
	_portrait.custom_minimum_size = Vector2(48, 48)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header.add_child(_portrait)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)
	_title = Label.new()
	_title.add_theme_font_size_override(&"font_size", 20)
	title_box.add_child(_title)
	_subtitle = Label.new()
	_subtitle.add_theme_color_override(&"font_color", Color(0.85, 0.66, 0.30, 1.0))
	title_box.add_child(_subtitle)

	_hp_bar = _make_bar(box, Color(0.30, 0.92, 0.42, 1.0))
	_hp_label = _make_bar_label(_hp_bar)
	_resource_bar = _make_bar(box, Color(0.20, 0.58, 1.0, 1.0))
	_resource_label = _make_bar_label(_resource_bar)

	var stats_title := Label.new()
	stats_title.text = "STATS"
	stats_title.add_theme_color_override(&"font_color", Color(1.0, 0.76, 0.32, 1.0))
	box.add_child(stats_title)
	_stats_grid = GridContainer.new()
	_stats_grid.columns = 2
	_stats_grid.add_theme_constant_override(&"h_separation", 6)
	_stats_grid.add_theme_constant_override(&"v_separation", 6)
	box.add_child(_stats_grid)

	var status_title := Label.new()
	status_title.text = "EFFECTS"
	status_title.add_theme_color_override(&"font_color", Color(1.0, 0.76, 0.32, 1.0))
	box.add_child(status_title)
	_status_row = HBoxContainer.new()
	_status_row.add_theme_constant_override(&"separation", 5)
	box.add_child(_status_row)
	_detail_label = Label.new()
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.add_theme_color_override(&"font_color", Color(0.82, 0.85, 0.91, 1.0))
	box.add_child(_detail_label)

func _make_bar(parent: Container, color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size.y = 20.0
	bar.show_percentage = false
	bar.add_theme_color_override(&"font_color", Color.WHITE)
	bar.modulate = color
	parent.add_child(bar)
	return bar

func _make_bar_label(bar: ProgressBar) -> Label:
	var label := Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override(&"font_outline_color", Color(0.03, 0.04, 0.06, 1.0))
	label.add_theme_constant_override(&"outline_size", 2)
	bar.add_child(label)
	return label

func _set_bar(bar: ProgressBar, label: Label, current: float, maximum: float, title: String, color: Color) -> void:
	var has_value := maximum > 0.0
	bar.visible = has_value
	if not has_value:
		return
	bar.modulate = color
	bar.max_value = maximum
	bar.value = clampf(current, 0.0, maximum)
	label.text = "%s  %d / %d" % [title, roundi(current), roundi(maximum)]

func _rebuild_stats(entries: Array) -> void:
	for child in _stats_grid.get_children():
		child.queue_free()
	for raw in entries:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var card := Button.new()
		card.flat = true
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.custom_minimum_size = Vector2(0, 34)
		card.text = "%s  %s" % [str(entry.get("icon", "•")), str(entry.get("value", "—"))]
		card.tooltip_text = "%s\n%s" % [str(entry.get("label", "Stat")), str(entry.get("tooltip", ""))]
		TooltipHoverFeedback.attach(card)
		card.add_theme_stylebox_override(&"normal", _stat_style())
		card.add_theme_stylebox_override(&"hover", _stat_hover_style())
		_stats_grid.add_child(card)

func _rebuild_statuses(entries: Array) -> void:
	for child in _status_row.get_children():
		child.queue_free()
	if entries.is_empty():
		var none := Label.new()
		none.text = "No active effects"
		none.modulate = Color(0.65, 0.68, 0.74, 1.0)
		_status_row.add_child(none)
		return
	for raw in entries:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var chip := Button.new()
		chip.flat = true
		chip.text = str(entry.get("label", "Effect"))
		chip.icon = entry.get("icon", null) as Texture2D
		chip.expand_icon = true
		var icon_size: Variant = entry.get("icon_size", Vector2(22.0, 22.0))
		chip.custom_minimum_size = icon_size if icon_size is Vector2 else Vector2(22.0, 22.0)
		chip.tooltip_text = str(entry.get("tooltip", chip.text))
		TooltipHoverFeedback.attach(chip)
		chip.add_theme_stylebox_override(&"normal", _chip_style(entry.get("color", Color(0.28, 0.45, 0.70, 1.0)) as Color))
		_status_row.add_child(chip)
		var count_overlay := str(entry.get("count_overlay", ""))
		if count_overlay != "":
			var badge := Label.new()
			badge.name = "CountOverlay"
			badge.text = count_overlay
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			badge.add_theme_font_size_override(&"font_size", 12)
			badge.add_theme_color_override(&"font_color", Color.WHITE)
			badge.add_theme_color_override(&"font_outline_color", Color(0.02, 0.04, 0.06, 1.0))
			badge.add_theme_constant_override(&"outline_size", 3)
			badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
			badge.offset_left = -28.0
			badge.offset_top = -19.0
			badge.offset_right = -1.0
			badge.offset_bottom = -1.0
			badge.z_index = 2
			chip.add_child(badge)

func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.075, 0.105, 0.96)
	style.border_color = Color(0.95, 0.64, 0.20, 0.85)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	return style

func _stat_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.11, 0.14, 0.19, 0.95)
	style.set_corner_radius_all(5)
	style.content_margin_left = 8
	return style

func _stat_hover_style() -> StyleBoxFlat:
	var style := _stat_style()
	style.bg_color = Color(0.18, 0.24, 0.31, 1.0)
	return style

func _chip_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color.darkened(0.35)
	style.border_color = color
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.content_margin_left = 6
	style.content_margin_right = 6
	return style
