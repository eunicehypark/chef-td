class_name DialogueFormatter
extends RefCounted

enum SpeakerStyle {
	NONE,
	PREFIX,
	BRACKETS,
	BBCODE_ACCENT,
}

var speaker_style: SpeakerStyle = SpeakerStyle.PREFIX
var use_bbcode: bool = true
var speaker_color: String = "#ffd166"
var roll_color: String = "#7bdff2"
var cost_color: String = "#ff8fa3"
var reward_color: String = "#95d5b2"
var neutral_color: String = "#9aa5b1"
var no_effect_tag: String = "No effect"
var italic_narration: bool = true
var tag_separator: String = " · "

func format_tokens(text: String, ctx: Dictionary) -> String:
	var out: String = text
	var wave_val: Variant = ctx.get("wave", 0)
	var hero_name: String = str(ctx.get("hero_name", "Hero"))
	if hero_name.strip_edges() == "":
		hero_name = "Hero"
	var towers_val: Variant = ctx.get("tower_count", 0)
	var currency_val: Variant = ctx.get("currency", 0)

	out = out.replace("{wave}", str(wave_val))
	out = out.replace("{hero}", hero_name)
	out = out.replace("{towers}", str(towers_val))
	out = out.replace("{currency}", str(currency_val))
	return out

func format_lines(lines: PackedStringArray, speaker: String, ctx: Dictionary = {}) -> PackedStringArray:
	var result := PackedStringArray()
	var clean_speaker: String = format_tokens(speaker, ctx).strip_edges()
	for raw_line in lines:
		var line: String = format_tokens(raw_line, ctx)
		result.append(format_speaker_line(clean_speaker, line))
	return result

func format_speaker_line(speaker: String, text: String) -> String:
	var clean_speaker: String = speaker.strip_edges()
	if clean_speaker == "":
		if use_bbcode and italic_narration:
			return "[i]%s[/i]" % text
		return text

	match speaker_style:
		SpeakerStyle.NONE:
			return text
		SpeakerStyle.BRACKETS:
			return "[%s] %s" % [clean_speaker, text]
		SpeakerStyle.BBCODE_ACCENT:
			if use_bbcode:
				return "[b][color=%s]%s[/color][/b]: %s" % [speaker_color, clean_speaker, text]
			return "%s: %s" % [clean_speaker, text]
		SpeakerStyle.PREFIX, _:
			if use_bbcode:
				return "[b]%s[/b]: %s" % [clean_speaker, text]
			return "%s: %s" % [clean_speaker, text]

func build_option_tag(option: Variant, ctx: Dictionary = {}) -> String:
	if option == null:
		return _fallback_no_effect_tag()
	var parts := PackedStringArray()

	var in_run: bool = bool(ctx.get("in_run", true))
	var roll_label: String = _extract_roll_tag(option, in_run)
	if roll_label != "":
		parts.append(_colorize(roll_label, roll_color))

	var summary_source: Variant = _resolve_summary_source(option)
	var summary := summarize_outcome(summary_source, true)
	if summary != "":
		parts.append(summary)

	if parts.is_empty() and option is Object and (option as Object).has_method("get_tag_text"):
		var custom_tag: String = str((option as Object).call("get_tag_text"))
		if custom_tag != "":
			parts.append(custom_tag)

	if parts.is_empty():
		return _fallback_no_effect_tag()

	return tag_separator.join(parts)

func build_outcome_tag(outcome: Variant) -> String:
	var summary := summarize_outcome(outcome, true)
	return summary if summary != "" else _fallback_no_effect_tag()

