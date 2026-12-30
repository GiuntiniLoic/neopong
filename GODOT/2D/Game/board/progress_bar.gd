extends ProgressBar
class_name PowerBar
## Power gauge ("XP bar"). It fills the whole private zone of a team on the table.
## While a power is active, the zone glows in the color of that power.
## It does not fill over time: it gains XP from goals (ux.gd) and from the XP orbs the
## team's VR player picks up (add_xp, called by table_sync.gd on xp_gain).

signal barHalfFull(state: bool)
signal barFull
signal barDepleted

@export var depletion_duration: float = 5.0
## Opacity of the fill, so the board and the touch previews stay visible under it
@export_range(0.0, 1.0) var fill_alpha: float = 0.35
## Extra fill opacity added at the peak of the glow pulse
@export_range(0.0, 1.0) var glow_extra_alpha: float = 0.2
## Vacuum (boost) power color
@export var vacuum_color: Color = Color(0.2, 0.55, 1.0)
## Slingshot power color
@export var slingshot_color: Color = Color(0.8, 0.3, 1.0)
@export var glow_pulse_speed: float = 6.0
@export var glow_border_width: int = 8

var isHalfFull: bool
var isFull: bool
var isDepleting: bool
var gameStarted: bool

## Set by the board while the slingshot of this team is armed
var slingshot_active: bool = false

var _fill_style: StyleBoxFlat
var _background_style: StyleBoxFlat
var _applied_fill: Color = Color.TRANSPARENT
var _was_glowing: bool = false
var _time: float = 0.0


func _ready() -> void:
	isFull = false
	isDepleting = false
	isHalfFull = false
	gameStarted = false

	# The bar covers the whole zone: it must never block the touches of the zones under it
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Own copies of the styles, so each bar changes its colors on its own
	_fill_style = (get_theme_stylebox("fill") as StyleBoxFlat).duplicate()
	_fill_style.set_corner_radius_all(0)
	add_theme_stylebox_override("fill", _fill_style)

	_background_style = StyleBoxFlat.new()
	_background_style.bg_color = Color.TRANSPARENT
	_background_style.set_border_width_all(0)
	add_theme_stylebox_override("background", _background_style)

	_update_style()


func on_game_over() -> void:
	gameStarted = false


## Connected in board.tscn: the match starts when the countdown ends.
func _on_countdown_countdown_finished() -> void:
	gameStarted = true


func _process(delta: float) -> void:
	_time += delta
	if gameStarted:
		_update_gauge(delta)
	_update_style()


## Adds XP: `fraction` of the whole bar (0.1 = 10%). Also works while a power is draining it.
func add_xp(fraction: float) -> void:
	if not gameStarted:
		return
	value = minf(value + max_value * fraction, max_value)


## Guided demo: puts the bar at `fraction` of its maximum (0.5 = half: slingshot available).
func set_xp_level(fraction: float) -> void:
	isDepleting = false
	value = clampf(fraction, 0.0, 1.0) * max_value
	# Going up: _update_gauge unlocks the powers next frame. Going down: lock them here.
	if value < max_value / 2.0 and isHalfFull:
		isHalfFull = false
		barHalfFull.emit(false)
	if value < max_value:
		isFull = false


func _update_gauge(delta: float) -> void:
	if not isDepleting:
		# No gain over time: XP comes from goals and XP orbs. Unlock the powers when
		# the bar reaches half / full, whatever filled it.
		if value >= max_value / 2.0 and not isHalfFull:
			isHalfFull = true
			barHalfFull.emit(true)
		if value >= max_value and not isFull:
			isFull = true
			barFull.emit()
	else:
		if isHalfFull:
			isHalfFull = false
			barHalfFull.emit(false)
		value -= (max_value / depletion_duration) * delta
		if value <= 0.0:
			value = 0.0
			isDepleting = false
			barDepleted.emit()


## Color of the active power, or transparent when no power is active.
func _glow_color() -> Color:
	if not gameStarted:
		return Color.TRANSPARENT
	if isDepleting:
		return vacuum_color
	if slingshot_active:
		return slingshot_color
	return Color.TRANSPARENT


func _update_style() -> void:
	var glow := _glow_color()
	var glowing := glow.a > 0.0
	var pulse := 0.5 + 0.5 * sin(_time * glow_pulse_speed)

	# Fill: charge color (red -> orange -> green), or the power color while a power is active
	var fill: Color
	if glowing:
		fill = glow
	elif isFull:
		fill = Color.DARK_GREEN
	elif value >= max_value / 2.0:
		fill = Color.ORANGE
	else:
		fill = Color.RED
	fill.a = fill_alpha + (glow_extra_alpha * pulse if glowing else 0.0)
	if fill != _applied_fill:
		_fill_style.bg_color = fill
		_applied_fill = fill

	# Glow: pulsing tint and border on the whole zone
	if glowing:
		_background_style.bg_color = Color(glow, 0.1 + 0.15 * pulse)
		_background_style.border_color = Color(glow, 0.6 + 0.4 * pulse)
		_background_style.set_border_width_all(glow_border_width)
		_was_glowing = true
	elif _was_glowing:
		_background_style.bg_color = Color.TRANSPARENT
		_background_style.set_border_width_all(0)
		_was_glowing = false
