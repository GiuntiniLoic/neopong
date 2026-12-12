extends Hitbox
class_name RemoteSlingshotProjectile
## 3D representation of a 2D slingshot projectile on the VR side.
## Predicts motion between 20 Hz server updates and keeps Hitbox.direction synced
## so hitting a player knocks them away in the projectile's travel direction.

@export var mapping: BoardMapping
## How fast the displayed projectile catches up with the predicted position.
@export var smoothing: float = 20.0

## Never predict further than this without updates from the table (seconds).
const MAX_PREDICTION := 0.25

var projectile_id: int = -1
var _board_pos := Vector2(0.5, 0.5)
var _board_vel := Vector2.ZERO
var _since_update := 0.0
var _has_data := false

@onready var collision_shape_3d: CollisionShape3D = $CollisionShape3D
@onready var radius: float = (collision_shape_3d.shape as SphereShape3D).radius


## Applies a new normalized board position/velocity from the table.
func update_state(board_pos: Vector2, board_vel: Vector2, snap: bool = false) -> void:
	_board_pos = board_pos
	_board_vel = board_vel
	_since_update = 0.0
	_update_direction()
	if not _has_data or snap:
		_has_data = true
		if mapping != null:
			global_position = _predicted_position()


func _physics_process(delta: float) -> void:
	if not _has_data or mapping == null:
		return
	_since_update += delta
	_update_direction()
	var target := _predicted_position()
	global_position = global_position.lerp(target, 1.0 - exp(-smoothing * delta))


## Converts normalized board velocity to a 3D unit vector for Hitbox.direction.
func _update_direction() -> void:
	if mapping == null:
		return
	var world_vel := mapping.board_velocity_to_world(_board_vel.x, _board_vel.y)
	direction = world_vel.normalized() if world_vel.length_squared() > 0.0001 else Vector3.ZERO


func _predicted_position() -> Vector3:
	var t := minf(_since_update, MAX_PREDICTION)
	var p := (_board_pos + _board_vel * t).clamp(Vector2.ZERO, Vector2.ONE)
	return mapping.board_to_world(p.x, p.y, radius)
