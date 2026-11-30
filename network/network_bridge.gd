extends Node
## Abstraction layer between the game and the server.
## The server developer only has to fill _transmit() and call
## _on_raw_message_received() when data arrives.

## Emitted when the server sends a message (already parsed as a Dictionary)
signal server_message_received(message: Dictionary)

var debug_print: bool = false


## Called by the game to send an event to the server.
func send_event(payload: Dictionary) -> void:
	var json := JSON.stringify(payload)
	if debug_print:
		print("[NetworkBridge] OUT: ", json)
	_transmit(json)


## TODO (server side): send the JSON string through WebSocket / REST / SSE.
func _transmit(_json: String) -> void:
	pass


## TODO (server side): call this with every raw message received from the server.
func _on_raw_message_received(raw: String) -> void:
	if debug_print:
		print("[NetworkBridge] IN: ", raw)
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		server_message_received.emit(parsed)
	else:
		push_warning("NetworkBridge: invalid message received: %s" % raw)
