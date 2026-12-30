class_name LaneAttackDirector
extends RefCounted

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _lane_order: Array[int] = []
var _lane_cursor: int = 0

## Seeds the director and prepares a shuffled row order.
func setup(seed_with_random: bool = true) -> void:
	if seed_with_random:
		_rng.randomize()
	reset(5)

## Resets and optionally shuffles rows for [param row_count].
func reset(row_count: int) -> void:
	_lane_order.clear()
	for row in maxi(1, row_count):
		_lane_order.append(row)
	_lane_order.shuffle()
	_lane_cursor = 0

## Returns the next row in a shuffled cycle, resetting the cycle after exhaustion.
func next_row(row_count: int) -> int:
	var count := maxi(1, row_count)
	if _lane_order.is_empty() or _lane_cursor >= _lane_order.size():
		reset(count)
	var row := clampi(int(_lane_order[_lane_cursor]), 0, count - 1)
	_lane_cursor += 1
	return row
