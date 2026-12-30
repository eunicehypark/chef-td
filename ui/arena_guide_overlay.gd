extends Control

var fill_color: Color = Color(0.25, 0.85, 1.0, 0.14)
var border_color: Color = Color(0.25, 0.85, 1.0, 0.75)

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, fill_color, true)
	draw_rect(rect, border_color, false, 2.0)
