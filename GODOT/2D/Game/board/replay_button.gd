extends TextureButton


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	disabled = true
	visible = false


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func _on_clock_animation_finished() -> void:
	disabled = false
	visible = true


func _on_pressed() -> void:
	# Online: the server goes back to the lobby (no effect in demo mode)
	if Network.is_connected_to_server():
		Network.send_message("reset_game")
	get_tree().reload_current_scene()
