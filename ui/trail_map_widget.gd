class_name TrailMapWidget
extends VBoxContainer

@export var placeholder_panel_size: Vector2 = Vector2(42, 33)
@export var now_highlight_color: Color = Color(1.0, 0.78, 0.25, 1.0)
@export var now_boss_highlight_color: Color = Color(1.0, 0.32, 0.32, 1.0)
@export var now_hold_highlight_color: Color = Color(0.45, 0.85, 1.0, 1.0)
@export var pulse_enabled: bool = true
@export var pulse_speed: float = 1.4
@export var pulse_min_alpha: float = 0.78

var _title_label: Label
var _end_panel: Panel
var _end_label: Label
var _sep_top: Control
var _upcoming_scroll: ScrollContainer
var _upcoming_list: VBoxContainer
var _now_box: PanelContainer
var _now_panel: Panel
var _now_label: Label
var _history_scroll: ScrollContainer
var _history_list: VBoxContainer
var _now_style: StyleBoxFlat

var _last_state: Dictionary = {}
var _phase: String = "Prep"
var _is_combat: bool = false
var _hold_reveal: bool = false
var _held_now_step: int = -1
var _held_now_kind: int = -1
var _now_pulse_tween: Tween
var _last_pulse_mode: String = ""

func _ready() -> void:
	custom_minimum_size.x = maxf(custom_minimum_size.x, 96.0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not _bind_scene_nodes():
		add_theme_constant_override("separation", 4)
		_build_fallback_ui()
	_refresh()

func _exit_tree() -> void:
	_stop_now_pulse()

func set_phase(phase_name: String) -> void:
	_phase = phase_name
	_is_combat = (phase_name == "Combat")
	_refresh_now_slot()

func set_hold_reveal(hold: bool, locked_step: int = -1, locked_kind: int = -1) -> void:
	_hold_reveal = hold
	_held_now_step = locked_step
	_held_now_kind = locked_kind
	_refresh()

func update_from_trail_state(state: Dictionary) -> void:
	_last_state = state.duplicate(true)
	_refresh()

func _get_display_now_step() -> int:
	var trail_step := int(_last_state.get("trail_step", 0))
	if _hold_reveal:
		return _held_now_step if _held_now_step >= 0 else trail_step
	return maxi(1, trail_step + 1)

func _bind_scene_nodes() -> bool:
	_title_label = get_node_or_null("%TitleLabel") as Label
	_end_panel = get_node_or_null("%EndPanel") as Panel
	_end_label = get_node_or_null("%EndLabel") as Label
	_sep_top = get_node_or_null("%SepTop") as Control
	if _sep_top == null:
		_sep_top = get_node_or_null("SepTop") as Control
	_upcoming_scroll = get_node_or_null("%UpcomingScroll") as ScrollContainer
	_upcoming_list = get_node_or_null("%UpcomingList") as VBoxContainer
	_now_box = get_node_or_null("%NowHighlightBox") as PanelContainer
	_now_panel = get_node_or_null("%NowPanel") as Panel
	_now_label = get_node_or_null("%NowLabel") as Label
	_history_scroll = get_node_or_null("%HistoryScroll") as ScrollContainer
	_history_list = get_node_or_null("%HistoryList") as VBoxContainer

	return (
		_end_label != null
		and _upcoming_scroll != null
		and _upcoming_list != null
		and _now_panel != null
		and _now_label != null
		and _history_scroll != null
		and _history_list != null
	)

func _build_fallback_ui() -> void:
	_title_label = Label.new()
	_title_label.text = "TRAIL TO SOUL\nINGREDIENT"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_title_label)

	var end_box := VBoxContainer.new()
	end_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_end_panel = _make_placeholder_panel("END")
	_end_label = Label.new()
	_end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_box.add_child(_end_panel)
	end_box.add_child(_end_label)
	add_child(end_box)

	var sep := HSeparator.new()
	sep.name = "SepTop"
	_sep_top = sep
	add_child(sep)

	_upcoming_scroll = ScrollContainer.new()
	_upcoming_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_upcoming_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_upcoming_list = VBoxContainer.new()
	_upcoming_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_upcoming_scroll.add_child(_upcoming_list)
	add_child(_upcoming_scroll)

	_now_box = PanelContainer.new()
	_now_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var now_box := VBoxContainer.new()
	now_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_now_panel = _make_placeholder_panel("NOW")
	_now_label = Label.new()
	_now_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	now_box.add_child(_now_panel)
	now_box.add_child(_now_label)
	_now_box.add_child(now_box)
	add_child(_now_box)

	add_child(HSeparator.new())

	_history_scroll = ScrollContainer.new()
	_history_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_history_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_history_list = VBoxContainer.new()
	_history_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_history_scroll.add_child(_history_list)
	add_child(_history_scroll)

