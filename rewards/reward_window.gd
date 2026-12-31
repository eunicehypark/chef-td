class_name RewardController
extends CanvasLayer

signal reward_chosen(data: TowerData)
signal choice_chosen(choice: RunChoice)
signal drop_reward_chosen(entry: Dictionary)
signal panel_closed

const DRAFT_ICON_SIZE := Vector2(48, 48)
const DRAFT_CARD_MIN_HEIGHT := 80.0

@export var tower_pool: Array[TowerData] = []
@export var draft_count: int = 3

@export var title_label: Label
@export var choices_container: VBoxContainer
@export var close_button: Button

@export var dialogue_stage: DialogueStage

@export var dialogue_panel: Control
@export var speaker_label: Label
@export var dialogue_label: Label
@export var options_container: VBoxContainer
@export var continue_button: Button

var _inventory_full: bool = false
var _on_close_callback: Callable = Callable()

var _option_context: Dictionary = {
	"hero_alive": true,
	"currency": 0,
	"inventory_full": false,
	"tower_count": 0,
	"in_run": true,
}
var _reply_speaker: String = ""
var _hero_alive_for_options: bool = true

var _active_choice: RunChoice = null
var _on_option_selected: Callable = Callable()
var _on_dialogue_finished: Callable = Callable()
var _dialogue_lines: PackedStringArray = PackedStringArray()
var _dialogue_index: int = 0
var _in_reply_phase: bool = false
var _in_path_choice_phase: bool = false
var _suppress_close_signal: bool = false
var _using_dialogue_stage: bool = false

var _rolled_entries: Array[Dictionary] = []
var _on_drop_chosen: Callable = Callable()

var _formatter: DialogueFormatter = DialogueFormatter.new()

func _ready() -> void:
	visible = false
	if close_button != null and not close_button.pressed.is_connected(close):
		close_button.pressed.connect(close)
	if continue_button != null and not continue_button.pressed.is_connected(_on_continue_pressed):
		continue_button.pressed.connect(_on_continue_pressed)
	_hide_dialogue()

func set_dialogue_stage(stage: DialogueStage) -> void:
	dialogue_stage = stage

func set_option_context(ctx: Dictionary) -> void:
	_option_context = ctx.duplicate()
	if not _option_context.has("in_run"):
		_option_context["in_run"] = true

func set_reply_speaker(speaker: String) -> void:
	_reply_speaker = speaker

func set_hero_alive_for_options(alive: bool) -> void:
	_hero_alive_for_options = alive

func open(title: String, inventory_full: bool = false, on_close: Callable = Callable()) -> void:
	_inventory_full = inventory_full
	_on_close_callback = on_close
	_on_drop_chosen = Callable()
	_rolled_entries.clear()
	_suppress_close_signal = false
	_using_dialogue_stage = false
	_in_path_choice_phase = false
	_in_reply_phase = false
	_disconnect_stage_signals()
	if dialogue_stage != null:
		dialogue_stage.close_stage()
	_hide_dialogue()

	if title_label != null:
		title_label.text = title

	_clear_container(choices_container)
	var picks: Array[TowerData] = _roll_tower_drafts()

	if picks.is_empty():
		_add_info_row("No tower blueprints available.")
	else:
		for tower in picks:
			if tower == null:
				continue
			choices_container.add_child(_build_tower_draft_button(tower))

	if close_button != null:
		close_button.visible = true
	visible = true

func open_drop_draft(
	title: String,
	entries: Array[Dictionary],
	on_chosen: Callable = Callable(),
	on_close: Callable = Callable(),
	can_close: bool = true
) -> void:
	_inventory_full = bool(_option_context.get("inventory_full", false))
	_rolled_entries = entries.duplicate(true)
	_on_drop_chosen = on_chosen
	_on_close_callback = on_close
	_suppress_close_signal = false
	_using_dialogue_stage = false
	_in_path_choice_phase = false
	_in_reply_phase = false

	_disconnect_stage_signals()
	if dialogue_stage != null:
		dialogue_stage.close_stage()
	_hide_dialogue()

	if title_label != null:
		title_label.text = title

	_rebuild_drop_cards()

	if close_button != null:
		close_button.visible = can_close
	visible = true

