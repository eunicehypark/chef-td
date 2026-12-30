## Formats [ChoiceOutcome] effects, costs, and penalties into concise UI tag strings.
class_name OutcomeFormatter
extends RefCounted

## Builds display tags for [param outcome] using optional run context (`hero_alive`, `tower_count`).
static func format_outcome_tags(outcome: ChoiceOutcome, ctx: Dictionary = {}) -> PackedStringArray:
	var tags := PackedStringArray()
	if outcome == null:
		return tags

	var hero_alive: bool = bool(ctx.get("hero_alive", true))

	for mod in outcome.modifiers:
		if mod != null:
			tags.append(_format_modifier_tag(mod, false))

	for pen in outcome.penalty_modifiers:
		if pen != null:
			tags.append(_format_modifier_tag(pen, true))

	if "currency_cost" in outcome:
		var currency_cost := int(outcome.get("currency_cost"))
		if currency_cost > 0:
			tags.append("-%d Currency" % currency_cost)

	if outcome.hp_cost_ratio > 0.0 and outcome.action != ChoiceOutcome.Action.REVIVE_HEAL:
		var pct := roundi(outcome.hp_cost_ratio * 100.0)
		if hero_alive:
			tags.append("-%d%% HP" % pct)
		else:
			tags.append("-%d%% HP (No effect - Downed)" % pct)

	if outcome.lose_random_tower_count > 0:
		var tower_count: int = int(ctx.get("tower_count", -1))
		var nothing_to_lose := tower_count == 0 or (tower_count == 1 and not outcome.allow_losing_last_tower)
		if tower_count >= 0 and nothing_to_lose:
			tags.append("Lose Tower (No effect)")
		else:
			var tower_tag := "-1 Random Tower" if outcome.lose_random_tower_count == 1 else "-%d Random Towers" % outcome.lose_random_tower_count
			if not outcome.allow_losing_last_tower:
				tower_tag += " (keeps last)"
			tags.append(tower_tag)

	if outcome.next_wave_multiplier > 1.0:
		tags.append("%.2fx Wave" % outcome.next_wave_multiplier)

	if outcome.apparatus_table_rolls > 0:
		var count := maxi(1, outcome.apparatus_table_rolls)
		tags.append("%d Apparatus Draft%s" % [count, "s" if count != 1 else ""])

	return tags

static func _format_modifier_tag(mod: StatModifier, is_penalty: bool) -> String:
	var stat := String(mod.stat_name) if mod.stat_name != &"" else "stat"
	stat = stat.replace("_", " ")

	var value_text := ""
	match mod.operation:
		StatModifier.Operation.MULTIPLY_PCT:
			var pct := roundi(mod.value * 100.0)
			if is_penalty and pct > 0:
				pct = -pct
			value_text = "%+d%%" % pct
		_:
			var amt := mod.value
			if is_penalty and amt > 0.0:
				amt = -amt
			if is_equal_approx(amt, roundf(amt)):
				value_text = "%+d" % int(roundf(amt))
			else:
				value_text = "%+.2f" % amt

	var tag := "%s %s" % [value_text, stat]
	if mod.duration_waves > 0:
		tag += " (%dw)" % mod.duration_waves
	return tag
