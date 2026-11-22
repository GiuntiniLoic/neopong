class_name XRInputReporter
extends Node

## Unified signal emitted for every XR input worth reporting.
## type: "pressed" | "released" | "float" | "vector2"
signal input_event(hand: String, input_name: String, type: String, value: Variant)

@export var player_id: String = "player_1"
@export var left_controller: XRController3D
@export var right_controller: XRController3D

## If true, events are also sent to the NetworkBridge autoload
@export var forward_to_network: bool = true
## Prints every event in the console (useful to test without a server)
@export var debug_print: bool = false

## Minimum change of an analog value before it is reported again
@export var float_threshold: float = 0.05
## Minimum delay between two reports of the same analog input
@export var float_min_interval_ms: int = 50
## Inputs that are never reported (joysticks are already used for local movement)
@export var ignored_inputs: PackedStringArray = ["primary"]

# Last reported value and timestamp, indexed by "hand:input"
var _last_values: Dictionary = {}
var _last_times: Dictionary = {}


func _ready() -> void:
	_connect_controller(left_controller, "left")
	_connect_controller(right_controller, "right")


func _connect_controller(controller: XRController3D, hand: String) -> void:
	if controller == null:
		push_warning("XRInputReporter: missing controller for hand '%s'" % hand)
		return
	# Bound arguments are appended after the signal arguments
	controller.button_pressed.connect(_on_button_pressed.bind(hand))
	controller.button_released.connect(_on_button_released.bind(hand))
	controller.input_float_changed.connect(_on_float_changed.bind(hand))
	controller.input_vector2_changed.connect(_on_vector2_changed.bind(hand))


func _on_button_pressed(input_name: String, hand: String) -> void:
	if input_name in ignored_inputs:
		return
	_report(hand, input_name, "pressed", true)


func _on_button_released(input_name: String, hand: String) -> void:
	if input_name in ignored_inputs:
		return
	_report(hand, input_name, "released", false)


func _on_float_changed(input_name: String, value: float, hand: String) -> void:
	if input_name in ignored_inputs:
		return

	var key := "%s:%s" % [hand, input_name]
	var now := Time.get_ticks_msec()
	var last_value: float = _last_values.get(key, 0.0)
	var last_time: int = _last_times.get(key, 0)

	# Always report the "edges" (fully released / fully pressed), otherwise throttle
	var is_edge := (is_zero_approx(value) or is_equal_approx(value, 1.0)) \
			and not is_equal_approx(value, last_value)
	var is_significant := absf(value - last_value) >= float_threshold \
			and (now - last_time) >= float_min_interval_ms

	if not (is_edge or is_significant):
		return

	_last_values[key] = value
	_last_times[key] = now
	_report(hand, input_name, "float", snappedf(value, 0.01))


func _on_vector2_changed(input_name: String, value: Vector2, hand: String) -> void:
	if input_name in ignored_inputs:
		return

	var key := "%s:%s" % [hand, input_name]
	var now := Time.get_ticks_msec()
	var last_value: Vector2 = _last_values.get(key, Vector2.ZERO)
	var last_time: int = _last_times.get(key, 0)

	var is_edge := value == Vector2.ZERO and last_value != Vector2.ZERO
	var is_significant := value.distance_to(last_value) >= float_threshold \
			and (now - last_time) >= float_min_interval_ms

	if not (is_edge or is_significant):
		return

	_last_values[key] = value
	_last_times[key] = now
	_report(hand, input_name, "vector2", [snappedf(value.x, 0.01), snappedf(value.y, 0.01)])


func _report(hand: String, input_name: String, type: String, value: Variant) -> void:
	input_event.emit(hand, input_name, type, value)

	if debug_print:
		print("[XRInput] %s | %s | %s | %s" % [hand, input_name, type, str(value)])

	if not forward_to_network:
		return

	var bridge := get_node_or_null("/root/NetworkBridge")
	if bridge == null:
		return

	bridge.send_event({
		"player_id": player_id,
		"hand": hand,
		"input": input_name,
		"type": type,
		"value": value,
		"timestamp_ms": Time.get_ticks_msec(),
	})
