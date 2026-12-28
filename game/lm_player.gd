extends CharacterBody3D

## One person in the house: movement (gs-player-controller's first person, driven by the world's tick), a
## flashlight, and what they carry and have done on this level. Progress is the player's own (everybody does
## every level themselves, so the server never has to end): holds, opened doors, used things, taken items.

const LmConfig := preload("lm_config.gd")
const LmFigure := preload("lm_figure.gd")
const LmAvatars := preload("lm_avatars.gd")

const ROSTER_WALK := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_walk.gd"

## gs-player-controller's roster walk (its API 79), one for all players, while `native_walk` is on. Null on an older addon.
static var walk: RefCounted = null
static var _walk_looked := false

const EYE_HEIGHT := 1.6

var player_key: StringName = &""
var display_name: String = "Player"
var avatar: GSAvatar = null
var config: LmConfig = null
var controller: GSFpsController = null
var sampler: GSFpsSampler = null
var figure: LmFigure = null

## The level they are on (1-based), the highest they have reached, and whether they have
## finished the last one.
var level: int = 1
## The player's level when it has lifts (set by [LmGame]); see [method carry_lift].
var lift_level: Node3D = null
var best: int = 1
var won: bool = false

var holds: Array[String] = []
var opened: Dictionary = {}
var used: Dictionary = {}
var taken: Dictionary = {}

## The level's events that have happened to this player (event id -> true), sent to the owner so their client
## puts out the lights, slams the door and shows her. A slam waits in [member slams_waiting] until the player
## is clear of the doorway (the server's alone).
var fired: Dictionary = {}
var slams_waiting: Array[String] = []

var flashlight: bool = true

## 0 to 1. Full is caught.
var meter: float = 0.0
var unseen_for: float = 0.0
var seen_by: int = 0
## Server seconds of the last spook (a demon's jump, a look-behind): what rate limits asking.
var spooked_at: float = -1000.0

## Per witch index, what she is doing about this player: {"head": her head's yaw now, "notice":
## seconds a sound or the light has been perceived, "alert": she has reacted, "hold": seconds
## the alert has left, "at": where she is looking}. The server's alone (see LmGame._watch_all).
var gaze: Dictionary = {}
## Seconds left of the noise a door or a switch makes, on top of footsteps.
var noise_left: float = 0.0

## Seconds a witch still hears this player talk (refreshed by every relayed voice packet).
var voice_left: float = 0.0

## Seconds left of being caught, before they are put back. 0 when not caught.
var caught_left: float = 0.0

var tick_rate: int = 60

## Teleports so far: replicated, so a mirror knows a jump is not a slide.
var warps: int = 0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = Vector3(0, 0.9, 0)
	add_child(collider)

	controller = GSFpsController.new()
	controller.name = "Controller"
	controller.tick_rate = tick_rate
	# External even offline: the world owns the tick, as a dedicated server's does.
	controller.drive = GSFpsController.Drive.EXTERNAL
	controller.tunables = tunables_for(config)
	add_child(controller)


static func tunables_for(config: LmConfig) -> GSFpsTunables:
	var t := GSFpsTunables.with_profile("legacy")
	# Friction only bites below stop_speed; classic's 1.43 lets a body coast past a doorway and the bot overshoots every waypoint.
	t.stop_speed = config.stop_speed if config != null else 4.0
	t.max_speed = config.run_speed if config != null else 4.6
	t.gravity = config.gravity if config != null else 18.0
	t.jump_height = config.jump_height if config != null else 0.9
	t.walk_speed_scale = config.walk_speed_scale if config != null else 0.5
	t.can_walk = true
	t.can_sprint = false
	t.can_crouch = true
	t.crouch_speed_scale = config.crouch_speed_scale if config != null else 0.45
	t.accelerate = config.accelerate if config != null else 9.0
	t.friction = config.friction if config != null else 7.0
	t.collision_mask = 1
	return t


## Rides a lift: before the move on every end that simulates this player, the car is posed for this tick and
## anyone standing on it goes with it ([GSFpsLiftCycle]; the motor does not carry riders). [member lift_level] is the
## level when it has lifts, else null.
func carry_lift(tick: int) -> void:
	if lift_level == null:
		return

	var rate := float(maxi(tick_rate, 1))
	var now := float(tick) / rate
	var level := lift_level
	level.lift_pose(now)
	var dy: float = level.lift_carry(controller.state.position - level.position, float(tick - 1) / rate, now)

	if dy != 0.0:
		controller.state.position.y += dy


func simulate(tick: int, delta: float) -> void:
	if not before_tick(tick, delta):
		return

	step_controller(tick, delta)
	global_position = controller.state.position


## What comes before the controller's tick: the command and the lift. False when this body does not move this tick.
# hot-script: the game's own key sampling, load gate and lift, as simulate did it
func before_tick(tick: int, delta: float) -> bool:
	# The world calls this by name, so a body the load gate froze is skipped here.
	if is_inside_tree() and not can_process():
		return false

	# Offline the keys; on a server, whatever the bridge last applied from this player's input.
	# Settling under the cover runs the body with its input off: it falls and lands, no keys.
	if sampler != null:
		var gate := GSLoadGate.of(self) if is_inside_tree() else null
		controller.apply_command(sampler.sample(delta) if gate == null or gate.is_open() else GSFpsCommand.new())

	carry_lift(tick)
	return true