func summarize_outcome(source: Variant, include_costs: bool = true) -> String:
	if source == null or not (source is Object):
		return ""
	var obj: Object = source as Object
	var parts := PackedStringArray()

	# Costs & penalties
	if include_costs:
		for c in _extract_cost_tags(obj):
			parts.append(_colorize(c, cost_color))

		if "sacrifice_tower_count" in obj:
			var sac_t := int(obj.get("sacrifice_tower_count"))
			if sac_t > 0:
				var noun := "tower" if sac_t == 1 else "towers"
				var suffix := " (incl. last)" if ("sacrifice_allow_last_tower" in obj and bool(obj.get("sacrifice_allow_last_tower"))) else ""
				parts.append(_colorize("sac %d %s%s" % [sac_t, noun, suffix], cost_color))

		if "sacrifice_ingredient_count" in obj:
			var sac_i := int(obj.get("sacrifice_ingredient_count"))
			if sac_i > 0:
				var qty := maxi(1, int(obj.get("sacrifice_ingredient_qty")) if "sacrifice_ingredient_qty" in obj else 1)
				parts.append(_colorize("sac %dx%d ing" % [sac_i, qty], cost_color))

		if "penalty_modifiers" in obj:
			var pen_mods: Variant = obj.get("penalty_modifiers")
			if pen_mods is Array:
				for m in pen_mods:
					if m == null:
						continue
					var pen_txt := _format_modifier_summary(m)
					if pen_txt != "":
						parts.append(_colorize(pen_txt, cost_color))

	# Hero / wave rewards & effects
	for r in _extract_reward_tags(obj):
		parts.append(_colorize(r, reward_color))

	if "revive_hero" in obj and bool(obj.get("revive_hero")):
		parts.append(_colorize("revive", reward_color))

	if "next_wave_multiplier" in obj:
		var mult := float(obj.get("next_wave_multiplier"))
		if not is_equal_approx(mult, 1.0):
			var col := reward_color if mult < 1.0 else roll_color
			parts.append(_colorize("%.2gx wave" % mult, col))

	if "modifiers" in obj:
		var mods: Variant = obj.get("modifiers")
		if mods is Array:
			for m in mods:
				if m == null:
					continue
				var mod_txt := _format_modifier_summary(m)
				if mod_txt != "":
					parts.append(_colorize(mod_txt, reward_color))
	elif obj.has_method("all_modifiers") and not ("penalty_modifiers" in obj):
		var raw_mods: Variant = obj.call("all_modifiers")
		if raw_mods is Array:
			for m in raw_mods:
				if m == null:
					continue
				var mod_txt := _format_modifier_summary(m)
				if mod_txt != "":
					parts.append(_colorize(mod_txt, reward_color))

	var range_inc := float(obj.get("attack_range_increase")) if "attack_range_increase" in obj else 0.0
	var range_dec := float(obj.get("attack_range_decrease")) if "attack_range_decrease" in obj else 0.0
	var range_delta := range_inc - range_dec
	if not is_zero_approx(range_delta):
		var col := reward_color if range_delta > 0.0 else cost_color
		parts.append(_colorize("%+.1f range" % range_delta, col))

	# Table rolls & draft counts
	for pair in [
		["tower_table_rolls", "tower draft"],
		["ingredient_table_rolls", "ing draft"],
		["dish_table_rolls", "recipe draft"],
	]:
		var prop: String = pair[0]
		var noun: String = pair[1]
		if prop in obj:
			var n := int(obj.get(prop))
			if n > 0:
				parts.append(_colorize(noun if n == 1 else "%dx %s" % [n, noun], reward_color))

	# Drop tables (when present without explicit roll counts, or as extra context)
	for table_pair in [
		["tower_drop_table", "tower_table_rolls", "tower table"],
		["ingredient_drop_table", "ingredient_table_rolls", "ing table"],
		["dish_drop_table", "dish_table_rolls", "recipe table"],
	]:
		var t_prop: String = table_pair[0]
		var r_prop: String = table_pair[1]
		var t_label: String = table_pair[2]
		var has_rolls := (r_prop in obj and int(obj.get(r_prop)) > 0)
		if not has_rolls and t_prop in obj and obj.get(t_prop) != null:
			parts.append(_colorize(t_label, reward_color))

	return tag_separator.join(parts)

func build_choice_entry(
	option: Variant,
	prompt_text: String,
	ctx: Dictionary = {},
	enabled: bool = true,
	tooltip_text: String = "",
	is_reward: bool = false
) -> Dictionary:
	var formatted_prompt: String = format_tokens(prompt_text, ctx)
	var tag_text: String = build_option_tag(option, ctx)
	return {
		"option": option,
		"prompt": formatted_prompt,
		"tag": tag_text,
		"enabled": enabled,
		"tooltip": tooltip_text,
		"is_reward": is_reward,
	}

func _fallback_no_effect_tag() -> String:
	if no_effect_tag.strip_edges() == "":
		return ""
	return _colorize(no_effect_tag, neutral_color)

func _resolve_summary_source(option: Variant) -> Variant:
	if not (option is Object):
		return option
	var obj: Object = option as Object
	if "outcome" in obj and obj.get("outcome") != null:
		return obj.get("outcome")
	if obj.has_method("to_outcome"):
		var built: Variant = obj.call("to_outcome")
		if built != null:
			return built
	return option

func _format_modifier_summary(mod: Variant) -> String:
	if not (mod is Object):
		return ""
	var m: Object = mod as Object
	var label := str(m.get("source_label")) if "source_label" in m else ""
	if label.strip_edges() == "" and "stat_name" in m:
		label = String(m.get("stat_name"))
	var val := float(m.get("value")) if "value" in m else 0.0
	var op := int(m.get("operation")) if "operation" in m else -1
	var dur := int(m.get("duration_waves")) if "duration_waves" in m else -1
	var val_str := ("%+.0f%%" % (val * 100.0)) if op == StatModifier.Operation.MULTIPLY_PCT else ("%+.1f" % val)
	return "%s %s (%dw)" % [val_str, label, dur] if dur > 0 else "%s %s" % [val_str, label]

func _extract_roll_tag(option: Variant, in_run: bool) -> String:
	if not (option is Object):
		return ""
	var obj: Object = option as Object
	var stat_name: String = ""
	var dc: int = 0

	if "stat_check_name" in obj:
		stat_name = str(obj.get("stat_check_name")).strip_edges()
	elif "roll_stat" in obj:
		stat_name = str(obj.get("roll_stat")).strip_edges()

	if "stat_check_dc" in obj:
		dc = int(obj.get("stat_check_dc"))
	elif "roll_dc" in obj:
		dc = int(obj.get("roll_dc"))

	if stat_name == "":
		return ""
	if not in_run:
		return "roll %s (hub)" % stat_name
	if dc > 0:
		return "roll %s %d+" % [stat_name, dc]
	return "roll %s" % stat_name

