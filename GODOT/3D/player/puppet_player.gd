extends CharacterBody3D

const TEAM_COLORS := {
	"blue": Color(0.2, 0.45, 1.0),
	"red": Color(1.0, 0.25, 0.25),
}

@export var speed: float = 10.0
@export var accel: float = 25.0
@export var deccel: float = 40.0
@export var boost_speed_multiplier: float = 1.75
@export var default_boost_duration: float = 10.0

@export var knockback_blend: float = 0.5 # 0.0 = pure hitbox direction, 1.0 = pure away-from-hitbox
@export var upward_force: float = 4.0

@export var player_input:PlayerInput

@export var vr_mode: bool = false: set = set_vr_mode

@export var stun_lenght := 1.5

@export_group("Punch")
@export var punch_projectile_scene: PackedScene = preload("res://3D/items/punch/PunchProjectile.tscn")
@export var punch_speed: float = 20.0
@export var punch_cooldown: float = 3.0
@export var boost_punch_cooldown: float = 0.5
## Vertical pitch angles within +/- this range (degrees) are flattened to shoot straight horizontally.
@export_range(0.0, 45.0, 0.5) var punch_vertical_deadzone_deg: float = 15.0

signal punch_fired(hand: String, spawn_pos: Vector3, spawn_rot: Quaternion, direction: Vector3)
signal punch_cooldown_changed(hand: String, time_left: float, duration: float)
signal punch_cooldown_finished(hand: String)

var _boost_time_left: float = 0.0
var _punch_cooldown_left := {"left": 0.0, "right": 0.0}
var _punch_cooldown_duration := {"left": 10.0, "right": 10.0}
# Live post-IK forearm directions cached from TwoBoneIK3D.modification_processed
var _forearm_dir := {"left": Vector3.ZERO, "right": Vector3.ZERO}
var _forearm_hand_pos := {"left": Vector3.ZERO, "right": Vector3.ZERO}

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
@onready var left_glove: Node3D = get_node_or_null("Skeleton3D/LeftHandAttachment/boxing_gloves_L")
@onready var right_glove: Node3D = get_node_or_null("Skeleton3D/RightHandAttachment/boxing_gloves_R")

@onready var bonk_sound: AudioStreamPlayer3D = $BonkSound

const HAND_BONE_BASIS_OFFSET := Basis(
	Vector3(-1.0, 0.0, 0.0),
	Vector3(0.0, 0.0, -1.0),
	Vector3(0.0, -1.0, 0.0)
)

var _left_arm_bone_idx: int = -1
var _right_arm_bone_idx: int = -1
var _left_forearm_bone_idx: int = -1
var _right_forearm_bone_idx: int = -1
var _left_hand_bone_idx: int = -1
var _right_hand_bone_idx: int = -1
var _head_bone_idx: int = -1


func _ready() -> void:
	animation_player.play("vr_idle")
	_left_arm_bone_idx = skeleton.find_bone("LeftArm")
	_right_arm_bone_idx = skeleton.find_bone("RightArm")
	_left_forearm_bone_idx = skeleton.find_bone("LeftForeArm")
	_right_forearm_bone_idx = skeleton.find_bone("RightForeArm")
	_left_hand_bone_idx = skeleton.find_bone("LeftHand")
	_right_hand_bone_idx = skeleton.find_bone("RightHand")
	_head_bone_idx = skeleton.find_bone("Head")
	skeleton.skeleton_updated.connect(_on_skeleton_updated)
	left_arm_ik.modification_processed.connect(_on_arm_ik_processed.bind("left", left_arm_ik, _left_forearm_bone_idx, _left_hand_bone_idx))
	right_arm_ik.modification_processed.connect(_on_arm_ik_processed.bind("right", right_arm_ik, _right_forearm_bone_idx, _right_hand_bone_idx))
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
	# Cut any active punch cooldown down to the shorter boost cooldown
	for hand in ["left", "right"]:
		if _punch_cooldown_left[hand] > boost_punch_cooldown:
			_start_punch_cooldown(hand, boost_punch_cooldown)


## Clears any active speed boost (e.g. on match reset).
func clear_speed_boost() -> void:
	_boost_time_left = 0.0


## Caches the post-IK forearm vector (elbow -> wrist) right after TwoBoneIK3D runs,
## because reading get_bone_global_pose() outside this signal returns the pre-IK pose.
func _on_arm_ik_processed(hand: String, ik: TwoBoneIK3D, forearm_idx: int, hand_idx: int) -> void:
	if ik.influence <= 0.0 or forearm_idx < 0 or hand_idx < 0:
		_forearm_dir[hand] = Vector3.ZERO
		return
	var forearm_world := skeleton.to_global(skeleton.get_bone_global_pose(forearm_idx).origin)
	var hand_world := skeleton.to_global(skeleton.get_bone_global_pose(hand_idx).origin)
	var forearm_vec := hand_world - forearm_world
	if forearm_vec.length_squared() > 0.0001:
		_forearm_dir[hand] = forearm_vec.normalized()
		_forearm_hand_pos[hand] = hand_world


