class_name ServerPlayerInput
extends PlayerInput
## Feeds remote VR player inputs received from the server into PuppetPlayer.

var player_id: int = -1
var team: String = ""
var target_puppet: Node3D = null


func _ready() -> void:
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	if inputs_disabled:
		return
	
	if type != "player_input":
		return
	if not _matches_player(data):
		return

	move_direction = Vector2(float(data.get("move_x", 0.0)), float(data.get("move_y", 0.0)))

	# Server sends world-space yaw; convert to PuppetPlayer's local yaw so spawn rotation is respected.
	var world_yaw: float = float(data.get("rot", 0.0))
	var parent_yaw: float = target_puppet.global_rotation.y if target_puppet != null else 0.0
	player_rotation = world_yaw - parent_yaw

	var left_arr: Array = data.get("left_hand", [])
	if left_arr.size() >= 3:
		left_hand_position = Vector3(float(left_arr[0]), float(left_arr[1]), float(left_arr[2]))

	var right_arr: Array = data.get("right_hand", [])
	if right_arr.size() >= 3:
		right_hand_position = Vector3(float(right_arr[0]), float(right_arr[1]), float(right_arr[2]))

	var left_rot_arr: Array = data.get("left_hand_rot", [])
	if left_rot_arr.size() >= 4:
		left_hand_rotation = Quaternion(float(left_rot_arr[0]), float(left_rot_arr[1]), float(left_rot_arr[2]), float(left_rot_arr[3])).normalized()

	var right_rot_arr: Array = data.get("right_hand_rot", [])
	if right_rot_arr.size() >= 4:
		right_hand_rotation = Quaternion(float(right_rot_arr[0]), float(right_rot_arr[1]), float(right_rot_arr[2]), float(right_rot_arr[3])).normalized()

	left_hand_detected = bool(data.get("left_detected", false))
	right_hand_detected = bool(data.get("right_detected", false))


func _matches_player(data: Dictionary) -> bool:
	if player_id != -1 and int(data.get("from", -1)) == player_id:
		return true
	return team != "" and str(data.get("team", "")) == team