func _extract_cost_tags(source: Variant) -> PackedStringArray:
	var tags := PackedStringArray()
	if not (source is Object):
		return tags
	var obj: Object = source as Object

	if "hp_cost_ratio" in obj:
		var hp_ratio: float = float(obj.get("hp_cost_ratio"))
		if hp_ratio > 0.0:
			tags.append("-%d%% HP" % int(round(hp_ratio * 100.0)))

	if "resource_cost_ratio" in obj:
		var res_ratio: float = float(obj.get("resource_cost_ratio"))
		if res_ratio > 0.0:
			tags.append("-%d%% RES" % int(round(res_ratio * 100.0)))

	if "currency_cost" in obj:
		var gold: int = int(obj.get("currency_cost"))
		if gold > 0:
			tags.append("-%d gold" % gold)

	if "lose_random_tower_count" in obj:
		var lost_towers: int = int(obj.get("lose_random_tower_count"))
		if lost_towers > 0:
			var noun := "tower" if lost_towers == 1 else "towers"
			var suffix := " (incl. last)" if ("allow_losing_last_tower" in obj and bool(obj.get("allow_losing_last_tower"))) else ""
			tags.append("lose %d %s%s" % [lost_towers, noun, suffix])

	if "lose_ingredient_count" in obj:
		var lost_ing: int = int(obj.get("lose_ingredient_count"))
		if lost_ing > 0:
			tags.append("lose ingredient" if lost_ing == 1 else "lose %d ingredients" % lost_ing)

	return tags

func _extract_reward_tags(source: Variant) -> PackedStringArray:
	var tags := PackedStringArray()
	if not (source is Object):
		return tags
	var obj: Object = source as Object

	if "action" in obj:
		var action_val: int = int(obj.get("action"))
		if action_val == ChoiceOutcome.Action.TOWER_DRAFT or (obj.has_method("is_tower_draft") and bool(obj.call("is_tower_draft"))):
			tags.append("tower draft")

	if "hp_restore_ratio" in obj:
		var heal_ratio: float = float(obj.get("hp_restore_ratio"))
		if heal_ratio > 0.0:
			tags.append("heal %d%%" % int(round(heal_ratio * 100.0)))

	if "resource_restore_ratio" in obj:
		var res_ratio: float = float(obj.get("resource_restore_ratio"))
		if res_ratio > 0.0:
			tags.append("+%d%% RES" % int(round(res_ratio * 100.0)))

	if "attack_bonus" in obj:
		var atk_bonus: float = float(obj.get("attack_bonus"))
		if not is_zero_approx(atk_bonus):
			var pct: int = int(round(atk_bonus * 100.0))
			tags.append("%+d%% ATK" % pct)

	if "drop_rolls" in obj:
		var rolls: int = int(obj.get("drop_rolls"))
		if rolls > 0:
			tags.append("drop draft" if rolls == 1 else "%dx drop draft" % rolls)

	if "tower_grants" in obj:
		var t_grants: Variant = obj.get("tower_grants")
		if t_grants is Array and not (t_grants as Array).is_empty():
			var t_count := (t_grants as Array).size()
			tags.append("+tower" if t_count == 1 else "+%d towers" % t_count)

	if "ingredient_drops" in obj:
		var ing_drops: Variant = obj.get("ingredient_drops")
		if ing_drops is Array and not (ing_drops as Array).is_empty():
			var qty := maxi(1, int(obj.get("ingredient_drop_count")) if "ingredient_drop_count" in obj else 1)
			var total := (ing_drops as Array).size() * qty
			tags.append("+ingredient" if total == 1 else "+%d ingredients" % total)
	elif "grant_ingredient_count" in obj:
		var ing: int = int(obj.get("grant_ingredient_count"))
		if ing > 0:
			tags.append("+ingredient" if ing == 1 else "+%d ingredients" % ing)

	if "apparatus_charge_grants" in obj:
		var grants: Variant = obj.get("apparatus_charge_grants")
		if grants is Dictionary and not (grants as Dictionary).is_empty():
			var total_charges := 0
			for v in (grants as Dictionary).values():
				total_charges += int(v)
			if total_charges > 0:
				tags.append("+%d app charges" % total_charges)
			else:
				tags.append("+apparatus charges")

	if "recipe_unlocks" in obj:
		var recipes: Variant = obj.get("recipe_unlocks")
		if recipes is Array and not (recipes as Array).is_empty():
			var r_count := (recipes as Array).size()
			tags.append("+recipe" if r_count == 1 else "+%d recipes" % r_count)

	return tags

func _colorize(text: String, hex_color: String) -> String:
	if not use_bbcode or hex_color.strip_edges() == "":
		return text
	return "[color=%s]%s[/color]" % [hex_color, text]
