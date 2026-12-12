extends CharacterBody3D

const TEAM_COLORS := {
	"blue": Color(0.2, 0.45, 1.0),
	"red": Color(1.0, 0.25, 0.25),
}

@export var speed: float = 10.0
@export var accel: float = 25.0
@export var deccel: float = 40.0
@export var boost_speed_multiplier: float = 1.75
@export var default_boost_duration: float = 5.0

@export var knockback_blend: float = 0.5 # 0.0 = pure hitbox direction, 1.0 = pure away-from-hitbox
@export var upward_force: float = 4.0

@export var player_input:PlayerInput

@export var vr_mode: bool = false: set = set_vr_mode

@export var stun_lenght := 1.5

var _boost_time_left: float = 0.0

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var skeleton: Skeleton3D = $Skeleton3D
@onready var mesh_instance: MeshInstance3D = $Skeleton3D/SM_StickMan
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var left_hand_target: Marker3D = $LeftHandTarget
@onready var right_hand_target: Marker3D = $RightHandTarget
@onready var left_elbow_pole: Marker3D = $Skeleton3D/LeftElbowPole
@onready var right_elbow_pole: Marker3D = $Skeleton3D/RightElbowPole
@onready var left_arm_ik: TwoBoneIK3D = $Skeleton3D/LeftArmIK
@onready var right_arm_ik: TwoBoneIK3D = $Skeleton3D/RightArmIK

@onready var bonk_sound: AudioStreamPlayer3D = $BonkSound

const HAND_BONE_BASIS_OFFSET := Basis(
	Vector3(-1.0, 0.0, 0.0),
	Vector3(0.0, 0.0, -1.0),
	Vector3(0.0, -1.0, 0.0)
)

var _left_arm_bone_idx: int = -1
var _right_arm_bone_idx: int = -1
var _left_hand_bone_idx: int = -1
var _right_hand_bone_idx: int = -1
var _head_bone_idx: int = -1


func _ready() -> void:
	animation_player.play("vr_idle")
	_left_arm_bone_idx = skeleton.find_bone("LeftArm")
	_right_arm_bone_idx = skeleton.find_bone("RightArm")
	_left_hand_bone_idx = skeleton.find_bone("LeftHand")
	_right_hand_bone_idx = skeleton.find_bone("RightHand")
	_head_bone_idx = skeleton.find_bone("Head")
	skeleton.skeleton_updated.connect(_on_skeleton_updated)
	_apply_vr_mode()


func set_vr_mode(enabled: bool) -> void:
	vr_mode = enabled
	if is_node_ready():
		_apply_vr_mode()


func _apply_vr_mode() -> void:
	if skeleton == null or _head_bone_idx < 0:
		return
	skeleton.set_bone_pose_scale(_head_bone_idx, Vector3.ZERO if vr_mode else Vector3.ONE)


## Tints the character mesh to match its server-assigned team ("blue" or "red").
func set_team_color(team: String) -> void:
	if mesh_instance == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = TEAM_COLORS.get(team, Color.WHITE)
	mesh_instance.material_override = mat


## Activates a temporary speed boost on this player for `duration` seconds.
func activate_speed_boost(duration: float = default_boost_duration) -> void:
	_boost_time_left = maxf(_boost_time_left, duration)


## Clears any active speed boost (e.g. on match reset).
func clear_speed_boost() -> void:
	_boost_time_left = 0.0


func _update_character_facing() -> void:
	skeleton.rotation.y = player_input.player_rotation


## Positions an elbow pole marker in Skeleton3D space so the elbow bends
## naturally outward, backward, and slightly down without flipping,
## taking the hand's wrist/ulnar rotation into account.
func _update_elbow_pole(pole: Marker3D, hand_target: Marker3D, arm_bone_idx: int, side_sign: float) -> void:
	if arm_bone_idx < 0:
		return
	var shoulder_pos: Vector3 = skeleton.get_bone_global_pose(arm_bone_idx).origin
	var hand_pos_skel: Vector3 = skeleton.to_local(hand_target.global_position)
	var to_hand: Vector3 = hand_pos_skel - shoulder_pos
	var dir: Vector3 = to_hand.normalized() if to_hand.length_squared() > 0.0001 else Vector3.FORWARD

	var resting_bias := Vector3(side_sign * 0.45, -0.35, -0.60).normalized()
	# Controller ulnar/pinky axis (-X for left, +X for right) in Skeleton3D space
	# naturally tracks elbow swing during wrist pronation/supination.
	var hand_ulnar_world: Vector3 = -side_sign * hand_target.global_transform.basis.x
	var hand_ulnar_skel: Vector3 = (skeleton.global_transform.basis.inverse() * hand_ulnar_world).normalized()
	var preferred: Vector3 = resting_bias.lerp(hand_ulnar_skel, 0.5).normalized()

	var ortho: Vector3 = preferred - dir * preferred.dot(dir)
	if ortho.length_squared() < 0.001:
		ortho = Vector3(side_sign, 0.0, -1.0).normalized()
	else:
		ortho = ortho.normalized()
	pole.position = (shoulder_pos + hand_pos_skel) * 0.5 + ortho * 0.5


