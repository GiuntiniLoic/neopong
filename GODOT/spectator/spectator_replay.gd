extends Node
class_name SpectatorReplay
## Records the last 5 seconds of 3D arena state and plays a 0.75x full-screen
## multi-angle replay on the spectator screen when a goal is scored.

const WINDOW_S := 5.0
const PLAYBACK_SPEED := 0.75
const RECORD_INTERVAL := 1.0 / 30.0

@export var arena: VRArena
@export var camera: Camera3D

var recording := false
var replaying := false

var _elapsed := 0.0
var _record_timer := 0.0
var _buffer: Array[Dictionary] = []
var _replay_frames: Array[Dictionary] = []
var _replay_t := 0.0
var _replay_elapsed := 0.0
var _goal_world_pos := Vector3(0.0, 2.0, -64.0)


func clear_history() -> void:
	_buffer.clear()
	_replay_frames.clear()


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
	_replay_elapsed = 0.0
	_goal_world_pos = _replay_frames[-1]["ball_pos"]
	replaying = true
	recording = false
	_set_arena_replay_mode(true)
	_apply_frame(_replay_frames[0])
	_update_camera(0)


func stop_replay() -> void:
	if replaying:
		_set_arena_replay_mode(false)
	replaying = false
	_replay_frames.clear()


func _process(delta: float) -> void:
	if replaying:
		_step_replay(delta)
	elif recording:
		_elapsed += delta
		_record_timer -= delta
		if _record_timer <= 0.0:
			_record_timer = RECORD_INTERVAL
			_record_frame()


func _get_ball() -> Node3D:
	return arena.get_node_or_null("RemoteBall") if arena else null


func _get_bouncer(team: String) -> RebondisseurVr:
	if arena == null:
		return null
	var node_name := "RebondisseurBlue" if team == "blue" else "RebondisseurRed"
	return arena.get_node_or_null(node_name) as RebondisseurVr


func _set_arena_replay_mode(enabled: bool) -> void:
	if arena == null:
		return
	var ball := _get_ball()
	if ball:
		ball.set("replay_mode", enabled)
	for team in ["blue", "red"]:
		var bouncer := _get_bouncer(team)
		if bouncer:
			bouncer.replay_mode = enabled
	for child in arena.get_children():
		if child is ServerPlayerInstance:
			child.set_replay_mode(enabled)


func _record_frame() -> void:
	if arena == null:
		return
	var ball := _get_ball()
	var frame := {
		"t": _elapsed,
		"ball_pos": ball.global_position if ball else Vector3.ZERO,
		"ball_vis": ball.visible if ball else false,
		"players": {},
		"bouncers": {},
	}
	for team in ["blue", "red"]:
		var body := arena.get_player_body(team)
		if body:
			frame["players"][team] = {
				"pos": body.global_position,
				"rot_y": body.rotation.y,
			}
		var bouncer := _get_bouncer(team)
		if bouncer:
			frame["bouncers"][team] = {
				"vis": bouncer.visible,
				"center": bouncer._center,
				"angle": bouncer._angle,
				"length": bouncer._length,
				"broken": bouncer._broken,
			}
	_buffer.append(frame)
	var cutoff := _elapsed - (WINDOW_S + 0.5)
	while _buffer.size() > 1 and float(_buffer[0]["t"]) < cutoff:
		_buffer.pop_front()


func _step_replay(delta: float) -> void:
	if _replay_frames.is_empty():
		return
	_replay_elapsed += delta
	_replay_t += delta * PLAYBACK_SPEED
	var end_t: float = _replay_frames[-1]["t"]
	if _replay_t >= end_t:
		_apply_frame(_replay_frames[-1])
	else:
		var idx := 0
		while idx < _replay_frames.size() - 2 and float(_replay_frames[idx + 1]["t"]) < _replay_t:
			idx += 1
		var a := _replay_frames[idx]
		var b := _replay_frames[mini(idx + 1, _replay_frames.size() - 1)]
		var dt: float = float(b["t"]) - float(a["t"])
		var alpha := clampf((_replay_t - float(a["t"])) / dt, 0.0, 1.0) if dt > 0.0001 else 0.0
		_apply_interpolated(a, b, alpha)

	var total_playback := WINDOW_S / PLAYBACK_SPEED
	var cut := 0
	if _replay_elapsed >= total_playback * 0.66:
		cut = 2
	elif _replay_elapsed >= total_playback * 0.33:
		cut = 1
	_update_camera(cut)


