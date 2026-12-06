extends Node3D
## Manages the 3D VR arena connection and spawns:
## - 1 local VRPlayerInstance for this headset (server assigns id + team)
## - 1 ServerPlayerInstance for the opposing VR player (driven by server inputs)

const VR_PLAYER_SCENE: PackedScene = preload("res://3D/player/VR/vr_player_instance.tscn")
const SERVER_PLAYER_SCENE: PackedScene = preload("res://3D/player/server/server_player_instance.tscn")

## Normalized board spawn coordinates inside each team's camp (near the two power buttons).
const BLUE_SPAWN_NORM := Vector2(0.92, 0.5)
const RED_SPAWN_NORM := Vector2(0.08, 0.5)
const SPAWN_HEIGHT: float = 0.2

## Leave empty to use Network.DEFAULT_URL (ws://localhost:8081).
@export var server_url: String

@onready var board_mapping: BoardMapping = $BoardMapping

var _local_player: VRPlayerInstance = null
var _remote_players: Dictionary = {}  # client_id (int) -> ServerPlayerInstance


func _ready() -> void:
	Network.message_received.connect(_on_network_message)

	if Network.registered:
		# Arrived from the waiting room already connected and registered.
		_spawn_local_player(Network.client_id, Network.team)
		for remote_id in Network.vr_players:
			_spawn_remote_player(int(remote_id), str(Network.vr_players[remote_id]))
	else:
		if server_url != "":
			Network.connect_to_server(server_url)
		# Register as VR without specifying a team; the server assigns blue (1st) or red (2nd).
		Network.register("vr")


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"hello_ack":
			_spawn_local_player(Network.client_id, Network.team)
		"client_joined":
			if data.get("role") == "vr":
				var remote_id: int = int(data.get("id", -1))
				var remote_team: String = str(data.get("team", ""))
				if remote_id != -1 and remote_id != Network.client_id:
					_spawn_remote_player(remote_id, remote_team)
		"client_left":
			if data.get("role") == "vr":
				var remote_id: int = int(data.get("id", -1))
				_remove_remote_player(remote_id)
		"game_state":
			# Keep spawn positions synced when a new match starts.
			if data.get("phase") == "countdown":
				_reset_local_to_camp()


func _spawn_local_player(id: int, team: String) -> void:
	if _local_player != null:
		return
	_local_player = VR_PLAYER_SCENE.instantiate() as VRPlayerInstance
	add_child(_local_player)
	_place_at_team_camp(_local_player, team)
	_local_player.configure(id, Network.server_url, team, board_mapping)


func _spawn_remote_player(id: int, team: String) -> void:
	if _remote_players.has(id):
		return
	var remote := SERVER_PLAYER_SCENE.instantiate() as ServerPlayerInstance
	add_child(remote)
	_place_at_team_camp(remote, team)
	remote.configure(id, Network.server_url, team, board_mapping)
	_remote_players[id] = remote


func _remove_remote_player(id: int) -> void:
	if not _remote_players.has(id):
		return
	var remote: Node = _remote_players[id]
	_remote_players.erase(id)
	if is_instance_valid(remote):
		remote.queue_free()


func _reset_local_to_camp() -> void:
	if _local_player == null or Network.team == "":
		return
	_place_at_team_camp(_local_player, Network.team)
	var puppet := _local_player.get_node_or_null("PuppetPlayer") as CharacterBody3D
	if puppet:
		puppet.position = Vector3.ZERO
		puppet.velocity = Vector3.ZERO


func _place_at_team_camp(instance: Node3D, team: String) -> void:
	var norm: Vector2 = BLUE_SPAWN_NORM if team == "blue" else RED_SPAWN_NORM
	var spawn_pos: Vector3
	var center_pos: Vector3

	if board_mapping != null:
		spawn_pos = board_mapping.board_to_world(norm.x, norm.y, SPAWN_HEIGHT)
		center_pos = board_mapping.board_to_world(0.5, 0.5, SPAWN_HEIGHT)
	else:
		spawn_pos = Vector3(0.0, SPAWN_HEIGHT, -10.0 if team == "red" else -118.0)
		center_pos = Vector3(0.0, SPAWN_HEIGHT, -64.0)

	var dir: Vector3 = center_pos - spawn_pos
	dir.y = 0.0
	var yaw: float = atan2(dir.x, dir.z) if dir.length_squared() > 0.0001 else 0.0
	instance.position = spawn_pos
	instance.rotation = Vector3(0.0, yaw, 0.0)
