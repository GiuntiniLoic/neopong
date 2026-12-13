extends Node3D
class_name BoardItems
## Shows the items the server spawns on the board (item_spawned / item_removed,
## see Server/PROTOCOL.md). The server chooses when and where (issue #7, task 4.1);
## this node only places them on the floor with the BoardMapping. Two kinds:
##   - "obstacle_box": item box (item_box.tscn), gives an obstacle for the inventory
##   - "exp_orb": XP orb (xp_orb.tscn), adds 10% to the team's XP bar on the table
##
## Picking up: when the local player walks into an item, this asks the server
## (item_collected). The server decides: it removes the item (and fills a slot of the
## inventory / the XP bar), or refuses it (item_collect_refused): inventory full for a
## box, XP bar already full for an orb. A refused item stays on the board.
##
## Sounds: OrbPickupSound / BoxPickupSound (children in test-VR.tscn) play when the
## server confirms that THIS headset picked up the item (item_removed with our team).

@export var mapping: BoardMapping

const ITEM_BOX_SCENE: PackedScene = preload("res://3D/items/item_box.tscn")
const XP_ORB_SCENE: PackedScene = preload("res://3D/items/xp_orb.tscn")
## Seconds before asking again for an item the server refused (inventory / XP bar full)
const RETRY_AFTER_REFUSAL := 1.0
## Seconds before asking again if the server did not answer at all
const RETRY_WITHOUT_ANSWER := 2.0

@onready var _orb_sound: AudioStreamPlayer = get_node_or_null("OrbPickupSound")
@onready var _box_sound: AudioStreamPlayer = get_node_or_null("BoxPickupSound")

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
			if Network.role == "vr" and data.get("team") == Network.team:
				_play_pickup_sound(str(data.get("kind", "")))
		"item_collect_refused":
			var refused_id := int(data.get("id", -1))
			_no_request_until[refused_id] = _now() + RETRY_AFTER_REFUSAL
			var refused_item: Node3D = _items.get(refused_id)
			if refused_item and refused_item.has_method("show_refused"):
				refused_item.call("show_refused")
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
			item = ITEM_BOX_SCENE.instantiate()
		"exp_orb":
			item = XP_ORB_SCENE.instantiate()
		_:
			return  # unknown kind
	item.set("item_id", id)

	add_child(item)
	item.global_position = mapping.board_to_world(float(data.get("x", 0.5)), float(data.get("y", 0.5)))
	_items[id] = item


func _play_pickup_sound(kind: String) -> void:
	var sound: AudioStreamPlayer = _orb_sound if kind == "exp_orb" else _box_sound if kind == "obstacle_box" else null
	if sound:
		sound.play()


func _physics_process(_delta: float) -> void:
	if not Network.is_connected_to_server():
		return
	var now := _now()
	for id in _items:
		var item: Node3D = _items[id]
		if not is_instance_valid(item) or now < _no_request_until.get(id, 0.0):
			continue
		if item.has_method("is_touched_by_local_player") and item.call("is_touched_by_local_player"):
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