func _tier_palette(tier_key: String) -> Dictionary:
	match tier_key.to_lower():
		"rare":
			return {
				"bg": Color(0.14, 0.25, 0.42, 0.95),
				"hover": Color(0.19, 0.34, 0.56, 0.98),
				"border": Color(0.38, 0.68, 1.0, 1.0),
			}
		"legendary":
			return {
				"bg": Color(0.36, 0.24, 0.10, 0.95),
				"hover": Color(0.48, 0.33, 0.13, 0.98),
				"border": Color(1.0, 0.76, 0.25, 1.0),
			}
		"soul":
			return {
				"bg": Color(0.28, 0.14, 0.36, 0.95),
				"hover": Color(0.39, 0.20, 0.50, 0.98),
				"border": Color(0.86, 0.48, 1.0, 1.0),
			}
		_:
			return {
				"bg": Color(0.20, 0.23, 0.27, 0.95),
				"hover": Color(0.27, 0.31, 0.36, 0.98),
				"border": Color(0.56, 0.62, 0.69, 1.0),
			}

func _make_tier_stylebox(bg: Color, border: Color, border_width: int = 2) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(8)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	return box

func _apply_tier_card_theme(btn: Button, tier_key: String, disabled: bool) -> void:
	var pal := _tier_palette(tier_key)
	var bg: Color = pal["bg"]
	var hover: Color = pal["hover"]
	var border: Color = pal["border"]

	btn.add_theme_stylebox_override("normal", _make_tier_stylebox(bg, border, 2))
	btn.add_theme_stylebox_override("hover", _make_tier_stylebox(hover, border.lightened(0.15), 2))
	btn.add_theme_stylebox_override("pressed", _make_tier_stylebox(bg.darkened(0.18), border, 2))
	btn.add_theme_stylebox_override("disabled", _make_tier_stylebox(bg.darkened(0.35), border.darkened(0.45), 1))

	if disabled:
		btn.add_theme_color_override("font_disabled_color", Color(0.75, 0.75, 0.78, 0.85))
	else:
		btn.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0, 1.0))
		btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))

func _make_draft_button(icon: Texture2D, text: String, disabled: bool, tier_key: String = "common") -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, DRAFT_CARD_MIN_HEIGHT)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.expand_icon = true
	btn.disabled = disabled
	btn.text = text + (" (Inventory Full)" if disabled else "")

	if icon != null:
		btn.icon = icon
		btn.add_theme_constant_override("icon_max_width", int(DRAFT_ICON_SIZE.x))

	_apply_tier_card_theme(btn, tier_key, disabled)
	return btn

func _build_tower_draft_button(tower: TowerData) -> Button:
	var label_text: String = tower.display_name if ("display_name" in tower and tower.display_name != "") else tower.resource_name
	var icon: Texture2D = tower.icon if ("icon" in tower and tower.icon != null) else null
	var btn := _make_draft_button(icon, label_text if label_text != "" else "Tower", _inventory_full, "common")

	btn.pressed.connect(func() -> void:
		if _inventory_full:
			return
		reward_chosen.emit(tower)
		close()
	)
	return btn

