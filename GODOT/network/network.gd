extends Node
## Global WebSocket client (autoload "Network").
## Connects to the Node.js server, reconnects automatically and exchanges
## JSON messages shaped like { "type": String, "data": Dictionary }.
##
## Usage from any script:
##     Network.send_message("goal", {"team": "blue"})
##     Network.message_received.connect(_on_network_message)
##
## Each client tells the server what it is (see Server/PROTOCOL.md):
##     Network.register("table")          # the touch table (default)
##     Network.register("vr", "blue")     # a VR headset and its team

signal connected_to_server
signal disconnected_from_server
signal message_received(type: String, data: Dictionary)

## Address of the server. Use the PC's LAN IP (printed by the server at
## startup) when the game runs on another device (tablet, VR headset...).
## Can be overridden at launch:  godot -- --server=ws://192.168.1.20:8081
const DEFAULT_URL := "ws://localhost:8081"
const RECONNECT_DELAY := 2.0
## High-frequency messages that are not printed in debug mode (would flood the output).
const QUIET_TYPES := ["ball_state", "bouncer_state", "player_state", "player_input", "game_state", "power_gauge"]

var server_url := DEFAULT_URL
var auto_reconnect := true
var client_id := -1  ## Id given by the server in the "welcome" message.
var role := "table"  ## "table" or "vr"
var team := ""       ## "blue" or "red" (VR only)
var registered := false  ## True once the server accepted our role (hello_ack).
var vr_players: Dictionary = {}  ## Other connected VR clients: client_id (int) -> team (String)
var vr_token: String = ""  ## Stable per-instance token so reconnects keep the same team/id.
var debug := true

var _socket := WebSocketPeer.new()
var _last_state := WebSocketPeer.STATE_CLOSED
var _reconnect_timer := 0.0
var _wants_connection := false


func _ready() -> void:
	vr_token = "%d-%d" % [Time.get_ticks_usec(), randi()]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server="):
			server_url = arg.trim_prefix("--server=")
		elif arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--team="):
			team = arg.trim_prefix("--team=")
	# Deferred so a scene can call connect_to_server(url) in its own _ready()
	# before the first connection attempt.
	_connect_if_idle.call_deferred()


func _connect_if_idle() -> void:
	if not _wants_connection:
		connect_to_server()


func connect_to_server(url: String = server_url) -> void:
	server_url = url
	_wants_connection = true
	if _socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		# Already connected or connecting somewhere: start over with a fresh socket
		var was_open := _socket.get_ready_state() == WebSocketPeer.STATE_OPEN
		_socket.close()
		_socket = WebSocketPeer.new()
		_last_state = WebSocketPeer.STATE_CLOSED
		registered = false
		if was_open:
			disconnected_from_server.emit()
	_open_socket()


## Sets this client's role and sends it to the server (again on every reconnection).
func register(new_role: String, new_team: String = "") -> void:
	role = new_role
	team = new_team
	registered = false
	if is_connected_to_server():
		_send_hello()


func _send_hello() -> void:
	var data := {"role": role}
	if team != "":
		data["team"] = team
	if role == "vr" and vr_token != "":
		data["token"] = vr_token
	_socket.send_text(JSON.stringify({"type": "hello", "data": data}))


func disconnect_from_server() -> void:
	_wants_connection = false
	_socket.close(1000, "Client closed")


func is_connected_to_server() -> bool:
	return _socket.get_ready_state() == WebSocketPeer.STATE_OPEN


## Sends a { type, data } JSON message. Returns false if not connected.
func send_message(type: String, data: Dictionary = {}) -> bool:
	if not is_connected_to_server():
		push_warning("[Network] Not connected, message '%s' dropped" % type)
		return false
	_socket.send_text(JSON.stringify({"type": type, "data": data}))
	return true


func _open_socket() -> void:
	if debug:
		print("[Network] Connecting to %s ..." % server_url)
	var err := _socket.connect_to_url(server_url)
	if err != OK:
		push_warning("[Network] Unable to connect (error %d)" % err)
	_reconnect_timer = RECONNECT_DELAY


func _process(delta: float) -> void:
	# WebSocketPeer does nothing on its own: it must be polled every frame.
	_socket.poll()
	var state := _socket.get_ready_state()

	if state != _last_state:
		_last_state = state
		match state:
			WebSocketPeer.STATE_OPEN:
				if debug:
					print("[Network] Connected to %s" % server_url)
				connected_to_server.emit()
			WebSocketPeer.STATE_CLOSED:
				if debug:
					print("[Network] Disconnected (code %d, reason: '%s')"
						% [_socket.get_close_code(), _socket.get_close_reason()])
				client_id = -1
				registered = false
				vr_players.clear()
				disconnected_from_server.emit()

	match state:
		WebSocketPeer.STATE_OPEN:
			while _socket.get_available_packet_count() > 0:
				_handle_packet(_socket.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			if _wants_connection and auto_reconnect:
				_reconnect_timer -= delta
				if _reconnect_timer <= 0.0:
					_open_socket()


func _handle_packet(text: String) -> void:
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("type"):
		push_warning("[Network] Ignored invalid message: %s" % text)
		return

	var type: String = parsed["type"]
	var data: Dictionary = parsed.get("data", {}) if parsed.get("data") is Dictionary else {}

	match type:
		"welcome":
			client_id = int(data.get("id", -1))
			_send_hello()
		"hello_ack":
			client_id = int(data.get("id", client_id))
			team = str(data.get("team", "")) if data.get("team") != null else ""
			vr_players.clear()
			registered = true
		"client_joined":
			if data.get("role") == "vr":
				var joined_id: int = int(data.get("id", -1))
				if joined_id != -1 and joined_id != client_id:
					vr_players[joined_id] = str(data.get("team", ""))
		"client_left":
			if data.get("role") == "vr":
				vr_players.erase(int(data.get("id", -1)))
		"error":
			push_warning("[Network] Server error: %s" % data.get("message", ""))

	if debug and type not in QUIET_TYPES:
		print("[Network] <- %s %s" % [type, data])
	message_received.emit(type, data)
