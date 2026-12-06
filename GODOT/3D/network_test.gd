extends Node
## Headset <-> server connection test.
##
## - Press any controller button: the event goes to the server (xr_input),
##   the server answers (xr_input_ack) and the controller vibrates briefly.
## - Type "ping" in the server console: the server sends server_ping, both
##   controllers vibrate and the headset answers server_ping_ack.
## A text panel in front of the camera shows what is happening.

## Server address. Leave empty to use Network.DEFAULT_URL (ws://localhost:8081),
## which only works when the game runs on the PC (Quest Link / Air Link).
## For a build running on the headset, put the PC's LAN IP printed by the server,
## e.g. "ws://192.168.1.20:8081".
@export var server_url: String = ""
@export_enum("blue", "red") var team: String = "blue"

@export var camera: XRCamera3D
@export var left_controller: XRController3D
@export var right_controller: XRController3D

var _label: Label3D
var _last_sent := "-"
var _last_received := "-"


func _ready() -> void:
	_create_label()

	Network.connected_to_server.connect(_refresh)
	Network.disconnected_from_server.connect(_refresh)
	NetworkBridge.server_message_received.connect(_on_server_message)

	if not Network.registered:
		if server_url != "":
			Network.connect_to_server(server_url)
		Network.register("vr", team)
	else:
		_last_received = "registered as %s %s (id %d)" % [Network.role, Network.team, Network.client_id]
	_refresh()


func _create_label() -> void:
	_label = Label3D.new()
	_label.font_size = 28
	_label.pixel_size = 0.001
	_label.outline_size = 8
	_label.no_depth_test = true  # always visible, even through walls
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.width = 700
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 1 m in front of the eyes, slightly below the center of the view
	_label.position = Vector3(0, -0.25, -1.0)
	if camera:
		camera.add_child(_label)
	else:
		push_warning("NetworkTest: no camera set, the status panel is hidden")


func _on_server_message(message: Dictionary) -> void:
	var type: String = message.get("type", "")
	var data: Dictionary = message.get("data", {})

	match type:
		"xr_input_ack":
			_last_received = "ack: %s %s %s" % [data.get("hand"), data.get("input"), data.get("type")]
			_vibrate(data.get("hand", ""), 0.4, 0.08)
		"server_ping":
			_last_received = "server_ping: \"%s\"" % data.get("message", "")
			_vibrate("left", 1.0, 0.3)
			_vibrate("right", 1.0, 0.3)
			Network.send_message("server_ping_ack", {"id": data.get("id")})
		"hello_ack":
			_last_received = "registered as %s %s (id %d)" % [data.get("role"), data.get("team"), Network.client_id]
		"error":
			_last_received = "ERROR: %s" % data.get("message", "")
		_:
			return  # other messages are not part of this test
	_refresh()


## Called by XRInputReporter.input_event (connected in the scene).
func _on_xr_input(hand: String, input_name: String, type: String, _value: Variant) -> void:
	if type == "pressed":
		_last_sent = "%s %s pressed" % [hand, input_name]
		_refresh()


func _vibrate(hand: String, amplitude: float, duration: float) -> void:
	var controller: XRController3D = null
	if hand == "left":
		controller = left_controller
	elif hand == "right":
		controller = right_controller
	if controller:
		controller.trigger_haptic_pulse("haptic", 0.0, amplitude, duration, 0.0)


func _refresh() -> void:
	if _label == null:
		return
	var status := "CONNECTED" if Network.is_connected_to_server() else "connecting..."
	_label.modulate = Color.GREEN if Network.registered else Color.ORANGE
	_label.text = "Server: %s\n%s\nSent: %s\nReceived: %s" % [
		Network.server_url, status, _last_sent, _last_received]