func open_path_choices(
	title: String,
	choices: Array[RunChoice],
	inventory_full: bool = false,
	on_close: Callable = Callable()
) -> void:
	_inventory_full = inventory_full
	_on_close_callback = on_close
	_on_drop_chosen = Callable()
	_rolled_entries.clear()
	_suppress_close_signal = false
	_in_reply_phase = false

	if dialogue_stage != null:
		_open_path_choices_via_dialogue_stage(title, choices)
		return

	_using_dialogue_stage = false
	_in_path_choice_phase = false
	_hide_dialogue()

	if title_label != null:
		title_label.text = title

	_clear_container(choices_container)

	if choices.is_empty():
		_add_info_row("No choices available.")
	else:
		for choice in choices:
			if choice == null:
				continue
			var btn := Button.new()
			var subtitle: String = choice.subtitle if "subtitle" in choice else ""
			btn.text = "%s — %s" % [choice.title, subtitle] if subtitle != "" else choice.title

			var outcome: ChoiceOutcome = choice.to_outcome() if choice.has_method("to_outcome") else null
			var eval_res: Dictionary = RunChoiceDirector.evaluate_outcome_availability(outcome, _option_context)
			var allowed: bool = bool(eval_res.get("allowed", true))
			var reason: String = str(eval_res.get("reason", ""))
			if not allowed:
				btn.disabled = true
				if reason != "":
					btn.text += " (%s)" % reason

			btn.pressed.connect(func() -> void:
				choice_chosen.emit(choice)
			)
			choices_container.add_child(btn)

	if close_button != null:
		close_button.visible = true
	visible = true

func _open_path_choices_via_dialogue_stage(title: String, choices: Array[RunChoice]) -> void:
	_using_dialogue_stage = true
	_in_path_choice_phase = true
	visible = false
	_hide_dialogue()
	_disconnect_stage_signals()

	var entries: Array[Dictionary] = []
	for choice in choices:
		if choice == null:
			continue
		var outcome: ChoiceOutcome = choice.to_outcome() if choice.has_method("to_outcome") else null
		var eval_res: Dictionary = RunChoiceDirector.evaluate_outcome_availability(outcome, _option_context)
		var allowed: bool = bool(eval_res.get("allowed", true))
		var reason: String = str(eval_res.get("reason", ""))
		var prompt: String = choice.title
		if choice.subtitle != "":
			prompt += " — %s" % choice.subtitle
		var tag := _formatter.build_outcome_tag(outcome) if outcome != null else ""
		entries.append({
			"option": choice,
			"prompt": prompt,
			"tag": tag,
			"enabled": allowed,
			"tooltip": reason,
			"is_reward": false,
		})

	dialogue_stage.choice_selected.connect(_on_stage_path_choice_selected)
	dialogue_stage.proceed_pressed.connect(_on_stage_proceed_pressed)
	dialogue_stage.stage_closed.connect(_on_stage_closed)

	dialogue_stage.open_sequence(PackedStringArray([title]), "", PackedStringArray(), false, "Confirm")
	if not entries.is_empty():
		dialogue_stage.set_choices(entries, true)

func open_choice_dialogue(choice: RunChoice, on_finished: Callable) -> void:
	open_choice_dialogue_with_options(choice, Callable(), on_finished)

func open_choice_dialogue_with_options(
	choice: RunChoice,
	on_option_selected: Callable,
	on_finished: Callable
) -> void:
	_active_choice = choice
	_on_option_selected = on_option_selected
	_on_dialogue_finished = on_finished
	_in_reply_phase = false
	_in_path_choice_phase = false
	_dialogue_index = 0
	_dialogue_lines = choice.dialogue_lines if choice != null else PackedStringArray()

	if dialogue_stage != null:
		_open_via_dialogue_stage(choice)
		return

	_using_dialogue_stage = false

	if choices_container != null:
		choices_container.visible = false
	_set_choices_visible(false)

	if close_button != null:
		close_button.visible = false

	if dialogue_panel != null:
		dialogue_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		dialogue_panel.visible = true

	if _dialogue_lines.is_empty():
		_show_options_or_finish()
	else:
		_render_dialogue_line()

