extends TextureButton

## Emitted each time the slingshot power is successfully activated
signal power_activated

var game_over: bool

## When false, touching the button does nothing.
## Online, the headset activates the power, so the button is only a visual indicator.
var touch_activation_enabled: bool = true

@export var progressBarBlue : ProgressBar
@export var vacuumButtonBlue : TextureButton
@onready var slingshot_blue: PrivateTouchZone = $"../SlingshotBlue"

func _ready() -> void:
	progressBarBlue.barHalfFull.connect(enableButton)
	disabled = true
	game_over = false

func _process(delta: float) -> void:
	if game_over and !disabled:
		disabled = true

func _pressed() -> void:
	if touch_activation_enabled:
		activate_power()

## Activates the slingshot if the power is available.
## Called by the touch button (demo mode) or by the board when the headset presses X.
func activate_power() -> void:
	if game_over or disabled:
		return
	disabled = true
	progressBarBlue.value -= progressBarBlue.max_value / 2
	progressBarBlue.isHalfFull = false
	progressBarBlue.isFull = false
	vacuumButtonBlue.disabled = true
	slingshot_blue.activate()
	power_activated.emit()

func enableButton(state: bool):
	disabled = !state

func on_game_over():
	game_over = true
