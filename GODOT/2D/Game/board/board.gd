extends Node2D

## Old offline demo, no longer used (always false): the Demo button now starts the
## guided demo run by the server (demo_mode, see Server/demo.js).
@export var test_mode:bool = false
signal test_mode_activated
## Guided demo: set by the title screen's Demo button (UI/demo.gd). The board asks the
## server to start the demo; a normal match (Play) ends any demo still running.
@export var demo_mode: bool = false
var _demo_requested := false
var _demo_started := false
var _music_sped_up := false

signal match_started

## Emitted when a team activates its slingshot (X button on its headset)
signal slingshot_activated(team: String)

# Total duration of a game, in seconds (3 minutes by default)
@export var game_duration: float = 180.0
var milestone = 0.0
var step = 0.0

@onready var ball: Ball = $Balle
@onready var ux: ScoreBoard = $Ux
@onready var clock: AnimatedSprite2D = $Clock
@onready var time: Label = $Time
@onready var countdown: Countdown = $CanvasLayer/Countdown
@onready var music_player: AudioStreamPlayer = $musicPlayer
@onready var progress_bar_red: PowerBar = $ProgressBarRed
@onready var progress_bar_blue: PowerBar = $ProgressBarBlue

const SLINGSHOT_PROJECTILE = preload("uid://v0s1jbtupl54")



@onready var rebondisseur_zone_bleu: RebondisseurZone = $RebondisseurZoneBleu
@onready var rebondisseur_zone_rouge: RebondisseurZone = $RebondisseurZoneRouge

@onready var vacuum_button_red: TextureButton = $VacuumButtonRed
@onready var vacuum_button_blue: TextureButton = $VacuumButtonBlue

# team -> node, filled in _ready()
var progress_bars: Dictionary = {}
var slingshot_zones: Dictionary = {}
var vacuum_buttons: Dictionary = {}

var game_timer: Timer
var is_game_over: bool = false

var blue_team_ready:bool = false
var red_team_ready:bool = false

var current_phase:int = 0

@onready var slingshot = $SlingshotRed
@onready var vacuum = $VacuumZoneBlue

var previous_phase: int = -1

# --- Online mode (normal game): the server owns the phase, the timer and the scores.
# The guided demo (demo_mode) also goes through the server.
var online: bool = false
var table_sync: TableSync
var replay_2d: Replay2D
var server_phase: String = ""
var server_time_left: float = 0.0
var _sent_ready := {"blue": -1, "red": -1}  # last value sent: -1 unknown, 0/1
var _status_label: Label
var _replay_label: Label

# Shows the placement previews of each power only during its own test phase
func update_previews() -> void:
	if current_phase == previous_phase:
		return
	previous_phase = current_phase
	vacuum.set_placement_previews_visible(test_mode and current_phase == 1)
	slingshot.set_placement_previews_visible(test_mode and current_phase == 2)
		
func _ready() -> void:
	progress_bars = {"blue": progress_bar_blue, "red": progress_bar_red}
	slingshot_zones = {"blue": $SlingshotBlue, "red": $SlingshotRed}
	vacuum_buttons = {"blue": vacuum_button_blue, "red": vacuum_button_red}

	if test_mode:
		test_mode_activated.emit()
		clock.turn_invisible()
	
	game_timer = Timer.new()
	game_timer.one_shot = true
	game_timer.wait_time = game_duration
	milestone = game_duration-1
	game_timer.timeout.connect(_on_game_timer_timeout)
	game_timer.timeout.connect(progress_bar_blue.on_game_over)
	game_timer.timeout.connect(progress_bar_red.on_game_over)
	game_timer.timeout.connect(vacuum_button_blue.on_game_over)
	game_timer.timeout.connect(vacuum_button_red.on_game_over)
	add_child(game_timer)

	# The timer only starts when the ball is launched for the first time
	ball.first_launched.connect(_on_ball_first_launched)
	
	countdown.countdown_finished.connect(_on_countdown_finished)
	#countdown.countdown_started.emit()

	online = not test_mode
	ux.online = online
	if online:
		_setup_online()


