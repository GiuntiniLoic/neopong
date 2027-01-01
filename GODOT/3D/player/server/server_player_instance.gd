extends Node3D
class_name ServerPlayerInstance
## Remote VR player instance driven by inputs from the server.
## Includes desync detection and automatic resync against authoritative player_state.

## Position drift (meters) above which we smoothly pull the puppet toward the server position.
@export var soft_resync_distance: float = 0.15
## Position drift (meters) above which we immediately snap to the server position.
@export var hard_resync_distance: float = 1.5
## Speed at which soft desync correction interpolates toward the authoritative position.
@export var resync_lerp_speed: float = 10.0

var player_id: int = -1
var server_url: String = ""
var team: String = ""
var board_mapping: BoardMapping = null

var _authoritative_pos: Vector3 = Vector3.ZERO
var _has_authoritative_pos: bool = false
var replay_mode: bool = false

@onready var puppet_player: CharacterBody3D = $PuppetPlayer
@onready var server_input: ServerPlayerInput = $ServerPlayerInput


func _ready() -> void:
	Network.message_received.connect(_on_network_message)


## Configures this remote player using the identity assigned by the server.
func configure(assigned_id: int, url: String, assigned_team: String, mapping: BoardMapping = null) -> void:
	player_id = assigned_id
	server_url = url
	team = assigned_team
	board_mapping = mapping

	if server_input:
		server_input.player_id = player_id
		server_input.team = team
		server_input.target_puppet = puppet_player
	if puppet_player and puppet_player.has_method("set_team_color"):
		puppet_player.set_team_color(team)


func set_replay_mode(enabled: bool) -> void:
	replay_mode = enabled
	if server_input:
		server_input.set_physics_process(not enabled)
	if puppet_player:
		puppet_player.set_physics_process(not enabled)


func _physics_process(delta: float) -> void:
	if replay_mode or not _has_authoritative_pos or puppet_player == null:
		return

	# Compare horizontal + vertical drift against the latest authoritative server pose.
	var offset: Vector3 = _authoritative_pos - puppet_player.global_position
	var distance: float = offset.length()

	if distance > hard_resync_distance:
		# Large desync: snap immediately and reset velocity so it doesn't overshoot.
		puppet_player.global_position = _authoritative_pos
		puppet_player.velocity = Vector3.ZERO
	elif distance > soft_resync_distance:
		# Small drift: gently nudge back into sync without jarring visual teleporting.
		var weight: float = minf(1.0, resync_lerp_speed * delta)
		puppet_player.global_position = puppet_player.global_position.lerp(_authoritative_pos, weight)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"player_state":
			if not _matches_player(data):
				return

			var x: float = float(data.get("x", 0.0))
			var y: float = float(data.get("y", 0.0))
			var height: float = float(data.get("height", 0.0))

			if board_mapping != null:
				_authoritative_pos = board_mapping.board_to_world(x, y, height)
			else:
				_authoritative_pos = Vector3(x, height, y)
			_has_authoritative_pos = true
		"power_activate":
			if data.get("power") == "boost" and team != "" and str(data.get("team", "")) == team:
				if puppet_player and puppet_player.has_method("activate_speed_boost"):
					puppet_player.activate_speed_boost(5.0)


func _matches_player(data: Dictionary) -> bool:
	if player_id != -1 and int(data.get("from", -1)) == player_id:
		return true
	return team != "" and str(data.get("team", "")) == team
