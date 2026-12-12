extends Node3D
class_name ActionLines

@export var fade_in_time: float = 0.15
@export var fade_out_time: float = 0.35

@onready var mesh: MeshInstance3D = $Mesh
@onready var boost_music: AudioStreamPlayer3D = $AudioStreamPlayer3D

var _time_left: float = 0.0
var _intensity: float = 0.0
var _mat: ShaderMaterial


func _ready() -> void:
	_mat = mesh.material_override as ShaderMaterial
	mesh.visible = false
	_set_intensity(0.0)
	set_process(false)


func activate(duration: float) -> void:
	_time_left = maxf(_time_left, duration)
	mesh.visible = true
	if boost_music and not boost_music.playing:
		boost_music.play()
	set_process(true)


func deactivate() -> void:
	_time_left = 0.0
	if boost_music and boost_music.playing:
		boost_music.stop()


func _process(delta: float) -> void:
	if _time_left > 0.0:
		_time_left = maxf(0.0, _time_left - delta)
		if _time_left <= 0.0 and boost_music and boost_music.playing:
			boost_music.stop()
		var step: float = delta / maxf(fade_in_time, 0.01)
		_set_intensity(minf(1.0, _intensity + step))
	else:
		if boost_music and boost_music.playing:
			boost_music.stop()
		var step: float = delta / maxf(fade_out_time, 0.01)
		_set_intensity(maxf(0.0, _intensity - step))
		if _intensity <= 0.0:
			mesh.visible = false
			set_process(false)


func _set_intensity(value: float) -> void:
	_intensity = value
	if _mat:
		_mat.set_shader_parameter("intensity", _intensity)
