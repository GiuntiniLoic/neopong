extends Hitbox

@export var speed := 10.0
func _ready() -> void:
	direction = -global_transform.basis.z.normalized()

func _physics_process(delta: float) -> void:
	# Follow current rotation/path every physics step (works even if a parent, animation, or path rotates it)
	direction = -global_transform.basis.z.normalized()
	global_position += direction * speed * delta
