extends Hitbox
class_name PunchProjectile
## Fired boxing glove projectile (scene: PunchProjectile.tscn).
## Travels straight along the hand's launch direction, hides the unused glove mesh,
## ignores its shooter's Hurtbox, and frees itself on impact or timeout.

## Travel speed in meters per second.
@export var speed: float = 20.0
## Safety lifetime before the projectile removes itself (seconds).
@export var max_lifetime: float = 5.0

@onready var glove_left: Node3D = $boxing_gloves_L
@onready var glove_right: Node3D = $boxing_gloves_R

var _life_left: float = 0.0
var _hand: String = "right"


func _ready() -> void:
	_life_left = max_lifetime
	area_entered.connect(_on_area_entered)
	_apply_hand_visual()
	if direction.is_zero_approx():
		direction = (-global_transform.basis.z).normalized()


## Configures the glove side, shooter (for self-hit exclusion), world transform
## (matching the hand rotation), travel direction, and optional speed override.
func setup(hand: String, spawn_transform: Transform3D, shooter: Node, move_dir: Vector3, proj_speed: float = -1.0) -> void:
	_hand = hand
	source = shooter
	if proj_speed > 0.0:
		speed = proj_speed

	var basis_norm := spawn_transform.basis.orthonormalized()
	global_transform = Transform3D(basis_norm, spawn_transform.origin)

	# Keep Hitbox.direction aligned with travel so Hurtbox applies knockback correctly
	direction = move_dir.normalized() if move_dir.length_squared() > 0.0001 else (-basis_norm.z).normalized()

	if is_node_ready():
		_apply_hand_visual()


func _apply_hand_visual() -> void:
	var is_left := _hand == "left"
	if glove_left != null:
		glove_left.visible = is_left
	if glove_right != null:
		glove_right.visible = not is_left


func _physics_process(delta: float) -> void:
	if direction.length_squared() > 0.0001:
		direction = direction.normalized()
		global_position += direction * speed * delta

	_life_left -= delta
	if _life_left <= 0.0:
		queue_free()


func _on_area_entered(area: Area3D) -> void:
	if not (area is Hurtbox):
		return
	# Skip our own shooter's Hurtbox (projectile spawns right beside the hand)
	if source != null and area.get_parent() == source:
		return
	queue_free()
