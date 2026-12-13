extends Node3D
class_name TimerUI

const TOTAL_TICKS: int = 16

@onready var clock_sprite: AnimatedSprite3D = $Clock

var _server_phase: String = ""
var _tick_count: int = 0
var _game_duration: float = 90.0


func _ready() -> void:
	visible = false
	clock_sprite.pause()
	clock_sprite.animation_finished.connect(_on_clock_animation_finished)
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "game_state":
		return

	var phase: String = str(data.get("phase", "lobby"))
	if data.has("duration"):
		_game_duration = maxf(float(data.get("duration", _game_duration)), 0.001)

	if phase != _server_phase:
		_server_phase = phase
		match phase:
			"lobby":
				_reset_clock()
				visible = false
			"countdown":
				_reset_clock()
				visible = true
			"playing":
				visible = true
			"finished":
				if _tick_count < TOTAL_TICKS:
					_tick_count = TOTAL_TICKS
					clock_sprite.play("tick16")

	if phase == "playing":
		var time_left: float = float(data.get("time_left", _game_duration))
		var elapsed_ratio: float = clampf(1.0 - (time_left / _game_duration), 0.0, 1.0)
		var target_tick: int = clampi(int(floor(elapsed_ratio * TOTAL_TICKS)), 0, TOTAL_TICKS)
		if target_tick != _tick_count:
			_tick_count = target_tick
			clock_sprite.play("tick" + str(_tick_count))


func _reset_clock() -> void:
	_tick_count = 0
	clock_sprite.animation = &"tick0"
	clock_sprite.frame = 0
	clock_sprite.pause()


func _on_clock_animation_finished() -> void:
	if clock_sprite.animation == &"tick16":
		visible = false
