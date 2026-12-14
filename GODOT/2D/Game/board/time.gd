extends Label

@onready var timer_ticking: AudioStreamPlayer = $TimerTicking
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
		timer_ticking.stop()
		visible = false
		return
	#if(currentValue <= 10):
		#timer_ticking.pitch_scale = 1.10
	#if(currentValue <= 30):
		#if(!timer_ticking.playing):
			#timer_ticking.play()
			#timer_ticking.loop = true
	text = str(currentValue)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
