@abstract class_name PlayerInput
extends Node

var move_direction:Vector2 = Vector2.ZERO
var player_rotation:float = 0.0
var left_hand_position:Vector3 = Vector3.ZERO
var right_hand_position:Vector3 = Vector3.ZERO
var left_hand_rotation:Quaternion = Quaternion.IDENTITY
var right_hand_rotation:Quaternion = Quaternion.IDENTITY

var left_hand_detected:bool = false
var right_hand_detected:bool = false

var inputs_disabled:bool = false
