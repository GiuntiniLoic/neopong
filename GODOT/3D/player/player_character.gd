extends CharacterBody3D

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var xr_camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftHandController
@onready var right_controller: XRController3D = $XROrigin3D/RightHandController

#@onready var xr_origin: XROrigin3D = $XROrigin3D
#@onready var xr_camera: XRCamera3D = $XROrigin3D/XRCamera3D
#@onready var left_controller: XRController3D = $XROrigin3D/LeftHandController
#@onready var right_controller: XRController3D = $XROrigin3D/RightHandController

var SPEED: float = 10

func _ready() -> void:
	animation_player.play("run")
	#left_controller.button_pressed.connect(_on_left_controller_button_pressed)
	var interface = XRServer.find_interface("OpenXR")
	if interface and interface.initialize():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		
	

func _on_left_controller_button_pressed(input_name: String) -> void:
	if input_name == "grip_click":
		#physical_bone_simulator.physical_bones_start_simulation()
		pass


func _physics_process(delta: float) -> void:
	# Get the input direction and handle the movement/deceleration.
	# As good practice, you should replace UI actions with custom gameplay actions.
	var input := left_controller.get_vector2("primary")
	
	var forward: Vector3 = -xr_camera.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	var right: Vector3 = xr_camera.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()

	var direction: Vector3 = forward * input.y + right * input.x
	velocity = direction * SPEED
	
	if direction == Vector3.ZERO:
		animation_player.play("idle")
	else:
		animation_player.play("run")
	
	# Add the gravity.
	if not is_on_floor():
		velocity += get_gravity() * delta

	move_and_slide()
