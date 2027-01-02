class_name SkillVfxController
extends Node2D

var _hammer_preview: Node2D = null
var _hammer_tween: Tween = null
var _shield_target: Node2D = null

func _process(_delta: float) -> void:
	if _shield_target == null or not is_instance_valid(_shield_target):
		_clear_shield_visual()

## Shows or updates the faint shield ring and blue Talax-to-target link.
func set_shield_visual(target: Node2D, amount: float, source: Node2D = null) -> void:
	if target == null or not is_instance_valid(target) or amount <= 0.0:
		clear_shield_visual()
		return

	_shield_target = target
	if target is Unit:
		(target as Unit).set_shield_visual(amount)

## Clears Osmosis shield visuals.
func clear_shield_visual() -> void:
	if is_instance_valid(_shield_target) and _shield_target is Unit:
		(_shield_target as Unit).clear_shield_visual()
	_shield_target = null

func _clear_shield_visual() -> void:
	clear_shield_visual()

## Creates a short blue beam between two world positions.
func play_line(from_world: Vector2, to_world: Vector2, duration: float = 0.2, color: Color = Color(0.20, 0.72, 1.0, 0.95), width: float = 3.0) -> Line2D:
	var line := Line2D.new()
	line.name = "SkillBeam"
	line.width = width
	line.default_color = color
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.z_as_relative = false
	line.z_index = 100
	line.global_position = from_world
	line.points = PackedVector2Array([Vector2.ZERO, to_world - from_world])
	get_tree().current_scene.add_child(line)

	var tween := line.create_tween()
	tween.tween_property(line, "modulate:a", 0.0, duration).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tween.chain().tween_callback(line.queue_free)
	return line

## Creates a fading trail segment that follows the supplied start and end positions.
func play_trail(from_world: Vector2, to_world: Vector2, duration: float = 0.2, color: Color = Color(0.20, 0.72, 1.0, 0.80), width: float = 12.0) -> Line2D:
	return play_line(from_world, to_world, duration, color, width)

## Shows a reusable directional rectangle for an aimed skill.
func show_directional_rect(center_world: Vector2, direction_world: Vector2, length: float, width: float, color: Color = Color(0.20, 0.68, 1.0, 0.75)) -> void:
	hide_directional_rect()
	_hammer_preview = Node2D.new()
	_hammer_preview.name = "DirectionalSkillPreview"
	_hammer_preview.z_as_relative = false
	_hammer_preview.z_index = 120

	var body := Polygon2D.new()
	body.name = "Blade"
	body.color = color
	body.polygon = PackedVector2Array([
		Vector2(-length * 0.5, -width * 0.5),
		Vector2(length * 0.5, -width * 0.5),
		Vector2(length * 0.5, width * 0.5),
		Vector2(-length * 0.5, width * 0.5),
	])
	_hammer_preview.add_child(body)
	get_tree().current_scene.add_child(_hammer_preview)

	var direction := direction_world.normalized() if direction_world.length_squared() > 0.01 else Vector2.RIGHT
	_hammer_preview.global_position = center_world
	_hammer_preview.rotation = direction.angle()

## Shows a rectangle whose near edge is centered at Talax and extends forward.
func show_directional_rect_from_origin(origin_world: Vector2, direction_world: Vector2, length: float, width: float, color: Color = Color(0.20, 0.68, 1.0, 0.75)) -> void:
	hide_directional_rect()
	var direction := direction_world.normalized() if direction_world.length_squared() > 0.01 else Vector2.RIGHT
	show_directional_rect(origin_world + direction * length * 0.5, direction, length, width, color)

## Animates a directional rectangle rapidly down to its hitbox.
func animate_directional_rect(center_world: Vector2, direction_world: Vector2, length: float, width: float, duration: float = 0.12) -> void:
	show_directional_rect(center_world - direction_world.normalized() * length * 0.55, direction_world, length, width)
	var direction := direction_world.normalized() if direction_world.length_squared() > 0.01 else Vector2.RIGHT
	_hammer_preview.rotation = direction.angle() + deg_to_rad(45.0)

	_hammer_tween = create_tween()
	_hammer_tween.set_parallel(true)
	_hammer_tween.tween_property(_hammer_preview, "global_position", center_world, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_hammer_tween.tween_property(_hammer_preview, "rotation", direction.angle(), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_hammer_tween.chain().tween_property(_hammer_preview, "modulate:a", 0.0, 0.10)
	_hammer_tween.chain().tween_callback(hide_directional_rect)

## Briefly marks an impact point with a fading white square.
func show_hit_square(center_world: Vector2, size: float, duration: float = 0.20) -> void:
	var scene := get_tree().current_scene as Node2D
	if scene == null:
		return
	var marker := Polygon2D.new()
	marker.name = "SkillHitMarker"
	marker.color = Color(1.0, 1.0, 1.0, 0.9)
	marker.z_as_relative = false
	marker.z_index = 125
	var half := maxf(2.0, size) * 0.5
	marker.polygon = PackedVector2Array([
		Vector2(-half, -half),
		Vector2(half, -half),
		Vector2(half, half),
		Vector2(-half, half),
	])
	scene.add_child(marker)
	marker.global_position = center_world
	var tween := marker.create_tween()
	tween.tween_property(marker, "modulate:a", 0.0, duration).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(marker.queue_free)

## Hides and frees the reusable directional preview.
func hide_directional_rect() -> void:
	if _hammer_tween != null and _hammer_tween.is_valid():
		_hammer_tween.kill()
	_hammer_tween = null
	if _hammer_preview != null and is_instance_valid(_hammer_preview):
		_hammer_preview.queue_free()
	_hammer_preview = null
