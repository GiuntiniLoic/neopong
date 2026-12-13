extends Panel
class_name SpectatorInventorySlot
## One inventory slot on the spectator screen (spectator_inventory_slot.tscn):
## an empty frame, or a frame lit up with the obstacle's icon.

@export var empty_color: Color = Color(1, 1, 1, 0.08)
@export var filled_color: Color = Color(1.0, 0.75, 0.2, 0.3)

## Kind of obstacle in the slot, "" when empty
var kind: String = ""

@onready var _icon: Control = $Icon

var _style: StyleBoxFlat


func _ready() -> void:
	# Own copy of the style: each slot changes its color on its own
	_style = get_theme_stylebox("panel").duplicate()
	add_theme_stylebox_override("panel", _style)
	_style.bg_color = empty_color
	_icon.visible = false
	_icon.pivot_offset = _icon.size / 2.0


func set_content(new_kind: String) -> void:
	if new_kind == kind:
		return
	kind = new_kind
	_style.bg_color = filled_color if kind != "" else empty_color
	var tween := create_tween()
	if kind != "":
		_icon.visible = true
		_icon.scale = Vector2.ONE * 0.01
		tween.tween_property(_icon, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		tween.tween_property(_icon, "scale", Vector2.ONE * 0.01, 0.2)
		tween.tween_callback(_icon.hide)
