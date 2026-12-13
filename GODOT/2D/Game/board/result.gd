extends AnimatedSprite2D

@onready var end_game_shine: AudioStreamPlayer = $EndGameShine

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
	if(visible and modulate.a < 1):
		modulate.a += 0.02
	if(timeWait < 120):
		timeWait += 1
	elif(!signalEmitted):
		showEndGameButtons.emit()
		signalEmitted = true
