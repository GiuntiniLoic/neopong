extends TextureButton

## Emitted each time the vacuum power is successfully activated
signal power_activated

@export var progressBarRed : ProgressBar
@export var slingshotButtonRed : TextureButton
@export var vacuum_red_zone : PrivateTouchZone

var game_over: bool

## When false, touching the button does nothing.
## Online, the headset activates the power, so the button is only a visual indicator.
var touch_activation_enabled: bool = true

func _ready() -> void:
	progressBarRed.barFull.connect(enableButton)
	disabled = true
	game_over = false

func _process(delta: float) -> void:
	if game_over and !disabled:
		disabled = true

func _pressed() -> void:
	if touch_activation_enabled:
		activate_power()

## Activates the vacuum if the power is available (gauge full).
## Called by the touch button (demo mode) or by the board when the headset presses Y.
func activate_power() -> void:
	if game_over or disabled:
		return
	disabled = true
	progressBarRed.isDepleting = true
	progressBarRed.isFull = false
	slingshotButtonRed.disabled = true
	vacuum_red_zone.activate()
	power_activated.emit()

func enableButton():
	disabled = false

func on_game_over():
	game_over = true
