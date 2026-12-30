## Formats and drives dialogue sequences, option selections, and deferred reward outcomes.
class_name DialogueRunner
extends RefCounted

## Emitted when a dialogue branch or completion produces a `ChoiceOutcome`.
signal outcome_ready(outcome: ChoiceOutcome, close_on_finish: bool)
## Emitted when the dialogue runner finishes with no pending follow-up outcome.
signal request_close()

## Formatting styles used when prefixing speaker names on dialogue lines.
enum SpeakerStyle {
	NONE,
	PREFIX,
	BRACKETS,
	BBCODE_ACCENT,
}

## Controls how speaker labels are formatted on each line.
var speaker_style: SpeakerStyle = SpeakerStyle.PREFIX
## Enables BBCode tags when formatting speaker lines and narration.
var use_bbcode: bool = false
## Hex color used by `SpeakerStyle.BBCODE_ACCENT`.
var speaker_color: String = "#ffd166"
## Wraps speakerless narration lines in `[i]...[/i]` when `use_bbcode` is enabled.
var italic_narration: bool = true
## Separator used when joining formatted lines.
var line_separator: String = "\n"

var _pending_tower_draft_outcome: ChoiceOutcome = null
var _context_provider: Callable = Callable()
var _mark_used_cb: Callable = Callable()

## Binds the run-context provider and optional callback used to mark choices as consumed.
func setup(context_provider: Callable, mark_used_cb: Callable = Callable()) -> void:
	_context_provider = context_provider
	_mark_used_cb = mark_used_cb

## Clears any deferred tower-draft outcome.
func reset() -> void:
	_pending_tower_draft_outcome = null

## Returns `true` if a tower-draft outcome is waiting until reply dialogue finishes.
func has_pending_draft() -> bool:
	return _pending_tower_draft_outcome != null

## Takes and clears the pending tower-draft outcome, or returns `null` if none exists.
func consume_pending_draft() -> ChoiceOutcome:
	var out: ChoiceOutcome = _pending_tower_draft_outcome
	_pending_tower_draft_outcome = null
	return out

## Substitutes context tokens (`{wave}`, `{hero}`, `{towers}`, `{currency}`) and applies speaker styling.
func format_lines(lines: PackedStringArray, completed_wave: int, speaker: String = "") -> PackedStringArray:
	var ctx: Dictionary = _context_provider.call() if _context_provider.is_valid() else {}
	var hero_name: String = str(ctx.get("hero_name", ""))
	var tower_count: int = int(ctx.get("tower_count", 0))
	var currency: int = int(ctx.get("currency", 0))

	var formatted := PackedStringArray()
	for raw_line in lines:
		var line: String = raw_line
		line = line.replace("{wave}", str(completed_wave))
		line = line.replace("{hero}", hero_name if hero_name != "" else "Hero")
		line = line.replace("{towers}", str(tower_count))
		line = line.replace("{currency}", str(currency))
		formatted.append(format_speaker_line(speaker, line))
	return formatted

## Formats a single line with `speaker` according to `speaker_style` and `use_bbcode`.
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

## Duplicates `choice` and formats its `dialogue_lines` for UI display.
func prepare_choice_for_display(choice: RunChoice, completed_wave: int) -> RunChoice:
	if choice == null:
		return null
	var copy: RunChoice = choice.duplicate(true) as RunChoice
	var speaker_name: String = str(copy.get("speaker")) if ("speaker" in copy) else ""
	copy.dialogue_lines = format_lines(copy.dialogue_lines, completed_wave, speaker_name)
	return copy

## Opens `choice` in `rewards` (with options if present) and wires completion callbacks.
func open_for_choice(rewards: RewardController, choice: RunChoice, hero_alive: bool, reply_speaker: String) -> bool:
	if rewards == null or choice == null:
		return false
	if not rewards.has_method("open_choice_dialogue") or choice.dialogue_lines.is_empty():
		return false

	if not choice.dialogue_options.is_empty() and rewards.has_method("open_choice_dialogue_with_options"):
		if rewards.has_method("set_reply_speaker"):
			rewards.set_reply_speaker(reply_speaker)
		if rewards.has_method("set_hero_alive_for_options"):
			rewards.set_hero_alive_for_options(hero_alive)
		rewards.open_choice_dialogue_with_options(
			choice,
			func(opt: DialogueOption):
				on_option_selected(choice, opt),
			func(finished_choice: RunChoice):
				on_dialogue_finished(finished_choice)
		)
		return true

	rewards.open_choice_dialogue(choice, func(c: RunChoice):
		var target: RunChoice = c if c != null else choice
		if _mark_used_cb.is_valid():
			_mark_used_cb.call(target)
		outcome_ready.emit(target.to_outcome(), true)
	)
	return true

## Marks `parent_choice` used, resolves the selected option's outcome, and defers tower drafts until reply ends.
func on_option_selected(parent_choice: RunChoice, option: DialogueOption) -> void:
	if _mark_used_cb.is_valid():
		_mark_used_cb.call(parent_choice)

	var outcome: ChoiceOutcome = (
		option.to_outcome(parent_choice)
		if option != null
		else (parent_choice.to_outcome() if parent_choice != null else ChoiceOutcome.new())
	)
	var has_reply: bool = option != null and not option.reply_lines.is_empty()

	if has_reply and outcome != null and outcome.action == ChoiceOutcome.Action.TOWER_DRAFT:
		_pending_tower_draft_outcome = outcome
		return

	outcome_ready.emit(outcome, not has_reply)

## Flushes any pending tower-draft outcome on dialogue completion, or requests closing the stage.
func on_dialogue_finished(_finished_choice: RunChoice) -> void:
	var next_outcome: ChoiceOutcome = consume_pending_draft()
	if next_outcome != null:
		outcome_ready.emit(next_outcome, true)
		return
	request_close.emit()
