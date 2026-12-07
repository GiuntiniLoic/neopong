extends CharacterBody3D

const TEAM_COLORS := {
	"blue": Color(0.2, 0.45, 1.0),
	"red": Color(1.0, 0.25, 0.25),
}

@export var speed: float = 10.0
@export var accel: float = 20.0
@export var deccel: float = 30.0

@export var player_input:PlayerInput

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var skeleton: Skeleton3D = $Skeleton3D
@onready var mesh_instance: MeshInstance3D = $Skeleton3D/SM_StickMan
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var left_hand_target: Marker3D = $LeftHandTarget
@onready var right_hand_target: Marker3D = $RightHandTarget
@onready var left_arm_ik: TwoBoneIK3D = $Skeleton3D/LeftArmIK
@onready var right_arm_ik: TwoBoneIK3D = $Skeleton3D/RightArmIK


func _ready() -> void:
	animation_player.play("vr_idle")


## Tints the character mesh to match its server-assigned team ("blue" or "red").
func set_team_color(team: String) -> void:
	if mesh_instance == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = TEAM_COLORS.get(team, Color.WHITE)
	mesh_instance.material_override = mat


func _update_character_facing() -> void:
	skeleton.rotation.y = player_input.player_rotation


func _physics_process(delta: float) -> void:
	if not player_input:
		return

	_update_character_facing()

	left_hand_target.position = player_input.left_hand_position
	right_hand_target.position = player_input.right_hand_position
	left_arm_ik.influence = 1.0 if player_input.left_hand_detected else 0.0
	right_arm_ik.influence = 1.0 if player_input.right_hand_detected else 0.0

	var input: Vector2 = player_input.move_direction

	var forward: Vector3 = skeleton.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	var right: Vector3 = forward.cross(Vector3.UP).normalized()

	var direction: Vector3 = (forward * input.y + right * input.x).limit_length(1.0)

	if direction.is_zero_approx():
		animation_player.play("vr_idle")
		velocity.x = move_toward(velocity.x, 0.0, deccel * delta)
		velocity.z = move_toward(velocity.z, 0.0, deccel * delta)
	else:
		animation_player.play("vr_run")
		velocity.x = move_toward(velocity.x, direction.x * speed, accel * delta)
		velocity.z = move_toward(velocity.z, direction.z * speed, accel * delta)
		

	if not is_on_floor():
		velocity += get_gravity() * delta

	move_and_slide()
