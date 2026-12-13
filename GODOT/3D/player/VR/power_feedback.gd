extends Node
class_name PowerFeedback
## Haptic feedback for the power the VR player activates itself: the slingshot, with the
## left X button (the table activates it, see board.gd, and answers power_activate).
##   - activated: two strong pulses in the hand that pressed the button
##   - not available (XP under half, boost running...): one short light pulse
## Only for this player's own presses: a slingshot started from the table's button
## gives no feedback here. In vr_player_instance.tscn.

## The controller whose button activates the power (left hand)
@export var controller: XRController3D
## Button that activates the slingshot (see board.gd)
@export var power_action: String = "ax_button"
## Name of the power in power_activate messages
@export var power_name: String = "slingshot"
## Light pulse when the button is pressed but the power does not start
@export var feedback_when_unavailable: bool = true
## How long to wait for the table's answer before considering the press refused (seconds)
@export var answer_timeout: float = 0.6

var _waiting := false
var _wait_id := 0


func _ready() -> void:
	if controller:
		controller.button_pressed.connect(_on_button_pressed)
	Network.message_received.connect(_on_network_message)


func _on_button_pressed(action: String) -> void:
	if action != power_action or not Network.is_connected_to_server():
		return
	_waiting = true
	_wait_id += 1
	var this_wait := _wait_id
	await get_tree().create_timer(answer_timeout).timeout
	if _waiting and this_wait == _wait_id:
		_waiting = false
		if feedback_when_unavailable:
			_pulse(0.25, 0.06)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "power_activate" or not _waiting:
		return
	if data.get("power") == power_name and str(data.get("team", "")) == Network.team:
		_waiting = false
		_pulse(1.0, 0.12)
		_pulse(1.0, 0.18, 0.2)


func _pulse(amplitude: float, duration: float, delay: float = 0.0) -> void:
	if controller:
		controller.trigger_haptic_pulse("haptic", 0.0, amplitude, duration, delay)