func _make_placeholder_panel(tag: String) -> Panel:
	var panel := Panel.new()
	panel.custom_minimum_size = placeholder_panel_size
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	var lbl := Label.new()
	lbl.text = tag
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(lbl)
	return panel

func _refresh() -> void:
	var now_step := _get_display_now_step()
	var final_step := maxi(now_step, int(_last_state.get("final_boss_step", 15)))
	if _end_label != null:
		_end_label.text = "%d: END" % final_step

	_rebuild_upcoming()
	_refresh_now_slot()
	_rebuild_history()

func _rebuild_upcoming() -> void:
	if _upcoming_list == null:
		return
	for child in _upcoming_list.get_children():
		child.queue_free()

	var now_step := _get_display_now_step()
	var upcoming: Array = _last_state.get("upcoming", [])
	var seen_steps: Dictionary = {}

	# Reverse so steps closest to END sit at the top and steps closest to NOW sit right above NOW.
	for i in range(upcoming.size() - 1, -1, -1):
		var item: Variant = upcoming[i]
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var is_ambush := bool(d.get("is_ambush", false))
		var is_final := bool(d.get("is_final_boss", false))
		var step := int(d.get("step", 0))
		if step <= now_step or seen_steps.has(step):
			continue
		seen_steps[step] = true

		var row := VBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var panel := _make_placeholder_panel("FINAL" if is_final else ("BOSS" if is_ambush else "?"))
		var lbl := Label.new()
		lbl.text = "%d: %s" % [step, "final boss" if is_final else ("boss ambush" if is_ambush else "?")]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(panel)
		row.add_child(lbl)
		_upcoming_list.add_child(row)

	var has_rows := _upcoming_list.get_child_count() > 0
	var final_boss_ready := bool(_last_state.get("final_boss_ready", false))
	var show_upcoming := has_rows and not final_boss_ready

	if _upcoming_scroll != null:
		_upcoming_scroll.visible = show_upcoming
	if _sep_top != null:
		_sep_top.visible = show_upcoming

	if show_upcoming:
		call_deferred("_scroll_upcoming_to_bottom")

func _refresh_now_slot() -> void:
	if _now_label == null or _now_panel == null:
		return

	var now_step := _get_display_now_step()
	_now_panel.visible = true

	if _hold_reveal:
		var held_kind := _held_now_kind if _held_now_kind >= 0 else 0
		_now_label.text = "%d · NOW: %s" % [now_step, _kind_to_text(held_kind)]
		_apply_now_highlight_style(now_hold_highlight_color, Color(0.08, 0.18, 0.26, 0.65))
		_sync_now_pulse("hold")
		return

	var pending_ambush := bool(_last_state.get("pending_boss_ambush", false))
	var final_boss_pending := bool(_last_state.get("final_boss_pending", false))
	var actions_remaining := int(_last_state.get("actions_remaining", 1))
	var final_boss_ready := bool(_last_state.get("final_boss_ready", false))
	var kind := int(_last_state.get("active_column_kind", 0))
	var is_boss_beat := (
		pending_ambush
		or final_boss_pending
		or (kind == 4) # TrailController.ColumnKind.BOSS_AMBUSH
		or (actions_remaining <= 0 and not final_boss_ready)
	)

	var beat_text := "final boss" if final_boss_pending else ("boss ambush" if is_boss_beat else _kind_to_text(kind))
	_now_label.text = "%d · NOW: %s" % [now_step, beat_text]

	if is_boss_beat:
		_apply_now_highlight_style(now_boss_highlight_color, Color(0.26, 0.07, 0.07, 0.70))
		_sync_now_pulse("boss")
	else:
		_apply_now_highlight_style(now_highlight_color, Color(0.18, 0.14, 0.06, 0.65))
		_sync_now_pulse("prep")

