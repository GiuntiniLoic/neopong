extends Node3D
class_name FinalResultUI

@onready var result_sprite: AnimatedSprite3D = $ResultSprite

var _team: String = ""
var _server_phase: String = ""


func _ready() -> void:
	visible = false
	if Network.team != "":
		_team = Network.team
	Network.message_received.connect(_on_network_message)


func set_team(assigned_team: String) -> void:
	_team = assigned_team


func _get_own_team() -> String:
	if _team != "":
		return _team
	if Network.team != "":
		return Network.team
	return "blue"


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "game_state":
		return

	var phase: String = str(data.get("phase", "lobby"))
	if phase == _server_phase:
		return
	_server_phase = phase

	if phase == "finished":
		_show_from_scores(data.get("scores", {}))
	else:
		visible = false


func _show_from_scores(scores: Dictionary) -> void:
	var own_team: String = _get_own_team()
	var opp_team: String = "red" if own_team == "blue" else "blue"
	var own_score: int = int(scores.get(own_team, 0))
	var opp_score: int = int(scores.get(opp_team, 0))

	if own_score > opp_score:
		result_sprite.play("victory")
	elif own_score < opp_score:
		result_sprite.play("loss")
	else:
		result_sprite.play("draw")
	visible = true
