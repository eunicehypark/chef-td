## Presentation control for multi-line dialogue sequences, portraits, choice rows, and proceed/confirm gating.
class_name DialogueStage
extends Control

## Emitted when advancing to [param line_index] in the current sequence.
signal line_continued(line_index: int)
## Emitted when a non-reward choice row is confirmed or selected.
signal choice_selected(option: Variant, index: int)
## Emitted when an inline reward choice row is confirmed or selected.
signal inline_reward_selected(reward: Variant, index: int)
## Emitted when the stage proceed action triggers without a pending choice confirmation.
signal proceed_pressed()
## Emitted after [method close_stage] hides the control.
signal stage_closed()

## Current button state machine driving the primary proceed/confirm control.
enum ActionMode { CONTINUE_LINE, CONFIRM_CHOICE, PROCEED_STAGE }

## Optional scene instantiated for each choice row before falling back to a programmatic row.
@export var choice_row_scene: PackedScene
## Enables BBCode rendering across dialogue body and choice labels.
@export var use_bbcode: bool = true
## Dims the non-speaking portrait when both hero and NPC portraits are visible.
@export var dim_inactive_portrait: bool = true
## Requires selecting a row and pressing Proceed/Confirm before emitting choice signals.
@export var confirm_choices_with_proceed: bool = true
## Hides the legacy inline continue button in favor of the shared proceed control.
@export var hide_legacy_continue_button: bool = true

@export var hero_portrait_path: NodePath = ^"TopPortraits/HeroPortrait"
@export var npc_portrait_path: NodePath = ^"TopPortraits/NpcPortrait"
@export var speaker_label_path: NodePath = ^"Panel/VBox/SpeakerLabel"
@export var body_label_path: NodePath = ^"Panel/VBox/BodyBox/BodyLabel"
@export var continue_button_path: NodePath = ^"Panel/VBox/BodyBox/ContinueButton"
@export var choices_container_path: NodePath = ^"Panel/VBox/ScrollContainer/ChoicesContainer"
@export var proceed_button_path: NodePath = ^"ProceedRow/ProceedButton"

## Formatter used for fallback option tags and BBCode synchronization.
var formatter: DialogueFormatter = DialogueFormatter.new()

var _hero_portrait: TextureRect
var _npc_portrait: TextureRect
var _speaker_label: Label
var _body_label: Control
var _continue_button: BaseButton
var _choices_container: VBoxContainer
var _proceed_button: BaseButton

var _lines: PackedStringArray = PackedStringArray()
var _speakers: PackedStringArray = PackedStringArray()
var _line_index: int = 0
var _sequence_generation: int = 0
var _hero_id: StringName = &"hero"
var _tag_formatter: Callable = Callable()

var _choice_rows: Array[DialogueChoiceRow] = []
var _choice_is_reward: Array[bool] = []
var _selected_choice_index: int = -1
var _allow_proceed_with_choices: bool = false
var _proceed_label_override: String = ""
var _proceed_locked_by_caller: bool = false

## Syncs formatter settings, caches scene nodes, and connects action buttons.
func _ready() -> void:
	# The scene is present from startup, but dialogue should only appear after
	# open_sequence() resolves its first line (or another explicit open call).
	visible = false
	formatter.use_bbcode = use_bbcode
	_cache_nodes()
	if _continue_button != null and not _continue_button.pressed.is_connected(_on_continue_pressed):
		_continue_button.pressed.connect(_on_continue_pressed)
	if _proceed_button != null and not _proceed_button.pressed.is_connected(_on_proceed_pressed):
		_proceed_button.pressed.connect(_on_proceed_pressed)
	_sync_action_button()

## Sets a custom callable `(option) -> String` used to generate choice tags when an entry omits one.
func set_tag_formatter(cb: Callable) -> void:
	_tag_formatter = cb

## Assigns hero and NPC portrait textures and updates visibility.
func set_portraits(hero_tex: Texture2D, npc_tex: Texture2D, hero_id: StringName = &"hero") -> void:
	_cache_nodes()
	_hero_id = hero_id
	if _hero_portrait != null:
		_hero_portrait.texture = hero_tex
		_hero_portrait.visible = hero_tex != null
	if _npc_portrait != null:
		_npc_portrait.texture = npc_tex
		_npc_portrait.visible = npc_tex != null

