extends Node3D
class_name ScoreUI

## Emitted when the score pops after a goal; `duration` = whole animation, in seconds.
## Other HUD elements can move out of the way meanwhile (see make_room_for_score.gd).
signal pop_started(duration: float)

const TEAM_COLORS := {
	"blue": Color(0.553, 0.628, 1.0, 1.0),
	"red": Color(1.0, 0.478, 0.41, 1.0),
}

@export var pop_scale_multiplier: float = 2
@export var pop_duration: float = 1.2
@export var pop_transition_time: float = 0.15
@export var pop_offset: Vector3 = Vector3(0.0, -0.18, 0.0)

@onready var own_team_label: Label3D = $OwnTeamScore
@onready var opposing_team_label: Label3D = $OpposingTeamScore
@onready var cheer_player: AudioStreamPlayer = $AudioStreamPlayer

var _team: String = ""
var _own_score: int = 0
var _opp_score: int = 0
var _has_initial_scores: bool = false
var _base_scale: Vector3 = Vector3.ONE
var _base_position: Vector3 = Vector3.ZERO
var _scale_tween: Tween = null
var _pos_tween: Tween = null


func _ready() -> void:
	_base_scale = scale
	_base_position = position
	if Network.team != "":
		_team = Network.team
	_apply_team_colors()
	_update_labels(0, 0)
	Network.message_received.connect(_on_network_message)


func set_team(assigned_team: String) -> void:
	_team = assigned_team
	if is_node_ready():
		_apply_team_colors()


func _get_own_team() -> String:
	if _team != "":
		return _team
	if Network.team != "":
		return Network.team
	return "blue"


func _apply_team_colors() -> void:
	var own_team: String = _get_own_team()
	var opp_team: String = "red" if own_team == "blue" else "blue"
	own_team_label.modulate = TEAM_COLORS.get(own_team, Color.WHITE)
	opposing_team_label.modulate = TEAM_COLORS.get(opp_team, Color.WHITE)


func _update_labels(own_score: int, opp_score: int) -> void:
	own_team_label.text = str(own_score)
	opposing_team_label.text = str(opp_score)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "game_state" and type != "goal":
		return

	var scores: Dictionary = data.get("scores", {})
	var own_team: String = _get_own_team()
	var opp_team: String = "red" if own_team == "blue" else "blue"
	var new_own: int = int(scores.get(own_team, 0))
	var new_opp: int = int(scores.get(opp_team, 0))

	_apply_team_colors()
	_update_labels(new_own, new_opp)

	var score_changed: bool = _has_initial_scores and (new_own != _own_score or new_opp != _opp_score)
	_own_score = new_own
	_opp_score = new_opp
	_has_initial_scores = true

	if type == "goal" or score_changed:
		_on_score_updated()


func _on_score_updated() -> void:
	if cheer_player:
		cheer_player.play()
	_play_pop_animation()


func _play_pop_animation() -> void:
	pop_started.emit(pop_duration + 2.0 * pop_transition_time)
	if _scale_tween and _scale_tween.is_valid():
		_scale_tween.kill()

	_scale_tween = create_tween()
	_scale_tween.tween_property(self, "scale", _base_scale * pop_scale_multiplier, pop_transition_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_scale_tween.tween_interval(pop_duration)
	_scale_tween.tween_property(self, "scale", _base_scale, pop_transition_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	
	if _pos_tween and _pos_tween.is_valid():
		_pos_tween.kill()

	_pos_tween = create_tween()
	_pos_tween.tween_property(self, "position", _base_position + pop_offset, pop_transition_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pos_tween.tween_interval(pop_duration)
	_pos_tween.tween_property(self, "position", _base_position, pop_transition_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
