extends Node
class_name BoardMapping
## Converts between the board coordinates used on the network and the 3D world.
##
## Network coordinates (see Server/PROTOCOL.md): x and y from 0 to 1,
## (0,0) = top-left of the table screen, (1,1) = bottom-right.
## The 3D board is the `board_floor` node (the CSGBox3D with the board texture).
##
## If something shows up mirrored or rotated compared to the floor texture,
## fix it here with the flip options: every VR object using this node follows.
## Tip: type "ball 0 0" in the server console, the ball must appear on the
## floor where the TOP-LEFT corner of the table screen is.

## The board floor. Its center and size define the 3D board area.
@export var board_floor: Node3D
## True: the table's long side (x, left -> right) runs along the floor's length (Z axis).
@export var x_along_length: bool = true
## Mirrors the table's left/right on the floor.
@export var flip_x: bool = false
## Mirrors the table's top/bottom on the floor.
@export var flip_y: bool = false


## Board position (0..1) -> 3D world position, `height` meters above the floor.
func board_to_world(x: float, y: float, height: float = 0.0) -> Vector3:
	if board_floor == null:
		return Vector3(x, height, y)
	var size := _floor_size()
	var local := _board_to_local(x, y, size)
	local.y = size.y / 2.0 + height  # top of the floor
	return board_floor.global_transform * local


## Board velocity (units per second) -> 3D world velocity (meters per second).
func board_velocity_to_world(vx: float, vy: float) -> Vector3:
	if board_floor == null:
		return Vector3(vx, 0, vy)
	var size := _floor_size()
	var delta := _board_to_local(vx + 0.5, vy + 0.5, size) - _board_to_local(0.5, 0.5, size)
	return board_floor.global_transform.basis * delta


## 3D world position -> board position (0..1), for what the VR side sends.
func world_to_board(world_pos: Vector3) -> Vector2:
	if board_floor == null:
		return Vector2(world_pos.x, world_pos.z)
	var size := _floor_size()
	var local := board_floor.global_transform.affine_inverse() * world_pos
	var u: float
	var v: float
	if x_along_length:
		u = local.z / size.z + 0.5
		v = local.x / size.x + 0.5
	else:
		u = local.x / size.x + 0.5
		v = local.z / size.z + 0.5
	if flip_x:
		u = 1.0 - u
	if flip_y:
		v = 1.0 - v
	return Vector2(u, v)


func _board_to_local(x: float, y: float, size: Vector3) -> Vector3:
	var u := 1.0 - x if flip_x else x
	var v := 1.0 - y if flip_y else y
	if x_along_length:
		return Vector3((v - 0.5) * size.x, 0.0, (u - 0.5) * size.z)
	return Vector3((u - 0.5) * size.x, 0.0, (v - 0.5) * size.z)


func _floor_size() -> Vector3:
	var size = board_floor.get("size")
	return size if size is Vector3 else Vector3(72, 0, 128)
