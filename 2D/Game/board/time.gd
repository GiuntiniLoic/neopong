extends Label

var currentValue = 180
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	add_theme_font_size_override("font_size", 120)
	self.modulate.a = 0.8
	text = str(currentValue)
	pass # Replace with function body.

func goDown() -> void:
	currentValue -= 1
	if(currentValue == 0):
		visible = false
		return
	text = str(currentValue)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
