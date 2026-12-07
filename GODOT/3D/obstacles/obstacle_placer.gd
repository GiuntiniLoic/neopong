extends Node3D
class_name ObstaclePlacer
## Lets the local VR player place the obstacles of its inventory (issue #7, task 4.3).
## In vr_player_instance.tscn, with an ObstaclePreview child.
##
## Hold `place_action` (right grip by default): a ghost shows where the obstacle
## will go, `place_distance` meters in front of the player, on the floor.
## Release: the headset asks the server (obstacle_place_request). The server takes the
## obstacle out of the inventory and places it for everyone, or refuses it (overlaps
## another obstacle, the ball or a player): the ghost then flashes red.
## Nothing happens while the inventory is empty.

@export var controller: XRController3D
@export var camera: XRCamera3D
## Gives the BoardMapping (set by vr_player_instance.gd when the player is configured)
@export var player_sync: VRPlayerSync
## Controller action that places an obstacle (see openxr_action_map.tres)
@export var place_action: String = "grip_click"
## Distance in front of the player where the obstacle is placed, in meters
@export var place_distance: float = 8.0

@export_group("Field (keep in sync with server.js)")
## Obstacles stay in the middle field (OBSTACLE_AREA in server.js), board coordinates 0..1
@export var field_min_x: float = 0.21
@export var field_max_x: float = 0.79
## OBSTACLE_SIZE_M in server.js
@export var obstacle_size_m: float = 6.0
## Size of the board floor in meters (BOARD_SIZE_M in server.js)
@export var board_size_m: Vector2 = Vector2(128, 72)

@onready var _preview: ObstaclePreview = $ObstaclePreview

var _obstacles_in_inventory := 0
var _aiming := false


func _ready() -> void:
	if controller:
		controller.button_pressed.connect(_on_button_pressed)
		controller.button_released.connect(_on_button_released)
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"inventory":
			if data.get("team") == Network.team:
				_obstacles_in_inventory = 0
				for slot in data.get("slots", []):
					if slot != null:
						_obstacles_in_inventory += 1
				if _obstacles_in_inventory == 0:
					_stop_aiming()
		"obstacle_placed":
			if data.get("team") == Network.team:
				_vibrate(0.6, 0.12)
		"obstacle_place_refused":
			_preview.visible = true
			_preview.flash_refused()
			_vibrate(1.0, 0.25)
			get_tree().create_timer(0.4).timeout.connect(_hide_preview_if_idle)


func _on_button_pressed(action: String) -> void:
	if action == place_action and _obstacles_in_inventory > 0 and _mapping() != null:
		_aiming = true
		_preview.visible = true


func _on_button_released(action: String) -> void:
	if action != place_action or not _aiming:
		return
	var board := _target_board_position()
	_stop_aiming()
	Network.send_message("obstacle_place_request", {"x": snappedf(board.x, 0.001), "y": snappedf(board.y, 0.001)})


func _process(_delta: float) -> void:
	if _aiming:
		var board := _target_board_position()
		_preview.global_position = _mapping().board_to_world(board.x, board.y)


func _hide_preview_if_idle() -> void:
	if not _aiming:
		_preview.visible = false


func _stop_aiming() -> void:
	_aiming = false
	_preview.visible = false


## Where the obstacle would go, in board coordinates, moved inside the middle field
## the same way the server does it.
func _target_board_position() -> Vector2:
	var forward := -camera.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 0.0001 else Vector3.FORWARD
	var target := camera.global_position + forward * place_distance
	var board := _mapping().world_to_board(target)

	var half := Vector2(obstacle_size_m / 2.0 / board_size_m.x, obstacle_size_m / 2.0 / board_size_m.y)
	board.x = clampf(board.x, field_min_x + half.x, field_max_x - half.x)
	board.y = clampf(board.y, half.y, 1.0 - half.y)
	return board


func _mapping() -> BoardMapping:
	return player_sync.board_mapping if player_sync else null


func _vibrate(amplitude: float, duration: float) -> void:
	if controller:
		controller.trigger_haptic_pulse("haptic", 0.0, amplitude, duration, 0.0)