## Opens a dialogue sequence with optional per-line speakers and proceed gating.
func open_sequence(
	lines: PackedStringArray,
	speaker: String = "",
	speakers: PackedStringArray = PackedStringArray(),
	allow_proceed_during_choices: bool = false,
	proceed_text: String = "Proceed"
) -> void:
	formatter.use_bbcode = use_bbcode
	_cache_nodes()
	_lines = PackedStringArray()
	_speakers = PackedStringArray()
	_line_index = 0
	_allow_proceed_with_choices = allow_proceed_during_choices
	_proceed_label_override = proceed_text
	_proceed_locked_by_caller = false
	clear_choices()
	visible = false
	_sequence_generation += 1
	_resolve_sequence(lines, speakers, speaker, _sequence_generation)

func _resolve_sequence(lines: PackedStringArray, speakers: PackedStringArray, default_speaker: String, generation: int) -> void:
	var resolved: Dictionary = await DialogueManagerAdapter.resolve_sequence(lines, speakers, default_speaker)
	if generation != _sequence_generation or not is_inside_tree():
		return
	_lines = resolved.get("lines", PackedStringArray())
	_speakers = resolved.get("speakers", PackedStringArray())
	_line_index = 0
	visible = true
	_render_current_line(default_speaker)

## Updates the speaker label, body text, and portrait focus for the active line.
func set_body_text(text: String, speaker: String = "") -> void:
	_cache_nodes()
	if _speaker_label != null:
		_speaker_label.text = speaker
		_speaker_label.visible = speaker.strip_edges() != ""
	if _body_label is RichTextLabel:
		var rtl: RichTextLabel = _body_label as RichTextLabel
		rtl.bbcode_enabled = use_bbcode
		rtl.text = text
	elif _body_label is Label:
		var lbl: Label = _body_label as Label
		lbl.text = _strip_bbcode(text) if not use_bbcode else text
	_update_portrait_focus(speaker)

## Populates selectable [DialogueChoiceRow] entries and resolves missing tags via formatter callbacks.
func set_choices(entries: Array[Dictionary], lock_proceed: bool = true) -> void:
	formatter.use_bbcode = use_bbcode
	_cache_nodes()
	clear_choices()
	if _choices_container == null:
		return

	_selected_choice_index = -1
	_proceed_locked_by_caller = lock_proceed
	_allow_proceed_with_choices = not lock_proceed

	for i in range(entries.size()):
		var entry: Dictionary = entries[i]
		var opt: Variant = entry.get("option", null)
		var prompt: String = str(entry.get("prompt", ""))
		var tag: String = str(entry.get("tag", ""))
		if tag == "" and opt != null:
			if _tag_formatter.is_valid():
				tag = str(_tag_formatter.call(opt))
			elif formatter != null:
				tag = formatter.build_option_tag(opt)
		var enabled: bool = bool(entry.get("enabled", true))
		var tooltip_txt: String = str(entry.get("tooltip", ""))
		var is_reward: bool = bool(entry.get("is_reward", false))

		var row: DialogueChoiceRow = _create_choice_row()
		if row == null:
			continue
		_choices_container.add_child(row)
		row.setup(opt, i, prompt, tag, enabled, tooltip_txt, use_bbcode)
		_choice_rows.append(row)
		_choice_is_reward.append(is_reward)

		var row_idx := i
		row.selected.connect(func(o: Variant, idx: int) -> void:
			_on_choice_row_pressed(o, idx if idx >= 0 else row_idx)
		)

	_apply_choice_highlight()
	_sync_action_button()

## Removes all active choice rows and resets selection state.
func clear_choices() -> void:
	_choice_rows.clear()
	_choice_is_reward.clear()
	_selected_choice_index = -1
	if _choices_container == null:
		return
	for child in _choices_container.get_children():
		child.queue_free()
	_sync_action_button()

## Updates whether proceeding is locked by the caller and optionally overrides the button label.
func set_proceed_enabled(enabled: bool, label_text: String = "") -> void:
	_cache_nodes()
	_proceed_locked_by_caller = not enabled
	if label_text != "":
		_proceed_label_override = label_text
	_sync_action_button()

