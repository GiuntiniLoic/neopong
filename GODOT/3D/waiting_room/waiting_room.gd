extends Node3D
## Waiting room shown while connecting to the server so the player isn't left in a black void.
## Once registered with the server (hello_ack), transitions to the main VR arena.

const ARENA_SCENE_PATH := "res://3D/test-VR.tscn"

@onready var status_label: Label3D = $Label3D

var _transitioning: bool = false


func _ready() -> void:
	Network.message_received.connect(_on_network_message)
	Network.connected_to_server.connect(_update_status)
	Network.disconnected_from_server.connect(_update_status)
	Network.status_changed.connect(_update_status)
	_update_status()

	# This headset is a VR player (the default role is "table")
	if Network.role != "vr":
		Network.register("vr")

	if Network.registered:
		_enter_arena()


func _on_network_message(type: String, data: Dictionary) -> void:
	if type == "hello_ack":
		_update_status()
		_enter_arena()
	elif type == "error":
		if status_label:
			status_label.text = "SALLE D'ATTENTE\n%s" % str(data.get("message", "Erreur de connexion"))


func _update_status() -> void:
	if status_label == null:
		return
	if Network.registered:
		status_label.text = "CONNECTÉ (%s)\nEntrée dans l'arène..." % ("BLEU" if Network.team == "blue" else "ROUGE")
	elif Network.is_connected_to_server():
		status_label.text = "SALLE D'ATTENTE\nEnregistrement..."
	else:
		status_label.text = "SALLE D'ATTENTE\n%s" % Network.get_status_text()


func _enter_arena() -> void:
	if _transitioning:
		return
	_transitioning = true
	get_tree().change_scene_to_file.call_deferred(ARENA_SCENE_PATH)
