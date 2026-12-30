## Data resource defining a between-wave event or path choice, its dialogue lines, options, and default outcome.
class_name RunChoice
extends Resource

## High-level category used for eligibility filtering and variety ordering.
enum Kind {
	TOWER,
	REVIVE_HEAL,
	HERO_STAT,
	ELITE_WAVE,
	PACT
}

## Unique identifier used for once-per-run deduplication.
@export var id: StringName = &""
## When `true`, prevents this choice from re-rolling in the same run after selection.
@export var once_per_run: bool = false
## Selectable dialogue options presented for this choice.
@export var dialogue_options: Array[DialogueOption] = []

## Choice category used for deck ordering and availability checks.
@export var kind: Kind = Kind.HERO_STAT
## Short display title shown on path-choice cards and rows.
@export var title: String = ""
## Secondary summary line describing the choice's pitch or risk.
@export var subtitle: String = ""
## Default speaker name for [member dialogue_lines].
@export var speaker: String = ""
## Opening lines spoken when the choice dialogue begins.
@export var dialogue_lines: PackedStringArray = PackedStringArray()
## Fallback [ChoiceOutcome] used when no option supplies its own outcome.
@export var default_outcome: ChoiceOutcome

## Duplicates and returns [member default_outcome], filling [member title_override] from [member title] when blank.
func resolve_default_outcome() -> ChoiceOutcome:
	if default_outcome == null:
		return null
	var resolved := default_outcome.duplicate(true) as ChoiceOutcome
	if resolved.title_override == "" and title != "":
		resolved.title_override = title
	return resolved

## Compatibility wrapper delegating to [method resolve_default_outcome] for callers expecting `to_outcome()`.
func to_outcome() -> ChoiceOutcome:
	return resolve_default_outcome()