func close_for_transition() -> void:
	_suppress_close_signal = true
	_on_close_callback = Callable()
	_on_drop_chosen = Callable()
	_rolled_entries.clear()
	_in_path_choice_phase = false
	_in_reply_phase = false
	_hide_dialogue()
	visible = false
	if _using_dialogue_stage and dialogue_stage != null:
		_using_dialogue_stage = false
		_disconnect_stage_signals()
		dialogue_stage.close_stage()

func close() -> void:
	var was_visible: bool = visible
	var was_stage: bool = _using_dialogue_stage
	_using_dialogue_stage = false
	_in_path_choice_phase = false
	_in_reply_phase = false
	_hide_dialogue()
	visible = false
	_active_choice = null
	_on_option_selected = Callable()
	_on_dialogue_finished = Callable()
	_on_drop_chosen = Callable()
	_rolled_entries.clear()

	if was_stage and dialogue_stage != null:
		_disconnect_stage_signals()
		dialogue_stage.close_stage()

	if (was_visible or was_stage) and not _suppress_close_signal:
		panel_closed.emit()
	_suppress_close_signal = false

	if _on_close_callback.is_valid():
		var cb: Callable = _on_close_callback
		_on_close_callback = Callable()
		cb.call()

func _rebuild_drop_cards() -> void:
	_clear_container(choices_container)
	var shown := 0

	for entry in _rolled_entries:
		shown += 1

		var kind := str(entry.get("kind", "drop")).to_lower()
		var tier_key := str(entry.get("tier", "common")).to_lower()
		var tier_tag := tier_key.to_upper()
		var label_text := str(entry.get("label", "Reward"))
		var count := maxi(1, int(entry.get("count", entry.get("quantity", 1))))
		var count_suffix := " x%d" % count if (kind == "ingredient" or kind == "apparatus") and count > 1 else ""
		var disabled := (kind == "tower" and _inventory_full)
		var icon := entry.get("icon", null) as Texture2D

		var btn := _make_draft_button(icon, "[%s] %s%s" % [tier_tag, label_text, count_suffix], disabled, tier_key)
		var picked := entry.duplicate(true)
		btn.pressed.connect(func() -> void:
			if btn.disabled:
				return
			var cb := _on_drop_chosen
			drop_reward_chosen.emit(picked)
			close()
			if cb.is_valid():
				cb.call(picked)
		)
		choices_container.add_child(btn)

	if shown == 0:
		_add_info_row("No rewards available.")

func _open_via_dialogue_stage(choice: RunChoice) -> void:
	_using_dialogue_stage = true
	visible = false
	_hide_dialogue()
	_disconnect_stage_signals()

	var speaker: String = choice.speaker if (choice != null and "speaker" in choice) else ""
	var formatted_lines := PackedStringArray()
	for raw_line in _dialogue_lines:
		formatted_lines.append(_formatter.format_tokens(raw_line, _option_context))
	if formatted_lines.is_empty() and choice != null:
		formatted_lines.append(choice.title)

	var entries: Array[Dictionary] = []
	if choice != null and not choice.dialogue_options.is_empty():
		for opt in choice.dialogue_options:
			if opt == null:
				continue
			var requires_alive: bool = bool(opt.requires_hero_alive) if "requires_hero_alive" in opt else false
			var outcome: ChoiceOutcome = opt.to_outcome(choice) if opt.has_method("to_outcome") else null
			var eval_res: Dictionary = RunChoiceDirector.evaluate_outcome_availability(outcome, _option_context)
			var allowed: bool = bool(eval_res.get("allowed", true))
			var reason: String = str(eval_res.get("reason", ""))
			if requires_alive and not _hero_alive_for_options:
				allowed = false
				reason = "Hero Downed" if reason == "" else "%s, Hero Downed" % reason

			var prompt_text: String = opt.label if ("label" in opt and opt.label != "") else "Option"
			entries.append(_formatter.build_choice_entry(opt, prompt_text, _option_context, allowed, reason, false))

	dialogue_stage.choice_selected.connect(_on_stage_option_selected)
	dialogue_stage.proceed_pressed.connect(_on_stage_proceed_pressed)
	dialogue_stage.stage_closed.connect(_on_stage_closed)

	dialogue_stage.open_sequence(formatted_lines, speaker, PackedStringArray(), entries.is_empty(), "Proceed")
	if not entries.is_empty():
		dialogue_stage.set_choices(entries, true)

