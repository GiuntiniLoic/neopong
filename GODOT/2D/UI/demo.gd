extends TextureButton


func _on_pressed() -> void:
	_start_demo.call_deferred()


func _start_demo() -> void:
	var board_scene: PackedScene = load("uid://o3merluvrn1h")
	var board = board_scene.instantiate()

	# Guided demo with the VR players, run by the server (Server/demo.js).
	# Must be set before the node enters the tree (read in _ready()).
	board.test_mode = false
	board.demo_mode = true

	var tree := get_tree()
	var old_scene := tree.current_scene

	# Replace the current scene (title screen) with the board
	tree.root.add_child(board)
	tree.current_scene = board
	old_scene.queue_free()
