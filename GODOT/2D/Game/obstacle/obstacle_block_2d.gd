extends StaticBody2D
class_name ObstacleBlock2D
## An obstacle placed by a VR player, on the table (issue #7, task 4.3).
## Scene: obstacle_block_2d.tscn. The ball (collision layer 1) bounces on it.
## HitArea, slightly larger than the block, detects each time the ball touches it:
## the table reports the hit to the server (hit_by_ball), which counts the hits and the
## time left and answers with obstacle_hit / obstacle_destroyed. Like in VR:
##   - brand new: pops in, both pips lit
##   - 1 hit left: darker, cracked, shakes when hit, one pip lit
##   - time left: seconds in the block and a bar under it, blinking at the end

## Emitted when the ball touches the block
signal hit_by_ball(obstacle_id: int)

@export var team_colors: Dictionary = {"blue": Color(0.25, 0.45, 1.0), "red": Color(1.0, 0.3, 0.3)}
@export var damaged_darkening: float = 0.45
@export var pip_on_color: Color = Color(1.0, 0.85, 0.2, 1.0)
@export var pip_off_color: Color = Color(1.0, 1.0, 1.0, 0.15)
@export var time_full_color: Color = Color(0.3, 1.0, 0.4)
@export var time_empty_color: Color = Color(1.0, 0.25, 0.2)
@export var blink_last_seconds: float = 3.0
## Group of the ball (balle.gd)
@export var ball_group: String = "balle"

var obstacle_id: int = -1
var team: String = ""
var hp: int = 2
var max_hp: int = 2
var lifetime: float = 15.0   ## seconds
var remaining: float = 15.0  ## seconds, counted down locally between server messages

@onready var _visual: Node2D = $Visual
@onready var _body: ColorRect = $Visual/Body
@onready var _cracks: Line2D = $Visual/Cracks
@onready var _pip1: ColorRect = $Visual/Pip1
@onready var _pip2: ColorRect = $Visual/Pip2
@onready var _time_label: Label = $Visual/TimeLabel
@onready var _time_fill: ColorRect = $Visual/TimeBarFill
@onready var _hit_area: Area2D = $HitArea
@onready var _place_sound: AudioStreamPlayer = $PlaceSound

var _bar_width: float
var _destroying := false


func _ready() -> void:
	_bar_width = _time_fill.size.x
	_hit_area.body_entered.connect(_on_hit_area_body_entered)


## Applies an obstacle_placed message (call after adding the node to the scene).
func setup(data: Dictionary) -> void:
	obstacle_id = int(data.get("id", -1))
	team = str(data.get("team", ""))
	max_hp = int(data.get("max_hp", 2))
	hp = int(data.get("hp", max_hp))
	lifetime = float(data.get("lifetime_ms", 15000)) / 1000.0
	remaining = float(data.get("remaining_ms", lifetime * 1000.0)) / 1000.0
	_update_state()

	# Only a block that was just placed makes a sound (not the ones sent again
	# to a table that reconnects)
	if remaining > lifetime - 0.5:
		_place_sound.play()

	# Brand new: pops in
	_visual.scale = Vector2.ONE * 0.05
	create_tween().tween_property(_visual, "scale", Vector2.ONE, 0.4) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Applies an obstacle_hit message: `new_hp` hits left.
func set_hp(new_hp: int) -> void:
	if _destroying or new_hp == hp:
		return
	var was_hit := new_hp < hp
	hp = new_hp
	_update_state()
	if was_hit:
		_shake()


## Applies an obstacle_destroyed message. reason: "hits", "expired" or "cleared".
func destroy(reason: String) -> void:
	if _destroying:
		return
	_destroying = true
	# The ball must not bounce on a block that is disappearing
	$CollisionShape2D.set_deferred("disabled", true)
	_hit_area.set_deferred("monitoring", false)
	var tween := create_tween()
	if reason == "hits":
		tween.tween_property(_visual, "scale", Vector2.ONE * 1.2, 0.08)
		tween.tween_property(_visual, "scale", Vector2.ONE * 0.01, 0.18)
	else:
		tween.tween_property(_visual, "modulate:a", 0.0, 0.4)
	tween.tween_callback(queue_free)


func _process(delta: float) -> void:
	if _destroying:
		return
	remaining = maxf(remaining - delta, 0.0)
	var fraction := remaining / lifetime if lifetime > 0.0 else 0.0

	_time_label.text = str(ceili(remaining))
	_time_fill.size.x = _bar_width * fraction
	_time_fill.color = time_empty_color.lerp(time_full_color, fraction)

	# Last seconds: blinks faster and faster
	if remaining < blink_last_seconds:
		var speed := lerpf(12.0, 4.0, remaining / blink_last_seconds)
		_visual.visible = fmod(remaining * speed, 1.0) > 0.3
	else:
		_visual.visible = true


func _on_hit_area_body_entered(body: Node2D) -> void:
	if not _destroying and body.is_in_group(ball_group):
		hit_by_ball.emit(obstacle_id)


func _update_state() -> void:
	var color: Color = team_colors.get(team, Color.GRAY)
	var damaged := hp < max_hp
	_body.color = color.darkened(damaged_darkening) if damaged else color
	_cracks.visible = damaged
	_pip1.color = pip_on_color if hp >= 1 else pip_off_color
	_pip2.color = pip_on_color if hp >= 2 else pip_off_color


func _shake() -> void:
	var tween := create_tween()
	for offset in [Vector2(4, 0), Vector2(-4, 2), Vector2(2, -2), Vector2.ZERO]:
		tween.tween_property(_visual, "position", offset, 0.04)
