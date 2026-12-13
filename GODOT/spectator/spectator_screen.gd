extends Control
## Spectator screen (spectator_screen.tscn): what happens on the VR side, for a big screen.
## Exported as its own Windows app (export preset with the "spectator" feature, which
## makes this the main scene and turns OpenXR off, see project.godot).
##
## Two views side by side, red on the left and blue on the right like on the table,
## each with an isometric camera following its VR player (SpectatorCamera). The arena
## (test-VR.tscn in spectator mode) is loaded once, in RedView; BlueView shows the same
## 3D world (both SubViewports use the window's World3D) through its own camera.
## The server sees this app as a "spectator": it receives everything the headsets
## receive, but cannot change anything.
##
## Keys: Esc quits, F11 switches between fullscreen and window.


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				get_tree().quit()
			KEY_F11:
				var fullscreen := get_window().mode == Window.MODE_FULLSCREEN or get_window().mode == Window.MODE_EXCLUSIVE_FULLSCREEN
				get_window().mode = Window.MODE_WINDOWED if fullscreen else Window.MODE_FULLSCREEN
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if fullscreen else Input.MOUSE_MODE_HIDDEN
