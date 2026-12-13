extends Node3D
class_name InventoryHud
## Inventory of the local VR player (issue #7, task 4.2), shown in the top-left corner
## of the view (scene: inventory_hud.tscn, placed under the XRCamera3D of
## vr_player_instance.tscn, tilted to face the eyes). Each slot (InventorySlot) holds one obstacle.
##
## The server owns the inventory: this only displays the "inventory" messages of
## this headset's team, and flashes the slots when a box is refused because the
## inventory is full (item_collect_refused).

var _slots: Array[InventorySlot] = []


func _ready() -> void:
	for child in $Slots.get_children():
		if child is InventorySlot:
			_slots.append(child)

	Network.message_received.connect(_on_network_message)
	# The inventories may have been sent before this display existed (waiting room)
	if Network.is_connected_to_server():
		Network.send_message("inventory_request")


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"inventory":
			if data.get("team") == Network.team:
				_show(data.get("slots", []))
		"item_collect_refused":
			if data.get("reason") == "inventory_full":
				for slot in _slots:
					slot.flash_refused()


func _show(slots: Array) -> void:
	for i in _slots.size():
		var content = slots[i] if i < slots.size() else null
		_slots[i].set_content(str(content.get("kind", "obstacle")) if content is Dictionary else "")
