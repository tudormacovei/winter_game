extends Sprite3D

@export var _eyes_closed_texture: Texture2D

# seconds, eyes are open first
const PART_DURATIONS: Array[float] = [
	5.0, # pause
	0.1, # blink
	6.0,
	0.1,
	0.2,
	0.1,
	8.0,
	0.1,
]

var _part_index: int = 0
var _time_in_part: float = 0.0 # seconds

@onready var _eyes_open_texture: Texture2D = texture

func _process(delta: float) -> void:
	_time_in_part += delta
	if _time_in_part < PART_DURATIONS[_part_index]:
		return

	_time_in_part -= PART_DURATIONS[_part_index]
	_part_index = (_part_index + 1) % PART_DURATIONS.size()

	var is_blinking := _part_index % 2 == 1
	if is_blinking:
		texture = _eyes_closed_texture
	else:
		texture = _eyes_open_texture
