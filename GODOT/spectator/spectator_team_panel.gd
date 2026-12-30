extends Control
class_name SpectatorTeamPanel
## Overlay of one half of the spectator screen (spectator_team_panel.tscn):
## the team's name, its VR player's inventory and the team's XP bar, and
## "Waiting for the ... player" while that player is not connected.

@export_enum("blue", "red") var team: String = "blue"
@export var team_colors: Dictionary = {"blue": Color(0.35, 0.55, 1.0), "red": Color(1.0, 0.35, 0.35)}

@onready var _team_label: Label = $TeamLabel
@onready var _waiting: Control = $Waiting
@onready var _waiting_label: Label = $Waiting/Label
@onready var _slots: Array[Node] = $Inventory/Content/Slots.get_children()
@onready var _xp_bar: SpectatorXpBar = $Inventory/Content/XpBar


func _ready() -> void:
	var color: Color = team_colors.get(team, Color.WHITE)
	var team_name := "BLEU" if team == "blue" else "ROUGE"
	_team_label.text = team_name
	_team_label.add_theme_color_override("font_color", color)
	_waiting_label.text = "En attente du joueur %s..." % team_name
	_xp_bar.team = team
	if team == "blue":
		# Blue is the right half: name in the top-right corner, away from the scoreboard
		_team_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
		_team_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	Network.message_received.connect(_on_network_message)
	if Network.is_connected_to_server():
		Network.send_message("inventory_request")


func _process(_delta: float) -> void:
	_waiting.visible = not Network.vr_players.values().has(team)


func _on_network_message(type: String, data: Dictionary) -> void:
	if type == "inventory" and data.get("team") == team:
		var slots: Array = data.get("slots", [])
		for i in _slots.size():
			var content = slots[i] if i < slots.size() else null
			_slots[i].set_content(str(content.get("kind", "obstacle")) if content is Dictionary else "")