func _on_stage_path_choice_selected(option: Variant, _index: int) -> void:
	var choice := option as RunChoice
	_in_path_choice_phase = false
	_disconnect_stage_signals()
	if choice != null:
		choice_chosen.emit(choice)
	else:
		close()

func _on_stage_option_selected(option: Variant, _index: int) -> void:
	if not (option is DialogueOption):
		return
	var opt: DialogueOption = option as DialogueOption
	if _on_option_selected.is_valid():
		_on_option_selected.call(opt)

	if "reply_lines" in opt and not opt.reply_lines.is_empty():
		_in_reply_phase = true
		var reply_speaker: String = opt.reply_speaker if ("reply_speaker" in opt and opt.reply_speaker != "") else (_reply_speaker if _reply_speaker != "" else "Hero")
		var formatted_reply := PackedStringArray()
		for raw_line in opt.reply_lines:
			formatted_reply.append(_formatter.format_tokens(raw_line, _option_context))
		dialogue_stage.clear_choices()
		dialogue_stage.open_sequence(formatted_reply, reply_speaker, PackedStringArray(), true, "Proceed")
	else:
		_finish_stage_dialogue()

func _on_stage_proceed_pressed() -> void:
	if _in_path_choice_phase:
		close()
		return
	_finish_stage_dialogue()

func _on_stage_closed() -> void:
	if not _using_dialogue_stage:
		return
	var was_path_choice := _in_path_choice_phase
	_using_dialogue_stage = false
	_in_path_choice_phase = false
	_in_reply_phase = false
	_disconnect_stage_signals()

	if was_path_choice:
		var cb_close: Callable = _on_close_callback
		_on_close_callback = Callable()
		if not _suppress_close_signal:
			panel_closed.emit()
		_suppress_close_signal = false
		if cb_close.is_valid():
			cb_close.call()
		return

	var finished_choice: RunChoice = _active_choice
	var cb: Callable = _on_dialogue_finished
	_active_choice = null
	_on_option_selected = Callable()
	_on_dialogue_finished = Callable()
	if cb.is_valid():
		cb.call(finished_choice)

func _finish_stage_dialogue() -> void:
	if dialogue_stage == null:
		_on_stage_closed()
		return
	_using_dialogue_stage = false
	_in_path_choice_phase = false
	_in_reply_phase = false
	_disconnect_stage_signals()
	dialogue_stage.close_stage()
	var finished_choice: RunChoice = _active_choice
	var cb: Callable = _on_dialogue_finished
	_active_choice = null
	_on_option_selected = Callable()
	_on_dialogue_finished = Callable()
	if cb.is_valid():
		cb.call(finished_choice)

func _disconnect_stage_signals() -> void:
	if dialogue_stage == null:
		return
	var cb_path := Callable(self, "_on_stage_path_choice_selected")
	var cb_choice := Callable(self, "_on_stage_option_selected")
	var cb_proceed := Callable(self, "_on_stage_proceed_pressed")
	var cb_closed := Callable(self, "_on_stage_closed")
	if dialogue_stage.choice_selected.is_connected(cb_path):
		dialogue_stage.choice_selected.disconnect(cb_path)
	if dialogue_stage.choice_selected.is_connected(cb_choice):
		dialogue_stage.choice_selected.disconnect(cb_choice)
	if dialogue_stage.proceed_pressed.is_connected(cb_proceed):
		dialogue_stage.proceed_pressed.disconnect(cb_proceed)
	if dialogue_stage.stage_closed.is_connected(cb_closed):
		dialogue_stage.stage_closed.disconnect(cb_closed)

