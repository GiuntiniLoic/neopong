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
@onready var network_test: Node = $NetworkTest


## Configures this local VR player using the identity assigned by the server.
func configure(assigned_id: int, url: String, assigned_team: String, mapping: BoardMapping = null) -> void:
	player_id = assigned_id
	server_url = url
	team = assigned_team

	if puppet_player and puppet_player.has_method("set_team_color"):
		puppet_player.set_team_color(team)
	if player_sync and mapping != null:
		player_sync.board_mapping = mapping
	if network_test:
		network_test.server_url = server_url
		network_test.team = team
