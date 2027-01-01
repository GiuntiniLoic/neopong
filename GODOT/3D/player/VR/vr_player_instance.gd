extends Node3D
class_name VRPlayerInstance
## Local VR player instance.
## Server-assigned identity (player_id, server_url, team) is stored here
## rather than configured in the inspector.

var player_id: int = -1
var server_url: String = ""
var team: String = ""

@onready var puppet_player: CharacterBody3D = $PuppetPlayer
@onready var player_sync: VRPlayerSync = $VRPlayerSync
@onready var score_ui: ScoreUI = $PuppetPlayer/XROrigin3D/XRCamera3D/ScoreUi
@onready var action_lines: ActionLines = $PuppetPlayer/XROrigin3D/XRCamera3D/ActionLines
@onready var final_result_ui: FinalResultUI = $PuppetPlayer/XROrigin3D/XRCamera3D/FinalResultUi
@onready var xr_camera: XRCamera3D = $PuppetPlayer/XROrigin3D/XRCamera3D
@onready var vr_input: VRPlayerInput = $VRPlayerInput

var goal_banner_ui: GoalBannerUI


func _ready() -> void:
	goal_banner_ui = GoalBannerUI.new()
	goal_banner_ui.name = "GoalBannerUi"
	if xr_camera:
		xr_camera.add_child(goal_banner_ui)
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type == "game_state":
		var phase := str(data.get("phase", ""))
		if vr_input:
			vr_input.inputs_disabled = (phase == "goal_replay")
		return
	if type != "power_activate":
		return
	if data.get("power") != "boost":
		return
	if team != "" and str(data.get("team", "")) == team:
		if puppet_player and puppet_player.has_method("activate_speed_boost"):
			puppet_player.activate_speed_boost(5.0)
		if action_lines and action_lines.has_method("activate"):
			action_lines.activate(5.0)


## Configures this local VR player using the identity assigned by the server.
func configure(assigned_id: int, url: String, assigned_team: String, mapping: BoardMapping = null) -> void:
	player_id = assigned_id
	server_url = url
	team = assigned_team

	if puppet_player and puppet_player.has_method("set_team_color"):
		puppet_player.set_team_color(team)
	if score_ui and score_ui.has_method("set_team"):
		score_ui.set_team(team)
	if final_result_ui and final_result_ui.has_method("set_team"):
		final_result_ui.set_team(team)
	if goal_banner_ui:
		goal_banner_ui.team = team
	if player_sync and mapping != null:
		player_sync.board_mapping = mapping
