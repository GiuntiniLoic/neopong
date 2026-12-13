extends Node3D
class_name DemoPanelUi
## Guided demo in the headset (scene: demo_panel_ui.tscn, under the XRCamera3D of
## vr_player_instance.tscn, at the bottom of the view). Shows the current step sent by
## the server (demo_step, see Server/demo.js): what to do, then "Done!" once this
## player did it. Hidden when no demo is running.

@onready var _step: Label3D = $Step
@onready var _text: Label3D = $Text
@onready var _status: Label3D = $Status


func _ready() -> void:
	visible = false
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "demo_step":
		return
	visible = bool(data.get("active", false))
	if not visible:
		return
	_step.text = "DEMO  %d/%d  -  %s" % [int(data.get("index", 0)) + 1, int(data.get("total", 0)), str(data.get("title", ""))]
	_text.text = str(data.get("vr", ""))
	var done: Dictionary = data.get("done", {})
	if data.get("complete", false):
		_status.text = "Well done!"
	elif done.get(Network.team, false):
		_status.text = "Done! Waiting for the others..."
	else:
		_status.text = ""
