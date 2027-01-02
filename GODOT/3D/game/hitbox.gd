extends Area3D
class_name Hitbox

@export var direction:Vector3 = Vector3.ZERO
@export var power:float = 1.0
## Optional owner node ignored by Hurtbox so a player cannot hit themselves.
var source: Node = null
