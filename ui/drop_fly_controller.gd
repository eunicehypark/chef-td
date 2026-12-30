## Screen-space pickup animation for world drops entering a HUD inventory button.
class_name DropFlyController
extends CanvasLayer

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS

func fly_ingredient(ingredient: IngredientData, world_position: Vector2, target: Control) -> void:
	if ingredient == null or target == null or not is_instance_valid(target):
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var icon := TextureRect.new()
	icon.texture = ingredient.icon
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(30, 30)
	icon.size = Vector2(30, 30)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.modulate = Color(1.0, 1.0, 1.0, 0.0)
	icon.z_index = 10
	add_child(icon)

	var start := viewport.get_canvas_transform() * world_position - icon.size * 0.5
	var destination := target.get_global_rect().get_center() - icon.size * 0.5
	var midpoint := start.lerp(destination, 0.45) + Vector2(0.0, -42.0)
	icon.global_position = start

	var tween := icon.create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.set_parallel(true)
	tween.tween_property(icon, "modulate:a", 1.0, 0.08)
	tween.tween_property(icon, "scale", Vector2(1.12, 1.12), 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Hold the physical drop in the world before it is collected into the pouch.
	tween.chain().tween_interval(1.0)
	tween.chain().tween_property(icon, "global_position", midpoint, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(icon, "scale", Vector2(0.85, 0.85), 0.20)
	tween.tween_property(icon, "global_position", destination, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(icon, "modulate:a", 0.15, 0.24)
	tween.chain().tween_callback(icon.queue_free)
