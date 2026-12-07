extends Node3D
class_name BoardItems
## Shows the items the server spawns on the board (item_spawned / item_removed,
## see Server/PROTOCOL.md). The server chooses when and where (issue #7, task 4.1);
## this node only places them on the floor with the BoardMapping.
## Only the item boxes ("obstacle_box") are shown for now.
##
## Picking up (task 4.2): when the local player walks into a box, this asks the
## server (item_collected). The server decides: it removes the box and fills a slot
## of the inventory, or refuses it if the inventory is full (item_collect_refused).

@export var mapping: BoardMapping

const ITEM_BOX_SCENE: PackedScene = preload("res://3D/items/item_box.tscn")
## Seconds before asking again for a box the server refused (inventory full)
const RETRY_AFTER_REFUSAL := 1.0
## Seconds before asking again if the server did not answer at all
const RETRY_WITHOUT_ANSWER := 2.0

var _items: Dictionary = {}  # item id (int) -> Node3D
var _no_request_until: Dictionary = {}  # item id (int) -> time (s) before asking for it again


func _ready() -> void:
	Network.message_received.connect(_on_network_message)


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"item_spawned":
			_spawn(data)
		"item_removed":
			_remove(int(data.get("id", -1)))
		"item_collect_refused":
			_no_request_until[int(data.get("id", -1))] = _now() + RETRY_AFTER_REFUSAL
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


func _physics_process(_delta: float) -> void:
	if not Network.is_connected_to_server():
		return
	var now := _now()
	for id in _items:
		var box := _items[id] as ItemBox
		if box == null or now < _no_request_until.get(id, 0.0):
			continue
		if box.is_touched_by_local_player():
			_no_request_until[id] = now + RETRY_WITHOUT_ANSWER
			Network.send_message("item_collected", {"id": id})


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _remove(id: int) -> void:
	var item: Node3D = _items.get(id)
	if item == null:
		return
	_items.erase(id)
	_no_request_until.erase(id)
	if is_instance_valid(item):
		if item.has_method("remove_with_animation"):
			item.remove_with_animation()
		else:
			item.queue_free()


func _clear() -> void:
	for id in _items.keys():
		_remove(id)
