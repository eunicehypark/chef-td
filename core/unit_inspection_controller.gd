class_name UnitInspectionController
extends RefCounted

const PEARLY_STACK_DISH: DishData = preload("res://cooking/dishes/pearly_crunchy_shrimp.tres")

var _hud: UIHud = null
var _fallback_portrait: Texture2D = null
var _portrait_resolver: Callable = Callable()
var _inspected_unit: Unit = null

func setup(hud: UIHud, fallback_portrait: Texture2D = null, portrait_resolver: Callable = Callable()) -> void:
	_hud = hud
	_fallback_portrait = fallback_portrait
	_portrait_resolver = portrait_resolver

func set_hud(hud: UIHud) -> void:
	_hud = hud

func set_fallback_portrait(portrait: Texture2D) -> void:
	_fallback_portrait = portrait

func inspect_unit(unit: Unit) -> void:
	if unit == null or not is_instance_valid(unit):
		clear()
		return
	if _inspected_unit != unit:
		unbind_unit()
		_inspected_unit = unit
		_connect_unit_signals(unit)
	refresh()

func clear() -> void:
	unbind_unit()
	if _hud != null and is_instance_valid(_hud):
		_hud.clear_unit_inspection()

func refresh() -> void:
	if _inspected_unit == null or not is_instance_valid(_inspected_unit):
		clear()
		return
	apply_unit_data(_build_inspect_data(_inspected_unit))

func apply_unit_data(unit_data: Dictionary) -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	if unit_data.is_empty():
		clear()
		return

	var raw_portrait: Variant = unit_data.get("portrait", null)
	var portrait_tex: Texture2D = raw_portrait as Texture2D if raw_portrait is Texture2D else null
	_hud.show_unit_inspection(
		str(unit_data.get("name", "Unit")),
		str(unit_data.get("meta", "")),
		str(unit_data.get("stats", "")),
		portrait_tex
	)
	if _hud.has_method("show_unit_inspection_panel"):
		_hud.call("show_unit_inspection_panel", unit_data)

	if _hud.has_method("show_unit_inspection_bars") and unit_data.has("max_hp"):
		_hud.call(
			"show_unit_inspection_bars",
			float(unit_data.get("hp", 0.0)),
			float(unit_data.get("max_hp", 0.0)),
			float(unit_data.get("resource", 0.0)),
			float(unit_data.get("max_resource", 0.0)),
			str(unit_data.get("resource_name", "Resource")),
			float(unit_data.get("shield", 0.0)),
			unit_data.get("resource_color", Color(0.05, 0.35, 0.95, 0.95))
		)

func unbind_unit() -> void:
	if _inspected_unit != null and is_instance_valid(_inspected_unit):
		if _inspected_unit.has_signal(&"hp_changed") and _inspected_unit.is_connected(&"hp_changed", _on_unit_hp_changed):
			_inspected_unit.disconnect(&"hp_changed", _on_unit_hp_changed)
		if _inspected_unit is Hero:
			var hero := _inspected_unit as Hero
			if hero.has_signal(&"resource_changed") and hero.is_connected(&"resource_changed", _on_hero_resource_changed):
				hero.disconnect(&"resource_changed", _on_hero_resource_changed)
			if hero.has_signal(&"unit_resource_changed") and hero.is_connected(&"unit_resource_changed", _on_hero_unit_resource_changed):
				hero.disconnect(&"unit_resource_changed", _on_hero_unit_resource_changed)
		if _inspected_unit.tree_exiting.is_connected(_on_unit_exiting):
			_inspected_unit.tree_exiting.disconnect(_on_unit_exiting)
		if _inspected_unit.shield_changed.is_connected(_on_unit_shield_changed):
			_inspected_unit.shield_changed.disconnect(_on_unit_shield_changed)
	_inspected_unit = null

func _connect_unit_signals(unit: Unit) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	if unit.has_signal(&"hp_changed") and not unit.is_connected(&"hp_changed", _on_unit_hp_changed):
		unit.connect(&"hp_changed", _on_unit_hp_changed)
	if unit is Hero:
		var hero := unit as Hero
		if hero.has_signal(&"resource_changed") and not hero.is_connected(&"resource_changed", _on_hero_resource_changed):
			hero.connect(&"resource_changed", _on_hero_resource_changed)
		if hero.has_signal(&"unit_resource_changed") and not hero.is_connected(&"unit_resource_changed", _on_hero_unit_resource_changed):
			hero.connect(&"unit_resource_changed", _on_hero_unit_resource_changed)
	if not unit.shield_changed.is_connected(_on_unit_shield_changed):
		unit.shield_changed.connect(_on_unit_shield_changed)
	if not unit.tree_exiting.is_connected(_on_unit_exiting):
		unit.tree_exiting.connect(_on_unit_exiting)

func _on_unit_hp_changed(_current: float, _max_hp: float) -> void:
	refresh()

func _on_hero_resource_changed(_current: float, _max_val: float, _res_name: String) -> void:
	refresh()

func _on_hero_unit_resource_changed(_current: float, _max_val: float = 0.0, _res_name: String = "") -> void:
	refresh()

func _on_unit_shield_changed(_amount: float) -> void:
	refresh()

