extends Node2D
class_name TableSync
## Table <-> server synchronization (see Server/PROTOCOL.md).
## Created by board.gd when the game runs online (not in demo mode).
##
## Sends:    ball_state, bouncer_state, power_gauge, power_activate
## Receives: player_state, obstacle_*, item_removed (drawn as a simple overlay)
##
## Positions are exchanged in normalized board coordinates: (0,0) = top-left
## of the board, (1,1) = bottom-right, whatever the screen resolution.

## Updates per second for the continuous data (ball, bouncers)
const SEND_RATE := 20.0
## Updates per second for the power gauges
const GAUGE_RATE := 4.0

const TEAM_COLORS := {"blue": Color(0.3, 0.5, 1.0), "red": Color(1.0, 0.3, 0.3)}

var board_rect := Rect2()
var ball: Ball
## team -> RebondisseurZone / ProgressBar
var bouncers := {}
var gauges := {}

var _send_timer := 0.0
var _gauge_timer := 0.0
var _ball_was_moving := false
var _bouncer_was_active := {"blue": false, "red": false}
var _last_gauge := {"blue": -1.0, "red": -1.0}
var _next_projectile_id := 1
var _active_projectiles := {}  # id (int) -> true

# What the headsets sent, drawn on top of the board
var _vr_players := {}   # team -> { position: Vector2, rot: float }
var _obstacles := {}    # id -> { position: Vector2, rot: float }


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
	if not Network.is_connected_to_server():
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
		"player_state":
			_vr_players[data.get("team", "")] = {
				"position": from_board(data.get("x", 0.0), data.get("y", 0.0)),
				"rot": float(data.get("rot", 0.0)),
			}
		"client_left":
			if data.get("role") == "vr":
				_vr_players.erase(data.get("team", ""))
		"obstacle_placed", "obstacle_moved":
			var previous: Dictionary = _obstacles.get(data.get("id"), {})
			_obstacles[data.get("id")] = {
				"position": from_board(data.get("x", 0.0), data.get("y", 0.0)) if data.has("x") else previous.get("position", Vector2.ZERO),
				"rot": float(data.get("rot", previous.get("rot", 0.0))),
			}
		"obstacle_destroyed":
			_obstacles.erase(data.get("id"))
		"item_removed":
			if data.has("team"):
				print("[Table] %s player collected a %s" % [data.team, data.get("kind", "item")])
		_:
			return
	queue_redraw()


## Placeholder visuals until real sprites exist: obstacles as grey squares,
## VR players as team-colored circles with a line showing where they look.
func _draw() -> void:
	for obstacle in _obstacles.values():
		draw_set_transform(obstacle.position, obstacle.rot)
		draw_rect(Rect2(-15, -15, 30, 30), Color(0.6, 0.6, 0.6, 0.9))
	draw_set_transform(Vector2.ZERO)
	for team in _vr_players:
		var player: Dictionary = _vr_players[team]
		var color: Color = TEAM_COLORS.get(team, Color.WHITE)
		draw_circle(player.position, 18, color)
		draw_line(player.position, player.position + Vector2.UP.rotated(player.rot) * 30, Color.WHITE, 4)
