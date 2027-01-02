extends Node3D
class_name PunchCooldownUI
## Per-hand punch cooldown indicator (scene: PunchCooldown.tscn).
## Stays hidden while idle. While cooling down, darkens/fades the icon and fills
## the radial wheel clockwise. When ready again, restores the icon briefly before hiding.

## How long the UI stays visible after the cooldown finishes (seconds).
@export var post_cooldown_display_duration: float = 2.5
## Icon modulate when the punch is ready again.
@export var ready_modulate: Color = Color(1.0, 1.0, 1.0, 1.0)
## Icon modulate while the punch is on cooldown (darker and transparent).
@export var cooldown_modulate: Color = Color(0.45, 0.45, 0.45, 0.45)
## Wheel color while refilling.
@export var wheel_cooldown_color: Color = Color(1.0, 0.78, 0.2, 0.9)
## Wheel color once the punch is ready again.
@export var wheel_ready_color: Color = Color(0.3, 0.95, 0.35, 0.95)
## Wheel background track color.
@export var wheel_bg_color: Color = Color(0.08, 0.08, 0.12, 0.55)

@onready var _icon: Label3D = $Label3D
@onready var _wheel: MeshInstance3D = $CooldownWheel

var _wheel_material: ShaderMaterial
var _hide_timer: float = 0.0
var _on_cooldown: bool = false


func _ready() -> void:
	# Duplicate so left and right cooldown wheels keep independent shader uniforms
	_wheel_material = (_wheel.mesh.surface_get_material(0) as ShaderMaterial).duplicate()
	_wheel.material_override = _wheel_material
	_wheel_material.set_shader_parameter("bg_color", wheel_bg_color)
	visible = false


## Updates the cooldown display. `time_left` counts down from `duration` to 0.
func set_cooldown(time_left: float, duration: float) -> void:
	if duration <= 0.0 or time_left <= 0.0:
		finish_cooldown()
		return

	_on_cooldown = true
	_hide_timer = 0.0
	var progress := clampf(1.0 - (time_left / duration), 0.0, 1.0)
	_apply_visual(progress, cooldown_modulate, wheel_cooldown_color)


## Shows the ready state for `post_cooldown_display_duration` seconds, then hides.
func finish_cooldown() -> void:
	_on_cooldown = false
	_hide_timer = post_cooldown_display_duration
	_apply_visual(1.0, ready_modulate, wheel_ready_color)


func _apply_visual(progress: float, icon_color: Color, wheel_color: Color) -> void:
	visible = true
	_icon.modulate = icon_color
	_icon.outline_modulate = Color(0.0, 0.0, 0.0, icon_color.a)
	if _wheel_material != null:
		_wheel_material.set_shader_parameter("progress", progress)
		_wheel_material.set_shader_parameter("fill_color", wheel_color)


func _process(delta: float) -> void:
	if _on_cooldown or not visible or _hide_timer <= 0.0:
		return
	_hide_timer -= delta
	if _hide_timer <= 0.0:
		visible = false
