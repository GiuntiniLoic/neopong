extends Node3D
class_name XpBarUi
## XP bar of the local VR player's team (scene: xp_bar_ui.tscn), in the top-right corner
## of the view (under the XRCamera3D of vr_player_instance.tscn).
## The table owns the XP bars and sends their level (power_gauge, 0..1, ~4 times a second);
## this only shows the one of this headset's team, with the same colors as on the table:
## red under half, orange from half, green when full.
## The "X Slingshot" line lights up from half: the slingshot is the power the VR player
## activates (left X button, see board.gd). The boost stays on the table's buttons.

@export var low_color: Color = Color(1.0, 0.25, 0.2)
@export var half_color: Color = Color(1.0, 0.6, 0.1)
@export var full_color: Color = Color(0.25, 0.9, 0.3)
@export var power_on_color: Color = Color(1, 1, 1, 1)
@export var power_off_color: Color = Color(1, 1, 1, 0.3)
## How fast the bar slides to the new level (higher = snappier)
@export var smoothing: float = 10.0

@onready var _fill: MeshInstance3D = $BarFill
@onready var _percent: Label3D = $Percent
@onready var _slingshot: Label3D = $Powers/Slingshot

var _fill_material: StandardMaterial3D
var _bar_width: float
var _bar_left: float
var _target := 0.0
var _shown := 0.0


func _ready() -> void:
	_fill_material = (_fill.mesh.surface_get_material(0) as StandardMaterial3D).duplicate()
	_fill.material_override = _fill_material
	_bar_width = (_fill.mesh as QuadMesh).size.x
	_bar_left = _fill.position.x - _bar_width / 2.0
	_apply(0.0)
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type == "power_gauge" and data.get("team") == Network.team:
		_target = clampf(float(data.get("value", 0.0)), 0.0, 1.0)


func _process(delta: float) -> void:
	if not is_equal_approx(_shown, _target):
		_shown = lerpf(_shown, _target, 1.0 - exp(-smoothing * delta))
		if absf(_shown - _target) < 0.002:
			_shown = _target
		_apply(_shown)


func _apply(level: float) -> void:
	# The fill grows from the left edge of the bar
	_fill.scale.x = maxf(level, 0.001)
	_fill.position.x = _bar_left + _bar_width * level / 2.0
	var color := full_color if level >= 0.999 else half_color if level >= 0.5 else low_color
	_fill_material.albedo_color = color
	_percent.text = "%d%%" % roundi(level * 100.0)
	_slingshot.modulate = power_on_color if level >= 0.5 else power_off_color
