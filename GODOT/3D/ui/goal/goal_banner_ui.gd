extends Node3D
class_name GoalBannerUI
## Displays a 5-second GOAL! message in the VR headset when a goal is scored,
## and prompts the scoring team's VR player to press B/Y to relaunch the ball
## after the post-replay delay.

const GOAL_DISPLAY_S := 5.0
const TEAM_COLORS := {
	"blue": Color(0.45, 0.65, 1.0, 1.0),
	"red": Color(1.0, 0.4, 0.38, 1.0),
}

var team: String = ""

var _goal_label: Label3D
var _prompt_label: Label3D
var _goal_timer: Timer
var _server_phase: String = ""
var _scoring_team: String = ""
var _can_launch: bool = false


func _ready() -> void:
	position = Vector3(0.0, 0.05, -1.05)

	_goal_label = Label3D.new()
	_goal_label.font_size = 72
	_goal_label.pixel_size = 0.0022
	_goal_label.outline_size = 12
	_goal_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	_goal_label.position = Vector3(0.0, 0.06, 0.0)
	_goal_label.visible = false
	add_child(_goal_label)

	_prompt_label = Label3D.new()
	_prompt_label.font_size = 42
	_prompt_label.pixel_size = 0.002
	_prompt_label.outline_size = 10
	_prompt_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	_prompt_label.position = Vector3(0.0, -0.10, 0.0)
	_prompt_label.visible = false
	add_child(_prompt_label)

	_goal_timer = Timer.new()
	_goal_timer.one_shot = true
	_goal_timer.wait_time = GOAL_DISPLAY_S
	_goal_timer.timeout.connect(func(): _goal_label.visible = false)
	add_child(_goal_timer)

	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"goal":
			var scorer := str(data.get("team", ""))
			_show_goal_banner(scorer)
		"launch_ready":
			_can_launch = true
			if _server_phase == "awaiting_launch":
				_update_prompt()
		"game_state":
			var phase := str(data.get("phase", ""))
			_scoring_team = str(data.get("scoring_team", _scoring_team))
			_can_launch = bool(data.get("can_launch", false))
			if phase != _server_phase:
				_server_phase = phase
			if phase == "awaiting_launch":
				_update_prompt()
			else:
				_prompt_label.visible = false


func _show_goal_banner(scorer: String) -> void:
	var label_team := "BLUE" if scorer == "blue" else "RED"
	_goal_label.text = "GOAL!\n%s SCORED!" % label_team
	_goal_label.modulate = TEAM_COLORS.get(scorer, Color.WHITE)
	_goal_label.visible = true
	_goal_timer.start(GOAL_DISPLAY_S)


func _update_prompt() -> void:
	var own_team := team if team != "" else Network.team
	if _scoring_team != "" and own_team == _scoring_team:
		if _can_launch:
			_prompt_label.text = "Press B / Y to launch the ball!"
			_prompt_label.modulate = Color(0.4, 1.0, 0.5, 1.0)
		else:
			_prompt_label.text = "Get ready to launch..."
			_prompt_label.modulate = Color(1.0, 0.9, 0.4, 1.0)
	else:
		var scorer_name := "BLUE" if _scoring_team == "blue" else "RED"
		_prompt_label.text = "Waiting for %s to launch..." % scorer_name
		_prompt_label.modulate = Color(0.85, 0.9, 1.0, 1.0)
	_prompt_label.visible = true
