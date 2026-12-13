extends HBoxContainer
class_name SpectatorXpBar
## XP bar of one team on the spectator screen (spectator_xp_bar.tscn), in that team's
## panel under the inventory. The table owns the XP bars and sends their level
## (power_gauge, 0..1); same colors as on the table and in the headset:
## red under half, orange from half (slingshot available), green when full.

## Set by SpectatorTeamPanel
var team: String = ""

@export var low_color: Color = Color(1.0, 0.25, 0.2)
@export var half_color: Color = Color(1.0, 0.6, 0.1)
@export var full_color: Color = Color(0.25, 0.9, 0.3)
## How fast the bar slides to the new level (higher = snappier)
@export var smoothing: float = 10.0

@onready var _bar: Control = $Bar
@onready var _fill: ColorRect = $Bar/Fill
@onready var _percent: Label = $Percent

var _target := 0.0
var _shown := 0.0


func _ready() -> void:
	_apply(0.0)
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type == "power_gauge" and data.get("team") == team:
		_target = clampf(float(data.get("value", 0.0)), 0.0, 1.0)


func _process(delta: float) -> void:
	if not is_equal_approx(_shown, _target):
		_shown = lerpf(_shown, _target, 1.0 - exp(-smoothing * delta))
		if absf(_shown - _target) < 0.002:
			_shown = _target
	# Applied every frame: the bar's width can change with the window size
	_apply(_shown)


func _apply(level: float) -> void:
	_fill.size = Vector2(_bar.size.x * level, _bar.size.y)
	_fill.color = full_color if level >= 0.999 else half_color if level >= 0.5 else low_color
	_percent.text = "%d%%" % roundi(level * 100.0)
