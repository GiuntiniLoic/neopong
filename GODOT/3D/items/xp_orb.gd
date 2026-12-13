extends Node3D
class_name XpOrb
## XP orb (scene: xp_orb.tscn). A VR player picks it up by walking into it, which adds
## 10% to its team's XP bar on the table (the server decides, see Server/PROTOCOL.md).
## The look is in the scene (Floater/Core and its Halo); this script only animates it:
## floating, pulsing halo, popping in, rising and fading when picked up, and shaking when
## refused (the player's XP bar is already full: the orb stays for the other player).
## Same interface as ItemBox, so BoardItems handles both the same way.

## Group of the local player's body (PuppetPlayer in vr_player_instance.tscn)
const LOCAL_PLAYER_GROUP := "local_vr_player"

@export var bob_amplitude: float = 0.12
@export var bob_speed: float = 2.5
## Halo "breathing", in pulses per second
@export var pulse_speed: float = 1.5
@export var pop_in_duration: float = 0.4

## Id given by the server (item_spawned), set by BoardItems
var item_id: int = -1

@onready var _floater: Node3D = $Floater
@onready var _halo: MeshInstance3D = $Floater/Halo
@onready var _pickup_area: Area3D = $PickupArea

var _hover_height: float
var _time: float = randf() * TAU  # so the orbs don't float in sync
var _removing := false


func _ready() -> void:
	_hover_height = _floater.position.y
	scale = Vector3.ONE * 0.01
	create_tween().tween_property(self, "scale", Vector3.ONE, pop_in_duration) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_time += delta
	if not _removing:
		_floater.position.y = _hover_height + sin(_time * bob_speed) * bob_amplitude
	_halo.scale = Vector3.ONE * (1.0 + 0.15 * sin(_time * TAU * pulse_speed))


## True while the local VR player's body is inside the pickup zone.
func is_touched_by_local_player() -> bool:
	if _removing or not _pickup_area.monitoring:
		return false
	for body in _pickup_area.get_overlapping_bodies():
		if body.is_in_group(LOCAL_PLAYER_GROUP):
			return true
	return false


## The server refused it (XP bar already full): a little shake, the orb stays.
func show_refused() -> void:
	var tween := create_tween()
	for offset in [0.12, -0.12, 0.08, 0.0]:
		tween.tween_property(_floater, "position:x", offset, 0.05)


## Picked up (or cleared by the server): rises, shrinks and disappears.
func remove_with_animation() -> void:
	if _removing:
		return
	_removing = true
	_pickup_area.set_deferred("monitoring", false)
	var tween := create_tween().set_parallel()
	tween.tween_property(_floater, "position:y", _floater.position.y + 1.5, 0.35).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", Vector3.ONE * 0.01, 0.35).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(queue_free)
