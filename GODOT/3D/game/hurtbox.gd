extends Area3D
class_name Hurtbox

signal hit(direction:Vector3, power:float, hitbox_pos:Vector3)

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	area_entered.connect(_on_area_entered)


func _on_area_entered(area: Area3D) -> void:
	if area is Hitbox:
		# Ignore hitboxes emitted by this Hurtbox's own player
		if area.source != null and area.source == get_parent():
			return
		hit.emit(area.direction, area.power, area.global_position)
		print("test")
