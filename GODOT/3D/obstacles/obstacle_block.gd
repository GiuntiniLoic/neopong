extends StaticBody3D
class_name ObstacleBlock
## An obstacle placed by a VR player (issue #7, task 4.3), scene: obstacle_block.tscn.
## A solid block in the placing team's color (players cannot walk through it). The table
## simulates the ball bouncing on it; the server counts the hits and the time left, and
## tells the headsets (obstacle_hit / obstacle_destroyed), this node only shows it:
##   - brand new: pops in with a white flash, both pips lit
##   - 1 hit left: darker, cracked (Visual/Cracks), shakes when hit, one pip lit
##   - time left: seconds and a bar above the block (Hud), blinking at the end
## Destroyed by hits: bursts. Expired: sinks into the floor.
## PlaceSound (3D, heard from where the block lands) plays when a block is placed.

@export var team_colors: Dictionary = {"blue": Color(0.25, 0.45, 1.0), "red": Color(1.0, 0.3, 0.3)}
## How much darker the block gets once damaged (0 = same color, 1 = black)
@export var damaged_darkening: float = 0.45
@export var pip_on_color: Color = Color(1.0, 0.85, 0.2, 1.0)
@export var pip_off_color: Color = Color(1.0, 1.0, 1.0, 0.15)
## Time bar color when full / almost empty
@export var time_full_color: Color = Color(0.3, 1.0, 0.4)
@export var time_empty_color: Color = Color(1.0, 0.25, 0.2)
## The block blinks during its last seconds
@export var blink_last_seconds: float = 3.0

var obstacle_id: int = -1
var team: String = ""
var hp: int = 2
var max_hp: int = 2
var lifetime: float = 15.0   ## seconds
var remaining: float = 15.0  ## seconds, counted down locally between server messages

@onready var _visual: Node3D = $Visual
@onready var _body: MeshInstance3D = $Visual/Body
@onready var _cracks: Node3D = $Visual/Cracks
@onready var _hud: Node3D = $Hud
@onready var _place_sound: AudioStreamPlayer3D = $PlaceSound
@onready var _time_label: Label3D = $Hud/TimeLabel
@onready var _time_fill: MeshInstance3D = $Hud/TimeBarFill
@onready var _pip1: MeshInstance3D = $Hud/Pip1
@onready var _pip2: MeshInstance3D = $Hud/Pip2

var _body_material: StandardMaterial3D
var _fill_material: StandardMaterial3D
var _pip_materials: Array[StandardMaterial3D] = []
var _destroying := false


func _ready() -> void:
	# Own copies of the materials: each block has its own color, bar and pips
	_body_material = _body.mesh.surface_get_material(0).duplicate()
	_body.material_override = _body_material
	_fill_material = _time_fill.mesh.surface_get_material(0).duplicate()
	_time_fill.material_override = _fill_material
	for pip: MeshInstance3D in [_pip1, _pip2]:
		var material: StandardMaterial3D = pip.mesh.surface_get_material(0).duplicate()
		pip.material_override = material
		_pip_materials.append(material)


## Applies an obstacle_placed message (call after adding the node to the scene).
func setup(data: Dictionary) -> void:
	obstacle_id = int(data.get("id", -1))
	team = str(data.get("team", ""))
	max_hp = int(data.get("max_hp", 2))
	hp = int(data.get("hp", max_hp))
	lifetime = float(data.get("lifetime_ms", 15000)) / 1000.0
	remaining = float(data.get("remaining_ms", lifetime * 1000.0)) / 1000.0
	_update_state()

	# Only a block that was just placed makes a sound (not the ones sent again
	# to a headset that reconnects)
	if remaining > lifetime - 0.5:
		_place_sound.play()

	# Brand new: pops in with a white flash
	_visual.scale = Vector3.ONE * 0.05
	var tween := create_tween().set_parallel()
	tween.tween_property(_visual, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_body_material.emission_energy_multiplier = 1.5
	tween.tween_property(_body_material, "emission_energy_multiplier", 0.0, 0.6)


## Applies an obstacle_hit message: the ball hit the block, `new_hp` hits left.
func set_hp(new_hp: int) -> void:
	if _destroying or new_hp == hp:
		return
	var was_hit := new_hp < hp
	hp = new_hp
	_update_state()
	if was_hit:
		_shake()


## Applies an obstacle_destroyed message. reason: "hits", "expired" or "cleared".
func destroy(reason: String) -> void:
	if _destroying:
		return
	_destroying = true
	$CollisionShape3D.set_deferred("disabled", true)
	_hud.visible = false
	var tween := create_tween()
	if reason == "hits":
		# Bursts: grows a little with a flash, then shrinks to nothing
		_body_material.emission_energy_multiplier = 2.0
		tween.tween_property(_visual, "scale", Vector3.ONE * 1.15, 0.08)
		tween.tween_property(_visual, "scale", Vector3.ONE * 0.01, 0.2).set_ease(Tween.EASE_IN)
	else:
		# Expired (or cleared): sinks into the floor
		tween.tween_property(_visual, "position:y", -4.2, 0.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(queue_free)


func _process(delta: float) -> void:
	if _destroying:
		return
	remaining = maxf(remaining - delta, 0.0)
	var fraction := remaining / lifetime if lifetime > 0.0 else 0.0

	_time_label.text = "%d s" % ceili(remaining)
	_time_fill.scale.x = maxf(fraction, 0.001)
	_time_fill.position.x = -1.5 * (1.0 - fraction)  # keeps the bar anchored on the left (3 m wide)
	_fill_material.albedo_color = time_empty_color.lerp(time_full_color, fraction)

	# Last seconds: blinks faster and faster
	if remaining < blink_last_seconds:
		var speed := lerpf(12.0, 4.0, remaining / blink_last_seconds)
		_visual.visible = fmod(remaining * speed, 1.0) > 0.3
	else:
		_visual.visible = true

	_face_camera()


func _update_state() -> void:
	var color: Color = team_colors.get(team, Color.GRAY)
	var damaged := hp < max_hp
	_body_material.albedo_color = color.darkened(damaged_darkening) if damaged else color
	_cracks.visible = damaged
	for i in _pip_materials.size():
		_pip_materials[i].albedo_color = pip_on_color if i < hp else pip_off_color


func _shake() -> void:
	var tween := create_tween()
	for offset in [Vector3(0.35, 0, 0), Vector3(-0.3, 0, 0.2), Vector3(0.2, 0, -0.2), Vector3.ZERO]:
		tween.tween_property(_visual, "position", offset, 0.05)


## Turns the Hud (seconds, bar, pips) toward the player's eyes, around the vertical axis.
func _face_camera() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var direction := camera.global_position - _hud.global_position
	direction.y = 0.0
	if direction.length_squared() > 0.01:
		_hud.global_rotation = Vector3(0.0, atan2(direction.x, direction.z), 0.0)
