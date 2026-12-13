extends Node3D
class_name SpectatorCamera
## Isometric camera following one VR player on the spectator screen (spectator_camera.tscn).
## Fixed angle: the camera never turns, it slides smoothly to keep its player centered.
## While that player is not connected, it rests on the team's camp.
## The node is the point the camera looks at; the Camera3D child is placed around it.

@export_enum("blue", "red") var team: String = "blue"
## The arena (test-VR.tscn in spectator mode), which knows where the players are
@export var arena: VRArena
## Isometric angle: rotation around the vertical axis, and how steeply it looks down
@export var yaw_degrees: float = 45.0
@export var pitch_degrees: float = 35.26
## Distance from the camera to the player, in meters (no effect on the zoom: orthographic view)
@export var distance: float = 80.0
## Zoom: height of the area shown, in meters
@export var view_size: float = 36.0
## How fast the camera catches up with the player (higher = snappier)
@export var follow_speed: float = 5.0

@onready var _camera: Camera3D = $Camera3D


func _ready() -> void:
	_camera.size = view_size
	_camera.far = distance * 3.0
	global_position = _target_position()
	_place_camera()


func _process(delta: float) -> void:
	global_position = global_position.lerp(_target_position(), 1.0 - exp(-follow_speed * delta))
	_place_camera()


func _target_position() -> Vector3:
	if arena == null:
		return global_position
	var body: Node3D = arena.get_player_body(team)
	if body != null:
		return body.global_position
	return arena.get_camp_position(team)


func _place_camera() -> void:
	var direction := Basis.from_euler(Vector3(-deg_to_rad(pitch_degrees), deg_to_rad(yaw_degrees), 0.0)) * Vector3.BACK
	_camera.global_position = global_position + direction * distance
	_camera.look_at(global_position, Vector3.UP)