## Clears dialogue state, hides the stage, and emits [signal stage_closed].
func close_stage() -> void:
	clear_choices()
	_lines = PackedStringArray()
	_speakers = PackedStringArray()
	_line_index = 0
	_selected_choice_index = -1
	_allow_proceed_with_choices = false
	_proceed_locked_by_caller = false
	visible = false
	stage_closed.emit()

func _get_action_mode() -> ActionMode:
	if not _choice_rows.is_empty():
		return ActionMode.CONFIRM_CHOICE
	if _has_more_lines():
		return ActionMode.CONTINUE_LINE
	return ActionMode.PROCEED_STAGE

func _has_more_lines() -> bool:
	return (_line_index + 1) < _lines.size()

func _sync_action_button() -> void:
	if _continue_button != null:
		_continue_button.visible = false if hide_legacy_continue_button else _has_more_lines()

	if _proceed_button == null:
		return

	var parent_row := _proceed_button.get_parent() as CanvasItem
	if parent_row != null and parent_row != self:
		parent_row.visible = true
	_proceed_button.visible = true

	var btn := _proceed_button as Button
	match _get_action_mode():
		ActionMode.CONTINUE_LINE:
			_proceed_button.disabled = false
			if btn != null:
				btn.text = "Continue"
		ActionMode.CONFIRM_CHOICE:
			var has_selection := _selected_choice_index >= 0
			if confirm_choices_with_proceed:
				_proceed_button.disabled = not has_selection and not _allow_proceed_with_choices
				if btn != null:
					if has_selection:
						btn.text = "Confirm" if _proceed_label_override == "" or _proceed_label_override == "Proceed" else _proceed_label_override
					else:
						btn.text = _proceed_label_override if _proceed_label_override != "" else "Proceed"
			else:
				_proceed_button.disabled = _proceed_locked_by_caller
				if btn != null and _proceed_label_override != "":
					btn.text = _proceed_label_override
		ActionMode.PROCEED_STAGE:
			_proceed_button.disabled = _proceed_locked_by_caller
			if btn != null and _proceed_label_override != "":
				btn.text = _proceed_label_override

func _on_choice_row_pressed(option: Variant, index: int) -> void:
	if index < 0 or index >= _choice_rows.size():
		return
	var is_reward := _choice_is_reward[index] if index < _choice_is_reward.size() else false

	if not confirm_choices_with_proceed:
		_emit_choice(option, index, is_reward)
		return

	_selected_choice_index = index
	_apply_choice_highlight()
	_sync_action_button()

func _emit_choice(option: Variant, index: int, is_reward: bool) -> void:
	if is_reward:
		inline_reward_selected.emit(option, index)
	else:
		choice_selected.emit(option, index)

func _apply_choice_highlight() -> void:
	for i in range(_choice_rows.size()):
		var row := _choice_rows[i]
		if row == null or not is_instance_valid(row):
			continue
		var is_selected := (i == _selected_choice_index)
		if row.modulate.a < 0.75:
			continue
		row.modulate = Color(1.0, 0.96, 0.75, 1.0) if is_selected else Color(1.0, 1.0, 1.0, 1.0)
		var btn := row.get_node_or_null(^"SelectButton") as BaseButton
		if btn != null and btn is Button:
			(btn as Button).button_pressed = is_selected

func _render_current_line(fallback_speaker: String) -> void:
	if _lines.is_empty():
		set_body_text("", fallback_speaker)
		_sync_action_button()
		return
	_line_index = clampi(_line_index, 0, _lines.size() - 1)
	var speaker: String = fallback_speaker
	if _line_index < _speakers.size() and _speakers[_line_index].strip_edges() != "":
		speaker = _speakers[_line_index]
	set_body_text(_lines[_line_index], speaker)
	_sync_action_button()

func _on_continue_pressed() -> void:
	if _has_more_lines():
		_line_index += 1
		var speaker: String = _speaker_label.text if _speaker_label != null else ""
		_render_current_line(speaker)
		line_continued.emit(_line_index)

