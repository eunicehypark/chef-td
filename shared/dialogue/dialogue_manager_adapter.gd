## Adapts the game's existing line arrays to Dialogue Manager resources and lines.
class_name DialogueManagerAdapter
extends RefCounted

static func resolve_sequence(lines: PackedStringArray, speakers: PackedStringArray = PackedStringArray(), default_speaker: String = "") -> Dictionary:
	var source := "~ start\n"
	for index in lines.size():
		var speaker := speakers[index] if index < speakers.size() else default_speaker
		var body := lines[index].replace("\r\n", "\n").replace("\r", "\n").replace("\n", "[br]")
		source += (speaker + ": " if speaker.strip_edges() != "" else "") + body + "\n"
	source += "=> END\n"
	var resource := DialogueManager.create_resource_from_text(source) as DialogueResource
	var resolved_lines := PackedStringArray()
	var resolved_speakers := PackedStringArray()
	var line: DialogueLine = await resource.get_next_dialogue_line()
	while line != null:
		resolved_lines.append(line.text.replace("[br]", "\n"))
		resolved_speakers.append(line.character)
		line = await resource.get_next_dialogue_line(line.next_id)
	return {"lines": resolved_lines, "speakers": resolved_speakers}
