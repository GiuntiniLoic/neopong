extends AnimatedSprite2D

var tick_count = 0

func _ready() -> void:
	visible = false
	pause()

func update_timer() -> void:
	visible = true
	play("tick16")

func _on_animation_finished() -> void:
	if(animation == "tick16"):
		visible = false

func turn_invisible():
	visible = false
