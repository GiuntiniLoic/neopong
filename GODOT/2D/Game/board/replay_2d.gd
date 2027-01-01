extends Node2D
class_name Replay2D
## Records the last 5 seconds of 2D board action and replays them at 0.75x speed
## when a goal is scored in an online match.

const WINDOW_S := 5.0
const PLAYBACK_SPEED := 0.75
const RECORD_INTERVAL := 1.0 / 30.0

var ball: Ball
var bouncers := {}       # team -> RebondisseurZone
var players := {}        # team -> PlayerTracker

var recording := false
var replaying := false

var _record_timer := 0.0
var _elapsed := 0.0
var _buffer: Array[Dictionary] = []
var _replay_frames: Array[Dictionary] = []
var _replay_t := 0.0
var _current_frame: Dictionary = {}


func _ready() -> void:
	z_index = 120


func clear_history() -> void:
	_buffer.clear()
	_replay_frames.clear()
	_current_frame = {}
	queue_redraw()


func start_replay() -> void:
	if _buffer.is_empty():
		return
	var latest_t: float = _buffer[-1]["t"]
	var cutoff := latest_t - WINDOW_S
	_replay_frames.clear()
	for frame in _buffer:
		if float(frame["t"]) >= cutoff:
			_replay_frames.append(frame)
	if _replay_frames.is_empty():
		_replay_frames.append(_buffer[-1])
	_replay_t = float(_replay_frames[0]["t"])
	replaying = true
	recording = false
	_apply_frame(_replay_frames[0])


func stop_replay() -> void:
	replaying = false
	_replay_frames.clear()
	_current_frame = {}
	queue_redraw()


func _process(delta: float) -> void:
	if replaying:
		_step_replay(delta)
	elif recording:
		_elapsed += delta
		_record_timer -= delta
		if _record_timer <= 0.0:
			_record_timer = RECORD_INTERVAL
			_record_frame()


func _record_frame() -> void:
	var frame := {
		"t": _elapsed,
		"ball_pos": ball.global_position if ball else Vector2.ZERO,
		"ball_vis": ball.visible if ball else false,
		"players": {},
		"bouncers": {},
		"projectiles": [],
	}
	for team in players:
		var tracker: PlayerTracker = players[team]
		if tracker:
			frame["players"][team] = {
				"pos": tracker.position,
				"rot": tracker.rotation,
				"vis": tracker.visible,
			}
	for team in bouncers:
		var zone: RebondisseurZone = bouncers[team]
		if zone:
			var active := zone._line_active()
			var broken := zone.line_broken and zone._broken_timer > 0.0
			var shown := active or broken
			var p1 := Vector2.ZERO
			var p2 := Vector2.ZERO
			var color := Color.GREEN
			if shown:
				p1 = zone.get_position_from_touch_number(1) if active else zone._broken_p1
				p2 = zone.get_position_from_touch_number(2) if active else zone._broken_p2
				if zone.line2d:
					color = zone.line2d.default_color
			frame["bouncers"][team] = {
				"shown": shown,
				"p1": p1,
				"p2": p2,
				"color": color,
			}
	for node in get_tree().get_nodes_in_group("projectile"):
		if node is Node2D and is_instance_valid(node) and not node.is_queued_for_deletion():
			frame["projectiles"].append(node.global_position)

	_buffer.append(frame)
	var cutoff := _elapsed - (WINDOW_S + 0.5)
	while _buffer.size() > 1 and float(_buffer[0]["t"]) < cutoff:
		_buffer.pop_front()


func _step_replay(delta: float) -> void:
	if _replay_frames.is_empty():
		return
	_replay_t += delta * PLAYBACK_SPEED
	var end_t: float = _replay_frames[-1]["t"]
	if _replay_t >= end_t:
		_apply_frame(_replay_frames[-1])
		return

	var idx := 0
	while idx < _replay_frames.size() - 2 and float(_replay_frames[idx + 1]["t"]) < _replay_t:
		idx += 1
	var a := _replay_frames[idx]
	var b := _replay_frames[mini(idx + 1, _replay_frames.size() - 1)]
	var dt: float = float(b["t"]) - float(a["t"])
	var alpha := clampf((_replay_t - float(a["t"])) / dt, 0.0, 1.0) if dt > 0.0001 else 0.0
	_apply_interpolated(a, b, alpha)


func _apply_frame(frame: Dictionary) -> void:
	_current_frame = frame
	if ball:
		ball.global_position = frame["ball_pos"]
		ball.visible = frame["ball_vis"]
	for team in players:
		var tracker: PlayerTracker = players[team]
		var pdata: Dictionary = frame["players"].get(team, {})
		if tracker and not pdata.is_empty():
			tracker.position = pdata["pos"]
			tracker.rotation = pdata["rot"]
			tracker.visible = pdata["vis"]
	queue_redraw()


func _apply_interpolated(a: Dictionary, b: Dictionary, alpha: float) -> void:
	var interp := {
		"ball_pos": a["ball_pos"].lerp(b["ball_pos"], alpha),
		"ball_vis": a["ball_vis"] or b["ball_vis"],
		"bouncers": b["bouncers"],
		"projectiles": b["projectiles"],
		"players": {},
	}
	if ball:
		ball.global_position = interp["ball_pos"]
		ball.visible = interp["ball_vis"]
	for team in players:
		var tracker: PlayerTracker = players[team]
		var pa: Dictionary = a["players"].get(team, {})
		var pb: Dictionary = b["players"].get(team, {})
		if tracker and not pa.is_empty() and not pb.is_empty():
			tracker.position = pa["pos"].lerp(pb["pos"], alpha)
			tracker.rotation = lerp_angle(float(pa["rot"]), float(pb["rot"]), alpha)
			tracker.visible = pa["vis"] or pb["vis"]
		elif tracker and not pb.is_empty():
			tracker.position = pb["pos"]
			tracker.rotation = pb["rot"]
			tracker.visible = pb["vis"]
	if b["bouncers"] is Dictionary:
		for team in b["bouncers"]:
			var ba: Dictionary = a["bouncers"].get(team, {})
			var bb: Dictionary = b["bouncers"].get(team, {})
			if ba.get("shown", false) and bb.get("shown", false):
				interp["bouncers"][team] = {
					"shown": true,
					"p1": ba["p1"].lerp(bb["p1"], alpha),
					"p2": ba["p2"].lerp(bb["p2"], alpha),
					"color": bb["color"],
				}
	_current_frame = interp
	queue_redraw()


func _draw() -> void:
	if not replaying or _current_frame.is_empty():
		return
	var bouncer_map: Dictionary = _current_frame.get("bouncers", {})
	for team in bouncer_map:
		var bdata: Dictionary = bouncer_map[team]
		if bdata.get("shown", false):
			draw_line(bdata["p1"], bdata["p2"], bdata.get("color", Color.GREEN), 6.0)
	var projs: Array = _current_frame.get("projectiles", [])
	for pos in projs:
		draw_circle(pos, 10.0, Color(1.0, 0.85, 0.2, 0.9))