func _setup_online() -> void:
	table_sync = TableSync.new()
	table_sync.name = "TableSync"
	# The board's design size (1280x720), not the screen size: with the "expand"
	# stretch mode a wider tablet screen would otherwise shift every position.
	table_sync.board_rect = Rect2(Vector2.ZERO, Vector2(
		ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height")))
	table_sync.ball = ball
	table_sync.bouncers = {"blue": rebondisseur_zone_bleu, "red": rebondisseur_zone_rouge}
	table_sync.gauges = {"blue": progress_bar_blue, "red": progress_bar_red}
	add_child(table_sync)
	# Online, the headsets activate the slingshot (X button): there is no table button for it anymore.
	slingshot_activated.connect(func(team: String): table_sync.send_power_activate(team, "slingshot"))
	table_sync.watch_power_button(vacuum_button_blue, "blue", "boost")
	table_sync.watch_power_button(vacuum_button_red, "red", "boost")

	# Shown while the server is unreachable (the match cannot start without it)
	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 32)
	_status_label.position = Vector2(20, 20)
	$CanvasLayer.add_child(_status_label)

	replay_2d = Replay2D.new()
	replay_2d.name = "Replay2D"
	replay_2d.ball = ball
	replay_2d.bouncers = {"blue": rebondisseur_zone_bleu, "red": rebondisseur_zone_rouge}
	replay_2d.players = {
		"blue": get_node_or_null("PlayerTracker"),
		"red": get_node_or_null("PlayerTrackerRed"),
	}
	add_child(replay_2d)

	_replay_label = Label.new()
	_replay_label.add_theme_font_size_override("font_size", 36)
	_replay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_replay_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_replay_label.position = Vector2(-260, 80)
	_replay_label.custom_minimum_size = Vector2(520, 50)
	_replay_label.visible = false
	$CanvasLayer.add_child(_replay_label)

	Network.register("table")
	Network.message_received.connect(_on_network_message)
	Network.connected_to_server.connect(_update_status_label)
	Network.disconnected_from_server.connect(_update_status_label)
	Network.status_changed.connect(_update_status_label)
	_update_status_label()


func _update_status_label() -> void:
	if _status_label:
		_status_label.visible = not Network.is_connected_to_server()
		_status_label.text = "En attente du serveur : %s" % Network.get_status_text()


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"game_state":
			# Demo: the state of a previous game is ignored until the demo has reset it
			if demo_mode and not _demo_started:
				return
			_apply_game_state(data)
		"demo_step":
			if data.get("active", false):
				_demo_started = true
		"goal":
			var scores: Dictionary = data.get("scores", {})
			Scores.blue_team = int(scores.get("blue", 0))
			Scores.red_team = int(scores.get("red", 0))
			ux.on_server_goal(data.get("team", ""))
		"ball_relaunch":
			if server_phase == "playing" and not ball.launched:
				ball.launch()
		"xr_input":
			_on_xr_input(data)
		"hello_ack":
			if demo_mode and not _demo_requested:
				_demo_requested = true
				Network.send_message("demo_start")
			elif not demo_mode:
				Network.send_message("demo_stop")


## Online: left-hand buttons on a headset activate a power of its team.
## X (ax_button) = slingshot. (The boost is activated on the 2D table.)
func _on_xr_input(data: Dictionary) -> void:
	if data.get("hand") != "left" or data.get("type") != "pressed":
		return
	if data.get("input") == "ax_button":
		activate_slingshot(str(data.get("team", "")))


## Activates the slingshot of a team if its gauge is at least half full
## (same rules as the old table button: not during the vacuum boost).
func activate_slingshot(team: String) -> void:
	if is_game_over or not progress_bars.has(team):
		return
	var bar: PowerBar = progress_bars[team]
	if not bar.isHalfFull or bar.isDepleting:
		return
	bar.value -= bar.max_value / 2
	bar.isHalfFull = false
	bar.isFull = false
	# The vacuum must be recharged to full again
	vacuum_buttons[team].disabled = true
	slingshot_zones[team].activate()
	slingshot_activated.emit(team)

			
func _apply_game_state(data: Dictionary) -> void:
	server_time_left = float(data.get("time_left", game_duration))
	var scores: Dictionary = data.get("scores", {})
	Scores.blue_team = int(scores.get("blue", 0))
	Scores.red_team = int(scores.get("red", 0))
	ux.sync_scores()

	var phase: String = data.get("phase", "lobby")
	if phase == server_phase:
		return
	var previous := server_phase
	server_phase = phase

	match phase:
		"lobby":
			# Forget what we told a previous server session
			_sent_ready = {"blue": -1, "red": -1}
			_set_touch_zones_enabled(true)
			if replay_2d:
				replay_2d.recording = false
				replay_2d.stop_replay()
				replay_2d.clear_history()
			if _replay_label:
				_replay_label.visible = false
		"countdown":
			_start_match(float(data.get("duration", game_duration)))
			countdown.countdown_started.emit()
		"playing":
			if previous == "":
				# The table (re)joined a match already running
				_start_match(float(data.get("duration", game_duration)))
			if replay_2d:
				replay_2d.stop_replay()
				replay_2d.recording = true
			if table_sync:
				table_sync.paused = false
			ball.set_replay_mode(false)
			ball.can_manual_launch = true
			_set_player_trackers_replay(false)
			_set_touch_zones_enabled(true)
			if _replay_label:
				_replay_label.visible = false
			# The XP bars accept XP (goals, orbs) and drain powers only during the match
			progress_bar_blue.gameStarted = true
			progress_bar_red.gameStarted = true
			if not ball.launched:
				ball.launch()
		"goal_replay":
			progress_bar_blue.gameStarted = false
			progress_bar_red.gameStarted = false
			if table_sync:
				table_sync.paused = true
			_set_touch_zones_enabled(false)
			for projectile in get_tree().get_nodes_in_group("projectile"):
				projectile.queue_free()
			ball.set_replay_mode(true)
			ball.can_manual_launch = false
			_set_player_trackers_replay(true)
			if replay_2d:
				replay_2d.start_replay()
			if _replay_label:
				_replay_label.text = "REPLAY x0.75"
				_replay_label.modulate = Color(1.0, 0.9, 0.25)
				_replay_label.visible = true
		"awaiting_launch":
			progress_bar_blue.gameStarted = false
			progress_bar_red.gameStarted = false
			_set_touch_zones_enabled(false, false)
			_set_bouncers_enabled(true)
			if replay_2d:
				replay_2d.stop_replay()
			ball.set_replay_mode(false)
			ball.can_manual_launch = false
			ball.reset_to_center()
			if table_sync:
				table_sync.paused = false
				table_sync.send_ball_state_now()
			_set_player_trackers_replay(false)
			if _replay_label:
				var team_name := "Bleue" if str(data.get("scoring_team", "")) == "blue" else "Rouge"
				_replay_label.text = "En attente du lancement (%s)..." % team_name
				_replay_label.modulate = Color(0.7, 0.9, 1.0)
				_replay_label.visible = true
		"finished":
			if replay_2d:
				replay_2d.recording = false
				replay_2d.stop_replay()
			if table_sync:
				table_sync.paused = false
			ball.set_replay_mode(false)
			ball.can_manual_launch = false
			_set_player_trackers_replay(false)
			if _replay_label:
				_replay_label.visible = false
			if previous == "":
				# The previous match is over: start a new one
				Network.send_message("reset_game")
			elif not is_game_over:
				game_timer.timeout.emit()


func _set_touch_zones_enabled(enabled: bool, include_bouncers: bool = true) -> void:
	for child in get_children():
		if child is PrivateTouchZone:
			if not include_bouncers and child is RebondisseurZone:
				continue
			child.set_input_enabled(enabled)


func _set_bouncers_enabled(enabled: bool) -> void:
	for child in get_children():
		if child is RebondisseurZone:
			child.set_input_enabled(enabled)


func _set_player_trackers_replay(enabled: bool) -> void:
	for node_name in ["PlayerTracker", "PlayerTrackerRed"]:
		var tracker := get_node_or_null(node_name)
		if tracker:
			tracker.set("replay_mode", enabled)


func _start_match(duration: float) -> void:
	game_duration = duration
	milestone = game_duration - 1
	match_started.emit()


## Online: tells the server when a team holds / releases its rebondisseur.
func _send_ready(team: String, ready: bool) -> void:
	if _sent_ready[team] == int(ready) or not Network.is_connected_to_server():
		return
	_sent_ready[team] = int(ready)
	Network.send_message("players_ready", {"team": team, "ready": ready})


func _process(_delta: float) -> void:
	# The zone glows while the slingshot of its team is armed
	for team in progress_bars:
		progress_bars[team].slingshot_active = slingshot_zones[team].active

	# The clock follows the local timer in demo mode, the server's timer otherwise
	var running := server_phase == "playing" if online else not game_timer.is_stopped()
	var time_left := server_time_left if online else game_timer.time_left
	if running and not is_game_over:
		if(time_left <= milestone):
			time.goDown()
			milestone -= 1
		# Last minute: the music speeds up (once, not every frame)
		if time_left <= 60.0 and not _music_sped_up:
			_music_sped_up = true
			music_player.pitch_scale = 1.10
	update_previews()


func _on_ball_first_launched() -> void:
	if online:
		return  # the server runs the timer
	if game_timer.is_stopped() and not is_game_over:
		if not test_mode:
			game_timer.start()


func _on_game_timer_timeout() -> void:
	is_game_over = true
	clock.update_timer()
	time.goDown()

	# Stops the ball and forbids any new launch
	ball.end_game()

	# Blocks every touch zone (Slingshot, VacuumZone, RebondisseurZones)
	for child in get_children():
		if child is PrivateTouchZone:
			child.set_input_enabled(false)

	# Removes the slingshot projectiles still in play
	for projectile in get_tree().get_nodes_in_group("projectile"):
		projectile.queue_free()
	music_player.stop()

	ux.show_game_over()


func _on_rebondisseur_zone_bleu_players_ready(ready: bool) -> void:
	if online:
		_send_ready("blue", ready)
		return
	blue_team_ready = ready
	initial_ready_launch()


func _on_rebondisseur_zone_rouge_players_ready(ready: bool) -> void:
	if online:
		_send_ready("red", ready)
		return
	red_team_ready = ready
	initial_ready_launch()


func initial_ready_launch():
	if blue_team_ready and red_team_ready:
		match_started.emit()
		countdown.countdown_started.emit()
		
func _on_countdown_finished():
	if online:
		return  # the ball is launched when the server switches to "playing"
	if test_mode:
		ball.speed = 150
		ball.random_launch = false
		ball.launch(Vector2.LEFT)
	else:
		ball.launch()
		music_player.play()
