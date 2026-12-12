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
## Emitted when the connection status text changes (searching, server found...).
signal status_changed

## Address of the server. Leave empty (default): the server is found automatically
## on the local network, whatever computer runs it (see "Discovery" below).
## Can be forced at launch:  godot -- --server=ws://192.168.1.20:8081
const DEFAULT_URL := ""
const RECONNECT_DELAY := 2.0

## Discovery: the client broadcasts DISCOVERY_MESSAGE on the local network (UDP),
## the server (server.js) answers { "service": "neopong", "port": 8081 } and the
## client connects to the address the answer came from.
const DISCOVERY_PORT := 8082
const DISCOVERY_MESSAGE := "NEOPONG_DISCOVER"
const DISCOVERY_INTERVAL := 1.0
## After this many failed connections to a server found by discovery, search again
## (the server was restarted on another computer, the Wi-Fi changed...).
const MAX_FAILED_ATTEMPTS := 3
## High-frequency messages that are not printed in debug mode (would flood the output).
const QUIET_TYPES := ["ball_state", "bouncer_state", "projectile_state", "player_state", "player_input", "game_state", "power_gauge", "xr_input"]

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

var discovering := false  ## True while searching for the server on the network.
var _discovery: PacketPeerUDP
var _discovery_timer := 0.0
var _url_was_discovered := false
var _attempt_opened := true
var _failed_attempts := 0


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


## Connects to `url`, or searches for the server on the network if `url` is empty.
func connect_to_server(url: String = server_url) -> void:
	_wants_connection = true
	if url == "":
		_start_discovery()
		return
	_stop_discovery()
	if url == server_url and _socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		return  # already connected (or connecting) to this server
	server_url = url
	_url_was_discovered = false
	_failed_attempts = 0
	_attempt_opened = true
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
	_stop_discovery()
	_socket.close(1000, "Client closed")


## Short human-readable connection status, for waiting screens.
func get_status_text() -> String:
	if is_connected_to_server():
		return "Connected to %s" % server_url
	if discovering or server_url == "":
		return "Searching for the server on the network..."
	return "Connecting to %s..." % server_url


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
	# A server found by discovery that keeps refusing: it moved, search again
	if not _attempt_opened:
		_failed_attempts += 1
	if _url_was_discovered and _failed_attempts >= MAX_FAILED_ATTEMPTS:
		if debug:
			print("[Network] %s does not answer anymore" % server_url)
		server_url = ""
		_url_was_discovered = false
		_failed_attempts = 0
		_attempt_opened = true
		_start_discovery()
		return
	_attempt_opened = false
	if debug:
		print("[Network] Connecting to %s ..." % server_url)
	var err := _socket.connect_to_url(server_url)
	if err != OK:
		push_warning("[Network] Unable to connect (error %d)" % err)
	_reconnect_timer = RECONNECT_DELAY


func _process(delta: float) -> void:
	if discovering:
		_poll_discovery(delta)

	# WebSocketPeer does nothing on its own: it must be polled every frame.
	_socket.poll()
	var state := _socket.get_ready_state()

	if state != _last_state:
		_last_state = state
		match state:
			WebSocketPeer.STATE_OPEN:
				if debug:
					print("[Network] Connected to %s" % server_url)
				_attempt_opened = true
				_failed_attempts = 0
				connected_to_server.emit()
				status_changed.emit()
			WebSocketPeer.STATE_CLOSED:
				if debug:
					print("[Network] Disconnected (code %d, reason: '%s')"
						% [_socket.get_close_code(), _socket.get_close_reason()])
				client_id = -1
				registered = false
				vr_players.clear()
				disconnected_from_server.emit()
				status_changed.emit()

	match state:
		WebSocketPeer.STATE_OPEN:
			while _socket.get_available_packet_count() > 0:
				_handle_packet(_socket.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			if _wants_connection and auto_reconnect and not discovering and server_url != "":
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


# --- Discovery -------------------------------------------------------------------

func _start_discovery() -> void:
	if discovering:
		return
	discovering = true
	server_url = ""
	_discovery = PacketPeerUDP.new()
	_discovery.set_broadcast_enabled(true)
	var err := _discovery.bind(0)  # any free port, the server answers to it
	if err != OK:
		push_warning("[Network] Discovery: unable to open a UDP socket (error %d)" % err)
	_discovery_timer = 0.0
	if debug:
		print("[Network] Searching for the server on the local network...")
	status_changed.emit()


func _stop_discovery() -> void:
	discovering = false
	if _discovery:
		_discovery.close()
		_discovery = null


func _poll_discovery(delta: float) -> void:
	_discovery_timer -= delta
	if _discovery_timer <= 0.0:
		_discovery_timer = DISCOVERY_INTERVAL
		var message := DISCOVERY_MESSAGE.to_utf8_buffer()
		for address in _discovery_addresses():
			_discovery.set_dest_address(address, DISCOVERY_PORT)
			_discovery.put_packet(message)

	while _discovery and _discovery.get_available_packet_count() > 0:
		var packet := _discovery.get_packet()
		var ip := _discovery.get_packet_ip()
		var reply = JSON.parse_string(packet.get_string_from_utf8())
		if reply is Dictionary and reply.get("service") == "neopong" and ip != "":
			var url := "ws://%s:%d" % [ip, int(reply.get("port", 8081))]
			if debug:
				print("[Network] Server found at %s" % url)
			_stop_discovery()
			connect_to_server(url)
			_url_was_discovered = true
			status_changed.emit()
			return


## Where to send the discovery request: this computer (server on the same PC),
## the whole network, and each local subnet (PCs with several network cards).
func _discovery_addresses() -> PackedStringArray:
	var addresses := PackedStringArray(["127.0.0.1", "255.255.255.255"])
	for local_ip in IP.get_local_addresses():
		var parts := local_ip.split(".")
		if parts.size() == 4 and not local_ip.begins_with("127.") and not local_ip.begins_with("169.254."):
			var broadcast := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
			if broadcast not in addresses:
				addresses.append(broadcast)
	return addresses
