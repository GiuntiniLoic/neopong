extends PanelContainer
class_name SpectatorScoreboard
## Score and timer at the top of the spectator screen (spectator_scoreboard.tscn),
## from the server's game_state: red score on the left, blue on the right (like the
## two halves of the screen), time left or the phase of the match in the middle.

@onready var _red_score: Label = $Content/RedScore
@onready var _blue_score: Label = $Content/BlueScore
@onready var _timer: Label = $Content/Middle/Timer
@onready var _phase: Label = $Content/Middle/Phase


func _ready() -> void:
	Network.message_received.connect(_on_network_message)
	_show_phase("lobby", 0, 0)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "game_state":
		return
	var scores: Dictionary = data.get("scores", {})
	var red := int(scores.get("red", 0))
	var blue := int(scores.get("blue", 0))
	_red_score.text = str(red)
	_blue_score.text = str(blue)
	var seconds := int(data.get("time_left", 0))
	_timer.text = "%d:%02d" % [seconds / 60, seconds % 60]
	_show_phase(str(data.get("phase", "lobby")), red, blue)


func _show_phase(phase: String, red: int, blue: int) -> void:
	match phase:
		"lobby":
			_phase.text = "EN ATTENTE DES JOUEURS"
		"countdown":
			_phase.text = "PRÉPAREZ-VOUS"
		"playing":
			_phase.text = ""
		"goal_replay":
			_phase.text = "REPLAY x0.75"
		"awaiting_launch":
			_phase.text = "EN ATTENTE DE RELANCE"
		"finished":
			_phase.text = "VICTOIRE DES ROUGES" if red > blue else "VICTOIRE DES BLEUS" if blue > red else "ÉGALITÉ"
	_phase.visible = _phase.text != ""
