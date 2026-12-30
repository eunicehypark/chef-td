class_name UnitTooltipController
extends Node

signal hovered_unit_changed(unit: Unit)

@export var default_hover_radius: float = 44.0
@export var highlight_modulate: Color = Color(1.22, 1.22, 1.12, 1.0)
@export var invalid_feed_highlight_color: Color = Color(1.0, 0.20, 0.16, 0.72)

var _main: Node2D
var _hud: CanvasLayer
var _is_blocked: Callable = Callable()
var _feed_target_is_valid: Callable = Callable()

var _tooltip: PanelContainer
var _tooltip_label: Label
var _hovered_unit: Unit = null
var _highlighted_unit: Unit = null
var _saved_modulate: Color = Color.WHITE
var _has_saved_modulate: bool = false

func setup(
	main: Node2D,
	hud: CanvasLayer,
	is_blocked: Callable = Callable(),
	feed_target_is_valid: Callable = Callable()
) -> void:
	_main = main
	_hud = hud
	_is_blocked = is_blocked
	_feed_target_is_valid = feed_target_is_valid
	_ensure_tooltip()

func tick() -> void:
	if _tooltip == null or not is_instance_valid(_tooltip):
		return
	if _main == null or not is_instance_valid(_main):
		_set_hovered_unit(null)
		hide_tooltip()
		return
	if _is_blocked.is_valid() and bool(_is_blocked.call()):
		_set_hovered_unit(null)
		hide_tooltip()
		return

	var mouse_world: Vector2 = _main.get_global_mouse_position()
	var best_unit: Unit = _find_hovered_unit(mouse_world)
	if best_unit == null:
		_set_hovered_unit(null)
		hide_tooltip()
		return

	_set_hovered_unit(best_unit)
	_tooltip_label.text = _build_compact_summary(best_unit)

	var viewport_pos: Vector2 = _main.get_viewport().get_canvas_transform() * best_unit.global_position
	var tooltip_size: Vector2 = _tooltip.get_combined_minimum_size()
	var target_pos: Vector2 = viewport_pos + Vector2(18.0, -tooltip_size.y - 12.0)

	var vp_size: Vector2 = _main.get_viewport_rect().size
	target_pos.x = clampf(target_pos.x, 8.0, maxf(8.0, vp_size.x - tooltip_size.x - 8.0))
	target_pos.y = clampf(target_pos.y, 8.0, maxf(8.0, vp_size.y - tooltip_size.y - 8.0))

	_tooltip.position = target_pos
	_tooltip.visible = true

func hide_tooltip() -> void:
	_set_hovered_unit(null)
	if _tooltip != null and is_instance_valid(_tooltip):
		_tooltip.visible = false

func get_hovered_unit() -> Unit:
	return _hovered_unit

## Resolves the unit currently under [param world_pos], refreshing hover state synchronously.
func get_unit_at_world(world_pos: Vector2) -> Unit:
	if _is_blocked.is_valid() and bool(_is_blocked.call()):
		_set_hovered_unit(null)
		return null
	var unit := _find_hovered_unit(world_pos)
	_set_hovered_unit(unit)
	return unit

func _set_hovered_unit(unit: Unit) -> void:
	var valid_unit: Unit = unit if (unit != null and is_instance_valid(unit) and unit.is_inside_tree()) else null
	if _hovered_unit == valid_unit:
		_refresh_highlight()
		return

	_clear_highlight()
	_hovered_unit = valid_unit
	if _hovered_unit != null:
		_apply_highlight(_hovered_unit)

	hovered_unit_changed.emit(_hovered_unit)

func _refresh_highlight() -> void:
	if _highlighted_unit == null or not is_instance_valid(_highlighted_unit):
		return
	if _highlighted_unit.has_method("set_hover_highlighted"):
		_highlighted_unit.call("set_hover_highlighted", true, _get_highlight_color(_highlighted_unit))

func _get_highlight_color(unit: Unit) -> Color:
	if _feed_target_is_valid.is_valid() and not bool(_feed_target_is_valid.call(unit)):
		return invalid_feed_highlight_color
	return Color(0, 0, 0, 0)