func _on_unit_exiting() -> void:
	clear()

func _build_inspect_data(unit: Unit) -> Dictionary:
	var display_name := unit.unit_name.strip_edges() if unit.unit_name.strip_edges() != "" else String(unit.name)
	var max_hp_val := float(unit.stats.max_hp) if unit.stats != null else unit.hp
	var unit_portrait: Texture2D = null
	if unit is Hero:
		if _portrait_resolver.is_valid():
			var resolved: Variant = _portrait_resolver.call(unit)
			if resolved is Texture2D:
				unit_portrait = resolved as Texture2D
		if unit_portrait == null:
			unit_portrait = _fallback_portrait

	var meta_label := "Ally"
	if unit is Hero:
		meta_label = "Hero"
	elif unit is Tower:
		meta_label = "Tower"
	elif unit is Enemy:
		meta_label = "Enemy"

	var data := {
		"name": display_name,
		"meta": meta_label,
		"stats": unit.get_hover_summary(),
		"portrait": unit_portrait,
		"hp": unit.hp,
		"max_hp": max_hp_val,
		"resource": 0.0,
		"max_resource": 0.0,
		"resource_name": "Resource",
		"shield": unit.osmosis_shield,
		"resource_color": unit.resource_bar_color,
		"stat_entries": _build_stat_entries(unit),
		"status_entries": _build_status_entries(unit),
		"details": _build_details(unit),
	}
	if unit.stats != null and unit.stats.max_resource > 0.0:
		data["resource"] = unit.unit_resource
		data["max_resource"] = float(unit.stats.max_resource)
		data["resource_name"] = str(unit.stats.unit_resource_name)
	return data

func _build_stat_entries(unit: Unit) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if unit == null or unit.stats == null:
		return out
	var stats := unit.stats
	var interval := unit.attack_interval
	if unit is Tower:
		interval = (unit as Tower).fire_interval
	var damage_type := "Magic" if stats.default_damage_type == UnitStats.DamageType.MAGIC else ("True" if stats.default_damage_type == UnitStats.DamageType.TRUE else "Physical")
	out.append({"icon": "ATK", "value": str(stats.attack_damage), "label": "Physical Damage", "tooltip": "Base physical damage. Used by standard attacks when the default damage type is Physical."})
	out.append({"icon": "MAG", "value": str(stats.magic_damage), "label": "Magic Damage", "tooltip": "Base magic damage. Used by standard attacks when the default damage type is Magic."})
	out.append({"icon": "SPD", "value": "%.1fs" % interval, "label": "Attack Interval", "tooltip": "Time between standard attacks. Lower is faster."})
	out.append({"icon": "RNG", "value": str(roundi(stats.attack_range)), "label": "Attack Range", "tooltip": "Maximum standard-attack range."})
	out.append({"icon": "ARM", "value": str(roundi(stats.armor)), "label": "Armor", "tooltip": "Reduces incoming physical damage."})
	out.append({"icon": "RES", "value": str(roundi(stats.magic_resist)), "label": "Magic Resistance", "tooltip": "Reduces incoming magic damage."})
	out.append({"icon": "TYPE", "value": damage_type, "label": "Default Attack Type", "tooltip": "Damage type used by this unit's standard attacks."})
	return out

func _build_status_entries(unit: Unit) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if unit == null:
		return out
	if unit is Pearly and (unit as Pearly).has_hit_damage_stack_upgrade():
		var pearly := unit as Pearly
		var dish_icon: Texture2D = PEARLY_STACK_DISH.icon if PEARLY_STACK_DISH != null else null
		out.append({
			"label": "",
			"icon": dish_icon,
			"tooltip": "%s\nEach Popper adds +1 damage for every unit Pearly has hit, and +1 per unit hit from now on.\nPopper servings: %d\nUnit hits counted: %d\nPermanent damage bonus: +%d" % [PEARLY_STACK_DISH.display_name, pearly.get_hit_damage_popper_count(), pearly.get_hit_damage_stack_count(), pearly.get_hit_damage_bonus()],
			"color": Color(0.94, 0.62, 0.20, 1.0),
		})
	if unit.is_frozen:
		out.append({"label": "Frozen", "tooltip": "Cannot act while frozen.", "color": Color(0.24, 0.66, 0.95, 1.0)})
	if unit.osmosis_shield > 0.0:
		out.append({"label": "Shield %d" % roundi(unit.osmosis_shield), "tooltip": "Shield absorbs damage before HP.", "color": Color(0.55, 0.72, 0.92, 1.0)})
	for mod in unit.active_modifiers:
		if mod == null:
			continue
		var label := CookingController.format_modifier(mod)
		if label != "":
			out.append({"label": label, "tooltip": "Dish or event modifier: %s" % label, "color": Color(0.94, 0.62, 0.20, 1.0)})
	return out

func _build_details(unit: Unit) -> String:
	if unit is Hero:
		return "Hero abilities and trail blessings are carried between encounters."
	if unit is Tower:
		return "Tower attacks automatically while its lane is active."
	if unit is Enemy:
		return "Enemy defenses determine whether physical or magic damage is more effective."
	return "Right-click another unit to inspect it."
