extends AnimatedSprite2D

var tick_count = 0
@onready var end_game_explosion: AudioStreamPlayer = $EndGameExplosion

func _ready() -> void:
	visible = false
	pause()

func update_timer() -> void:
	visible = true
	end_game_explosion.play()
	play("tick16")

func _on_animation_finished() -> void:
	if(animation == "tick16"):
		visible = false

func turn_invisible():
	visible = false
