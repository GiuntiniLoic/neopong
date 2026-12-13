extends Node2D

@export var test_mode:bool = false
signal test_mode_activated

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

@onready var vacuum_test_position: Marker2D = $vacuum_test_position
@onready var slingshot_test_position: Marker2D = $slingshot_test_position
@onready var vacuum_test_aim_position: Marker2D = $vacuum_test_aim_position

var test_powerbtn_first_already:bool = false
var test_powerbtn_second_already:bool = false
var test_projectile_already_shot: bool = false
var test_vacuum_already_spawned: bool = false
var test_slingshot_already_activated: bool = false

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
# The demo (test_mode) stays fully local and works without a server.
var online: bool = false
var table_sync: TableSync
var server_phase: String = ""
var server_time_left: float = 0.0
var _sent_ready := {"blue": -1, "red": -1}  # last value sent: -1 unknown, 0/1
var _status_label: Label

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

	Network.register("table")
	Network.message_received.connect(_on_network_message)
	Network.connected_to_server.connect(_update_status_label)
	Network.disconnected_from_server.connect(_update_status_label)
	Network.status_changed.connect(_update_status_label)
	_update_status_label()


func _update_status_label() -> void:
	if _status_label:
		_status_label.visible = not Network.is_connected_to_server()
		_status_label.text = "Waiting for the server: %s" % Network.get_status_text()


func _on_network_message(type: String, data: Dictionary) -> void:
	match type:
		"game_state":
			_apply_game_state(data)
		"goal":
			var scores: Dictionary = data.get("scores", {})
			Scores.blue_team = int(scores.get("blue", 0))
			Scores.red_team = int(scores.get("red", 0))
			ux.on_server_goal(data.get("team", ""))
		"xr_input":
			_on_xr_input(data)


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
		"countdown":
			_start_match(float(data.get("duration", game_duration)))
			countdown.countdown_started.emit()
		"playing":
			if previous == "":
				# The table (re)joined a match already running
				_start_match(float(data.get("duration", game_duration)))
			# The XP bars accept XP (goals, orbs) and drain powers only during the match
			progress_bar_blue.gameStarted = true
			progress_bar_red.gameStarted = true
			ball.launch()
		"finished":
			if previous == "":
				# The previous match is over: start a new one
				Network.send_message("reset_game")
			elif not is_game_over:
				game_timer.timeout.emit()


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
		if(time_left <= 60.0):
			music_player.pitch_scale = 1.10
	if test_mode:
		handle_test_script()
	
	
	if Input.is_action_just_pressed("ui_accept") and test_mode:
		current_phase += 1
	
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

func test_disable_buttons() -> void:
	vacuum_button_blue.disabled = true
	vacuum_button_red.disabled = true

func handle_test_script():
	# Depending on test match progress, different behaviour
	match current_phase:
		0: # Phase de base, set up, renvoi de la balle 
			test_disable_buttons()
			
		1: # début des tests de pouvoir Aspirateur
			if !test_powerbtn_first_already:
				test_powerbtn_first_already = true
				test_disable_buttons()
			# Fill blue bar
			progress_bar_blue.value = progress_bar_blue.max_value
			# Empty other bar
			progress_bar_red.value = 0
			
			vacuum_button_blue.disabled = false
			
		2: # début des tests de pouvoir Slingshot
			if !test_powerbtn_second_already:
				test_powerbtn_second_already = true
				test_disable_buttons()
			# Fill red bar
			progress_bar_red.value = progress_bar_red.max_value
			# Empty other bar
			progress_bar_blue.value = 0
			
			# No VR headset in the demo: the slingshot is activated automatically once
			if not test_slingshot_already_activated and progress_bar_red.isHalfFull:
				test_slingshot_already_activated = true
				activate_slingshot("red")
			
		3: # Attaque surprise slingshot!
			if !test_projectile_already_shot :
				var proj := SLINGSHOT_PROJECTILE.instantiate() as SlingshotProjectile
				proj.global_position = slingshot_test_position.global_position
				add_child(proj)
				var proj_direction : Vector2 = proj.global_position.direction_to(rebondisseur_zone_rouge.latest_center_position)
				var test_proj_speed := 400.0
				proj.collision_layer = 258
				proj.collision_mask = 258
				proj.launch(proj_direction * test_proj_speed)
		
				test_projectile_already_shot = true
			
			test_disable_buttons()
			
		4: # Attaque surprise vacuum!
			if !test_vacuum_already_spawned :
				var vacuum:VacuumRaycast = VacuumRaycast.new()
				
				vacuum.collision_mask = 4
				vacuum.target_position = Vector2(2000,0)
				vacuum.collide_with_areas = true
				vacuum.collide_with_bodies = false
				
				add_child(vacuum)
				
				vacuum.global_position = vacuum_test_position.global_position
				vacuum.global_rotation += PI/10
				
				var timer := Timer.new()
				add_child(timer)
				timer.wait_time = 10.0
				timer.one_shot = true
				
				# Define the inline behavior on timeout
				timer.timeout.connect(func():
					vacuum.previous_collider.pull_finished.emit()
					vacuum.queue_free()
					timer.queue_free() # Clean up the timer so it doesn't leak memory
				)
				
				timer.start()
				test_vacuum_already_spawned = true
			
		5: #Force finish match
			_on_game_timer_timeout()
			
		6: # Back to main menu
			get_tree().change_scene_to_file("uid://c5lrq8r70leva")