func _roll_tower_drafts() -> Array[TowerData]:
	var pool: Array[TowerData] = []
	for t in tower_pool:
		if t != null:
			pool.append(t)
	pool.shuffle()
	var count: int = mini(maxi(1, draft_count), pool.size())
	var out: Array[TowerData] = []
	for i in range(count):
		out.append(pool[i])
	return out

func _render_dialogue_line() -> void:
	if speaker_label != null:
		if _in_reply_phase and _reply_speaker != "":
			speaker_label.text = _reply_speaker
		elif _active_choice != null and "speaker" in _active_choice and _active_choice.speaker != "":
			speaker_label.text = _active_choice.speaker
		else:
			speaker_label.text = ""

	if dialogue_label != null and _dialogue_index < _dialogue_lines.size():
		dialogue_label.text = _formatter.format_tokens(_dialogue_lines[_dialogue_index], _option_context)

	if options_container != null:
		options_container.visible = false
	if continue_button != null:
		continue_button.visible = true

func _on_continue_pressed() -> void:
	_dialogue_index += 1
	if _dialogue_index < _dialogue_lines.size():
		_render_dialogue_line()
		return

	if _in_reply_phase:
		_finish_dialogue()
	else:
		_show_options_or_finish()

func _show_options_or_finish() -> void:
	if _active_choice == null or _active_choice.dialogue_options.is_empty():
		_finish_dialogue()
		return

	if continue_button != null:
		continue_button.visible = false
	if options_container == null:
		_finish_dialogue()
		return

	_clear_container(options_container)
	options_container.visible = true

	for opt in _active_choice.dialogue_options:
		if opt == null:
			continue
		var btn := Button.new()
		btn.text = opt.label if "label" in opt and opt.label != "" else "Option"

		var requires_alive: bool = bool(opt.requires_hero_alive) if "requires_hero_alive" in opt else false
		if requires_alive and not _hero_alive_for_options:
			btn.disabled = true
			btn.text += " (Hero Downed)"

		var outcome: ChoiceOutcome = opt.to_outcome(_active_choice) if opt.has_method("to_outcome") else null
		var eval_res: Dictionary = RunChoiceDirector.evaluate_outcome_availability(outcome, _option_context)
		if not bool(eval_res.get("allowed", true)):
			btn.disabled = true
			var reason: String = str(eval_res.get("reason", ""))
			if reason != "":
				btn.text += " (%s)" % reason

		btn.pressed.connect(func() -> void:
			if _on_option_selected.is_valid():
				_on_option_selected.call(opt)
			if "reply_lines" in opt and not opt.reply_lines.is_empty():
				_in_reply_phase = true
				_dialogue_index = 0
				_dialogue_lines = opt.reply_lines
				_render_dialogue_line()
			else:
				_finish_dialogue()
		)
		options_container.add_child(btn)

func _finish_dialogue() -> void:
	var finished_choice: RunChoice = _active_choice
	var cb: Callable = _on_dialogue_finished
	_hide_dialogue()
	if cb.is_valid():
		cb.call(finished_choice)
	else:
		close()

func _hide_dialogue() -> void:
	if dialogue_panel != null:
		dialogue_panel.visible = false
	if options_container != null:
		_clear_container(options_container)
		options_container.visible = false
	_set_choices_visible(true)
	if choices_container != null:
		choices_container.visible = true

func _clear_container(box: Container) -> void:
	if box == null:
		return
	for c in box.get_children():
		c.queue_free()

func _add_info_row(text: String) -> void:
	if choices_container == null:
		return
	var lbl := Label.new()
	lbl.text = text
	choices_container.add_child(lbl)

func _set_choices_visible(show_choices: bool) -> void:
	if choices_container == null:
		return
	choices_container.visible = show_choices
	var parent_scroll := choices_container.get_parent() as ScrollContainer
	if parent_scroll != null:
		parent_scroll.visible = show_choices
