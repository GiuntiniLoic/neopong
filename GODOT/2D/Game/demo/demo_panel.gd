extends Control
class_name DemoPanel
## Guided demo on the table (scene: demo_panel.tscn, in board.tscn's CanvasLayer).
## Shows the current step sent by the server (demo_step, see Server/demo.js) twice,
## turned toward each end of the table like the countdown: red players on the left,
## blue players on the right. Under the text, whether that team's VR player has done
## its part. The Skip button lets the presenter move to the next step.
## Hidden when no demo is running.

@export var done_color: Color = Color(0.4, 1.0, 0.5)
@export var waiting_color: Color = Color(1, 1, 1, 0.7)

## One side per team: [step label, text label, status label]
@onready var _sides: Dictionary = {
	"red": [$RedSide/Content/Step, $RedSide/Content/Text, $RedSide/Content/Status],
	"blue": [$BlueSide/Content/Step, $BlueSide/Content/Text, $BlueSide/Content/Status],
}
@onready var _skip: Button = $SkipButton


func _ready() -> void:
	visible = false
	_skip.pressed.connect(func(): Network.send_message("demo_next"))
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "demo_step":
		return
	visible = bool(data.get("active", false))
	if not visible:
		return
	var done: Dictionary = data.get("done", {})
	var vr_teams: Array = data.get("vr_teams", [])
	var step_text := "DÉMO  %d/%d  -  %s" % [int(data.get("index", 0)) + 1, int(data.get("total", 0)), str(data.get("title", ""))]
	for team in _sides:
		var labels: Array = _sides[team]
		labels[0].text = step_text
		labels[1].text = str(data.get("table", ""))
		var status: Label = labels[2]
		if data.get("complete", false):
			status.text = "Bravo !"
			status.modulate = done_color
		elif done.get(team, false):
			status.text = "Votre coéquipier VR l'a fait !"
			status.modulate = done_color
		elif team in vr_teams:
			status.text = ""
		else:
			status.text = "(pas de joueur VR dans votre équipe)"
			status.modulate = waiting_color
		status.visible = status.text != ""