func _apply_now_highlight_style(border_color: Color, bg_color: Color) -> void:
	if _now_box == null:
		return
	if _now_style == null:
		_now_style = StyleBoxFlat.new()
		_now_style.set_border_width_all(2)
		_now_style.set_corner_radius_all(6)
		_now_style.content_margin_left = 6.0
		_now_style.content_margin_top = 6.0
		_now_style.content_margin_right = 6.0
		_now_style.content_margin_bottom = 6.0
	_now_style.border_color = border_color
	_now_style.bg_color = bg_color
	_now_box.add_theme_stylebox_override(&"panel", _now_style)

func _sync_now_pulse(mode: String) -> void:
	if _now_box == null:
		return

	if not pulse_enabled:
		_stop_now_pulse()
		_now_box.modulate = Color.WHITE
		return

	if mode == _last_pulse_mode and _now_pulse_tween != null and _now_pulse_tween.is_valid():
		return

	_stop_now_pulse()
	_last_pulse_mode = mode

	var low_color := Color(1.0, 1.0, 1.0, pulse_min_alpha)
	var high_color := Color.WHITE
	if mode == "boss":
		low_color = Color(1.0, 0.72, 0.72, 0.76)
		high_color = Color(1.0, 0.94, 0.94, 1.0)
	elif mode == "hold":
		low_color = Color(0.82, 0.95, 1.0, 0.80)
		high_color = Color.WHITE

	var half_period := 1.0 / maxf(0.1, pulse_speed)
	_now_box.modulate = high_color
	_now_pulse_tween = create_tween()
	_now_pulse_tween.set_loops()
	_now_pulse_tween.set_trans(Tween.TRANS_SINE)
	_now_pulse_tween.set_ease(Tween.EASE_IN_OUT)
	_now_pulse_tween.tween_property(_now_box, "modulate", low_color, half_period)
	_now_pulse_tween.tween_property(_now_box, "modulate", high_color, half_period)

func _stop_now_pulse() -> void:
	if _now_pulse_tween != null and _now_pulse_tween.is_valid():
		_now_pulse_tween.kill()
	_now_pulse_tween = null

func _rebuild_history() -> void:
	if _history_list == null:
		return
	for child in _history_list.get_children():
		child.queue_free()

	var now_step := _get_display_now_step()
	var history: Array = _last_state.get("history", [])
	var seen_steps: Dictionary = {}

	# Reverse so the most recently completed encounter sits at the top.
	for i in range(history.size() - 1, -1, -1):
		var item: Variant = history[i]
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var step := int(d.get("step", i))
		if step >= now_step or seen_steps.has(step):
			continue
		seen_steps[step] = true
		var label := str(d.get("label", "beat"))

		var row := VBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var panel := _make_placeholder_panel("PAST")
		var lbl := Label.new()
		lbl.text = "%d: %s" % [step, label]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(panel)
		row.add_child(lbl)
		_history_list.add_child(row)

	call_deferred("_reset_history_scroll")

func _scroll_upcoming_to_bottom() -> void:
	if _upcoming_scroll != null and _upcoming_scroll.get_v_scroll_bar() != null:
		_upcoming_scroll.scroll_vertical = int(_upcoming_scroll.get_v_scroll_bar().max_value)

func _reset_history_scroll() -> void:
	if _history_scroll != null:
		_history_scroll.scroll_vertical = 0

func _kind_to_text(kind: int) -> String:
	match kind:
		1:
			return "event"
		2:
			return "reward"
		3:
			return "rest"
		4:
			return "boss ambush"
		_:
			return "normal wave"