func _apply_frame(frame: Dictionary) -> void:
	var ball := _get_ball()
	if ball:
		ball.global_position = frame["ball_pos"]
		ball.visible = frame["ball_vis"]
	for team in ["blue", "red"]:
		var body := arena.get_player_body(team)
		var pdata: Dictionary = frame["players"].get(team, {})
		if body and not pdata.is_empty():
			body.global_position = pdata["pos"]
			body.rotation.y = pdata["rot_y"]
		var bouncer := _get_bouncer(team)
		var bdata: Dictionary = frame["bouncers"].get(team, {})
		if bouncer and not bdata.is_empty():
			bouncer.apply_replay_pose(bdata["center"], bdata["angle"], bdata["length"], bdata["vis"], bdata["broken"])


func _apply_interpolated(a: Dictionary, b: Dictionary, alpha: float) -> void:
	var ball := _get_ball()
	if ball:
		ball.global_position = a["ball_pos"].lerp(b["ball_pos"], alpha)
		ball.visible = a["ball_vis"] or b["ball_vis"]
	for team in ["blue", "red"]:
		var body := arena.get_player_body(team)
		var pa: Dictionary = a["players"].get(team, {})
		var pb: Dictionary = b["players"].get(team, {})
		if body and not pa.is_empty() and not pb.is_empty():
			body.global_position = pa["pos"].lerp(pb["pos"], alpha)
			body.rotation.y = lerp_angle(float(pa["rot_y"]), float(pb["rot_y"]), alpha)
		var bouncer := _get_bouncer(team)
		var ba: Dictionary = a["bouncers"].get(team, {})
		var bb: Dictionary = b["bouncers"].get(team, {})
		if bouncer and not ba.is_empty() and not bb.is_empty():
			var vis: bool = ba["vis"] and bb["vis"]
			bouncer.apply_replay_pose(
				ba["center"].lerp(bb["center"], alpha),
				lerp_angle(float(ba["angle"]), float(bb["angle"]), alpha),
				lerpf(float(ba["length"]), float(bb["length"]), alpha),
				vis,
				bb["broken"]
			)


func _update_camera(cut: int) -> void:
	if camera == null:
		return
	var ball := _get_ball()
	var target: Vector3 = ball.global_position if ball else _goal_world_pos
	match cut:
		0:
			# Angle 1: Dynamic ball-follow cam from behind/side
			var toward_center := Vector3(0.0, 0.0, -64.0 - target.z).normalized()
			if toward_center.length_squared() < 0.01:
				toward_center = Vector3.FORWARD
			var cam_pos := target + toward_center * 14.0 + Vector3(10.0, 9.0, 0.0)
			cam_pos.x = clampf(cam_pos.x, -32.0, 32.0)
			cam_pos.z = clampf(cam_pos.z, -124.0, -4.0)
			camera.global_position = cam_pos
			camera.look_at(target + Vector3(0.0, 1.0, 0.0), Vector3.UP)
		1:
			# Angle 2: Low goal-line angle looking back at the incoming ball
			var side := -16.0 if _goal_world_pos.x >= 0.0 else 16.0
			var z_dir := 14.0 if _goal_world_pos.z < -64.0 else -14.0
			var cam_pos := Vector3(
				clampf(_goal_world_pos.x + side, -30.0, 30.0),
				4.5,
				clampf(_goal_world_pos.z + z_dir, -124.0, -4.0)
			)
			camera.global_position = cam_pos
			camera.look_at(target + Vector3(0.0, 1.2, 0.0), Vector3.UP)
		2:
			# Angle 3: High broadcast overview cam
			camera.global_position = Vector3(28.0, 26.0, -64.0)
			camera.look_at(_goal_world_pos.lerp(target, 0.5), Vector3.UP)
