extends CharacterBody3D

@export var speed: float = 10.0
@export var accel: float = 20.0
@export var deccel: float = 30.0
@export var dead_zone: float = 0.15

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var skeleton: Skeleton3D = $Skeleton3D
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var xr_camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftHandController
@onready var right_controller: XRController3D = $XROrigin3D/RightHandController
@onready var left_arm_ik: TwoBoneIK3D = $Skeleton3D/LeftArmIK
@onready var right_arm_ik: TwoBoneIK3D = $Skeleton3D/RightArmIK

var _editor_camera_transform: Transform3D
var _camera_forward_offset: float = 0.0
var _camera_centered: bool = false


func _ready() -> void:
	_editor_camera_transform = xr_camera.transform
	_camera_forward_offset = _editor_camera_transform.origin.z

	animation_player.play("vr_idle")
	var interface: XRInterface = XRServer.find_interface("OpenXR")
	if interface:
		if not interface.is_initialized():
			interface.initialize()
		if interface.is_initialized():
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			get_viewport().use_xr = true
			if interface.has_signal("pose_recentered") and not interface.pose_recentered.is_connected(_on_pose_recentered):
				interface.pose_recentered.connect(_on_pose_recentered)


func _is_hmd_tracked() -> bool:
	var head_tracker: XRTracker = XRServer.get_tracker("head")
	if head_tracker is XRPositionalTracker:
		var pose: XRPose = (head_tracker as XRPositionalTracker).get_pose("default")
		return pose != null and pose.has_tracking_data
	return false


func _on_pose_recentered() -> void:
	_camera_centered = false


func _center_xr_origin_yaw() -> void:
	var hmd_forward: Vector3 = -xr_camera.transform.basis.z
	hmd_forward.y = 0.0
	if hmd_forward.length_squared() > 0.0001:
		hmd_forward = hmd_forward.normalized()
		var target_forward: Vector3 = -_editor_camera_transform.basis.z
		target_forward.y = 0.0
		target_forward = target_forward.normalized()

		var hmd_yaw: float = atan2(hmd_forward.x, hmd_forward.z)
		var target_yaw: float = atan2(target_forward.x, target_forward.z)
		xr_origin.rotation = Vector3(0.0, target_yaw - hmd_yaw, 0.0)

	_camera_centered = true


func _lock_camera_position() -> void:
	var target_head_pos := Vector3(0.0, _editor_camera_transform.origin.y, 0.0)
	xr_origin.position = target_head_pos - (xr_origin.basis * xr_camera.position)


func _update_character_facing() -> void:
	var local_forward: Vector3 = global_transform.basis.inverse() * (-xr_camera.global_transform.basis.z)
	local_forward.y = 0.0
	if local_forward.length_squared() <= 0.0001:
		return

	local_forward = local_forward.normalized()
	skeleton.rotation.y = atan2(local_forward.x, local_forward.z)
	skeleton.position.x = -local_forward.x * _camera_forward_offset
	skeleton.position.z = -local_forward.z * _camera_forward_offset


func _process(_delta: float) -> void:
	if _is_hmd_tracked():
		if not _camera_centered:
			_center_xr_origin_yaw()
		_lock_camera_position()


func _physics_process(delta: float) -> void:
	if _is_hmd_tracked():
		if not _camera_centered:
			_center_xr_origin_yaw()
		_lock_camera_position()

	_update_character_facing()

	left_arm_ik.influence = 1.0 if left_controller.get_has_tracking_data() else 0.0
	right_arm_ik.influence = 1.0 if right_controller.get_has_tracking_data() else 0.0

	var input: Vector2 = left_controller.get_vector2("primary")
	if input.length() < dead_zone:
		input = Vector2.ZERO

	var forward: Vector3 = -xr_camera.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	var right: Vector3 = xr_camera.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()

	var direction: Vector3 = forward * input.y + right * input.x
	if direction == Vector3.ZERO:
		animation_player.play("vr_idle")
		velocity.x = move_toward(velocity.x, direction.x * speed, deccel * delta)
		velocity.z = move_toward(velocity.z, direction.z * speed, deccel * delta)
	else:
		animation_player.play("vr_run")
		velocity.x = move_toward(velocity.x, direction.x * speed, accel * delta)
		velocity.z = move_toward(velocity.z, direction.z * speed, accel * delta)
	

	if not is_on_floor():
		velocity += get_gravity() * delta

	move_and_slide()
