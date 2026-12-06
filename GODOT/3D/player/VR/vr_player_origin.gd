extends XROrigin3D

@onready var xr_camera: XRCamera3D = $XRCamera3D

var _editor_camera_transform: Transform3D
var _camera_forward_offset: float = 0.0
var _camera_centered: bool = false


func _ready() -> void:
	_editor_camera_transform = xr_camera.transform
	_camera_forward_offset = _editor_camera_transform.origin.z

	var interface: XRInterface = XRServer.find_interface("OpenXR")
	if interface:
		if not interface.is_initialized():
			interface.initialize()
		if interface.is_initialized():
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			get_viewport().use_xr = true
			if interface.has_signal("pose_recentered") and not interface.pose_recentered.is_connected(_on_pose_recentered):
				interface.pose_recentered.connect(_on_pose_recentered)


func _on_pose_recentered() -> void:
	_camera_centered = false


func _is_hmd_tracked() -> bool:
	var head_tracker: XRTracker = XRServer.get_tracker("head")
	if head_tracker is XRPositionalTracker:
		var pose: XRPose = (head_tracker as XRPositionalTracker).get_pose("default")
		return pose != null and pose.has_tracking_data
	return false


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
		rotation = Vector3(0.0, target_yaw - hmd_yaw, 0.0)

	_camera_centered = true


func _lock_camera_position() -> void:
	var target_head_pos := Vector3(0.0, _editor_camera_transform.origin.y, 0.0)
	position = target_head_pos - (basis * xr_camera.position)


func _process(_delta: float) -> void:
	if _is_hmd_tracked():
		if not _camera_centered:
			_center_xr_origin_yaw()
		_lock_camera_position()


func _physics_process(_delta: float) -> void:
	if _is_hmd_tracked():
		if not _camera_centered:
			_center_xr_origin_yaw()
		_lock_camera_position()
