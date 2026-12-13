extends PanelContainer
class_name SpectatorDemoBanner
## Guided demo on the spectator screen (spectator_demo_banner.tscn, under the scoreboard):
## the current step and what the audience is watching (demo_step, see Server/demo.js).
## Hidden when no demo is running.

@onready var _step: Label = $Content/Step
@onready var _text: Label = $Content/Text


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
	_text.text = str(data.get("spectator", ""))
