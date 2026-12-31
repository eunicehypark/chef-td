## Adds a small brightness lift while a tooltip-bearing control is hovered.
class_name TooltipHoverFeedback
extends RefCounted

static func attach(control: Control, tooltip_override: String = "") -> void:
	if control == null or not is_instance_valid(control) or control.has_meta(&"tooltip_hover_feedback"):
		return
	if tooltip_override.strip_edges() == "" and control.tooltip_text.strip_edges() == "":
		return
	control.set_meta(&"tooltip_hover_feedback", true)
	control.mouse_entered.connect(func() -> void:
		if is_instance_valid(control):
			control.self_modulate = Color(1.22, 1.22, 1.22, 1.0)
	)
	control.mouse_exited.connect(func() -> void:
		if is_instance_valid(control):
			control.self_modulate = Color.WHITE
	)
