extends TextureButton

## Emitted each time the vacuum (boost) power is successfully activated
signal power_activated

@export var progressBarBlue : ProgressBar
@export var vacuum_blue_zone : PrivateTouchZone

var game_over: bool

## When false, touching the button does nothing.
var touch_activation_enabled: bool = true

func _ready() -> void:
	progressBarBlue.barFull.connect(enableButton)
	disabled = true
	game_over = false

func _process(_delta: float) -> void:
	if game_over and !disabled:
		disabled = true

func _pressed() -> void:
	if touch_activation_enabled:
		activate_power()

## Activates the VR speed boost if the power is available (gauge full).
## The gauge starts depleting, which also makes the zone glow (see progress_bar.gd).
func activate_power() -> void:
	if game_over or disabled:
		return
	disabled = true
	progressBarBlue.isDepleting = true
	progressBarBlue.isFull = false
	power_activated.emit()

func enableButton() -> void:
	disabled = false

func on_game_over() -> void:
	game_over = true
