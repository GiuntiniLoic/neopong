extends Node3D
class_name RebondisseurVr
## A bouncer (rebondisseur) of one team, as drawn on the table between two fingers.
## Receives bouncer_state messages (see Server/PROTOCOL.md), places the box between
## the two points, rotates it and stretches it along its X axis.
## While the line is broken, the box turns red and fades out.

## Converts board coordinates (0..1) to the 3D world
@export var mapping: BoardMapping
## Only bouncer_state messages of this team are used
@export_enum("blue", "red") var team: String = "blue"
## How fast the displayed box catches up with the received position (higher = snappier)
@export var smoothing: float = 25.0
@export var active_color := Color(0.2114487, 0.36034712, 0.19750497, 0.78431374)
@export var broken_color := Color(0.8, 0.15, 0.15, 0.78431374)

## Same duration as broken_display_time on the table (rebondisseur_zone.gd)
const BROKEN_FADE_TIME := 0.4

@onready var box: CSGBox3D = $Box

var _material: StandardMaterial3D
# Size of the mesh in its own space (works for BoxMesh, imported meshes...)
var mesh_size := box.mesh.get_aabb().size
	_base_length = mesh_size.x
	_half_height = mesh_size.y / 2.0

var _target_center := Vector3.ZERO
var _target_angle := 0.0
var _target_length := 1.0
var _center := Vector3.ZERO
var _angle := 0.0
var _length := 1.0

var _snap_next := true      # teleport instead of sliding (first message after being hidden)
var _broken := false
var _broken_time := 0.0
var _broken_finished := false  # avoids showing the broken line again if late messages arrive


func _ready() -> void:
	# Each instance needs its own material, otherwise both teams would share the same color
	var source := box.material_override as StandardMaterial3D
	_material = source.duplicate() if source else StandardMaterial3D.new()
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_color = active_color
	box.material_override = _material

	_base_length = box.size.x
	_half_height = box.size.y / 2.0

	visible = false  # until the table sends the bouncer
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"bouncer_state":
			if data.get("team", "") == team:
				_apply_state(data)
		"client_left":
			# The server forgets the table's data when it leaves, but does not tell the headsets
			if data.get("role") == "table":
				_hide()


func _apply_state(data: Dictionary) -> void:
	if mapping == null:
		return

	var active: bool = data.get("active", false)
	var broken: bool = data.get("broken", false)

	if not active and not broken:
		_broken_finished = false
		_hide()
		return
	if broken and _broken_finished:
		return
	if active:
		_broken_finished = false

	var point_a := _point_to_world(data.get("p1", [0.5, 0.5]))
	var point_b := _point_to_world(data.get("p2", [0.5, 0.5]))
	var diff := point_b - point_a
	diff.y = 0.0

	_target_center = (point_a + point_b) / 2.0 + Vector3.UP * _half_height
	_target_length = maxf(diff.length(), 0.01)
	if diff.length() > 0.001:
		# Rotation around Y that brings the X axis of the box along the line
		_target_angle = atan2(-diff.z, diff.x)
		# The box is symmetric: take the equivalent angle (+PI) closest to the current one
		if absf(angle_difference(_angle, _target_angle)) > PI / 2.0:
			_target_angle += PI

	_set_broken(broken)

	if _snap_next:
		_snap_next = false
		_center = _target_center
		_angle = _target_angle
		_length = _target_length
		_update_transform()
	visible = true


func _set_broken(broken: bool) -> void:
	if broken and not _broken:
		_broken_time = BROKEN_FADE_TIME
		_material.albedo_color = broken_color
	elif not broken:
		_material.albedo_color = active_color
	_broken = broken


func _process(delta: float) -> void:
	if not visible:
		return

	var weight := 1.0 - exp(-smoothing * delta)
	_center = _center.lerp(_target_center, weight)
	_angle = lerp_angle(_angle, _target_angle, weight)
	_length = lerpf(_length, _target_length, weight)
	_update_transform()

	if _broken:
		_broken_time -= delta
		var alpha := clampf(_broken_time / BROKEN_FADE_TIME, 0.0, 1.0)
		_material.albedo_color = Color(broken_color, broken_color.a * alpha)
		if _broken_time <= 0.0:
			_broken_finished = true
			_hide()


func _update_transform() -> void:
	global_transform = Transform3D(Basis(Vector3.UP, _angle), _center)
	# Scaling the node is much cheaper than changing size.x (a CSG shape is rebuilt on every size change)
	box.scale.x = _length / _base_length


func _hide() -> void:
	visible = false
	_snap_next = true
	_broken = false
	_material.albedo_color = active_color


func _point_to_world(point: Array) -> Vector3:
	return mapping.board_to_world(float(point[0]), float(point[1]), 0.0)