## Fires a punch projectile from the given hand ("left" or "right") if not on cooldown.
## Aims straight along the cached post-IK forearm vector and hides the glove until cooldown ends.
func fire_punch(hand: String) -> bool:
	if hand != "left" and hand != "right":
		return false
	if is_punch_on_cooldown(hand) or punch_projectile_scene == null:
		return false

	var glove := _get_glove(hand)
	var cached_dir: Vector3 = _forearm_dir[hand]
	var move_dir: Vector3
	var spawn_pos: Vector3

	if cached_dir.length_squared() > 0.0001:
		move_dir = cached_dir
		spawn_pos = glove.global_position if glove != null else _forearm_hand_pos[hand]
	else:
		move_dir = skeleton.global_transform.basis.z.normalized() if skeleton != null else global_transform.basis.z.normalized()
		spawn_pos = glove.global_position if glove != null else global_position

	move_dir = _apply_vertical_deadzone(move_dir)

	var up_hint := Vector3.UP if absf(move_dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	var spawn_basis := Basis.looking_at(move_dir, up_hint)
	var spawn_rot := spawn_basis.get_rotation_quaternion()

	var active_cooldown := get_active_punch_cooldown()
	_spawn_punch_projectile(hand, Transform3D(spawn_basis, spawn_pos), move_dir, punch_speed)
	_start_punch_cooldown(hand, active_cooldown)
	punch_fired.emit(hand, spawn_pos, spawn_rot, move_dir)
	return true


## Flattens slight vertical pitch angles to horizontal so forward punches travel straight.
func _apply_vertical_deadzone(dir: Vector3) -> Vector3:
	var n := dir.normalized()
	var pitch := asin(clampf(n.y, -1.0, 1.0))
	if absf(pitch) <= deg_to_rad(punch_vertical_deadzone_deg):
		var flat := Vector3(n.x, 0.0, n.z)
		if flat.length_squared() > 0.0001:
			return flat.normalized()
	return n


## Spawns a punch projectile received from the network for a remote player.
func spawn_remote_punch(hand: String, spawn_pos: Vector3, spawn_rot: Quaternion, move_dir: Vector3, proj_speed: float = -1.0, proj_cooldown: float = -1.0) -> void:
	if (hand != "left" and hand != "right") or punch_projectile_scene == null:
		return
	var basis := Basis(spawn_rot.normalized()).orthonormalized()
	var effective_speed := proj_speed if proj_speed > 0.0 else punch_speed
	var effective_cooldown := proj_cooldown if proj_cooldown > 0.0 else get_active_punch_cooldown()
	_spawn_punch_projectile(hand, Transform3D(basis, spawn_pos), move_dir, effective_speed)
	_start_punch_cooldown(hand, effective_cooldown)


func is_punch_on_cooldown(hand: String) -> bool:
	return _punch_cooldown_left.get(hand, 0.0) > 0.0


func get_active_punch_cooldown() -> float:
	return boost_punch_cooldown if _is_boosted() else punch_cooldown


func _get_glove(hand: String) -> Node3D:
	return left_glove if hand == "left" else right_glove


func _start_punch_cooldown(hand: String, duration: float) -> void:
	var glove := _get_glove(hand)
	if duration <= 0.0:
		if glove != null:
			glove.visible = true
		punch_cooldown_finished.emit(hand)
		return

	if glove != null:
		glove.visible = false
	_punch_cooldown_duration[hand] = duration
	_punch_cooldown_left[hand] = duration
	punch_cooldown_changed.emit(hand, duration, duration)


func _update_punch_cooldowns(delta: float) -> void:
	for hand in ["left", "right"]:
		var left_time: float = _punch_cooldown_left[hand]
		if left_time <= 0.0:
			continue
		left_time = maxf(0.0, left_time - delta)
		_punch_cooldown_left[hand] = left_time
		if left_time <= 0.0:
			var glove := _get_glove(hand)
			if glove != null:
				glove.visible = true
			punch_cooldown_finished.emit(hand)
		else:
			punch_cooldown_changed.emit(hand, left_time, _punch_cooldown_duration[hand])


func _spawn_punch_projectile(hand: String, spawn_transform: Transform3D, move_dir: Vector3, proj_speed: float) -> void:
	var projectile := punch_projectile_scene.instantiate() as Node3D
	if projectile == null:
		return
	var spawn_parent: Node = get_tree().current_scene if get_tree().current_scene != null else get_parent()
	spawn_parent.add_child(projectile)
	if projectile is PunchProjectile:
		(projectile as PunchProjectile).setup(hand, spawn_transform, self, move_dir, proj_speed)
	else:
		projectile.global_transform = spawn_transform
		if projectile is Hitbox:
			var hb := projectile as Hitbox
			hb.source = self
			hb.direction = move_dir.normalized() if move_dir.length_squared() > 0.0001 else (-spawn_transform.basis.z).normalized()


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
	_update_punch_cooldowns(delta)

	if not player_input:
		return

	var active_multiplier: float = boost_speed_multiplier if _is_boosted() else 1.0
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
	
func _is_boosted() -> bool:
	return _boost_time_left > 0.0
