## Owns the lifecycle of a station minigame while leaving each game in its own scene/script.
class_name KitchenMinigameController
extends Node

signal minigame_started(minigame_id: StringName)
signal minigame_completed(minigame_id: StringName, result: Dictionary)
signal minigame_cancelled(minigame_id: StringName)

var active_minigame: Node
var active_minigame_id: StringName = &""

func start_minigame(minigame_id: StringName, scene: PackedScene, context: Dictionary = {}, host: Node = null) -> bool:
	if scene == null or not scene.can_instantiate():
		push_warning("KitchenMinigameController: no valid scene for %s." % String(minigame_id))
		return false
	if active_minigame != null and is_instance_valid(active_minigame):
		cancel_minigame()

	active_minigame_id = minigame_id
	active_minigame = scene.instantiate()
	if active_minigame == null:
		active_minigame_id = &""
		return false
	if active_minigame.has_method("configure"):
		active_minigame.call("configure", context)
	var game_parent := host if host != null and is_instance_valid(host) else self
	game_parent.add_child(active_minigame)
	if active_minigame.has_signal(&"completed"):
		active_minigame.connect(&"completed", Callable(self, "_on_minigame_completed"), CONNECT_ONE_SHOT)
	if active_minigame.has_signal(&"cancelled"):
		active_minigame.connect(&"cancelled", Callable(self, "_on_minigame_cancelled"), CONNECT_ONE_SHOT)
	minigame_started.emit(active_minigame_id)
	return true

func cancel_minigame() -> void:
	if active_minigame == null or not is_instance_valid(active_minigame):
		active_minigame = null
		active_minigame_id = &""
		return
	var cancelled_id := active_minigame_id
	active_minigame.queue_free()
	active_minigame = null
	active_minigame_id = &""
	minigame_cancelled.emit(cancelled_id)

func _on_minigame_completed(result: Dictionary = {}) -> void:
	var completed_id := active_minigame_id
	if active_minigame != null and is_instance_valid(active_minigame):
		active_minigame.queue_free()
	active_minigame = null
	active_minigame_id = &""
	minigame_completed.emit(completed_id, result)

func _on_minigame_cancelled() -> void:
	var cancelled_id := active_minigame_id
	if active_minigame != null and is_instance_valid(active_minigame):
		active_minigame.queue_free()
	active_minigame = null
	active_minigame_id = &""
	minigame_cancelled.emit(cancelled_id)
