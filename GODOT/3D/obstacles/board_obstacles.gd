extends Node3D
class_name BoardObstacles
## Shows the obstacles placed on the board (issue #7, task 4.3), in the VR arena.
## The server owns them (see Server/PROTOCOL.md): obstacle_placed creates an
## ObstacleBlock (obstacle_block.tscn), obstacle_hit updates its hits left,
## obstacle_destroyed removes it.

@export var mapping: BoardMapping

const OBSTACLE_SCENE: PackedScene = preload("res://3D/obstacles/obstacle_block.tscn")

var _obstacles: Dictionary = {}  # obstacle id (int) -> ObstacleBlock


func _ready() -> void:
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	var id := int(data.get("id", -1))
	match type:
		"obstacle_placed":
			_place(id, data)
		"obstacle_hit":
			var obstacle: ObstacleBlock = _obstacles.get(id)
			if obstacle:
				obstacle.set_hp(int(data.get("hp", 0)))
		"obstacle_destroyed":
			var obstacle: ObstacleBlock = _obstacles.get(id)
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
	if id < 0 or _obstacles.has(id) or mapping == null:
		return
	var obstacle := OBSTACLE_SCENE.instantiate() as ObstacleBlock
	add_child(obstacle)
	obstacle.global_position = mapping.board_to_world(float(data.get("x", 0.5)), float(data.get("y", 0.5)))
	obstacle.setup(data)
	_obstacles[id] = obstacle
