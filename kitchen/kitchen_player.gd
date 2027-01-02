extends CharacterBody2D

@export var move_speed: float = 240.0

var room_rect: Rect2
var station_block_rect: Rect2
var station_block_rects: Array[Rect2] = []

const CELL_SIZE := Vector2(96, 96)

func _physics_process(_delta: float) -> void:
	var previous_position := position
	var input_vector := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if Input.is_key_pressed(KEY_A):
		input_vector.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		input_vector.x += 1.0
	if Input.is_key_pressed(KEY_W):
		input_vector.y -= 1.0
	if Input.is_key_pressed(KEY_S):
		input_vector.y += 1.0
	velocity = input_vector.normalized() * move_speed
	move_and_slide()
	var hit_station := station_block_rect.size != Vector2.ZERO and station_block_rect.grow(24.0).has_point(position)
	for station_rect in station_block_rects:
		if station_rect.size != Vector2.ZERO and station_rect.grow(24.0).has_point(position):
			hit_station = true
			break
	if hit_station:
		position = previous_position

	var margin := Vector2(26, 26)
	if room_rect.size != Vector2.ZERO:
		position.x = clampf(position.x, room_rect.position.x + margin.x, room_rect.end.x + CELL_SIZE.x - margin.x)
		position.y = clampf(position.y, room_rect.position.y + margin.y, room_rect.end.y - margin.y)
