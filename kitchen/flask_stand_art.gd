extends Control

func _draw() -> void:
	var center := size * 0.5
	var metal := Color("35434b")
	var highlight := Color("a8bbc3")
	var glass := Color(0.70, 0.86, 0.94, 0.42)
	draw_rect(Rect2(center + Vector2(-35, -132), Vector2(70, 54)), glass, true)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(-35, -78), center + Vector2(-104, -24),
		center + Vector2(-122, 91), center + Vector2(-92, 126),
		center + Vector2(92, 126), center + Vector2(122, 91),
		center + Vector2(104, -24), center + Vector2(35, -78)
	]), glass)
	draw_polyline(PackedVector2Array([
		center + Vector2(-38, -78), center + Vector2(-38, -137),
		center + Vector2(38, -137), center + Vector2(38, -78)
	]), metal, 9.0, true)
	draw_polyline(PackedVector2Array([
		center + Vector2(-35, -78), center + Vector2(-108, -25),
		center + Vector2(-126, 94), center + Vector2(-94, 130),
		center + Vector2(94, 130), center + Vector2(126, 94),
		center + Vector2(108, -25), center + Vector2(35, -78)
	]), metal, 8.0, true)
	draw_line(center + Vector2(-155, 36), center + Vector2(155, 36), metal, 12.0, true)
	draw_line(center + Vector2(-100, 129), center + Vector2(100, 129), metal, 12.0, true)
	draw_line(center + Vector2(-86, 129), center + Vector2(-68, 172), metal, 10.0, true)
	draw_line(center + Vector2(86, 129), center + Vector2(68, 172), metal, 10.0, true)
	draw_line(center + Vector2(-118, 172), center + Vector2(118, 172), metal, 12.0, true)
	draw_line(center + Vector2(-35, -122), center + Vector2(35, -122), highlight, 4.0, true)
