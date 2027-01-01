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


@onready var _views: Control = $Views
@onready var _divider: Control = $Divider
@onready var _red_panel: Control = $RedPanel
@onready var _blue_panel: Control = $BluePanel
@onready var _replay_view: Control = $ReplayView
@onready var _replay_badge: Label = $ReplayBadge
@onready var _replay: SpectatorReplay = $SpectatorReplay

var _server_phase: String = ""


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Network.message_received.connect(_on_network_message)
	_set_replay_visible(false)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type != "game_state":
		return
	var phase := str(data.get("phase", ""))
	if phase == _server_phase:
		return
	_server_phase = phase
	match phase:
		"lobby", "countdown", "finished":
			_replay.recording = false
			_replay.stop_replay()
			if phase == "lobby":
				_replay.clear_history()
			_set_replay_visible(false)
		"playing":
			_replay.stop_replay()
			_replay.recording = true
			_set_replay_visible(false)
		"goal_replay":
			_set_replay_visible(true)
			_replay.start_replay()
		"awaiting_launch":
			_replay.stop_replay()
			_set_replay_visible(false)


func _set_replay_visible(active: bool) -> void:
	_views.visible = not active
	_divider.visible = not active
	_red_panel.visible = not active
	_blue_panel.visible = not active
	_replay_view.visible = active
	_replay_badge.visible = active


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				get_tree().quit()
			KEY_F11:
				var fullscreen := get_window().mode == Window.MODE_FULLSCREEN or get_window().mode == Window.MODE_EXCLUSIVE_FULLSCREEN
				get_window().mode = Window.MODE_WINDOWED if fullscreen else Window.MODE_FULLSCREEN
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if fullscreen else Input.MOUSE_MODE_HIDDEN
