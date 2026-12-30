class_name DamageNumbers
extends Node2D

@export var normal_color: Color = Color.WHITE
@export var crit_color: Color = Color(1.0, 0.85, 0.25)
@export var heal_color: Color = Color(0.35, 0.95, 0.45)
@export var shield_color: Color = Color(0.72, 0.78, 0.82)
@export var damage_color: Color = Color(1.0, 0.32, 0.28)
@export var message_color: Color = Color(1.0, 0.72, 0.38)
@export var z_index_value: int = 60

var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	z_index = z_index_value

func spawn_damage(
	world_pos: Vector2,
	amount: float,
	is_crit: bool = false,
	color_override: Color = Color(0, 0, 0, 0)
) -> void:
	var rounded := maxi(1, int(roundf(amount)))
	var text := "%d!" % rounded if is_crit else "%d" % rounded
	var col := color_override if color_override.a > 0.0 else (crit_color if is_crit else normal_color)
	_spawn_label(world_pos, text, col, 1.35 if is_crit else 1.0)

func spawn_heal(world_pos: Vector2, amount: float) -> void:
	var rounded := maxi(1, int(roundf(amount)))
	_spawn_label(world_pos, "+%d" % rounded, heal_color, 1.05)

func spawn_shield(world_pos: Vector2, amount: float) -> void:
	var rounded := maxi(1, int(roundf(amount)))
	_spawn_label(world_pos, "-%d" % rounded, shield_color, 1.0)

## Displays a short gameplay message above a world unit.
func spawn_message(world_pos: Vector2, text: String, color_override: Color = Color(0, 0, 0, 0)) -> void:
	if text.strip_edges() == "":
		return
	var col := color_override if color_override.a > 0.0 else message_color
	_spawn_label(world_pos, text, col, 0.85)

func _spawn_label(world_pos: Vector2, text: String, color: Color, scale_mult: float) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.modulate = color
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.z_index = z_index_value

	if scale_mult != 1.0:
		lbl.add_theme_font_size_override("font_size", int(roundf(20.0 * scale_mult)))

	# Outline helps numbers pop over dark/busy lanes
	lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.08, 0.9))
	lbl.add_theme_constant_override("outline_size", 3)

	add_child(lbl)
	var jitter := Vector2(_rng.randf_range(-16.0, 16.0), _rng.randf_range(-28.0, -16.0))
	lbl.global_position = world_pos + jitter

	if scale_mult > 1.0:
		lbl.pivot_offset = lbl.get_minimum_size() * 0.5
		lbl.scale = Vector2(0.7, 0.7)

	var tween := create_tween()
	tween.set_parallel(true)
	if scale_mult > 1.0:
		tween.tween_property(lbl, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(lbl, "position:y", lbl.position.y - 38.0, 0.65).set_ease(Tween.EASE_OUT)
	tween.tween_property(lbl, "modulate:a", 0.0, 0.65).set_delay(0.15)
	tween.chain().tween_callback(lbl.queue_free)
