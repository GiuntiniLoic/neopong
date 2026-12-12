extends Node2D
class_name BoardObstacles2D
## Obstacles on the table (issue #7, task 4.3). The server owns them (see Server/PROTOCOL.md):
## obstacle_placed creates an ObstacleBlock2D (obstacle_block_2d.tscn), obstacle_hit
## updates its hits left, obstacle_destroyed removes it. When the ball touches one,
## the table reports it with obstacle_hit (the table simulates the ball).
## In board.tscn ("Obstacles"). Nothing happens in demo mode (no server).

const OBSTACLE_SCENE: PackedScene = preload("res://2D/Game/obstacle/obstacle_block_2d.tscn")

var _obstacles: Dictionary = {}  # obstacle id (int) -> ObstacleBlock2D
var _board_rect: Rect2


func _ready() -> void:
	# Same board rect as table_sync.gd: the board's design size, not the screen size
	_board_rect = Rect2(Vector2.ZERO, Vector2(
		ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height")))
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	var id := int(data.get("id", -1))
	match type:
		"obstacle_placed":
			_place(id, data)
		"obstacle_hit":
			var obstacle: ObstacleBlock2D = _obstacles.get(id)
			if obstacle:
				obstacle.set_hp(int(data.get("hp", 0)))
		"obstacle_destroyed":
			var obstacle: ObstacleBlock2D = _obstacles.get(id)
			_obstacles.erase(id)
			if is_instance_valid(obstacle):
				obstacle.destroy(str(data.get("reason", "")))
		"hello_ack":
			# (Re)connected: the server sends the current obstacles right after, start clean
			for obstacle in _obstacles.values():
				if is_instance_valid(obstacle):
					obstacle.queue_free()
			_obstacles.clear()


func _place(id: int, data: Dictionary) -> void:
	if id < 0 or _obstacles.has(id):
		return
	var obstacle := OBSTACLE_SCENE.instantiate() as ObstacleBlock2D
	add_child(obstacle)
	obstacle.global_position = _board_rect.position \
		+ Vector2(float(data.get("x", 0.5)), float(data.get("y", 0.5))) * _board_rect.size
	obstacle.setup(data)
	obstacle.hit_by_ball.connect(_on_hit_by_ball)
	_obstacles[id] = obstacle


func _on_hit_by_ball(obstacle_id: int) -> void:
	if Network.is_connected_to_server():
		Network.send_message("obstacle_hit", {"id": obstacle_id})
