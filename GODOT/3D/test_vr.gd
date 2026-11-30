extends Node3D

# Movement speed in meters per second
@export var move_speed: float = 10.0
# Turn speed in degrees per second
@export var turn_speed: float = 90.0
# Joystick values below this threshold are ignored (avoids drift)
@export var dead_zone: float = 0.15

@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var xr_camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftHandController
@onready var right_controller: XRController3D = $XROrigin3D/RightHandController


func _ready() -> void:
	var interface = XRServer.find_interface("OpenXR")
	if interface and interface.initialize():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true


func _process(delta: float) -> void:
	_handle_movement(delta)
	_handle_rotation(delta)


func _handle_movement(delta: float) -> void:
	var input: Vector2 = left_controller.get_vector2("primary")
	if input.length() < dead_zone:
		return

	# Use the head direction, flattened on the horizontal plane
	var forward: Vector3 = -xr_camera.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	var right: Vector3 = xr_camera.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()

	var direction: Vector3 = forward * input.y + right * input.x
	xr_origin.global_position += direction * move_speed * delta


func _handle_rotation(delta: float) -> void:
	var input: Vector2 = right_controller.get_vector2("primary")
	if absf(input.x) < dead_zone:
		return

	var angle: float = -input.x * deg_to_rad(turn_speed) * delta

	# Rotate around the player's head (not around the origin) so the turn feels natural
	var head_position: Vector3 = xr_camera.global_position
	var pivot := Vector3(head_position.x, xr_origin.global_position.y, head_position.z)

	var new_transform: Transform3D = xr_origin.global_transform
	new_transform.origin -= pivot
	new_transform = Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO) * new_transform
	new_transform.origin += pivot
	xr_origin.global_transform = new_transform
