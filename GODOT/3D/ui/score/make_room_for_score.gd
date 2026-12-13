extends Node
class_name MakeRoomForScore
## Moves a HUD element out of the way while the score pops after a goal (ScoreUI
## pop_started), then brings it back. Used for the inventory and the XP bar in the
## corners of the VR view (vr_player_instance.tscn), which the enlarged score would hit.

## The score that pops
@export var score_ui: ScoreUI
## The HUD element to move (InventoryHud, XpBarUi...)
@export var target: Node3D
## How far it slides during the animation, in the camera's space (meters)
@export var slide_offset: Vector3 = Vector3(-0.12, -0.04, 0.0)
## Its size during the animation (1 = unchanged)
@export var shrink: float = 0.75
## Duration of the slide out and back, in seconds
@export var move_time: float = 0.15

var _base_position: Vector3
var _base_scale: Vector3
var _tween: Tween


func _ready() -> void:
	if target == null or score_ui == null:
		return
	_base_position = target.position
	_base_scale = target.scale
	score_ui.pop_started.connect(_on_score_pop_started)


func _on_score_pop_started(duration: float) -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel()
	_tween.tween_property(target, "position", _base_position + slide_offset, move_time) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(target, "scale", _base_scale * shrink, move_time)
	_tween.chain().tween_interval(maxf(duration - 2.0 * move_time, 0.0))
	_tween.chain().tween_property(target, "position", _base_position, move_time) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_tween.parallel().tween_property(target, "scale", _base_scale, move_time)
