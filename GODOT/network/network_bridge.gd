extends Node
## Abstraction layer between the game and the server.
## Game code (e.g. XRInputReporter) only talks to this node; the actual
## WebSocket connection lives in the Network autoload (network.gd).

## Emitted when the server sends a message.
## message = { "type": String, "data": Dictionary }
signal server_message_received(message: Dictionary)

## Message type used for the XR controller events (see Server/PROTOCOL.md)
const XR_INPUT_TYPE := "xr_input"

var debug_print: bool = false


func _ready() -> void:
	Network.message_received.connect(_on_network_message)


## Called by the game to send an XR input event to the server.
func send_event(payload: Dictionary) -> void:
	if debug_print:
		print("[NetworkBridge] OUT: ", JSON.stringify(payload))
	_transmit(payload)


func _transmit(payload: Dictionary) -> void:
	Network.send_message(XR_INPUT_TYPE, payload)


func _on_network_message(type: String, data: Dictionary) -> void:
	if debug_print:
		print("[NetworkBridge] IN: ", type, " ", data)
	server_message_received.emit({"type": type, "data": data})
