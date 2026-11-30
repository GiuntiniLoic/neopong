extends Node3D
## The ball, as simulated by the table (ball_state messages, ~20 per second).
## Between two updates its position is predicted from its velocity and smoothed,
## so it keeps moving fluidly in the headset.

@export var mapping: BoardMapping
## Radius in meters (the 2D ball is 21 px on a 720 px high board -> ~2.1 m on a 72 m floor)
@export var radius: float = 2.1
@export var color: Color = Color(1.0, 0.85, 0.2)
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


func _ready() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.4

	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.material = material

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = sphere
	add_child(mesh_instance)

	visible = false  # until the table sends the ball
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"ball_state":
			_board_pos = Vector2(float(data.get("x", 0.5)), float(data.get("y", 0.5)))
			_board_vel = Vector2(float(data.get("vx", 0.0)), float(data.get("vy", 0.0)))
			_since_update = 0.0
			if not _has_data:
				_has_data = true
				visible = true
				global_position = _predicted_position()
		"client_left":
			if data.get("role") == "table":
				_has_data = false
				visible = false


func _process(delta: float) -> void:
	if not _has_data or mapping == null:
		return
	_since_update += delta
	var target := _predicted_position()
	if global_position.distance_to(target) > radius * TELEPORT_DISTANCE:
		global_position = target
	else:
		global_position = global_position.lerp(target, 1.0 - exp(-smoothing * delta))


func _predicted_position() -> Vector3:
	var t := minf(_since_update, MAX_PREDICTION)
	var p := (_board_pos + _board_vel * t).clamp(Vector2.ZERO, Vector2.ONE)
	return mapping.board_to_world(p.x, p.y, radius)
