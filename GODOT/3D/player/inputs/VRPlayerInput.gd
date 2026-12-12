class_name VRPlayerInput
extends PlayerInput

@export var dead_zone: float = 0.15

@export var xr_camera: XRCamera3D 
@export var left_controller: XRController3D 
@export var right_controller: XRController3D

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _physics_process(_delta: float) -> void:
	if inputs_disabled:
		return
	
	move_direction = left_controller.get_vector2("primary")
	if move_direction.length() < dead_zone:
		move_direction = Vector2.ZERO

	var cam_origin := xr_camera.get_parent() as Node3D
	var cam_forward: Vector3 = -(cam_origin.transform.basis * xr_camera.transform.basis).z
	cam_forward.y = 0.0
	if cam_forward.length_squared() > 0.0001:
		cam_forward = cam_forward.normalized()
		player_rotation = atan2(cam_forward.x, cam_forward.z)

	var left_origin := left_controller.get_parent() as Node3D
	var right_origin := right_controller.get_parent() as Node3D
	left_hand_position = left_origin.transform * left_controller.position
	right_hand_position = right_origin.transform * right_controller.position
	left_hand_rotation = (left_origin.transform.basis * left_controller.transform.basis).get_rotation_quaternion()
	right_hand_rotation = (right_origin.transform.basis * right_controller.transform.basis).get_rotation_quaternion()

	left_hand_detected = left_controller.get_has_tracking_data()
	right_hand_detected = right_controller.get_has_tracking_data()
	