func _on_proceed_pressed() -> void:
	match _get_action_mode():
		ActionMode.CONFIRM_CHOICE:
			if confirm_choices_with_proceed and _selected_choice_index >= 0 and _selected_choice_index < _choice_rows.size():
				var idx := _selected_choice_index
				var row := _choice_rows[idx]
				var is_reward := _choice_is_reward[idx] if idx < _choice_is_reward.size() else false
				var opt: Variant = row.option if row != null and is_instance_valid(row) else null
				_selected_choice_index = -1
				_emit_choice(opt, idx, is_reward)
				return
			proceed_pressed.emit()
		ActionMode.CONTINUE_LINE:
			_on_continue_pressed()
		ActionMode.PROCEED_STAGE:
			proceed_pressed.emit()

func _update_portrait_focus(speaker: String) -> void:
	if not dim_inactive_portrait:
		return
	var lower: String = speaker.strip_edges().to_lower()
	var hero_speaking: bool = lower == "hero" or (String(_hero_id).to_lower() != "" and lower == String(_hero_id).to_lower())
	var npc_speaking: bool = lower != "" and not hero_speaking

	if _hero_portrait != null and _hero_portrait.visible:
		_hero_portrait.modulate = Color(1.0, 1.0, 1.0, 1.0) if hero_speaking or not npc_speaking else Color(0.55, 0.55, 0.55, 0.85)
	if _npc_portrait != null and _npc_portrait.visible:
		_npc_portrait.modulate = Color(1.0, 1.0, 1.0, 1.0) if npc_speaking or not hero_speaking else Color(0.55, 0.55, 0.55, 0.85)

func _create_choice_row() -> DialogueChoiceRow:
	if choice_row_scene != null:
		var inst: Node = choice_row_scene.instantiate()
		if inst is DialogueChoiceRow:
			return inst as DialogueChoiceRow
		if inst != null:
			inst.queue_free()

	var fallback := DialogueChoiceRow.new()
	fallback.custom_minimum_size = Vector2(0, 36)
	fallback.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var btn := Button.new()
	btn.name = "SelectButton"
	btn.flat = true
	btn.toggle_mode = true
	btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fallback.add_child(btn)

	var hbox := HBoxContainer.new()
	hbox.name = "HBoxContainer"
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 12)
	fallback.add_child(hbox)

	var prompt: Control
	if use_bbcode:
		var rtl := RichTextLabel.new()
		rtl.bbcode_enabled = true
		rtl.fit_content = true
		rtl.scroll_active = false
		prompt = rtl
	else:
		var lbl := Label.new()
		prompt = lbl
	prompt.name = "PromptLabel"
	prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(prompt)

	var tag: Control
	if use_bbcode:
		var tag_rtl := RichTextLabel.new()
		tag_rtl.bbcode_enabled = true
		tag_rtl.fit_content = true
		tag_rtl.scroll_active = false
		tag_rtl.autowrap_mode = TextServer.AUTOWRAP_OFF
		tag = tag_rtl
	else:
		var tag_lbl := Label.new()
		tag = tag_lbl
	tag.name = "TagLabel"
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(tag)

	return fallback

func _strip_bbcode(text: String) -> String:
	var regex := RegEx.new()
	regex.compile("\\[/?[^\\]]+\\]")
	return regex.sub(text, "", true)

func _cache_nodes() -> void:
	if _hero_portrait == null and hero_portrait_path != NodePath():
		_hero_portrait = get_node_or_null(hero_portrait_path) as TextureRect
	if _npc_portrait == null and npc_portrait_path != NodePath():
		_npc_portrait = get_node_or_null(npc_portrait_path) as TextureRect
	if _speaker_label == null and speaker_label_path != NodePath():
		_speaker_label = get_node_or_null(speaker_label_path) as Label
	if _body_label == null and body_label_path != NodePath():
		_body_label = get_node_or_null(body_label_path) as Control
	if _continue_button == null and continue_button_path != NodePath():
		_continue_button = get_node_or_null(continue_button_path) as BaseButton
	if _choices_container == null and choices_container_path != NodePath():
		_choices_container = get_node_or_null(choices_container_path) as VBoxContainer
	if _proceed_button == null and proceed_button_path != NodePath():
		_proceed_button = get_node_or_null(proceed_button_path) as BaseButton
