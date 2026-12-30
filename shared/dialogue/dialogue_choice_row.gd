## Selectable row control displaying a dialogue choice prompt, optional effect tag, and toggle button.
class_name DialogueChoiceRow
extends PanelContainer

## Emitted when the row's selection button is pressed.
signal selected(option: Variant, row_index: int)

@export var prompt_label_path: NodePath = ^"HBoxContainer/PromptLabel"
@export var tag_label_path: NodePath = ^"HBoxContainer/TagLabel"
@export var button_path: NodePath = ^"SelectButton"

## Payload associated with this row (typically a [DialogueOption] or [RunChoice]).
var option: Variant = null
## Zero-based index of this row within the parent [DialogueStage].
var row_index: int = -1

var _prompt_label: Control
var _tag_label: Control
var _select_button: BaseButton

## Caches child controls and connects the selection button signal.
func _ready() -> void:
	_cache_nodes()
	if _select_button != null and not _select_button.pressed.is_connected(_on_button_pressed):
		_select_button.pressed.connect(_on_button_pressed)

## Configures the row's payload, prompt, tag, enabled state, tooltip, and BBCode handling.
func setup(
	p_option: Variant,
	index: int,
	prompt_text: String,
	tag_text: String = "",
	enabled: bool = true,
	tooltip_text_override: String = "",
	use_bbcode: bool = false
) -> void:
	option = p_option
	row_index = index
	_cache_nodes()

	if _prompt_label is RichTextLabel:
		var rtl := _prompt_label as RichTextLabel
		rtl.bbcode_enabled = use_bbcode
		rtl.text = prompt_text
	elif _prompt_label is Label:
		(_prompt_label as Label).text = _strip_bbcode(prompt_text) if not use_bbcode else prompt_text

	var has_tag := tag_text.strip_edges() != ""
	if _tag_label is RichTextLabel:
		var tag_rtl := _tag_label as RichTextLabel
		tag_rtl.bbcode_enabled = use_bbcode
		tag_rtl.text = tag_text
		tag_rtl.visible = has_tag
	elif _tag_label is Label:
		var tag_lbl := _tag_label as Label
		tag_lbl.text = _strip_bbcode(tag_text) if not use_bbcode else tag_text
		tag_lbl.visible = has_tag

	if _select_button != null:
		_select_button.disabled = not enabled
		_select_button.tooltip_text = tooltip_text_override
	tooltip_text = tooltip_text_override
	modulate = Color(1.0, 1.0, 1.0, 1.0) if enabled else Color(0.65, 0.65, 0.65, 0.85)

func _strip_bbcode(text: String) -> String:
	var regex := RegEx.new()
	regex.compile("\\[/?[^\\]]+\\]")
	return regex.sub(text, "", true)

func _on_button_pressed() -> void:
	selected.emit(option, row_index)

func _cache_nodes() -> void:
	if _prompt_label == null and prompt_label_path != NodePath():
		_prompt_label = get_node_or_null(prompt_label_path) as Control
	if _tag_label == null and tag_label_path != NodePath():
		_tag_label = get_node_or_null(tag_label_path) as Control
	if _select_button == null and button_path != NodePath():
		_select_button = get_node_or_null(button_path) as BaseButton

	var hbox := get_node_or_null(^"HBoxContainer") as Control
	if hbox != null:
		hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ctrl in [_prompt_label, _tag_label]:
		if ctrl != null:
			ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
