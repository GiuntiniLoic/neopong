extends Node2D
class_name PlayerTracker

const TEAM_COLORS := {
	"blue": Color(0.3, 0.5, 1.0),
	"red": Color(1.0, 0.3, 0.3),
}

@export_enum("blue", "red") var team: String = "blue"
@export var smooth_speed: float = 15.0

@onready var sprite: AnimatedSprite2D = $sprite

var _target_position: Vector2
var _target_rotation: float = 0.0
var _has_state: bool = false
var replay_mode: bool = false


func _ready() -> void:
	z_index = 100
	_target_position = position
	if sprite:
		sprite.modulate = TEAM_COLORS.get(team, Color.WHITE)
	visible = false
	Network.message_received.connect(_on_network_message)


func _process(delta: float) -> void:
	if replay_mode or not _has_state:
		return
	var weight: float = minf(1.0, smooth_speed * delta)
	if(_target_position != position): 
		sprite.play("walkCycle") 
	else:
		sprite.play("default")
	position = position.lerp(_target_position, weight)
	rotation = lerp_angle(rotation, _target_rotation, weight)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"player_state":
			if data.get("team", "") != team:
				return
			var rect := _get_board_rect()
			var norm_pos := Vector2(float(data.get("x", 0.0)), float(data.get("y", 0.0)))
			_target_position = rect.position + norm_pos * rect.size
			_target_rotation = float(data.get("rot", 0.0))
			if not _has_state and not replay_mode:
				position = _target_position
				rotation = _target_rotation
				_has_state = true
			elif not replay_mode:
				_has_state = true
			if not replay_mode:
				visible = true
		"client_left":
			if data.get("role") == "vr" and data.get("team", "") == team:
				_has_state = false
				visible = false


func _get_board_rect() -> Rect2:
	var parent := get_parent()
	if parent:
		var sync = parent.get("table_sync")
		if sync and sync.get("board_rect") is Rect2:
			return sync.board_rect
	return Rect2(Vector2.ZERO, Vector2(
		ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height")
	))
