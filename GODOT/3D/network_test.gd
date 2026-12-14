extends Node
## Headset <-> server connection test.
##
## - The panel shows the connection status and the server's address, only while
##   the headset is not connected yet (or after an error): once registered it hides,
##   so it does not clutter the player's view. It comes back if the connection drops.
## - Type "ping" in the server console: the server sends server_ping, both
##   controllers vibrate and the headset answers server_ping_ack.
## A ping or an error shows the panel for a few seconds even when connected.

## Server address. Leave empty (recommended): the server is found automatically
## on the local network (see network.gd). Only set it to force a specific server,
## e.g. "ws://192.168.1.20:8081".
@export var server_url: String = ""

@export var camera: XRCamera3D
@export var left_controller: XRController3D
@export var right_controller: XRController3D

var _label: Label3D
var _last_received := "-"
## Show the panel until this time even when connected (ping, error), in seconds
var _show_until := 0.0
## How long a ping or an error stays visible once connected, in seconds
const MESSAGE_DURATION := 4.0


func _ready() -> void:
	_create_label()

	Network.connected_to_server.connect(_refresh)
	Network.disconnected_from_server.connect(_refresh)
	NetworkBridge.server_message_received.connect(_on_server_message)

	if not Network.registered:
		if server_url != "":
			Network.connect_to_server(server_url)
		Network.register("vr")
	else:
		_last_received = "enregistré comme %s %s (id %d)" % [Network.role, Network.team, Network.client_id]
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
		"server_ping":
			_last_received = "server_ping: \"%s\"" % data.get("message", "")
			_show_for_a_while()
			_vibrate("left", 1.0, 0.3)
			_vibrate("right", 1.0, 0.3)
			Network.send_message("server_ping_ack", {"id": data.get("id")})
		"hello_ack":
			_last_received = "enregistré comme %s %s (id %d)" % [data.get("role"), data.get("team"), Network.client_id]
		"error":
			_last_received = "ERREUR : %s" % data.get("message", "")
			_show_for_a_while()
		_:
			return  # other messages are not part of this test
	_refresh()


func _show_for_a_while() -> void:
	_show_until = Time.get_ticks_msec() / 1000.0 + MESSAGE_DURATION
	get_tree().create_timer(MESSAGE_DURATION + 0.1).timeout.connect(_refresh)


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
	# Hidden once the headset is registered, except right after a ping or an error
	var recent_message := Time.get_ticks_msec() / 1000.0 < _show_until
	_label.visible = not Network.registered or recent_message
	var status := "CONNECTÉ" if Network.is_connected_to_server() else "connexion..."
	_label.modulate = Color.GREEN if Network.registered else Color.ORANGE
	_label.text = "Serveur : %s\n%s\nReçu : %s" % [
		Network.server_url, status, _last_received]
