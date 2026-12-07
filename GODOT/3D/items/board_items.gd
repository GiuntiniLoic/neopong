extends Node3D
class_name BoardItems
## Shows the items the server spawns on the board (item_spawned / item_removed,
## see Server/PROTOCOL.md). The server chooses when and where (issue #7, task 4.1);
## this node only places them on the floor with the BoardMapping.
## Only the item boxes ("obstacle_box") are shown for now.

@export var mapping: BoardMapping

const ITEM_BOX_SCENE: PackedScene = preload("res://3D/items/item_box.tscn")

var _items: Dictionary = {}  # item id (int) -> Node3D


func _ready() -> void:
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"item_spawned":
			_spawn(data)
		"item_removed":
			_remove(int(data.get("id", -1)))
		"hello_ack":
			# (Re)connected: the server sends the current items right after, start clean
			_clear()


func _spawn(data: Dictionary) -> void:
	var id := int(data.get("id", -1))
	if id < 0 or _items.has(id) or mapping == null:
		return

	var item: Node3D
	match str(data.get("kind", "")):
		"obstacle_box":
			var box := ITEM_BOX_SCENE.instantiate() as ItemBox
			box.item_id = id
			item = box
		_:
			return  # other kinds (exp orbs...) are not shown yet

	add_child(item)
	item.global_position = mapping.board_to_world(float(data.get("x", 0.5)), float(data.get("y", 0.5)))
	_items[id] = item


func _remove(id: int) -> void:
	var item: Node3D = _items.get(id)
	if item == null:
		return
	_items.erase(id)
	if is_instance_valid(item):
		if item.has_method("remove_with_animation"):
			item.remove_with_animation()
		else:
			item.queue_free()


func _clear() -> void:
	for id in _items.keys():
		_remove(id)
