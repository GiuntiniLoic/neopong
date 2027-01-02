extends Node
class_name VRPlayerSync
## Sends VR player inputs and mapped board pose (position + rotation) to the server.

@export var puppet_player: CharacterBody3D
@export var player_input: PlayerInput
@export var board_mapping: BoardMapping
@export var send_rate: float = 20.0

var _send_timer: float = 0.0


func _ready() -> void:
	if board_mapping == null:
		board_mapping = _find_board_mapping()


func _find_board_mapping() -> BoardMapping:
	var root := get_tree().current_scene
	if root == null:
		return null
	for node in root.find_children("*", "BoardMapping", true, false):
		if node is BoardMapping:
			return node as BoardMapping
	return null


func _physics_process(delta: float) -> void:
	if not Network.is_connected_to_server() or not Network.registered:
		return
	if puppet_player == null or player_input == null:
		return

	_send_timer -= delta
	if _send_timer > 0.0:
		return
	_send_timer = 1.0 / maxf(send_rate, 1.0)

	_send_player_input()
	_send_player_state()


func _send_player_input() -> void:
	var world_forward: Vector3 = _get_facing_forward()
	world_forward.y = 0.0
	var world_yaw: float = atan2(world_forward.x, world_forward.z) if world_forward.length_squared() > 0.0001 else 0.0

	Network.send_message("player_input", {
		"team": Network.team,
		"move_x": snappedf(player_input.move_direction.x, 0.001),
		"move_y": snappedf(player_input.move_direction.y, 0.001),
		"rot": snappedf(world_yaw, 0.001),
		"left_hand": [
			snappedf(player_input.left_hand_position.x, 0.001),
			snappedf(player_input.left_hand_position.y, 0.001),
			snappedf(player_input.left_hand_position.z, 0.001),
		],
		"right_hand": [
			snappedf(player_input.right_hand_position.x, 0.001),
			snappedf(player_input.right_hand_position.y, 0.001),
			snappedf(player_input.right_hand_position.z, 0.001),
		],
		"left_hand_rot": [
			snappedf(player_input.left_hand_rotation.x, 0.001),
			snappedf(player_input.left_hand_rotation.y, 0.001),
			snappedf(player_input.left_hand_rotation.z, 0.001),
			snappedf(player_input.left_hand_rotation.w, 0.001),
		],
		"right_hand_rot": [
			snappedf(player_input.right_hand_rotation.x, 0.001),
			snappedf(player_input.right_hand_rotation.y, 0.001),
			snappedf(player_input.right_hand_rotation.z, 0.001),
			snappedf(player_input.right_hand_rotation.w, 0.001),
		],
		"left_detected": player_input.left_hand_detected,
		"right_detected": player_input.right_hand_detected,
	})


func _send_player_state() -> void:
	var world_pos: Vector3 = puppet_player.global_position
	var world_forward: Vector3 = _get_facing_forward()
	var board_pos: Vector2
	var board_rot: float

	if board_mapping != null:
		board_pos = board_mapping.world_to_board(world_pos)
		var board_forward: Vector2 = board_mapping.world_to_board(world_pos + world_forward) - board_pos
		board_rot = Vector2.UP.angle_to(board_forward) if board_forward.length_squared() > 0.000001 else 0.0
	else:
		board_pos = Vector2(world_pos.x, world_pos.z)
		board_rot = atan2(world_forward.x, -world_forward.z)

	Network.send_message("player_state", {
		"team": Network.team,
		"x": snappedf(board_pos.x, 0.001),
		"y": snappedf(board_pos.y, 0.001),
		"height": snappedf(world_pos.y, 0.001),
		"rot": snappedf(board_rot, 0.001),
	})


func _get_facing_forward() -> Vector3:
	var skeleton := puppet_player.get_node_or_null("Skeleton3D") as Node3D
	if skeleton != null:
		return skeleton.global_transform.basis.z
	return puppet_player.global_transform.basis.z


## Sends a fired punch event to the other headset and spectators.
func send_punch_fired(hand: String, spawn_pos: Vector3, spawn_rot: Quaternion, direction: Vector3, proj_speed: float, proj_cooldown: float) -> void:
	if not Network.is_connected_to_server() or not Network.registered:
		return
	Network.send_message("punch_fired", {
		"team": Network.team,
		"hand": hand,
		"pos": [snappedf(spawn_pos.x, 0.001), snappedf(spawn_pos.y, 0.001), snappedf(spawn_pos.z, 0.001)],
		"rot": [snappedf(spawn_rot.x, 0.001), snappedf(spawn_rot.y, 0.001), snappedf(spawn_rot.z, 0.001), snappedf(spawn_rot.w, 0.001)],
		"dir": [snappedf(direction.x, 0.001), snappedf(direction.y, 0.001), snappedf(direction.z, 0.001)],
		"speed": snappedf(proj_speed, 0.01),
		"cooldown": snappedf(proj_cooldown, 0.01),
	})
