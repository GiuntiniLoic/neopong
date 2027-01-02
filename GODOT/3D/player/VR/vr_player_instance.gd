extends Node3D
class_name VRPlayerInstance
## Local VR player instance.
## Server-assigned identity (player_id, server_url, team) is stored here
## rather than configured in the inspector.

## Controller button action that fires a punch from the corresponding hand.
@export var punch_action: String = "trigger_click"

var player_id: int = -1
var server_url: String = ""
var team: String = ""

@onready var puppet_player: CharacterBody3D = $PuppetPlayer
@onready var player_sync: VRPlayerSync = $VRPlayerSync
@onready var score_ui: ScoreUI = $PuppetPlayer/XROrigin3D/XRCamera3D/ScoreUi
@onready var action_lines: ActionLines = $PuppetPlayer/XROrigin3D/XRCamera3D/ActionLines
@onready var final_result_ui: FinalResultUI = $PuppetPlayer/XROrigin3D/XRCamera3D/FinalResultUi
@onready var left_controller: XRController3D = $PuppetPlayer/XROrigin3D/LeftHandController
@onready var right_controller: XRController3D = $PuppetPlayer/XROrigin3D/RightHandController
@onready var punch_cooldown_left: PunchCooldownUI = $PuppetPlayer/XROrigin3D/XRCamera3D/PunchCooldownLeft
@onready var punch_cooldown_right: PunchCooldownUI = $PuppetPlayer/XROrigin3D/XRCamera3D/PunchCooldownRight


func _ready() -> void:
	Network.message_received.connect(_on_network_message)
	if left_controller:
		left_controller.button_pressed.connect(_on_controller_button_pressed.bind("left", left_controller))
	if right_controller:
		right_controller.button_pressed.connect(_on_controller_button_pressed.bind("right", right_controller))
	if puppet_player:
		puppet_player.punch_fired.connect(_on_punch_fired)
		puppet_player.punch_cooldown_changed.connect(_on_punch_cooldown_changed)
		puppet_player.punch_cooldown_finished.connect(_on_punch_cooldown_finished)


## Fires a punch from the pressed controller's hand and gives a short haptic pulse.
func _on_controller_button_pressed(action: String, hand: String, controller: XRController3D) -> void:
	if action == punch_action and puppet_player and puppet_player.fire_punch(hand):
		controller.trigger_haptic_pulse("haptic", 0.0, 0.7, 0.1, 0.0)


func _on_punch_fired(hand: String, spawn_pos: Vector3, spawn_rot: Quaternion, direction: Vector3) -> void:
	if player_sync and puppet_player:
		player_sync.send_punch_fired(hand, spawn_pos, spawn_rot, direction, puppet_player.punch_speed, puppet_player.get_active_punch_cooldown())


func _on_punch_cooldown_changed(hand: String, time_left: float, duration: float) -> void:
	var ui := punch_cooldown_left if hand == "left" else punch_cooldown_right
	if ui:
		ui.set_cooldown(time_left, duration)


func _on_punch_cooldown_finished(hand: String) -> void:
	var ui := punch_cooldown_left if hand == "left" else punch_cooldown_right
	if ui:
		ui.finish_cooldown()


func _on_network_message(type: String, data: Dictionary) -> void:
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
	if player_sync and mapping != null:
		player_sync.board_mapping = mapping
