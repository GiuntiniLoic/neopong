extends TextureButton


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	disabled = true
	visible = false


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func _on_pressed() -> void:
	get_tree().change_scene_to_file.call_deferred("uid://c5lrq8r70leva")


func _on_result_red_show_end_game_buttons() -> void:
	disabled = false
	visible = true
