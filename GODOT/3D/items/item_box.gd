extends Node3D
class_name ItemBox
## Mario Kart Wii style item box (scene: item_box.tscn).
## The look is in the scene: the cube (Spinner/Tilt/Cube, material item_box_material.tres)
## and the "?" (QuestionMark). This script only animates it: floating, spinning,
## rainbow "?", popping in when spawned and shrinking away when removed.
## The node's origin is on the floor; the cube floats at the Spinner's height.
## PickupArea detects the local VR player (task 4.2): it watches collision layer 2
## (the players' bodies) and only counts the body in the "local_vr_player" group,
## so the other player's copy walking into the box does not pick it up here.

## Group of the local player's body (PuppetPlayer in vr_player_instance.tscn)
const LOCAL_PLAYER_GROUP := "local_vr_player"

## Spin around the vertical axis, in radians per second
@export var spin_speed: float = 1.2
## Up/down floating motion, in meters
@export var bob_amplitude: float = 0.15
@export var bob_speed: float = 2.0
## Speed at which the "?" cycles through the rainbow (cycles per second)
@export var color_speed: float = 0.2
## Duration of the spawn / removal animations, in seconds
@export var pop_in_duration: float = 0.6
@export var pop_out_duration: float = 0.25

## Id given by the server (item_spawned), set by BoardItems
var item_id: int = -1

@onready var _spinner: Node3D = $Spinner
@onready var _question_mark: Label3D = $QuestionMark
@onready var _cube: MeshInstance3D = $Spinner/Tilt/Cube
@onready var _pickup_area: Area3D = $PickupArea

var _hover_height: float
var _time: float = randf() * TAU  # so two boxes don't float in sync
var _removing := false


func _ready() -> void:
	# The height set in the scene is the center of the floating motion
	_hover_height = _spinner.position.y

	# The shader draws the white edges from the cube's size: keep it in sync
	# if the cube is resized in the scene
	var box_mesh := _cube.mesh as BoxMesh
	var shader_material: ShaderMaterial = (box_mesh.material as ShaderMaterial) if box_mesh else null
	if shader_material:
		shader_material.set_shader_parameter("half_size", box_mesh.size.x / 2.0)

	scale = Vector3.ONE * 0.01
	create_tween().tween_property(self, "scale", Vector3.ONE, pop_in_duration) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_time += delta
	_spinner.rotate_y(spin_speed * delta)

	var height := _hover_height + sin(_time * bob_speed) * bob_amplitude
	_spinner.position.y = height
	_question_mark.position.y = height
	_question_mark.modulate = Color.from_hsv(fmod(_time * color_speed, 1.0), 0.55, 1.0)


## True while the local VR player's body is inside the pickup zone.
func is_touched_by_local_player() -> bool:
	if _removing or not _pickup_area.monitoring:
		return false
	for body in _pickup_area.get_overlapping_bodies():
		if body.is_in_group(LOCAL_PLAYER_GROUP):
			return true
	return false


## Shrinks the box then deletes it (collected, or cleared by the server).
func remove_with_animation() -> void:
	if _removing:
		return
	_removing = true
	_pickup_area.set_deferred("monitoring", false)
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ONE * 0.01, pop_out_duration) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)
