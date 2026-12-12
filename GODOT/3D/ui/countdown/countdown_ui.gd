extends Node3D
class_name CountdownUI

@export var step_duration: float = 1.0
@export var pop_scale: float = 1.5
@export var pop_time: float = 0.25

@onready var label: Label3D = $CountdownLabel
@onready var countdown_audio: AudioStreamPlayer = $Countdown

var _timer: Timer = null
var _server_phase: String = ""
var _step: int = 0
var _pop_tween: Tween = null


func _ready() -> void:
	visible = false
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = step_duration
	add_child(_timer)
	_timer.timeout.connect(_on_timer_timeout)

	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "game_state":
		return

	var phase: String = str(data.get("phase", ""))
	if phase == _server_phase:
		return
	_server_phase = phase

	match phase:
		"countdown":
			_start_countdown()
		"lobby", "finished":
			_stop_countdown()


func _start_countdown() -> void:
	_step = 3
	visible = true
	if countdown_audio:
		countdown_audio.stop()
		countdown_audio.play()
	_show_step(str(_step))
	_timer.start(step_duration)


func _stop_countdown() -> void:
	_timer.stop()
	if _pop_tween and _pop_tween.is_valid():
		_pop_tween.kill()
	if countdown_audio and countdown_audio.playing:
		countdown_audio.stop()
	_step = -1
	visible = false


func _on_timer_timeout() -> void:
	_step -= 1
	if _step >= 1:
		_show_step(str(_step))
		_timer.start(step_duration)
	elif _step == 0:
		_show_step("GO!")
		_timer.start(step_duration)
	else:
		visible = false


func _show_step(text: String) -> void:
	label.text = text
	if _pop_tween and _pop_tween.is_valid():
		_pop_tween.kill()
	label.scale = Vector3.ONE * pop_scale
	_pop_tween = create_tween()
	_pop_tween.tween_property(label, "scale", Vector3.ONE, pop_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