func _on_skeleton_updated() -> void:
	if not player_input:
		return
	if player_input.left_hand_detected:
		_apply_hand_rotation(_left_hand_bone_idx, left_hand_target)
	if player_input.right_hand_detected:
		_apply_hand_rotation(_right_hand_bone_idx, right_hand_target)


func _apply_hand_rotation(hand_bone_idx: int, hand_target: Marker3D) -> void:
	if hand_bone_idx < 0:
		return
	var hand_pose: Transform3D = skeleton.get_bone_global_pose(hand_bone_idx)
	var desired_skel_basis: Basis = (skeleton.global_transform.basis.inverse() * hand_target.global_transform.basis * HAND_BONE_BASIS_OFFSET).orthonormalized()
	hand_pose.basis = desired_skel_basis
	skeleton.set_bone_global_pose(hand_bone_idx, hand_pose)


func _physics_process(delta: float) -> void:
	if _boost_time_left > 0.0:
		_boost_time_left = maxf(0.0, _boost_time_left - delta)

	if not player_input:
		return

	var active_multiplier: float = boost_speed_multiplier if _boost_time_left > 0.0 else 1.0
	var current_speed: float = speed * active_multiplier
	var current_accel: float = accel * active_multiplier

	_update_character_facing()

	left_hand_target.position = player_input.left_hand_position
	right_hand_target.position = player_input.right_hand_position
	left_hand_target.quaternion = player_input.left_hand_rotation
	right_hand_target.quaternion = player_input.right_hand_rotation
	left_arm_ik.influence = 1.0 if player_input.left_hand_detected else 0.0
	right_arm_ik.influence = 1.0 if player_input.right_hand_detected else 0.0
	if player_input.left_hand_detected:
		_update_elbow_pole(left_elbow_pole, left_hand_target, _left_arm_bone_idx, 1.0)
	if player_input.right_hand_detected:
		_update_elbow_pole(right_elbow_pole, right_hand_target, _right_arm_bone_idx, -1.0)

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
		velocity.x = move_toward(velocity.x, direction.x * current_speed, current_accel * delta)
		velocity.z = move_toward(velocity.z, direction.z * current_speed, current_accel * delta)
		

	if not is_on_floor():
		velocity += get_gravity() * delta

	move_and_slide()


func _on_hurtbox_hit(direction: Vector3, power: float, _hitbox_pos: Vector3) -> void:
	# Flatten onto XZ for a horizontal direction and its perpendicular
	var flat_dir := Vector3(direction.x, 0.0, direction.z).normalized()
	var launch_dir := direction.normalized()

	if flat_dir.length_squared() > 0.0001:
		# Two horizontal perpendiculars to (x, z): (-z, 0, x) and (z, 0, -x)
		var perp_a := Vector3(-flat_dir.z, 0.0, flat_dir.x)
		var perp_b := Vector3(flat_dir.z, 0.0, -flat_dir.x)

		# Pick the side the player is on relative to the hitbox
		var to_player := Vector3(global_position.x - _hitbox_pos.x, 0.0, global_position.z - _hitbox_pos.z)
		var side_dir := perp_a if to_player.dot(perp_a) >= to_player.dot(perp_b) else perp_b

		# Blend original 3D direction with the horizontal perpendicular
		launch_dir = direction.normalized().lerp(side_dir, clampf(knockback_blend, 0.0, 1.0)).normalized()

	velocity = launch_dir * power
	velocity.y += upward_force
	
	bonk_sound.play()
	
	