## The controller's tick on the server: through [member walk] when the addon has it. A client's replay calls the controller.
func step_controller(tick: int, delta: float) -> void:
	var walking := config != null and config.native_walk
	if walking and not _walk_looked:
		_walk_looked = true
		if ResourceLoader.exists(ROSTER_WALK):
			walk = (load(ROSTER_WALK) as GDScript).new()
	if walk == null or not walking:
		controller.simulate_tick(tick, delta)
		return
	var _walked: bool = walk.call(&"tick", controller, tick, delta)  # perf-lint: allow dynamic_call an addon script older pins lack


func eye_position() -> Vector3:
	return controller.state.position + Vector3(0.0, EYE_HEIGHT * (0.6 if is_crouching() else 1.0), 0.0)


## Where the eye is DRAWN this frame, for this machine's own player: between its last two ticks
## ([method GSFpsController.render_state]), so the camera does not step at tick rate. [method eye_position]
## is the simulation's. A connected client hands the controller its `render_clock`; a mirror has no second tick.
func drawn_eye_position() -> Vector3:
	var drawn := controller.render_state()
	return drawn.position + Vector3(0.0, EYE_HEIGHT * (0.6 if drawn.crouch_fraction > 0.5 else 1.0), 0.0)


func look_direction() -> Vector3:
	var view := Basis.from_euler(Vector3(deg_to_rad(controller.state.pitch), deg_to_rad(controller.state.yaw), 0.0))
	return -view.z


func is_crouching() -> bool:
	return controller != null and controller.state.crouch_fraction > 0.5


func horizontal_speed() -> float:
	var v := controller.state.velocity
	return Vector2(v.x, v.z).length()


func place_at(at: Vector3, yaw_degrees: float) -> void:
	warps += 1
	global_position = at
	controller.teleport(at, yaw_degrees, 0.0)

	if sampler != null:
		sampler.look_at_angles(yaw_degrees, 0.0)


## The doors this player passes through: their own body plus every door they opened.
func set_open_doors(rids: Array[RID]) -> void:
	if controller == null or controller.body == null:
		return

	var list: Array[RID] = [get_rid()]
	list.append_array(rids)
	controller.body.exclude = list


## A fresh go at a level: nothing held, nothing opened.
func reset_level() -> void:
	holds.clear()
	opened.clear()
	used.clear()
	taken.clear()
	fired.clear()
	slams_waiting.clear()
	meter = 0.0
	unseen_for = 0.0
	spooked_at = -1000.0
	caught_left = 0.0
	gaze.clear()
	noise_left = 0.0
	voice_left = 0.0


## A new face: the figure is rebuilt on the next draw.
func set_avatar(next: GSAvatar) -> void:
	avatar = next

	if figure != null:
		figure.queue_free()
		figure = null


## What the figure is told of its movement, kept so a frame builds no dictionary.
var _motion: Dictionary = {}  # perf-lint: allow untyped_array the native figure takes it untyped

## A winner's crown, made the first time they are drawn as one.
var crown: Label3D = null


## What somebody else sees: one of the family's people in this player's avatar, and a crown over a winner.
## [param simulated_here] draws the body between ticks, as the camera is (see
## [method drawn_eye_position]); only for this machine's own player.
func present_body(own_view: bool, simulated_here: bool = false, batch: GSHumanoidFigureBatch = null) -> void:
	if figure == null:
		figure = LmFigure.new()
		figure.name = "Figure"
		add_child(figure)
		var index := LmAvatars.skin_index(avatar)
		figure.build(1.8, LmAvatars.SKIN_ATLASES[maxi(index, 0)], Color.WHITE)

	figure.visible = not own_view
	var at := controller.render_state().position if simulated_here else global_position
	_motion["on_floor"] = controller.state.mode == GSFpsState.Mode.GROUND
	_motion["vertical"] = controller.state.velocity.y
	_motion["crouched"] = controller.state.crouch_fraction > 0.5
	# The view's pitch: the upper body and the head follow it, which in a game about who is
	# looking at whom is the point.
	_motion["aim"] = deg_to_rad(controller.state.pitch)
	figure.set_motion(_motion)
	figure.pose(at, deg_to_rad(controller.state.yaw), horizontal_speed(), batch)

	if won and crown == null:
		crown = Label3D.new()
		crown.name = "Crown"
		crown.text = "♛"
		crown.font_size = 160
		crown.pixel_size = 0.004
		crown.modulate = Color(1.0, 0.82, 0.2)
		crown.outline_modulate = Color(0.3, 0.2, 0.0)
		crown.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		crown.position = Vector3(0, 2.35, 0)
		add_child(crown)

	if crown != null:
		crown.visible = won and not own_view


func describe() -> Dictionary:
	return {
		"key": String(player_key), "level": level, "best": best, "won": won,
		"holds": holds, "opened": opened.keys(), "fired": fired.keys(), "meter": "%.2f" % meter, "flashlight": flashlight,
	}