func _apply_highlight(unit: Unit) -> void:
	_highlighted_unit = unit
	if not unit.tree_exiting.is_connected(_on_highlighted_unit_exiting):
		unit.tree_exiting.connect(_on_highlighted_unit_exiting)

	if unit.has_method("set_hover_highlighted"):
		unit.call("set_hover_highlighted", true, _get_highlight_color(unit))
		return

	var visual: CanvasItem = unit.get_node_or_null("Body") as CanvasItem
	if visual == null:
		visual = unit
	_saved_modulate = visual.modulate
	_has_saved_modulate = true
	visual.modulate = Color(
		_saved_modulate.r * highlight_modulate.r,
		_saved_modulate.g * highlight_modulate.g,
		_saved_modulate.b * highlight_modulate.b,
		_saved_modulate.a
	)

func _clear_highlight() -> void:
	if _highlighted_unit != null and is_instance_valid(_highlighted_unit):
		if _highlighted_unit.tree_exiting.is_connected(_on_highlighted_unit_exiting):
			_highlighted_unit.tree_exiting.disconnect(_on_highlighted_unit_exiting)

		if _highlighted_unit.has_method("set_hover_highlighted"):
			_highlighted_unit.call("set_hover_highlighted", false)
		elif _has_saved_modulate:
			var visual: CanvasItem = _highlighted_unit.get_node_or_null("Body") as CanvasItem
			if visual == null:
				visual = _highlighted_unit
			visual.modulate = _saved_modulate

	_highlighted_unit = null
	_has_saved_modulate = false

func _on_highlighted_unit_exiting() -> void:
	_clear_highlight()
	_hovered_unit = null
	hide_tooltip()
	hovered_unit_changed.emit(null)

func _ensure_tooltip() -> void:
	if _tooltip != null and is_instance_valid(_tooltip):
		return
	if _hud == null or not is_instance_valid(_hud):
		return

	_tooltip = PanelContainer.new()
	_tooltip.name = "UnitStatsTooltip"
	_tooltip.visible = false
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.z_index = 50

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_tooltip.add_child(margin)

	_tooltip_label = Label.new()
	_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_tooltip_label)

	_hud.add_child(_tooltip)

func _find_hovered_unit(mouse_world: Vector2) -> Unit:
	var best: Unit = null
	var best_score: float = INF

	for node in get_tree().get_nodes_in_group(&"units"):
		var unit := node as Unit
		if unit == null or not is_instance_valid(unit) or not unit.is_inside_tree():
			continue
		if not unit.hoverable or not unit.is_visible_in_tree():
			continue

		var radius: float = unit.hover_radius if unit.hover_radius > 0.0 else default_hover_radius
		var dist: float = mouse_world.distance_to(unit.global_position)
		if dist > radius:
			continue

		var priority_bias: float = -12.0 if (unit is Hero or unit is Enemy) else 0.0
		var score: float = dist + priority_bias
		if score < best_score:
			best_score = score
			best = unit

	return best

## Keeps the world tooltip fast to scan; deeper explanation lives in the
## persistent inspector's hoverable stat cards.
func _build_compact_summary(unit: Unit) -> String:
	if unit == null:
		return ""
	var name_text := unit.unit_name if unit.unit_name != "" else String(unit.name)
	var role := "Hero" if unit is Hero else ("Tower" if unit is Tower else ("Enemy" if unit is Enemy else "Ally"))
	var hp_max := float(unit.stats.max_hp) if unit.stats != null else unit.hp
	var stats_line := "HP %d/%d" % [roundi(unit.hp), roundi(hp_max)]
	if unit.stats != null:
		var type_text := "MAG" if unit.stats.default_damage_type == UnitStats.DamageType.MAGIC else "ATK"
		var damage := unit.stats.magic_damage if unit.stats.default_damage_type == UnitStats.DamageType.MAGIC else unit.stats.attack_damage
		stats_line += "   %s %d   RNG %d" % [type_text, damage, roundi(unit.stats.attack_range)]
	var lines := PackedStringArray(["%s — %s" % [name_text, role], stats_line])
	if unit.osmosis_shield > 0.0:
		lines.append("Shield %d" % roundi(unit.osmosis_shield))
	if unit.is_frozen:
		lines.append("FROZEN")
	if _feed_target_is_valid.is_valid() and not bool(_feed_target_is_valid.call(unit)):
		lines.append("Feed target: cannot eat")
	lines.append("Right-click for details")
	return "\n".join(lines)
