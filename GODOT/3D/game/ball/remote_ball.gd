extends Hitbox
## The ball, as simulated by the table (ball_state messages, ~20 per second).
## Between two updates its position is predicted from its velocity and smoothed,
## so it keeps moving fluidly in the headset.

@export var mapping: BoardMapping
## How fast the displayed ball catches up with the predicted position (higher = snappier)
@export var smoothing: float = 20.0

## Never predict further than this without news from the table (seconds)
const MAX_PREDICTION := 0.25
## A jump bigger than this (in ball radii) is a reset (goal...): teleport instead of sliding
const TELEPORT_DISTANCE := 6.0

var _board_pos := Vector2(0.5, 0.5)
var _board_vel := Vector2.ZERO
var _since_update := 0.0
var _has_data := false
var replay_mode := false

@onready var collision_shape_3d: CollisionShape3D = $CollisionShape3D
@onready var radius = collision_shape_3d.shape.radius


func _ready() -> void:
	visible = false  # until the table sends the ball
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"ball_state":
			if replay_mode:
				return
			_board_pos = Vector2(float(data.get("x", 0.5)), float(data.get("y", 0.5)))
			_board_vel = Vector2(float(data.get("vx", 0.0)), float(data.get("vy", 0.0)))
			_since_update = 0.0
			_update_direction()
			if not _has_data:
				_has_data = true
				visible = true
				global_position = _predicted_position()
		"game_state":
			if str(data.get("phase", "")) == "awaiting_launch":
				_board_pos = Vector2(0.5, 0.5)
				_board_vel = Vector2.ZERO
				_since_update = 0.0
				_update_direction()
				if _has_data and mapping != null:
					global_position = mapping.board_to_world(0.5, 0.5, radius)
					visible = true
		"client_left":
			if data.get("role") == "table":
				_has_data = false
				visible = false
				direction = Vector3.ZERO


func _physics_process(delta: float) -> void:
	if replay_mode or not _has_data or mapping == null:
		return
	_since_update += delta
	_update_direction()
	var target := _predicted_position()
	if global_position.distance_to(target) > radius * TELEPORT_DISTANCE:
		global_position = target
	else:
		global_position = global_position.lerp(target, 1.0 - exp(-smoothing * delta))


func _update_direction() -> void:
	if mapping == null:
		return
	var world_vel := mapping.board_velocity_to_world(_board_vel.x, _board_vel.y)
	direction = world_vel.normalized() if world_vel.length_squared() > 0.0001 else Vector3.ZERO


func _predicted_position() -> Vector3:
	var t := minf(_since_update, MAX_PREDICTION)
	var p := (_board_pos + _board_vel * t).clamp(Vector2.ZERO, Vector2.ONE)
	return mapping.board_to_world(p.x, p.y, radius)
