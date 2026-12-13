extends Node3D
class_name VRArena
## Manages the 3D VR arena connection and spawns:
## - 1 local VRPlayerInstance for this headset (server assigns id + team)
## - 1 ServerPlayerInstance for the opposing VR player (driven by server inputs)
## In spectator mode (spectator screen, see res://spectator/), there is no local player:
## both VR players are ServerPlayerInstances, and the spectator cameras follow them.

const VR_PLAYER_SCENE: PackedScene = preload("res://3D/player/VR/vr_player_instance.tscn")
const SERVER_PLAYER_SCENE: PackedScene = preload("res://3D/player/server/server_player_instance.tscn")
const REMOTE_PROJECTILE_SCENE: PackedScene = preload("res://3D/game/slingshot/remote_slingshot_projectile.tscn")

## Normalized board spawn coordinates inside each team's camp (near the two power buttons).
const BLUE_SPAWN_NORM := Vector2(0.92, 0.5)
const RED_SPAWN_NORM := Vector2(0.08, 0.5)
const SPAWN_HEIGHT: float = 0.2

## True on the spectator screen: no local VR player, both players are remote.
@export var spectator_mode: bool = false

@onready var board_mapping: BoardMapping = $BoardMapping

var _local_player: VRPlayerInstance = null
var _remote_players: Dictionary = {}  # client_id (int) -> ServerPlayerInstance
var _remote_projectiles: Dictionary = {}  # projectile_id (int) -> RemoteSlingshotProjectile


func _ready() -> void:
	Network.message_received.connect(_on_network_message)

	if spectator_mode:
		# Registered before the connection opens; the server then announces the
		# VR players already connected (client_joined)
		if Network.role != "spectator":
			Network.register("spectator")
		for remote_id in Network.vr_players:
			_spawn_remote_player(int(remote_id), str(Network.vr_players[remote_id]))
		return

	if Network.registered:
		# Arrived from the waiting room already connected and registered.
		_spawn_local_player(Network.client_id, Network.team)
		for remote_id in Network.vr_players:
			_spawn_remote_player(int(remote_id), str(Network.vr_players[remote_id]))
	else:
		# Fallback if test-VR.tscn is launched directly without the waiting room.
		Network.register("vr")


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"hello_ack":
			if not spectator_mode:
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
			elif data.get("role") == "table":
				_clear_remote_projectiles()
		"game_state":
			var phase: String = str(data.get("phase", ""))
			# Keep spawn positions synced when a new match starts.
			if phase == "countdown":
				_reset_local_to_camp()
			elif phase == "lobby" or phase == "finished":
				_clear_remote_projectiles()
		"projectile_state":
			_on_projectile_state(data)
		"projectile_removed":
			_remove_remote_projectile(int(data.get("id", -1)))


func _spawn_local_player(id: int, team: String) -> void:
	if _local_player != null:
		_local_player.configure(id, Network.server_url, team, board_mapping)
		return
	_local_player = VR_PLAYER_SCENE.instantiate() as VRPlayerInstance
	add_child(_local_player)
	_place_at_team_camp(_local_player, team)
	_local_player.configure(id, Network.server_url, team, board_mapping)


## The body of the VR player of `team` (for the spectator cameras), or null if that
## player is not connected.
func get_player_body(team: String) -> Node3D:
	for remote in _remote_players.values():
		if is_instance_valid(remote) and remote.team == team:
			return remote.puppet_player
	if _local_player != null and Network.team == team:
		return _local_player.puppet_player
	return null


## Where the VR player of `team` starts: its camp, on the floor.
func get_camp_position(team: String) -> Vector3:
	var norm: Vector2 = BLUE_SPAWN_NORM if team == "blue" else RED_SPAWN_NORM
	if board_mapping != null:
		return board_mapping.board_to_world(norm.x, norm.y)
	return Vector3(0.0, 0.0, -10.0 if team == "red" else -118.0)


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
		if puppet.has_method("clear_speed_boost"):
			puppet.clear_speed_boost()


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


func _on_projectile_state(data: Dictionary) -> void:
	var id: int = int(data.get("id", -1))
	if id == -1:
		return
	var pos := Vector2(float(data.get("x", 0.5)), float(data.get("y", 0.5)))
	var vel := Vector2(float(data.get("vx", 0.0)), float(data.get("vy", 0.0)))

	var proj := _remote_projectiles.get(id) as RemoteSlingshotProjectile
	if proj == null or not is_instance_valid(proj):
		proj = REMOTE_PROJECTILE_SCENE.instantiate() as RemoteSlingshotProjectile
		proj.projectile_id = id
		proj.mapping = board_mapping
		add_child(proj)
		_remote_projectiles[id] = proj
		proj.update_state(pos, vel, true)
	else:
		proj.update_state(pos, vel)


func _remove_remote_projectile(id: int) -> void:
	if not _remote_projectiles.has(id):
		return
	var proj: Node = _remote_projectiles[id]
	_remote_projectiles.erase(id)
	if is_instance_valid(proj):
		proj.queue_free()


func _clear_remote_projectiles() -> void:
	for id in _remote_projectiles.keys():
		_remove_remote_projectile(int(id))
