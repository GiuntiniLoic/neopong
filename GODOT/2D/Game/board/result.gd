extends AnimatedSprite2D

# Optional: only ResultRed has this sound in board.tscn (one shine for both results)
@onready var end_game_shine: AudioStreamPlayer = get_node_or_null("EndGameShine")

var timeWait = 0
var signalEmitted = false

signal showEndGameButtons

func _ready() -> void:
	visible = false
	modulate.a = 0

func show_result(victory) -> void:
	if(victory == 1):
		play("victory")
	elif(victory == 2):
		play("loss")
	else:
		play("draw")


func _on_clock_animation_finished() -> void:
	visible = true
	if(end_game_shine):
		end_game_shine.play()

func _process(delta: float) -> void:
	# Nothing to do until the result is shown, at the end of the game
	# (otherwise the Replay / Quit buttons appeared 2 s after the board opened)
	if not visible:
		return
	if(modulate.a < 1):
		modulate.a += 0.02
	if(timeWait < 120):
		timeWait += 1
	elif(!signalEmitted):
		showEndGameButtons.emit()
		signalEmitted = true
