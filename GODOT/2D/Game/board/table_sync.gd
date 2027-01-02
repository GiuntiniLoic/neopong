extends Node2D
class_name TableSync
## Table <-> server synchronization (see Server/PROTOCOL.md).
## Created by board.gd when the game runs online (not in demo mode).
##
## Sends:    ball_state, bouncer_state, power_gauge, power_activate
## Receives: xp_gain (XP orbs, added to the XP bars), item_removed (log only).
## The VR players are shown by PlayerTracker (2D/Game/player_tracker/), the obstacles
## by 2D/Game/obstacle/.
##
## Positions are exchanged in normalized board coordinates: (0,0) = top-left
## of the board, (1,1) = bottom-right, whatever the screen resolution.

## Updates per second for the continuous data (ball, bouncers)
const SEND_RATE := 20.0
## Updates per second for the power gauges
const GAUGE_RATE := 4.0


var board_rect := Rect2()
var ball: Ball
## team -> RebondisseurZone / ProgressBar
var bouncers := {}
var gauges := {}
var paused := false

var _send_timer := 0.0
var _gauge_timer := 0.0
var _ball_was_moving := false
var _bouncer_was_active := {"blue": false, "red": false}
var _last_gauge := {"blue": -1.0, "red": -1.0}
var _next_projectile_id := 1
var _active_projectiles := {}  # id (int) -> true

# What the headsets sent, drawn on top of the board


func _ready() -> void:
	z_index = 100  # drawn above the board
	Network.message_received.connect(_on_network_message)


## Connects a power button so its activation is sent to the server.
## Buttons with a `power_activated` signal (slingshot) report successful activations only,
## whether they come from the table or from a headset. The others use `pressed`.
func watch_power_button(button: BaseButton, team: String, power: String) -> void:
	var signal_name := "power_activated" if button.has_signal("power_activated") else "pressed"
	button.connect(signal_name, func():
		_send("power_activate", {"team": team, "power": power}))

func _physics_process(delta: float) -> void:
	if paused or not Network.is_connected_to_server():
		return

	_send_timer -= delta
	if _send_timer <= 0.0:
		_send_timer = 1.0 / SEND_RATE
		_send_ball()
		_send_projectiles()
		for team in bouncers:
			_send_bouncer(team)

	_gauge_timer -= delta
	if _gauge_timer <= 0.0:
		_gauge_timer = 1.0 / GAUGE_RATE
		for team in gauges:
			_send_gauge(team)


func _send_ball() -> void:
	if ball == null:
		return
	var moving := ball.launched
	# Continuous updates while the ball moves, plus one when it stops
	if not moving and not _ball_was_moving:
		return
	_ball_was_moving = moving
	var pos := to_board(ball.global_position)
	var vel : Vector2 = ball.velocity / board_rect.size if moving else Vector2.ZERO
	_send("ball_state", {"x": pos.x, "y": pos.y, "vx": vel.x, "vy": vel.y})


## Immediately sends the ball's current position (e.g. after resetting to center).
func send_ball_state_now() -> void:
	if ball == null or board_rect.size == Vector2.ZERO:
		return
	var moving := ball.launched
	_ball_was_moving = moving
	var pos := to_board(ball.global_position)
	var vel: Vector2 = ball.velocity / board_rect.size if moving else Vector2.ZERO
	_send("ball_state", {"x": pos.x, "y": pos.y, "vx": vel.x, "vy": vel.y})


## Syncs active slingshot projectiles and notifies VR when any are destroyed.
func _send_projectiles() -> void:
	if board_rect.size == Vector2.ZERO:
		return
	var seen := {}
	for node in get_tree().get_nodes_in_group("projectile"):
		var proj := node as SlingshotProjectile
		if proj == null or proj.is_queued_for_deletion():
			continue
		if proj.projectile_id == -1:
			proj.projectile_id = _next_projectile_id
			_next_projectile_id += 1
		seen[proj.projectile_id] = true
		_active_projectiles[proj.projectile_id] = true

		var pos := to_board(proj.global_position)
		var vel := proj.velocity / board_rect.size
		_send("projectile_state", {
			"id": proj.projectile_id,
			"x": pos.x,
			"y": pos.y,
			"vx": vel.x,
			"vy": vel.y,
		})

	# Notify VR for any projectile that left the scene since the last tick
	for id in _active_projectiles.keys():
		if not seen.has(id):
			_active_projectiles.erase(id)
			_send("projectile_removed", {"id": id})


func _send_bouncer(team: String) -> void:
	var zone: RebondisseurZone = bouncers[team]
	var active := zone._line_active()
	# The line just broke: the table shows it in red for a short time, the headsets do the same
	var broken := zone.line_broken and zone._broken_timer > 0.0
	var shown := active or broken
	if not shown and not _bouncer_was_active[team]:
		return
	_bouncer_was_active[team] = shown

	var data := {"team": team, "active": active, "broken": broken}
	if shown:
		# A broken line keeps the position it had when it broke
		var finger_a: Vector2 = zone.get_position_from_touch_number(1) if active else zone._broken_p1
		var finger_b: Vector2 = zone.get_position_from_touch_number(2) if active else zone._broken_p2
		var p1 := to_board(finger_a)
		var p2 := to_board(finger_b)
		data["p1"] = [p1.x, p1.y]
		data["p2"] = [p2.x, p2.y]
	_send("bouncer_state", data)


func _send_gauge(team: String) -> void:
	var bar: ProgressBar = gauges[team]
	var value := snappedf(bar.value / bar.max_value, 0.01)
	if is_equal_approx(value, _last_gauge[team]):
		return
	_last_gauge[team] = value
	_send("power_gauge", {"team": team, "value": value})


## A power of `team` was activated on the table (e.g. the slingshot, from the X button
## of its VR player, see board.gd): tells the headsets (power_activate).
func send_power_activate(team: String, power: String) -> void:
	_send("power_activate", {"team": team, "power": power})


func _send(type: String, data: Dictionary) -> void:
	if Network.is_connected_to_server():
		Network.send_message(type, data)


# --- Coordinates ------------------------------------------------------------

func to_board(global_pos: Vector2) -> Vector2:
	return ((global_pos - board_rect.position) / board_rect.size).snappedf(0.001)


func from_board(x: float, y: float) -> Vector2:
	return board_rect.position + Vector2(x, y) * board_rect.size


# --- Data coming from the headsets -------------------------------------------

func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"demo_set_xp":
			# Guided demo: the step needs the bar at half (slingshot) or full (boost)
			var demo_bar = gauges.get(data.get("team", ""))
			if demo_bar and demo_bar.has_method("set_xp_level"):
				demo_bar.set_xp_level(float(data.get("value", 0.0)))
			return
		"xp_gain":
			# A VR player picked up an XP orb: XP for its team's bar
			var bar = gauges.get(data.get("team", ""))
			if bar and bar.has_method("add_xp"):
				bar.add_xp(float(data.get("amount", 0.0)))
			return
		"item_removed":
			if data.has("team"):
				print("[Table] %s player collected a %s" % [data.team, data.get("kind", "item")])
