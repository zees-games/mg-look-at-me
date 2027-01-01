extends CharacterBody3D

## One person in the house: movement (gs-player-controller's first person, driven by the world's tick), a
## flashlight, and what they carry and have done on this level. Progress is the player's own (everybody does
## every level themselves, so the server never has to end): holds, opened doors, used things, taken items.

var FpsCommand: Variant = GSFpsCommand
const LmConfig := preload("lm_config.gd")
const LmFigure := preload("lm_figure.gd")
const LmAvatars := preload("lm_avatars.gd")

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
## The player's level when it has lifts (set by [LmGame]); gs-sim rides it before every move.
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
## the alert has left, "at": where she is looking}. The server's alone (see LmGame._watch).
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


func eye_position() -> Vector3:
	return controller.state.position + Vector3(0.0, EYE_HEIGHT * (0.6 if is_crouching() else 1.0), 0.0)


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


## gs-sim's lift ride, taken before every move by gs-sim's step (`GSSimLookAtMeLook.lift`).
var _lifter: RefCounted = GSNativeHooks.make(&"GSSimLookAtMeLook", "lifts leave their riders behind")
## gs-sim's drawing of one person, for [method present_body].
var _drawer: RefCounted = GSNativeHooks.make(&"GSSimWitchPeople", "nobody is drawn")

## A winner's crown, made the first time they are drawn as one.
var crown: Label3D = null


## What somebody else sees: one of the family's people in this player's avatar, and a crown over a winner.
## [param simulated_here] draws the body between ticks, as the camera is; only for this machine's own player. The client's frame draws everybody in one
## call of its own; a script that overrides this is asked there instead.
func present_body(own_view: bool, simulated_here: bool = false, _batch: GSHumanoidFigureBatch = null) -> void:
	if _drawer == null:
		return

	var drawn: Array[Variant] = _drawer.body(self, own_view, simulated_here)
	GSHumanoidFigureBatch.animate_all(drawn[1], drawn[2], drawn[3])


## The figure, made the first time this player is drawn.
func make_figure() -> void:
	figure = LmFigure.new()
	figure.name = "Figure"
	add_child(figure)
	figure.build(1.8, LmAvatars.SKIN_ATLASES[maxi(LmAvatars.skin_index(avatar), 0)], Color.WHITE)


func make_crown() -> void:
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


func describe() -> Dictionary:
	return {
		"key": String(player_key), "level": level, "best": best, "won": won,
		"holds": holds, "opened": opened.keys(), "fired": fired.keys(), "meter": "%.2f" % meter, "flashlight": flashlight,
	}
