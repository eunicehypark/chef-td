## Represents a selectable response inside a [RunChoice] dialogue, including reply text and an optional [ChoiceOutcome].
class_name DialogueOption
extends Resource

## Button/row label displayed to the player.
@export var label: String = ""
## Optional speaker override for [member reply_lines]; falls back to the runner/stage default.
@export var reply_speaker: String = ""
## Dialogue lines spoken after selecting this option.
@export var reply_lines: PackedStringArray = PackedStringArray()
## Outcome resource applied when this option is selected.
@export var outcome: ChoiceOutcome
## When `true`, disables this option if the hero is currently downed.
@export var requires_hero_alive: bool = false

## Returns `true` if an [member outcome] is assigned.
func has_outcome() -> bool:
	return outcome != null

## Duplicates and returns the option's [ChoiceOutcome], filling [member title_override] from [member label] when blank.
func resolve_outcome(_parent: RunChoice = null) -> ChoiceOutcome:
	if outcome == null:
		return null
	var resolved := outcome.duplicate(true) as ChoiceOutcome
	if resolved.title_override == "" and label != "":
		resolved.title_override = label
	return resolved

## Compatibility wrapper delegating to [method resolve_outcome] for callers expecting `to_outcome()`.
func to_outcome(parent: RunChoice = null) -> ChoiceOutcome:
	return resolve_outcome(parent)
