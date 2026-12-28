extends RefCounted
## The replicated half of every seated player, through gs-sim's [code]GSSimSeatWire[/code]: everybody in one call a
## tick, one player per snapshot. Movement is its own; the tables here are this game's:
## `[target, op, source, a, b]`.

## What the world left a player as, onto the behaviour.
const PULLS: Array[Array] = [
	["net_level", "clamp", "level", 0, 127],
	["net_flashlight", "copy", "flashlight"],
	["net_won", "copy", "won"],
	["net_meter", "clampf", "meter", 0.0, 1.0],
	["net_caught", "above", "caught_left", 0.0],
]

## The server's alone: a client's own count of these ticks on replays, so copying it made the prediction disagree with every snapshot.
const SERVER_PULLS: Array[Array] = [
	["net_warp", "mask", "warps", 15],
]

## A snapshot onto a mirrored player: what the server decided about it.
const ADOPTS: Array[Array] = [
	["level", "copy", "net_level"],
	["flashlight", "copy", "net_flashlight"],
	["won", "copy", "net_won"],
	["meter", "copy", "net_meter"],
	["caught_left", "pick", "net_caught", 1.0, 0.0],
]

## What a peer asked for besides its movement.
const COMMANDS: Array[Array] = []

static var _wire: Object = null


## The one wire every behaviour shares, or null without the library.
static func wire() -> Object:
	if _wire == null and GSSim.has(&"seat_wire"):
		_wire = ClassDB.instantiate(&"GSSimSeatWire")
		_wire.call(&"setup", PULLS, SERVER_PULLS, ADOPTS, COMMANDS, false)  # perf-lint: allow dynamic_call the library is optional

	return _wire


## The commands the peers sent, onto their players. A bot has no peer and is left alone.
static func commands(behaviours: Dictionary) -> void:
	var native := wire()

	if native != null:
		native.call(&"commands", behaviours)  # perf-lint: allow dynamic_call the library is optional


## One player, on registration or after a tick.
static func pull(behaviour: GSNetBehaviour) -> void:
	var native := wire()

	if native != null:
		native.call(&"pull", behaviour, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call the library is optional


## A snapshot, onto the player it is about. A predicted player's node is not moved.
static func applied(behaviour: GSNetBehaviour, tick: int) -> void:
	var native := wire()

	if native != null:
		native.call(&"applied", behaviour, tick, GSFpsNetSync.timer_scale, false)  # perf-lint: allow dynamic_call the library is optional


## A frame between snapshots, onto a remote player.
static func interpolated(behaviour: GSNetBehaviour) -> void:
	var native := wire()

	if native != null:
		native.call(&"interpolated", behaviour, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call the library is optional
