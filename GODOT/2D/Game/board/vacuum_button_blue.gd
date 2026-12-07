extends TextureButton

## Emitted each time the vacuum power is successfully activated
signal power_activated

@export var progressBarBlue : ProgressBar
@export var slingshotButtonBlue : TextureButton
@export var vacuum_blue_zone : PrivateTouchZone

var game_over: bool

## When false, touching the button does nothing.
## Online, the headset activates the power, so the button is only a visual indicator.
var touch_activation_enabled: bool = true

func _ready() -> void:
	progressBarBlue.barFull.connect(enableButton)
	disabled = true
	game_over = false

func _process(delta: float) -> void:
	if game_over and !disabled:
		disabled = true

func _pressed() -> void:
	if touch_activation_enabled:
		activate_power()

## Activates the VR speed boost if the power is available (gauge full).
## Called when the player on the 2D table presses the button.
func activate_power() -> void:
	if game_over or disabled:
		return
	disabled = true
	progressBarBlue.isDepleting = true
	progressBarBlue.isFull = false
	slingshotButtonBlue.disabled = true
	power_activated.emit()

func enableButton():
	disabled = false

func on_game_over():
	game_over = true
