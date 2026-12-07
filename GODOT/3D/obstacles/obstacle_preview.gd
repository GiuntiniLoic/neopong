extends Node3D
class_name ObstaclePreview
## Ghost of an obstacle showing where it will be placed (scene: obstacle_preview.tscn).
## Shown by ObstaclePlacer while the place button is held. Flashes red when the server
## refuses the placement (overlaps another obstacle, the ball or a player).

@export var ok_color: Color = Color(0.3, 1.0, 0.5)
@export var refused_color: Color = Color(1.0, 0.25, 0.2)

@onready var _ghost: MeshInstance3D = $Ghost
@onready var _footprint: MeshInstance3D = $Footprint

var _ghost_material: StandardMaterial3D
var _footprint_material: StandardMaterial3D
var _ghost_alpha: float
var _footprint_alpha: float


func _ready() -> void:
	_ghost_material = _ghost.mesh.surface_get_material(0)
	_footprint_material = _footprint.mesh.surface_get_material(0)
	_ghost_alpha = _ghost_material.albedo_color.a
	_footprint_alpha = _footprint_material.albedo_color.a


## Briefly turns red (the server refused the obstacle here).
func flash_refused() -> void:
	_set_color(refused_color)
	var tween := create_tween()
	tween.tween_interval(0.35)
	tween.tween_callback(_set_color.bind(ok_color))


func _set_color(color: Color) -> void:
	_ghost_material.albedo_color = Color(color, _ghost_alpha)
	_footprint_material.albedo_color = Color(color, _footprint_alpha)
