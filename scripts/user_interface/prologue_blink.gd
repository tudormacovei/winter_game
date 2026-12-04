extends Sprite3D

@export var _eyes_closed_texture: Texture2D

# seconds, eyes are open first
const PART_DURATIONS: Array[float] = [
	8.0, # pause
	0.15, # blink
	10.0,
	0.15,
	0.3,
	0.15,
	12.0,
	0.15,
]

var _part_index: int = 0
var _time_in_part: float = 0.0 # seconds

@onready var _eyes_open_texture: Texture2D = texture

func _process(delta: float) -> void:
	if not is_visible_in_tree(): # reset anim if not visible
		_part_index = 0
		_time_in_part = 0.0
		texture = _eyes_open_texture
		return

	_time_in_part += delta
	if _time_in_part < PART_DURATIONS[_part_index]:
		return

	_time_in_part -= PART_DURATIONS[_part_index]
	_part_index = (_part_index + 1) % PART_DURATIONS.size()

	var is_blinking := _part_index % 2 == 1
	if is_blinking:
		texture = _eyes_closed_texture
		var sfx_name: String = Config.BLINK_SFX_NAMES.pick_random()
		var pitch_scale := randf_range(Config.BLINK_MIN_PITCH_SCALE, Config.BLINK_MAX_PITCH_SCALE)
		AudioManager.play_sfx(sfx_name, 0.0, pitch_scale)
	else:
		texture = _eyes_open_texture
