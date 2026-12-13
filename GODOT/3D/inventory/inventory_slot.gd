extends Node3D
class_name InventorySlot
## One slot of the inventory display (scene: inventory_slot.tscn).
## Empty: just the frame. Holding an obstacle: the frame lights up and the
## obstacle's icon (Icon) pops in and spins.

## Slot number shown in the corner
@export var number: int = 1
@export var empty_color: Color = Color(1, 1, 1, 0.15)
@export var filled_color: Color = Color(1.0, 0.75, 0.2, 0.35)
@export var refused_color: Color = Color(1.0, 0.2, 0.2, 0.7)
## Icon spin, in radians per second
@export var icon_spin_speed: float = 1.5

## Kind of obstacle in the slot, "" when empty
var kind: String = ""

@onready var _frame: MeshInstance3D = $Frame
@onready var _icon: MeshInstance3D = $Icon
@onready var _number_label: Label3D = $Number

var _frame_material: StandardMaterial3D


func _ready() -> void:
	# Own copy of the frame material: each slot changes its color on its own
	_frame_material = (_frame.mesh.surface_get_material(0) as StandardMaterial3D).duplicate()
	_frame.material_override = _frame_material
	_frame_material.albedo_color = empty_color
	_number_label.text = str(number)
	_icon.visible = false


func _process(delta: float) -> void:
	if _icon.visible:
		_icon.rotate_y(icon_spin_speed * delta)


## Shows the slot's content: an obstacle kind, or "" for an empty slot.
func set_content(new_kind: String) -> void:
	if new_kind == kind:
		return
	kind = new_kind
	_frame_material.albedo_color = _rest_color()

	var tween := create_tween()
	if kind != "":
		_icon.visible = true
		_icon.scale = Vector3.ONE * 0.01
		tween.tween_property(_icon, "scale", Vector3.ONE, 0.35) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		tween.tween_property(_icon, "scale", Vector3.ONE * 0.01, 0.2)
		tween.tween_callback(_icon.hide)


## Briefly turns the frame red (a box was refused because the inventory is full).
func flash_refused() -> void:
	var tween := create_tween()
	tween.tween_property(_frame_material, "albedo_color", refused_color, 0.08)
	tween.tween_property(_frame_material, "albedo_color", _rest_color(), 0.4)


func _rest_color() -> Color:
	return filled_color if kind != "" else empty_color
